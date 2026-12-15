#!/bin/sh
# `pixels <path>` and `usb cam <place> pixels` (docs/pixels.md), in QEMU's virt machine: cancho-jpeg's decoder in the
# kernel, judged by Pillow.
#   PYTHON=<a python with Pillow and numpy> ./pixels.sh <an empty FAT image>
# tests/pixels.py makes the pictures from numbers (no camera's picture is one of them) and they are put on the disk
# with mcopy; the kernel is asked for each one's pixels and says numbers; the same script decodes the same bytes with
# Pillow and compares. QEMU has no camera: `usb cam <place> pixels` is only seen refusing a keyboard here.
# Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1
PYTHON=${PYTHON:-python3}
D=build/pixels
rm -rf $D; mkdir -p $D
"$PYTHON" tests/pixels.py make $D || exit 1
for f in $D/*.JPG; do mcopy -o -i "$DISK" "$f" ::"$(basename "$f")" || exit 1; done
MACHINE=virt DISK="$DISK" SETTLE=120 ./test.sh 'pixels CAM.JPG' 'pixels GREY.JPG' 'pixels WIDE.JPG' 'pixels ODD.JPG' 'pixels BIG.JPG' 'pixels CUT.JPG' \
    'pixels PROG.JPG' 'pixels NOISE.JPG' 'pixels LONG.JPG' 'pixels NONE.JPG' 'pixels HOSTKEY.BIN' 'pixels' 'pixels A B' | tr -d '\r' > $D/console.txt
# where a colour is (docs/pixels.md, "Where a colour is"): the lines are tests/pixels.py's, typed as they are
"$PYTHON" tests/pixels.py lines > $D/lines.txt
set --
while IFS= read -r l; do set -- "$@" "$l"; done < $D/lines.txt
MACHINE=virt DISK="$DISK" SETTLE=120 ./test.sh "$@" 'heap' 'echo and the kernel went on' | tr -d '\r' >> $D/console.txt
XHCI=1 USBDEV='-device usb-kbd' MACHINE=virt ./test.sh pci usb 'usb cam 5 pixels' 'usb cam 5 5 pixels' 'usb cam 5 pixels 2' 'usb cam 5 pixels spot 60 235 140 235 10 90 200' 'usb cam 5 pixels spot 60 235 140' 'usb cam 5 pixels spot' 'echo done' | tr -d '\r' >> $D/console.txt
"$PYTHON" tests/pixels.py judge $D $D/console.txt
