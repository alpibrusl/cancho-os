#!/usr/bin/env python3
"""Writes tests/lent_cases.cho: the tokens src/lent.cho is tested against (docs/lending.md, section 14).

The tokens are cancho-token's format (its docs/spec.md, section 1), made and signed here with Python's `cryptography`,
which shares nothing with src/. Each case's answer is written by hand beside it.

    python3 tests/lent_gen.py > tests/lent_cases.cho
"""
import base64
import hashlib
import struct

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


def key(name):
    sk = Ed25519PrivateKey.from_private_bytes(hashlib.sha256(b"cancho-os lent test key: " + name.encode()).digest())
    pk = sk.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return sk, pk


def u16(n): return struct.pack(">H", n)
def u32(n): return struct.pack(">I", n)
def u64(n): return struct.pack(">Q", n)
def b16(b): return u16(len(b)) + b


def ssh(pk):
    return base64.b64encode(u32(11) + b"ssh-ed25519" + u32(32) + pk).decode()


ZERO = bytes(32)
NONE = 2 ** 64 - 1
NOW = 1795790412  # 2026-11-27 14:40:12 UTC, as the board's clock
MS = NOW * 1000
HOUR = 3600 * 1000

# kinds of docs/lending.md, section 14
READ, WRITE, OWN, LIST, CREATE, REPLACE, RENAME, UNDO = 16, 17, 18, 19, 20, 21, 22, 23
APPROVE = 27
SSH, NET = 28, 29

OWNER = key("owner")       # an owner's line
WORKER = key("worker")     # an agent's line: read:WORK write:WORK/OUT
A5 = key("a5")             # lent to by the owner
A4 = key("a4")             # lent to by A5
STRANGER = key("stranger")  # in no line
BOARD = b"key:00112233aabbccdd"

KEYS = (
    "# the owner and an agent\n"
    f"owner ssh-ed25519 {ssh(OWNER[1])} the owner\n"
    f"agent worker ssh-ed25519 {ssh(WORKER[1])} read:WORK write:WORK/OUT the worker\n"
)


def payload(effects, expiry=MS + 8 * HOUR, principal=ZERO, scope=b"*"):
    effects = sorted(effects)
    return principal + b16(scope) + u32(len(effects)) + b"".join(bytes([k]) + b16(t) for k, t in effects) + u64(expiry)


def chain(root, *links):
    """links: (payload, next key) in order; block 0 is signed by `root`, each next by the key the one before named."""
    out = []
    signer = root
    for pl, nxt in links:
        msg = b"cancho-db/token-block/v1\0" + pl + nxt[1]
        out.append(pl + nxt[1] + signer[0].sign(msg))
        signer = nxt
    return out


def enc(blocks): return u32(len(blocks)) + b"".join(blocks)


def tid(blocks, k):
    return hashlib.sha256(b"cancho-db/token/v1\0" + u32(k) + b"".join(blocks[:k])).digest()


A5_GETS = payload([(READ, b"WORK/*"), (CREATE, b"WORK/OUT/*")])
A4_GETS = payload([(READ, b"WORK/IN/*")], expiry=MS + HOUR)

CASES = []  # (label, token bytes, now, scope, revoked ids, answer, holder)


def case(label, blocks_or_bytes, answer, holder, now=NOW, scope=BOARD, revoked=()):
    tk = enc(blocks_or_bytes) if isinstance(blocks_or_bytes, list) else blocks_or_bytes
    CASES.append((label, tk, now, scope, b"".join(revoked), answer, holder))


one = chain(OWNER, (A5_GETS, A5))
two = chain(OWNER, (A5_GETS, A5), (A4_GETS, A4))
case("the owner lends A5 two grants", one, 2, A5)
case("A5 lends A4 less", two, 1, A4)
case("A5 lends A4 a wider kind than it holds", chain(OWNER, (A5_GETS, A5), (payload([(WRITE, b"WORK/*")]), A4)), -8, A4)
case("A5 lends A4 a place it does not hold", chain(OWNER, (A5_GETS, A5), (payload([(READ, b"DOCS/*")]), A4)), -8, A4)
case("A5 lends A4 a pattern wider than its own", chain(OWNER, (A5_GETS, A5), (payload([(READ, b"WOR*")]), A4)), -8, A4)
case("ended an hour ago", chain(OWNER, (payload([(READ, b"WORK/*")], expiry=MS - HOUR), A5)), -3, A5)
case("A4's block ended, A5's has not", chain(OWNER, (A5_GETS, A5), (payload([(READ, b"WORK/IN/*")], expiry=MS - 1), A4)), -3, A4)
case("a board not told the time", one, -3, A5, now=0)
case("lent for two days", chain(OWNER, (payload([(READ, b"WORK/*")], expiry=MS + 48 * HOUR), A5)), -4, A5)
case("lent for ever", chain(OWNER, (payload([(READ, b"WORK/*")], expiry=NONE), A5)), -4, A5)
case("a day, and a block under it that says for ever", chain(OWNER, (A5_GETS, A5), (payload([(READ, b"WORK/IN/*")], expiry=NONE), A4)), 1, A4)
case("signed by a key in no line", chain(STRANGER, (A5_GETS, A5)), -2, A5)
case("A4's block signed by the owner, not by A5", chain(OWNER, (A5_GETS, A5)) + chain(OWNER, (A4_GETS, A4)), -2, A4)
case("a byte of a grant changed after it was signed",
     enc(one).replace(b"WORK/OUT/*", b"WORK/OLD/*"), -2, A5)
