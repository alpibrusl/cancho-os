#!/usr/bin/env python3
"""The second implementation for the twelve host steps of cancho-os docs/wifi.md (section 6).

Written from the published formats (the SDIO commands, the Broadcom host-firmware framing as the
reference drivers lay it out), not from any cancho module: there is none when this is written.
For each step it writes
  issues/NN.md              the step as a request: the functions, the rules, some examples
  proofs/NN_proof_test.cho  other examples, which the builder is never shown
An example is a few cancho statements; the same generator makes the shown and the held-out ones,
so they differ only in their inputs.

Usage: oracle.py <out dir>
"""
import os, random, struct, sys

def lit(v):
    if isinstance(v, bool): return "true" if v else "false"
    if v < 0: return "0 - %d" % -v
    return "0x%x" % v if v > 255 else "%d" % v
def hx(b): return bytes(b).hex()
def A(expr, v): return "test.assert(%s == %s);" % (expr, lit(v))
def T(expr): return "test.assert(%s);" % expr
def F(expr): return "test.assert(!%s);" % expr
def call(fn, *args): return "%s(%s)" % (fn, ", ".join(a if isinstance(a, str) else lit(a) for a in args))
def out_case(expr, n, data, at=0):  # a call that writes n bytes into `o` at `at`
    return [A(expr, n), T('same(o, %d, %d, "%s")' % (at, n, hx(data)))]
def load(data): return A('unhex(b, "%s")' % hx(data), len(data))

HELPERS = '''fn nib(c: int) -> [] int {
    if c >= 97 {
        return c - 87;
    }
    return c - 48;
}

// the n bytes of buf from `at` are the bytes `want` spells in lower-case hex
fn same[&b, &w](buf: &b [byte], at: int, n: int, want: &w [byte]) -> [] bool {
    if len(want) != n * 2 {
        return false;
    }
    var i = 0;
    while i < n {
        if int_of(buf[at + i]) != nib(int_of(want[2 * i])) * 16 + nib(int_of(want[2 * i + 1])) {
            return false;
        }
        i = i + 1;
    }
    return true;
}

// buf's first bytes become the bytes `hex` spells; answers how many
fn unhex[&b, &w](buf: &!b [byte], hex: &w [byte]) -> [] int {
    var i = 0;
    while i * 2 < len(hex) {
        buf[i] = byte_of(nib(int_of(hex[2 * i])) * 16 + nib(int_of(hex[2 * i + 1])));
        i = i + 1;
    }
    return i;
}
'''
FRAME = "    region r {\n        let b = alloc_slice[r](2048, byte_of(0));\n        let o = alloc_slice[r](2048, byte_of(0));\n        let m = alloc_slice[r](8, 0);\n%s\n    }\n"

def le16(v): return struct.pack("<H", v & 0xffff)
def le32(v): return struct.pack("<I", v & 0xffffffff)
def be16(v): return struct.pack(">H", v & 0xffff)
def be32(v): return struct.pack(">I", v & 0xffffffff)

STEPS = []
def step(n, module, title, text):
    def deco(fn):
        STEPS.append((n, module, title, text, fn)); return fn
    return deco

# ---------------------------------------------------------------- 1
def cmd52(write, func, addr, data):
    if not (0 <= func <= 7 and 0 <= addr <= 0x1ffff and 0 <= data <= 255): return -1
    return (int(write) << 31) | (func << 28) | (addr << 9) | data
def cmd53(write, func, block, incr, addr, count):
    if not (0 <= func <= 7 and 0 <= addr <= 0x1ffff and 0 <= count <= 511): return -1
    return (int(write) << 31) | (func << 28) | (int(block) << 27) | (int(incr) << 26) | (addr << 9) | count
def r5_data(resp):
    return -1 if resp & 0xcf00 else resp & 0xff

@step(1, "sdio", "the arguments of the two SDIO commands, and what an answer means", """
`src/sdio.cho`, module `sdio`, a new file. It holds nothing and imports nothing: numbers in, numbers out.
An SDIO card is read and written with two commands, CMD52 (one byte) and CMD53 (many); each takes one
32-bit argument, and this module makes that argument.

```
pub fn cmd52(write: bool, func: int, addr: int, data: int) -> [] int
pub fn cmd53(write: bool, func: int, block: bool, incr: bool, addr: int, count: int) -> [] int
pub fn r5_data(resp: int) -> [] int
```

* `cmd52`: bit 31 is `write`, bits 30 to 28 the function number, bits 25 to 9 the register address,
  bits 7 to 0 the byte to write. Every other bit is 0.
* `cmd53`: bit 31 is `write`, bits 30 to 28 the function number, bit 27 `block` (the count is of blocks,
  not bytes), bit 26 `incr` (the address goes up as bytes are moved), bits 25 to 9 the address, bits 8
  to 0 the count.
* Both answer -1, and nothing else, for a function number outside 0 to 7, an address outside 0 to
  0x1ffff, a byte outside 0 to 255 or a count outside 0 to 511.
* `r5_data`: the card's answer to either command. If any of the bits 0xcf00 is set the card reports an
  error and the answer is -1; otherwise it is the low byte.
""")
def s1(rnd):
    cs = [[A(call("sdio.cmd52", w, f, a, d), cmd52(w, f, a, d))] for w, f, a, d in
          [(True, 1, 0x1000a, 0x18), (False, 0, 0x13, 0), (True, 0, 7, 2), (False, 1, 0x1ffff, 0), (True, 7, 0, 255),
           (True, 8, 0, 0), (False, 0, 0x20000, 0), (True, 0, 0, 256), (False, 2, 0x111, 0), (True, 0, 0x110, 64),
           (True, 0 - 1, 0, 0), (False, 0, 0 - 1, 0), (True, 1, 0x1000e, 0x28), (False, 1, 0x1000e, 0)]]
    cs += [[A(call("sdio.cmd53", w, f, b, i, a, c), cmd53(w, f, b, i, a, c))] for w, f, b, i, a, c in
           [(False, 1, False, True, 0x8000, 4), (True, 2, True, False, 0, 3), (True, 1, True, True, 0x1ffff, 511),
            (False, 2, False, False, 0, 12), (True, 1, False, True, 0, 512), (False, 0, False, False, 0, 0),
            (True, 2, False, False, 0, 0 - 1), (False, 3, True, True, 0x155, 1), (True, 9, False, False, 0, 1),
            (False, 1, True, False, 0x8004, 32)]]
    cs += [[A(call("sdio.r5_data", r), r5_data(r))] for r in
           [0x1042, 0x8000, 0x0100, 0x2000, 0x4000, 0xff, 0x10ff, 0x0800, 0x3000, 0x0200, 0x0400, 0]]
    return cs

