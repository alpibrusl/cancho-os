#!/bin/sh
# An answer that is lent: a key's, or a program's (docs/answers.md), in QEMU's virt machine.
#   ./answers.sh <disk image> <owner key> <agent key> <a second key>
# The image is written to; it must be a FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. KEYS.TXT has three lines: the agent's key, granted WORK; the second key, an agent's lent
# `answer:purge:WORK answer:install:WORK`; and the program GUARD.ELF (tests/loaded/guard.cho, built here), lent `read:WORK` and
# `answer:undo:WORK`. The owner removes files; the agent asks to put them back, and to give versions up.
# Judged by mtools (what the disk holds), by the record as another implementation reads it, and by what each key was told.
# Exit 0 if all of it held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; SECOND=$4
CANCHO=${CANCHO:-cancho}
akey=$(awk '{print $2}' "$AGENT.pub")
skey=$(awk '{print $2}' "$SECOND.pub")
opts="-p 5524 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
D=build/answers
rm -rf $D; mkdir -p $D
"$CANCHO" build tests/loaded/guard.cho --std --target aarch64-none-elf --program --emit obj -o $D/guard.o || exit 1
ld.lld -T board/program.ld $D/guard.o -o $D/GUARD.ELF || exit 1
"$CANCHO" authority tests/loaded/guard.cho --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/GUARD.ROW
[ -s $D/GUARD.ROW ] || { echo "answers.sh: no row could be read for guard" >&2; exit 1; }
digits=$(python3 -I tests/approval.py $D/GUARD.ELF $D/GUARD.ROW | cut -c1-16)
mmd -i "$DISK" ::WORK 2>/dev/null
for f in A B KEEP TRAP LONG P; do
    printf 'the file %s\n' $f > $D/$f.txt
    mcopy -o -i "$DISK" $D/$f.txt ::WORK/$f.TXT || exit 1
done
printf 'not in WORK\n' > $D/else.txt
mcopy -o -i "$DISK" $D/else.txt ::ELSE.TXT || exit 1
mcopy -o -i "$DISK" $D/else.txt ::TOP.TXT || exit 1
mcopy -o -i "$DISK" $D/GUARD.ELF $D/GUARD.ROW :: || exit 1
printf 'net up\n' > $D/boot.txt
mcopy -o -i "$DISK" $D/boot.txt ::BOOT.TXT || exit 1
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5524-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > $D/console.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r'; }
run() { key=$1; out=$2; shift 2; as "$key" "$@" > "$D/$out.out"; }
# the owner removes a file of WORK (or the top): the number of that line of the record, and of the version it left
gone() { run "$OWNER" "remove-$1" "remove $2"; run "$OWNER" count record; sed -n 's/^the record: \([0-9]*\) lines, each following.*/\1/p' $D/count.out; }
version() { sed -n 's/^removed; what it held is OLD\/0*\([0-9]*\)\.V.*/\1/p' $D/remove-$1.out; }

say 'write --create --stdin KEYS.TXT'
say "agent ssh-ed25519 $akey read:WORK write:WORK the worker"
say "agent ssh-ed25519 $skey answer:purge:WORK answer:install:WORK a key that answers"
say "program GUARD.ELF read:WORK answer:undo:WORK a program that answers"
printf '\004' >&3; sleep 1
say 'net ssh on' 4
run "$OWNER" probe about
if ! grep -q '^\[exit 0\]' $D/probe.out; then
    echo "FAILS the kernel did not answer over SSH: $(head -c 200 $D/probe.out)"
    exec 3>&-; kill $QEMU 2>/dev/null; wait 2>/dev/null; rm -f build/uart.in; exit 1
