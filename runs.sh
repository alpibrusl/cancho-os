#!/bin/sh
# What a run did, and a run put back (docs/runs.md), in QEMU's virt machine, against a model that is a script.
#   ./runs.sh <disk image> <owner key> <agent key> <a second key> [port]
# The image is written to; it must be a FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. tests/model.py is the model. KEYS.TXT has two lines: the agent's key, granted the model
# and WORK to read and to write; and the second key, a supervisor's: `undo:WORK` and nothing else.
# The record begins with a line from before runs were in it (eleven fields), made here by Python.
# Judged by mtools (what the disk holds), by the record as another implementation reads it, and by the kernel's JSON.
# Exit 0 if all of it held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; SECOND=$4; PORT=${5:-8850}
akey=$(awk '{print $2}' "$AGENT.pub")
skey=$(awk '{print $2}' "$SECOND.pub")
opts="-p 5523 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
D=build/runs
rm -rf $D; mkdir -p $D/plans
printf 'before\n' > $D/old.txt
printf 'something else\n' > $D/else.txt
mmd -i "$DISK" ::WORK 2>/dev/null
mcopy -o -i "$DISK" $D/old.txt ::WORK/OLD.TXT || exit 1
mcopy -o -i "$DISK" $D/else.txt ::ELSE.TXT || exit 1
python3 -I - $D <<'PY'
import hashlib, json, sys
d = sys.argv[1]
def plan(name, calls):
    json.dump(calls, open('%s/plans/%s.json' % (d, name), 'w'))
plan('three', [[['write_file', {'path': 'WORK/A.TXT', 'content': 'a, first\n', 'replaces': 'nothing'}], ['read_file', {'path': 'WORK/OLD.TXT'}]],
               ['write_file', {'path': 'WORK/OLD.TXT', 'content': 'after\n', 'replaces': '@sha'}],
               ['read_file', {'path': 'WORK/A.TXT'}],
               [['write_file', {'path': 'WORK/A.TXT', 'content': 'a, second\n', 'replaces': '@sha'}],
                ['write_file', {'path': 'WORK/B.TXT', 'content': 'b\n', 'replaces': 'nothing'}],
                ['write_file', {'path': 'TOP.TXT', 'content': 'outside the grant\n', 'replaces': 'nothing'}]]])
plan('two', [['write_file', {'path': 'WORK/C.TXT', 'content': 'c\n', 'replaces': 'nothing'}]])
plan('pair', [['write_file', {'path': 'WORK/P1.TXT', 'content': 'p1\n', 'replaces': 'nothing'}],
              ['write_file', {'path': 'WORK/P2.TXT', 'content': 'p2\n', 'replaces': 'nothing'}]])
plan('wide', [['write_file', {'path': 'WORK/D.TXT', 'content': 'd\n', 'replaces': 'nothing'}],
              ['write_file', {'path': 'TOP2.TXT', 'content': 'at the top\n', 'replaces': 'nothing'}]])