# ---------------------------------------------------------------- 2
def window_byte(addr, i):
    if i == 0: return (addr >> 8) & 0x80
    if i == 1: return (addr >> 16) & 0xff
    if i == 2: return (addr >> 24) & 0xff
    return -1
def offset(addr, four): return (addr & 0x7fff) | (0x8000 if four else 0)
def same_window(a, b): return (a & 0xffff8000) == (b & 0xffff8000)

@step(2, "cyw43_plane", "where an address of the chip's inner bus is", """
`src/cyw43_plane.cho`, module `cyw43_plane`, a new file. It holds nothing and imports nothing.
The chip has a 32-bit bus of its own inside. The host sees 32 KiB of it at a time, through a window:
three registers hold the window's place, and an address inside the window is reached at its low 15 bits.

```
pub fn window_byte(addr: int, i: int) -> [] int
pub fn offset(addr: int, four: bool) -> [] int
pub fn same_window(a: int, b: int) -> [] bool
pub fn alp_ready(csr: int) -> [] bool
pub fn ht_ready(csr: int) -> [] bool
```

* `window_byte(addr, i)` is what goes in the i-th of the three window registers for `addr`: for i = 0,
  bits 15 to 8 of the address with only bit 7 of that byte kept (the window is 32 KiB, so the low 15 bits
  are not part of it); for i = 1, bits 23 to 16; for i = 2, bits 31 to 24. Any other `i` is -1.
* `offset(addr, four)` is the low 15 bits of the address, with bit 15 (0x8000) set when `four` is true
  (the access is of four bytes).
* `same_window(a, b)`: the two addresses differ at most in their low 15 bits.
* `alp_ready(csr)` is bit 6 (0x40) of the clock register's value; `ht_ready(csr)` is bit 7 (0x80).
""")
def s2(rnd):
    addrs = [0x18000000, 0x18002000, 0x18102408, 0x198000, 0x19ffff, 0x1a0000, 0, 0x7fff, 0x8000, 0x18004020,
             0x18000000 + 0xfc, 0xffffffff, 0x25fffc, 0x18007fff, 0x18008000]
    cs = []
    for a in addrs:
        cs.append([A(call("cyw43_plane.window_byte", a, i), window_byte(a, i)) for i in (0, 1, 2)]
                  + [A(call("cyw43_plane.offset", a, a % 3 == 0), offset(a, a % 3 == 0))])
    cs.append([A(call("cyw43_plane.window_byte", 0x18000000, 3), -1), A(call("cyw43_plane.window_byte", 5, 0 - 1), -1)])
    for a, b in [(0x18000000, 0x18007ffc), (0x18007fff, 0x18008000), (0x198000, 0x19ffff), (0x198000, 0x1a0000),
                 (0, 0x7fff), (0x18002000, 0x18102000)]:
        cs.append([(T if same_window(a, b) else F)(call("cyw43_plane.same_window", a, b))])
    for c in [0x40, 0x80, 0xc0, 0x28, 0x21, 0, 0x3f, 0x7f, 0xbf, 0xff]:
        cs.append([(T if c & 0x40 else F)(call("cyw43_plane.alp_ready", c)), (T if c & 0x80 else F)(call("cyw43_plane.ht_ready", c))])
    return cs

# ---------------------------------------------------------------- 3
def nvram_pack(text):
    out = b""
    for line in text.split(b"\n"):
        if line.endswith(b"\r"): line = line[:-1]
        if not line or line[:1] == b"#": continue
        out += line + b"\0"
    out += b"\0"
    while len(out) % 4: out += b"\0"
    return out
def nvram_token(length):
    if length < 0 or length % 4: return -1
    w = length // 4
    return ((0xffff - (w & 0xffff)) << 16) | (w & 0xffff)

@step(3, "cyw43_plane", "the chip's settings file packed for the chip, and the word that says how long it is", """
Two functions added to `src/cyw43_plane.cho` (module `cyw43_plane`, which exists; nothing of it is changed).
The chip's firmware reads its radio settings from the end of the chip's memory. They come as a text file
of `name=value` lines; the host packs it and writes one more word after it that says how long it is.

```
pub fn nvram_pack[&t, &o](text: &t [byte], n: int, out: &!o [byte]) -> [] int
pub fn nvram_token(length: int) -> [] int
```

* `nvram_pack` reads the first `n` bytes of `text` as lines that end in a line feed (byte 10); bytes
  after the last line feed are a line too. A carriage return (byte 13) that is the last byte of a line
  is dropped. A line that is then empty, or whose first byte is `#`, is left out. Every other line is
  copied to `out` as it is, followed by one byte 0. After the last line comes one more byte 0, and then
  bytes 0 until the length is a multiple of 4. The answer is that length. If `out` is shorter than
  that, the answer is -1 (and what is in `out` does not matter).
* `nvram_token(length)`: with `w = length / 4`, the word is `((0xffff - (w & 0xffff)) << 16) | (w & 0xffff)`.
  A length that is negative or not a multiple of 4 is -1.
""")
def s3(rnd):
    texts = [b"a=1\nb=2\n", b"# comment\nboardtype=0x6e4\r\n\r\nxtalfreq=37400\r\n", b"", b"\n\n", b"x=1", b"#only\n",
             b"macaddr=00:11:22:33:44:55\nccode=ES\n#end", b"k=v\r", b"abc=1\n\n\n# c\nde=22\n", b"=\n", b"a=#1\n",
             b" #not a comment\n", b"aa=1\nbbb=2\ncccc=3\n", b"a\r\r\n", b"n=1\n#\n#x\nm=2"]
    cs = []
    for t in texts:
        p = nvram_pack(t)
        cs.append([load(t) if t else "// an empty file"] + out_case(call("cyw43_plane.nvram_pack", "b", len(t), "o"), len(p), p))
    cs.append([load(b"abc=1\n"), "let small = alloc_slice[r](7, byte_of(0));", A(call("cyw43_plane.nvram_pack", "b", 6, "small"), -1)])
    cs.append([load(b"abc=1\n"), "let exact = alloc_slice[r](8, byte_of(0));", A(call("cyw43_plane.nvram_pack", "b", 6, "exact"), 8)])
    cs += [[A(call("cyw43_plane.nvram_token", n), nvram_token(n))] for n in [400, 0, 4, 2048, 3, 0 - 4, 262140, 262144, 1024, 6]]
    return cs