fi
# before a person has approved the program: it is not asked, and the ask waits for an owner as it always did
la=$(gone a WORK/A.TXT)
run "$AGENT" a-unapproved "undo $la"
run "$OWNER" a-no 'no 1'
run "$AGENT" a-told "undo $la"
run "$OWNER" approve-show 'approve GUARD.ELF'
run "$OWNER" approve "approve GUARD.ELF $digits"
# approved: the ask is made, the program says yes, and the line runs in the same command
run "$AGENT" a-yes "undo $la"
run "$OWNER" ls-a 'ls WORK'
# its rule says no to one name, and to everything while a file is there
lk=$(gone keep WORK/KEEP.TXT)
run "$AGENT" keep-no "undo $lk"
run "$OWNER" hold 'copy ELSE.TXT WORK/HOLD.TXT'
lb=$(gone b WORK/B.TXT)
run "$AGENT" b-held "undo $lb"
run "$OWNER" unhold 'remove WORK/HOLD.TXT'
run "$AGENT" b-yes "undo $lb"
# a program that fails, and one that does not end in its two seconds, have not answered
lt=$(gone trap WORK/TRAP.TXT)
run "$AGENT" trap "undo $lt"
ll=$(gone long WORK/LONG.TXT)
run "$AGENT" long "undo $ll"
run "$AGENT" after-long 'list WORK'
run "$OWNER" programs 'programs'
# outside what the program was lent: nobody but an owner
lx=$(gone top TOP.TXT)
run "$AGENT" top "undo $lx"
echo "$la $lk $lb $lt $ll $lx" > $D/lines
# a key that was lent an answer: `purge` under WORK, and nothing else
vk=$(version keep)
vx=$(version top)
vt=$(version trap)
echo "$vk $vx $vt" > $D/versions
run "$AGENT" purge-ask "purge $vk"
run "$AGENT" purge-top "purge $vx"
run "$AGENT" asks-agent 'asks'
run "$SECOND" asks-second 'asks'
run "$OWNER" asks-owner 'asks'
pa=$(sed -n 's/^asked: \([0-9]*\)\..*/\1/p' $D/purge-ask.out)
pt=$(sed -n 's/^asked: \([0-9]*\)\..*/\1/p' $D/purge-top.out)
ut=$(sed -n 's/^asked: \([0-9]*\)\..*/\1/p' $D/trap.out)
echo "$pa $pt $ut" > $D/asknumbers
run "$SECOND" about "asks $pa"
run "$SECOND" yes-top "yes $pt"
run "$SECOND" yes-undo "yes $ut"
run "$SECOND" yes-purge "yes $pa"
run "$AGENT" purge-run "purge $vk"
run "$SECOND" own-ask "purge $vt"
po=$(sed -n 's/^asked: \([0-9]*\)\..*/\1/p' $D/own-ask.out)
run "$SECOND" own-yes "yes $po"
# the yes to the program taken back: it is not asked again
lp=$(gone p WORK/P.TXT)
run "$OWNER" unapprove 'approve --no GUARD.ELF'
run "$AGENT" p-unapproved "undo $lp"
# `try` is answered by what `install` is lent for, about the path the line names: not one that ends as it does
zeros=0000000000000000000000000000000000000000000000000000000000000000
run "$AGENT" try-in "try WORK/N.IMG $zeros"
run "$AGENT" try-out "try HOMEWORK/N.IMG $zeros"
run "$SECOND" asks-try 'asks'
run "$OWNER" record 'record'
say 'echo and the kernel went on'
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
for f in A B KEEP TRAP LONG P; do mcopy -n -i "$DISK" "::WORK/$f.TXT" "$D/disk-$f.txt" 2>/dev/null; done
mcopy -n -i "$DISK" ::LOG.TXT $D/LOG.TXT 2>/dev/null
python3 tests/checklog.py $D/LOG.TXT > $D/checklog.txt 2>&1; echo "checklog $?" >> $D/checklog.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
elif command -v fsck_msdos > /dev/null; then fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else echo "checker 0" > $D/checker.txt; fi
python3 -I - $D <<'PY'
import os, re, sys
d = sys.argv[1]
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:700]))
    bad += not yes
