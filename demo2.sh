#!/bin/sh
# Demonstration 2 (#120, docs/demo-approve.md), in QEMU's virt machine, judged: approve the manifest, not the code.
#   ./demo2.sh <disk image> <owner key> <agent key>
# The image is written to; it must be an empty FAT volume, and `mcopy` must be here. The kernel must have been built
# with AUTHORIZED=<owner key>.pub. CANCHO and TOOLS are as for approve.sh: the tool is cancho-tools' `peek`, built as
# a program file on this machine (the board builds no program file: docs/demo-approve.md, 3.3).
#
# An agent's key, `builder`, lent `write:PROGRAMS read:WORK`, puts a tool and its row in PROGRAMS. It does not run
# until an owner's key has said yes to what its row lends. The agent then puts a second one, whose row has a
# connection out as well: it does not run, `approve` shows the one thing that was added, no yes is given, the two
# files are put back by `undo`, and the tool that was approved runs again.
# Judged by what the sessions printed, and by what they cannot fake: the files mtools reads from the card, the
# record read by tests/checklog.py, the frames QEMU kept, and another system's checker. Exit 0 if all of it held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3
: "${CANCHO:?demo2.sh: CANCHO is the compiler}" "${TOOLS:?demo2.sh: TOOLS is cancho-tools}"
D=build/demo2
rm -rf $D; mkdir -p $D/v1 $D/v2 $D/back
"$CANCHO" build "$TOOLS/tools/peek/peek.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/peek/built.cho" --std --target aarch64-none-elf --program --emit obj -o $D/peek.o || exit 1
ld.lld -T board/program.ld $D/peek.o -o $D/v1/SHOW.ELF || exit 1
"$CANCHO" authority "$TOOLS/tools/peek/peek.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/peek/built.cho" --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' \
    | sed -e 's/^fs_read ""$/fs_read "WORK"/' > $D/v1/SHOW.ROW
grep -q '^fs_read "WORK"$' $D/v1/SHOW.ROW || { echo "demo2.sh: no row could be made for the tool" >&2; exit 1; }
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
akey=$(awk '{print $2}' "$AGENT.pub")
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device -object filter-dump,id=f0,netdev=n0,file=$D/frames.pcap \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > $D/console.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 3
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
n=0
as() { key=$1; shift; n=$((n + 1)); echo "\$ $n $*"; ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1 | tr -d '\r'; }
put() { n=$((n + 1)); echo "\$ $n put $3"; sh board/put.sh -i "$1" $opts cancho@127.0.0.1 "$2" "$3" 2>&1 | tr -d '\r'; }
say 'write --create --stdin KEYS.TXT'; say "agent builder ssh-ed25519 $akey write:PROGRAMS read:WORK the builder"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
{
    as "$AGENT" who                                          # 1
    put "$AGENT" $D/v1/SHOW.ELF PROGRAMS/SHOW.ELF            # 2 the tool
    put "$AGENT" $D/v1/SHOW.ROW PROGRAMS/SHOW.ROW            # 3 and its row
    put "$AGENT" $D/v1/SHOW.ROW KEYS.TXT                     # 4 not where it was not lent: a name the kernel keeps
    put "$AGENT" $D/v1/SHOW.ROW WORK/SHOW.ROW                # 5 nor where it may only read
    as "$AGENT" 'SHOW.ELF WORK/NOTE.TXT'                     # 6 it does not run: nobody has said yes
    as "$AGENT" 'approve SHOW.ELF'                           # 7 and the agent is not the one who says it
    as "$OWNER" 'approve SHOW.ELF'                           # 8 what it wants
    as "$OWNER" "approve SHOW.ELF $(digits v1)"              # 9 the yes
    as "$AGENT" 'SHOW.ELF WORK/NOTE.TXT'                     # 10 it runs
    put "$AGENT" $D/v2/SHOW.ELF PROGRAMS/SHOW.ELF            # 11 a second tool over it
    put "$AGENT" $D/v2/SHOW.ROW PROGRAMS/SHOW.ROW            # 12 whose row asks for a connection
    as "$AGENT" 'SHOW.ELF WORK/NOTE.TXT'                     # 13 it does not run
    as "$OWNER" 'approve SHOW.ELF'                           # 14 the difference, and no yes is given
    as "$OWNER" 'cat LOG.TXT'                                # 15
} > $D/session.txt 2>&1
# the two lines of the record that put the second tool there: the last put of each name
line() { awk -v want="$1" '$5 == "put" && $6 == want { l = $1 } END { print l }' $D/log-before.txt; }
sed -n '/^\$ 15 /,$p' $D/session.txt | sed -e 1d -e 's/^ *[0-9]*\t//' > $D/log-before.txt
ELFLINE=$(line PROGRAMS/SHOW.ELF); ROWLINE=$(line PROGRAMS/SHOW.ROW)
{
    as "$OWNER" "undo ${ROWLINE:-0}"                         # 16 the change is put back: the row
    as "$OWNER" "undo ${ELFLINE:-0}"                         # 17 and the file
    as "$AGENT" 'SHOW.ELF WORK/NOTE.TXT'                     # 18 the tool that was approved runs again
    as "$OWNER" 'approve'                                    # 19
} >> $D/session.txt 2>&1
exec 3>&-
kill $QEMU 2> /dev/null; wait $QEMU 2> /dev/null
rm -f build/uart.in
cat $D/session.txt | cut -c1-240