# ---------------------------------------------------------------- 4
def bank_count(cap): return (cap & 0xf) + ((cap >> 4) & 0xf)
def bank_bytes(info): return 8192 * ((info & 0x3f) + 1)
def core_step(i, pre, post):
    return [(0x408, pre | 3, 0), (0x800, 1, 1), (0x408, post | 3, 0), (0x800, 0, 2), (0x408, post | 1, 0)][i] if 0 <= i < 5 else None

@step(4, "cyw43_plane", "how much memory the chip has, and the writes that stop and start one of its cores", """
Three functions added to `src/cyw43_plane.cho` (module `cyw43_plane`, which exists; nothing of it is changed).

```
pub fn bank_count(cap: int) -> [] int
pub fn bank_bytes(info: int) -> [] int
pub fn core_step[&m](i: int, pre: int, post: int, m: &!m [int]) -> [] int
```

* The chip's processor says how many banks of memory it has in one register: `bank_count(cap)` is the
  number in bits 3 to 0 plus the number in bits 7 to 4.
* Each bank says its size in another: `bank_bytes(info)` is 8192 times (the number in bits 5 to 0, plus 1).
* A core of the chip is reset by five register writes, in this order. `core_step(i, pre, post, m)` gives
  the i-th (i from 0): `m[0]` the register's offset in the core's wrapper, `m[1]` the value to write,
  `m[2]` what to wait for after it (0 nothing, 1 until the register reads 1, 2 write again until it reads
  0). It answers 1, or 0 when `i` is not 0 to 4 (and then leaves `m` alone).

  | i | m[0] | m[1] | m[2] |
  |---|---|---|---|
  | 0 | 0x408 | `pre` with bits 0 and 1 set | 0 |
  | 1 | 0x800 | 1 | 1 |
  | 2 | 0x408 | `post` with bits 0 and 1 set | 0 |
  | 3 | 0x800 | 0 | 2 |
  | 4 | 0x408 | `post` with bit 0 set | 0 |
""")
def s4(rnd):
    cs = [[A(call("cyw43_plane.bank_count", c), bank_count(c))] for c in [0x11, 0x30, 0x03, 0, 0xff, 0x121, 0x4f, 0x10]]
    cs += [[A(call("cyw43_plane.bank_bytes", c), bank_bytes(c))] for c in [0x3f, 0, 1, 0x7f, 0x40, 0x1f, 0x13f, 31]]
    for pre, post in [(0x20, 0x20), (0x20, 0), (0xc, 4), (0, 0), (0x21, 0x22)]:
        for i in range(5):
            r, v, w = core_step(i, pre, post)
            cs.append([A(call("cyw43_plane.core_step", i, pre, post, "m"), 1), T("m[0] == %s && m[1] == %s && m[2] == %s" % (lit(r), lit(v), lit(w)))])
    for i in (5, 0 - 1, 99):
        cs.append(["m[0] = 77;", A(call("cyw43_plane.core_step", i, 0x20, 0, "m"), 0), T("m[0] == 77")])
    return cs

# ---------------------------------------------------------------- 5
def sdpcm_write(total, seq, chan, doff):
    return le16(total) + le16(0xffff - (total & 0xffff)) + bytes([seq & 0xff, chan & 0xf, 0, doff & 0xff, 0, 0, 0, 0])
def sdpcm_read(fr):
    if len(fr) < 12: return (-1, None)
    ln, ck = struct.unpack("<HH", fr[:4])
    if ln == 0 and ck == 0: return (0, None)
    if ln ^ ck != 0xffff or ln < 12: return (-1, None)
    return (1, [ln, fr[4], fr[5] & 0xf, fr[7], fr[8], fr[9]])

