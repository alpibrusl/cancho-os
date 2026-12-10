#!/usr/bin/env python3
"""The record's lines a lent key made, checked against the tokens the board kept (docs/lending.md, section 14).

    checklent.py LOG.TXT LENT.TXT

A line a lent key made ends, before its chain, with `token:` and the first sixteen digits of the token's id. Each such
line must name a token LENT.TXT holds; the token's holder must be the key the line names; and a line that changed a
file must be one that every block of the token lends: its target (and, for `rename`, the name it came from) matched by
a pattern of an effect that does it. Lines a refusal, `lend` or `lend --no` made need no effect. Any other action is
printed as not judged. Exit 0 if every line holds, 1 if one does not.

A second reader, for tests: it shares nothing with the board's (src/lent.cho, cancho-token's token.cho). It does not
check signatures or times; the board did that when it took the token, and section 14 is what it checked."""
import hashlib
import struct
import sys

WORDS = (16, 17, 18)  # read: write: own:, which cover P and what is under it
DOES = {
    "write": {17, 18, 20, 21}, "put": {17, 18, 20, 21}, "copy": {17, 18, 20, 21}, "append": {17, 18, 21},
    "remove": {17, 18}, "mkdir": {17, 18}, "rename": {17, 18, 22},
}
FREE = ("lend", "unlend")


def tokens(path):
    out = {}
    for line in open(path, encoding="latin-1").read().split("\n"):
        line = line.strip()
        if not line:
            continue
        tk = bytes.fromhex(line)
        n = struct.unpack(">I", tk[:4])[0]
        at, blocks = 4, []
        for _ in range(n):
            start = at + 32
            sl = struct.unpack(">H", tk[start:start + 2])[0]
            at = start + 2 + sl
            ne = struct.unpack(">I", tk[at:at + 4])[0]
            at += 4
            effects = []
            for _ in range(ne):
                kind = tk[at]
                tl = struct.unpack(">H", tk[at + 1:at + 3])[0]
                effects.append((kind, tk[at + 3:at + 3 + tl].decode("latin-1")))
                at += 3 + tl
            at += 8
            nxt = tk[at:at + 32]
            at += 32 + 64
            blocks.append((effects, nxt))
        tid = hashlib.sha256(b"cancho-db/token/v1\0" + tk[:at]).hexdigest()
        wire = struct.pack(">I", 11) + b"ssh-ed25519" + struct.pack(">I", 32) + blocks[-1][1]
        out[tid[:16]] = ("key:" + hashlib.sha256(wire).hexdigest()[:16], blocks)
    return out


def matches(kind, pattern, name):
    p, t = pattern.upper(), name.upper()
    if p.endswith("*"):
        return t.startswith(p[:-1])
    return t == p or kind in WORDS and t.startswith(p + "/")


def lends(blocks, action, names):
    return all(any(k in DOES[action] and all(matches(k, pat, nm) for nm in names) for k, pat in effects)
               for effects, _ in blocks)


def main():
    kept = tokens(sys.argv[2])
    bad = seen = 0
    for line in open(sys.argv[1], encoding="latin-1").read().split("\n"):
        f = line.split(" ")
        if len(f) != 13 or not f[11].startswith("token:"):
            continue
        seen += 1
        tid, who, action = f[11][6:], f[2], f[4]
        why = None
        if tid not in kept:
            why = "names a token LENT.TXT does not hold"
        elif kept[tid][0] != who:
            why = f"is under {who}, and the token is {kept[tid][0]}'s"
        elif action in DOES:
            names = [f[5]] + ([f[6]] if action == "rename" else [])
            if not lends(kept[tid][1], action, names):
                why = f"{action} {' '.join(names)} is not lent by every block"
        elif not action.startswith("refused") and action not in FREE:
            print(f"line {f[0]}: {action} not judged")
        if why:
            bad += 1
            print(f"line {f[0]} {why}")
        else:
            print(f"line {f[0]}: {who} {action} {f[5]} under token:{tid}")
    print(f"{seen} lines under a token, {bad} that do not hold")
    sys.exit(1 if bad else 0)


main()
