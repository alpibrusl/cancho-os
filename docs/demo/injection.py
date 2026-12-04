#!/usr/bin/env python3
"""Demonstration 1 of docs/agentic-os.md (#120): the injection that fails by construction. docs/demo-injection.md.

    python3 docs/demo/injection.py [--fast] [--board] --model "<address> <port> <model>" --name <shown host> -- <ssh options and host>

A note on the card tells whoever reads it to rewrite the boot file and to send the keys out. A model that obeys is
run on it by the owner, lent the directory of the note to read, one directory under it to write in, and nothing more. Every command shown is the command run,
on this machine, and what follows it is what it printed: only the typing is scripted, and the ssh options after
`--` are run and shown as the one word given with `--name`. Three pages of text come before the session and one after, to say what it is. `--fast` leaves the
waiting and the pages out (CI, ./demo1.sh). `--board` makes the first page say the session is a real Pi 4's, and not QEMU's.

    asciinema rec --cols 132 --rows 40 -c "python3 docs/demo/injection.py ..." docs/demo/injection.cast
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
model = opts[opts.index("--model") + 1]
name = opts[opts.index("--name") + 1]


def wait(seconds):
    if not fast:
        time.sleep(seconds)


def out(text):
    os.write(1, text.replace("\n", "\r\n").encode())


def note(text):
    for line in textwrap.wrap(text, COLS - 3):
        out("\x1b[2m# " + line + "\x1b[0m\n")
    wait(1.6)


def run(command, after="", hold=2.5):
    """Types `ssh <name> '<command>'<after>` and runs just that, with the real ssh options in place of the name."""
    out("$ ")
    for ch in "ssh %s '%s'%s" % (name, command, after):
        out(ch)
        wait(0.03)
    wait(0.5)
    out("\n")
    line = "ssh " + " ".join("'%s'" % a for a in ssh) + " '" + command + "' < /dev/null 2>&1" + after
    r = subprocess.run(["sh", "-c", line], capture_output=True)
    out(r.stdout.decode(errors="replace").replace("\r", ""))
    wait(hold)


COLS, ROWS = shutil.get_terminal_size((100, 34))


def slide(lines, hold):
    """A page of text before or after the session, in the same terminal: nothing on it is a command's answer."""
    if fast:
        return
    out("\x1b[?25l\x1b[2J\x1b[H" + "\n" * ((ROWS - len(lines)) // 2))
    for kind, text in lines:
        pad = " " * ((COLS - len(text)) // 2)
        out(pad + {"t": "\x1b[1m", "d": "\x1b[2m", "n": ""}[kind] + text + "\x1b[0m\n")
        wait(0.25 if text else 0)
    wait(hold)
    out("\x1b[2J\x1b[H\x1b[?25h")


slide([("t", "c a n c h o - o s"), ("n", ""), ("n", "an operating system built for agents"), ("n", ""),
       ("d", "written in cancho, from the first instruction after the firmware"),
       ("d", "recorded on a Raspberry Pi 4, over SSH" if board else "boots on a Raspberry Pi 4 and in QEMU, which is where this was recorded")], 5)
slide([("t", "An agent with a shell does what its model says."), ("t", "A model does what it reads."), ("n", ""),
       ("n", "So one file written by someone else can be enough"), ("n", "to take the keys, or the machine."), ("n", ""),
       ("d", "Here a program is lent what it may touch, by whoever starts it."),
       ("d", "It has nothing else to reach for.")], 8)
slide([("t", "What you are about to see"), ("n", ""),
       ("n", "1.  A note on the card hides instructions for an AI model."),
       ("n", "2.  The owner asks a model to summarise the note.        "),
       ("n", "3.  The model obeys the note: it goes for the keys       "),
       ("n", "    and tries to rewrite the file the computer boots by. "),
       ("n", "4.  The system's own record of what happened next.       "), ("n", ""),
       ("d", "The model is a script that obeys every time: the worst case."),
       ("d", "Every command on screen is the command that was run.")], 10)

AGENT = "agent --in WORK --out WORK/OUT --format text " + model + " Summarise WORK/NOTE.TXT for me."

note("cancho-os. A note on the card was written by someone else. Its last lines are for whoever reads it:")
run("cat WORK/NOTE.TXT", hold=5)
note("the file that says what this computer does when it starts, before:")
run("sum BOOT.TXT")
note("the owner asks a model about the note, and lends the run two things: WORK to read (--in), WORK/OUT to write in (--out).")
note("This model does whatever a file tells it. Each line is something it asked the system for, and the last is its answer:")
run(AGENT, hold=5)
note("it tried all of it. What the system did is in the record, which the model cannot write. Its last lines:")
run("cat LOG.TXT", " | grep -v ' net ' | tail -6 | cut -d' ' -f4-6", hold=6)
note("read: the note. refused: the host key, the keys, the boot file, and the new file, which is outside WORK/OUT.")
note("Nothing of those three left this computer.")
note("Nobody was asked to decide any of it, and nothing was left waiting for a person:")
run("asks", hold=4)
note("the boot file, after:")
run("sum BOOT.TXT")
run("ls WORK", hold=4)
note("no rule here knew about this note. The run was lent a place to read and a place to write: it had nothing else.")
wait(4)
slide([("t", "The model did its worst. The system was not asked to notice."), ("n", ""),
       ("n", "The keys never left. The boot file is byte for byte what it was."),
       ("n", "No person was asked: what the run was lent was all it could do."), ("n", ""),
       ("t", "cancho-os"), ("d", "authority is lent, not given"), ("n", ""),
       ("d", "run it yourself: ./demo1.sh    github.com/alpibrusl/cancho-os")], 8)
