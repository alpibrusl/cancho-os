# Keyboard driver step 05: one receive judged

`src/kbd_drive.cho`, module `kbd_drive`: three functions **added** to the file (one public, two not).
Nothing that is in the file is changed. The module imports nothing and holds nothing; the rows are `[]`.

The module is the deciding half of a USB keyboard's driver: it keeps a state, and another part of the kernel
does what it says. While the state is 5 (reading), that part asks the USB layer for a report and tells
`received` what the layer answered: a count of bytes above 0 (a report came), 0 or -10 (nothing came), -1
or -2 (the controller was started over: the keyboard is **lost**), or any other negative number (**an
error**; three in a row end the keyboard).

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

**In the file already, to be used here:** `inside(d, at)`, true when the block's 16 words are inside `d`.
Also there: `begin(d, at)` (words 0 to 11 zero, the settings 1, 0, 500, 50) and `word(d, at, i)`.

```
fn lose[&d](d: &!d [int], at: int, got: int) -> [] int
fn fault[&d](d: &!d [int], at: int, got: int) -> [] bool
pub fn received[&d](d: &!d [int], at: int, got: int) -> [] int
```

The two that are not public are the rules "lost" and "an error", each written once: a later step's function
calls them too. Their caller has asked `inside`; they judge nothing.

* `lose(d, at, got)`: words 1 to 8 become 0, word 10 becomes `got`, the state (word 0) becomes 1. Words 9,
  11 and 12 to 15 are not written. It answers 0.
* `fault(d, at, got)`: if word 8 is under 3 it is raised by 1 (a word 8 that is already 3 or more stays as
  it is, so nothing overflows). Then, if word 8 is 3 or more: the state becomes 6, word 10 becomes `got`,
  and the answer is **true** (it ended). Otherwise the answer is **false**, and only word 8 was written.
  Words 1 to 7 are never written by it: an ended keyboard keeps its numbers.
* `received(d, at, got)`, in this order:

  | # | when | answer | changed |
  |---|---|---|---|
  | 1 | the block is not inside the slice | **-1** | nothing |
  | 2 | the state is not 5 | **-2** | nothing |
  | 3 | `got > 0` (a report) | **1**: feed it, receive again | word 8 becomes 0; word 11 is raised by 1 unless it is 1,000,000,000 or more |
  | 4 | `got` is 0 or -10 (nothing came) | **0**: stop | nothing (word 8 stays) |
  | 5 | `got` is -1 or -2 (lost) | **2** | `lose(d, at, got)` |
  | 6 | any other `got` (an error: -3, -14, -16, -11, ...) | **2** if `fault(d, at, got)` says it ended, else **0** | what `fault` did |

  An answer of 2 tells the caller the keyboard is no longer read.

| before: state 5, words 1 to 6 are 2, 1, 0, 129, 8, 10 | call | answer | after |
|---|---|---|---|
| word 11 is 0 | `received(d, at, 8)` | 1 | word 11 is 1 |
| | `received(d, at, 0)`, `received(d, at, -10)` | 0 | nothing changed |
| word 11 is 1000000000 | `received(d, at, 8)` | 1 | nothing changed |
| word 8 is 0 | `received(d, at, -14)` | 0 | word 8 is 1 |
| word 8 is 2 | `received(d, at, 0)` | 0 | word 8 still 2 |
| word 8 is 2 | `received(d, at, 8)` | 1 | word 8 is 0, word 11 one more |
| word 8 is 2 | `received(d, at, -14)` | 2 | word 8 is 3, state 6, word 10 is -14; words 1 to 7 as they were |
| then (state 6) | `received(d, at, 8)`, `received(d, at, -1)` | -2 | nothing changed |
| word 7 is 13, word 8 is 2, word 9 is -1, word 11 is 40 | `received(d, at, -2)` | 2 | state 1; words 1 to 8 are 0; word 10 is -2; word 9 still -1, word 11 still 40 |
| state 4 or 0 | `received(d, at, 8)` | -2 | nothing changed |

The test owns the slice: it reaches state 5 by writing the block's words itself after `begin`.

## Not part of this

