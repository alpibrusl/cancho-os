# The camera before its stream: descriptors, configuration, probe and commit (#196, #197)

> **Designed 2026-12-06; nothing here is built yet.** Everything below is control transfers, which already work on
> the board (docs/usb.md). Isochronous IN, the stream itself, is docs/usb-isoch.md (#195, cancho-os PR 207) and #198.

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
