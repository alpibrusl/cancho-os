# Stage 0: the arm as it really moves

> **Run on one real arm on 2026-12-08, one evening, the owner at the power for every run.** The left SO-101 arm on the
> bench's Pi 4, joints 1 to 5. The design is docs/training.md (section 4 and slice T5); the episode is
> docs/episode.md and the kick docs/kick.md. Nothing here was run with nobody at the arm.

## 1. What it is

No policy, no reward. A seeded list of small moves is run on the arm through the safety core, every cycle is kept
(docs/episode.md), and a model of each joint is fitted: how the position the servo reads follows the goal that was
written to it. The fit is judged on an episode it did not see, against the model that says the joint is at its goal
at once, which is what `sim/servos.cho` answers.

**Pass**, from the design: on the episode held out, each joint's error one second after a goal changed is under half
of the at-once model's.

## 2. The pieces

| | what | judged by |
|---|---|---|
| `train/plan.cho` | `plan <seed> <cycles> <where the arm is> <the box>`: a plan file for `EPISODE.ELF` | `tests/planjudge.py`, 32 checks |
| `train/fit.cho` | `fit <the episode held out> <episodes to fit on>`: a line a joint, then `pass` or `not` | `tests/fitjudge.py`, 12 checks |
| `train/ep2csv.cho` | `ep2csv <episodes>`: one CSV, a row a cycle, for any tool that reads CSV (docs/episode.md, section 8) | `tests/ep2csvjudge.py`, 27 checks |
| `train/bench.sh` | one episode on a real board: the plan made, put, run, the file brought back | the card's own hash of the file |

The three programs are cancho, for the trainer's machine, and are not parts of the kernel. Each judge is Python and
shares no code with what it judges. CI builds them and runs their judges; it has no real arm's numbers.

**A plan** begins where the arm is and ends there. A request differs from the one before by at most 12 degrees in any
joint; most move one joint, some two, some none, by 1 to 12 degrees; each is held 4 to 40 cycles, at least half of
them a second or more. If the arm is outside the box, the plan first walks to the nearest point of it and walks back
at its end. The same arguments give the same bytes.

**The model of a joint** is five whole numbers, and all its arithmetic is in quarter ticks so that the judge gets the
fit's sums to the last digit: the position read at a cycle follows from the one read the cycle before and the goal
written `d` cycles before, plus `o` ticks; if the joint was more than `b` ticks from that, it moved toward it by `k`
quarters of what is over `b`, at most `v` ticks. The fit tries every model of a grid (5,280 for a joint) and keeps the
one with the least summed error on the episodes it is given.

**A window** is a cycle where the goal written differs from the cycle before. The model starts from the position
read up to eight cycles earlier, is given the goals written since, and its position 20 cycles after the change is
held against the one read then.

## 3. What the arm taught before any fit

- **The rest pose is at the arm's edge.** The first box was the rest pose and a few degrees each way. The first
  episode ended at cycle 245 on three refusals of `limit.joint`: joint 2 rests one tick from its limit, and joint 3
  two. The second ended the same way on `limit.workspace`: with the elbow at 92 degrees and the wrist's pitch at -97
  the gripper is outside the bound. Both times the safety core refused, the episode ended itself, and no goal outside
  what it approved was written.
- **`arm check` over SSH is how a box is tried**: it judges a request and sends nothing. Every corner of a box was
  asked before the box was used. Joint 1 below -3 degrees is `collision.tower`.
- **What is written is not what is asked.** The core clamps the gripper's speed, so the goals on the wire walk toward
  a request a few ticks a cycle. The fit is of the read position against those goals, which are in the file.
- **A box near rest cannot pass.** With joints 2 to 4 held to four or five degrees there are some thirty windows a
  joint, and on the episode held out joint 4's ratio was 0.53.

So the plans were given a **working box** away from the limits, and walk to it from rest and back:

