#!/bin/sh
# board/pi5-two.sh CARD [--check] -- a Pi 5's card with both starts (docs/pi5-switch.md, 3.3), run under the Pi 5's
# Linux with no sudo: CARD is where the card's first partition is mounted.
#
#   config.txt   the normal start: Linux, its boot files copied from /boot/firmware, its root left on the NVMe drive
#   tryboot.txt  the start asked for once (`sudo reboot "0 tryboot"`, or `restart try` in cancho-os): cancho-os
#
# The first run moves the card's cancho-os config.txt to tryboot.txt. Later runs copy Linux's files again, which a
# Linux kernel update needs, and leave tryboot.txt. With --check nothing is written: it says whether the card's Linux
# kernel is the drive's.
set -eu
CARD=${1:?usage: board/pi5-two.sh CARD [--check]}
FW=/boot/firmware
[ -f "$CARD/kernel8.img" ] || { echo "$CARD has no kernel8.img: not a cancho-os card"; exit 1; }
[ -f "$FW/kernel_2712.img" ] || { echo "$FW has no kernel_2712.img: not a Pi 5's Linux"; exit 1; }

same() { [ -f "$2" ] && [ "$(sha256sum < "$1")" = "$(sha256sum < "$2")" ]; }

if [ "${2:-}" = --check ]; then
    if same "$FW/kernel_2712.img" "$CARD/kernel_2712.img" && same "$FW/initramfs_2712" "$CARD/initramfs_2712"; then
        echo "the card's Linux kernel is the drive's"
    else
        echo "the card's Linux kernel is not the drive's: run board/pi5-two.sh $CARD"
        exit 1
    fi
    exit 0
fi

# cancho-os's settings become tryboot.txt once; a config.txt that is already Linux's is not moved again
if [ ! -f "$CARD/tryboot.txt" ]; then
    grep -q '^kernel=kernel8.img' "$CARD/config.txt" || { echo "the card's config.txt is not cancho-os's: nothing changed"; exit 1; }
    cp "$CARD/config.txt" "$CARD/tryboot.txt"
    echo "tryboot.txt: cancho-os, from the card's config.txt"
fi
for f in kernel_2712.img initramfs_2712 bcm2712-rpi-5-b.dtb cmdline.txt config.txt; do
    cp "$FW/$f" "$CARD/$f.new"
    mv "$CARD/$f.new" "$CARD/$f"
done
mkdir -p "$CARD/overlays"
cp -r "$FW/overlays/." "$CARD/overlays/"
sync
echo "config.txt: Linux, $(uname -r) on this drive, its root by $(grep -o 'root=[^ ]*' "$CARD/cmdline.txt" | cut -c1-14)..."
"$0" "$CARD" --check