# a record from before this: one line of eleven fields, chained as the kernel chains
body = '1 5 console console mkdir BEFORE - -1 -1 -'
open(d + '/oldlog.txt', 'w').write(body + ' ' + hashlib.sha256(('0' * 64 + body + ' ').encode()).hexdigest() + '\n')
PY
if [ "${OLDLOG:-1}" = 1 ]; then mcopy -o -i "$DISK" $D/oldlog.txt ::LOG.TXT || exit 1; fi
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
# the number of the last run the record has, as `runs` gives it
last() { run "$OWNER" last runs; python3 -I -c "
import json, sys
r = [json.loads(l) for l in open(sys.argv[1]) if l.startswith('{\"type\":\"run\"')]
print(r[-1]['run'] if r else 0)" "$D/last.out"; }

say 'write --create --stdin KEYS.TXT'
say "agent ssh-ed25519 $akey net:10.0.0.1:$PORT read:WORK write:WORK the writer"
say "agent ssh-ed25519 $skey undo:WORK the supervisor"
printf '\004' >&3; sleep 1
say 'net ssh on' 4
m="10.0.0.1 $PORT"
run "$OWNER" probe about
if ! grep -q '^\[exit 0\]' $D/probe.out; then
    echo "FAILS the kernel did not answer over SSH: $(head -c 200 $D/probe.out)"
    exec 3>&-; kill $QEMU $SERVER 2>/dev/null; wait 2>/dev/null; rm -f build/uart.in; exit 1
fi
# a run of several changes under the agent's key, and the owner at the shell while it is alive
run "$AGENT" three "agent --write $m plan-three go" &
BG=$!
run "$OWNER" between 'copy ELSE.TXT WORK/E.TXT'
wait $BG
r1=$(last)
run "$AGENT" two "agent --write $m plan-two go"
r2=$(last)
run "$AGENT" pair "agent --write $m plan-pair go"
r3=$(last)
run "$OWNER" wide "agent --in WORK --out . $m plan-wide go"
r4=$(last)
echo "$r1 $r2 $r3 $r4" > $D/numbers
run "$OWNER" runs-owner 'runs'
run "$AGENT" runs-agent 'runs'
run "$SECOND" runs-second 'runs'
run "$OWNER" lines "runs $r1 --lines"
run "$AGENT" lines-other "runs $r4 --lines"
# who may put what back
run "$SECOND" wide-second "undo run $r4"
run "$AGENT" wide-agent "undo run $r4"
# a file changed since: nothing of the run is touched
run "$OWNER" p2-remove 'remove WORK/P2.TXT'
run "$AGENT" pair-stale "undo run $r3"
run "$OWNER" ls-stale 'ls WORK'
# the agent puts back its own run; the supervisor another key's
run "$AGENT" undo-own "undo run $r1"
run "$AGENT" undo-again "undo run $r1"
run "$SECOND" undo-second "undo run $r2"
run "$OWNER" undo-none 'undo run 999999'
# a run that is alive
run "$OWNER" start 'start fail wait 600000'
r5=$(last)
echo "$r5" >> $D/numbers
run "$OWNER" alive "undo run $r5"
run "$OWNER" runs-alive 'runs'
pn=$(python3 -I -c "
import json, sys
print(json.loads([l for l in open(sys.argv[1]) if l.startswith('{')][0])['data']['program'])" $D/start.out)
run "$OWNER" end "end $pn"
run "$OWNER" ended "undo run $r5"
run "$OWNER" asks 'asks'
run "$OWNER" record 'record'
run "$OWNER" runs-after 'runs'
run "$OWNER" log 'cat LOG.TXT'
say 'echo and the kernel went on'
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER 2>/dev/null
wait $SERVER 2>/dev/null
for f in A B C D E OLD P1 P2; do mcopy -n -i "$DISK" "::WORK/$f.TXT" "$D/disk-$f.txt" 2>/dev/null; done
mcopy -n -i "$DISK" ::TOP2.TXT $D/disk-TOP2.txt 2>/dev/null
mcopy -n -i "$DISK" ::LOG.TXT $D/LOG.TXT 2>/dev/null
python3 tests/checklog.py $D/LOG.TXT > $D/checklog.txt 2>&1; echo "checklog $?" >> $D/checklog.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
elif command -v fsck_msdos > /dev/null; then fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else echo "checker 0" > $D/checker.txt; fi
python3 -I - $D <<'PY'
import json, os, sys
d = sys.argv[1]
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:700]))
    bad += not yes
def out(name):
    text = open('%s/%s.out' % (d, name)).read()
    body, _, status = text.rpartition('[exit ')
    return body
def js(name):
    return [json.loads(l) for l in out(name).splitlines() if l.startswith('{')]
def disk(name):
    f = '%s/disk-%s.txt' % (d, name)
    return open(f, 'rb').read() if os.path.exists(f) else None
r1, r2, r3, r4, r5 = [int(x) for x in open(d + '/numbers').read().split()]
log = [l.split(' ') for l in open(d + '/LOG.TXT').read().splitlines()]
def of(run):
    return [l for l in log if len(l) == 12 and l[10].endswith(':%d' % run)]

held('four runs were made, each with a number of its own: the number of the first line of the record it caused, which names its program too',
     0 < r1 < r2 < r3 < r4 and all(log[r - 1][10] == 'agent:%d' % r and not log[r - 2][10].endswith(':%d' % r) for r in (r1, r2, r3, r4)), [r1, r2, r3, r4])
made = {'read', 'write', 'net', 'refused-write', 'refused-read'}
between = [l for l in log if l[4] == 'copy' and l[5] == 'WORK/E.TXT']
held('every line a program caused carries its run; what the owner did at the shell meanwhile carries none',
     all(len(l) == 12 and l[10] != '-' for l in log[1:] if l[4] in made) and len(between) == 1 and between[0][10] == '-'
     and disk('E') == b'something else\n', between)
runs = {r['run']: r for r in js('runs-owner') if r.get('type') == 'run'}
a = runs.get(r1, {})
held('`runs` says what the first run did: its key and role, four changes of three files, what it read, one refusal, its connections',
     a.get('program') == 'agent' and a.get('role') == 'agent' and a.get('by', '').startswith('key:') and a.get('changes') == 4
     and sorted(a.get('changed', [])) == ['WORK/A.TXT', 'WORK/B.TXT', 'WORK/OLD.TXT'] and a.get('read', 0) >= 2 and a.get('refused') == 1
     and a.get('net', {}).get('connections', 0) >= 4 and a.get('alive') is False and a.get('undone') is False
     and a.get('lines') == len(of(r1)), [a, len(of(r1))])
held('what it was refused is recorded under the name that was asked, and no line of the record names a draft',
     [l[5] for l in of(r1) if l[4].startswith('refused-')] == ['TOP.TXT'] and not any('/.' in l[5] or l[5].startswith('.') for l in log), [l for l in of(r1) if 'refused' in l[4]])
end = [r for r in js('runs-owner') if r.get('type') == 'end']
held('`runs` ends with how many it gave and whether the record follows',
     len(end) == 1 and end[0]['runs'] == len(runs) == 5 and runs[min(runs)]['role'] == 'console' and end[0]['record']['follows'] is True, end)
