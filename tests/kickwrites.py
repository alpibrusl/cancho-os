"""The kick's wire as the emulator saw it (docs/training.md, 5.1; src/kick.cho). Test code only.

Reads a file made by `PINLOG=file ./test.sh ...` (QEMU's trace of every write to a device's registers) and prints one
line for each write to the pins' registers that touches GPIO 23: `out` and `in` (its function word, GPFSEL2), `high`
(GPSET0) and `low` (GPCLR0). The last line counts them and says whether, between an `out` and the next `in`, the pin
only ever changed by turns. It is the emulator's account, not the kernel's: the kernel is not asked.

    python3 tests/kickwrites.py pins.log
"""
import re, sys

PIN = 23
line_re = re.compile(r"memory_region_ops_write .* addr (0x[0-9a-f]+) value (0x[0-9a-f]+) size (\d+) name '([^']*)'")
out = []
other = 0
for line in open(sys.argv[1], errors="replace"):
    m = line_re.search(line)
    if not m or "gpio" not in m.group(4):
        continue
    addr, value = int(m.group(1), 16) & 0xff, int(m.group(2), 16)
    if addr == 0x08:
        f = value >> 9 & 7
        out.append("out" if f == 1 else "in" if f == 0 else "function-%d" % f)
    elif addr == 0x1c and value >> PIN & 1:
        out.append("high")
    elif addr == 0x28 and value >> PIN & 1:
        out.append("low")
    elif addr in (0x1c, 0x28) or (addr == 0x08):
        other += 1
    if addr in (0x1c, 0x28) and value & ~(1 << PIN):
        other += 1
for o in out:
    print(o)
asked = False
level = 0
turns = True
outside = 0
edges = 0
for o in out:
    if o == "out":
        asked = True
        level = 0
    elif o == "in":
        asked = False
    elif o in ("high", "low"):
        want = 1 if o == "high" else 0
        if not asked:
            # the one `low` written just before the pin is made an output is the pin's first level, not an edge
            outside += 1
        elif want == level:
            turns = False
        else:
            edges += 1
        level = want
print("%d writes to the pin's registers: %d out, %d in, %d edges while asked for, %d writes of a level while not, by turns %s, %d writes to other pins"
      % (len(out), out.count("out"), out.count("in"), edges, outside, "yes" if turns else "NO", other))
