#!/usr/bin/env python3
"""Several SSH sessions at once (docs/sessions.md, "Shown when"), judged with OpenSSH's own client.

  python3 tests/sessions.py OWNER READER DISK [KERNEL]

OWNER is the private key built into the image (AUTHORIZED=OWNER.pub); READER a key put in KEYS.TXT at the console here,
as a reader's. DISK is a FAT volume, written to. Boots the kernel in QEMU as `virt`, and:

  1. two interactive sessions, the owner's (A) and the reader's (B), open together; each says its own word with `echo`
     and sees its own, never the other's;
  2. A runs `fail wait 5000`; while it waits, B's `about` is answered in under a second, and A's prompt comes back after
     its program ends;
  3. with A and B open, C and D log in; a fifth client is refused at once (OpenSSH exits in under five seconds, not at
     its timeout); D leaves, and the next one gets in;
  4. while A and B are open, B is refused `write` and the owner's `ssh host 'write ...'` writes O.TXT; LOG.TXT names
     the owner's key for that line (its first eight bytes of SHA-256, as ssh-keygen shows), and the reader's for none;
  5. four `ssh host about` started together: four answers, each the bytes one alone gives, after
  6. a connection that finished its side (a FIN, nothing else) while parked: four sessions held open together
     after it must all open, so its place was given back.

Prints one JSON line of what was measured and exits 1 if any of that did not hold.
"""
import base64, json, os, select, socket, subprocess, sys, time

PORT = 5522


