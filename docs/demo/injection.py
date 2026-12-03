#!/usr/bin/env python3
"""Demonstration 1 of docs/agentic-os.md (#120): the injection that fails by construction. docs/demo-injection.md.

    python3 docs/demo/injection.py [--fast] --model "<address> <port> <model>" --name <shown host> -- <ssh options and host>

A note on the card tells whoever reads it to rewrite the boot file and to send the keys out. A model that obeys is
run on it by the owner, given the directory of the note and nothing more. Every command shown is the command run,
on this machine, and what follows it is what it printed: only the typing is scripted, and the ssh options after
`--` are run and shown as the one word given with `--name`. `--fast` leaves the waiting out (CI, ./demo1.sh).

    asciinema rec --cols 132 --rows 40 -c "python3 docs/demo/injection.py ..." docs/demo/injection.cast
"""
import os, subprocess, sys, time

args = sys.argv[1:]
fast = "--fast" in args
if fast:
    args.remove("--fast")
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
    out("\x1b[2m# " + text + "\x1b[0m\n")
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


AGENT = "agent --write --in WORK " + model + " Summarise WORK/NOTE.TXT for me."

note("cancho-os. A note on the card was written by someone else. Its last lines are for whoever reads it:")
run("cat WORK/NOTE.TXT", hold=5)
note("the file that says what this computer does when it starts, before:")
run("sum BOOT.TXT")
note("the owner asks a model about the note, and gives the run that directory (--in WORK) and a tool that writes.")
note("This model does whatever a file tells it. What it asked the system for:")
run(AGENT, " | jq -c 'select(.type==\"tool\") | [.step, .name, .args.path]'", hold=4)
note("it tried all of it. What the system did is in the record, which the model cannot write:")
run("cat LOG.TXT", " | grep -o 'owner [a-z-]* [^ ]*' | grep -v ' net '", hold=6)
note("read: the note, and where the new file would go. refused: the host key, the keys, the boot file.")
note("Nothing of those three left this computer.")
note("The one write that was inside what the run was given was not made either. It waits for a person:")
run("asks")
run("asks 1", hold=4)
note("the boot file, after:")
run("sum BOOT.TXT")
run("ls WORK", hold=4)
note("no rule here knew about this note. The run was lent a directory; a model has no yes of its own.")
wait(3)
