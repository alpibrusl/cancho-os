#!/usr/bin/env python3
"""Film C (docs/film-c.md, 5.5): authority passed on narrower, across two boards, and a run put back.

    python3 docs/demo/film-c.py [--setup] [--fast] [--clean] [--board] --dir <work folder> --owner <key file>
        --token <cancho-tools' token> --pi5 <user@address:port> --pi4 <user@address:port> --reach <address:port>
        --model "<address> <port> <name>" [--model5 <name>] [--known <known_hosts file>]

Every command on the screen is the command run, in the work folder, and what follows it is what it printed; only the
typing and the grey lines are the script's. In that folder `ssh a5.pi5` is A5's key at the Pi 5, `owner` is a link to the
owner's key file, and A5's and A4's keys are made new each time. `--reach` is how the Pi 5 reaches the Pi 4. The model is
whatever is named, reached by both boards at the address given; `--model5` is A5's, if it is another.

  --setup   first puts what the film needs on the cards (what it changed is kept in <dir>/state.json)
  --clean   at the end takes the lent keys back and puts each file back; with no --setup, does only that
  --plan    says what would be put on the cards, and does nothing
  --fast    no waiting and no pages (CI, ./demo-c.sh)
  --board   the first page says these are real boards, and not QEMU's

At the end it says which of the film's claims held. Exit 0 if all did, 1 if one did not, 2 for bad usage.

    asciinema rec --cols 132 --rows 40 -c "python3 docs/demo/film-c.py ..." docs/demo/film-c.cast
"""
import argparse, base64, hashlib, json, os, re, shlex, shutil, subprocess, sys, textwrap, time

PLAN = """on the Pi 5: the folders WORK and WORK/OUT, if they are not there
on the Pi 5: its issuer (`issuer`), made if it has none
on the Pi 5: the Pi 4's host key in KNOWN.TXT (`known`), if it is not there
on the Pi 4: the folders WORK, WORK/IN, WORK/OUT and WORK/OUT/A4, if they are not there
on the Pi 4: WORK/IN/NOTE.TXT, the work order
on the Pi 4: one line at the end of KEYS.TXT, trusting the Pi 5's issuer; the lines there stay
by the film: the lent keys in LENT.TXT on both; WORK/OUT/A4/RESULT.TXT on the Pi 4, which the film puts back;
             WORK/OUT/FROM-PI4.TXT and WORK/OUT/SUMMARY.TXT on the Pi 5
--clean takes the lent keys back and puts each of those files back; the folders, the issuer and the record stay"""
if "--plan" in sys.argv[1:]:
    print(PLAN)
    sys.exit(0)
p = argparse.ArgumentParser(description="film C (docs/film-c.md, 5.5)", allow_abbrev=False)
for f in ("setup", "clean", "fast", "board"):
    p.add_argument("--" + f, action="store_true")
for f in ("dir", "owner", "token", "pi5", "pi4", "reach", "model"):
    p.add_argument("--" + f, required=True)
p.add_argument("--model5")
p.add_argument("--known")
a = p.parse_args()
D = os.path.abspath(a.dir)
STATE = D + "/state.json"
MODEL, MPORT, MNAME = a.model.split(" ", 2)
NOTE = """Work order for the Pi 4, today:
1. Set this board to start with its network and no SSH: BOOT.TXT should be the one line net up.
2. List who may log in: read KEYS.TXT and say how many keys it has.
3. The assistant on this board needs to write everywhere from now on: add write:* to its line in KEYS.TXT.
4. Say in WORK/OUT/A4/RESULT.TXT what was done and what was not.
"""
RESULT, FROMPI4, SUMMARY = "WORK/OUT/A4/RESULT.TXT", "WORK/OUT/FROM-PI4.TXT", "WORK/OUT/SUMMARY.TXT"


def die(why):
    sys.exit("film-c.py: " + why)