@step(5, "cyw43_frame", "the header every frame to and from the chip's firmware begins with", """
`src/cyw43_frame.cho`, module `cyw43_frame`, a new file. It holds nothing and imports nothing.
Every frame between the host and the firmware begins with 12 bytes. Numbers of more than one byte are
low byte first.

| byte | what |
|---|---|
| 0, 1 | the frame's length, these 12 bytes included |
| 2, 3 | 0xffff minus that length (a check) |
| 4 | the sequence number |
| 5 | the channel in its low four bits (0 control, 1 event, 2 data) |
| 6 | 0 when sent |
| 7 | where the frame's contents begin, counted from byte 0 |
| 8 | (received only) flow control |
| 9 | (received only) the window: the last sequence number the host may send |
| 10, 11 | 0 |

```
pub fn sdpcm_write[&o](out: &!o [byte], at: int, total: int, seq: int, chan: int, doff: int) -> [] int
pub fn sdpcm_read[&f, &m](frame: &f [byte], at: int, n: int, m: &!m [int]) -> [] int
pub fn may_send(seq: int, window: int) -> [] bool
```

* `sdpcm_write` writes the 12 bytes at `out[at]` and answers 12. `seq` is written as its low 8 bits,
  `chan` as its low 4, `doff` as its low 8; bytes 6 and 8 to 11 are 0.
* `sdpcm_read` reads a header from the `n` bytes at `frame[at]`. With fewer than 12 bytes the answer is
  -1. If the length and the check are both 0 the answer is 0: nothing is waiting. If the length and the
  check do not add up to 0xffff, or the length is under 12, the answer is -1. Otherwise the answer is 1
  and `m[0]` is the length, `m[1]` the sequence number, `m[2]` the channel (low four bits of byte 5),
  `m[3]` byte 7, `m[4]` byte 8, `m[5]` byte 9.
* `may_send(seq, window)`: the host may send while the low 8 bits of `seq` differ from the low 8 bits
  of `window`.
""")
def s5(rnd):
    cs = []
    for total, seq, chan, doff, at in [(28, 5, 0, 12, 0), (12, 0, 2, 12, 0), (1512, 255, 2, 14, 4), (64, 256, 1, 12, 0),
                                       (2048, 17, 18, 12, 100), (40, 3, 0, 268, 0), (16, 1, 15, 12, 7), (511, 200, 3, 16, 0)]:
        cs.append(out_case(call("cyw43_frame.sdpcm_write", "o", at, total, seq, chan, doff), 12, sdpcm_write(total, seq, chan, doff), at))
    frames = [sdpcm_write(28, 5, 0, 12), bytes(12), sdpcm_write(12, 9, 2, 12)[:8] + bytes([4, 13, 0, 0]), b"\x1c\x00\xe3\xfe" + bytes(8),
              sdpcm_write(11, 0, 0, 12), sdpcm_write(100, 77, 0x21, 14)[:8] + bytes([0, 80, 0, 0]), sdpcm_write(28, 5, 0, 12)[:11],
              b"\x00\x00\xff\xff" + bytes(8), sdpcm_write(1500, 254, 2, 12)[:8] + bytes([255, 3, 9, 9]), b"\x0c\x00\xf3\xff" + bytes([1, 0x12, 5, 12, 0, 2, 0, 0])]
    for fr in frames:
        st, f = sdpcm_read(fr)
        c = [load(fr), A(call("cyw43_frame.sdpcm_read", "b", 0, len(fr), "m"), st)]
        if st == 1: c.append(T(" && ".join("m[%d] == %s" % (i, lit(v)) for i, v in enumerate(f))))
        cs.append(c)
    fr = sdpcm_write(28, 5, 0, 12)
    cs.append([load(bytes(3) + fr), A(call("cyw43_frame.sdpcm_read", "b", 3, 12, "m"), 1), T("m[0] == 28 && m[1] == 5")])
    for s, w in [(5, 6), (6, 6), (255, 0), (256, 0), (0, 256), (300, 44), (1, 0), (44, 300)]:
        cs.append([(T if (s & 255) != (w & 255) else F)(call("cyw43_frame.may_send", s, w))])
    return cs

# ---------------------------------------------------------------- 6
def cmd_write(cmd, length, set_, ident): return le32(cmd) + le32(length) + le32((ident << 16) | (2 if set_ else 0)) + le32(0)
def cmd_answer(fr, ident):
    if len(fr) < 16: return (-1, None)
    cmd, ln, flags, status = struct.unpack("<IIII", fr[:16])
    if (flags >> 16) & 0xffff != ident: return (-2, None)
    if flags & 1: return (-3, status)
    return (1, ln)

@step(6, "cyw43_frame", "a command to the firmware, a named variable, and the answer that is ours", """
Three functions added to `src/cyw43_frame.cho` (module `cyw43_frame`, which exists; nothing of it is changed).
A command to the firmware is 16 bytes and then its contents. Numbers are four bytes, low byte first.

| bytes | what |
|---|---|
| 0 to 3 | the command's number |
| 4 to 7 | the length of the contents |
| 8 to 11 | flags: bit 0, an error (in an answer); bit 1, the command sets something (0: it asks); bits 31 to 16, a number the host chooses, which the answer repeats |
| 12 to 15 | a status (0 when sent) |

```
pub fn cmd_write[&o](out: &!o [byte], at: int, cmd: int, length: int, set: bool, id: int) -> [] int
pub fn var_write[&o, &s, &v](out: &!o [byte], at: int, name: &s [byte], value: &v [byte], n: int) -> [] int
pub fn cmd_answer[&f, &m](frame: &f [byte], at: int, n: int, id: int, m: &!m [int]) -> [] int
```

* `cmd_write` writes the 16 bytes at `out[at]` and answers 16. The flags are `id` in bits 31 to 16 (its
  low 16 bits), and bit 1 when `set` is true; the status is 0.
* The firmware's settings also have names. `var_write` writes at `out[at]` the bytes of `name`, one byte
  0, and the first `n` bytes of `value`, and answers how many bytes that is.
* `cmd_answer` reads an answer's 16 bytes from the `n` bytes at `frame[at]`. Fewer than 16 bytes: -1. If
  bits 31 to 16 of the flags are not `id`, the answer is for another command: -2. If bit 0 of the flags
  is set: -3, and `m[0]` is the status as it was sent (a number from 0 to 0xffffffff). Otherwise 1, and
  `m[0]` is the length of the contents.
""")
def s6(rnd):
    cs = []
    for cmd, ln, st, ident, at in [(262, 4, False, 1, 0), (263, 17, True, 2, 0), (2, 0, True, 3, 12), (134, 4, True, 0xffff, 0),
                                   (26, 36, True, 0x10000 + 7, 4), (268, 68, True, 300, 0), (1, 0, False, 0, 0), (165, 4, True, 255, 28)]:
        cs.append(out_case(call("cyw43_frame.cmd_write", "o", at, cmd, ln, st, ident), 16, cmd_write(cmd, ln, st, ident & 0xffff), at))
    for name, val, at in [(b"ver", b"", 0), (b"cur_etheraddr", bytes(6), 16), (b"bus:txglom", le32(0), 0), (b"country", b"ES\0\0\xff\xff\xff\xffES\0\0", 28),
                          (b"mfp", le32(1), 0), (b"event_msgs", bytes(range(1, 17)), 3)]:
        n = len(val)
        stm = ['let name = "%s";' % name.decode()]
        stm.append(load(val) if n else "// no value")
        stm += out_case(call("cyw43_frame.var_write", "o", at, "name", "b", n), len(name) + 1 + n, name + b"\0" + val, at)
        cs.append(stm)
    for fr, ident in [(cmd_write(262, 40, False, 5), 5), (cmd_write(262, 40, False, 5), 6), (le32(263) + le32(4) + le32((9 << 16) | 3) + le32(0xffffffe9), 9),
                      (cmd_write(2, 0, True, 1)[:15], 1), (le32(262) + le32(6) + le32(0xabcd0000) + le32(0), 0xabcd),
                      (le32(26) + le32(0) + le32((2 << 16) | 1) + le32(0xfffffffe), 2), (le32(26) + le32(0) + le32((2 << 16) | 1) + le32(1), 3),
                      (cmd_write(134, 1400, True, 0x7fff), 0x7fff)]:
        st, v = cmd_answer(fr, ident)
        c = [load(fr), A(call("cyw43_frame.cmd_answer", "b", 0, len(fr), ident, "m"), st)]
        if v is not None: c.append(A("m[0]", v))
        cs.append(c)
    return cs

