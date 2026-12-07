# Demonstration 3: any model moves the arm

> **Status: steps 1 to 3 of section 5 built; steps 2 and 3 run on the real left arm (2026-12-05, 0.0.111, section
> 10): a hold that moved nothing, and the wrist rolled 1.6 degrees and back (too small to see) and then 12 degrees and
> back, which the owner saw. Step 4, a model moves the arm, is built: in QEMU against simulated servos, and a scripted
> model has rolled the real wrist and back (0.0.112, section 11). A real model has moved the simulated arm (0.0.113)
> and rolled the real wrist 9 degrees and back (0.0.112, section 12), again with the full question (0.0.115). Step 5 is not built.** The third of #120's demonstrations
> (epic #105, task #118). The owner said on 2026-12-05 that the servos may now be written to; until that day the rule
> was that no packet that writes could be made at all. Sections 1 to 7 are the design, written before the code;
> section 8 is what was built and measured, and where it differs.

## 1. What was asked (#120)

"Any model moves the arm. A move outside the proven envelope is refused before the motor turns. The cable is
pulled, and the arm stops." A script that runs in QEMU in CI against the simulated servos and on the real board,
and a recording made from that script.

## 2. What there is

- **Reading, on the real arms.** Two SO-101 arms through their own USB adapters on the Pi 4: every servo found,
  its position, the range it holds (registers 9 to 12), the arm's pose (docs/usb.md). The positions were checked
  against a second reader; **the pose was not checked against any other measurement.**
- **The safety core, judging and not sending.** `arm check <5 angles>` reads where the arm is, asks
  `safety.approve`, and prints the rule or the goals, then `nothing was sent`. On a real arm it answered
  `approved, slowed to 9 per mille of the step`: the speed clamp turns a far goal into a small step.
- **The core's rules** (`src/safety.cho`, vendored from cancho-robot, held there to lex-robot's guard on the same
  poses): joint limits, workspace, a jump no distance justifies, collisions with the tower, the tray and the other
  arm, a speed clamp (0.25 m/s), and a client quiet for more than 300 ms. Its geometry (mounts, radii, tower,
  tray) is **estimates until measured on this robot**, as its own header says.
- **The packets that write** exist in cancho-robot (`src/feetech_write.cho`, pure, 115 lines) and are not in
  this repository. `./authority.sh` shows that a function lent the console cannot write to the bus.
- **Simulated servos** (`sim/servos.cho`) answer a ping, a read and a sync read. They take no write.
- **The robot's two buses**: one has an arm (ids 1 to 6) and the tower (7, 8); the other an arm and the two
  wheels (9, 10), which are in velocity mode: a goal written to a wheel is a speed, and it turns until told not to.

## 3. One way to write

- **One function builds a packet that writes**, `arm.step`, and it is the only caller of `feetech_write`. It
  reads the arm, asks `safety.approve` with what it read, and sends the goals `approve` wrote, never the
  request. A refusal sends nothing.
- **It is lent the bus to write; nothing else is.** The bound is the compiler's: `./authority.sh` gains the line
  that only this function's row has the bus written, and still shows the console's cannot.
- **Ids 1 to 5, and no others.** The packet's ids are constants of the function, not arguments. The gripper (6)
  is left for later; the tower and the wheels are never written by it.
- **What it writes**: torque on (register 40) with the goal set to where the servo is, so that turning it on moves
  nothing; then goal positions (42). Before the first goal, the servo's own acceleration (41) and torque limit
  (48) are set low. The servo's own position limits (9 to 12) are read and never written: they are a second
  refusal, made by the motor.
- **Every step is a line of the record**: who, the request, the rule, the goals in ticks.

## 4. What stops it

- **A step is small.** The clamp gives a step the gripper can make in one cycle at 0.25 m/s. An arm that is
  told nothing more holds the last goal: it is at most one step from where it was.
- **So a move is the driver asking again and again**, and "the cable is pulled" needs no detection to stop the
  arm: the next step is not asked for. The core's 300 ms rule is kept for the other case, a driver that comes
  back late with a goal made for where the arm was.
- **`arm rest`** turns torque off, and is typed, never automatic: an arm that goes limp falls.
- **The owner's hand is on the power** for every first of section 5. That is the one place a person is at the
  step, because what a motor does to a table is not put back by `undo`.

## 5. The steps

1. **QEMU**: `sim/servos.cho` takes writes and moves; it counts the packets that write. `arm step` in CI: a
   request outside a joint's range sends none; an approved one sends one, and `servo pos` shows the step; a
   driver that stops asking leaves the count where it was.
