#!/usr/bin/env python3
"""The judge of train/plan.cho (docs/stage0.md): it shares no code with the generator.

    python3 tests/planjudge.py build/plan

Runs the generator for several seeds, lengths, starts and boxes, and holds every plan to what the generator's
header says a plan is, the arm's clearance of the tower and the tray included (tests/armclear.py): every pose the arm
can pass through while it goes to a request, each joint anywhere between that request and the two before it (the
joints do not move together), on a grid of four degrees and the ends. Prints one line a check, `ok` or `FAILS`, and exits 1 if any failed.
"""
import itertools
import subprocess
import sys
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parent))
from armclear import MOUNT, clearance, points  # noqa: E402

MOST_STEP = 12      # degrees between a request and the one before, in any joint: under ik.jump's 15
MOST_CYCLES = 4000  # what EPISODE.ELF takes
MOST_REQUESTS = 1000

bad = 0


def held(what, yes, shown=""):
    global bad
    print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:300]))
    bad += not yes


def run(prog, *words):
    p = subprocess.run([prog] + [str(w) for w in words], capture_output=True)
    return p.returncode, p.stdout


def requests(out):
    lines = out.decode().split("\n")
    assert lines[-1] == "", "the last line has no end"
    return lines[0], [[int(w) for w in l.split()] for l in lines[1:-1]]


def inside_bound(degrees):
    """The gripper (the chain's last point) inside safety.cho's workspace bound, in the arm's own frame."""
    tip = [points(list(degrees))[-1][i] - MOUNT[i] for i in range(3)]
    return 0.05 <= tip[0] <= 0.45 and -0.35 <= tip[1] <= 0.35 and -0.30 <= tip[2] <= 0.50


def judge(prog, seed, cycles, start, box, way_in=()):
    name = "seed %d, %d cycles, box %s" % (seed, cycles, " ".join(map(str, box))) + (" in %s" % " ".join(map(str, way_in)) if way_in else "")
    code, out = run(prog, seed, cycles, *start, *box, *way_in)
    if code != 0:
        held(name + ": a plan is made", False, (code, out[:200]))
        return None
    head, reqs = requests(out)
    why = []
    if head != "# plan 1 seed %d cycles %d start %s box %s" % (seed, cycles, " ".join(map(str, start)), " ".join(map(str, box))) + (" in %s" % " ".join(map(str, way_in)) if way_in else ""):
        why.append("the first line: " + head)
    if any(len(r) != 6 for r in reqs):
        why.append("a line that is not five angles and a count")
    else:
        if not 1 <= len(reqs) <= MOST_REQUESTS:
            why.append("%d requests" % len(reqs))
        total = sum(r[5] for r in reqs)
        if total > cycles or total > MOST_CYCLES:
            why.append("%d cycles, over what was asked" % total)
        if cycles >= 600 and total < cycles * 3 // 4:
            why.append("%d cycles of %d: a quarter of the time is not used" % (total, cycles))
        if any(r[5] < 1 for r in reqs):
            why.append("a request held no cycle")
        before = list(start)
        for n, r in enumerate(reqs):
            for j in range(5):
                if not min(box[2 * j], start[j]) <= r[j] <= max(box[2 * j + 1], start[j]):
                    why.append("request %d, joint %d: %d is outside the box and not on the walk to it" % (n + 1, j + 1, r[j]))
                if abs(r[j] - before[j]) > MOST_STEP:
                    why.append("request %d, joint %d: %d from the one before" % (n + 1, j + 1, r[j] - before[j]))
            before = r[:5]
        seen = [list(start), list(start)]
        for n, r in enumerate(reqs):
            three = seen[-2:] + [r[:5]]
            axes = []
            for j in range(5):
                lo, hi = min(p[j] for p in three), max(p[j] for p in three)
                axes.append(sorted(set(list(range(lo, hi, 4)) + [hi])))
            least = min(clearance(list(p)) for p in itertools.product(*axes))
            if least < -1e-4:
                why.append("request %d: the arm can hit the tower or the tray on the way to it (%.1f mm)" % (n + 1, least * 1000))
                break
            if not inside_bound(r[:5]):
                why.append("request %d: the gripper is outside the safety core's workspace bound" % (n + 1))
                break
            seen.append(r[:5])
        if reqs[0][:5] != list(start) or reqs[-1][:5] != list(start):
            why.append("it does not begin and end where the arm is")
        # the walk in and the walk out are each one run of requests outside the box, at the two ends, getting no further from it
        away = [any(not box[2 * j] <= r[j] <= box[2 * j + 1] for j in range(5)) for r in reqs]
        first_in = away.index(False) if False in away else len(away)
        last_in = len(away) - 1 - away[::-1].index(False) if False in away else -1
        if any(away[first_in:last_in + 1]):
            why.append("a request leaves the box between the walk in and the walk out")
        far = [sum(max(box[2 * j] - r[j], r[j] - box[2 * j + 1], 0) for j in range(5)) for r in reqs]
        if any(far[i] > far[i - 1] for i in range(1, first_in)) or any(far[i] < far[i - 1] for i in range(last_in + 2, len(far))):
            why.append("the walk does not go straight to the box, or straight back")
        if cycles >= 2000 and sum(r[5] for r, o in zip(reqs, away) if not o) * 2 < cycles:
            why.append("under half of a long plan is inside the box")
        long = sum(1 for r in reqs if r[5] >= 20)
        if long * 2 < len(reqs):
            why.append("%d of %d requests held a second: under half" % (long, len(reqs)))
        for j in range(5):
            if box[2 * j] < box[2 * j + 1] and cycles >= 2000 and len(set(r[j] for r in reqs)) < 3:
                why.append("joint %d is asked fewer than three angles in a long plan" % (j + 1))
    held(name + ": inside the box or on the walk to it, in steps, from the start and back to it, within the cycles", not why, why[:4])
    return out


