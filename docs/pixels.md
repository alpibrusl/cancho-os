# A picture's pixels

*2026-12-15. Judged in QEMU against Pillow; run on one Pi 4 with three real cameras (section 6), where an arm was
steered by its looks, and where no picture it decoded has been compared with a second decoder.*

The kernel can take a picture from a USB camera (`usb cam <place> picture`, [uvc.md](uvc.md) section 9), but a
picture is MJPEG: bytes the kernel could count and hash, not see. This is the first slice of seeing: a JPEG turned
into pixels inside the kernel, and the pixels said in numbers.

## 1. What was built

- **The decoder is [cancho-jpeg](https://github.com/alpibrusl/cancho-jpeg)**, one pure module (`src/jpeg.cho`):
  baseline sequential JPEG, grey or colour, a camera's MJPEG with no Huffman tables among them; no capability, no
  heap, no trap on any bytes, a refusal with a tag for what it does not take. `build.sh` takes it from
  `../cancho-jpeg` (or `JPEG=`) as it takes cancho-token; CI pins it with `JPEG_REF`. Nothing of it is copied here.
  The pin is cancho-jpeg's main at its first decoder (`9a908ce`, pull request 2 merged; the same files as `9ef5520`).
- **`src/campix.cho`** gives the decoder its memory and prints one line:

      pixels: 320 x 240, 3 channels, from 22034 bytes, crc32 88336aa7, mean 127 127 127, decoded in 45 ms

  the size, how many channels, how many bytes the picture was, the CRC-32 of the pixel bytes (rows from the top,
  R G B or grey), each channel's mean (the sum over the count, rounded down), and the time `open` and `pixels`
  took. Or `pixels: refused by the decoder, <tag>`. It prints no byte of the picture and no pixel, and keeps
  neither.
- **Two commands**, console and owner only:
  - `usb cam <place> pixels` takes one picture as `picture` does (one camera; the last picture that passed
    `uvc_check.judge`), then says its pixels. Nothing else of the picture is printed.
  - `pixels <path>` reads a file of the disk (262,144 bytes at most, a picture's room; `HOSTKEY.BIN` and
    `ISSUER.BIN` refused) and says its pixels. It is how the decoder is tried where there is no camera.

## 2. Memory

All of it is the kernel's heap, boxed for the line and given back before the line ends (a region's chunk is 64 KiB,
too small for a picture):

| what | bytes | for 320 x 240 4:2:2 |
|---|---|---|
| the decoder's state, `jpeg.state_size()` ints | 36,864 | 36,864 |
| its planes, `jpeg.plane_bytes` | by the picture | 153,600 |
| the pixels, `jpeg.pixel_bytes` | width x height x channels | 230,400 |

421 KB for a camera's picture. The state is boxed first and `open` reads the size; the planes and the pixels are
asked for only when both are at most `campix.pixel_room()`, 921,600 bytes (640 x 480 in colour), and the pixel count
is the product of the three numbers. A larger picture is refused with its size, before any memory is asked for.
`pixels <path>` also boxes the file, 262,145 bytes; `usb cam ... pixels` uses the picture memory `uvc` already boxes.

## 3. Capabilities

The decoder holds none. `campix.say` is lent the console (to print), `Cpu` (the counter, for the time) and the heap;
`campix.typed` also the disk's two, to read the file. Neither is lent the USB controller. `./authority.sh` says the
kernel's authority is as recorded: `docs/authority.txt` did not change.

## 4. How it is judged

`./pixels.sh <an empty FAT image>` with `tests/pixels.py`, eighteen checks counted in CI (five of them section 5's), both backends. The pictures
are made in the test from numbers (sines and seeded noise, encoded by Pillow); none is a camera's.

- Four pictures decode, and for each the kernel's line is the size, the CRC-32 and the means of **Pillow's** decode
  of the same bytes, computed in the test: 320 x 240 4:2:2 with its Huffman tables taken out (a camera's kind), 64 x 48
  grey, 640 x 480 4:2:0 (the most the room takes), 33 x 7 4:4:4 with restart markers.
- 800 x 600 is refused as more than the room; a picture cut in half, a progressive one and 5,000 random bytes are
  refused by the decoder (`data`, `marker`, `not-jpeg`) and the kernel goes on; a file over a picture's room, a file that
  is not there, the host key and a line with no name are each answered as they should be.
- No `jpeg ` line and no `picture begins` is anywhere in the console's text.
- `heap` after all of it finds 0 bytes wrong.
- `usb cam 5 pixels` with QEMU's keyboard at that place is refused as no camera, and two places or a number after are
  not taken.

Each check was seen failing once, with a fault planted in the console's text before the judge read it (a CRC digit, a
mean, a size, a refusal turned into a decode, a tag, a missing answer, a `jpeg` line, heap bytes wrong, two cameras taken).

Measured in QEMU (TCG, on a laptop): 45 ms for 320 x 240 and 124 ms for 640 x 480 with the native backend, 39 ms and
99 ms through LLVM. These say nothing of a Pi.

## 5. Where a colour is

The first use of the pixels: either command with ` spot` and a colour's bounds after it also says where that colour
is in the picture, the look cancho-robot's steering asks of a camera (its `tools/spot.cho`, run under Linux on a
YUYV picture until now).

    pixels <path> spot <ylo> <yhi> <ulo> <uhi> <vlo> <vhi> <least> [<xlo> <xhi> <top> <bottom>]
    usb cam <place> pixels spot <ylo> <yhi> <ulo> <uhi> <vlo> <vhi> <least> [<xlo> <xhi> <top> <bottom>]

