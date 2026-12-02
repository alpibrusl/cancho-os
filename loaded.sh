#!/bin/sh
# A program that is not part of the kernel's image (docs/loaded-programs.md, slice 2), in QEMU's virt machine.
#   ./loaded.sh <disk image>          CANCHO names the compiler, as for build.sh
# The image is written to; it must be a FAT volume, and `mcopy` and `ld.lld` must be here.
# Three programs in cancho (tests/loaded/*.cho), built `--program` and linked by board/program.ld, and nine files no
# compiler would make (tests/loaded/make.py), each doing one thing a program may not. Each is run with `user NAME.ELF`:
#   HELLO  runs at the processor's level for programs, in memory of its own: its lines, its value;
#   REACH  goes deeper than its stack: ended at the address below it, with nothing behind;
#   LOOPS  asks nothing for ever: taken back by the timer, and ended after five seconds;
#   KREAD, KWRITE  the kernel's own memory read and written; WCODE its own code written; XDATA its data executed;
#   PRIV   a register of the kernel's read; MASK interrupts masked: each ended where it tried, the fault's class said;
#   KPTR   the kernel asked to print its own memory: answered -14, and nothing printed;
#   BADW, NOELF  files that are not programs: refused before anything runs;
# and after all of it HELLO again, and the kernel's own commands: it went on;
#   and while LOOPS loops, this machine speaks to the kernel's echo port and is answered at once (#114).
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
MACHINE=virt DISK="$DISK" SETTLE=90 ./test.sh 'user HELLO.ELF' 'user REACH.ELF' 'user LOOPS.ELF' 'user KREAD.ELF' 'user KWRITE.ELF' 'user WCODE.ELF' \
    'user XDATA.ELF' 'user PRIV.ELF' 'user MASK.ELF' 'user KPTR.ELF' 'user BADW.ELF' 'user NOELF.ELF' 'user NOPE.ELF' 'user HELLO.ELF' 'echo and the kernel went on' 'ls' \
    | tr -d '\r' > $D/console.txt
# The board is not deaf while a program asks nothing (#114): LOOPS again, and while it loops this machine speaks to the
# kernel's echo port. The answer must come while the program is still running, not after it was ended.
(MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh 'net up' 'user LOOPS.ELF' 'echo done' > $D/deaf.txt 2>&1 &)
python3 -I - > $D/deaf-answers.txt <<'PY'
import socket, time
began = None
for _ in range(400):
    try:
        if b'now I ask nothing more' in open('build/uart.out', 'rb').read():
            began = time.time()
            break
    except OSError:
        pass
    time.sleep(0.05)
if began is None:
    print('the program never began')
else:
    for i in range(3):
        t = time.time()
        try:
            s = socket.create_connection(('127.0.0.1', 5507), timeout=4)
            s.sendall(b'are you there %d\n' % i)
            r = s.recv(100)
            s.close()
            running = b'loaded.time' not in open('build/uart.out', 'rb').read()
            print('answered %d %.3f %s %s' % (i, time.time() - t, 'running' if running else 'ended', r.decode().strip()))
        except OSError as e:
            print('silent %d %.3f %s' % (i, time.time() - t, e))
        time.sleep(0.5)
PY
sleep 8
cat $D/deaf-answers.txt
python3 -I - $D/console.txt $D/deaf-answers.txt <<'PY'
import json, re, sys
text = open(sys.argv[1]).read()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:300]))
    bad += not yes
def after(name):
    m = re.search(r'^> user %s\.ELF\n(.*?)(?=^> )' % name, text, re.S | re.M)
    body = m.group(1) if m else ''
    last = [l for l in body.splitlines() if l.startswith('{')]
    return body, (json.loads(last[-1]) if last else {})
runs = re.findall(r'^> user HELLO\.ELF\n(.*?)(?=^> )', text, re.S | re.M)
want = 'hello from a program the kernel has never seen\n1 to 100 is 5050\n'
held('HELLO: its two lines and its value, 7', len(runs) == 2 and runs[0].startswith(want) and json.loads(runs[0].splitlines()[-1]).get('value') == 7, runs[:1])
body, r = after('REACH')
held('REACH: ended by a fault (36: memory that is not its own) just below its stack',
     body.startswith('going deeper than my stack\n') and r.get('error', {}).get('rule') == 'loaded.fault' and r['error']['class'] == 36
     and 0x4003000000 <= int(r['error']['address'], 16) < 0x4003800000, body)
body, r = after('LOOPS')
held('LOOPS: taken back by the timer and ended after five seconds', body.startswith('now I ask nothing more\n') and r.get('error', {}).get('rule') == 'loaded.time', body)
for name, cls, what in (('KREAD', 36, "reading the kernel's memory"), ('KWRITE', 36, "writing the kernel's memory"), ('WCODE', 36, 'writing its own code'),
                        ('XDATA', 32, 'executing its data'), ('PRIV', 0, "reading a register of the kernel's"), ('MASK', 24, 'masking interrupts')):
    body, r = after(name)
    held('%s: %s ends it, class %d' % (name, what, cls), r.get('error', {}).get('rule') == 'loaded.fault' and r['error']['class'] == cls, body)
body, r = after('KREAD')
held('KREAD: the address it was stopped for is the kernel\'s', r.get('error', {}).get('address') == '0x40080000', body)
body, r = after('KPTR')
held('KPTR: the kernel asked to print its own memory answers -14, and prints nothing', r == {'ok': True, 'command': 'user', 'schema': 'user.v1', 'value': -14, 'ticks': r.get('ticks')} and len(body.splitlines()) == 1, body)
for name, why in (('BADW', 4), ('NOELF', 1)):
    body, r = after(name)
    held('%s: refused as no program (why %d) before anything runs' % (name, why), r.get('error', {}).get('rule') == 'loaded.not-a-program' and r['error'].get('why') == why, body)
body, r = after('NOPE')
held('a name that is no file is said to be none', r.get('error', {}).get('rule') == 'loaded.no-such-file', body)
held('after all of it the same program runs again, and the kernel answers', len(runs) == 2 and runs[1] == runs[0] and '> echo and the kernel went on\nand the kernel went on\n' in text and 'HELLO.ELF' in text.split('> ls\n')[-1], text[-400:])
deaf = open(sys.argv[2]).read().splitlines()
good = [l.split() for l in deaf if l.startswith('answered ')]
held('while a program loops for ever the kernel answers the network: three times, each within a second, the program still running',
     len(good) == 3 and all(float(g[2]) < 1.0 and g[3] == 'running' for g in good), deaf)
sys.exit(bad)
PY
