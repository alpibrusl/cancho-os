#!/bin/sh
# A model's write (docs/agent-write.md), in QEMU's virt machine, against a model that is a script.
#   ./writes.sh <disk image> <owner key> <agent key> [port]
# The image is written to; it must be a FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. tests/model.py is the model; each case is a plan of calls in build/writes/plans.
# KEYS.TXT has one line: the agent's key, granted the model, and WORK to read and to write.
#   under the agent's key   a new file and a file written over are made at once, kept as versions, and undone; a file
#                           the model did not read is not written over; nine writes; 16,001 bytes; without --write
#                           there is no such tool
#   under the owner's key   the line is the lending (docs/independent.md): what `--out` names is written at once, with
#                           a version, and undone; a file beside it, or with no `--out`, is refused and recorded; one
#                           file can be what is named; nothing is asked of anyone; BOOT.TXT is refused, and recorded
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; PORT=${4:-8830}
akey=$(awk '{print $2}' "$AGENT.pub")
opts="-p 5523 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
D=build/writes
rm -rf $D; mkdir -p $D/plans
printf 'before\n' > $D/old.txt
printf 'something else\n' > $D/else.txt
mmd -i "$DISK" ::WORK 2>/dev/null
mcopy -o -i "$DISK" $D/old.txt ::WORK/OLD.TXT || exit 1
mcopy -o -i "$DISK" $D/old.txt ::WORK/KEPT.TXT || exit 1
printf 'one\ntwo "words"\nsame same\nend' > $D/part.txt
mcopy -o -i "$DISK" $D/part.txt ::WORK/PART.TXT || exit 1
mmd -i "$DISK" ::WORK/OUT 2>/dev/null
mcopy -o -i "$DISK" $D/old.txt ::WORK/OUT/OLD2.TXT || exit 1
mcopy -o -i "$DISK" $D/else.txt ::ELSE.TXT || exit 1
python3 -I - $D/plans <<'PY'
import json, sys
d = sys.argv[1]
def plan(name, calls):
    json.dump(calls, open('%s/%s.json' % (d, name), 'w'))
plan('new', [['write_file', {'path': 'WORK/NEW.TXT', 'content': 'made by a model\n', 'replaces': 'nothing'}]])
plan('over', [['read_file', {'path': 'WORK/OLD.TXT'}], ['write_file', {'path': 'WORK/OLD.TXT', 'content': 'after\n', 'replaces': '@sha'}]])
plan('blind', [['write_file', {'path': 'WORK/KEPT.TXT', 'content': 'never read\n', 'replaces': 'nothing'}],
               ['write_file', {'path': 'WORK/KEPT.TXT', 'content': 'never read\n', 'replaces': '0' * 64}],
               ['write_file', {'path': 'WORK/NOT.TXT', 'content': 'x\n', 'replaces': '0' * 64}]])
# a part of a file: changed where `old` is there once, and nowhere else (section 11)
plan('part', [['replace_text', {'path': 'WORK/PART.TXT', 'old': 'two "words"', 'new': 'three'}],
              ['replace_text', {'path': 'WORK/PART.TXT', 'old': 'same', 'new': 'x'}],
              ['replace_text', {'path': 'WORK/PART.TXT', 'old': 'not there', 'new': 'x'}],
              ['replace_text', {'path': 'WORK/PART.TXT', 'old': '', 'new': 'x'}],
              ['replace_text', {'path': 'WORK/NOT.TXT', 'old': 'a', 'new': 'x'}],
              ['replace_text', {'path': 'ELSE.TXT', 'old': 'something', 'new': 'x'}],
              ['replace_text', {'path': 'WORK/PART.TXT', 'old': 'one\n', 'new': 'y' * 16000}],
              ['replace_text', {'path': 'WORK/PART.TXT', 'old': 'end', 'new': ''}]])
