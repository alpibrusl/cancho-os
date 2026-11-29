#!/usr/bin/env python3
"""A real session with cancho-os on a Raspberry Pi 4, typed at a human pace, for the recording.

    asciinema rec --cols 120 --rows 32 -c "python3 docs/demo/session.py 10.42.0.169 known_hosts" pi4-programs.cast

What the kernel answers is whatever it answers; only the typing is scripted. The board is reached through a
second board (`-J pi`). Two ssh options are passed and not shown: the key to log in with, and the file of host keys
this Mac knows the board by (the board keeps its own on its card)."""
import os, pty, select, subprocess, sys, time

HOST = sys.argv[1]
KNOWN = sys.argv[2]
WHERE = ["-J", "pi", "cancho@" + HOST]
QUIET = ["-i", os.path.expanduser("~/.ssh/id_ed25519"), "-o", "IdentitiesOnly=yes", "-o", "UserKnownHostsFile=" + KNOWN,
         "-o", "LogLevel=ERROR"]
LINES = ["about", "uptime", "fail trap", "fail memory", "fail deep", "ls AGT", "hash TEST.TXT", "record", "uptime",
         "exit"]
SLOW = ("fail", "hash", "record")


def out(b):
    os.write(1, b)


def typed(text, each=0.05):
    for ch in text:
        out(ch.encode())
        time.sleep(each)


def shown(command):
    out(b"$ ")
    typed(command)
    time.sleep(0.5)
    out(b"\r\n")


def note(text):
    out(b"\x1b[2m" + text.encode() + b"\x1b[0m\r\n")


note("# a Mac; a Raspberry Pi 4 running cancho-os from its own card. Each program runs in a block of its own:")
note("# when one goes wrong, the one who ran it is told why, and the board goes on")
time.sleep(2.0)
shown("ssh -J pi cancho@" + HOST)

pid, fd = pty.fork()
if pid == 0:
    os.execvp("ssh", ["ssh", "-tt"] + QUIET + WHERE)


def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                data = os.read(fd, 4096)
            except OSError:
                return False
            if not data:
                return False
            out(data)
    return True


pump(3.0)
for line in LINES:
    for ch in line:
        os.write(fd, ch.encode())
        pump(0.06)
    pump(0.4)
    os.write(fd, b"\r")
    if not pump(4.0 if line.startswith(SLOW) else 2.2):
        break
pump(0.8)
os.waitpid(pid, 0)

# a program run as an agent's script runs it: what it ends with is the session's status
note("# the same, as a script sees it: the failure is the session's status")
time.sleep(1.2)
shown("ssh -J pi cancho@" + HOST + " 'fail memory'; echo $?")
r = subprocess.run(["ssh"] + QUIET + WHERE + ["fail memory"], capture_output=True, stdin=subprocess.DEVNULL)
out(r.stdout.replace(b"\r", b"").replace(b"\n", b"\r\n"))
time.sleep(0.6)
out(str(r.returncode).encode() + b"\r\n")
time.sleep(1.8)
out(b"$ ")
time.sleep(3.0)
out(b"\r\n")
