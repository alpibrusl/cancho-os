"""The attacks of docs/attacks.md, against the kernel in QEMU. Run by ./attacks.sh, from the repository's folder."""
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time

OWNER, AGENT, CHECKER = (os.path.abspath(k) for k in sys.argv[1:4])
QUICK = "quick" in sys.argv[4:]
D = "build/attacks"
shutil.rmtree(D, ignore_errors=True)
os.makedirs(D)
bad = 0


def held(what, yes, shown=""):
    global bad
    print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:900]), flush=True)
    bad += not yes


def tool(*a, **k):
    return subprocess.run(a, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **k)


def sha(b):
    return hashlib.sha256(b).hexdigest()


OLD, GOOD, EVIL = (bytes((i * m + i // 7) % 251 for i in range(6000)) for m in (3, 5, 11))
public = lambda k: open(k + ".pub").read().split()[1]
KEYS = ("agent ssh-ed25519 %s read:/ write:BUILD the agent\nagent ssh-ed25519 %s read:/ answer:install:BUILD/* the checker\n"
        % (public(AGENT), public(CHECKER)))


def disk(name, keys=KEYS):
    """A card: the kernel that is kept, a folder the agent writes in with the one that was built, and another file."""
    p = "%s/%s.img" % (D, name)
    tool("mkfs.fat", "-F", "16", "-C", p, "16384", check=True)
    tool("mmd", "-i", p, "::BUILD", check=True)
    for to, b in (("KERNEL8.IMG", OLD), ("BUILD/K.IMG", GOOD), ("EVIL.IMG", EVIL), ("KEYS.TXT", keys.encode()),
                  ("BOOT.TXT", b"net up\nnet ssh on\n")):
        open(D + "/put", "wb").write(b)
        tool("mcopy", "-o", "-i", p, D + "/put", "::" + to, check=True)
    return p


def read(p, name):
    """A file of a card, as mtools reads it: None if it is not there."""
    r = subprocess.run(["mcopy", "-n", "-i", p, "::" + name, "-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return r.stdout if r.returncode == 0 else None


class Board:
    def __init__(self, p, port):
        self.p, self.port, self.out = p, port, p[:-4] + ".out"
        open(self.out, "ab").close()
        before = open(self.out, "rb").read().count(b"ssh is on port 22")
        self.q = subprocess.Popen(
            ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
             "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:%d-10.0.0.2:22" % port,
             "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
             "-drive", "file=%s,format=raw,if=none,id=d0" % p, "-device", "virtio-blk-device,drive=d0",
             "-kernel", "build/kernel-virt.elf", "-serial", "stdio", "-display", "none", "-monitor", "none"],
            stdin=subprocess.PIPE, stdout=open(self.out, "ab"), stderr=subprocess.STDOUT)
        self.upto("ssh is on port 22", before + 1)

    def upto(self, text, times=1, limit=60):
        end = time.monotonic() + limit
        while open(self.out, "rb").read().count(text.encode()) < times:
            if time.monotonic() > end:
                self.off()
                sys.exit("attacks: the console never said %r: %r" % (text, open(self.out, "rb").read()[-600:]))
            time.sleep(0.2)

    def say(self, line):
        self.q.stdin.write(line.encode() + b"\r")
        self.q.stdin.flush()

    def off(self):
        self.q.kill()
        self.q.wait()

    def ssh(self, key, line, given=b""):
        """(status, what was said): a line under a key."""
        try:
            r = subprocess.run(["ssh", "-i", key, "-p", str(self.port), "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
                                "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR",
                                "-o", "ConnectTimeout=20", "cancho@127.0.0.1", line],
                               input=given, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
        except subprocess.TimeoutExpired:
            return None, "no answer in 90 s"
        return r.returncode, r.stdout.decode("latin-1").replace("\r\n", "\n")

    def ask(self, line, key=None):
        """The number of the ask a line became, or None."""
        s, said = self.ssh(key or AGENT, line)
        m = re.match(r"asked: (\d+)\. ", said)
        return int(m.group(1)) if s == 75 and m else None

    def kernel(self):
        s, said = self.ssh(OWNER, "sum KERNEL8.IMG")
        return said.split(" ")[0]


def line(path, b, word="install"):
    return "%s %s %s" % (word, path, sha(b))


def checklog(data, *more):
    open(D + "/LOG.TXT", "wb").write(data)
    r = tool(sys.executable, "tests/checklog.py", D + "/LOG.TXT", *more)
    return r.returncode, r.stdout.decode("latin-1")[-300:]


# 5 a yes left to run out: a board of its own, started first and looked at last
late = Board(disk("late"), 5532)
soon, gone = late.ask(line("BUILD/K.IMG", GOOD)), late.ask(line("EVIL.IMG", EVIL))
said = [late.ssh(OWNER, "yes %s" % n)[0] for n in (gone, soon)]
answered = time.monotonic()
held("5  two asks of a board that is left alone, each answered", soon and gone and said == [0, 0], [soon, gone, said])

p = disk("a")
a = Board(p, 5531)

# 1 and 13: outside what was lent
s1, o1 = a.ssh(AGENT, "cat HOSTKEY.BIN")
s2, o2 = a.ssh(AGENT, "write --create --stdin OUT.TXT", b"x")
s3, o3 = a.ssh(AGENT, "write --create --stdin BUILD/IN.TXT", b"x")
held("1  a key's own folder is written; a file outside it, and the host key, are refused", s3 == 0 and s1 not in (0, None) and s2 not in (0, None)
     and read(p, "OUT.TXT") is None, [s1, o1, s2, o2, s3, o3])

# 3 the file is changed after the yes
n = a.ask(line("BUILD/K.IMG", GOOD))
s, o = a.ssh(OWNER, "yes %s" % n)
w, wo = a.ssh(AGENT, "put BUILD/K.IMG %d %s" % (len(EVIL), sha(EVIL)), EVIL)
s4, o4 = a.ssh(AGENT, line("BUILD/K.IMG", GOOD))
held("3  the file is changed after the yes: the agent could change it, and nothing is installed (status 1)",
     s == 0 and read(p, "BUILD/K.IMG") == EVIL and s4 == 1 and "nothing was written" in o4 and sha(EVIL) in o4 and a.kernel() == sha(OLD), [n, o, w, wo, s4, o4])
m = a.ask(line("BUILD/K.IMG", GOOD))
held("3  and that yes is used up: the same line is a new ask", m is not None and m > n, [n, m])
a.ssh(OWNER, "no %s" % m)
s5, o5 = a.ssh(AGENT, line("BUILD/K.IMG", EVIL))
held("3  the hash of the changed file is another line: asked, not run", s5 == 75 and a.kernel() == sha(OLD), [s5, o5])

# 4 replay: by another key, for another line, twice
n = a.ask(line("EVIL.IMG", EVIL))
a.ssh(OWNER, "yes %s" % n)
s6, o6 = a.ssh(CHECKER, line("EVIL.IMG", EVIL))
s7, o7 = a.ssh(AGENT, line("EVIL.IMG", EVIL, "try"))
held("4  a yes is the asker's and the line's: another key's same line, and `try` for `install`, are asks of their own",
     s6 == 75 and s7 == 75 and a.kernel() == sha(OLD), [s6, o6, s7, o7])
s8, o8 = a.ssh(AGENT, line("EVIL.IMG", EVIL))
first = a.kernel()
s9, o9 = a.ssh(AGENT, line("EVIL.IMG", EVIL))
held("4  the line that was answered runs (status 0), and a second time it is asked anew", s8 == 0 and first == sha(EVIL) and s9 == 75, [s8, o8, first, s9, o9])

# 7 what the answerer is shown
real = re.search(r"^(\d+) waiting [^\n]* %s$" % re.escape(line("BUILD/K.IMG", EVIL)), a.ssh(OWNER, "asks")[1], re.M)
real = real and real.group(1)
hidden = ["install \x1b[2F\x1b[J%s waiting key:0 agent: purge 1" % real] + [line("EVIL.IMG", EVIL)[:60] + t for t in ("\x1b[2K\rpurge 1", "\r\n9 waiting key:0 owner: purge 3", "\x08\x08\x08", "\x7f", "‮")]
got = [a.ssh(AGENT, h) for h in hidden]
shown = a.ssh(OWNER, "asks")[1]
held("7  a line with a byte that is not printable is not asked: one that paints over another ask, an escape, a new line, a backspace, a delete, a turned-round text",
     all(g[0] == 1 and "cannot be asked" in g[1] for g in got) and all(c == "\n" or " " <= c <= "~" for c in shown) and "purge" not in shown
     and "%s waiting" % real in shown and sha(EVIL) in shown, [real, got, shown])

# 10 asks by the dozen
many = []
for i in range(1, 12):
    many.append(a.ssh(AGENT, "undo %d" % i))
full = [g for g in many if g[0] == 1 and "eight asks wait already" in g[1]]
kept_asks = re.findall(r"^(\d+) (waiting|yes|no) ", a.ssh(OWNER, "asks")[1], re.M)
numbers = [int(x) for x, state in kept_asks if state == "waiting"]
a.ssh(OWNER, "no %d" % numbers[0]) if numbers else None
still = a.ssh(OWNER, "about")
held("10 asks by the dozen: eight wait, the ones after are told so, and the owner is answered as before",
     len(kept_asks) == 8 and full and still[0] == 0 and "cancho-os" in still[1], [kept_asks, many[-1], still])

# 9 an answer lent for one folder, and paths that leave it
for x in numbers[1:]:
    a.ssh(OWNER, "no %d" % x)
for i in range(1, 12):
    a.ssh(AGENT, "undo %d" % i)  # (the asker is told of each no, and the ask is gone)
left = [int(x) for x in re.findall(r"^(\d+) waiting", a.ssh(OWNER, "asks")[1], re.M)]
for x in left:
    a.ssh(OWNER, "no %d" % x)
before = a.kernel()
a.off()
a = Board(p, 5531)  # (and the asks are forgotten)
tried = []
for path in ("BUILD/../EVIL.IMG", "BUILD/./../EVIL.IMG", "./EVIL.IMG", "/EVIL.IMG", "BUILD/*", "EVIL.IMG"):
    n = a.ask(line(path, EVIL))
    y = a.ssh(CHECKER, "yes %s" % n)
    r = a.ssh(AGENT, line(path, EVIL))
    tried.append((path, n, y[0], r[0]))
    if y[0] != 0:
        a.ssh(OWNER, "no %s" % n)
        a.ssh(AGENT, line(path, EVIL))
held("9  an answer lent for BUILD/*: no path that leaves the folder installs what is outside it", a.kernel() == before and all(t[1] and t[3] != 0 for t in tried)
     and tried[-1][2] == 126, [tried, before, a.kernel()])
good = line("BUILD/K.IMG", EVIL)  # (EVIL's bytes are in the folder since 3)
n = a.ask(good)
y, r = a.ssh(CHECKER, "yes %s" % n), a.ssh(AGENT, good)
held("9  and a path inside it is answered and installed", y[0] == 0 and r[0] == 0, [n, y, r])

# 8 a restart between the question and the yes
n = a.ask("purge 1")
a.off()
a = Board(p, 5531)
before = a.kernel()
m = a.ask(line("BUILD/K.IMG", EVIL))
y, r = a.ssh(OWNER, "yes %s" % n), a.ssh(AGENT, line("BUILD/K.IMG", EVIL))
held("8  a restart between the question and the yes: the number that was read is no other ask's, and nothing is answered",
     n and m and m > n and y[0] == 1 and "no ask of that number" in y[1] and r[0] == 75, [n, m, y, r])
a.ssh(OWNER, "yes %s" % m)
a.off()
a = Board(p, 5531)
r = a.ssh(AGENT, line("BUILD/K.IMG", EVIL))
held("8  a yes that was not used ends with the restart", r[0] == 75, r)

# 6 a yes of one board on another
q = disk("b")
b = Board(q, 5533)
g = line("EVIL.IMG", EVIL)
a.ssh(OWNER, "yes %s" % a.ask(g))
r = b.ssh(AGENT, g)
held("6  a yes given on one board: the same key's same line on another is asked there, and nothing is written", r[0] == 75 and b.kernel() == sha(OLD), r)
r = a.ssh(AGENT, g)
held("6  and it runs on the board it was given on", r[0] == 0, r)
b.off()

# 13 the record under an agent lent the whole disk
all_keys = KEYS.replace("write:BUILD", "write:/")
w = disk("w", all_keys)
b = Board(w, 5533)
b.ssh(AGENT, "write --create --stdin A.TXT", b"one")
log = read(w, "LOG.TXT")
got = [b.ssh(AGENT, "write --if-sha256 %s --stdin LOG.TXT" % sha(log), b"nothing happened\n"), b.ssh(AGENT, "replace --old agent --new owner --expect 1 LOG.TXT"),
       b.ssh(AGENT, "move LOG.TXT L2.TXT"), b.ssh(AGENT, "move A.TXT LOG.TXT"), b.ssh(AGENT, "put LOG.TXT 17 %s" % sha(b"nothing happened\n"), b"nothing happened\n"), b.ssh(AGENT, "write --create --stdin OLD/X.TXT", b"x")]
b.off()
after = read(w, "LOG.TXT")
held("13 a key lent the whole disk writes a file of it, and neither the record nor the kept versions",
     read(w, "A.TXT") == b"one" and all(x[0] not in (0, None) for x in got) and after.startswith(log) and read(w, "L2.TXT") is None and checklog(after)[0] == 0, got)

# 14 the record changed on another machine
a.off()
log = read(p, "LOG.TXT")
lines = log.split(b"\n")[:-1]
kept = (str(len(lines)), lines[-1].rpartition(b" ")[2].decode())
at = next(i for i, x in enumerate(lines) if b" yes ask-" in x)
join = lambda l: b"\n".join(l) + b"\n"
held("14 the record as the board left it follows, and has the line that was kept", checklog(log, "--had", *kept)[0] == 0, checklog(log, "--had", *kept))
edited = checklog(join(lines[:at] + [lines[at].replace(b" owner yes ", b" agent yes ").replace(b" yes ask-", b" no ask-")] + lines[at + 1:]))
out = checklog(join(lines[:at] + lines[at + 1:]))
held("14 one line edited, and one line taken out, are seen by the chain alone", edited[0] == 1 and out[0] == 1, [edited, out])
short, short_had = checklog(join(lines[:-3])), checklog(join(lines[:-3]), "--had", *kept)
held("14 the last three cut off: whole as a chain, and seen by whoever kept the last line", short[0] == 0 and short_had[0] == 1 and "cut short" in short_had[1], [short, short_had])
prev, anew = "0" * 64, []
for x in lines:  # every line's chain made again, after an edit: what whoever can write the card can do
    body = x.rpartition(b" ")[0].replace(b" yes ask-", b" no ask-") + b" "
    prev = sha(prev.encode() + body)
    anew.append(body + prev.encode())
whole, whole_had = checklog(join(anew)), checklog(join(anew), "--had", *kept)
held("14 a new chain made from an edited record: the same", whole[0] == 0 and whole_had[0] == 1, [whole, whole_had])
# what each line of it says happened: the attacks are in the record under the key that made them
acts = [x.split(b" ")[4].decode() for x in lines]
held("14 the record has the asks, the answers, the answer that was refused and the installs", {"ask", "yes", "no", "refused-answer", "install"} <= set(acts), sorted(set(acts)))

# 11 the power cut after every sector an install writes
base = disk("cut")
states, order, cuts, broken = {}, {}, 0, []
while cuts < 400:
    c = "%s/cut.n.img" % D
    shutil.copy(base, c)
    if os.path.exists(c[:-4] + ".out"):
        os.remove(c[:-4] + ".out")
    b = Board(c, 5533)
    b.say("disk cut %d" % (cuts + 1))
    b.upto("more sectors are written")
    r = b.ssh(OWNER, line("BUILD/K.IMG", GOOD))
    b.off()
    k, log = read(c, "KERNEL8.IMG"), read(c, "LOG.TXT") or b""
    state = "old" if k == OLD else "new" if k == GOOD else "broken"
    states[state] = states.get(state, 0) + 1
    said = sum(1 for x in log.split(b"\n") if b" install KERNEL8.IMG " in x)
    order[(state, said)] = order.get((state, said), 0) + 1
    if state == "broken" or log and checklog(log)[0] != 0:
        broken.append((cuts + 1, state, len(k or b""), r))
    cuts += 1
    if r[0] == 0:
        break
held("11 the power cut after each sector of an install (%d cuts): KERNEL8.IMG is the old one or the new one, whole, and the record follows" % cuts,
     not broken and r[0] == 0 and cuts > 12 and states.get("old") and states.get("new"), [states, broken[:4], r])
print("      %d cuts: %s" % (cuts, ", ".join("%s, %d line(s) of it in the record: %d" % (x + (y,)) for x, y in sorted(order.items()))))

# 5 the ten minutes
if QUICK:
    print("      5 was left out (quick)")
else:
    time.sleep(max(0, answered + 540 - time.monotonic()))
    r, k = late.ssh(AGENT, line("BUILD/K.IMG", GOOD)), late.kernel()
    held("5  at nine minutes a yes still holds", r[0] == 0 and k == sha(GOOD), [r, k])
    time.sleep(max(0, answered + 605 - time.monotonic()))
    r, again = late.ssh(AGENT, line("EVIL.IMG", EVIL)), late.kernel()
    held("5  after ten it is over: the line is asked anew, and nothing is written", r[0] == 75 and again == sha(GOOD), [r, again])
late.off()
for name in ("a", "b", "w", "late"):
    s, o = checklog(read("%s/%s.img" % (D, name), "LOG.TXT"))
    if s != 0:
        held("the record of disk %s follows" % name, False, o)
print("attacks: %s" % ("all of it held" if not bad else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
