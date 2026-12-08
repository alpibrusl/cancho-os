#!/usr/bin/env python3
"""What is outside the kernel in a USB test (test.sh, docs/usb.md): a person at QEMU's keyboard, or a servo
behind QEMU's serial adapter.

    python3 tests/usb/peer.py keys <qmp socket> a b shift-c     press and let go each key, through QEMU's monitor
                                                                (`a=1500` holds it 1,500 ms)
    python3 tests/usb/peer.py servo <socket>                    answer as servos 1 to 6, 9 and 10 would (`bad` after it: servo 3 holds a range that is backwards): a ping
                                                                (ff ff id 02 01 sum) with ff ff id 02 00 sum, a
                                                                read of the position with 2000 + 10 * id ticks
    python3 tests/usb/peer.py sim <socket> <simulator> [log]    the simulated servos the second serial port has
                                                                (build/servos, which take writes) behind the adapter
                                                                instead, every byte the board sent kept in `log`
"""
import json, os, socket, sys, time


def connect(path):
    for _ in range(50):
        try:
            s = socket.socket(socket.AF_UNIX)
            s.connect(path)
            return s
        except OSError:
            time.sleep(0.1)
    sys.exit("no socket at " + path)


def keys(path, names):
    s = connect(path)
    f = s.makefile("rw")
    f.readline()
    f.write(json.dumps({"execute": "qmp_capabilities"}) + "\n")
    f.flush()
    f.readline()
    for name in names:
        # `a=1500` holds the key for 1,500 ms (for the keys that repeat); 60 ms when no time is given
        name, _, held = name.partition("=")
        hold = int(held) if held else 60
        chord = [{"type": "qcode", "data": k} for k in name.split("-")]
        f.write(json.dumps({"execute": "send-key", "arguments": {"keys": chord, "hold-time": hold}}) + "\n")
        f.flush()
        f.readline()
        time.sleep(0.19 + hold / 1000)


def servo(path, bad=False):
    s = connect(path)
    got = b""
    while True:
        more = s.recv(64)
        if not more:
            return
        got += more
        while len(got) >= 6:
            if got[0] == 0xff and got[1] == 0xff and got[3] == 2 and got[4] == 1:
                ident = got[2]
                if ident <= 6 or ident in (9, 10):
                    s.sendall(bytes([0xff, 0xff, ident, 2, 0, 0xff & ~(ident + 2)]))
                got = got[6:]
            elif got[0] == 0xff and got[1] == 0xff and got[3] == 4 and got[4] == 2:
                # READ of two bytes at 56 (the present position): servo `ident` is at 2000 + 10 * ident ticks
                if len(got) < 8:
                    break
                ident, ticks = got[2], 2000 + 10 * got[2]
                there = ident <= 6 or ident in (9, 10)
                if there and got[5] == 56 and got[6] == 2:
                    body = [ident, 4, 0, ticks & 255, ticks >> 8]
                    s.sendall(bytes([0xff, 0xff] + body + [0xff & ~sum(body)]))
                elif there and got[5] == 9 and got[6] == 4:
                    # READ of the range a calibration left: one real arm's joints 1 to 4, the whole turn for the others
                    low, high = {1: (884, 3460), 2: (1056, 3116), 3: (885, 3057), 4: (2060, 3773)}.get(ident, (0, 4095))
                    if bad and ident == 3:
                        low, high = high, low  # a range no arm has: the kernel must compute nothing from it
                    body = [ident, 6, 0, low & 255, low >> 8, high & 255, high >> 8]
                    s.sendall(bytes([0xff, 0xff] + body + [0xff & ~sum(body)]))
                elif there and got[5] == 33 and got[6] == 1:
                    # READ of the mode: 9 and 10 turn at a speed (wheels), the others go to a place
                    body = [ident, 3, 0, 1 if ident > 6 else 0]
                    s.sendall(bytes([0xff, 0xff] + body + [0xff & ~sum(body)]))
                got = got[8:]
            else:
                got = got[1:]


def sim(path, program, log):
    """Bytes from the adapter to the simulator and back, as test.sh's pipes do for the second serial port."""
    import subprocess, threading
    s = connect(path)
    p = subprocess.Popen(program.split(), stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
    kept = open(log, "wb", buffering=0) if log else None

    def back():
        while True:
            more = os.read(p.stdout.fileno(), 64)
            if not more:
                return
            s.sendall(more)

    threading.Thread(target=back, daemon=True).start()
    while True:
        more = s.recv(64)
        if not more:
            p.stdin.close()
            return
        if kept:
            kept.write(more)
        p.stdin.write(more)


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "keys":
        keys(sys.argv[2], sys.argv[3:])
    elif len(sys.argv) >= 3 and sys.argv[1] == "servo":
        servo(sys.argv[2], sys.argv[3:] == ["bad"])
    elif len(sys.argv) >= 4 and sys.argv[1] == "sim":
        sim(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "")
    else:
        sys.exit(__doc__)
