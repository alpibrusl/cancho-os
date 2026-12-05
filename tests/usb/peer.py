#!/usr/bin/env python3
"""What is outside the kernel in a USB test (test.sh, docs/usb.md): a person at QEMU's keyboard, or a servo
behind QEMU's serial adapter.

    python3 tests/usb/peer.py keys <qmp socket> a b shift-c     press and let go each key, through QEMU's monitor
                                                                (`a=1500` holds it 1,500 ms)
    python3 tests/usb/peer.py servo <socket>                    answer as servos 1 to 6 would: a ping
                                                                (ff ff id 02 01 sum) with ff ff id 02 00 sum, a
                                                                read of the position with 2000 + 10 * id ticks
"""
import json, socket, sys, time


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


def servo(path):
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
                if ident <= 6:
                    s.sendall(bytes([0xff, 0xff, ident, 2, 0, 0xff & ~(ident + 2)]))
                got = got[6:]
            elif got[0] == 0xff and got[1] == 0xff and got[3] == 4 and got[4] == 2:
                # READ of two bytes at 56 (the present position): servo `ident` is at 2000 + 10 * ident ticks
                if len(got) < 8:
                    break
                ident, ticks = got[2], 2000 + 10 * got[2]
                if ident <= 6 and got[5] == 56 and got[6] == 2:
                    body = [ident, 4, 0, ticks & 255, ticks >> 8]
                    s.sendall(bytes([0xff, 0xff] + body + [0xff & ~sum(body)]))
                got = got[8:]
            else:
                got = got[1:]


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "keys":
        keys(sys.argv[2], sys.argv[3:])
    elif len(sys.argv) == 3 and sys.argv[1] == "servo":
        servo(sys.argv[2])
    else:
        sys.exit(__doc__)
