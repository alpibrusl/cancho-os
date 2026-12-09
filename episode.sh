#!/bin/sh
# An episode: a plan of requests run on the arm a cycle at a time by a program file, and kept as one file
# (docs/episode.md; docs/training.md, T4), in QEMU's virt machine against the simulated servos.
#   CANCHO=path ./episode.sh <empty FAT image>
# programs/episode.cho is built as EPISODE.ELF with the row the compiler gives it, and approved at the console. Then:
#   E1.EP     a plan of 100 requests (one of them into the tower) run to its end
#   again     the same name asked again: refused, an episode's file is made once
#   outside   a plan with a request outside TRAIN/IN/BOX.TXT: refused before the arm is asked
#   E2.EP     the plan once more, under a new name
#   NOARM     the same file with a row that does not name the arm, approved: it may not use it
# Every byte put on the bus is kept in build/episode/bus.log for tests/buswrites.py, which shares no code with the
# kernel or the program: the goals in the two files must be the writes on the wire, in order, value for value.
# Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1
CANCHO=${CANCHO:-cancho}
D=build/episode
rm -rf $D; mkdir -p $D
"$CANCHO" build programs/episode.cho programs/trainfile.cho --std --target aarch64-none-elf --program --emit obj -o $D/episode.o || exit 1
ld.lld -T board/program.ld $D/episode.o -o $D/EPISODE.ELF || exit 1
"$CANCHO" authority programs/episode.cho programs/trainfile.cho --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/EPISODE.ROW
grep -q '^net_out "arm:1"$' $D/EPISODE.ROW || { echo "episode.sh: the row does not name the arm" >&2; cat $D/EPISODE.ROW >&2; exit 1; }
cp $D/EPISODE.ELF $D/NOARM.ELF; grep -v '^net_out\|^conn_' $D/EPISODE.ROW > $D/NOARM.ROW
python3 -I - $D <<'PY'
import sys
d = sys.argv[1]
near = [5, 14, 33, -41, 44]
plan = ["# a plan of 100 requests: the first joint out and back, the others a little; the 50th is into the tower"]
for i in range(100):
    a = list(near)
    a[0] = near[0] - (i if i < 50 else 100 - i) // 2
    a[1] = near[1] + i % 3
    a[3] = near[3] - i % 2
    if i == 49:
        a = [60] + near[1:]
    plan.append(" ".join(map(str, a)) + ("" if i % 4 else " 2"))
open(d + "/P1.PLN", "w").write("\n".join(plan) + "\n")
open(d + "/OUT.PLN", "w").write("5 14 33 -41 44\n5 14 33 -41 80\n")
open(d + "/BOX.TXT", "w").write("# the least and the most each joint may be asked, in degrees\n-45 70\n0 40\n10 50\n-60 -20\n30 60\n")
PY
mmd -i "$DISK" ::TRAIN ::TRAIN/IN ::TRAIN/EP || exit 1
mcopy -o -i "$DISK" $D/EPISODE.ELF $D/EPISODE.ROW $D/NOARM.ELF $D/NOARM.ROW :: || exit 1
mcopy -o -i "$DISK" $D/P1.PLN $D/OUT.PLN $D/BOX.TXT ::TRAIN/IN/ || exit 1
yes() { echo "approve $1.ELF $(python3 -I tests/approval.py $D/$1.ELF $D/$1.ROW | cut -c1-16)"; }
XHCI=1 USBSERVO=sim MACHINE=virt DISKRW="$DISK" BUSLOG=$D/bus.log SETTLE=120 ./test.sh pci usb 'usb bus 5' \
    'approve EPISODE.ELF' "$(yes EPISODE)" 'approve NOARM.ELF' "$(yes NOARM)" \
    'EPISODE.ELF P1.PLN E1.EP' '#wait 90' 'EPISODE.ELF P1.PLN E1.EP' '#wait 30' 'EPISODE.ELF OUT.PLN E3.EP' '#wait 30' \
    'EPISODE.ELF P1.PLN E2.EP' '#wait 90' 'NOARM.ELF P1.PLN E4.EP' '#wait 30' 'echo and the kernel went on' | tr -d '\r' > $D/console.txt
for f in E1.EP E2.EP E3.EP E4.EP EPISODE.TMP; do mcopy -o -i "$DISK" ::TRAIN/EP/$f $D/$f 2> /dev/null; done
mcopy -o -i "$DISK" ::LOG.TXT $D/LOG.TXT 2> /dev/null
python3 tests/buswrites.py $D/bus.log > $D/bus.judged
python3 -I - $D <<'PY'
import hashlib, os, re, sys
d = sys.argv[1]
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:500]))
    bad += not yes
def lines(n):
    p = '%s/%s' % (d, n)
    return open(p).read().split('\n')[:-1] if os.path.exists(p) else []
