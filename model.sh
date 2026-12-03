#!/bin/sh
# An agent's loop as a program (docs/agent.md, slice 1), in QEMU's virt machine, against a model that is a script.
#   ./model.sh <disk image> <owner key> <agent key> [port]
# The image is written to; it must be a FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. tests/model.py is the model, on `port` (8790 if not given) of this machine, which the board
# reaches at 10.0.0.1; what it does is chosen by the model's name. KEYS.TXT has one line: the agent's key, with no grant.
# Then, with OpenSSH's client, as the owner unless said:
#   reads     the model asks for HELLO.TXT, the board reads it, and the model's next request carries its bytes;
#   lists     the same for the top directory;
#   unknown   a tool the program does not have: the model is told, and goes on;
#   and what must be refused, each with its rule: a model that never answers but with tools (agent.too-many-steps), an
#   answer cut for length (agent.cut-off), a server's 500 (agent.model-refused), a body that is no answer
#   (agent.not-an-answer), 2 MB (agent.answer-too-large), a connection closed with nothing said (agent.not-an-answer),
#   a port nobody listens on (agent.no-model), too few words (agent.usage), and the agent's key, which has no `net:`
#   grant (net.not-granted, and no request reaches the model);
#   `--format text` gives a person's lines; the record has a line for each connection.
# Not shown here: a model that says nothing for ten minutes (agent.no-answer).
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3; PORT=${4:-8790}
NOBODY=$((PORT + 1))
akey=$(awk '{print $2}' "$AGENT.pub")
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
mkdir -p build/model
printf 'agents first\nlent, not given\n' > build/model/hello.txt
mcopy -o -i "$DISK" build/model/hello.txt ::HELLO.TXT || exit 1
# a file of 260 lines (about 9 KB) to be read in pieces, and a directory of three files to be searched
python3 -c "
open('build/model/long.txt', 'w').write(''.join('line %04d of a file that is read in pieces\n' % n for n in range(1, 261)))
open('build/model/a.txt', 'w').write('nothing here\nthe needle in the first file\nnor here\n')
open('build/model/b.txt', 'w').write('a Needle In capitals does not count\n' + 'x' * 400 + ' needle in a long line\n')
open('build/model/c.txt', 'w').write('no such thing\n')
"
mmd -i "$DISK" ::FIND 2>/dev/null
mcopy -o -i "$DISK" build/model/long.txt ::LONG.TXT || exit 1
mcopy -o -i "$DISK" build/model/a.txt ::FIND/A.TXT || exit 1
mcopy -o -i "$DISK" build/model/b.txt ::FIND/B.TXT || exit 1
mcopy -o -i "$DISK" build/model/c.txt ::FIND/C.TXT || exit 1
rm -f build/model/asked.log
python3 tests/model.py "$PORT" build/model/asked.log build/model/hello.txt > build/model/server.log 2>&1 &
SERVER=$!
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > build/model/console.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r'; }

say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey one with no grant"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
for m in reads lists unknown pages searches edges loops cut refuses garbage big hangs-up; do
    as "$OWNER" "agent --in . 10.0.0.1 $PORT $m What is in HELLO.TXT?" > "build/model/$m.out"
done
as "$OWNER" "agent --in . 10.0.0.1 $NOBODY reads What is in HELLO.TXT?" > build/model/nobody.out
as "$OWNER" "agent 10.0.0.1 $PORT" > build/model/usage.out
as "$OWNER" "agent --in . --format text 10.0.0.1 $PORT reads What is in HELLO.TXT?" > build/model/text.out
# a run's reach (docs/reach.md): the one file, named; nothing named; another directory named
as "$OWNER" "agent --in HELLO.TXT 10.0.0.1 $PORT reads What is in HELLO.TXT?" > build/model/reach-file.out
as "$OWNER" "agent 10.0.0.1 $PORT unknown-read What is in HELLO.TXT?" > build/model/reach-none.out
as "$OWNER" "agent --in FIND --in LONG.TXT 10.0.0.1 $PORT unknown-read What is in HELLO.TXT?" > build/model/reach-other.out
as "$OWNER" "agent --in FIND --in LONG.TXT --in A --in B --in HELLO.TXT 10.0.0.1 $PORT reads What is in HELLO.TXT?" > build/model/reach-five.out
# over a minute after the board started, so that who the run's key is is read again while it runs (run.regrant)
sleep 62
as "$OWNER" "agent --in HELLO.TXT 10.0.0.1 $PORT reads What is in HELLO.TXT?" > build/model/reach-late.out
before=$(wc -l < build/model/asked.log)
as "$AGENT" "agent 10.0.0.1 $PORT reads What is in HELLO.TXT?" > build/model/nogrant.out
after=$(wc -l < build/model/asked.log)
as "$OWNER" 'cat LOG.TXT' > build/model/log.out
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER 2>/dev/null
wait $SERVER 2>/dev/null
ok=0
python3 -I - build/model "$PORT" "$NOBODY" <<'EOF' || ok=1
import json, sys
d, port, nobody = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
bad = 0
def lines(name):
    text = open('%s/%s.out' % (d, name)).read()
    body, _, status = text.rpartition('[exit ')
    out = []
    for l in body.splitlines():
        l = l.strip()
        if l.startswith('{'):
            out.append(json.loads(l))
    return out, int(status.split(']')[0]), body
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:300]))
    bad += not yes