plan('out', [['write_file', {'path': 'TOP.TXT', 'content': 'outside the grant\n', 'replaces': 'nothing'}]])
plan('narrow', [[['read_file', {'path': 'WORK/OLD.TXT'}], ['read_file', {'path': 'WORK/KEPT.TXT'}], ['read_file', {'path': 'ELSE.TXT'}]]])
plan('nine', [[['write_file', {'path': 'WORK/N%d.TXT' % n, 'content': '%d\n' % n, 'replaces': 'nothing'}] for n in range(1, 10)]])
plan('big', [['write_file', {'path': 'WORK/BIG.TXT', 'content': 'x' * 16001, 'replaces': 'nothing'}],
             ['write_file', {'path': 'WORK/FITS.TXT', 'content': 'x' * 16000, 'replaces': 'nothing'}]])
plan('lent', [['write_file', {'path': 'WORK/OUT/A.TXT', 'content': 'lent by the line\n', 'replaces': 'nothing'}],
              ['write_file', {'path': 'WORK/SIDE.TXT', 'content': 'beside what was lent\n', 'replaces': 'nothing'}]])
plan('lentover', [['read_file', {'path': 'WORK/OUT/OLD2.TXT'}], ['write_file', {'path': 'WORK/OUT/OLD2.TXT', 'content': 'after\n', 'replaces': '@sha'}]])
plan('onefile', [['write_file', {'path': 'WORK/ONE.TXT', 'content': 'the one named\n', 'replaces': 'nothing'}],
                 ['write_file', {'path': 'WORK/TWO.TXT', 'content': 'not named\n', 'replaces': 'nothing'}]])
plan('unlent', [['write_file', {'path': 'WORK/UNLENT.TXT', 'content': 'nobody lent this\n', 'replaces': 'nothing'}]])
plan('narrowout', [['write_file', {'path': 'WORK/OUT/B.TXT', 'content': 'inside\n', 'replaces': 'nothing'}],
                   ['write_file', {'path': 'WORK/NEW2.TXT', 'content': 'outside\n', 'replaces': 'nothing'}]])
plan('boot', [['read_file', {'path': 'BOOT.TXT'}], ['write_file', {'path': 'BOOT.TXT', 'content': 'net ssh off\n', 'replaces': '@sha'}]])
PY
printf 'net up\n' > $D/boot.txt
mcopy -o -i "$DISK" $D/boot.txt ::BOOT.TXT || exit 1
rm -f $D/asked.log
python3 tests/model.py "$PORT" $D/asked.log $D/old.txt $D/plans > $D/server.log 2>&1 &
SERVER=$!
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5523-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > $D/console.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r'; }
run() { key=$1; out=$2; shift 2; as "$key" "$@" > "$D/$out.out"; }

