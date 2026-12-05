# The keyboard driver's pure module, cut into steps

**Status (2026-12-05): a cut. Nothing here is built or measured; no request exists, so no step's size in bytes
is known.** Made from `os-kbd-drive/docs/keyboard.md` section 9.2 (K1 to K14, `src/kbd_drive.cho`). Section
9.3 onward is machine work and is not cut. The design is not changed; every public function and its signature
is the design's. `cut.tsv` beside this file says the same order and needs for `forge feature check`.

The module imports nothing, so no step calls `usb_desc`, `hid_kbd`, `keymap` or `typed`. Fourteen items become
seven steps, all in module `kbd_drive`.

What shaped it (the H1..H13 run): one to three functions a step are built at once; a function with many ways
to refuse, or that joins earlier ones, is alone in its step. Nothing here needs a long table: the longest
literal is `usb keyboard layout us`, 22 bytes.

**How a test reaches a state.** The block is 16 words of a slice the test owns, and the design publishes what
each word holds. So a held-out test may write a word directly (the state 5, a flag) after `begin`, and no step
needs a later step to set its test up. Every step after 01 has `begin` and `word` (step 01) to start from and
to read with. That is why 01 is first and why 04, 05 come before 06.

## 1. The steps

### 01. The file, the block begun and read — K1, K2, K14
* Creates `src/kbd_drive.cho` (edition 12, the module line, no import).
* Adds `room` (118) and `most` (4), two constants; `begin` (words 0..11 become 0, words 12..15 the defaults;
  -1 for a block not inside the slice); `word` (word `i` for 0..15, else 0, and 0 for a block not inside).
* Needs: nothing.
* Why first and why together: the smallest things, and what every later step's test calls. Two of the four
  are one line.
* **Risk: low.** Two constants and two functions with one refusal each.

### 02. Turned on and off, lost, a setting — K3, K4, K13
* Adds `switch` (on from state 0 or 6; off; any other `on` -2; answers the state after), `lost` (the
  controller was started over), `set` (one of the four settings, each with its range, else -2).
