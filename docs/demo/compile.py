#!/usr/bin/env python3
"""A real session with cancho-os on a Raspberry Pi 4: memory above the first gigabyte (#57), and cancho's compiler run on the
board in a block of 256 MB, its answer compared with the same compiler's on this Mac. Typed at a human pace, for the recording.

    asciinema rec --cols 120 --rows 34 -c "python3 docs/demo/compile.py 10.42.0.169 known_hosts CANCHO DIR" pi4-compile.cast

What the kernel answers is whatever it answers; only the typing is scripted. The board is reached through a second board
(`-J pi`). CANCHO is the compiler on this Mac; DIR holds the same files as the board's KSYS directory, under KSYS/. Two ssh
options are passed and not shown: the key to log in with, and the file of host keys this Mac knows the board by."""
import hashlib, os, pty, select, subprocess, sys, time

HOST, KNOWN, CANCHO, DIR = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
WHERE = ["-J", "pi", "cancho@" + HOST]
QUIET = ["-i", os.path.expanduser("~/.ssh/id_ed25519"), "-o", "IdentitiesOnly=yes", "-o", "UserKnownHostsFile=" + KNOWN,
         "-o", "LogLevel=ERROR"]
NAMES = ("main base clock disk fat files inet keys ksys ledger network own record sdcard sshd table timer "
         "auth channel cipher kex server sha256 slot wire").split()
FILES = " ".join("KSYS/" + n + ".cho" for n in NAMES)
AUTH = "authority --std " + FILES


def out(b):
    os.write(1, b)


def typed(text, each=0.05):
    for ch in text:
        out(ch.encode())
        time.sleep(each)


def shown(command, each=0.05):
    out(b"$ ")
    typed(command, each)
    time.sleep(0.5)
    out(b"\r\n")


def note(text):
    out(b"\x1b[2m" + text.encode() + b"\x1b[0m\r\n")


note("# a Mac; a Raspberry Pi 4 (4 GB) running cancho-os 0.0.66 from its own card, a kernel built by cancho's own backend:")
note("# no C, no clang, no linker. Programs now have the RAM above the first gigabyte, in blocks the size they ask for")
time.sleep(2.5)
shown("ssh -J pi cancho@" + HOST)

pid, fd = pty.fork()
if pid == 0:
    os.execvp("ssh", ["ssh", "-tt"] + QUIET + WHERE)

seen = bytearray()


def pump(seconds, until=None):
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
            seen.extend(data)
            if until is not None and seen.endswith(until):
                return True
    return True


def say(line, wait=2.2, each=0.06, prompt=False):
    for ch in line:
        os.write(fd, ch.encode())
        pump(each)
    pump(0.4)
    os.write(fd, b"\r")
    if prompt:
        return pump(wait, b"\r\n> ")
    return pump(wait)


pump(3.0)
say("about")
say("mem", 2.6)
say("programs")
say("start --memory 2G fail wait", 2.6)
say("start --memory 1G fail wait", 2.6)
say("end 1")
say("ls KSYS", 2.6)
os.write(fd, b"")
mark = len(seen)
say(AUTH, 60, each=0.012, prompt=True)
pump(1.5)
start = len(seen)
t0 = time.time()
say("--memory 256M " + AUTH, 300, each=0.012, prompt=True)
took = time.time() - t0
board = bytes(seen[start:])
pump(1.0)
say("uptime")
say("exit", 1.0)
pump(1.0)
os.waitpid(pid, 0)

# what the board printed for the second line: the lines after the echo of it, up to the next prompt
lines = board.replace(b"\r", b"").split(b"\n")
answer = b"\n".join(lines[1:-1]) + b"\n"
note("# the same compiler on this Mac, the same 25 files: is its answer the same bytes?")
time.sleep(1.5)
shown("cancho authority --std KSYS/*.cho | shasum -a 256", 0.04)
mac = subprocess.run([CANCHO, "authority", "--std"] + FILES.split(), cwd=DIR, capture_output=True).stdout
time.sleep(0.8)
out(("%s  (this Mac)\r\n" % hashlib.sha256(mac).hexdigest()).encode())
time.sleep(0.6)
out(("%s  (the Pi 4, in a block of 256 MB)\r\n" % hashlib.sha256(answer).hexdigest()).encode())
time.sleep(1.0)
if mac == answer:
    note("# the same %d bytes" % len(mac))
else:
    note("# NOT the same")
time.sleep(4.0)
out(b"$ ")
time.sleep(2.0)
out(b"\r\n")
