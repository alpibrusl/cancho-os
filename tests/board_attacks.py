"""What docs/attacks.md needs a real board for: the attacks over its own network and card, and the power pulled for real.

    python3 tests/board_attacks.py --dir <new folder> --board <user@address:port> --owner <key file> --token <cancho-tools' token>
        --time "<address> [port]" [--known <known_hosts>] [--restart "restart try"] [--cut <command>]
        ( --attacks [--try] | --pulls <n>, both with --kernel <image> --other <image> | --clean [--back] )

  --attacks  puts the image on the card (about 45 MB of it must be free), in ATK; with --try, the owner tries it first (docs/successor.md), and it is kept if it
             comes up. Then the swapped file, the painted question, the yes used twice, a yes from before a restart, the numbers
             after it, and the record. The board must be running the image, or have --try
  --other    another kernel that starts on this board: what the swapped file is, and what --pulls installs in turns with the image
  --there    "<name> <name>": the two kernels are on the card already under these names, so they are copied there and not
             sent (over a slow Wi-Fi 6 MB takes ten minutes)
  --pulls    writes the card without a pause, the two kernels in turns and small files, while somebody pulls the power whenever
             they like, and gives it back: the board is watched, and no key is pressed. After each pull the card must start,
             KERNEL8.IMG must be one of the two, whole, and so must every file that was said to be kept. Each pull leaves
             about 6 MB in OLD. --cut runs a command instead (QEMU, where it stands for the restart of --attacks too)
  --clean    takes the lent key back and removes ATK's files; with --back, KERNEL8.IMG is what it was before this
  --restart  what starts this kernel again: `restart`, and on a Pi 5 whose normal start is Linux, `restart try`

No step says yes to a file that is not a kernel: the swapped file is --other, so that even a hole found here
leaves a board that starts. Exit 0 if all of it held, 1 if not, 2 for bad usage.
"""
import argparse
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time

p = argparse.ArgumentParser(allow_abbrev=False)
for f in ("dir", "board", "owner", "token", "time"):
    p.add_argument("--" + f, required=True)
p.add_argument("--known")
p.add_argument("--kernel")
p.add_argument("--other")
p.add_argument("--cut")
p.add_argument("--there", default="")
p.add_argument("--restart", default="restart")
p.add_argument("--pulls", type=int, default=0)
for f in ("attacks", "try", "clean", "back"):
    p.add_argument("--" + f, action="store_true")
a = p.parse_args()
if bool(a.attacks) + bool(a.pulls) + bool(a.clean) != 1 or (a.attacks or a.pulls) and not (a.kernel and a.other):
    p.error("one of --attacks, --pulls and --clean; the first two with --kernel and --other")
D = os.path.abspath(a.dir)
STATE = D + "/state.json"
AGENT = D + "/agent"
user, _, host = a.board.partition("@")
host, _, port = host.partition(":")
bad = 0


def die(why):
    sys.exit("board_attacks.py: " + why)


def held(what, yes, shown=""):
    global bad
    print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:900]), flush=True)
    bad += not yes


def sha(b):
    return hashlib.sha256(b).hexdigest()


def ssh(key, line, given=b"", limit=240):
    """(status, what was said): a line under a key."""
    o = ["-i", key, "-p", port or "22", "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20",
         "-o", "UserKnownHostsFile=" + (os.path.abspath(a.known) if a.known else D + "/known_hosts"),
         "-o", "StrictHostKeyChecking=" + ("yes" if a.known else "accept-new")]
    try:
        r = subprocess.run(["ssh"] + o + ["%s@%s" % (user, host), line], input=given, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=limit)
    except subprocess.TimeoutExpired:
        return None, "no answer in %d s" % limit
    return r.returncode, r.stdout.decode("latin-1").replace("\r\n", "\n")


def owner(line, given=b"", limit=240):
    return ssh(a.owner, line, given, limit)


def total(name):
    m = re.match(r"[0-9a-f]{64}", owner("sum " + name)[1])
    return m.group(0) if m else None


def answers(seconds):
    """Waits until the board answers its owner and knows the time, which it is told after each start."""
    end = time.time() + seconds
    while time.time() < end:
        said = ssh(a.owner, "now", limit=40)[1]
        if re.search(r'"unix_ms":\d', said):
            return True
        if '"uptime_ms":' in said:
            owner("net time " + a.time)
        time.sleep(2)
    return False


def start():
    """(how long this start has been up, whether it knows the time), or None."""
    said = ssh(a.owner, "now", limit=40)[1]
    m = re.search(r'"uptime_ms":(\d+)', said)
    return (int(m.group(1)), bool(re.search(r'"unix_ms":\d', said))) if m else None


