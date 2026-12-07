# The camera before its stream: descriptors, configuration, probe and commit (#196, #197)

> **Designed and built 2026-12-06, and run on one Pi 4** (section 8): the descriptors the kernel reads are the Linux
> capture's byte for byte, and the camera took the probe and the commit. Everything is control transfers, which
> already worked on the board (docs/usb.md). Isochronous IN, the stream itself, is docs/usb-isoch.md (#195,
> cancho-os PR 207), built in #198 (`usb cam <place> stream`).

The camera is `05a3:9230`, a USB Video Class 1.00 device at high speed. Its descriptors were read on Linux on the
Pi 5 (cancho-forge PR 172, `spike/feature/webcam/in/camera-descriptors.md`): 18 bytes of device descriptor and a
configuration of 1,155 bytes, whose SHA-256 together is
`69032f3855e6bbc33b3289b4b2d280d2abe7b042c22ab127b4ec34fb86ff780f`. Two of these cameras, the same model, are on the
bench, one on each Pi.

## 1. What a person types

| line | issue | sends to the camera | prints |
|---|---|---|---|
| `usb cam <place>` | #196 | GET_DESCRIPTOR only | the camera named, the descriptors' length and SHA-256, the streaming interface and its alternates, the formats |
| `usb cam <place> probe` | #197 | SET_CONFIGURATION, SET_INTERFACE 0, the probe three times, the commit | each step and its answer, the probe's judgement, the alternate the answer needs |
| `usb cam <place> picture [count]` | #199 | as `stream`, until `count` pictures (1 to 30, 1 when none is typed) were delivered whole and judged | each picture's size and "whole" or why it was refused, the drops by reason; for the last whole one its CRC-32, SHA-256 and its bytes as hex (section 9) |
| `usb cam <place> stream [seconds]` | #198 | the probe's six steps, then SET_INTERFACE 2, the stream for 1 to 30 seconds (1 when none is typed), SET_INTERFACE 0 | the probe's lines, then the stream's counts (docs/usb-isoch.md, "As built") |
| `usb cam <place> <place> [<place>] ...` | #215 | the same, for up to three cameras: each looked at and probed in turn, then all streaming together | each camera's lines after `camera <place>` (docs/usb-isoch.md section 14) |

