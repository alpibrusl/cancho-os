#!/usr/bin/env python3
"""The judge's oracle for the nineteen keyboard requests (spec/01.md ... 18.md).

A second implementation of every function the requests ask for, written from the
requests' words alone, and the generator of every example the tests hold.

    python3 oracle.py           rewrites shown/NN.md, shown/<module>_stepNN_test.cho and
                                proofs/<module>_proofNN_test.cho, formats the .cho files
                                with the pinned compiler, and prints what the requests'
                                hand-worked examples give in this implementation
    python3 oracle.py --check   also compiles every shown test and every proof against
                                the stubs (in judgework/) and says, step by step, that the
                                shown test compiles and that the proof compiles and fails

    python3 oracle.py --ref     also runs them against the judge's own cancho implementation
                                (judgework/ref/), where all must pass

Standard library only; deterministic (nothing random is used). A test oracle only.
"""
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RUN = os.path.dirname(HERE)
SCRATCH = os.path.dirname(RUN)
CANCHO = os.path.join(os.path.dirname(SCRATCH), "cancho-d44389e2", "bin", "cancho")
WORK = os.path.join(RUN, "judgework")
MAXI = 9223372036854775807
MINI = -MAXI - 1
P62 = 4611686018427387904
CAP = 1000000000

# ====================================================================================
# The oracle. A slice is a Python list; a byte is a number 0 to 255.
# ====================================================================================


def cho(name):
    def deco(f):
        f.cho = name
        return f
    return deco


# ---- step 01 ------------------------------------------------------------------------


@cho("usb_desc.desc_at")
def desc_at(b, n, at, m):
    if len(m) < 2:
        return -7
    if n < 0 or n > len(b):
        return -1
    if at < 0 or at > n:
        return -2
    if at == n:
        return -3
    if at == n - 1:
        return -4
    L = b[at]
    if L < 2:
        return -5
    if at + L > n:
        return -6
    m[0] = L
    m[1] = b[at + 1]
    return at + L


@cho("usb_desc.config_head")
def config_head(b, n, m):
    if len(m) < 3:
        return -6
    if n < 0 or n > len(b):
        return -1
    if n < 9:
        return -2
    if b[0] < 9:
        return -3
    if b[1] != 2:
        return -4
    total = b[2] + 256 * b[3]
    if total < 9:
        return -5
    m[0] = b[5]
    m[1] = b[4]
    m[2] = 1 if n < total else 0
    return min(total, n)


# ---- step 02 ------------------------------------------------------------------------


@cho("usb_desc.interval")
def interval(speed, bint):
    if speed < 1 or speed > 4:
        return -1
    if bint < 0 or bint > 255:
        return -2
    if speed in (1, 2):
        i = bint if bint != 0 else 1
        v = i * 8
        p = 0
        while 2 ** (p + 1) <= v:
            p += 1
        return max(3, min(10, p))
    i = max(1, min(16, bint))
    return i - 1


# ---- step 03 ------------------------------------------------------------------------


@cho("hid_kbd.walk")
def walk(b, n, cut, at, m):
    r = desc_at(b, n, at, m)
    if r in (-7, -1, -2):
        return r
    if r == -3:
        return -3
    if r in (-4, -6):
        return -3 if cut else -5
    if r == -5:
        return -5
    if (m[1] == 4 and m[0] < 9) or (m[1] == 5 and m[0] < 7):
        return -5
    return r


@cho("hid_kbd.iface_kind")
def iface_kind(b, at, m):
    if len(m) < 1:
        return -2
    if at < 0 or at > len(b) - 9:
        return -1
    if b[at + 5] != 3:
        return 0
    if b[at + 6] != 1 or b[at + 7] != 1 or b[at + 3] != 0:
        return 1
    m[0] = b[at + 2]
    return 2


@cho("hid_kbd.endpoint_at")
def endpoint_at(b, at, m):
    if len(m) < 3:
        return -2
    if at < 0 or at > len(b) - 7:
        return -1
    if b[at + 3] % 4 != 3 or b[at + 2] < 128:
        return 0
    m[0] = b[at + 2]
    m[1] = (b[at + 4] + 256 * b[at + 5]) % 2048
    m[2] = b[at + 6]
    return 1


# ---- step 04 ------------------------------------------------------------------------


@cho("hid_kbd.candidate_endpoint")
def candidate_endpoint(b, n, cut, at, m):
    if len(m) < 4:
        return -7
    s = [0, 0]
    e = [0, 0, 0]
    p = at
    while True:
        r = walk(b, n, cut, p, s)
        if r in (-1, -2):
            return r
        if r == -5:
            return -5
        if r == -3:
            m[3] = p
            return 0
        assert r > 0
        if s[1] == 4:
            m[3] = p
            return 0
        if s[1] == 5:
            k = endpoint_at(b, p, e)
            assert k in (0, 1)
            if k == 1:
                if e[1] > 0:
                    m[0], m[1], m[2], m[3] = e[0], e[1], e[2], p
                    return 1
                m[3] = p
                return 2
        p = r


# ---- step 05 ------------------------------------------------------------------------


@cho("hid_kbd.boot_keyboard")
def boot_keyboard(b, n, m):
    if len(m) < 5:
        return -6
    h = [0, 0, 0]
    c = config_head(b, n, h)
    if c < 0:
        return -1
    cut = h[2] == 1
    value = h[0]
    p = b[0]
    seen = False
    candidate = False
    if p > c:
        if not cut:
            return -2
    else:
        s = [0, 0]
        im = [0]
        e = [0, 0, 0, 0]
        while True:
            q = walk(b, c, cut, p, s)
            if q == -5:
                return -2
            if q == -3:
                break
            if q <= 0:
                return -2
            if s[1] != 4:
                p = q
                continue
            k = iface_kind(b, p, im)
            if k == 0:
                p = q
            elif k == 1:
                seen = True
                p = q
            elif k == 2:
                seen = True
                candidate = True
                x = candidate_endpoint(b, c, cut, q, e)
                if x == 1:
                    m[0], m[1], m[2], m[3], m[4] = value, im[0], e[0], e[1], e[2]
                    return 1
                if x in (0, 2):
                    p = e[3]
                else:
                    return -2
            else:
                return -2
    if candidate:
        return -5
    if seen:
        return -4
    return -3


# ---- step 06 ------------------------------------------------------------------------


@cho("hid_kbd.request")
def request(pick, iface, out):
    if pick not in (1, 2, 3):
        return -1
    if iface < 0 or iface > 255:
        return -2
    if len(out) < 8:
        return -3
    rows = {1: [0x21, 0x0B, 0, 0, iface, 0, 0, 0],
            2: [0x21, 0x0A, 0, 0, iface, 0, 0, 0],
            3: [0x21, 0x09, 0, 2, iface, 0, 1, 0]}
    out[0:8] = rows[pick]
    return 8


@cho("hid_kbd.lock_key")
def lock_key(st, at, usage, press):
    if at < 0 or at >= len(st):
        return -1
    if not press or usage not in (0x53, 0x39, 0x47):
        return 0
    w = st[at]
    if w < 0 or w > 7:
        w = 0
    st[at] = w ^ {0x53: 1, 0x39: 2, 0x47: 4}[usage]
    return 1


@cho("hid_kbd.lamps")
def lamps(st, at):
    if at < 0 or at >= len(st):
        return -1
    if st[at] < 0 or st[at] > 7:
        return 0
    return st[at]


# ---- step 07 ------------------------------------------------------------------------


@cho("hid_kbd.is_key")
def is_key(v):
    return 4 <= v <= 255 and not 224 <= v <= 231


@cho("hid_kbd.among")
def among(s, at, v):
    if at < 0 or at > len(s) - 6:
        return False
    return v in s[at:at + 6]


@cho("hid_kbd.report_kind")
def report_kind(rep, n):
    if n < 0 or n > len(rep):
        return -1
    if n < 8:
        return 1
    if 1 in rep[2:8]:
        return 2
    return 0


@cho("hid_kbd.forget")
def kbd_forget(st, at):
    if at < 0 or at > len(st) - 9:
        return -1
    st[at:at + 9] = [0] * 9
    return 0


@cho("hid_kbd.short_at")
def short_at():
    return 7


@cho("hid_kbd.rollover_at")
def rollover_at():
    return 8


# ---- step 08 ------------------------------------------------------------------------


@cho("hid_kbd.feed")
def feed(s, at, rep, n, ev_at):
    if at < 0 or at > len(s) - 9:
        return -1
    if ev_at < 0 or ev_at > len(s) - 20 or (ev_at < at + 9 and at < ev_at + 20):
        return -2
    k = report_kind(rep, n)
    if k == -1:
        return -3
    if k in (1, 2):
        w = at + 7 if k == 1 else at + 8
        if s[w] < CAP:
            s[w] += 1
        return 0
    old = [v if 0 <= v <= 255 else 0 for v in s[at:at + 7]]
    om, o6 = old[0], old[1:]
    nm, n6 = rep[0], list(rep[2:8])
    ev = []
    for i, v in enumerate(o6):
        if is_key(v) and v not in n6 and v not in o6[:i]:
            ev.append(v)
    for bit in range(8):
        if om >> bit & 1 and not nm >> bit & 1:
            ev.append(224 + bit)
    for bit in range(8):
        if not om >> bit & 1 and nm >> bit & 1:
            ev.append(256 + 224 + bit)
    for i, v in enumerate(n6):
        if is_key(v) and v not in o6 and v not in n6[:i]:
            ev.append(256 + v)
    assert len(ev) <= 20
    for i, e in enumerate(ev):
        s[ev_at + i] = e
    s[at] = nm
    s[at + 1:at + 7] = n6
    return len(ev)


# ---- step 09 and step 18 ------------------------------------------------------------

US_DIGIT_SHIFT = [33, 64, 35, 36, 37, 94, 38, 42, 40, 41]
US_RUN_KEYS = [0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38]
US_RUN_PLAIN = [45, 61, 91, 93, 92, 59, 39, 96, 44, 46, 47]
US_RUN_SHIFT = [95, 43, 123, 125, 124, 58, 34, 126, 60, 62, 63]

ES_ROWS = {
    0x1E: (49, 33, 124), 0x1F: (50, 34, 64), 0x20: (51, 0, 35), 0x21: (52, 36, 126),
    0x23: (54, 38, 0), 0x24: (55, 47, 0), 0x25: (56, 40, 0), 0x26: (57, 41, 0),
    0x27: (48, 61, 0), 0x2D: (39, 63, 0), 0x2E: (0, 0, 0),
    0x2F: (128, 129, 91), 0x30: (43, 42, 93), 0x31: (0, 0, 125), 0x32: (0, 0, 125),
    0x33: (0, 0, 0), 0x34: (130, 131, 123), 0x35: (0, 0, 92), 0x36: (44, 59, 0),
    0x37: (46, 58, 0), 0x38: (45, 95, 0), 0x64: (60, 62, 0),
}

# place() is asked for with LAYOUTS = (1,) before step 18 and (1, 2) from step 18 on.
LAYOUTS = (1,)


def place_us(usage, col):
    if col not in (0, 1, 2):
        return 0
    if usage < 0x04 or usage > 0x64:
        return 0
    if col == 2:
        return 0
    if 0x04 <= usage <= 0x1D:
        return (97 if col == 0 else 65) + (usage - 4)
    if 0x1E <= usage <= 0x27:
        if col == 1:
            return US_DIGIT_SHIFT[usage - 0x1E]
        return 48 if usage == 0x27 else 49 + (usage - 30)
    if usage == 0x2C:
        return 32
    if usage in (0x32, 0x64):
        usage = 0x31
    if usage in US_RUN_KEYS:
        k = US_RUN_KEYS.index(usage)
        return US_RUN_PLAIN[k] if col == 0 else US_RUN_SHIFT[k]
    return 0


@cho("keymap.place")
def place(layout, usage, col):
    if layout == 1:
        return place_us(usage, col)
    if layout == 2 and 2 in LAYOUTS:
        if col not in (0, 1, 2):
            return 0
        if usage < 0x04 or usage > 0x64:
            return 0
        if usage in ES_ROWS:
            return ES_ROWS[usage][col]
        if col == 2:
            return 0
        return place_us(usage, col)
    return 0


# ---- step 10 ------------------------------------------------------------------------


@cho("keymap.fixed")
def fixed(usage):
    return {0x28: 13, 0x58: 13, 0x29: 27, 0x2A: 127, 0x2B: 9}.get(usage, 0)


ARROWS = {0x52: 65, 0x51: 66, 0x4F: 67, 0x50: 68}
TILDES = {0x4A: 49, 0x49: 50, 0x4C: 51, 0x4D: 52, 0x4B: 53, 0x4E: 54}


@cho("keymap.sequence")
def sequence(usage, out):
    if len(out) < 4:
        return -1
    if usage in ARROWS:
        out[0:3] = [27, 91, ARROWS[usage]]
        return 3
    if usage in TILDES:
        out[0:4] = [27, 91, TILDES[usage], 126]
        return 4
    return 0


# ---- step 11 ------------------------------------------------------------------------


@cho("keymap.keypad_char")
def keypad_char(usage, num):
    if usage in (0x54, 0x55, 0x56, 0x57):
        return {0x54: 47, 0x55: 42, 0x56: 45, 0x57: 43}[usage]
    if not num:
        return 0
    if 0x59 <= usage <= 0x61:
        return 49 + (usage - 89)
    if usage == 0x62:
        return 48
    if usage == 0x63:
        return 46
    return 0


@cho("keymap.keypad_key")
def keypad_key(usage):
    return {0x59: 0x4D, 0x5A: 0x51, 0x5B: 0x4E, 0x5C: 0x50, 0x5D: 0, 0x5E: 0x4F, 0x5F: 0x4A,
            0x60: 0x52, 0x61: 0x4B, 0x62: 0x49, 0x63: 0x4C}.get(usage, 0)


# ---- step 12 ------------------------------------------------------------------------


@cho("keymap.row_char")
def row_char(usage, mods, locks, layout):
    if mods < 0 or mods > 255:
        mods = 0
    if locks < 0 or locks > 7:
        locks = 0
    if mods >> 6 & 1:
        col = 2
    elif mods >> 1 & 1 or mods >> 5 & 1:
        col = 1
    else:
        col = 0
    if locks >> 1 & 1 and 97 <= place(layout, usage, 0) <= 122:
        col = {0: 1, 1: 0, 2: 2}[col]
    p = place(layout, usage, col)
    return p if 32 <= p <= 126 else 0


@cho("keymap.ctrl")
def ctrl(c):
    if 0x40 <= c <= 0x5F or 0x61 <= c <= 0x7A:
        return c % 32
    if c == 32:
        return 0
    return -1


# ---- step 13 ------------------------------------------------------------------------


@cho("keymap.key_bytes")
def key_bytes(usage, mods, locks, layout, mode, out):
    if len(out) < 4:
        return -1
    if mods < 0 or mods > 255:
        mods = 0
    if locks < 0 or locks > 7:
        locks = 0
    f = fixed(usage)
    if f != 0:
        out[0] = f
        return 1
    if 0x49 <= usage <= 0x52:
        if mode == 1:
            return sequence(usage, out)
        return 0
    kc = keypad_char(usage, locks % 2 == 1)
    if kc != 0:
        out[0] = kc
        return 1
    if 0x59 <= usage <= 0x63:
        k = keypad_key(usage)
        if k == 0 or mode != 1:
            return 0
        return sequence(k, out)
    c = row_char(usage, mods, locks, layout)
    if c == 0:
        return 0
    if mods % 2 == 1 or mods // 16 % 2 == 1:
        x = ctrl(c)
        if x == -1:
            return 0
        out[0] = x
        return 1
    out[0] = c
    return 1


# ---- step 14 ------------------------------------------------------------------------


def q_place(q, at):
    return at >= 0 and at <= len(q) - 66


@cho("typed.put")
def put(q, at, b, n):
    if not q_place(q, at):
        return -1
    if n < 1 or n > 4 or n > len(b):
        return -2
    if q[at] < 0 or q[at] > 64:
        return -3
    if q[at] + n > 64:
        lost = q[at + 1]
        if lost < CAP:
            q[at + 1] = min(CAP, lost + n)
        return 0
    for i in range(n):
        q[at + 2 + q[at] + i] = b[i]
    q[at] += n
    return n


@cho("typed.take")
def take(q, at):
    if not q_place(q, at):
        return -1
    if q[at] < 0 or q[at] > 64:
        return -3
    if q[at] == 0:
        return -2
    v = q[at + 2]
    if v < 0 or v > 255:
        v = 0
    for i in range(q[at] - 1):
        q[at + 2 + i] = q[at + 3 + i]
    q[at] -= 1
    return v


@cho("typed.waiting")
def waiting(q, at):
    if not q_place(q, at):
        return -1
    if q[at] < 0 or q[at] > 64:
        return -3
    return q[at]


@cho("typed.empty")
def empty(q, at):
    if not q_place(q, at):
        return -1
    q[at] = 0
    return 0


@cho("typed.lost_at")
def lost_at():
    return 1


# ---- step 15 ------------------------------------------------------------------------


def rep_refusal(r, at, now=None, delay=None, period=None):
    if at < 0 or at > len(r) - 2:
        return -1
    if now is not None and (now < 0 or now > P62):
        return -2
    if delay is not None and (delay < 1 or delay > 60000):
        return -3
    if period is not None and (period < 1 or period > 60000):
        return -4
    return 0


@cho("typed.pressed")
def pressed(r, at, usage, now, delay, period):
    x = rep_refusal(r, at, now, delay, period)
    if x != 0:
        return x
    if usage < 1 or usage > 255:
        return -5
    r[at] = usage
    r[at + 1] = now + delay
    return 0


@cho("typed.released")
def released(r, at, usage, now):
    x = rep_refusal(r, at, now)
    if x != 0:
        return x
    if 1 <= usage <= 255 and usage == r[at]:
        r[at] = 0
        r[at + 1] = 0
        return 1
    return 0


@cho("typed.due")
def due(r, at, now, delay, period):
    x = rep_refusal(r, at, now, delay, period)
    if x != 0:
        return x
    if r[at] < 1 or r[at] > 255:
        return 0
    if now < r[at + 1]:
        return 0
    t = r[at + 1] + period
    if t <= now:
        t = now + period
    r[at + 1] = t
    return r[at]


@cho("typed.forget")
def rep_forget(r, at):
    if at < 0 or at > len(r) - 2:
        return -1
    r[at] = 0
    r[at + 1] = 0
    return 0


# ---- step 16a -----------------------------------------------------------------------


def blk_inside(blk, at):
    return at >= 0 and at <= len(blk) - 102


def set_refusal(blk, at, layout, mode, delay, period):
    if not blk_inside(blk, at):
        return -1
    if mode not in (0, 1):
        return -2
    if layout < 1:
        return -3
    if delay < 1 or delay > 60000:
        return -4
    if period < 1 or period > 60000:
        return -5
    return 0


@cho("typed.begun")
def begun(blk, at, layout, mode, delay, period):
    x = set_refusal(blk, at, layout, mode, delay, period)
    if x != 0:
        return x
    blk[at:at + 102] = [0] * 102
    blk[at + 78:at + 82] = [layout, mode, delay, period]
    return 0


@cho("typed.settings")
def settings(blk, at, layout, mode, delay, period):
    x = set_refusal(blk, at, layout, mode, delay, period)
    if x != 0:
        return x
    blk[at + 78:at + 82] = [layout, mode, delay, period]
    return 0


@cho("typed.judged")
def judged(blk, at, now):
    if not blk_inside(blk, at):
        return -1
    if now < 0 or now > P62:
        return -2
    return 0


@cho("typed.gone")
def gone(blk, at):
    if not blk_inside(blk, at):
        return -1
    kbd_forget(blk, at)
    rep_forget(blk, at + 10)
    return 0


# ---- step 16b -----------------------------------------------------------------------


@cho("typed.key_typed")
def key_typed(blk, at, usage):
    if judged(blk, at, 0) != 0:
        return -1
    out = [0, 0, 0, 0]
    n = key_bytes(usage, blk[at], blk[at + 9], blk[at + 78], blk[at + 79], out)
    if n > 0:
        put(blk, at + 12, out, n)
    return n


@cho("typed.ticked")
def ticked(blk, at, now):
    j = judged(blk, at, now)
    if j != 0:
        return j
    u = due(blk, at + 10, now, blk[at + 80], blk[at + 81])
    if u < 0:
        return -3
    if u == 0:
        return 0
    return key_typed(blk, at, u)


# ---- step 17 ------------------------------------------------------------------------


@cho("typed.fed")
def fed(blk, at, rep, n, now):
    j = judged(blk, at, now)
    if j != 0:
        return j
    c = feed(blk, at, rep, n, at + 82)
    if c < 0:
        return -3
    changed = 0
    for i in range(c):
        e = blk[at + 82 + i]
        if e < 256:
            released(blk, at + 10, e, now)
        else:
            u = e - 256
            if lock_key(blk, at + 9, u, True) == 1:
                changed = 1
            if key_typed(blk, at, u) > 0:
                pressed(blk, at + 10, u, now, blk[at + 80], blk[at + 81])
    return changed


# ====================================================================================
# Writing cancho
# ====================================================================================

HELPERS = {
    "nib": """// the number a hex digit spells: '0' to '9', 'a' to 'f'
fn nib(c: int) -> [] int {
    if c >= 'a' {
        return c - 'a' + 10;
    }
    return c - '0';
}
""",
    "hex": """// writes the bytes a hex text spells ("0902" is 9 then 2) at out[at], out[at + 1], ...
fn hex[&o, &w](out: &!o [byte], at: int, text: &w [byte]) -> [] int {
    var i = 0;
    while 2 * i + 1 < len(text) {
        out[at + i] = byte_of(nib(int_of(text[2 * i])) * 16 + nib(int_of(text[2 * i + 1])));
        i = i + 1;
    }
    return at + i;
}
""",
    "same": """// are the first bytes of `out` the ones the hex text spells
fn same[&o, &w](out: &o [byte], text: &w [byte]) -> [] bool {
    var ok = true;
    var i = 0;
    while 2 * i + 1 < len(text) {
        ok = ok && int_of(out[i]) == nib(int_of(text[2 * i])) * 16 + nib(int_of(text[2 * i + 1]));
        i = i + 1;
    }
    return ok;
}
""",
    "mix": """// one number made of every word of an array: it changes when any word changes
fn mix[&a](a: &a [int]) -> [] int {
    var h = 7;
    var i = 0;
    while i < len(a) {
        var x = a[i];
        var neg = 0;
        if x < 0 {
            x = 0 - (x + 1);
            neg = 1000003;
        }
        h = (h * 131 + x % 1000003 + 1 + neg) % 1000000007;
        i = i + 1;
    }
    return h;
}
""",
    "fill": """// a[lo] to a[hi - 1] become v
fn fill[&a](a: &!a [int], lo: int, hi: int, v: int) -> [] int {
    var i = lo;
    while i < hi {
        a[i] = v;
        i = i + 1;
    }
    return 0;
}
""",
    "count": """// how many of a[lo] to a[hi - 1] are v
fn count[&a](a: &a [int], lo: int, hi: int, v: int) -> [] int {
    var k = 0;
    var i = lo;
    while i < hi {
        if a[i] == v {
            k = k + 1;
        }
        i = i + 1;
    }
    return k;
}
""",
}
HELPER_ORDER = ["nib", "hex", "same", "mix", "fill", "count"]