def main():
    prog = sys.argv[1]
    rest = (3, -101, 97, -94, 9)
    small = (-3, 9, -104, -98, 93, 100, -98, -90, 0, 40)
    wide = (-40, 40, -104, -60, 60, 100, -98, -50, -60, 60)
    plans = {}
    for seed in (0, 1, 2, 7, 12345, 999999):
        for cycles in (300, 600, 4000):
            plans[(seed, cycles)] = judge(prog, seed, cycles, rest, small)
    for seed in (3, 4):
        judge(prog, seed, 4000, (0, -80, 80, -70, 0), wide)
    judge(prog, 5, 4000, (0, -104, 100, -98, 0), wide)           # the arm at three of the box's edges (no corner is clear)
    basket = (9, 30, -92, -54, 0, 66, 75, 100, -20, 40)              # round 6's box over the basket (docs/rounds.md, D3)
    ready = (19, -59, 42, 85, 8)  # a way in one joint at a time reaches from rest; ready (29 and 97) does not: the elbow
    # down first brings the gripper 41 mm from the base, under the workspace bound (2026-12-11, on the arm)
    code, out = run(prog, 12, 4000, 4, -101, 96, -95, 8, *basket, 19, -59, 29, 97, 8)
    held("the basket's box by way of ready: exit 3, and no plan", code == 3 and not out.startswith(b"# plan"), (code, out[:120]))
    for seed in (9, 10):                                          # from rest, in through its ready pose
        judge(prog, seed, 4000, (4, -101, 96, -95, 8), basket, ready)
    code, out = run(prog, 9, 4000, 4, -101, 96, -95, 8, *basket)  # from rest, the nearest point of the box: not clear
    held("the basket's box from rest with no way in: exit 3, and no plan", code == 3 and not out.startswith(b"# plan"), (code, out[:120]))
    code, out = run(prog, 5, 4000, 40, -60, 100, -50, 60, *wide)  # a corner where the arm hits the tray
    held("the arm where it hits the tower or the tray: exit 3, and no plan", code == 3 and not out.startswith(b"# plan"), (code, out[:120]))
    for seed in (8, 9):
        judge(prog, seed, 4000, rest, (-10, 18, -92, -80, 75, 87, -86, -74, -20, 40))  # the arm at rest, the box a working pose
    judge(prog, 10, 600, rest, (-10, 18, -60, -40, 40, 60, -50, -30, -20, 40))        # and one far away
    judge(prog, 6, 2000, rest, (3, 3, -101, -101, 97, 97, -94, -94, 0, 40))  # a box one joint wide
    again = run(prog, 1, 4000, *rest, *small)[1]
    held("the same arguments give the same bytes", again == plans[(1, 4000)] and again)
    held("another seed gives another plan", len(set(plans[(s, 4000)] for s in (0, 1, 2, 7, 12345, 999999))) == 6)
    for what, words in (("too few words", (1, 600) + rest),
                        ("a joint's least over its most", (1, 600) + rest + (9, -3) + small[2:]),
                        ("more cycles than an episode takes", (1, 4001) + rest + small),
                        ("too few cycles to go anywhere and come back", (1, 299) + rest + small),
                        ("a word that is not a number", (1, 600, "3x") + rest[1:] + small),
                        ("a way in outside the box", (1, 600) + rest + small + (3, -101, 97, -94, 41))):
        code, out = run(prog, *words)
        held(what + ": refused, and no plan", code == 2 and not out.startswith(b"# plan"), (code, out[:120]))
    sys.exit(1 if bad else 0)


main()
