#!/usr/bin/env python3
"""The hybrid key exchange on the kernel judged by OpenSSH's own client (docs/ssh.md, "The hybrid key exchange"), where
tests/hybrid.py judges it by asyncssh. Needs OpenSSH 10 or later, whose default first exchange is the hybrid.

  python3 tests/openssh_pq.py OWNER [KERNEL]

OWNER is the private key built into the image (AUTHORIZED=OWNER.pub). Boots the kernel in QEMU as `virt`, and:

  1. OpenSSH with nothing said about the exchange logs in, `about` answers, and its log (-v) says the exchange was
     mlkem768x25519-sha256: what a person who types `ssh` gets;
  2. with `KexAlgorithms=mlkem768x25519-sha256` and `RekeyLimit=1K`, sixty lines typed into a shell come back as a
     session that never asks for new keys gives them, and the log names the hybrid for every exchange, more than one:
     the second exchange of a session, made by the hybrid;
  3. with `KexAlgorithms=curve25519-sha256` the same login works, and its log names that.

Exits 1 if OpenSSH is older than 10 (it would have shown nothing) or if any of that did not hold. Prints one JSON line.
"""
import json, os, re, subprocess, sys, time

PORT = int(os.environ.get("SSH_PORT", "5522"))
HYBRID = "mlkem768x25519-sha256"
CURVE = "curve25519-sha256"


def ssh(owner, options, line, typed=None):
    args = ["ssh", "-v", "-p", str(PORT), "-i", owner, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "ConnectTimeout=20"]
    for o in options:
        args += ["-o", o]
    args.append("cancho@127.0.0.1")
    if line:
        args.append(line)
    t = time.monotonic()
    r = subprocess.run(args, input=(typed or "").encode(), capture_output=True, timeout=120)
    log = r.stderr.decode("latin-1")
    return {"status": r.returncode, "out": r.stdout.decode("latin-1"), "seconds": round(time.monotonic() - t, 2),
            "exchanges": re.findall(r"debug1: kex: algorithm: (\S+)", log)}


def main():
    owner = sys.argv[1]
    kernel = sys.argv[2] if len(sys.argv) > 2 else "build/kernel-virt.elf"
    version = subprocess.run(["ssh", "-V"], capture_output=True).stderr.decode().strip()
    m = re.match(r"OpenSSH_(\d+)\.", version)
    if not m or int(m.group(1)) < 10:
        print(json.dumps({"openssh": version, "failed": ["OpenSSH 10 or later is needed: nothing was shown"]}))
        return 1
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:%d-10.0.0.2:22" % PORT,
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    fails = []
    out = {"openssh": version}
    try:
        time.sleep(2)
        for line in [b"net up", b"net ssh on"]:
            qemu.stdin.write(line + b"\r")
            qemu.stdin.flush()
            time.sleep(2)
        # 1. nothing said about the exchange
        a = ssh(owner, [], "about")
        out["default"] = {k: a[k] for k in ("status", "seconds", "exchanges")}
        if a["status"] != 0 or "a kernel written in cancho" not in a["out"] or a["exchanges"] != [HYBRID]:
            fails.append("1: OpenSSH's default did not log in by the hybrid: %r" % out["default"])
        # 2. the hybrid only, new keys every kilobyte
        typed = "".join("echo line %02d of OpenSSH's check of new keys\n" % i for i in range(60)) + "exit\n"
        plain = ssh(owner, ["KexAlgorithms=" + HYBRID], None, typed)
        again = ssh(owner, ["KexAlgorithms=" + HYBRID, "RekeyLimit=1K"], None, typed)
        out["rekey"] = {"status": again["status"], "seconds": again["seconds"], "exchanges": again["exchanges"],
                        "bytes": len(again["out"]), "same": again["out"] == plain["out"]}
        if (plain["status"] != 0 or again["status"] != 0 or again["out"] != plain["out"] or "line 59 of" not in again["out"]
                or len(again["exchanges"]) < 2 or set(again["exchanges"]) != {HYBRID}):
            fails.append("2: new keys inside a session were not all by the hybrid, or the bytes differ: %r" % out["rekey"])
        # 3. the classical exchange still logs in
        c = ssh(owner, ["KexAlgorithms=" + CURVE], "about")
        out["curve"] = {k: c[k] for k in ("status", "seconds", "exchanges")}
        if c["status"] != 0 or "a kernel written in cancho" not in c["out"] or c["exchanges"] != [CURVE]:
            fails.append("3: curve25519-sha256 alone did not log in: %r" % out["curve"])
    finally:
        qemu.kill()
        qemu.wait()
    out["failed"] = fails
    print(json.dumps(out))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
