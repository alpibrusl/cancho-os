#!/bin/sh
# A program file that listens (docs/db.md, section 6, slices 1 and 2), in QEMU's virt machine.
#   ./listen.sh <ssh key>      CANCHO as for build.sh; the kernel built with AUTHORIZED=<ssh key>.pub
# tests/loaded/listen.cho is built `--program` as LISTEN.ELF, and its row is what `cancho authority` says of it:
# `net_in "7000"` beside `poll` and `conn_*`. NOPORT is the same file with that row less its port; BARE, the same file
# with no row. AGAIN (tests/loaded/again.cho) is the echo in the engine's shape: its listener and connections made not to
# wait (operation 36), each taken and read until "not yet", and each one's other end said (operation 35). tests/listen.py
# boots the kernel on a disk of the four, approves LISTEN and AGAIN at the console, and judges from this machine with its
# own TCP. Exit 0 if all of it held.
set -u
cd "$(dirname "$0")"
KEY=$1
CANCHO=${CANCHO:-cancho}
D=build/listen
rm -rf $D; mkdir -p $D
"$CANCHO" build tests/loaded/listen.cho --std --target aarch64-none-elf --program --emit obj -o $D/listen.o || exit 1
ld.lld -T board/program.ld $D/listen.o -o $D/LISTEN.ELF || exit 1
"$CANCHO" authority tests/loaded/listen.cho --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/LISTEN.ROW
grep -qx 'net_in "7000"' $D/LISTEN.ROW || { echo "listen.sh: the row does not name port 7000:" >&2; cat $D/LISTEN.ROW >&2; exit 1; }
"$CANCHO" build tests/loaded/again.cho --std --target aarch64-none-elf --program --emit obj -o $D/again.o || exit 1
ld.lld -T board/program.ld $D/again.o -o $D/AGAIN.ELF || exit 1
"$CANCHO" authority tests/loaded/again.cho --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/AGAIN.ROW
cp $D/LISTEN.ELF $D/NOPORT.ELF; grep -v '^net_in ' $D/LISTEN.ROW > $D/NOPORT.ROW
cp $D/LISTEN.ELF $D/BARE.ELF
mkfs.fat -F 16 -C $D/disk.img 16384 > /dev/null || exit 1
mcopy -i $D/disk.img $D/LISTEN.ELF $D/LISTEN.ROW $D/NOPORT.ELF $D/NOPORT.ROW $D/BARE.ELF $D/AGAIN.ELF $D/AGAIN.ROW :: || exit 1
python3 tests/listen.py "$KEY" $D/disk.img
