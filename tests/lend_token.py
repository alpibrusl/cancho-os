#!/usr/bin/env python3
"""A cancho-token token for lend.sh, signed with an OpenSSH key file (cancho-token's docs/spec.md, section 1).

    lend_token.py <signer's key file> <next key's .pub> <now, seconds> <hours> [--on <hex>] [--scope S] word...

Each word is a grant as KEYS.TXT writes it (`read:WORK/*`), made the effect of docs/lending.md section 14. With
`--on`, the block is added to that token (the signer must be the key its last block names). Prints the token in
hexadecimal. A test's tool: the board's reader is src/lent.cho, which shares nothing with this.
"""
import base64
import struct
import sys

from cryptography.hazmat.primitives import serialization

KINDS = {"read:": 16, "write:": 17, "own:": 18, "list:": 19, "create:": 20, "replace:": 21, "rename:": 22,
         "undo:": 23, "answer:undo:": 24, "answer:purge:": 25, "answer:install:": 26, "answer:approve:": 27}


def u16(n): return struct.pack(">H", n)
def u32(n): return struct.pack(">I", n)
def u64(n): return struct.pack(">Q", n)
def b16(b): return u16(len(b)) + b


def effect(word):
    for name in sorted(KINDS, key=len, reverse=True):
        if word.startswith(name):
            return KINDS[name], word[len(name):].encode()
    raise SystemExit(f"not a grant: {word}")


def main():
    args = sys.argv[1:]
    on, scope = None, b"*"
    while "--on" in args:
        i = args.index("--on")
        on = bytes.fromhex(args[i + 1])
        del args[i:i + 2]
    while "--scope" in args:
        i = args.index("--scope")
        scope = args[i + 1].encode()
        del args[i:i + 2]
    signer_file, next_pub, now, hours = args[:4]
    words = args[4:]
    sk = serialization.load_ssh_private_key(open(signer_file, "rb").read(), password=None)
    blob = base64.b64decode(open(next_pub).read().split()[1])
    nxt = blob[-32:]
    effects = sorted(effect(w) for w in words)
    expiry = (int(now) + int(float(hours) * 3600)) * 1000
    payload = bytes(32) + b16(scope) + u32(len(effects)) + b"".join(bytes([k]) + b16(t) for k, t in effects) + u64(expiry)
    block = payload + nxt + sk.sign(b"cancho-db/token-block/v1\0" + payload + nxt)
    if on is None:
        tk = u32(1) + block
    else:
        tk = u32(struct.unpack(">I", on[:4])[0] + 1) + on[4:] + block
    print(tk.hex())


main()
