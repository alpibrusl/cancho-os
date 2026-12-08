# The arm learns with nobody at it: training through cancho-os

> **Status: design, nothing built; the owner took section 7 as proposed (2026-12-08).** Written 2026-12-08 from main
> at 0.0.117 and the open pull requests of cancho-os, cancho-robot, cancho-rl, cancho-gpu and cancho-hdl. Sections 1
> to 6 are the design; section 7 is what was decided. What was read in a document is marked **[read]** with where, what was measured **[measured]**, what is
> chosen here **[choice]**, and what nobody knows yet **[unknown]**.

## 1. What is asked

The owner, 2026-12-08: a way to train cancho-robot's arm automatically, using cancho-os.

"Automatically" is taken to mean this: an owner lends a bounded grant once (which arm, which box, how fast, how many
episodes, until when). After that episodes run, are judged and improve a policy with no person asked and no person
watching. The person is the lender and the off switch, as everywhere in docs/independent.md.

That sentence cannot be true today for one reason, and it is not software: if the board loses power or the kernel
dies, the servos hold the last goal they took and nothing stops them (docs/envelope.md 3.3, cancho-os PR 235). So
the first slice here is a stop in hardware, and every slice before it is run with the owner's hand on the power.

## 2. What there is

- **One way to write.** `arm step` reads the arm, asks `safety.approve`, and writes the goals `approve` wrote to
  servos 1 to 5, at acceleration 20 and a 30 % torque limit; a cycle is 50 ms; a request older than 300 ms ends the
  motion part of the way **[read: docs/demo-arm.md 8, 9]**. The real left wrist was rolled and returned
  **[read: demo-arm.md 10]**.
- **A model with a key.** `use:arm` lends `pose` and `move a1 a2 a3 a4 a5` to the line `agent --arm` and to no other
  program (`-13`) **[read: docs/arm-key.md 2]**. Every request is a line of the record.
- **Pictures.** The kernel takes a whole picture from a camera and streams up to three; it decodes none
  **[read: docs/uvc.md]**. `src/seen.cho` judges whether a gripper camera's picture changed across a step; built on
  the host, not on the board **[read: docs/seen.md]**.
- **Simulated servos** for QEMU (`sim/servos.cho`): a servo with torque on is at its goal at once. It models the
  protocol, not the motion **[read: its header]**.
- **Not in this repository.** cancho-gpu trains small networks on the Mac's GPU (an MLP step at 0.30 ms)
  **[read: its README]**. cancho-rl has run its loop for language models (R0 to R4); its control track for the robot
  is an outline "waiting on a simulator" **[read: its README and design 4b]**. cancho-hdl has a deadman for the Tang
  Nano 20K (`rtl/deadman.v`: enable, a timeout in ms, a kick sequence) whose `torque_ok` drives an LED and no pin, and
  a listen-only `tap` design on header pin 76 **[read: `rtl/top_deadman.v`, `rtl/top_tap.v`]**.
- **Designs still open** that this one leans on: the envelope (PR 235), the board's temperature (PR 232), the wheels
  and the tower (PR 230).

**Missing**: a stop that does not need this kernel; a program other than the model's loop that may use the arm; a
loop that asks at a fixed rate from something other than a model; a policy that runs on the board; an episode as a
file; a model of how the arm really moves; a judge that is not the arm's own servos.

## 3. The shape

Three roles, and each can be wrong without the others being wrong with it.

| role | where | does | cannot |
|---|---|---|---|
| the body | the Pi 4, cancho-os | runs episodes through `safety.approve`, records them | learn; change its own policy file |
| the trainer | the Mac, cancho-rl on cancho-gpu | fits the arm's model, trains the policy, sends a weights file | reach the bus; write a verdict |
| the witnesses | a camera, the FPGA's tap, a judge that reads them | say what happened | move anything; write a policy |

- **Nothing learned writes a packet.** A policy's output is a request of five angles, the same request a model makes
  with `move`. It goes to `safety.approve` and what is written is what `approve` wrote. `write_one` stays the one
  builder of a writing packet and `tests/buswrites.py` stays the judge of the wire **[read: CLAUDE.md]**.
- **The board does not train.** It has no GPU, and a trainer on the board would be a program holding both the arm and
  the thing that decides what the arm does next.
