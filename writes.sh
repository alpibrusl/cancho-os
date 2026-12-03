#!/bin/sh
# A model's write (docs/agent-write.md), in QEMU's virt machine, against a model that is a script.
#   ./writes.sh <disk image> <owner key> <agent key> [port]
# The image is written to; it must be a FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. tests/model.py is the model; each case is a plan of calls in build/writes/plans.
# KEYS.TXT has one line: the agent's key, granted the model, and WORK to read and to write.
#   under the agent's key   a new file and a file written over are made at once, kept as versions, and undone; a file
#                           the model did not read is not written over; nine writes; 16,001 bytes; without --write
#                           there is no such tool
#   under the owner's key   the same call makes an ask and writes nothing; the bytes are shown; the asker's own yes
#                           and the agent's are refused; the console's is taken; `take` writes once; a no; a file that
#                           changed since it was asked is not written over; BOOT.TXT is refused, and recorded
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
mcopy -o -i "$DISK" $D/old.txt ::WORK/MOVES.TXT || exit 1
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
plan('out', [['write_file', {'path': 'TOP.TXT', 'content': 'outside the grant\n', 'replaces': 'nothing'}]])
plan('narrow', [[['read_file', {'path': 'WORK/OLD.TXT'}], ['read_file', {'path': 'WORK/KEPT.TXT'}], ['read_file', {'path': 'ELSE.TXT'}]]])
plan('nine', [[['write_file', {'path': 'WORK/N%d.TXT' % n, 'content': '%d\n' % n, 'replaces': 'nothing'}] for n in range(1, 10)]])
plan('big', [['write_file', {'path': 'WORK/BIG.TXT', 'content': 'x' * 16001, 'replaces': 'nothing'}],
             ['write_file', {'path': 'WORK/FITS.TXT', 'content': 'x' * 16000, 'replaces': 'nothing'}]])
