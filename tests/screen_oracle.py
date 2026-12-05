#!/usr/bin/env python3
"""The judge's oracle for the nine "screen" requests (issues/01.md .. 09.md).

A second implementation of every function, written from the requests' text alone,
and the generator of every example the tests hold.

    python3 oracle.py           rewrites proofs/*.cho (held-out examples) and
                                shown/*.cho + shown/NN.md (the examples each request shows)
    python3 oracle.py --apply   also (re)writes the "## The test" section at the end of
                                each issues/NN.md from shown/NN.md

Standard library only; deterministic (fixed seed).
"""
import os
import random
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# ====================================================================================
# The oracle: the nine requests in Python. Arrays are lists changed in place.
# ====================================================================================

# ---- step 1: outq -------------------------------------------------------------------


def q_good(q):
    if len(q) < 4:
        return False
    cap = len(q) - 3
    return 0 <= q[0] < cap and 0 <= q[1] <= cap and q[2] >= 0


def put(q, b):
    if not q_good(q):
        return -1
    if b < 0 or b > 255:
        return -2
    cap = len(q) - 3
    head, n, lost = q[0], q[1], q[2]
    if n < cap:
        q[3 + (head + n) % cap] = b
        q[1] = n + 1
        return 0
    q[3 + head] = b
    q[0] = (head + 1) % cap
    if lost < 1000000000:
        q[2] = lost + 1
    return 1


def take(q):
    if not q_good(q):
        return -1
    cap = len(q) - 3
    head, n = q[0], q[1]
    if n == 0:
        return -2
    v = q[3 + head]
    q[0] = (head + 1) % cap
    q[1] = n - 1
    return v if 0 <= v <= 255 else 0


def count(q, which):
    if not q_good(q):
        return -1
    if which == 0:
        return q[1]
    if which == 1:
        return q[2]
    if which == 2:
        return len(q) - 3
    return -2


# ---- steps 2 and 3: term ------------------------------------------------------------


def t_good(t):
    if len(t) < 4:
        return False
    cols, rows, row, col = t[0], t[1], t[2], t[3]
    return 1 <= cols <= 255 and 1 <= rows <= 255 and 0 <= row <= rows - 1 and 0 <= col <= cols


def begin(t, cols, rows):
    if len(t) < 4:
        return -1
    if cols < 1 or cols > 255 or rows < 1 or rows > 255:
        return -2
    t[0], t[1], t[2], t[3] = cols, rows, 0, 0
    return cols * rows


