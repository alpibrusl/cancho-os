#!/usr/bin/env python3
"""The numbers tests/tof_test.cho holds src/tof.cho to, written a second time (docs/range.md).

    python3 tests/tof_gen.py > tests/tof_cases.cho

Nothing here is src/tof.cho's. The table is typed by register number, the registers STMicroelectronics' driver
(vl53l4cd_api, the "ULD") gives a value other than 0, where tof.cho holds it packed in order; the timing budget is
that driver's VL53L4CD_SetRangeTiming for a sensor that measures without a pause, with C's 32 bits; the status is
its `status_rtn` table as a list.
"""

TABLE = {0x2d: 0x12, 0x30: 0x11, 0x31: 0x02, 0x33: 0x02, 0x34: 0x08, 0x36: 0x08, 0x37: 0x10, 0x38: 0x01, 0x39: 0x01,
         0x3e: 0xff, 0x40: 0x0f, 0x46: 0x20, 0x47: 0x0b, 0x4a: 0x02, 0x4b: 0x14, 0x4c: 0x21, 0x4f: 0x05, 0x54: 0xc8,
         0x57: 0x38, 0x58: 0xff, 0x59: 0x01, 0x5b: 0x08, 0x5e: 0x01, 0x5f: 0xcc, 0x60: 0x07, 0x61: 0x01, 0x62: 0xf1,
         0x63: 0x05, 0x65: 0xa0, 0x67: 0x80, 0x68: 0x08, 0x69: 0x38, 0x6e: 0x0f, 0x6f: 0x89, 0x77: 0x01, 0x78: 0x07,
         0x79: 0x05, 0x7a: 0x06, 0x7b: 0x06, 0x7e: 0x02, 0x7f: 0xc7, 0x80: 0xff, 0x81: 0x9b, 0x85: 0x01}
FIRST, LAST = 0x2d, 0x87

STATUS = [255, 255, 255, 5, 2, 4, 1, 7, 3, 0, 255, 255, 9, 13, 255, 255, 255, 255, 10, 6, 255, 255, 11, 12]

M = 0xffffffff


def word(macro_period_us, timing_budget_us, by):
    tmp = (macro_period_us * by) & M
    if tmp >> 6 == 0:  # an oscillator no part has: the driver would divide by 0 here, and tof.cho says -1
        return -1
    ls = (((timing_budget_us + ((tmp >> 6) >> 1)) & M) // (tmp >> 6) - 1) & M
    ms = 0
    while ls & 0xffffff00:
        ls >>= 1
        ms += 1
    return ((ms << 8) + (ls & 0xff)) & 0xffff


def budget(osc, ms):
    """RANGE_CONFIG_A and RANGE_CONFIG_B for `ms` milliseconds with no pause between measurements."""
    macro_period_us = ((2304 * (0x40000000 // osc)) & M) >> 6
    timing_budget_us = ((ms * 1000 - 2500) << 12) & M
    return word(macro_period_us, timing_budget_us, 16), word(macro_period_us, timing_budget_us, 12)


def chain(name, pairs, otherwise):
    out = ["pub fn %s(i: int) -> [] int {" % name]
    for k, v in pairs:
        out += ["    if i == %d {" % k, "        return %d;" % v, "    }"]
    out += ["    return %d;" % otherwise, "}", ""]
    return out


def main():
    lines = ["edition 14;", "", "module tof_cases;", "",
             "// Made by tests/tof_gen.py: do not change it by hand (CI compares it with what the script prints).", ""]
    lines += chain("table", [(r - FIRST, TABLE.get(r, 0)) for r in range(FIRST, LAST + 1) if TABLE.get(r, 0)], 0)
    lines += ["pub fn table_count() -> [] int {", "    return %d;" % (LAST - FIRST + 1), "}", ""]
    cases = [(osc, ms) for osc in (48250, 46000, 50000, 44000, 52000, 1, 65535, 30000, 300, 500) for ms in (10, 20, 33, 50, 100, 200)]
    lines += ["pub fn budgets() -> [] int {", "    return %d;" % len(cases), "}", ""]
    lines += chain("budget_oscillator", [(i, c[0]) for i, c in enumerate(cases)], -1)
    lines += chain("budget_ms", [(i, c[1]) for i, c in enumerate(cases)], -1)
    lines += chain("budget_a", [(i, budget(*c)[0]) for i, c in enumerate(cases)], -1)
    lines += chain("budget_b", [(i, budget(*c)[1]) for i, c in enumerate(cases)], -1)
    lines += chain("status", [(raw, STATUS[raw & 31] if raw & 31 < 24 else raw & 31) for raw in range(64)], -1)
    print("\n".join(lines).rstrip("\n"))


if __name__ == "__main__":
    main()