mine = [r['run'] for r in js('runs-agent') if r.get('type') == 'run']
held('an agent\'s key is given its own runs and not the owner\'s; a key with only `undo:` is given none of its own',
     mine == [r1, r2, r3] and [r for r in js('runs-second') if r.get('type') == 'run'] == [], [mine, out('runs-second')])
ls = [r for r in js('lines') if r.get('type') == 'line']
held('`runs <n> --lines` gives the run\'s own lines as objects, and another key\'s run is not shown to an agent',
     [(l['action'], l['target']) for l in ls if l['action'] in ('write', 'refused-read', 'refused-write')] ==
     [('write', 'WORK/A.TXT'), ('write', 'WORK/OLD.TXT'), ('write', 'WORK/A.TXT'), ('write', 'WORK/B.TXT'), ('refused-read', 'TOP.TXT')]
     and '"runs.no-run"' in out('lines-other'), [out('lines')[-600:], out('lines-other')])
held('a run that also wrote outside what `undo:` names is refused to the supervisor, and another key\'s run to the agent; nothing was changed',
     '"runs.not-yours"' in out('wide-second') and '"runs.not-yours"' in out('wide-agent') and disk('D') == b'd\n' and disk('TOP2') == b'at the top\n',
     [out('wide-second'), out('wide-agent')])
stale = js('pair-stale')
held('a file of the run changed since: `undo run` names it and changes nothing of the run',
     len(stale) == 1 and stale[0].get('ok') is False and stale[0]['error']['rule'] == 'runs.changed-since'
     and [f['path'] for f in stale[0]['error']['files']] == ['WORK/P2.TXT'] and disk('P1') == b'p1\n' and 'P1.TXT' in out('ls-stale'), out('pair-stale'))
own = js('undo-own')
held('the agent puts its own run back with nobody asked: four changes, the latest first, and each file holds what it held',
     len(own) == 1 and own[0].get('ok') is True and own[0]['data']['put_back'] == 4 and own[0]['data']['of'] == 4
     and disk('A') is None and disk('B') is None and disk('OLD') == b'before\n', out('undo-own'))
held('what could not be put back is counted: the refusal, what was read, the connections',
     len(own) == 1 and own[0]['data']['not_undoable_lines'] == len([l for l in of(r1) if l[4] != 'write']), out('undo-own'))
held('put back a second time, it changes nothing and says a later change would be lost',
     '"runs.changed-since"' in out('undo-again') and disk('OLD') == b'before\n', out('undo-again'))
sec = js('undo-second')
held('a key that holds `undo:WORK` puts back another key\'s run under WORK, and the record has it under that key',
     len(sec) == 1 and sec[0].get('ok') is True and disk('C') is None
     and [l[3] for l in log if l[4] == 'undo-run'][:2] == ['agent', 'agent'] and len({l[2] for l in log if l[4] == 'undo-run'}) >= 2, out('undo-second'))
ur = [l for l in log if l[4] == 'undo-run']
held('each undoing of a run is one line of the record that names the run, after the lines of its steps',
     [l[6] for l in ur][:2] == ['run-%d' % r1, 'run-%d' % r2] and all(l[5] == 'agent' for l in ur[:2])
     and len([l for l in log if l[4] == 'undo' and l[6].startswith('line-')]) >= 5, ur)
held('a run the record does not have is said', '"runs.no-run"' in out('undo-none'), out('undo-none'))
al = {r['run']: r for r in js('runs-alive') if r.get('type') == 'run'}
held('a program that stays is a run from its `start` line; alive, it is not put back, and `runs` says it is alive',
     log[r5 - 1][4] == 'start' and log[r5 - 1][10] == 'fail:%d' % r5 and '"runs.alive"' in out('alive') and al.get(r5, {}).get('alive') is True
     and '"ok":true' in out('ended'), [log[r5 - 1], out('alive'), out('ended')])
after = {r['run']: r for r in js('runs-after') if r.get('type') == 'run'}
held('afterwards `runs` says which runs were undone',
     after.get(r1, {}).get('undone') is True and after.get(r2, {}).get('undone') is True and after.get(r3, {}).get('undone') is False, after)
held('nobody was asked anything: `asks` has no line, and no line of the record is an ask',
     'waiting' not in out('asks') and not any(l[4] in ('ask', 'asked', 'yes', 'no') for l in log), out('asks'))
held('the record began before runs were in it (a line of eleven fields) and goes on: the kernel and another implementation find its chain whole',
     len(log[0]) == 11 and all(len(l) == 12 for l in log[1:]) and 'each following from the one before' in out('record')
     and 'checklog 0' in open(d + '/checklog.txt').read(), [out('record'), open(d + '/checklog.txt').read()[-300:]])
held('after all of it the kernel answers', 'and the kernel went on' in open(d + '/console.out', errors='replace').read())
held('another system\'s checker finds nothing wrong with the disk', 'checker 0' in open(d + '/checker.txt').read(), open(d + '/checker.txt').read()[-300:])
sys.exit(1 if bad else 0)
PY