`<place>` is written as `usb` prints it (`1.1.3`). The two words fit docs/usb-isoch.md's M8, `usb cam <place>
[alternate]`, which #199 turns into the picture: there a number after the place, here the word `probe`.

Both refuse anything that is not a video camera **before anything but GET_DESCRIPTOR is sent to it**: the
configuration must have a video streaming interface (class 0x0E, subclass 2) with at least one alternate (Forge's
`uvc_desc.video_alternates` answers 1 or more). A servo adapter or a keyboard is refused there, by name.

## 2. What changes in the USB layer

Three things, each one a limit or a direction that was not needed before:

1. **The configuration's room** (`usb_dev.configuration`): 1,024 bytes becomes the data page, 4,096. A caller still
   passes its own room; `usb read` and `usb ping` keep 1,024, `usb cam` passes 4,096. (usb-isoch.md M6.)
2. **A control request whose data comes in to the caller**: `usb_dev.answer(slot, kind, what, value, index, out,
   n)`, `n` from 1 to 4,096, answers the count of bytes that came. The count is new: the Data Stage TRB of a request
   that comes in now asks for an event when it is short (Interrupt on Short Packet, bit 2; Linux's
   `xhci_queue_ctrl_tx` sets it on every one), the short event's length left is subtracted from `n`, and the count is
   kept in `st[20]`. A request that is not short gives `n`. (usb-isoch.md M7.)
3. **Data going out with a request**: 8 bytes at most becomes 64 (`usb_dev.request`). The probe is 26 bytes.

`usb.control` changes in those two places only (bit 2, and `st[20]`). It is what enumerates every device, so the
board's `usb` must still name the same nine devices before this is believed (section 5).

## 3. The steps of `probe`, and who decides each

The bytes of each request are Forge's (cancho-forge PR 172, brought into `src/` by #200 with their tests). The
kernel sends them and judges nothing itself:

| step | request (`uvc_ctl.setup` kind) | judged by |
|---|---|---|
| 1 | SET_CONFIGURATION to the configuration's value (`usb_desc.config_head` m[0]) | the controller's completion (1) |
| 2 | SET_INTERFACE of the streaming interface to alternate 0 (kind 4) | the same |
| 3 | GET_CUR of VS_PROBE_CONTROL, 26 bytes (kind 1): what the camera has now | `uvc_ctl.buffer_rule` (26 asked, 26 came) |
| 4 | SET_CUR of VS_PROBE_CONTROL (kind 0): step 3's bytes with bmHint 1, the format, the frame and the interval written by `uvc_probe.probe_write` | the completion |
| 5 | GET_CUR again (kind 1): the camera's answer | `uvc_ctl.buffer_rule`, then `uvc_probe.probe_read` |
| 6 | SET_CUR of VS_COMMIT_CONTROL (kind 2) with step 5's bytes, only when step 5 was taken | the completion |

Each request's answer is also named by `uvc_ctl.answer_meaning` (taken, short, stalled, no answer in time,
failed). A step that fails stops the run there and says which step and why; nothing after it is sent.

**What is asked** is docs/usb-isoch.md's D2, which the owner accepted: MJPEG, 320 x 240, 5 pictures a second
(interval 2,000,000 in 100 ns). The format index is that of the format with subtype 6 (MJPEG) and the frame index
that of its 320 x 240 frame, both from `uvc_desc.formats` over the streaming interface's class part (the bytes from
its alternate-0 interface descriptor to the next interface descriptor). If the camera lists no such frame, or 5 a
second is not among its intervals, the run stops before step 1.

**UVC 1.00's probe is 26 bytes**: the camera's video control header says 1.00, and `uvc_probe` takes 26 to 34.

## 4. The alternate, and the two numbers #198 needs

From the taken answer: `dwMaxVideoFrameSize` (m[3]) and `dwMaxPayloadTransferSize` (m[4]). Two choices are printed,
both made by `uvc_budget.one_camera` over the six alternates (each with `uvc_budget.microframe_bytes` × 8,000 as
what it carries a second, the whole of a high-speed microframe schedule, 3,072 × 8,000, as the bus):

- **By the payload** (what #198 opens): the smallest alternate whose bytes a microframe hold
  `dwMaxPayloadTransferSize`. The camera may send that much in one microframe; a smaller alternate would cut it.
  This is the video class's rule and Linux's (`uvc_video.c`, the first alternate whose packet size is at least the
  payload).
- **By the rate**: the smallest alternate that carries `uvc_budget.rate` of the answer (frame size × pictures a
  second) on average.

And D2's alternate 2 (256 bytes a microframe) beside them: **if the camera asks a payload over 256, D2 does not hold
and is reopened before #198**, with this number.

## 5. Shown when (the issues' lists, and how each is judged)

- **#196** on the board: `usb` lists the camera (05a3:9230, high speed, its place); `usb cam <place>` prints
  `descriptors: 18 + 1155 bytes, sha256 69032f38...780f`, which must be the hash above, of the Linux capture (judged by
  Python's `hashlib` over the committed hex, not by the kernel). The walk prints streaming interface 1 with alternates
  1 to 6 and the packet sizes of the capture's table.
- **#197** on the board: `usb cam <place> probe` prints the six steps, the answer's 26 bytes, the judgement
  (`taken` or `refused: <rule>`), the two sizes and the two alternates. A camera that does not answer gives `no
  answer in time` at the step it stopped at, within a second: every control transfer is bounded (usb.md).
- **Nothing else changed**: `usb` names the same nine devices; `usb ping` still gets thirteen answers of thirteen;
  `usb read 1.4 10 hid` still gets reports.
- **QEMU** (CI, both backends): QEMU has no video class device, so the camera's steps are not run there. What runs:
  `usb cam <keyboard's place>` is refused as not a camera; `usb cam 9.9` says no device is kept there; every
  existing USB check passes. The Forge modules' tests run on the host in CI as their own step.

## 6. Not in it

The stream (#198), the picture (#199), the camera's controls (brightness and the rest), the interrupt endpoint of
the video control interface, a second camera at once, UVC 1.1 or 1.5 probes (34 and 48 bytes), and still pictures.
The camera is left configured with its streaming interface at alternate 0 and its probe committed: nothing streams
until an alternate other than 0 is set, which only #198 does.

## 7. What would show this wrong

- The SHA-256 differs from the capture's: then the bytes the kernel reads are not Linux's, and the Forge steps were
  tested against the wrong camera, or the read is wrong. The bytes are compared field by field before anything else.
- The board's `usb` names fewer devices after the change to the Data Stage: then bit 2 is not harmless on the VL805,
  and the count is taken another way (from the status event's length, without a short event).
- The camera refuses SET_CUR, or answers another format: `probe_read` says which rule (`-2` a zero index, `-3` not
  what was asked); the next run asks the camera's own default (step 3's bytes unchanged) to tell the two apart.

## 8. As built, on the board (2026-12-06; one Pi 4, one session, the kernel run from memory, the card untouched)

The camera on the owner's hub at **1.1.3**, beside the two servo adapters (1.1.2, 1.1.4); a keyboard at 1.4.

**#196.** `usb cam 1.1.3`:

```
device 05a3:9230, high speed
descriptors: 18 + 1155 bytes, sha256 69032f3855e6bbc33b3289b4b2d280d2abe7b042c22ab127b4ec34fb86ff780f
streaming interface 1, 6 alternates
  alternate 1: endpoint 81, attributes 05, packet 0080, interval 1
  ...
  alternate 6: endpoint 81, attributes 05, packet 1400, interval 1
format 1 MJPEG, 10 sizes
format 2 uncompressed, 10 sizes
```

The hash is the capture's (section 1, from Python's `hashlib` over the hex cancho-forge PR 172 holds): the bytes
this kernel reads on the Pi 4 are the bytes Linux read on the Pi 5, and the Forge steps were tested against them.
The six packet fields are the capture's table (0080, 0100, 0320, 0b20, 1320, 1400).

