#!/usr/bin/env python3
"""The judge of `range` (docs/range.md), in QEMU's Pi 4: ./range.sh runs this twice.

    python3 tests/range.py make DIR             the stand-ins for a sensor, one file each
    python3 tests/range.py judge DIR            what the kernel said and what it wrote to each

QEMU has no VL53L4CD. What stands at 0x29 is a memory chip of 4,096 bytes with the sensor's way of being talked to (a
register's number in two bytes, then bytes): it answers with what its file holds and keeps what is written, so the
file afterwards is every register the kernel left changed. It measures nothing: the distance it "reads" was put in
its file here. What this judges is the bus and the order of the maker's driver, written a second time in tof_gen.py;
only a real sensor can say whether a distance is right.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tof_gen  # noqa: E402

SIZE = 4096
OSC = 48250


def sensor(model=0xebaa, booted=3, status=9, distance=123, sigma4=8, signal8=565, spads=16, osc=OSC):
    b = bytearray(SIZE)
    b[0x10f:0x111] = model.to_bytes(2, "big")
    b[0xe5] = booted
    b[0x06:0x08] = osc.to_bytes(2, "big")
    b[0x89] = status
    b[0x8c:0x8e] = (spads * 256).to_bytes(2, "big")
    b[0x8e:0x90] = signal8.to_bytes(2, "big")
    b[0x92:0x94] = sigma4.to_bytes(2, "big")
    b[0x96:0x98] = distance.to_bytes(2, "big")
    return b


CASES = {
    "good": dict(),
    "far": dict(distance=1087, sigma4=31, signal8=41, spads=5),
    "other": dict(model=0xeacc),
    "asleep": dict(booted=0),
    "nothing": dict(status=7),
    "warned": dict(status=6, distance=40),
    "dark": dict(spads=0),
    "clock": dict(osc=0),
}


def started(before, osc=OSC):
    """The file of a sensor the kernel started, measured once with and stopped, by the maker's driver's order."""
    b = bytearray(before)
    for r in range(tof_gen.FIRST, tof_gen.LAST + 1):
        b[r] = tof_gen.TABLE.get(r, 0)
    b[0x08] = 0x09
    b[0x0b] = 0
    b[0x24:0x26] = (0x500).to_bytes(2, "big")
    b[0x6c:0x70] = bytes(4)
    a, bb = tof_gen.budget(osc, 50)
    b[0x5e:0x60] = a.to_bytes(2, "big")
    b[0x61:0x63] = bb.to_bytes(2, "big")
    b[0x86] = 1
    b[0x87] = 0
    return b


def table_only(before):
    """A sensor given its table, measured once to set its voltage and stopped; its timing never set."""
    b = bytearray(before)
    for r in range(tof_gen.FIRST, tof_gen.LAST + 1):
        b[r] = tof_gen.TABLE.get(r, 0)
    b[0x08] = 0x09
    b[0x0b] = 0
    b[0x24:0x26] = (0x500).to_bytes(2, "big")
    b[0x86] = 1
    b[0x87] = 0
    return b


def differs(got, want):
    return ["0x%03x is 0x%02x, not 0x%02x" % (i, got[i], want[i]) for i in range(SIZE) if got[i] != want[i]][:4]


def main():
    if sys.argv[1] == "make":
        for name, kw in CASES.items():
            open(os.path.join(sys.argv[2], name + ".img"), "wb").write(sensor(**kw))
        return 0
    d = sys.argv[2]
    bad = 0

    def check(name, why):
        nonlocal bad
        print(("ok    " if not why else "FAILS ") + name + ("" if not why else ": " + "; ".join(why)))
        bad += 1 if why else 0

    def said(name):
        text = open(os.path.join(d, name + ".txt")).read().replace("\r", "")
        return [l for l in text.split("\n") if l.startswith("range: ")]

    def file(name):
        return open(os.path.join(d, name + ".img"), "rb").read()

    def case(name, line, after, lines=1):
        why = []
        got = said(name)
        if got != [line] * lines:
            why.append("it said %r" % got)
        why += differs(file(name), after)
        check(name, why)

    good = sensor(**CASES["good"])
    case("good", "range: 123 mm, status 0, sigma 2 mm, signal 4520 kcps, 16 spads", started(good), 2)
    case("far", "range: 1087 mm, status 0, sigma 7 mm, signal 328 kcps, 5 spads", started(sensor(**CASES["far"])))
    case("warned", "range: 40 mm, status 1, sigma 2 mm, signal 4520 kcps, 16 spads", started(sensor(**CASES["warned"])))
    case("nothing", "range: no distance (status 7)", started(sensor(**CASES["nothing"])))
    case("dark", "range: no distance (status 0)", started(sensor(**CASES["dark"])))
    case("other", "range: what answers at 0x29 is not a VL53L4CD: it says eacc", sensor(**CASES["other"]))
    case("asleep", "range: the part did not say it had started (a second passed)", sensor(**CASES["asleep"]))
    case("clock", "range: the part's timing could not be set (its oscillator reads 0)", table_only(sensor(**CASES["clock"])))
    for name, line in (("absent", "range: nothing answers at 0x29 on pins 3 and 5"),
                       ("pi3", "range: a distance sensor on a Pi 4's I2C pins (3 and 5); this board has none"),
                       ("virt", "range: a distance sensor on a Pi 4's I2C pins (3 and 5); this board has none")):
        got = said(name)
        check(name, [] if got == [line] else ["it said %r" % got])

    # every register the board wrote while `range` ran, as the emulator saw it: the pins' function word and the
    # controller, nothing else of the pins (the arm's supply is held by GPIO 23, in another word)
    why = []
    pins, bus = [], []
    for l in open(os.path.join(d, "pins.log")):
        m = re.search(r"addr (0x[0-9a-f]+) value (0x[0-9a-f]+) size (\d+) name '([^']+)'", l)
        if not m:
            continue
        addr, value = int(m.group(1), 16), int(m.group(2), 16)
        if 0xfe200000 <= addr < 0xfe200100:
            pins.append((addr, value))
        if "i2c" in m.group(4):
            bus.append((addr, value))
    at = [i for i, (a, v) in enumerate(pins) if a == 0xfe200000]
    if not at:
        why.append("the pins' function word was never written")
    else:
        if any((v >> 6) & 63 != 0b100100 for a, v in pins if a == 0xfe200000):
            why.append("GPIO 2 and 3 were not given to the controller")
        if any(a != 0xfe200000 for a, v in pins[at[0]:]):
            why.append("another word of the pins was written after it")
    if not bus or any(not (0xfe804000 <= a < 0xfe804020) for a, v in bus):
        why.append("writes to a controller other than the one on pins 3 and 5")
    if any(v > 16 for a, v in bus if a == 0xfe804008):
        why.append("a message longer than the controller's queue")
    if any(v != 0x29 for a, v in bus if a == 0xfe80400c):
        why.append("a device other than 0x29 was addressed")
    check("only its own registers", why)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