No other file is changed, and nothing in this one but the three new functions. No function may trap on any
input: `d` is a slice of any length, `at` and `got` any numbers, and the block's words any numbers.

## The test

Add the file `tests/kbd_drive_step05_test.cho`, new, exactly this (it was run against another implementation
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

// The block begun at 3 and made "reading" by the test's own writes: state 5, a keyboard's six numbers,
// word 9 as it is on reaching state 5.
fn reading[&d](d: &!d [int]) -> [] int {
    kbd_drive.begin(d, 3);
    d[3] = 5;
    d[4] = 2;
    d[5] = 1;
    d[6] = 0;
    d[7] = 129;
    d[8] = 8;
    d[9] = 10;
    d[12] = 0 - 1;
    return 0;
}

fn test_reports_and_nothing() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        reading(d);
        reading(e);
        test.assert(kbd_drive.received(d, 3, 8) == 1);
        test.assert(kbd_drive.received(d, 3, 1) == 1);
        e[14] = 2;
        test.assert(same(d, e));
        test.assert(kbd_drive.received(d, 3, 0) == 0);
        test.assert(kbd_drive.received(d, 3, 0 - 10) == 0);
        test.assert(same(d, e));
        // the count of reports stops at 1,000,000,000
        d[14] = 999999999;
        test.assert(kbd_drive.received(d, 3, 8) == 1);
        test.assert(kbd_drive.received(d, 3, 8) == 1);
        e[14] = 1000000000;
        test.assert(same(d, e));
        test.assert(kbd_drive.received(d, 7, 8) == 0 - 1);
        test.assert(same(d, e));
    }
    return 0;
}

fn test_errors_in_a_row() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        reading(d);
        reading(e);
        test.assert(kbd_drive.received(d, 3, 0 - 14) == 0);
        test.assert(kbd_drive.received(d, 3, 0 - 16) == 0);
        e[11] = 2;
        test.assert(same(d, e));
        // nothing came does not put the count back; a report does
        test.assert(kbd_drive.received(d, 3, 0) == 0);
        test.assert(same(d, e));
        test.assert(kbd_drive.received(d, 3, 8) == 1);
        e[11] = 0;
        e[14] = 1;
        test.assert(same(d, e));
        test.assert(kbd_drive.received(d, 3, 0 - 3) == 0);
        test.assert(kbd_drive.received(d, 3, 0 - 11) == 0);
        test.assert(kbd_drive.received(d, 3, 0 - 14) == 2);
        // ended: the state 6 and why; the keyboard's numbers and the count 3 stay
        e[3] = 6;
        e[11] = 3;
        e[13] = 0 - 14;
        test.assert(same(d, e));
        test.assert(kbd_drive.received(d, 3, 8) == 0 - 2);
        test.assert(kbd_drive.received(d, 3, 0 - 1) == 0 - 2);
        test.assert(same(d, e));
    }
    return 0;
}

fn test_lost() -> [] int {
    region r {
        let d = alloc_slice[r](22, 7);
        let e = alloc_slice[r](22, 7);
        reading(d);
        d[10] = 13;
        d[11] = 2;
        d[14] = 40;
        test.assert(kbd_drive.received(d, 3, 0 - 2) == 2);
        kbd_drive.begin(e, 3);
        e[3] = 1;
        e[12] = 0 - 1;
        e[13] = 0 - 2;
        e[14] = 40;
        test.assert(same(d, e));
        test.assert(kbd_drive.received(d, 3, 0 - 1) == 0 - 2);
        test.assert(same(d, e));
        reading(d);
        test.assert(kbd_drive.received(d, 3, 0 - 1) == 2);
        e[13] = 0 - 1;
        e[14] = 0;
        test.assert(same(d, e));
        // not reading: -2 for every state but 5
        d[3] = 4;
        e[3] = 4;
        test.assert(kbd_drive.received(d, 3, 8) == 0 - 2);
        d[3] = 0;
        e[3] = 0;
        test.assert(kbd_drive.received(d, 3, 0 - 14) == 0 - 2);
        test.assert(same(d, e));
    }
    return 0;
}
```
