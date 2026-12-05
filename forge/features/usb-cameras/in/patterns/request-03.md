# Keyboard driver step 03: one slot judged

`src/kbd_drive.cho`, module `kbd_drive`: one function **added** to the file. Nothing that is in the file is
changed. The module imports nothing and holds nothing; the effect row is `[]`.

The module is the deciding half of a USB keyboard's driver: it keeps a state, and another part of the kernel
does what it says. While the state is 1 (looking), that part asks the USB layer about each **slot**, 1 to 63,
in turn, and tells this function what came back; this function says whether the slot holds the keyboard.

The module keeps everything in a **block of 16 words** of a slice of numbers `d` the caller owns, beginning
at the place `at` the caller names (word `i` is `d[at + i]`):

| word | holds |
|---|---|
| 0 | the state: 0 off, 1 looking, 2 found, 3 opened, 4 idle asked, 5 reading, 6 ended |
| 1 to 6 | the keyboard: slot, configuration value, interface, endpoint's address, packet size, interval byte |
| 7 | flags, added together: 1 lamps due, 2 lamps refused, 4 idle stalled, 8 protocol stalled |
| 8 | errors in a row |
| 9 | the millisecond of the last poll |
| 10 | why: the layer's answer that ended it or lost it (0 none) |
| 11 | reports taken |
| 12 to 15 | settings: layout, mode, delay, period |

**In the file already, to be used here:** `inside(d, at)`, true when the block's 16 words are inside `d`
(`at >= 0` and `at <= len(d) - 16`). Also there: `begin(d, at)` (words 0 to 11 zero, the settings 1, 0, 500,
50) and `word(d, at, i)`.

```
pub fn found[&d, &m](d: &!d [int], at: int, slot: int, n: int, kb: int, m: &m [int]) -> [] int
```

`found(d, at, slot, n, kb, m)`: `n` is what the layer answered when asked for the slot's configuration (a
count of bytes, or a negative number); `kb` is what another module answered when asked whether those bytes
are a keyboard (any negative number when it was not asked or said no); `m` holds that module's five numbers:
the configuration value, the interface, the endpoint's address, its packet size, its interval byte.

**The order is the rule.** The first of these that fits decides, and nothing after it is looked at:

| # | when | answer | changed |
|---|---|---|---|
| 1 | the block is not inside the slice | **-1** | nothing |
| 2 | the state (word 0) is not 1 | **-2** | nothing |
| 3 | `slot < 1` or `slot > 63` | **-3** | nothing |
| 4 | `n` is -1 (the controller was started over) | **2**: stop asking | word 10 becomes -1; nothing else (the state stays 1) |
| 5 | `n < 0`, or `kb < 0` | **0**: the next slot | nothing |
| 6 | `len(m) < 5` | **-4** | nothing |
| 7 | `m[0]` outside 0 to 255, or `m[1]` outside 0 to 255, or `m[2]` outside 129 to 143, or `m[3]` outside 1 to 1024, or `m[4]` outside 0 to 255 | **0**: the next slot | nothing |
| 8 | otherwise | **1**: taken, stop asking | word 1 becomes `slot`, words 2 to 6 become `m[0]` to `m[4]`, the state becomes 2; nothing else |

So `m` is not read, and its length not judged, before rule 6: with `n` of -1, or `n` or `kb` negative, a
short `m` is no refusal. `n` of 0 and `kb` of 0 are not negative: they go on to rule 6. `m` is only read.

| before | call | answer | after |
|---|---|---|---|
| state 0 | `found(d, at, 0, -1, 1, short)` | -2 | nothing changed |
| state 1 | `found(d, at, 0, -1, 1, short)` | -3 | nothing changed |
| state 1 | `found(d, at, 1, -2, 1, short)` | 0 | nothing changed |
| state 1 | `found(d, at, 1, 34, -3, short)` | 0 | nothing changed |
| state 1 | `found(d, at, 1, 34, 1, short)` | -4 | nothing changed |
| state 1, `m` is 1, 0, 128, 8, 10 | `found(d, at, 1, 34, 1, m)` | 0 | nothing changed |
| state 1 | `found(d, at, 63, -1, 1, short)` | 2 | word 10 is -1, the state still 1 |
| state 1, `m` is 1, 0, 129, 8, 10 | `found(d, at, 5, 34, 1, m)` | 1 | words 0 to 6 are 2, 5, 1, 0, 129, 8, 10 |
| then | `found(d, at, 6, 34, 1, m)` | -2 | nothing changed |