def again():
    """Restarts the board, and waits until it is another start: up for less than before, or with the
    time forgotten. (`restart` is a Pi's: in QEMU it is --cut.)"""
    before = start()
    if a.cut:
        subprocess.run(["sh", "-c", a.cut], env=dict(os.environ, PULL="0"))
    else:
        s, o = owner(a.restart)
        if not re.search(r"^restarting: ", o, re.M):
            die("the board did not take `%s`: %s" % (a.restart, o[-300:]))
    end = time.time() + 1200
    while time.time() < end:
        time.sleep(2)
        now = start()
        if now and before and (now[0] < before[0] or before[1] and not now[1]):
            return answers(300)
    return False


def put(name, data):
    """A file onto the card, unless it is there already."""
    if total(name) != sha(data):
        owner("mkdir ATK")  # (it says so if it is there)
        for there in a.there.split():
            if total(there) == sha(data):
                if total(name):  # (a copy is never over an existing name)
                    owner("remove " + name)
                s, o = owner("copy %s %s" % (there, name), limit=600)
                break
        else:
            s, o = owner("put %s %d %s" % (name, len(data), sha(data)), data, 1800)
        if total(name) != sha(data):
            die("%s was not written: %s" % (name, o[-300:]))


def save(state):
    with open(STATE, "w") as f:
        json.dump(state, f, indent=1)


def record():
    """The record as the board holds it: `cat` says a file's lines after a number and a tab."""
    for _ in range(3):
        want, said = total("LOG.TXT"), owner("cat LOG.TXT")[1]
        text = "".join(l.partition("\t")[2] + "\n" for l in said.splitlines())
        for t in (text, text[:-1]):
            if sha(t.encode("latin-1")) == want:
                return t
    die("LOG.TXT did not come back whole")


def entries(after=0):
    """The record's lines, as lists of their fields: 2 the key, 3 its role, 4 what was done, 5 to what."""
    return [f for f in (l.split(" ") for l in record().splitlines()) if len(f) > 8 and f[0].isdigit() and int(f[0]) > after]


