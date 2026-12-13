#!/usr/bin/env python3
"""The judge of train/ep2csv.cho (docs/episode.md, section 8): it shares no code with the converter.

    python3 tests/ep2csvjudge.py build/ep2csv [<an episode's file> ...]

It makes episodes' files with every line the kernel and the two programs can write, and holds the converter's CSV, read
by Python's own csv module, to its own reading of them; then files that are not episodes, or were cut, which must give
no row at all. Files named after the converter (the bench's, which are not in the repository) are held to the same.
Prints one line a check, `ok` or `FAILS`, exits 1 if any failed.
"""
import csv
import io
import os
import random
import subprocess
import sys
import tempfile

READS = ["read%d" % j for j in range(1, 6)]
GOALS = ["goal%d" % j for j in range(1, 6)]
ASKED = ["a%d" % j for j in range(1, 6)]
COLUMNS = ["file", "kind", "source", "sha256", "request"] + ASKED + ["ms"] + READS + ["status"] + GOALS + ["rule", "joint", "error", "end"]

bad = 0


def held(what, yes, shown=""):
    global bad
    print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:600]))
    bad += not yes


def expected(path):
    """The rows a file should give, each a dict of the cells that are not empty."""
    lines = open(path).read().splitlines()
    first, last = lines[0].split(), lines[-1].split()
    rows = []
    for line in lines[1:-1]:
        w = line.split()
        if w[0] in ("box", "spans", "rest", "target"):
            continue
        r = {"file": path, "kind": first[0], "source": first[3], "sha256": first[5], "end": last[1], "request": w[0], "ms": w[7]}
        r.update(zip(ASKED, w[1:6]))
        rest = w[8:]
        if rest[0] in ("no-answer", "not-here"):
            r["status"] = rest[0]
            r.update(zip(("joint", "error"), rest[1:]))
        else:
            r.update(zip(READS, rest))
            r["status"] = rest[5]
            r.update(zip(GOALS if rest[5] == "ok" else ("rule", "joint"), rest[6:]))
        rows.append(r)
    return rows


def run(prog, paths):
    p = subprocess.run([prog] + paths, capture_output=True)
    return p.returncode, p.stdout.decode(), p.stderr.decode()


def same(prog, paths):
    """None if the CSV of these files is what this file reads in them, else what differs."""
    code, out, err = run(prog, paths)
    if code != 0 or err:
        return (code, err)
    got = list(csv.reader(io.StringIO(out, newline="")))
    if got[0] != COLUMNS:
        return got[0]
    want = [r for p in paths for r in expected(p)]
    if len(got) - 1 != len(want):
        return "%d rows, not %d" % (len(got) - 1, len(want))
    for g, r in zip(got[1:], want):
        if g != [r.get(c, "") for c in COLUMNS]:
            return g, r
    return None


def made(rng, kind, cycles):
    """An episode's lines, as programs/episode.cho or programs/reach.cho writes them."""
    def n(k, a, b):
        return " ".join(str(rng.randrange(a, b)) for _ in range(k))
    sha = "%064x" % rng.randrange(16 ** 64)
    if kind == "episode":
        lines = ["episode 1 plan P%d.PLN sha256 %s requests 9 cycles %d" % (rng.randrange(99), sha, cycles), "box " + n(10, -120, 120)]
    else:
        lines = ["reach 1 weights W%d.TXT sha256 %s targets T.TXT sha256 %s count 2" % (rng.randrange(9), sha, sha[::-1]),
                 "box " + n(10, -120, 120), "spans " + n(10, 0, 4096), "rest " + n(5, -120, 120)]
    written = refused = 0
    for i in range(cycles):
        what = rng.choice(["ok"] * 8 + ["refused"])
        if i == cycles - 1:
            what = rng.choice(["ok", "no-answer", "not-here", "refused"])
        line = "%d %s cycle %d " % (rng.randrange(0, 1000), n(5, -120, 120), 1000 + 50 * i)
        if what == "ok":
            line += n(5, 0, 4096) + " ok " + n(5, 0, 4096)
            written += 1
        elif what == "refused":
            line += n(5, 0, 4096) + " refused %s %d" % (rng.choice(["limit.joint", "collision.tower", "ik.jump"]), rng.randrange(6))
            refused += 1
        elif what == "no-answer":
            line += "no-answer %d %d" % (rng.randrange(1, 6), rng.randrange(65536))
        else:
            line += "not-here"
        lines.append(line)
    if kind == "reach":
        lines += ["target %d mark %d %s" % (t, t * 10, n(3, -400000, 400000)) for t in (1, 2)]
    lines.append("end %s cycles %d written %d refused %d" % (rng.choice(["plan-end", "no-answer", "hot.board"]), cycles, written, refused))
    return lines


