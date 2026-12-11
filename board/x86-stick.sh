#!/bin/sh
# board/x86-stick.sh VOLUME -- build/BOOTX64.EFI put on a FAT stick the owner has mounted at VOLUME (docs/x86.md 5),
# as EFI/BOOT/BOOTX64.EFI, the name UEFI starts from a removable disk. It formats nothing and writes nothing else.
set -eu
cd "$(dirname "$0")/.."
[ $# -eq 1 ] || { echo "usage: board/x86-stick.sh VOLUME   (a mounted FAT volume, as /Volumes/CANCHO)" >&2; exit 2; }
vol=$1
[ -d "$vol" ] || { echo "x86-stick: $vol is not a mounted volume" >&2; exit 1; }
[ -f build/BOOTX64.EFI ] || { echo "x86-stick: no build/BOOTX64.EFI; board/x86/build.sh makes it" >&2; exit 1; }
case $(uname) in
    Darwin) fs=$(diskutil info "$vol" 2>/dev/null | awk -F: '/Type \(Bundle\)/ { gsub(/ /, "", $2); print $2 }') ;;
    *) fs=$(findmnt -n -o FSTYPE --target "$vol" 2>/dev/null || true) ;;
esac
case $fs in
    msdos|vfat|fat|fat32) ;;
    *) echo "x86-stick: $vol is not FAT (it is '$fs'); UEFI starts only from FAT" >&2; exit 1 ;;
esac
want=$(shasum -a 256 build/BOOTX64.EFI | cut -d' ' -f1)
mkdir -p "$vol/EFI/BOOT"
cp build/BOOTX64.EFI "$vol/EFI/BOOT/BOOTX64.EFI"
sync
got=$(shasum -a 256 "$vol/EFI/BOOT/BOOTX64.EFI" | cut -d' ' -f1)
[ "$got" = "$want" ] || { echo "x86-stick: the copy on the stick differs ($got, not $want)" >&2; exit 1; }
echo "x86-stick: $vol/EFI/BOOT/BOOTX64.EFI, SHA-256 $got"