- **Agents report to agents.** The trainer and the judge are agents with keys of their own; neither key holds what
  the other writes (section 5.8). A run that ends, for any reason, tells the trainer; the owner is told only that a
  run stopped on a bound.

## 4. The stages

Each stage is the previous one's data, and each can end the work with a written result.

**Stage 0: the arm as it really moves.** No policy, no reward, no reset. The body makes a seeded list of small moves
inside a box well inside every joint's range, and records what was asked, what was approved and what the servos read,
cycle by cycle. The trainer fits, per joint, how the read position follows the goal (lag, the sag under the arm's own
weight, play). **Pass**: on moves held out, the fitted model's position error after 1 s is under half of the
at-once model's (`sim/servos.cho`'s), per joint, with both numbers in the table. A model that does not beat it is the
result, written down.

**Stage 1: reach and follow.** A small network (two hidden layers, tens of units **[choice]**) is trained in the
simulator of 5.6 to bring the gripper to a target pose and to follow a slow path, then run on the body. The reward
is the pose from the servos' positions through `kinematics`; the gripper camera's `seen` verdict is the second
witness that the arm moved at all. It resets itself: every episode starts from wherever the last one ended, by a move
to a start pose. **Pass**: on the real arm, over 100 targets from a held-out seed, the median final distance and the
refusals per episode, against the same targets given to `arm step` directly (the baseline is the inverse kinematics
that already exists; a policy that is not better at anything is the result).

**Stage 2: something on the table.** A block pushed to a mark. This needs what stages 0 and 1 do not: a camera that
sees the arm and the table together, a measure of the block from its picture, and a way to put the block back. It is
named so that the design does not end where the questions get hard; nothing of it is designed here.

## 5. The pieces

### 5.1 A stop that does not need this kernel (first)

The deadman in cancho-hdl cuts the servos' supply when the kernel stops saying it is alive.

```
Pi 4 header pin ──kick──▶ Tang Nano 20K ──torque_ok──▶ driver ──▶ switch in the arm's 12 V line
Pi 4 ground ─────────────▶ ground                                (open with no signal)
```

- **The kick is one wire**, not the FPGA's USB serial port **[choice]**: a header pin of the Pi 4 that the kernel
  toggles, and the Pi's ground. Both sides are 3.3 V. The kernel then needs no driver for the board's USB bridge, and
  the stop does not depend on the USB stack it is there to outlive. On the Pi 4 it is GPIO 23 (header pin 16, with
  ground beside it on pin 14) **[choice]**: its function word (GPFSEL2) and the set and clear words are held by no
  capability today.
- **As designed in cancho-hdl** (`DESIGN=stop`, `rtl/stop.v`, branch `deadman-wire`, 2026-12-08; simulated, placed
  and routed, loaded on no board): no register and no serial port. Power comes on after eight edges in a row, each
  10 to 150 ms after the one before. It drops when 150 ms pass with no edge, or when an edge comes sooner than 10 ms
  (a loop that spins, or noise), and stays off until the wire has been still for a second. A wire that is not
  there, a level that never changes and one stray edge are all no power. `kick` is the board's pin 76, `power` its
  pin 80.
- **Measured on the board, 2026-12-08** (the design in the FPGA's memory; a Pi 5 kicking from GPIO 23 and reading
  `power` on GPIO 24; cancho-hdl `tests/hardware/stop_bench.py` and `docs/fpga-experiments.md`): 17 checks of 17. In
  20 stops power dropped 150.009 to 150.014 ms after the last kick. 200 kicks at 50 ms, 100 at 12 ms and 30 at
  140 ms never dropped it. The times are the Pi's, not a scope's, and nothing but a Pi's input was on pin 80.
- **Before the design was loaded, pin 80 read high** against the Pi's pull-down: a board just powered, with whatever
  its flash holds, would close the switch. So the design is in the flash before a switch is wired to it, and the
  bench shows the driver's pull-down winning against a board with no design **[unknown: how strongly it pulls]**.
- **`torque_ok` goes to a header pin** (today an LED), and from there to a driver, because a 3.3 V pin cannot hold a
  relay's coil. The switch is open with no signal: an FPGA with no design in it, a broken wire or a dead driver all
  mean no power. That has to be seen on the bench, not assumed.
- **The design is written to the board's flash.** Loaded into memory only, as every design so far was, it is gone at
  power-off and the arm could never be powered again without a second machine.