# ---------------------------------------------------------------- 7
def data_start(fr, at, n):
    if n < 4: return -1
    s = at + 4 + 4 * fr[at + 3]
    return s if s <= at + n else -1

@step(7, "cyw43_frame", "a network frame wrapped for the firmware, and found in what the firmware sends", """
Two functions added to `src/cyw43_frame.cho` (module `cyw43_frame`, which exists; nothing of it is changed).
A network (Ethernet) frame travels to and from the firmware behind four bytes: a version byte (0x20), a
priority, a byte that says which network interface, and a count of four-byte words of extra information
that come before the network frame and that the host skips.

```
pub fn data_wrap[&o](out: &!o [byte], at: int) -> [] int
pub fn data_start[&f](frame: &f [byte], at: int, n: int) -> [] int
```

* `data_wrap` writes the four bytes 0x20, 0, 0, 0 at `out[at]` and answers 4.
* `data_start`: the `n` bytes at `frame[at]` begin with those four bytes. The answer is the index in
  `frame` where the network frame begins: `at + 4 + 4 * (the fourth byte)`. If `n` is under 4, or that
  index is past `at + n`, the answer is -1. (An index of exactly `at + n` is an empty network frame, and
  is answered.)
""")
def s7(rnd):
    cs = [out_case(call("cyw43_frame.data_wrap", "o", at), 4, b"\x20\0\0\0", at) for at in (0, 12, 100, 7)]
    for fr, at in [(b"\x20\0\0\0" + bytes(14), 0), (b"\x20\0\0\x02" + bytes(30), 0), (bytes(5) + b"\x20\x03\0\x01" + bytes(20), 5),
                   (b"\x20\0\0", 0), (b"\x20\0\0\x08" + bytes(10), 0), (b"\x20\0\0\x01" + bytes(4), 0), (b"\x20\0\0\x01" + bytes(3), 0),
                   (bytes(12) + b"\x20\0\0\0", 12), (b"\x21\x07\x01\x08" + bytes(60), 0), (b"\x20\0\0\xff" + bytes(100), 0)]:
        n = len(fr) - at
        cs.append([load(fr), A(call("cyw43_frame.data_start", "b", at, n), data_start(fr, at, n))])
    return cs

# ---------------------------------------------------------------- 8
def event_frame(kind, status, reason, flags, datalen, ethertype=0x886c):
    eth = bytes([2, 0, 0, 0, 0, 1]) + bytes([0, 0x10, 0x18, 1, 2, 3]) + be16(ethertype)
    hdr = be16(0x8001) + be16(59 + datalen) + bytes([0, 0, 0x10, 0x18]) + be16(1)
    msg = be16(2) + be16(flags) + be32(kind) + be32(status) + be32(reason) + be32(0) + be32(datalen) + bytes([0xaa, 0xbb, 0xcc, 1, 2, 3]) + b"wl0".ljust(16, b"\0") + bytes([0, 0])
    return eth + hdr + msg + bytes(datalen)
def event_read(fr):
    if len(fr) < 14 or fr[12:14] != b"\x88\x6c": return (0, None)
    if len(fr) < 72: return (-1, None)
    return (1, [struct.unpack(">I", fr[28:32])[0], struct.unpack(">I", fr[32:36])[0], struct.unpack(">I", fr[36:40])[0],
                struct.unpack(">H", fr[26:28])[0], struct.unpack(">I", fr[44:48])[0]])