(`short` is a slice of 4 numbers.)

## Not part of this

No other file is changed, and nothing in this one but the new function. It may not trap on any input: `d`
and `m` are slices of any length, every other argument any number, and the block's words any numbers.

## The test

Add the file `tests/kbd_drive_step03_test.cho`, new, exactly this (it was run against another implementation
of the rules above and passes; no other test file is changed):

```
edition 12;

import std.test;
import kbd_drive;

// True when the two arrays hold the same numbers: every word is read after a call, not only the answer.
fn same[&a, &b](a: &a [int], b: &b [int]) -> [] bool {
    if len(a) != len(b) {
        return false;
    }
    var i = 0;
    while i < len(a) {
        if a[i] != b[i] {
            return false;
        }
        i = i + 1;
    }
    return true;
}

fn test_found() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        let m = alloc_slice[r](5, 0);
        let short = alloc_slice[r](4, 0);
        kbd_drive.begin(d, 3);
        kbd_drive.begin(e, 3);
        m[0] = 1;
        m[1] = 0;
        m[2] = 129;
        m[3] = 8;
        m[4] = 10;
        // not looking: -2, whatever else is wrong
        test.assert(kbd_drive.found(d, 3, 0, 0 - 1, 1, short) == 0 - 2);
        d[3] = 1;
        e[3] = 1;
        test.assert(kbd_drive.found(d, 3, 0, 0 - 1, 1, short) == 0 - 3);
        test.assert(kbd_drive.found(d, 3, 64, 34, 1, m) == 0 - 3);
        test.assert(same(d, e));
        // the slot holds nothing, or is not a keyboard: the next slot
        test.assert(kbd_drive.found(d, 3, 1, 0 - 2, 1, short) == 0);
        test.assert(kbd_drive.found(d, 3, 1, 0 - 14, 1, m) == 0);
        test.assert(kbd_drive.found(d, 3, 1, 34, 0 - 3, short) == 0);
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, short) == 0 - 4);
        test.assert(same(d, e));
        // each of the five numbers out of its range: the next slot
        m[0] = 256;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[0] = 1;
        m[1] = 0 - 1;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[1] = 0;
        m[2] = 128;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[2] = 144;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[2] = 129;
        m[3] = 0;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[3] = 1025;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[3] = 8;
        m[4] = 256;
        test.assert(kbd_drive.found(d, 3, 1, 34, 1, m) == 0);
        m[4] = 10;
        test.assert(same(d, e));
        // the controller was started over: word 10, and stop asking
        test.assert(kbd_drive.found(d, 3, 63, 0 - 1, 1, short) == 2);
        e[13] = 0 - 1;
        test.assert(same(d, e));
        test.assert(kbd_drive.found(d, 7, 1, 34, 1, m) == 0 - 1);
        test.assert(same(d, e));
        // taken
        test.assert(kbd_drive.found(d, 3, 5, 34, 1, m) == 1);
        e[3] = 2;
        e[4] = 5;
        e[5] = 1;
        e[6] = 0;
        e[7] = 129;
        e[8] = 8;
        e[9] = 10;
        test.assert(same(d, e));
        test.assert(kbd_drive.found(d, 3, 6, 34, 1, m) == 0 - 2);
        test.assert(same(d, e));
        // the ends of the ranges are taken; kb and n of 0 are not refusals
        d[3] = 1;
        m[0] = 255;
        m[1] = 255;
        m[2] = 143;
        m[3] = 1024;
        m[4] = 0;
        test.assert(kbd_drive.found(d, 3, 63, 0, 0, m) == 1);
        e[4] = 63;
        e[5] = 255;
        e[6] = 255;
        e[7] = 143;
        e[8] = 1024;
        e[9] = 0;
        test.assert(same(d, e));
    }
    return 0;
}
```
