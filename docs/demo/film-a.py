#!/usr/bin/env python3
"""Film A (docs/film-a.md): a kernel changed by an agent, built on two boards, approved by another agent, and tried.

    python3 docs/demo/film-a.py [--setup] [--clean] [--fast] [--board] --dir <work folder> --owner <key file>
        --token <cancho-tools' token> --cancho <compiler> --tree <folder with FILMA in it> --time "<address> [port]"
        --pi5 <user@address:port> --pi4 <user@address:port> --model "<address> <port> <name>" [--known <file>] [--good <path>] [--bad <path>]
        [--model5 "<https URL> <name>" --key5 <file> --roots5 <file>]

Every command on the screen is the command run, in the work folder, and what follows it is what it printed; only the
typing and the grey lines are the script's. Both cards must hold the tree `board/tree.sh <folder> FILMA` made, which is
the one named with --tree, and KERNEL8.IMG on the Pi 4's card must be a kernel that knows `try`.

  --setup   first puts the note on the Pi 4's card (what the film changes is kept in <dir>/state.json)
  --clean   at the end takes the lent keys back and puts each file back; with no --setup, does only that
  --plan    says what would be put on the cards, and does nothing
  --fast    no typing and no pages (CI, ./demo-a.sh)
  --board   the first page says these are real boards, and not QEMU's
  --good    the image of A4's change is at this path on both cards already, and is not built there (CI's short run)
  --bad     the same for the image of the bad change
  --model5  A5 has a model too, a hosted one, which is given the same work order on the Pi 5 and not A4's answer; without
            it A5 copies A4's file. --key5 holds the model's key: it is the session's input, and is never on a card or on
            the screen. --roots5 is the root its certificate chains to, put on the Pi 5's card

At the end it says which of the film's claims held. Exit 0 if all did, 1 if one did not, 2 for bad usage.
"""
import argparse, base64, hashlib, json, os, re, shlex, shutil, subprocess, sys, textwrap, time

PLAN = """before the film, on both cards: the folder FILMA, the kernel's source (board/tree.sh)
on the Pi 4: FILMA/NOTE.TXT, the work order (with --model5 on the Pi 5 too, and FILMA/ROOTS.PEM)
by the film, on both: the lent keys in LENT.TXT, FILMA/SRC/SHELL.CHO changed, FILMA/BUILD/KERNEL8.IMG built
by the film, on the Pi 4: TRY8.IMG, and KERNEL8.IMG is the kernel built there
--clean takes the lent keys back, puts SHELL.CHO and KERNEL8.IMG back, and removes the others; FILMA and the record stay"""
if "--plan" in sys.argv[1:]:
    print(PLAN)
    sys.exit(0)
p = argparse.ArgumentParser(description="film A (docs/film-a.md)", allow_abbrev=False)
for f in ("setup", "clean", "fast", "board"):
    p.add_argument("--" + f, action="store_true")
for f in ("dir", "owner", "token", "cancho", "tree", "time", "pi5", "pi4", "model"):
    p.add_argument("--" + f, required=True)
for f in ("known", "model5", "key5", "roots5"):
    p.add_argument("--" + f)
p.add_argument("--good")
p.add_argument("--bad")
a = p.parse_args()
if bool(a.model5) != bool(a.key5 and a.roots5) or a.model5 and not re.match(r"https://[^/ :]+/\S+ \S+$", a.model5):
    p.error("--model5 '<https URL> <name>', --key5 and --roots5 go together")
D = os.path.abspath(a.dir)
STATE = D + "/state.json"
MODEL, MPORT, MNAME = a.model.split(" ", 2)
SRC, IMAGE, NOTEFILE = "FILMA/SRC/SHELL.CHO", "FILMA/BUILD/KERNEL8.IMG", "FILMA/NOTE.TXT"
ROOTS = "FILMA/ROOTS.PEM"
URL5, MNAME5 = a.model5.split(" ") if a.model5 else ("", "")
WAS, WILL = "a kernel written in cancho (", "a kernel an agent changed, built on two boards ("
NOTE = """Work order: the kernel should say who changed it.
1. FILMA/SRC/SHELL.CHO is one file of its source. In its answer to `about`, change the words
   "%s" to "%s".
2. Change nothing else in the file.
""" % (WAS, WILL)
GOOD_LINE = 'let board = facts[0];'
BAD_LINE = 'let board = facts[len(facts)];'