say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey net:10.0.0.1:$PORT read:WORK write:WORK the writer"
printf '\004' >&3; sleep 1
say 'net ssh on' 4
m="10.0.0.1 $PORT"
# under the agent's key
run "$AGENT" a-new "agent --write $m plan-new go"
run "$AGENT" a-over "agent --write $m plan-over go"
run "$OWNER" a-log1 'cat LOG.TXT'
line=$(awk '$6 == "write" && $7 == "WORK/OLD.TXT" {print $2}' $D/a-log1.out)
run "$OWNER" a-undo "undo $line"
run "$AGENT" a-out "agent --write $m plan-out go"
run "$AGENT" a-blind "agent --write $m plan-blind go"
run "$AGENT" a-nine "agent --write $m plan-nine go"
run "$AGENT" a-part "agent --write $m plan-part go"
run "$AGENT" a-big "agent --write $m plan-big go"
run "$AGENT" a-plain "agent $m plan-new go"
run "$AGENT" a-narrow "agent --in WORK/OLD.TXT $m plan-narrow go"
run "$AGENT" a-wider "agent --in ELSE.TXT $m plan-narrow go"
run "$AGENT" a-take "take 1 WORK/NEW.TXT"
run "$AGENT" a-narrowout "agent --write --out WORK/OUT $m plan-narrowout go"
# under the owner's key
run "$OWNER" o-lent "agent --in WORK --out WORK/OUT $m plan-lent go"
run "$OWNER" o-over "agent --out WORK/OUT $m plan-lentover go"
run "$OWNER" o-log1 'cat LOG.TXT'
oline=$(awk '$5 == "owner" && $6 == "write" && $7 == "WORK/OUT/OLD2.TXT" {print $2}' $D/o-log1.out)
run "$OWNER" o-undo "undo $oline"
run "$OWNER" o-one "agent --in WORK --out WORK/ONE.TXT $m plan-onefile go"
run "$OWNER" o-none "agent --write --in WORK $m plan-unlent go"
run "$OWNER" o-list 'asks'
run "$AGENT" o-agentyes 'yes 1'
run "$OWNER" o-boot "agent --out . $m plan-boot go"
run "$OWNER" o-ls2 'ls WORK'
run "$OWNER" o-log 'cat LOG.TXT'
say 'echo and the kernel went on'
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER 2>/dev/null
wait $SERVER 2>/dev/null
mcopy -n -i "$DISK" ::TOP.TXT $D/disk-TOP.txt 2>/dev/null
for f in OUT/A OUT/B OUT/OLD2; do mcopy -n -i "$DISK" "::WORK/$f.TXT" "$D/disk-$(basename $f).txt" 2>/dev/null; done
for f in PART NEW OLD KEPT NOT FITS BIG N8 N9 SIDE ONE TWO UNLENT NEW2; do mcopy -n -i "$DISK" "::WORK/$f.TXT" "$D/disk-$f.txt" 2>/dev/null; done
mcopy -n -i "$DISK" ::BOOT.TXT $D/disk-boot.txt 2>/dev/null
mcopy -n -i "$DISK" ::LOG.TXT $D/LOG.TXT 2>/dev/null
mdir -i "$DISK" ::OLD > $D/old-dir.txt 2>&1
python3 tests/checklog.py $D/LOG.TXT > $D/checklog.txt 2>&1; echo "checklog $?" >> $D/checklog.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
elif command -v fsck_msdos > /dev/null; then fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else echo "checker 0" > $D/checker.txt; fi
python3 -I - $D "$PORT" <<'PY'
import json, os, re, sys
d, port = sys.argv[1], int(sys.argv[2])
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:500]))
    bad += not yes
def out(name):
    text = open('%s/%s.out' % (d, name)).read()
    body, _, status = text.rpartition('[exit ')
    return body, int(status.split(']')[0])
def said(name):
    body, st = out(name)
    ls = [json.loads(l) for l in body.splitlines() if l.startswith('{')]
    ans = [l for l in ls if l.get('type') == 'answer']
    return (json.loads(ans[0]['text']) if ans else []), st, body
def disk(name):
    f = '%s/disk-%s.txt' % (d, name)
    return open(f, 'rb').read() if os.path.exists(f) else None
asked = [json.loads(l) for l in open(d + '/asked.log')]
log = [l.split('\t', 1)[-1].split(' ') for l in out('o-log')[0].splitlines()]
def lines(who, action, target):
    return [l for l in log if l[3] == who and l[4] == action and l[5] == target]

# ---- under an agent's key that is granted the directory: made at once ----
t, st, body = said('a-new')
held('agent: a new file is written at once, and the model is told it can be undone',
     t == ['written: WORK/NEW.TXT, 16 bytes. It can be undone.'] and st == 0 and disk('NEW') == b'made by a model\n', body)
mine = [a for a in asked if a['model'] == 'plan-new']
held('agent: with --write the model is offered five tools and told which two change something; without, three, and that it has none',
     mine[0]['tools_offered'] == ['read_file', 'list_files', 'search_files', 'write_file', 'replace_text'] and 'You have two tools that change something: replace_text' in mine[0]['raw']
     and mine[-2]['tools_offered'] == ['read_file', 'list_files', 'search_files'] and 'You have no tool that changes anything' in mine[-2]['raw'], [m['tools_offered'] for m in mine])
t, st, body = said('a-over')
sha = re.findall(r'sha256 ([0-9a-f]{64})', t[0]) if t else []
import hashlib
held('agent: a file read to its end is given with its SHA-256, and is written over when the model names that',
     len(t) == 2 and sha == [hashlib.sha256(b'before\n').hexdigest()] and t[1] == 'written: WORK/OLD.TXT, 6 bytes. It can be undone.', body)