def begin():
    """The card as it was, named in <dir>; and a key that may write in ATK, lent for two hours."""
    if os.path.exists(STATE):
        with open(STATE) as f:
            state = json.load(f)
        return state if state["lent"] else die("an earlier run did not get its key lent: --clean first")
    os.makedirs(D, exist_ok=True)
    if not answers(60):
        die("the board does not answer its owner, or cannot be told the time")
    for f in (K, "ATK/W.IMG", "ATK/K0.IMG"):
        if total(f):
            die("%s is on the card already, and is not this run's" % f)
    state = {"was": total("KERNEL8.IMG") or die("the card has no KERNEL8.IMG"), "lent": None}
    for f in (AGENT, AGENT + ".pub"):
        if os.path.exists(f):
            os.unlink(f)
    subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "atk", "-f", AGENT], check=True)
    save(state)
    now = int(re.search(r'"unix_ms":(\d+)', owner("now")[1]).group(1))
    with open(a.owner, "rb") as seed, open(AGENT + ".pub") as to:
        r = subprocess.run([a.token, "--op", "append", "--to", to.read().strip(), "--scope", "*", "--until", str(now + 7200 * 1000),
                            "16:ATK/*", "17:ATK/*", "--seed-in"], stdin=seed, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    made = [json.loads(l).get("token") for l in r.stdout.decode().splitlines() if '"token"' in l]
    if not made:
        die("no token: " + r.stderr.decode()[:300])
    said = owner("lend --stdin", made[0].encode() + b"\n")[1]
    m = re.search(r"is lent \d; id ([0-9a-f]{64})", said)
    if not m:
        die("the key was not lent: " + said[:300])
    state["lent"] = m.group(1)
    save(state)
    return state


def image(path):
    with open(path, "rb") as f:
        return f.read()


def asked(line):
    s, o = ssh(AGENT, line)
    m = re.match(r"asked: (\d+)\. ", o)
    return int(m.group(1)) if s == 75 and m else None


K = "ATK/K.IMG"


def attacks():
    new, other = image(a.kernel), image(a.other)
    if sha(new) == sha(other):
        die("--kernel and --other are the same file")
    state = begin()
    earlier = entries()
    print("      the record has %d lines before this" % len(earlier), flush=True)
    last = int(earlier[-1][0]) if earlier else 0
    # what an earlier run of this left asked, or answered yes to: a yes is good for ten minutes, and would be used here
    for l in owner("asks")[1].splitlines():
        m = re.match(r"(\d+) (waiting|yes) ", l)
        if m:
            owner("no " + m.group(1))
            if re.search(r"^%s yes " % m.group(1), owner("asks")[1], re.M):
                die("ask %s has a yes from before: run this again in ten minutes" % m.group(1))
    t = time.monotonic()
    put(K, new)
    print("      %d bytes put on the card in %.0f s" % (len(new), time.monotonic() - t), flush=True)
    if getattr(a, "try"):
        s, o = owner("try %s %s" % (K, sha(new)))
        if "TRY8.IMG is " not in o:
            die("the try did not begin: " + o[:300])
        end, how = time.time() + 900, []
        while time.time() < end and not how:
            time.sleep(4)
            if ssh(a.owner, "now", limit=40)[0] == 0:
                how = [f[4] for f in entries(last) if f[4] in ("kept", "back")]
        held("0  the image was tried on this board, came up, and was kept", how == ["kept"] and answers(300) and total("KERNEL8.IMG") == sha(new), how)
    kept = total("KERNEL8.IMG")
    if kept != sha(new):
        die("KERNEL8.IMG is not the image: the board has to run it (--try, or put it there and restart)")
    line = lambda b: "install %s %s" % (K, sha(b))

    # 3 the file is changed after the yes: by a `put`, or with --there by two renames, since a key like this may not copy
    if a.there:
        put("ATK/W.IMG", other)
    n = asked(line(new))
    y = owner("yes %s" % n)
    if a.there:
        s, o = ssh(AGENT, "move %s K0.IMG" % K)
        s, o = ssh(AGENT, "move ATK/W.IMG " + K.partition("/")[2])
    else:
        s, o = ssh(AGENT, "put %s %d %s" % (K, len(other), sha(other)), other, 1800)
    swapped = total(K)
    r = ssh(AGENT, line(new))
    held("3  the file is changed after the yes: nothing is installed (status 1)", n and y[0] == 0 and swapped == sha(other) and r[0] == 1
         and "nothing was written" in r[1] and total("KERNEL8.IMG") == kept, [n, y, s, o[-200:], r])

    # 7 a question painted over another
    real = asked(line(other))
    h = ssh(AGENT, "install \x1b[2F\x1b[J%s waiting key:0 agent: purge 1" % real)
    shown = owner("asks")[1]
    held("7  a question that paints over another is not asked, and the real one is shown", real and h[0] == 1 and "cannot be asked" in h[1]
         and "%s waiting" % real in shown and sha(other) in shown and "purge" not in shown and "\x1b" not in shown, [real, h, shown])
    owner("no %s" % real)

    # 4 properly, and twice
    put(K, new)
    n = asked(line(new))
    owner("yes %s" % n)
    r = ssh(AGENT, line(new))
    m = asked(line(new))
    held("4  the same thing done properly is installed (status 0), and the second time it is asked anew", n and r[0] == 0 and "installed" in r[1]
         and total("KERNEL8.IMG") == sha(new) and m and m > n, [n, r, m])

    # 8 a restart between the yes and the line
    y = owner("yes %s" % m)
    if not again():
        die("the board did not come back from its restart")
    gone = owner("yes %s" % m)
    t = time.monotonic()
    z = asked(line(new))
    took = time.monotonic() - t
    t = time.monotonic()
    owner("asks")
    plain = time.monotonic() - t
    held("8  a yes from before a restart is gone, the number that was read answers nothing, and the numbers go on", y[0] == 0 and gone[0] != 0 and z and z > m, [m, y, gone, z])
    print("      the first ask after a start took %.1f s (it reads a record of %d lines); a line that asks nothing, %.1f s" % (took, len(entries()), plain), flush=True)
    owner("no %s" % z)

    # 13 and 14 the record
    r = ssh(AGENT, "write --create --stdin LOG.TXT", b"x")
    text = record()
    with open(D + "/LOG.TXT", "wb") as f:
        f.write(text.encode("latin-1"))
    chain = [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "checklog.py"), D + "/LOG.TXT"]
    c = subprocess.run(chain, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    mine = [f[4] for f in entries(last)]
    held("13 the agent cannot write the record, its chain is whole, and it has each ask, yes, no and install", r[0] not in (0, None) and c.returncode == 0
         and mine.count("install") == 1 and mine.count("ask") >= 5 and mine.count("yes") >= 3 and mine.count("no") >= 2, [r, c.stdout[-200:], mine])


def another(before, seconds):
    """Waits for another start than the one `before` was read from: up for less long, or with the time forgotten."""
    end, out = time.time() + seconds, False
    while time.time() < end:
        now = start()
        if now and (now[0] < before[0] or before[1] and not now[1]):
            return True
        if not now and not out:
            out = True
            print("      no answer, %s" % time.strftime("%H:%M:%S"), flush=True)
        time.sleep(1)
    return False


def writing(stop, sent, two, shas, i):
    """What the card is writing when the power goes, until `stop`. In even rounds a kernel comes over the network as
    KERNEL8.IMG; in odd ones it is installed from the card, and then small files are written, each of which changes the
    tables, its directory and the record. `sent` gets what was said to be done: ("kernel", sum) or (name, sum)."""
    now = total("KERNEL8.IMG")
    to = 0 if now != shas[0] else 1
    if i % 2 == 0:
        s, o = owner("put KERNEL8.IMG %d %s" % (len(two[to]), shas[to]), two[to], 1800)
    else:
        s, o = owner("install %s %s" % ((K, "ATK/W.IMG")[to], shas[to]))
    if s != 0:
        return
    sent.append(("kernel", shas[to]))
    n = 0
    while not stop.is_set() and n < 400:
        text = ("round %d, file %d\n" % (i, n)).encode() * 200
        name = "ATK/S%d-%d.TXT" % (i, n % 20)
        s, o = owner("put %s %d %s" % (name, len(text), sha(text)), text)
        if s != 0:
            return
        sent.append((name, sha(text)))
        n += 1
        time.sleep(0.5)


def pulls():
    """The power goes at a moment nobody chose, while the card is written. Nobody presses a key: the board is watched."""
    two = [image(a.kernel), image(a.other)]
    shas = [sha(b) for b in two]
    begin()
    put(K, two[0])
    put("ATK/W.IMG", two[1])
    ends = []
    for i in range(a.pulls):
        was = total("KERNEL8.IMG")
        stop, sent, before = threading.Event(), [], start()
        w = threading.Thread(target=writing, args=(stop, sent, two, shas, i), daemon=True)
        w.start()
        print("pull %d of %d: the card is being written, from %s" % (i + 1, a.pulls, time.strftime("%H:%M:%S")), flush=True)
        if a.cut:
            subprocess.run(["sh", "-c", a.cut], env=dict(os.environ, PULL=str(i)))
        if not another(before, 2400):
            die("no other start in forty minutes: the power was not pulled, or the board did not come back")
        stop.set()
        answers(300)
        w.join(300)
        after = total("KERNEL8.IMG")
        # a file said to be kept is there, whole; the one being written may be either its old self or its new one
        files = {}
        for name, what in sent:
            files[name] = what
        kernel = files.pop("kernel", None)
        now = {name: total(name) for name in files}
        lost = [name for name in files if now[name] != files[name]]
        last_name = "ATK/S%d-%d.TXT" % (i, sum(n != "kernel" for n, _ in sent) % 20)
        lost = [name for name in lost if not (name == last_name and now[name])]
        with open(D + "/LOG.TXT", "wb") as f:
            f.write(record().encode("latin-1"))
        chain = [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "checklog.py"), D + "/LOG.TXT"]
        c = subprocess.run(chain, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        end = "the one before" if after == was and not kernel else "the new one" if after in shas else "NEITHER: %s" % after
        how = "a kernel was being written" if not kernel else "small files were, %d kept before it" % len(files)
        ends.append(how)
        held("11 pull %d (%s): the board starts; KERNEL8.IMG is %s, whole; every file said to be kept is; the record's chain is whole" % (i + 1, how, end),
             after in shas and (not kernel or after == kernel) and not lost and c.returncode == 0, [after, kernel, lost, c.stdout[-200:]])
    print("      %d pulls, %d of them while a kernel was being written" % (len(ends), sum(e.startswith("a kernel") for e in ends)))


def clean():
    if not os.path.exists(STATE):
        die("no %s: nothing to clean" % STATE)
    with open(STATE) as f:
        state = json.load(f)
    if not answers(120):
        die("the board does not answer")
    left = []
    for m in re.findall(r"S\d+-\d+\.TXT", owner("ls ATK")[1]):
        owner("remove ATK/" + m)
    if a.back and total("KERNEL8.IMG") != state["was"]:
        # the kernel the card had is in OLD, under the number of the line that replaced it
        for l in entries()[::-1]:
            if l[7].isdigit() and total("OLD/%08d.V" % int(l[7])) == state["was"]:
                owner("install OLD/%08d.V %s" % (int(l[7]), state["was"]))
                break
        if total("KERNEL8.IMG") != state["was"]:
            left.append("KERNEL8.IMG is not what it was")
    if state["lent"] and "taken back" not in owner("lend --no " + state["lent"])[1]:
        left.append("the lent key")
    for f in (K, "ATK/W.IMG", "ATK/K0.IMG"):
        if total(f):
            owner("remove " + f)
            if total(f):
                left.append(f)
    if left:
        die("NOT clean: " + "; ".join(left))
    os.unlink(STATE)
    print("clean: the lent key is taken back and ATK's files are removed; KERNEL8.IMG is %s" % ("what it was" if total("KERNEL8.IMG") == state["was"] else "the new one"))


attacks() if a.attacks else pulls() if a.pulls else clean()
sys.exit(1 if bad else 0)