**#197.** `usb cam 1.1.3 probe`, all six steps taken:

```
step 3, GET_CUR probe: taken
  it had: 00 00 01 01 80 1a 06 00 00 00 00 00 00 00 1e 00 00 00 00 00 00 00 00 00 00 00
step 5, GET_CUR probe: taken
  answer: 01 00 01 09 80 84 1e 00 00 00 00 00 00 00 1e 00 00 00 4d 5a 02 00 80 00 00 00
judged: taken; format 1, frame 9, interval 2000000
frame size 154189 bytes, payload 128 bytes a microframe
alternate by the payload: 1 (128 bytes a microframe)
alternate by the rate: 770945 bytes a second, 1
D2's alternate 2 carries 256 bytes a microframe: enough
step 6, SET_CUR commit: taken
```

- **The camera asks 128 bytes a microframe** for MJPEG 320 x 240 at 5 a second: alternate 1 carries it, and D2's
  alternate 2 holds it with room. D2 stands for #198. The camera's own default before the probe was format 1,
  frame 1, 400,000 (25 a second).
- **Nothing else changed**: `usb` names the same devices (seven, one camera here); `usb ping` on both adapters, ids 1
  to 7: thirteen answers, id 7 on the second silent as before (no servo holds it); `usb read 1.4 3 hid` opens the
  keyboard, both HID requests taken, the endpoint running (0 reports: no key was pressed, so that part is not
  shown). Interrupt on Short Packet (section 2) changed nothing the board showed.

**What building it changed.** The first run printed alternates 4 to 6 as 0320, 0320, 0400: Forge's
`uvc_desc.video_alternates` keeps the packet size without bits 12..11 (as its comment says, and its tests hold it to
that), so `uvc.cho` reads each alternate's field from its endpoint descriptor. The same run said alternate 1 carries
256: `uvc_desc.packet_split` already answers the transactions a microframe, and it was counted again. Both were this
module's, both corrected before the run above. For Forge: a seam that loses bits 12..11 is worth a rule in the
webcam case's design.

**Not shown**: anything streaming; the camera's answer when it is asked a format it lacks (section 7's last point).

## 9. The first picture (#199)

**Designed 2026-12-06, before the code.** The stream of #198, each interval also handed to Forge's `uvc_pay.take`
(steps 12 to 14: `uvc_frame.header`, `decide`, `append`), until a picture is delivered and `uvc_check.judge` passes it.

- **Where the picture is built.** A region's chunk is 64 KiB and the camera's largest picture at 320 x 240 is 154,189
  bytes (its probe answer): the kernel boxes two buffers of 256 KiB on its heap for the `usb cam` line alone and frees
  them after (`uvc.picture_room`): one the picture is built in, one each picture that passed `judge` is copied to (the
  next is built over the first). Nothing else uses them, and a heap that has no 512 KiB left is a trap, as for any box.
- **Which picture.** The stream is joined in the middle of a picture: the first one `decide` delivers has no start,
  and `judge` (expected size 0: MJPEG, so the markers FF D8 and FF D9 are what is judged) refuses it. It is counted,
  not shown. The loop goes on until `count` pictures passed `judge`, or `3 + 2 * count` seconds (the first second is
  headers only, docs/usb-isoch.md section 13), and ends the stream.
- **What is printed.** One line a picture delivered: its bytes and CRC-32, or `judge`'s refusal. The drops by
  `uvc_frame`'s reason (word 4 of the state block), and how many intervals `take` refused: so every picture is
  delivered or dropped with a reason, and none is lost without a count.