def refused(name, rule, status=1):
    ls, st, body = lines(name)
    errs = [l for l in ls if l.get('type') == 'error']
    end = ls[-1] if ls else {}
    held('%s: refused as %s, and ends not ok with status %d' % (name, rule, status),
         len(errs) == 1 and errs[0]['error']['rule'] == rule and errs[0]['error'].get('hint') and end.get('type') == 'end'
         and end.get('ok') is False and end.get('schema') == 'agent.v1' and st == status, body)
    return ls
# the file read, and its bytes in the model's next request
ls, st, body = lines('reads')
hello = open(d + '/hello.txt').read()
held('reads: the first line says where what is read goes', ls and ls[0] == {'type': 'model', 'host': '10.0.0.1', 'port': port, 'model': 'reads', 'reads_go_there': True}, body)
tool = [l for l in ls if l.get('type') == 'tool']
held('reads: one tool line, read_file of HELLO.TXT, its bytes counted, not cut',
     tool == [{'type': 'tool', 'step': 1, 'name': 'read_file', 'args': {'path': 'HELLO.TXT'}, 'bytes': len(hello), 'cut': False}], body)
ans = [l for l in ls if l.get('type') == 'answer']
held('reads: the answer is the model\'s, made from the file', ans == [{'type': 'answer', 'step': 2, 'text': 'the file says: ' + hello.strip()}], body)
held('reads: the end line', ls[-1] == {'type': 'end', 'ok': True, 'command': 'agent', 'schema': 'agent.v1', 'steps': 2, 'tokens': 122, 'tools': 1} and st == 0, body)
asked = [json.loads(l) for l in open(d + '/asked.log')]
mine = [a for a in asked if a['model'] == 'reads']
held('reads: the model was asked twice at /v1/chat/completions, offered the three tools, and the second request ends with the file\'s bytes',
     len(mine) >= 2 and mine[0]['path'] == '/v1/chat/completions' and mine[0]['tools_offered'] == ['read_file', 'list_files', 'search_files']
     and mine[0]['role'] == 'user' and mine[1]['role'] == 'tool' and mine[1]['last'] == hello, mine[:2])
told = open('docs/agent.md').read().split('```text\n')[-1].split('\n```')[0]
sys0 = json.loads(mine[0]['raw'])['messages'][0] if mine else {}
held('reads: the first request\'s system message is the text of docs/agent.md, section 11',
     sys0.get('role') == 'system' and sys0.get('content') == told + '\n\nThis run was given: --in .. A file outside that is refused, whoever asks and however often.', sys0)
# a run's reach
ls, st, body = lines('reach-file')
ans = [l for l in ls if l.get('type') == 'answer']
log = open(d + '/log.out').read()
held('reach: a run given the one file reads it, with nothing refused and no yes, and the record has that it was read',
     st == 0 and ans == [{'type': 'answer', 'step': 2, 'text': 'the file says: ' + hello.strip()}] and ' owner read HELLO.TXT ' in log, [body, log[-400:]])
ls, st, body = lines('reach-late')
ans = [l for l in ls if l.get('type') == 'answer']
held('reach: a run keeps what its line lent it when its key is read again, a minute on (found on the board, 0.0.86)',
     st == 0 and ans == [{'type': 'answer', 'step': 2, 'text': 'the file says: ' + hello.strip()}], body)
ls, st, body = lines('reach-none')
ans = [l for l in ls if l.get('type') == 'answer']
held('reach: under the owner\'s key a run given nothing reads nothing, and the refusal is in the record',
     st == 0 and len(ans) == 1 and ans[0]['text'] == 'the board said: error: the key this runs under may not read: HELLO.TXT. If a person started this run, it reads only what its line names with --in.' and ' owner refused-read HELLO.TXT ' in log, body)
ls, st, body = lines('reach-other')
ans = [l for l in ls if l.get('type') == 'answer']
held('reach: a file outside what the run was given is refused, and the model is told what it was given and who can widen it',
     st == 0 and len(ans) == 1 and ans[0]['text'] == 'the board said: error: HELLO.TXT is outside what this run was given (--in FIND, --in LONG.TXT). Only the person who started it can widen that.', body)
