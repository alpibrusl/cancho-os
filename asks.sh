#!/bin/sh
# A yes that is waited for (docs/asks.md), in QEMU's virt machine.
#   ./asks.sh <disk image> <owner key> <agent key> <reader key> <a second owner's key>
# The image is written to; it must be an empty FAT volume, and `mcopy` must be here. The kernel must have been built
# with AUTHORIZED=<owner key>.pub. KEYS.TXT is made at the console with the agent's key, the reader's and the second
# owner's. An owner removes two files (two versions kept); then, over SSH: an agent's key asks to give a version up,
# waits, is answered by an owner, runs once; asks again and is told no; an owner's own ask is refused its own yes and
# given another owner's; an agent's undo is answered at the console. Judged by exit statuses, by what `versions` and
# mtools find afterwards, and by the record. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; READER=$4; SECOND=$5
D=build/asks
rm -rf $D; mkdir -p $D
python3 -I -c "
import random, sys
random.seed(5)
open(sys.argv[1] + '/big.bin', 'wb').write(bytes(random.getrandbits(8) for _ in range(50000)))
open(sys.argv[1] + '/x.txt', 'w').write('what X held\n')" $D
printf 'what Y held\n' > $D/y.txt
mcopy -o -i "$DISK" $D/big.bin ::BULK.RAW && mcopy -o -i "$DISK" $D/x.txt ::X.TXT && mcopy -o -i "$DISK" $D/y.txt ::Y.TXT || exit 1
akey=$(awk '{print $2}' "$AGENT.pub"); rkey=$(awk '{print $2}' "$READER.pub"); skey=$(awk '{print $2}' "$SECOND.pub")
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
say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey read:/ the assistant"; say "reader ssh-ed25519 $rkey the reader"; say "owner ssh-ed25519 $skey a second owner"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
{
    as "$OWNER" 'remove BULK.RAW'                # 1  version 1
    ssh -i "$OWNER" $opts cancho@127.0.0.1 'remove Y.TXT' < /dev/null > $D/y.out 2>&1    # version 2
    as "$OWNER" 'remove X.TXT'                  # 2
    as "$OWNER" 'cat LOG.TXT'                   # 3
} > $D/ssh.out
LINE=$(sed -n 's/^[0-9]*.\([0-9]*\) [0-9]* [^ ]* owner remove X.TXT .*/\1/p' $D/ssh.out | head -1)
echo "$LINE" > $D/line.txt
{
    as "$AGENT" 'purge 1'                       # 4  asked: 1
    as "$AGENT" 'purge 1'                       # 5  still waiting
    as "$AGENT" 'yes 1'                         # 6  not an agent's
    as "$AGENT" 'asks'                          # 7
    as "$READER" 'yes 1'                        # 8
    as "$READER" 'purge 1'                      # 9
    as "$OWNER" 'asks'                          # 10
    as "$OWNER" 'versions'                      # 11
    as "$OWNER" 'yes 1'                         # 12
    as "$AGENT" 'purge 1'                       # 13 runs
    as "$OWNER" 'versions'                      # 14
    as "$AGENT" 'purge 2'                       # 15 asked: 2 (another line: its own ask)
    as "$AGENT" 'purge 1'                       # 16 asked: 3: the yes was for once
    as "$OWNER" 'no 2'                          # 17
    as "$AGENT" 'purge 2'                       # 18 an owner said no
    as "$OWNER" 'versions'                      # 19
    as "$OWNER" 'purge 2'                       # 20 asked: 4, an owner's own
    as "$OWNER" 'yes 4'                         # 21 not by the key that asked
    as "$SECOND" 'yes 4'                        # 22
    as "$OWNER" 'purge 2'                       # 23 runs
    as "$OWNER" 'versions'                      # 24
    as "$AGENT" "undo $LINE"                    # 25 asked: 5
    as "$OWNER" 'asks'                          # 26
} >> $D/ssh.out
say 'asks' 2; say 'yes 5' 2
{
    as "$AGENT" "undo $LINE"                    # 27 runs
    as "$AGENT" 'remove X.TXT'                  # 28 not askable: refused as before
    as "$OWNER" 'yes 99'                        # 29
    as "$OWNER" 'asks'                          # 30
    as "$OWNER" 'cat LOG.TXT'                   # 31
} >> $D/ssh.out
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
mcopy -o -i "$DISK" ::X.TXT $D/x.after 2> /dev/null
mdir -b -i "$DISK" :: > $D/names.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt; fi
python3 -I - $D <<'PY'
import os, re, sys
d = sys.argv[1]
out = open(d + '/ssh.out').read()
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
line = open(d + '/line.txt').read().strip()
held('an owner removed three files, and the record has the line the undo will name', line.isdigit() and 'OLD/00000001.V' in step(1) and 'OLD/00000003.V' in step(2), [line, step(1), step(2)])
held('an agent\'s key asks to give a version up: not refused, asked, with status 75', step(4).startswith('asked: 1. `purge 1` waits for a yes from an owner') and status(4) == 75, step(4))
held('asked again before any answer: still waiting, no second ask', 'still waiting for a yes from an owner: ask 1' in step(5) and status(5) == 75, step(5))
held('an agent\'s key and a reader\'s cannot say yes or list what waits; a reader\'s asks nothing',
     all(status(s) == 126 for s in (6, 7, 8, 9)) and all('yes to ask' not in step(s) and 'waiting key' not in step(s) and 'asked' not in step(s) for s in (6, 7, 8, 9)), [step(s) for s in (6, 7, 8, 9)])