- **How it leaves the board.** The last picture that passed `judge` (the buffer holds it): its SHA-256, then `picture begins: N bytes`, its bytes as hex,
  32 a line (`jpeg <offset> <hex>`), and `picture ends`. The console's other end keeps it: a viewer outside the kernel
  rebuilds the file and checks the offsets, the size, the SHA-256 and the markers. **The picture shows the home: it is
  printed only at the console or to the owner's SSH session (the command is the owner's), never written to the card,
  never sent anywhere by the kernel, never committed.** Writing it to a file of the card (`files.store_as`) is left out
  on purpose: the card is the one the board starts from, and a person can keep the bytes from the console.
- **Judged by another system:** the size and the SHA-256 the kernel printed against the file rebuilt, and the
  markers. The owner, not the agent, looks at the picture.

### As built, on the board (2026-12-06; the same Pi 4 and session as section 8, the camera at 1.1.3)

`usb cam 1.1.3 picture 10`: 75 pictures delivered by `uvc_frame`, 10 passed `uvc_check.judge` and 65 were refused
(-43: the last two bytes are not FF D9), 1 dropped (reason 7, the picture held when the stream was joined), no
interval `uvc_pay.take` refused, none missed. The last that passed, picture 75, was printed: 2,384 bytes, CRC-32
`9d461013`, SHA-256 `a1216d91537bb4d73071fe885c526bb1e6f4d83062ec7161a1cc11c9154977dd`. On the Pi 5 the console's
hex was turned back into a file: the offsets run on, the size and the SHA-256 are the kernel's, it starts FF D8 and
ends FF D9, Python's `zlib.crc32` gives `9d461013`, and Pillow decodes it whole as a 320 x 240 JPEG. The owner was
sent the file; it is in no repository.

What the board taught, and Linux confirmed (the same model of camera on the Pi 5, `v4l2-ctl` at MJPEG 320 x 240, 5 a
second, 40 frames):

- **The camera pads its pictures.** Every Linux frame's length is a multiple of 8, and only 6 of 40 end exactly with
  FF D9: the rest have FF D9 and then zeros. The kernel's pictures are the same (every length a multiple of 8; 10 of
  75, 26 of 193 in a longer run, end exactly with FF D9). `uvc_check.markers` (Forge's, held-out tested) asked for FF D9
  as the last two bytes, so it refused most of this camera's whole pictures (the counts below). Since #221 it takes the
  last FF D9 followed by nothing but zeros: Forge's correction (cancho-forge PR 174, sections 63 and 64), measured in
  tests only, not yet on the board.
- **The room was dark.** Every picture of the evening was 2.1 to 2.4 KB, and its mean brightness 0.5 to 1.1 out of 255;
  Linux's frames on the other camera, 0.4. The pictures are whole and right; there was nothing to see.
  With the light on, the same command: 81 delivered, 10 passed, 71 refused (-43), 1 dropped (reason 7), none missed;
  picture 81 printed, 10,864 bytes, CRC-32 `7a72e6fc`, SHA-256
  `f12496d8c179482d0228747fb992b7c5df053a77b4f162ec244e658b547665dd`, and on the Pi 5 the same checks all held, Pillow
  decoding it with a mean brightness of 125.8 and a spread of 65.1: a picture of the room, which the owner was sent.
- **A bug, found and fixed before this run:** at first the hex printed was the buffer as the stream left it, which
  can be a picture half built after the last that passed: its hash was right for what was printed, and its "whole"
  was not. Each picture that passes is now copied apart, and that copy is what is printed.
- The loop's turns were capped at 200,000,000, which ended a run at 39.5 s before its time; the cap is now ten times
  that, and the time is what ends a run. In that 39.5-second run "most events in a row" was 56 once (the loop fell
  behind by 56 intervals and caught up; nothing was missed).

**Three cameras** (the owner plugged two more in, the same model): at 1.1.1 and 1.1.3 behind the owner's hub and at
1.3 on the VL805's own hub. Each, one after another: the same descriptors (1,155 bytes, the Linux capture's SHA-256),
probe and commit taken, a 3-second stream (23,987 to 23,994 intervals, none missed, no ring-empty event, every header
read, 9 pictures ended), and `picture 3` (2, 3 and 3 passed `judge`; 1.1.1 ran out of its 9 seconds at 2). Each
printed picture was rebuilt on the Pi 5: size, SHA-256, CRC-32 and markers equal, decoded as 320 x 240 (mean brightness
108.5, 118.0 and 47.3). Three at once came after, as its own design: docs/usb-isoch.md section 14 (#215). There the CRC-32 of `judge` is taken
after the run, not in the loop: bit by bit it held three streams up long enough to fill the event ring.
