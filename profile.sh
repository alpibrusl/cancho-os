#!/bin/sh
# A signed profile (docs/distribution.md), from the publisher to a board, in QEMU's virt machine.
#   CANCHO=path SSH=path ./profile.sh <disk image>
# The image is written to; it must be an empty FAT volume, and `mcopy` and `ssh-keygen` must be here. A key is made for
# the test as the publisher's, and another as the owner's. A profile of this kernel, a file, a program and a firmware
# file is signed with `ssh-keygen -Y sign`, and card/card.cho writes a card's files from it, refusing each damage first;
# the card is started, and `profile` asked; then it is damaged and asked again. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1
CANCHO=${CANCHO:-cancho}
SSH=${SSH:-../cancho-ssh}
D=build/profile
rm -rf $D; mkdir -p $D/pub $D/fw $D/other
h() { (sha256sum "$1" 2> /dev/null || shasum -a 256 "$1") | cut -c1-64; }
bad=0
say() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAILS $2"; bad=1; fi; }

"$CANCHO" build card/card.cho src/keys.cho src/clock.cho src/profiles.cho src/sshsig.cho "$SSH/src/sha256.cho" --std -o $D/card > $D/build.txt 2>&1 || { cat $D/build.txt; exit 1; }
ssh-keygen -q -t ed25519 -N "" -C "a test publisher" -f $D/publisher
ssh-keygen -q -t ed25519 -N "" -C "another key" -f $D/stranger
ssh-keygen -q -t ed25519 -N "" -C "the owner" -f $D/owner

# what the publisher carries, and a firmware file it names and does not
cp build/kernel8.img $D/pub/KERNEL8.IMG
cp board/config.txt $D/pub/CONFIG.TXT
printf 'not a program a board can run, only bytes a profile names\n' > $D/pub/TOOL.ELF
printf 'args null\nio_write null\n' > $D/pub/TOOL.ROW
printf 'firmware that is not ours to publish\n' > $D/fw/CHIP.BIN
{
    echo "profile test 1"
    echo "kernel KERNEL8.IMG $(h $D/pub/KERNEL8.IMG)"
    echo "file CONFIG.TXT $(h $D/pub/CONFIG.TXT)"
    echo "program TOOL $(h $D/pub/TOOL.ELF) $(h $D/pub/TOOL.ROW)"
    echo "firmware CHIP.BIN $(h $D/fw/CHIP.BIN) https://example.org/chip.bin"
    echo "boot net up"
} > $D/pub/PROFILE.TXT
ssh-keygen -Y sign -q -f $D/publisher -n cancho-os-profile $D/pub/PROFILE.TXT && mv $D/pub/PROFILE.TXT.sig $D/pub/PROFILE.SIG
cp -R $D/pub/. $D/other/
card() { out=$1; shift; mkdir -p $out; $D/card "$@" > $out.txt 2>&1; echo $? >> $out.txt; }

# the card writer: each refusal writes nothing
card $D/o1 $D/pub $D/o1 --publisher acme $D/publisher.pub --owner $D/owner.pub
grep -q '"name":"CHIP.BIN","state":"missing","from":"https://example.org/chip.bin"' $D/o1.txt && [ -z "$(ls $D/o1)" ]; say $? "a firmware file not given: said with where it is published, and nothing written"
card $D/o2 $D/pub $D/o2 --publisher acme $D/stranger.pub --owner $D/owner.pub --firmware $D/fw
grep -q 'card.not-the-publisher' $D/o2.txt && [ -z "$(ls $D/o2)" ]; say $? "signed by another key than the publisher's: refused, nothing written"
printf 'other firmware\n' > $D/other/CHIP.BIN; printf 'changed\n' >> $D/other/CONFIG.TXT
card $D/o3 $D/other $D/o3 --publisher acme $D/publisher.pub --owner $D/owner.pub --firmware $D/other
grep -q '"name":"CONFIG.TXT","state":"differs"' $D/o3.txt && grep -q '"name":"CHIP.BIN","state":"differs"' $D/o3.txt && [ -z "$(ls $D/o3)" ]; say $? "a carried file and a firmware file that are not the profile's: each said, nothing written"
cp $D/pub/CONFIG.TXT $D/other/; echo "boot net ssh on" >> $D/other/PROFILE.TXT
card $D/o4 $D/other $D/o4 --publisher acme $D/publisher.pub --owner $D/owner.pub --firmware $D/fw
grep -q 'card.bad-signature' $D/o4.txt && [ -z "$(ls $D/o4)" ]; say $? "a line added to the profile after it was signed: refused, nothing written"
card $D/out $D/pub $D/out --publisher acme $D/publisher.pub --owner $D/owner.pub --firmware $D/fw
tail -1 $D/out.txt | grep -q '^0$' && grep -q '"ok":true' $D/out.txt; say $? "the profile's own files: the card written"
same=0; for f in KERNEL8.IMG CONFIG.TXT TOOL.ELF TOOL.ROW PROFILE.TXT PROFILE.SIG; do cmp -s $D/pub/$f $D/out/$f || same=1; done
cmp -s $D/fw/CHIP.BIN $D/out/CHIP.BIN || same=1
[ "$(cat $D/out/BOOT.TXT)" = "net up" ] || same=1
[ "$(head -1 $D/out/KEYS.TXT)" = "publisher acme $(cut -d' ' -f1,2 $D/publisher.pub)" ] && [ "$(sed -n 2p $D/out/KEYS.TXT)" = "owner $(cut -d' ' -f1,2 $D/owner.pub)" ] || same=1
say $same "what is on the card is the profile's, byte for byte; BOOT.TXT its boot line; KEYS.TXT the publisher's line and the owner's"
cp $D/out/CONFIG.TXT $D/keep.txt
card $D/o5 $D/pub $D/out --publisher acme $D/publisher.pub --owner $D/owner.pub --firmware $D/fw
grep -q 'already-there' $D/o5.txt && tail -1 $D/o5.txt | grep -q '^1$'; say $? "a folder that already holds the card's files: refused, nothing written over"

