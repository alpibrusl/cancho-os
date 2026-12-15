#!/usr/bin/env python3
"""`pixels <path>` (docs/pixels.md): the pictures the kernel is given, and the judge of what it said of them.

    python3 tests/pixels.py make <dir>             the files, generated here from numbers: no camera's picture, ever
    python3 tests/pixels.py judge <dir> <console>  one `ok`/`FAILS` line a check; the exit status is the failures

Pillow (libjpeg) is the second decoder: what the kernel says of a picture's pixels (their size, CRC-32 and means) is
what Pillow's own decode of the same bytes gives, computed here.
"""
import io
import re
import sys
import zlib

import numpy as np
from PIL import Image


def pattern(w, h, seed):
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[0:h, 0:w]
    a = np.stack([np.sin(x / (7.0 + k) + seed) * np.cos(y / (11.0 - k)) * 100 + 128 + rng.normal(0, 10, (h, w)) for k in range(3)], -1)
    return a.clip(0, 255).astype(np.uint8)


def jpeg(a, **how):
    b = io.BytesIO()
    Image.fromarray(a).save(b, "JPEG", **how)
    return b.getvalue()


def no_tables(data):
    """The picture without its DHT segments, as a UVC camera sends MJPEG: the standard's tables are meant."""
    out, at = bytearray(data[:2]), 2
    while data[at + 1] != 0xDA:
        n = 2 + data[at + 2] * 256 + data[at + 3]
        if data[at + 1] != 0xC4:
            out += data[at:at + n]
        at += n
    return bytes(out + data[at:])