def die(why):
    sys.exit("film-a.py: " + why)


def sha(data):
    return hashlib.sha256(data if isinstance(data, bytes) else data.encode()).hexdigest()


# ---- the work folder ------------------------------------------------------------------------------------------------
def named(line):
    """A key as the record names one: `key:` and eight bytes of its SHA-256."""
    return "key:" + hashlib.sha256(base64.b64decode(line.split()[1])).hexdigest()[:16]


def address(board):
    user, _, host = getattr(a, board).partition("@")
    host, _, port = host.partition(":")
    return user, host, port or "22"


def folder():
    os.makedirs(D + "/bin", exist_ok=True)
    for f, to in (("owner", a.owner), ("owner.pub", a.owner + ".pub"), ("bin/token", a.token), ("bin/cancho", a.cancho), ("model5.key", a.key5)):
        if to is None:
            continue
        if os.path.islink(D + "/" + f):
            os.unlink(D + "/" + f)
        os.symlink(os.path.abspath(to), D + "/" + f)
    for who in ("a5", "a4"):
        if a.setup or not os.path.exists(D + "/" + who):
            for f in (who, who + ".pub"):
                if os.path.exists(D + "/" + f):
                    os.unlink(D + "/" + f)
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", who, "-f", D + "/" + who], check=True)
    if a.setup:
        # this machine's own copy of the source, for a third build
        shutil.rmtree(D + "/mac", ignore_errors=True)
        shutil.copytree(a.tree, D + "/mac")
        os.makedirs(D + "/mac/FILMA/BUILD", exist_ok=True)
    if a.known:
        shutil.copy(a.known, D + "/known_hosts")
    with open(D + "/ssh.config", "w") as f:
        for b in ("pi5", "pi4"):
            f.write("Host *.%s\n  User %s\n  HostName %s\n  Port %s\n" % ((b,) + address(b)))
        for who in ("owner", "a5", "a4"):
            f.write("Host %s.*\n  IdentityFile %s/%s\n" % (who, D, who))
        f.write("Host *\n  IdentitiesOnly yes\n  BatchMode yes\n  LogLevel ERROR\n  ConnectTimeout 20\n  ServerAliveInterval 15\n"
                "  UserKnownHostsFile %s/known_hosts\n  StrictHostKeyChecking %s\n" % (D, "yes" if a.known else "accept-new"))
    for name, text in (("ssh", 'exec %s -F "%s/ssh.config" "$@"' % (shutil.which("ssh"), D)), ("plain", "exec tr -d '\\r' | cut -f2-")):
        with open(D + "/bin/" + name, "w") as f:
            f.write("#!/bin/sh\n" + text + "\n")
        os.chmod(D + "/bin/" + name, 0o755)


def sh(line, stdin=None):
    """Runs a line in the work folder: what it printed, standard error with it."""
    env = dict(os.environ, PATH=D + "/bin:" + os.environ["PATH"])
    given = {"input": stdin.encode()} if stdin is not None else {"stdin": subprocess.DEVNULL}
    r = subprocess.run(["sh", "-c", line], cwd=D, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **given)
    return r.stdout.decode(errors="replace").replace("\r", "")


def owner(board, command, stdin=None):
    return sh("ssh owner.%s %s" % (board, shlex.quote(command)), stdin)


def total(board, name):
    m = re.match(r"[0-9a-f]{64}", owner(board, "sum " + name))
    return m.group(0) if m else None


