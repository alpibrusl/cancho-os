#!/usr/bin/env python3
"""readarm.py <port> [last id]: read each servo's present position, and nothing else.

A second reader for docs/usb.md's "a pose checked against another reading": it shares no code
with cancho-os or cancho-robot. It can build two packets only, PING (instruction 1) and READ
(instruction 2) of register 56, two bytes. There is no code here that writes a register.
"""
import sys
import time

import serial

PING, READ = 1, 2
ALLOWED = (PING, READ)


def packet(ident, instruction, params=()):
    if instruction not in ALLOWED:
        raise SystemExit("refused: this script only reads")
    body = [ident, len(params) + 2, instruction, *params]
    return bytes([0xFF, 0xFF, *body, (~sum(body)) & 0xFF])


def answer(port, want):
    """The status packet: ff ff id len err params.. chk. None when it does not come whole."""
    got = b""
    end = time.monotonic() + 0.1
    while time.monotonic() < end:
        got += port.read(64)
        at = got.find(b"\xff\xff")
        if at >= 0 and len(got) >= at + 4:
            n = got[at + 3]
            if len(got) >= at + 4 + n:
                frame = got[at + 2 : at + 4 + n]
                if (~sum(frame[:-1])) & 0xFF != frame[-1]:
                    return None
                return frame[2], frame[3:-1]  # the error byte, the parameters
    return None


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    last = int(sys.argv[2]) if len(sys.argv) > 2 else 8
    port = serial.Serial(sys.argv[1], 1000000, timeout=0.01)
    for ident in range(1, last + 1):
        port.reset_input_buffer()
        port.write(packet(ident, READ, (56, 2)))
        a = answer(port, ident)
        if a is None:
            print(f"servo {ident}: no answer")
        else:
            err, params = a
            if len(params) != 2:
                print(f"servo {ident}: an answer of {len(params)} bytes")
            else:
                print(f"servo {ident}: position {params[0] | params[1] << 8}" + (f" (error byte {err:02x})" if err else ""))


if __name__ == "__main__":
    main()
