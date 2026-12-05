#!/bin/sh
# Demonstration 2 with no person in it (docs/lending.md, section 5), in QEMU's virt machine, judged.
#   ./demo2-agents.sh <disk image> <owner key> <builder's key> <checker's key> <third key>
# The image is written to; it must be an empty FAT volume, and `mcopy` must be here. The kernel must have been built
# with AUTHORIZED=<owner key>.pub. CANCHO and TOOLS are as for demo2.sh.
#
# `builder`, lent `write:PROGRAMS read:WORK`, puts a tool and its row. It cannot say yes to it. `checker`, lent
# `answer:approve:PROGRAMS/* read:WORK`, says yes, and the tool runs. Then builder puts a second tool whose row also
# asks for a connection out: checker's yes to it is refused, because checker holds no connection to lend. `wide`,
# lent the yes and everything the second row asks for but also `write:PROGRAMS`, is refused too: a key that could
# bring a program does not approve one. The owner's key only reads the record at the end. Exit 0 if all of it held.
#   REC=<file.cast> ./demo2-agents.sh ...   the same, at a person's pace, recorded by asciinema (docs/demo/approve.py)
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; CHECKER=$4; WIDE=$5
: "${CANCHO:?demo2-agents.sh: CANCHO is the compiler}" "${TOOLS:?demo2-agents.sh: TOOLS is cancho-tools}"
D=build/demo2a
rm -rf $D; mkdir -p $D/v1 $D/v2 $D/back
"$CANCHO" build "$TOOLS/tools/peek/peek.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/peek/built.cho" --std --target aarch64-none-elf --program --emit obj -o $D/peek.o || exit 1
ld.lld -T board/program.ld $D/peek.o -o $D/v1/SHOW.ELF || exit 1
"$CANCHO" authority "$TOOLS/tools/peek/peek.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/peek/built.cho" --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' \
    | sed -e 's/^fs_read ""$/fs_read "WORK"/' > $D/v1/SHOW.ROW
grep -q '^fs_read "WORK"$' $D/v1/SHOW.ROW || { echo "demo2-agents.sh: no row could be made for the tool" >&2; exit 1; }
# the second tool: another file (one byte of its header, which means nothing), and a row that asks for a connection
python3 -I -c "
import sys
b = bytearray(open(sys.argv[1] + '/v1/SHOW.ELF', 'rb').read()); b[15] ^= 1
open(sys.argv[1] + '/v2/SHOW.ELF', 'wb').write(b)" $D
{ cat $D/v1/SHOW.ROW; printf 'net_out "10.0.0.1:9"\n'; } > $D/v2/SHOW.ROW
printf 'Meeting notes, 5 December.\n- the pump is to be checked on Friday\n' > $D/note.txt
mmd -i "$DISK" ::PROGRAMS ::WORK 2> /dev/null
mcopy -o -i "$DISK" $D/note.txt ::WORK/NOTE.TXT || exit 1
sum() { python3 -I -c "import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], 'rb').read()).hexdigest())" "$1"; }
digits() { python3 -I tests/approval.py $D/$1/SHOW.ELF $D/$1/SHOW.ROW | cut -c1-16; }
key() { awk '{print $2}' "$1.pub"; }
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > $D/console.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 3
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
say 'write --create --stdin KEYS.TXT'
say "agent builder ssh-ed25519 $(key "$AGENT") write:PROGRAMS read:WORK brings tools"
say "agent checker ssh-ed25519 $(key "$CHECKER") answer:approve:PROGRAMS/* read:WORK says yes to tools"
say "agent wide ssh-ed25519 $(key "$WIDE") answer:approve:PROGRAMS/* write:PROGRAMS read:WORK net:10.0.0.1:9 could bring them too"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
# the session is docs/demo/approve.py, the script the recording is made from; its sixteen commands are numbered here
CMD="python3 docs/demo/approve.py --tools $D --digits $(digits v1) $(digits v2) --key builder=$AGENT --key checker=$CHECKER --key wide=$WIDE --key owner=$OWNER"
if [ -n "${REC:-}" ]; then
    # the recording: the same script at the pace of a person, kept by asciinema, and judged like any other run
    asciinema rec --overwrite --cols 100 --rows 34 -c "$CMD -- $opts cancho@127.0.0.1 | tee $D/session.raw" "$REC" > /dev/null
else
    sh -c "$CMD --fast -- $opts cancho@127.0.0.1" > $D/session.raw
fi
# (the colours the recording has are taken out first: what is judged is the text)
tr -d '\r' < $D/session.raw | sed -e "s/$(printf '\033')\[[0-9;?]*[A-Za-z]//g" | awk '/^\$ /{n++; sub(/^\$ /, "$ " n " ")} {print}' > $D/session.txt
exec 3>&-
kill $QEMU 2> /dev/null; wait $QEMU 2> /dev/null
rm -f build/uart.in
cat $D/session.txt | cut -c1-240

ok=0
check() { if [ "$2" = 0 ]; then echo "ok    $1"; else echo "FAIL  $1"; ok=1; fi; }
has() { sed -n "/^\\$ $1 /,/^\\$ $(($1 + 1)) /p" $D/session.txt | grep -q "$2"; }
has 1 '^kept: ' && has 2 '^kept: '; check "builder puts a tool and its row in PROGRAMS" $?
has 3 "^this key is not lent the yes"; check "builder cannot say yes to what it brought" $?
has 4 '"rule":"loaded.not-approved"'; check "the tool does not run before anyone has said yes" $?
has 5 '^wants: to read files under WORK$'; check "checker is shown what it wants" $?
has 6 "^approved: SHOW.ELF $(digits v1)$"; check "checker, another agent, says yes" $?
has 7 '"ok":true,"command":"peek"' && has 7 'the pump is to be checked on Friday'; check "and the tool runs" $?
has 10 '^adds:  a connection to 10.0.0.1:9$'; check "checker is shown the connection the second row adds" $?
has 11 "^its row wants what this key does not hold" && has 11 'a connection to 10.0.0.1:9'; check "checker's yes to it is refused: it holds no connection to lend" $?
has 12 "^this key may write that program or its row"; check "a key that could bring a program does not approve one" $?
has 13 "^an agent does not take a yes back"; check "an agent does not take a yes back" $?
has 14 '"rule":"loaded.not-approved"'; check "the second tool does not run" $?
[ "$(sed -n '/^\$ 15 /,/^\$ 16 /p' $D/session.txt | grep -c ' SHOW.ELF ')" = 1 ] && sed -n '/^\$ 15 /,/^\$ 16 /p' $D/session.txt | grep -q ' SHOW.ELF read:/WORK$'; check "one yes is kept, to reading under WORK" $?
mcopy -o -i "$DISK" ::LOG.TXT $D/LOG.TXT 2> /dev/null && python3 tests/checklog.py $D/LOG.TXT > $D/judged.txt 2>&1 && grep -q "^[1-9][0-9]* lines, 0 that do not follow" $D/judged.txt; check "the record's chain is whole (tests/checklog.py)" $?
[ "$(grep -c ' key:[0-9a-f]* agent approve SHOW.ELF ' $D/LOG.TXT)" = 1 ]; check "the record has one yes, under an agent's key" $?
if command -v fsck.fat > /dev/null 2>&1; then fsck.fat -n "$DISK" > $D/fsck.txt 2>&1; else fsck_msdos -n "$DISK" > $D/fsck.txt 2>&1; fi; check "another system's checker finds nothing wrong with the disk" $?
exit $ok
