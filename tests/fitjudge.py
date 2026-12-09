#!/usr/bin/env python3
"""The judge of train/fit.cho (docs/stage0.md): it shares no code with the fit.

    python3 tests/fitjudge.py build/fit [<the episode held out> <an episode to fit on> ...]

With no episodes it makes its own: an arm whose joints follow a model this file chose, written as episodes' files,
which the fit must explain. With episodes (the bench's, which are not in the repository) it
also holds the fit's numbers for them to its own arithmetic. Prints one line a check, `ok` or `FAILS`, exits 1 if
any failed.
"""
import os
import random
import subprocess
import sys
import tempfile

AHEAD = 20
DELAYS = (1, 2, 3, 4, 5)
GAINS = (1, 2, 3, 4)                      # quarters
RATES = (8, 12, 16, 20, 30, 60)
BANDS = (0, 3, 6, 10)
OFFSETS = (-24, -18, -12, -6, -3, 0, 3, 6, 12, 18, 24)

bad = 0


def held(what, yes, shown=""):
    global bad
    print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:400]))
    bad += not yes


def runs_of(path):
    """Each run of cycles that follow each other with goals written: a list of (read, goal), five numbers each."""
    runs, now = [], []
    for line in open(path).read().split("\n"):
        w = line.split()
        if len(w) == 19 and w[13] == "ok":
            now.append(([int(x) for x in w[8:13]], [int(x) for x in w[14:19]]))
        elif now:
            runs.append(now)
            now = []
    if now:
        runs.append(now)
    return runs


