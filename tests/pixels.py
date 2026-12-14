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


def files():
    cam = no_tables(jpeg(pattern(320, 240, 1), quality=80, subsampling=1, optimize=False))
    return {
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
    cam = after("usb cam 5 pixels")
    held("usb cam <place> pixels: a keyboard is refused as no camera, and two places are not taken", "refused: not a video camera" in cam and after("usb cam 5 5 pixels").startswith("usb cam <place>") and after("usb cam 5 pixels 2").startswith("usb cam <place>"), (cam, after("usb cam 5 5 pixels")))
    return bad


if __name__ == "__main__":
    sys.exit(main())
