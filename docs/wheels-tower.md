# The wheels and the tower: a design

> **Status: its seven decisions (section 9) accepted as recommended by the owner on 2026-12-07. Built
> (`src/body.cho`, `src/body_rules.cho`) and run in QEMU; nothing has been written to the real servos 7 to 10 yet.** From D1: the kernel may write to 7, 8, 9 and 10 only through
> the commands of this page, only the registers of section 5, and only from the console. Every fact below says where it came from: **board** (read on the Pi 4 this day, reads only), **read** (a file
> of this repository, cancho-robot or lex-robot), or **unverified** (believed, not checked).

## 1. What is asked

The owner asked for the robot's two other moving parts to be driven by cancho-os, as the arm is: the **wheels**
(servos 9 and 10, a differential base) and the **tower** (servos 7 and 8, the pan and tilt that carry the head
camera). cancho-robot left both out of its first version and named them later work (issue #14): "the
differential-drive base (wheels 9 and 10 in velocity mode, mirror-mounted on this unit ...) and the camera tower's pan
and tilt (7 and 8). lex-robot's `_HwDiffBase` and `tower.py` are the reference."

## 2. What there is

**On the board (2026-12-07, 0.0.117, reads only):**

| adapter | servos | mode (register 33) | read today |
|---|---|---|---|
| 1.1.2 | 1 to 6, the left arm | 0, goes to a place | ranges 771–3065 ... as the second reader's |
| 1.1.2 | 7 and 8, the tower | 0, goes to a place | positions 1464 and 3182 (second reader, 2026-12-05) |
| 1.1.4 | 1 to 6, the right arm | 0 | ranges 884–3460 ... as the second reader's |
| 1.1.4 | 9 and 10, the wheels | 1, turns at a speed | `servo scan`: "present, a wheel"; positions 1122 and 698 |

All are Feetech STS3215 (model 777, [`usb.md`](usb.md), "The whole robot on its two buses"). The wheels are on the
**right** arm's adapter and the tower on the **left** arm's, so each command must be given on the bus that holds
its servos (`usb bus 1.1.4` for the wheels, `usb bus 1.1.2` for the tower).

**In this repository (read):**
- `src/arm.cho`, `write_one`: the only place a packet that writes is built. Its callers are `arm_step` (what the
  safety core approved, to servos 1 to 5) and `arm_rest` (torque off). Registers written: 40 (torque), 41
  (acceleration, 20), 42 (goal position), 48 (torque limit, 300 = 30 %). `tests/buswrites.py` judges every byte a
  test put on the bus against that list.
- `src/safety.cho`: vendored from cancho-robot, unchanged; it knows the arm only. Its deadman is 300 ms.
- `servo scan` already says which servo is a wheel, from the servo's own mode byte; nothing names an id.

**In lex-robot (read, `sidecar/xlerobot_sidecar.py` `_HwDiffBase`, and `sidecar/tower.py`):**
- Wheels: the goal is a speed, register 46 ("Goal_Velocity"), two bytes, **sign and magnitude** with the sign in
  bit 15, in steps a second (4,096 a turn). Defaults: wheel radius 0.05 m, track 0.30 m (not measured on this
  unit). Mirror-mounted: **left (9) at −90 °/s and right (10) at +90 °/s drives forward**, measured on the Mac unit
  on 2026-08-29. A forward that pivots is fixed by a sign, not by swapping ids. Its drive loop stops the wheels when
  its deadman expires; it dead-reckons, nothing measures where the base went.
- Tower: uncalibrated (homing offset 85, range 0 to 4,095). **Tilt has a mechanical stop at 2483 ticks**, measured;
  its limits are 2523 to 3400. Pan 347 to 3747, "verified traversable", not the true stops. Which of 7 and 8 is pan
  is **not established**. It ships limp (torque off); moving it creeps in steps of at most 15 ticks with a pause
  between, the goal set to the present position before torque is turned on, so turning it on cannot jump. Past the
  limits the risk is the head camera's USB cable, which no servo protection sees.

**Not known (unverified):** whether an STS3215 in wheel mode stops by itself when packets stop coming. **This design
assumes it does not**: a wheel keeps the last speed it was given until it is given 0 or loses power.

## 3. The wheels

### 3.1 The rule

A wheel has no place to be refused at: it has a speed and a time. So the kernel's rule for the wheels is a
**pulse**: a speed for each wheel, for at most a time, after which the kernel itself writes 0. Nothing is
"driving" between two commands.

- **`wheels spin <left> <right> <ms>`**, speeds in degrees a second of the wheel, signed; `ms` from 100 to the
  bound. The wheels turn for `ms`, then are written 0, then torque off.
- **`wheels stop`**: 0 to both, torque off. Also written at the end of every pulse, on every refusal after a write,
  and by any byte that arrives at the console during a pulse.
- **`wheels`**: their mode, position, present speed (register 58) and temperature (63), read only.

### 3.2 What is checked before anything is written

1. The bus in use answers at 9 and 10, and each says **mode 1**. A servo in mode 0 is never given a speed: in that
   mode register 46 is the speed of a move to a place, and the wheel would go to a place nobody chose. The kernel
   never writes register 33 (it is kept in the servo's EEPROM).
2. `|left|` and `|right|` at most the **speed bound** (D2: 45 °/s to begin, an eighth of a turn a second).
3. `ms` at most the **time bound** (D2: 1,000 ms to begin). At 45 °/s and 0.05 m radius that is 4 cm of travel.
4. Neither wheel hotter than 55 °C (register 63; **unverified** as a good figure, lex-robot reads it and sets none).

A failed check writes nothing and says which.

### 3.3 The pulse

Before: acceleration (41) 20 and torque limit (48) 300 to each wheel, as the arm gets, then goal speed 0, then
torque on, so turning it on is not a start. Then the two speeds, then a loop of 50 ms cycles that reads each wheel's
present speed and position and watches the clock and the console. At the end, or on a console byte, or on a read
that fails: speed 0 to both, read until each says a present speed of 0 (at most 500 ms), torque off. If a wheel
does not say 0 in that time, the console says so in a line of its own, and torque is turned off anyway.

### 3.4 Directions

The signs of this unit are a fact of how it was built, not of the kernel. The first board step (section 7, W1 and
W2) turns each wheel alone, raised, and the owner says which way it went; the result is two numbers kept in a file
the owner writes, `ROBOT.TXT` (D5), read by `wheels go`. Until it
exists, only `wheels spin` exists, which takes each wheel's speed as given and means nothing by "forward".

**`wheels go <cm>` and `wheels turn <degrees>`** come after (step 4): the pulse computed from the radius, the track
and the signs, cut into pulses no longer than the time bound. What they print is commanded, not measured: nothing
on the robot says where the base went.

### 3.5 `wheels go <cm>`

Built after W1-W3 (7.1), at the owner's word, 2026-12-07. `wheels turn` waits: it needs the track measured as well,
and a page of its own is not needed for it, only this section once `go` has been seen on the floor.

- **The line in `ROBOT.TXT`**: exactly `wheels <s9> <s10> <r> <t>`. `s9` and `s10` are `1` or `-1`: the sign of each wheel's speed that drives
  the robot forward (W3: `-1 1` on this unit). `r`, the wheel's radius, 10 to 200 mm; `t`, the track (centre to
  centre of the wheels), 50 to 1,000 mm, kept for `wheels turn`. Measured by the owner with a ruler; written at the
  console at the owner's word, as the tower's lines were. Without the line, or with one that is not exactly that,
  `wheels go` writes nothing and says `wheels.no-robot`.
- **The plan** (`body_rules.go_plan`, pure, host-tested). The wheel's angle for `cm` is `cm × 10 / r` radians. At the
  speed bound (45 °/s) that is a time; the time is cut into the fewest pulses of at most the time bound (1,000 ms),
  all of the same length. When the whole is under the shortest pulse (100 ms), the speed is lowered instead and the
  pulse is 100 ms. `|cm|` is 1 to 20 (**D8**): 20 cm is about five pulses at a radius of 50 mm. A negative `cm` goes
  backward.
- **The pulses** are `wheels spin`'s, one after another, each with every check of 3.2 and the board's temperature
  (docs/temperature.md): speeds 0 and torque off between two. A byte at the console, a wheel that does not answer, a
  write not taken, or the board over its bound ends the pulse as it ends a `wheels spin`, and no further pulse is
  started.
- **What it prints**: each pulse's line, as `wheels spin` prints it, then `wheels go: N cm commanded, in P pulses of
  M ms at S degrees a second (dead reckoning: not measured)`, or which pulse it stopped at and why.

### 3.6 `wheels go` stops on the wheels' counts

W4 (7.1): asked 5 cm, the robot went about 4, and the wheels' own positions said the same. The clock was wrong, not
the wheels: a servo speeds up and slows down, and coasts on after torque off. So, at the owner's word, 2026-12-07,
`wheels go` ends on what the wheels count, not on the clock.

- **The goal**, in steps of each wheel: `cm × 10 / r` radians, at 4,096 steps a turn (`body_rules.go_steps`).
- **The count.** Each wheel's position (56) is read before a pulse, every cycle during it, and after its stop. What a
  wheel has turned is the sum of the steps between two reads (`body_rules.step_between`: across 4095 and 0 it is a
  step, not a turn; a cycle at the speed bound is about 26 steps, far from half a turn), times the wheel's forward
  sign and the sign of `cm`. Of the two wheels, the one that has turned less is the robot's count.
- **A pulse ends** when that count reaches the goal less the **coast** (`body_rules.coast_steps`: 100 steps, from W4,
  where a wheel stopped at 45 °/s went on about 109), or at the time bound, or for every reason of 3.2 and 3.5.
- **Another pulse** is started while what is left is more than the coast and 20 steps besides (fast), or more than 20
  (slow, below); never more pulses than `go_plan` gives plus three.
- **A slow last pulse.** W4 on the counts (7.1): one pulse of 1,000 ms counted 490 of 582 steps; the servo ran at
  about 376 steps a second, not the 512 it was given, and coasted 114. The 92 left were under the coast and the
  slack, so nothing more was done. Now, when what is left is more than the slack (20) but not more than the coast
  and the slack, one pulse at a **slow speed** (`body_rules.slow_speed`, 15 °/s) ends at the goal less a **slow
  coast** (`body_rules.slow_coast`, 15 steps: a ninth of the fast coast, as a coast goes with the square of the speed;
  unverified on the board). `body_rules.go_speed` says which, from the goal and the count: the speed bound, the slow
  speed, or 0 for done.
- **The wrong way.** A wheel whose count goes 20 steps the wrong way ends the pulse and the series:
  `a wheel turned the wrong way`. A sign in `ROBOT.TXT` that is wrong is found in the first cycles, not after 20 cm.
- **What it prints**: each pulse's line, then `wheels go: N cm asked; by the wheels' counts 9 turned A and 10 B steps,
  about X.X cm (the floor is not measured), in P pulses`.
- **What it does not know**: a wheel that slips turns without the robot moving. The count is the wheels', not the
  floor's.

## 4. The tower

### 4.1 The rule

The tower is two joints that go to a place, as the arm's are, but uncalibrated: **ticks** are the unit, and a goal
outside the tower's limits is **refused**, not clamped (as the safety core refuses the arm).

- **`tower`**: both positions, modes and torque, read only.
- **`tower hold`**: each goal set to its present position, then torque on. The tower is locked where it is. This
  is what makes the head camera's picture mean the same thing twice (lex-robot: the camera's calibration assumes a
  tower that does not move).
- **`tower look <t7> <t8>`**: both goals in ticks. Checked against the limits; then the goal is moved towards the
  target 15 ticks at a time every 50 ms, the present position read each cycle; a servo that falls more than 40
  ticks behind its goal (lex-robot's stall test) ends the move where it is, and says so.
- **`tower rest`**: torque off.

### 4.2 The limits

Per servo, not one envelope for both (lex-robot found a symmetric envelope drove tilt into its stop). Proposed (D3):
measure them **on this unit by hand, torque off**: `tower range` reads both positions every 50 ms for 30 s while the
owner moves the head by hand from end to end, and prints the lowest and highest of each. The limits are then those
less 40 ticks at each end, written by the owner into `ROBOT.TXT`. Until then, lex-robot's numbers for this tower
(pan 347–3747, tilt 2523–3400, and which servo is which unknown) are **not used**: `tower look` is refused with "no
limits yet".

### 4.3 What it does not know

The tower is drawn in the arm's collision model as a fixed capsule; turning the head does not change it. Nothing
checks the head camera's cable beyond the limits.

## 5. Where it goes in the code

- **`write_one` stays the only writer**, and gains the list of what it may write, in one place, checked before
  any packet is built: ids 1 to 5, registers 40, 41, 42, 48; ids 7 and 8, the same four; ids 9 and 10, registers
  40, 41, 46, 48. Anything else returns an error and puts nothing on the bus. Today the list is implicit in its
  two callers; this makes it a check a mutation can fail.
- **`src/body.cho`** (built as one file: the two share their reads, writes and console checks): the commands and
  their loops, as `arm_step` is for the arm. Their
  decisions (the checks of 3.2, the encoding of a speed in sign and magnitude, the steps of 4.1, the limits read
  from `ROBOT.TXT`) in **`src/body_rules.cho`**, pure, with host tests and held-out tests as the keyboard's are.
- **Not in `src/safety.cho`**: it is cancho-robot's, vendored unchanged (D4).
- `kernel.cho` (1,689 lines) gets the two command words; `ksys.cho` (1,987) is not touched.
- Authority: no new device. The bus is the one `arm` already holds.

## 6. QEMU

The simulated servos (`build/servos body`, `BODY=1` of `test.sh`) have wheel mode at 9 and 10 (a speed that
advances the position at each read of it, and register 58) and a tower at 7 and 8. The checks, on both backends
(CI's step "the wheels and the tower"):

- `tests/buswrites.py` has the per-id list of 5; every byte the body's runs put on the bus is judged against it.
- A pulse: acceleration, torque limit, speed 0, torque on, the speed, then 0 and torque off, in that order; the
  simulated wheels moved, and say a speed of 0 after.
- A byte at the console during a 1,000 ms pulse: the pulse ends in its first cycle.
- The speed and time refusals of 3.2, and `tower look` with no `ROBOT.TXT`: nothing written.
- `tower look` outside the limits: refused. Inside them: from where it was to the goal, no step more than 15.
- Over SSH: refused.

The simulator cannot be a wheel in mode 0, a hot one, one that never says 0, or a stalled tower: those decisions
are `body_rules`'s, held by its host tests (`tests/body_rules_test.cho`), and the code that acts on them is read,
not run, until the board.

## 7. On the board, in order, with the owner there

Each step is a kernel that booted in QEMU, run from memory; the card is not changed until the steps hold.

| step | what | the owner |
|---|---|---|
| W0 | `wheels`: modes, positions, speeds, temperatures. Reads only | — |
| W1 | **robot raised, wheels off the floor**: `wheels spin 45 0 500` | says which way 9 turned |
| W2 | the same for 10 | says which way |
| W3 | raised: both, signs from W1 and W2, 1,000 ms | says it would have gone forward |
| W4 | on the floor, a clear metre: `wheels go 5` | watches, hand on the power |
| T0 | `tower`: positions, modes, torque. Reads only | — |
| T1 | `tower range`, torque off | moves the head from end to end by hand |
| T2 | `tower hold` | says it held, and nothing jumped |
| T3 | `tower look` 100 ticks from where it is, on 7 only | says whether 7 is pan or tilt |
| T4 | back, then the same on 8 | — |

The stop the owner always has is the robot's power switch. Nothing in the kernel replaces it.

### 7.1 What the board said, 2026-12-07 (the first kernel of this page, run from memory)

- **W0** (adapter 1.1.4): 9 and 10 say mode 1, a speed of 0, 35 and 33 °C.
- **T0** (adapter 1.1.2): 7 at 1464, 8 at 3181, both mode 0, torque off.
- **T1**: 30 s windows while the owner moved the head by hand. **8 is the tilt**: 2499 to 3439 (lex-robot's stop at
  2483 agrees). **7 is the pan, and its travel crosses 0**: one window saw it from 1 to 4065, which is the head going
  through 4095 and 0, not its two ends; another saw 1476 to 2872 without crossing. At the owner's word, from what had been
  seen without crossing, the console wrote `tower 7 1516 2832` and `tower 8 2539 3399` into `ROBOT.TXT`.
  `tower range` then said only a lowest and a highest; it now says the arc the head went through, from the parts of
  the turn it was seen in (`body_rules.arc`), says when that arc crosses 0, and says "did not move enough" rather
  than printing a backwards range. A `tower look` across 0 is not designed: until it is, the pan's limits stay
  inside an arc that does not cross.
- **T2**: `tower hold` at 1476 and 2822, torque on; nothing moved.
- **T3**: `tower look 1576 2822`: the pan settled at 1575, the tilt did not move; **a higher number turns the head to
  the left** as the owner saw it. It said "there" at 1549, before the servo had settled; it now waits up to 10
  cycles for each to be within 5 ticks.
- `wheels` and `tower` now also say each servo's voltage (62), load (60) and current (69); the load's and the
  current's scales are the maker's, unverified here.
- **W1, W2** (the kernel with `temp`, 0.0.117, robot raised): `wheels spin 45 0 1000` turned 9 alone, 1119 to
  1493; `wheels spin 0 45 1000` turned 10 alone, 686 to 1062. With the same sign the owner saw the wheels turn
  opposite ways, the robot turning in place: **the two wheels are mounted mirror-wise**.
- **W3**: `wheels spin 45 -45 1000`: 9 from 2069 to 2431, 10 from 1669 to 1297, and **the robot went
  backward on the floor**: it was not raised for this pulse, against W3's row (the owner said so after). One
  second at 45 degrees a second of the wheels: a few centimetres. So **forward is 9 negative, 10 positive**
  (`wheels spin -s s`). Not yet in `ROBOT.TXT`: its line for the signs is `wheels go`'s to define (3.4). `temp` right after: 61.3 °C, no under-voltage now or since boot.
- **`ROBOT.TXT`** now ends `wheels -1 1 56 500`: the signs of W3, a wheel 112 mm across and 500 mm between the
  wheels, measured by the owner with a tape (written at the console at the owner's word).
- **W4** (on the floor, a clear metre, the owner's hand on the power): `wheels go 5`, twice. Each time two pulses of
  569 ms (run as 600: the 50 ms cycle), wheel 9 turning 448 and 472 steps and 10 456 and 470, the other way: about
  40 degrees each, 3.9 to 4.1 cm at 56 mm. **The owner saw the robot go forward, straight, about 4 cm.** The wheels'
  counts and the floor agree; the plan does not: it assumes a wheel at 45 degrees a second from the first instant,
  and a servo speeds up and slows down (about 170 steps a pulse while driven, and it coasts on, torque off, between
  two). So `wheels go` goes about 80 % of what it is asked. Not changed yet: a closed `wheels go`, stopping on the
  wheels' own counts rather than on the clock, is the next change to this section.
- **W4 on the counts, then with a slow last pulse** (3.6): one fast pulse counted 490 of 582 and left 92; with the
  slow pulse, `wheels go 5` was one fast pulse of 1,000 ms and one slow one that reached its count after 703 ms:
  **9 turned 591 and 10 589 steps of 582, about 5.1 cm** by the wheels. The slow coast was about 22 steps over its
  stop, near the 15 assumed. **The owner saw the robot go forward, straight, about 5 cm.** W4 is done.
- Not yet: T4.

## 8. What comes after

A model given the wheels or the tower (`agent --arm` has `arm_pose` and `arm_move`): a word in `KEYS.TXT` as
`use:arm` is (`use:wheels`, `use:tower`), and one run holding the body at a time. Not designed here (D6).

## 9. Decisions for the owner

- **D1. The rule.** Recommended: the kernel may write to 7, 8, 9 and 10 **only** through the commands of this page,
  only the registers of section 5, and only from the console until D6.
- **D2. The bounds.** Recommended to begin: 45 °/s, 1,000 ms a pulse. Raised later by a change to this page.
- **D3. The tower's limits.** Recommended: measured on this unit by hand (4.2); lex-robot's numbers are not used.
- **D4. Where the rules live.** Recommended: in cancho-os (`body_rules.cho`) now; offered to cancho-robot, as task #14
  there, once they hold on the board.
- **D5. `ROBOT.TXT`.** Recommended: one owner-written file on the card for what is true of this robot and not of
  the kernel: the wheels' signs, radius and track, the tower's limits and which servo is pan. Read only; changed
  like `KEYS.TXT`, from the console.
- **D6. Models.** Recommended: later, after W4 and T4, by its own page.
- **D7. The floor.** Recommended: W4 only with a clear metre, the owner's hand on the power, and the pulse bound as
  in D2.
- **D8. How far one `wheels go`.** Recommended: 1 to 20 cm, in pulses of D2's bounds (3.5).

## 10. What it will not show

That the base went where it was told (dead reckoning only), anything about obstacles (nothing on the robot sees
them for the kernel), the head camera's cable, or that a wheel stops when the kernel dies (section 2: assumed not).