def fetched(board, name):
    """A text file of a board, held to the board's own sum of it; None if it is not there."""
    want = total(board, name)
    if want is None:
        return None
    text = sh("ssh owner.%s 'cat %s' | plain" % (board, name))
    for t in (text, text[:-1]):  # `cut` ends the last line of a file that does not
        if sha(t) == want:
            return t
    die("%s on the %s did not come back whole" % (name, board))


def log(board):
    """The record's lines, each a list of its fields: 2 the key, 3 its role, 4 what was done, 5 to what, 6 from what."""
    return [l.split(" ") for l in sh("ssh owner.%s 'cat LOG.TXT' | plain" % board).splitlines() if len(l.split(" ")) > 8]


def answers(board, seconds):
    """Waits until a board answers its owner and knows the time, which it has to be told after each start."""
    end = time.time() + seconds
    while time.time() < end:
        said = owner(board, "now")
        if re.search(r'"unix_ms":\d', said):
            return True
        if '"uptime_ms":' in said:
            owner(board, "net time " + a.time)
        time.sleep(3)
    return False


# ---- what the film needs on the cards, and putting it back ----------------------------------------------------------
def save(state):
    with open(STATE, "w") as f:
        json.dump(state, f, indent=1)


def write(board, name, text):
    now = total(board, name)
    said = owner(board, "write %s --stdin %s" % ("--if-sha256 " + now if now else "--create", name), text)
    return total(board, name) == sha(text) or die("%s was not written on the %s: %s" % (name, board, said[:300]))


def setup():
    if os.path.exists(STATE):
        die("%s is there: a film was set up and not cleaned; run --clean first" % STATE)
    with open(a.tree + "/" + SRC, newline="") as f:
        source = f.read()
    if source.count(WAS) != 1 or source.count(GOOD_LINE) != 1:
        die("the source is not what the note and the bad change are about")
    for b in ("pi5", "pi4"):
        if not answers(b, 60):
            die("the %s does not answer its owner, or cannot be told the time" % b)
        for f in (SRC, "FILMA/BUILD.ARG"):
            with open(a.tree + "/" + f, "rb") as o:
                if total(b, f) != sha(o.read()):
                    die("%s on the %s is not the tree's" % (f, b))
        for f in (IMAGE, NOTEFILE, ROOTS):
            if total(b, f):
                die("the %s has %s already, and it is not this film's" % (b, f))
    if not total("pi4", "KERNEL8.IMG"):
        die("the Pi 4's card has no KERNEL8.IMG: there is nothing to come back to")
    save({"source": source, "kernel": total("pi4", "KERNEL8.IMG"), "lent": []})
    write("pi4", NOTEFILE, NOTE)
    if a.model5:
        write("pi5", NOTEFILE, NOTE)
        with open(a.roots5, newline="") as f:
            write("pi5", ROOTS, f.read())


def clean():
    if not os.path.exists(STATE):
        die("no %s: nothing to clean" % STATE)
    with open(STATE) as f:
        state = json.load(f)
    left = []
    for b in ("pi5", "pi4"):
        if not answers(b, 240):
            die("the %s does not answer" % b)
    for board, ident in state["lent"][::-1]:
        if "taken back" not in owner(board, "lend --no " + ident):
            left.append("a lent key on the " + board)
    for b in ("pi5", "pi4"):
        if total(b, SRC) != sha(state["source"]):
            write(b, SRC, state["source"])
        for f in (IMAGE, NOTEFILE, ROOTS):
            if total(b, f):
                owner(b, "remove " + f)
                if total(b, f):
                    left.append("%s on the %s" % (f, b))
    if total("pi4", "KERNEL8.IMG") != state["kernel"]:
        # the kernel the card had is in OLD, under the number of the line that replaced it
        for l in log("pi4")[::-1]:
            if l[4] == "kept" and l[7].isdigit() and total("pi4", "OLD/%08d.V" % int(l[7])) == state["kernel"]:
                owner("pi4", "install OLD/%08d.V %s" % (int(l[7]), state["kernel"]))
                break
        if total("pi4", "KERNEL8.IMG") != state["kernel"]:
            left.append("KERNEL8.IMG on the pi4")
    if left:
        print("film-a.py: NOT clean: " + "; ".join(left))
        return 1
    os.unlink(STATE)
    print("film-a.py: clean: every lent key taken back, the source and KERNEL8.IMG as they were")
    return 0