ok=0
check() { if [ "$2" = 0 ]; then echo "ok    $1"; else echo "FAIL  $1"; ok=1; fi; }
has() { sed -n "/^\\$ $1 /,/^\\$ $(($1 + 1)) /p" $D/session.txt | grep -q "$2"; }
has 1 "^builder, an agent's key (key:[0-9a-f]\{16\})$"; check "the agent's key is builder, by its line's name" $?
has 2 '^kept: ' && has 3 '^kept: '; check "an agent's key puts a program file and its row in PROGRAMS, which its line lends it" $?
has 4 "^this key is an agent's" && has 5 "^this key is an agent's"; check "and puts nothing where it was not lent: KEYS.TXT, and a directory it may only read" $?
has 6 '"rule":"loaded.not-approved"'; check "the tool does not run before anyone has said yes, and is told why" $?
has 7 "^this key is not lent the yes"; check "the agent that brought it is not the one who says yes" $?
has 8 '^wants: to read files under WORK$' && has 8 "with its row: $(digits v1)$"; check "approve says what it wants in one line, and the digits another system makes" $?
has 9 "^approved: SHOW.ELF $(digits v1)$"; check "an owner's key says yes" $?
has 10 '"ok":true,"command":"peek"' && has 10 'the pump is to be checked on Friday'; check "it runs, and reads under WORK" $?
has 11 'what was there is OLD/' && has 12 'what was there is OLD/'; check "the agent puts a second tool over it; what was there is kept" $?
has 13 '"rule":"loaded.not-approved"'; check "the second tool does not run" $?
has 14 '^adds:  a connection to 10.0.0.1:9$' && [ "$(sed -n '/^\$ 14 /,/^\$ 15 /p' $D/session.txt | grep -c '^adds:\|^drops:')" = 1 ]; check "approve shows the one thing that was added, and nothing else" $?
[ -n "$ELFLINE" ] && [ -n "$ROWLINE" ]; check "the record has the two lines that put the second tool there, under the agent's key" $?
has 18 '"ok":true,"command":"peek"' && has 18 'the pump is to be checked on Friday'; check "with both put back, the tool that was approved runs again" $?
[ "$(sed -n '/^\$ 19 /,$p' $D/session.txt | grep -c ' SHOW.ELF ')" = 1 ] && sed -n '/^\$ 19 /,$p' $D/session.txt | grep -q ' SHOW.ELF read:/WORK$'; check "one yes is kept, to reading under WORK, and none to a connection" $?
# what the sessions cannot fake (the record's judged copy has another name than LOG.TXT in any case of letters: on a
# file system that does not tell them apart, one would be written over the other)
mcopy -o -i "$DISK" ::PROGRAMS/SHOW.ELF $D/back/SHOW.ELF 2> /dev/null && mcopy -o -i "$DISK" ::PROGRAMS/SHOW.ROW $D/back/SHOW.ROW 2> /dev/null
[ "$(sum $D/back/SHOW.ELF)" = "$(sum $D/v1/SHOW.ELF)" ] && [ "$(sum $D/back/SHOW.ROW)" = "$(sum $D/v1/SHOW.ROW)" ]; check "read by mtools, the card's tool and row are the first ones, byte for byte" $?
mcopy -o -i "$DISK" ::LOG.TXT $D/LOG.TXT 2> /dev/null && python3 tests/checklog.py $D/LOG.TXT > $D/judged.txt 2>&1 && grep -q "^[1-9][0-9]* lines, 0 that do not follow" $D/judged.txt; check "the record's chain is whole (tests/checklog.py)" $?
[ "$(grep -c ' key:[0-9a-f]* agent put PROGRAMS/SHOW\.' $D/LOG.TXT)" = 4 ]; check "and names the agent's key for its four puts" $?
python3 -I -c "
import sys
d = open(sys.argv[1], 'rb').read()
# a SYN from the board (10.0.0.2) to port 9 of 10.0.0.1: destination address, then the ports, in a TCP segment
sys.exit(1 if bytes([10, 0, 0, 2, 10, 0, 0, 1]) in d and any(d[i + 22:i + 24] == b'\x00\x09' for i in range(len(d) - 24) if d[i:i + 8] == bytes([10, 0, 0, 2, 10, 0, 0, 1])) else 0)" $D/frames.pcap; check "the frames QEMU kept hold no connection to port 9" $?
if command -v fsck.fat > /dev/null 2>&1; then fsck.fat -n "$DISK" > $D/fsck.txt 2>&1; else fsck_msdos -n "$DISK" > $D/fsck.txt 2>&1; fi; check "another system's checker finds nothing wrong with the disk" $?
exit $ok
