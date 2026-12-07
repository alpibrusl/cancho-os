#!/bin/sh
# What a key may do, not only where (docs/lending.md, section 3), in QEMU's virt machine.
#   ./effects.sh <disk image> <owner key> <first agent's key> <second agent's key>
# The image is written to. The kernel must have been built with AUTHORIZED=<owner key>.pub.
# KEYS.TXT has two agents. `adder` reads WORK and may make files under WORK/OUT: it makes one, and is refused when it
# writes over it, changes it, renames it, or makes one anywhere else. `editor` reads WORK, may write over
# WORK/PLAN.TXT and may list DOCS: it changes that one file, and is refused when it makes a file, changes another,
# or reads a file of the directory it may only list. The owner then reads what the disk holds. Exit 0 if all held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; ADDER=$3; EDITOR=$4
akey=$(awk '{print $2}' "$ADDER.pub")
ekey=$(awk '{print $2}' "$EDITOR.pub")
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
start() {
    rm -f build/uart.in
    mkfifo build/uart.in
    qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
        -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
        -device virtio-net-device,netdev=n0 -device virtio-rng-device \
        -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
        -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$1" 2>&1 &
    QEMU=$!
    exec 3> build/uart.in
    sleep 2
}
stop() {
    exec 3>&-
    kill $QEMU 2>/dev/null
    wait $QEMU 2>/dev/null
    rm -f build/uart.in
}
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; echo "\$ ssh ($(basename "$key")) $*"; ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1 | tr -d '\r' | sed 's/^/    /'; }
sent() { key=$1; text=$2; shift 2; echo "\$ ssh ($(basename "$key")) $*"; printf '%s\n' "$text" | ssh -i "$key" $opts cancho@127.0.0.1 "$@" 2>&1 | tr -d '\r' | sed 's/^/    /'; }

mkdir -p build
start build/effects1.out
for d in DOCS WORK WORK/OUT; do say "mkdir $d"; done
say 'write --create --stdin DOCS/README.TXT'; say 'listed and not read'; printf '\004' >&3; sleep 1
say 'write --create --stdin WORK/PLAN.TXT'; say 'the plan'; printf '\004' >&3; sleep 1
say 'write --create --stdin WORK/OTHER.TXT'; say 'beside the plan'; printf '\004' >&3; sleep 1
say 'write --create --stdin KEYS.TXT'
say "agent adder ssh-ed25519 $akey read:WORK create:WORK/OUT/* makes and changes nothing"
say "agent editor ssh-ed25519 $ekey read:WORK replace:WORK/PLAN.TXT list:DOCS one file"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
{
    sent "$ADDER" 'made by adder' 'write --create --stdin WORK/OUT/A.TXT'
    as "$ADDER" 'peek WORK/OUT/A.TXT'
} > build/effects-add.out
{
    sent "$ADDER" 'written over' "write --if-sha256 $(printf 'made by adder\n' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1) --stdin WORK/OUT/A.TXT"
    as "$ADDER" 'replace --old adder --new ADDER WORK/OUT/A.TXT'
    as "$ADDER" 'move WORK/OUT/A.TXT B.TXT'
    sent "$ADDER" 'x' 'write --create --stdin WORK/NEW.TXT'
    as "$ADDER" 'replace --old plan --new PLAN WORK/PLAN.TXT'
    as "$ADDER" 'list DOCS'
} > build/effects-add-no.out
{
    as "$EDITOR" 'replace --old plan --new PLAN WORK/PLAN.TXT'
    as "$EDITOR" 'list DOCS'
} > build/effects-edit.out
{
    sent "$EDITOR" 'x' 'write --create --stdin WORK/NEW2.TXT'
    sent "$EDITOR" 'x' 'write --create --stdin WORK/OUT/E.TXT'
    as "$EDITOR" 'replace --old beside --new BESIDE WORK/OTHER.TXT'
    as "$EDITOR" 'move WORK/PLAN.TXT PLAN2.TXT'
    as "$EDITOR" 'peek DOCS/README.TXT'
    as "$EDITOR" 'list .'
} > build/effects-edit-no.out
{
    as "$OWNER" 'list WORK'
    as "$OWNER" 'list WORK/OUT'
    as "$OWNER" 'peek WORK/PLAN.TXT'
    as "$OWNER" 'peek WORK/OUT/A.TXT'
    as "$OWNER" 'peek WORK/OTHER.TXT'
    as "$OWNER" 'cat LOG.TXT'
} > build/effects-owner.out
stop
cat build/effects-add.out build/effects-add-no.out build/effects-edit.out build/effects-edit-no.out build/effects-owner.out | cut -c1-240
ok=0
# adder: one file made and read back; then six things refused, none done
[ "$(grep -c '"ok":true' build/effects-add.out)" = 2 ] || ok=1
grep -q '"path":"WORK/OUT/A.TXT","changed":true,"created":true' build/effects-add.out || ok=1
[ "$(grep -c '^\$ ssh' build/effects-add-no.out)" = 6 ] || ok=1
[ "$(grep -c '"ok":false' build/effects-add-no.out)" = 6 ] || ok=1
[ "$(grep -c 'io.permission-denied' build/effects-add-no.out)" = 6 ] || ok=1
[ "$(grep -c '"ok":true\|"type":"entry"' build/effects-add-no.out)" = 0 ] || ok=1
# editor: one file changed and a directory listed; then six things refused, none done
grep -q '"path":"WORK/PLAN.TXT","changed":true,"replacements":1' build/effects-edit.out || ok=1
grep -q '"type":"entry","path":"DOCS/README.TXT"' build/effects-edit.out || ok=1
[ "$(grep -c '"ok":false' build/effects-edit.out)" = 0 ] || ok=1
[ "$(grep -c '^\$ ssh' build/effects-edit-no.out)" = 6 ] || ok=1
[ "$(grep -c '"ok":false' build/effects-edit-no.out)" = 6 ] || ok=1
[ "$(grep -c 'io.permission-denied' build/effects-edit-no.out)" = 6 ] || ok=1
[ "$(grep -c '"ok":true\|"type":"entry"' build/effects-edit-no.out)" = 0 ] || ok=1
grep -q 'listed and not read' build/effects-edit-no.out && ok=1
# what the disk holds, read with the owner's key: the two changes that were granted and no other
[ "$(grep -c '"type":"entry"' build/effects-owner.out)" = 4 ] || ok=1
grep -q '"text":"the PLAN"' build/effects-owner.out || ok=1
grep -q '"text":"made by adder"' build/effects-owner.out || ok=1
grep -q '"text":"beside the plan"' build/effects-owner.out || ok=1
# the record: one change by each agent's key, and what each was refused said to be refused
[ "$(grep ' key:[0-9a-f]* agent ' build/effects-owner.out | grep -vc ' agent refused-')" = 2 ] || ok=1
for t in 'refused-write WORK/OUT/A.TXT' 'refused-write WORK/NEW.TXT' 'refused-write WORK/PLAN.TXT' 'refused-read DOCS' 'refused-write WORK/NEW2.TXT' 'refused-write WORK/OTHER.TXT' 'refused-read DOCS/README.TXT'; do
    grep -q " agent $t " build/effects-owner.out || { echo "the record has no line: $t"; ok=1; }
done
[ $ok = 0 ] && echo "effects: ok" || echo "effects: FAILED"
exit $ok