After the `pixels:` line comes one more, in the tool's own form:

    spot <count> <x> <y> <xmin> <xmax> <ymin> <ymax>      x and y the centre, in thousandths of a pixel
    none <count>                                          fewer than <least> pixels were counted

- A pixel is counted when its Y, U and V are each inside their bounds (0 to 255, bounds included) and, when the four
  more numbers are given, when it is in that part of the picture (bounds included).
- **The counting is cancho-robot's `spot` module**, vendored as `src/spot.cho` (pure; change it there). The words are
  judged before a picture is taken: seven or eleven numbers, one space between two, a bound no more than 255,
  `<least>` at least 1, a low bound of the part no more than its high one; anything else is the usage.
- **Y, U and V are made from the decoder's R, G and B** by JFIF's own arithmetic in whole numbers (`campix.yuv`):
  `Y = (77R + 150G + 29B + 128) / 256`, `U = (32896 + 128B - 43R - 85G) / 256`, `V = (32896 + 128R - 107G - 21B) / 256`,
  each at most 255. A grey picture's U and V are 128. This is within a level or two of the camera's own Y, Cb and
  Cr, which the decoder does not give; a colour's bounds are wide beside that.
- **It is a camera's MJPEG at 320 x 240**, where the tool under Linux reads YUYV at 640 x 480: a place is half the
  number it was there, a count a quarter. The bounds of a colour found there held here: the steering's two boxes
  found the mark at every look of a way down (section 6).

Judged in `./pixels.sh` (five of its eighteen checks):

- Eight asks of three generated pictures (one with two blue marks drawn at known places, a grey one, a small 4:4:4
  one): the kernel's line is the line `tests/pixels.py` counts with numpy from Pillow's decode of the same bytes,
  with the same arithmetic written a second time.
- The two marks are found where they were drawn, to a pixel, and about as large as drawn: a check that does not
  depend on that arithmetic.
- Too few pixels and a part with nothing in it say `none` with the count.
- Twelve asks that are not one (six, eight or twelve numbers, 256, a `<least>` of 0, a part upside down, a letter, two
  spaces, a minus sign, `spots`) are the usage and nothing is decoded.
- `usb cam 5 pixels spot ...` refuses QEMU's keyboard as no camera, and numbers that are not an ask are the usage.

Seven faults were planted in the kernel's own code, one at a time, and each made a check fail: U and V swapped, the
part's right edge left out, `<least>` off by two, a bound of 256 taken, a grey picture's colour taken as 0, the camera's
command taking numbers that are not an ask, the centre made from the bounds and not the sums.

## 6. On a Pi 4

One board, three sessions (2026-12-14 and twice on 15), the kernel loaded over the serial line.

- A generated picture put on the card (`PIXCAM.JPG`, 320 x 240, 4:2:2, no Huffman tables): the CRC-32 and means
  Pillow gives for the same bytes, decoded in 22 ms each of three times (45 ms in QEMU).
- Three cameras on a hub (05a3:9230, places 1.3.1 to 1.3.3): `usb cam <place> pixels` took and decoded a picture
  of each, 320 x 240, from 5,488 to 14,576 bytes, in 18 to 20 ms. `heap` after found 0 bytes wrong.
- `usb cam 1.3.1 pixels spot 60 235 140 235 10 90 50`, four times with nothing moved: 149 to 159 pixels, the centre
  between (96.5, 14.4) and (99.0, 17.0). The other two cameras: `none 0`. A wider box of colours found more (258
  pixels). What the colour was on is not known from the numbers; no picture was looked at.
- **Which camera is which** was settled by one picture of each, at the owner's word, looked at and deleted: 1.3.1 looks
  at the desk from the front, 1.3.2 is the left gripper's and 1.3.3 the right one's. `usb` commands are refused over
  SSH, so a picture leaves as the hex `usb cam <place> picture` prints at the console; the console's recorder was
  stopped while it passed, and each picture had the SHA-256 the kernel printed.
- **The steering's first box sits on the mark**: in a picture with the bottle's blue sticker in view,
  `60 235 140 235 10 90` took 207 pixels, 192 of them the sticker. A box asking for stronger blue only took the edge
  of a white jaw as well, and was dropped.
- **A ceiling in daylight is inside both boxes.** With the gripper at rest its camera looks up, and about 60,000 of
  76,800 pixels counted. It says nothing of a look down at the bottle, where the same boxes count the sticker and little
  else.
- **The arm was steered down to the cap by these looks** (docs/gripper.md, section 15): 40 looks of 40 found the
  mark, 420 to 808 pixels in the tool's scale, a look about 1.3 s.
- **A bottle was taken by them** (docs/gripper.md, section 16, 2026-12-18): under one lamp, 40 looks of 40 again, the
  jaws closed on the cap, and the bottle lifted 29 mm and set down.

## 7. Not done

- **No real picture has been compared with a second decoder**: `pixels` keeps none of the picture it decodes, and the
  one `usb cam <place> picture` prints as hex is another picture. The pixels of a real picture are believed from the
  generated pictures' match, and from the arm arriving where the looks said.
- **One lamp's shadow hides the mark.** Under a single lamp the gripper's shadow fell on the cap from 15 mm up: the
  sticker counted 74 pixels of a picture's 76,800, in a strip 17 by 8, and the rest of the window was dark and
  without colour. No bounds find a mark there; the steering stopped, as it is made to. Under a lamp in another place
  every look found the mark (2026-12-18); which places shade the cap is not known.
- One picture, one camera a line; 640 x 480 at most; baseline JPEG only.
- The board's card still holds a kernel without ` spot`: the one that has it was loaded over the serial line.