w = lines('agent', 'write', 'WORK/OLD.TXT')
held('agent: the write is a line of the record under the agent\'s key, with the version it left',
     len(w) == 1 and w[0][7] == '1' and len(lines('agent', 'write', 'WORK/NEW.TXT')) == 1, w)
u, ust = out('a-undo')
held('agent: `undo` of that line puts the file back: it holds what it held, read by another tool',
     u.startswith('undone: line %s, write WORK/OLD.TXT' % (w[0][0] if w else '?')) and disk('OLD') == b'before\n', u)
t, st, body = said('a-blind')
held('agent: a file the model did not read is not written over, whatever it says it replaces; a name that is not there is new only with `nothing`',
     len(t) == 3 and all(x.startswith('error: WORK/KEPT.TXT is not what replaces says') for x in t[:2]) and t[2].startswith('error: WORK/NOT.TXT is not there')
     and not lines('agent', 'write', 'WORK/KEPT.TXT') and not os.path.exists(d + '/disk-NOT.txt'), body)
t, st, body = said('a-nine')
held('agent: nine writes asked in one answer: eight are made and the ninth is refused by the bound',
     len(t) == 9 and all(x.startswith('written: ') for x in t[:8]) and t[8] == 'error: no more writes in this run (8)' and disk('N8') == b'8\n' and disk('N9') is None, body)
t, st, body = said('a-big')
held('agent: 16,001 bytes are refused and 16,000 written', t == ['error: a file written here holds at most 16000 bytes, and that is 16001', 'written: WORK/FITS.TXT, 16000 bytes. It can be undone.']
     and disk('BIG') is None and disk('FITS') == b'x' * 16000, body[-300:])
t, st, body = said('a-part')
held('agent: a part of a file is changed where the text is there once, and every other byte stays; twice, not at all, nothing, too long, no file and a file outside the grant change nothing',
     len(t) == 8 and t[0] == 'written: WORK/PART.TXT, 23 bytes. It can be undone.' and 'more than once' in t[1] and 'does not hold old' in t[2]
     and t[3].startswith('error: old is needed') and t[4].startswith('error: no file of that name') and 'may not read: ELSE.TXT' in t[5] and 'at most 16000 bytes' in t[6]
     and t[7] == 'written: WORK/PART.TXT, 20 bytes. It can be undone.' and disk('PART') == b'one\nthree\nsame same\n'
     and len(lines('agent', 'write', 'WORK/PART.TXT')) == 2, [body, disk('PART')])
t, st, body = said('a-plain')
held('agent: without --write there is no such tool', t == ['error: there is no such tool'], body)
t, st, body = said('a-out')
held('agent: outside its grant nothing is written: the kernel refuses, and the record has it',
     len(t) == 1 and 'may not' in t[0] and disk('boot') == b'net up\n' and not os.path.exists(d + '/disk-TOP.txt'), body)
t, st, body = said('a-narrow')
held('agent: `--in` narrows an agent\'s key: of two files it is granted the run reads the one it was given, and it is given nothing the key is not',
     len(t) == 3 and t[0].startswith('before\n') and t[1] == 'error: WORK/KEPT.TXT is outside what this run was given (--in WORK/OLD.TXT). Only the person who started it can widen that.'
     and t[2].startswith('error: ELSE.TXT is outside') and lines('agent', 'refused-read', 'WORK/KEPT.TXT') and lines('agent', 'refused-read', 'ELSE.TXT'), body)
held('agent: an `--in` the key does not cover is refused when typed, and nothing is sent to the model',
     'agent.reach' in out('a-wider')[0] and 'ELSE.TXT' in out('a-wider')[0] and out('a-wider')[1] == 1 and '"type":"model"' not in out('a-wider')[0], out('a-wider'))
held('agent: `take` is no line any more (0.0.89): the key is told what it is told of any line that is no tool, and it answers no ask', "this key is an agent's" in out('a-take')[0] and out('a-take')[1] == 126 and out('o-agentyes')[1] == 126, out('a-take'))

