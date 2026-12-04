#!/bin/sh
# A new card for a board (docs/pi4.md): the kernel, what the firmware reads, and the board's closed files, copied to the
# card's FAT volume as it is mounted on this computer. The Pi's own boot firmware (start4.elf and the rest, docs/pi4.md
# step 2) must already be there: this script does not fetch it.
#   board/card.sh <board> <the mounted volume>      boards: pi4       e.g.  board/card.sh pi4 /Volumes/bootfs
# FIRMWARE=no leaves the closed files out (board/firmware.sh: a Wi-Fi chip's firmware, fetched and checked by SHA-256);
# the board then runs with no Wi-Fi, and says which file it misses when asked to join.
set -eu
[ $# -eq 2 ] || { echo "usage: board/card.sh <board> <the mounted volume>   (boards: pi4)" >&2; exit 2; }
board=$1; vol=$2; here=$(cd "$(dirname "$0")/.." && pwd)
case "$board" in pi4) ;; *) echo "card.sh: the board '$board' is not one this script knows (boards: pi4)" >&2; exit 2 ;; esac
[ -d "$vol" ] || { echo "card.sh: $vol is not a mounted volume" >&2; exit 1; }
[ -f "$here/build/kernel8.img" ] || { echo "card.sh: no build/kernel8.img (run ./build.sh first)" >&2; exit 1; }
[ -f "$vol/start4.elf" ] || { echo "card.sh: $vol has no start4.elf: put the Pi's boot firmware on the card first (docs/pi4.md, step 2)" >&2; exit 1; }
cp "$here/build/kernel8.img" "$vol/kernel8.img"
cp "$here/board/config.txt" "$vol/config.txt"
echo "kernel8.img and config.txt copied"
if [ "${FIRMWARE:-yes}" = no ]; then
    echo "the closed files were left out (FIRMWARE=no): no Wi-Fi on this card"
else
    sh "$here/board/firmware.sh" "$board" "$vol"
fi