def main():
    prog = os.path.abspath(sys.argv[1])
    rng = random.Random(1)
    with tempfile.TemporaryDirectory() as d:
        def keep(name, text):
            path = os.path.join(d, name)
            with open(path, "w", newline="") as f:
                f.write(text)
            return path

        files = [keep("E%d.EP" % i, "\n".join(made(rng, ("episode", "reach")[i % 2], rng.randrange(0, 200))) + "\n") for i in range(40)]
        wrong = [(p, w) for p in files for w in [same(prog, [p])] if w]
        held("forty episodes made here, one at a time: each row and each cell is this file's reading", not wrong, wrong[:1])
        held("the forty together are one table, one line of names at its top", same(prog, files) is None, same(prog, files))
        seen = {r["status"] for p in files for r in expected(p)}
        held("the four answers the kernel gives a cycle were all among them", seen == {"ok", "refused", "no-answer", "not-here"}, seen)
        odd = keep('a, "b".EP', open(files[0]).read())
        held("a file's name with a comma and quotes is one cell", same(prog, [odd]) is None, same(prog, [odd]))
        odd = keep('c"d.EP', open(files[0]).read())
        held("and a name with a quote alone", same(prog, [odd]) is None, same(prog, [odd]))
        held("the same files give the same bytes", run(prog, files[:5]) == run(prog, files[:5]))

        good = made(random.Random(7), "episode", 30)
        text = "\n".join(good) + "\n"

        def changed(at, line):
            return "\n".join(good[:at] + [line] + good[at + 1:]) + "\n"

        w = next(i for i, x in enumerate(good) if " ok " in x)
        silent = [x for x in good[:-1]] + ["3 1 2 3 4 5 cycle 9000 no-answer 2 5"]
        silent.append("end no-answer cycles %d" % (len(silent) - 2) + good[-1][good[-1].index(" written"):])
        held("a file that ends on a servo's silence is whole", same(prog, [keep("SILENT.EP", "\n".join(silent) + "\n")]) is None)
        cases = [
            ("that file with the silent cycle gone", "\n".join(silent[:-2] + silent[-1:]) + "\n", len(silent) - 1),
            ("a file cut in the middle of a line", text[:len(text) // 2], None),
            ("a file cut at the end of a line", "\n".join(good[:12]) + "\n", 12),
            ("a file without its last byte", text[:-1], len(good)),
            ("a file with a cycle's line gone", "\n".join(good[:w] + good[w + 1:]) + "\n", len(good) - 1),
            ("an empty file", "", None),
            ("a CSV", "a,b\n1,2\n", 1),
            ("a format's number that is not 1", changed(0, good[0].replace("episode 1", "episode 2")), 1),
            ("a cycle with a word that is not a number", changed(w, good[w].replace(" cycle ", " cycle x")), w + 1),
            ("a cycle whose last goal is not a number", changed(w, good[w][:-1] + "x"), w + 1),
            ("two spaces together", changed(1, good[1].replace("box ", "box  ")), 2),
            ("a cycle with a word too many", changed(w, good[w] + " 5"), w + 1),
            ("a cycle with a verdict it does not know", changed(w, good[w].replace(" ok ", " yes ")), w + 1),
            ("a line it does not know", changed(1, "bax 1 2"), 2),
            ("an empty line", changed(1, ""), 2),
        ]
        for what, body, line in cases:
            path = keep("BAD.EP", body)
            code, out, err = run(prog, [files[0], path])
            told = err.startswith("ep2csv: " + path) and err.count("\n") == 1 and (line is None or ", line %d: " % line in err)
            held(what + ": status 2, no row, not even of the good file before it, and where it is", code == 2 and out == "" and told, (code, out[:80], err))
        code, out, err = run(prog, [os.path.join(d, "NONE.EP")])
        held("a file that is not there: status 2 and no row", code == 2 and out == "" and "could not be read" in err, (code, out, err))
        up = os.path.join(d, "..", os.path.basename(d), os.path.basename(files[0]))
        for what, path in (("a path through ..", up), ("two dots inside a name", keep("A..EP", open(files[0]).read()))):
            code, out, err = run(prog, [files[0], path])
            held(what + ": status 2, no row, and a line that says so", code == 2 and out == "" and err.startswith("ep2csv: " + path) and "two dots" in err, (code, out[:80], err))
        code, out, err = run(prog, [])
        held("no file named: status 2 and how it is used", code == 2 and out == "" and err.startswith("ep2csv <"), (code, out, err))
        # an output that takes no byte, as a full disk does not
        with open(os.devnull) as shut:
            p = subprocess.run([prog] + files, stdout=shut, stderr=subprocess.PIPE)
        held("rows that cannot be written are status 1, not a short table that looks whole", p.returncode == 1 and b"could not all" in p.stderr, p)
    given = sys.argv[2:]
    if given:
        wrong = [(p, w) for p in given for w in [same(prog, [p])] if w]
        held("the %d files named: each row and each cell is this file's reading" % len(given), not wrong, wrong[:2])
    return 1 if bad else 0


sys.exit(main())
