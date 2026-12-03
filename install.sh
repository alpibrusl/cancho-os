#!/bin/sh
# `install PATH SHA256` (docs/build.md, 3g and slice 3), in QEMU's virt machine.
#   ./install.sh <disk image> <owner key> <agent key> <reader key>
# The image is written to; it must be an empty FAT volume, and `mcopy` must be here. The kernel must have been built
# with AUTHORIZED=<owner key>.pub. The disk is given a KERNEL8.IMG (100,000 bytes that stand for the kernel that runs)
# and BUILD/K.IMG (300,000 others, the one that was built). A wrong hash is refused with both hashes; an agent's key
# asks (docs/asks.md) and installs once an owner has said yes; `undo` of that line at the console puts the old kernel
# back; an owner's key installs with no ask. Judged by the bytes mtools reads back, by the record and by fsck.
# virt is started with `-kernel`, so nothing here starts from the disk's KERNEL8.IMG: that is the real board's to show.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; READER=$4
D=build/install
rm -rf $D; mkdir -p $D
python3 -I -c "
import random, sys
random.seed(11)
open(sys.argv[1] + '/old.img', 'wb').write(bytes(random.getrandbits(8) for _ in range(100000)))
open(sys.argv[1] + '/new.img', 'wb').write(bytes(random.getrandbits(8) for _ in range(300000)))" $D
mmd -i "$DISK" ::BUILD
mcopy -o -i "$DISK" $D/old.img ::KERNEL8.IMG && mcopy -o -i "$DISK" $D/new.img ::BUILD/K.IMG || exit 1
sum() { python3 -I -c "import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], 'rb').read()).hexdigest())" "$1"; }
NEW=$(sum $D/new.img); OLD=$(sum $D/old.img)
echo "$NEW" > $D/new.sum; echo "$OLD" > $D/old.sum
akey=$(awk '{print $2}' "$AGENT.pub"); rkey=$(awk '{print $2}' "$READER.pub")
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
n=0
as() { key=$1; shift; n=$((n + 1)); echo "\$ $n $*"; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r'; }
say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey read:/ the assistant"; say "reader ssh-ed25519 $rkey the reader"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
{
    as "$OWNER" "install BUILD/K.IMG $OLD"      # 1 the wrong hash
    as "$OWNER" 'sum KERNEL8.IMG'               # 2 as it was
    as "$OWNER" "install NOPE.IMG $NEW"         # 3
    as "$OWNER" 'install BUILD/K.IMG'           # 4
    as "$READER" "install BUILD/K.IMG $NEW"     # 5
    as "$AGENT" "install BUILD/K.IMG $NEW"      # 6 asked: 1
    as "$OWNER" 'sum KERNEL8.IMG'               # 7 as it was
    as "$OWNER" 'yes 1'                         # 8
    as "$AGENT" "install BUILD/K.IMG $NEW"      # 9 installed
    as "$OWNER" 'sum KERNEL8.IMG'               # 10 the new one
    as "$OWNER" 'versions'                      # 11
    as "$OWNER" 'cat LOG.TXT'                   # 12
} > $D/ssh.out
LINE=$(sed -n 's/^[0-9]*.\([0-9]*\) [0-9]* [^ ]* agent install KERNEL8.IMG .*/\1/p' $D/ssh.out | head -1)
echo "$LINE" > $D/line.txt
say "undo $LINE" 6
{
    as "$OWNER" 'sum KERNEL8.IMG'               # 13 the old one again
} >> $D/ssh.out
mcopy -o -i "$DISK" ::KERNEL8.IMG $D/after-undo.img 2> /dev/null
{
    as "$OWNER" "install BUILD/K.IMG $NEW"      # 14 an owner's, with no ask
    as "$OWNER" 'cat LOG.TXT'                   # 15
} >> $D/ssh.out
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
mcopy -o -i "$DISK" ::KERNEL8.IMG $D/after.img 2> /dev/null
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt; fi
python3 -I - $D <<'PY'
import filecmp, os, re, sys
d = sys.argv[1]
out = open(d + '/ssh.out').read()
new, old = open(d + '/new.sum').read().strip(), open(d + '/old.sum').read().strip()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:600]))
    bad += not yes
def step(n):
    m = re.search(r'^\$ %d [^\n]*\n(.*?)(?=^\$ \d+ |\Z)' % n, out, re.S | re.M)
    return m.group(1) if m else ''
def status(n):
    m = re.search(r'\[exit (\d+)\]', step(n))
    return int(m.group(1)) if m else None
def same(a, b):
    return os.path.exists(a) and filecmp.cmp(a, b, shallow=False)
held('a file that does not have the hash typed is refused, with both hashes, and the kernel is as it was',
     'nothing was written' in step(1) and ('typed: ' + old) in step(1) and ('it is: ' + new) in step(1) and old in step(2), [step(1), step(2)[:200]])
held('no such file, and no hash, are said', 'no such file to install' in step(3) and step(4).startswith('usage: install'), [step(3), step(4)])
held('a reader\'s key installs nothing and asks nothing', status(5) == 126 and 'asked' not in step(5), step(5))
held('an agent\'s key asks (status 75), and until the yes the kernel is as it was', step(6).startswith('asked: 1. `install BUILD/K.IMG ' + new) and status(6) == 75 and old in step(7), [step(6), step(7)[:200]])
held('after an owner\'s yes the agent\'s same line installs: KERNEL8.IMG has the hash typed, as the board\'s own `sum` reads it',
     step(8).startswith('yes to ask 1') and 'installed: KERNEL8.IMG is BUILD/K.IMG' in step(9) and 'read back from the disk' in step(9) and status(9) == 0 and new in step(10), [step(8), step(9), step(10)[:200]])
held('the kernel that was there is kept: one version, of its 100,000 bytes', re.search(r'^00000001\.V\s+100000$', step(11), re.M), step(11))
line = open(d + '/line.txt').read().strip()
console = open(d + '/console.out').read().replace('\r', '')
held('`undo` of that line at the console puts the old kernel back, byte for byte as another tool reads it',
     line.isdigit() and ('undone: line %s, install KERNEL8.IMG: it holds what it held before (OLD/00000001.V)' % line) in console and same(d + '/after-undo.img', d + '/old.img') and old in step(13), [line, console[-400:]])
held('an owner\'s key installs with no ask: the hash it types is its word, and the disk holds the new kernel, byte for byte',
     'installed: KERNEL8.IMG is BUILD/K.IMG' in step(14) and 'asked' not in step(14) and same(d + '/after.img', d + '/new.img'), step(14))
log = [l.split('\t', 1)[-1] for l in step(15).splitlines() if '\t' in l]
def lines(role, action, target):
    return [l for l in log if (' %s %s %s ' % (role, action, target)) in l]
held('the record has both installs, each under the key that typed it and with the hash of what was written; the ask and the yes; the undo',
     len(lines('agent', 'install', 'KERNEL8.IMG')) == 1 and len(lines('owner', 'install', 'KERNEL8.IMG')) == 1 and all(new in l for l in lines('agent', 'install', 'KERNEL8.IMG') + lines('owner', 'install', 'KERNEL8.IMG'))
     and len(lines('agent', 'ask', 'ask-1')) == 1 and len(lines('owner', 'yes', 'ask-1')) == 1 and len(lines('console', 'undo', 'KERNEL8.IMG')) == 1, log[-12:])
checker = open(d + '/checker.txt').read()
held('another system\'s checker finds nothing wrong with the disk', checker.rstrip().endswith('checker 0'), checker[-300:])
sys.exit(1 if bad else 0)
PY
