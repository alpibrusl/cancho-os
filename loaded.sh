#!/bin/sh
# A program that is not part of the kernel's image (docs/loaded-programs.md, sections 10 and 11), in QEMU's virt machine.
#   ./loaded.sh <disk image>          CANCHO names the compiler, as for build.sh
# The image is written to; it must be a FAT volume, and `mcopy` and `ld.lld` must be here.
# Three programs in cancho (tests/loaded/*.cho), built `--program` and linked by board/program.ld, and nine files no
# compiler would make (tests/loaded/make.py), each doing one thing a program may not. A line whose first word names a
# file `NAME.ELF` of the card runs it, as a line runs any program:
#   LOOPS  started (`start`), asks nothing for ever: it is a program of the table, taken back by the timer at every tick,
#          listed with its turns, running while everything below runs beside it, and ended by `end`;
#   HELLO  runs at the processor's level for programs, in memory of its own: its lines;
#   REACH  goes deeper than its stack: ended, and said to be its stack;
#   KREAD, KWRITE  the kernel's own memory read and written; WCODE its own code written; XDATA its data executed;
#   PRIV   a register of the kernel's read; MASK interrupts masked: each ended where it tried, as a fault;
#   KPTR   the kernel asked to print its own memory: answered -14, and nothing printed;
#   BADW, NOELF  files that are not programs: refused before anything runs; NOPE no file;
# and while LOOPS loops, this machine speaks to the kernel's echo port and is answered at once (#114).
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1
CANCHO=${CANCHO:-cancho}
D=build/loaded
rm -rf $D; mkdir -p $D
for t in hello loops reach; do
    "$CANCHO" build tests/loaded/$t.cho --std --target aarch64-none-elf --program --emit obj -o $D/$t.o || exit 1
    ld.lld -T board/program.ld $D/$t.o -o $D/$(echo $t | tr a-z A-Z).ELF || exit 1