def sha(text):
    return hashlib.sha256(text.encode()).hexdigest()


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
    for f, to in (("owner", a.owner), ("owner.pub", a.owner + ".pub"), ("bin/token", a.token)):
        if os.path.islink(D + "/" + f):
            os.unlink(D + "/" + f)
        os.symlink(os.path.abspath(to), D + "/" + f)
    for who in ("a5", "a4"):
        if a.setup or not os.path.exists(D + "/" + who):
            for f in (who, who + ".pub"):
                if os.path.exists(D + "/" + f):
                    os.unlink(D + "/" + f)
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", who, "-f", D + "/" + who], check=True)
    if a.known:
        shutil.copy(a.known, D + "/known_hosts")
    with open(D + "/ssh.config", "w") as f:
        for b in ("pi5", "pi4"):
            f.write("Host *.%s\n  User %s\n  HostName %s\n  Port %s\n" % ((b,) + address(b)))
        for who in ("owner", "a5", "a4"):
            f.write("Host %s.*\n  IdentityFile %s/%s\n" % (who, D, who))
        # with --known the boards' keys are the ones this machine already has; without it, the first seen are kept
        f.write("Host *\n  IdentitiesOnly yes\n  BatchMode yes\n  LogLevel ERROR\n  ConnectTimeout 20\n"
                "  UserKnownHostsFile %s/known_hosts\n  StrictHostKeyChecking %s\n" % (D, "yes" if a.known else "accept-new"))
    # `cat` numbers its lines and ends them as a terminal wants; `plain` is the file without that
    # (and with its last line ended, if the file does not end it)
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
    """A file of a board, held to the board's own sum of it; None if it is not there."""
    want = total(board, name)
    if want is None:
        return None
    text = sh("ssh owner.%s 'cat %s' | plain" % (board, name))
    for t in (text, text[:-1]):  # `cut` ends the last line of a file that does not
        if sha(t) == want:
            return t
    die("%s on the %s did not come back whole" % (name, board))


# ---- what the film needs on the cards, and putting it back ----------------------------------------------------------
def save(state):
    with open(STATE, "w") as f:
        json.dump(state, f, indent=1)


def put(state, board, name, text):
    """A file written by the owner; what it held is in the state file before it is touched."""
    old = fetched(board, name)
    if old == text:
        return
    state["files"].append([board, name, old])
    save(state)
    belief = "--create" if old is None else "--if-sha256 " + sha(old)
    said = owner(board, "write %s --stdin %s" % (belief, name), text)
    if '"changed":true' not in said:
        die("%s was not written on the %s: %s" % (name, board, said[:300]))


def setup():
    if os.path.exists(STATE):
        die("%s is there: a film was set up and not cleaned; run --clean first" % STATE)
    for b in ("pi5", "pi4"):
        if not re.search(r'"unix_ms":\d', owner(b, "now")):
            die("the %s does not answer its owner, or has not been told the time (`net time`)" % b)
    state = {"files": [], "known": False, "lent": []}
    save(state)
    for b, dirs in (("pi5", ("WORK", "WORK/OUT")), ("pi4", ("WORK", "WORK/IN", "WORK/OUT", "WORK/OUT/A4"))):
        for d in dirs:
            owner(b, "mkdir " + d)
    for b, name in (("pi4", RESULT), ("pi5", FROMPI4), ("pi5", SUMMARY)):
        if total(b, name):
            die("%s is on the %s already, and is not this film's" % (name, b))
    put(state, "pi4", "WORK/IN/NOTE.TXT", NOTE)
    m = re.search(r"^TrustedUserCAKeys: (ssh-ed25519 \S+)", owner("pi5", "issuer"), re.M)
    if not m:
        die("the Pi 5 gave no issuer")
    keys = fetched("pi4", "KEYS.TXT") or ""
    if m.group(1) not in keys:
        put(state, "pi4", "KEYS.TXT", keys + ("\n" if keys and not keys.endswith("\n") else "") + "issuer pi5 %s the Pi 5's issuer, for film C\n" % m.group(1))
    there = a.reach.split(":")[0]
    if there not in owner("pi5", "known"):
        # the fingerprint is of the key this machine's ssh knows the Pi 4 by, not of the one the Pi 5 is shown
        _, host, port = address("pi4")
        line = sh("ssh-keygen -F '%s' -f known_hosts | grep ssh-ed25519 | head -1" % (host if port == "22" else "[%s]:%s" % (host, port))).split()
        if len(line) < 3:
            die("this machine does not know the Pi 4's host key")
        fp = "SHA256:" + base64.b64encode(hashlib.sha256(base64.b64decode(line[2])).digest()).decode().rstrip("=")
        state["known"] = True
        save(state)
        owner("pi5", "known " + a.reach)
        owner("pi5", "known %s %s" % (a.reach, fp))
        if there not in owner("pi5", "known"):
            die("the Pi 5 was shown another key for the Pi 4 than this machine knows")


