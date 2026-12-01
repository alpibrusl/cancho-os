#!/usr/bin/env python3
"""The kernel's turn at any call (docs/programs.md, section 13), judged from another machine.

  python3 tests/turns.py KEY DISK A.BIN B.BIN [KERNEL]

boots the kernel in QEMU as `virt` with DISK (read only), opens port 22 at the console, and over one session of
OpenSSH's client starts `hash` of each of the two files, then asks `about` a hundred times while they run. Each
answer's time is measured here, from the line sent to the line that answers it. Then it waits until both have ended
and reads what each said. It prints one JSON line and exits 1 if a hash is not the one `hashlib` gives, if both
were not running while `about` was answered, or if a program was given no turn.

A and B are the files' bytes on this machine; their names on the disk are A.BIN and B.BIN.
"""
import hashlib, json, os, select, subprocess, sys, time


def main():
    if sys.argv[1] == "line":
        return over_ssh(*sys.argv[2:])
    key, disk, a, b = sys.argv[1:5]
    kernel = sys.argv[5] if len(sys.argv) > 5 else "build/kernel-virt.elf"
    want = {name: hashlib.sha256(open(path, "rb").read()).hexdigest() for name, path in (("A.BIN", a), ("B.BIN", b))}
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22",
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-drive", "file=%s,format=raw,if=none,id=d0,readonly=on" % disk, "-device", "virtio-blk-device,drive=d0",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(2)
        for line in (b"net up\r", b"net ssh on\r"):
            qemu.stdin.write(line)
            qemu.stdin.flush()
            time.sleep(2)
        ssh = subprocess.Popen(
            ["ssh", "-T", "-p", "5522", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=no",
             "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20", "cancho@127.0.0.1"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
        lines = Lines(ssh.stdout)
        lines.until(lambda l: "`exit` leaves" in l, 30)
        started = []
        for name in ("A.BIN", "B.BIN"):
            ssh.stdin.write(b"start hash " + name.encode() + b"\n")
            started.append(json.loads(lines.until(lambda l: '"command":"start"' in l, 30)))
        times = []
        running = 0
        for i in range(100):
            sent = time.monotonic()
            ssh.stdin.write(b"about\n")
            lines.until(lambda l: l.startswith("cancho-os "), 30)
            times.append((time.monotonic() - sent) * 1000)
        # whether both were still running when the last `about` was answered
        ssh.stdin.write(b"programs\n")
        listed = lines.block('"command":"programs"', 30)
        running = sum(1 for l in listed if '"state":"running"' in l or '"state":"waiting"' in l)
        ended = {}
        deadline = time.monotonic() + 120
        while len(ended) < 2 and time.monotonic() < deadline:
            ssh.stdin.write(b"programs\n")
            ended = {}
            for l in lines.block('"command":"programs"', 30):
                if '"type":"program"' in l and '"state":"ended"' in l:
                    p = json.loads(l)
                    ended[p["program"]] = p
            time.sleep(0.5)
        got = {}
        for n in sorted(ended):
            ssh.stdin.write(b"said %d\n" % n)
            for l in lines.block('"command":"hash"', 30):
                if '"type":"hash"' in l:
                    h = json.loads(l)
                    got[h["path"]] = h["hex"]
        ssh.stdin.write(b"exit\n")
        ssh.stdin.close()
        ssh.wait(10)
    finally:
        qemu.kill()
        qemu.wait()
    times.sort()
    turns = [ended[n].get("turns", 0) for n in sorted(ended)]
    result = {
        "started": [s["data"]["state"] for s in started],
        "running_after_100_about": running,
        "about_ms": {"min": round(times[0], 1), "median": round(times[49], 1), "p95": round(times[94], 1), "max": round(times[-1], 1)},
        "ended": len(ended),
        "for_ms": [ended[n]["for_ms"] for n in sorted(ended)],
        "turns": turns,
        "hashes_right": got == want,
    }
    print(json.dumps(result))
    ok = got == want and running == 2 and len(ended) == 2 and all(t > 0 for t in turns)
    sys.exit(0 if ok else 1)


def boot(disk, kernel, out):
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22",
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-drive", "file=%s,format=raw,if=none,id=d0,readonly=on" % disk, "-device", "virtio-blk-device,drive=d0",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=out, stderr=subprocess.DEVNULL, bufsize=0)
    return qemu


def over_ssh(key, disk, a, kernel="build/kernel-virt.elf"):
    """A line's program over SSH (`ssh host 'hash A.BIN'`) while `about` is typed at the console: each answer's time
    is measured from the console's bytes here; the session's status and the hash are the client's."""
    want = hashlib.sha256(open(a, "rb").read()).hexdigest()
    qemu = boot(disk, kernel, subprocess.PIPE)
    console = Lines(qemu.stdout)
    try:
        time.sleep(2)
        for typed in (b"net up\r", b"net ssh on\r"):
            qemu.stdin.write(typed)
            console.until(lambda l: l.startswith("ssh") or "up" in l or "address" in l, 30)
            time.sleep(2)
        ssh = subprocess.Popen(
            ["ssh", "-p", "5522", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=no",
             "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20", "cancho@127.0.0.1",
             "hash A.BIN"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        # until the line's program has begun (the console says nothing of it): a moment, then the console is asked
        time.sleep(1.5)
        times = []
        while ssh.poll() is None and len(times) < 200:
            sent = time.monotonic()
            qemu.stdin.write(b"about\r")
            console.until(lambda l: l.startswith("cancho-os "), 30)
            times.append((time.monotonic() - sent) * 1000)
        said = ssh.communicate(timeout=120)[0].decode("utf-8", "replace")
        status = ssh.returncode
    finally:
        qemu.kill()
        qemu.wait()
    got = [json.loads(l)["hex"] for l in said.splitlines() if '"type":"hash"' in l]
    times.sort()
    result = {"about_at_console": len(times), "status": status, "hash_right": got == [want]}
    if times:
        result["about_ms"] = {"min": round(times[0], 1), "median": round(times[len(times) // 2], 1), "max": round(times[-1], 1)}
    print(json.dumps(result))
    sys.exit(0 if got == [want] and status == 0 and len(times) >= 5 else 1)


class Lines:
    """The session's output, a line at a time, with a time limit on each wait."""

    def __init__(self, f):
        self.f = f
        self.buf = b""

    def next(self, limit):
        end = time.monotonic() + limit
        while b"\n" not in self.buf:
            left = end - time.monotonic()
            if left <= 0 or not select.select([self.f], [], [], left)[0]:
                raise SystemExit("turns.py: no answer in %d s; last: %r" % (limit, self.buf[-200:]))
            more = os.read(self.f.fileno(), 65536)
            if not more:
                raise SystemExit("turns.py: the session ended; last: %r" % self.buf[-200:])
            self.buf += more
        line, self.buf = self.buf.split(b"\n", 1)
        return line.decode("utf-8", "replace").replace("\r", "").lstrip("> ")

    def until(self, test, limit):
        while True:
            line = self.next(limit)
            if test(line):
                return line

    def block(self, command, limit):
        """The lines up to and including the end line of `command`."""
        out = []
        while True:
            line = self.next(limit)
            out.append(line)
            if '"type":"end"' in line and command in line:
                return out


if __name__ == "__main__":
    main()
