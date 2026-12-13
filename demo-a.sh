#!/bin/sh
# Film A (docs/film-a.md), run on two QEMU kernels and judged: an agent changes the kernel, both boards build it, another
# agent says yes to the bytes, the board tries it and keeps it; then a bad one, from which it comes back by itself.
#   SNTP=<port> TOKEN_TOOL=<cancho-tools' token> CANCHO=<compiler> [MODEL="<port> <name>"] [BUILDS=no] \
#       ./demo-a.sh <P5 disk> <P4 disk> <owner key>
# The disks are written to: empty FAT32 volumes of 128 MB; `mcopy` and `jq` must be here. The kernel must have been built
# with AUTHORIZED=<owner key>.pub. SNTP names the port of a machine that says what time it is (tests/sntp.py <port> now:
# a clock that runs, since a board that restarts does not believe a time before its record's last line). With no
# MODEL the model is tests/model.py, a script that does what the note says. With BUILDS=no the boards build nothing: the
# image of the change is put on both cards too, and everything else is the same (two minutes, and not half an hour).
#
# It runs docs/demo/film-a.py, the program the film is made with, and then its --clean. The bad kernel's image is built here
# and not on the boards: a build there takes minutes, and the good one has shown it. What the film cannot say of itself
# is judged here, on the cards as mcopy reads them. QEMU starts its own kernel at every reset, where a board starts
# the card's KERNEL8.IMG. Exit 0 if all of it held.
# MODEL5='<https URL> <name>' with KEY5 and ROOTS5 gives A5 a hosted model, which does the same work order on its own board
# (not in CI: it asks a machine outside).
set -u
cd "$(dirname "$0")"
P5DISK=$1; P4DISK=$2; OWNER=$3
D=build/demo-a
rm -rf build/demo-a
mkdir -p $D/plans $D/tree
board/tree.sh $D/tree FILMA || exit 1
# the image is for this machine: RAM at 1 GB (the layouts differ in that line only)
sed 's/^boot boot\.S$/boot BOOT.S/' board/virt.layout > $D/tree/FILMA/BOARD/PI.LAYOUT
image() { (cd $D/tree && "$CANCHO" build $(cat FILMA/BUILD.ARG) > /dev/null) && mv $D/tree/FILMA/BUILD/KERNEL8.IMG "$1"; }
image $D/this.img || exit 1
cp $D/tree/FILMA/SRC/SHELL.CHO $D/shell.cho
python3 -I - $D/shell.cho $D/tree/FILMA/SRC/SHELL.CHO $D/plans/a4.json docs/demo/film-a.py <<'PY' || exit 1
import json, re, sys
text = open(sys.argv[1], newline="").read()
film = open(sys.argv[4]).read()
was, will = re.search(r'^WAS, WILL = "(.*)", "(.*)"$', film, re.M).groups()
good, bad = re.search(r"^GOOD_LINE = '(.*)'$", film, re.M).group(1), re.search(r"^BAD_LINE = '(.*)'$", film, re.M).group(1)
assert text.count(was) == 1 and text.count(good) == 1
open(sys.argv[2], "w", newline="").write(text.replace(good, bad))
# read_file gives whole lines, 3000 bytes at a time
calls, line, given = [["read_file", {"path": "FILMA/NOTE.TXT"}], ["read_file", {"path": "FILMA/SRC/SHELL.CHO"}]], 1, 0
for n, l in enumerate(text.splitlines(True), 1):
    if given + len(l) > 3000:
        calls.append(["read_file", {"path": "FILMA/SRC/SHELL.CHO", "from": n}])
        given = 0
    given += len(l)
calls.append(["write_file", {"path": "FILMA/SRC/SHELL.CHO", "content": text.replace(was, will), "replaces": "@sha"}])
json.dump([[c] for c in calls], open(sys.argv[3], "w"))
PY
image $D/bad.img || exit 1
python3 -I -c 'import json, sys; open(sys.argv[2], "w", newline="").write(json.load(open(sys.argv[1]))[-1][0][1]["content"])' $D/plans/a4.json $D/tree/FILMA/SRC/SHELL.CHO
image $D/good.img || exit 1
cp $D/shell.cho $D/tree/FILMA/SRC/SHELL.CHO
printf 'net up\nnet time 10.0.0.1 %s\nnet ssh on\n' "${SNTP:-12300}" > $D/boot.txt
for disk in "$P5DISK" "$P4DISK"; do
    mcopy -s -i "$disk" $D/tree/FILMA :: && mcopy -i "$disk" $D/bad.img ::FILMA/BUILD/BAD.IMG && mcopy -i "$disk" $D/boot.txt ::BOOT.TXT || exit 1