ls, st, body = lines('reach-five')
held('reach: a fifth --in, which a run cannot hold, is refused when typed: the run is given nothing, and nothing is sent',
     st == 1 and 'agent.reach' in body and '"type":"model"' not in body, body)
ls, st, body = lines('lists')
ans = [l for l in ls if l.get('type') == 'answer']
held('lists: the top directory\'s names reached the model', st == 0 and len(ans) == 1 and ans[0]['text'].startswith('names: ') and int(ans[0]['text'][7:]) >= 1, body)
# a file longer than one answer, read to its end by asking for the line that is next
ls, st, body = lines('pages')
tool = [l for l in ls if l.get('type') == 'tool']
ans = [l for l in ls if l.get('type') == 'answer']
long = open(d + '/long.txt').read()
held('pages: the file of 260 lines is read in %d pieces, each cut but the last, none over 3000 bytes of the file' % len(tool),
     len(tool) >= 3 and all(t['name'] == 'read_file' for t in tool) and [t['cut'] for t in tool] == [True] * (len(tool) - 1) + [False]
     and all(t['bytes'] <= 3100 for t in tool) and tool[0]['args'] == {'path': 'LONG.TXT'} and all('from' in t['args'] for t in tool[1:]), body)
held('pages: the model was given every line once, in order, and the last is the file\'s last',
     st == 0 and ans and ans[0]['text'] == 'lines: 260, last: ' + long.splitlines()[-1], body)
pages = [json.loads(a['raw'])['messages'] for a in asked if a['model'] == 'pages']
got = ''.join(m['content'] for m in (pages[-1] if pages else []) if m.get('role') == 'tool')
import re
held('pages: the pieces, with the lines that say where each was cut taken out, are the file byte for byte',
     re.sub(r'\[cut here at 3000 bytes: line \d+ is next; ask for it with from\]', '', got) == long, got[:200])
ls, st, body = lines('searches')
ans = [l for l in ls if l.get('type') == 'answer']
want = sorted(['FIND/A.TXT:2: the needle in the first file', 'FIND/B.TXT:2: ' + ('x' * 400 + ' needle in a long line')[:200]])
held('searches: the two lines that hold the text, each with its file and number, a long one cut at 200 bytes; capitals count, and a file with none says nothing',
     st == 0 and len(ans) == 1 and sorted(ans[0]['text'].splitlines()) == want, body)
ls, st, body = lines('edges')
ans = [l for l in ls if l.get('type') == 'answer']
held('edges: a line past the end is said with how many lines there are; a text that is nowhere is said to be nowhere',
     st == 0 and len(ans) == 1 and json.loads(ans[0]['text']) == ['error: from is past the end: the file has 260 lines', 'no line holds that text in HELLO.TXT'], body)
ls, st, body = lines('unknown')
ans = [l for l in ls if l.get('type') == 'answer']
held('unknown: a tool the program does not have is said to the model, which goes on',
     st == 0 and len(ans) == 1 and ans[0]['text'] == 'the board said: error: there is no such tool', body)
ls = refused('loops', 'agent.too-many-steps')
held('loops: six steps, and no more requests than six', ls[-1]['steps'] == 6 and len([a for a in asked if a['model'] == 'loops']) == 6, ls[-1])
refused('cut', 'agent.cut-off')
ls = refused('refuses', 'agent.model-refused')
held('refuses: the status and what the server said are the detail', [l for l in ls if l.get('type') == 'error'][0]['error'].get('detail', '').startswith('500 '), ls)
refused('garbage', 'agent.not-an-answer')
refused('big', 'agent.answer-too-large')
refused('hangs-up', 'agent.not-an-answer')
refused('nobody', 'agent.no-model')
refused('usage', 'agent.usage', 2)
text = open(d + '/text.out').read()
held('--format text: a person\'s lines, and where what is read goes',
     'is sent to 10.0.0.1' in text and 'tool: read_file {"path": "HELLO.TXT"}' in text and 'the file says: agents first' in text and '{"type"' not in text and '[exit 0]' in text, text)
held('the record has a line for a connection to the model, by the owner\'s key, with bytes both ways',
     any(' owner net 10.0.0.1:%d - ' % port in l for l in log.splitlines()), log[-600:])
sys.exit(bad)
EOF
# the agent's key has no `net:` grant: refused where the connection is asked for, and the model is not asked
grep -q "refused: net.not-granted 10.0.0.1:$PORT" build/model/nogrant.out && grep -q '"rule":"agent.no-model"' build/model/nogrant.out && [ "$before" = "$after" ] \
    && echo "ok    a key with no net: grant reaches no model (net.not-granted), and no request arrived" \
    || { echo "FAILS a key with no net: grant: $(head -c 400 build/model/nogrant.out)"; ok=1; }
exit $ok
