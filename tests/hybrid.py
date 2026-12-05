#!/usr/bin/env python3
"""The hybrid key exchange on the kernel (docs/ssh.md, "The hybrid key exchange"), judged by asyncssh, whose ML-KEM is
OpenSSL's and not cancho's.

  python3 tests/hybrid.py OWNER [KERNEL]

OWNER is the private key built into the image (AUTHORIZED=OWNER.pub). Boots the kernel in QEMU as `virt`, and:

  1. a client that offers only `mlkem768x25519-sha256` logs in and `about` answers; the client's own log names that
     exchange;
  2. it types sixty lines into a shell and asks for new keys once 512 bytes have gone; what comes back is what a
     session that never asks gives: the exchange was made again inside the session, by the hybrid each time;
  3. a client that offers only `curve25519-sha256` logs in as before and gets the same bytes.

Needs asyncssh and a `cryptography` that has ML-KEM; without them it fails, since it would have shown nothing.
Prints one JSON line of what was measured and exits 1 if any of that did not hold.
"""
import asyncio, json, logging, subprocess, sys, time

PORT = 5522
HYBRID = "mlkem768x25519-sha256"
CURVE = "curve25519-sha256"


class Exchanges(logging.Handler):
    """The names asyncssh's log gives for each key exchange it made."""

    def __init__(self):
        super().__init__()
        self.names = []

    def emit(self, record):
        text = record.getMessage()
        if "Key exchange alg:" in text:
            self.names.append(text.split("Key exchange alg:")[1].strip())


async def ask(asyncssh, key, kex, line, rekey=None):
    more = {"rekey_bytes": rekey} if rekey else {}
    t = time.monotonic()
    async with asyncssh.connect("127.0.0.1", port=PORT, username="cancho", client_keys=[key], known_hosts=None,
                                kex_algs=[kex], agent_path=None, config=None, **more) as conn:
        opened = time.monotonic() - t
        if line is None:
            # a shell with no terminal: sixty lines typed, then `exit`
            typed = "".join("echo line %02d of the hybrid's check of new keys\n" % i for i in range(60)) + "exit\n"
            r = await conn.run(input=typed, check=False)
        else:
            r = await conn.run(line, check=False)
        return opened, r.exit_status, r.stdout


def main():
    owner = sys.argv[1]
    kernel = sys.argv[2] if len(sys.argv) > 2 else "build/kernel-virt.elf"
    out = {}
    fails = []
    try:
        import asyncssh
        have = HYBRID.encode() in asyncssh.kex.get_kex_algs()
    except ImportError:
        have = False
    if not have:
        print(json.dumps({"failed": ["asyncssh with %s is not installed: nothing was shown" % HYBRID]}))
        return 1
    seen = Exchanges()
    logging.getLogger("asyncssh").addHandler(seen)
    logging.getLogger("asyncssh").setLevel(logging.DEBUG)
    asyncssh.set_debug_level(2)
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:%d-10.0.0.2:22" % PORT,
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(2)
        for line in [b"net up", b"net ssh on"]:
            qemu.stdin.write(line + b"\r")
            qemu.stdin.flush()
            time.sleep(1.5)

        def run(name, kex, line, rekey=None):
            seen.names = []
            try:
                got = asyncio.run(asyncio.wait_for(ask(asyncssh, owner, kex, line, rekey), 120))
            except Exception as e:  # a client that could not log in is a check that failed
                fails.append("%s: %r" % (name, e))
                return None, []
            return got, list(seen.names)

        # 1. the hybrid alone
        got, names = run("1", HYBRID, "about")
        if got:
            out["1: a login by the hybrid (s)"] = round(got[0], 3)
            out["1: the client's log names"] = names
            if got[1] != 0 or "a kernel written in cancho" not in got[2] or names != [HYBRID]:
                fails.append("1: the hybrid alone: %r, %r" % (got[1:], names))
        about = got[2] if got else None

        # 3. the other exchange alone, and the same bytes
        got, names = run("3", CURVE, "about")
        if got:
            out["3: a login by curve25519-sha256 (s)"] = round(got[0], 3)
            if got[1] != 0 or got[2] != about or names != [CURVE]:
                fails.append("3: curve25519-sha256 alone: %r, %r" % (got[1:], names))

        # 2. new keys while a shell is typed into
        plain, _ = run("2", HYBRID, None)
        got, names = run("2", HYBRID, None, rekey=512)
        if plain and got:
            out["2: lines that came back"] = got[2].count("of the hybrid's check of new keys")
            out["2: exchanges in the session"] = len(names)
            if got[1] != plain[1] or got[2] != plain[2] or out["2: lines that came back"] < 60 or len(names) < 2 or set(names) != {HYBRID}:
                fails.append("2: new keys in a session: %r, status %r, exchanges %r" % (got[2][-200:], got[1], names))
    finally:
        qemu.kill()
        qemu.wait()
    out["failed"] = fails
    print(json.dumps(out))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