done
good=
if [ "${BUILDS:-yes}" = no ]; then
    for disk in "$P5DISK" "$P4DISK"; do mcopy -i "$disk" $D/good.img ::FILMA/BUILD/GOOD.IMG || exit 1; done
    good="--good FILMA/BUILD/GOOD.IMG"
fi
mcopy -i "$P4DISK" $D/this.img ::KERNEL8.IMG || exit 1
if [ -n "${MODEL5:-}" ]; then
    # a hosted model has a name, and `net dhcp` is who answers names
    printf 'net up\nnet dhcp\nnet time 10.0.0.1 %s\nnet ssh on\n' "${SNTP:-12300}" > $D/boot5.txt
    mcopy -o -i "$P5DISK" $D/boot5.txt ::BOOT.TXT || exit 1
fi
# what a card holds: its boot files' bytes, and the name of every file of the tree
files() {
    for f in BOOT.TXT KERNEL8.IMG FILMA/SRC/SHELL.CHO; do echo "$f $(mcopy -n -i "$1" "::$f" - 2>/dev/null | cksum)"; done
    mdir -b -/ -i "$1" ::FILMA 2>/dev/null | tr -d '\r' | grep -v '/$' | sort
}
files "$P5DISK" > $D/p5-before.txt
files "$P4DISK" > $D/p4-before.txt
SERVER=
if [ -n "${MODEL:-}" ]; then
    set -- --model "10.0.0.1 $MODEL"
else
    set -- --model "10.0.0.1 12400 plan-a4"
    python3 tests/model.py 12400 $D/asked.log /dev/null $D/plans > $D/server.log 2>&1 &
    SERVER=$!
fi
[ -n "${MODEL5:-}" ] && set -- "$@" --model5 "$MODEL5" --key5 "$KEY5" --roots5 "$ROOTS5"
# start <name> <disk> <ssh port>
start() {
    mkfifo "$D/$1.in"
    qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
        -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,dns=10.0.0.3,dhcpstart=10.0.0.2,hostfwd=tcp:127.0.0.1:$3-10.0.0.2:22 \
        -device virtio-net-device,netdev=n0 -device virtio-rng-device \
        -drive file="$2",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
        -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < "$D/$1.in" > "$D/$1.console" 2>&1 &
    echo $! > "$D/$1.pid"
}
start p5 "$P5DISK" 5522
start p4 "$P4DISK" 5523
exec 4> $D/p5.in 5> $D/p4.in
sleep 8
set -- python3 docs/demo/film-a.py --dir $D/film --owner "$OWNER" --token "$TOKEN_TOOL" --cancho "$CANCHO" --tree $D/tree \
    --time "10.0.0.1 ${SNTP:-12300}" --pi5 cancho@127.0.0.1:5522 --pi4 cancho@127.0.0.1:5523 --bad FILMA/BUILD/BAD.IMG $good "$@"
# the cleaning as a run of its own, as it would be after a film that was cut short
"$@" --setup --fast > $D/session.raw 2>&1
s=$?
mcopy -n -i "$P4DISK" ::KERNEL8.IMG $D/kept.img 2> /dev/null
"$@" --clean --fast >> $D/session.raw 2>&1
c=$?
exec 4>&- 5>&-
kill "$(cat $D/p5.pid)" "$(cat $D/p4.pid)" 2>/dev/null
[ -n "$SERVER" ] && kill "$SERVER" 2>/dev/null
wait 2>/dev/null
tr -d '\r' < $D/session.raw
ok=0
held() { if [ "$2" = 0 ]; then echo "ok    $1"; else echo "FAILS $1"; ok=1; fi; }
held "the film: every claim it makes" $s
held "its cleaning" $c
cmp $D/kept.img $D/good.img
held "the KERNEL8.IMG the board kept, read by mcopy, is this machine's build of the changed source, byte for byte" $?
grep -q 'back on the kept kernel' $D/p4.console
held "the Pi 4's console said that the kept kernel was back" $?
files "$P5DISK" > $D/p5-after.txt
files "$P4DISK" > $D/p4-after.txt
diff $D/p5-before.txt $D/p5-after.txt
held "the Pi 5's card, read by mcopy: BOOT.TXT, the source and every name of the tree are as before the film" $?
diff $D/p4-before.txt $D/p4-after.txt
held "the Pi 4's card, the same, and its KERNEL8.IMG" $?
mcopy -n -i "$P4DISK" ::LOG.TXT $D/p4-log.txt && python3 -I tests/checklog.py $D/p4-log.txt > $D/p4-log.check 2>&1
held "the Pi 4's record: each line follows the one before, through every restart" $?
exit $ok
