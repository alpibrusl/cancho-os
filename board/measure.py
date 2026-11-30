#!/usr/bin/env python3
"""N8 of cancho's native-backend epic, on the board: what a kernel costs, timed from another machine.

  python3 board/measure.py LABEL [ssh options] user@host

Three rounds of: one SSH login (`ssh host about`), `sum S4COPY.ELF` (2.2 MiB on the card) and `arm pose` (the arms read through
`servo via`, and the kinematics), each a whole `ssh host command` timed from its start to its exit. Every answer is checked: `about`
names cancho-os, `sum` gives one hash and the same one each round. It also says which image the board runs (`hash KERNEL8.IMG`).
Prints one JSON line: the median, least and most of each. The board serves one SSH connection at a time: nothing else may be logged in.
cancho's docs/native-gap.md has what it measured on the owner's Pi 4, both backends.
"""
import json, statistics, subprocess, sys, time


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    label, opts, host = sys.argv[1], sys.argv[2:-1], sys.argv[-1]

    def run(cmd, limit=300):
        t = time.monotonic()
        r = subprocess.run(["ssh"] + opts + ["-o", "BatchMode=yes", host, cmd], capture_output=True, timeout=limit)
        return time.monotonic() - t, r.returncode, r.stdout.decode("utf-8", "replace")

    out = {"image": label}
    _, _, h = run("hash KERNEL8.IMG")
    out["kernel8"] = [json.loads(l)["hex"] for l in h.splitlines() if '"type":"hash"' in l]
    rounds = {"login (about)": [], "sum S4COPY.ELF": [], "arm pose": []}
    sums = set()
    for _ in range(3):
        t, s, text = run("about")
        if s != 0 or "cancho-os" not in text:
            raise SystemExit("about: " + text)
        out["about"] = text.splitlines()[0]
        rounds["login (about)"].append(t)
        time.sleep(1)
        t, s, text = run("sum S4COPY.ELF")
        hx = [l.split()[0] for l in text.splitlines() if l.strip().endswith("S4COPY.ELF")]
        if s != 0 or len(hx) != 1:
            raise SystemExit("sum: " + text)
        sums.add(hx[0])
        rounds["sum S4COPY.ELF"].append(t)
        time.sleep(1)
        t, s, text = run("arm pose")
        out["arm pose said"] = text.strip().splitlines()[-1:]
        rounds["arm pose"].append(t)
        time.sleep(1)
    if len(sums) != 1:
        raise SystemExit("sum gave different hashes: %s" % sorted(sums))
    out["sum S4COPY.ELF"] = sorted(sums)
    out["seconds (median, least, most)"] = {k: [round(statistics.median(v), 3), round(min(v), 3), round(max(v), 3)] for k, v in rounds.items()}
    print(json.dumps(out))


if __name__ == "__main__":
    main()
