#!/usr/bin/env python3
"""A program that serves (docs/programs.md, section 14), judged from another machine.

  python3 tests/serve.py KEY DISK A.BIN [KERNEL]

boots the kernel in QEMU as `virt` with DISK (read only; A.BIN is the bytes of its file A.BIN, for `hash`), port 22 and
port 7000 forwarded from this machine, and QEMU's network captured (filter-dump). Over one session of OpenSSH's client
it starts `serve 7000`; twenty connections from this machine's stack at once each send their own 1 KiB and must be
given back the same; meanwhile the session lists the volume, starts `hash A.BIN`, and asks `about` a hundred times,
each timed here. Then the time to echo 1 KiB on one connection while nineteen are open, a hundred times. Then `end` of
`serve`: every connection must see its end, and the capture must have a RST from port 7000 for each. One JSON line;
exit 1 if anything is not so.
"""
import hashlib, json, os, socket, struct, subprocess, sys, threading, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from turns import Lines


def main():
    key, disk, a = sys.argv[1:4]
    kernel = sys.argv[4] if len(sys.argv) > 4 else "build/kernel-virt.elf"
    want = hashlib.sha256(open(a, "rb").read()).hexdigest()
    dump = os.path.abspath("build/serve.pcap")
    if os.path.exists(dump):
        os.remove(dump)
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "1G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22,hostfwd=tcp:127.0.0.1:7000-10.0.0.2:7000",
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-object", "filter-dump,id=f0,netdev=n0,file=%s" % dump,
         "-drive", "file=%s,format=raw,if=none,id=d0,readonly=on" % disk, "-device", "virtio-blk-device,drive=d0",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    result = {}
    ok = True
    try:
        time.sleep(2)
        for typed in (b"net up\r", b"net ssh on\r"):
            qemu.stdin.write(typed)
            qemu.stdin.flush()
            time.sleep(2)
        ssh = subprocess.Popen(
            ["ssh", "-T", "-p", "5522", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=no",
             "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20", "cancho@127.0.0.1"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
        lines = Lines(ssh.stdout)
        lines.until(lambda l: "`exit` leaves" in l, 30)
        ssh.stdin.write(b"start serve 7000\n")
        started = json.loads(lines.until(lambda l: '"command":"start"' in l, 30))
        serving = started["data"]["program"]
        result["listens"] = started["data"].get("listens")
        # twenty at once, each its own bytes
        clients = [socket.create_connection(("127.0.0.1", 7000), timeout=30) for _ in range(20)]
        sent = [os.urandom(1024) for _ in clients]
        got = [b""] * len(clients)

        def talk(i):
            clients[i].sendall(sent[i])
            data = b""
            while len(data) < len(sent[i]):
                more = clients[i].recv(4096)
                if not more:
                    break
                data += more
            got[i] = data

        threads = [threading.Thread(target=talk, args=(i,)) for i in range(len(clients))]
        began = time.monotonic()
        for t in threads:
            t.start()
        # meanwhile, in the session: the volume, a hash started, and `about` timed
        ssh.stdin.write(b"ls\n")
        listed = lines.until(lambda l: "A.BIN" in l, 30)
        ssh.stdin.write(b"start hash A.BIN\n")
        hashing = json.loads(lines.until(lambda l: '"command":"start"' in l, 30))["data"]["program"]
        about = []
        for _ in range(100):
            t0 = time.monotonic()
            ssh.stdin.write(b"about\n")
            lines.until(lambda l: l.startswith("cancho-os "), 30)
            about.append((time.monotonic() - t0) * 1000)
        for t in threads:
            t.join(60)
        result["twenty_echoed"] = sum(1 for i in range(len(clients)) if got[i] == sent[i])
        result["twenty_ms"] = round((time.monotonic() - began) * 1000)
        # 1 KiB on one connection while nineteen are open
        echo = []
        one = clients[0]
        for _ in range(100):
            data = os.urandom(1024)
            t0 = time.monotonic()
            one.sendall(data)
            back = b""
            while len(back) < len(data):
                more = one.recv(4096)
                if not more:
                    break
                back += more
            echo.append((time.monotonic() - t0) * 1000)
            if back != data:
                ok = False
        ssh.stdin.write(b"programs\n")
        listed = lines.block('"command":"programs"', 30)
        serve_line = [l for l in listed if '"program":%d,' % serving in l]
        result["connections_listed"] = json.loads(serve_line[0]).get("connections") if serve_line else None
        # the hash, when it has ended
        hexes = []
        deadline = time.monotonic() + 120
        while not hexes and time.monotonic() < deadline:
            ssh.stdin.write(b"programs\n")
            done = [l for l in lines.block('"command":"programs"', 30) if '"program":%d,' % hashing in l and '"state":"ended"' in l]
            if done:
                ssh.stdin.write(b"said %d\n" % hashing)
                hexes = [json.loads(l)["hex"] for l in lines.block('"command":"hash"', 30) if '"type":"hash"' in l]
            else:
                time.sleep(0.5)
        result["hash_right"] = hexes == [want]
        # `end`: every connection sees its end
        ssh.stdin.write(b"end %d\n" % serving)
        ended = json.loads(lines.until(lambda l: '"command":"end"' in l, 30))
        result["end_changed"] = ended["data"]["changed"]
        seen = 0
        for c in clients:
            try:
                c.settimeout(10)
                if c.recv(10) == b"":
                    seen += 1
            except (ConnectionResetError, BrokenPipeError):
                seen += 1
            except socket.timeout:
                pass
            c.close()
        result["ends_seen"] = seen
        ssh.stdin.write(b"exit\n")
        ssh.stdin.close()
        ssh.wait(10)
    finally:
        time.sleep(1)
        qemu.kill()
        qemu.wait()
    result["resets_in_capture"] = resets(dump, 7000)
    about.sort()
    echo.sort()
    result["about_ms"] = {"median": round(about[49], 1), "p95": round(about[94], 1), "max": round(about[-1], 1)}
    result["echo_1k_ms"] = {"median": round(echo[49], 1), "p95": round(echo[94], 1), "max": round(echo[-1], 1)}
    print(json.dumps(result))
    ok = ok and result["twenty_echoed"] == 20 and result["hash_right"] and result["end_changed"] and result["ends_seen"] == 20 \
        and result["resets_in_capture"] >= 20 and result["listens"] == [7000] and result["connections_listed"] == 20
    sys.exit(0 if ok else 1)


def resets(path, port):
    """How many distinct connections the capture has a RST from 10.0.0.2:`port` for (pcap, Ethernet frames)."""
    data = open(path, "rb").read()
    at = 24
    seen = set()
    while at + 16 <= len(data):
        incl = struct.unpack("<I", data[at + 8:at + 12])[0]
        frame = data[at + 16:at + 16 + incl]
        at += 16 + incl
        if len(frame) < 54 or frame[12:14] != b"\x08\x00" or frame[23] != 6:
            continue
        ihl = (frame[14] & 15) * 4
        src = frame[26:30]
        tcp = frame[14 + ihl:]
        sport, dport = struct.unpack("!HH", tcp[0:4])
        flags = tcp[13]
        if src == bytes([10, 0, 0, 2]) and sport == port and flags & 4:
            seen.add(dport)
    return len(seen)


if __name__ == "__main__":
    main()
