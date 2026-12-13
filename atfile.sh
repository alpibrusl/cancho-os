#!/bin/sh
# `@PATH`, the words of a file where a line has it (docs/build.md 3b, docs/film-a.md 3), in QEMU's virt machine: the
# owner's of any file, an agent's of a file its grants let it read, nobody's of a key the kernel keeps.
#   ./atfile.sh <disk image> <owner key> <agent key> <reader key>
# The image is written to; it must be an empty FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. `tell` prints its arguments, one a line. Judged by what it prints, by the refusals, by the
# record, and by no word of a file an agent may not read being in anything it was answered. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; READER=$4
D=build/atfile
rm -rf build/atfile; mkdir -p $D/WORK/DEEP $D/APART
printf 'one two\nthree\n' > $D/WORK/FEW.TXT
printf 'four\n' > $D/WORK/DEEP/IN.TXT
printf 'unseen words\n' > $D/APART/S.TXT
printf 'unseen top\n' > $D/TOP.TXT
akey=$(cut -d' ' -f1,2 "$AGENT.pub"); rkey=$(cut -d' ' -f1,2 "$READER.pub")
printf 'agent a %s read:WORK\nreader r %s\n' "$akey" "$rkey" > $D/KEYS.TXT
for f in WORK APART TOP.TXT KEYS.TXT; do mcopy -s -i "$DISK" $D/$f :: || exit 1; done
mkfifo $D/in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < $D/in > $D/console.out 2>&1 &
q=$!
exec 4> $D/in
sleep 5; printf 'net up\r' >&4; sleep 2; printf 'net ssh on\r' >&4; sleep 2
as() { k=$1; shift; ssh -n -p 5522 -i "$k" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20 cancho@127.0.0.1 "$@" 2>&1 | tr -d '\r'; }
ok=0
held() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAILS $1: [$2], not [$3]"; ok=1; fi; }
words() { sed -n 's/.*argument [0-9]*: //p' | tr '\n' ' ' | sed 's/ $//'; }
why() { sed -n 's/.*"rule":"programs.at-file","message":"\([^"]*\)".*/\1/p'; }
held "the owner: a file of the top directory" "$(as "$OWNER" 'tell @TOP.TXT' | words)" "unseen top"
held "the owner: a file in a directory" "$(as "$OWNER" 'tell @APART/S.TXT' | words)" "unseen words"
held "an agent: a file it may read" "$(as "$AGENT" 'tell a @WORK/FEW.TXT b' | words)" "a one two three b"
held "an agent: a file two directories down" "$(as "$AGENT" 'tell @work/deep/in.txt' | words)" "four"
: > $D/agent.out
no() { as "$AGENT" "tell @$2" > $D/one.out; cat $D/one.out >> $D/agent.out; held "an agent: $1" "$(why < $D/one.out)" "$3"; }
may='this key may not read the file of @NAME'
no "a file of another directory" APART/S.TXT "$may"
no "a file of the top directory" TOP.TXT "$may"
no "KEYS.TXT" KEYS.TXT "$may"
no "a way up out of its directory" WORK/../TOP.TXT "no such file"
no "a way up, to the keys" WORK/../KEYS.TXT "no such file"
no "a dot in the path" WORK/./FEW.TXT "no such file"
no "a path that begins with a slash" /WORK/FEW.TXT "no such file"
no "an empty part" WORK//FEW.TXT "no such file"
no "its directory itself" WORK "no such file"
no "a name that begins as its directory does" WORKS/FEW.TXT "$may"
no "a file that is not there" WORK/NOPE.TXT "no such file"
no "a file as if it were a directory" WORK/FEW.TXT/X "no such file"
no "the host key" HOSTKEY.BIN "@NAME needs the path of a file"
no "two files" "WORK/FEW.TXT @WORK/FEW.TXT" "one @NAME a line"
said() { tr ',' '\n' | sed -n 's/.*"state":"\([a-z]*\)".*/\1/p; s/^\(this key[^:]*\).*/\1/p' | head -1; }
held "an agent: the same started, with a size" "$(as "$AGENT" 'start --memory 128M tell a @WORK/FEW.TXT' | said)" "ended"
held "an agent: \`start\` with a size lends no other program" "$(as "$AGENT" 'start --memory 128M fail wait' | said)" "this key is an agent's"
held "nothing of what it may not read was answered" "$(grep -c 'unseen\|ssh-ed25519' $D/agent.out)" 0
held "a reader has none" "$(as "$READER" 'tell @WORK/FEW.TXT' | why)" "@NAME is the console's, an owner's and an agent's"
held "the owner: the host key" "$(as "$OWNER" 'tell @HOSTKEY.BIN' | why)" "@NAME needs the path of a file"
exec 4>&-; kill $q; wait 2>/dev/null
mcopy -n -i "$DISK" ::LOG.TXT $D/log.txt
held "the record: each file it was refused" "$(awk '$5 == "refused-read" { print $6 }' $D/log.txt | sort | tr '\n' ' ')" "APART/S.TXT KEYS.TXT TOP.TXT WORKS/FEW.TXT "
python3 -I tests/checklog.py $D/log.txt > $D/check.txt; held "the record's chain, by Python" $? 0
exit $ok