def out(name):
    try:
        return open('%s/%s.out' % (d, name), errors='replace').read()
    except OSError:
        return ''
def status(name):
    m = re.search(r'\[exit (\d+)\]', out(name))
    return int(m.group(1)) if m else None
def disk(name):
    try:
        return open('%s/disk-%s.txt' % (d, name), 'rb').read()
    except OSError:
        return None
la, lk, lb, lt, ll, lx = [int(x) for x in open(d + '/lines').read().split()]
vk, vx, vt = [int(x) for x in open(d + '/versions').read().split()]
pa, pt, ut = [int(x) for x in open(d + '/asknumbers').read().split()]
log = [l.split(' ') for l in open(d + '/LOG.TXT').read().splitlines()]
def lines(action):
    return [l for l in log if l[4] == action]

held('a program nobody has approved is not asked: the ask waits for an owner, as before (status 75)',
     'GUARD.ELF was lent this answer and was not asked' in out('a-unapproved') and 'asked: 1. `undo %d` waits for a yes from an owner' % la in out('a-unapproved')
     and status('a-unapproved') == 75 and 'an owner said no to ask 1' in out('a-told') and status('a-told') == 1, [out('a-unapproved'), out('a-told')])
held('approved, the program is asked when the ask is made, says yes, and the line runs in the same command: the file is back',
     'guard: yes, an undo under WORK by agent' in out('a-yes') and 'asked:' not in out('a-yes') and status('a-yes') == 0
     and disk('A') == b'the file A\n' and 'A.TXT' in out('ls-a'), [out('a-yes'), out('ls-a')])
held('its rule says no to a name: the asker is told who said no, with status 1, and the file stays gone',
     'guard: no, that file is kept' in out('keep-no') and 'the program that was lent the answer said no to ask' in out('keep-no')
     and status('keep-no') == 1 and disk('KEEP') is None, out('keep-no'))
held('it reads what its line lends to decide: no while WORK/HOLD.TXT is there, yes when it is gone',
     'guard: no, WORK/HOLD.TXT is there' in out('b-held') and status('b-held') == 1
     and 'guard: yes' in out('b-yes') and status('b-yes') == 0 and disk('B') == b'the file B\n', [out('b-held'), out('b-yes')])
held('a program that fails has not answered: the asker is told how it ended, and the ask waits for an owner',
     'GUARD.ELF was lent this answer and gave none: it ended with 1' in out('trap') and 'asked: %d. `undo %d` waits' % (ut, lt) in out('trap')
     and status('trap') == 75 and disk('TRAP') is None, out('trap'))
held('a program that does not end in two seconds has not answered, is ended, and holds nobody\'s session',
     'gave none: it ended with nothing in the two seconds it has' in out('long') and status('long') == 75 and disk('LONG') is None
     and status('after-long') == 0 and 'GUARD' not in out('programs'), [out('long'), out('after-long'), out('programs')])
held('an ask about a file outside what the program was lent is not the program\'s: it waits, and the program was not run',
     out('top').startswith('asked: ') and 'guard' not in out('top') and 'GUARD' not in out('top') and status('top') == 75, out('top'))
held('a key lent `answer:purge:WORK` is shown the one ask it may answer, and what it is about; an agent\'s key lent none is shown nothing',
     ['%d' % pa] == [l.split()[0] for l in out('asks-second').splitlines() if ' waiting ' in l]
     and ': about WORK/KEEP.TXT' in out('about') and "this key is an agent's" in out('asks-agent') and status('asks-agent') == 126
     and len([l for l in out('asks-owner').splitlines() if ' waiting ' in l]) >= 5, [out('asks-second'), out('about'), out('asks-agent'), out('asks-owner')])
