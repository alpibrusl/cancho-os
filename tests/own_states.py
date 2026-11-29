#!/usr/bin/env python3
"""What a power cut may leave of `pages`'s page file (docs/own-files.md, "A power cut, at each moment").

  python3 tests/own_states.py P

P is `DB/P` as another system's reader took it off a volume cut in the middle of `pages DB` (or nothing, if the cut came
before it was made). The states the file passes through are made here, from what `pages` does (src/pages.cho), with
nothing of ours. A cut may leave the file only at a length one of those states has, and each of its sectors, up to that
length, as that sector is in one of the states: a sector is written whole or not at all, so a cut between two writes
leaves each sector old or new, and never what was in a cluster before the file had it. Exits 1 if not.
"""
import sys


def page(seed, n=4096):
    return bytes((i * 7 + seed * 31 + i // 251) & 255 for i in range(n))


def states():
    f = bytearray()
    out = [bytes(f)]

    def at(off, data):
        nonlocal f
        if len(f) < off:
            f += bytes(off - len(f))
        end = off + len(data)
        if len(f) < end:
            f += bytes(end - len(f))
        f[off:end] = data
        out.append(bytes(f))

    def size(n):
        nonlocal f
        if n < len(f):
            f = f[:n]
        else:
            f += bytes(n - len(f))
        out.append(bytes(f))

    at(0, page(1))
    at(4096, page(2))
    at(3 * 4096, page(3))
    at(4096 + 500, page(4)[:300])
    size(2 * 4096 + 1000)
    size(5 * 4096)
    at(5 * 4096 - 10, page(5)[:20])
    return out


def main():
    try:
        got = open(sys.argv[1], "rb").read()
    except FileNotFoundError:
        print("no P: the cut came before it was made")
        return 0
    history = states()
    if len(got) not in {len(s) for s in history}:
        print("P is %d bytes, a length no state of it has" % len(got))
        return 1
    for i in range(0, len(got), 512):
        mine = got[i:i + 512]
        if not any(s[i:i + len(mine)] == mine for s in history if len(s) > i):
            print("P's sector %d (bytes %d..) is in no state of the file" % (i // 512, i))
            return 1
    print("P is %d bytes, every sector of it as a state of the file has it" % len(got))
    return 0


if __name__ == "__main__":
    sys.exit(main())
