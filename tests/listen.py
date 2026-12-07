#!/usr/bin/env python3
"""A program file that listens (docs/db.md, section 6, slices 1 and 2), judged from another machine.

  python3 tests/listen.py KEY DISK [KERNEL]

DISK (written to: the yes is kept there) holds LISTEN.ELF with its row (`net_in "7000"`, `poll`, `conn_*`), NOPORT.ELF
with the same row less its port, and BARE.ELF, LISTEN's code with no row. QEMU `virt` boots the kernel with port 22
and ports 7000 and 7001 forwarded from this machine. At the console: NOPORT's row is refused by `approve` and says why;
LISTEN's is shown, and the yes given with the digits tests/approval.py makes. Over one session of OpenSSH's client:
`start LISTEN.ELF 7000`; twenty connections from this machine's stack at once, each given back its own 1 KiB; `end`
of it, and every connection sees its end. Then LISTEN on 7001, a port its own bound does not hold: the compiler's check
stops it (a trap) before the kernel is asked; and BARE on 7000, lent nothing: the kernel answers -13 at `listener`, and
the file says so. Nothing answers on either. One JSON line; exit 1 if anything is not so.
"""
import hashlib, json, os, socket, subprocess, sys, threading, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from turns import Lines

HERE = 5570  # this machine's port for the board's 7000; 5571 for its 7001


class Console:
    """The serial console's output, kept as it comes."""

    def __init__(self, f):
        self.text = b""
        self.lock = threading.Lock()
        threading.Thread(target=self.read, args=(f,), daemon=True).start()

    def read(self, f):
        while True:
            more = os.read(f.fileno(), 65536)
            if not more:
                return
            with self.lock:
                self.text += more

    def wait(self, word, since, limit):
        end = time.monotonic() + limit
        while time.monotonic() < end:
            with self.lock:
                got = self.text[since:]
            if word.encode() in got:
                return got.decode("utf-8", "replace")
            time.sleep(0.2)
        return None

    def mark(self):
        with self.lock:
            return len(self.text)


def finished(ssh, lines, program, limit=30):
    """`programs`' line for `program` once it is not running."""
    deadline = time.monotonic() + limit
    while time.monotonic() < deadline:
        ssh.stdin.write(b"programs\n")
        done = [l for l in lines.block('"command":"programs"', 30) if '"program":%d,' % program in l and '"state":"running"' not in l]
        if done:
            return json.loads(done[0])
        time.sleep(0.5)
    return {}


def answered(port):
    """Whether anything on the board answers on this machine's `port`: one byte sent, the same one back."""
    try:
        c = socket.create_connection(("127.0.0.1", port), timeout=5)
        c.sendall(b"?")
        c.settimeout(5)
        back = c.recv(1)
        c.close()
        return back == b"?"
    except OSError:
        return False