con = open(d + '/console.txt').read()
plan = open(d + '/P1.PLN', 'rb').read()
asked = [l.split() for l in plan.decode().split('\n') if l and not l.startswith('#')]
cycles = sum(int(a[5]) if len(a) == 6 else 1 for a in asked)
judged = lines('bus.judged')
wire = [l.split() for l in judged if l.startswith('write ')]
goals_on_wire = [(int(w[1]), int(w[3])) for w in wire if w[2] == '42']
in_files = []
for n in ('E1.EP', 'E2.EP'):
    e = lines(n)
    held('%s: the file is there, and its first line names the plan by the hash another tool gives' % n,
         len(e) > 3 and e[0] == 'episode 1 plan P1.PLN sha256 %s requests %d cycles %d' % (hashlib.sha256(plan).hexdigest(), len(asked), cycles), e[:1])
    held('%s: its second line is the box' % n, len(e) > 1 and e[1] == 'box -45 70 0 40 10 50 -60 -20 30 60', e[1:2])
    body = [l.split() for l in e[2:-1]]
    ok = [b for b in body if len(b) == 19 and b[6] == 'cycle' and b[13] == 'ok']
    no = [b for b in body if len(b) == 16 and b[6] == 'cycle' and b[13] == 'refused']
    held('%s: a line for each cycle of the plan, each either goals written or a refusal' % n,
         len(body) == cycles and len(ok) + len(no) == cycles, [len(body), len(ok), len(no), cycles])
    want = []
    for a in asked:
        want += [a[:5]] * (int(a[5]) if len(a) == 6 else 1)
    held('%s: each line carries its request, in the plan\'s order' % n, [b[1:6] for b in body] == want)
    held('%s: the request into the tower is refused by the safety core, by its rule, and nothing else is' % n,
         len(no) >= 1 and all(b[14] == 'collision.tower' and b[1] == '60' for b in no) and len([b for b in body if b[1] == '60']) == len(no), no[:3])
    held('%s: its last line says the plan ended, and counts what the lines show' % n,
         bool(e) and e[-1] == 'end plan-end cycles %d written %d refused %d' % (cycles, len(ok), len(no)), e[-1:])
    t = [int(b[7]) for b in body]
    gaps = sorted(t[i + 1] - t[i] for i in range(len(t) - 1))
    held('%s: no cycle began sooner than 50 ms after the one before' % n, bool(gaps) and gaps[0] >= 50, gaps[:5])
    if gaps:
        print('      (%s: between cycles, ms: least %d, middle %d, most %d)' % (n, gaps[0], gaps[len(gaps) // 2], gaps[-1]))
    read = [tuple(b[8:13]) for b in ok]
    held('%s: the arm was read moving: the first joint\'s ticks are not one value' % n, len(set(r[0] for r in read)) > 10, len(set(r[0] for r in read)))
    for b in ok:
        in_files += [(j + 1, int(b[14 + j])) for j in range(5)]
held('the wire: the goals another tool reads off the bus are the goals of the two files, in order, value for value (%d)' % len(in_files),
     len(in_files) > 0 and goals_on_wire == in_files, [len(goals_on_wire), len(in_files)])
rest = sorted((w[2], w[3]) for w in wire if w[2] != '42')
held('the wire: besides goals, each episode wrote acceleration 20, torque limit 300 and torque on to servos 1 to 5, once',
     rest == sorted([('41', '20'), ('48', '300'), ('40', '1')] * 10) and all(1 <= int(w[1]) <= 5 for w in wire), rest[:8])
held('the wire: nothing outside the list of what may be written', any(l == '0 writes outside the list' for l in judged), judged[-2:])
held('the same name again: refused, an episode\'s file is made once',
     con.count('episode: refused, and nothing asked of the arm: TRAIN/EP has a file of that name') == 1)
held('a request outside the box: refused before the arm is asked, and no file',
     'episode: refused, and nothing asked of the arm: request 2 is outside the box' in con and not os.path.exists(d + '/E3.EP'))
held('the same file with a row that does not name the arm: it may not use it, and no file',
     con.count('episode: this run may not use the arm') == 1 and not os.path.exists(d + '/E4.EP'))
held('no draft is left', not os.path.exists(d + '/EPISODE.TMP'))
held('the console has one line for each episode\'s cycles, not one a cycle', len(re.findall(r'^arm, for a model: cycles, one at a time', con, re.M)) == 2)
log = [l for l in lines('LOG.TXT') if ' arm-' in l]
held('and the record one `arm-cycles` line for each', len(log) == 2 and all(' arm-cycles ' in l for l in log), log)
held('the kernel went on', '\nand the kernel went on\n' in con)
sys.exit(1 if bad else 0)
PY