def apply(t, b, m):
    if not t_good(t):
        return -1
    if len(m) < 3:
        return -2
    if b < 0 or b > 255:
        return -3
    cols, rows, row, col = t[0], t[1], t[2], t[3]
    m0, m1, m2 = 0, -1, 0
    if b == 13:
        col = 0
    elif b == 10:
        if row < rows - 1:
            row += 1
        else:
            m0 = 1
    elif b == 8:
        if col > 0:
            col -= 1
    elif b == 9:
        n = (col // 8 + 1) * 8
        col = n if n <= cols - 1 else cols - 1
    else:
        v = b if 32 <= b <= 126 else 127
        if col == cols:
            col = 0
            if row < rows - 1:
                row += 1
            else:
                m0 = 1
        m1 = row * cols + col
        m2 = v
        col += 1
    t[2], t[3] = row, col
    m[0], m[1], m[2] = m0, m1, m2
    return 0


def up(g, cols, rows):
    if cols < 1 or cols > 255 or rows < 1 or rows > 255:
        return -1
    if len(g) < cols * rows:
        return -2
    for r in range(rows - 1):
        for c in range(cols):
            g[r * cols + c] = g[(r + 1) * cols + c]
    for c in range(cols):
        g[(rows - 1) * cols + c] = 32
    return 0


# ---- steps 4 to 8: paint ------------------------------------------------------------


def fit(w, h, cw, ch, m):
    if len(m) < 4:
        return -1
    if w < 1 or w > 16384 or h < 1 or h > 16384 or cw < 1 or cw > 32 or ch < 1 or ch > 64:
        return -2
    if cw > w or ch > h:
        return -3
    cols = min(w // cw, 255)
    rows = min(h // ch, 255)
    m[0], m[1], m[2], m[3] = cols, rows, (w - cols * cw) // 2, (h - rows * ch) // 2
    return 0


def pixel(r, g, b, depth, order):
    if depth not in (32, 16):
        return -1
    if order not in (0, 1):
        return -2
    if min(r, g, b) < 0 or max(r, g, b) > 255:
        return -3
    if order == 1:
        r, b = b, r
    if depth == 32:
        return 4278190080 + r * 65536 + g * 256 + b
    return (r // 8) * 2048 + (g // 4) * 32 + b // 8


def cell_at(col, row, left, top, cw, ch, pitch, depth):
    if depth not in (32, 16):
        return -1
    if not (0 <= col <= 254 and 0 <= row <= 254 and 0 <= left <= 16384 and 0 <= top <= 16384
            and 1 <= cw <= 32 and 1 <= ch <= 64 and 1 <= pitch <= 65536):
        return -2
    bpp = depth // 8
    if (left + col * cw + cw) * bpp > pitch:
        return -3
    return (top + row * ch) * pitch + (left + col * cw) * bpp


def glyph_row(font, cw, ch, c, y):
    if cw < 1 or cw > 32 or ch < 1 or ch > 64:
        return -1
    if c < 32 or c > 127:
        return -2
    if y < 0 or y >= ch:
        return -3
    rb = (cw + 7) // 8
    if len(font) < 96 * ch * rb:
        return -4
    at = ((c - 32) * ch + y) * rb
    bits = 0
    for k in range(rb):
        bits = bits * 256 + font[at + k]
    return bits


def row_words(bits, cw, fg, bg, out):
    if cw < 1 or cw > 32:
        return -1
    if len(out) < cw:
        return -2
    rb = (cw + 7) // 8
    if bits < 0 or bits >= 256 ** rb:
        return -3
    for x in range(cw):
        out[x] = fg if (bits // 2 ** (8 * rb - 1 - x)) % 2 == 1 else bg
    return cw


def scroll_plan(cols, rows, left, top, cw, ch, pitch, depth, m):
    if len(m) < 9:
        return -1
    if depth not in (32, 16):
        return -2
    if not (1 <= cols <= 255 and 1 <= rows <= 255 and 0 <= left <= 16384 and 0 <= top <= 16384
            and 1 <= cw <= 32 and 1 <= ch <= 64 and 1 <= pitch <= 65536):
        return -3
    bpp = depth // 8
    if (left + cols * cw) * bpp > pitch:
        return -4
    m[0] = top * pitch + left * bpp
    m[1] = (top + ch) * pitch + left * bpp
    m[2] = cols * cw * bpp
    m[3] = (rows - 1) * ch
    m[4] = pitch
    m[5] = (top + (rows - 1) * ch) * pitch + left * bpp
    m[6] = ch
    m[7] = cols * cw
    m[8] = (top + rows * ch - 1) * pitch + (left + cols * cw) * bpp
    return 0


# ---- step 9: bdf --------------------------------------------------------------------

_NUMBER = re.compile(rb"-?[0-9]{1,9}\Z")
_HEX = re.compile(rb"[0-9A-Fa-f]*\Z")


def bdf_lines(file):
    parts = bytes(file).split(b"\n")
    if parts[-1] == b"":      # nothing after the last byte 10 (or an empty file)
        parts.pop()
    return [p[:-1] if p.endswith(b"\r") else p for p in parts]


def bdf_words(line):
    return [w for w in re.split(rb"[ \t]+", line) if w]


def bdf_number(word):
    return int(word) if _NUMBER.match(word) else None


def bdf_judge(file):
    """Answers (code, cw, ch, glyphs): code < 0 is the refusal; glyphs maps a character
    32..127 to its ch rows (each rb bytes), the last one in the file winning."""
    lines = bdf_lines(file)
    if not lines:
        return -1, 0, 0, {}
    w = bdf_words(lines[0])
    if not w or w[0] != b"STARTFONT":
        return -1, 0, 0, {}
    state = "outside"
    cell = None
    glyphs = {}
    code = bbx = None
    cur = []
    for line in lines[1:]:
        w = bdf_words(line)
        kw = w[0] if w else None
        if state == "outside":
            if kw == b"FONTBOUNDINGBOX":
                if cell is not None:
                    return -2, 0, 0, {}
                if len(w) < 5 or any(bdf_number(x) is None for x in w[1:5]):
                    return -2, 0, 0, {}
                fw, fh = bdf_number(w[1]), bdf_number(w[2])
                if fw < 1 or fw > 32 or fh < 1 or fh > 64:
                    return -2, 0, 0, {}
                cell = (fw, fh)
            elif kw == b"STARTCHAR":
                if cell is None:
                    return -3, 0, 0, {}
                state = "char"
                code = bbx = None
            elif kw == b"ENDFONT":
                break
        elif state == "char":
            if kw == b"ENCODING":
                if len(w) < 2 or bdf_number(w[1]) is None:
                    return -4, 0, 0, {}
                code = bdf_number(w[1])
            elif kw == b"BBX":
                if len(w) < 5 or any(bdf_number(x) is None for x in w[1:5]):
                    return -4, 0, 0, {}
                bbx = (bdf_number(w[1]), bdf_number(w[2]))
            elif kw == b"BITMAP":
                if code is None:
                    return -4, 0, 0, {}
                if 32 <= code <= 127 and (bbx is None or bbx != cell):
                    return -5, 0, 0, {}
                state = "rows"
                cur = []
            elif kw in (b"STARTCHAR", b"ENDCHAR", b"ENDFONT"):
                return -6, 0, 0, {}
        else:  # in rows
            if not 32 <= code <= 127:
                if kw == b"ENDCHAR":
                    state = "outside"
            else:
                cw, ch = cell
                rb = (cw + 7) // 8
                if kw == b"ENDCHAR":
                    if len(cur) < ch:
                        return -7, 0, 0, {}
                    glyphs[code] = cur
                    state = "outside"
                else:
                    if len(cur) >= ch:
                        return -7, 0, 0, {}
                    if not w or len(w[0]) != 2 * rb or not _HEX.match(w[0]):
                        return -7, 0, 0, {}
                    cur.append(bytes.fromhex(w[0].decode("ascii")))
    if state != "outside":
        return -6, 0, 0, {}
    if cell is None:
        return -3, 0, 0, {}
    return 0, cell[0], cell[1], glyphs


def bdf_size(file, m):
    if len(m) < 2:
        return -8
    code, cw, ch, _ = bdf_judge(file)
    if code < 0:
        return code
    m[0], m[1] = cw, ch
    return 96 * ch * ((cw + 7) // 8)


def bdf_table(file, out):
    code, cw, ch, glyphs = bdf_judge(file)
    if code < 0:
        return code
    rb = (cw + 7) // 8
    n = 96 * ch * rb
    if len(out) < n:
        return -8
    for i in range(n):
        out[i] = 0
    for c, rows in glyphs.items():
        for y, row in enumerate(rows):
            for k in range(rb):
                out[((c - 32) * ch + y) * rb + k] = row[k]
    return n


# ====================================================================================
# Writing cancho
# ====================================================================================


def ci(n):
    """An int as cancho source."""
    return str(n) if n >= 0 else "0 - %d" % -n


def nl(xs):
    """A list of ints as the text the helpers read: "3,-1,20"."""
    return '"' + ",".join(str(x) for x in xs) + '"'


def hx(bs):
    return '"' + bytes(bs).hex() + '"'


def cs(bs):
    """Bytes as a cancho string literal (six escapes; other bytes must be printable or UTF-8)."""
    out = []
    text = bytes(bs).decode("utf-8")
    for ch in text:
        o = ord(ch)
        if ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif o == 0:
            out.append("\\0")
        elif o < 32 or o == 127:
            raise ValueError("byte %d cannot be written in a literal" % o)
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


H_NUMS = '''\
// how many numbers the text "3,-1,20" spells; "" spells none
fn how_many[&w](text: &w [byte]) -> [] int {
    if len(text) == 0 {
        return 0;
    }
    var n = 1;
    var i = 0;
    while i < len(text) {
        if int_of(text[i]) == ',' {
            n = n + 1;
        }
        i = i + 1;
    }
    return n;
}

// the number at place k (the first is place 0) of the text "3,-1,20"
fn num_at[&w](text: &w [byte], k: int) -> [] int {
    var i = 0;
    var at = 0;
    while i < len(text) && at < k {
        if int_of(text[i]) == ',' {
            at = at + 1;
        }
        i = i + 1;
    }
    var neg = false;
    if i < len(text) && int_of(text[i]) == '-' {
        neg = true;
        i = i + 1;
    }
    var v = 0;
    while i < len(text) && int_of(text[i]) != ',' {
        v = v * 10 + (int_of(text[i]) - '0');
        i = i + 1;
    }
    if neg {
        return 0 - v;
    }
    return v;
}

// buf's first elements become the numbers the text spells
fn fill[&b, &w](buf: &!b [int], text: &w [byte]) -> [] int {
    let n = how_many(text);
    var i = 0;
    while i < n {
        buf[i] = num_at(text, i);
        i = i + 1;
    }
    return n;
}

// buf is, in whole, the numbers the text spells
fn same[&b, &w](buf: &b [int], text: &w [byte]) -> [] bool {
    if len(buf) != how_many(text) {
        return false;
    }
    var i = 0;
    while i < len(buf) {
        if buf[i] != num_at(text, i) {
            return false;
        }
        i = i + 1;
    }
    return true;
}
'''

H_HEX = '''\
fn nib(c: int) -> [] int {
    if c >= 97 {
        return c - 87;
    }
    return c - 48;
}

// buf's first bytes become the bytes `hex` spells (lower-case hex)
fn unhex[&b, &w](buf: &!b [byte], hex: &w [byte]) -> [] int {
    var i = 0;
    while i * 2 < len(hex) {
        buf[i] = byte_of(nib(int_of(hex[2 * i])) * 16 + nib(int_of(hex[2 * i + 1])));
        i = i + 1;
    }
    return i;
}

// buf is, in whole, the bytes `hex` spells
fn same_hex[&b, &w](buf: &b [byte], hex: &w [byte]) -> [] bool {
    if len(hex) != len(buf) * 2 {
        return false;
    }
    var i = 0;
    while i < len(buf) {
        if int_of(buf[i]) != nib(int_of(hex[2 * i])) * 16 + nib(int_of(hex[2 * i + 1])) {
            return false;
        }
        i = i + 1;
    }
    return true;
}
'''


class Step:
    def __init__(self, n, module, helpers, proof_helpers=""):
        self.n = n
        self.module = module
        self.helpers = helpers            # helpers of the shown block (and of the proof)
        self.proof_helpers = proof_helpers  # helpers only the proof has
        self.cases = []                   # (kind, shown?, line)

    def add(self, kind, line, show=False):
        self.cases.append((kind, show, line))

    def shown(self):
        return [c for c in self.cases if c[1]]

    def held(self):
        return [c for c in self.cases if not c[1]]

    def head(self):
        return "edition 12;\n\nimport std.test;\nimport %s;\n\n" % self.module

    def shown_block(self):
        body = "".join("    %s\n" % line for _, _, line in self.shown())
        return (self.helpers + ("\n" if self.helpers else "")
                + "fn test_examples_from_the_request() -> [] int {\n" + body + "    return 0;\n}\n")

    def shown_file(self):
        return self.head() + self.shown_block()

    def proof_file(self):
        kinds = []
        for kind, _, _ in self.held():
            if kind not in kinds:
                kinds.append(kind)
        out = [self.head().rstrip("\n") + "\n\n",
               "// Held-out examples of screen step %d, made by oracle.py. The builder never sees this file.\n" % self.n]
        if self.helpers:
            out.append("\n" + self.helpers)
        if self.proof_helpers:
            out.append("\n" + self.proof_helpers)
        for kind in kinds:
            out.append("\nfn test_%s() -> [] int {\n" % kind)
            for k, _, line in self.held():
                if k == kind:
                    out.append("    %s\n" % line)
            out.append("    return 0;\n}\n")
        return "".join(out)

    def test_name(self):
        return "%s_step%d_test.cho" % (self.module, self.n)

    def proof_name(self):
        return "%s_proof%02d_test.cho" % (self.module, self.n)

    def section(self, how):
        nh = self.helpers.count("\nfn ") + (1 if self.helpers.startswith("fn ") else 0)
        return ("## The test\n\n"
                "A test file `tests/%s`, new, that begins `edition 12;` and imports `std.test` and `%s`. "
                "The examples below are right: they were made by another implementation of the rules above. "
                "Put them in the test as they are%s, and add cases of your own.\n\n"
                "%s\n\n```\n%s```\n" % (self.test_name(), self.module,
                                         ", with the %d helpers" % nh if nh else "", how, self.shown_block()))


# ====================================================================================
# The examples, step by step
# ====================================================================================

MAXI = 9223372036854775807


def step1():
    s = Step(1, "outq", H_NUMS + '''
// op 0 is put(q, arg), op 1 is take(q), op 2 is count(q, arg). The array begins as the
// numbers of `before` (as long as they are); the answer must be `want` and the array,
// after the call, the numbers of `after`.
fn q_is[&a, &c](op: int, before: &a [byte], arg: int, want: int, after: &c [byte]) -> [] bool {
    var ok = false;
    region r {
        let q = alloc_slice[r](how_many(before), 0);
        fill(q, before);
        var got = 0 - 99;
        if op == 0 {
            got = outq.put(q, arg);
        }
        if op == 1 {
            got = outq.take(q);
        }
        if op == 2 {
            got = outq.count(q, arg);
        }
        ok = got == want && same(q, after);
    }
    return ok;
}

fn put_is[&a, &c](before: &a [byte], b: int, want: int, after: &c [byte]) -> [] bool {
    return q_is(0, before, b, want, after);
}

fn take_is[&a, &c](before: &a [byte], want: int, after: &c [byte]) -> [] bool {
    return q_is(1, before, 0, want, after);
}

fn count_is[&a](q: &a [byte], which: int, want: int) -> [] bool {
    return q_is(2, q, which, want, q);
}
''')

    def p(kind, q, b, show=False):
        q2 = list(q)
        r = put(q2, b)
        s.add(kind, "test.assert(put_is(%s, %s, %s, %s));" % (nl(q), ci(b), ci(r), nl(q2)), show)

    def t(kind, q, show=False):
        q2 = list(q)
        r = take(q2)
        s.add(kind, "test.assert(take_is(%s, %s, %s));" % (nl(q), ci(r), nl(q2)), show)

    def c(kind, q, which, show=False):
        r = count(list(q), which)
        s.add(kind, "test.assert(count_is(%s, %s, %s));" % (nl(q), ci(which), ci(r)), show)

    # put with room
    p("put_with_room", [0, 0, 0, 0, 0, 0, 0], 65, True)
    p("put_with_room", [0, 2, 0, 10, 11, 0, 0], 12, True)
    p("put_with_room", [3, 2, 5, 7, 7, 7, 40, 41], 255, True)   # wraps to place 0
    p("put_with_room", [2, 1, 0, 9, 9, 33], 0)
    p("put_with_room", [1, 3, 7, 21, 22, 23, 24, 25], 100)
    p("put_with_room", [4, 4, 0, 1, 2, 3, 4, 5], 200)           # the last free place
    # put on a full queue
    p("put_full", [0, 4, 0, 1, 2, 3, 4], 9, True)
    p("put_full", [3, 4, 2, 1, 2, 3, 4], 9, True)               # head wraps to 0
    p("put_full", [1, 3, 41, 5, 6, 7], 0)
    p("put_full", [2, 5, 999999998, 1, 2, 3, 4, 5], 77)
    # the lost count stops
    p("put_lost_stops", [0, 2, 1000000000, 5, 6], 7, True)
    p("put_lost_stops", [1, 2, 999999999, 5, 6], 7)
    p("put_lost_stops", [0, 3, 1000000001, 5, 6, 7], 1)
    p("put_lost_stops", [2, 3, 4000000000, 5, 6, 7], 1)
    # a wrong byte
    p("put_wrong_byte", [0, 0, 0, 0, 0], -1, True)
    p("put_wrong_byte", [0, 1, 0, 8, 0], 256, True)
    p("put_wrong_byte", [1, 2, 3, 8, 9], 1000)                  # full and a wrong byte: -2
    p("put_wrong_byte", [0, 0, 0, 0], -255)
    # not good
    p("put_not_good", [0, 0, 0], 65, True)                      # no place at all
    p("put_not_good", [], 65)
    p("put_not_good", [0], 65)
    p("put_not_good", [4, 0, 0, 0, 0, 0, 0], 65, True)          # head == cap
    p("put_not_good", [-1, 0, 0, 0, 0, 0, 0], 65)
    p("put_not_good", [0, 5, 0, 0, 0, 0, 0], 65)                # n == cap + 1
    p("put_not_good", [0, -1, 0, 0, 0, 0, 0], 65)
    p("put_not_good", [0, 0, -1, 0, 0, 0, 0], 65, True)
    p("put_not_good", [1, 0, 0, 0], 65)                         # cap 1, head 1
    # take
    t("take", [0, 1, 0, 65, 0], True)
    t("take", [1, 2, 0, 12, 10, 11], True)                      # head wraps to 0
    t("take", [2, 3, 9, 1, 2, 3, 4], True)
    t("take", [3, 4, 5, 255, 0, 17, 254])
    t("take", [0, 1, 0, 0])
    t("take_empty", [0, 0, 0, 65, 66], True)
    t("take_empty", [2, 0, 7, 1, 2, 3])
    t("take_not_good", [0, 0, 0], True)
    t("take_not_good", [2, 1, 0, 5, 6])
    t("take_not_good", [0, 3, 0, 5, 6])
    t("take_not_good", [0, 1, -5, 5, 6])
    t("take_not_good", [0, 1])
    t("take_place_not_a_byte", [0, 1, 0, 256, 7], True)
    t("take_place_not_a_byte", [1, 2, 0, 7, -1])
    t("take_place_not_a_byte", [0, 2, 3, 100000, 4])
    # count
    c("count", [1, 2, 7, 0, 0, 0, 0, 0], 0, True)
    c("count", [1, 2, 7, 0, 0, 0, 0, 0], 1, True)
    c("count", [1, 2, 7, 0, 0, 0, 0, 0], 2, True)
    c("count", [0, 0, 0, 0], 2)
    c("count", [0, 1, 1000000000, 9], 1)
    c("count", [0, 0, 3000000000, 9, 9], 1)
    c("count_wrong_which", [1, 2, 7, 0, 0, 0, 0, 0], 3, True)
    c("count_wrong_which", [1, 2, 7, 0, 0, 0, 0, 0], -1)
    c("count_not_good", [0, 0, 0], 0, True)
    c("count_not_good", [3, 0, 0, 1, 1, 1], 2)
    c("count_not_good", [0, 0, -1, 1, 1, 1], 7)                 # not good comes before a wrong which
    # kinds only the proof has
    p("order_of_the_answers", [0, 0, 0], 256)                   # not good and a wrong byte: -1
    p("order_of_the_answers", [9, 0, 0, 0], -7)
    p("very_large_numbers", [MAXI, 0, 0, 1, 2], 5)
    p("very_large_numbers", [0, MAXI, 0, 1, 2], 5)
    p("very_large_numbers", [1, 2, MAXI, 1, 2], 5)              # full; the count is left alone
    p("very_large_numbers", [0, 0, 0, 1, 2], MAXI)
    p("very_large_numbers", [0, 0, 0, 1, 2], -MAXI)
    t("very_large_numbers", [0, 1, MAXI, MAXI, 2])
    t("very_large_numbers", [-MAXI, 1, 0, 1, 2])
    c("very_large_numbers", [0, 2, MAXI, 1, 2], 1)
    c("very_large_numbers", [0, 0, 0, 1, 2], MAXI)
    p("one_place", [0, 0, 0, 0], 5)
    p("one_place", [0, 1, 0, 5], 6)
    t("one_place", [0, 1, 4, 6])

    # a story: one queue through many calls
    rng = random.Random(101)
    q = [0] * 7
    lines = ["region r {", "    let q = alloc_slice[r](7, 0);"]
    for i in range(22):
        if rng.random() < 0.68:
            b = rng.randrange(256)
            lines.append("    test.assert(outq.put(q, %d) == %s);" % (b, ci(put(q, b))))
        else:
            lines.append("    test.assert(outq.take(q) == %s);" % ci(take(q)))
        if i % 7 == 6:
            lines.append("    test.assert(same(q, %s));" % nl(q))
    lines.append("    test.assert(outq.count(q, 0) == %d && outq.count(q, 1) == %d);" % (count(q, 0), count(q, 1)))
    lines.append("    test.assert(same(q, %s));" % nl(q))
    lines.append("}")
    s.add("one_queue_through_many_calls", "\n    ".join(lines))
    s.how = ("A line `put_is(before, b, want, after)` says: on an array that holds the numbers of `before`, "
             "`put(q, b)` answers `want` and leaves the array as `after`. `take_is(before, want, after)` is the "
             "same for `take`, and `count_is(q, which, want)` for `count` (the array must be left as it was).")
    return s


H_TERM = H_NUMS + '''
// `begin(t, cols, rows)` on an array that holds `before`: the answer must be `want`
// and the array, after the call, `after`.
fn begin_is[&a, &c](before: &a [byte], cols: int, rows: int, want: int, after: &c [byte]) -> [] bool {
    var ok = false;
    region r {
        let t = alloc_slice[r](how_many(before), 0);
        fill(t, before);
        let got = term.begin(t, cols, rows);
        ok = got == want && same(t, after);
    }
    return ok;
}

// `apply(t, b, m)` with t holding `before` and m an array of `mlen` elements, each 555:
// the answer must be `want`, t after the call `after`, and m after the call `m_after`.
fn apply_is[&a, &c, &d](before: &a [byte], b: int, mlen: int, want: int, after: &c [byte], m_after: &d [byte]) -> [] bool {
    var ok = false;
    region r {
        let t = alloc_slice[r](how_many(before), 0);
        let m = alloc_slice[r](mlen, 555);
        fill(t, before);
        let got = term.apply(t, b, m);
        ok = got == want && same(t, after) && same(m, m_after);
    }
    return ok;
}
'''


def step2():
    s = Step(2, "term", H_TERM)

    def b(kind, t, cols, rows, show=False):
        t2 = list(t)
        r = begin(t2, cols, rows)
        s.add(kind, "test.assert(begin_is(%s, %s, %s, %s, %s));" % (nl(t), ci(cols), ci(rows), ci(r), nl(t2)), show)

    def a(kind, t, byte, show=False, mlen=3):
        t2 = list(t)
        m = [555] * mlen
        r = apply(t2, byte, m)
        s.add(kind, "test.assert(apply_is(%s, %s, %d, %s, %s, %s));" % (nl(t), ci(byte), mlen, ci(r), nl(t2), nl(m)), show)

    b("begin", [9, 9, 9, 9], 80, 25, True)
    b("begin", [0, 0, 0, 0], 1, 1, True)
    b("begin", [7, 7, 7, 7], 255, 255)
    b("begin", [5, 6, 7, 8, 9, 10], 100, 37)                    # elements after the fourth are left
    b("begin", [0, 0, 0, 0], 255, 1)
    b("begin_refused", [9, 9, 9], 80, 25, True)
    b("begin_refused", [], 80, 25)
    b("begin_refused", [9, 9, 9, 9], 0, 25, True)
    b("begin_refused", [9, 9, 9, 9], 256, 25)
    b("begin_refused", [9, 9, 9, 9], 80, 0)
    b("begin_refused", [9, 9, 9, 9], 80, 256, True)
    b("begin_refused", [9, 9, 9, 9], -80, 25)
    b("begin_refused", [9, 9, 9], 0, 0)                         # too short comes first

    T = [80, 25]
    a("written", T + [0, 0], 65, True)
    a("written", T + [3, 79], 126, True)                        # the last column: col becomes cols
    a("written", T + [3, 80], 66, True)                         # past the last column: next line
    a("written", T + [24, 80], 67, True)                        # ... on the last row: the grid goes up
    a("written", T + [24, 79], 32)
    a("written", T + [12, 40], 33)
    a("written", [10, 4, 2, 9], 120)
    a("written", [10, 4, 3, 10], 121)
    a("written", [10, 4, 2, 10], 122)
    a("written_as_127", T + [5, 5], 127, True)
    a("written_as_127", T + [5, 5], 0, True)
    a("written_as_127", T + [5, 5], 255)
    a("written_as_127", T + [5, 5], 128)
    a("written_as_127", T + [5, 5], 7)
    a("written_as_127", T + [5, 5], 11)
    a("written_as_127", T + [5, 5], 12)
    a("written_as_127", T + [5, 5], 14)
    a("written_as_127", T + [5, 5], 31, True)
    a("written_as_127", T + [24, 80], 27)
    a("carriage_return", T + [7, 33], 13, True)
    a("carriage_return", T + [24, 80], 13)
    a("carriage_return", T + [0, 0], 13)
    a("line_feed", T + [7, 33], 10, True)
    a("line_feed", T + [24, 33], 10, True)                      # the last row: the grid goes up
    a("line_feed", T + [23, 0], 10)
    a("line_feed", T + [24, 80], 10)                            # col stays cols
    a("line_feed", T + [2, 80], 10, True)
    a("backspace", T + [7, 33], 8, True)
    a("backspace", T + [7, 0], 8, True)
    a("backspace", T + [7, 80], 8)
    a("backspace", T + [0, 1], 8)
    a("tab", T + [1, 0], 9, True)
    a("tab", T + [1, 7], 9)
    a("tab", T + [1, 8], 9, True)
    a("tab", T + [1, 71], 9)
    a("tab", T + [1, 72], 9, True)                              # 80 is past 79
    a("tab", T + [1, 79], 9, True)
    a("tab", T + [1, 80], 9)
    a("tab", [81, 5, 4, 72], 9)                                 # 80 is the last column here
    a("tab", [5, 5, 0, 0], 9)
    a("apply_refused", [80, 25, 25, 0], 65, True)               # row == rows
    a("apply_refused", [80, 25, 0, 81], 65, True)               # col == cols + 1
    a("apply_refused", [80, 25, 0], 65)
    a("apply_refused", [0, 25, 0, 0], 65)
    a("apply_refused", [256, 25, 0, 0], 65)
    a("apply_refused", [80, 0, 0, 0], 65)
    a("apply_refused", [80, 256, 0, 0], 65)
    a("apply_refused", [80, 25, -1, 0], 65)
    a("apply_refused", [80, 25, 0, -1], 65)
    a("apply_refused", T + [0, 0], 65, True, mlen=2)
    a("apply_refused", T + [0, 0], 65, mlen=0)
    a("apply_refused", T + [0, 0], -1, True)
    a("apply_refused", T + [0, 0], 256, True)
    a("apply_refused", T + [24, 80], 1000)
    # kinds only the proof has
    a("order_of_the_answers", [80, 25, 25, 0], 256, mlen=2)     # -1 first
    a("order_of_the_answers", [80, 25, 0, 0], 256, mlen=2)      # then -2
    a("order_of_the_answers", [], -1, mlen=0)
    a("longer_arrays", [80, 25, 24, 80, 11, 12], 90, mlen=5)
    a("longer_arrays", [80, 25, 3, 3, -4], 10, mlen=4)
    a("longer_arrays", [80, 25, 99, 3, -4], 10, mlen=4)
    a("grid_of_one_cell", [1, 1, 0, 0], 65)
    a("grid_of_one_cell", [1, 1, 0, 1], 66)
    a("grid_of_one_cell", [1, 1, 0, 1], 10)
    a("grid_of_one_cell", [1, 1, 0, 1], 9)
    a("grid_of_one_cell", [1, 1, 0, 0], 9)
    a("grid_of_one_cell", [1, 1, 0, 1], 8)
    a("largest_grid", [255, 255, 254, 255], 48)
    a("largest_grid", [255, 255, 254, 254], 49)
    a("largest_grid", [255, 255, 253, 255], 50)
    a("largest_grid", [255, 255, 254, 248], 9)

    # a story: one state through many bytes
    rng = random.Random(202)
    t = [0, 0, 0, 0]
    lines = ["region r {", "    let t = alloc_slice[r](4, 0);", "    let m = alloc_slice[r](3, 0);",
             "    test.assert(term.begin(t, 6, 3) == %d);" % begin(t, 6, 3)]
    feed = b"ab\r\ncdefgh\ti\n\n\x08\x08xyzzy\n12345678901\r\t\tq"
    for byte in feed:
        m = [0, 0, 0]
        r = apply(t, byte, m)
        lines.append("    test.assert(term.apply(t, %d, m) == %d && same(t, %s) && same(m, %s));" % (byte, r, nl(t), nl(m)))
    lines.append("}")
    s.add("one_state_through_many_bytes", "\n    ".join(lines))
    s.how = ("A line `apply_is(before, b, mlen, want, after, m_after)` says: with `t` holding the numbers of "
             "`before` and `m` an array of `mlen` elements that are all 555, `apply(t, b, m)` answers `want`, "
             "leaves `t` as `after` and `m` as `m_after`. `begin_is(before, cols, rows, want, after)` is the same "
             "for `begin`.")
    return s


def pat(i):
    return (i * 31 + 7) % 256


def step3():
    s = Step(3, "term", H_HEX + '''
// `up(g, cols, rows)` on an array that holds the bytes `before` spells: the answer must
// be `want` and the array, after the call, the bytes `after` spells.
fn up_is[&a, &c](before: &a [byte], cols: int, rows: int, want: int, after: &c [byte]) -> [] bool {
    var ok = false;
    region r {
        let g = alloc_slice[r](len(before) / 2, byte_of(0));
        unhex(g, before);
        let got = term.up(g, cols, rows);
        ok = got == want && same_hex(g, after);
    }
    return ok;
}
''', proof_helpers='''\
fn pat(i: int) -> [] int {
    return (i * 31 + 7) % 256;
}

// an array of n bytes, byte i being pat(i): `up` must answer `want`; when want is 0 the
// grid went up one line and nothing after it changed, otherwise nothing changed
fn up_large(n: int, cols: int, rows: int, want: int) -> [] bool {
    var ok = false;
    region r {
        let g = alloc_slice[r](n, byte_of(0));
        var i = 0;
        while i < n {
            g[i] = byte_of(pat(i));
            i = i + 1;
        }
        ok = term.up(g, cols, rows) == want;
        i = 0;
        while i < n {
            var w = pat(i);
            if want == 0 && i < cols * rows {
                w = 32;
                if i < cols * (rows - 1) {
                    w = pat(i + cols);
                }
            }
            if int_of(g[i]) != w {
                ok = false;
            }
            i = i + 1;
        }
    }
    return ok;
}

// A grid of cols by rows spaces and a state from `begin`; every byte of `text` goes
// through `apply`, the grid goes up when m[0] says so, the cell m[1] becomes m[2].
// The grid must end as `want` and the place as `row`, `col`.
fn shows[&x, &w](cols: int, rows: int, text: &x [byte], want: &w [byte], row: int, col: int) -> [] bool {
    var ok = false;
    region r {
        let t = alloc_slice[r](4, 0);
        let m = alloc_slice[r](3, 0);
        let g = alloc_slice[r](cols * rows, byte_of(32));
        ok = term.begin(t, cols, rows) == cols * rows && len(want) == cols * rows;
        var i = 0;
        while ok && i < len(text) {
            ok = term.apply(t, int_of(text[i]), m) == 0;
            if ok && m[0] == 1 {
                ok = term.up(g, cols, rows) == 0;
            }
            if ok && m[1] != 0 - 1 {
                ok = m[1] >= 0 && m[1] < cols * rows && m[2] >= 32 && m[2] <= 127;
                if ok {
                    g[m[1]] = byte_of(m[2]);
                }
            }
            i = i + 1;
        }
        i = 0;
        while ok && i < cols * rows {
            ok = int_of(g[i]) == int_of(want[i]);
            i = i + 1;
        }
        ok = ok && t[2] == row && t[3] == col;
    }
    return ok;
}
''')

    def u(kind, g, cols, rows, show=False):
        g2 = list(g)
        r = up(g2, cols, rows)
        s.add(kind, "test.assert(up_is(%s, %s, %s, %s, %s));" % (hx(g), ci(cols), ci(rows), ci(r), hx(g2)), show)

    def ul(kind, n, cols, rows):
        g = [pat(i) for i in range(n)]
        r = up(g, cols, rows)
        s.add(kind, "test.assert(up_large(%d, %s, %s, %s));" % (n, ci(cols), ci(rows), ci(r)))

    rng = random.Random(303)

    def rb(n):
        return [rng.randrange(256) for _ in range(n)]

    u("up", b"abcdef", 3, 2, True)
    u("up", b"abcdef", 2, 3, True)
    u("up", rb(12), 4, 3, True)
    u("up", rb(12), 3, 4)
    u("up", rb(20), 5, 4)
    u("up", rb(16), 8, 2)
    u("up", [32] * 6, 3, 2)
    u("one_row", b"abcd", 4, 1, True)
    u("one_row", rb(7), 7, 1)
    u("one_row", [0], 1, 1, True)
    u("one_column", b"abcd", 1, 4, True)
    u("one_column", rb(6), 1, 6)
    u("longer_array", b"abcdefXYZ", 3, 2, True)                 # the last three are not the grid's
    u("longer_array", rb(10), 2, 3)
    u("longer_array", rb(9), 4, 1)
    u("longer_array", rb(5), 1, 1, True)
    u("array_too_short", b"abcde", 3, 2, True)
    u("array_too_short", [], 1, 1, True)
    u("array_too_short", rb(11), 4, 3)
    u("array_too_short", rb(11), 3, 4)
    u("array_too_short", rb(8), 255, 255)
    u("array_too_short", rb(3), 2, 2, True)
    u("wrong_size", b"abcdef", 0, 2, True)
    u("wrong_size", b"abcdef", 3, 0, True)
    u("wrong_size", b"abcdef", 256, 1)
    u("wrong_size", b"abcdef", 1, 256, True)
    u("wrong_size", b"abcdef", -3, 2, True)
    u("wrong_size", b"abcdef", 3, -2)
    u("wrong_size", b"abcdef", -2, -3)                          # the product would fit; still -1
    # kinds only the proof has
    u("order_of_the_answers", [], 0, 0)                         # a wrong size comes before too short
    u("order_of_the_answers", rb(2), 256, 256)
    u("order_of_the_answers", [], 1000000, 1)
    u("very_large_numbers", rb(4), MAXI, 1)
    u("very_large_numbers", rb(4), 1, MAXI)
    u("very_large_numbers", rb(4), MAXI, MAXI)
    u("very_large_numbers", rb(4), -MAXI, 2)
    ul("large_grids", 2000, 80, 25)
    ul("large_grids", 2100, 80, 25)
    ul("large_grids", 1999, 80, 25)
    ul("large_grids", 255, 255, 1)
    ul("large_grids", 300, 1, 255)
    ul("large_grids", 254, 1, 255)
    ul("large_grids", 65025, 255, 255)
    ul("large_grids", 65024, 255, 255)

    def story(cols, rows, text):
        t = [0, 0, 0, 0]
        g = [32] * (cols * rows)
        begin(t, cols, rows)
        for byte in text:
            m = [0, 0, 0]
            assert apply(t, byte, m) == 0
            if m[0] == 1:
                assert up(g, cols, rows) == 0
            if m[1] != -1:
                g[m[1]] = m[2]
        s.add("apply_and_up_together", "test.assert(shows(%d, %d, %s, %s, %d, %d));"
              % (cols, rows, cs(text), cs(bytes(g)), t[2], t[3]))

    story(5, 3, b"hello")
    story(5, 3, b"hello world, this is long")
    story(8, 2, b"one\r\ntwo\r\nthree\r\nfour")
    story(6, 3, b"a\nb\nc\nd\ne")
    story(10, 4, b"x\ty\tz\r\nabc\r\n\n\n\nend")
    story(1, 1, b"abc")
    story(4, 2, b"abcd\nef\rg\n\nhijklmnop")
    s.how = ("A line `up_is(before, cols, rows, want, after)` says: on an array that holds the bytes `before` "
             "spells in hex (two digits a byte; 61 is `a`, 20 is a space), `up(g, cols, rows)` answers `want` "
             "and leaves the array as the bytes `after` spells.")
    return s


def step4():
    s = Step(4, "paint", H_NUMS + '''
// `fit(w, h, cw, ch, m)` with m an array of `mlen` elements, each 555: the answer must
// be `want` and m, after the call, the numbers of `m_after`.
fn fit_is[&a](w: int, h: int, cw: int, ch: int, mlen: int, want: int, m_after: &a [byte]) -> [] bool {
    var ok = false;
    region r {
        let m = alloc_slice[r](mlen, 555);
        let got = paint.fit(w, h, cw, ch, m);
        ok = got == want && same(m, m_after);
    }
    return ok;
}
''')

    def f(kind, w, h, cw, ch, show=False, mlen=4):
        m = [555] * mlen
        r = fit(w, h, cw, ch, m)
        s.add(kind, "test.assert(fit_is(%s, %s, %s, %s, %d, %s, %s));" % (ci(w), ci(h), ci(cw), ci(ch), mlen, ci(r), nl(m)), show)

    rng = random.Random(404)
    f("fit", 1920, 1080, 8, 16, True)
    f("fit", 1024, 768, 8, 16, True)
    f("fit", 800, 480, 12, 22, True)
    f("fit", 1366, 768, 9, 18)
    f("fit", 640, 480, 8, 16, True)
    f("fit", 100, 37, 7, 5)
    for _ in range(5):
        f("fit", rng.randrange(40, 2000), rng.randrange(40, 1200), rng.randrange(5, 33), rng.randrange(8, 65))
    f("at_most_255", 3840, 2160, 8, 8, True)                    # both more than 255
    f("at_most_255", 2040, 4080, 8, 16, True)                   # exactly 255 each way
    f("at_most_255", 2048, 4096, 8, 16)                         # 256 each way
    f("at_most_255", 16384, 16384, 1, 1, True)
    f("at_most_255", 16384, 16384, 32, 64)
    f("at_most_255", 16384, 100, 3, 64)
    f("at_most_255", 255, 255, 1, 1)
    f("one_cell", 8, 16, 8, 16, True)
    f("one_cell", 1, 1, 1, 1)
    f("one_cell", 15, 31, 8, 16, True)
    f("one_cell", 32, 64, 32, 64)
    f("no_cell_fits", 7, 16, 8, 16, True)
    f("no_cell_fits", 8, 15, 8, 16, True)
    f("no_cell_fits", 1, 1, 2, 1)
    f("no_cell_fits", 31, 63, 32, 64)
    f("wrong_number", 0, 100, 8, 16, True)
    f("wrong_number", 16385, 100, 8, 16)
    f("wrong_number", 100, 0, 8, 16)
    f("wrong_number", 100, 16385, 8, 16, True)
    f("wrong_number", 100, 100, 0, 16)
    f("wrong_number", 100, 100, 33, 16, True)
    f("wrong_number", 100, 100, 8, 0)
    f("wrong_number", 100, 100, 8, 65)
    f("wrong_number", -100, 100, 8, 16)
    f("wrong_number", 100, 100, 8, -16)
    f("array_too_short", 1920, 1080, 8, 16, True, mlen=3)
    f("array_too_short", 1920, 1080, 8, 16, mlen=0)
    # kinds only the proof has
    f("order_of_the_answers", 0, 0, 0, 0, mlen=3)               # too short first
    f("order_of_the_answers", 20, 100, 33, 16)                  # a wrong number before no cell fits
    f("order_of_the_answers", 4, 100, 8, 65)
    f("longer_array", 1920, 1080, 8, 16, mlen=7)
    f("longer_array", 7, 7, 8, 8, mlen=6)
    f("very_large_numbers", MAXI, 100, 8, 16)
    f("very_large_numbers", 100, 100, MAXI, 16)
    f("very_large_numbers", 100, -MAXI, 8, 16)
    f("very_large_numbers", 100, 100, 8, MAXI)
    s.how = ("A line `fit_is(w, h, cw, ch, mlen, want, m_after)` says: with `m` an array of `mlen` elements that "
             "are all 555, `fit(w, h, cw, ch, m)` answers `want` and leaves `m` as the numbers of `m_after`.")
    return s


def step5():
    s = Step(5, "paint", "")

    def p(kind, r, g, b, depth, order, show=False):
        v = pixel(r, g, b, depth, order)
        s.add(kind, "test.assert(paint.pixel(%s, %s, %s, %s, %s) == %s);" % (ci(r), ci(g), ci(b), ci(depth), ci(order), ci(v)), show)

    rng = random.Random(505)
    p("depth_32", 255, 0, 0, 32, 0, True)
    p("depth_32", 255, 0, 0, 32, 1, True)
    p("depth_32", 18, 52, 86, 32, 0, True)
    p("depth_32", 18, 52, 86, 32, 1)
    p("depth_32", 0, 0, 0, 32, 0, True)
    p("depth_32", 0, 0, 0, 32, 1)
    p("depth_32", 255, 255, 255, 32, 0)
    p("depth_32", 255, 255, 255, 32, 1, True)
    p("depth_32", 0, 255, 0, 32, 1)
    p("depth_32", 0, 0, 255, 32, 0)
    for _ in range(4):
        p("depth_32", rng.randrange(256), rng.randrange(256), rng.randrange(256), 32, rng.randrange(2))
    p("depth_16", 255, 0, 0, 16, 0, True)
    p("depth_16", 255, 0, 0, 16, 1, True)
    p("depth_16", 255, 255, 255, 16, 0, True)
    p("depth_16", 0, 0, 0, 16, 1)
    p("depth_16", 0, 255, 0, 16, 0)
    p("depth_16", 0, 0, 255, 16, 0)
    p("depth_16", 0, 0, 255, 16, 1)
    p("depth_16", 18, 52, 86, 16, 0, True)
    p("depth_16", 18, 52, 86, 16, 1, True)
    for _ in range(4):
        p("depth_16", rng.randrange(256), rng.randrange(256), rng.randrange(256), 16, rng.randrange(2))
    p("low_bits_dropped", 7, 3, 7, 16, 0, True)                 # all under one step: 0
    p("low_bits_dropped", 8, 4, 8, 16, 0, True)
    p("low_bits_dropped", 7, 3, 7, 16, 1)
    p("low_bits_dropped", 8, 4, 8, 16, 1)
    p("low_bits_dropped", 248, 252, 248, 16, 0)
    p("low_bits_dropped", 247, 251, 247, 16, 1)
    p("low_bits_dropped", 15, 7, 16, 16, 0)
    p("wrong_depth", 1, 2, 3, 24, 0, True)
    p("wrong_depth", 1, 2, 3, 0, 0)
    p("wrong_depth", 1, 2, 3, 8, 1, True)
    p("wrong_depth", 1, 2, 3, -32, 0)
    p("wrong_depth", 1, 2, 3, 15, 0)
    p("wrong_depth", 1, 2, 3, 33, 0)
    p("wrong_order", 1, 2, 3, 32, 2, True)
    p("wrong_order", 1, 2, 3, 16, -1, True)
    p("wrong_order", 1, 2, 3, 16, 32)
    p("wrong_colour", 256, 0, 0, 32, 0, True)
    p("wrong_colour", 0, -1, 0, 32, 0, True)
    p("wrong_colour", 0, 0, 256, 16, 1, True)
    p("wrong_colour", -1, 0, 0, 16, 0)
    p("wrong_colour", 0, 256, 0, 16, 1)
    p("wrong_colour", 0, 0, -1, 32, 1)
    p("wrong_colour", 1000, 1000, 1000, 32, 0)
    # kinds only the proof has
    p("order_of_the_answers", 256, 0, 0, 24, 2)                 # depth first
    p("order_of_the_answers", 256, 0, 0, 32, 2)                 # then order
    p("order_of_the_answers", -1, -1, -1, 0, 0)
    p("very_large_numbers", MAXI, 0, 0, 32, 0)
    p("very_large_numbers", 0, MAXI, 0, 16, 1)
    p("very_large_numbers", 0, 0, -MAXI, 32, 1)
    p("very_large_numbers", 1, 2, 3, MAXI, 0)
    p("very_large_numbers", 1, 2, 3, 16, MAXI)
    s.how = "Each line is one call and its answer."
    return s


def step6():
    s = Step(6, "paint", "")

    def c(kind, col, row, left, top, cw, ch, pitch, depth, show=False):
        v = cell_at(col, row, left, top, cw, ch, pitch, depth)
        s.add(kind, "test.assert(paint.cell_at(%s) == %s);"
              % (", ".join(ci(x) for x in (col, row, left, top, cw, ch, pitch, depth)), ci(v)), show)

    rng = random.Random(606)
    c("cell", 0, 0, 0, 0, 8, 16, 7680, 32, True)
    c("cell", 1, 0, 0, 0, 8, 16, 7680, 32, True)
    c("cell", 0, 1, 0, 0, 8, 16, 7680, 32, True)
    c("cell", 10, 5, 4, 12, 8, 16, 4096, 32, True)
    c("cell", 10, 5, 4, 12, 8, 16, 2048, 16, True)
    c("cell", 79, 24, 0, 0, 8, 16, 2560, 32, True)
    c("cell", 239, 66, 0, 4, 8, 16, 7680, 32)
    for _ in range(8):
        cw = rng.randrange(4, 33)
        ch = rng.randrange(6, 65)
        cols = rng.randrange(20, 120)
        left = rng.randrange(0, 40)
        depth = rng.choice((32, 16))
        pitch = (left * 2 + cols * cw) * (depth // 8) + rng.choice((0, 0, 8, 64))
        c("cell", rng.randrange(cols), rng.randrange(100), left, rng.randrange(0, 60), cw, ch, pitch, depth)
    c("right_edge", 99, 3, 0, 0, 8, 16, 3200, 32, True)         # the edge is exactly the line's end
    c("right_edge", 100, 3, 0, 0, 8, 16, 3200, 32, True)
    c("right_edge", 99, 3, 1, 0, 8, 16, 3200, 32)
    c("right_edge", 99, 3, 0, 0, 8, 16, 3199, 32)
    c("right_edge", 99, 3, 0, 0, 8, 16, 1600, 16, True)
    c("right_edge", 99, 3, 0, 0, 8, 16, 1599, 16, True)
    c("right_edge", 0, 0, 0, 0, 1, 1, 1, 16)
    c("right_edge", 0, 0, 0, 0, 1, 1, 2, 16)
    c("right_edge", 0, 0, 0, 0, 1, 1, 3, 32)
    c("right_edge", 0, 0, 0, 0, 1, 1, 4, 32)
    c("right_edge", 0, 7, 16384, 0, 1, 1, 65536, 32)            # left alone is past the line
    c("ends_of_the_ranges", 254, 254, 0, 16384, 32, 64, 65536, 32, True)
    c("ends_of_the_ranges", 254, 254, 8224, 16384, 32, 64, 65536, 16)
    c("ends_of_the_ranges", 0, 254, 16384, 16384, 1, 64, 65536, 16)
    c("ends_of_the_ranges", 0, 0, 0, 0, 1, 1, 65536, 32)
    c("wrong_depth", 0, 0, 0, 0, 8, 16, 7680, 24, True)
    c("wrong_depth", 0, 0, 0, 0, 8, 16, 7680, 0)
    c("wrong_depth", 0, 0, 0, 0, 8, 16, 7680, 8, True)
    c("wrong_depth", 0, 0, 0, 0, 8, 16, 7680, -16)
    base = [3, 3, 10, 10, 8, 16, 7680, 32]
    names = ["col", "row", "left", "top", "cw", "ch", "pitch"]
    bad = [(-1, 255), (-1, 255), (-1, 16385), (-1, 16385), (0, 33), (0, 65), (0, 65537)]
    shown = {(0, 1), (2, 0), (4, 0), (6, 1), (5, 1)}
    for i in range(7):
        for j in range(2):
            a = list(base)
            a[i] = bad[i][j]
            c("wrong_number", *a, show=(i, j) in shown)
    # kinds only the proof has
    c("order_of_the_answers", 255, 0, 0, 0, 8, 16, 7680, 24)    # depth first
    c("order_of_the_answers", 100, 0, 0, 0, 8, 16, 0, 32)       # a wrong number before the edge
    c("order_of_the_answers", 100, 0, 0, 0, 33, 16, 8, 16)
    c("very_large_numbers", MAXI, 0, 0, 0, 8, 16, 7680, 32)
    c("very_large_numbers", 0, MAXI, 0, 0, 8, 16, 7680, 32)
    c("very_large_numbers", 0, 0, MAXI, MAXI, 8, 16, 7680, 16)
    c("very_large_numbers", 0, 0, 0, 0, MAXI, MAXI, 7680, 16)
    c("very_large_numbers", 0, 0, 0, 0, 8, 16, MAXI, 32)
    c("very_large_numbers", 0, 0, 0, 0, 8, 16, 7680, MAXI)
    c("very_large_numbers", -MAXI, 0, 0, 0, 8, 16, 7680, 32)
    s.how = ("Each line is one call and its answer; the numbers are in the function's order: "
             "`col, row, left, top, cw, ch, pitch, depth`.")
    return s


def step7():
    s = Step(7, "paint", '''\
// A font table of `n` bytes, byte i being (i * a + b) % 256:
// `glyph_row(font, cw, ch, c, y)` must answer `want`.
fn glyph_is(n: int, a: int, b: int, cw: int, ch: int, c: int, y: int, want: int) -> [] bool {
    var ok = false;
    region r {
        let font = alloc_slice[r](n, byte_of(0));
        var i = 0;
        while i < n {
            font[i] = byte_of((i * a + b) % 256);
            i = i + 1;
        }
        ok = paint.glyph_row(font, cw, ch, c, y) == want;
    }
    return ok;
}

// `row_words(bits, cw, fg, bg, out)` with out an array of `n` elements, each 555: the
// answer must be `want`, and element x of out, after the call, what the letter x of
// `after` says: `#` is fg, `.` is bg, `?` is 555 (not written).
fn words_is[&a](bits: int, cw: int, fg: int, bg: int, n: int, want: int, after: &a [byte]) -> [] bool {
    var ok = false;
    region r {
        let out = alloc_slice[r](n, 555);
        ok = paint.row_words(bits, cw, fg, bg, out) == want && len(after) == n;
        var x = 0;
        while ok && x < n {
            var w = 555;
            if int_of(after[x]) == '#' {
                w = fg;
            }
            if int_of(after[x]) == '.' {
                w = bg;
            }
            ok = out[x] == w;
            x = x + 1;
        }
    }
    return ok;
}
''')

    def g(kind, n, a, b, cw, ch, c, y, show=False):
        font = [(i * a + b) % 256 for i in range(n)]
        v = glyph_row(font, cw, ch, c, y)
        s.add(kind, "test.assert(glyph_is(%d, %d, %d, %s, %s, %s, %s, %s));" % (n, a, b, ci(cw), ci(ch), ci(c), ci(y), ci(v)), show)

    def w(kind, bits, cw, fg, bg, show=False, n=None):
        n = max(cw, 0) if n is None else n
        out = [555] * n
        v = row_words(bits, cw, fg, bg, out)
        after = "".join("?" if o == 555 else ("#" if o == fg else ".") for o in out)
        s.add(kind, 'test.assert(words_is(%s, %s, %s, %s, %d, %s, "%s"));' % (ci(bits), ci(cw), ci(fg), ci(bg), n, ci(v), after), show)

    def tl(cw, ch):
        return 96 * ch * ((cw + 7) // 8)

    rng = random.Random(707)
    g("glyph_one_byte_rows", tl(8, 16), 7, 3, 8, 16, 65, 0, True)
    g("glyph_one_byte_rows", tl(8, 16), 7, 3, 8, 16, 65, 15, True)
    g("glyph_one_byte_rows", tl(8, 16), 7, 3, 8, 16, 32, 0)
    g("glyph_one_byte_rows", tl(8, 16), 7, 3, 8, 16, 127, 15)
    g("glyph_one_byte_rows", tl(5, 7), 11, 200, 5, 7, 90, 3, True)     # bits after the fifth are answered too
    g("glyph_one_byte_rows", tl(1, 1), 3, 1, 1, 1, 100, 0)
    g("glyph_wider_rows", tl(12, 22), 13, 5, 12, 22, 66, 4, True)
    g("glyph_wider_rows", tl(16, 32), 13, 5, 16, 32, 126, 31, True)
    g("glyph_wider_rows", tl(9, 18), 201, 99, 9, 18, 48, 17)
    g("glyph_wider_rows", tl(24, 3), 5, 250, 24, 3, 33, 1, True)
    g("glyph_wider_rows", tl(17, 2), 77, 1, 17, 2, 127, 1)
    g("glyph_wider_rows", tl(32, 64), 3, 9, 32, 64, 127, 63)
    g("glyph_wider_rows", tl(25, 4), 91, 17, 25, 4, 64, 2)
    g("glyph_wider_rows", tl(32, 2), 0, 255, 32, 2, 77, 1, True)  # every bit on: 4294967295
    g("glyph_wider_rows", tl(32, 2), 0, 128, 32, 2, 77, 0)
    for _ in range(4):
        cw, ch = rng.randrange(1, 33), rng.randrange(1, 20)
        g("glyph_wider_rows", tl(cw, ch) + rng.choice((0, 5)), rng.randrange(1, 256), rng.randrange(256), cw, ch,
          rng.randrange(32, 128), rng.randrange(ch))
    g("glyph_table_not_whole", tl(8, 16) - 1, 7, 3, 8, 16, 32, 0, True)   # the row asked for is there; still -4
    g("glyph_table_not_whole", 0, 7, 3, 8, 16, 65, 0)
    g("glyph_table_not_whole", tl(8, 16), 7, 3, 9, 16, 65, 0, True)
    g("glyph_table_not_whole", tl(32, 64) - 1, 7, 3, 32, 64, 32, 0)
    g("glyph_table_not_whole", tl(16, 16) - 1, 7, 3, 16, 16, 127, 15)
    g("glyph_refused", tl(8, 16), 7, 3, 0, 16, 65, 0, True)
    g("glyph_refused", tl(8, 16), 7, 3, 33, 16, 65, 0)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 0, 65, 0)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 65, 65, 0)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 16, 31, 0, True)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 16, 128, 0)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 16, -65, 0)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 16, 65, 16, True)
    g("glyph_refused", tl(8, 16), 7, 3, 8, 16, 65, -1)

    w("words", 0x18, 8, 1, 0, True)
    w("words", 0x81, 8, 4294967295, 4278190080, True)
    w("words", 0xff, 8, 7, 9)
    w("words", 0, 8, 7, 9)
    w("words", 0xa5c3, 16, 65535, 0, True)
    w("words", 0xf0f, 12, 3, 4, True)                           # 12 of 16 bits: the low four are not pixels
    w("words", 0x80000001, 32, 1, 2, True)
    w("words", 0xffffffff, 32, -1, -2)
    w("words", 0x80, 1, 6, 5)
    w("words", 0x7f, 1, 6, 5)
    w("words", 0x000080, 17, 6, 5)                              # only pixel 16 is on
    w("words", 0x123456, 24, 6, 5)
    w("words", 0x1234567, 25, 6, 5)
    w("words", 0x1ff, 9, 6, 5)
    w("words_longer_array", 0x3c, 6, 1, 0, True, n=9)
    w("words_longer_array", 0xffff, 9, 8, 2, n=16)
    w("words_refused", 0x18, 0, 1, 0, True, n=8)
    w("words_refused", 0x18, 33, 1, 0, n=40)
    w("words_refused", 0x18, 8, 1, 0, True, n=7)
    w("words_refused", 256, 8, 1, 0, True)
    w("words_refused", 65536, 9, 1, 0, n=9)
    w("words_refused", 65536, 16, 1, 0, True)
    w("words_refused", 16777216, 24, 1, 0)
    w("words_refused", 4294967296, 32, 1, 0)
    w("words_refused", -1, 8, 1, 0, True)
    w("words_refused", 255, -8, 1, 0, n=3)
    # kinds only the proof has
    g("order_of_the_answers", 0, 7, 3, 0, 16, 31, 99)           # -1 first
    g("order_of_the_answers", 0, 7, 3, 8, 16, 31, 99)           # then -2
    g("order_of_the_answers", 0, 7, 3, 8, 16, 65, 99)           # then -3
    w("order_of_the_answers", -1, 0, 1, 0, n=0)
    w("order_of_the_answers", -1, 8, 1, 0, n=7)                 # too short before wrong bits
    w("order_of_the_answers", 256, 8, 1, 0, n=0)
    g("very_large_numbers", 96, 7, 3, MAXI, 1, 65, 0)
    g("very_large_numbers", 96, 7, 3, 8, MAXI, 65, 0)
    g("very_large_numbers", 96, 7, 3, 8, 1, MAXI, 0)
    g("very_large_numbers", 96, 7, 3, 8, 1, 65, MAXI)
    g("very_large_numbers", 96, 7, 3, 8, 1, 65, -MAXI)
    w("very_large_numbers", MAXI, 32, 1, 0)
    w("very_large_numbers", -MAXI, 32, 1, 0)
    w("very_large_numbers", 1, MAXI, 1, 0, n=4)
    w("very_large_numbers", 0x8001, 16, MAXI, -MAXI)
    w("same_fore_and_back", 0x5a, 8, 4, 4)
    s.how = ("A line `glyph_is(n, a, b, cw, ch, c, y, want)` says: on a font table of `n` bytes whose byte `i` is "
             "`(i * a + b) % 256`, `glyph_row(font, cw, ch, c, y)` answers `want`. A line "
             "`words_is(bits, cw, fg, bg, n, want, after)` says: with `out` an array of `n` elements that are all "
             "555, `row_words(bits, cw, fg, bg, out)` answers `want`, and `out` is then as `after` draws it: `#` an "
             "element that is `fg`, `.` one that is `bg`, `?` one that is still 555.")
    return s


def step8():
    s = Step(8, "paint", H_NUMS + '''
// `scroll_plan(cols, rows, left, top, cw, ch, pitch, depth, m)` with m an array of
// `mlen` elements, each 555: the answer must be `want` and m, after the call, the
// numbers of `m_after`.
fn plan_is[&a](cols: int, rows: int, left: int, top: int, cw: int, ch: int, pitch: int, depth: int, mlen: int, want: int, m_after: &a [byte]) -> [] bool {
    var ok = false;
    region r {
        let m = alloc_slice[r](mlen, 555);
        let got = paint.scroll_plan(cols, rows, left, top, cw, ch, pitch, depth, m);
        ok = got == want && same(m, m_after);
    }
    return ok;
}
''')

    def p(kind, cols, rows, left, top, cw, ch, pitch, depth, show=False, mlen=9):
        m = [555] * mlen
        r = scroll_plan(cols, rows, left, top, cw, ch, pitch, depth, m)
        s.add(kind, "test.assert(plan_is(%s, %d, %s, %s));"
              % (", ".join(ci(x) for x in (cols, rows, left, top, cw, ch, pitch, depth)), mlen, ci(r), nl(m)), show)

    rng = random.Random(808)
    p("plan", 240, 67, 0, 4, 8, 16, 7680, 32, True)
    p("plan", 100, 30, 0, 0, 8, 16, 3200, 32, True)
    p("plan", 66, 21, 4, 9, 12, 22, 1600, 16, True)
    p("plan", 80, 25, 192, 184, 8, 16, 4096, 32)
    p("plan", 80, 25, 0, 0, 8, 16, 1280, 16, True)
    for _ in range(7):
        cw = rng.randrange(4, 33)
        ch = rng.randrange(6, 65)
        cols = rng.randrange(10, 130)
        left = rng.randrange(0, 50)
        depth = rng.choice((32, 16))
        pitch = (left * 2 + cols * cw) * (depth // 8) + rng.choice((0, 0, 16, 100))
        p("plan", cols, rows := rng.randrange(2, 90), left, rng.randrange(0, 70), cw, ch, pitch, depth)
    p("one_row", 100, 1, 0, 0, 8, 16, 3200, 32, True)
    p("one_row", 40, 1, 5, 7, 9, 18, 2000, 16, True)
    p("one_row", 1, 1, 0, 0, 1, 1, 4, 32)
    p("one_row", 1, 1, 0, 0, 1, 1, 2, 16)
    p("right_edge", 100, 30, 0, 0, 8, 16, 3199, 32, True)
    p("right_edge", 100, 30, 1, 0, 8, 16, 3200, 32, True)
    p("right_edge", 100, 30, 1, 0, 8, 16, 3204, 32)             # exactly the line's end
    p("right_edge", 100, 30, 0, 0, 8, 16, 1600, 16)
    p("right_edge", 100, 30, 0, 0, 8, 16, 1599, 16)
    p("right_edge", 1, 1, 16384, 0, 1, 1, 65536, 32)
    p("ends_of_the_ranges", 255, 255, 0, 16384, 32, 64, 65536, 32, True)
    p("ends_of_the_ranges", 255, 255, 8192, 16384, 32, 64, 65536, 16)
    p("ends_of_the_ranges", 1, 255, 16383, 16384, 1, 64, 65536, 32)
    p("ends_of_the_ranges", 255, 1, 0, 0, 1, 1, 65536, 32)
    p("wrong_depth", 100, 30, 0, 0, 8, 16, 3200, 24, True)
    p("wrong_depth", 100, 30, 0, 0, 8, 16, 3200, 0)
    p("wrong_depth", 100, 30, 0, 0, 8, 16, 3200, 8, True)
    base = [10, 10, 10, 10, 8, 16, 7680, 32]
    bad = [(0, 256), (0, 256), (-1, 16385), (-1, 16385), (0, 33), (0, 65), (0, 65537)]
    shown = {(0, 0), (1, 1), (3, 1), (5, 0), (6, 1)}
    for i in range(7):
        for j in range(2):
            a = list(base)
            a[i] = bad[i][j]
            p("wrong_number", *a, show=(i, j) in shown)
    p("array_too_short", 100, 30, 0, 0, 8, 16, 3200, 32, True, mlen=8)
    p("array_too_short", 100, 30, 0, 0, 8, 16, 3200, 32, mlen=0)
    # kinds only the proof has
    p("order_of_the_answers", 0, 0, 0, 0, 0, 0, 0, 24, mlen=8)  # too short first
    p("order_of_the_answers", 0, 30, 0, 0, 8, 16, 3200, 24)     # then depth
    p("order_of_the_answers", 100, 30, 0, 0, 33, 16, 8, 32)     # a wrong number before the edge
    p("longer_array", 100, 30, 0, 0, 8, 16, 3200, 32, mlen=12)
    p("longer_array", 100, 30, 0, 0, 8, 16, 3199, 32, mlen=12)
    p("very_large_numbers", MAXI, 30, 0, 0, 8, 16, 3200, 32)
    p("very_large_numbers", 100, MAXI, 0, 0, 8, 16, 3200, 32)
    p("very_large_numbers", 100, 30, MAXI, MAXI, 8, 16, 3200, 16)
    p("very_large_numbers", 100, 30, 0, 0, MAXI, MAXI, 3200, 16)
    p("very_large_numbers", 100, 30, 0, 0, 8, 16, MAXI, 32)
    p("very_large_numbers", 100, 30, 0, 0, 8, 16, 3200, -MAXI)
    s.how = ("A line `plan_is(cols, rows, left, top, cw, ch, pitch, depth, mlen, want, m_after)` says: with `m` an "
             "array of `mlen` elements that are all 555, `scroll_plan(cols, rows, left, top, cw, ch, pitch, depth, m)` "
             "answers `want` and leaves `m` as the numbers of `m_after`.")
    return s


def step9():
    s = Step(9, "bdf", H_NUMS + '''
// `size(file, m)` with m an array of `mlen` elements, each 555: the answer must be
// `want` and m, after the call, the numbers of `m_after`.
fn size_is[&f, &a](file: &f [byte], mlen: int, want: int, m_after: &a [byte]) -> [] bool {
    var ok = false;
    region r {
        let m = alloc_slice[r](mlen, 555);
        let got = bdf.size(file, m);
        ok = got == want && same(m, m_after);
    }
    return ok;
}

// `table(file, out)` with out an array of `n` bytes, each 238: the answer must be
// `want`. When want is under 0, out must be left as it was. Otherwise `bytes` is
// pairs "place,value,place,value" in rising places: the first `want` bytes of out
// must be those values at those places and 0 everywhere else, and the bytes after
// them still 238.
fn table_is[&f, &a](file: &f [byte], n: int, want: int, bytes: &a [byte]) -> [] bool {
    var ok = false;
    region r {
        let out = alloc_slice[r](n, byte_of(238));
        ok = bdf.table(file, out) == want;
        let pairs = how_many(bytes) / 2;
        var p = 0;
        var i = 0;
        while ok && i < n {
            var w = 238;
            if want >= 0 && i < want {
                w = 0;
                if p < pairs && num_at(bytes, 2 * p) == i {
                    w = num_at(bytes, 2 * p + 1);
                    p = p + 1;
                }
            }
            ok = int_of(out[i]) == w;
            i = i + 1;
        }
        ok = ok && (want < 0 || p == pairs);
    }
    return ok;
}
''')

    def sz(kind, file, show=False, mlen=2):
        m = [555] * mlen
        r = bdf_size(file, m)
        s.add(kind, "test.assert(size_is(%s, %d, %s, %s));" % (cs(file), mlen, ci(r), nl(m)), show)
        return r

    def tb(kind, file, show=False, n=None):
        code, cw, ch, _ = bdf_judge(file)
        full = 96 * ch * ((cw + 7) // 8) if code == 0 else 0
        if n is None:
            n = full + 3 if code == 0 else 40
        out = [238] * n
        r = bdf_table(file, out)
        pairs = []
        if r >= 0:
            for i in range(r):
                if out[i] != 0:
                    pairs += [i, out[i]]
            assert out[r:] == [238] * (n - r)
        else:
            assert out == [238] * n
        s.add(kind, "test.assert(table_is(%s, %d, %s, %s));" % (cs(file), n, ci(r), nl(pairs)), show)
        return r

    turn = [0]

    def both(kind, file, show=False, expect=None, two=False):
        """One example of the file: `size` and `table` by turns (both when `two`)."""
        turn[0] += 1
        if two or turn[0] % 2 == 0:
            r = tb(kind, file, show)
        if two or turn[0] % 2 == 1:
            r = sz(kind, file, show)
        if expect is not None:
            assert (r if r < 0 else 0) == expect, (file, r, expect)

    def ch(code, rows, bbx=None, extra=""):
        """One character as BDF text; bbx is the text after `BBX `."""
        out = "STARTCHAR c%s\nENCODING %s\n%s" % (code, code, extra)
        if bbx is not None:
            out += "BBX %s\n" % bbx
        return out + "BITMAP\n" + "".join(r + "\n" for r in rows) + "ENDCHAR\n"

    def f(cw, chh, body, end="ENDFONT\n"):
        return ("STARTFONT 2.1\nFONTBOUNDINGBOX %d %d 0 0\n%s%s" % (cw, chh, body, end)).encode()

    A = ch(65, ["18", "ff"], "8 2 0 0")

    # accepted files
    both("accepted", f(8, 2, ""), True, 0, two=True)
    both("accepted", f(8, 2, A), True, 0, two=True)
    both("accepted", f(8, 2, A + ch(66, ["7e", "81"], "8 2 0 0")), False, 0)
    both("accepted", (b"STARTFONT 2.1\nFONT -misc-fixed-medium-r-normal--3-30-72-72-c-80-iso10646-1\nSIZE 3 72 72\n"
                      b"FONTBOUNDINGBOX 8 3 0 -1\nSTARTPROPERTIES 2\nFONT_ASCENT 2\nFONT_DESCENT 1\nENDPROPERTIES\n"
                      b"CHARS 2\nSTARTCHAR A\nENCODING 65\nSWIDTH 500 0\nDWIDTH 8 0\nBBX 8 3 0 -1\nBITMAP\n18\n24\n7E\n"
                      b"ENDCHAR\nSTARTCHAR B\nENCODING 66\nSWIDTH 500 0\nDWIDTH 8 0\nBBX 8 3 0 -1\nBITMAP\nFC\n42\nFC\n"
                      b"ENDCHAR\nENDFONT\n"), True, 0)
    both("accepted", f(8, 1, ch(32, ["01"], "8 1 0 0") + ch(127, ["80"], "8 1 0 0")), True, 0)   # first and last
    both("accepted", f(8, 1, ch(33, ["aB"], "8 1 0 0") + ch(34, ["Cd"], "8 1 0 0")), False, 0)   # both cases of hex
    both("accepted", f(8, 2, A, end=""), False, 0)                                     # no ENDFONT
    both("accepted", f(8, 2, A)[:-1], False, 0)                                        # no last byte 10
    both("wider_cells", f(12, 2, ch(65, ["0f30", "8001"], "12 2 0 0")), True, 0, two=True)
    both("wider_cells", f(4, 1, ch(65, ["ff"], "4 1 0 0")), True, 0)                   # bits after the fourth kept
    both("wider_cells", f(9, 1, ch(126, ["ff80"], "9 1 0 0")), False, 0)
    both("wider_cells", f(16, 1, ch(40, ["1234"], "16 1 0 0")), False, 0)
    both("wider_cells", f(1, 1, ch(41, ["80"], "1 1 0 0")), False, 0)
    both("things_ignored", f(8, 1, "COMMENT hello\n\n   \nENCODING x\nBBX\nBITMAP\nENDCHAR\nSTARTFONT 2.1\n"
                               + ch(65, ["3c"], "8 1 0 0")), True, 0)
    both("things_ignored", f(8, 1, ch(65, ["3c"], "8 1 0 0", extra="SWIDTH 1 2\n\nFONTBOUNDINGBOX 9 9 9\nfoo\n")), False, 0)
    both("things_ignored", f(8, 1, ch(65, ["3c junk 77"], "8 1 0 0 9 9")), False, 0)   # words after are ignored
    both("things_ignored", ("STARTFONT\nFONTBOUNDINGBOX 8 1 0 0 extra words\nSTARTCHAR\nENCODING 65 66\n"
                            "BBX 8 1 x y\nBBX 8 1 0 0\nBITMAP now\n3c\nENDCHAR x\nENDFONT x\n").encode(), None)
    both("things_ignored", f(8, 1, ch(65, ["3c"], "8 1 0 0")) + b"STARTCHAR\nFONTBOUNDINGBOX 1\ngarbage", True, 0)
    both("spaces_and_tabs", b"  STARTFONT 2.1\n\tFONTBOUNDINGBOX\t 8  1 \t0 0  \n STARTCHAR a\n\tENCODING\t65\n"
                            b"  BBX   8 1 0 0\n BITMAP \n\t3c \n ENDCHAR\n ENDFONT\n", True, 0)
    both("line_ends", f(8, 1, ch(65, ["3c"], "8 1 0 0")).replace(b"\n", b"\r\n"), True, 0)
    both("numbers", b"STARTFONT 2.1\nFONTBOUNDINGBOX 008 01 -0 -4\nSTARTCHAR a\nENCODING 0065\nBBX 08 001 0 -4\n"
                    b"BITMAP\n3c\nENDCHAR\n", True, 0)
    both("characters_outside_32_to_127", f(8, 1, ch(31, ["zz", "", "ffff"], None) + ch(128, [], "3 3 0 0")
                                           + ch(-1, ["STARTCHAR x", "ENDFONT"], None) + ch(65, ["3c"], "8 1 0 0")), True, 0)
    both("characters_outside_32_to_127", f(8, 1, ch(1000, ["00", "00"], "8 2 0 0")), False, 0)
    both("same_character_twice", f(8, 2, A + ch(66, ["01", "02"], "8 2 0 0") + ch(65, ["00", "03"], "8 2 0 0")), False, 0)
    both("replaced_within_a_character", f(8, 1, "STARTCHAR a\nENCODING 66\nBBX 9 9 0 0\nENCODING 65\nBBX 8 1 0 0\n"
                                                "BITMAP\n3c\nENDCHAR\n"), False, 0)
    both("replaced_within_a_character", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0\nENCODING 200\nBBX 5 5 0 0\n"
                                                "BITMAP\nnothing\nENDCHAR\n"), False, 0)

    # -1
    both("not_a_bdf_file", b"", True, -1, two=True)
    both("not_a_bdf_file", b"COMMENT x\nSTARTFONT 2.1\nFONTBOUNDINGBOX 8 1 0 0\n", True, -1)
    both("not_a_bdf_file", b"\nSTARTFONT 2.1\nFONTBOUNDINGBOX 8 1 0 0\n", False, -1)
    both("not_a_bdf_file", b"startfont 2.1\nFONTBOUNDINGBOX 8 1 0 0\n", False, -1)
    both("not_a_bdf_file", b"STARTFONTS\nFONTBOUNDINGBOX 8 1 0 0\n", False, -1)
    both("not_a_bdf_file", b" \t \n", False, -1)
    # -2
    both("wrong_bounding_box", f(8, 1, "FONTBOUNDINGBOX 8 1 0 0\n"), True, -2)          # a second one
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX 8 16 0\n", True, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX 33 16 0 0\n", True, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX 32 65 0 0\n", False, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX 0 16 0 0\n", False, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX 8 0 0 0\n", False, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX -8 16 0 0\n", False, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX 8 16 0 x\n", False, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX +8 16 0 0\n", False, -2)
    both("wrong_bounding_box", b"STARTFONT 2.1\nFONTBOUNDINGBOX\n", False, -2)
    both("largest_cell", f(32, 64, ""), False, 0)
    # -3
    both("no_bounding_box", b"STARTFONT 2.1\nSTARTCHAR a\nENCODING 65\n", True, -3)
    both("no_bounding_box", b"STARTFONT 2.1\n", True, -3)
    both("no_bounding_box", b"STARTFONT 2.1\nENDFONT\nFONTBOUNDINGBOX 8 1 0 0\n", False, -3)
    both("no_bounding_box", b"STARTFONT", False, -3)
    # -4
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nENCODING\n"), True, -4)
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nENCODING A\n"), False, -4)
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0\n"), True, -4)
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0x\n"), False, -4)
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nBBX 8 1 0 0\nBITMAP\n3c\nENDCHAR\n"), True, -4)
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nENCODING 6.5\n"), False, -4)
    both("wrong_encoding_or_bbx", f(8, 1, "STARTCHAR a\nENCODING 300\nBBX a b c d\n"), False, -4)  # also for a code not judged
    # -5
    both("not_the_cells_size", f(8, 2, ch(65, ["18", "ff"], None)), True, -5)
    both("not_the_cells_size", f(8, 2, ch(65, ["18", "ff"], "7 2 0 0")), True, -5)
    both("not_the_cells_size", f(8, 2, ch(65, ["18"], "8 1 0 0")), False, -5)
    both("not_the_cells_size", f(8, 2, ch(127, ["18", "ff"], "8 3 0 0")), False, -5)
    both("not_the_cells_size", f(8, 2, ch(32, ["18", "ff"], "-8 2 0 0")), False, -5)
    # -6
    both("not_closed_or_nested", f(8, 1, "STARTCHAR a\nSTARTCHAR b\n"), True, -6)
    both("not_closed_or_nested", f(8, 1, "STARTCHAR a\nENCODING 65\n", end=""), True, -6)
    both("not_closed_or_nested", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0\nBITMAP\n3c\n", end=""), False, -6)
    both("not_closed_or_nested", f(8, 1, "STARTCHAR a\nENCODING 65\nENDCHAR\n"), False, -6)
    both("not_closed_or_nested", f(8, 1, "STARTCHAR a\n"), False, -6)                   # ENDFONT in a character
    both("not_closed_or_nested", f(8, 1, "STARTCHAR a\nENCODING 200\nBITMAP\n"), False, -6)  # ENDFONT is ignored in its rows
    # -7
    both("wrong_rows", f(8, 2, ch(65, ["18"], "8 2 0 0")), True, -7, two=True)                    # too few
    both("wrong_rows", f(8, 2, ch(65, ["18", "ff", "00"], "8 2 0 0")), True, -7)        # too many
    both("wrong_rows", f(8, 2, ch(65, ["18", "f"], "8 2 0 0")), False, -7)
    both("wrong_rows", f(8, 2, ch(65, ["18", "ff0"], "8 2 0 0")), False, -7)
    both("wrong_rows", f(8, 2, ch(65, ["18", "fg"], "8 2 0 0")), True, -7)
    both("wrong_rows", f(8, 2, ch(65, ["18", ""], "8 2 0 0")), False, -7)               # a line with no words
    both("wrong_rows", f(12, 1, ch(65, ["ff"], "12 1 0 0")), False, -7)                 # two bytes a row here
    both("wrong_rows", f(8, 1, ch(65, [], "8 1 0 0")), False, -7)
    both("wrong_rows", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0\nBITMAP\n3c\n"), False, -7)  # ENDFONT as a row
    both("wrong_rows", f(8, 1, ch(65, ["0x"], "8 1 0 0")), False, -7)
    # -8
    sz("array_too_short", f(8, 2, A), True, mlen=1)
    sz("array_too_short", b"not a font", True, mlen=1)                                  # the file is not looked at
    sz("array_too_short", f(8, 2, A), False, mlen=0)
    tb("array_too_short", f(8, 2, A), True, n=191)
    tb("array_too_short", f(8, 2, A), False, n=0)
    tb("array_too_short", b"not a font", True, n=0)                                     # the file's number first
    tb("array_too_short", f(8, 2, ch(65, ["18"], "8 2 0 0")), False, n=10)
    tb("array_exactly_long_enough", f(8, 2, A), False, n=192)
    sz("longer_array", f(12, 2, ch(65, ["0f30", "8001"], "12 2 0 0")), False, mlen=5)

    # kinds only the proof has
    both("wide_rows_of_three_and_four_bytes", f(17, 1, ch(65, ["abcdef"], "17 1 0 0")), False, 0)
    both("wide_rows_of_three_and_four_bytes", f(24, 2, ch(90, ["000001", "FfFfFf"], "24 2 0 0")), False, 0)
    both("wide_rows_of_three_and_four_bytes", f(25, 1, ch(65, ["01020304"], "25 1 0 0")), False, 0)
    both("wide_rows_of_three_and_four_bytes", f(32, 2, ch(127, ["deadbeef", "00000000"], "32 2 0 0")), False, 0)
    both("wide_rows_of_three_and_four_bytes", f(32, 1, ch(65, ["deadbee"], "32 1 0 0")), False, -7)
    both("wide_rows_of_three_and_four_bytes", f(17, 1, ch(65, ["BITMAP"], "17 1 0 0")), False, -7)
    both("the_first_refusal_wins", b"STARTFONT 2.1\nSTARTCHAR a\nFONTBOUNDINGBOX 99 99\n", False, -3)
    both("the_first_refusal_wins", f(8, 1, "STARTCHAR a\nBITMAP\nSTARTCHAR b\n"), False, -4)
    both("the_first_refusal_wins", f(8, 1, ch(65, ["zz"], "9 1 0 0") + "FONTBOUNDINGBOX 8 1 0 0\n"), False, -5)
    both("the_first_refusal_wins", f(8, 1, ch(65, ["zz"], "8 1 0 0") + "STARTCHAR b\nSTARTCHAR c\n"), False, -7)
    both("the_first_refusal_wins", f(8, 1, ch(65, ["3c"], "8 1 0 0") + "FONTBOUNDINGBOX 8 1 0 0\nSTARTCHAR b\n", end=""), False, -2)
    both("carriage_returns", b"STARTFONT\r\r\nFONTBOUNDINGBOX 8 1 0 0\n", False, -1)   # one is taken off, one stays
    both("carriage_returns", b"STARTFONT 2.1\rFONTBOUNDINGBOX 8 1 0 0\r", False, -3)       # byte 13 cuts no line
    both("carriage_returns", b"\r\nSTARTFONT 2.1\r\nFONTBOUNDINGBOX 8 1 0 0\r\n", False, -1)
    both("carriage_returns", b"STARTFONT 2.1\r\nFONTBOUNDINGBOX 8 1 0 0\r\n\r\nSTARTCHAR a\r\nENCODING 65\r\n"
                             b"BBX 8 1 0 0\r\nBITMAP\r\n3c\r\nENDCHAR\r\nENDFONT\r", False, 0)
    both("carriage_returns", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0\nBITMAP\n3c\r\r\nENDCHAR\n"), False, -7)
    both("numbers_at_their_limits", b"STARTFONT 2.1\nFONTBOUNDINGBOX 000000008 000000001 999999999 -999999999\n", False, 0)
    both("numbers_at_their_limits", b"STARTFONT 2.1\nFONTBOUNDINGBOX 0000000008 1 0 0\n", False, -2)
    both("numbers_at_their_limits", b"STARTFONT 2.1\nFONTBOUNDINGBOX 8 1 0 1234567890\n", False, -2)
    both("numbers_at_their_limits", b"STARTFONT 2.1\nFONTBOUNDINGBOX 8 1 - 0\n", False, -2)
    both("numbers_at_their_limits", b"STARTFONT 2.1\nFONTBOUNDINGBOX 8 1 0 --1\n", False, -2)
    both("numbers_at_their_limits", f(8, 1, "STARTCHAR a\nENCODING 99999999999999999999\n"), False, -4)
    both("numbers_at_their_limits", f(8, 1, ch(999999999, ["x"], None) + ch(-999999999, ["y"], None)), False, 0)
    both("numbers_at_their_limits", f(8, 1, ch(65, ["3c"], "8 1 0 99999999999")), False, -4)
    both("numbers_at_their_limits", f(8, 1, ch(65, ["3c"], "8 1 12a 0")), False, -4)
    both("keywords_are_exact", f(8, 1, "endfont\nEndFont\nENDFONTS\nSTARTCHARS\nstartchar\n" + ch(65, ["3c"], "8 1 0 0")), False, 0)
    both("keywords_are_exact", f(8, 1, "STARTCHAR a\nencoding 65\nBBX 8 1 0 0\nBITMAP\n"), False, -4)
    both("keywords_are_exact", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0\nBITMAP\n3c\nendchar\nENDCHAR\n"), False, -7)
    both("keywords_are_exact", f(8, 1, "STARTCHAR a\nENCODING 65\nbbx 8 1 0 0\nBITMAP\n3c\nENDCHAR\n"), False, -5)
    both("keywords_are_exact", f(8, 1, "STARTCHAR a\nENCODING 65\nBBX 8 1 0 0\nBITMAPS\nbitmap\n", end=""), False, -6)
    both("unusual_bytes", f(8, 1, "COMMENT café 日\n" + ch(65, ["3c"], "8 1 0 0")), False, 0)
    both("unusual_bytes", b"STARTFONT\0 2.1\nFONTBOUNDINGBOX 8 1 0 0\n", False, -1)       # byte 0 is a byte of the word
    both("unusual_bytes", f(8, 1, ch(65, ["3c\0"], "8 1 0 0")), False, -7)
    both("unusual_bytes", f(8, 1, "\0\n" + ch(65, ["3c"], "8 1 0 0")), False, 0)
    both("tall_cell", f(8, 64, ch(127, ["%02x" % (i * 3 + 1) for i in range(64)], "8 64 0 0")), False, 0)
    both("tall_cell", f(8, 64, ch(127, ["%02x" % (i * 3 + 1) for i in range(63)], "8 64 0 0")), False, -7)
    s.how = ("A line `size_is(file, mlen, want, m_after)` says: with `m` an array of `mlen` elements that are all "
             "555, `size(file, m)` answers `want` and leaves `m` as the numbers of `m_after`. A line "
             "`table_is(file, n, want, bytes)` says: with `out` an array of `n` bytes that are all 238, "
             "`table(file, out)` answers `want`; when `want` is under 0, `out` is left as it was; otherwise the "
             "first `want` bytes of `out` are 0 except at the places `bytes` lists (as `place,value` pairs), and "
             "the bytes after them are still 238. In a file's text `\\n` is byte 10, `\\r` byte 13, `\\t` byte 9.")
    return s


STEPS = [step1, step2, step3, step4, step5, step6, step7, step8, step9]


def main():
    apply_md = "--apply" in sys.argv
    os.makedirs(os.path.join(HERE, "proofs"), exist_ok=True)
    os.makedirs(os.path.join(HERE, "shown"), exist_ok=True)
    for make in STEPS:
        s = make()
        with open(os.path.join(HERE, "proofs", s.proof_name()), "w") as fh:
            fh.write(s.proof_file())
        with open(os.path.join(HERE, "shown", s.test_name()), "w") as fh:
            fh.write(s.shown_file())
        section = s.section(s.how)
        with open(os.path.join(HERE, "shown", "%02d.md" % s.n), "w") as fh:
            fh.write(section)
        if apply_md:
            path = os.path.join(HERE, "issues", "%02d.md" % s.n)
            with open(path) as fh:
                text = fh.read()
            cut = text.find("\n## The test\n")
            if cut >= 0:
                text = text[:cut + 1].rstrip("\n") + "\n"
            with open(path, "w") as fh:
                fh.write(text.rstrip("\n") + "\n\n" + section)
        kinds_shown = {k for k, sh, _ in s.cases if sh}
        kinds_held = {k for k, sh, _ in s.cases if not sh}
        print("step %d %-5s shown %2d  held-out %2d  kinds only held-out: %d"
              % (s.n, s.module, len(s.shown()), len(s.held()), len(kinds_held - kinds_shown)))


if __name__ == "__main__":
    main()
