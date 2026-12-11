# Reaching a point the camera sees

> **Status: designed 2026-12-10; D1 to D4 taken as recommended the same day; C1 built and run on the front camera; C2 built
> and run on the arm twice; C3 designed, D5 to D8 taken as recommended the same day, and its pieces built (in QEMU and
> against numpy), not yet run on the arm; 2026-12-11 the camera's height held at the ruler's (D9, built)** (sections 7 to 10).
> This is stages 1 and 2 of docs/self-training.md, made concrete after round 5 (docs/rounds.md). The
> policy reaches a point it is *told* to within 1.9 mm on the arm. Here the point comes from a picture, and a picture,
> not the servos' word, judges where the gripper ended up.

## 1. What is there

- **The policy and its program.** `REACH.ELF <weights> <targets> <name>` (docs/policy.md) reaches each x y z of a
  targets file. Nothing in it changes here: a target that comes from the camera is a line of that file, like any
  other.
- **Where the arm can go.** The box of the rounds holds the gripper's tip in a small space in the air: over round 5's
  48 targets, 60 to 150 mm forward, −24 to 5 mm sideways and 306 to 343 mm up, in the arm's base frame. That is about
  9 × 3 × 4 cm. **Nothing on the table is inside it.** A point the camera shows must be in that air.
- **The front camera.** It is on the Pi 5 (Linux), fixed in front of the robot since 2026-12-08, and sees both arms
  and the tower (docs/self-training.md, section 5). It is a `Venus USB2.0 Camera` at `/dev/video0` and gives YUYV,
  uncompressed, at up to 640 × 480. So no JPEG decoder is needed. A colour is two bytes of each pixel pair (U and V),
  and `v4l2-ctl` already on the Pi 5 takes a frame.
- **The cameras on cancho-os** (docs/uvc.md, docs/seen.md) take MJPEG pictures on the Pi 4, and YUY2 has not run
  there. They are not used here (section 6).

## 2. The pieces

| | what | where it runs | judged by |
|---|---|---|---|
| C1 | **spot**: one YUYV frame in, the pixel centre and the count of the pixels whose U and V lie in a colour box out | Pi 5 | numpy on made-up frames (tests only) |
| C2 | **calibration**: about 30 poses inside the box, walked with `arm step`. Each pose gives the five angles the servos report and spot's pixel of a marker on the gripper. Fitted: the camera's 3 × 4 projection and the marker's offset from the tip | the Mac | numpy's least squares on the same rows; poses held out |
| C3 | **reach a seen point**: a target of another colour, on a stand. spot gives its pixel; the projection and the stand's height give a point; `REACH.ELF` goes there; a picture after says how far the marker ended from the target | Pi 4, Pi 5 and Mac | the picture, not the servos |

Each piece is cancho. Python only judges, as in the rounds.

## 3. The details

- **Pictures stay on the Pi 5.** A frame is written to `/dev/shm`, read by spot, and removed, in one command. Only
  spot's numbers leave the Pi 5. Nothing of a picture goes to a card, a repository or the Mac. A colour box is set
  from the numbers spot prints (the U and V range in a small square the owner names), never by looking at a
  picture.
- **Depth.** One camera gives a ray, not a point. Here the target sits on a stand whose top is at a known height, so
  the point is where the ray meets that plane (D3). The aim is 3 cm above the target's top, never the target itself.
  The safety core does not know the stand is there, so the gripper must not reach down to it. The target is soft (a
  foam ball).
- **Calibration poses** come from the plan generator of stage 0 (`train/plan.cho`), inside the rounds' box, walked at
  most 4° a step. A pose where spot finds too few pixels (the marker hidden by the arm itself) is skipped, not
  guessed.
- **What is shown, and when.**
  - **C1:** spot gives numpy's count, centre and bounds exactly, on thirteen made-up frames: a blob, two blobs, none,
    a blob at the border, the bounds, one pixel of a pair, too few, every pixel, three random, and a frame a byte short
    or long, which is refused.
  - **C2:** on poses held out, the marker's predicted pixel is within 3 pixels of the one spot found.
  - **C3:** with the owner at the power, 10 targets of 10 within 1 cm, measured in the picture after the run. This is
    self-training stage 2's 2 cm halved: the policy already reaches told points within 2 mm.

## 4. For the owner

- **To have**:
  - a marker on the gripper: a sticker of one plain colour, about 1.5 cm, on a face the front camera sees in the
    rest pose;
  - a target: a foam ball of another plain colour;
  - a stand that puts the ball's top in the box's air, about 30 cm above the arm's base, a few cm in front of the
    gripper;
  - the room's light on.
