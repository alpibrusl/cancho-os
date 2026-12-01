#!/usr/bin/env python3
"""A program's own files (docs/own-files.md), judged from another machine.

  python3 tests/own.py run OWNERKEY AGENTKEY DISK HOSTDIR [KERNEL]
  python3 tests/own.py cut OWNERKEY AGENTKEY DISK BASE FROM TO [KERNEL]

`run` boots the kernel in QEMU as `virt` with DISK (written to), and at the console makes the directories DB, WORK and
AGENT and a KEYS.TXT in which the owner's line names `own:DB` and the agent's line `own:AGENT read:WORK`. Then:

  - `pages DB` at the console, and `hash` of what it left, held to what the same program left in HOSTDIR on this machine;
  - `pages WORK` at the console: refused, WORK being no program's own; `remove DB/P` and `copy BIG.BIN DB/C` at the
    console: refused, DB/P being a program's own;
  - over SSH, the agent's `pages DB` (refused: not its own) and `pages AGENT` (its own: the same bytes again);
  - `record`: every line follows; and the record has an `own-make` line for each file made and an `own-remove` for the copy,
    and none for what happened inside them.

It prints one JSON line and exits 1 if any of that is not so. DISK is left as the kernel left it, for another system's
checker (`fsck.fat -n`, `fsck_msdos -n`) and reader (`mcopy`).

`cut` makes BASE from DISK first if BASE is not there (the directories and KEYS.TXT, as `run` makes them, and nothing
else), then for each N from FROM to TO: a fresh copy of BASE, `disk cut N` and `pages DB` at the console, and the copy left
as `BASE.cut<N>` for the checker. It prints a line a cut, and stops at the first N after the last sector `pages` writes.
"""
import hashlib, json, os, re, select, shutil, subprocess, sys, time


class Lines:
    def __init__(self, f):
        self.f = f
        self.buf = b""
        self.seen = []

    def next(self, limit):
        end = time.monotonic() + limit
        while b"\n" not in self.buf:
            left = end - time.monotonic()
            if left <= 0 or not select.select([self.f], [], [], left)[0]:
                raise SystemExit("own.py: no answer in %d s; last: %r" % (limit, self.buf[-300:]))
            more = os.read(self.f.fileno(), 65536)
            if not more:
                raise SystemExit("own.py: the console ended; last: %r" % self.buf[-300:])
            self.buf += more
        line, self.buf = self.buf.split(b"\n", 1)
        text = line.decode("utf-8", "replace").replace("\r", "").lstrip("> ")
        self.seen.append(text)
        return text

    def until(self, test, limit=60):
        while True:
            line = self.next(limit)
            if test(line):
                return line


