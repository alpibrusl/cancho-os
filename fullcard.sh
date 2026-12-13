#!/bin/sh
# A full card (docs/sdcard.md): a change is refused when its line in the record needs a cluster and there is none, and
# `purge` at the console still gives a version back, and pays for its own line with it.
#   ./fullcard.sh <a new file for the volume>
# Judged by the console, the record's checker, the bytes mtools reads back and fsck.
set -u
cd "$(dirname "$0")"
V=$1
D=build/fullcard
rm -rf $D; mkdir -p $D
rm -f "$V"; mkfs.fat -F 32 -s 1 -C "$V" 65536 > /dev/null || exit 1
python3 -I -c "import sys; open(sys.argv[1], 'wb').write(bytes(i * 7 % 251 for i in range(300000)))" $D/BIG.BIN
printf x > $D/ONE
mcopy -i "$V" $D/BIG.BIN ::BIG.BIN && for n in 1 2 3 4 5 6 7 8; do mcopy -i "$V" $D/ONE ::C$n.TXT || exit 1; done
MACHINE=virt DISKRW=$V ./test.sh 'remove BIG.BIN' | tr -d '\r' > $D/first.txt
# every cluster that is left, taken by another system
free=$(python3 -I - "$V" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
reserved, copies, total, per = struct.unpack_from("<H", d, 14)[0], d[16], struct.unpack_from("<I", d, 32)[0], struct.unpack_from("<I", d, 36)[0]
clusters = (total - reserved - copies * per) // d[13]
print(sum(1 for c in range(2, clusters + 2) if struct.unpack_from("<I", d, reserved * 512 + c * 4)[0] & 0xfffffff == 0))
PY
)
python3 -I -c "import sys; open(sys.argv[1], 'wb').write(bytes((int(sys.argv[2])) * 512))" $D/FILL.BIN "$free"
mcopy -i "$V" $D/FILL.BIN ::FILL.BIN || exit 1
MACHINE=virt DISKRW=$V ./test.sh 'remove C1.TXT' 'remove C2.TXT' 'remove C3.TXT' 'remove C4.TXT' 'remove C5.TXT' 'purge 1' 'remove C6.TXT' 'purge 2' record | tr -d '\r' > $D/full.txt
ok=0
held() { if [ "$2" = 0 ]; then echo "ok    $1"; else echo "FAILS $1"; ok=1; fi; }
grep -q '^removed; what it held is OLD/00000001.V' $D/first.txt; held "a file of 300,000 bytes is a version in OLD" $?
grep -q '^the record could not be added to' $D/full.txt; held "with no cluster free, a change whose line needs one is refused" $?
sed -n '/> purge 1/,$p' $D/full.txt | grep -q '^purged: OLD/00000001.V, 586 clusters given back'; held "\`purge\` is taken, and gives back every cluster of the version" $?
sed -n '/> purge 1/,$p' $D/full.txt | grep -q '^removed; what it held is'; held "a change is taken after it" $?
mdir -b -i "$V" ::OLD | tr -d '\r' | sed 's,.*/,,' | sort > $D/old.txt
printf '%s\n' 00000003.V 00000004.V 00000005.V > $D/want.txt; cmp -s $D/old.txt $D/want.txt; held "OLD has the versions of the changes that were made, and none of a refused one" $?
rm -rf $D/out; mkdir $D/out; mcopy -i "$V" ::LOG.TXT $D/out/LOG.TXT
python3 -I tests/checklog.py $D/out/LOG.TXT > $D/log.txt 2>&1 && grep -q ' purge 00000001.V ' $D/out/LOG.TXT; held "the record follows from line to line, and has the purge" $?
mcopy -i "$V" ::FILL.BIN $D/out/FILL.BIN && cmp -s $D/out/FILL.BIN $D/FILL.BIN; held "the file that filled the card is as it was" $?
if command -v fsck.fat > /dev/null; then fsck.fat -n "$V" > $D/fsck.txt 2>&1; else fsck_msdos -n "$V" > $D/fsck.txt 2>&1; fi
held "fsck finds nothing wrong, the count of free clusters included" $?
exit $ok
