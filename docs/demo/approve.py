#!/usr/bin/env python3
"""Demonstration 2 of docs/agentic-os.md (#120) with no person in it: an agent brings a tool, another agent says yes
to what it may touch, and a wider version is refused. docs/lending.md, section 5; docs/demo-approve.md.

    python3 docs/demo/approve.py [--fast] [--board] --tools <dir> --digits <v1> <v2>
        --key builder=<file> --key checker=<file> --key wide=<file> --key owner=<file> -- <ssh options and host>

`<dir>` holds v1/ and v2/, each a SHOW.ELF and its SHOW.ROW (./demo2-agents.sh makes them); `--digits` are the first
sixteen digits of each version's approval (tests/approval.py). Every command shown is the command run, on this
machine, and what follows it is what it printed: only the typing is scripted. A command is shown as run by `builder`,
`checker`, `wide` or `owner`, the key it is run with; the ssh options after `--` and the key's file are not shown.
Pages of text come before and after the session; `--fast` leaves them and the waiting out (./demo2-agents.sh, CI).
`--board` makes the first page say the session is a real Pi 4's, and not QEMU's.

    asciinema rec --cols 100 --rows 34 -c "python3 docs/demo/approve.py ..." docs/demo/approve.cast
"""
import os, shutil, subprocess, sys, textwrap, time

args = sys.argv[1:]
fast = "--fast" in args
if fast:
    args.remove("--fast")
board = "--board" in args
if board:
    args.remove("--board")
cut = args.index("--")
opts, ssh = args[:cut], args[cut + 1:]
tools = opts[opts.index("--tools") + 1]
d1, d2 = opts[opts.index("--digits") + 1], opts[opts.index("--digits") + 2]
keys = dict(opts[i + 1].split("=", 1) for i, o in enumerate(opts) if o == "--key")
here = os.path.dirname(os.path.abspath(__file__))


def wait(seconds):
    if not fast:
        time.sleep(seconds)


def out(text):
    os.write(1, text.replace("\n", "\r\n").encode())


COLS, ROWS = shutil.get_terminal_size((100, 34))


# One colour a key, so that who acts can be seen at a glance; the notes are grey, the answers plain.
HUE = {"builder": "33", "checker": "32", "wide": "35", "owner": "36"}


def paint(who):
    return "\x1b[1;%sm%s\x1b[0m" % (HUE[who], who)


def note(text):
    for line in textwrap.wrap(text, COLS - 3):
        out("\x1b[90m# " + line + "\x1b[0m\n")
    wait(1.6)


def part(title):
    """A new part of the session: the screen cleared, and its name over a rule."""
    wait(1.0)
    out("\x1b[2J\x1b[H\x1b[1m" + title + "\x1b[0m\n\x1b[90m" + "-" * (COLS - 1) + "\x1b[0m\n")
    wait(1.2)


def typed(text, who=None):
    """Type `text` a letter at a time; the first ` who ` in it is typed in that key's colour."""
    out("\x1b[1m$\x1b[0m ")
    at = text.find(" " + who + " ") + 1 if who else -1
    for i, ch in enumerate(text):
        if at > 0 and i == at:
            out("\x1b[1;%sm" % HUE[who])
        out(ch)
        if at > 0 and i == at + len(who) - 1:
            out("\x1b[0m")
        wait(0.03)
    wait(0.5)
    out("\n")


def shown(line, hold):
    r = subprocess.run(["sh", "-c", line], capture_output=True)
    out(r.stdout.decode(errors="replace").replace("\r", ""))
    wait(hold)


def q(a):
    return "'" + a.replace("'", "'\\''") + "'"


def run(who, command, after="", hold=2.5):
    """`ssh <who> '<command>'<after>`, run with that key's file and the ssh options in place of the name."""
    typed("ssh %s '%s'%s" % (who, command, after), who)
    shown("ssh -i %s %s %s < /dev/null 2>&1%s" % (q(keys[who]), " ".join(q(a) for a in ssh), q(command), after), hold)


def put(who, version, name, hold=2.0):
    """`board/put.sh <who> <file> <name>`: the file, its length and its SHA-256, kept only if they agree."""
    typed("board/put.sh %s %s/%s %s" % (who, version, os.path.basename(name), name), who)
    shown("sh %s -i %s %s %s %s" % (q(os.path.join(here, "..", "..", "board", "put.sh")), q(keys[who]),
                                     " ".join(q(a) for a in ssh), q(os.path.join(tools, version, os.path.basename(name))),
                                     q(name)) + " 2>&1", hold)


def digits_of(who):
    """The sixteen digits the record names a key by: the start of the SHA-256 of its public key."""
    import base64, hashlib
    blob = base64.b64decode(open(keys[who] + ".pub").read().split()[1])
    return hashlib.sha256(blob).hexdigest()[:16]