def step(x, asked, k, v, b):
    """One cycle of a joint, in quarter ticks."""
    e = asked * 4 - x
    if abs(e) > b * 4:
        s = min(k * (abs(e) - b * 4) // 4, v * 4)
        x += s if e > 0 else -s
    return x


def errors(files, j, model):
    """(windows, the model's summed error, the at-once model's), in quarter ticks."""
    d, k, v, b, o = model
    n = fitted = once = 0
    for path in files:
        for run in runs_of(path):
            goal = [g[j] for _, g in run]
            read = [r[j] for r, _ in run]
            for i in range(3, len(run) - AHEAD + 1):
                if goal[i] == goal[i - 1]:
                    continue
                lo = max(0, i - 8)
                x = read[lo] * 4
                for t in range(lo + 1, i + AHEAD):
                    x = step(x, goal[max(lo, t - d)] + o, k, v, b)
                at = i + AHEAD - 1
                fitted += abs(x - read[at] * 4)
                once += abs(goal[at - 1] - read[at]) * 4
                n += 1
    return n, fitted, once


def said(prog, files):
    p = subprocess.run([prog] + files, capture_output=True, text=True)
    lines = p.stdout.split("\n")
    joints = []
    for line in lines[:5]:
        w = line.split()
        if len(w) != 22 or w[0] != "joint":
            return p.returncode, None, lines
        joints.append(dict(model=tuple(int(w[i]) for i in (3, 5, 7, 9, 11)), train=(int(w[13]), int(w[14])),
                           held=(int(w[16]), int(w[17])), once=int(w[19]), ratio=int(w[21])))
    return p.returncode, joints, lines


def judge(prog, name, files, rng, others=40):
    code, joints, lines = said(prog, files)
    if joints is None:
        held(name + ": five lines, one a joint", False, lines[:6])
        return None
    held_file, train = files[:1], files[1:]
    same = []
    better = []
    for j, s in enumerate(joints):
        n, fitted, _ = errors(train, j, s["model"])
        hn, hfitted, honce = errors(held_file, j, s["model"])
        ratio = hfitted * 1000 // honce if honce else 1000
        if (n, fitted) != s["train"] or (hn, hfitted) != s["held"] or honce != s["once"] or ratio != s["ratio"]:
            same.append((j + 1, s, (n, fitted), (hn, hfitted), honce, ratio))
        # no other model of the grid, of those tried here, is better on the files it was fitted on
        d, k, v, b, o = s["model"]
        near = [(dd, k, v, b, o) for dd in DELAYS] + [(d, kk, v, b, o) for kk in GAINS] + [(d, k, vv, b, o) for vv in RATES]
        near += [(d, k, v, bb, o) for bb in BANDS] + [(d, k, v, b, oo) for oo in OFFSETS]
        near += [(rng.choice(DELAYS), rng.choice(GAINS), rng.choice(RATES), rng.choice(BANDS), rng.choice(OFFSETS)) for _ in range(others)]
        for m in near:
            if errors(train, j, m)[1] < fitted:
                better.append((j + 1, m))
    held(name + ": its windows and its three sums for each joint are this file's, to the last digit", not same, same[:2])
    held(name + ": no model of the grid tried here is better on the files it was fitted on", not better, better[:3])
    passes = all(s["ratio"] < 500 and s["held"][0] > 0 and s["train"][0] > 0 for s in joints)
    held(name + ": `pass` and status 0 when every joint's ratio is under 500, else `not` and status 1",
         (lines[5], code) == (("pass", 0) if passes else ("not", 1)), (lines[5:6], code))
    return joints


def made(path, models, seed, cycles):
    """An episode's file from an arm that is exactly the models: goals that move in small steps, as the safety core writes them."""
    rng = random.Random(seed)
    goal = [2000 + 100 * j for j in range(5)]
    x = [g * 4 for g in goal]
    past = [list(goal) for _ in range(8)]
    target = list(goal)
    lines = ["episode 1 plan MADE.PLN sha256 " + "0" * 64 + " requests 1 cycles %d" % cycles, "box 0 0 0 0 0 0 0 0 0 0"]
    for n in range(cycles):
        if n % 25 == 0:
            j = rng.randrange(5)
            target[j] = 2000 + 100 * j + rng.randrange(-150, 151)
        read = [v // 4 for v in x]
        for j in range(5):
            goal[j] += max(-9, min(9, target[j] - goal[j]))
        lines.append("%d 0 0 0 0 0 cycle %d %s ok %s" % (n + 1, 1000 + 50 * n, " ".join(map(str, read)), " ".join(map(str, goal))))
        past.append(list(goal))
        for j, (d, k, v, b, o) in enumerate(models):
            x[j] = step(x[j], past[-d][j] + o, k, v, b)
    lines.append("end plan-end cycles %d written %d refused 0" % (cycles, cycles))
    open(path, "w").write("\n".join(lines) + "\n")


def main():
    prog = sys.argv[1]
    rng = random.Random(1)
    with tempfile.TemporaryDirectory() as d:
        # an arm that is the model: whole ticks at every cycle (a gain of four quarters), so the fit can be exact
        models = [(3, 4, 12, 3, 0), (2, 4, 16, 6, -3), (4, 4, 8, 10, 12), (1, 4, 20, 0, 6), (5, 4, 30, 3, -12)]
        files = []
        for n, seed in enumerate((11, 12, 13)):
            files.append(os.path.join(d, "M%d.EP" % n))
            made(files[-1], models, seed, 1500)
        joints = judge(prog, "an arm that is the model", files, rng)
        if joints:
            # not always none at all: a window begins eight cycles back, and a goal older than that is taken as the first one's
            held("an arm that is the model: explained to under a quarter of a tick a window, on the files fitted and on the one held out",
                 all(s["train"][1] <= s["train"][0] and s["held"][1] <= s["held"][0] and s["train"][0] > 50 for s in joints), [(s["train"], s["held"]) for s in joints])
            held("an arm that is the model: the delay, the dead band and the offset found are the arm's",
                 [(s["model"][0], s["model"][3], s["model"][4]) for s in joints] == [(m[0], m[3], m[4]) for m in models], [s["model"] for s in joints])
            held("an arm that is the model: the at-once model is wrong about every joint", all(s["once"] > 0 for s in joints))
        # an arm that is at once where it is asked: nothing beats at-once, and the fit says `not`
        once = os.path.join(d, "ONCE")
        files = []
        for n, seed in enumerate((21, 22)):
            files.append(once + "%d.EP" % n)
            made(files[-1], [(1, 4, 60, 0, 0)] * 5, seed, 800)
        code, joints, lines = said(prog, files)
        held("an arm that is at once where it is asked: `not`, status 1", joints is not None and lines[5] == "not" and code == 1, (lines[:6], code))
        # a refusal in the middle ends a run: no window may cross it
        cut = os.path.join(d, "CUT.EP")
        text = open(os.path.join(d, "M0.EP")).read().split("\n")
        text[700] = "699 0 0 0 0 0 cycle 35900 2000 2100 2200 2300 2400 refused limit.joint 2"
        open(cut, "w").write("\n".join(text))
        judge(prog, "an episode with a refusal in it", [cut, os.path.join(d, "M1.EP")], rng, others=5)
        for what, words in (("no episode to fit on", [os.path.join(d, "M0.EP")]), ("a file that is not there", [os.path.join(d, "M0.EP"), os.path.join(d, "NONE.EP")])):
            p = subprocess.run([prog] + words, capture_output=True, text=True)
            held(what + ": refused, status 2, no joint's line", p.returncode == 2 and "joint 1" not in p.stdout, (p.returncode, p.stdout[:120]))
    if len(sys.argv) > 3:
        judge(prog, "the bench's episodes", sys.argv[2:], rng)
    sys.exit(1 if bad else 0)


main()