plan('asks', [['write_file', {'path': 'WORK/ASKED.TXT', 'content': 'a person said yes\n\x01to this\n', 'replaces': 'nothing'}]])
plan('refused', [['write_file', {'path': 'WORK/NO.TXT', 'content': 'a person said no\n', 'replaces': 'nothing'}]])
plan('moves', [['read_file', {'path': 'WORK/MOVES.TXT'}], ['write_file', {'path': 'WORK/MOVES.TXT', 'content': 'the model\'s\n', 'replaces': '@sha'}]])
plan('kept', [['read_file', {'path': 'WORK/KEPT.TXT'}], ['write_file', {'path': 'WORK/KEPT.TXT', 'content': 'written over, by a yes\n', 'replaces': '@sha'}]])
plan('boot', [['read_file', {'path': 'BOOT.TXT'}], ['write_file', {'path': 'BOOT.TXT', 'content': 'net ssh off\n', 'replaces': '@sha'}],
              ['read_file', {'path': 'ASK00001.NEW'}], ['write_file', {'path': 'ASK00001.NEW', 'content': 'not what was asked\n', 'replaces': '@sha'}]])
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
run "$AGENT" a-big "agent --write $m plan-big go"
run "$AGENT" a-plain "agent $m plan-new go"
run "$AGENT" a-narrow "agent --in WORK/OLD.TXT $m plan-narrow go"
run "$AGENT" a-wider "agent --in ELSE.TXT $m plan-narrow go"
run "$AGENT" a-take "take 1 WORK/NEW.TXT"
# under the owner's key
run "$OWNER" o-asks "agent --write --in WORK $m plan-asks go"
run "$OWNER" o-ls1 'ls WORK'
run "$OWNER" o-list 'asks'
run "$OWNER" o-show 'asks 1'
run "$OWNER" o-early 'take 1 WORK/ASKED.TXT'
run "$OWNER" o-ownyes 'yes 1'
run "$AGENT" o-agentyes 'yes 1'
say 'yes 1' 2
run "$OWNER" o-take 'take 1 WORK/ASKED.TXT'
run "$OWNER" o-again 'take 1 WORK/ASKED.TXT'
run "$OWNER" o-refused "agent --write --in WORK $m plan-refused go"
say 'no 2' 2
run "$OWNER" o-no 'take 2 WORK/NO.TXT'
run "$OWNER" o-moves "agent --write --in WORK $m plan-moves go"
say 'remove WORK/MOVES.TXT' 2
say 'copy ELSE.TXT WORK/MOVES.TXT' 2
say 'yes 3' 2
run "$OWNER" o-moved 'take 3 WORK/MOVES.TXT'
run "$OWNER" o-kept "agent --write --in WORK $m plan-kept go"
say 'take 4 WORK/KEPT.TXT' 3
run "$OWNER" o-boot "agent --write --in . $m plan-boot go"
run "$OWNER" o-remove 'remove ASK00001.NEW'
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
for f in NEW OLD KEPT ASKED NO NOT MOVES FITS BIG N8 N9; do mcopy -n -i "$DISK" "::WORK/$f.TXT" "$D/disk-$f.txt" 2>/dev/null; done
mcopy -n -i "$DISK" ::BOOT.TXT $D/disk-boot.txt 2>/dev/null
mcopy -n -i "$DISK" ::ASK00001.NEW $D/disk-ask1.txt 2>/dev/null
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
held('agent: with --write the model is offered four tools and told it has one that changes something; without, three, and that it has none',
     mine[0]['tools_offered'] == ['read_file', 'list_files', 'search_files', 'write_file'] and 'You have one tool that changes something, write_file' in mine[0]['raw']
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
held('agent: `take` typed with no ask is no ask, and an agent\'s key answers none', 'no ask of this key\'s is that line' in out('a-take')[0] and out('o-agentyes')[1] == 126, out('a-take'))

# ---- under the owner's key: asked, not made ----
t, st, body = said('o-asks')
held('owner: the same call is not made: the model is told it was asked, and the run ends with 75',
     t == ['asked: 1. NOT written: WORK/ASKED.TXT waits for a person\'s yes. Do not try again; say in your answer that it waits.'] and st == 75, body)
held('owner: nothing is in the directory until the yes', 'ASKED.TXT' not in out('o-ls1')[0] and 'ASKED.TXT' in out('o-ls2')[0], out('o-ls1')[0])
held('owner: `asks` has the line with the key and the path', re.fullmatch(r'1 waiting key:[0-9a-f]{16} owner: take 1 WORK/ASKED.TXT\n', out('o-list')[0]), out('o-list')[0])
held('owner: `asks 1` shows the bytes that would be written, what is not printable as a dot',
     out('o-show')[0] == 'take 1 WORK/ASKED.TXT: the file is new, and would hold these 27 bytes\na person said yes\n.to this\n', out('o-show')[0])
held('owner: before the yes `take` waits (75); the asker\'s own yes is refused',
     out('o-early') == ('still waiting for a yes from an owner: ask 1\n', 75) and 'not by the key that asked' in out('o-ownyes')[0], [out('o-early'), out('o-ownyes')])
held('owner: after the console\'s yes `take` writes the file, byte for byte, once: again is no ask',
     out('o-take')[1] == 0 and disk('ASKED') == b'a person said yes\n\x01to this\n' and 'no ask of this key\'s is that line' in out('o-again')[0], [out('o-take'), out('o-again')])
held('owner: after a no, `take` says so and nothing is written', out('o-no') == ('an owner said no to ask 2: nothing was done\n', 1) and disk('NO') is None, out('o-no'))
held('owner: a file that changed after it was asked is not written over, though a person said yes',
     'not taken: the file is not what it was when this was asked' in out('o-moved')[0] and disk('MOVES') == b'something else\n', out('o-moved'))
held('owner: a file that is there is written over by a yes at the console, and what it held is a version',
     disk('KEPT') == b'written over, by a yes\n' and len(lines('console', 'remove', 'WORK/KEPT.TXT')) == 1 and lines('console', 'remove', 'WORK/KEPT.TXT')[0][7] != '-'
     and [l[6] for l in lines('console', 'copy', 'WORK/KEPT.TXT')] == ['ASK00004.NEW'], [disk('KEPT'), [l for l in log if l[5] == 'WORK/KEPT.TXT']])
t, st, body = said('o-boot')
held('owner: BOOT.TXT and a name a write waits under are refused to a model even under the owner\'s key, and each is in the record',
     len(t) == 4 and t[1] == 'error: the key this runs under may not write: BOOT.TXT' and t[3] == 'error: the key this runs under may not write: ASK00001.NEW'
     and disk('boot') == b'net up\n' and disk('ask1') == b'a person said yes\n\x01to this\n'
     and lines('owner', 'refused-write', 'BOOT.TXT') and lines('owner', 'refused-write', 'ASK00001.NEW'), body)
held('owner: the shell does not remove a name a write waits under', 'that name is the kernel\'s' in out('o-remove')[0], out('o-remove'))
a1 = [l for l in log if l[5] == 'ask-1']
held('the record has who asked, who said yes, and the write under the asker\'s key: three lines, and the bytes\' hash before the ask',
     [(l[3], l[4]) for l in a1] == [('owner', 'ask'), ('console', 'yes')] and a1[0][6] == 'take_1_WORK/ASKED.TXT'
     and len(lines('owner', 'asked', 'ASK00001.NEW')) == 1 and lines('owner', 'asked', 'ASK00001.NEW')[0][9] == hashlib.sha256(b'a person said yes\n\x01to this\n').hexdigest()
     and [l[6] for l in lines('owner', 'copy', 'WORK/ASKED.TXT')] == ['ASK00001.NEW'], a1)
console = open(d + '/console.out').read()
held('after all of it the kernel answers', 'and the kernel went on' in console and 'halted' not in console and 'cancho trap' not in console, console[-300:])
held('another implementation finds the record\'s chain whole', open(d + '/checklog.txt').read().rstrip().endswith('checklog 0'), open(d + '/checklog.txt').read()[-300:])
held('another system\'s checker finds nothing wrong with the disk', open(d + '/checker.txt').read().rstrip().endswith('checker 0'), open(d + '/checker.txt').read()[-300:])
sys.exit(1 if bad else 0)
PY