case("a database's kind", chain(OWNER, (payload([(1, b"WORK/*")]), A5)), -1, A5)
case("bytes after the token", enc(one) + b"\0", -1, A5)
case("a principal that is not the holder", chain(OWNER, (payload([(READ, b"WORK/*")], principal=STRANGER[1]), A5)), -5, A5)
case("a principal that is the holder", chain(OWNER, (payload([(READ, b"WORK/*")], principal=A5[1]), A5)), 1, A5)
case("for another board", chain(OWNER, (payload([(READ, b"WORK/*")], scope=b"key:ffff*"), A5)), -6, A5)
case("for this board by name", chain(OWNER, (payload([(READ, b"WORK/*")], scope=BOARD), A5)), 1, A5)
case("A5's token taken back: A4's goes with it", two, -7, A4, revoked=(tid(two, 1),))
case("A4's own taken back", two, -7, A4, revoked=(bytes(32), tid(two, 2)))
case("another token taken back", two, 1, A4, revoked=(tid(one, 1)[:31] + b"\0",))
case("the worker lends what it holds", chain(WORKER, (payload([(READ, b"WORK/IN/*"), (CREATE, b"WORK/OUT/A4/*")]), A4)), 2, A4)
case("the worker lends a place it does not hold", chain(WORKER, (payload([(READ, b"DOCS/*")]), A4)), -8, A4)
case("the worker lends a yes it does not hold", chain(WORKER, (payload([(APPROVE, b"PROGRAMS/*")]), A4)), -8, A4)
case("a kind the board does not read yet", chain(OWNER, (payload([(40, b"x")]), A5)), -9, A5)
# film C, slices 4 and 5 (docs/film-c.md): a login to the Pi 4 and the model's address, lent on as the others are
CARRY = payload([(READ, b"WORK/*"), (CREATE, b"WORK/OUT/*"), (SSH, b"cancho@10.0.0.1:5523"), (NET, b"10.0.0.1:12400")])
case("the owner lends A5 ssh: and net:", chain(OWNER, (CARRY, A5)), 4, A5)
case("A5 lends A4 the model, not the login", chain(OWNER, (CARRY, A5), (payload(
    [(READ, b"WORK/IN/*"), (READ, b"WORK/OUT/A4/*"), (CREATE, b"WORK/OUT/A4/*"), (NET, b"10.0.0.1:12400")], expiry=MS + HOUR), A4)), 4, A4)
case("A5 lends A4 a model it does not hold", chain(OWNER, (CARRY, A5), (payload([(NET, b"10.0.0.1:443")]), A4)), -8, A4)
case("a path the board does not take", chain(OWNER, (payload([(READ, b"../KEYS.TXT")]), A5)), -9, A5)
case("five grants, one more than a key holds", chain(OWNER, (payload(
    [(READ, b"A/*"), (READ, b"B/*"), (READ, b"C/*"), (READ, b"D/*"), (READ, b"E/*")]), A5)), -9, A5)


def lit(b):
    return '"' + b.hex() + '"'


print("// Made by tests/lent_gen.py: do not edit. The tokens src/lent.cho is tested against, signed by Python's `cryptography`.")
print("module lent_cases;")
print()
print("pub fn keys_text() -> [] &static [byte] {")
print(f"    return {KEYS!r};".replace("'", '"').replace("\\n", "\\n"))
print("}")
print()
print("pub fn count() -> [] int {")
print(f"    return {len(CASES)};")
print("}")
for name, pick in (("label", lambda c: '"' + c[0] + '"'), ("token_hex", lambda c: lit(c[1])), ("scope", lambda c: '"' + c[3].decode() + '"'),
                   ("revoked_hex", lambda c: lit(c[4])), ("holder_hex", lambda c: lit(c[6][1]))):
    print()
    print(f"pub fn {name}(i: int) -> [] &static [byte] {{")
    for i, c in enumerate(CASES):
        print(f"    if i == {i} {{")
        print(f"        return {pick(c)};")
        print("    }")
    print('    return "";')
    print("}")
for name, pick in (("now", lambda c: c[2]), ("answer", lambda c: c[5])):
    print()
    print(f"pub fn {name}(i: int) -> [] int {{")
    for i, c in enumerate(CASES):
        v = pick(c)
        print(f"    if i == {i} {{")
        print(f"        return {v if v >= 0 else f'0 - {-v}'};")
        print("    }")
    print("    return 0;")
    print("}")
