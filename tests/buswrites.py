#!/usr/bin/env python3
"""buswrites.py <file>: what the board put on the servo bus, read by another implementation.

The file is every byte the board sent (BUSLOG= of test.sh). It is cut into instruction packets
(FF FF id length instruction parameters checksum), each checksum verified, and printed a line a
packet that changes a servo: `write <id> <address> <value>` for a WRITE, and the same for each
servo of a SYNC WRITE. Then `<x> writes outside the list`: the list of docs/wheels-tower.md, section 5, of what
may be written at all (ids 1 to 8: registers 40, 41, 42, 48, the gripper (6) since docs/gripper.md; ids 9 and 10: 40, 41, 46, 48). Last,
`<n> packets, <w> that write, <b> bytes that are no packet`.
It shares no code with cancho-os or cancho-robot.
"""
import sys

# what may be written, by id (docs/wheels-tower.md, section 5)
ALLOWED = {**{i: {40, 41, 42, 48} for i in (1, 2, 3, 4, 5, 6, 7, 8)}, 9: {40, 41, 46, 48}, 10: {40, 41, 46, 48}}

NAMES = {1: "ping", 2: "read", 3: "write", 4: "reg-write", 5: "action", 0x82: "sync-read", 0x83: "sync-write"}


def main():
    data = open(sys.argv[1], "rb").read()
    at = packets = writes = stray = outside = 0
    while at < len(data):
        if data[at:at + 2] != b"\xff\xff" or at + 4 > len(data):
            stray += 1
            at += 1
            continue
        ident, length = data[at + 2], data[at + 3]
        end = at + 4 + length
        if length < 2 or end > len(data) or (~sum(data[at + 2:end - 1])) & 0xFF != data[end - 1]:
            stray += 1
            at += 1
            continue
        instruction, params = data[at + 4], data[at + 5:end - 1]
        packets += 1
        if instruction in (3, 4):
            writes += 1
            value = int.from_bytes(params[1:], "little")
            print(f"{NAMES[instruction]} {ident} {params[0]} {value}")
            if instruction != 3 or params[0] not in ALLOWED.get(ident, set()) or len(params) not in (2, 3):
                outside += 1
        elif instruction == 0x83:
            writes += 1
            each = params[1]
            for b in range(2, len(params), each + 1):
                print(f"sync-write {params[b]} {params[0]} {int.from_bytes(params[b + 1:b + 1 + each], 'little')}")
                outside += 1
        elif instruction == 5:
            writes += 1
            print(f"action {ident}")
            outside += 1
        elif instruction not in NAMES:
            writes += 1
            print(f"unknown {ident} {instruction}")
            outside += 1
        at = end
    print(f"{outside} writes outside the list")
    print(f"{packets} packets, {writes} that write, {stray} bytes that are no packet")


if __name__ == "__main__":
    main()