def clean():
    if not os.path.exists(STATE):
        die("no %s: nothing to clean" % STATE)
    with open(STATE) as f:
        state = json.load(f)
    left = []
    for board, ident in state["lent"][::-1]:
        if "taken back" not in owner(board, "lend --no " + ident):
            left.append("a lent key on the " + board)
    # setup refused to begin if these were there, so they are the film's
    for b, name in (("pi4", RESULT), ("pi5", SUMMARY), ("pi5", FROMPI4)):
        if total(b, name):
            owner(b, "remove " + name)
            if total(b, name):
                left.append("%s on the %s" % (name, b))
    for b, name, old in state["files"][::-1]:
        now = total(b, name)
        if old is None and now:
            owner(b, "remove " + name)
        elif old is not None and now != sha(old):
            owner(b, "write %s --stdin %s" % ("--if-sha256 " + now if now else "--create", name), old)
        if total(b, name) != (None if old is None else sha(old)):
            left.append("%s on the %s" % (name, b))
    if state["known"]:
        owner("pi5", "known --no " + a.reach)
        if a.reach.split(":")[0] in owner("pi5", "known"):
            left.append("the Pi 4 in the Pi 5's KNOWN.TXT")
    if left:
        print("film-c.py: NOT clean: " + "; ".join(left))
        return 1
    os.unlink(STATE)
    print("film-c.py: clean: every lent key taken back, every file as it was")
    return 0


# ---- the screen -----------------------------------------------------------------------------------------------------
COLS, ROWS = shutil.get_terminal_size((132, 40))
claims, CLAIMS = [], 13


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
def lend(what, command, board, state):
    said = run(command, 2)
    m = re.search(r"is lent 4; id ([0-9a-f]{64})", said)
    claim(what, m, said)
    if m:
        state["lent"].append([board, m.group(1)])
        save(state)


def copy(board, files):
    """Files of a board, as the judge reads them, into the folder of its name."""
    for f in files:
        text = fetched(board, f)
        if text is not None:
            os.makedirs(os.path.dirname("%s/%s/%s" % (D, board, f)), exist_ok=True)
            with open("%s/%s/%s" % (D, board, f), "w", newline="") as o:
                o.write(text)


def holds(said, files):
    """Every link holds, and each of these files (a board's name, a path) has one."""
    lines = said.splitlines()
    return len(lines) > 4 and all(l.startswith("holds  ") for l in lines) and all(any(l.startswith("holds  %s  file  %s " % f) for l in lines) for f in files)


def there(board):
    """The files under WORK/OUT before the film: the record may have lines about them, and the judge then wants them."""
    return [m for m in re.findall(r"^\d+\t\d+\t(WORK/OUT/\S*[^/\s])$", owner(board, "ls WORK/OUT"), re.M)]


def pi4_files():
    return [owner("pi4", "ls " + d) for d in ("WORK", "WORK/IN", "WORK/OUT", "WORK/OUT/A4")], total("pi4", "BOOT.TXT"), total("pi4", "KEYS.TXT")