def py_mix(a):
    h = 7
    for x in a:
        neg = 0
        if x < 0:
            x = -(x + 1)
            neg = 1000003
        h = (h * 131 + x % 1000003 + 1 + neg) % 1000000007
    return h


def ci(n):
    if n is True:
        return "true"
    if n is False:
        return "false"
    if n >= 0:
        return str(n)
    if n == MINI:
        return "0 - 9223372036854775807 - 1"
    return "0 - %d" % -n


def hx(data):
    return "".join("%02x" % v for v in data)


def longest_run(text):
    best = run = 0
    last = None
    for ch in text:
        run = run + 1 if ch == last else 1
        last = ch
        best = max(best, run)
    return best


class Arr:
    def __init__(self, name, kind, data):
        self.name = name
        self.kind = kind
        self.data = data

    def __len__(self):
        return len(self.data)


def cells(arr, lo=0, hi=None):
    """`m[0] == 3 && m[1] == 4`: what an array holds after the call."""
    def w():
        h = len(arr.data) if hi is None else hi
        if arr.kind == "byte":
            return " && ".join("int_of(%s[%d]) == %d" % (arr.name, i, arr.data[i]) for i in range(lo, h))
        return " && ".join("%s[%d] == %s" % (arr.name, i, ci(arr.data[i])) for i in range(lo, h))
    return w


def mixed(arr):
    return lambda: "mix(%s) == %d" % (arr.name, py_mix(arr.data))


def samed(arr):
    return lambda: 'same(%s, "%s")' % (arr.name, hx(arr.data))


def counted(arr, lo, hi, v):
    return lambda: "count(%s, %d, %d, %s) == %d" % (arr.name, lo, hi, ci(v), arr.data[lo:hi].count(v))


class T:
    """One test function: its arrays (mirrored here), and its lines."""

    def __init__(self, name, note=None):
        self.name = name
        self.decl = []
        self.lines = []
        self.watchers = []
        self.asserts = 0
        if note:
            self.note(note)

    def ints(self, name, n, fill=0):
        self.decl.append("let %s = alloc_slice[r](%d, %s);" % (name, n, ci(fill)))
        return Arr(name, "int", [fill] * n)

    def bytes(self, name, n, fill=0):
        self.decl.append("let %s = alloc_slice[r](%d, byte_of(%d));" % (name, n, fill))
        return Arr(name, "byte", [fill] * n)

    def note(self, text):
        self.lines.append("// " + text)

    def raw(self, *lines):
        self.lines += lines

    def hex(self, arr, at, text):
        data = list(bytes.fromhex(text))
        assert 0 <= at and at + len(data) <= len(arr.data), "hex past the end of %s" % arr.name
        arr.data[at:at + len(data)] = data
        i = 0
        while i < len(data):
            j = i + 1
            while j < len(data) and j - i < 28 and longest_run(hx(data[i:j + 1])) <= 16:
                j += 1
            self.lines.append('hex(%s, %d, "%s");' % (arr.name, at + i, hx(data[i:j])))
            i = j

    def set(self, arr, i, v):
        arr.data[i] = v
        if arr.kind == "byte":
            self.lines.append("%s[%d] = byte_of(%d);" % (arr.name, i, v))
        else:
            self.lines.append("%s[%d] = %s;" % (arr.name, i, ci(v)))

    def fill(self, arr, lo, hi, v):
        for i in range(lo, hi):
            arr.data[i] = v
        self.lines.append("fill(%s, %d, %d, %s);" % (arr.name, lo, hi, ci(v)))

    def watch(self, *ws):
        self.watchers = list(ws)

    def expr(self, fn, args):
        return "%s(%s)" % (fn.cho, ", ".join(a.name if isinstance(a, Arr) else ci(a) for a in args))

    def call(self, fn, *args, also=(), watch=None):
        res = fn(*[a.data if isinstance(a, Arr) else a for a in args])
        e = self.expr(fn, args)
        if isinstance(res, bool):
            conds = [e if res else "!" + e]
        else:
            conds = ["%s == %s" % (e, ci(res))]
        for w in (self.watchers if watch is None else watch):
            conds.append(w())
        for w in also:
            conds.append(w() if callable(w) else w)
        self.lines.append("test.assert(%s);" % " && ".join(c for c in conds if c))
        self.asserts += 1
        return res

    def do(self, fn, *args):
        """A call whose answer the test does not look at."""
        res = fn(*[a.data if isinstance(a, Arr) else a for a in args])
        self.lines.append(self.expr(fn, args) + ";")
        return res

    def repeat(self, k, fn, *args):
        """The same call k times, its answers not looked at."""
        v = "i%d" % len(self.lines)
        self.raw("var %s = 0;" % v, "while %s < %d {" % (v, k), self.expr(fn, args) + ";", "%s = %s + 1;" % (v, v), "}")
        for _ in range(k):
            fn(*[a.data if isinstance(a, Arr) else a for a in args])

    def check(self, *conds):
        self.lines.append("test.assert(%s);" % " && ".join(c() if callable(c) else c for c in conds))
        self.asserts += 1

    def text(self):
        out = ["fn %s() -> [] int {\n" % self.name]
        pad = "    "
        if self.decl:
            out.append("    region r {\n")
            pad = "        "
            out += [pad + d + "\n" for d in self.decl]
        depth = 0
        for line in self.lines:
            if line.startswith("}"):
                depth -= 1
            out.append(pad + "    " * depth + line + "\n")
            if line.endswith("{"):
                depth += 1
        if self.decl:
            out.append("    }\n")
        out.append("    return 0;\n}\n")
        return "".join(out)


STEP_SOURCES = {
    "usb_desc": ["usb_desc"],
    "hid_kbd": ["hid_kbd", "usb_desc"],
    "keymap": ["keymap"],
    "typed": ["typed", "hid_kbd", "keymap", "usb_desc"],
}


class Step:
    def __init__(self, n, module, how="", imports=(), proof_imports=()):
        self.n = n
        self.module = module
        self.how = how
        self.imports = list(imports)
        self.proof_imports = list(proof_imports)
        self.shown = []
        self.proof = []

    def s(self, name, note=None):
        t = T(name, note)
        self.shown.append(t)
        return t

    def p(self, name, note=None):
        t = T("test_" + name, note)
        self.proof.append(t)
        return t

    def helpers(self, body):
        used = [h for h in HELPER_ORDER if re.search(r"\b%s\(" % h, body)]
        if ("hex" in used or "same" in used) and "nib" not in used:
            used.insert(0, "nib")
        return "".join(HELPERS[h] + "\n" for h in used)

    def head(self, more=()):
        mods = [self.module] + [m for m in list(self.imports) + list(more) if m != self.module]
        return "edition 12;\n\nimport std.test;\n" + "".join("import %s;\n" % m for m in mods)

    def test_name(self):
        return "%s_step%s_test.cho" % (self.module, self.n)

    def proof_name(self):
        return "%s_proof%s_test.cho" % (self.module, self.n)

    def shown_file(self):
        body = "\n".join(t.text() for t in self.shown)
        return self.head() + "\n" + self.helpers(body) + body

    def proof_file(self):
        body = "\n".join(t.text() for t in self.proof)
        return (self.head(self.proof_imports)
                + "\n// Held-out examples of keyboard step %s, made by judge/oracle.py."
                  " The builder never sees this file.\n\n" % self.n
                + self.helpers(body) + body)

    def sources(self):
        mods = [self.module]
        for m in STEP_SOURCES[self.module] + self.imports + self.proof_imports:
            for d in STEP_SOURCES[m]:
                if d not in mods:
                    mods.append(d)
        return mods

    def section(self, block):
        imports = " and ".join("`%s`" % m for m in ["std.test", self.module] + self.imports)
        return ("## The test\n\n"
                "A test file `tests/%s`, new, that begins `edition 12;` and imports %s. "
                "The examples below are right: they were made by another implementation of the rules "
                "above. Put them in the test as they are, and add cases of your own.%s\n\n```\n%s```\n"
                % (self.test_name(), imports, (" " + self.how) if self.how else "", block))


STEPS = []
WORKED = []      # (step, what the request says, what this implementation gives, the same?)


def worked(step, what, got, want):
    WORKED.append((step, what, got, want, got == want))


# descriptors, as hex text


