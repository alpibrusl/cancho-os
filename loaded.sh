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
#
# Then every call (section 12), in a second run, on the disk made writable:
#   HASH, LIST, PEEK, SEEK  cancho-tools' own tools (TOOLS names them, as for build.sh) built as program files: each line
#          they say is the line the same tool built into the kernel says, and the hash is Python's;
#   each of the four with its row, approved at the console (docs/manifest.md); before the yes HASH does not run;
#   PEEK   of HOSTKEY.BIN: refused, as it is to everything; WRITE, which has no row: lent nothing of the disk;
#   CLOCK  asks the time twice; DIAL asks for a connection and is answered -13;
#   WORK   computes and asks nothing meanwhile (docs/cores.md 11): on core 1, the line Python works out;
#   RANDOM random bytes, operation 37 (docs/random-call.md): two draws of 32 that differ, 256 answered, 257 refused with
#          nothing written; and `/dev/urandom`, a path its row does not lend it (it has no row), refused;
#   FUZZ   3,000 calls with the arguments likeliest to be believed by mistake: it ends, the kernel goes on, and
#          afterwards every file of the disk has the bytes it had and another system's checker finds nothing wrong.
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1
CANCHO=${CANCHO:-cancho}
D=build/loaded
rm -rf $D; mkdir -p $D
TOOLS=$(cd "${TOOLS:-../cancho-tools}" 2>/dev/null && pwd)
[ -f "$TOOLS/tools/hash/hash.cho" ] || { echo "loaded.sh: no cancho-tools at $TOOLS (TOOLS=path)" >&2; exit 1; }
for t in hash list peek seek write; do
    "$CANCHO" build "$TOOLS/tools/$t/$t.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/$t/built.cho" --std --target aarch64-none-elf --program --emit obj -o $D/tool-$t.o || exit 1
    ld.lld -T board/program.ld $D/tool-$t.o -o $D/$(echo $t | tr a-z A-Z).ELF || exit 1
