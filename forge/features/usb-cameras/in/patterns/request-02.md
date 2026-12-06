# Keyboard driver step 02: turned on and off, lost, a setting

`src/kbd_drive.cho`, module `kbd_drive`: three functions **added** to the file step 01 made. Nothing that is
in the file is changed. The module imports nothing and holds nothing; the effect rows are `[]`.

The module is the deciding half of a USB keyboard's driver: it keeps a state, and another part of the kernel
does what it says. This step: a person turns the keyboard on or off; the USB controller was started over (so
what was known of the keyboard is stale); a person changes a setting.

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
(`at >= 0` and `at <= len(d) - 16`). Each function below asks it first: when it says false the answer is
**-1** and nothing is changed, whatever the other arguments are. Also there: `begin(d, at)`, which makes
words 0 to 11 zero and words 12 to 15 the numbers 1, 0, 500, 50; and `word(d, at, i)`, which reads word `i`.

```
pub fn switch[&d](d: &!d [int], at: int, on: int) -> [] int
pub fn lost[&d](d: &!d [int], at: int) -> [] int
pub fn set[&d](d: &!d [int], at: int, which: int, value: int) -> [] int
```

* `switch(d, at, on)`, in this order:
  1. the block is not inside: **-1**;
  2. `on` is not 0 and not 1: **-2**, nothing changed;
  3. `on` is 0: words 0 to 11 become 0 (off; the settings stay). The answer is **0**;
  4. `on` is 1 and the state is 0 or 6: words 1 to 11 become 0 and the state becomes 1. The answer is **1**;
  5. `on` is 1 and the state is anything else (1 to 5, or a number that is no state): nothing is changed,
     and the answer is the state as it is. (A keyboard being read is not disturbed.)

  So it always answers the state after, or -1 or -2.
* `lost(d, at)` (the controller was started over), in this order:
  1. the block is not inside: **-1**;
  2. the state is 0: **0**, nothing changed (off stays off);
  3. any other state (6 and numbers that are no state too): words 1 to 8 become 0, word 10 becomes 0, the
     state becomes 1. Words 9, 11 and 12 to 15 are not written. The answer is **1**.
* `set(d, at, which, value)` changes one setting. In this order:
  1. the block is not inside: **-1**;
  2. `which` is 12 and `value` is 1 or 2; or `which` is 13 and `value` is 0 or 1; or `which` is 14 or 15 and
     `value` is 1 to 60,000: word `which` becomes `value`, nothing else is written, the answer is **0**;
  3. anything else (another `which`, 0 to 11 too; a value outside its range): **-2**, nothing changed.

| before (after `begin`, then) | call | answer | after |
|---|---|---|---|
| state 0 | `switch(d, at, 1)` | 1 | state 1, words 1 to 11 are 0 |
| state 1, word 10 is -14 | `switch(d, at, 1)` | 1 | nothing changed (word 10 still -14) |
| words 0 to 11 all 5 | `switch(d, at, 1)` | 5 | nothing changed |
| the same | `switch(d, at, 2)` | -2 | nothing changed |
| state 6, words 1 to 11 all 5, word 14 is 250 | `switch(d, at, 1)` | 1 | state 1, words 1 to 11 are 0, word 14 still 250 |
| words 0 to 11 all 9 | `switch(d, at, 1)` | 9 | nothing changed |
| the same | `switch(d, at, 0)` | 0 | words 0 to 11 are 0 |
| state 0, word 10 is -14 | `lost(d, at)` | 0 | nothing changed |
| words 0 to 11 all 5 | `lost(d, at)` | 1 | state 1; words 1 to 8 and 10 are 0; words 9 and 11 still 5 |
| state 6 or -4 | `lost(d, at)` | 1 | state 1 |
| | `set(d, at, 14, 60000)` | 0 | word 14 is 60000 |
| | `set(d, at, 12, 3)`, `set(d, at, 13, 2)`, `set(d, at, 15, 0)`, `set(d, at, 11, 1)` | -2 | nothing changed |
| a block not inside | `switch(d, at, 5)`, `set(d, at, 99, 99)` | -1 | nothing changed |

## Not part of this

No other file is changed, and nothing in this one but the three new functions. No function may trap on any
input: `d` is a slice of any length, every other argument any number, and the block's words any numbers.

## The test

