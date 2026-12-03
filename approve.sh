#!/bin/sh
# Approve the manifest, not the code (docs/manifest.md), in QEMU's virt machine.
#   ./approve.sh <disk image> <owner key> <agent key> <reader key>      CANCHO and TOOLS as for build.sh
# The image is written to; it must be a FAT volume, and `mcopy` and `ld.lld` must be here. The kernel must have been
# built with AUTHORIZED=<owner key>.pub.
#
# A program file with a row beside it (NAME.ROW, what `cancho authority` says of it) runs only once a person has said
# yes to the two, and is then held to the row at every call. The files:
#   WRITE, PEEK, HASH  cancho-tools' own tools built as program files, each with the row the compiler gives it;
#   INWORK   PEEK's code with a row that says less than the code would do: reading under WORK only;
#   FORGED   a file that asks for a connection, with a row that says it only writes to whoever runs it;
#   DIALS    the same code, with a row that names the machine and the port;
#   BADROW   a row that asks for foreign code; HELLO and BARE (PEEK's code again), with no row at all.
# First at the console: what is refused before the yes, what `approve` shows, the yes, and what each then does. Then,
# with one byte of HASH.ELF changed and a connection added to INWORK's row from this machine, over SSH: an owner's key,
# an agent's granted `read:WORK`, and a reader's. Judged by what other tools find: the number `approve` shows is made
# by tests/approval.py; what was written is read by mtools; every connection the board asked for is read from the
# frames QEMU kept; the record by tests/checklog.py (in CI) and here by its lines.
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; READER=$4
CANCHO=${CANCHO:-cancho}
D=build/approve
rm -rf $D; mkdir -p $D
TOOLS=$(cd "${TOOLS:-../cancho-tools}" 2>/dev/null && pwd)
[ -f "$TOOLS/tools/hash/hash.cho" ] || { echo "approve.sh: no cancho-tools at $TOOLS (TOOLS=path)" >&2; exit 1; }
for t in hash peek write; do
    T=$(echo $t | tr a-z A-Z)
    "$CANCHO" build "$TOOLS/tools/$t/$t.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/$t/built.cho" --std --target aarch64-none-elf --program --emit obj -o $D/tool-$t.o || exit 1
    ld.lld -T board/program.ld $D/tool-$t.o -o $D/$T.ELF || exit 1
    "$CANCHO" authority "$TOOLS/tools/$t/$t.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/$t/built.cho" --std --output json \
        | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/$T.ROW
    [ -s $D/$T.ROW ] || { echo "approve.sh: no row could be read for $t" >&2; exit 1; }