def slide(lines, hold):
    """A page of text before or after the session, in the same terminal: nothing on it is a command's answer."""
    if fast:
        return
    out("\x1b[?25l\x1b[2J\x1b[H" + "\n" * ((ROWS - len(lines)) // 2))
    for kind, text in lines:
        pad = " " * ((COLS - len(text)) // 2)
        if kind in HUE:
            # a line of the table of keys: the name in its colour, the rest as it is
            out(pad + paint(kind) + text[len(kind):] + "\n")
        else:
            out(pad + {"t": "\x1b[1m", "d": "\x1b[90m", "n": ""}[kind] + text + "\x1b[0m\n")
        wait(0.25 if text else 0)
    wait(hold)
    out("\x1b[2J\x1b[H\x1b[?25h")


slide([("t", "c a n c h o - o s"), ("n", ""), ("n", "an operating system built for agents"), ("n", ""),
       ("d", "written in cancho, from the first instruction after the firmware"),
       ("d", "recorded on a Raspberry Pi 4, over SSH" if board else "boots on a Raspberry Pi 4 and in QEMU, which is where this was recorded")], 5)
slide([("t", "Agents will bring each other programs."), ("n", ""),
       ("n", "Nobody can read every one. And the agent that brings a program"),
       ("n", "should not be the one that says it may run."), ("n", ""),
       ("d", "Here a program comes with a list of what it may touch: its row."),
       ("d", "Another agent says yes to that list, not to the code.")], 8)
slide([("t", "What you are about to see"), ("n", ""),
       ("n", "1.  builder, an agent, brings a tool and its row.             "),
       ("n", "2.  builder cannot say yes to its own tool, so it does not run."),
       ("n", "3.  checker, another agent, is shown what the row wants,      "),
       ("n", "    says yes, and the tool runs.                              "),
       ("n", "4.  builder brings a second version that also wants the network."),
       ("n", "5.  Nobody who holds less, or who could bring programs, can say "),
       ("n", "    yes to it. It does not run.                               "),
       ("n", "6.  checker tries to take its yes back. An agent cannot.      "), ("n", ""),
       ("d", "Three agents' keys, each lent a little. No person is asked anything."),
       ("d", "Every command on screen is the command that was run.")], 12)

slide([("t", "Who holds what"), ("n", ""),
       ("builder", "builder   write PROGRAMS, read WORK                       brings tools  "),
       ("checker", "checker   say yes in PROGRAMS, read WORK                  says yes      "),
       ("wide", "wide      say yes in PROGRAMS, write PROGRAMS, read WORK,               "),
       ("n", "          connect to 10.0.0.1:9                           could do both "),
       ("owner", "owner     everything; here it only reads                  a person's key"), ("n", ""),
       ("d", "A yes lends a program only what the one saying yes holds itself."),
       ("d", "A key that may write PROGRAMS never says yes there.")], 10)

part("Version 1: a tool that reads WORK")
note("builder brings a tool (cancho-tools' peek) and its row, the list of what it may touch:")
put("builder", "v1", "PROGRAMS/SHOW.ELF")
put("builder", "v1", "PROGRAMS/SHOW.ROW")
note("builder says yes to its own tool:")
run("builder", "approve SHOW.ELF " + d1)
run("builder", "SHOW.ELF WORK/NOTE.TXT", hold=3)
note("nobody has said yes, so it does not run. checker asks what it would be saying yes to:")
run("checker", "approve SHOW.ELF", hold=3.5)
note("the digits are the start of the SHA-256 of the file and its row together: change either and this yes no longer "
     "fits. The board keeps all 64.")
run("checker", "approve SHOW.ELF " + d1)
run("builder", "SHOW.ELF WORK/NOTE.TXT", hold=4)
note("it ran, and read the note: what its row lent it.")
part("Version 2: the same tool, and a connection out")
note("builder brings a second version, whose row also asks to connect to another machine:")
put("builder", "v2", "PROGRAMS/SHOW.ELF")
put("builder", "v2", "PROGRAMS/SHOW.ROW")
run("checker", "approve SHOW.ELF", hold=3.5)
note("checker cannot connect anywhere, so it cannot lend that:")
run("checker", "approve SHOW.ELF " + d2, hold=3.5)
note("wide holds the connection, but it may also write PROGRAMS, so it could have brought the tool itself:")
run("wide", "approve SHOW.ELF " + d2, hold=3.5)
part("Taking a yes back, and the record")
note("checker said yes to version 1. Can it take that yes back?")
run("checker", "approve --no SHOW.ELF")
run("builder", "SHOW.ELF WORK/NOTE.TXT", hold=3)
note("the second version does not run. What is approved, as the owner sees it:")
run("owner", "approve", hold=3)
note("and the record, which no agent can write. It names a key by sixteen digits: key:%s is builder's, key:%s "
     "checker's. Its last lines, cut to who did what:" % (digits_of("builder"), digits_of("checker")))
run("owner", "cat LOG.TXT", " | grep -v ' net ' | tail -6 | cut -d' ' -f3,5,6", hold=6)
note("one yes, by checker's key. The record is of what changed on the card, so the refused tries are not in it; "
     "keeping them too is not built yet.")
wait(3)
slide([("t", "A tool ran because another agent said yes to what it may touch."), ("n", ""),
       ("n", "The one that brought it could not say yes."),
       ("n", "A version that wanted more did not run:"),
       ("n", "nobody who could lend it was allowed to."), ("n", ""),
       ("t", "cancho-os"), ("d", "authority is lent, not given"), ("n", ""),
       ("d", "run it yourself: ./demo2-agents.sh    github.com/alpibrusl/cancho-os")], 8)