@step(8, "cyw43_frame", "an event from the firmware, taken apart", """
One function added to `src/cyw43_frame.cho` (module `cyw43_frame`, which exists; nothing of it is changed).
The firmware tells the host what happened (joined, lost the network, a scan result) in a network frame
of its own kind. Unlike the rest of this module, **the numbers in it are high byte first**.

| bytes of the network frame | what |
|---|---|
| 0 to 11 | the two addresses of any network frame |
| 12, 13 | the kind of frame: 0x88, 0x6c for an event |
| 14 to 23 | ten bytes this module does not read |
| 24, 25 | a version |
| 26, 27 | flags (bit 0: the link is up) |
| 28 to 31 | which event |
| 32 to 35 | its status |
| 36 to 39 | its reason |
| 40 to 43 | not read |
| 44 to 47 | how many bytes of contents follow byte 71 |
| 48 to 71 | an address, a name and two numbers this function does not read |

```
pub fn event_read[&f, &m](frame: &f [byte], at: int, n: int, m: &!m [int]) -> [] int
```

The network frame is the `n` bytes at `frame[at]`. If `n` is under 14, or bytes 12 and 13 are not 0x88
and 0x6c, the answer is 0: not an event (and `m` is left alone). If it is an event and `n` is under 72,
the answer is -1. Otherwise the answer is 1 and `m[0]` is which event, `m[1]` its status, `m[2]` its
reason, `m[3]` the flags, `m[4]` the number of bytes of contents.
""")
def s8(rnd):
    cs = []
    frames = [event_frame(0, 0, 0, 0, 0), event_frame(16, 0, 0, 1, 0), event_frame(46, 6, 0, 0, 0), event_frame(69, 8, 0, 0, 140),
              event_frame(0, 3, 0, 0, 0), event_frame(6, 0, 15, 0, 2), event_frame(16, 0, 2, 0, 0), event_frame(0, 0, 0, 0, 0, 0x0800),
              event_frame(46, 6, 0, 0, 0)[:71], event_frame(46, 6, 0, 0, 0)[:13], event_frame(3, 0x01020304, 0x0a0b0c0d, 0x8001, 0x10000),
              event_frame(12, 0, 8, 0, 0, 0x886d), event_frame(5, 0, 3, 0, 0)[:72], event_frame(1, 0, 0, 3, 4)]
    for fr in frames:
        st, f = event_read(fr)
        fr2 = fr[:96 if FIX else 200]
        c = [load(fr2), "m[0] = 77;", A(call("cyw43_frame.event_read", "b", 0, len(fr2), "m"), st)]
        c.append(T(" && ".join("m[%d] == %s" % (i, lit(v)) for i, v in enumerate(f))) if st == 1 else T("m[0] == 77"))
        cs.append(c)
    fr = event_frame(16, 0, 0, 1, 0)
    cs.append([load(bytes(4) + fr), A(call("cyw43_frame.event_read", "b", 4, len(fr), "m"), 1), T("m[0] == 16 && m[3] == 1")])
    return cs

# ---------------------------------------------------------------- 9
def clm_piece(total, i):
    if total <= 0 or i < 0 or i * 1400 >= total: return None
    off = i * 1400; n = min(1400, total - off)
    return (off, n, 0x1000 | (2 if i == 0 else 0) | (4 if off + n == total else 0))
def clm_header(flag, n): return le16(flag) + le16(2) + le32(n) + le32(0)

@step(9, "cyw43_frame", "the regulatory table cut into pieces for the firmware", """
Two functions added to `src/cyw43_frame.cho` (module `cyw43_frame`, which exists; nothing of it is changed).
The table that says which channels a country allows is a file of a few thousand bytes. It is given to the
firmware in pieces of at most 1400 bytes, each behind 12 bytes that say which piece it is.

```
pub fn clm_piece[&m](total: int, i: int, m: &!m [int]) -> [] int
pub fn clm_header[&o](out: &!o [byte], at: int, flag: int, n: int) -> [] int
```

* `clm_piece(total, i, m)`: the file has `total` bytes; piece `i` (from 0) begins at `i * 1400` and has
  1400 bytes, or what is left if that is less. The answer is 1, with `m[0]` where the piece begins,
  `m[1]` how many bytes it has, and `m[2]` its flag: 0x1000, plus 2 if it is the first piece, plus 4 if
  it is the last (a file of one piece has both). The answer is 0, and `m` is left alone, when there is
  no such piece: `i` negative, `total` not above 0, or `i * 1400` not under `total`.
* `clm_header` writes 12 bytes at `out[at]` and answers 12: the flag in two bytes, the number 2 in two
  bytes, `n` in four bytes, and 0 in four bytes, each low byte first.
""")
def s9(rnd):
    cs = []
    for total, i in [(2676, 0), (2676, 1), (2676, 2), (1400, 0), (1400, 1), (1, 0), (2800, 1), (2801, 2), (4200, 1), (0, 0), (500, 0 - 1),
                     (0 - 5, 0), (7000, 4), (7000, 5), (1401, 1), (1401, 0)]:
        p = clm_piece(total, i)
        c = ["m[0] = 77;", A(call("cyw43_frame.clm_piece", total, i, "m"), 1 if p else 0)]
        c.append(T("m[0] == %s && m[1] == %s && m[2] == %s" % tuple(lit(x) for x in p)) if p else T("m[0] == 77"))
        cs.append(c)
    for flag, n, at in [(0x1002, 1400, 0), (0x1004, 1276, 0), (0x1006, 2, 5), (0x1000, 1400, 16), (0x1004, 0x12345, 0), (0x1002, 1, 31)]:
        cs.append(out_case(call("cyw43_frame.clm_header", "o", at, flag, n), 12, clm_header(flag, n), at))
    return cs

# ---------------------------------------------------------------- 10
def join_command(i, ssid, pw):
    if not (1 <= len(ssid) <= 32 and 8 <= len(pw) <= 63): return (-2, None, None, None)
    def var(name, *vals): return name + b"\0" + b"".join(le32(v) for v in vals)
    L = [(134, le32(4)), (263, var(b"bsscfg:sup_wpa", 0, 1)), (263, var(b"bsscfg:sup_wpa2_eapver", 0, 0xffffffff)),
         (263, var(b"bsscfg:sup_wpa_tmo", 0, 2500)), (268, le16(len(pw)) + le16(1) + pw.ljust(64, b"\0")), (20, le32(1)), (22, le32(0)),
         (263, var(b"mfp", 1)), (165, le32(0x80)), (26, le32(len(ssid)) + ssid.ljust(32, b"\0"))]
    if not 0 <= i < len(L): return (-1, None, None, None)
    return (len(L[i][1]), L[i][0], 1, L[i][1])

