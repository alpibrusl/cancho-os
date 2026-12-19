# The gripper: servo 6, opened and closed by the kernel (round 7)

The design the owner asked for on 2026-12-12, after round 7 brought the arm down onto the bottle's cap with the jaws
closed (docs/rounds.md, round 7). The owner took section 8's recommendations the same day. Built and run in QEMU
(section 10), then on the arm (sections 11 to 15).

## 1. What is asked

To open the jaws over the cap, come down round it, close them until they hold it, and know that they do. Today the
kernel writes servos 1 to 5 (the arm's goals, only those `safety.approve` wrote), 7 and 8 (the tower) and 9 and 10
(the wheels), and nothing else: `body_rules.may_write` refuses id 6 (docs/demo-arm.md, section 3; docs/wheels-tower.md,
D1). The jaws were opened by the owner's hand for the night's grasp.

## 2. What there is

- **The servo.** An STS3215 like the others, id 6, on the left arm's bus. LeRobot's calibration of this arm gives it
  2041 to 3464 ticks (`xle_left.json`, about 125 degrees): 2041 closed, 3464 open. `servo pos` read 2049 with the jaws
  shut on nothing (2026-12-12).
- **What the servo itself can bound.** Its torque limit (register 48, already written for 1 to 5, set to 30 % at
  `arm hold`), its goal (42), its torque switch (40) and lock (41): the registers `may_write` already lists for the
  others. Its present load (60) and temperature (63) are read by `servo temp` since round 6.
- **The model.** The safety core's gripper capsule is 3.5 cm round the wrist-to-tip segment, ending at the tip
  (cancho-robot#53): it was sized from the wrist block, 7 cm across. The jaws open wider than that at the tips;
  how much wider is not measured (G3).
- **What does not exist.** Any reading of whether something is between the jaws other than the servo's own: its
  position, its load, how far it lags its goal.

## 3. The rule

The gripper is a joint that goes to a place, like the tower, in its own unit: **percent open**, 0 shut and 100 the
widest the owner measured (G2), the calibrated ticks turned into it as LeRobot's `RANGE_0_100` does
(`calibration.cho`). A goal outside 0..100 is refused, not clamped.

- **`gripper`**: position in percent and ticks, load, temperature, torque on or off. Read only.
- **`gripper open [<pct>]`**: torque limit set first (G4), then the goal moved towards `pct` (default 100) a few
  percent at a time, as the tower is (15 ticks every 50 ms), the position read each cycle.
- **`gripper close`**: the same towards 0, and the one command that may end in a **grasp** (section 4).
- **`gripper rest`**: torque off. `arm rest` does not (its writes are the arm's five): type both.
- **`gripper range`**: G2, below.

## 4. How a grasp is known

Closing on nothing reaches 0 %. Closing on a cap stops short of it: the servo, limited to G4's torque, cannot push
further, falls behind its goal and its load rises. So, each cycle of `gripper close`:

- the position lags the goal by more than 40 ticks (the tower's stall test) **and** the load is over G5's threshold
  for three cycles running: it has **met something**. The goal goes G6's squeeze past where the jaws are, and again each
  time they come to rest less than that behind it, because they bend and what they hold moves. At rest with the whole
  squeeze on (or the goal at shut): **`holding at <pct>`**;
- they go on more than 100 ticks past where they met it: **`it gave way, not held`**;
- at rest (10 cycles within a tick) within 2 % of shut, no load over G5's on the way: **`empty`**, the goal left at 0;
- at rest anywhere else, or still moving 5 s after meeting something: **`not sure whether it holds something`**, the goal
  set to where it is, torque left on.

The kernel never says it holds what it cannot measure: `holding` is the servo's lag and load at rest, not that the bottle
will not slip.

## 5. What stops it

- **Heat**: servo 6 over the bound `temp bound` sets (docs/temperature.md) refuses `gripper open|close` and turns its
  torque off, as for the arm.
- **The torque limit** is written before every goal, every time: a squeeze is never more than G4.
- **The deadman** does not apply to a hold: holding is static. G7's time bound is **not built**: the kernel has no
  loop that comes back to a hold. Until it is, a hold is bounded by G4's limit and G6's 30 ticks, and ended by
  `gripper rest`.
- **The arm moving while holding** (G8): the capsule does not include the bottle.

## 6. Where it goes in the code

- `body_rules.may_write`: id 6, registers 40, 41, 42 and 48, as 1 to 5. The test of `tests/buswrites.py` (the wire's
  judge) learns that a packet to 6 is legal only inside a `gripper` command's window.
- `src/body.cho`: the four commands, beside the tower's; the stall and load test pure, in `body_rules.cho`, with its
  own cases.
- `sim/servos.cho`: servo 6 with an object at a tick the test chooses (a cap): goals past it stall and raise the load.
  Tests: close on nothing (`empty`), close on a cap (`holding at`), a goal out of range (refused), heat (refused).
- `ROBOT.TXT`: a line `gripper <closed ticks> <open ticks>` measured by G2's `gripper range`.

## 7. On the board, in order, with the owner at the power

1. `gripper range`, torque off: the owner opens and closes the jaws by hand for 30 s; the lowest and highest ticks
   are printed and written into `ROBOT.TXT` less 20 ticks at each end.
2. `gripper open 50`, `gripper open`, `gripper close` with nothing between the jaws: `empty`.
3. The arm over the cap (round 7's walk), `gripper open`, down round it, `gripper close`: `holding at <pct>`, the load
   and the temperature read for a minute.
4. `gripper open`, the arm up and home. Only then G8.

## 8. Decisions for the owner

- **G1. The rule.** Recommended: the kernel writes servo 6 only through the `gripper` commands, only the registers
  of section 6, at the console first; programs (REACH.ELF, a model) later, by a change to this page.
- **G2. The range.** Recommended: measured on this arm by hand (`gripper range`), not taken from LeRobot's file.
- **G3. The open jaws in the model.** Recommended: measure their width at the tips fully open. If it is over 7 cm,
  the gripper's capsule takes half of it while the jaws are open past the point where they pass 7 cm, or `gripper
  open` is bounded to that point. Until measured, open only to 50 %.
- **G4. The squeeze.** Recommended: torque limit 20 % for closing and holding (the arm's joints run at 30 %).
- **G5. A grasp's load.** Recommended: measured in step 3 of section 7; until then 15 %.
- **G6. The hold.** Recommended: the goal 30 ticks past where the jaws stopped, never more.
- **G7. How long a hold.** Recommended: 60 s, then eased as in section 5; raised by this page.
- **G8. Carrying.** Recommended: not in this step. Lifting the bottle needs it in the collision model (a capsule
  for what is held) and its weight in the hold; a page of its own.

## 9. What it will not show

That the bottle will not slip, its weight, or that the jaws are round the cap and not on its edge: the camera's fit
(C2) is what could see that, and it is not done.

## 10. As built (2026-12-12, in QEMU)

- `body_rules`: `may_write` lists id 6 (40, 41, 42, 48); `gripper_limits` reads ROBOT.TXT's line (the most 50 when it
  is not written); `ticks_of`, `percent_of`, `grip_seen`/`grip_holds`, `hold_goal`, `hold_next`, `grip_gave`, `grip_still`,
  `grip_empty`, `grip_stalled` (100 ticks): section 4's, pure. `tests/body_rules_test.cho` has the arm's readings.
- `body.cho`: `gripper`, `gripper open [<pct>]`, `gripper close`, `gripper rest`, `gripper range`. Every write is
  `arm.write_one`'s. Over SSH they are refused with the wheels and the tower.
- `sim/servos.cho`: with `cap <what>` the jaws follow their goal 43 ticks behind and rest 5 short, as the arm's do, the load
  0.23 % a tick behind; between them a cap that gives 50 ticks (`1`), one that slips out, something thin, or nothing.
- CI (shard 3): on the cap "holding at 28 % (2450 ticks), load 6.9 %", the last goal 2420, the torque limit written only as
  200; on the one that slips "it gave way, not held"; on nothing "empty, shut at 0 %"; on the thin one "not sure"; with no
  line, nothing written. `tests/buswrites.py` lists id 6 and finds nothing outside the list. The close as it was before the
  first grasp said "holding" of the cap that slipped, and its load on the other was what was left of a squeeze set too soon.

## 11. On the arm (2026-12-12)

By hand, torque off, the jaws go from 2049 (shut) to 3483 (open): `gripper 2069 3463` in ROBOT.TXT. The first `gripper
open` stopped at 2092: 43 ticks behind its goal, a load of 10.0 %, "stalled". It was not: the servo's push grows with how
far behind it is, so the 20 % limit (G4) is reached near 86 ticks, and the tower's 40 stopped it at half of that, on the
gears' friction. The simulator had moved at once and could not show it; with friction it did, and showed the next one too:
a close on nothing was some 45 ticks short when its goal was shut. So an open stalls past 100 ticks, and each move says the furthest it was behind and its largest load.

The same number says G6's hold, 30 ticks past the stop, pushes with about 7 %, less than the friction: whether that keeps
a bottle is to be measured, not assumed.

With that kernel, on nothing: `gripper open` reached 49 % (2761), at most 43 ticks behind and a load of 11.2 %; `gripper
close` said "empty" at 2 % (2098), at most 42 behind, 11.2 %, and settled at 2074. So free movement passes the 40 ticks of
lag by itself: it is the load, 11.2 % against G5's 15 %, that tells something between the jaws from their friction.

**G3, measured.** At 49 % the owner's tape gives some 8 cm between the moving jaw's tip and the fixed jaw's inner face, and
9.7 cm to the fixed jaw's outside. The URDF's jaw joint, turned by the same ticks, gives 82 mm: the two agree, so the URDF
says where the open jaw is. It opens to one side only, and passes the capsule's 3.5 cm near 20 % (a gap of 3.6 cm).
So the open jaw has to be in the
model before the arm goes down with it open.

**G3, built.** The safety core (cancho-robot#53, vendored) takes how far the jaw is open and judges it as a capsule 3 cm wide
from the URDF's pivot to the jaw's tip: where it is, and each 10 degrees on its way shut, because it may close where the arm
is. The kernel reads servo 6 in every cycle of an `arm step` and of a program's arm, and for `arm check`: its lowest tick
(register 9, where the calibration left the jaws shut) and where it is. A servo 6 that does not answer refuses the step; one
that holds no range reads as wide open. `gripper open` asks the same rule before it writes, with the jaw as far open as it
will be. `gripper close` asks nothing: the way shut was judged when the arm was let there. So ROBOT.TXT's closed end is the
low one; the other way round is not a line.

At the poses read on the arm, all with joint 5 near 8 degrees, the jaw opens sideways and is clear at any opening: at rest,
over the cap and round it. With the wrist turned a quarter it opens the way the gripper leans, and at the night's grasp it is
`collision.tray` from 20 % up. In QEMU (CI, shard 3): with the jaw 53 degrees open the simulated arm is refused a pose 2 cm
over the plane with the wrist so turned, makes it once `gripper close` has shut the jaw, and is refused `gripper open` there. With the opening taken as
0, or the wrist's zero as the URDF's, that step fails. The differential in cancho-robot builds the jaw apart, from the URDF: 1,500 poses, no difference.

What it does not judge: the bottle itself, the other arm's jaw, and a jaw opened by hand while the arm moves, until the next
cycle reads it.

**Which way the jaw opens (2026-12-12, evening).** The model first took the wrist's zero to be the URDF's and had the moving
jaw ahead of the fixed one. The owner's photographs, at rest from above and twice over the bottle, have it beside, towards the
tower: LeRobot's calibration puts a joint's zero where the person held it. The gap (8.2 cm against the tape's 8) does not
depend on that, and could not show it. `safety.wrist_zero_deg` is now -90 for the left arm, read off the photographs and good
to some 10 degrees; the right arm's is not measured. It turns the open jaw only. The gripper's tip, some 8 mm off the wrist's
axis, is still where the URDF's zero puts it for the capsule and for `arm pose`: up to some 11 mm out, sideways. In the model
that is inside the 3.5 cm the capsule is wide, but it is no measure to aim a grasp by.

**The first grasp (2026-12-12, night).** On the real arm, at the console, each motion on the owner's word: `gripper open 30`,
the walk from rest, the last 36 mm down round the cap, and `gripper close`: "holding at 5 % (2142), load 18.4 %, at most 60
ticks behind". The owner's photographs show the cap between the two tips, a little behind its middle, and the closing jaw had
moved the bottle a few millimetres. Then, the owner having changed G8 on the spot, the arm went 9 mm straight up in two
steps: the owner saw the bottle in the air, and the servo's place and load did not change, so it says nothing of a lift. It
was set down, let go, and the arm walked home. Once. What it showed:

- Aim by joints taught by hand, not by the tip's x and y: those had put a jaw over the cap. The elbow stands about 2 degrees
  short of its goal near the grasp, some 9 mm at the tips, so the goal has to be given 2 degrees past; but not on the way
  down again, where it arrives: the same goals that lifted the bottle would have let it go 3 mm over the speaker.
- The jaws bend. Round a cap about 2 cm wide the servo stands where the URDF has the tips 8 mm apart. So 5 % was something
  held, and 5 % was also where "empty" began: a thinner thing would have been called nothing. Since then empty is asked
  only of jaws at rest, within 2 %.
- The hold is weak. Thirty ticks past (G6), the servo reached its goal (2117) and its load fell to 3.2 %: what holds the cap
  is the bend of the jaws. The goal was set while the jaws still moved. Since then it is set again once they rest (section
  4): the same 30 ticks, some 7 % of push, in QEMU; on the arm, below.
- A step that asks the elbow for less than its friction, while another joint has far to go, is cut at 300 ms and the same line
  again does not finish it. Asking the elbow for where it stands does.
- The board refused a way home (`collision.tower`) that the walk's own check had passed: that check used the URDF's mount,
  13.3 cm from the tower, and the kernel the 12.3 cm measured on the robot.

**The second grasp, with the new close (2026-12-13).** The same bottle where the first grasp had left it, each motion on the
owner's word, and this time the left gripper's camera looked at before each one:

| | first | second |
| --- | --- | --- |
| `gripper close` said | holding at 5 % (2142) | holding at 3 % (2114) |
| load once at rest | 3.2 % | 12.8 % |
| lifted, by the joints | 9 mm | 15 mm |
| ticks moved while held | 0 | 4 (2114 to 2110) |

- **The camera stopped a bad way down.** The goals of the first grasp, approached as before, had the cap's edge in line with
  the fixed jaw: 9 mm from the tip to the cap's middle by the picture, 10 by the model. With the base 6 degrees round and
  the wrist square there were 8 mm on that side and 24 on the other, in the picture and in the model alike. The base then
  came back 4 degrees to bring the fixed jaw to the cap. The picture is measured by the jaws' own tips, 52 mm apart at 29 %.
- It was lifted, held for a few minutes, set down at the height it was taken from (27.1 mm against 27.0) and let go, standing.
- **The held load warms servo 6:** 38 degrees at the close, 46 some minutes later. How long a hold lasts:
  section 13.
- **"Holding" and "empty" are near each other for this cap:** it was held at 2 to 3 %, and empty is asked within 2 %. A cap
  much thinner would be "not sure" at best.
- The board refused the way home again (`collision.tower`, base at -9, wrist square): the trainer's check still had the
  URDF's mount. With the measured 12.3 cm it refuses the same step and passes every pose that was walked.

## 12. Finding the cap with the gripper's camera (2026-12-13)

The two grasps knew where the bottle was because the owner had taught it by hand. `eye` (cancho-robot, `tools/eye.cho`) finds it:

1. **Once, the camera.** The cap stands still and the arm looks at it from 24 poses some 6 cm up. `eye fit` gives where the
   camera is on the gripper, and where the cap is. Nothing of the mounting is measured by hand.
2. **Then, a moved bottle.** Looks from over it, and `eye moved` says how far it has gone, its height the same.
3. **The grasp.** `eye aim` turns each pose of section 11's way down into the one that has the cap in the same place between
   the jaws. The safety core judges it on the board as any other.

What is found in the picture is the blue tape on the cap (`spot`), so turning the bottle moves the mark by some millimetres.

**In simulation** 24 looks, 1.5 pixels and a quarter of a degree of error give 0.7 mm typically and 2.8 at worst; the way down
of section 11 has 8 mm.

**On the arm (2026-12-13) it is not good enough to use.** Two sets of looks at the cap: 24 at a piece of loose tape on it, then
19 at a small flat sticker, read in the picture to a tenth of a pixel. Both give the same: looks left out of the fit are missed by some
5 to 6 pixels on average and 10 to 16 at worst, about 2 mm and 4 to 6, and `eye fit` refuses both sets (more than 4 pixels). So
it was not the tape. The lens, the picture's centre and the joints' zeros do not explain it either.

**The arm repeats; the model does not fit it.** Back at the first pose after 61 steps, the mark was within 1 pixel of where the small
difference in the joints puts it (one pose, once). The miss grows with the distance between two poses: 2 pixels on average between
poses up to 4 degrees apart, 6 between far ones. So a grasp is better steered by the picture: the camera and the jaws are one body, so
where the mark is in the picture says where the cap is between the jaws, with no place in the base's frame at all. The model only has
to say which way a step of a few degrees moves the mark, and the next look corrects it.

**Done by hand the same evening** (the trainer's scripts): five stages from 35 mm above the cap to its side. The first
landed 12 pixels from where the mark was expected, the last two within 3.

**What the picture does not say.** It is good for left and right between the jaws, and misled the trainer along the fingers'
width, towards the robot or away: the jaws it called centred were off the cap's middle on the far side, and the owner's
photograph from the side showed it. The owner's word set the last 3 mm. In the jaws' shade the blue sticker turns teal and
`spot`'s colours lose it some 2 cm above the grasp; the last stages were read from the pictures by eye.

**As a tool** (cancho-robot, `tools/steer.sh` over `eye steer`; run on the arm the next day, section 14): the place to reach is the one section 13's
fourth grasp had (`taught/cap.txt`), along the fingers' width too, so the owner's 3 mm are in it. `spot` now looks only about where
the mark should be, with a range of colours wide enough for the shade. It stops, the jaws open, at a refusal or when the
mark is lost, and never closes them. On a simulated arm that is not the one its arithmetic believes in it ends within 1 mm.

From the walks: the mark must be clear of the fixed jaw's tip in the picture; the elbow sticks when asked to lift this far
out; joint 4 of this arm ends at about 101 degrees, which the walk's check must know; and a few looks found no mark where the
next one did, so one look is not enough to say it is gone.

**How fast the arm goes.** A walk of 4-degree steps took some 6 seconds a step, of which the arm moved for 0.3 at most: the
rest was the trainer's script, which waited 3 seconds after every line. It now goes on when the board answers (0.4 to 0.8 s
for a line that moves nothing). The limits are the same: 25 cm/s at the gripper, and no request older than 300 ms. On the arm the same day: 88 steps home at about one a second.

## 13. How long it holds (2026-12-13)

Two grasps of the same cap, the bottle standing on the speaker, the gripper read every ten seconds:

| | the third grasp | the fourth |
|---|---|---|
| closed at | 2109 ticks, 2 % | 2128 ticks, 4 % |
| load | 12.8 %, then 2.4 | 12.8 %, then 12.4 to the end |
| ticks moved | 26 | 1 |
| servo 6 | 38 to 41 C | 39 to 45 C |
| ended | **let go after 4 min 36 s** | **held the ten minutes asked** |

- **The third slipped, and not from heat.** The cap stood at one edge of the fingers' width, half of it outside, and was squeezed
  out that way, with a corner of its tape between the tips. The load fell for 20 s before: 12.4 to 10.4 %, five ticks. A hold
  can be watched by these two numbers.
- **The fourth had the cap in the middle of the fingers' width.** It was then lifted 14 mm, held a minute in the air and set down within
  0.1 mm of the height it was taken from, by the joints: 2127 ticks and 12.4 % at every reading, 49 C at the end. Let go, it stood.
- Lowered by the goals it was lifted with, the arm stood 1.6 mm high; one more step of a few degrees corrected it.
- Servo 6 was still warming at the end, about a degree every two minutes. G7's 60 s is well inside what was seen, once.
- The trainer had no link to the board for the first minute and a half of the fourth hold (the Wi-Fi of the machine in between). The
  arm went on holding, as it should; nothing on the board watches a hold by itself yet.

## 14. A bottle that was moved, taken by the tool (2026-12-14)

The owner moved the bottle on the speaker and stayed at the arm's power. Nothing was steered by hand.

| | |
|---|---|
| from home to the hover | 78 steps, no refusal |
| the first look | the mark 72 pixels from where the hover had it the day before; the tool said it had moved 20 mm to the arm's right |
| the way down | seven stages; at each the mark within about 3 pixels of where the tool expected it, in the jaws' shade too |
| where it ended | the mark at (342.4, 285.6); the taught grasp had it at (342, 286). Base 18 degrees; the day before, 4 |
| the owner, from the side | yes |
| `gripper close` | holding at 3 % (2123 ticks), load 13.2 %; a minute later 2122 and 12.8 %, 38 C |
| lifted | 10 mm of the 14 asked, held a minute: 2122 ticks, 12.8 % at every reading, 39 C |
| set down | the gripper 0.01 mm from the height it was taken at |
| let go | it stood, 7 mm nearer the fixed jaw than the owner had put it: closing pushes the cap there |

- **One false stop.** After the first stage the script said the mark was lost; a look by hand found it 6 pixels from where
  it was expected, and the same stage then passed. The likely cause is the camera's machine not answering for some seconds
  (its Wi-Fi), not seen happening. The script now tells a camera that says nothing from a mark that is not there: it asks
  again, and stops saying which.
- **The elbow stood 2 degrees behind on this side** (0.2 the day before), so the lift, planned by hand without it, came 4 mm
  short and 4.5 mm towards the robot. `tools/lift.sh` over `eye shift` now reads where the gripper is after the steps and
  asks for what is missing; `lift.sh down` walks the same steps back. It has run on the simulated arm only.
- **Whether the bottle left the speaker was not seen by the trainer**: no picture was taken. The gripper's height and a
  load that did not change are what it has.
- **The stop was not behind this**, and when it was, it tripped. Its board held something else that morning and one of its
  wires sat on a pin at 3.3 V; with both put right, a second moved bottle was taken the same way with the supply asked
  for (the lift by `tools/lift.sh`: 13.97 mm of 14, a minute in the air, set down 1.1 mm high), and the stop's output fell
  during it. `gripper close` did that: 2.3 s with no kick (docs/kick.md, section 7). Nothing is switched by the stop in
  any case; the owner at the power was the stop.

## 15. Brought round the cap by the board's own camera (2026-12-15)

Until now the gripper's camera was on a second board under Linux, and `spot` ran there. This day the three cameras
were on the Pi 4 that runs cancho-os, and each look was the kernel's own: `usb cam 1.3.2 pixels spot ...`
(docs/pixels.md, section 5), asked at the console by cancho-robot's `tools/look-os.sh`, which gives `tools/steer.sh` the
line it had before. The steering tool, the taught file and the two boxes of colour were not changed. The owner was at
the arm's power; nothing was closed.

In daylight, with the room's lamp on, from rest:

| stage, above the cap | the mark seen | expected | apart, pixels |
|---|---|---|---|
| 35 mm | (346, 194) | (340, 195) | 5, 1 |
| 25 mm | (341, 214) | (344, 219) | 2, 6 |
| 15 mm | (347, 237) | (353, 243) | 6, 6 |
| 7 mm | (354, 255) | (352, 264) | 1, 9 |
| level, 4 mm aside | (358, 280) | (358, 285) | 0, 4 |
| level | (345, 280) | (344, 282) | 1, 2 |

- 78 steps from rest to over the bottle, then seven stages; no refusal. All 40 looks found the mark. It ended at
  (344.8, 279.9), where the taught grasp has it at (342, 286), the gripper's point at x 115.3, y -2.1, z 28.7 mm.
- **The camera's model was made on the other board's picture**, 640 by 480 in YUYV; the board's is 320 by 240 in MJPEG,
  doubled by `look-os.sh`. The mark was within 9 pixels of where that model expected it at every stage.
- **Under one lamp alone it stopped 15 mm up**, an hour before: 35 mm (12 and 15 pixels apart) and 25 mm (0 and 2)
  passed, then five looks of five said `none`. The gripper's shadow was on the cap (docs/pixels.md, section 7). The tool
  held there with the jaws open, and the arm was walked home.
- **Going on without the camera from 15 mm** is `BLIND=15000` to the same tool (it is 7000 unless told). On the simulated
  arm it ended within 3.0 mm of the good grasp's place at six places of the cap, but only with the tool's other guard
  loosened in a copy (the look before within 20 pixels, not 12), because the simulated camera is 16 pixels out at 25 mm
  where the real one was 2. It was not needed in daylight and has not been tried on the arm.
- **Home**: 20 mm straight up by `eye shift`, then the walk to rest, 85 steps, and `arm rest`.
- **Not done that day**: a grasp closed after these looks, and a lift. Section 16 has them.

## 16. Taken, lifted and set down after the board's own looks (2026-12-18)

The whole pick-up, with no camera on Linux anywhere in it. The Pi 4 ran main's kernel, sent to its memory over the
console (the kernel on its card had `pixels` and no `spot`). One room lamp was on and there was no daylight. The owner
was at the arm's power and gave a word for each motion: the walk, the opening, the steering, the closing after a look
from the side, the lift, the set-down, the release, the way home.

| motion | what the board said |
|---|---|
| `tools/walk.sh taught/hover.walk` | 78 steps, no refusal; the mark at (350, 201), where 2026-12-13 had it at (356, 203) |
| `gripper open` | there, at 49 % (2761 ticks) |
| `tools/steer.sh`, the looks by `tools/look-os.sh` | seven stages, 40 looks of 40, 532 to 744 pixels each |
| `gripper close` | holding at 4 % (2136 ticks), load 13.2 % |
| `tools/lift.sh 30000` | the gripper 29.2 mm up of 30 asked; holding at 2134 ticks, load 12.4 % |
| `tools/lift.sh down` | stopped: 2.2 mm high, 7.0 mm from where the lift began |
| `gripper open` | there, at 49 %; the mark still seen under the gripper |
| the way home, 85 steps, `gripper close`, `gripper rest`, `arm rest` | empty, shut at 0 %; torque off on all six |

| stage, above the cap | the mark seen | expected | apart, pixels |
|---|---|---|---|
| 35 mm | (347, 198) | (341, 198) | 6, 0 |
| 25 mm | (343, 214) | (346, 221) | 3, 7 |
| 15 mm | (348, 237) | (349, 246) | 1, 10 |
| 7 mm | (353, 259) | (353, 264) | 0, 4 |
| level, 4 mm aside | (358, 281) | (358, 287) | 0, 6 |
| level | (342, 279) | (339, 286) | 3, 6 |

- **It ended** with the mark at (341.8, 279.8), where the taught grasp has it at (342, 286), the gripper's point at
  x 113.5, y -2.2, z 28.4 mm. The jaws closed to the ticks and the load of the grasps of 2026-12-14 (2133 ticks, 13.2 %).
- **One lamp was enough this time.** On 2026-12-15 one lamp alone lost the mark 15 mm up, in the gripper's shadow
  (section 15); here every look found it, 708 pixels at that height. The lamp was not where it was then. Which places
  of a lamp shade the cap is not known, so a stop there is still to be expected, and `BLIND=15000` is still untried on
  the arm.
- **The set-down was not where the bottle was taken.** `lift.sh down` walked the lift's steps backwards to the pose it
  began at, and the elbow read 50.3 degrees there where it had read 52.2 when the jaws closed, the same 50 asked both
  times: it settles one way coming down empty and another coming down with a bottle. The gripper was 2.2 mm high and
  6.6 mm further out, more than the 1.5 mm the tool takes, so it stopped as it is written to and asked for nothing. The
  owner looked and said to open there. A set-down by the height read, or by the load on the jaws, is not designed.
- **The gripper's servo** went from 38 to 42 C over about a quarter of an hour of holding; the arm's supply stayed at
  12.3 V.
- **The way home** is now cancho-robot's `taught/home.walk`: from round the cap, the jaws open, 20 mm straight up, to
  the hover, and to rest.
- **Not done**: the bottle carried to another place after these looks (`tools/carry.sh`, as on 2026-12-14 with the
  other camera); the same from a kernel on the Pi 4's card; the whole of it on one word, without a stop between the
  motions.
