#!/bin/sh
# `undo <line>` (docs/undo.md), in QEMU's virt machine: a change the record has, put back from what OLD keeps.
#   ./undo.sh <disk image>
# The image is written to; it must be an empty FAT volume, and `mcopy` must be here. At the console: a file made,
# written over, 100,000 bytes removed, a copy; then each undone, an undo undone, and what must be refused. Judged by what
# another system finds on the disk afterwards (mtools, Python's hashes, fsck) and by the record (tests/checklog.py in CI).
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1
D=build/undo
rm -rf $D; mkdir -p $D
python3 -I -c "
import random, sys
random.seed(3)
open(sys.argv[1] + '/big.bin', 'wb').write(bytes(random.getrandbits(8) for _ in range(100000)))" $D
mcopy -o -i "$DISK" $D/big.bin ::BIG.BIN || exit 1
H=$(python3 -I -c "import hashlib; print(hashlib.sha256(b'one\n').hexdigest())")
# The record's lines, as this run makes them: 1 A.TXT made (one), 2 written over (two), 3 BIG.BIN removed, 4 C.TXT copied;
# `undo 2` makes 5 6 7, `undo 3` 8 9, `undo 4` 10 11, `undo 6` 12 13, `undo 5` 14 15.
MACHINE=virt DISKRW="$DISK" SETTLE=60 ./test.sh 'write --create --stdin A.TXT' 'one' '^D' "write --stdin --if-sha256 $H A.TXT" 'two' '^D' \
    'remove BIG.BIN' 'copy A.TXT C.TXT' 'undo 1' 'undo 2' 'cat A.TXT' 'undo 3' 'sum BIG.BIN' 'undo 3' 'undo 4' 'undo 6' 'ls' 'undo 5' 'cat A.TXT' \
    'undo 99' 'undo 9' 'undo' 'undo 0' 'undo x' 'remove LOG.TXT' 'purge 1' 'undo 2' 'cat LOG.TXT' 'versions' 'echo and the kernel went on' | tr -d '\r' > $D/console.txt
mcopy -o -i "$DISK" ::A.TXT $D/a.txt 2> /dev/null
mcopy -o -i "$DISK" ::BIG.BIN $D/big.after 2> /dev/null
mcopy -o -i "$DISK" ::LOG.TXT $D/LOG.TXT 2> /dev/null
mdir -b -i "$DISK" :: > $D/names.txt
if command -v fsck.fat > /dev/null; then fsck.fat -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt
else fsck_msdos -n "$DISK" > $D/checker.txt 2>&1; echo "checker $?" >> $D/checker.txt; fi
python3 -I - $D <<'PY'
import filecmp, os, re, sys
d = sys.argv[1]
text = open(d + '/console.txt').read()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:500]))
    bad += not yes
def after(line, nth=0):
    found = re.findall(r'^> %s\n(.*?)(?=^> )' % re.escape(line), text, re.S | re.M)
    return found[nth] if found and len(found) > nth else ''
log = [l.split('\t', 1)[-1] for l in after('cat LOG.TXT').splitlines()]
def line(n):
    return log[n - 1].split(' ') if len(log) >= n else []
held('the four changes are lines 1 to 4 of the record, as the script takes them to be',
     [line(n)[4:6] for n in (1, 2, 3, 4)] == [['write', 'A.TXT'], ['write', 'A.TXT'], ['remove', 'BIG.BIN'], ['copy', 'C.TXT']], log[:4])
held('undo of a line that a later line wrote over is refused, and says to undo the later one first: nothing is lost',
     'a later change would be lost' in after('undo 1') and 'undone' not in after('undo 1'), after('undo 1'))
held('undo of the write over A.TXT: it holds what it held before', after('undo 2').startswith('undone: line 2, write A.TXT: it holds what it held before (OLD/00000001.V)') and after('cat A.TXT') == '1\tone\n', [after('undo 2'), after('cat A.TXT')[:300]])
held('undo of the removal of 100,000 bytes: the file is back, byte for byte, read by another tool',
     after('undo 3').startswith('undone: line 3, remove BIG.BIN') and os.path.exists(d + '/big.after') and filecmp.cmp(d + '/big.bin', d + '/big.after', shallow=False), after('undo 3'))
held('undone twice, the second is refused: a file of that name is there again', 'is there again' in after('undo 3', 1) and 'undone' not in after('undo 3', 1), after('undo 3', 1))
names = open(d + '/names.txt').read()
held('undo of a copy to a new name: the name is gone', 'it was not there before, and is not now' in after('undo 4') and 'C.TXT' not in names, [after('undo 4'), names])
held('an undo is itself two changes of the record and is undone as they are, the later first: A.TXT is gone, then holds `two` again',
     'undone: line 6' in after('undo 6') and 'A.TXT' not in after('ls') and 'undone: line 5' in after('undo 5') and after('cat A.TXT', 1) == '1\ttwo\n' and open(d + '/a.txt').read() == 'two\n',
     [after('undo 6'), after('undo 5'), after('cat A.TXT', 1)[:300]])
held('a line that is no line, a line that is no change of a file, and no line at all are said to be so',
     'no such line' in after('undo 99') and 'is `undo`: not a change' in after('undo 9') and all(after(c).startswith('usage: undo') for c in ('undo', 'undo 0', 'undo x')),
     [after('undo 99'), after('undo 9'), after('undo'), after('undo 0'), after('undo x')])
held('a version given up cannot be put back, and undo says so and changes nothing',
     'purged: OLD/00000001.V' in after('purge 1') and 'no longer kept (OLD/00000001.V was given up): nothing was changed' in after('undo 2', 1) and open(d + '/a.txt').read() == 'two\n', [after('purge 1'), after('undo 2', 1)])
undos = [l.split(' ') for l in log if ' undo ' in l]
held('the record has each undo with the line it undid, after the changes that made it',
     [(u[5], u[6]) for u in undos] == [('A.TXT', 'line-2'), ('BIG.BIN', 'line-3'), ('C.TXT', 'line-4'), ('A.TXT', 'line-6'), ('A.TXT', 'line-5')]
     and line(5)[4:6] == ['remove', 'A.TXT'] and line(6)[4:7] == ['copy', 'A.TXT', 'OLD/00000001.V'], log)
held('after all of it the kernel answers', '> echo and the kernel went on\nand the kernel went on\n' in text and 'halted' not in text and 'cancho trap' not in text, text[-300:])
checker = open(d + '/checker.txt').read()
held('another system\'s checker finds nothing wrong with the disk', checker.rstrip().endswith('checker 0'), checker[-300:])
sys.exit(1 if bad else 0)
PY
