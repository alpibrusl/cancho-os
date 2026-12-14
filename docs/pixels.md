# A picture's pixels

*2026-12-14. Measured in QEMU; not tried on a board.*

The kernel can take a picture from a USB camera (`usb cam <place> picture`, [uvc.md](uvc.md) section 9), but a
picture is MJPEG: bytes the kernel could count and hash, not see. This is the first slice of seeing: a JPEG turned
into pixels inside the kernel, and the pixels said in numbers.

## 1. What was built

- **The decoder is [cancho-jpeg](https://github.com/alpibrusl/cancho-jpeg)**, one pure module (`src/jpeg.cho`):
  baseline sequential JPEG, grey or colour, a camera's MJPEG with no Huffman tables among them; no capability, no
  heap, no trap on any bytes, a refusal with a tag for what it does not take. `build.sh` takes it from
  `../cancho-jpeg` (or `JPEG=`) as it takes cancho-token; CI pins it with `JPEG_REF`. Nothing of it is copied here.
  The pin is the head of cancho-jpeg's pull request 2 (`9ef5520`), which is not merged: it moves to a commit of its
  main once that is.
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

`./pixels.sh <an empty FAT image>` with `tests/pixels.py`, thirteen checks counted in CI, both backends. The pictures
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

## 5. Not done

- **No board has run it.** `usb cam <place> pixels` has never had a camera behind it: QEMU has none, so the only path
  judged with a decode is `pixels <path>`. The first thing to see on a Pi 4 is that a real camera's picture decodes
  and how long it takes.
- Nothing uses the pixels yet: no program is lent them, nothing is found in them.
- One picture, one camera; 640 x 480 at most; baseline JPEG only.