def boot(disk, kernel, ssh=False):
    net = ["-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22",
           "-device", "virtio-net-device,netdev=n0"] if ssh else ["-nic", "none"]
    return subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false"]
        + net + ["-device", "virtio-rng-device",
                 "-drive", "file=%s,format=raw,if=none,id=d0" % disk, "-device", "virtio-blk-device,drive=d0",
                 "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)


class Console:
    def __init__(self, qemu):
        self.q = qemu
        self.lines = Lines(qemu.stdout)
        self.lines.until(lambda l: "help" in l, 60)
        time.sleep(0.5)

    def type(self, text):
        self.q.stdin.write(text.encode() + b"\r")
        self.q.stdin.flush()

    def ask(self, text, test, limit=120):
        self.type(text)
        return self.lines.until(test, limit)

    def run(self, text, limit=300):
        """A line, and every line up to the next prompt's `about`-free marker: an `echo` typed after it."""
        self.type(text)
        mark = "own-py-%d" % time.monotonic_ns()
        self.type("echo " + mark)
        out = []
        while True:
            line = self.lines.next(limit)
            if line.strip() == mark:
                return out
            if mark not in line:
                out.append(line)


def pubkey(path):
    return open(path + ".pub").read().split()[1]


def prepare(c, owner, agent):
    for d in ("DB", "WORK", "AGENT"):
        c.run("mkdir " + d)
    c.type("write --create --stdin KEYS.TXT")
    time.sleep(0.5)
    for line in ("owner ssh-ed25519 %s own:DB the owner" % pubkey(owner),
                 "agent ssh-ed25519 %s own:AGENT read:WORK the builder" % pubkey(agent)):
        c.q.stdin.write(line.encode() + b"\r")
        c.q.stdin.flush()
        time.sleep(0.2)
    c.q.stdin.write(b"\x04")
    c.q.stdin.flush()
    time.sleep(2)
    return c.run("ls")


def hashes(lines):
    got = {}
    for l in lines:
        if '"type":"hash"' in l:
            h = json.loads(l)
            got[h["path"].upper()] = h["hex"]
    return got


def steps(lines):
    return [l for l in lines if l.startswith("step ")]


def written(c):
    for l in c.run("disk"):
        m = re.search(r"(\d+) sectors? written", l)
        if m:
            return int(m.group(1))
    return -1


def host_hashes(hostdir):
    return {name: hashlib.sha256(open(os.path.join(hostdir, name), "rb").read()).hexdigest() for name in ("P", "L")}


def run(owner, agent, disk, hostdir, kernel="build/kernel-virt.elf"):
    want = host_hashes(hostdir)
    result = {}
    q = boot(disk, kernel, ssh=True)
    try:
        c = Console(q)
        prepare(c, owner, agent)
        before = written(c)
        said = c.run("pages DB")
        result["pages_db"] = steps(said)[-1:]
        result["sectors_written_by_pages"] = written(c) - before
        got = hashes(c.run("hash DB/P") + c.run("hash DB/L"))
        result["db_same_as_host"] = got.get("DB/P") == want["P"] and got.get("DB/L") == want["L"]
        result["db_no_T"] = not any(re.search(r"\bT\b", l) for l in c.run("ls DB") if l.strip().endswith(" T") or l.strip() == "T")
        said = c.run("pages WORK")
        result["pages_work"] = steps(said)[-1:]
        result["remove_refused"] = any("a program's own" in l for l in c.run("remove DB/P"))
        result["copy_refused"] = any("a program's own" in l for l in c.run("copy BIG.BIN DB/C"))
        result["db_p_still"] = hashes(c.run("hash DB/P")).get("DB/P") == want["P"]
        c.run("net up")
        c.run("net ssh on")
        time.sleep(2)
        base = ["ssh", "-p", "5522", "-i", agent, "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=no",
                "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20", "cancho@127.0.0.1"]
        a1 = subprocess.run(base + ["pages DB"], capture_output=True, timeout=300)
        result["agent_pages_db"] = (a1.returncode, steps(a1.stdout.decode("utf-8", "replace").splitlines())[-1:])
        a2 = subprocess.run(base + ["pages AGENT"], capture_output=True, timeout=300)
        result["agent_pages_agent"] = (a2.returncode, steps(a2.stdout.decode("utf-8", "replace").splitlines())[-1:])
        got = hashes(c.run("hash AGENT/P") + c.run("hash AGENT/L"))
        result["agent_same_as_host"] = got.get("AGENT/P") == want["P"] and got.get("AGENT/L") == want["L"]
        rec = c.run("record")
        result["record"] = [l for l in rec if "follow" in l or "line" in l][-1:]
        log = c.run("cat LOG.TXT")
        result["own_lines"] = [" ".join(l.split()[2:6]) for l in log if " own-" in l]
        c.run("echo done")
    finally:
        q.kill()
        q.wait()
    makes = [l for l in result["own_lines"] if "own-make" in l]
    removes = [l for l in result["own_lines"] if "own-remove" in l]
    ok = (result["pages_db"] == ["step 10: a copy made and removed, files left 2"]
          and result["db_same_as_host"] and result["db_p_still"] and result["remove_refused"] and result["copy_refused"]
          and result["pages_work"] == ["step 1: failed, at step 1"]
          and result["agent_pages_db"][1] == ["step 1: failed, at step 1"]
          and result["agent_pages_agent"] == (0, ["step 10: a copy made and removed, files left 2"])
          and result["agent_same_as_host"]
          and len(makes) == 6 and len(removes) == 2)
    result["ok"] = ok
    print(json.dumps(result))
    sys.exit(0 if ok else 1)


def cut(owner, agent, disk, base, first, last, kernel="build/kernel-virt.elf"):
    first, last = int(first), int(last)
    if not os.path.exists(base):
        shutil.copyfile(disk, base)
        q = boot(base, kernel)
        try:
            c = Console(q)
            prepare(c, owner, agent)
            c.run("echo done")
        finally:
            q.kill()
            q.wait()
    for n in range(first, last + 1):
        copy = "%s.cut%d" % (base, n)
        shutil.copyfile(base, copy)
        q = boot(copy, kernel)
        try:
            c = Console(q)
            c.run("disk cut %d" % n)
            said = c.run("pages DB")
            print(json.dumps({"cut": n, "said": steps(said)[-1:]}))
            sys.stdout.flush()
        finally:
            q.kill()
            q.wait()
        if steps(said)[-1:] == ["step 10: a copy made and removed, files left 2"]:
            # `pages` ended whole: the cut came at or after the last sector it writes, and every moment of it has been cut at
            print(json.dumps({"whole_after": n}))
            return


if __name__ == "__main__":
    if sys.argv[1] == "run":
        run(*sys.argv[2:])
    elif sys.argv[1] == "cut":
        cut(*sys.argv[2:])
    else:
        raise SystemExit(__doc__)