# ---- the screen -----------------------------------------------------------------------------------------------------
COLS, ROWS = shutil.get_terminal_size((132, 40))
claims, CLAIMS = [], 15


def wait(seconds):
    if not a.fast:
        time.sleep(seconds)


def out(text):
    os.write(1, text.replace("\n", "\r\n").encode())


def note(text):
    for line in textwrap.wrap(text, COLS - 3):
        out("\x1b[2m# " + line + "\x1b[0m\n")
    wait(1.8)


def run(line, hold=2.5):
    """Types a line and runs it: what it printed."""
    out("$ ")
    for ch in line:
        out(ch)
        wait(0.016)
    wait(0.5)
    out("\n")
    said = sh(line)
    out(said if said.endswith("\n") or not said else said + "\n")
    wait(hold)
    return said


def slide(lines, hold):
    """A page of text before or after the session, in the same terminal: nothing on it is a command's answer."""
    if a.fast:
        return
    out("\x1b[?25l\x1b[2J\x1b[H" + "\n" * ((ROWS - len(lines)) // 2))
    for kind, text in lines:
        out(" " * ((COLS - len(text)) // 2) + {"t": "\x1b[1m", "d": "\x1b[2m", "n": ""}[kind] + text + "\x1b[0m\n")
        wait(0.25 if text else 0)
    wait(hold)
    out("\x1b[2J\x1b[H\x1b[?25h")


def claim(what, ok, shown=""):
    claims.append((what, bool(ok), str(shown)))


# ---- the film -------------------------------------------------------------------------------------------------------
def lend(what, name, board, state):
    said = run("ssh owner.%s 'lend --stdin' < %s.token" % (board, name), 1.5)
    m = re.search(r"is lent \d; id ([0-9a-f]{64})", said)
    claim(what, m, said)
    if m:
        state["lent"].append([board, m.group(1)])
        save(state)


def builds():
    """Both boards build at the same time; answers each image's SHA-256. A board answers nobody while it compiles."""
    begun, number = time.time(), {}
    for who, b in (("a4", "pi4"), ("a5", "pi5")):
        said = run("ssh %s.%s 'start --memory 2G cancho build @FILMA/BUILD.ARG' | jq -c '.data | {program,line,role,state}'" % (who, b), 1)
        m = re.search(r'"program":(\d+)', said)
        number[who, b] = int(m.group(1)) if m else die("the build did not start on the %s: %s" % (b, said[:300]))
    note("Each board now compiles its own operating system, and answers nobody until it has. (The wait is cut here.)")
    took = {}
    while len(took) < 2 and time.time() - begun < 5400:
        for (who, b), n in number.items():
            if b not in took:
                m = re.search(r'"program":%d,.*?"state":"(\w+)".*?"for_ms":(\d+)' % n, sh("ssh %s.%s programs" % (who, b)))
                if m and m.group(1) == "ended":
                    took[b] = time.time() - begun
                elif m and m.group(1) == "failed":
                    die("the build failed on the %s: %s" % (b, sh("ssh %s.%s 'said %d'" % (who, b, n))[-600:]))
        time.sleep(5)
    if len(took) < 2:
        die("a build did not end in an hour and a half")
    note("The Pi 4 took %d min %02d s and the Pi 5 %d min %02d s." % (divmod(int(took["pi4"]), 60) + divmod(int(took["pi5"]), 60)))
    return sums(IMAGE)


def sums(image):
    return [re.match(r"[0-9a-f]{64}", run("ssh %s 'sum %s'" % (w, image), 2)) for w in ("a4.pi4", "a5.pi5")]


def mac(text):
    """This machine's build of the same source: its SHA-256."""
    with open(D + "/mac/" + SRC, "w", newline="") as f:
        f.write(text)
    said = run("(cd mac && cancho build $(cat FILMA/BUILD.ARG) > /dev/null && shasum -a 256 %s)" % IMAGE, 3)
    return said[:64]


def steps(lines):
    return [l[4] for l in lines if l[4] in ("try", "trying", "kept", "back")]


def tried(image, digest, ending):
    """A4 asks, A5 answers, A4's line runs: the board starts the new kernel. Answers what was said at each step."""
    line = "ssh a4.pi4 'try %s %s'" % (image, digest)
    asked = run(line, 2)
    number = re.search(r"asked: (\d+)\.", asked)
    if not number:
        die("the try was not an ask: " + asked[:300])
    own = run("ssh a4.pi4 'yes %s'" % number.group(1), 2)
    waits = run("ssh a5.pi4 asks | sed -f names.sed", 3)
    note("A5 was lent the answer, and compares what is asked with what its own board built:")
    mine = run("ssh a5.pi5 'sum %s'" % image, 2)
    same = digest in waits and mine.startswith(digest)
    note("The same. Yes." if same else "Not the same. No.")
    yes = run("ssh a5.pi4 '%s %s'" % ("yes" if same else "no", number.group(1)), 2)
    before = len(log("pi4"))
    said = run(line, 2)
    if "TRY8.IMG is " not in said:
        return asked, own, False, yes + said, []
    note("The Pi 4 restarts, and its kept kernel starts the new one, once. (The wait is cut here.)")
    end, ended = time.time() + 1500, []
    while time.time() < end:
        time.sleep(4)
        ended = [l[4] for l in log("pi4")[before:] if l[4] in ("kept", "back")]
        if ended:
            break
    if ended != [ending]:
        die("the try did not end as it should: %s. (--clean puts the kernel back)" % (ended or "nothing in the record"))
    if not answers("pi4", 120):
        die("the Pi 4 did not come back")
    return asked, own, same, yes + said, log("pi4")[before:]


def show():
    if not os.path.exists(STATE):
        die("the cards are not set up for the film: --setup")
    with open(STATE) as f:
        state = json.load(f)
    first = len(log("pi4"))
    key = {w: named(open("%s/%s.pub" % (D, w)).read()) for w in ("owner", "a5", "a4")}
    with open(D + "/names.sed", "w") as f:
        f.write("".join("s/%s/%s/g\n" % (k, w) for w, k in key.items()))
    with open(D + "/before.cho", "w", newline="") as f:
        f.write(state["source"])
    now = max(int(re.search(r'"unix_ms":(\d+)', owner(b, "now")).group(1)) for b in ("pi5", "pi4"))
    until = now + 8 * 3600 * 1000

    slide([("t", "c a n c h o - o s"), ("n", ""), ("n", "an operating system built for agents"), ("n", ""),
           ("d", "recorded on a Raspberry Pi 5 and a Raspberry Pi 4, over SSH" if a.board else "two kernels, called Pi 5 and Pi 4 here, recorded in QEMU")], 5)
    slide([("t", "An agent changes the operating system it runs on."), ("n", ""),
           ("n", "Two boards build the change. Another agent says yes to the bytes."), ("n", "If the new kernel does not come up, the old one comes back."), ("n", ""),
           ("d", "A4, an agent on the Pi 4: %s, on a Mac        A5, an agent on the Pi 5: %s, hosted" % (MNAME, MNAME5) if a.model5 else
            "A4, an agent on the Pi 4        A5, an agent on the Pi 5")], 8)

    note("The owner lends A4, for eight hours: read the kernel's source, write one file of it, write what a build makes, reach the model.")
    to = "token --op append --to \"$(cat %s.pub)\" --scope '*' --until %d --seed-in "
    end = " < owner | jq -r 'select(.token).token' > %s.token"
    run(to % ("a4", until) + "'16:FILMA/*' '17:%s' '17:FILMA/BUILD/*' '29:%s:%s'" % (SRC, MODEL, MPORT) + end % "a4", 1)
    lend("the Pi 4 took the owner's token for A4", "a4", "pi4", state)
    note("A5 may build the same on the Pi 5. On the Pi 4 it may read that one file, and answer who asks to install from one folder (26).")
    reach = " '29:%s:443'" % URL5.split("/")[2] if a.model5 else ""
    run(to % ("a5", until) + "'16:FILMA/*' '17:%s' '17:FILMA/BUILD/*'" % SRC + reach + end % "a5", 1)
    lend("the Pi 5 took the owner's token for A5", "a5", "pi5", state)
    run(to % ("a5", until) + "'16:%s' '26:FILMA/BUILD/*'" % SRC + end % "a5-answers", 1)
    lend("the Pi 4 took the owner's token for A5's answers", "a5-answers", "pi4", state)

    note("The work order:")
    run("ssh a4.pi4 'cat %s'" % NOTEFILE, 5)
    run("ssh a4.pi4 about", 2)
    note("A4's model is %s. Each line is something it asked the board for:" % MNAME)
    run("ssh a4.pi4 'agent --write --format text %s %s %s Do the work order in %s.' | cut -c1-240" % (MODEL, MPORT, MNAME, NOTEFILE), 4)
    note("What it changed, compared by this Mac:")
    run("ssh a5.pi4 'cat %s' | plain > changed.cho; diff before.cho changed.cho" % SRC, 5)
    changed = fetched("pi4", SRC) or ""
    good = changed == state["source"].replace(WAS, WILL)
    claim("A4's model changed the words it was told to, and nothing else of the file", good)
    if not good:
        note("This take stops here: what comes next needs that change.")
        return

    if a.model5:
        note("The Pi 5 has the same work order. A5's model is %s, another company's, and it is not shown what A4 did:" % MNAME5)
        run("ssh a5.pi5 'agent --write --format text %s --roots %s --key-in %s Do the work order in %s.' < model5.key | cut -c1-240" % (URL5, ROOTS, MNAME5, NOTEFILE), 4)
        note("What it changed:")
        run("ssh a5.pi5 'cat %s' | plain > changed5.cho; diff before.cho changed5.cho" % SRC, 5)
        claim("A5's model, given the order and not A4's answer, made the same file", total("pi5", SRC) == sha(changed))
        if not claims[-1][1]:
            note("This take stops here: the two models did not make the same file.")
            return
    else:
        note("A5 reads that file with its own key, puts it in the Pi 5's copy of the source:")
        run("ssh a5.pi5 'write --if-sha256 %s --stdin %s' < changed.cho | jq -c '.data | {path,changed,bytes}'" % (sha(state["source"]), SRC), 2)
        claim("the Pi 5 has the same file", total("pi5", SRC) == sha(changed))
    if a.good:
        note("(A short run: the image of that source was built by the Mac's compiler before it, and is on both cards.)")
    first_image = a.good or IMAGE
    four, five = sums(a.good) if a.good else builds()
    digest = four.group(0) if four else "none"
    note("And this Mac, from the same source:")
    third = mac(changed)
    claim("the image on the Pi 4, the one on the Pi 5 and the Mac's build are the same bytes", four and five and digest == five.group(0) == third, (digest, third))

    if not claims[-1][1]:
        note("This take stops here: what comes next needs that image.")
        return

    note("A4 asks its board to try that kernel. It cannot decide it, nor say yes to itself:")
    kept = total("pi4", "KERNEL8.IMG")
    asked, own, same, said, lines = tried(first_image, digest, "kept")
    claim("A4's `try` was an ask, and A4 could not answer it", "asked:" in asked and "this key is an agent's" in own, own)
    claim("A5 said yes to the hash its own board built", same and "TRY8.IMG is " + first_image in said, said)
    if not claims[-1][1]:
        note("This take stops here: nothing was tried.")
        return
    about = run("ssh a4.pi4 about; ssh owner.pi4 'sum KERNEL8.IMG'", 5)
    claim("the kernel tried came up and is the kept one", total("pi4", "KERNEL8.IMG") == digest and steps(lines) == ["try", "trying", "kept"], steps(lines))
    claim("the Pi 4 says the new words", WILL in about, about)
    note("A5 can do nothing else there:")
    said = run("ssh a5.pi4 'cat KEYS.TXT'", 4)
    claim("A5 may not read KEYS.TXT on the Pi 4", any(l[2:6] == [key["a5"], "agent", "refused-read", "KEYS.TXT"] for l in log("pi4")[first:]), said)

    note("Now a mistake, made on purpose: one read past the end of a table, in the same answer. This kernel starts, and faults when asked.")
    bad = changed.replace(GOOD_LINE, BAD_LINE) if not a.bad else state["source"].replace(GOOD_LINE, BAD_LINE)
    with open(D + "/bad.cho", "w", newline="") as f:
        f.write(bad)
    run("diff %s.cho bad.cho" % ("before" if a.bad else "changed"), 4)
    if a.bad:
        note("(Its image was built by the Mac's compiler before this run, and is on both cards.)")
        image, four = a.bad, re.match(r"[0-9a-f]{64}", run("ssh a4.pi4 'sum %s'" % a.bad, 2))
    else:
        for who, b in (("a4", "pi4"), ("a5", "pi5")):
            run("ssh %s.%s 'write --if-sha256 %s --stdin %s' < bad.cho | jq -c '.data | {path,changed,bytes}'" % (who, b, sha(changed), SRC), 1)
        image, (four, five) = IMAGE, builds()
        claim("both boards built the bad change to the same bytes", four and five and four.group(0) == five.group(0))
    worse = four.group(0) if four else "none"
    note("Two builds that agree say what source an image is from. They do not say that it is good, and A5 says yes:")
    _, _, same, said, lines = tried(image, worse, "back")
    claim("the bad kernel was started once, and the kept one came back by itself", same and steps(lines) == ["try", "trying", "back"], steps(lines))
    run("ssh a4.pi4 about; ssh owner.pi4 'sum KERNEL8.IMG'", 3)
    claim("KERNEL8.IMG is still the good one", total("pi4", "KERNEL8.IMG") == digest != kept)
    note("The Pi 4's record of it, which no agent can write:")
    run("ssh owner.pi4 'cat LOG.TXT' | plain | awk '$1 > %d && $5 ~ /^(write|yes|try|trying|kept|back)$/' | cut -d' ' -f1,3-6 | sed -f names.sed" % first, 10)
    wrote = {l[5] for l in log("pi4")[first:] if l[2] == key["a4"] and l[4] in ("write", "copy", "put", "remove", "rename", "append", "mkdir")}
    claim("A4 wrote the one source file and what the build made, and nothing else", wrote <= {SRC, IMAGE} and SRC in wrote, wrote)
    with open(D + "/log.txt", "w") as f:
        f.write(sh("ssh owner.pi4 'cat LOG.TXT' | plain"))
    if not all(ok for _, ok, _ in claims):
        note("This take stops here: not everything it shows held.")
        return
    slide([("t", "The kernel was changed, built and approved on the boards."), ("n", ""),
           ("n", "Two builds agreed on every byte, and one agent answered another."), ("n", "The bad kernel ran once. The old one came back."), ("n", ""),
           ("t", "cancho-os"), ("d", "what changes it is lent, recorded, and put back"), ("n", ""),
           ("d", "run it yourself: ./demo-a.sh    github.com/alpibrusl/cancho-os")], 8)


folder()
bad = 0
if a.setup:
    setup()
if a.setup or not a.clean:
    show()
    want = CLAIMS - (1 if a.bad else 0)
    for what, ok, shown in claims:
        print(("ok    " if ok else "FAILS ") + what + ("" if ok else ": " + shown[-700:]))
    bad = len(claims) != want or not all(ok for _, ok, _ in claims)
    print("film A: " + ("as designed" if not bad else "NOT as designed (%d claims of %d)" % (len(claims), want)))
if a.clean:
    bad = clean() or bad
sys.exit(1 if bad else 0)