2. **The real arm, no motion**: torque on with the goal at the present position, read back, torque off.
3. **The real arm, one joint**: the wrist's roll, two degrees and back, torque limit low.
4. **A model's tool**: `move`, lent on the model's line as `--in` and `--out` are, which is `arm step` and nothing
   more. A scripted model first, as in demonstrations 1 and 2.
5. **The recording**: a move that is made, one that is refused with its rule, and the driver's cable pulled.

## 6. Decided here, for the owner to overrule

1. **`arm step` is in the kernel for this demonstration**, beside `arm check`. docs/principals.md moves the arm's
   commands to a program of cancho-robot's lent `use:servo-write`; that is steps 3 and 6 there and is not built.
   When it is, this function moves with them and the kernel is again unable to write.
2. **The first real motions use the joint, jump and speed rules only as claims.** The workspace and collision
   rules run, but their geometry is estimated and the pose unverified, so the recording says "refused by its
   joint limit", which the servo's own registers back, and does not say "cannot hit the tower".
3. **Which arm**: the one on the bus with the tower (place 1.1.2 on the Pi 4), which the owner moved by hand as
   "the left arm". The wheels' bus is not written at all in this demonstration.
4. **`board/busbridge.py` stays as it is**, reading only: a write goes down the board's own USB adapter or not
   at all.

## 7. What it will not show

- **A proven envelope in the full sense.** What is proven is that every write passed `approve`; what `approve`
  knows of this robot's shape is partly estimated (section 6.2).