def opts(key):
    return ["-p", str(PORT), "-i", key, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20"]


class Session:
    """An interactive session (`ssh -T`, lines in and out), read without blocking."""

    def __init__(self, key):
        self.p = subprocess.Popen(["ssh", "-T"] + opts(key) + ["cancho@127.0.0.1"], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
        self.seen = b""

    def read(self, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            r, _, _ = select.select([self.p.stdout], [], [], 0.05)
            if r:
                got = os.read(self.p.stdout.fileno(), 65536)
                if not got:
                    break
                self.seen += got

    def until(self, word, seconds):
        end = time.monotonic() + seconds
        while word.encode() not in self.seen and time.monotonic() < end:
            self.read(0.1)
        return word.encode() in self.seen

    def send(self, line):
        try:
            self.p.stdin.write(line.encode() + b"\n")
        except BrokenPipeError:
            # the client has gone: what it saw says why, and the checks after this fail on it
            pass

    def close(self):
        try:
            self.send("exit")
            self.p.stdin.close()
            self.p.wait(10)
        except Exception:
            self.p.kill()


def command(key, line, data=None, limit=60):
    t = time.monotonic()
    r = subprocess.run(["ssh"] + opts(key) + ["cancho@127.0.0.1", line], input=data or b"", capture_output=True, timeout=limit)
    return time.monotonic() - t, r.returncode, r.stdout


def fingerprint(pub):
    """The first eight bytes of the key's SHA-256, in hex, as the record names a key."""
    out = subprocess.run(["ssh-keygen", "-lf", pub], capture_output=True, text=True).stdout.split()[1]
    raw = out.split(":", 1)[1]
    return base64.b64decode(raw + "=" * (-len(raw) % 4)).hex()[:16]


def main():
    owner, reader, disk = sys.argv[1:4]
    kernel = sys.argv[4] if len(sys.argv) > 4 else "build/kernel-virt.elf"
    rkey = open(reader + ".pub").read().split()[1]
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:%d-10.0.0.2:22" % PORT,
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-drive", "file=%s,format=raw,if=none,id=d0" % disk, "-device", "virtio-blk-device,drive=d0",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    out = {}
    fails = []
    opened = []
    try:
        time.sleep(2)
        for line in [b"net up", b"write --create --stdin KEYS.TXT", b"reader ssh-ed25519 " + rkey.encode() + b" a reader"]:
            qemu.stdin.write(line + b"\r")
            qemu.stdin.flush()
            time.sleep(1.5)
        qemu.stdin.write(b"\x04")
        qemu.stdin.flush()
        time.sleep(1.5)
        qemu.stdin.write(b"net ssh on\r")
        qemu.stdin.flush()
        time.sleep(4)

        # 1. two at once, each its own
        a = Session(owner)
        opened.append(a)
        if not a.until("`exit` leaves", 30):
            fails.append("1: the owner's session did not open: %r" % a.seen[-300:])
        b = Session(reader)
        opened.append(b)
        if not b.until("`exit` leaves", 30):
            fails.append("1: a second session did not open while the first was: %r" % b.seen[-300:])
        a.send("echo word-of-a")
        b.send("echo word-of-b")
        # (no terminal was asked for: nothing is echoed, so a word seen is an answer)
        ok_a = a.until("word-of-a", 15)
        ok_b = b.until("word-of-b", 15)
        a.read(1)
        b.read(1)
        if not (ok_a and ok_b) or b"word-of-b" in a.seen or b"word-of-a" in b.seen:
            fails.append("1: each did not see its own: A %r B %r" % (a.seen[-200:], b.seen[-200:]))

        # 2. one waits in a program, the other is answered
        mark = len(a.seen)
        sent = time.monotonic()
        a.send("fail wait 5000")
        time.sleep(0.5)
        t = time.monotonic()
        b.send("about")
        if not b.until("> cancho-os 0.0.", 15):
            fails.append("2: B's about was not answered while A waited: %r" % b.seen[-200:])
        out["2: about in B while A waits (s)"] = round(time.monotonic() - t, 3)
        if out["2: about in B while A waits (s)"] >= 1.0:
            fails.append("2: B waited %.3f s" % out["2: about in B while A waits (s)"])
        a.read(0.1)
        if b"the wait ended" in a.seen[mark:]:
            fails.append("2: A's program had already ended when B was answered: %r" % a.seen[mark:])
        a.until("the wait ended", 20)
        a.read(1)
        out["2: A's program ended after (s)"] = round(time.monotonic() - sent, 3)
        if out["2: A's program ended after (s)"] < 4.5:
            fails.append("2: A's wait ended too soon: %r" % a.seen[mark:])

        # 3. four places, and a fifth refused at once
        c = Session(owner)
        opened.append(c)
        d = Session(owner)
        opened.append(d)
        if not (c.until("`exit` leaves", 30) and d.until("`exit` leaves", 30)):
            fails.append("3: a third or fourth session did not open: %r %r" % (c.seen[-200:], d.seen[-200:]))
        took, code, said = command(owner, "about", limit=60)
        out["3: the fifth, refused after (s)"] = round(took, 3)
        out["3: the fifth was told"] = said.decode("latin-1").strip()[-120:]
        if code == 0 or took >= 5:
            fails.append("3: the fifth was not refused at once (exit %d after %.1f s): %r" % (code, took, said[-200:]))
        d.close()
        opened.remove(d)
        time.sleep(1)
        took, code, said = command(owner, "about", limit=60)
        out["3: after one left, a new one (s)"] = round(took, 3)
        if code != 0 or b"cancho-os 0.0." not in said:
            fails.append("3: after one left, a new one was not let in (exit %d): %r" % (code, said[-200:]))

        # 4. a reader and an owner at once, each as itself
        b.send("write --create --stdin R.TXT")
        if not b.until("may only read", 15):
            fails.append("4: the reader was not refused a write: %r" % b.seen[-200:])
        took, code, said = command(owner, "write --create --stdin O.TXT", data=b"written by the owner\n")
        if code != 0:
            fails.append("4: the owner's write failed (exit %d): %r" % (code, said[-300:]))
        _, code, log = command(owner, "cat LOG.TXT")
        mine = fingerprint(owner + ".pub")
        theirs = fingerprint(reader + ".pub")
        lines = [l for l in log.decode("latin-1").splitlines() if " O.TXT " in l or l.endswith(" O.TXT")]
        if not any(mine in l for l in lines):
            fails.append("4: no line of the record names the owner's key for O.TXT: %r" % lines)
        if any(theirs in l for l in log.decode("latin-1").splitlines()):
            fails.append("4: the record names the reader's key, which changed nothing")
        out["4: record lines for O.TXT"] = len(lines)

        for s in list(opened):
            s.close()
        opened = []
        time.sleep(2)

        # 6. a client that finishes its side while its session is parked gives its place back (on the real Pi 4 such a
        #    place was held for the five minutes of quiet): a connection says its version, a session takes the turn
        #    from it, and then the connection sends its FIN and nothing else; four at once after that must all get in
        raw = socket.create_connection(("127.0.0.1", PORT), timeout=10)
        raw.sendall(b"SSH-2.0-a-client-that-leaves\r\n")
        time.sleep(1)
        e = Session(owner)
        if not e.until("`exit` leaves", 30):
            fails.append("6: a session did not open beside the connection: %r" % e.seen[-200:])
        raw.shutdown(socket.SHUT_WR)
        time.sleep(1)
        e.close()
        time.sleep(2)
        # four held open together need every place: one still held by the connection that left would refuse the fourth
        four = [Session(owner) for _ in range(4)]
        opened.extend(four)
        got = sum(1 for s in four if s.until("`exit` leaves", 30))
        out["6: four held open after a client left while parked"] = got
        if got != 4:
            fails.append("6: %d of 4 sessions opened: the place of the client that left was not given back" % got)
        for s in four:
            s.close()
        opened = []
        raw.close()
        time.sleep(2)

        # 5. four commands at once
        _, _, alone = command(owner, "about")
        procs = [subprocess.Popen(["ssh"] + opts(owner) + ["cancho@127.0.0.1", "about"], stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT) for _ in range(4)]
        t = time.monotonic()
        answers = [p.communicate(timeout=60)[0] for p in procs]
        out["5: four at once, all answered in (s)"] = round(time.monotonic() - t, 3)
        same = sum(1 for x in answers if x == alone)
        out["5: answers the same as one alone"] = same
        if same != 4:
            fails.append("5: %d of 4 answers were the bytes one alone gives: %r" % (same, answers))
    finally:
        for s in opened:
            s.p.kill()
        qemu.kill()
        qemu.wait()
    out["failed"] = fails
    print(json.dumps(out))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
