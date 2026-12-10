# Reaching a point the camera sees

> **Status: designed 2026-12-10; D1 to D4 taken as recommended the same day; C1 built and run on the front camera**
> (section 7). This is stages 1 and 2 of docs/self-training.md, made concrete after round 5 (docs/rounds.md). The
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
