# The robot trains itself, inside the envelope, with a camera that is not the robot

> **Status: design, nothing built.** Follows docs/envelope.md. There are no leader arms and no person to move the
> robot, so every motion it learns from is one it made itself, through `arm step`, judged by the safety core.

## 1. What is wanted

A robot that gets better at reaching and moving things by trying, with nobody at it for most of the time, and that
cannot do anything the envelope refuses, whatever the learner asks for.

## 2. Who does what

| | where | does |
|---|---|---|
| the learner | the Mac | proposes motions, fits models, keeps the pictures |
| the front camera | the Pi 5 (Linux), fixed in front of the robot | sees the robot; its pictures stay on the Pi 5 and the Mac |
| the stop | the Pi 5, a relay on the servos' power | cuts the servos' power when the camera or a missed heartbeat says so (section 4) |
| the board | the Pi 4, cancho-os | judges and writes every motion (`arm step`, `body_rules.may_write`, the temperature bound) |

The learner never writes to a servo. It sends lines to the board as `agent --arm` does; the board decides.

## 3. The stages

1. **Self-calibration.** Small, slow random goals inside a box of empty air in front of the robot. For each: the five
   angles the servos report and where the camera sees a printed marker on the gripper. Fitted together, they give the
   camera's calibration and the arm's real link lengths and mounts, which `safety.cho` holds as estimates today
   (docs/demo-arm.md 6.2). **Shown when** the fitted pose predicts the marker within 1 cm at poses not used to fit it.
2. **Reaching.** Go to a point the camera sees, correcting from the picture. Shown when 20 points of 20 are reached
   within 2 cm, no request refused for a reason the learner did not expect.
3. **Tasks with a score.** Push a block to a mark; the camera says how far it is. Motions are proposed by a policy
   trained first in simulation (an SO-101 model in MuJoCo) or by a local vision model; the board filters them.

The wheels and the gripper are not used until stage 3, and the wheels only raised or with the owner present.

## 4. Safe with nobody at it

- **The envelope**, as for any model: joint ranges, jumps, speed clamp, torque limit 30 %, the temperature bound.
- **A narrower box for unattended sessions**: a workspace the learner may not leave, set in ROBOT.TXT at the console
  only, no gripper, no wheels, no tower.
- **A stop that does not depend on cancho-os.** A relay on the servos' power supply, driven by a Pi 5 GPIO, open
  unless the Pi 5 holds it closed. The Pi 5 opens it when:
  - the camera sees something in the zone that is not the robot (a person, an object, a hand);
  - the marker is somewhere the board's reported pose says it cannot be (the arm is not where the servos say);
  - the board has not answered a heartbeat over the network for one second.
  This is cancho-robot #36's gate, built on the Pi 5 first. Cutting power makes an arm fall onto its rest: the box
  of section 3.1 is low enough that the fall is short.
- **Sessions**: the first three are 10 minutes with the owner near. Unattended sessions only after the relay has
  been tested by each of its three causes, on the real arm, with the owner at the power.
- Every session is a run in the record: `runs` says what it asked and what was refused; nothing it learned changes
  the board.

## 5. What is needed

- A relay module for the Pi 5 (3.3 V input, rated for the servos' supply) — **to buy**.
- A printed marker for the gripper.
- Light: the Pi 5's camera (0ac8:3450) has no light control in software, and the room's light is not the robot's.
  A lamp on a timer, or the camera's own light if it has a switch.

**Placed (2026-12-08).** The Pi 5's camera is in front of the robot: both arms and the tower whole, about a quarter
of the picture free above the grippers, the base on its tray; the wheels and the floor are not in view (a later move,
for stage 3). With the room's light on; in the dark the robot does not show.

## 6. For the owner to decide

1. The box of section 3.1, measured on the table.
2. Which machine learns: the Mac (proposed) or the Pi 5.
3. Whether stage 3 starts from simulation or from a local vision model.

## 7. What it will not show

- That the learner is good: only that it cannot leave the envelope while it learns.
- A stop for the wheels on the floor: they stay out of unattended sessions.