held('an owner sees what waits: the number, the key, that it is an agent\'s, and the line exactly', re.search(r'^1 waiting key:[0-9a-f]{16} agent: purge 1$', step(10), re.M), step(10))
held('until the yes nothing was given up', '00000001.V' in step(11) and '00000002.V' in step(11), step(11))
held('an owner says yes, to that line, once', step(12).startswith('yes to ask 1: `purge 1`, once, for ten minutes') and status(12) == 0, step(12))
held('the agent runs the line again and it is done: the version is given up', step(13).startswith('purged: OLD/00000001.V') and status(13) == 0 and '00000001.V' not in step(14) and '00000002.V' in step(14), [step(13), step(14)])
held('the yes was for once and for that line: another line, and the same line again, are new asks', step(15).startswith('asked: 2. `purge 2`') and step(16).startswith('asked: 3. `purge 1`') and status(15) == 75 and status(16) == 75, [step(15), step(16)])
held('an owner says no: the asker is told, and nothing was given up', step(17).startswith('no to ask 2') and 'an owner said no to ask 2: nothing was done' in step(18) and status(18) == 1 and '00000002.V' in step(19), [step(17), step(18), step(19)])
held('an owner\'s own ask is not answered by the key that asked', step(20).startswith('asked: 4.') and 'not by the key that asked' in step(21) and status(21) == 1, [step(20), step(21)])
held('another owner\'s key answers it, and it runs', step(22).startswith('yes to ask 4') and step(23).startswith('purged: OLD/00000002.V') and '00000002.V' not in step(24), [step(22), step(23), step(24)])
console = open(d + '/console.out').read().replace('\r', '')
held('an agent\'s undo is asked, listed, and answered at the console', step(25).startswith('asked: 5. `undo %s`' % line) and (' agent: undo ' + line) in step(26) and ('yes to ask 5: `undo %s`' % line) in console, [step(25), step(26), console[-400:]])
held('and then runs: the file an owner removed is back, as another tool reads it', ('undone: line %s, remove X.TXT' % line) in step(27) and os.path.exists(d + '/x.after') and open(d + '/x.after').read() == 'what X held\n', step(27))
held('a line that is not askable is refused to an agent\'s key as before', status(28) == 126 and 'asked' not in step(28), step(28))
held('a yes to no ask is said to be none; of the asks, one is left waiting (ask 3)', 'no ask of that number is waiting' in step(29) and re.search(r'^3 waiting key:[0-9a-f]{16} agent: purge 1$', step(30), re.M) and len(step(30).strip().splitlines()) == 2, [step(29), step(30)])
log = [l.split('\t', 1)[-1] for l in step(31).splitlines() if '\t' in l]
def lines(role, action, target):
    return [l for l in log if (' %s %s %s ' % (role, action, target)) in l]
held('the record has who asked, who said yes or no, and for what',
     len(lines('agent', 'ask', 'ask-1')) == 1 and 'purge_1' in lines('agent', 'ask', 'ask-1')[0] and len(lines('owner', 'yes', 'ask-1')) == 1
     and len(lines('owner', 'no', 'ask-2')) == 1 and len(lines('owner', 'ask', 'ask-4')) == 1 and len(lines('owner', 'yes', 'ask-4')) == 1
     and lines('owner', 'ask', 'ask-4')[0].split(' ')[2] != lines('owner', 'yes', 'ask-4')[0].split(' ')[2]
     and len(lines('console', 'yes', 'ask-5')) == 1, log[-16:])
held('and what was done is under the key that did it: the agent\'s purge and undo, an owner\'s purge',
     len(lines('agent', 'purge', '00000001.V')) == 1 and len(lines('owner', 'purge', '00000002.V')) == 1 and len(lines('agent', 'undo', 'X.TXT')) == 1, log[-16:])
checker = open(d + '/checker.txt').read()
held('another system\'s checker finds nothing wrong with the disk', checker.rstrip().endswith('checker 0'), checker[-300:])
sys.exit(1 if bad else 0)
PY