done
# The rows of the four tools that read (docs/manifest.md): what `cancho authority` says of each, a label a line, as build.sh
# makes them for the tools of the image. A file is lent what its row says once a person has approved the two; the
# number `approve` shows is made here by another implementation (tests/approval.py), and typed back as the yes.
for t in hash list peek seek; do
    "$CANCHO" authority "$TOOLS/tools/$t/$t.cho" "$TOOLS"/contract/*.cho "$TOOLS/generated/$t/built.cho" --std --output json \
        | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/$(echo $t | tr a-z A-Z).ROW
    [ -s $D/$(echo $t | tr a-z A-Z).ROW ] || { echo "loaded.sh: no row could be read for $t" >&2; exit 1; }
done
for t in hello loops reach clock random work; do
    "$CANCHO" build tests/loaded/$t.cho --std --target aarch64-none-elf --program --emit obj -o $D/$t.o || exit 1
    ld.lld -T board/program.ld $D/$t.o -o $D/$(echo $t | tr a-z A-Z).ELF || exit 1
done
# the kernel's own code on this machine: RAM begins at 1 GB, the image half a megabyte in
python3 tests/loaded/make.py $D 0x40080000 || exit 1
# the fuzzing file is lent reading, so that its calls reach the kernel's functions and not only the row's refusal
printf 'dir_read\nfile_read\nfs_read ""\n' > $D/FUZZ.ROW
mcopy -o -i "$DISK" $D/*.ELF $D/*.ROW :: || exit 1
yes() { echo "approve $1.ELF $(python3 -I tests/approval.py $D/$1.ELF $D/$1.ROW | cut -c1-16)"; }
# what the tools are asked about: 200,000 bytes (more than one call's worth, several times), a text, a directory
python3 -I -c "
import random, sys
random.seed(7)
open(sys.argv[1] + '/big.bin', 'wb').write(bytes(random.getrandbits(8) for _ in range(200000)))
open(sys.argv[1] + '/note.txt', 'w').write(''.join('line %d of the note\n' % i for i in range(400)))" $D
mmd -i "$DISK" ::WORK 2> /dev/null
mcopy -o -i "$DISK" $D/big.bin ::BIG.BIN && mcopy -o -i "$DISK" $D/note.txt ::NOTE.TXT && mcopy -o -i "$DISK" $D/note.txt ::WORK/COPY.TXT || exit 1
(MACHINE=virt DISK="$DISK" SETTLE=240 ./test.sh 'net up' 'start LOOPS.ELF' 'programs' 'HELLO.ELF' 'REACH.ELF' 'KREAD.ELF' 'KWRITE.ELF' 'WCODE.ELF' \
    'XDATA.ELF' 'PRIV.ELF' 'MASK.ELF' 'start KPTR.ELF' 'BADW.ELF' 'NOELF.ELF' 'NOPE.ELF' 'HELLO.ELF' 'programs' 'said 1' 'end 1' 'programs' 'on 1 HELLO.ELF' 'echo and the kernel went on' \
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
# the second run: every call. What the disk holds is taken before and after by another tool (mtools).
taken() { mkdir -p "$1"; for f in BIG.BIN NOTE.TXT WORK/COPY.TXT HASH.ELF FUZZ.ELF; do mcopy -o -i "$DISK" "::$f" "$1/$(basename $f)" || return 1; done; mdir -b -/ -i "$DISK" :: | grep -v -e 'LOG.TXT' -e 'APPROVED.TXT' -e '/OLD' | sort > "$1/names.txt"; }
taken $D/before || exit 1
python3 -I tests/approval.py $D/HASH.ELF $D/HASH.ROW | cut -c1-16 > $D/hash.digits
MACHINE=virt DISKRW="$DISK" SETTLE=240 ./test.sh 'HASH.ELF BIG.BIN' 'approve HASH.ELF' "$(yes HASH)" "$(yes LIST)" "$(yes PEEK)" "$(yes SEEK)" "$(yes FUZZ)" 'approve' 'hash BIG.BIN' 'disk time' 'HASH.ELF BIG.BIN' 'disk time' 'list .' 'LIST.ELF .' 'peek NOTE.TXT' 'PEEK.ELF NOTE.TXT' \
    'seek 399 NOTE.TXT WORK/COPY.TXT' 'SEEK.ELF 399 NOTE.TXT WORK/COPY.TXT' 'PEEK.ELF HOSTKEY.BIN' 'WRITE.ELF --create --stdin NEW.TXT' 'made by a program of the card' '^D' \
    'CLOCK.ELF' 'RANDOM.ELF' 'start DIAL.ELF' 'start FUZZ.ELF' 'fail wait 15000' 'programs' 'list .' 'echo and the kernel went on' | tr -d '\r' > $D/calls.txt
taken $D/after || exit 1
mcopy -o -i "$DISK" ::LOG.TXT $D/log.txt || exit 1
# (`fail wait` holds the console while core 0 answers the cores' calls: time for each program to have said what it says
# before it is asked, on a machine as slow as CI's)
# the third run: four processors, and programs on cores 1 to 3 (docs/cores.md 8 and 9), the disk read only; the yeses of the
# second are on it; a host thread for each processor, since programs loop on cores 1 to 3 while core 0 works (test.sh)
TCG=multi SMP=4 MACHINE=virt DISK="$DISK" SETTLE=300 ./test.sh 'net up' 'on 1 HELLO.ELF' 'cores' 'on 1 HASH.ELF BIG.BIN' 'hash BIG.BIN' 'on 1 KREAD.ELF' \
    'on 2 HELLO.ELF' 'on 3 HELLO.ELF' 'on 3 HASH.ELF BIG.BIN' \
    'start on 1 HASH.ELF BIG.BIN' 'start on 2 HASH.ELF NOTE.TXT' 'start on 3 HASH.ELF WORK/COPY.TXT' 'hash NOTE.TXT' 'hash WORK/COPY.TXT' \
    'fail wait 20000' 'programs' 'said 8' 'said 9' 'said 10' \
    'start on 1 LOOPS.ELF' 'fail wait 10000' 'on 1 HELLO.ELF' 'cores' 'HELLO.ELF' 'end 14' 'on 1 HELLO.ELF' \
    'start on 1 LOOPS.ELF' 'start on 2 LOOPS.ELF' 'start on 3 LOOPS.ELF' 'fail wait 10000' 'cores' 'on 2 HELLO.ELF' 'HELLO.ELF' \
    'end 18' 'end 19' 'on 1 HELLO.ELF' 'on 2 HELLO.ELF' 'cores deaf 3' 'fail wait 3000' 'cores' 'on 3 HELLO.ELF' \
    'on 1 HELLO.ELF' 'cores deaf 2' 'on 2 HELLO.ELF' 'on 1 HELLO.ELF' 'on 1 WORK.ELF 10' 'programs' 'echo and the kernel went on' | tr -d '\r' > $D/core1.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt; fi
python3 -I - $D/console.txt $D/deaf-answers.txt $D <<'PY'
import json, re, sys
text = open(sys.argv[1]).read()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:400]))
    bad += not yes
def after(line, nth=0):
    found = re.findall(r'^> %s\n(.*?)(?=^> )' % re.escape(line), text, re.S | re.M)
    body = found[nth] if len(found) > nth and found else ''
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
held('LOOPS: running at the start and still running after fourteen other lines, the timer having taken it back a hundred times more or more',
     a.get('state') == 'running' and b.get('state') == 'running' and b.get('turns', 0) > a.get('turns', 0) + 100 and b.get('said') == 23, [a, b])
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
held('while a program loops for ever the kernel answers the network: three times, each within two seconds',
     len(good) == 3 and all(float(g[2]) < 2.0 for g in good), deaf)

# ---- every call (the second run) ----
import filecmp, hashlib
d = sys.argv[3]
text = open(d + '/calls.txt').read()
body, objs = after('HASH.ELF BIG.BIN')
held('HASH with its row, before anyone has said yes: it does not run, and is told what to type (loaded.not-approved)',
     objs and objs[-1].get('error', {}).get('rule') == 'loaded.not-approved' and '`approve`' in objs[-1]['error']['message'] and len(objs) == 1, body)
body, objs = after('approve HASH.ELF')
held('`approve` shows what HASH wants, in words, and the digits another implementation makes of the same bytes',
     'wants: to read files, anywhere on the disk\n' in body and ('to say yes: approve HASH.ELF ' + open(d + '/hash.digits').read().strip()) in body, body)
body, objs = after('approve')
held('after the five yeses, `approve` lists five files with what each is lent', len([l for l in body.splitlines() if l.endswith('.ELF read:/')]) == 5, body)
def same(tool, words, what):
    a, ao = after('%s %s' % (tool, words))
    b, bo = after('%s.ELF %s' % (tool.upper(), words), -1)
    held('%s as a program file says, byte for byte, what the %s built into the kernel says: %s' % (tool.upper(), tool, what),
         a == b and ao and ao[-1].get('ok') is True and len(a) > 100, [a[-300:], b[-300:]])
    return ao
ao = same('hash', 'BIG.BIN', '200,000 bytes read, and hashed')
held('HASH: and the hash is the one Python gives the same bytes', ao and ao[0].get('hex') == hashlib.sha256(open(d + '/big.bin', 'rb').read()).hexdigest(), ao[:1])
pat = r'disk time: (\d+) reads of files in (\d+) us: (\d+) us in disk.read \((\d+) commands, (\d+) blocks\), (\d+) us in the rest; (\d+) us writing'
m1 = re.search(pat, after('disk time')[0])
m2 = re.search(pat, after('disk time', -1)[0])
held('`disk time`: the built-in hash of 200,000 bytes reads it in 64 KB (4 reads, none written into a program); HASH.ELF after it reads it too, timed, its answers written into it',
     bool(m1) and bool(m2) and int(m1.group(1)) == 4 and int(m1.group(7)) == 0 and int(m2.group(1)) >= 4 and int(m2.group(2)) > 0
     and int(m2.group(3)) <= int(m2.group(2)) and int(m2.group(7)) > 0, [after('disk time')[0], after('disk time', -1)[0]])
sp = r'program starts: (\d+) in (\d+) us: (\d+) us finding the file and judging it, (\d+) us emptying its memory, (\d+) us reading its parts into it, (\d+) us writing its tables'
s1 = re.search(sp, after('disk time')[0])
s2 = re.search(sp, after('disk time', -1)[0])
held('`disk time`: no program started before the first; the start of HASH.ELF after it, timed in its parts, its memory emptied and its parts read in',
     bool(s1) and bool(s2) and int(s1.group(1)) == 0 and int(s2.group(1)) == 1 and int(s2.group(4)) > 0 and int(s2.group(5)) > 0
     and int(s2.group(4)) + int(s2.group(5)) + int(s2.group(6)) <= int(s2.group(2)), [after('disk time')[0], after('disk time', -1)[0]])
tp = r'program turns: (\d+) on core 0 in (\d+) us: (\d+) us in the programs. own code, (\d+) us answering their calls and the timer, (-?\d+) us entering and leaving; (\d+) us of the kernel.s own between them'
u1 = re.search(tp, after('disk time')[0])
u2 = re.search(tp, after('disk time', -1)[0])
held('`disk time`: no turn before the first; then HASH.ELF on core 0, its turns timed: its own code, its calls, entering and leaving',
     bool(u1) and bool(u2) and int(u1.group(1)) == 0 and int(u2.group(1)) >= 1 and int(u2.group(3)) > 0 and int(u2.group(4)) > 0
     and int(u2.group(3)) + int(u2.group(4)) <= int(u2.group(2)), [after('disk time')[0], after('disk time', -1)[0]])
same('list', '.', 'the top directory')
same('peek', 'NOTE.TXT', 'a text')
same('seek', '399 NOTE.TXT WORK/COPY.TXT', 'a word looked for in two files, one in a directory')
body, objs = after('PEEK.ELF HOSTKEY.BIN')
held('the host key is refused to a program file as to everything', objs and objs[-1].get('error', {}).get('rule') == 'io.permission-denied', body)
body, objs = after('WRITE.ELF --create --stdin NEW.TXT')
held('WRITE as a program file with no row writes nothing: it is lent nothing of the disk (errno 13)',
     objs and objs[-1].get('ok') is False and objs[-1]['error']['detail'].get('errno') == 13, body)
body, objs = after('CLOCK.ELF')
held('CLOCK: the time asked twice, and it went on', body == 'the clock went on\n', body)
body, objs = after('RANDOM.ELF')
lines = body.splitlines()
draws = [l for l in lines if re.fullmatch(r'[0-9a-f]{64}', l)]
held('RANDOM: two draws of 32 bytes, both answered, and they differ',
     'first 0' in lines and 'second 0' in lines and len(draws) == 2 and draws[0] != draws[1], body)
held('RANDOM: 256 bytes answered; 257 refused (-22) with not one of them written', '256 0' in lines and '257 -22' in lines and '257 untouched' in lines, body)
held('RANDOM: `/dev/urandom` is a path, refused to a program whose row lends no file', 'urandom refused' in lines and 'urandom OPENED' not in lines, body)
dial, fuzz = listed(0, 'DIAL.ELF'), listed(0, 'FUZZ.ELF')
held('DIAL: a connection out is refused to a program nobody has vouched for (-13)', dial.get('state') == 'ended' and dial.get('value') == 13, dial)
held('FUZZ: 3,000 calls with the arguments likeliest to be believed by mistake, and it reached its end', fuzz.get('state') == 'ended' and fuzz.get('value') == 90, fuzz)
held('after all of it the kernel answers', '> echo and the kernel went on\nand the kernel went on\n' in text and 'halted' not in text and 'cancho trap' not in text, text[-400:])
# what was refused is in the record, and a program that asks without end does not fill it (docs/refused.md)
log = open(d + '/log.txt').read().splitlines()
refusals = [l for l in log if ' refused-' in l]
more = [l for l in refusals if ' refused-more others ' in l]
held('the record has what the 3,000 calls were refused: sixteen lines a program at most, the rest counted in one (and the host key PEEK asked for)',
     len(more) == 1 and int(more[0].split(' ')[7]) > 0 and 16 <= len(refusals) <= 22 and any(' refused-read HOSTKEY.BIN ' in l for l in refusals), refusals[-24:])
names = open(d + '/after/names.txt').read()
held('the disk is as it was: the same names, no NEW.TXT, and the five files looked at have the bytes they had',
     names == open(d + '/before/names.txt').read() and 'NEW.TXT' not in names
     and all(filecmp.cmp('%s/before/%s' % (d, f), '%s/after/%s' % (d, f), shallow=False) for f in ('BIG.BIN', 'NOTE.TXT', 'COPY.TXT', 'HASH.ELF', 'FUZZ.ELF')), names)
text = open(sys.argv[1]).read()
body, objs = after('on 1 HELLO.ELF', 0)
held('one processor: `on 1` is refused, core 1 is not up', objs and objs[-1].get('error', {}).get('rule') == 'cores.core-busy' and 'not up' in objs[-1]['error']['message'], body)

# ---- programs on cores 1 to 3 (the third run, docs/cores.md 8 and 9) ----
text = open(d + '/core1.txt').read()
body, objs = after('on 1 HELLO.ELF', 0)
held('HELLO on core 1: its two lines', body == want, body)
body, objs = after('cores', 0)
held('`cores` says core 1 was sent a program and had it back', re.search(r'^core 1: up, .*a program sent down \d+ times, back \d+$', body, re.M) is not None, body)
a, ao = after('hash BIG.BIN')
b, bo = after('on 1 HASH.ELF BIG.BIN')
held('HASH on core 1 says, byte for byte, what the hash built into the kernel says: every call answered by core 0', a == b and ao and ao[-1].get('ok') is True, [a[-300:], b[-300:]])
body, objs = after('on 1 KREAD.ELF')
held("KREAD on core 1: reading the kernel's memory ends it, as a fault, where it read", objs and objs[-1].get('error', {}).get('rule') == 'programs.fault' and objs[-1]['error']['at'] == '0x4000000008', body)
body, objs = after('start on 1 LOOPS.ELF')
held('LOOPS started on core 1, as program 14', objs and objs[-1].get('ok') is True and objs[-1]['data']['program'] == 14, body)
body, objs = after('on 1 HELLO.ELF', 1)
held('while LOOPS has core 1, `on 1` is refused', objs and objs[-1].get('error', {}).get('rule') == 'cores.core-busy' and 'already' in objs[-1]['error']['message'], body)
body, objs = after('cores', 1)
held('`cores` says core 1 is running it', re.search(r'^core 1: up, .*, running now$', body, re.M) is not None, body)
body, objs = after('HELLO.ELF', 0)
held('and core 0 runs HELLO meanwhile', body == want, body)
e, eo = after('end 14')
body, objs = after('on 1 HELLO.ELF', 2)
held('`end` of LOOPS, which asks nothing: core 1 takes it back at its tick, and HELLO runs there on the next line (docs/cores.md 10.1)', eo and eo[-1].get('ok') is True and body == want, [e, body])
body, objs = after('on 2 HELLO.ELF', 0)
held('HELLO on core 2: its two lines', body == want, body)
body, objs = after('on 3 HELLO.ELF', 0)
held('HELLO on core 3: its two lines', body == want, body)
b, bo = after('on 3 HASH.ELF BIG.BIN')
held('HASH on core 3 says what the built-in hash says', a == b and bo and bo[-1].get('ok') is True, b[-300:])
# three at once, on cores 1, 2 and 3 (docs/cores.md 9.2): what each said, read back with `said`, is what core 0's own hash
# says of the same file
# (the numbers are those `start` gives them: each line run counts one, so they are 8 to 10 here)
for n, f in ((1, 'BIG.BIN'), (2, 'NOTE.TXT'), (3, 'WORK/COPY.TXT')):
    body, objs = after('start on %d HASH.ELF %s' % (n, f))
    held('HASH of %s started on core %d, as program %d' % (f, n, 7 + n), objs and objs[-1].get('ok') is True and objs[-1]['data']['program'] == 7 + n, body)
    mine, mo = after('hash ' + f)
    said, so = after('said %d' % (7 + n))
    want_hex = mo and mo[0].get('hex')
    held('HASH of %s, run beside the other two, says the hash core 0 gives it' % f, bool(want_hex) and ('"hex":"%s"' % want_hex) in said, [want_hex, said[-600:]])
body, objs = after('cores', 2)
held('LOOPS on each of cores 1 to 3: `cores` says all three run', len(re.findall(r'^core [123]: up, .*, running now$', body, re.M)) == 3, body)
body, objs = after('on 2 HELLO.ELF', 1)
held('while LOOPS has core 2, `on 2` is refused', objs and objs[-1].get('error', {}).get('rule') == 'cores.core-busy' and 'core 2 runs' in objs[-1]['error']['message'], body)
body, objs = after('HELLO.ELF', 1)
held('and core 0 runs HELLO while all three are held', body == want, body)
# step 4 (docs/cores.md 10): `end` of the programs on cores 1 and 2, each taken back by its core's tick; and core 3 asked
# to answer nothing, which core 0 sees a second after it sent its program down
for n, p in ((1, 18), (2, 19)):
    e, eo = after('end %d' % p)
    body, objs = after('on %d HELLO.ELF' % n, 3 if n == 1 else 2)
    held('`end %d` of LOOPS on core %d: ended, and HELLO runs on core %d after' % (p, n, n), eo and eo[-1].get('ok') is True and body == want, [e, body])
body, objs = after('cores deaf 3')
held('`cores deaf 3`, at the console', 'core 3 asked to answer nothing until a restart' in body, body)
body, objs = after('cores', 3)
held('`cores` says core 3 does not answer, and cores 1 and 2 are free', re.search(r'^core 3: up, .*, and it does not answer: sent down \d+ ms ago, not back$', body, re.M) is not None
     and len(re.findall(r'^core [12]: up, .*back \d+$', body, re.M)) == 2, body)
body, objs = after('on 3 HELLO.ELF', 1)
held('`on 3` is refused: core 3 does not answer', objs and objs[-1].get('error', {}).get('rule') == 'cores.core-deaf', body)
body, objs = after('on 1 HELLO.ELF', 4)
held('and core 1 still runs HELLO', body == want, body)
c = next((o for o in after('programs', 1)[1] if o.get('program') == 20), {})
held('LOOPS on core 3 is ended: its core does not answer', c.get('state') not in (None, 'running'), c)
body, objs = after('on 2 HELLO.ELF', 3)
held('`cores deaf 2` while core 2 is free, then `on 2 HELLO.ELF`: the program is ended a second later and the console answers',
     objs and objs[-1].get('error', {}).get('rule') == 'cores.core-deaf' and 'hello' not in body, body)
body, objs = after('on 1 HELLO.ELF', 5)
held('and core 1 still runs HELLO after', body == want, body)
body, objs = after('on 1 WORK.ELF 10')
held('WORK on core 1, a program that only computes (docs/cores.md 11): the line every core gives', body.strip() == 'work 10 million: 893153735', body)
held('after all of it the kernel answers', '> echo and the kernel went on\nand the kernel went on\n' in text and 'halted' not in text and 'cancho trap' not in text, text[-400:])
checker = open(d + '/checker.txt').read()
held("another system's checker finds nothing wrong with the disk", checker.strip().endswith('checker 0'), checker[-300:])
sys.exit(bad)
PY