| joint | rest | working box | off rest |
|---|---|---|---|
| 1 | 4 | -3 to 18 | |
| 2 | -101 | -92 to -80 | 9 to 21 |
| 3 | 96 | 75 to 87 | 9 to 21 |
| 4 | -95 | -86 to -74 | 9 to 21 |
| 5 | 7 | -20 to 40 | |

The cost is the owner's to weigh and was taken by the owner at the arm: a stop that trips drops the arm from up to 21
degrees of shoulder above its rest.

## 4. The runs

| episode | seed | box | cycles written | refused | ended |
|---|---|---|---|---|---|
| S1 | 1 | rest, first | 242 | 3 | three refusals in a row (`limit.joint`, joint 2) |
| S2 | 2 | rest, joints 2 and 3 narrowed | 246 | 3 | three refusals in a row (`limit.workspace`) |
| S3 | 3 | rest, narrowed again | 530 | 0 | the plan's end |
| S4 | 4 | the same | 1,932 | 0 | the plan's end |
| S5 | 5 | the same | 1,930 | 0 | the plan's end |
| W1 | 11 | working | 566 | 0 | the plan's end |
| W2 | 12 | working | 1,966 | 0 | the plan's end |
| W3 | 13 | working | 1,976 | 0 | the plan's end |
| W4 | 14 | working | 1,964 | 0 | the plan's end |

Every cycle began 50 to 56 ms after the one before. The stop's output (cancho-hdl's `stop`, in the FPGA's flash,
watched by a second machine) was on from 2 s after `arm power on` to the end of each run, and drives no switch yet.
In W1 every joint moved 15 to 18 degrees. After each run the arm was back at its rest pose with the torque off. Each
file brought back over SSH has the hash the card gives for it.

## 5. The fit

Fitted on W2 and W3, judged on W4. The error is the mean over the windows, in ticks (11.4 to a degree).

| joint | d | k | v | b | o | windows held out | at-once | fitted | ratio |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 3 | 4 | 12 | 3 | 0 | 139 | 6.6 | 1.5 | 0.22 |
| 2 | 3 | 3 | 12 | 3 | -3 | 146 | 8.6 | 2.7 | 0.32 |
| 3 | 3 | 4 | 12 | 10 | 12 | 194 | 17.2 | 2.2 | 0.13 |
| 4 | 3 | 2 | 16 | 3 | 0 | 144 | 7.0 | 1.7 | 0.25 |
| 5 | 3 | 2 | 16 | 6 | 0 | 136 | 6.7 | 0.9 | 0.13 |

**It passes**: every ratio is under 0.5. With each of the other two long episodes held out in turn, and with W1, it
passes too (the worst ratio of all, 0.33, is joint 4's with W3 held out), and the numbers found move little: a delay
of 3 or 4 cycles, an offset of -3 ticks for joint 2 and 12 for joint 3, none for the others.

Read plainly: a joint does nothing for about 150 ms after its goal changes, then moves 12 to 16 ticks a cycle, and
stops 3 to 10 ticks short. Joint 3, the elbow, settles a degree past where it is asked, the same way every time.

## 6. What this does not show

- One arm, one evening, one working box, at one torque limit (30 %) and one acceleration. Nothing about the right
  arm, the gripper, a warm servo or another day.
- The model has no speed of its own and no load: it explains a second ahead, in a box 12 degrees wide. Whether it
  holds for a reach across the workspace is stage 1's to find out.
- "A second ahead" is from a reading eight cycles before the change at most, so an error that builds over many
  seconds is not measured.
- The grid is coarse and the delay it found is in whole cycles of 50 ms.
- The episode's file has no load, voltage or temperature of a servo yet (docs/training.md 5.5).
- **Nothing ran with nobody there.** The stop cuts nothing until a switch is on the arm's supply, and no key holds
  `use:arm`. The hour of episodes that T5 asks for is not done.

## 7. Next

The simulator of docs/training.md 5.6 (T6, in cancho-robot) takes these five lines as its joints. The hour with
nobody at the arm waits for the switch and for a key the owner writes.