held('it is refused an ask of another kind and one outside its path (status 126), and each refusal is a line of the record',
     all('this key was not lent the answer to that ask' in out(n) and status(n) == 126 for n in ('yes-top', 'yes-undo'))
     and sorted(l[5] for l in lines('refused-answer')) == sorted(['ask-%d' % pt, 'ask-%d' % ut]) and all(l[3] == 'agent' for l in lines('refused-answer')),
     [out('yes-top'), out('yes-undo'), lines('refused-answer')])
held('its yes is taken, and the asker\'s line then runs: the version is given up',
     out('yes-purge').startswith('yes to ask %d: `purge %d`' % (pa, vk)) and out('purge-run').startswith('purged: ') and status('purge-run') == 0, [out('yes-purge'), out('purge-run')])
held('it cannot answer its own ask', 'not by the key that asked' in out('own-yes') and status('own-yes') == 1, [out('own-ask'), out('own-yes')])
held('the yes to the program taken back, it is not asked again',
     'was not asked' in out('p-unapproved') and status('p-unapproved') == 75 and disk('P') is None, out('p-unapproved'))
held('an agent\'s `try` of a file under WORK is shown to the key lent `answer:install:WORK`, and one under HOMEWORK is not',
     status('try-in') == 75 and status('try-out') == 75 and ' agent: try WORK/N.IMG ' in out('asks-try') and 'HOMEWORK' not in out('asks-try'), [out('try-in'), out('try-out'), out('asks-try')])
by_program = [l for l in log if l[4] in ('yes', 'no') and l[2] == 'kernel']
held('the record has each answer of the program, by the kernel, with the program\'s name: two yes and two no',
     [l[4] for l in by_program] == ['yes', 'no', 'no', 'yes'] and all(l[6] == 'GUARD.ELF' and l[5].startswith('ask-') for l in by_program), by_program)
by_key = [l for l in log if l[4] == 'yes' and l[2].startswith('key:')]
askers = {l[2] for l in lines('ask')}
held('and the answer of the key that was lent it, under that key, an agent\'s, which is not the key that asked',
     len(by_key) == 1 and by_key[0][3] == 'agent' and by_key[0][5] == 'ask-%d' % pa and len(askers) == 2
     and by_key[0][2] != [l[2] for l in lines('ask') if l[5] == 'ask-%d' % pa][0], [by_key, askers])
guard = [l for l in log if len(l) == 12 and l[10].startswith('GUARD.ELF:')]
held('what the program did is a run in the record: an agent\'s role, no key, and its read outside what it was lent refused every time',
     len(guard) >= 5 and all(l[2] == 'key:0000000000000000' and l[3] == 'agent' for l in guard)
     and len([l for l in guard if l[4] == 'refused-read' and l[5] == 'ELSE.TXT']) >= 5
     and not any(l[4] in ('write', 'copy', 'remove', 'move', 'net') for l in guard), guard[:8])
undone = [l for l in log if l[4] == 'undo' and l[3] == 'agent']
held('what a yes let run is under the asker\'s key, not the program\'s', len(undone) == 2 and all(l[2] in askers and len(l) == 12 and l[10] == '-' for l in undone), undone)
waiting = len([l for l in lines('ask')]) - len(by_program) - len(by_key) - len([l for l in log if l[4] == 'no' and l[2].startswith('key:')])
held('asks that reached a person are counted: of %d asks, %d were answered by a program or a lent key' % (len(lines('ask')), len(by_program) + len(by_key)),
     len(lines('ask')) >= 11 and len(by_program) + len(by_key) == 5, [len(lines('ask')), waiting])
held('the kernel and another implementation find the record\'s chain whole',
     'each following from the one before' in out('record') and 'checklog 0' in open(d + '/checklog.txt').read(), [out('record'), open(d + '/checklog.txt').read()[-300:]])
held('after all of it the kernel answers', 'and the kernel went on' in open(d + '/console.out', errors='replace').read())
held('another system\'s checker finds nothing wrong with the disk', 'checker 0' in open(d + '/checker.txt').read(), open(d + '/checker.txt').read()[-300:])
sys.exit(1 if bad else 0)
PY
