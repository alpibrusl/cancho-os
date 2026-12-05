# Demonstration 3: any model moves the arm

> **Status: design only (2026-12-05). Nothing here is built, and nothing has been written to a servo.** The third
> of #120's demonstrations (epic #105, task #118). The owner said on 2026-12-05 that the servos may now be written
> to; until that day the rule was that no packet that writes could be made at all. Sections 1 and 2 are what was
> asked and what there is, *read* from this repository; 3 is the one way a write is made, 4 what stops the arm,
> 5 the steps, 6 what was decided here for the owner to overrule, 7 what it will not show.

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