- **To decide**:
  - **D1. Which camera:** the front camera on the Pi 5 (recommended: placed, uncompressed, sees the whole arm), or
    the tower camera on cancho-os (pure board, but its stream in YUY2 has not run and the tower's head can move).
  - **D2. Where spot and the fit live:** cancho-robot (recommended: they are about the robot, not the OS, and the
    simulator is there), or cancho-os `train/`.
  - **D3. Depth:** the stand at a known height (recommended for the first step), or a second camera (the tower's)
    later, for points anywhere in the box.
  - **D4. How spot runs on the Pi 5:** a cancho program built for Linux on arm64 (recommended). The compiler runs on
    that target (cancho docs/seed.md), but its standalone build refuses a target other than its own host, so it is
    built on the Pi 5 itself or in an arm64 Linux container on the Mac. The other way is only the frame's numbers
    through a command the Pi 5 already has.

## 5. What would show it wrong

- **spot's centre wanders with nothing moving** by more than a pixel: the light or the exposure is moving it. Two
  still frames are compared before C2.
- **The fit passes on the poses it was fitted on and not on the held-out ones**: the box is too small for 11 numbers
  of projection. The plan then is a projection with fewer numbers (the camera's focal length and centre fixed from
  its 640 × 480 and a measured field of view).
- **The picture after a run disagrees with the servos**: that is what this is for. The difference is reported, never
  smoothed away.

## 6. Not in this

The cameras on the arms and the tower (docs/seen.md), a second view for depth, grasping, objects on the table (the box
does not reach them), and anything unattended (the stop relay of self-training.md section 4 is still to buy).

## 7. As built

**Decided 2026-12-10 (the owner: "Sí, empieza C1"):** D1 the front camera on the Pi 5, D2 cancho-robot, D3 the stand's
height, D4 spot built on the Pi 5. The camera was placed the same morning: in front of the robot, a little above the
table, both grippers whole with room above them, the ink bottle and the top of a chessboard below. The marker is a pink
sticker on the left arm's gripper, below its metal tips.

**C1, spot** (cancho-robot `src/spot.cho`, `tools/spot.cho`, `tools/look.sh`, `tests/spot_check.py`, branch `spot`):

- `spot <width> <height> <ylo> <yhi> <ulo> <uhi> <vlo> <vhi> <least>` reads one YUYV picture on standard input, four
  bytes at a time, and keeps nothing of it. It prints `spot <count> <x> <y> <bounds>` (the centre in thousandths of a
  pixel), `none <count>`, or `refused <bytes> <wanted>`. Its row is `args`, `io_read`, `io_write`.
- `look.sh` pipes one picture from `ffmpeg` (the 16th, after the exposure settles) straight into spot: the picture is
  never a file, on the Pi 5 or anywhere else.
- Thirteen checks against numpy, all passing, on the Mac and on the Pi 5's build. Eight mutations were each run once,
  and each failed at least one check: an upper bound left out, U and V swapped, the second pixel of a pair at the
  first's place, the second pixel judged by the first's brightness, rows never counted, the centre not rounded, bytes
  after the picture not counted, and `least` off by one.
- Built on the Pi 5 by the compiler already there (cancho 0.1.1, rev `5ff7fde9`, LLVM backend), since the Mac's will
  not write for another host.

**On the camera** (2026-12-10, nothing moving, five looks):

| box (Y; U; V) | count | centre x | centre y | outside the sticker |
|---|---|---|---|---|
| 40–220; 125–155; 165–255 | 360 to 386 | 471.6 to 473.4 | 92.7 to 96.5 | a few pixels at V 165–167 (bounds reach y 454) |
| 40–220; 128–155; 172–255 | 290 to 312 | 473.3 to 474.0 | 92.7 to 93.3 | none (bounds 462–491, 82–103) |

With the second box the centre wanders 0.7 pixel, under section 5's one pixel. The box was set from the numbers of the
sticker's pixels and of the strays (their V), printed on the Pi 5, not from a picture.

## 8. C2, as designed (2026-12-10)

Three pieces in cancho-robot, and one script that moves the arm. Nothing moves until the owner is at the power.

- **`poses`** (`tools/poses.cho`): `poses <seed> <count> <five degrees: where the arm is> <ten degrees: the box>`
  prints a walk: `step a1 a2 a3 a4 a5` lines, each at most 4 degrees from the one before in every joint, and a `look`
  line when a pose is reached. It begins where the arm is, walks into the box, visits `count` poses drawn in it from
  the seed, and walks back. The same arguments give the same bytes. The box is round 5's (`-3 18 -102 -80 75 97 -95
  -74 -20 40`). Its judge is numpy: each step's size, every pose inside the box, the start and the end.
- **`fitcam`** (`tools/fitcam.cho`, `src/camfit.cho`): rows on standard input, eight whole numbers each:
  `<1 fit or 2 held> <five angles in thousandths of a degree, as arm pose prints them> <x> <y>` (thousandths of a
  pixel, as spot prints them). The marker is a point fixed to the gripper: its place in the arm's base frame is
  `kinematics.forward` of the angles applied to an offset `o`. Fitted on the rows marked 1: the 3 × 4 projection `P`
  and `o`, minimising the distance in pixels between where `P` puts the marker and where spot saw it. How: the points
  and pixels normalised (Hartley), `P` by the linear method with `o` held (the smallest eigenvector, Jacobi) and `o`
  by least squares with `P` held, ten times over, then Levenberg-Marquardt on all fifteen numbers. It prints the
  offset in micrometres, `P` (scaled so its largest entry is 10⁹), the mean and largest error of the rows fitted and
  of the rows held, in thousandths of a pixel, and one line a row. Fewer than eight rows to fit on, or rows that do
  not fix `P` (the poses all alike), is `refused`, never a number.
- **`calib.sh`** (`tools/calib.sh`): asks for the person at the power, then follows `poses`' walk: a `step` is typed
  at the console (`arm step`), a `look` waits a second, reads `arm pose` over SSH and runs `look.sh` on the Pi 5, and
  writes one row. A look where spot says `none` is left out (section 3). Every fifth row is held. The rows, only
  numbers, are what is kept.
- **The judge** (`tests/fitcam_check.py`, numpy and scipy, sharing no code with `fitcam`): its own forward kinematics
  from the URDF, a camera of 640 × 480 put in front of the arm, poses drawn in the box, the marker projected, noise
  added. `fitcam` must give the held rows' pixels within 0.01 pixel of the truth with no noise, and within 0.05 pixel
  of scipy's own fit with noise; the offset within 0.1 mm of scipy's; and refuse too few rows, rows all alike, and rows
  of the wrong shape. Each check is seen failing once on a mutant.

On the arm, C2 passes when the held rows are within 3 pixels (section 3).

**C2's pieces, built** (cancho-robot `src/camfit.cho`, `tools/fitcam.cho`, `tools/poses.cho`, `tools/calib.sh`,
`tests/fitcam_check.py`, `tests/poses_check.py`, merged as cancho-robot PRs 48 and 49):

- `fitcam`: eleven checks, all passing. With no noise the held rows are within 0.002 pixel of the truth and the offset
  within 2 micrometres; with half a pixel of noise the held rows are within 0.001 pixel of scipy's own fit and the
  offset within 1 micrometre of it. Too few rows, rows all alike, rows moving one joint alone (the markers on one plane)
  and rows of the wrong shape are refused. At most 200 rows (a region holds 64 KB). Thirteen mutations were run once
  each, and each failed a check but one: without the check that the points spread, the rows all alike are still
  refused by the eigenvalue check; with neither, they are taken. The reference had to start from 27 offsets: from the
  offset at zero scipy itself stopped 178 pixels away.
- `poses`: seven checks, all passing (each step at most 4 degrees, every look in the box, the walk back, the shape,
  the same bytes, the spread over the box, five refusals). Nine mutations, each caught.
- `calib.sh`, run dry with an `ssh` and a console that answer from the judge's camera: 30 poses in 151 steps, the held
  rows 0.42 pixel from where they were seen with 0.3 pixel of noise; a step refused on the way stops the walk, rests the
  arm, and the four rows taken are refused by the fit.

**C2 on the arm** (2026-12-10, the owner at the power, the left arm, REACH's kernel of main):

- The first walk was refused at step 41 (`limit.workspace`): round 5's box is in joint angles, and some of its corners
  put the gripper over the base (x 0.035 m, the bound 0.05). `poses` now keeps a pose only when every step to it leaves
  the gripper a centimetre inside the safety core's bound, judged by the same `kinematics` and bounds.
- In lamplight the camera's automatic white balance, which this camera does not let anyone fix, moves the sticker's
  colour from one picture to the next: one look's centre moved 1.0 to 3.0 pixels with nothing moving. `calib.sh` now
  takes the median of five looks; still, the centre then moved 0.2 to 0.3 pixel. A red ball in view was taken for the
  sticker; it was taken away. The colour box was set again for the light (`100 230 145 175 165 230 50`).
- **Camera in front, at the gripper's height** (seed 8): 28 rows of 30, none refused; held rows 1.97 pixels on average,
  3.83 at most: four of five within section 3's 3 pixels. The fit's projection is no camera that can be: a focal length
  of 90 pixels, 16 cm from the gripper. A camera of one focal length and its centre at the picture's middle fits the
  same rows as well (held 2.15, at most 3.6) from where a camera can be (50 cm in front, 33 cm up, f 321). Seen from
  there, the box's air is almost level with the camera, so a stand's height fixes a target badly: 1 mm of height is
  8 to 10 mm of target, 1 pixel up to 9 mm (section 5's first two failures, both seen).
- **Camera above, looking down** (seed 9): 27 rows of 30 (three looks saw the sticker edge-on); held rows 3.15 pixels
  on average, 4.78 at most. One focal length: 27 cm in front, 53 cm up, f 254; held 3.08, at most 5.2. From there 1 mm of
  height is 0.6 to 0.8 mm of target and a pixel about 1 mm: a centimetre can be had. A ruler agrees on the height
  (the owner, 2026-12-10): a tape stood on the cart reads about 80.5 cm at the lens and 28 cm at the plate the left
  arm's base is screwed to, 52.5 cm between them, where the fit says 52.5 (the ruler's reading is about a centimetre).
  The fit's scale is the camera's own, not a mistake; the distance in front is not measured yet.
- **What the rows do not fix: the sticker's place on the gripper.** Seen from above, the offset along the line of sight
  barely moves a pixel. Fitting with the offset's height set to 0, -3, -6 or -9 cm gives fits within a pixel of each
  other, and targets that differ by 5 cm. The two runs fitted together do not agree on one offset (the sticker was
  moved between them). Simulated with the camera above, 30 poses and 2 pixels of noise: with round 5's box the offset is
  13 mm wrong and a target 6.4 mm (median of 8); with the wrist's two joints over a wide range (flex -100 to -55, roll
  -80 to 80) 5.7 mm and 1.5 mm. The wrist turning the sticker is what tells where it is.

## 9. C3, as designed (2026-12-10)

C3 is a foam ball of another colour on a stand. The camera finds it, a point comes out, `REACH.ELF` goes 3 cm above its
top, and a picture taken while the arm stays there says how far it ended. Four decisions were the owner's:
**decided 2026-12-10 (the owner: "Sí, como recomiendas"): D5 to D8 as recommended.**

- **D5. The calibration again, with the wrist turning** (recommended): seed 9's camera, `poses` over round 5's box with
  joint 4 from -100 to -55 and joint 5 from -80 to 80, 40 poses (seed 10 from the rest pose: 530 steps,
  about 45 minutes at the console). Joint 4's range on the arm is -101 to 102 degrees;
  `poses` keeps the gripper in the workspace as it does now, and a look where the sticker is edge-on is left out. The
  other way is the sticker's place measured with a ruler and held in the fit; a ruler is a few millimetres, on the
  line of sight, and the camera does not check it.
- **D6. One focal length** (recommended): `fitcam` fits the camera as a pinhole, one focal length, its centre at
  (320, 240), square pixels: seven numbers and the offset's three, where the 3 × 4 projection has eleven. Section 5
  planned this. Its judge stays numpy and scipy on a made-up camera; held rows are still what passes it on the arm.
- **D7. The arm stays at the target for the picture** (recommended): today `REACH.ELF` walks home after each reach. A
  line `stay <cycles>` in the targets file holds the last request for that many cycles after the reach, and says
  `reach: staying at target <n>` on its output; without the line it is what it is now. Built: `./reach.sh`'s ten checks
  stay as they are, and nine more judge a run with `stay 30` (the episode judged as the first, the line said for each
  target, 30 cycles of the last request kept) and refuse a stay over 1,200 cycles before the arm is asked. The script watches the console's log for that line, then takes the
  median of five looks. Twelve seconds (240 cycles) is enough. The other way is to judge by the episode file's last
  readings: the servos' word, which is what this was meant not to trust.
- **D8. The height**: the stand's top, measured by the owner with a ruler as a distance down from the gripper's tips at
  rest (the rest pose puts them 306 mm above the base's origin, `arm pose`), plus the ball's diameter. A millimetre of
  ruler is less than a millimetre of target from above.

The pieces, after the decisions, in cancho-robot unless said:

- **`aim`**: the camera's numbers, the ball's pixel (spot's median of five), the height of the ball's centre and the
  lift above its top, in micrometres, give the point: where the ray through the pixel meets that height, then raised.
  It refuses a ray within 20 degrees of level, and a point outside round 5's targets (60 to 150 mm forward, -24 to
  5 mm sideways, 306 to 343 mm up), the only air the policy was trained for. Judged against numpy's own intersection.
- **`miss`**: after a stay, the angles (the servos' readings in the stay's second half, from the episode file: the
  program holds the arm's line, so `arm pose` cannot ask) and the sticker's pixel give two answers in millimetres, side by
  side: **the picture's** (the sticker's pixel taken to the height the angles give it, less the offset turned by the
  angles: where the tips are, by the camera) and **the servos'** (the tips by the angles alone). Each against the aim.
  Their difference is reported, never averaged.
- **`ray`**, shared by `aim` and `miss`: where the ray through a pixel meets a height. `aim` has six checks against
  numpy and `miss` five (twenty poses of round 5's box, the sticker where the angles put it and then 1 to 9 mm away);
  nine and eight mutants seen failing.
- **`train/reach.sh`** (cancho-os): asks for the person at the power; for each target the owner places, finds the
  ball, runs `aim`, puts a targets file of one target with its `stay`, runs `REACH.ELF` with round 5's weights, looks
  during the stay, and writes `miss`'s line.

C3 passes with ten targets of ten within 1 cm by the picture (section 3). If the picture and the servos disagree by
more than the miss, that is C3's finding, not its failure.

## 10. The camera's height held (2026-12-11)

**Seed 10** (D5, with the box narrowed to joint 4 from -100 to -60 and joint 5 from -30 to 40, where a look on the
arm still saw the sticker): 35 rows of 40, 288 steps. Its own fit has 4.6 pixels on the rows it fitted and 7.0 held,
from a camera 1.28 m up with f 1655: no camera that is there. Seeds 9 and 10 fitted together (51 rows, 11 held): 4.7
and 5.2 pixels, the camera 67 cm up, f 568. Seen from above, moving the camera back along its line of sight and
lengthening f costs almost nothing in pixels; seed 9's 52.5 cm was partly luck. Something must hold the depth.

- **D9. The height from the ruler** (recommended, built): `fitcam --height <micrometres>` holds the camera's centre
  that high above the arm's base (the plate the ruler read, section 8), and fits six numbers of the pinhole instead of
  seven: f, the turn, and the centre's two other coordinates (the pinhole is fitted by its centre, `t = -R c`, not by
  `t`). Without `--height` it is what it was. It prints a line `camera <x> <y> <z> <f>` (micrometres, thousandths of a
  pixel) either way, so what was held, or found, can be read. The other way is to hold f, from a picture of a ruler at
  a measured distance: one more thing to measure, and f is not what the ruler gave.
- **What numpy says on the 51 rows**, the height held at 50.5, 51.5, 52.5, 53.5 and 54.5 cm: 4.74 to 4.80 pixels on
  the fitted rows and 4.90 to 5.00 held, f from 295 to 355, the centre 29 to 32 cm forward and 4 to 5 cm aside, the
  sticker's offset (-0.9, -16, -10 to -14) mm in every one. Where a pixel of round 5's box meets a height (27, 30 or
  34 cm) moves by 1.5 mm in the median and 4.1 mm at most when the ruler is 2 cm off: the ruler's centimetre is
  a few millimetres of target, inside C3's 1 cm.
- **What it does not fix**: about 4.8 pixels are left on every fit of these rows, held or not, at whatever height.
  The lens's distortion and the joints' calibration are the two suspects; neither is measured. It is under a
  centimetre of target, so C3 is run with it, and the picture and the servos side by side (`miss`) say which.
- **The judge**: `tests/fitcam_check.py`, on a made-up camera whose height is known: held at its true height, the fit
  finds the camera (the centre within a millimetre, f within a thousandth of itself); held 2 cm too low, the printed
  centre is at the height given (where the free fit finds the true one) and the rows are still explained within 3
  pixels on average (0.18 there: the same trade as on the arm); a `--height` that is not a whole number of 0 or more,
  or another word, is refused as a shape. Fifteen checks, counted in cancho-robot's CI; a `fitcam` that ignores the
  word fails them, and so do six other mutants.
- **On the arm's rows** (`build/calib/910h`, kept off the repository like every calibration): held at 52.5 cm,
  `fitcam` gives what numpy gave: the centre (30.1, 4.2, 52.5) cm, f 324, 4.76 pixels fitted and 4.95 held, the
  offset (-0.9, -16.0, -11.3) mm. C3 is run with this fit.
