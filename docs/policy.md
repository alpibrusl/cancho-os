# The policy on the board (T8)

> **Status: slices 1 to 3 done (2026-12-09): the round-1 policy ran on the real left arm once and did not settle (section 5); D8, the network seeing the request it holds, built (slice 4) and run on the real arm: 2.0 mm at the end of a reach, on average, against 6.3 for the open-loop plans (section 6).** T8 of docs/training.md (PR 237): the network the trainer made runs on the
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

**D8. The network also sees the request it holds** **[choice, 2026-12-09, after slice 3]**: five more inputs, each
joint's request held less its reading, in degrees times 0.01, so the shape is `policy 13 64 64 5 tanh` (5,381 weights).
The arm follows a request three cycles late (the fitted delay, cancho-robot `sim.left_model`), and a network that sees
only where the joints are cannot know what it has already asked for: it keeps pushing and swings past (section 5). The
request held is known exactly on both sides: `reach.step` keeps it (the rest pose at an episode's start, a refused
request forgotten) and `REACH.ELF` keeps the same. Nothing is added to `reach_env`'s output: the trainer tracks it
from the actions and the rules, as the board does. A file of the old shape is refused (D3).

> **As built (slice 4):** cancho-rl `c1_reach_ppo.py --held` from round 1's weights (the new inputs' weights zero), on
> the family of eight models, 400 updates: **1.6 mm** at the end in the simulator's evaluation, 600 reaches of 600
> within 1 cm, none refused. cancho-robot `policy.cho` at 13 inputs: 1,000 actions within 2.7e-15 of torch's, every
> action as sent equal; the new inputs' scale at 0.011 fails it. `./reach.sh` with those weights: ten checks of ten,
> 360 requests given again by the judge; `REACH.ELF` with the held request's sign reversed fails it.

## 3. Slices

| slice | what | shown when |
|---|---|---|
| 1 | `policy.cho` in cancho-robot; the export (cancho-rl `scripts/c1_export.py`) and `tests/policy_check.py` | D4's bound on 1,000 inputs, the actions identical; a changed weight and a changed tanh each seen failing |
| 2 | `REACH.ELF` in QEMU with `sim/servos.cho` | a run's requests equal the same weights' in cancho-robot's simulator, cycle for cycle, from the same readings |
| 3 | `REACH.ELF` on the real left arm, the owner at the power | the run judged as in slice 2; how near it ends, against the open-loop plans on the same targets |
| 4 | D8: the network at 13 inputs, trained, checked against torch, `REACH.ELF` and its judge again in QEMU | as slices 1 and 2; then round 4 on the arm |

## 4. What it will not show

That the policy is good: only that the board runs the one that was trained. How long a forward pass takes on the
Pi 4 is measured in slice 3, not assumed (about 10,000 multiplications and 128 tanh a cycle, against 50 ms).

## 5. Slice 3: the first run on the arm, and why D8

**[read]** 2026-12-09, `REACH.ELF W1.TXT T3.TXT R31.EP`: round 1's weights, the twelve targets of round 3's policy
plans. `tests/reach_judge.py` gave all 335 requests of the policy from the reading before each (six checks of six).
The gripper came within 2.0, 2.2 and 1.5 mm of the first three targets and was 8.7, 8.1 and 9.2 mm off when each reach
ended (the open-loop plans: 3.0, 4.4, 9.3). Near each target the requests of the shoulder and the elbow swung up to 4
degrees a cycle, one way then the other (0.6 to 1.0 degree a cycle on average). On the third target the swing took
the gripper out of the workspace and the safety core refused three requests in a row: the run ended there, as D6 says.

**[read]** The simulator does the same: the same weights, closed loop through `sim_driver` with round 2's model, from
the same readings, come within 2.0 and 0.9 mm of targets 2 and 3 and end 7.3 and 8.1 mm off, swinging as much. So it is
the policy, not a gap between the simulator and the arm. Trained again with the five inputs of D8 (from round 1's
weights, the new inputs' weights zero at the start, 400 updates, round 2's model): **1.3 mm** at the end in the
simulator's evaluation (600 reaches; 598 within 1 cm) against 6.5 mm for the same training without them, and from the
real run's three readings 2.7, 2.7 and 0.9 mm at the end, swinging 0.15 to 0.26 degree a cycle, much the same with one or
two more cycles of delay in the model. A bonus near the target and a cost on moving (tried too) did less.

## 6. Round 4: the policy that sees its request, on the arm

**[read]** 2026-12-09, `REACH.ELF W4.TXT T3.TXT R41.EP` (round 4's weights, section 2 D8; the same twelve targets as
section 5; the wrist roll walked back to rest first, 4 degrees a step, from where `arm rest` had let it fall). All twelve
targets, 1,764 cycles, none refused; the judge gave all 1,440 requests of the policy again. Where each reach ended:

| target | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| round 4, closed loop (mm) | 2.5 | 1.0 | 2.4 | 0.7 | 1.1 | 2.0 | 2.6 | 1.1 | 1.9 | 1.4 | 1.7 | 5.2 |
| round 1's weights, closed loop (section 5) | 8.7 | 8.1 | 9.2 | | | | | | | | | |
| round 3, open-loop plans | 3.0 | 4.4 | 9.3 | 6.0 | 4.4 | 2.6 | 9.2 | 11.0 | 6.8 | 2.0 | 2.4 | 15.2 |

Mean 2.0 mm (sd 1.2), eleven of twelve within 5 mm; against the open-loop plans on the same targets 4.4 mm closer on
average, paired t 4.3 (docs/rounds.md's gate asks for 2). The requests near a target moved 0.14 to 0.22 degree a cycle
(0.6 to 1.0 with round 1's weights), and the distance over each reach's last 40 cycles is the distance at its end:
the arm stays. One board, one run, twelve targets.