# the board
for f in $D/out/*; do mcopy -o -i "$DISK" "$f" ::$(basename "$f") || exit 1; done
MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh profile 'echo and the kernel went on' | tr -d '\r' > $D/board1.txt
grep -q '"type":"profile","name":"test","version":1,"signed":true,"publisher":"acme"' $D/board1.txt; say $? "the board: signed by the publisher its owner trusts"
[ "$(grep -c '"state":"same"' $D/board1.txt)" = 5 ] && grep -q '"name":"TOOL","state":"same","approved":false' $D/board1.txt && grep -q '"type":"end","ok":true' $D/board1.txt; say $? "the board: the kernel, the file, the program, the firmware and BOOT.TXT are the profile's; the program is not by that approved"
# a reader's key may ask, over SSH; an agent's runs its tools only
ssh-keygen -q -t ed25519 -N "" -C "a reader" -f $D/reader
{ cat $D/out/KEYS.TXT; echo "reader looker $(cut -d' ' -f1,2 $D/reader.pub)"; } > $D/keys-reader.txt; mcopy -o -i "$DISK" $D/keys-reader.txt ::KEYS.TXT
MACHINE=virt DISK="$DISK" SSHKEY=$D/reader SSHCMD=profile SETTLE=60 ./test.sh 'net up' 'net ssh on' > /dev/null 2>&1
tr -d '\r' < build/ssh.out > $D/reader.txt
grep -q '"signed":true,"publisher":"acme"' $D/reader.txt && grep -q '"type":"end","ok":true' $D/reader.txt; say $? "a reader's key, over SSH: the same answer"
mcopy -o -i "$DISK" $D/out/KEYS.TXT ::KEYS.TXT
printf 'changed on the card\n' > $D/changed.txt; mcopy -o -i "$DISK" $D/changed.txt ::CONFIG.TXT; mdel -i "$DISK" ::CHIP.BIN
MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh profile 'echo and the kernel went on' | tr -d '\r' > $D/board2.txt
grep -q '"name":"CONFIG.TXT","state":"differs"' $D/board2.txt && grep -q '"name":"CHIP.BIN","state":"missing"' $D/board2.txt && grep -q '"ok":false.*"differ":1,"missing":1' $D/board2.txt; say $? "the board: a file changed and one removed are said so, and the profile is not whole"
grep -v '^publisher' $D/out/KEYS.TXT > $D/keys.txt; mcopy -o -i "$DISK" $D/keys.txt ::KEYS.TXT
MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh profile 'echo and the kernel went on' | tr -d '\r' > $D/board3.txt
grep -q '"signed":false,"why":"not-a-publisher"' $D/board3.txt; say $? "the board: a profile whose key the owner has not made a publisher is not taken as signed"
mdel -i "$DISK" ::PROFILE.SIG
MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh profile 'echo and the kernel went on' | tr -d '\r' > $D/board4.txt
grep -q '"signed":false,"why":"no-signature"' $D/board4.txt; say $? "the board: no PROFILE.SIG, no signature"
printf 'profile test 1\nboot net up\n' > $D/broken.txt; mcopy -o -i "$DISK" $D/broken.txt ::PROFILE.TXT
MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh profile 'echo and the kernel went on' | tr -d '\r' > $D/board5.txt
grep -q '"rule":"profile.malformed"' $D/board5.txt && grep -q '^and the kernel went on' $D/board5.txt; say $? "the board: a profile with no kernel is refused whole, and the kernel goes on"
exit $bad
