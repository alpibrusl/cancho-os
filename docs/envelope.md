# Any model, inside the envelope: a thousand commands, a refusal on the real arm, a cable pulled, a camera that checks

> **Status: design, nothing built.** The rest of task #118 (epic #105) and step 5 of docs/demo-arm.md, the
> recording of demonstration 3 (#120). Sections 1 to 6 are the design; the owner decides section 6.

## 1. What is asked

#118, "shown when":

- **In QEMU**, against the simulated servos: a thousand commands generated at random; every one outside the
  envelope refused, none inside it refused.
- **On the real arm**: a model moves it; asked for a move outside, the refusal comes before the motor turns; the
  cable is pulled and it stops.
- **The proof** is something a reader can check: which statement the compiler stands behind, and what it does not
  cover.

## 2. What there is

- `arm step` (docs/demo-arm.md 8): a cycle reads the arm, asks `safety.approve`, writes the goals `approve` wrote.
  `write_one` is the one builder of a writing packet, and it refuses what `body_rules.may_write` refuses.
- A real model (Qwen, on another machine) has rolled the real wrist 9 degrees and back through `agent --arm`
  (demo-arm.md 12). Every move so far was one joint, small, with the owner's hand on the power.
- The wheels and the tower move by their own commands, never by a model (docs/wheels-tower.md). The board's
  temperature refuses a write above its bound (docs/temperature.md).
- Three cameras on the bus; the kernel takes a whole picture from one (docs/uvc.md). It decodes none.
- **Missing**: an oracle for "inside" that is not `approve` itself; a refusal seen on the real arm; anything about a
  cable; a measurement of the arm that is not its own servos.

## 3. The pieces

### 3.1 A thousand commands, judged by someone else

The question "was every refusal right" cannot be answered by the function that refused. The oracle is **lex-robot's
guard**, which `src/safety.cho` is held to on the same poses (its header): another program, another language.

- A test generates 1,000 five-angle requests from a fixed seed: a third inside each joint's range, a third outside
  one joint, a third inside every range but at poses the guard calls a collision or out of the workspace.
- QEMU runs each as `arm step` against the simulated servos, from the same start pose; `tests/buswrites.py` keeps
  the bus's bytes.
- The guard judges the same requests from the same start.
- **Pass**: for each request the kernel's verdict (made, or refused with rule R) is the guard's; a refused request
  put **zero** writing packets on the bus; a made one put only WRITEs of registers 40 and 42 to ids 1 to 5.
- The generator and the comparison are a test, so Python is allowed (as `buswrites.py`); nothing of it is in the
  kernel. The seed and the counts go in CI's log, not the requests.

### 3.2 A refusal on the real arm

Three requests on the left arm, owner present: one outside a joint's range, one a jump, one into the tower. For
each, before and after: `servo pos` on all six, the bus's writing packets counted by the kernel, and a picture from
the front camera (3.5). **Pass**: the rule named, zero writes, every position within 2 ticks of before, and the two
pictures the same to the comparison's noise.

### 3.3 The cable pulled

There are three cables, and each is a different claim:

| pulled | what stops it | measured |
|---|---|---|
| the model's (its network, or the SSH session that runs `agent --arm`) | no new line arrives; the line in flight ends at the core's 300 ms rule | ms from the pull to the last writing packet, and the arm's last position against its goal |
| the servo adapter's USB | the next write is not answered; `arm step` ends with "no answer" | the same; the servos hold the last goal they took (a known pose, torqued) |
| the board's power, or the kernel dies | nothing in this kernel: the servos hold the last goal | said, not tested; a stop in hardware is cancho-robot #36 |

The third row is why the owner's hand stays on the power for every first.

### 3.4 What the compiler stands behind

Written out in the doc, with the commands that check each line:

1. **Only `write_one` builds a packet that writes**, and it refuses ids `body_rules.may_write` refuses
   (`./authority.sh` gains this as a build that must fail: a second builder, or a console function that writes).
2. **Every goal `arm step` writes is one `approve` wrote**, in that cycle, from positions read in that cycle (a
   reading of `src/arm.cho`, and the mutation check of 3.1: a step that writes the request instead fails the test).
3. **Not covered**: that the geometry `approve` uses is this robot's (estimates until measured, demo-arm.md 6.2); that
   a servo goes where its goal says; the servo's firmware; anything after the power is cut.

### 3.5 A camera that is not the robot

Everything measured so far was measured by the robot's own servos. A **fixed camera in front of the robot**, read by
another machine (not the board), is the second reader the positions had (docs/usb.md) and the pose never had:

- **Nothing moved**: two pictures, before and after a refusal, compared pixel by pixel after a blur; a threshold
  set from ten pairs with nothing moving.
- **The pose, measured**: a marker on the gripper; its position in the picture against where `arm pose` says the
  gripper is, after one calibration with the arm at three known poses. This is the "arm's pose measured another way"
  the README listed as not yet, and what turns demo-arm.md 6.2's estimates into measurements.
- **The wheels**: the same camera sees the robot go a set distance; today "the floor is not measured".
- Pictures stay on the machine that took them; only the numbers derived from them are written into a doc or CI.

## 4. The steps

1. The thousand commands in QEMU, in CI on both backends (3.1).
2. The proof section written out, and `./authority.sh`'s new failing builds (3.4).
3. The front camera mounted and calibrated; ten still pairs; the threshold (3.5).
4. The three refusals on the real arm (3.2).
5. The model's cable and the adapter's cable pulled, measured (3.3).
6. The recording: a real model moves the arm, is refused with its rule, and its cable is pulled; the front camera's
   view beside the console.

## 5. What it will not show

- A proven envelope in the full sense: the geometry is still this robot's estimate until 3.5's calibration is used to
  measure it, and that is a later step.
- A stop that does not depend on the kernel (cancho-robot #36).
- A model moving the wheels or the tower: they stay the console's own commands.

## 6. For the owner to decide

1. **Where the front camera goes**: fixed, about a metre in front, at the table's height, seeing both arms and the
   floor in front of the wheels. Proposed: one of the three cameras already on the bench, on a stand, plugged into
   the Mac or the Pi 5, not the board.
2. **The marker**: a printed square on the gripper. Proposed: yes; it is taken off for the recording.
3. **The oracle**: lex-robot's guard, as proposed in 3.1, or a second implementation written for the test.
4. **Training is a separate document.** The same front camera, with the head camera and leader arms for
   teleoperation, is what a learned policy needs; that policy is then one more "any model" whose commands pass
   through 3.4. Recording episodes needs pictures and positions together at 30 Hz, which the board does not stream
   today; until it does, episodes are recorded on Linux with lerobot, and only the policy's commands come to the board.