def main():
    key, disk = sys.argv[1:3]
    kernel = sys.argv[3] if len(sys.argv) > 3 else "build/kernel-virt.elf"
    row = os.path.join(os.path.dirname(disk), "LISTEN.ROW")
    elf = os.path.join(os.path.dirname(disk), "LISTEN.ELF")
    digits = hashlib.sha256(hashlib.sha256(open(elf, "rb").read()).hexdigest().encode() + b"\n" + open(row, "rb").read()).hexdigest()[:16]
    qemu = subprocess.Popen(
        ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a57", "-m", "3G", "-global", "virtio-mmio.force-legacy=false",
         "-netdev", "user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5523-10.0.0.2:22,"
         "hostfwd=tcp:127.0.0.1:%d-10.0.0.2:7000,hostfwd=tcp:127.0.0.1:%d-10.0.0.2:7001" % (HERE, HERE + 1),
         "-device", "virtio-net-device,netdev=n0", "-device", "virtio-rng-device",
         "-drive", "file=%s,format=raw,if=none,id=d0" % disk, "-device", "virtio-blk-device,drive=d0",
         "-kernel", kernel, "-serial", "stdio", "-display", "none", "-monitor", "none"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    console = Console(qemu.stdout)
    result = {}
    ok = True

    def typed(line, word, limit=20):
        at = console.mark()
        qemu.stdin.write(line.encode() + b"\r")
        qemu.stdin.flush()
        return console.wait(word, at, limit)

    try:
        time.sleep(2)
        typed("net up", "\n")
        time.sleep(2)
        typed("net ssh on", "\n")
        time.sleep(2)
        # the console: a row that uses connections and names no port is refused, and says why
        got = typed("approve NOPORT.ELF", "names no port", 20) or ""
        result["noport_refused"] = "names no port it answers on" in got
        got = typed("approve LISTEN.ELF", "to say yes", 20) or ""
        result["listen_shown"] = ("approve LISTEN.ELF " + digits) in got
        got = typed("approve LISTEN.ELF " + digits, "LISTEN.ELF", 20)
        time.sleep(1)
        aelf = os.path.join(os.path.dirname(disk), "AGAIN.ELF")
        arow = os.path.join(os.path.dirname(disk), "AGAIN.ROW")
        again_digits = hashlib.sha256(hashlib.sha256(open(aelf, "rb").read()).hexdigest().encode() + b"\n" + open(arow, "rb").read()).hexdigest()[:16]
        typed("approve AGAIN.ELF", "to say yes", 20)
        typed("approve AGAIN.ELF " + again_digits, "AGAIN.ELF", 20)
        time.sleep(1)
        got = typed("approve", "listen:7000", 20) or ""
        result["listen_lent"] = "LISTEN.ELF listen:7000" in got
        ssh = subprocess.Popen(
            ["ssh", "-T", "-p", "5523", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=no",
             "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=20", "cancho@127.0.0.1"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
        lines = Lines(ssh.stdout)
        heard = result.setdefault("session", [])
        nxt = lines.next
        lines.next = lambda limit: (lambda l: (heard.append(l), l)[1])(nxt(limit))
        lines.until(lambda l: "`exit` leaves" in l, 30)
        ssh.stdin.write(b"start LISTEN.ELF 7000\n")
        started = json.loads(lines.until(lambda l: '"command":"start"' in l, 30))
        serving = started["data"]["program"]
        clients = []
        deadline = time.monotonic() + 20
        while not clients and time.monotonic() < deadline:
            try:
                first = socket.create_connection(("127.0.0.1", HERE), timeout=30)
                first.sendall(b"?")
                first.settimeout(5)
                if first.recv(1) == b"?":
                    clients = [first]
                else:
                    first.close()
            except OSError:
                time.sleep(0.5)
        clients += [socket.create_connection(("127.0.0.1", HERE), timeout=30) for _ in range(20 - len(clients))]
        sent = [os.urandom(1024) for _ in clients]
        got = [b""] * len(clients)

        def talk(i):
            data = b""
            try:
                clients[i].settimeout(30)
                clients[i].sendall(sent[i])
                while len(data) < len(sent[i]):
                    more = clients[i].recv(4096)
                    if not more:
                        break
                    data += more
            except OSError:
                pass
            got[i] = data

        threads = [threading.Thread(target=talk, args=(i,)) for i in range(len(clients))]
        began = time.monotonic()
        for t in threads:
            t.start()
        for t in threads:
            t.join(60)
        result["twenty_echoed"] = sum(1 for i in range(len(clients)) if got[i] == sent[i])
        result["twenty_ms"] = round((time.monotonic() - began) * 1000)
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
        # a port the row does not name: the program holds `Ports("7000")`, and the compiler's bound stops it (a trap)
        # before the kernel is asked; nothing answers on 7001
        ssh.stdin.write(b"start LISTEN.ELF 7001\n")
        program = json.loads(lines.until(lambda l: '"command":"start"' in l, 30))["data"]["program"]
        line = finished(ssh, lines, program)
        result["other_port"] = {"state": line.get("state"), "why": line.get("why"), "answered": answered(HERE + 1)}
        # a file with no row: lent nothing, so the kernel answers -13 at `listener`, and the file says so
        ssh.stdin.write(b"start BARE.ELF 7000\n")
        program = json.loads(lines.until(lambda l: '"command":"start"' in l, 30))["data"]["program"]
        line = finished(ssh, lines, program)
        ssh.stdin.write(b"said %d\n" % program)
        words = lines.until(lambda l: "not listening" in l, 30)
        result["no_row"] = {"state": line.get("state"), "value": line.get("value"), "said": words, "answered": answered(HERE)}
        # the engine's shape: made not to wait, it answers its first client with nobody else coming, then twenty at once
        ssh.stdin.write(b"start AGAIN.ELF 7000\n")
        program = json.loads(lines.until(lambda l: '"command":"start"' in l, 30))["data"]["program"]
        first = None
        deadline = time.monotonic() + 20
        while first is None and time.monotonic() < deadline:
            try:
                first = socket.create_connection(("127.0.0.1", HERE), timeout=10)
            except OSError:
                time.sleep(0.5)
        alone = os.urandom(1024)
        back = b""
        try:
            first.sendall(alone)
            first.settimeout(10)
            while len(back) < len(alone):
                more = first.recv(4096)
                if not more:
                    break
                back += more
        except OSError:
            pass
        result["again_first_alone"] = back == alone
        more_clients = [socket.create_connection(("127.0.0.1", HERE), timeout=30) for _ in range(20)]
        bytes_out = [os.urandom(1024) for _ in more_clients]
        bytes_in = [b""] * len(more_clients)

        def again_talk(i):
            data = b""
            try:
                more_clients[i].settimeout(30)
                more_clients[i].sendall(bytes_out[i])
                while len(data) < len(bytes_out[i]):
                    chunk = more_clients[i].recv(4096)
                    if not chunk:
                        break
                    data += chunk
            except OSError:
                pass
            bytes_in[i] = data

        threads = [threading.Thread(target=again_talk, args=(i,)) for i in range(len(more_clients))]
        for t in threads:
            t.start()
        for t in threads:
            t.join(60)
        result["again_twenty_echoed"] = sum(1 for i in range(len(more_clients)) if bytes_in[i] == bytes_out[i])
        ssh.stdin.write(b"end %d\n" % program)
        lines.until(lambda l: '"command":"end"' in l, 30)
        for c in [first] + more_clients:
            c.close()
        finished(ssh, lines, program)
        ssh.stdin.write(b"said %d\n" % program)
        peers = []
        try:
            while len(peers) < 21:
                l = lines.next(10)
                if l.startswith("peer ") or l.startswith("again: "):
                    peers.append(l)
        except SystemExit:
            pass
        result["again_peers"] = len([p for p in peers if p.startswith("peer 10.0.0.")])
        result["again_waits"] = [p for p in peers if p.startswith("again: ")]
        result["again_peer_sample"] = peers[:2]
        ssh.stdin.write(b"exit\n")
        ssh.stdin.close()
        ssh.wait(10)
    except SystemExit as e:
        result["stopped"] = str(e)
        ok = False
    finally:
        time.sleep(1)
        qemu.kill()
        qemu.wait()
        with open(os.path.join(os.path.dirname(disk), "console.txt"), "wb") as f:
            f.write(console.text)
    session = result.pop("session", [])
    with open(os.path.join(os.path.dirname(disk), "session.txt"), "w") as f:
        f.write("\n".join(session) + "\n")
    print(json.dumps(result))
    ok = ok and result.get("noport_refused") and result.get("listen_shown") and result.get("listen_lent") \
        and result.get("twenty_echoed") == 20 and result.get("end_changed") and result.get("ends_seen") == 20 \
        and result.get("other_port") == {"state": "failed", "why": "trap", "answered": False} \
        and result.get("again_first_alone") and result.get("again_twenty_echoed") == 20 and result.get("again_peers") == 21 \
        and result.get("again_waits") == [] \
        and result.get("no_row") == {"state": "ended", "value": 1, "said": "listen: not listening: not granted (net.not-granted)", "answered": False}
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