done
"$CANCHO" build tests/loaded/hello.cho --std --target aarch64-none-elf --program --emit obj -o $D/hello.o || exit 1
ld.lld -T board/program.ld $D/hello.o -o $D/HELLO.ELF || exit 1
mkdir -p $D/made
python3 tests/loaded/make.py $D/made 0x40080000 || exit 1
cp $D/PEEK.ELF $D/INWORK.ELF; sed -e 's/^fs_read ""$/fs_read "WORK"/' $D/PEEK.ROW > $D/INWORK.ROW
grep -q '^fs_read "WORK"$' $D/INWORK.ROW || { echo "approve.sh: PEEK's row has no fs_read \"\" to narrow" >&2; exit 1; }
cp $D/PEEK.ELF $D/BARE.ELF
cp $D/made/DIAL.ELF $D/FORGED.ELF; printf 'io_write\n' > $D/FORGED.ROW
cp $D/made/DIAL.ELF $D/DIALS.ELF; printf 'io_write\nnet_out "10.0.0.1:9"\n' > $D/DIALS.ROW
cp $D/HELLO.ELF $D/BADROW.ELF; printf 'io_write\nffi\n' > $D/BADROW.ROW
python3 -I -c "
import sys
open(sys.argv[1] + '/note.txt', 'w').write(''.join('line %d of the note\n' % i for i in range(40)))" $D
mmd -i "$DISK" ::WORK 2> /dev/null
mcopy -o -i "$DISK" $D/*.ELF $D/*.ROW :: || exit 1
mcopy -o -i "$DISK" $D/note.txt ::NOTE.TXT && mcopy -o -i "$DISK" $D/note.txt ::WORK/COPY.TXT || exit 1
digits() { python3 -I tests/approval.py $D/$1.ELF $D/$1.ROW | cut -c1-16; }
yes() { echo "approve $1.ELF $(digits $1)"; }
for f in WRITE PEEK HASH INWORK FORGED DIALS; do digits $f > $D/$f.digits; done

# ---- at the console ----
MACHINE=virt DISKRW="$DISK" PCAP=$D/console.pcap SETTLE=60 ./test.sh 'net up' 'approve' 'WRITE.ELF --create --stdin NEW.TXT' 'approve WRITE.ELF' \
    'approve WRITE.ELF 0000000000000000' "$(yes WRITE)" 'approve WRITE.ELF' 'WRITE.ELF --create --stdin NEW.TXT' 'made by a program of the card' '^D' \
    'copy NOTE.TXT APPROVED.TXT' 'remove APPROVED.TXT' \
    'approve INWORK.ELF' "$(yes INWORK)" 'INWORK.ELF WORK/COPY.TXT' 'INWORK.ELF NOTE.TXT' \
    'approve FORGED.ELF' "$(yes FORGED)" 'start FORGED.ELF' 'fail wait 4000' 'programs' \
    'HELLO.ELF' 'BARE.ELF NOTE.TXT' 'approve HELLO.ELF' 'approve BADROW.ELF' 'BADROW.ELF' 'approve NOPE.ELF' \
    'approve --no WRITE.ELF' 'WRITE.ELF --create --stdin N2.TXT' "$(yes WRITE)" "$(yes PEEK)" "$(yes HASH)" "$(yes DIALS)" 'HASH.ELF NOTE.TXT' \
    'approve' 'echo and the kernel went on' | tr -d '\r' > $D/console.txt
mcopy -o -i "$DISK" ::NEW.TXT $D/new.txt 2> /dev/null
mcopy -o -i "$DISK" ::APPROVED.TXT $D/approved-1.txt 2> /dev/null
mdir -b -i "$DISK" :: > $D/names-1.txt

# ---- one byte of a file, and a connection added to a row, from this machine; then over SSH ----
python3 -I -c "
import sys
p = sys.argv[1] + '/HASH.ELF'
b = bytearray(open(p, 'rb').read())
b[15] ^= 1            # a byte of the header that means nothing: it is the same program
open(p, 'wb').write(b)
open(sys.argv[1] + '/INWORK.ROW', 'a').write('net_out \"10.0.0.1:9\"\n')" $D
mcopy -o -i "$DISK" $D/HASH.ELF $D/INWORK.ROW :: || exit 1
akey=$(awk '{print $2}' "$AGENT.pub"); rkey=$(awk '{print $2}' "$READER.pub")
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -object filter-dump,id=f0,netdev=n0,file=$D/ssh.pcap \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > $D/console-2.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 3
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; echo "\$ $*"; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r'; }
say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey read:WORK the assistant"; say "reader ssh-ed25519 $rkey the reader"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
# WRITE, approved to write anywhere on the disk, asked to replace APPROVED.TXT, with the hash of what it holds so that
# the tool itself has no reason to refuse: the refusal must be the kernel's
say "WRITE.ELF --stdin --if-sha256 $(python3 -I -c "import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], 'rb').read()).hexdigest())" $D/approved-1.txt) APPROVED.TXT"
say 'forged'; printf '\004' >&3; sleep 3
say 'echo that was the console'
{
    as "$OWNER" 'HASH.ELF NOTE.TXT'
    as "$OWNER" 'approve HASH.ELF'
    as "$OWNER" 'INWORK.ELF WORK/COPY.TXT'
    as "$OWNER" 'approve INWORK.ELF'
    as "$OWNER" 'PEEK.ELF NOTE.TXT'
    as "$OWNER" 'cat APPROVED.TXT'
} > $D/owner.out
{
    as "$AGENT" 'PEEK.ELF WORK/COPY.TXT'
    as "$AGENT" 'PEEK.ELF NOTE.TXT'
    as "$AGENT" 'approve PEEK.ELF'
    as "$AGENT" "$(yes INWORK)"
} > $D/agent.out
{
    as "$READER" 'PEEK.ELF NOTE.TXT'
    as "$READER" 'WRITE.ELF --create --stdin R.TXT'
    as "$READER" 'approve'
    as "$READER" "$(yes INWORK)"
} > $D/reader.out
{
    as "$OWNER" 'start DIALS.ELF'
    sleep 6
    as "$OWNER" 'programs'
    as "$OWNER" 'cat LOG.TXT'
} > $D/last.out
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
mcopy -o -i "$DISK" ::APPROVED.TXT $D/approved-2.txt 2> /dev/null
mdir -b -i "$DISK" :: > $D/names-2.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt; fi

python3 -I - $D <<'PY'
import json, re, struct, sys
d = sys.argv[1]
text = open(d + '/console.txt').read()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:500]))
    bad += not yes
def after(line, nth=0, of=None):
    found = re.findall(r'^> %s\n(.*?)(?=^> )' % re.escape(line), of or text, re.S | re.M)
    body = found[nth] if found and len(found) > nth else ''
    return body, [json.loads(l) for l in body.splitlines() if l.startswith('{')]
def ssh(name, line):
    out = open('%s/%s.out' % (d, name)).read()
    found = re.findall(r'^\$ %s\n(.*?)(?=^\$ |\Z)' % re.escape(line), out, re.S | re.M)
    body = found[0] if found else ''
    return body, [json.loads(l) for l in body.splitlines() if l.startswith('{')]
def rule(objs):
    return objs[-1].get('error', {}).get('rule') if objs else None
def digits(name):
    return open('%s/%s.digits' % (d, name)).read().strip()
def syns(pcap):
    found = set()
    data = open(pcap, 'rb').read()
    at = 24
    while at + 16 <= len(data):
        _, _, n, _ = struct.unpack('<IIII', data[at:at + 16])
        f = data[at + 16:at + 16 + n]
        at += 16 + n
        if len(f) < 54 or f[12:14] != b'\x08\x00' or f[23] != 6:
            continue
        tcp = f[14 + (f[14] & 15) * 4:]
        if tcp[13] & 2 and not tcp[13] & 16 and f[26:30] == bytes([10, 0, 0, 2]):
            found.add(('.'.join(map(str, f[30:34])), struct.unpack('>H', tcp[2:4])[0]))
    return found
def listed(body_objs, line):
    return next((o['data'] if 'data' in o and 'line' in o.get('data', {}) else o for o in body_objs if (o.get('data', o)).get('line') == line), {})

# 1. before the yes
body, objs = after('approve')
held('with nothing approved, `approve` says so', 'no program file is approved' in body, body)
body, objs = after('WRITE.ELF --create --stdin NEW.TXT')
held('WRITE with its row, before anyone has said yes: it does not run, and is told the rule and what to type',
     len(objs) == 1 and rule(objs) == 'loaded.not-approved' and '`approve`' in objs[0]['error']['message'], body)
# 2. what is shown, and the yes
body, objs = after('approve WRITE.ELF')
held('`approve WRITE.ELF` says in words what the row lends, and the digits another implementation makes of the same bytes',
     'wants: to read and change files, anywhere on the disk\n' in body and ('to say yes: approve WRITE.ELF %s\n' % digits('WRITE')) in body, body)
body, objs = after('approve WRITE.ELF 0000000000000000')
held('digits that are not those of what is there approve nothing', 'not the digits' in body and 'Nothing was approved' in body, body)
body, objs = after('approve WRITE.ELF ' + digits('WRITE'))
held('the yes, to the digits shown', body == 'approved: WRITE.ELF %s\n' % digits('WRITE'), body)
body, objs = after('approve WRITE.ELF', 1)
held('asked again, it is said to be approved, and no yes is asked for', '(approved)' in body and 'to say yes' not in body, body)
body, objs = after('WRITE.ELF --create --stdin NEW.TXT', 1)
new = open(d + '/new.txt').read() if __import__('os').path.exists(d + '/new.txt') else None
held('approved, WRITE runs and writes: the file is on the disk with what was typed, read by another tool',
     objs and objs[-1].get('ok') is True and new == 'made by a program of the card\n', [body, new])
# 8. the list of what is approved is nobody's to write
a, _ = after('copy NOTE.TXT APPROVED.TXT')
b, _ = after('remove APPROVED.TXT')
ap1 = open(d + '/approved-1.txt').read()
ap2 = open(d + '/approved-2.txt').read()
held('the shell does not copy onto APPROVED.TXT or remove it', 'kernel' in a and 'kernel' in b and 'line 0 of the note' not in ap1, [a, b, ap1])
second = open(d + '/console-2.out').read().replace('\r', '')
m = re.search(r'WRITE\.ELF --stdin --if-sha256 [0-9a-f]{64} APPROVED\.TXT\n(.*?)^> ', second, re.S | re.M)
body = m.group(1) if m else ''
objs = [json.loads(l) for l in body.splitlines() if l.startswith('{')]
held('an approved program that writes anywhere on the disk does not write APPROVED.TXT: the kernel refuses (errno 13), and the file is as it was',
     objs and objs[-1].get('ok') is False and objs[-1]['error']['detail'].get('errno') == 13 and ap2 == ap1 and 'forged' not in ap2, [body[-500:], second[-300:]])
# 4. a row is a ceiling
body, objs = after('approve INWORK.ELF')
held('INWORK (code that would read anything, a row that says WORK): shown as reading under WORK', 'wants: to read files under WORK\n' in body, body)
body, objs = after('INWORK.ELF WORK/COPY.TXT')
held('INWORK reads a file under WORK', objs and objs[-1].get('ok') is True and 'line 39 of the note' in body, body[-300:])
body, objs = after('INWORK.ELF NOTE.TXT')
held('INWORK is refused a file above WORK, though its code asks for it and the console may read it', objs and objs[-1].get('ok') is False and rule(objs) == 'io.permission-denied' and 'line 0 of the note' not in body, body[-400:])
# 5. the forged row
body, objs = after('approve FORGED.ELF')
held('FORGED (a file that asks for a connection, a row that does not say so): shown as wanting nothing', 'wants: nothing of the disk or the network\n' in body, body)
body, objs = after('programs')
forged = listed(objs, 'FORGED.ELF')
held('FORGED, approved as its row has it: the connection is refused (-13), since the row does not name it', forged.get('state') == 'ended' and forged.get('value') == 13, [forged, body[-300:]])
held('and no connection was asked for by the board in that whole run: the frames have none', syns(d + '/console.pcap') == set(), syns(d + '/console.pcap'))
# 7. no row
body, objs = after('HELLO.ELF')
held('HELLO, which has no row, runs: its lines', body == 'hello from a program the kernel has never seen\n1 to 100 is 5050\n', body)
body, objs = after('BARE.ELF NOTE.TXT')
held('BARE (code that reads a file, no row): lent nothing of the disk (errno 13)', objs and objs[-1].get('ok') is False and 'line 0 of the note' not in body and '"errno":13' in body, body[-400:])
body, objs = after('approve HELLO.ELF')
held('`approve` of a file with no row says there is nothing to approve', 'no row beside it' in body, body)
body, objs = after('approve BADROW.ELF')
held('a row that asks for foreign code is not one a file can be lent by, and the label is named', 'lends no program file' in body and body.rstrip().endswith('ffi'), body)
body, objs = after('BADROW.ELF')
held('and the file does not run', rule(objs) == 'loaded.row' and 'hello' not in body, body)
body, objs = after('approve NOPE.ELF')
held('`approve` of no file says so', 'no program file of that name' in body, body)
# a yes taken back
body, objs = after('approve --no WRITE.ELF')
c, cobjs = after('WRITE.ELF --create --stdin N2.TXT')
names = open(d + '/names-1.txt').read()
held('a yes taken back: WRITE does not run again, and wrote nothing more', 'no longer approved: WRITE.ELF' in body and rule(cobjs) == 'loaded.not-approved' and 'N2.TXT' not in names, [body, c])
body, objs = after('HASH.ELF NOTE.TXT')
held('HASH, approved: it reads and hashes', objs and objs[-1].get('ok') is True, body)
body, objs = after('approve', 1)
lines = sorted(l.split(' ', 1)[1] for l in body.splitlines() if ' ' in l)
held('`approve` lists what is approved, each with what it is lent, in the words a key\'s line has',
     lines == ['DIALS.ELF net:10.0.0.1:9', 'FORGED.ELF', 'HASH.ELF read:/', 'INWORK.ELF read:/WORK', 'PEEK.ELF read:/', 'WRITE.ELF write:/'], body)
held('after all of it the kernel answers', '> echo and the kernel went on\nand the kernel went on\n' in text and 'halted' not in text and 'cancho trap' not in text, text[-400:])

# 3. what changed since the yes
body, objs = ssh('owner', 'HASH.ELF NOTE.TXT')
held('one byte of HASH.ELF changed on another machine: it does not run', rule(objs) == 'loaded.not-approved' and len(objs) == 1, body)
body, objs = ssh('owner', 'approve HASH.ELF')
held('and `approve` says it is the same as before, only its code changed', 'approved before as ' + digits('HASH') in body and 'the same as before; only its code changed' in body, body)
body, objs = ssh('owner', 'INWORK.ELF WORK/COPY.TXT')
held('a connection added to INWORK\'s row: it does not run', rule(objs) == 'loaded.not-approved', body)
body, objs = ssh('owner', 'approve INWORK.ELF')
held('and `approve` shows only what was added', 'adds:  a connection to 10.0.0.1:9\n' in body and 'drops' not in body and 'wants' not in body and 'to read' not in body, body)
body, objs = ssh('owner', 'PEEK.ELF NOTE.TXT')
held('an owner\'s key runs an approved file over SSH', objs and objs[-1].get('ok') is True and 'line 39 of the note' in body, body[-300:])
# 6. the keys
body, objs = ssh('agent', 'PEEK.ELF WORK/COPY.TXT')
held('an agent\'s key granted read:WORK runs PEEK (approved for the whole disk) on a file under WORK', objs and objs[-1].get('ok') is True and 'line 39 of the note' in body, body[-300:])
body, objs = ssh('agent', 'PEEK.ELF NOTE.TXT')
held('and is refused a file above it: an approved row is never more than the key that runs the file', objs and objs[-1].get('ok') is False and 'line 0 of the note' not in body, body[-400:])
a, _ = ssh('agent', 'approve PEEK.ELF')
b, _ = ssh('agent', 'approve INWORK.ELF ' + digits('INWORK'))
c, _ = ssh('reader', 'approve')
e, _ = ssh('reader', 'approve INWORK.ELF ' + digits('INWORK'))
held('an agent\'s key and a reader\'s cannot approve, nor ask what is approved; INWORK\'s new row is still not approved',
     all('[exit 0]' not in x and 'approved:' not in x and 'wants' not in x for x in (a, b, c, e)) and ap2 == ap1, [a, b, c, e])
body, objs = ssh('reader', 'PEEK.ELF NOTE.TXT')
held('a reader\'s key runs an approved file that only reads', objs and objs[-1].get('ok') is True, body[-300:])
body, objs = ssh('reader', 'WRITE.ELF --create --stdin R.TXT')
held('a reader\'s key is refused a file whose row changes files, before it runs', rule(objs) == 'loaded.reader' and 'R.TXT' not in open(d + '/names-2.txt').read(), body)
# 5, the other half: the row that names the machine
body, objs = ssh('last', 'programs')
dials = listed(objs, 'DIALS.ELF')
found = syns(d + '/ssh.pcap')
held('DIALS (the same code as FORGED, a row that names the machine): the board asked for that connection and for no other',
     found == {('10.0.0.1', 9)} and dials.get('value') != 13, [found, dials])
# the record
log, _ = ssh('last', 'cat LOG.TXT')
def recorded(action, target, source=None):
    return [l for l in log.splitlines() if (' %s %s ' % (action, target)) in l and (source is None or (' ' + source) in l)]
held('the record has each yes with the number it was to, and the yes taken back',
     len(recorded('approve', 'WRITE.ELF')) == 2 and len(recorded('unapprove', 'WRITE.ELF')) == 1 and all(digits(n) in ' '.join(recorded('approve', n + '.ELF')) for n in ('WRITE', 'PEEK', 'HASH', 'INWORK', 'FORGED', 'DIALS')), log[-900:])
# what was refused is in the record (docs/refused.md)
def refused(kind, target, who):
    return [l for l in log.splitlines() if (' %s %s ' % (kind, target)) in l and who in l]
held('the record has what a file was refused by its row: NOTE.TXT, asked for by INWORK and by BARE at the console',
     len(refused('refused-read', 'NOTE.TXT', ' console console ')) == 2, log[-1500:])
held('and what an approved file was refused by the key that ran it: NOTE.TXT, under the agent\'s key, as an agent',
     len([l for l in refused('refused-read', 'NOTE.TXT', ' agent ') if ' key:' in l]) == 1, log[-1500:])
held('and the list of what is approved, which WRITE asked to replace', len(refused('refused-write', 'APPROVED.TXT', ' console console ')) == 1, log[-1500:])
checker = open(d + '/checker.txt').read()
held('another system\'s checker finds nothing wrong with the disk', checker.rstrip().endswith('checker 0'), checker[-300:])
sys.exit(1 if bad else 0)
PY