@step(10, "cyw43_join", "the commands that join a network protected by a passphrase, in order", """
`src/cyw43_join.cho`, module `cyw43_join`, a new file. It holds nothing and imports nothing.
Joining a WPA2 network when the chip's firmware does the key exchange itself is ten commands, always the
same ten in the same order; only the network's name and the passphrase change. This function gives the
i-th. Numbers are low byte first; "a word" is four bytes.

```
pub fn join_command[&s, &p, &o, &m](i: int, ssid: &s [byte], ns: int, pass: &p [byte], np: int, out: &!o [byte], m: &!m [int]) -> [] int
```

The name is the first `ns` bytes of `ssid`, the passphrase the first `np` bytes of `pass`. If `ns` is
not 1 to 32 or `np` is not 8 to 63, the answer is -2 whatever `i` is. If `i` is not 0 to 9, the answer is
-1. Otherwise the command's contents are written at the start of `out`, the answer is their length,
`m[0]` is the command's number and `m[1]` is 1 (every one of them sets something).

| i | number | contents |
|---|---|---|
| 0 | 134 | the word 4 |
| 1 | 263 | the text `bsscfg:sup_wpa`, a byte 0, the word 0, the word 1 |
| 2 | 263 | the text `bsscfg:sup_wpa2_eapver`, a byte 0, the word 0, the word 0xffffffff |
| 3 | 263 | the text `bsscfg:sup_wpa_tmo`, a byte 0, the word 0, the word 2500 |
| 4 | 268 | the passphrase's length in two bytes, the number 1 in two bytes, then 64 bytes: the passphrase, and bytes 0 after it |
| 5 | 20 | the word 1 |
| 6 | 22 | the word 0 |
| 7 | 263 | the text `mfp`, a byte 0, the word 1 |
| 8 | 165 | the word 0x80 |
| 9 | 26 | the name's length as a word, then 32 bytes: the name, and bytes 0 after it |
""")
def s10(rnd):
    cs = []
    pairs = [(b"home", b"correct horse"), (b"a", b"12345678"), (b"x" * 32, b"p" * 63), (b"caf\xc3\xa9 wifi", b"pass phrase 9"), (b"net-5G", b"abcdefgh12")]
    todo = [(p, i) for p in pairs[:3] for i in range(10)] + [(pairs[3], i) for i in (4, 9, 1)] + [(pairs[4], i) for i in (0, 4, 9, 10, 0 - 1)]
    for (ssid, pw), i in todo:
        n, num, st, data = join_command(i, ssid, pw)
        c = ["let ssid = alloc_slice[r](40, byte_of(0));", "let pass = alloc_slice[r](80, byte_of(0));",
             A('unhex(ssid, "%s")' % hx(ssid), len(ssid)), A('unhex(pass, "%s")' % hx(pw), len(pw))]
        e = call("cyw43_join.join_command", i, "ssid", len(ssid), "pass", len(pw), "o", "m")
        c += (out_case(e, n, data) + [T("m[0] == %d && m[1] == 1" % num)]) if n >= 0 else [A(e, n)]
        cs.append(c)
    for ns, np_, i in [(0, 10, 0), (33, 10, 3), (4, 7, 9), (4, 64, 4), (0, 0, 99), (32, 63, 10)]:
        want = -2 if not (1 <= ns <= 32 and 8 <= np_ <= 63) else -1
        cs.append(["let ssid = alloc_slice[r](40, byte_of(65));", "let pass = alloc_slice[r](80, byte_of(66));",
                   A(call("cyw43_join.join_command", i, "ssid", ns, "pass", np_, "o", "m"), want)])
    return cs

# ---------------------------------------------------------------- 11
def join_next(state, kind, status, flags):
    if state in (3, 4, 5): return state
    if kind == 0:
        if status != 0: return 4 if state in (0, 1) else state
        return 1 if state == 0 else state
    if kind == 46: return 2 if status == 6 and state in (0, 1) else state
    if kind in (5, 6, 12): return 3 if state in (0, 1) else 5
    if kind == 16 and not (flags & 1): return 5 if state == 2 else state
    return state

@step(11, "cyw43_join", "what the firmware's events mean for a join", """
One function added to `src/cyw43_join.cho` (module `cyw43_join`, which exists; nothing of it is changed).
After the commands of a join the firmware sends events. A network with a wrong passphrase first reports
the join as done and throws the station out a moment later, so "done" is not "joined": only the event
that says the keys are in place is.

```
pub fn join_next(state: int, kind: int, status: int, flags: int) -> [] int
```

The states: 0 asked, 1 accepted by the network (not yet joined), 2 joined, 3 the passphrase was refused,
4 no such network, 5 the network was lost. `join_next` answers the state after one event, where `kind`
is which event, `status` its status and `flags` its flags. The rules, in this order:

1. From 3, 4 or 5 the state does not change, whatever the event.
2. Event 0 (the join was tried): with a status other than 0, the state becomes 4 from 0 or 1 and does
   not change from 2; with status 0, the state becomes 1 from 0 and otherwise does not change.
3. Event 46 (the key exchange): with status 6, the state becomes 2 from 0 or 1; with any other status
   it does not change.
4. Events 5, 6 and 12 (thrown out by the network): the state becomes 3 from 0 or 1, and 5 from 2.
5. Event 16 (the link) with bit 0 of `flags` clear: the state becomes 5 from 2, and does not change
   from 0 or 1. With bit 0 set it changes nothing.
6. Any other event changes nothing.
""")
def s11(rnd):
    cs = []
    evs = [(0, 0, 0), (0, 3, 0), (0, 1, 0), (46, 6, 0), (46, 4, 0), (46, 0, 0), (5, 0, 0), (6, 0, 0), (12, 8, 0), (16, 0, 1), (16, 0, 0), (16, 0, 2),
           (3, 0, 0), (69, 8, 0), (1, 0, 0), (46, 6, 1), (16, 5, 3), (7, 0, 0)]
    for st in range(6):
        for k, s, f in evs:
            cs.append([A(call("cyw43_join.join_next", st, k, s, f), join_next(st, k, s, f))])
    seqs = {"a join that works": [(3, 0, 0), (16, 0, 1), (0, 0, 0), (46, 6, 0)], "a wrong passphrase": [(3, 0, 0), (16, 0, 1), (0, 0, 0), (46, 4, 0), (6, 0, 0)],
            "no such network": [(0, 3, 0)], "joined, then lost": [(0, 0, 0), (46, 6, 0), (16, 0, 0)], "keys before the join is reported": [(46, 6, 0), (0, 0, 0)],
            "joined, then thrown out": [(0, 0, 0), (46, 6, 0), (12, 0, 0)], "still waiting": [(3, 0, 0), (16, 0, 1), (0, 0, 0), (46, 4, 0)]}
    for name, seq in seqs.items():
        st = 0; e = "0"
        for k, s, f in seq:
            st = join_next(st, k, s, f); e = call("cyw43_join.join_next", e, k, s, f)
        cs.append(["// " + name, A(e, st)])
    return cs