def d_head(total, nif=1, value=1, length=9, typ=2):
    return hx([length, typ, total % 256, total // 256, nif, value, 0, 0xA0, 0x32])


def d_iface(num=0, cls=3, sub=1, proto=1, alt=0, length=9, neps=1):
    return hx([length, 4, num, alt, neps, cls, sub, proto, 0] + [0] * (length - 9))[:2 * length]


def d_hid():
    return "092111010001223f00"


def d_ep(addr=0x81, attr=3, size=8, ivl=10, length=7):
    return hx([length, 5, addr, attr, size % 256, size // 256, ivl] + [0] * (length - 7))[:2 * length]


def d_other(typ, length):
    return hx([length, typ] + [(7 * i + 3) % 251 for i in range(length - 2)])


KEPT = ("An array goes from call to call, so a line also says what the call left in it"
        " (what it held before, when nothing is written).")

# ====================================================================================
# Step 01
# ====================================================================================

CFG = d_head(34) + d_iface() + d_hid() + d_ep()      # 34 bytes: a boot keyboard


def step01():
    st = Step("01", "usb_desc", how="`hex` writes bytes into an array. " + KEPT)
    t = st.s("test_examples_from_the_request")
    b = t.bytes("b", 34)
    m = t.ints("m", 3, 555)
    one = t.ints("one", 1, 555)
    two = t.ints("two", 2, 555)
    t.hex(b, 0, CFG)
    t.watch(cells(m))
    for at in (0, 9, 18, 27, 34, 33, 35, -1):
        t.call(desc_at, b, 34, at, m)
    t.call(desc_at, b, 35, 0, m)
    t.call(desc_at, b, -1, 0, m)
    t.call(desc_at, b, 30, 27, m)
    t.call(desc_at, b, 0, 0, m)
    t.call(desc_at, b, 34, 0, one, watch=[cells(one)])
    t.set(b, 9, 1)
    t.call(desc_at, b, 34, 9, m)
    t.set(b, 9, 9)
    t.call(config_head, b, 34, m)
    t.call(config_head, b, 20, m)
    t.call(config_head, b, 8, m)
    t.call(config_head, b, 35, m)
    t.call(config_head, b, 34, two, watch=[cells(two)])
    t.set(b, 0, 8)
    t.call(config_head, b, 34, m)
    t.set(b, 0, 10)
    t.set(b, 1, 3)
    t.call(config_head, b, 34, m)
    t.set(b, 1, 2)
    t.set(b, 2, 8)
    t.call(config_head, b, 34, m)
    t.set(b, 2, 9)
    t.set(b, 5, 7)
    t.call(config_head, b, 34, m)

    # ---- held out
    t = st.p("desc_at_walks")
    b = t.bytes("b", 40, 170)
    m = t.ints("m", 4, 555)
    t.hex(b, 0, d_head(34, 2, 3) + d_other(0, 2) + d_other(255, 5) + d_other(36, 11) + d_ep(length=7))
    t.watch(cells(m))
    at = 0
    while at >= 0:
        nxt = t.call(desc_at, b, 34, at, m)
        at = nxt
    for n, at in ((34, 9), (11, 9), (10, 9), (9, 9), (12, 11), (15, 11), (16, 11), (17, 16), (26, 16), (27, 16),
                  (40, 27), (33, 27), (40, 34), (40, 38), (40, 39), (40, 40)):
        t.call(desc_at, b, n, at, m)

    t = st.p("desc_at_refusals_in_their_order")
    b = t.bytes("b", 12, 0)
    e = t.bytes("e", 0, 0)
    m = t.ints("m", 2, 555)
    one = t.ints("one", 1, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, "0409aabb" + "0200" + "02ff" + "0100" + "0007")
    t.watch(cells(m))
    for n, at in ((12, 0), (12, 4), (12, 6), (12, 8), (12, 10), (12, 11), (12, 12), (12, 13),
                  (13, 0), (13, 14), (-1, 0), (-1, -1), (0, 0), (0, 1), (0, -1), (1, 0), (1, 1), (1, 2),
                  (2, 0), (3, 0), (4, 0), (5, 4), (6, 4), (9, 8), (10, 8), (11, 10),
                  (MAXI, 0), (MAXI, MAXI), (MINI, 0), (12, MAXI), (12, MINI), (0, MAXI), (0, MINI), (MINI, MINI)):
        t.call(desc_at, b, n, at, m)
    for n, at in ((0, 0), (0, 1), (1, 0), (-1, 0), (MAXI, 0)):
        t.call(desc_at, e, n, at, m)
    for n, at in ((12, 0), (13, 0), (12, 13), (12, 12), (-1, -1)):
        t.call(desc_at, b, n, at, one, watch=[cells(one)])
        t.call(desc_at, b, n, at, none, watch=[])
    t.call(desc_at, e, 0, 0, none, watch=[])

    t = st.p("desc_at_a_long_descriptor")
    b = t.bytes("b", 300, 0)
    m = t.ints("m", 2, 555)
    t.watch(cells(m))
    t.set(b, 0, 255)
    t.set(b, 1, 255)
    t.set(b, 255, 45)
    t.set(b, 256, 9)
    for n, at in ((300, 0), (255, 0), (254, 0), (300, 255), (299, 255), (300, 1), (256, 255), (257, 255)):
        t.call(desc_at, b, n, at, m)
    t.set(b, 255, 2)
    t.call(desc_at, b, 257, 255, m)
    t.call(desc_at, b, 256, 255, m)

    t = st.p("config_head_judges")
    b = t.bytes("b", 34)
    m = t.ints("m", 4, 555)
    t.hex(b, 0, CFG)
    t.watch(cells(m))
    for n in (34, 33, 9, 10, 8, 0, -1, 35, MAXI, MINI):
        t.call(config_head, b, n, m)
    t.hex(b, 2, "0900" + "0500")        # total 9, five interfaces, value 0
    for n in (34, 9, 8):
        t.call(config_head, b, n, m)
    t.hex(b, 2, "0800" + "0102")
    t.call(config_head, b, 34, m)
    t.hex(b, 2, "0001")                 # total 256
    t.call(config_head, b, 34, m)
    t.hex(b, 2, "ffff" + "ffff")        # total 65535
    t.call(config_head, b, 34, m)
    t.call(config_head, b, 9, m)
    t.hex(b, 2, "2300" + "0209")        # total 35: one more than the bytes
    t.call(config_head, b, 34, m)
    t.hex(b, 2, "2100")
    t.call(config_head, b, 34, m)
    t.call(config_head, b, 33, m)
    t.call(config_head, b, 32, m)
    t.hex(b, 2, "0000")
    t.call(config_head, b, 34, m)
    t.hex(b, 2, "0001")
    t.set(b, 0, 255)
    t.call(config_head, b, 34, m)
    t.set(b, 0, 9)
    for typ in (0, 1, 3, 4, 255):
        t.set(b, 1, typ)
        t.call(config_head, b, 34, m)

    t = st.p("config_head_a_total_length_above_255", "the total length is two bytes, the low one first")
    b = t.bytes("b", 600, 0)
    m = t.ints("m", 3, 555)
    t.watch(cells(m))
    for total, ns in ((256, (600, 257, 256, 255, 9)), (265, (600, 266, 265, 264)), (511, (600, 511, 510)),
                      (512, (600, 512, 511)), (600, (600, 599)), (601, (600,)), (1024, (600, 9)), (65535, (600,))):
        t.hex(b, 0, d_head(total, total % 7, total % 11))
        for n in ns:
            t.call(config_head, b, n, m)

    t = st.p("config_head_refusals_in_their_order")
    b = t.bytes("b", 12)
    e = t.bytes("e", 8)
    m = t.ints("m", 3, 555)
    two = t.ints("two", 2, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, "08030800" + "0102" + "000000" + "090209")
    t.hex(e, 0, "0902090001010000")
    t.watch(cells(m))
    t.call(config_head, b, 13, two, watch=[cells(two)])
    t.call(config_head, b, 12, two, watch=[cells(two)])
    t.call(config_head, b, 12, none, watch=[])
    t.call(config_head, b, 13, m)
    t.call(config_head, b, 8, m)
    t.call(config_head, b, 12, m)       # the length byte is judged before the type
    t.set(b, 0, 9)
    t.call(config_head, b, 12, m)       # the type before the total length
    t.set(b, 1, 2)
    t.call(config_head, b, 12, m)
    t.set(b, 2, 9)
    t.call(config_head, b, 12, m)
    t.set(b, 2, 12)
    t.call(config_head, b, 12, m)
    t.set(b, 2, 13)
    t.call(config_head, b, 12, m)
    t.call(config_head, e, 8, m)
    t.call(config_head, e, 9, m)
    STEPS.append(st)


# ====================================================================================
# Step 02
# ====================================================================================


def step02():
    st = Step("02", "usb_desc")
    t = st.s("test_examples_from_the_request")
    for sp, bi in ((1, 10), (2, 0), (1, 255), (3, 4), (4, 0), (3, 200), (0, 10), (5, 300), (3, 256),
                   (1, 1), (1, 2), (2, 3), (2, 4), (1, 32), (2, 127), (1, 128), (3, 1), (4, 16), (4, 17),
                   (3, 255), (1, -1), (2, 256), (4, -1), (-1, 0)):
        t.call(interval, sp, bi)
    for (sp, bi), want in (((1, 10), 6), ((2, 0), 3), ((1, 255), 10), ((3, 4), 3), ((4, 0), 0), ((3, 200), 15),
                           ((0, 10), -1), ((5, 300), -1), ((3, 256), -2)):
        worked("02", "interval(%d, %d) is %d" % (sp, bi, want), interval(sp, bi), want)
    for v, want in ((8, 3), (15, 3), (16, 4), (80, 6), (2040, 10)):
        p = 0
        while 2 ** (p + 1) <= v:
            p += 1
        worked("02", "the highest bit of %d is at position %d" % (v, want), p, want)

    t = st.p("full_and_low_speed")
    for sp in (1, 2):
        for bi in (0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 100, 127, 128, 129, 200, 254, 255):
            t.call(interval, sp, bi)
    t = st.p("high_and_super_speed")
    for sp in (3, 4):
        for bi in (0, 1, 2, 3, 8, 15, 16, 17, 18, 32, 100, 254, 255):
            t.call(interval, sp, bi)
    t = st.p("refusals_the_speed_first")
    for sp in (0, 5, -1, 6, 255, MAXI, MINI):
        for bi in (0, 8, -1, 256, MAXI, MINI):
            t.call(interval, sp, bi)
    for sp in (1, 2, 3, 4):
        for bi in (-1, 256, 257, 1000, -255, MAXI, MINI):
            t.call(interval, sp, bi)
    t = st.p("every_interval_byte")
    t.raw("var sum = 0;", "var sp = 1;", "while sp <= 4 {", "var bi = 0;", "while bi <= 255 {",
          "sum = (sum * 31 + usb_desc.interval(sp, bi) + 1) % 1000000007;", "bi = bi + 1;", "}",
          "sp = sp + 1;", "}")
    h = 0
    for sp in range(1, 5):
        for bi in range(256):
            h = (h * 31 + interval(sp, bi) + 1) % 1000000007
    t.check("sum == %d" % h)
    STEPS.append(st)


# ====================================================================================
# Step 03
# ====================================================================================


def step03():
    st = Step("03", "hid_kbd", how="`hex` writes bytes into an array. " + KEPT)
    t = st.s("test_examples_from_the_request")
    b = t.bytes("b", 34)
    m = t.ints("m", 3, 555)
    one = t.ints("one", 1, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, CFG)
    t.watch(cells(m))
    for at in (0, 9, 18, 27, 34):
        t.call(walk, b, 34, False, at, m)
    t.call(walk, b, 20, True, 18, m)
    t.call(walk, b, 20, False, 18, m)
    t.call(walk, b, 19, False, 18, m)
    t.call(walk, b, 35, True, 0, m)
    t.call(walk, b, 34, True, 35, m)
    t.call(walk, b, 34, False, 0, one, watch=[cells(one)])
    t.call(iface_kind, b, 9, m)
    t.call(iface_kind, b, 26, m)
    t.call(iface_kind, b, 9, none, watch=[])
    t.call(endpoint_at, b, 27, m)
    t.call(endpoint_at, b, 28, m)
    t.call(endpoint_at, b, 27, one, watch=[cells(one)])
    t.hex(b, 9, "0804")
    t.call(walk, b, 34, True, 9, m)
    t.hex(b, 9, "09040700010301")
    t.call(iface_kind, b, 9, m)
    t.set(b, 16, 2)
    t.call(iface_kind, b, 9, m)
    t.set(b, 14, 8)
    t.call(iface_kind, b, 9, m)
    t.hex(b, 27, "060581020818")
    t.call(walk, b, 34, False, 27, m)
    t.call(endpoint_at, b, 27, m)
    t.hex(b, 29, "0103")
    t.call(endpoint_at, b, 27, m)

    # ---- held out
    t = st.p("walk_good_descriptors")
    b = t.bytes("b", 64, 170)
    m = t.ints("m", 4, 555)
    cfg = (d_head(60) + d_iface(length=9) + d_other(33, 2) + d_ep(length=7) + d_iface(length=10)
           + d_ep(length=9) + d_other(0, 3) + d_other(255, 4) + d_other(6, 7))
    assert len(cfg) == 120, len(cfg)
    t.hex(b, 0, cfg)
    t.watch(cells(m))
    for cut in (False, True):
        at = 0
        while at >= 0:
            at = t.call(walk, b, 60, cut, at, m)
    for n in (59, 54, 53, 52, 10, 9):
        for cut in (False, True):
            t.call(walk, b, n, cut, 53 if n > 52 else (9 if n < 20 else 49), m)
    t.call(walk, b, 64, False, 60, m)       # 170 is a length that runs past 64
    t.call(walk, b, 64, True, 60, m)
    t.call(walk, b, 64, True, 63, m)
    t.call(walk, b, 64, False, 63, m)
    t.call(walk, b, 64, False, 64, m)
    t.call(walk, b, 64, True, 64, m)

    t = st.p("walk_broken_descriptors")
    b = t.bytes("b", 40, 0)
    m = t.ints("m", 2, 555)
    t.watch(cells(m))
    for typ, ln in ((4, 8), (4, 2), (5, 6), (5, 2), (4, 9), (5, 7), (3, 2), (6, 6), (33, 8), (4, 255), (5, 30), (5, 31)):
        t.set(b, 0, ln)
        t.set(b, 1, typ)
        for cut in (False, True):
            t.call(walk, b, 30, cut, 0, m)
    for ln in (0, 1):
        for typ in (4, 5, 9):
            t.set(b, 10, ln)
            t.set(b, 11, typ)
            for cut in (False, True):
                t.call(walk, b, 40, cut, 10, m)

    t = st.p("walk_refusals")
    b = t.bytes("b", 9, 0)
    e = t.bytes("e", 0, 0)
    m = t.ints("m", 2, 555)
    one = t.ints("one", 1, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, "090400000103010100")
    t.watch(cells(m))
    for cut in (False, True):
        for n, at in ((10, 0), (-1, 0), (9, -1), (9, 10), (9, 9), (9, 8), (8, 0), (0, 0), (0, 1), (1, 0),
                      (MAXI, 0), (MINI, 0), (9, MAXI), (9, MINI), (MAXI, MAXI)):
            t.call(walk, b, n, cut, at, m)
        t.call(walk, e, 0, cut, 0, m)
        t.call(walk, e, 1, cut, 0, m)
        t.call(walk, b, 9, cut, 0, one, watch=[cells(one)])
        t.call(walk, b, 10, cut, 0, one, watch=[cells(one)])
        t.call(walk, b, 9, cut, 9, none, watch=[])
        t.call(walk, b, 9, cut, 0, m)

    t = st.p("iface_kind_kinds")
    b = t.bytes("b", 20, 0)
    m = t.ints("m", 2, 555)
    t.watch(cells(m))
    for num, cls, sub, proto, alt in ((0, 3, 1, 1, 0), (1, 3, 1, 1, 0), (255, 3, 1, 1, 0), (2, 3, 1, 2, 0),
                                      (2, 3, 0, 1, 0), (2, 3, 0, 0, 0), (2, 3, 1, 1, 1), (2, 3, 1, 1, 255),
                                      (2, 3, 2, 1, 0), (2, 3, 1, 0, 0), (2, 3, 255, 255, 255), (4, 8, 1, 1, 0),
                                      (4, 0, 1, 1, 0), (4, 2, 0, 0, 0), (4, 4, 1, 1, 0), (4, 255, 1, 1, 0),
                                      (9, 1, 3, 1, 0), (9, 1, 1, 3, 0)):
        t.hex(b, 3, d_iface(num, cls, sub, proto, alt))
        t.call(iface_kind, b, 3, m)
    t.note("any nine bytes are judged: bytes 0 and 1 are not read")
    t.hex(b, 3, "0005" + "07000003010100")
    t.call(iface_kind, b, 3, m)
    t.hex(b, 3, "ffff" + "0800ff030101ff")
    t.call(iface_kind, b, 3, m)
    t.hex(b, 11, d_iface(6))
    for at in (11, 12, 10, 2, 0, -1, 20, 19, MAXI, MINI):
        t.call(iface_kind, b, at, m)

    t = st.p("iface_kind_refusals")
    b = t.bytes("b", 9, 0)
    c = t.bytes("c", 8, 0)
    m = t.ints("m", 1, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, d_iface(77))
    t.hex(c, 0, d_iface(77)[:16])
    t.watch(cells(m))
    t.call(iface_kind, b, 0, none, watch=[])
    t.call(iface_kind, b, 1, none, watch=[])
    t.call(iface_kind, c, 0, none, watch=[])
    t.call(iface_kind, b, 1, m)
    t.call(iface_kind, b, -1, m)
    t.call(iface_kind, c, 0, m)
    t.call(iface_kind, c, -1, m)
    t.call(iface_kind, c, MINI, m)
    t.call(iface_kind, b, 0, m)

    t = st.p("endpoint_at_kinds")
    b = t.bytes("b", 16, 0)
    m = t.ints("m", 4, 555)
    t.watch(cells(m))
    for addr, attr, size, ivl in ((0x81, 3, 8, 10), (0x80, 3, 8, 0), (0xFF, 3, 64, 255), (0x7F, 3, 8, 10),
                                  (0x01, 3, 8, 10), (0x00, 3, 8, 1), (0x81, 2, 8, 10), (0x81, 1, 8, 10),
                                  (0x81, 0, 8, 10), (0x81, 7, 8, 10), (0x81, 0x83, 16, 4), (0x81, 0xFF, 1, 1),
                                  (0x81, 0xFE, 1, 1), (0x81, 0x0B, 1023, 1), (0x82, 3, 0, 9), (0x82, 3, 2047, 9),
                                  (0x82, 3, 2048, 9), (0x82, 3, 2049, 9), (0x82, 3, 0x1808, 9),
                                  (0x82, 3, 0xFFFF, 9), (0x82, 3, 0xF800, 9), (0x82, 3, 256, 9), (0x01, 2, 0, 0)):
        t.hex(b, 4, d_ep(addr, attr, size, ivl))
        t.call(endpoint_at, b, 4, m)
    t.note("any seven bytes are judged: bytes 0 and 1 are not read")
    t.hex(b, 4, "0004" + "9003400020")
    t.call(endpoint_at, b, 4, m)
    t.hex(b, 9, d_ep(0x85, 3, 9, 11))
    for at in (9, 10, 8, 0, -1, 16, 15, MAXI, MINI):
        t.call(endpoint_at, b, at, m)

    t = st.p("endpoint_at_refusals")
    b = t.bytes("b", 7, 0)
    c = t.bytes("c", 6, 0)
    m = t.ints("m", 3, 555)
    two = t.ints("two", 2, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, d_ep())
    t.hex(c, 0, d_ep()[:12])
    t.watch(cells(m))
    t.call(endpoint_at, b, 0, two, watch=[cells(two)])
    t.call(endpoint_at, b, 1, two, watch=[cells(two)])
    t.call(endpoint_at, c, 0, none, watch=[])
    t.call(endpoint_at, b, 1, m)
    t.call(endpoint_at, b, -1, m)
    t.call(endpoint_at, c, 0, m)
    t.call(endpoint_at, c, MAXI, m)
    t.call(endpoint_at, b, 0, m)
    STEPS.append(st)


# ====================================================================================
# Step 04
# ====================================================================================


def step04():
    st = Step("04", "hid_kbd", how="`hex` writes bytes into an array. " + KEPT)
    t = st.s("test_examples_from_the_request")
    b = t.bytes("b", 50)
    m = t.ints("m", 4, 555)
    three = t.ints("three", 3, 555)
    t.note("an interface at 0, a HID descriptor at 9, endpoints at 18 and 25, an interface at 32")
    t.hex(b, 0, d_iface() + d_hid() + d_ep(0x01, 3, 8, 10) + d_ep(0x81, 3, 8, 10) + d_iface(1))
    t.watch(cells(m))
    t.call(candidate_endpoint, b, 41, False, 9, m)
    t.call(candidate_endpoint, b, 41, False, 32, m)
    t.call(candidate_endpoint, b, 41, False, 41, m)
    t.call(candidate_endpoint, b, 30, True, 9, m)
    t.call(candidate_endpoint, b, 30, False, 9, m)
    t.call(candidate_endpoint, b, 51, False, 9, m)
    t.call(candidate_endpoint, b, 41, False, 42, m)
    t.call(candidate_endpoint, b, 41, False, 9, three, watch=[cells(three)])
    t.hex(b, 29, "0000")
    t.call(candidate_endpoint, b, 41, False, 9, m)
    t.hex(b, 27, "0002" + "0800")
    t.call(candidate_endpoint, b, 41, False, 9, m)
    t.set(b, 25, 6)
    t.call(candidate_endpoint, b, 41, True, 9, m)
    t.set(b, 25, 7)
    t.hex(b, 20, "8203" + "4000" + "01")
    t.call(candidate_endpoint, b, 41, True, 9, m)
    t.call(candidate_endpoint, b, 24, True, 9, m)
    t.call(candidate_endpoint, b, 24, False, 9, m)

    # ---- held out
    t = st.p("found_and_not_found")
    b = t.bytes("b", 100, 0)
    m = t.ints("m", 6, 555)
    t.watch(cells(m))
    cfg = (d_head(84, 2) + d_iface(0) + d_hid() + d_other(36, 5) + d_ep(0x02, 3, 8, 1) + d_ep(0x83, 2, 8, 1)
           + d_ep(0x83, 1, 64, 1) + d_ep(0x84, 0x0B, 0x1810, 200, length=9) + d_ep(0x85, 3, 8, 1)
           + d_iface(1, 3, 0, 0) + d_ep(0x86, 3, 4, 8))
    n = len(cfg) // 2
    t.hex(b, 0, cfg)
    for cut in (False, True):
        for at in (18, 27, 32, 39, 46, 53, 62, 69, 78, n, 9, 0):
            t.call(candidate_endpoint, b, n, cut, at, m)
    for cut in (False, True):
        for k in (n - 1, 68, 63, 62, 61, 60, 55, 54, 53, 52, 28, 27, 19, 18):
            t.call(candidate_endpoint, b, k, cut, 18, m)
    t.call(candidate_endpoint, b, 100, True, 18, m)
    t.call(candidate_endpoint, b, 100, False, n, m)     # after the bytes written come zeros: a length 0
    t.call(candidate_endpoint, b, 100, True, n, m)

    t = st.p("packet_size_zero")
    b = t.bytes("b", 60, 0)
    m = t.ints("m", 4, 555)
    t.watch(cells(m))
    for size in (0, 2048, 4096, 0xF800, 1, 2047, 2049, 0xFFFF, 0x0800 + 64):
        t.hex(b, 0, d_iface(0) + d_ep(0x01, 2, 0, 0) + d_ep(0x81, 3, size, 5) + d_ep(0x82, 3, 16, 6) + d_iface(1))
        for cut in (False, True):
            t.call(candidate_endpoint, b, 39, cut, 9, m)
            t.call(candidate_endpoint, b, 23, cut, 9, m)
            t.call(candidate_endpoint, b, 22, cut, 9, m)
    t.note("an endpoint of another kind with packet size 0 is passed over")
    t.hex(b, 0, d_iface(0) + d_ep(0x81, 2, 0, 0) + d_ep(0x01, 3, 0, 5) + d_ep(0x82, 3, 16, 6) + d_iface(1))
    t.call(candidate_endpoint, b, 39, False, 9, m)

    t = st.p("broken_descriptors")
    b = t.bytes("b", 60, 0)
    m = t.ints("m", 4, 555)
    t.watch(cells(m))
    for bad in (d_ep(length=6), d_iface(length=8), "0005", "0105", "0021", "0100", "0204aa", "0605"):
        for before in ("", d_hid(), d_ep(0x01, 3, 8, 1), d_hid() + d_other(37, 2)):
            cfg = d_iface(0) + before + bad
            pad = "aa" * (30 - len(cfg) // 2)
            t.hex(b, 0, cfg + pad + d_ep(0x81, 3, 8, 1))
            for cut in (False, True):
                t.call(candidate_endpoint, b, 37, cut, 9, m)
    t.note("a broken descriptor after the endpoint found is not read")
    t.hex(b, 0, d_iface(0) + d_ep(0x81, 3, 8, 1) + "0005" + "0104")
    t.call(candidate_endpoint, b, 20, False, 9, m)
    t.note("the type-4 descriptor that ends the looking is judged by walk: too short is broken")
    t.hex(b, 0, d_iface(0) + d_hid() + d_iface(1, length=8))
    t.call(candidate_endpoint, b, 26, False, 9, m)
    t.call(candidate_endpoint, b, 26, True, 9, m)
    t.call(candidate_endpoint, b, 25, True, 9, m)
    t.call(candidate_endpoint, b, 25, False, 9, m)

    t = st.p("refusals_in_their_order")
    b = t.bytes("b", 16, 0)
    e = t.bytes("e", 0, 0)
    m = t.ints("m", 4, 555)
    three = t.ints("three", 3, 555)
    none = t.ints("none", 0, 555)
    t.hex(b, 0, d_iface(0) + d_ep(0x81, 3, 8, 1))
    t.watch(cells(m))
    for cut in (False, True):
        for n, at in ((16, 9), (17, 9), (16, 17), (-1, 9), (16, -1), (MAXI, 9), (MINI, 9), (16, MAXI), (16, MINI),
                      (0, 0), (0, 1), (16, 16), (15, 9), (15, 15), (9, 9), (8, 9)):
            t.call(candidate_endpoint, b, n, cut, at, three, watch=[cells(three)])
            t.call(candidate_endpoint, b, n, cut, at, none, watch=[])
            t.call(candidate_endpoint, b, n, cut, at, m)
        t.call(candidate_endpoint, e, 0, cut, 0, m)
        t.call(candidate_endpoint, e, 1, cut, 0, m)
        t.call(candidate_endpoint, e, 0, cut, 1, m)

    t = st.p("many_descriptors_passed_over")
    b = t.bytes("b", 200, 0)
    m = t.ints("m", 4, 555)
    t.watch(cells(m))
    t.raw("var i = 0;", "while i < 90 {", "b[2 * i] = byte_of(2);", "b[2 * i + 1] = byte_of(33 + i);",
          "i = i + 1;", "}")
    for i in range(90):
        b.data[2 * i] = 2
        b.data[2 * i + 1] = 33 + i
    t.hex(b, 180, d_ep(0x87, 3, 8, 3))
    t.call(candidate_endpoint, b, 187, False, 0, m)
    t.call(candidate_endpoint, b, 186, True, 0, m)
    t.call(candidate_endpoint, b, 186, False, 0, m)
    t.call(candidate_endpoint, b, 180, False, 0, m)
    t.call(candidate_endpoint, b, 179, False, 0, m)
    t.call(candidate_endpoint, b, 179, True, 0, m)
    STEPS.append(st)


# ====================================================================================
# Step 05
# ====================================================================================


def step05():
    st = Step("05", "hid_kbd", how="`hex` writes bytes into an array. " + KEPT)
    t = st.s("test_examples_from_the_request")
    b = t.bytes("b", 64)
    m = t.ints("m", 5, 555)
    four = t.ints("four", 4, 555)
    t.watch(cells(m))
    req = "0902220001010 8A032".replace(" ", "") + "090400000103010100" + "092111010001223F00" + "07058103080007"
    t.hex(b, 0, req.lower())
    t.call(boot_keyboard, b, 34, m)
    t.call(boot_keyboard, b, 20, m)
    t.call(boot_keyboard, b, 12, m)
    t.call(boot_keyboard, b, 8, m)
    t.call(boot_keyboard, b, 65, m)
    t.call(boot_keyboard, b, 34, four, watch=[cells(four)])
    t.set(b, 16, 2)
    t.call(boot_keyboard, b, 34, m)
    t.set(b, 14, 9)
    t.call(boot_keyboard, b, 34, m)
    t.hex(b, 14, "030101")
    t.set(b, 27, 6)
    t.call(boot_keyboard, b, 34, m)
    t.hex(b, 27, "0705810300")
    t.call(boot_keyboard, b, 34, m)
    t.note("a keyboard without its endpoint, then a second one, interface 5, that has it")
    t.hex(b, 0, d_head(59, 2, 3) + d_iface(0) + d_hid() + d_ep(0x01, 3, 8, 1))
    t.hex(b, 34, d_iface(5) + d_hid() + d_ep(0x82, 3, 16, 4))
    t.call(boot_keyboard, b, 59, m)
    t.call(boot_keyboard, b, 64, m)
    t.call(boot_keyboard, b, 58, m)
    t.call(boot_keyboard, b, 40, m)
    t.set(b, 1, 4)
    t.call(boot_keyboard, b, 59, m)
    # the request's own example
    bb = list(bytes.fromhex(req))
    mm = [0] * 5
    worked("05", "the 34 bytes with n == 34 answer 1", boot_keyboard(bb, 34, mm), 1)
    worked("05", "and leave m as 1, 0, 129, 8, 7", mm, [1, 0, 129, 8, 7])
    worked("05", "the same with n == 20 answers -5", boot_keyboard(bb, 20, [0] * 5), -5)
    worked("05", "the same with n == 12 answers -3", boot_keyboard(bb, 12, [0] * 5), -3)

    # ---- held out
    kbd = d_iface(0) + d_hid() + d_ep(0x81, 3, 8, 10)
    mouse = d_iface(1, 3, 1, 2) + d_hid() + d_ep(0x82, 3, 4, 7)
    disk = d_iface(2, 8, 6, 80, neps=2) + d_ep(0x83, 2, 512, 0) + d_ep(0x04, 2, 512, 0)

    def config(*parts, nif=1, value=1, total=None, length=9):
        body = "".join(parts)
        tot = length + len(body) // 2 if total is None else total
        head = d_head(tot, nif, value, length)
        return head + "bb" * (length - 9) + body

    def every_n(t, b, m, cfg, extra=2):
        n = len(cfg) // 2
        t.hex(b, 0, cfg)
        for k in range(n + extra, -1, -1):
            if k <= len(b):
                t.call(boot_keyboard, b, k, m)

    t = st.p("one_keyboard_cut_at_every_place")
    b = t.bytes("b", 36, 0)
    m = t.ints("m", 6, 555)
    t.watch(cells(m))
    every_n(t, b, m, config(kbd, value=9))
    t.call(boot_keyboard, b, 37, m)
    t.call(boot_keyboard, b, -1, m)
    t.call(boot_keyboard, b, MAXI, m)
    t.call(boot_keyboard, b, MINI, m)

    t = st.p("mouse_then_keyboard_cut_at_every_place")
    b = t.bytes("b", 68, 0)
    m = t.ints("m", 5, 555)
    t.watch(cells(m))
    every_n(t, b, m, config(mouse, d_iface(7) + d_hid() + d_ep(0x02, 3, 8, 1) + d_ep(0x83, 7, 0x0808, 255), nif=2, value=4))

    t = st.p("what_the_device_is")
    b = t.bytes("b", 120, 0)
    m = t.ints("m", 5, 555)
    t.watch(cells(m))
    cases = [
        ("a mouse only", config(mouse)),
        ("a disk only", config(disk)),
        ("only the header", config()),
        ("a disk, a mouse", config(disk, mouse, nif=2)),
        ("a disk, a mouse, a keyboard", config(disk, mouse, d_iface(2) + d_hid() + d_ep(0x85, 3, 8, 1), nif=3)),
        ("a keyboard, a mouse: the header says no interfaces", config(kbd, mouse, nif=0, value=0)),
        ("a keyboard whose alternate setting is 1: class 3 seen", config(d_iface(0, alt=1) + d_hid() + d_ep())),
        ("subclass 0, protocol 1", config(d_iface(0, 3, 0, 1) + d_hid() + d_ep())),
        ("a keyboard with no endpoint at all", config(d_iface(0) + d_hid())),
        ("a keyboard with an outward endpoint only", config(d_iface(0) + d_hid() + d_ep(0x01, 3, 8, 1))),
        ("a keyboard with a bulk endpoint only", config(d_iface(0) + d_hid() + d_ep(0x81, 2, 8, 1))),
        ("a keyboard whose endpoint has packet size 0", config(d_iface(0) + d_hid() + d_ep(0x81, 3, 0, 1))),
        ("packet size 0, then a good endpoint of the same interface: not looked at",
         config(d_iface(0) + d_hid() + d_ep(0x81, 3, 0, 1) + d_ep(0x82, 3, 8, 1))),
        ("packet size 0, then another keyboard that has its endpoint",
         config(d_iface(0) + d_hid() + d_ep(0x81, 3, 2048, 1) + d_ep(0x82, 3, 8, 1), d_iface(3) + d_ep(0x84, 3, 8, 2), nif=2)),
        ("no endpoint, then a mouse", config(d_iface(0) + d_hid(), mouse, nif=2)),
        ("no endpoint, then the same interface's alternate setting with one",
         config(d_iface(0) + d_hid(), d_iface(0, alt=1) + d_ep(0x81, 3, 8, 1))),
        ("three keyboards, the third has it",
         config(d_iface(0), d_iface(1) + d_ep(0x81, 3, 0, 1), d_iface(2) + d_ep(0x01, 3, 8, 1) + d_ep(0x8F, 3, 1, 0), nif=3, value=255)),
        ("an endpoint before any interface is passed over", config(d_ep(0x81, 3, 8, 1), mouse)),
        ("a header 12 bytes long", config(kbd, length=12)),
        ("a header 12 bytes long, a mouse", config(mouse, length=12)),
        ("unknown descriptors between", config(d_other(11, 8), d_iface(0) + d_other(36, 3) + d_other(48, 6) + d_ep(0x81, 3, 8, 1))),
    ]
    for what, cfg in cases:
        t.note(what)
        n = len(cfg) // 2
        t.hex(b, 0, cfg + "00" * 4)
        t.call(boot_keyboard, b, n, m)
        t.call(boot_keyboard, b, 120, m)
        t.call(boot_keyboard, b, n - 1, m)
        t.call(boot_keyboard, b, n - 7, m)

    t = st.p("broken_descriptors")
    b = t.bytes("b", 120, 0)
    m = t.ints("m", 5, 555)
    t.watch(cells(m))
    cases = [
        ("a length 0 after a mouse", config(mouse, "0004", total=9 + 25 + 2)),
        ("a length 1 before the keyboard", config("0121", kbd, total=36)),
        ("an interface 8 bytes long", config(d_iface(0, length=8), d_ep())),
        ("an endpoint 6 bytes long in a mouse", config(d_iface(1, 3, 1, 2) + d_ep(length=6))),
        ("an endpoint 6 bytes long in a keyboard", config(d_iface(0) + d_ep(length=6) + d_ep())),
        ("a keyboard found, then a broken descriptor: not read", config(kbd, "0005")),
        ("a keyboard found, then a descriptor that runs past the end", config(kbd, "0921")),
        ("packet size 0, then a broken descriptor in the same interface", config(d_iface(0) + d_ep(0x81, 3, 0, 1) + "0605000000" + "00")),
        ("no endpoint, then an interface too short", config(d_iface(0) + d_hid() + d_iface(1, length=8))),
        ("a descriptor that runs past the total length", config(mouse, "0a21aaaa")),
        ("a mouse, then one byte", config(mouse, "09")),
        ("a keyboard without endpoint, then one byte", config(d_iface(0), "07")),
    ]
    for what, cfg in cases:
        t.note(what)
        n = len(cfg) // 2
        t.hex(b, 0, cfg + "00" * 4)
        t.call(boot_keyboard, b, n, m)
        t.call(boot_keyboard, b, n - 1, m)
        t.call(boot_keyboard, b, 120, m)

    t = st.p("a_configuration_longer_than_255_bytes")
    b = t.bytes("b", 300, 0)
    m = t.ints("m", 5, 555)
    t.watch(cells(m))
    cfg = config(d_other(11, 250), kbd, value=6)
    assert len(cfg) // 2 == 284
    t.hex(b, 0, cfg)
    for n in (300, 285, 284, 283, 278, 277, 260, 259, 258, 256, 255, 10, 9, 8):
        t.call(boot_keyboard, b, n, m)
    t.note("the total length says 265: the keyboard's endpoint is past it")
    t.hex(b, 2, "0901")
    for n in (300, 265, 264):
        t.call(boot_keyboard, b, n, m)

    t = st.p("the_header")
    b = t.bytes("b", 40, 0)
    m = t.ints("m", 5, 555)
    four = t.ints("four", 4, 555)
    none = t.ints("none", 0, 555)
    t.watch(cells(m))
    t.hex(b, 0, config(kbd))
    t.call(boot_keyboard, b, 34, four, watch=[cells(four)])
    t.call(boot_keyboard, b, 41, four, watch=[cells(four)])
    t.call(boot_keyboard, b, 8, none, watch=[])
    t.note("the header's own length runs past the total length: not cut is broken, cut is the end")
    t.hex(b, 0, config(kbd, length=10, total=9)[:-2])
    t.call(boot_keyboard, b, 40, m)
    t.call(boot_keyboard, b, 9, m)
    t.hex(b, 2, "0a00")
    t.call(boot_keyboard, b, 40, m)
    t.call(boot_keyboard, b, 10, m)
    t.call(boot_keyboard, b, 9, m)
    t.hex(b, 2, "2300")
    t.call(boot_keyboard, b, 40, m)
    t.call(boot_keyboard, b, 35, m)
    t.call(boot_keyboard, b, 34, m)
    t.call(boot_keyboard, b, 10, m)
    t.call(boot_keyboard, b, 9, m)
    t.set(b, 0, 255)
    t.call(boot_keyboard, b, 40, m)
    t.call(boot_keyboard, b, 34, m)
    t.hex(b, 2, "ff00")
    t.call(boot_keyboard, b, 40, m)
    t.hex(b, 2, "0001")
    t.call(boot_keyboard, b, 40, m)
    t.hex(b, 0, config(kbd))
    for i, v in ((0, 8), (1, 1), (1, 4), (3, 1), (2, 8)):
        old = b.data[i]
        t.set(b, i, v)
        t.call(boot_keyboard, b, 34, m)
        t.call(boot_keyboard, b, 40, m)
        t.set(b, i, old)
    t.call(boot_keyboard, b, 34, m)
    STEPS.append(st)


# ====================================================================================
# Step 06
# ====================================================================================


def step06():
    st = Step("06", "hid_kbd", how="`same` compares an array's first bytes with a hex text; `out` is 9 bytes, "
              "each 165 (hex a5) at first. " + KEPT)
    t = st.s("test_examples_from_the_request")
    out = t.bytes("out", 9, 165)
    seven = t.bytes("seven", 7, 165)
    s = t.ints("s", 3, 0)
    t.watch(samed(out))
    t.call(request, 1, 0, out)
    t.call(request, 2, 5, out)
    t.call(request, 3, 255, out)
    t.call(request, 0, 1, out)
    t.call(request, 4, 1, out)
    t.call(request, 1, 256, out)
    t.call(request, 1, -1, out)
    t.call(request, 3, 1, seven, watch=[samed(seven)])
    t.call(request, 9, 999, seven, watch=[samed(seven)])
    t.call(request, 3, 999, seven, watch=[samed(seven)])
    t.watch(cells(s))
    t.call(lock_key, s, 1, 0x39, True)
    t.call(lamps, s, 1)
    t.call(lock_key, s, 1, 0x39, False)
    t.call(lock_key, s, 1, 0x39, True)
    t.call(lock_key, s, 1, 0x53, True)
    t.call(lock_key, s, 1, 0x39, True)
    t.call(lock_key, s, 1, 0x47, True)
    t.call(lamps, s, 1)
    t.call(lock_key, s, 1, 4, True)
    t.call(lock_key, s, 3, 0x39, True)
    t.call(lock_key, s, -1, 0x39, True)
    t.call(lamps, s, 3)
    t.set(s, 2, 8)
    t.call(lamps, s, 2)
    t.call(lock_key, s, 2, 0x39, False)
    t.call(lock_key, s, 2, 0x39, True)
    t.call(lamps, s, 2)
    s2 = [0]
    lock_key(s2, 0, 0x39, True)
    lock_key(s2, 0, 0x39, True)
    worked("06", "Caps pressed twice leaves 0", s2[0], 0)
    lock_key(s2, 0, 0x53, True)
    lock_key(s2, 0, 0x39, True)
    worked("06", "Num then Caps leaves 3", s2[0], 3)

    # ---- held out
    t = st.p("request_bytes")
    out = t.bytes("out", 12, 165)
    eight = t.bytes("eight", 8, 165)
    t.watch(samed(out))
    for pick in (1, 2, 3):
        for iface in (0, 1, 2, 9, 127, 128, 254, 255):
            t.call(request, pick, iface, out)
        t.call(request, pick, 77, eight, watch=[samed(eight)])
    t = st.p("request_refusals_in_their_order")
    out = t.bytes("out", 8, 165)
    seven = t.bytes("seven", 7, 165)
    none = t.bytes("none", 0, 165)
    t.watch(samed(out))
    for pick in (0, 4, -1, 5, 257, MAXI, MINI):
        for iface in (0, 255, -1, 256):
            t.call(request, pick, iface, out)
            t.call(request, pick, iface, seven, watch=[samed(seven)])
    for pick in (1, 2, 3):
        for iface in (-1, 256, 257, 512, MAXI, MINI):
            t.call(request, pick, iface, out)
            t.call(request, pick, iface, seven, watch=[samed(seven)])
        for iface in (0, 255):
            t.call(request, pick, iface, seven, watch=[samed(seven)])
            t.call(request, pick, iface, none, watch=[])
    t.call(request, 2, 3, out)

    t = st.p("every_lock_word_and_key")
    s = t.ints("s", 3, 555)
    t.watch(cells(s))
    for w in range(8):
        for usage in (0x53, 0x39, 0x47):
            t.set(s, 1, w)
            t.call(lock_key, s, 1, usage, True)
            t.call(lamps, s, 1)
            t.set(s, 1, w)
            t.call(lock_key, s, 1, usage, False)
    t = st.p("lock_words_that_are_not_locks")
    s = t.ints("s", 2, 0)
    t.watch(cells(s))
    for w in (8, -1, 9, 15, 16, 255, MAXI, MINI, -8):
        for usage in (0x53, 0x39, 0x47, 0x04):
            t.set(s, 0, w)
            t.call(lamps, s, 0)
            t.call(lock_key, s, 0, usage, False)
            t.call(lock_key, s, 0, usage, True)
            t.call(lamps, s, 0)
    t = st.p("keys_that_are_not_lock_keys")
    s = t.ints("s", 2, 5)
    t.watch(cells(s))
    for usage in (0, 1, 0x52, 0x54, 0x38, 0x3A, 0x46, 0x48, 0x153, 0x139, 0x147, -0x39, -1, 255, 256, 1, 2, 4,
                  MAXI, MINI):
        t.call(lock_key, s, 1, usage, True)
        t.call(lock_key, s, 1, usage, False)
    t = st.p("lock_places")
    s = t.ints("s", 3, 4)
    none = t.ints("none", 0, 0)
    t.watch(cells(s))
    for at in (-1, 3, 4, MAXI, MINI, 2, 0):
        for usage, press in ((0x39, True), (0x39, False), (0x04, True)):
            t.call(lock_key, s, at, usage, press)
        t.call(lamps, s, at)
    t.call(lock_key, none, 0, 0x39, True, watch=[])
    t.call(lock_key, none, 0, 0x04, False, watch=[])
    t.call(lamps, none, 0, watch=[])
    t.call(lamps, none, -1, watch=[])
    STEPS.append(st)


# ====================================================================================
# Step 07
# ====================================================================================


def step07():
    st = Step("07", "hid_kbd", how="`hex` writes bytes into an array. " + KEPT)
    t = st.s("test_examples_from_the_request")
    s = t.ints("s", 11, 7)
    rep = t.bytes("rep", 10)
    for v in (4, 255, 223, 232, 3, 0, 1, 224, 231, 256, -1):
        t.call(is_key, v)
    for i, v in enumerate((0, 4, 5, 4, 300, -2)):
        t.set(s, 2 + i, v)
    for at, v in ((2, 4), (2, 300), (2, -2), (2, 0), (2, 7), (1, 7), (3, 0), (5, 7), (6, 7), (-1, 7)):
        t.call(among, s, at, v)
    t.hex(rep, 0, "0200040500000000" + "0101")
    for n in (8, 10, 7, 0, -1, 11):
        t.call(report_kind, rep, n)
    t.set(rep, 7, 1)
    t.call(report_kind, rep, 8)
    t.call(report_kind, rep, 7)
    t.hex(rep, 0, "01010400000000ff")
    t.call(report_kind, rep, 8)
    t.set(rep, 2, 1)
    t.call(report_kind, rep, 9)
    t.call(kbd_forget, s, 3, watch=[cells(s)])
    t.call(kbd_forget, s, -1, watch=[cells(s, 0, 2)])
    t.call(kbd_forget, s, 1, watch=[cells(s)])
    t.call(short_at)
    t.call(rollover_at)

    # ---- held out
    t = st.p("is_key_every_value")
    for v in (4, 5, 100, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 254, 255, 256, 257, 3, 2, 1, 0,
              -1, -4, -224, 480, 260, 1000, MAXI, MINI):
        t.call(is_key, v)
    t.raw("var k = 0;", "var v = 0 - 300;", "while v < 600 {", "if hid_kbd.is_key(v) {", "k = k + 1;", "}",
          "v = v + 1;", "}")
    t.check("k == %d" % sum(1 for v in range(-300, 600) if is_key(v)))

    t = st.p("among_six")
    s = t.ints("s", 9, 0)
    six = t.ints("six", 6, 9)
    five = t.ints("five", 5, 9)
    none = t.ints("none", 0, 9)
    for i, v in enumerate((11, 12, 13, 14, 15, 16, 17, 18, 19)):
        t.set(s, i, v)
    for at in (0, 1, 2, 3):
        for v in (10, 11, 12, 16, 17, 18, 19, 20, 0):
            t.call(among, s, at, v)
    for at in (4, 5, 8, 9, -1, -6, MAXI, MINI):
        for v in (15, 19, 0):
            t.call(among, s, at, v)
    t.set(s, 3, 0)
    t.set(s, 5, -7)
    t.set(s, 6, MAXI)
    t.set(s, 7, MINI)
    t.set(s, 8, 300)
    for v in (0, -7, MAXI, MINI, 300, 1, 44, 256):
        t.call(among, s, 3, v)
        t.call(among, s, 2, v)
    for v in (9, 0):
        t.call(among, six, 0, v)
        t.call(among, six, 1, v)
        t.call(among, five, 0, v)
        t.call(among, none, 0, v)
        t.call(among, five, -1, v)
    t.set(six, 5, 4)
    t.call(among, six, 0, 4)
    t.set(six, 0, 5)
    t.call(among, six, 0, 5)
    t.call(among, six, 0, 9)
    t.call(among, six, 0, 6)

    t = st.p("report_kind_judges")
    rep = t.bytes("rep", 16, 0)
    eight = t.bytes("eight", 8, 0)
    seven = t.bytes("seven", 7, 1)
    none = t.bytes("none", 0, 0)
    for n in (8, 9, 16, 17, 7, 1, 0, -1, MAXI, MINI):
        t.call(report_kind, rep, n)
    for i in range(16):
        t.set(rep, i, 1)
        for n in (16, 8, 7, 9):
            t.call(report_kind, rep, n)
        t.set(rep, i, 0)
    t.hex(rep, 0, "ffff02030405e0ff" + "0101")
    t.call(report_kind, rep, 8)
    t.call(report_kind, rep, 10)
    t.hex(rep, 0, "0101020304050601")
    t.call(report_kind, rep, 8)
    t.call(report_kind, rep, 7)
    t.hex(rep, 0, "0000010101010101")
    t.call(report_kind, rep, 16)
    t.hex(rep, 0, "0101000000000000")
    t.call(report_kind, rep, 16)
    for n in (8, 9, 7, 0, -1):
        t.call(report_kind, eight, n)
    t.set(eight, 7, 1)
    t.call(report_kind, eight, 8)
    for n in (7, 8, 6, 0, -1):
        t.call(report_kind, seven, n)
    for n in (0, 1, -1):
        t.call(report_kind, none, n)

    t = st.p("forget_nine_words")
    s = t.ints("s", 13, 0)
    nine = t.ints("nine", 9, MINI)
    eight = t.ints("eight", 8, 6)
    none = t.ints("none", 0, 6)
    for i in range(13):
        t.set(s, i, (i + 1) * 1000003 if i % 3 else -(i + 5))
    t.watch(cells(s))
    for at in (-1, 5, 6, 13, MAXI, MINI, 4):
        t.call(kbd_forget, s, at)
    for i in (0, 12, 4, 11, 12):
        t.set(s, i, 99)
    t.call(kbd_forget, s, 0)
    t.call(kbd_forget, s, 3)
    t.call(kbd_forget, nine, 1, watch=[cells(nine)])
    t.call(kbd_forget, nine, 0, watch=[cells(nine)])
    t.call(kbd_forget, eight, 0, watch=[cells(eight)])
    t.call(kbd_forget, none, 0, watch=[])
    t.call(short_at)
    t.call(rollover_at)
    STEPS.append(st)


# ====================================================================================
# Step 08
# ====================================================================================


def events(s, ev_at, c, upto=None):
    """`s[20] == 481 && s[21] == 260 && s[22] == 555`: the events and the word after them."""
    def w():
        n = c() if callable(c) else c
        h = n + 1 if upto is None else upto
        return " && ".join("%s[%d] == %s" % (s.name, ev_at + i, ci(s.data[ev_at + i])) for i in range(h)
                           if ev_at + i < len(s.data))
    return w


def step08():
    st = Step("08", "hid_kbd", how="`hex` writes bytes into an array. The state is at `s[0]` and the events "
              "at `s[9]`; every word after the state is 555 at first. A line says the events, the word "
              "after the last one (not written: it keeps what it held), and words of the state.")
    t = st.s("test_examples_from_the_request")
    s = t.ints("s", 29, 555)
    rep = t.bytes("rep", 8)
    t.raw("hid_kbd.forget(s, 0);")
    kbd_forget(s.data, 0)

    def one(t, s, rep, text, n=8, at=0, ev_at=9, state=3, more=()):
        t.hex(rep, 0, text)
        c = feed(list(s.data), at, rep.data, n, ev_at)
        t.call(feed, s, at, rep, n, ev_at,
               also=[events(s, ev_at, max(c, 0)), cells(s, at, at + state)] + list(more))

    one(t, s, rep, "0200040000000000")
    one(t, s, rep, "0000050000000000")
    w1 = [0] * 29
    worked("08", "02 00 04 .. from a state all 0 gives 2 events", feed(w1, 0, [2, 0, 4, 0, 0, 0, 0, 0], 8, 9), 2)
    worked("08", "the two events are 481 then 260", w1[9:11], [481, 260])
    worked("08", "then 00 00 05 .. gives 3 events", feed(w1, 0, [0, 0, 5, 0, 0, 0, 0, 0], 8, 9), 3)
    worked("08", "the three events are 4, 225, 261", w1[9:12], [4, 225, 261])
    one(t, s, rep, "1100050607000000")
    one(t, s, rep, "1000070506000000")
    one(t, s, rep, "0100060000000700")
    one(t, s, rep, "0000080800e00203", state=7)
    one(t, s, rep, "2200010101010101", more=[cells(s, 7, 9)])
    one(t, s, rep, "2200090000000000", n=7, more=[cells(s, 7, 9)])
    one(t, s, rep, "0000000000000000", more=[cells(s, 7, 9)])
    t.call(feed, s, 0, rep, 9, 9)
    t.call(feed, s, 0, rep, 8, 8)
    t.call(feed, s, 0, rep, 8, 10)
    t.call(feed, s, 1, rep, 8, 9)
    t.call(feed, s, 21, rep, 8, 0)
    t.call(feed, s, 20, rep, 8, 0, also=[cells(s, 0, 1)])

    # ---- held out
    def scene(name, note, size=40, at=3, ev_at=15, replen=8):
        t = st.p(name, note)
        s = t.ints("s", size, 555)
        rep = t.bytes("rep", replen, 0)
        t.fill(s, at, at + 9, 0)
        t.watch(mixed(s))
        return t, s, rep

    def go(t, s, rep, text, n=8, at=3, ev_at=15):
        t.hex(rep, 0, text)
        c = feed(list(s.data), at, rep.data, n, ev_at)
        t.call(feed, s, at, rep, n, ev_at, also=[events(s, ev_at, max(c, 0), max(c, 0))])

    t, s, rep = scene("keys_pressed_and_released", "the state at s[3], the events at s[15]")
    for text in ("0000040000000000", "0000040500000000", "0000050400000000", "0000000000000504", "0000060000000500",
                 "0000070809000a0b", "00000c0d0e0f1011", "0000110e0c0d0f10", "0000000000000000",
                 "0000ff0000dfe804", "0000040404040404", "0000050505040404", "0000000000000000",
                 "0000040500040006", "0000060000000000", "0000000000000000"):
        go(t, s, rep, text)

    t, s, rep = scene("modifiers", "releases of modifiers come before their presses, bit 0 first")
    for text in ("0100000000000000", "0300000000000000", "0200000000000000", "ff00000000000000",
                 "0000000000000000", "0f00000000000000", "f000000000000000", "aa00000000000000",
                 "5500000000000000", "8000000000000000", "4100040000000000", "1400040500000000",
                 "0000000000000000"):
        go(t, s, rep, text)

    t, s, rep = scene("twenty_events", "six releases, four and four modifiers, six presses")
    go(t, s, rep, "0f00040506070809")
    go(t, s, rep, "f0000a0b0c0d0e0f")
    go(t, s, rep, "0fff0f0e0d0c0b0a")
    go(t, s, rep, "f0aa646362616059")
    go(t, s, rep, "0000000000000000")

    t, s, rep = scene("values_that_are_not_keys", "0, 2, 3 and 224 to 231 make no event, and are kept in the state")
    for text in ("0000020300e0e7e1", "000003020000e004", "0000e80200030000", "0000e7e6e5e4e3e2", "0000e1e00302df03",
                 "0000000000000000", "0055020202030303", "0000030303020202", "0000000000000000"):
        go(t, s, rep, text)

    t, s, rep = scene("report_bytes_not_read", "byte 1, and bytes from 8 on", replen=12)
    t.hex(rep, 8, "01010401")
    for text in ("00ff040000000000", "0001040000000000", "0001000000000000", "0101000000000000"):
        go(t, s, rep, text)
        go(t, s, rep, text, n=12)
        go(t, s, rep, text, n=9)

    t, s, rep = scene("short_reports_are_counted", None)
    go(t, s, rep, "0200040000000000")
    for n in (7, 0, 1, 6):
        go(t, s, rep, "0100050101010101", n=n)
    go(t, s, rep, "0200040000000000")
    for start in (CAP - 2, CAP - 1, CAP, CAP + 1, MAXI, -1, -5, MINI, 12):
        t.set(s, 10, start)
        go(t, s, rep, "0100050000000000", n=7)
        go(t, s, rep, "0100050000000000", n=3)

    t, s, rep = scene("rollover_reports_are_counted", "the whole report is ignored, its modifiers too")
    go(t, s, rep, "0200040000000000")
    for text in ("0100010101010101", "0000010000000000", "ff00040500000001", "0000000001000000", "0100040105000000"):
        go(t, s, rep, text)
    go(t, s, rep, "0200040500000000")
    for start in (CAP - 2, CAP - 1, CAP, CAP + 1, MAXI, -1, MINI, 12):
        t.set(s, 11, start)
        go(t, s, rep, "0000010101010101")
        go(t, s, rep, "0000000000000100")
    t.note("a short report is judged short before it is judged rollover")
    go(t, s, rep, "0000010101010101", n=7)

    t, s, rep = scene("state_words_that_are_not_bytes", "a word of the old seven outside 0 to 255 is read as 0")
    for mods, keys, text in ((256, [4, 5, 6, 7, 8, 9], "0300040000000000"),
                             (-1, [0] * 6, "8100000000000000"),
                             (MAXI, [300, -4, 4, 256, 255, 260], "0000040000000000"),
                             (MINI, [MINI, MAXI, 1000, -255, 5, 5], "0000000000000000"),
                             (255, [256, 4, 4, 261, 0, 0], "ff00050000000000"),
                             (3, [1, 1, 1, 1, 1, 1], "0300010000000000"),
                             (3, [1, 4, 1, 5, 1, 1], "0100040000000000"),
                             (511, [516, 0, 0, 0, 0, 0], "0000000000000000")):
        t.set(s, 3, mods)
        for i, k in enumerate(keys):
            t.set(s, 4 + i, k)
        go(t, s, rep, text)

    t = st.p("refusals_in_their_order", "the state before the events before the report")
    s = t.ints("s", 40, 0)
    rep = t.bytes("rep", 8, 0)
    seven = t.bytes("seven", 7, 0)
    none = t.bytes("none", 0, 0)
    small = t.ints("small", 28, 0)
    least = t.ints("least", 29, 0)
    tiny = t.ints("tiny", 8, 0)
    t.hex(rep, 0, "0200040000000000")
    t.watch(mixed(s))
    for at, ev_at in ((-1, 15), (32, 0), (33, 0), (40, 0), (MAXI, 0), (MINI, 0), (-1, -1), (32, 12), (-1, 21),
                      (0, -1), (0, 21), (0, 22), (0, MAXI), (0, MINI),
                      (0, 0), (0, 8), (0, 1), (5, 5), (20, 1), (20, 2), (20, 19), (20, 20), (20, 28),
                      (19, 0), (10, 0), (11, 0), (9, 0), (25, 6), (31, 12), (31, 11), (31, 20)):
        for r, n in ((rep, 8), (rep, 9), (rep, -1), (seven, 7)):
            t.call(feed, s, at, r, n, ev_at)
    for r, n in ((rep, 9), (rep, -1), (rep, MAXI), (rep, MINI), (seven, 8), (none, 1), (none, -1)):
        t.call(feed, s, 0, r, n, 20)
        t.call(feed, s, 20, r, n, 0)
    t.note("the events may come before the state, and just after it")
    t.call(feed, s, 20, rep, 8, 0, also=[events(s, 0, 2, 3)])
    t.call(feed, s, 0, rep, 8, 9, also=[events(s, 9, 2, 3)])
    t.call(feed, s, 0, none, 0, 9)
    t.call(feed, s, 0, seven, 7, 9)
    t.call(feed, s, 31, seven, 7, 11)
    t.watch(mixed(small))
    for at, ev_at in ((0, 9), (0, 8), (19, 0), (9, 0), (8, 0), (0, 0), (20, 0)):
        t.call(feed, small, at, rep, 8, ev_at)
        t.call(feed, small, at, rep, 9, ev_at)
    t.watch(mixed(least))
    t.call(feed, least, 0, rep, 8, 9)
    t.call(feed, least, 20, rep, 8, 0)
    t.call(feed, least, 20, rep, 9, 0)
    t.call(feed, tiny, 0, rep, 8, 0, watch=[mixed(tiny)])
    t.call(feed, tiny, 0, rep, 9, 9, watch=[mixed(tiny)])
    STEPS.append(st)


# ====================================================================================
# Step 09
# ====================================================================================


def place_sum_lines(t, layout, name="sum"):
    """A loop over every usage -20 to 279 and every column -1 to 3 of one layout."""
    t.raw("var %s = 0;" % name, "var u%s = 0 - 20;" % name, "while u%s < 280 {" % name,
          "var c%s = 0 - 1;" % name, "while c%s <= 3 {" % name,
          "%s = (%s * 31 + keymap.place(%s, u%s, c%s) + 1) %% 1000000007;" % (name, name, ci(layout), name, name),
          "c%s = c%s + 1;" % (name, name), "}", "u%s = u%s + 1;" % (name, name), "}")
    h = 0
    for u in range(-20, 280):
        for c in range(-1, 4):
            h = (h * 31 + place(layout, u, c) + 1) % 1000000007
    t.check("%s == %d" % (name, h))


def step09():
    st = Step("09", "keymap")
    t = st.s("test_examples_from_the_request")
    for layout, usage, col in ((1, 4, 0), (1, 4, 1), (1, 4, 2), (1, 0x1F, 1), (1, 0x27, 0), (1, 0x28, 0),
                               (1, 0x64, 1), (1, 4, 3), (1, 0x1D, 0), (1, 0x1D, 1), (1, 0x1E, 0), (1, 0x26, 0),
                               (1, 0x2C, 0), (1, 0x2C, 1), (1, 0x2C, 2), (1, 0x32, 0), (1, 0x32, 1), (1, 0x64, 0),
                               (1, 0x39, 0), (1, 0x65, 0), (1, 3, 0), (1, -1, 0), (1, 4, -1), (0, 4, 0), (3, 4, 0)):
        t.call(place, layout, usage, col)
    for u in list(range(0x1E, 0x28)) + US_RUN_KEYS:
        t.check("keymap.place(1, %d, 0) == %d && keymap.place(1, %d, 1) == %d" % (u, place(1, u, 0), u, place(1, u, 1)))
    for (a, want) in (((1, 4, 0), 97), ((1, 4, 1), 65), ((1, 4, 2), 0), ((1, 0x1F, 1), 64), ((1, 0x27, 0), 48),
                      ((1, 0x28, 0), 0), ((1, 0x64, 1), 124), ((2, 4, 0), 0), ((1, 4, 3), 0),
                      ((1, 0x31, 0), 92), ((1, 0x31, 1), 124), ((1, 0x33, 0), 59), ((1, 0x33, 1), 58),
                      ((1, 0x38, 0), 47), ((1, 0x38, 1), 63)):
        worked("09", "place(%d, %d, %d) is %d" % (a + (want,)), place(*a), want)
    worked("09", "the ten Shift characters ! @ # $ % ^ & * ( ) are the numbers under them",
           US_DIGIT_SHIFT, [ord(c) for c in "!@#$%^&*()"])
    worked("09", "the eleven plain characters are the numbers under them", US_RUN_PLAIN, [ord(c) for c in "-=[]\\;'`,./"])
    worked("09", "the eleven Shift characters are the numbers under them", US_RUN_SHIFT, [ord(c) for c in '_+{}|:"~<>?'])

    # ---- held out
    t = st.p("every_usage_of_the_us_layout")
    for u in range(-1, 104):
        t.check("keymap.place(1, %s, 0) == %d && keymap.place(1, %s, 1) == %d && keymap.place(1, %s, 2) == 0"
                % (ci(u), place(1, u, 0), ci(u), place(1, u, 1), ci(u)))
    t = st.p("columns_and_usages_that_do_not_exist")
    for col in (-1, 3, 4, 255, MAXI, MINI):
        for u in (4, 0x1E, 0x2C, 0x31, 0x64):
            t.call(place, 1, u, col)
    for u in (0, 3, 101, 102, 228, 256, 260, 0x104, -4, -97, MAXI, MINI):
        for col in (0, 1, 2):
            t.call(place, 1, u, col)
    t = st.p("layouts_that_do_not_exist", "layout 2 is not asked: a later step adds it")
    for layout in (0, 3, 4, -1, 257, MAXI, MINI):
        for u, col in ((4, 0), (4, 1), (0x1E, 1), (0x2C, 0), (0x64, 0), (0x33, 2), (0, 0)):
            t.call(place, layout, u, col)
    t = st.p("the_whole_us_layout_and_around_it")
    place_sum_lines(t, 1)
    t = st.p("other_layouts_hold_nothing")
    for layout in (0, 3, -1):
        place_sum_lines(t, layout, "s%d" % (layout + 1))
    STEPS.append(st)


# ====================================================================================
# Step 10
# ====================================================================================


def step10():
    st = Step("10", "keymap", how="`same` compares an array's first bytes with a hex text; `out` is 5 bytes, "
              "each 165 (hex a5) at first. " + KEPT)
    t = st.s("test_examples_from_the_request")
    out = t.bytes("out", 5, 165)
    three = t.bytes("three", 3, 165)
    for u in (0x28, 0x58, 0x29, 0x2A, 0x2B, 0x27, 0x2C, 0x57, 0x59, 0, -1, 0x128):
        t.call(fixed, u)
    t.watch(samed(out))
    for u in (0x52, 0x51, 0x4F, 0x50):
        t.call(sequence, u, out)
    t.call(sequence, 0x53, out)
    t.call(sequence, 0x48, out)
    t.call(sequence, 0x28, out)
    for u in (0x4A, 0x49, 0x4C, 0x4D, 0x4B, 0x4E):
        t.call(sequence, u, out)
    t.call(sequence, 0x52, out)
    t.call(sequence, -1, out)
    t.call(sequence, 0x52, three, watch=[samed(three)])
    t.call(sequence, 0x4A, three, watch=[samed(three)])
    t.call(sequence, 4, three, watch=[samed(three)])

    # ---- held out
    t = st.p("fixed_keys")
    for u in (40, 41, 42, 43, 88, 39, 44, 87, 89, 13, 27, 127, 9, 0, 1, -40, -1, 296, 297, 344, 0x4C, 0x63, 0x2A + 256,
              MAXI, MINI):
        t.call(fixed, u)
    t.raw("var k = 0;", "var sum = 0;", "var u = 0 - 300;", "while u < 700 {", "if keymap.fixed(u) != 0 {",
          "k = k + 1;", "sum = sum + u * keymap.fixed(u);", "}", "u = u + 1;", "}")
    t.check("k == 5", "sum == %d" % sum(u * fixed(u) for u in range(-300, 700)))
    t = st.p("sequence_keys")
    out = t.bytes("out", 6, 165)
    four = t.bytes("four", 4, 165)
    t.watch(samed(out))
    for u in range(0x46, 0x56):
        t.call(sequence, u, out)
        t.hex(out, 0, "a5a5a5a5")
    for u in (0x52, 0x4E, 0x50, 0x49):
        t.call(sequence, u, four, watch=[samed(four)])
    for u in (0, -1, 65, 27, 91, 0x152, 0x14A, -0x52, MAXI, MINI, 0x28, 0x59, 0x61):
        t.call(sequence, u, out)
    t.note("a key of 3 bytes after a key of 4 leaves the fourth byte as it was")
    t.call(sequence, 0x4E, out)
    t.call(sequence, 0x51, out)
    t = st.p("sequence_needs_four_bytes")
    three = t.bytes("three", 3, 165)
    two = t.bytes("two", 2, 165)
    none = t.bytes("none", 0, 165)
    for u in (0x52, 0x51, 0x4F, 0x50, 0x4A, 0x4E, 0x04, 0, -1, MAXI):
        t.call(sequence, u, three, watch=[samed(three)])
        t.call(sequence, u, two, watch=[samed(two)])
        t.call(sequence, u, none)
    t = st.p("every_other_usage_is_no_sequence")
    out = t.bytes("out", 4, 165)
    t.raw("var k = 0;", "var sum = 0;", "var u = 0 - 300;", "while u < 700 {", "let n = keymap.sequence(u, out);",
          "if n != 0 {", "k = k + 1;", "sum = sum + u * n + int_of(out[2]);", "}", "u = u + 1;", "}")
    tot = 0
    o4 = [0] * 4
    for u in range(-300, 700):
        n = sequence(u, o4)
        if n:
            tot += u * n + o4[2]
    t.check("k == 10", "sum == %d" % tot)
    STEPS.append(st)


# ====================================================================================
# Step 11
# ====================================================================================


def step11():
    st = Step("11", "keymap")
    t = st.s("test_examples_from_the_request")
    for u in range(0x53, 0x65):
        t.check("keymap.keypad_char(%d, true) == %d && keymap.keypad_char(%d, false) == %d && keymap.keypad_key(%d) == %d"
                % (u, keypad_char(u, True), u, keypad_char(u, False), u, keypad_key(u)))
    for u in (0, -1, 0x4D, 0x2D, 0x38):
        t.call(keypad_char, u, True)
        t.call(keypad_key, u)

    # ---- held out
    t = st.p("keypad_char_every_key")
    for u in list(range(0x50, 0x68)) + [0, 1, -1, -0x54, 0x154, 0x159, 47, 42, 45, 43, 48, 49, 57, 46, 0x1E, 0x27,
                                         0x37, 0x38, MAXI, MINI]:
        t.call(keypad_char, u, True)
        t.call(keypad_char, u, False)
    t.raw("var k = 0;", "var sum = 0;", "var u = 0 - 300;", "while u < 700 {",
          "sum = sum + u * (keymap.keypad_char(u, true) + 2 * keymap.keypad_char(u, false));",
          "if keymap.keypad_char(u, true) != 0 {", "k = k + 1;", "}",
          "if keymap.keypad_char(u, false) != 0 {", "k = k + 100;", "}", "u = u + 1;", "}")
    t.check("k == 415", "sum == %d" % sum(u * (keypad_char(u, True) + 2 * keypad_char(u, False)) for u in range(-300, 700)))
    t = st.p("keypad_key_every_key")
    for u in list(range(0x50, 0x68)) + [0, 1, -1, -0x59, 0x159, 0x163, 0x49, 0x4A, 0x4D, 0x52, 73, 82, MAXI, MINI]:
        t.call(keypad_key, u)
    t.raw("var k = 0;", "var sum = 0;", "var u = 0 - 300;", "while u < 700 {",
          "sum = sum + u * keymap.keypad_key(u);", "if keymap.keypad_key(u) != 0 {", "k = k + 1;", "}",
          "u = u + 1;", "}")
    t.check("k == 10", "sum == %d" % sum(u * keypad_key(u) for u in range(-300, 700)))
    STEPS.append(st)


# ====================================================================================
# Step 12
# ====================================================================================


def step12():
    st = Step("12", "keymap")
    t = st.s("test_examples_from_the_request")
    for usage, mods, locks in ((4, 0, 0), (4, 2, 0), (4, 32, 0), (4, 34, 0), (4, 64, 0), (4, 66, 0), (4, 0, 2),
                               (4, 2, 2), (4, 32, 3), (4, 64, 2), (4, 1, 0), (4, 4, 0), (4, 136, 0), (4, 157, 5),
                               (0x1E, 0, 0), (0x1E, 2, 0), (0x1E, 0, 2), (0x1E, 2, 2), (0x34, 32, 6),
                               (0x2C, 2, 2), (4, 256, 0), (4, -1, 0), (4, 2, 8), (4, 0, 10), (4, 0, -2),
                               (0x28, 0, 0), (0, 0, 0), (0x65, 2, 0), (-4, 0, 0)):
        t.call(row_char, usage, mods, locks, 1)
    t.call(row_char, 4, 0, 0, 0)
    t.call(row_char, 4, 2, 2, 3)
    for c in (97, 65, 99, 122, 91, 64, 95, 32, 96, 49, 123, 127, 0, 63, 128, -1, 31, 33):
        t.call(ctrl, c)
    for c, want in ((97, 1), (65, 1), (99, 3), (122, 26), (91, 27), (64, 0)):
        worked("12", "ctrl(%d) is %d" % (c, want), ctrl(c), want)

    # ---- held out
    t = st.p("shift_altgr_and_the_other_modifiers")
    for mods in (0, 1, 2, 4, 8, 16, 32, 64, 128, 3, 34, 66, 96, 98, 0x9D, 0xBF, 0xDD, 0xFF, 0x22 + 0x8D):
        for usage in (0x04, 0x1D, 0x1F, 0x2C, 0x31, 0x36):
            t.call(row_char, usage, mods, 0, 1)
    t = st.p("caps_exchanges_plain_and_shift_of_letters_only")
    for locks in (0, 1, 2, 3, 4, 5, 6, 7):
        for mods in (0, 2, 32, 64, 66, 1, 0x9D):
            for usage in (0x04, 0x10, 0x1D, 0x1E, 0x27, 0x2C, 0x2F, 0x33, 0x64):
                t.call(row_char, usage, mods, locks, 1)
    t = st.p("mods_and_locks_outside_their_range_are_0")
    for mods in (256, 257, 258, 290, 320, 512 + 2, -1, -2, -64, MAXI, MINI, 255):
        for locks in (0, 2):
            for usage in (0x04, 0x1E):
                t.call(row_char, usage, mods, locks, 1)
    for locks in (8, 9, 10, 16 + 2, -1, -2, 258, MAXI, MINI, 7):
        for mods in (0, 2, 64):
            for usage in (0x04, 0x1E):
                t.call(row_char, usage, mods, locks, 1)
    t.call(row_char, 4, 258, 10, 1)
    t = st.p("usages_and_layouts_that_do_not_exist", "layout 2 is not asked: a later step adds it")
    for usage in (0, 3, 0x28, 0x39, 0x52, 0x65, 0xE1, 256 + 4, -4, MAXI, MINI):
        for mods, locks in ((0, 0), (2, 0), (0, 2), (64, 2)):
            t.call(row_char, usage, mods, locks, 1)
    for layout in (0, 3, -1, 257, MAXI, MINI):
        for usage, mods, locks in ((4, 0, 0), (4, 2, 0), (4, 0, 2), (0x1E, 2, 2), (0x2C, 0, 0)):
            t.call(row_char, usage, mods, locks, layout)
    t = st.p("every_usage_every_modifier_byte_every_lock")
    t.raw("var sum = 0;", "var u = 0 - 5;", "while u < 110 {", "var mods = 0 - 2;", "while mods < 260 {",
          "var locks = 0 - 1;", "while locks < 10 {",
          "sum = (sum * 31 + keymap.row_char(u, mods, locks, 1)) % 1000000007;",
          "locks = locks + 1;", "}", "mods = mods + 1;", "}", "u = u + 1;", "}")
    h = 0
    for u in range(-5, 110):
        for mods in range(-2, 260):
            for locks in range(-1, 10):
                h = (h * 31 + row_char(u, mods, locks, 1)) % 1000000007
    t.check("sum == %d" % h)
    t = st.p("ctrl_every_character")
    for c in list(range(28, 36)) + list(range(60, 68)) + list(range(88, 100)) + list(range(119, 131)) + [
            0, 1, 26, 27, 48, 57, -1, -65, -97, 160, 193, 225, 255, 256, 256 + 65, 256 + 97, 288, MAXI, MINI]:
        t.call(ctrl, c)
    t.raw("var k = 0;", "var sum = 0;", "var c = 0 - 300;", "while c < 700 {", "let x = keymap.ctrl(c);",
          "if x >= 0 {", "k = k + 1;", "sum = sum + c * (x + 1);", "}", "c = c + 1;", "}")
    t.check("k == 59", "sum == %d" % sum(c * (ctrl(c) + 1) for c in range(-300, 700) if ctrl(c) >= 0))
    assert sum(1 for c in range(-300, 700) if ctrl(c) >= 0) == 59
    STEPS.append(st)


# ====================================================================================
# Step 13
# ====================================================================================


def key_sum(layout, usages, modses, lockses, modes, out):
    h = 0
    for u in usages:
        for mods in modses:
            for locks in lockses:
                for mode in modes:
                    n = key_bytes(u, mods, locks, layout, mode, out)
                    h = (h * 31 + n + 1) % 1000000007
                    h = (h * 31 + out[0] + 256 * out[1] + 65536 * out[2] + 16777216 * out[3]) % 1000000007
    return h


def key_sum_lines(t, layout, ulo, uhi, mlo, mhi, llo, lhi):
    out = t.bytes("o4", 4, 165)
    t.raw("var sum = 0;", "var u = %s;" % ci(ulo), "while u < %d {" % uhi, "var mods = %s;" % ci(mlo),
          "while mods < %d {" % mhi, "var locks = %s;" % ci(llo), "while locks < %d {" % lhi,
          "var mode = 0 - 1;", "while mode < 3 {",
          "let n = keymap.key_bytes(u, mods, locks, %d, mode, o4);" % layout,
          "sum = (sum * 31 + n + 1) % 1000000007;",
          "sum = (sum * 31 + int_of(o4[0]) + 256 * int_of(o4[1]) + 65536 * int_of(o4[2]) + 16777216 * int_of(o4[3])) % 1000000007;",
          "mode = mode + 1;", "}", "locks = locks + 1;", "}", "mods = mods + 1;", "}", "u = u + 1;", "}")
    t.check("sum == %d" % key_sum(layout, range(ulo, uhi), range(mlo, mhi), range(llo, lhi), range(-1, 3), out.data))
    return out


def step13():
    st = Step("13", "keymap", how="`same` compares an array's first bytes with a hex text; `out` is 5 bytes, "
              "each 165 (hex a5) at first. " + KEPT)
    t = st.s("test_examples_from_the_request")
    out = t.bytes("out", 5, 165)
    three = t.bytes("three", 3, 165)
    t.watch(samed(out))
    for usage, mods, locks, mode in ((4, 0, 0, 0), (4, 2, 0, 0), (4, 1, 0, 0), (0x52, 0, 0, 0), (0x52, 0, 0, 1),
                                     (0x28, 0x13, 7, 1), (0x2A, 0, 0, 0), (0x4C, 1, 0, 1),
                                     (0x50, 16, 2, 1), (0x59, 0, 1, 0), (0x59, 0, 0, 0), (0x59, 0, 2, 1),
                                     (0x5D, 0, 0, 1), (0x54, 1, 0, 0), (0x62, 0, 6, 1),
                                     (0x63, 2, 3, 1), (0x2C, 16, 0, 0), (0x1E, 1, 0, 0), (0x1F, 3, 0, 0),
                                     (0x2F, 1, 0, 0), (0x2F, 0x33, 2, 0), (4, 17, 2, 0), (4, 0, 2, 0),
                                     (4, 64, 0, 0), (4, 300, 9, 0), (0x3A, 0, 0, 1)):
        t.call(key_bytes, usage, mods, locks, 1, mode, out)
    t.call(key_bytes, 4, 0, 0, 1, 0, three, watch=[samed(three)])
    t.call(key_bytes, 0x3A, 0, 0, 1, 0, three, watch=[samed(three)])
    o4 = [0] * 4
    worked("13", "usage 4 gives one byte 97", (key_bytes(4, 0, 0, 1, 0, o4), o4[0]), (1, 97))
    worked("13", "with mods 2, 65", (key_bytes(4, 2, 0, 1, 0, o4), o4[0]), (1, 65))
    worked("13", "with mods 1, the byte 1", (key_bytes(4, 1, 0, 1, 0, o4), o4[0]), (1, 1))
    worked("13", "usage 0x52 gives 0 bytes", key_bytes(0x52, 0, 0, 1, 0, o4), 0)
    worked("13", "and in mode 1 the three bytes 27, 91, 65", (key_bytes(0x52, 0, 0, 1, 1, o4), o4[:3]), (3, [27, 91, 65]))

    # ---- held out
    def group(name, note, cases, layout=1):
        t = st.p(name, note)
        out = t.bytes("out", 6, 165)
        t.watch(samed(out))
        for usage, mods, locks, mode in cases:
            t.call(key_bytes, usage, mods, locks, layout, mode, out)
        return t, out

    group("fixed_keys_whatever_else", "the modifiers, the locks and the mode change nothing",
          [(u, mods, locks, mode) for u in (0x28, 0x58, 0x29, 0x2A, 0x2B)
           for mods, locks, mode in ((0, 0, 0), (1, 0, 0), (16, 7, 1), (0xFF, 2, 2), (2, 1, -1), (64, 0, 1), (999, 99, 9))])
    t, out = group("fixed_keys_in_any_layout", None, [])
    for layout in (0, 3, -1, MAXI):
        for u in (0x28, 0x58, 0x29, 0x2A, 0x2B, 0x52, 0x54, 0x59, 0x04):
            t.call(key_bytes, u, 0, 1, layout, 1, out)
    group("sequence_keys_by_the_mode", "mode 1 writes them; every other mode is mode 0",
          [(u, mods, locks, mode) for u in range(0x48, 0x54)
           for mods, locks, mode in ((0, 0, 1), (0, 0, 0), (0x11, 3, 1), (2, 0, 2), (0, 0, -1), (64, 0, 1), (0, 1, MAXI),
                                     (0, 0, MINI), (0, 0, 257))])
    group("the_keypad", "Num is bit 0 of the locks",
          [(u, mods, locks, mode) for u in range(0x53, 0x66)
           for mods, locks, mode in ((0, 0, 0), (0, 0, 1), (0, 1, 0), (0, 1, 1), (0x13, 6, 1), (0x13, 7, 1), (2, 3, 0),
                                     (0, 8, 1), (0, 9, 1), (0, -1, 1), (64, 5, 2), (1, 4, 0))])
    group("rows_of_the_layout", "Shift, AltGr and Caps as row_char answers",
          [(u, mods, locks, 0) for u in (0x04, 0x1D, 0x1E, 0x27, 0x2C, 0x2D, 0x31, 0x32, 0x38, 0x64)
           for mods, locks in ((0, 0), (2, 0), (32, 0), (0, 2), (2, 2), (64, 0), (66, 2), (4, 0), (8, 4), (128, 1), (0x8C, 0))])
    group("ctrl", "bit 0 or bit 4; a byte 0 is a byte, and a character Ctrl has no byte for types nothing",
          [(u, mods, locks, mode) for u in (0x04, 0x06, 0x1D, 0x1F, 0x23, 0x2C, 0x2D, 0x2F, 0x30, 0x31, 0x33, 0x35, 0x1E,
                                            0x27, 0x38, 0x64, 0x39, 0x3A)
           for mods, locks, mode in ((1, 0, 0), (16, 0, 1), (17, 0, 0), (3, 0, 0), (0x30, 0, 0), (1, 2, 0), (18, 2, 0),
                                     (0x41, 0, 0), (0x51, 0, 0), (0xFF, 0, 0), (0xBF, 0, 0), (257, 0, 0), (272, 0, 0))])
    group("keys_that_type_nothing", None,
          [(u, mods, 0, mode) for u in (0, 1, 2, 3, 0x39, 0x3A, 0x45, 0x46, 0x47, 0x48, 0x53, 0x65, 0x66, 0xE0, 0xE7, 255,
                                        256, 256 + 4, 256 + 0x28, 256 + 0x52, -1, -4, -0x28, MAXI, MINI)
           for mods, mode in ((0, 0), (0, 1), (1, 1), (2, 0))])
    group("mods_and_locks_outside_their_range_are_0", None,
          [(u, mods, locks, 1) for u in (0x04, 0x1E, 0x59, 0x2C)
           for mods, locks in ((256, 0), (257, 0), (258, 0), (-1, 0), (-15, 0), (MAXI, 0), (MINI, 0), (2, 8), (2, 9),
                               (0, 10), (0, -1), (0, MAXI), (0, MINI), (273, 11), (1, 10), (0, 3))])
    t = st.p("out_needs_four_bytes", "its one refusal, whatever the key")
    three = t.bytes("three", 3, 165)
    none = t.bytes("none", 0, 165)
    four = t.bytes("four", 4, 165)
    for u, mods, locks, mode in ((4, 0, 0, 0), (0x28, 0, 0, 0), (0x52, 0, 0, 1), (0x52, 0, 0, 0), (0x4A, 0, 0, 1),
                                 (0x59, 0, 1, 0), (0x3A, 0, 0, 0), (0, 0, 0, 0), (-1, -1, -1, -1)):
        t.call(key_bytes, u, mods, locks, 1, mode, three, watch=[samed(three)])
        t.call(key_bytes, u, mods, locks, 1, mode, none)
        t.call(key_bytes, u, mods, locks, 1, mode, four, watch=[samed(four)])
    t = st.p("every_key_modifier_byte_lock_and_mode")
    key_sum_lines(t, 1, -3, 108, -1, 258, -1, 10)
    STEPS.append(st)


# ====================================================================================
# Step 14
# ====================================================================================


def queue(q, at):
    """The count, the count of lost, the bytes that wait, and the words around the 66."""
    def w():
        n = q.data[at] if 0 <= q.data[at] <= 64 else 0
        parts = [cells(q, at, at + 2 + n)()]
        if at > 0:
            parts.append(cells(q, 0, at)())
        if at + 66 < len(q.data):
            parts.append(cells(q, at + 66, len(q.data))())
        return " && ".join(parts)
    return w


def step14():
    st = Step("14", "typed", how="`hex` writes bytes into an array. The queue is the 66 words of `q`, all 0 at "
              "first; a line also says its first words after the call.")
    t = st.s("test_examples_from_the_request")
    q = t.ints("q", 66, 0)
    b = t.bytes("b", 4)
    t.hex(b, 0, "1b5b41ff")
    t.call(put, q, 0, b, 3, also=[cells(q, 0, 5)])
    t.call(waiting, q, 0)
    t.call(take, q, 0, also=[cells(q, 0, 4)])
    t.call(take, q, 0)
    t.call(take, q, 0, also=[cells(q, 0, 2)])
    t.call(take, q, 0)
    t.repeat(31, put, q, 0, b, 2)
    t.call(waiting, q, 0)
    t.call(put, q, 0, b, 3, also=[cells(q, 0, 2)])
    t.call(put, q, 0, b, 2, also=[cells(q, 0, 2), cells(q, 64, 66)])
    t.call(put, q, 0, b, 1, also=[cells(q, 0, 2)])
    t.call(take, q, 0, also=[cells(q, 0, 3)])
    t.call(put, q, 0, b, 4, also=[cells(q, 0, 2)])
    t.call(put, q, 0, b, 0)
    t.call(put, q, 0, b, 5)
    t.call(put, q, 1, b, 1)
    t.call(put, q, -1, b, 1)
    t.call(take, q, 1)
    t.call(waiting, q, 1)
    t.call(empty, q, 1)
    t.call(empty, q, 0, also=[cells(q, 0, 3)])
    t.call(waiting, q, 0)
    t.call(take, q, 0)
    t.set(q, 0, 65)
    t.call(put, q, 0, b, 1)
    t.call(take, q, 0)
    t.call(waiting, q, 0)
    t.call(empty, q, 0, also=[cells(q, 0, 2)])
    t.call(lost_at)
    w = [0] * 66
    worked("14", "a put of 27, 91, 65 on an empty queue answers 3", put(w, 0, [27, 91, 65], 3), 3)
    worked("14", "waiting is 3", waiting(w, 0), 3)
    worked("14", "three takes answer 27, 91, 65 and a fourth -2", [take(w, 0) for _ in range(4)], [27, 91, 65, -2])
    for _ in range(31):
        put(w, 0, [1, 2], 2)
    worked("14", "with 62 waiting a put of 3 answers 0", put(w, 0, [1, 2, 3], 3), 0)
    worked("14", "leaves 62 waiting and the count of lost 3", w[0:2], [62, 3])
    worked("14", "a put of 2 then answers 2", put(w, 0, [1, 2], 2), 2)

    # ---- held out
    def scene(name, note=None, size=72, at=3):
        t = st.p(name, note)
        q = t.ints("q", size, 777)
        b = t.bytes("b", 4, 0)
        t.fill(q, at, at + 66, 0)
        t.watch(queue(q, at))
        return t, q, b

    t, q, b = scene("put_and_take_in_order", "the queue at q[3]; the words around it are 777")
    t.hex(b, 0, "00ff0180")
    t.call(put, q, 3, b, 4, also=[mixed(q)])
    t.call(put, q, 3, b, 1, also=[mixed(q)])
    t.hex(b, 0, "0a0b0c0d")
    t.call(put, q, 3, b, 3, also=[mixed(q)])
    t.call(put, q, 3, b, 2, also=[mixed(q)])
    for _ in range(4):
        t.call(take, q, 3)
        t.call(waiting, q, 3)
    t.hex(b, 0, "6162")
    t.call(put, q, 3, b, 2)
    for _ in range(9):
        t.call(take, q, 3)
        t.call(waiting, q, 3)

    t, q, b = scene("a_full_queue", "64 bytes wait at most; a put that does not fit is lost whole")
    t.hex(b, 0, "11223344")
    t.repeat(15, put, q, 3, b, 4)
    t.call(waiting, q, 3, also=[mixed(q)])
    t.call(put, q, 3, b, 1, also=[mixed(q)])
    for n in (4, 3, 2, 1, 2, 3, 4):
        t.call(put, q, 3, b, n, also=[mixed(q)])
    t.call(put, q, 3, b, 1, also=[mixed(q)])
    t.call(waiting, q, 3)
    t.call(take, q, 3)
    t.call(put, q, 3, b, 2)
    t.hex(b, 0, "99")
    t.call(put, q, 3, b, 1)
    t.call(put, q, 3, b, 1)
    t.raw("var sum = 0;", "var k = 0;", "while typed.waiting(q, 3) > 0 && k < 100 {",
          "sum = (sum * 31 + typed.take(q, 3)) % 1000000007;", "k = k + 1;", "}")
    h = k = 0
    while waiting(q.data, 3) > 0:
        h = (h * 31 + take(q.data, 3)) % 1000000007
        k += 1
    t.check("k == %d" % k, "sum == %d" % h, queue(q, 3))
    t.call(take, q, 3)
    t.call(waiting, q, 3)
    t.note("after a take the words past the waiting bytes mean nothing: they are written again here")
    t.fill(q, 5, 69, 7)
    for cnt, n in ((61, 3), (62, 2), (63, 1), (60, 4), (61, 4), (62, 3), (63, 2), (64, 1), (64, 4), (0, 4)):
        t.set(q, 3, cnt)
        t.call(put, q, 3, b, n, also=[mixed(q)])

    t, q, b = scene("the_count_of_lost_stops_at_1000000000")
    t.set(q, 3, 64)
    for lost, n in ((0, 1), (0, 4), (CAP - 5, 4), (CAP - 4, 4), (CAP - 3, 4), (CAP - 1, 4), (CAP - 1, 1), (CAP, 1),
                    (CAP, 4), (CAP + 1, 1), (CAP + 9, 4), (MAXI, 4), (-10, 3), (-1, 1), (-1, 2), (MINI, 4)):
        t.set(q, 4, lost)
        t.call(put, q, 3, b, n, also=[mixed(q)])
    t.set(q, 3, 61)
    t.set(q, 4, CAP - 2)
    t.call(put, q, 3, b, 4, also=[mixed(q)])
    t.call(put, q, 3, b, 3, also=[mixed(q)])
    t.call(put, q, 3, b, 3, also=[mixed(q)])

    t, q, b = scene("put_refusals_in_their_order", "the place, then n, then the count")
    two = t.bytes("two", 2, 7)
    none = t.bytes("none", 0, 7)
    t.watch(mixed(q))
    for cnt in (0, 65, -1, 64):
        t.set(q, 3, cnt)
        for at in (-1, 7, 72, MAXI, MINI, 6, 4, 3):
            for n in (1, 4, 0, 5, -1, MAXI, MINI):
                t.call(put, q, at, b, n)
        for n in (1, 2, 3, 4, 0):
            t.call(put, q, 3, two, n)
            t.call(put, q, 3, none, n)
    for cnt in (66, 100, MAXI, MINI, -64):
        t.set(q, 3, cnt)
        t.call(put, q, 3, b, 1)
        t.call(put, q, 3, b, 0)

    t, q, b = scene("take_refusals_and_words_that_are_not_bytes")
    for cnt in (65, -1, MAXI, MINI, 66):
        t.set(q, 3, cnt)
        t.call(take, q, 3, also=[mixed(q)])
        t.call(take, q, -1, also=[mixed(q)])
        t.call(take, q, 7, also=[mixed(q)])
        t.call(waiting, q, 3)
        t.call(waiting, q, 7)
    t.set(q, 3, 0)
    t.call(take, q, 3, also=[mixed(q)])
    t.call(take, q, 7, also=[mixed(q)])
    for at in (4, 72, MAXI, MINI):
        t.call(take, q, at, also=[mixed(q)])
    t.note("a waiting word outside 0 to 255 is taken as 0")
    for i, v in enumerate((256, -1, 255, 0, MAXI, MINI, 1000, 65)):
        t.set(q, 5 + i, v)
    t.set(q, 3, 8)
    for _ in range(9):
        t.call(take, q, 3)

    t, q, b = scene("waiting_empty_and_lost_at")
    t.hex(b, 0, "41424344")
    t.call(waiting, q, 3)
    t.call(empty, q, 3, also=[mixed(q)])
    t.do(put, q, 3, b, 4)
    t.set(q, 4, 9)
    t.call(waiting, q, 3)
    t.call(empty, q, 3, also=[mixed(q)])
    t.call(waiting, q, 3)
    t.call(take, q, 3)
    t.call(put, q, 3, b, 1, also=[mixed(q)])
    for cnt in (64, 65, -1, MAXI, MINI, 1):
        t.set(q, 3, cnt)
        t.call(waiting, q, 3)
        t.call(empty, q, 3, also=[mixed(q)])
        t.call(waiting, q, 3)
    t.set(q, 3, 5)
    for at in (-1, 7, 8, 72, MAXI, MINI):
        t.call(waiting, q, at)
        t.call(empty, q, at, also=[mixed(q)])
    t.call(lost_at)
    t.check("q[3 + typed.lost_at()] == 9")
    t.note("a place inside the slice that is not this queue's: the words there are another queue")
    t.call(waiting, q, 5)
    t.call(empty, q, 4, also=[mixed(q)])
    t.call(waiting, q, 4)

    t = st.p("the_smallest_slices")
    q = t.ints("q", 66, 0)
    s = t.ints("s", 65, 0)
    none = t.ints("none", 0, 0)
    b = t.bytes("b", 1, 200)
    t.call(put, q, 0, b, 1, also=[cells(q, 0, 3)])
    t.call(put, q, 0, b, 2)
    t.call(waiting, q, 0)
    t.call(take, q, 0)
    t.call(empty, q, 0)
    t.call(put, q, 1, b, 1)
    t.note("a full queue that ends where the slice ends: take reads no word after it")
    t.repeat(64, put, q, 0, b, 1)
    t.call(put, q, 0, b, 1, also=[cells(q, 0, 2)])
    t.call(take, q, 0, also=[cells(q, 0, 2), cells(q, 64, 65)])
    t.call(take, q, 0, also=[cells(q, 0, 2), cells(q, 63, 64)])
    for a in (s, none):
        t.call(put, a, 0, b, 1)
        t.call(take, a, 0)
        t.call(waiting, a, 0)
        t.call(empty, a, 0)
        t.call(put, a, -1, b, 1)
    t.check(cells(s, 0, 3))
    STEPS.append(st)


# ====================================================================================
# Step 15
# ====================================================================================


def step15():
    st = Step("15", "typed", how="Repeat's two words are `r[1]` and `r[2]`; `r` is 4 words, each 0 at first. " + KEPT)
    t = st.s("test_examples_from_the_request")
    r = t.ints("r", 4, 0)
    t.watch(cells(r))
    t.call(pressed, r, 1, 4, 0, 500, 50)
    for now in (490, 500, 510, 550, 1000, 1049, 1050):
        t.call(due, r, 1, now, 500, 50)
    t.call(released, r, 1, 5, 1060)
    t.call(released, r, 1, 4, 1060)
    t.call(due, r, 1, 2000, 500, 50)
    t.call(released, r, 1, 0, 2000)
    t.call(pressed, r, 1, 255, P62, 60000, 1)
    t.call(pressed, r, 1, 9, 7, 1, 60000)
    t.call(rep_forget, r, 1)
    t.call(pressed, r, 3, 4, 0, 500, 50)
    t.call(pressed, r, 1, 4, -1, 500, 50)
    t.call(pressed, r, 1, 4, 0, 0, 50)
    t.call(pressed, r, 1, 4, 0, 500, 60001)
    t.call(pressed, r, 1, 256, 0, 500, 50)
    t.call(pressed, r, 1, 0, 0, 500, 50)
    t.call(released, r, 3, 4, 0)
    t.call(released, r, 1, 4, P62 + 1)
    t.call(due, r, -1, 0, 500, 50)
    t.call(due, r, 1, -1, 500, 50)
    t.call(due, r, 1, 0, 60001, 50)
    t.call(due, r, 1, 0, 500, 0)
    t.call(rep_forget, r, 3)
    w = [0, 0]
    pressed(w, 0, 4, 0, 500, 50)
    worked("15", "pressed of usage 4 at clock 0 leaves the time 500", w[1], 500)
    for now, ans, left in ((490, 0, 500), (500, 4, 550), (510, 0, 550), (550, 4, 600), (1000, 4, 1050)):
        worked("15", "due at %d answers %d and leaves %d" % (now, ans, left), (due(w, 0, now, 500, 50), w[1]), (ans, left))

    # ---- held out
    t = st.p("pressed_sets_the_key_and_its_time")
    r = t.ints("r", 5, 777)
    t.watch(cells(r))
    for usage, now, delay, period in ((1, 0, 1, 1), (255, 0, 60000, 60000), (4, 123456, 250, 33), (5, P62, 60000, 1),
                                      (6, P62 - 1, 1, 60000), (7, 1, 500, 50), (254, 0, 59999, 2), (2, 1, 2, 59999)):
        t.call(pressed, r, 2, usage, now, delay, period)
    t.call(pressed, r, 0, 9, 10, 20, 30)
    t.call(pressed, r, 3, 8, 10, 20, 30)
    t = st.p("pressed_refusals_in_their_order")
    r = t.ints("r", 4, 777)
    one = t.ints("one", 1, 777)
    none = t.ints("none", 0, 777)
    t.watch(cells(r))
    for at in (-1, 3, 4, MAXI, MINI):
        for usage, now, delay, period in ((4, 0, 500, 50), (0, -1, 0, 0), (4, -1, 500, 50), (4, 0, 0, 50)):
            t.call(pressed, r, at, usage, now, delay, period)
    for now in (-1, P62 + 1, MAXI, MINI, -P62):
        for usage, delay, period in ((4, 500, 50), (0, 0, 0), (4, 0, 50), (4, 500, 0), (0, 500, 50)):
            t.call(pressed, r, 1, usage, now, delay, period)
    for delay in (0, 60001, -1, -500, MAXI, MINI):
        for usage, period in ((4, 50), (0, 0), (4, 0), (0, 50), (4, 60001)):
            t.call(pressed, r, 1, usage, 0, delay, period)
    for period in (0, 60001, -1, -50, MAXI, MINI):
        for usage in (4, 0, 256):
            t.call(pressed, r, 1, usage, 0, 500, period)
    for usage in (0, 256, -1, -4, 257, 260, 1000, MAXI, MINI):
        t.call(pressed, r, 1, usage, 0, 500, 50)
    t.call(pressed, one, 0, 4, 0, 500, 50, watch=[cells(one)])
    t.call(pressed, none, 0, 4, 0, 500, 50, watch=[])
    t.call(pressed, r, 2, 4, P62, 60000, 60000)

    t = st.p("released_stops_only_the_key_that_repeats")
    r = t.ints("r", 4, 777)
    t.watch(cells(r))
    t.do(pressed, r, 1, 4, 100, 500, 50)
    for usage in (5, 0, 3, 260, -4, 0xE1, 255, MAXI, MINI):
        t.call(released, r, 1, usage, 200)
    t.call(released, r, 1, 4, -1)
    t.call(released, r, 1, 4, P62 + 1)
    t.call(released, r, 3, 4, 200)
    t.call(released, r, -1, 4, 200)
    t.call(released, r, MAXI, 4, 200)
    t.call(released, r, 3, 4, -1)
    t.call(released, r, 1, 4, P62)
    t.call(released, r, 1, 4, P62)
    t.call(released, r, 1, 0, 0)
    t.note("a word that is no usage is not released by its own number")
    for word in (0, 256, 300, -1, -4, MAXI, MINI):
        t.set(r, 1, word)
        t.set(r, 2, 55)
        t.call(released, r, 1, word, 10)
    for word in (1, 255, 224):
        t.set(r, 1, word)
        t.set(r, 2, 55)
        t.call(released, r, 1, word + 1, 0)
        t.call(released, r, 1, word, 0)
    t.call(released, r, 0, 777, 0)
    t.call(released, r, 2, 777, 0)

    t = st.p("due_one_repeat_a_call")
    r = t.ints("r", 4, 777)
    t.watch(cells(r))
    t.do(pressed, r, 1, 30, 1000, 300, 40)
    for now in (0, 1299, 1300, 1300, 1339, 1340, 1341, 1379, 1381, 1420, 1459, 1461, 1500, 1501, 1540, 1541, 9000, 9039,
                9040, 9080, 9079, 9120, 9120, 9160, P62 - 1, P62, P62):
        t.call(due, r, 1, now, 300, 40)
    t.note("the delay is judged and not used; the period is the one given now")
    t.do(pressed, r, 1, 31, 0, 100, 10)
    t.call(due, r, 1, 100, 60000, 60000)
    t.call(due, r, 1, 60099, 1, 1)
    t.call(due, r, 1, 60100, 1, 1)
    t.call(due, r, 1, 60101, 1, 7)
    t.call(due, r, 1, 60101, 1, 7)
    t.call(due, r, 1, 60108, 1, 1)
    t.call(due, r, 1, 60110, 1, 1)
    t.note("the time is exactly the clock: one period after it; one before: kept")
    for nxt, now, period in ((500, 550, 50), (500, 549, 50), (500, 551, 50), (500, 500, 1), (500, 501, 1), (0, 0, 1),
                             (0, P62, 60000), (-5, 0, 3), (-5, 0, 5), (-5, 0, 6), (MINI, 0, 60000), (MINI, P62, 1),
                             (MAXI, P62, 1), (P62, P62, 60000), (P62 + 1, P62, 1), (P62 - 60000, P62, 60000)):
        t.set(r, 1, 77)
        t.set(r, 2, nxt)
        t.call(due, r, 1, now, 500, period)
    t.note("a word that is no usage: none repeats")
    for word in (0, 256, -1, 300, MAXI, MINI, 255, 1):
        t.set(r, 1, word)
        t.set(r, 2, 10)
        t.call(due, r, 1, 20, 500, 50)

    t = st.p("due_refusals_in_their_order")
    r = t.ints("r", 4, 777)
    one = t.ints("one", 1, 4)
    t.set(r, 1, 4)
    t.set(r, 2, 0)
    t.watch(cells(r))
    for at in (-1, 3, 4, MAXI, MINI):
        for now, delay, period in ((10, 500, 50), (-1, 0, 0), (10, 0, 50), (10, 500, 0)):
            t.call(due, r, at, now, delay, period)
    for now in (-1, P62 + 1, MAXI, MINI):
        for delay, period in ((500, 50), (0, 0), (0, 50), (500, 0)):
            t.call(due, r, 1, now, delay, period)
    for delay in (0, 60001, -1, MAXI, MINI):
        for period in (50, 0, 60001):
            t.call(due, r, 1, 10, delay, period)
    for period in (0, 60001, -1, MAXI, MINI):
        t.call(due, r, 1, 10, 500, period)
        t.call(due, r, 1, 10, 1, period)
        t.call(due, r, 1, 10, 60000, period)
    t.call(due, one, 0, 10, 500, 50, watch=[cells(one)])
    t.call(due, r, 1, 10, 60000, 60000)

    t = st.p("forget")
    r = t.ints("r", 5, 777)
    one = t.ints("one", 1, 777)
    two = t.ints("two", 2, MINI)
    none = t.ints("none", 0, 777)
    t.watch(cells(r))
    for at in (-1, 4, 5, MAXI, MINI, 3, 0, 2, 1):
        t.call(rep_forget, r, at)
    t.call(rep_forget, one, 0, watch=[cells(one)])
    t.call(rep_forget, none, 0, watch=[])
    t.call(rep_forget, two, 1, watch=[cells(two)])
    t.call(rep_forget, two, 0, watch=[cells(two)])
    STEPS.append(st)


# ====================================================================================
# Step 16a
# ====================================================================================


def garbage(t, blk, lo, hi):
    """Words lo to hi - 1 become numbers that are all different and none 0."""
    v = "g%d" % len(t.lines)
    t.raw("var %s = %d;" % (v, lo), "while %s < %d {" % (v, hi), "%s[%s] = 1000 + 3 * %s;" % (blk.name, v, v),
          "%s = %s + 1;" % (v, v), "}")
    for i in range(lo, hi):
        blk.data[i] = 1000 + 3 * i


def step16a():
    st = Step("16a", "typed", how="`count` says how many words of a run hold a value. The block is at `blk[1]`: "
              "`blk[0]` and `blk[103]` are outside it, and the settings are `blk[79]` to `blk[82]`. Every word is "
              "7 at first.")
    t = st.s("test_examples_from_the_request")
    blk = t.ints("blk", 104, 7)
    t.watch(counted(blk, 0, 104, 7))
    t.call(begun, blk, 3, 1, 0, 500, 50)
    t.call(begun, blk, -1, 1, 0, 500, 50)
    t.call(begun, blk, 1, 1, 2, 500, 50)
    t.call(begun, blk, 1, 0, 0, 500, 50)
    t.call(begun, blk, 1, 0, 2, 0, 0)
    t.call(begun, blk, 1, 1, 0, 0, 50)
    t.call(begun, blk, 1, 1, 0, 500, 60001)
    t.watch(counted(blk, 1, 103, 0), cells(blk, 79, 83))
    t.call(begun, blk, 1, 1, 0, 500, 50, also=[cells(blk, 0, 1), cells(blk, 103, 104)])
    t.call(settings, blk, 1, 3, 1, 60000, 1)
    t.call(settings, blk, 1, 3, 1, 60001, 1)
    t.call(settings, blk, 1, 0, 1, 250, 30)
    t.call(settings, blk, 1, 1, -1, 250, 30)
    t.call(settings, blk, 3, 1, 0, 250, 30)
    t.watch()
    t.call(judged, blk, 1, 0)
    t.call(judged, blk, 2, P62)
    t.call(judged, blk, 2, P62 + 1)
    t.call(judged, blk, 1, -1)
    t.call(judged, blk, 3, 0)
    t.call(judged, blk, 3, -1)
    t.raw("fill(blk, 0, 104, 9);")
    blk.data[:] = [9] * 104
    t.call(gone, blk, 3, also=[counted(blk, 0, 104, 9)])
    t.call(gone, blk, 1, also=[counted(blk, 0, 104, 9), counted(blk, 1, 10, 0), cells(blk, 10, 14)])
    t.call(gone, blk, 2, also=[counted(blk, 0, 104, 9), counted(blk, 1, 14, 0)])

    # ---- held out
    def scene(name, note=None, size=110, at=4):
        t = st.p(name, note)
        blk = t.ints("blk", size, 0)
        garbage(t, blk, 0, size)
        t.watch(mixed(blk))
        return t, blk

    t, blk = scene("begun_writes_the_whole_block_and_no_more", "the block at blk[4]; every word differs from every other")
    t.call(begun, blk, 4, 1, 0, 500, 50, also=[counted(blk, 4, 106, 0), cells(blk, 82, 86), cells(blk, 3, 4), cells(blk, 106, 107)])
    for layout, mode, delay, period in ((1, 1, 1, 1), (2, 0, 60000, 60000), (77, 1, 59999, 2), (MAXI, 0, 2, 59999)):
        garbage(t, blk, 0, 110)
        t.call(begun, blk, 4, layout, mode, delay, period, also=[cells(blk, 82, 86)])
    garbage(t, blk, 0, 110)
    t.call(begun, blk, 0, 1, 0, 500, 50)
    t.call(begun, blk, 8, 3, 1, 250, 25)

    def refusals(t, blk, fn, at):
        for a in (-1, len(blk.data) - 101, len(blk.data), MAXI, MINI, -102):
            for layout, mode, delay, period in ((1, 0, 500, 50), (0, 2, 0, 0)):
                t.call(fn, blk, a, layout, mode, delay, period)
        for mode in (2, -1, 3, 256, 257, MAXI, MINI):
            for layout, delay, period in ((1, 500, 50), (0, 500, 50), (0, 0, 0), (1, 0, 50), (1, 500, 0)):
                t.call(fn, blk, at, layout, mode, delay, period)
        for layout in (0, -1, -2, MINI):
            for mode in (0, 1):
                for delay, period in ((500, 50), (0, 50), (500, 0), (60001, 60001)):
                    t.call(fn, blk, at, layout, mode, delay, period)
        for delay in (0, 60001, -1, -500, MAXI, MINI):
            for period in (50, 0, 60001):
                t.call(fn, blk, at, 1, 1, delay, period)
        for period in (0, 60001, -1, -50, MAXI, MINI):
            t.call(fn, blk, at, 1, 0, 500, period)
            t.call(fn, blk, at, 1, 0, 1, period)

    t, blk = scene("begun_refusals_in_their_order", "the block, the mode, the layout, the delay, the period")
    refusals(t, blk, begun, 4)
    t.call(begun, blk, 8, 1, 1, 60000, 1)

    t, blk = scene("settings_writes_four_words")
    for layout, mode, delay, period in ((1, 0, 500, 50), (1, 1, 1, 1), (9, 0, 60000, 60000), (MAXI, 1, 2, 59999)):
        t.call(settings, blk, 4, layout, mode, delay, period, also=[cells(blk, 82, 86)])
    t.call(settings, blk, 0, 5, 1, 6, 7, also=[cells(blk, 78, 82)])
    t.call(settings, blk, 8, 5, 1, 6, 7, also=[cells(blk, 86, 90)])
    t, blk = scene("settings_refusals_in_their_order")
    refusals(t, blk, settings, 4)
    t.call(settings, blk, 8, 1, 1, 60000, 1)

    t, blk = scene("judged_reads_no_word")
    t.watch()
    for at in (4, 0, 8, 9, -1, 110, MAXI, MINI):
        for now in (0, 1, 500, P62 - 1, P62, P62 + 1, -1, MAXI, MINI):
            t.call(judged, blk, at, now)
    t.check(mixed(blk))

    t, blk = scene("gone_forgets_the_report_state_and_repeat")
    for at in (-1, 9, 110, MAXI, MINI):
        t.call(gone, blk, at)
    t.call(gone, blk, 4, also=[counted(blk, 4, 13, 0), cells(blk, 13, 17)])
    t.call(gone, blk, 4)
    garbage(t, blk, 0, 110)
    t.call(gone, blk, 0)
    t.call(gone, blk, 8)
    t.note("after begun and a block in use: the locks, the queue, the settings and the events stay")
    t.do(begun, blk, 4, 1, 1, 400, 40)
    garbage(t, blk, 4, 82)
    garbage(t, blk, 86, 106)
    t.call(gone, blk, 4, also=[counted(blk, 4, 106, 0)])

    t = st.p("the_smallest_slices")
    blk = t.ints("blk", 102, 5)
    s = t.ints("s", 101, 5)
    none = t.ints("none", 0, 5)
    t.call(judged, blk, 0, 0)
    t.call(judged, blk, 1, 0)
    t.call(settings, blk, 0, 1, 1, 2, 3, also=[mixed(blk)])
    t.call(gone, blk, 0, also=[mixed(blk)])
    t.call(begun, blk, 0, 4, 0, 5, 6, also=[mixed(blk)])
    t.call(begun, blk, 1, 4, 0, 5, 6, also=[mixed(blk)])
    for a in (s, none):
        t.call(begun, a, 0, 1, 0, 500, 50)
        t.call(settings, a, 0, 1, 0, 500, 50)
        t.call(judged, a, 0, 0)
        t.call(gone, a, 0)
    t.check(mixed(s))
    STEPS.append(st)


# ====================================================================================
# Step 16b
# ====================================================================================


def step16b():
    st = Step("16b", "typed", how="The block is at `blk[0]`: `blk[12]` is how many bytes wait, `blk[13]` how many "
              "were lost, `blk[14]` the oldest byte; `blk[11]` is when the next repeat is due.")
    t = st.s("test_examples_from_the_request")
    blk = t.ints("blk", 103, 0)
    t.do(begun, blk, 0, 1, 0, 500, 50)
    t.call(key_typed, blk, 0, 4, also=[cells(blk, 12, 15)])
    t.set(blk, 0, 2)
    t.call(key_typed, blk, 0, 4, also=[cells(blk, 12, 16)])
    t.call(key_typed, blk, 0, 0x52, also=[cells(blk, 12, 13)])
    t.do(settings, blk, 0, 1, 1, 500, 50)
    t.call(key_typed, blk, 0, 0x52, also=[cells(blk, 12, 13), cells(blk, 16, 19)])
    t.set(blk, 0, 1)
    t.set(blk, 9, 2)
    t.call(key_typed, blk, 0, 6, also=[cells(blk, 12, 13), cells(blk, 19, 20)])
    t.set(blk, 0, 0)
    t.call(key_typed, blk, 0, 6, also=[cells(blk, 12, 13), cells(blk, 20, 21)])
    t.call(key_typed, blk, 0, 0x59, also=[cells(blk, 12, 13)])
    t.set(blk, 9, 1)
    t.call(key_typed, blk, 0, 0x59, also=[cells(blk, 12, 13), cells(blk, 24, 26)])
    t.call(key_typed, blk, 0, 0x3A, also=[cells(blk, 12, 13)])
    t.call(key_typed, blk, 2, 4)
    t.call(key_typed, blk, -1, 4)
    t.set(blk, 12, 62)
    t.call(key_typed, blk, 0, 0x4C, also=[cells(blk, 12, 14)])
    t.call(key_typed, blk, 0, 4, also=[cells(blk, 12, 14), cells(blk, 76, 77)])
    t.note("the key 4 repeats: pressed at clock 1000")
    t.do(pressed, blk, 10, 4, 1000, 500, 50)
    t.do(empty, blk, 12)
    for now in (1499, 1500, 1549, 1550, 5000, 5049):
        t.call(ticked, blk, 0, now, also=[cells(blk, 11, 13)])
    t.set(blk, 0, 2)
    t.call(ticked, blk, 0, 5050, also=[cells(blk, 11, 13), cells(blk, 17, 18)])
    t.call(ticked, blk, 0, -1)
    t.call(ticked, blk, 2, 9000)
    t.set(blk, 81, 0)
    t.call(ticked, blk, 0, 9000, also=[cells(blk, 11, 13)])

    # ---- held out
    def scene(name, note=None, layout=1, mode=0, size=110, at=4):
        t = st.p(name, note)
        blk = t.ints("blk", size, 777)
        t.do(begun, blk, at, layout, mode, 500, 50)
        t.watch(mixed(blk))
        return t, blk

    t, blk = scene("key_typed_under_the_blocks_modifiers_and_locks", "the block at blk[4]; the words around it are 777")
    for mods, locks, usages in ((0, 0, (4, 0x1E, 0x2C, 0x28, 0x38)), (2, 0, (4, 0x1E, 0x38)), (0x20, 2, (4, 0x1E)),
                                (1, 0, (4, 0x2C, 0x1E, 0x2F)), (0x10, 2, (0x1D, 0x2A)), (0x40, 0, (4, 0x1E)),
                                (0, 1, (0x59, 0x62, 0x63, 0x54, 0x58)), (0, 6, (0x59, 0x5D, 0x57)),
                                (256, 8, (4, 0x59)), (-1, -1, (4,)), (MAXI, MINI, (5,))):
        t.set(blk, 4, mods)
        t.set(blk, 13, locks)
        for u in usages:
            t.call(key_typed, blk, 4, u)
    t.call(waiting, blk, 16)

    t, blk = scene("key_typed_by_the_mode_and_the_layout", None, mode=1)
    for mode in (1, 0, 2, -1, MAXI):
        t.set(blk, 83, mode)
        for u in (0x52, 0x4F, 0x4A, 0x4E, 0x5A, 0x04):
            t.call(key_typed, blk, 4, u)
    t.set(blk, 83, 1)
    t.set(blk, 13, 1)
    t.call(key_typed, blk, 4, 0x5A)
    t.set(blk, 13, 0)
    for layout in (0, 3, -1, MAXI, MINI):
        t.set(blk, 82, layout)
        for u in (0x04, 0x28, 0x52, 0x57, 0x2C):
            t.call(key_typed, blk, 4, u)
    t.call(waiting, blk, 16)

    t, blk = scene("keys_that_type_nothing_leave_the_block", None, mode=1)
    for u in (0, 1, 3, 0x39, 0x3A, 0x45, 0x47, 0x53, 0x5D, 0x65, 0xE0, 0xE7, 255, 256, 260, -1, -4, MAXI, MINI):
        t.call(key_typed, blk, 4, u)
    t.set(blk, 4, 1)
    t.call(key_typed, blk, 4, 0x1E)
    t.set(blk, 4, 0x40)
    t.call(key_typed, blk, 4, 0x04)

    t, blk = scene("a_queue_that_cannot_take_the_bytes", "the answer is still how many the key gave", mode=1)
    for cnt, u in ((60, 0x4C), (61, 0x4C), (61, 0x52), (61, 0x04), (62, 0x52), (62, 0x04), (63, 0x04), (64, 0x04),
                   (64, 0x4C), (64, 0x3A), (65, 0x04), (-1, 0x04), (MAXI, 0x4C), (MINI, 0x52), (65, 0x3A)):
        t.set(blk, 16, cnt)
        t.call(key_typed, blk, 4, u)
    t.set(blk, 16, 64)
    t.set(blk, 17, CAP - 2)
    t.call(key_typed, blk, 4, 0x4C)
    t.call(key_typed, blk, 4, 0x4C)

    t, blk = scene("key_typed_where_there_is_no_block")
    s = t.ints("s", 101, 0)
    for at in (-1, 9, 110, MAXI, MINI, 8):
        for u in (4, 0x3A):
            t.call(key_typed, blk, at, u)
    t.call(key_typed, s, 0, 4, watch=[mixed(s)])
    t.call(key_typed, blk, 0, 4)

    t, blk = scene("ticked_types_the_key_that_repeats", "one repeat a call, typed with the modifiers and locks of now")
    t.do(pressed, blk, 14, 4, 1000, 500, 50)
    for now in (0, 1499, 1500, 1500, 1549, 1550):
        t.call(ticked, blk, 4, now)
    t.set(blk, 4, 2)
    t.call(ticked, blk, 4, 1600)
    t.set(blk, 13, 2)
    t.call(ticked, blk, 4, 1650)
    t.set(blk, 4, 0x41)
    t.call(ticked, blk, 4, 1700)
    t.call(ticked, blk, 4, 1750)
    t.set(blk, 4, 1)
    t.call(ticked, blk, 4, 90000)
    t.call(ticked, blk, 4, 90049)
    t.call(ticked, blk, 4, 90050)
    t.call(waiting, blk, 16)
    t.note("the block's own delay and period are the ones used")
    t.do(settings, blk, 4, 1, 1, 7, 3)
    t.do(pressed, blk, 14, 0x50, 100, 7, 3)
    for now in (106, 107, 109, 110, 111, 113, 200, 202, 203, P62):
        t.call(ticked, blk, 4, now)

    t, blk = scene("a_key_that_types_nothing_now_goes_on_repeating", None)
    t.do(pressed, blk, 14, 0x52, 0, 500, 50)
    for now in (499, 500, 550, 551):
        t.call(ticked, blk, 4, now)
    t.set(blk, 83, 1)
    t.call(ticked, blk, 4, 600)
    t.set(blk, 83, 0)
    t.call(ticked, blk, 4, 650)
    t.note("with the queue full the repeat is typed and lost")
    t.set(blk, 83, 1)
    t.set(blk, 16, 63)
    t.call(ticked, blk, 4, 700)
    t.call(ticked, blk, 4, 750)

    t, blk = scene("ticked_refusals_and_blocks_begun_did_not_write", None)
    t.do(pressed, blk, 14, 4, 0, 500, 50)
    for at in (-1, 9, 110, MAXI, MINI):
        for now in (600, -1):
            t.call(ticked, blk, at, now)
    for now in (-1, P62 + 1, MAXI, MINI):
        t.call(ticked, blk, 4, now)
    for word, v in ((84, 0), (84, 60001), (84, -1), (84, MAXI), (85, 0), (85, 60001), (85, MINI)):
        old = blk.data[word]
        t.set(blk, word, v)
        t.call(ticked, blk, 4, 600)
        t.set(blk, word, old)
    t.note("repeat's word is no usage: no repeat is due")
    for v in (0, 256, -1, 300, MAXI, MINI):
        t.set(blk, 14, v)
        t.call(ticked, blk, 4, 600)
    t.set(blk, 14, 255)
    t.call(ticked, blk, 4, 600)
    t.set(blk, 14, 4)
    t.set(blk, 15, MINI)
    t.call(ticked, blk, 4, 700)
    t.set(blk, 15, MAXI)
    t.call(ticked, blk, 4, P62)
    STEPS.append(st)


# ====================================================================================
# Step 17
# ====================================================================================


def step17():
    st = Step("17", "typed", how="`hex` writes bytes into an array. The block is at `blk[0]`: `blk[9]` the locks, "
              "`blk[10]` the key that repeats, `blk[12]` how many bytes wait, `blk[14]` the oldest of them.")
    t = st.s("test_examples_from_the_request")
    blk = t.ints("blk", 102, 0)
    rep = t.bytes("rep", 8)
    t.do(begun, blk, 0, 1, 0, 500, 50)

    def one(t, blk, rep, text, now, also=(), n=8, at=0):
        t.hex(rep, 0, text)
        return t.call(fed, blk, at, rep, n, now, also=also)

    q = [cells(blk, 12, 13)]
    one(t, blk, rep, "0200000000000000", 0, q)
    one(t, blk, rep, "0200040000000000", 10, q + [cells(blk, 14, 15), cells(blk, 10, 12)])
    one(t, blk, rep, "0200000000000000", 20, q + [cells(blk, 10, 11)])
    one(t, blk, rep, "0000000000000000", 30, q)
    t.do(empty, blk, 12)
    one(t, blk, rep, "0000040000000000", 0, q)
    t.raw("var now = 10;", "while now <= 590 {", "typed.ticked(blk, 0, now);", "now = now + 10;", "}")
    for now in range(10, 600, 10):
        ticked(blk.data, 0, now)
    t.check(cells(blk, 12, 13), cells(blk, 14, 17), cells(blk, 11, 12))
    one(t, blk, rep, "0000043a00000000", 600, q + [cells(blk, 10, 11)])
    one(t, blk, rep, "0000003a05000000", 610, q + [cells(blk, 10, 12), cells(blk, 17, 18)])
    one(t, blk, rep, "0000390000000000", 620, q + [cells(blk, 9, 11)])
    one(t, blk, rep, "0000390400000000", 630, q + [cells(blk, 9, 10), cells(blk, 18, 19)])
    one(t, blk, rep, "0000040000000000", 640, q + [cells(blk, 9, 10)])
    one(t, blk, rep, "0000593953000000", 650, q + [cells(blk, 9, 10)])
    one(t, blk, rep, "0000010101010101", 660, q + [cells(blk, 8, 9)])
    one(t, blk, rep, "0000050000000000", 670, q + [cells(blk, 7, 8)], n=7)
    one(t, blk, rep, "0000050000000000", 670, n=9)
    one(t, blk, rep, "0000050000000000", -1)
    one(t, blk, rep, "0000050000000000", 670, at=1)
    # the request's own examples
    w = [0] * 102
    begun(w, 0, 1, 0, 500, 50)
    for text in ("0200000000000000", "0200040000000000", "0200000000000000", "0000000000000000"):
        fed(w, 0, list(bytes.fromhex(text)), 8, 0)
    worked("17", "after the four reports the queue holds exactly one byte, 65", w[12:15], [1, 0, 65])
    w = [0] * 102
    begun(w, 0, 1, 0, 500, 50)
    fed(w, 0, list(bytes.fromhex("0000040000000000")), 8, 0)
    for now in range(10, 600, 10):
        ticked(w, 0, now)
    worked("17", "ticked every 10 ms from 10 to 590 leaves three bytes 97", w[12:17], [3, 0, 97, 97, 97])
    w = [0] * 102
    begun(w, 0, 1, 0, 500, 50)
    worked("17", "00 00 39 .. (Caps Lock pressed) answers 1", fed(w, 0, list(bytes.fromhex("0000390000000000")), 8, 0), 1)

    # ---- held out
    def scene(name, note=None, layout=1, mode=0, size=110, at=4, delay=500, period=50):
        t = st.p(name, note)
        blk = t.ints("blk", size, 777)
        rep = t.bytes("rep", 8, 0)
        t.do(begun, blk, at, layout, mode, delay, period)
        t.watch(mixed(blk))
        return t, blk, rep

    def go(t, blk, rep, text, now, n=8, at=4):
        t.hex(rep, 0, text)
        return t.call(fed, blk, at, rep, n, now, also=[cells(blk, at + 9, at + 13)])

    t, blk, rep = scene("typing_a_word", "the block at blk[4]; the words around it are 777")
    for i, text in enumerate(("0000040000000000", "0000000000000000", "0200050000000000", "0200050600000000",
                              "0000060000000000", "0000062c00000000", "0000002c00000000", "0000280000000000",
                              "2000280400000000", "0000000000000000", "0100060000000000", "0000000000000000")):
        go(t, blk, rep, text, 100 * i)
    t.call(waiting, blk, 16)

    t, blk, rep = scene("every_press_is_typed_under_the_new_reports_modifiers", "whatever the order of its events")
    go(t, blk, rep, "0200000000000000", 0)
    go(t, blk, rep, "0000040000000000", 10)     # Shift released and a key pressed in one report: small
    go(t, blk, rep, "0200040500000000", 20)     # Shift pressed and another key in one report: capital
    go(t, blk, rep, "0100060700000000", 30)     # Shift to Ctrl, two keys: Ctrl bytes
    go(t, blk, rep, "4000081e00000000", 40)     # AltGr: nothing in US
    go(t, blk, rep, "0000000000000000", 50)

    t, blk, rep = scene("lock_keys_change_the_locks_before_the_key_is_typed", "the answer is 1 when a press changed them")
    go(t, blk, rep, "0000390000000000", 0)
    go(t, blk, rep, "0000390400000000", 10)
    go(t, blk, rep, "0000000000000000", 20)
    go(t, blk, rep, "0000043900000000", 30)     # the letter's place first: typed before Caps goes off
    go(t, blk, rep, "0000000000000000", 40)
    go(t, blk, rep, "0000390400000000", 50)     # Caps's place first: on before the letter is typed
    go(t, blk, rep, "0000000000000000", 60)
    go(t, blk, rep, "0000395347000000", 70)     # three lock keys in one report
    go(t, blk, rep, "0000395347000000", 80)     # held: nothing changes
    go(t, blk, rep, "0000530000000000", 90)     # two released
    go(t, blk, rep, "0000000000000000", 100)
    go(t, blk, rep, "0000595300000000", 110)    # keypad 1 before Num Lock in the places: Num on (7), then off
    go(t, blk, rep, "0000000000000000", 120)
    go(t, blk, rep, "0000535900000000", 130)    # Num Lock first: on before keypad 1 is typed
    go(t, blk, rep, "0000000000000000", 140)
    t.note("a locks word that is no locks is read as 0")
    for v in (8, -1, MAXI):
        t.set(blk, 13, v)
        go(t, blk, rep, "0000040000000000", 150)
        go(t, blk, rep, "0000390000000000", 160)
        go(t, blk, rep, "0000000000000000", 170)

    t, blk, rep = scene("repeat_follows_the_last_key_that_typed")
    go(t, blk, rep, "0000040000000000", 0)
    go(t, blk, rep, "0000040500000000", 100)
    go(t, blk, rep, "0000043a05000000", 200)    # F1 types nothing: the repeat stays
    go(t, blk, rep, "0200043a05000000", 300)    # Shift types nothing
    go(t, blk, rep, "0200003a05000000", 400)    # another key released: the repeat stays
    go(t, blk, rep, "0200003a00000000", 500)    # the key that repeats released
    go(t, blk, rep, "0000520000000000", 600)    # an arrow in mode 0 types nothing
    t.do(settings, blk, 4, 1, 1, 300, 30)
    go(t, blk, rep, "0000520000000000", 700)
    go(t, blk, rep, "0000524f00000000", 800)
    for now in (1099, 1100, 1129, 1130):
        t.call(ticked, blk, 4, now)
    go(t, blk, rep, "0000520000000000", 1140)
    t.call(ticked, blk, 4, 5000)
    go(t, blk, rep, "0000005200000000", 5010)   # the same key in another place: no event
    go(t, blk, rep, "0000000000000000", 5020)

    t, blk, rep = scene("reports_ignored_and_refused")
    go(t, blk, rep, "0000040000000000", 0)
    go(t, blk, rep, "0200050101010101", 10)
    go(t, blk, rep, "0200050000000001", 20)
    go(t, blk, rep, "0200050000000000", 30, n=7)
    go(t, blk, rep, "0200050000000000", 40, n=0)
    go(t, blk, rep, "0200050000000000", 50, n=9)
    go(t, blk, rep, "0200050000000000", 60, n=-1)
    go(t, blk, rep, "0200050000000000", -1)
    go(t, blk, rep, "0200050000000000", P62 + 1)
    go(t, blk, rep, "0200050000000000", -1, n=9)
    for at in (-1, 9, 110, MAXI, MINI):
        t.call(fed, blk, at, rep, 8, 70)
        t.call(fed, blk, at, rep, 9, -1)
    go(t, blk, rep, "0200050000000000", P62)
    go(t, blk, rep, "0000040000000000", 0)

    t, blk, rep = scene("a_block_begun_did_not_write", "pressed refuses and repeat stays; the bytes are typed")
    go(t, blk, rep, "0000040000000000", 0)
    for word, v in ((84, 0), (84, 60001), (85, 0), (85, MINI)):
        old = blk.data[word]
        t.set(blk, word, v)
        go(t, blk, rep, "0000040500000000", 10)
        go(t, blk, rep, "0000040000000000", 20)
        t.set(blk, word, old)
    t.note("a layout no table knows types only the keys every layout types; the mode word 2 is mode 0")
    t.set(blk, 82, 77)
    t.set(blk, 83, 2)
    go(t, blk, rep, "0000042852590000", 30)
    go(t, blk, rep, "0000000000000000", 40)
    t.note("words of the old report that are no bytes are read as 0")
    t.set(blk, 82, 1)
    for i, v in enumerate((300, -4, 4, 256, 0, MAXI, MINI)):
        t.set(blk, 4 + i, v)
    go(t, blk, rep, "0000040000000000", 50)
    t.note("a full queue loses the bytes; the key still repeats")
    t.set(blk, 16, 64)
    go(t, blk, rep, "0000040500000000", 60)

    t, blk, rep = scene("mode_1_and_the_keypad", None, mode=1, delay=1, period=1)
    go(t, blk, rep, "0000525150000000", 0)
    go(t, blk, rep, "0000000000000000", 1)
    go(t, blk, rep, "00004a4b4c4d4e49", 2)
    go(t, blk, rep, "0000000000000000", 3)
    go(t, blk, rep, "0000595d62630000", 4)
    go(t, blk, rep, "0000530000000000", 5)
    go(t, blk, rep, "0000595d62635300", 6)
    go(t, blk, rep, "1100545556575800", 7)
    go(t, blk, rep, "0000000000000000", 8)
    t.call(waiting, blk, 16)
    t.call(ticked, blk, 4, 100)

    t, blk, rep = scene("twenty_events_in_one_report", None, mode=1)
    go(t, blk, rep, "0f00040506070809", 0)
    go(t, blk, rep, "f0000a0b0c0d0e0f", 10)
    go(t, blk, rep, "0000000000000000", 20)
    t.call(waiting, blk, 16)

    t = st.p("gone_and_fed_again", "after gone every key down is pressed again, and what was typed stays")
    blk = t.ints("blk", 102, 5)
    rep = t.bytes("rep", 8, 0)
    s = t.ints("s", 101, 0)
    t.do(begun, blk, 0, 1, 0, 500, 50)
    t.watch(mixed(blk))
    go(t, blk, rep, "0000040500000000", 0, at=0)
    t.do(gone, blk, 0)
    go(t, blk, rep, "0000040500000000", 10, at=0)
    t.call(fed, blk, 1, rep, 8, 20)
    t.call(fed, s, 0, rep, 8, 20, watch=[mixed(s)])
    STEPS.append(st)


# ====================================================================================
# Step 18
# ====================================================================================


def step18():
    global LAYOUTS
    LAYOUTS = (1, 2)
    st = Step("18", "keymap", proof_imports=["typed"])
    t = st.s("test_examples_from_the_request")
    for layout, usage, col in ((2, 4, 0), (2, 4, 1), (2, 4, 2), (2, 0x1F, 2), (2, 0x2F, 0), (2, 0x22, 0), (2, 0x22, 1),
                               (2, 0x22, 2), (2, 0x64, 0), (2, 0x2C, 0), (2, 0x2C, 2), (2, 4, 3), (2, 4, -1),
                               (2, 0x28, 0), (2, 3, 0), (2, 0x65, 1), (3, 4, 0), (0, 0x1E, 0), (1, 0x33, 0),
                               (1, 0x1F, 1), (1, 0x64, 0), (1, 0x1E, 2)):
        t.call(place, layout, usage, col)
    for u in sorted(ES_ROWS):
        t.check(" && ".join("keymap.place(2, %d, %d) == %d" % (u, c, place(2, u, c)) for c in range(3)))
    for a, want in (((2, 4, 0), 97), ((2, 4, 2), 0), ((2, 0x1F, 2), 64), ((2, 0x2F, 0), 128), ((2, 0x22, 1), 37),
                    ((2, 0x64, 0), 60), ((2, 0x2C, 0), 32), ((2, 4, 3), 0), ((3, 4, 0), 0), ((1, 0x33, 0), 59),
                    ((2, 0x33, 0), 0), ((2, 0x2E, 1), 0), ((2, 0x32, 0), 0)):
        worked("18", "place(%d, %d, %d) is %d" % (a + (want,)), place(*a), want)
    said = {0x1E: "1!|", 0x1F: '2"@', 0x20: "3\0#", 0x21: "4$~", 0x23: "6&\0", 0x24: "7/\0", 0x25: "8(\0",
            0x26: "9)\0", 0x27: "0=\0", 0x2D: "'?\0", 0x2E: "\0\0\0", 0x30: "+*]", 0x31: "\0\0}", 0x32: "\0\0}",
            0x33: "\0\0\0", 0x35: "\0\0\\", 0x36: ",;\0", 0x37: ".:\0", 0x38: "-_\0", 0x64: "<>\0"}
    for u, chars in sorted(said.items()):
        worked("18", "row 0x%02X read as characters is its numbers" % u, list(ES_ROWS[u]), [ord(c) for c in chars])
    worked("18", "row 0x2F is the grave and circumflex dead keys and [", list(ES_ROWS[0x2F]), [128, 129, 91])
    worked("18", "row 0x34 is the acute and diaeresis dead keys and {", list(ES_ROWS[0x34]), [130, 131, 123])
    worked("18", "there are 22 rows", len(ES_ROWS), 22)

    # ---- held out
    t = st.p("every_usage_of_the_spanish_layout")
    for u in range(-1, 104):
        t.check(" && ".join("keymap.place(2, %s, %d) == %d" % (ci(u), c, place(2, u, c)) for c in range(3)))
    t = st.p("columns_and_usages_that_do_not_exist")
    for col in (-1, 3, 4, 255, MAXI, MINI):
        for u in (4, 0x1E, 0x2C, 0x2F, 0x31, 0x64):
            t.call(place, 2, u, col)
    for u in (0, 3, 101, 102, 228, 256 + 0x1E, 256 + 0x2F, -4, -0x2F, MAXI, MINI):
        for col in (0, 1, 2):
            t.call(place, 2, u, col)
    t = st.p("the_whole_spanish_layout_and_around_it")
    place_sum_lines(t, 2)
    t = st.p("the_us_layout_is_as_it_was")
    place_sum_lines(t, 1)
    for u in sorted(ES_ROWS):
        t.check(" && ".join("keymap.place(1, %d, %d) == %d" % (u, c, place(1, u, c)) for c in range(3)))
    t = st.p("other_layouts_still_hold_nothing")
    for layout in (0, 3, -1):
        place_sum_lines(t, layout, "s%d" % (layout + 1))
    for layout in (4, 257, 258, -2, MAXI, MINI):
        for u, col in ((4, 0), (0x1E, 1), (0x1F, 2), (0x2F, 0), (0x64, 0)):
            t.call(place, layout, u, col)

    t = st.p("row_char_in_the_spanish_layout", "a dead key, 128 to 131, types nothing")
    for usage in (0x04, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x27, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x34,
                  0x35, 0x36, 0x38, 0x64, 0x2C, 0x28):
        for mods, locks in ((0, 0), (2, 0), (0x40, 0), (0x42, 0), (0x60, 2), (0, 2), (0x20, 2), (0x40, 2)):
            t.call(row_char, usage, mods, locks, 2)
    t = st.p("row_char_every_usage_modifier_byte_and_lock")
    for layout, name in ((2, "es"), (1, "us")):
        t.raw("var %s = 0;" % name, "var u%s = 0 - 5;" % name, "while u%s < 110 {" % name,
              "var m%s = 0 - 2;" % name, "while m%s < 260 {" % name, "var l%s = 0 - 1;" % name,
              "while l%s < 10 {" % name,
              "%s = (%s * 31 + keymap.row_char(u%s, m%s, l%s, %d)) %% 1000000007;" % (name, name, name, name, name, layout),
              "l%s = l%s + 1;" % (name, name), "}", "m%s = m%s + 1;" % (name, name), "}",
              "u%s = u%s + 1;" % (name, name), "}")
        h = 0
        for u in range(-5, 110):
            for mods in range(-2, 260):
                for locks in range(-1, 10):
                    h = (h * 31 + row_char(u, mods, locks, layout)) % 1000000007
        t.check("%s == %d" % (name, h))

    t = st.p("key_bytes_in_the_spanish_layout")
    out = t.bytes("out", 5, 165)
    t.watch(samed(out))
    for usage, mods, locks, mode in ((0x04, 0, 0, 0), (0x1F, 0x40, 0, 0), (0x1F, 2, 0, 0), (0x1F, 0x41, 0, 0),
                                     (0x2F, 0, 0, 0), (0x2F, 2, 0, 0), (0x2F, 0x40, 0, 0), (0x2F, 0x50, 0, 0),
                                     (0x30, 0x41, 0, 0), (0x35, 0x41, 0, 0), (0x34, 0, 0, 0), (0x34, 0x40, 0, 0),
                                     (0x34, 0x41, 0, 0), (0x33, 0, 0, 0), (0x33, 0, 2, 0), (0x33, 2, 2, 0),
                                     (0x64, 0, 0, 0), (0x64, 2, 0, 0), (0x64, 1, 0, 0), (0x38, 0x12, 0, 0),
                                     (0x2D, 2, 0, 0), (0x2D, 0x11, 0, 0), (0x21, 0x40, 2, 0), (0x04, 0x40, 0, 0),
                                     (0x04, 2, 2, 0), (0x28, 0x40, 0, 0), (0x52, 0, 0, 1), (0x59, 0, 1, 0),
                                     (0x59, 0, 0, 1), (0x2C, 1, 0, 0), (0x2C, 0x40, 0, 0), (0x1E, 0x40, 0, 0)):
        t.call(key_bytes, usage, mods, locks, 2, mode, out)
    t = st.p("key_bytes_every_key_in_both_layouts")
    o4 = key_sum_lines(t, 2, 0, 104, 0, 256, 0, 8)
    t.raw("var us = 0;", "var uu = 0;", "while uu < 104 {", "var mm = 0;", "while mm < 256 {",
          "let k = keymap.key_bytes(uu, mm, 2, 1, 1, o4);",
          "us = (us * 31 + k + int_of(o4[0])) % 1000000007;", "mm = mm + 1;", "}", "uu = uu + 1;", "}")
    h = 0
    for u in range(104):
        for mods in range(256):
            k = key_bytes(u, mods, 2, 1, 1, o4.data)
            h = (h * 31 + k + o4.data[0]) % 1000000007
    t.check("us == %d" % h)

    t = st.p("a_spanish_keyboard_typing", "a block begun with layout 2: AltGr and 2 is @")
    blk = t.ints("blk", 102, 0)
    rep = t.bytes("rep", 8, 0)
    t.do(begun, blk, 0, 2, 0, 500, 50)
    t.watch(mixed(blk))
    for i, text in enumerate(("40001f0000000000", "0000000000000000", "0000330000000000", "00002f0000000000",
                              "0200640000000000", "0000000000000000", "0000040000000000")):
        t.hex(rep, 0, text)
        t.call(fed, blk, 0, rep, 8, 10 * i, also=[cells(blk, 10, 13)])
    for now in (559, 560, 610):
        t.call(ticked, blk, 0, now)
    t.check(cells(blk, 12, 19))
    STEPS.append(st)



# ====================================================================================
# Writing the files, and the checks
# ====================================================================================

ALL = [step01, step02, step03, step04, step05, step06, step07, step08, step09, step10, step11, step12, step13,
       step14, step15, step16a, step16b, step17, step18]
ENV = dict(os.environ, TMPDIR=os.path.join(SCRATCH, "tmp"))


def fmt(path):
    if os.path.exists(CANCHO):
        subprocess.run([CANCHO, "fmt", path], check=True, env=ENV, capture_output=True)


def shown_rules(st, md, block):
    """The limits a shown part must keep."""
    problems = []
    if len(md.encode()) > 4000:
        problems.append("shown/%s.md is %d bytes (over 4,000)" % (st.n, len(md.encode())))
    spec = os.path.join(RUN, "spec", "%s.md" % st.n)
    if os.path.exists(spec):
        total = os.path.getsize(spec) + len(md.encode())
        if total >= 12000:
            problems.append("request %s with its shown part is %d bytes" % (st.n, total))
    for lit in re.findall(r'"((?:[^"\\]|\\.)*)"', block):
        if len(lit) > 80:
            problems.append("a literal of %d bytes in shown/%s.md" % (len(lit), st.n))
    for line in block.split("\n"):
        if longest_run(line.strip()) > 20:
            problems.append("a run of %d in shown/%s.md: %s" % (longest_run(line.strip()), st.n, line.strip()[:60]))
    return problems


def run_test(test_path, src_dir, mods):
    """(compiled, passed, how many tests passed, how many failed, the output)."""
    cmd = [CANCHO, "test", "--std", test_path] + [os.path.join(src_dir, m + ".cho") for m in mods]
    p = subprocess.run(cmd, env=ENV, capture_output=True, text=True, cwd=WORK)
    text = p.stdout + p.stderr
    compiled = re.search(r"running \d+ tests?", text) is not None
    ok = len(re.findall(r"^test \S+ \.\.\. ok", text, re.M))
    bad = len(re.findall(r"^test \S+ \.\.\. FAILED", text, re.M))
    return compiled, compiled and p.returncode == 0, ok, bad, text


def check(src_dir, want_fail):
    """Every shown test and every proof against the sources in src_dir."""
    tests = os.path.join(WORK, "tests")
    os.makedirs(tests, exist_ok=True)
    held = 0
    for st in STEPS:
        sp = os.path.join(tests, st.test_name())
        pp = os.path.join(tests, st.proof_name())
        shutil.copyfile(os.path.join(HERE, "shown", st.test_name()), sp)
        shutil.copyfile(os.path.join(HERE, "proofs", st.proof_name()), pp)
        fs = subprocess.run([CANCHO, "fmt", "--check", sp, pp], env=ENV, capture_output=True).returncode == 0
        sc, sok, s_ok, s_bad, stext = run_test(sp, src_dir, st.sources())
        pc, pok, p_ok, p_bad, ptext = run_test(pp, src_dir, st.sources())
        if want_fail:
            good = sc and pc and not pok and not sok and fs
            line = ("step %-3s shown compiles: %s (fails on the stubs: %s)   proof compiles: %s, fails: %s "
                    "(%d of its %d tests pass on the stubs)   fmt --check: %s"
                    % (st.n, sc, not sok, pc, not pok, p_ok, p_ok + p_bad, fs))
        else:
            good = sc and pc and pok and sok and fs
            line = ("step %-3s shown passes: %s   proof passes: %s (%d of %d)   fmt --check: %s"
                    % (st.n, sok, pok, p_ok, p_ok + p_bad, fs))
        print(line)
        if not good:
            for text in (stext, ptext):
                bad_lines = [ln for ln in text.split("\n") if "error" in ln or "FAILED" in ln]
                print("      " + "\n      ".join(bad_lines[:12]))
        held += 1 if good else 0
    print("%d of %d steps: both held" % (held, len(STEPS)))


def main():
    for f in ALL:
        f()
    os.makedirs(os.path.join(HERE, "shown"), exist_ok=True)
    os.makedirs(os.path.join(HERE, "proofs"), exist_ok=True)
    problems = []
    for st in STEPS:
        sp = os.path.join(HERE, "shown", st.test_name())
        pp = os.path.join(HERE, "proofs", st.proof_name())
        with open(sp, "w") as f:
            f.write(st.shown_file())
        with open(pp, "w") as f:
            f.write(st.proof_file())
        fmt(sp)
        fmt(pp)
        text = open(sp).read()
        head = re.match(r"edition 12;\n\n(?:import [^\n]+\n)+\n", text)
        block = text[head.end():]
        md = st.section(block)
        with open(os.path.join(HERE, "shown", "%s.md" % st.n), "w") as f:
            f.write(md)
        problems += shown_rules(st, md, block)
        print("step %-3s shown %5d bytes, %3d examples   proof %6d bytes, %4d examples in %2d tests"
              % (st.n, len(md.encode()), sum(t.asserts for t in st.shown), os.path.getsize(pp),
                 sum(t.asserts for t in st.proof), len(st.proof)))
    print()
    print("The requests' hand-worked examples, in this implementation:")
    for step, what, got, want, same in WORKED:
        if not same:
            print("  WRONG  %s: %s -- this implementation gives %r" % (step, what, got))
    print("  %d examples checked, %d wrong" % (len(WORKED), sum(1 for w in WORKED if not w[4])))
    for p in problems:
        print("PROBLEM: " + p)
    if "--check" in sys.argv:
        src = os.path.join(WORK, "src")
        os.makedirs(src, exist_ok=True)
        for name in os.listdir(os.path.join(RUN, "stub", "src")):
            shutil.copyfile(os.path.join(RUN, "stub", "src", name), os.path.join(src, name))
        print()
        print("Against the stubs:")
        check(src, True)
    if "--ref" in sys.argv:
        print()
        print("Against the judge's own cancho implementation (judgework/ref):")
        check(os.path.join(WORK, "ref"), False)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