* Needs: 01 (the block's layout and its judging of `at`).
* Why one step: three functions that do not call each other, each a few comparisons and a run of words made 0.
* **Risk: low.** Three functions, two or three refusals each, no loop but zeroing.

### 03. One slot judged — K5 alone
* Adds `found`: seven judgements in the order K5 gives (-2, -3, the answer 2 with word 10, the answer 0, -4,
  the five ranges of `m`, taken).
* Needs: 01.
* Why alone: it calls nothing, but it is the function of this module with the most ways to answer, and their
  order is the rule (an `n` of -1 is judged before `len(m)`). Its request is mostly that order and examples.
* **Risk: medium.** One function, no join, no loop; seven ordered outcomes.

### 04. What to do now, is a poll due, are the lamps due — K6, K9, K10
* Adds `next` (the state as an action, 0 to 4), `due` (once a millisecond while reading; keeps `now`),
  `lamps` (sets flag 1 on a change unless refused; answers whether flag 1 is set).
* Needs: 01.
* Why one step: three small functions of the state that do not call each other. Why before 06: `answered`
  is defined by `next`'s answer and by flag 1, which `lamps` sets.
* **Risk: low.** Three functions of two to four lines of rule each.

### 05. One receive judged — K8 alone
* Adds `received`: not reading (-2); a report (count it, 1); nothing came (0 or -10: 0); lost (-1 or -2);
  an error (three in a row end it).
* Needs: 01.
* Why alone and before 06: K7's lamps answer is defined as "K8's lost" and "K8's an error". Those two rules
  are first written, and first tested, here. Five outcomes, two of them changing six or more words.
* **Risk: medium.** One function, five outcomes, a count held at 1,000,000,000, no join.

### 06. The layer's answer to an action — K7 alone
* Adds `answered`: refused unless the action is the one `next` gives (1 to 3) or is 5 while reading with
  flag 1; then open, idle, protocol (each: 0, a stall where K7 allows one, anything else ends it), the words
  set on reaching state 5, and the lamps' answer (clear flag 1; 0; a stall; lost; an error).
* Needs: 01, 04 (`next`), 05 (lost and an error, as built there).
* Why alone: it is the one function of the module that joins others and has many outcomes: four actions,
  three or four answers each, on top of two earlier steps' rules.
* Why not split: K7 is one public function with one signature. Cutting it would mean a step that rewrites a
  built function (actions 1 to 3 first, then 5), or a public function the design does not have. Neither is
  the cut's to choose.
* **Risk: high**, the only one. What lowers it: `next` is built (the refusal is one comparison with it), and
  lost and an error are built in 05, if Specify makes them callable (see the note below). What is left is a
  chain of four branches with no loop.

### 07. Setup bytes as five numbers, and the `usb` line — K11, K12
* Adds `setup` (8 bytes to five numbers, pairs low byte first; -1 for a slice too short) and `asked` (a line
  to 0..7).
* Needs: nothing (neither takes the block).
* Why one step and why last: two functions that touch no state and call nothing; nothing waits for them, so
  the state machine (01 to 06) is built in one run before them. They could be built at any point.
* **Risk: low to medium.** `setup` is five lines. `asked` compares with seven short literals and has two
  rules a model may get wrong: exactness (`usb keyboard on ` with a space after is 7, not 3) and `n` judged
  before any byte is read.

## 2. The risks, together

| risk | steps |
|---|---|
| low | 01, 02, 04 |
| low to medium | 07 |
| medium | 03, 05 |
| high | 06 |

None measured.

## 3. For Specify

1. **Lost and an error, once.** K7's lamps answer says "as K8's lost" and "as K8's an error". Step 05 should
   make each of those two rules a function of the file that is not public (the words changed; for an error,
   whether it ended), which `received` calls, so that step 06 calls them and does not write them again. Step
   06's request then lists them under "in the file already". `answered` cannot call `received` itself: for
   the lamps, 0, -10 and a count above 0 mean other things than they do for a receive.
2. **The block judged, once.** Thirteen functions refuse a block not inside the slice. Step 01 should leave
   one non-public function for it and every later request name it.
3. **Tests set the state by writing words.** Say in each request from 02 on that the test owns the slice and
   may write a word of the block after `begin`. A held-out test must not call a function of a later step
   (the check refuses it): step 04's test must not reach state 5 through `answered`, nor 05's.
4. **`at` is the place of the 16 words**, not of the 118; `room()` is the two blocks together.
5. **What "nothing changed" covers.** K7's -2 and K5's -2, -3, -4 change nothing; K5's answer 2 changes word
   10 only; K5's answer 0 changes nothing. The examples should read every word after, not only the answer.
6. **Names.** `switch`, `begin`, `next`, `set`, `word`, `lost`, `found`, `due` were tried as function names on
   the installed compiler and are not keywords there. The tree's pinned compiler was not tried.
7. Questions 1 to 3 below must be answered, or listed as Specify's reading, before steps 04 and 06.

## 4. Questions back to Design

None stops the cut; each is a behaviour a test could not pin from the text.

1. **K6, K9, K10 and a block not inside the slice.** The rule above the table says every function that takes
   the block answers -1 then; K9 and K10 say "else 0", K6 says "any other number: 0", and only K14 says 0 for
   that case in words. Do `next`, `due` and `lamps` answer -1 or 0 for a block not inside?
2. **K7, action 5, an answer above 0 or of -10.** "Any other: as K8's an error". So a lamps request that
   answers 1, or -10, counts as an error and three end the keyboard. Meant? (For actions 1 to 3 "anything
   else" also takes an answer above 0 as the end; the same question.)
3. **K7, action 5, when it loses or ends the keyboard.** K8's answer 2 tells the machine part to call
   `typed.gone`; `answered` answers the state after (1 or 6). Is that the machine part's sign, and is word
   10 the answer in both cases as in K8?
4. **K7 on reaching state 5: flag 1 "is set when `lamps` is 1..7".** For `lamps` 0 or outside 0..7, is flag 1
   left as it is or cleared? (It is 0 by then on every path the text gives; a test that writes words can
   make it 1.)
5. **K9, the first millisecond.** After `begin` word 9 is 0, so `due` at `now` 0 answers 0 and a poll at
   millisecond 0 is never due. As written, or should reaching state 5 make the first call due?

## 5. Left out

Nothing of K1 to K14. Sections 9.3 to 9.6 are not host work.