Add the file `tests/kbd_drive_step02_test.cho`, new, exactly this (it was run against another implementation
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

// The block begun at 3 in d, and what it must hold in e. The test owns the slice: it writes a word itself.
fn fresh[&d, &e](d: &!d [int], e: &!e [int]) -> [] int {
    kbd_drive.begin(d, 3);
    kbd_drive.begin(e, 3);
    return 0;
}

fn fill[&d](d: &!d [int], v: int) -> [] int {
    var i = 3;
    while i < 15 {
        d[i] = v;
        i = i + 1;
    }
    return 0;
}

fn test_switch() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        fresh(d, e);
        test.assert(kbd_drive.switch(d, 3, 1) == 1);
        e[3] = 1;
        test.assert(same(d, e));
        // looking already: left as it is
        d[13] = 0 - 14;
        e[13] = 0 - 14;
        test.assert(kbd_drive.switch(d, 3, 1) == 1);
        test.assert(same(d, e));
        // being read (state 5): not disturbed
        fill(d, 5);
        fill(e, 5);
        test.assert(kbd_drive.switch(d, 3, 1) == 5);
        test.assert(same(d, e));
        test.assert(kbd_drive.switch(d, 3, 2) == 0 - 2);
        test.assert(kbd_drive.switch(d, 3, 0 - 1) == 0 - 2);
        test.assert(same(d, e));
        // ended (state 6): on again, words 1 to 11 forgotten, the settings kept
        d[3] = 6;
        d[17] = 250;
        test.assert(kbd_drive.switch(d, 3, 1) == 1);
        fill(e, 0);
        e[3] = 1;
        e[17] = 250;
        test.assert(same(d, e));
        fill(d, 9);
        test.assert(kbd_drive.switch(d, 3, 1) == 9);
        test.assert(kbd_drive.switch(d, 3, 0) == 0);
        e[3] = 0;
        test.assert(same(d, e));
        test.assert(kbd_drive.switch(d, 7, 1) == 0 - 1);
        test.assert(kbd_drive.switch(d, 0 - 1, 5) == 0 - 1);
        test.assert(same(d, e));
    }
    return 0;
}

fn test_lost() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        fresh(d, e);
        d[13] = 0 - 14;
        e[13] = 0 - 14;
        test.assert(kbd_drive.lost(d, 3) == 0);
        test.assert(same(d, e));
        fill(d, 5);
        test.assert(kbd_drive.lost(d, 3) == 1);
        fill(e, 0);
        e[3] = 1;
        e[12] = 5;
        e[14] = 5;
        test.assert(same(d, e));
        d[3] = 6;
        d[13] = 0 - 14;
        test.assert(kbd_drive.lost(d, 3) == 1);
        test.assert(same(d, e));
        d[3] = 0 - 4;
        test.assert(kbd_drive.lost(d, 3) == 1);
        test.assert(same(d, e));
        test.assert(kbd_drive.lost(d, 7) == 0 - 1);
        test.assert(same(d, e));
    }
    return 0;
}

fn test_set() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        fresh(d, e);
        test.assert(kbd_drive.set(d, 3, 12, 2) == 0);
        test.assert(kbd_drive.set(d, 3, 13, 1) == 0);
        test.assert(kbd_drive.set(d, 3, 14, 60000) == 0);
        test.assert(kbd_drive.set(d, 3, 15, 1) == 0);
        e[15] = 2;
        e[16] = 1;
        e[17] = 60000;
        e[18] = 1;
        test.assert(same(d, e));
        test.assert(kbd_drive.set(d, 3, 12, 0) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 12, 3) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 13, 2) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 13, 0 - 1) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 14, 0) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 15, 60001) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 11, 1) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 16, 1) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 0, 1) == 0 - 2);
        test.assert(kbd_drive.set(d, 3, 0 - 9223372036854775807, 1) == 0 - 2);
        test.assert(kbd_drive.set(d, 7, 12, 1) == 0 - 1);
        test.assert(kbd_drive.set(d, 7, 99, 99) == 0 - 1);
        test.assert(same(d, e));
        test.assert(kbd_drive.set(d, 3, 12, 1) == 0);
        test.assert(kbd_drive.set(d, 3, 13, 0) == 0);
        e[15] = 1;
        e[16] = 0;
        test.assert(same(d, e));
    }
    return 0;
}
```