# ---------------------------------------------------------------- 12
def escan_request(sync):
    return le32(1) + le16(1) + le16(sync) + le32(0) + bytes(32) + b"\xff" * 6 + bytes([2, 0]) + le32(0xffffffff) * 4 + le32(0)

@step(12, "cyw43_frame", "the request that starts a scan, and when a scan is over", """
Two functions added to `src/cyw43_frame.cho` (module `cyw43_frame`, which exists; nothing of it is changed).
A scan for networks is asked for with 72 bytes, and its results come as events of kind 69. Numbers are
low byte first.

| bytes | what |
|---|---|
| 0 to 3 | the number 1 (a version) |
| 4, 5 | the number 1 (start) |
| 6, 7 | a number the host chooses, which the results repeat |
| 8 to 11 | 0: no name is asked for |
| 12 to 43 | 32 bytes 0 |
| 44 to 49 | six bytes 0xff: any network |
| 50 | 2 |
| 51 | 0 |
| 52 to 67 | four words, each 0xffffffff: the firmware's own timings |
| 68 to 71 | 0: every channel |

```
pub fn escan_request[&o](out: &!o [byte], at: int, sync: int) -> [] int
pub fn escan_over(kind: int, status: int) -> [] bool
```

* `escan_request` writes the 72 bytes at `out[at]` and answers 72; `sync` is written as its low 16 bits.
* `escan_over(kind, status)`: the scan is over when an event of kind 69 has status 0. An event of
  another kind, or of kind 69 with another status, does not end it.
""")
def s12(rnd):
    cs = [out_case(call("cyw43_frame.escan_request", "o", at, s), 72, escan_request(s), at) for s, at in
          [(1, 0), (0x1234, 0), (0xffff, 16), (0x10005, 0), (0, 28), (300, 3)]]
    for k, s in [(69, 0), (69, 8), (0, 0), (69, 1), (16, 0), (70, 0), (68, 0), (69, 0 - 1), (46, 6), (69, 256)]:
        cs.append([(T if (k == 69 and s == 0) else F)(call("cyw43_frame.escan_over", k, s))])
    return cs

# ----------------------------------------------------------------
def body(cases): return FRAME % "\n".join("        " + s for c in cases for s in c)

def main(out):
    global STEPS
    if FIX: STEPS = [(n, m, t, x.replace(SEVEN_WAS, SEVEN_IS), f) for n, m, t, x, f in STEPS]
    os.makedirs(out + "/issues", exist_ok=True); os.makedirs(out + "/proofs", exist_ok=True)
    for n, module, title, text, fn in STEPS:
        cases = fn(None)
        rnd = random.Random(1000 + n); order = list(range(len(cases))); rnd.shuffle(order)
        k = max(4, len(cases) // 3)
        shown = [cases[i] for i in sorted(order[:k])]; held = [cases[i] for i in sorted(order[k:])]
        ex = "fn test_examples_from_the_request() -> [] int {\n" + body(shown) + "    return 0;\n}\n"
        issue = ("# Wi-Fi step %d: %s\n%s\n## The test\n\nA test file `tests/%s_step%d_test.cho`, new, that imports `std.test` and `%s`. The examples below are right: "
                 "they were made by another implementation of the rules above. Put them in the test as they are, with the three helpers, and add "
                 "cases of your own.\n\n```\n%s\n%s```\n\n## Not part of this\n\nNo other file is changed. The module imports nothing and holds no capability: "
                 "its functions take numbers and slices and answer numbers. No function may trap on any input: a slice too short for what is "
                 "asked is the caller's mistake only where the rules above do not give an answer for it.\n") % (n, title, text, module, n, module, HELPERS, ex)
        open("%s/issues/%02d.md" % (out, n), "w").write(issue)
        fns = []
        for j in range(0, len(held), 6):
            fns.append("fn test_held_out_%d() -> [] int {\n%s    return 0;\n}\n" % (j // 6, body(held[j:j + 6])))
        open("%s/proofs/%s_proof%02d_test.cho" % (out, module, n), "w").write("import std.test;\nimport %s;\n\n%s\n%s" % (module, HELPERS, "\n".join(fns)))
        print("%2d %-9s shown %2d held %2d  %s" % (n, module, len(shown), len(held), title))

# The set as first run is `main(out)`. `oracle.py <out> fix` is the set of the second run (docs/feature-pipeline.md, section 9): step 7 says
# which bytes are not looked at, and no example of step 8 is over 96 bytes. Nothing else differs, the split of shown and held included.
SEVEN_WAS = "* `data_start`: the `n` bytes at `frame[at]` begin with those four bytes. The answer is"
SEVEN_IS = "* `data_start`: the `n` bytes at `frame[at]` begin with four such bytes. Only the fourth is looked at: the first three are not\n  examined, whatever they hold (the version byte also carries flags in its low half). The answer is"
FIX = len(sys.argv) > 2 and sys.argv[2] == "fix"
main(sys.argv[1])
