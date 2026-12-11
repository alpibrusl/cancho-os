#!/bin/sh
# lend.sh's scenario on a real board, over SSH (docs/lending.md, section 14).
#   board/lend-board.sh <owner key> <a5 key> <a4 key> [ssh options] user@host
# The owner's key is one the board's image or KEYS.TXT names an owner. The board is told the time first (`net time`);
# tokens last an hour. A5 is lent `read:WORK/*` and `create:WORK/OUT/*` and makes WORK/OUT/L5.TXT; A5 lends A4
# `read:WORK/NOTE.TXT`; a wider token is refused; A4 may not take back A5's; A5 takes back A4's, the owner A5's.
# Then the record's lines under a token are held to LENT.TXT by tests/checklent.py. Nothing else on the card changes.
# PY names a Python with `cryptography`. Output in build/lend-board/. Exit 0 if all of it held.
set -u
cd "$(dirname "$0")/.."
OWNER=$1; A5=$2; A4=$3; shift 3
PY=${PY:-python3}
OUT=build/lend-board
rm -rf $OUT; mkdir -p $OUT
as() { k=$1; shift; echo "\$ ssh ($(basename "$k")) $*"; ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$k" "$@" 2>&1 | sed 's/^/    /'; }


SSHO="$*"
o() { as "$OWNER" $SSHO "$@"; }
a5() { as "$A5" $SSHO "$@"; }
a4() { as "$A4" $SSHO "$@"; }
give() { k=$1; t=$2; echo "\$ ssh ($(basename "$k")) lend --stdin"; printf %s "$t" | ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$k" $SSHO "lend --stdin" 2>&1 | sed 's/^/    /'; }
id_of() { grep -o 'id [0-9a-f]\{64\}' "$1" | tail -1 | cut -c4-; }

{
    o 'net time 216.239.35.0'
    o 'lend'
    o 'list WORK'
} > $OUT/start.out
BOARD=$(grep -o 'this board is key:[0-9a-f]*' $OUT/start.out | cut -c15-)
NOW=$(date +%s)
t5=$($PY tests/lend_token.py "$OWNER" "$A5.pub" "$NOW" 1 --scope "$BOARD" 'read:WORK/*' 'create:WORK/OUT/*')
t4=$($PY tests/lend_token.py "$A5" "$A4.pub" "$NOW" 1 --on "$t5" --scope "$BOARD" 'read:WORK/NOTE.TXT')
wide=$($PY tests/lend_token.py "$A5" "$A4.pub" "$NOW" 1 --on "$t5" --scope "$BOARD" 'write:WORK/*')
{
    a5 'list WORK'
    give "$OWNER" "$t5"
    a5 'list WORK'
    echo "lent on a real board" | ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$A5" $SSHO 'write --create --stdin WORK/OUT/L5.TXT' 2>&1 | sed 's/^/    /'
    a5 'peek KEYS.TXT'
    a4 'list WORK'
    give "$A5" "$wide"
    give "$A5" "$t4"
    a4 'peek WORK/NOTE.TXT'
    a4 'list WORK/OUT'
    o 'lend'
    o 'list WORK'
} > $OUT/lend.out
id5=$(grep -o 'is lent 2; id [0-9a-f]\{64\}' $OUT/lend.out | cut -c15-)
id4=$(grep -o 'is lent 1; id [0-9a-f]\{64\}' $OUT/lend.out | cut -c15-)
{
    a4 "lend --no $id5"
    a5 "lend --no $id4"
    a4 'peek WORK/NOTE.TXT'
    o "lend --no $id5"
    a5 'list WORK'
} > $OUT/back.out
ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$OWNER" $SSHO 'cat LOG.TXT' 2>&1 | sed 's/^ *[0-9]*\t//' | grep '^[0-9]' > $OUT/LOG.TXT
ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$OWNER" $SSHO 'cat LENT.TXT' 2>&1 | sed 's/^ *[0-9]*\t//' | grep '^[0-9a-f]\{40\}' > $OUT/LENT.TXT
cat $OUT/start.out $OUT/lend.out $OUT/back.out | grep -v ' key (\|card ' | cut -c1-200
ok=0
[ -n "$BOARD" ] || ok=1
[ "$(grep -c 'Permission denied' $OUT/lend.out)" = 2 ] || ok=1
grep -q '"path":"WORK/OUT/L5.TXT","changed":true,"created":true' $OUT/lend.out || ok=1
grep -q 'not lent: it lends more than the key that lent it holds' $OUT/lend.out || ok=1
[ -n "$id5" ] && [ -n "$id4" ] || ok=1
grep -q '"command":"peek","schema":"peek.v1","data":{"path":"WORK/NOTE.TXT"' $OUT/lend.out || ok=1
[ "$(grep -c 'PERMISSION_DENIED' $OUT/lend.out)" = 2 ] || ok=1
grep -q 'lend --no is an owner' $OUT/back.out || ok=1
[ "$(grep -c 'taken back: ' $OUT/back.out)" = 2 ] || ok=1
[ "$(grep -c 'Permission denied' $OUT/back.out)" = 2 ] || ok=1
p5=$(printf %s "$id5" | cut -c1-16)
grep -q " agent write WORK/OUT/L5.TXT .* token:$p5 " $OUT/LOG.TXT || ok=1
python3 tests/checklog.py $OUT/LOG.TXT | tail -1
python3 tests/checklog.py $OUT/LOG.TXT > /dev/null || ok=1
python3 tests/checklent.py $OUT/LOG.TXT $OUT/LENT.TXT | tail -4
python3 tests/checklent.py $OUT/LOG.TXT $OUT/LENT.TXT > /dev/null || ok=1
echo "exit $ok"
exit $ok
