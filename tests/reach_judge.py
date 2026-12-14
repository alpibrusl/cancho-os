#!/usr/bin/env python3
"""The judge of a REACH.ELF run (docs/policy.md, slice 2), sharing no code with the program: it reads the file the
board kept, the weights and the targets it was given, and works out, cycle by cycle, what the policy should have asked
from the reading the cycle before: degrees from ticks (calibration's formula), the gripper (the chain of so101.cho's
numbers, in Python's own arithmetic), the request held (D8), the network (Python's math.tanh), the request (thousandths, 4 degrees, the box).

    python3 tests/reach_judge.py <episode file> <weights file> <so101.cho>

Prints `ok` lines, or `FAILS` and ends 1. An action within 1e-6 of a rounding boundary, or a gripper coordinate within
1e-6 um of one, is where two correct implementations may round apart: a request that differs there is counted and
named, not failed, and the judge goes on from the board's.
"""
import math, re, sys

ep_path, w_path, so_path = sys.argv[1:4]
bad = 0


def held(what, yes, shown=""):
    global bad
    print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:300]))
    bad += not yes


def rounded(x):
    return -int(0.5 - x) if x < 0 else int(x + 0.5)


# so101.cho's numbers: `if k == K && c == C { return V; }` under xyz and rpy
src = open(so_path).read()
table = {}
for name in ("xyz", "rpy"):
    body = src[src.index("pub fn %s(" % name):]
    body = body[:body.index("\n}\n")]
    for k, c, v in re.findall(r"k == (\d+) && c == (\d+) \{\s*return (-?[0-9.]+);", body):
        table[name, int(k), int(c)] = float(v)


def gripper(deg):
    m = [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]
    for k in range(6):
        r, p, y = (table.get(("rpy", k, c), 0.0) for c in range(3))
        cr, sr, cp, sp, cy, sy = math.cos(r), math.sin(r), math.cos(p), math.sin(p), math.cos(y), math.sin(y)
        R = [[cy * cp, cy * sp * sr - sy * cr, cy * sp * cr + sy * sr],
             [sy * cp, sy * sp * sr + cy * cr, sy * sp * cr - cy * sr],
             [-sp, cp * sr, cp * cr]]
        q = math.radians(deg[k]) if k < 5 else 0.0
        cq, sq = math.cos(q), math.sin(q)
        t = [[R[i][0] * cq + R[i][1] * sq, R[i][1] * cq - R[i][0] * sq, R[i][2], table.get(("xyz", k, i), 0.0)] for i in range(3)]
        t.append([0.0, 0.0, 0.0, 1.0])
        m = [[sum(m[i][c] * t[c][j] for c in range(4)) for j in range(4)] for i in range(4)]
    return [m[0][3], m[1][3], m[2][3]]


lines = open(w_path).read().split("\n")
import struct
w = [struct.unpack("<d", struct.pack("<q", int(x)))[0] for x in lines[1:] if x.strip()]
held("the weights file is the shape and 5,381 numbers", lines[0] == "policy 13 64 64 5 tanh" and len(w) == 5381, (lines[0], len(w)))
SCALE = [0.01] * 5 + [10.0] * 3 + [0.01] * 5


def act(seen):
    x = [s * k for s, k in zip(seen, SCALE)]
    at = 0
    for n_in, n_out, bent in ((13, 64, True), (64, 64, True), (64, 5, False)):
        out = []
        for r in range(n_out):
            s = 0.0
            for c in range(n_in):
                s += w[at + r * n_in + c] * x[c]
            s += w[at + n_out * n_in + r]
            out.append(math.tanh(s) if bent else s)
        at += n_out * n_in + n_out
        x = out
    return x


text = open(ep_path).read().split("\n")
head = {l.split()[0]: [int(v) for v in l.split()[1:]] for l in text[1:4] if l}
held("the file begins `reach 1 weights`, then the box, the spans and the rest pose",
     text[0].startswith("reach 1 weights ") and set(head) == {"box", "spans", "rest"}, text[:4])
box, spans, rest = head.get("box", [0] * 10), head.get("spans", [0, 1] * 5), head.get("rest", [0] * 5)
rows = [l.split() for l in text[4:] if len(l.split()) > 6 and l.split()[6] == "cycle"]
targets = [l.split() for l in text if l.startswith("target ")]
end = [l for l in text if l.startswith("end ")]
held("a line for each cycle, a line for each target and an end line", len(rows) > 0 and len(targets) > 0 and len(end) == 1,
     (len(rows), len(targets), end))
ticks = [[int(v) for v in r[8:13]] for r in rows]
asked = [[int(v) for v in r[1:6]] for r in rows]
refused = [r[13] == "refused" for r in rows]

checked = 0; near = []; wrong = []
mark_ok = True
for t in targets:
    i, mark = int(t[1]), int(t[3])
    goal = [int(v) for v in t[4:7]]
    mine = [k for k, r in enumerate(rows) if r[0] == str(i)]
    if not mine or mine[-1] + 1 != mark or rows[mine[0] - 1][0] != "0":
        mark_ok = False; continue
    req = [float(a) for a in rest]
    for k in mine:
        prev = ticks[k - 1]
        deg = [(prev[j] - (spans[j * 2] + spans[j * 2 + 1]) / 2.0) * 360.0 / 4095.0 for j in range(5)]
        g = gripper(deg)
        seen = [rounded(d * 1000.0) / 1000.0 for d in deg] + [(goal[c] - int(g[c] * 1e6)) / 1e6 for c in range(3)]
        seen += [req[j] - seen[j] for j in range(5)]      # D8: the request held less the reading
        edge = any(abs(g[c] * 1e6 - round(g[c] * 1e6)) < 1e-6 for c in range(3))
        out = act(seen)
        before = list(req)
        want = []
        for j in range(5):
            th = max(-1000, min(1000, rounded(out[j] * 1000.0)))
            edge = edge or abs(abs(out[j] * 1000.0) % 1.0 - 0.5) < 1e-6
            r = req[j] + th / 1000.0 * 4.0
            r = min(max(r, float(box[j * 2])), float(box[j * 2 + 1]))
            req[j] = r
            want.append(rounded(r))
        checked += 1
        if want != asked[k]:
            (near if edge else wrong).append((k, want, asked[k]))
            req = [float(a) for a in asked[k]]
        if refused[k]:
            req = before
held("each target's cycles follow a hold at rest, and its mark is the cycles before its reach ended", mark_ok)
held("every request the policy asked (%d) is the one worked out here from the reading before it (%d at a rounding edge)"
     % (checked, len(near)), not wrong and checked > 0, wrong[:3])
held("the holds and the walks home ask the rest pose, or step toward it at most 2 degrees a joint",
     all(r[0] != "0" or a == rest or k == 0 or all(abs(a[j] - asked[k - 1][j]) <= 2 for j in range(5))
         for k, (r, a) in enumerate(zip(rows, asked))))
sys.exit(1 if bad else 0)