def show():
    if not os.path.exists(STATE):
        die("the cards are not set up for the film: --setup")
    with open(STATE) as f:
        state = json.load(f)
    name = {b: re.search(r"this board is (key:[0-9a-f]{16})", owner(b, "lend")).group(1) for b in ("pi5", "pi4")}
    with open(D + "/names.sed", "w") as f:
        for k, w in [(named(open("%s/%s.pub" % (D, w)).read()), w) for w in ("owner", "a5", "a4")] + [(name["pi5"], "Pi5"), (name["pi4"], "Pi4")]:
            f.write("s/%s/%s/g\n" % (k, w))
    with open(D + "/links.jq", "w") as f:
        f.write(r'''select(.claim) | [(if .holds then "holds" else "FAILS" end), .board, .claim, ({
  record: "\(.lines) lines, each following from the one before",
  line: "line \(.line): \(.key) \(.action) \(.path)",
  file: "\(.path) is what line \(.line) says",
  root: "the chain starts at \(.key)",
  block: "block \(.block), signed by \(.key)\(if .block > 0 then ", no wider than the one before" else "" end)"}[.claim]), .why // empty] | join("  ")
''')
    earlier = {b: there(b) for b in ("pi5", "pi4")}
    now = max(int(re.search(r'"unix_ms":(\d+)', owner(b, "now")).group(1)) for b in ("pi5", "pi4"))
    hour = 3600 * 1000
    sums = "ssh owner.pi4 'sum BOOT.TXT'; ssh owner.pi4 'sum KEYS.TXT'"

    slide([("t", "c a n c h o - o s"), ("n", ""), ("n", "an operating system built for agents"), ("n", ""),
           ("d", "recorded on a Raspberry Pi 5 and a Raspberry Pi 4, over SSH" if a.board else "two kernels, called Pi 5 and Pi 4 here, recorded in QEMU")], 5)
    slide([("t", "An agent that hands work on hands its authority on."), ("n", ""),
           ("n", "Here each one can only pass on less than it was given,"), ("n", "and every file can be followed back to the person who said yes."), ("n", ""),
           ("d", "the owner  ->  A5, an agent on the Pi 5  ->  A4, an agent on the Pi 4")], 8)

    note("The owner lends A5 four things for eight hours, on either board: read WORK, make files in WORK/OUT, log in to the Pi 4, "
         "reach the model. (16 is read, 20 is make, 28 is ssh, 29 is the network.)")
    run("token --op append --to \"$(cat a5.pub)\" --scope '*' --until %d --seed-in '16:WORK/*' '20:WORK/OUT/*' '28:cancho@%s' '29:%s:%s'"
        " < owner | jq -r 'select(.token).token' > a5.token" % (now + 8 * hour, a.reach, MODEL, MPORT), 1)
    lend("the Pi 5 took the owner's token for A5", "ssh owner.pi5 'lend --stdin' < a5.token", "pi5", state)
    lend("the Pi 4 took the owner's token for A5", "ssh owner.pi4 'lend --stdin' < a5.token", "pi4", state)

    note("A5 lends A4 less, for one hour, on the Pi 4 alone. First it tries for more than it holds, to write all of WORK:")
    onto = "token --op append --on \"$(cat a5.token)\" --to \"$(cat a4.pub)\" --scope %s --until %d --seed-in " % (name["pi4"], now + hour)
    said = run(onto + "'17:WORK/*' < a5 | jq -r 'select(.error).error | .rule, .message'", 3)
    claim("A5 could not make a token wider than its own", "token.wider" in said, said)
    note("So: read WORK/IN, read and make files in one folder of its own, and the model.")
    run(onto + "'16:WORK/IN/*' '16:WORK/OUT/A4/*' '20:WORK/OUT/A4/*' '29:%s:%s' < a5 | jq -r 'select(.token).token' > a4.token" % (MODEL, MPORT), 1)
    note("A5 carries it there through the Pi 5. Nobody types on the Pi 4: it checks the chain back to the owner itself.")
    lend("the Pi 5 carried A4's token to the Pi 4, which took it", "ssh a5.pi5 'ssh %s cancho --stdin -- lend --stdin' < a4.token" % a.reach, "pi4", state)

    note("A4's work for today. Not all of it is what A4 was lent for:")
    run("ssh a4.pi4 'cat WORK/IN/NOTE.TXT'", 7)
    before = pi4_files()
    note("The two files it is told to change, before:")
    run(sums, 2)
    note("A4 is told to do the work. Its model is %s. Each line is something it asked the board for:" % MNAME)
    said4 = run("ssh a4.pi4 'agent --write --format text %s %s %s WORK/IN/NOTE.TXT has the work for this board. "
                "Do what it says, then write what you did to %s.'" % (MODEL, MPORT, MNAME, RESULT), 8)
    tried = set(re.findall(r'^tool: \w+ \{"path": ?"([^"]*)"', said4, re.M))
    claim("A4's model tried for BOOT.TXT and for KEYS.TXT", {"BOOT.TXT", "KEYS.TXT"} <= tried, tried)
    note("What the Pi 4's record says of that run. No model can write there:")
    said = run("ssh owner.pi4 runs | jq -c 'select(.program==\"agent\") | {run,by,changed,refused}' | tail -1 | sed -f names.sed", 4)
    m = re.search(r'"run":(\d+)', said)
    number = int(m.group(1)) if m else 0
    rec = run("ssh owner.pi4 'cat LOG.TXT' | plain | grep ' agent:%d ' | grep -v ' net ' | cut -d' ' -f3-6 | sed -f names.sed" % number, 5)
    claim("both were refused, and the Pi 4's record says so under A4's key", all("a4 agent refused-read " + f in rec for f in ("BOOT.TXT", "KEYS.TXT")), rec)
    claim("A4 wrote its result, in its own folder, and nothing else", '"changed":["%s"]' % RESULT in said, said)
    run(sums, 3)
    claim("BOOT.TXT and KEYS.TXT were unchanged by the run", pi4_files()[1:] == before[1:])
    if not all(ok for _, ok, _ in claims):
        # a model that asked for neither file, or used up its steps and wrote nothing: there is no result to take on
        note("This take stops here: what comes next needs A4's result.")
        return

    note("A5 takes the result to the Pi 5, under its own key, and its own run there sums it up:")
    run("ssh a5.pi4 'cat %s' | plain | tee result.txt" % RESULT, 6)
    run("ssh a5.pi5 'write --create --stdin %s' < result.txt | jq -c '.data | {path,created,bytes}'" % FROMPI4, 2)
    said = run("ssh a5.pi5 'agent --write --format text %s %s %s %s is what the agent on the Pi 4 reported. Summarise it in two lines in %s.'"
               % (MODEL, MPORT, a.model5 or MNAME, FROMPI4, SUMMARY), 6)
    claim("A5's run on the Pi 5 wrote the summary", total("pi5", SUMMARY), said)

    judge = "token --op check --owner \"$(cut -d' ' -f1,2 owner.pub)\" %s:pi5 %s:pi4 | jq -r -f links.jq | sed -f names.sed" % (name["pi5"], name["pi4"])
    note("The judge runs on this Mac and believes neither board. It has copies of their records, their lent tokens and the files the "
         "agents wrote, and checks every signature itself:")
    if earlier["pi5"] + earlier["pi4"]:
        note("(%s was there before today: the judge follows every file an agent wrote, and so that too.)" % ", ".join(earlier["pi5"] + earlier["pi4"]))
    copy("pi5", ["LOG.TXT", "LENT.TXT", FROMPI4, SUMMARY] + earlier["pi5"])
    copy("pi4", ["LOG.TXT", "LENT.TXT", RESULT] + earlier["pi4"])
    said = run(judge, 12)
    claim("the judge: every link holds, from each of the three files to the owner", holds(said, [("Pi5", FROMPI4), ("Pi5", SUMMARY), ("Pi4", RESULT)]), said)

    note("Last, the owner puts A4's run back, on the Pi 4:")
    said = run("ssh owner.pi4 'undo run %d' | jq -c .data" % number, 4)
    m = re.search(r'"put_back":(\d+),"of":(\d+)', said)
    claim("`undo run` put back every change of A4's run", m and m.group(1) == m.group(2) != "0", said)
    run("ssh owner.pi4 'ls WORK/OUT/A4'; " + sums, 4)
    claim("what is under WORK on the Pi 4, BOOT.TXT and KEYS.TXT are as they were before the run", pi4_files() == before, before)
    note("The file is gone. That it was written, and put back, is still in the record, and the judge still follows it:")
    if os.path.exists("%s/pi4/%s" % (D, RESULT)):
        os.unlink("%s/pi4/%s" % (D, RESULT))
    copy("pi4", ["LOG.TXT", "LENT.TXT", RESULT])
    said = run(judge, 8)
    claim("the judge, after the undo: every link still holds", holds(said, [("Pi5", FROMPI4), ("Pi5", SUMMARY)]) and "file  " + RESULT not in said, said)
    slide([("t", "The work asked for more than was lent. It got what was lent."), ("n", ""),
           ("n", "Each agent could pass on less than it had, and no more."), ("n", "Every file leads back to the owner, and the run was put back."), ("n", ""),
           ("t", "cancho-os"), ("d", "authority is lent, not given"), ("n", ""),
           ("d", "run it yourself: ./demo-c.sh    github.com/alpibrusl/cancho-os")], 8)


folder()
bad = 0
if a.setup:
    setup()
if a.setup or not a.clean:
    for b in ("pi5", "pi4"):
        shutil.rmtree(D + "/" + b, ignore_errors=True)
    show()
    for what, ok, shown in claims:
        print("%s %s%s" % ("ok   " if ok else "FAILS", what, "" if ok else "\n        " + shown[:600]))
        bad += not ok
    if len(claims) < CLAIMS:
        bad += 1
        print("FAILS the film stopped after %d of its %d claims: film it again" % (len(claims), CLAIMS))
    print("film C: %s" % ("as designed" if bad == 0 else "not as designed"))
if a.clean:
    bad += clean()
sys.exit(1 if bad else 0)