done
# the kernel's own code on this machine: RAM begins at 1 GB, the image half a megabyte in
python3 tests/loaded/make.py $D 0x40080000 || exit 1
mcopy -o -i "$DISK" $D/*.ELF :: || exit 1
(MACHINE=virt DISK="$DISK" SETTLE=120 ./test.sh 'net up' 'start LOOPS.ELF' 'programs' 'HELLO.ELF' 'REACH.ELF' 'KREAD.ELF' 'KWRITE.ELF' 'WCODE.ELF' \
    'XDATA.ELF' 'PRIV.ELF' 'MASK.ELF' 'start KPTR.ELF' 'BADW.ELF' 'NOELF.ELF' 'NOPE.ELF' 'HELLO.ELF' 'programs' 'said 1' 'end 1' 'programs' 'echo and the kernel went on' \
    | tr -d '\r' > $D/console.txt &)
# While LOOPS loops, this machine speaks to the kernel's echo port (#114): the answers must come at once.
python3 -I - > $D/deaf-answers.txt <<'PY'
import socket, time
began = False
for _ in range(600):
    try:
        if b'now I ask nothing more' in open('build/uart.out', 'rb').read() or b'"line":"LOOPS.ELF"' in open('build/uart.out', 'rb').read():
            began = True
            break
    except OSError:
        pass
    time.sleep(0.05)
if not began:
    print('the program never began')
else:
    for i in range(3):
        t = time.time()
        try:
            s = socket.create_connection(('127.0.0.1', 5507), timeout=4)
            s.sendall(b'are you there %d\n' % i)
            r = s.recv(100)
            s.close()
            print('answered %d %.3f %s' % (i, time.time() - t, r.decode().strip()))
        except OSError as e:
            print('silent %d %.3f %s' % (i, time.time() - t, e))
        time.sleep(0.4)
PY
n=0; while [ $n -lt 150 ] && ! grep -q '^and the kernel went on' $D/console.txt 2> /dev/null; do sleep 1; n=$((n + 1)); done
sleep 2
cat $D/deaf-answers.txt
python3 -I - $D/console.txt $D/deaf-answers.txt <<'PY'
import json, re, sys
text = open(sys.argv[1]).read()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:400]))
    bad += not yes
def after(line, nth=0):
    found = re.findall(r'^> %s\n(.*?)(?=^> )' % re.escape(line), text, re.S | re.M)
    body = found[nth] if len(found) > nth else ''
    objs = [json.loads(l) for l in body.splitlines() if l.startswith('{')]
    return body, objs
def listed(nth, line):
    body, objs = after('programs', nth)
    return next((o for o in objs if o.get('line') == line), {})
want = 'hello from a program the kernel has never seen\n1 to 100 is 5050\n'
first, _ = after('HELLO.ELF', 0)
again, _ = after('HELLO.ELF', 1)
held('HELLO: its two lines, twice, the second time after everything else', first == want and again == want, [first, again])
body, objs = after('start LOOPS.ELF')
held('LOOPS, started: a program of the table, numbered', objs and objs[-1].get('command') == 'start' and objs[-1]['data']['program'] == 1 and objs[-1]['data']['line'] == 'LOOPS.ELF', body)
a, b = listed(0, 'LOOPS.ELF'), listed(1, 'LOOPS.ELF')
held('LOOPS: running at the start and still running after fourteen other lines, the timer having taken it back hundreds of times more',
     a.get('state') == 'running' and b.get('state') == 'running' and b.get('turns', 0) > a.get('turns', 0) + 300 and b.get('said') == 23, [a, b])
body, objs = after('said 1')
held('LOOPS: what it said is kept, as a started program\'s is', 'now I ask nothing more' in body, body)
body, objs = after('end 1')
c = listed(2, 'LOOPS.ELF')
held('LOOPS: ended by `end`, and listed as ended by it', objs and objs[-1].get('ok') is True and c.get('state') not in (None, 'running'), [objs, c])
body, objs = after('REACH.ELF')
held('REACH: ended, and said to be its stack', body.startswith('going deeper than my stack\n') and objs and objs[-1]['error']['rule'] == 'programs.stack', body)
for name, what in (('KREAD', "reading the kernel's memory"), ('KWRITE', "writing the kernel's memory"), ('WCODE', 'writing its own code'),
                   ('XDATA', 'executing its data'), ('PRIV', "reading a register of the kernel's"), ('MASK', 'masking interrupts')):
    body, objs = after(name + '.ELF')
    held('%s: %s ends it, as a fault' % (name, what), objs and objs[-1].get('error', {}).get('rule') == 'programs.fault' and objs[-1]['error']['why'] == 'fault', body)
body, objs = after('KREAD.ELF')
held('KREAD: stopped at the instruction that read', objs and objs[-1]['error']['at'] == '0x4000000008', body)
body, objs = after('start KPTR.ELF')
k = listed(1, 'KPTR.ELF')
held('KPTR: the kernel asked to print its own memory answers -14 (the program ends with 14), and no byte of it was said',
     k.get('state') == 'ended' and k.get('value') == 14 and k.get('said') == 0, [body, k])
for name in ('BADW', 'NOELF'):
    body, objs = after(name + '.ELF')
    held('%s: refused as no program before anything runs' % name, objs and objs[-1].get('error', {}).get('rule') == 'loaded.not-a-program', body)
body, objs = after('NOPE.ELF')
held('a name that is no file is said to be none', objs and objs[-1].get('error', {}).get('rule') == 'loaded.no-such-file', body)
held('after all of it the kernel answers', '> echo and the kernel went on\nand the kernel went on\n' in text and 'halted' not in text, text[-400:])
deaf = open(sys.argv[2]).read().splitlines()
good = [l.split() for l in deaf if l.startswith('answered ')]
held('while a program loops for ever the kernel answers the network: three times, each within a second',
     len(good) == 3 and all(float(g[2]) < 1.0 for g in good), deaf)
sys.exit(bad)
PY