- **Who kicks** (amended 2026-12-08, on reading the kernel: with the switch in place the servos have no power until
  eight kicks have come, so a step cannot be the first to kick, and a model's moves are seconds apart). The supply
  is asked for and given up by name: `arm power on` and `arm power off`, and `arm rest` gives it up after torque is
  off. Asking is making GPIO 23 an output; giving up is making it an input again, which is also what a restart
  leaves. While it is asked for, the kernel's own loop kicks at every pass, and so do the waits inside a step: the
  pin is a function of the clock (its level is the parity of the 40 ms slot the clock is in, written only in a
  slot's first 30 ms, so two edges are never closer than 10 ms). Nothing is kept in the kernel's memory: what is
  asked is the pin's own function word, and the level is read from the pin.
- **What that stops, and what it does not.** A kernel that traps, halts, spins or restarts stops kicking, and so
  does one whose loop is held for more than about 110 ms by anything (a long write to the card, a key exchange):
  that is a trip, by design, and on the board it will be measured how often honest work causes one. A program that
  drives the arm and then hangs while the kernel goes on is **not** stopped by this: the servos hold the last goal,
  as today, at the 30 % torque limit. `episode` ends its own run (5.4); a bound on a run that does not end is left.
- **The window is 2 s, not 150 ms (measured 2026-12-08, a real Pi 4 into the stop's board; cancho-os branch
  `arm-kick`, `docs/kick.md` section 6).** At 150 ms, seven of fifteen ordinary console lines tripped the stop: this
  kernel has one loop and no interrupts, and long serial output, the card and a silent servo each hold it longer.
  A dead kernel does not leave the arm moving (the servos hold a goal one small step away); what the stop is for is
  an arm held torqued with nobody there, and two seconds serves that. So the kernel kicks every 250 ms, the stop
  drops power after 2 s without an edge and wants 3 s of quiet after a trip. With that: power 1.95 s after it is
  asked for, fourteen of the fifteen lines held, power gone 1.93 s after it is given up and **1.87 s after
  `crash null`**, the board back with the pin an input. Every "150 ms" and "40 ms" above is the first window's.
- **What a trip does.** The arm goes limp and falls where it is. From a pose over the table that is a drop of a few
  centimetres; the box of stage 0 is chosen so that every pose in it is one the arm may fall from.
- **Measured so far**: kicked at 100 Hz from the Pi 5 through the board's serial port for 20 s a run, a 10 ms timeout
  tripped 75 times and 15 ms to 100 ms never, idle and under load; it is the host's view of the timing, and the
  output was an LED **[measured: cancho-hdl `docs/fpga-experiments.md`, on the branch of its PR 30, not merged]**.
  Nothing is measured with a wire for the kick. With a 50 ms cycle the timeout is 150 ms **[choice]**: two kicks may
  be late.
- **The driver's input has its own pull-down** (10 k to ground): an FPGA with no design loaded does not drive its
  pins, and it is this resistor that holds the switch open then.
- **[unknown]**: the type of the two MOSFETs on the bench; whether there is a relay; the arm's supply current at
  stall, which sizes the switch; which header pins of the Tang Nano are free beside 76.

**Pass**: with the arm resting and torque off, `crash null` during a run opens the switch within the timeout plus one
cycle, measured on the supply line; a run that ends well opens it too; with the FPGA unprogrammed the switch is open.

### 5.2 A witness on the wire

The `tap` design listens to one arm's data line and gives every byte a time. Ground first, then the data line through
a divider (4.7 k over 10 k, for a 5 V line) to pin 76; never the servo supply. **The line's voltage is measured with
a meter first**: it is assumed 5 V and is **[unknown]**. The tap and the deadman are two designs today; one board
carries one of them until they are joined.

What it gives training: for each episode, the count of writing packets on the wire, from something that is not the
kernel. A refused request that put a write on the wire is a failed run whatever the record says.

### 5.3 A second program that may use the arm

`use:arm` is lent only to the line `agent --arm`. An episode is not a model's loop: it asks at every cycle, from a
list or from a network. **[choice]** One more program, `episode`, may dial `arm` under a key that holds `use:arm`,
with the same two requests through `src/armline.cho`. It is a loaded program in its own block, lent the directory it
reads (`TRAIN/IN`) and the one it makes files in (`create:TRAIN/EP/*`), and nothing else: no network, no other file.
No new grant, and still nothing that names a servo, a register or a packet.

> **As built (2026-12-08, cancho-os PR 242, `docs/episode.md`):** the arm's line had only `move`, a whole
> step answered once, so a cycle could not be asked or recorded through it. One request was added, `step`, which is one
> cycle; the kernel paces it at 50 ms. `episode` is a program file whose approved row names the arm (`net_out "arm:1"`),
> so the lending is a person's yes to a manifest and no new grant. Different from 5.4 and 5.5 below: the file is written
> whole at the episode's end; a servo's load, voltage and temperature are not in a line; the record has one line for an
> episode's cycles; a plan is a list only (no weights yet). The stop's design is in the FPGA's flash since the same day.

### 5.4 The episode

`episode <plan>` runs one plan file to its end.

- A plan says: the start pose, the number of cycles, and either a list of requests (stage 0) or the name of a
  weights file (stage 1). Its SHA-256 is in the record when it is put, as for any file.
- A cycle is the 50 ms cycle there is. Each cycle: read the arm, make the request, `move`, kick.
- **The policy runs on the board** **[choice]**: a forward pass of a small network in cancho, floating point through
  `std.math` as `kinematics` already does. A policy on the Mac would put the network between the reading and the
  request; the 300 ms rule would make that safe and nothing would make it steady.
- **It ends by itself** on the first of: the plan's end; a joint's servo that did not answer; an error flag in a
  servo's answer; the board's temperature bound (PR 232) or a servo's own; three refusals in a row; the supply's
  voltage outside its range. Each is a named reason in the episode's last line.

### 5.5 An episode as a file

One file for each episode in `TRAIN/EP`, made once and never changed. A line for each cycle: the cycle's time, the
six positions read, the request, the verdict and its rule, the goals written, and each servo's load, voltage and
temperature **[unknown: their registers are to be read from the servo's own table, not from memory]**. The first
line names the plan and the weights by SHA-256; the last says why it ended. The record (`LOG.TXT`) gets one line for
an episode, not one for a cycle.

The trainer's key reads `TRAIN/EP` and pulls the files over SSH. A file is text: 20 lines a second, a few hundred
bytes a line; an hour is a few tens of megabytes, which the card has and the trainer removes nothing of.

### 5.6 The arm in the trainer's machine

The simulator belongs to cancho-robot, as cancho-rl's design says: environments stay where they live. It is the
arm's kinematics, stage 0's fitted model of each joint, and **the same `safety.cho`** in the loop, so that a policy
is trained against the refusals it will meet. The interface is the one cancho-rl 4b asks for: reset with a seed, step
with a request, an observation and a reward, done, and many at once.

It is not `sim/servos.cho`, which stays what it is: a bus for QEMU. And no number from it says anything about the
real arm; only stage 1's run on the body does.

### 5.7 The judge

- **Stage 0** has no judge: there is no success to judge, only a fit, and the held-out moves judge the fit.
- **Stage 1**: the pose from the servos, the gripper camera's `seen` verdict (did the picture change when a joint
  turned, and stay when none did), and the tap's count of writes. Three witnesses with different ways of being wrong.
- **Stage 2** needs a measure of the table from a fixed camera. **[choice]** A mark that is found by arithmetic on
  the picture, not a language model's opinion of it: on 2026-11-03 a vision model called a visible gripper absent in
  one frame and described a table that was not in another, out of four. Pictures are decoded off the board until a
  decoder in cancho exists. No picture is committed anywhere: they show the room.

### 5.8 Who holds what

| key | holds | so it can | and cannot |
|---|---|---|---|
| the runner's (on the board) | `use:arm`, `read:TRAIN/IN`, `create:TRAIN/EP/*` | run episodes, write each once | change a plan, a policy or an episode |
| the trainer's | `read:TRAIN/EP`, `create:TRAIN/IN/*` | pull episodes, put a new plan or weights | move the arm; write a verdict |
| the judge's | `read:TRAIN/EP`, `create:TRAIN/VERDICT/*` | say what each episode was worth | move the arm; put a policy |

The owner writes the three lines of `KEYS.TXT` once. A run's bounds (the box, the episodes, the hour it ends) are the
grant: the box in the plan's allowed range, checked by `episode` before the first cycle; the end by a login that
ends (docs/ssh-certificates.md). Widening any of them is the one thing that goes back to the owner.

## 6. Slices

| | slice | where | needs | done when |
|---|---|---|---|---|
| T1 | this document | cancho-os | nothing | merged |
| T2 | the stop: kick by one wire, `power` on a pin, flash | cancho-hdl, then the bench | a driver and a switch; the supply's current measured; the owner | 5.1's pass, on one arm. **The design and its timing: done on the board (5.1); flash, driver and switch are not** |
| T3 | the kick from the kernel | cancho-os | a header pin's registers in `main`'s bounds | in QEMU's own trace of the pin's registers: no write before `arm power on`, set and clear by turns while it is on and through an `arm step`, none after `arm power off` or `arm rest`; then the same pin into the board of T2 . **Merged (cancho-os PR 242); run on the real Pi 4 into the board of T2, whose output held through four episodes (5.1, `docs/kick.md`)** |
| T4 | `episode` with a list of requests, and the episode's file | cancho-os | T3 | in QEMU, a plan of 100 requests gives a file whose writes are `buswrites.py`'s, byte for byte . **Merged (cancho-os PR 242, `docs/episode.md`). In QEMU: 1,240 goals, value for value. On the real left arm: four episodes with the owner at the power, the wrist 24.8 degrees out and back in 120 cycles 50 ms apart** |
| T5 | stage 0 on the real left arm | the bench | T2, T4; the owner at the first run, nobody at the second | an hour of episodes with nobody at it; the fit and its held-out error written down |
| T6 | the simulator from the fit | cancho-robot | T5's data | cancho-rl's C0: steps a second, a random and a scripted baseline, seeded |
| T7 | the policy trained | cancho-rl | T6 | its C1 to C3 |
| T8 | the policy on the board | cancho-os | T7's weights file | the board's forward pass equals the trainer's on 1,000 inputs, to the last bit or to a stated bound |
| T9 | stage 1 on the real arm | the bench | T8, the tap | section 4's pass, against `arm step` on the same targets |

T2 and T3 to T4 do not wait for each other. T6 can begin on QEMU's episodes to fix the interface, and is believed
only on T5's.

## 7. Decided

Proposed here and taken by the owner as proposed, all ten, on 2026-12-08 ("follow your recommendation").

1. **The stop comes first**, and until it passes every run has the owner at the power.
2. **The stop cuts the supply** and the arm falls limp. The other stop, a gate in the data line that turns torque off
   (cancho-robot's docs/fpga-integration.md, placement B), needs the line's direction control measured and is left.
3. **The kick is a wire from a header pin**, not the FPGA's serial port over USB.
4. **Power only during a run**: the arm rests with torque off between runs.
5. **Stage 0 before any policy**: the first thing learned is the arm, not a task.
6. **The policy runs on the board**; the trainer never sits between a reading and a request.
7. **`episode` is a second program under `use:arm`**, not a new grant.
8. **The left arm only**, joints 1 to 5. The gripper, the wheels and the tower are not in it.
9. **The arms stay on the Pi 4.** On the Mac they would be moved by a program that this kernel neither judges nor
   records.
10. **cancho-robot's drafts for actuation and teleoperation** (its PRs 27 and 29, October) are not needed by any
    slice here. Whether they are closed is the owner's.

## 8. What it will not show

- That a policy trained this way is good at anything a person wants: stage 1's tasks are ones the existing inverse
  kinematics already does. They are there to prove the loop, and the comparison says so.
- That the arm is safe with nobody near it. The stop removes power; a falling arm, a pinched cable and a hot servo
  are still possible, and the workspace and collision rules run on estimated geometry (docs/envelope.md 3.1).
- Anything about the right arm, the gripper, or two arms at once.
- That the simulator is the arm. Its error is stage 0's held-out number and no smaller.
- That the three witnesses are independent of everything: the servos' positions and the episode's file both come
  through this kernel. Only the camera and the tap do not.

## 9. What would show this wrong

- A trip of the deadman during a run that was going well: the kick is not steady at 50 ms, and the timeout or the
  kick's place is wrong.
- A stage 0 fit that is no better than at-once: the servos' own loop hides the lag at this speed and torque, and
  the simulator can be the simple one. That is a result, and a cheap one.
- An hour of episodes that leaves a servo hot or a joint's zero moved: the 30 % torque limit and the box are not
  enough for running without a person, and T5's second run does not happen.
- A forward pass on the board that takes a large part of the 50 ms cycle: the policy goes to the trainer's machine
  after all, and decision 6 is overruled by measurement.
