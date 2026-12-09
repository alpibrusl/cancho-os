# The policy on the board (T8)

> **Status: slices 1 and 2 done (2026-12-09), slice 2 measured in QEMU only; slice 3, the real arm, not run.** T8 of docs/training.md (PR 237): the network the trainer made runs on the
> board, in cancho, and asks the arm a cycle at a time from what it reads. Its exit there: *the board's forward pass
> equals the trainer's on 1,000 inputs, to the last bit or to a stated bound.*

## 1. Why now

Three rounds of docs/rounds.md ran the policy **open loop**: its requests were worked out in the simulator and the arm
was given the list. The arm then misses by what the simulator gets wrong (2 to 5 mm on reaches). A policy that reads
the arm at every cycle can take some of that back; that is stage 1 (T9). T8 is the piece before it: the same network,
with the same numbers, on the board.

## 2. Decisions

**D1. The network is a pure module of cancho-robot, `src/policy.cho`** **[choice]**: weights and an observation in,
an action out, no capability. Vendored into cancho-os as `safety.cho` and `kinematics.cho` are (changed there, never
here). The trainer's environment (`reach_env`) can use the same function when training moves to cancho (C2).

**D2. Floats are float64 throughout** **[choice]**. The trainer keeps float32; the export widens each weight exactly,
and the reference pass for the check is torch in float64 on those widened weights. f32 on the board would save memory
nobody is short of (10 k weights, 80 KB) and make "the same" harder to say.

**D3. The weights file is text, one weight a line as its 64 bits in decimal** (`float_of_bits`, cancho edition 7)
**[choice]**: bit for bit what the trainer exported, with no float parser in between. A first line names the shape
(`policy 8 64 64 5 tanh`) and how the observation is scaled; the file's SHA-256 goes in the episode's first line and
in the record, as a plan's does. A file that is not that shape is refused before the arm is dialed.

**D4. What "the same" is** **[read: cancho docs/float-math.md]**: cancho's `tanh` is within 3 ulp of the true one and
torch's within its own; the sums are in another order. So not bit for bit: the bound is **1e-12 on each output**, and
**the action sent** (thousandths, rounded, then whole degrees of the request) **identical** on all 1,000 inputs except
any within 1e-9 of a rounding boundary, which are counted and named. The inputs: 500 observations the policy meets
in the simulator and 500 drawn over the box widened by half on each side, targets up to 0.3 m away.

> **As built (slice 1):** round 1's policy, the worst of 5,000 outputs **1.8e-15** from torch's in float64, every action
> as sent equal, none near a boundary. A tanh scaled by 1.000001, the metres' scale changed and the bias dropped each
> fail the check (cancho-robot `tests/policy_check.py`, in its CI).

**D5. The observation is computed on the board as the simulator computes it** (cancho-robot `reach.observe`): the
five joints in degrees from the ticks read (`calibration`), and the target less the gripper (`kinematics.forward`),
in metres; then rounded as `reach_env` rounds it (thousandths of a degree, micrometres), because that is what the
policy was trained on. The action: each joint's request moves by the action times 4 degrees, kept inside the box,
whole degrees, as `reach.step` does.

**D6. Nothing about the arm's safety changes.** Every request is still `step a1..a5` through `src/armline.cho`, judged
by the safety core and paced by the kernel; the box of TRAIN/IN/BOX.TXT bounds every request; three refusals in a
row end the run. The policy is one more way of choosing a request, as the plan is.

**D7. A second program, `REACH.ELF <weights> <targets> <name>`** **[choice]**, not a mode of `EPISODE.ELF` (717
lines, a list): targets are a file of points; for each, the policy asks until it is within a distance or a number of
cycles, then the arm walks back to rest as the plans do. Its file has the episode's line format, so
`tests/reach_real.py` reads it unchanged. Same row: `TRAIN/IN` read, `TRAIN/EP` made, the name `arm`.

> **As built (slice 2):** `programs/reach.cho`. The readings are turned to degrees with the ranges the targets file
> gives (`spans`, ten ticks, as `arm pose` shows them): the program is lent no way to ask the kernel for them, and a
> wrong range only aims the policy wrong, never past the box or the safety core. The gripper is truncated to a
> micrometre, as cancho-robot's `sim_driver where` gives it, where `reach_env` rounds the difference: at most 1 um
> apart. The arm is asked the rest pose first, so the arm must already be near it (else three refusals end the run,
> nothing moved). What `EPISODE.ELF` and `REACH.ELF` share (numbers into lines, a file read whole, the file made once,
> a cycle asked) moved unchanged into `programs/trainfile.cho`; `episode.sh` still passes its 26 checks.
> In QEMU (`./reach.sh`, ten checks, in CI): three targets, 435 cycles, every one 50 ms after the one before, none
> refused; `tests/reach_judge.py` (its own chain of so101.cho's numbers and its own network, in Python) gives each of
> the 360 requests of the policy from the reading before it, none at a rounding edge. A request changed by one degree
> in the file, and the program moving 3 degrees an action instead of 4, each fail it.

## 3. Slices

| slice | what | shown when |
|---|---|---|
| 1 | `policy.cho` in cancho-robot; the export (cancho-rl `scripts/c1_export.py`) and `tests/policy_check.py` | D4's bound on 1,000 inputs, the actions identical; a changed weight and a changed tanh each seen failing |
| 2 | `REACH.ELF` in QEMU with `sim/servos.cho` | a run's requests equal the same weights' in cancho-robot's simulator, cycle for cycle, from the same readings |
| 3 | `REACH.ELF` on the real left arm, the owner at the power | T9: closer than the open-loop plans on the same targets, by the paired gate of docs/rounds.md |

## 4. What it will not show

That the policy is good: only that the board runs the one that was trained. How long a forward pass takes on the
Pi 4 is measured in slice 3, not assumed (about 10,000 multiplications and 128 tanh a cycle, against 50 ms).