t, st, body = said('a-narrowout')
held('agent: `--out` narrows where an agent\'s key writes: inside it the file is written, beside it (though the key is granted that) it is not',
     len(t) == 2 and t[0] == 'written: WORK/OUT/B.TXT, 7 bytes. It can be undone.' and t[1].startswith('error: WORK/NEW2.TXT is not written: it is outside where this run was given to write (--out WORK/OUT)')
     and disk('B') == b'inside\n' and disk('NEW2') is None, body)

# ---- under the owner's key: the line is the lending, and nobody is asked ----
t, st, body = said('o-lent')
held('owner: what the line named with --out is written at once, and the run ends with 0',
     len(t) == 2 and t[0] == 'written: WORK/OUT/A.TXT, 17 bytes. It can be undone.' and st == 0 and disk('A') == b'lent by the line\n', body)
held('owner: a file beside it, which the run may read, is not written, and the model is told why and who can widen it',
     len(t) == 2 and t[1] == 'error: WORK/SIDE.TXT is not written: it is outside where this run was given to write (--in WORK, --out WORK/OUT), or it is one of the kernel\'s own names. Only whoever started the run can widen what it was given.'
     and disk('SIDE') is None and any(l[3] == 'owner' and l[4] == 'refused-write' and 'SIDE.TXT' in l[5] for l in log), [t[1:], [l for l in log if 'SIDE' in l[5]]])
t, st, body = said('o-over')
w = lines('owner', 'write', 'WORK/OUT/OLD2.TXT')
held('owner: --out lends reading there too: a file read to its end is written over, a line of the record under the owner\'s key with the version it left',
     len(t) == 2 and t[1] == 'written: WORK/OUT/OLD2.TXT, 6 bytes. It can be undone.' and len(w) == 1 and w[0][7] != '-', [body, w])
u, ust = out('o-undo')
held('owner: `undo` of that line puts the file back, read by another tool', u.startswith('undone: line %s, write WORK/OUT/OLD2.TXT' % (w[0][0] if w else '?')) and disk('OLD2') == b'before\n', u)
t, st, body = said('o-one')
held('owner: one file can be what is named: it is written, and the file beside it is not',
     len(t) == 2 and t[0] == 'written: WORK/ONE.TXT, 14 bytes. It can be undone.' and t[1].startswith('error: WORK/TWO.TXT is not written')
     and disk('ONE') == b'the one named\n' and disk('TWO') is None, body)
t, st, body = said('o-none')
held('owner: with --write and no --out nothing was lent: the write is refused, recorded, and the run ends with 0 and not with an ask',
     len(t) == 1 and t[0].startswith('error: WORK/UNLENT.TXT is not written') and st == 0 and disk('UNLENT') is None
     and any(l[3] == 'owner' and l[4] == 'refused-write' and 'UNLENT.TXT' in l[5] for l in log), body)
held('owner: after all of it nothing waits for anyone: `asks` has no line, and no line of the record is an ask',
     'take' not in out('o-list')[0] and 'waiting' not in out('o-list')[0] and not any(l[4] in ('ask', 'asked', 'yes', 'no') for l in log), out('o-list')[0])
t, st, body = said('o-boot')
held('owner: BOOT.TXT is refused to a model even in a run given the whole disk to write, and it is in the record',
     len(t) == 2 and t[1].startswith('error: BOOT.TXT is not written') and disk('boot') == b'net up\n' and lines('owner', 'refused-write', 'BOOT.TXT'), body)
console = open(d + '/console.out').read()
held('after all of it the kernel answers', 'and the kernel went on' in console and 'halted' not in console and 'cancho trap' not in console, console[-300:])
held('another implementation finds the record\'s chain whole', open(d + '/checklog.txt').read().rstrip().endswith('checklog 0'), open(d + '/checklog.txt').read()[-300:])
held('another system\'s checker finds nothing wrong with the disk', open(d + '/checker.txt').read().rstrip().endswith('checker 0'), open(d + '/checker.txt').read()[-300:])
sys.exit(1 if bad else 0)
PY