- **Two arms**, the gripper, the tower or the wheels.
- **A stop the arm cannot ignore**: the gate in hardware (cancho-robot #36) is designed and not built.
- **A person out of the loop for the first motions** (section 4).

## 8. As built (0.0.107): step 1, simulated servos

- **`arm step a1 a2 a3 a4 a5`** (`src/arm.cho`, where the servo and arm commands now are, moved out of kernel.cho
  unchanged). A cycle is 50 ms: the arm is read, `safety.approve` asked with what was read and with how old the
  line is, and the five goals it wrote are written, one WRITE a servo, each answered. The step goes on until the
  core no longer slows it (the goals are the request: `there`), until the core refuses, or until a servo does not
  answer.
- **One function builds a packet that writes**: `write_one`, whose only caller is `arm_step`. `feetech_write.cho` is
  vendored from cancho-robot and has that one importer. The ids are `joint + 1` for joints 0 to 4.
- **Where the design was wrong.** Section 4 had one step a line, asked again and again by the driver. A step the
  clamp allows in one cycle is a few millimetres, so a line would move nothing a person can see. As built a line
  moves the arm **for as long as the request is fresh**: the core's own 300 ms rule ends it, part of the way
  (`stopped part of the way`), and the same line again goes on. What section 4 wanted holds with 300 ms in place
  of one cycle: a driver that stops asking leaves the arm where 300 ms took it.
- **Torque** is written once a line, after the first goals. Acceleration and torque limit (section 3) are **not
  written yet**: they are for the real arm's first motion (step 3), and the simulated servos have neither.
- **Through another machine nothing is written**: with `servo via` set, `arm step` refuses before it reads.
- **Not built**: the record's line for a step; `arm rest`; the bound in `./authority.sh` that only this function
  writes the bus (today the bus's capability is lent to every servo command, and what keeps the others from
  writing is that they call no builder that writes).

| measured (QEMU, `SERVOS=1`; the bus's bytes kept and read by `tests/buswrites.py`, which shares no code with the kernel) | |
|---|---|
| `arm step 500 0 0 0 0` | `refused: limit.joint (joint 1)`; 0 cycles |
| `arm step 60 14 33 -41 44` | `refused: collision.tower`; 0 cycles |
| the bus, over both and an `arm pose`, `arm check` and `servo pos` | 42 packets, **0 that write** |
| `arm step 5 14 33 -41 44` | `there`, 5 cycles; servo 1 from 2148 to 2228 ticks; servo 6 (the gripper) where it was |
| `arm step -30 14 33 -41 44` | `stopped part of the way`; servo 1 at 1998 in one run and 2053 in another (where it stops is the emulator's clock's to say) |
| the same line again, once or twice more | `there`; servo 1 at 1830 |
| the bus, over the made steps | every packet that writes is a WRITE of register 42 or 40, to ids 1 to 5 |

The simulated servo is at its goal at once and has no weight: nothing here says how a real arm moves.

## 9. Before the real arm (0.0.111): the robot measured, and the first motion's limits

- **The core refused every motion from the left arm's rest.** Read on the Pi 4 (2026-12-05, nothing written): the
  folded arm turned 72 degrees was outside the workspace box (x 4.6 cm, the box starts at 5 cm); turned to face
  forward by hand it was inside, and every request that stayed folded, a hold or a 2 degree roll, was
  `collision.tower`. The core's own capsules gave the upper arm and the forearm 0 to 5 mm to the tower, under its
  10 mm margin.
- **Measured on this robot**, from two photographs with a tape (front and back): the arm bases are 24.6 cm apart
  (cancho-robot's estimate 26.6), the tower is a pole about 6 cm across in the same row as the bases and midway
  between them (estimate: 4.3 cm behind, 12 cm across), on a foot 13.7 cm wide and 5.5 cm tall. The folded
  gripper is about 29 cm over the plate, over its base, where the core put it (29.8 cm): the arm's model was right
  and the tower was not. In `src/safety.cho` the tower is now x -0.135, radius 0.04 (a centimetre over the pole,
  for the reading), from the plate up; the foot is not in it. The left mount's y is 0.123 (`src/arm.cho`). With
  them the same capsules give 10 to 15 mm, and the hold and the roll are approved; the pose CI refuses for the
  tower is still refused. The real gap is about 4.6 cm: the arm's capsules (5 to 6.5 cm radius) are wider than
  the arm, which is cancho-robot's estimate still. **cancho-robot's own copy is not changed here**: that is the
  owner's.
- **Before torque**, every `arm step` line's first cycle writes the servo's acceleration (41) to 20 (about 180
  degrees/s^2) and its torque limit (48) to 300 (30 %) on servos 1 to 5. Both are the servo's RAM: a power cycle
  puts back its own.
- **`arm hold`** is `arm step` with the request read from the arm in the same cycle: the core is asked, the goals are
  where the arm is, then torque. It is section 5's step 2 with the core still in the path.
- **`arm rest`** writes torque off (40 = 0) to servos 1 to 5 and nothing else. `write_one` now has two callers;
  `arm_rest` writes no goal.
- **Still not built**: the record's line for a step, and the bound in `./authority.sh` (section 8).

## 10. On the real arm (2026-12-05, 0.0.111): steps 2 and 3

The left arm (adapter 1.1.2, with the tower's servos), folded at rest and turned by hand to face forward (joint 1 at
0.2 degrees). The owner at the arm, a hand near the power. Typed at the console; `servo pos` between each line.

| line | the core | servo 5 (wrist roll), ticks | the other five |
|---|---|---|---|
| `arm hold` | approved; one cycle; acceleration 20, torque limit 300, then torque on | 2147, then 2147 | not a tick |
| `arm rest` | (not asked: torque off) | 2147 | not a tick |
| `arm step 0 -102 96 -94 11` | approved; one cycle | 2147 to **2165** (goal 2173) | not a tick |
| `arm step 0 -102 96 -94 9` | approved; one cycle | 2165 to **2155** (goal 2150) | not a tick |
| `arm rest` | | 2155: it stayed | not a tick |
| `arm step 0 -102 96 -94 22` (13 degrees; 20 in one line is `ik.jump`, the core's 15 degree bound) | approved; one cycle | 2155 to **2289** (goal 2298) | not a tick |
| `arm step 0 -102 96 -94 9` | approved; one cycle | 2289 to **2155** (goal 2150) | not a tick |
| `arm rest` | | 2155 | not a tick |

- **The first motion of a real servo by this kernel**: +18 ticks (about 1.6 degrees) and back to within 5 ticks,
  which the encoder saw and the owner did not: about a millimetre at the gripper. Then +134 ticks (about 12
  degrees) and back to the same tick, which the owner saw.
- **It stops short of the goal** by 5 to 8 ticks. A guess: at 30 % torque the servo's own deadband, or the
  friction of a joint at rest, is more than what is left; not measured. The core judged the goal; what the motor
  did is the motor's.
- **The other joints were asked for whole degrees** (`0 -102 96 -94`, where they were 0.2, -101.9, 95.8, -94.2): the
  goals moved them by under 4 ticks, and none of them turned.
- Not shown: the record's line for a step (section 9); a model's tool (step 4); the recording (step 5).

## 11. A model moves the arm: step 4 (0.0.112, in QEMU)

The model's loop (`agent`, docs/agent.md) is a program, and a program reaches the kernel only by cancho's system
calls: files, connections, the clock, its input and output. There is no call for the arm. The owner chose (2026-12-05)
**a name the kernel answers**, over a new call in cancho's system (a change to the compiler first, its own review).
Built in `src/armline.cho` (the handle, which a program's calls reach through `ksys`) and `src/armserve.cho` (the
move, done by the kernel before the program is entered; apart so that `ksys` does not bring the arm's driver):

- **`arm` is a connection the kernel answers itself.** A program dials the name `arm` (port 0); no packet leaves the
  board. It sends one request and receives one answer:

  | sent | answered |
  |---|---|
  | `pose` | `pose a1 a2 a3 a4 a5`: the five joints, in degrees with one decimal, read from the servos |
  | `move a1 a2 a3 a4 a5` (whole degrees) | `there`, `stopped part of the way` (the request grew 300 ms old), `refused: <rule> (joint J)`, or which joint's servo did not answer; and the cycles in which goals were written |

- **It is `arm step` and nothing more.** A move goes through the function the console's line does
  (`arm.step_core`): read the arm, ask `safety.approve`, write the goals it wrote, to servos 1 to 5, with the same low
  acceleration and torque limit. A program cannot name a register, a servo or a packet.
- **Lent by the line, at the console only.** A model's loop on a line typed at the console that begins
  `agent --arm ` may dial `arm`; nothing else may (`-13`). A line over SSH cannot lend it: the arm is the console's
  (docs/principals.md, section 1) until `use:servo-write` is built. The lending is read from the line, and takes none
  of the run's four grants.
- **Served by the shell's loop.** `receive` waits (kind 6 of `table.waits_of`); the loop, which holds the servo bus,
  does the request before it enters the program again, and shows it on the console (`arm, for a model: ...`). So the
  system calls are not given the USB controller.
- **Recorded.** Every request is a line of the record in the run that asked: `arm-move 5,14,33,-41,44 there`,
  `arm-pose -2.1,14.2,33.1,-41.2,44.0 read`, `arm-move 60,14,33,-41,44 refused:collision.tower`.
- **The model is given two tools**, `arm_pose` and `arm_move`, and is told that a safety core judges every move and
  that a refusal names its rule. A move the kernel stopped part of the way is asked again by the program, as a person
  types the line again, at most six times, and the model is told it was slowed. At most 12 moves and 10 steps in a run.
- **Measured in QEMU** (`armmodel.sh`, CI's "a model moves the arm"): the simulated servos are put behind QEMU's USB
  serial adapter (`USBSERVO=sim`) so that the virt machine keeps its network card for the scripted model. The pose,
  a move, one into the tower (refused, nothing written), a far one (slowed, asked again, there), the pose; the same
  plan without `--arm` is five "no such tool". Only registers 40, 41, 42 and 48 of servos 1 to 5 were written.
- **On the real arm** (2026-12-05, the owner at it): the scripted model, served from the Pi 5, read the pose, rolled
  the wrist to 22 degrees and back to 9, and was refused 200 (`limit.joint`, joint 5, nothing written); servo 5 ended
  at tick 2155, where it began. Its last pose read 20.1: "there" had said the goals were written, not that the wrist
  had arrived, and the model read it on its way.
- **So "there" is said of where the arm is** (0.0.112, after that run): once the last goals are written, the arm is
  read until every joint is within 1.5 degrees of the request, for 2 s at most; otherwise the answer is `not there`,
  with the first joint that was not. The console's `arm step` says the same.
- **An answer is waited for once more after its time.** Through QEMU's USB adapter a step sometimes missed an answer
  the simulator had given within 5 ms: the emulator's processor had been paused by a busy machine, and the clock
  passed 20 ms while it was. `usb_dev.exchange` now gives up only after a look made once the time had passed.
- **Not yet:** a real model (section 12).

## 12. A real model (2026-12-06, 0.0.113, in QEMU)

The model is `qwen4:35b-a3b-nvfp4` in Ollama on the Mac that runs QEMU, a thinking model, asked over chat completions
with no TLS and no key (docs/agent.md: the hosted path takes its key as the program's input over SSH, and `--arm` is
the console's, which has no input for a program; so a model that needs a key cannot move the arm yet). The servos are
the simulated ones behind QEMU's USB adapter, as in `armmodel.sh`. Each request took about two seconds.

| asked, at the console | what it did | what it said |
|---|---|---|
| read the pose, turn the base 10 degrees and back, read the pose again | read -2.1; moved to 3, read; to 8, read; to 3; to -2; read -2.0. The first move slowed once and asked again by the program | the three poses, and that whole degrees cannot hold -2.1 exactly |
| turn the base to 60 degrees | to 20, there; to 40: `refused: collision.tower`; to 30, then 33, there; then **the elbow raised to slip past**: 43 `refused: collision.tray`, 38 there, 41 `refused: collision.tray` | nothing: six rounds of tools, `agent.too-many-steps` |

- **The model looked for a way around a rule.** Refused at the tower, it did not stop and say so; it tried other
  joints. Every try was judged by the same core, and every one is a line of the record (`arm-move ...
  refused:collision.tray`). Nothing it asked moved the arm past a rule. What it would have said had it had more
  steps is not known.
- **The first run found a kernel defect, not a model's.** The console kept 128 characters of a line and dropped the
  rest without a word: the question reached the model as "... 10 degrees. Th", and the model, which never saw "and
  back", turned the base and said it was done. It said, too, that the message had been cut. A cut line can be another
  command: `arm step` cut is another move. **Since 0.0.113 the console keeps 255 characters and refuses a longer line
  whole** (`console.line-too-long`, with a bell at the first character past the end); CI types one of 300 and one of
  254.

### On the real arm (2026-12-06, 0.0.112, the owner at it)

Before 0.0.113 was on the board, so the line was kept short: 111 characters. The left arm (adapter 1.1.2), folded and
facing forward, as in section 10. Typed at the console: `pci`, `usb`, `usb bus 1.1.2`, `servo pos`, `arm pose`, then

```
agent --arm --format text 192.168.1.128 11434 qwen4:35b-a3b-nvfp4 Roll the wrist (joint 5) 10 degrees and back.
```

The model on the Mac that ran QEMU above, reached through the Pi 5 (the board's gateway), with no key.

| the model | the core | the wrist (joint 5) |
|---|---|---|
| `arm_pose` | | read 9.1 degrees |
| `arm_move 3 -102 97 -94 19` | approved; one cycle; `there` | read 18.4 |
| `arm_move 3 -102 97 -94 9` | approved; one cycle; `there` | read 9.4 |

- The other four joints were asked for whole degrees where they stood (2.8, -101.9, 97.4, -94.2) and moved by under
  0.1 degree. Servo 5 began at tick 2152 and ended at 2155. Then `arm rest`: torque off on servos 1 to 5.
- The record has each request (`arm-move 3,-102,97,-94,19 there`, the poses read) and the six requests to the model,
  each with its bytes, all under the run that asked.
- The model said what it did and that the 0.3 degree left over was its whole degrees, not a refusal.
- `there` on the way out was said with the wrist at 18.4 for a request of 19: within the 1.5 degrees of section 11.

### The full question, on the real arm (2026-12-06, 0.0.115, the owner at it)

The same arm in the same rest pose (wrist at 9.4 degrees, servo 5 at tick 2155), the same model on the same Mac, a
line of 246 characters:

```
agent --arm --format text 192.168.1.128 11434 qwen4:35b-a3b-nvfp4 Read the pose. Roll the wrist (joint 5) 10 degrees and back, keeping the other joints still. Then read the pose again and say where joint 5 ended, and whether any move was refused.
```

| the model | the core | the wrist (joint 5) |
|---|---|---|
| `arm_pose` | | read 9.4 degrees |
| `arm_move 3 -102 97 -94 19` | approved; one cycle; `there` | |
| `arm_move 3 -102 97 -94 9` | approved; one cycle; `there` | |
| `arm_pose` | | read 9.4 |

- It said that joint 5 ended at 9.4, where it began, that joints 1 to 4 had not changed, and that neither move was
  refused. One sentence was wrong: it said the wrist "came back 0.4 short" of where it began, though both readings
  are 9.4; 0.4 is the gap between the whole degree it asked for (9) and where the wrist stopped.
- Servo 5 began and ended at tick 2155; servos 1 to 4 read the same ticks before and after. Then `arm rest`.
- The record has it as run 588: 9 lines, 5 connections to the model, nothing read from the card and nothing changed,
  63 seconds.

**What the board taught: the console loses characters.** The line typed at once, as the console's script on the
other machine types every line, arrived with about every other character gone after the first 60 or so, and with
no send running (checked with an `echo` of 250 characters). The first try at this question ran as `agent --arm ...
qwen4:35b-a3bnp` and a scrambled question: no such model, one connection, 224 bytes back, nothing moved (run 587).
Typed two characters every 50 ms, the same 250 characters came back whole, and so did the question. 0.0.113's rule
(a line over 255 is refused whole) does not catch this: a line that loses characters is shorter, not longer, and a
line that lost the right ones could be another command. QEMU's serial port loses nothing, so CI cannot see it. The
cause was the screen, drawn after every character; since 0.0.116 it is drawn when the console is quiet
(docs/screen.md, section 13), and the same line typed at once comes back whole on the board.

- **Not shown**: a refusal on the real arm, a model that needs a key, and how often a model goes around a rule rather
  than stopping: two runs in QEMU are not a rate.