def marked():
    """A camera's kind of picture with a blue mark at (200, 90), 30 wide and 22 tall, and a smaller one at (60, 180)."""
    rng = np.random.default_rng(8)
    y, x = np.mgrid[0:240, 0:320]
    a = np.stack([np.sin(x / 23.0) * np.cos(y / 17.0) * 30 + 120 + k * 9 + rng.normal(0, 4, (240, 320)) for k in range(3)], -1)
    for cx, cy, rx, ry in ((200, 90, 15, 11), (60, 180, 7, 6)):
        a[((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1] = (20, 90, 220)
    return a.clip(0, 255).astype(np.uint8)


def yuv(a):
    """Y, U and V of pixels as JFIF defines them, in the whole numbers `campix.yuv` uses: the judge's own arithmetic."""
    if a.ndim == 2:
        return a.astype(np.int64), np.full(a.shape, 128), np.full(a.shape, 128)
    r, g, b = (a[:, :, i].astype(np.int64) for i in range(3))
    return ((77 * r + 150 * g + 29 * b + 128) // 256,
            np.minimum((32768 + 128 + 128 * b - 43 * r - 85 * g) // 256, 255),
            np.minimum((32768 + 128 + 128 * r - 107 * g - 21 * b) // 256, 255))


def spot(a, ask):
    """The line cancho-robot's `spot` says of pixels `a` for the numbers `ask`: counted here with numpy."""
    yy, u, v = yuv(a)
    inside = (yy >= ask[0]) & (yy <= ask[1]) & (u >= ask[2]) & (u <= ask[3]) & (v >= ask[4]) & (v <= ask[5])
    ys, xs = np.mgrid[0:a.shape[0], 0:a.shape[1]]
    if len(ask) == 11:
        inside &= (xs >= ask[7]) & (xs <= ask[8]) & (ys >= ask[9]) & (ys <= ask[10])
    n = int(inside.sum())
    if n < ask[6]:
        return "none %d" % n
    sx, sy = int(xs[inside].sum()), int(ys[inside].sum())
    return "spot %d %d %d %d %d %d %d" % (n, (sx * 2000 + n) // (n * 2), (sy * 2000 + n) // (n * 2), xs[inside].min(), xs[inside].max(), ys[inside].min(), ys[inside].max())


SPOTS = (("MARK.JPG", (60, 235, 140, 235, 10, 90, 200)),                    # both marks, the whole picture
         ("MARK.JPG", (60, 235, 140, 235, 10, 90, 200, 150, 250, 50, 130)),   # the large one alone
         ("MARK.JPG", (60, 235, 140, 235, 10, 90, 50, 30, 90, 150, 210)),     # the small one alone
         ("MARK.JPG", (60, 235, 140, 235, 10, 90, 5000)),                     # fewer than asked: none
         ("MARK.JPG", (0, 255, 0, 255, 0, 255, 1)),                           # every pixel
         ("MARK.JPG", (60, 235, 140, 235, 10, 90, 1, 0, 20, 0, 20)),          # a part with nothing in it
         ("GREY.JPG", (100, 255, 128, 128, 128, 128, 1)),                     # a grey picture's colour is 128 128
         ("ODD.JPG", (0, 140, 0, 255, 0, 255, 1, 3, 30, 1, 5)))
BAD = ("spot", "spot 60 235 140 235 10 90", "spot 60 235 140 235 10 90 200 1", "spot 60 235 140 235 10 90 200 1 2 3 4 5", "spot 60 256 140 235 10 90 200",
       "spot 60 235 140 235 10 90 0", "spot 60 235 140 235 10 90 200 9 8 0 5", "spot 60 235 140 235 10 90 200 0 5 9 8", "spot 60 235 x 235 10 90 200",
       "spot 60  235 140 235 10 90 200", "spots 60 235 140 235 10 90 200", "spot -1 235 140 235 10 90 200")


def lines():
    """What pixels.sh types for the spot checks, one line each."""
    return ["pixels %s spot %s" % (name, " ".join(map(str, ask))) for name, ask in SPOTS] + ["pixels MARK.JPG " + b for b in BAD]


def files():
    cam = no_tables(jpeg(pattern(320, 240, 1), quality=80, subsampling=1, optimize=False))
    return {
        "MARK.JPG": no_tables(jpeg(marked(), quality=85, subsampling=1, optimize=False)),
        "CAM.JPG": cam,                                                         # 4:2:2 and no DHT: a camera's kind
        "GREY.JPG": jpeg(pattern(64, 48, 2)[:, :, 0], quality=60),
        "WIDE.JPG": jpeg(pattern(640, 480, 3), quality=70, subsampling=2),      # the most the room takes
        "ODD.JPG": jpeg(pattern(33, 7, 4), quality=92, subsampling=0, restart_marker_blocks=3),
        "BIG.JPG": jpeg(pattern(800, 600, 5), quality=30, subsampling=2),       # more than the room
        "CUT.JPG": cam[:len(cam) // 2],
        "PROG.JPG": jpeg(pattern(64, 64, 6), quality=75, progressive=True),
        "NOISE.JPG": bytes(np.random.default_rng(7).integers(0, 256, 5000, dtype=np.uint8)),
        "LONG.JPG": cam + bytes(300000),                                        # more than a picture's room
    }


def main():
    made = files()
    if sys.argv[1] == "lines":
        print("\n".join(lines()))
        return 0
    if sys.argv[1] == "make":
        for name, data in made.items():
            open("%s/%s" % (sys.argv[2], name), "wb").write(data)
        return 0
    text = open(sys.argv[3], errors="replace").read().replace("\r", "")
    bad = 0

    def held(what, yes, shown=""):
        nonlocal bad
        print(("ok    " if yes else "FAILS ") + what + ("" if yes else ": " + str(shown)[:300]))
        bad += not yes

    def after(line):
        found = re.findall(r"^> %s\n(.*?)(?=^> )" % re.escape(line), text, re.S | re.M)
        return found[0].strip() if found else "(nothing)"

    for name in ("CAM.JPG", "GREY.JPG", "WIDE.JPG", "ODD.JPG"):
        im = Image.open(io.BytesIO(made[name]))
        im.load()
        a = np.asarray(im)
        c = 1 if a.ndim == 2 else 3
        means = " ".join(str(int(a.reshape(-1, c)[:, i].astype(np.int64).sum() // (a.shape[0] * a.shape[1]))) for i in range(c))
        want = "pixels: %d x %d, %d channels, from %d bytes, crc32 %08x, mean %s, decoded in " % (a.shape[1], a.shape[0], c, len(made[name]), zlib.crc32(a.tobytes()), means)
        said = after("pixels " + name)
        held("%s: the size, the CRC-32 and the means of its pixels are Pillow's" % name, said.startswith(want) and re.fullmatch(r"\d+ ms", said[len(want):]) is not None, (said, want))
    held("BIG.JPG, 800 x 600: refused before any memory is asked for", after("pixels BIG.JPG") == "pixels: refused, 800 x 600 is more than the room (640 x 480 in colour)", after("pixels BIG.JPG"))
    for name, tag in (("CUT.JPG", "data"), ("PROG.JPG", "marker"), ("NOISE.JPG", "not-jpeg")):
        said = after("pixels " + name)
        held("%s: refused by the decoder as `%s`" % (name, tag), said == "pixels: refused by the decoder, " + tag, said)
    held("LONG.JPG, over a picture's room: refused", after("pixels LONG.JPG") == "pixels: refused, the file is more than 262144 bytes", after("pixels LONG.JPG"))
    held("a file that is not there, the host key, and no name", after("pixels NONE.JPG") == "pixels: no such file" and after("pixels HOSTKEY.BIN") == "pixels: refused, that file is not read" and after("pixels").startswith("pixels <path>") and after("pixels A B").startswith("pixels <path>"), (after("pixels NONE.JPG"), after("pixels HOSTKEY.BIN"), after("pixels"), after("pixels A B")))
    held("no byte of a picture was printed", "jpeg " not in text and "picture begins" not in text, "")
    held("the heap is whole after, and the kernel went on", "and the kernel went on" in after("echo and the kernel went on") and after("heap").endswith("; 0 bytes wrong"), after("heap")[-200:])
    wrong = []
    for name, ask in SPOTS:
        im = Image.open(io.BytesIO(made[name]))
        im.load()
        line = "pixels %s spot %s" % (name, " ".join(map(str, ask)))
        said = after(line).split("\n")
        if len(said) != 2 or not said[0].startswith("pixels: ") or said[1] != spot(np.asarray(im), ask):
            wrong.append((line, said, spot(np.asarray(im), ask)))
    held("where a colour is, %d asks of three pictures: the line is the one numpy counts from Pillow's pixels" % len(SPOTS), not wrong, wrong[:2])
    big = after(lines()[1]).split("\n")[-1].split()
    small = after(lines()[2]).split("\n")[-1].split()
    near = len(big) == 8 and len(small) == 8 and abs(int(big[2]) - 200000) < 1000 and abs(int(big[3]) - 90000) < 1000 and abs(int(small[2]) - 60000) < 1000 and abs(int(small[3]) - 180000) < 1000
    held("the two marks are found where they were drawn, to a pixel, and counted about as large as they are (their edges share colour with the ground: 4:2:2)", near and 311 < int(big[1]) < 545 and 79 < int(small[1]) < 139, (big, small))
    held("a part with nothing in it and too few pixels say none, with the count", after(lines()[5]).endswith("\nnone 0") and re.search(r"\nnone \d{3}$", after(lines()[3])) is not None, (after(lines()[5]), after(lines()[3])))
    notnum = [b for b in BAD if not after("pixels MARK.JPG " + b).startswith("pixels <path> [spot <ylo>")]
    held("%d asks that are not 7 or 11 numbers in their bounds: the usage, and nothing decoded" % len(BAD), not notnum and "pixels: " not in "".join(after("pixels MARK.JPG " + b) for b in BAD), notnum)
    camspot = after("usb cam 5 pixels spot 60 235 140 235 10 90 200")
    held("usb cam <place> pixels spot: a keyboard is refused as no camera, and numbers that are not an ask are the usage", "refused: not a video camera" in camspot and after("usb cam 5 pixels spot 60 235 140").startswith("usb cam <place>") and after("usb cam 5 pixels spot").startswith("usb cam <place>"), (camspot[-200:], after("usb cam 5 pixels spot 60 235 140")[:80]))
    cam = after("usb cam 5 pixels")
    held("usb cam <place> pixels: a keyboard is refused as no camera, and two places are not taken", "refused: not a video camera" in cam and after("usb cam 5 5 pixels").startswith("usb cam <place>") and after("usb cam 5 pixels 2").startswith("usb cam <place>"), (cam, after("usb cam 5 5 pixels")))
    return bad


if __name__ == "__main__":
    sys.exit(main())
