# A motion seen: the wrist camera before and after a step

> **Designed 2026-12-06; step 3 of section 6 built** (`src/seen.cho`, `tests/seen_test.cho`, on the host and in CI),
> nothing on the board yet. Builds on the camera's stream and picture (cancho-os PRs 213 and 214, #198 and
> #199), which must be merged first. Nothing here changes what the safety core approves or how a servo is written.

`arm step` says "there" when every joint's servo reports a position within 1.5 degrees of its goal
(docs/demo-arm.md). That is the servos' own word. A servo that answers but does not turn, an arm that is not the one
being written, or a position register that lies would all still give "there". This is the first other witness: a
camera that moves with the arm, looking before and after.

## 1. The cameras

Three cameras of the same model (`05a3:9230`, docs/uvc.md) are on the robot: one on each arm's gripper, and one on
the tower. **A gripper camera moves with joints 1 to 5**: any step that turns one of them shifts or turns the whole
picture, and a step that turns none leaves it as it was. That is what is judged here. The tower camera, which watches
both arms from outside, is section 7.

Only the left arm is written (adapter 1.1.2, docs/demo-arm.md), so only the left gripper's camera is used.

Where they are on the Pi 4's USB (read with `usb` at the console, 2026-12-06): the left gripper's camera at
**1.1.3**, found by unplugging it and reading `usb` again (it is also the camera of docs/uvc.md sections 8 and 9). The
right gripper's is at **1.1.1**, beside the servo adapters on the same inner hub, and the tower's at **1.3**, on the
outer hub (the owner's word). A place is the socket, not the camera: moving a cable
moves it, so `arm camera` takes the place each session rather than keeping it.

## 2. What a person types

| line | what it does |
|---|---|
| `arm camera <place>` | binds the camera at `<place>` (as `usb` prints it) to the arm for this session: refused if it is not a video camera, before anything but GET_DESCRIPTOR is sent (as `usb cam`). Then two looks with nothing moving, which give the picture's own noise (section 4), printed. Kept in memory only; nothing is written to the card. |
| `arm camera off` | forgets it. |
| `arm seen <5 angles>` | a look, then exactly `arm step <5 angles>`, then a look; prints what the step said and what the camera says. With no camera bound it is refused before anything is sent to a servo. |

`arm step` is unchanged: a step is seen only when asked for. The model's `arm_move` (`agent --arm`) is section 7.

## 3. A look

One picture from the bound camera: the stream of #198 opened, the first whole picture that passes
`uvc_check.judge`, the stream closed. Then the picture is reduced and dropped.

- **Uncompressed, not MJPEG.** YUY2 at 320 x 240, 5 a second (the camera lists it: cancho-forge
  `spike/feature/webcam/in/camera-descriptors.md`). Every picture is exactly 153,600 bytes, so `judge` checks the size
  (its expected size 153,600, where MJPEG's is 0), and the brightness is every other byte. No JPEG decoder is needed,
  and none is written.
- **Reduced to cells.** The picture is cut into 16 x 12 cells of 20 x 20 pixels, and each cell's mean brightness is
  kept: 192 numbers from 0 to 255. **The picture itself is never kept**: it is built in `uvc.picture_room`'s buffer
  and overwritten by the next. Nothing of it is printed, written to the card or sent. The 192 numbers are what the
  kernel holds of the home; they are printed only by `usb cam <place> cells` (section 6, step 2), the owner's line.
- **One camera at a time, never during a step.** The kernel is one core and polls: a stream's loop takes every
  microframe, and a step's cycles must be 50 ms each. So a look is wholly before or wholly after the step, and the
  servo adapters and the camera share the hub one after the other.
- **Its cost.** The stream's first second carries headers only (docs/usb-isoch.md section 13), so a look takes about
  1.5 s. `arm seen` adds about 3 s to a step.

## 4. The judgement

Pure arithmetic over three sets of 192 numbers, in its own module (`src/seen.cho`, no hardware):

- **The noise**, from `arm camera`'s two still looks `s1`, `s2`: `noise = max over cells |s2 - s1|`.
- **A cell changed** when `|after - before| > 3 * noise + 4`.
- **The verdict**:
  - `too dark` if the mean of `before` is under 16 (a covered lens, or the room's light off: docs/uvc.md section 9
    measured about 1 of 255 in the dark);
  - `moved` if at least 48 of 192 cells changed (a quarter);
  - `still` if at most 4 changed;
  - `unclear` between.
- **Against what the step said**:

| the step said | the camera | `arm seen` prints |
|---|---|---|
| there, some joint asked to turn at least 3 degrees | moved | `seen: moved, as said` |
| there, some joint asked to turn at least 3 degrees | still | `seen: NOT moved, though the servos say there` |
| there, no joint asked to turn 3 degrees | still | `seen: still, as said` |
| there, no joint asked to turn 3 degrees | moved | `seen: moved, though nothing was asked to` |
| refused, or nothing written | still | `seen: still, as said` |
| refused, or nothing written | moved | `seen: moved, though nothing was written` |
| anything | unclear or too dark | `seen: cannot tell (unclear / too dark)` |

Each line also gives the cells changed, the noise and the mean brightness. The record gets one line: the step's
outcome and the camera's verdict, with those three numbers and no picture.

The numbers (3 x noise + 4, a quarter, 4 cells, 16, 3 degrees) are starting points. Step 1 of section 6 measures
them on the board before any of them is fixed in code.

## 5. What it does not show

- **Where the arm is.** "Moved" says the camera moved, not by how much or which joint. A pose measured another way
  (README, "Not yet") needs more than this. A turn of the wrist roll turns the picture about its centre, so the cells
  at the edge change most; the angle could be estimated from that later.
- **That the scene was still.** A person's hand in front of the camera during the step reads as "moved". The noise
  is measured with nothing moving; anything else that moves is not told apart.
- **Anything about the other arm or the tower.** One camera, one arm.

## 6. Order, and how each step is shown

1. **The probe in YUY2.** `usb cam <place> probe yuy2` asks format 2, 320 x 240, 5 a second. The camera's answer
   names the payload it wants per microframe. **If that is over 256 bytes, D2's alternate 2 (docs/usb-isoch.md) does
   not carry it**, and the stream must open a larger alternate, which has not run on the board: that is reopened
   with the number before anything else is built. Shown on the board.
2. **A look, printed as cells.** `usb cam <place> cells` prints the 192 numbers twice, with nothing moving, and then
   twice more after the person moves a hand in front of the lens. These four readings, on the board, fix the
   section 4 numbers.
3. **`src/seen.cho` and its tests**, on the host and in CI. The tests are made-up cell grids: identical grids with
   added noise (`still`), a grid shifted by two cells (`moved`), a grid turned about its centre (`moved`), a dark
   grid (`too dark`), and a noise level that rises with the brightness. A mutation that drops the noise term must
   make a test fail.
   *Built:* eleven tests. The bands' edges (4 cells still, 5 unclear, 47 unclear, 48 moved) are tested one by one,
   and so is every row of section 4's table. Four mutations were each run once by hand, and each failed a test: the noise
   term dropped, the colour byte read instead of the brightness, the step's writes ignored, and the darkness unchecked.
   The numbers in `seen.cho` are still section 4's starting points, and step 2 sets them.
4. **`arm camera` and `arm seen`.** In QEMU (no camera): `arm seen` with no camera bound is refused before any servo
   is written; `arm camera <the keyboard's place>` is refused as not a camera; `arm step` still answers as before.
5. **On the board, with the owner at the arm** (docs/demo-arm.md's rules: 30 % torque, joints 1 to 5 only, ids 1 to
   5): the wrist roll turned 10 degrees and back with `arm seen`, which must say `moved, as said` twice; `arm seen`
   to the pose it already has, `still, as said`; and the lens covered, `cannot tell (too dark)`.

## 7. Next, not in this

- **The model is told.** `agent --arm`'s `arm_move` answers with the camera's verdict beside the step's, so a model
  that is told "there" and "NOT moved" can say so.
- **The tower camera.** Watching from outside, it should change where the arm is and nowhere else; that needs to
  know where the arm is in its picture.
- **The other arm's camera** as a control: it should stay still when only the left arm moves.
- **More than one camera streaming at once.**

## 8. What would show this wrong

- **The camera's noise is near the change.** If two still looks differ by as much as a 10-degree turn, the verdict is
  `unclear` every time: then the cells are too coarse or the exposure is still settling, and step 2's readings say
  which.
- **`moved, as said` with the servo's torque off.** If a step whose servo did not turn is seen as moved, the camera
  is seeing something else move (the gripper jaw, a cable, a hand), and the cells near the picture's edges are judged
  apart from the centre.
- **The camera asks a payload alternate 2 cannot carry.** Step 1 stops the plan there.
