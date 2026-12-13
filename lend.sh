#!/bin/sh
# A key lent by a token, and lent on narrower (docs/lending.md, section 14), in QEMU's virt machine.
#   SNTP=<port> TOKEN_TOOL=<cancho-tools' build/token> ./lend.sh <disk image> <owner key> <A5's key> <A4's key>
# The image is written to. The kernel must have been built with AUTHORIZED=<owner key>.pub; SNTP names the port of a
# machine that says what time it is (tests/sntp.py, 1795790412), since a token holds only while the board knows the time.
# Tokens are made as an agent makes one, by cancho-tools' `token` (its docs/token.md): the owner's, A5's to A4 and A5's
# for another board, each signed by its signer's key file on standard input. The token wider than A5 holds is one `token`
# refuses to make, so tests/lend_token.py signs it (PY names a Python with `cryptography`), as a client that does not
# check would: the board must refuse it itself. Then:
#   KEYS.TXT takes seven places, so the eight are full; A5 may not log in; the owner lends it `read:WORK/*` and `create:WORK/OUT/*` for eight hours; A5 logs in, reads
#   WORK, makes a file in WORK/OUT, and is refused DOCS and KEYS.TXT;
#   A5 lends A4 `read:WORK/IN/*` for an hour; A4 reads its note and is refused WORK/OUT, a write, and DOCS;
#   A5 asks to lend A4 more than it holds, and a token for another board: both refused;
#   A4 may not take back A5's token; A5 takes back A4's, and A4 may log in no more; the owner takes back A5's;
#   the record has the lending and the taking back, and names the token on each line a lent key made; then
#   tests/checklent.py holds those lines to the tokens LENT.TXT keeps. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; A5=$3; A4=$4
PY=${PY:-python3}
NOW=1795790412
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
start() {
    rm -f build/uart.in
    mkfifo build/uart.in
    qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
        -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
        -device virtio-net-device,netdev=n0 -device virtio-rng-device \
        -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
        -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$1" 2>&1 &
    QEMU=$!
    exec 3> build/uart.in
    sleep 2
}
stop() {
    exec 3>&-
    kill $QEMU 2>/dev/null
    wait $QEMU 2>/dev/null
    rm -f build/uart.in
}
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; echo "\$ ssh ($(basename "$key")) $*"; ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1 | tr -d '\r' | sed 's/^/    /'; }
sent() { key=$1; text=$2; shift 2; echo "\$ ssh ($(basename "$key")) $*"; printf '%s\n' "$text" | ssh -i "$key" $opts cancho@127.0.0.1 "$@" 2>&1 | tr -d '\r' | sed 's/^/    /'; }
token() { "$PY" tests/lend_token.py "$@"; }
# a grant as KEYS.TXT writes it (`read:WORK/*`) as the effect `token` takes (`16:WORK/*`): docs/lending.md, section 14
effect() {
    case "$1" in
        read:*) echo "16:${1#read:}" ;; write:*) echo "17:${1#write:}" ;; own:*) echo "18:${1#own:}" ;;
        list:*) echo "19:${1#list:}" ;; create:*) echo "20:${1#create:}" ;; replace:*) echo "21:${1#replace:}" ;;
        rename:*) echo "22:${1#rename:}" ;; undo:*) echo "23:${1#undo:}" ;; answer:undo:*) echo "24:${1#answer:undo:}" ;;
        answer:purge:*) echo "25:${1#answer:purge:}" ;; answer:install:*) echo "26:${1#answer:install:}" ;;
        answer:approve:*) echo "27:${1#answer:approve:}" ;; *) echo "lend.sh: not a grant: $1" >&2; exit 2 ;;
    esac
}
# lent <signer's key file> <next key's .pub> <hours> [--on HEX] [--scope S] grant...: the token in hex, made by `token`
lent() {
    signer=$1; next=$2; hours=$3; shift 3
    on=; scope='*'
    while [ $# -gt 0 ]; do
        case "$1" in
            --on) on=$2; shift 2 ;;
            --scope) scope=$2; shift 2 ;;
            *) break ;;
        esac
    done
    n=$#
    for w in "$@"; do set -- "$@" "$(effect "$w")"; done
    shift "$n"
    "$TOKEN_TOOL" --op append ${on:+--on "$on"} --to "$(cat "$next")" --scope "$scope" \
        --until $(( (NOW + hours * 3600) * 1000 )) --seed-in "$@" < "$signer" \
        | sed -n 's/^{"type":"token","token":"\([0-9a-f]*\)".*/\1/p'
}
id_of() { sed -n 's/.*lent: .*; id \([0-9a-f]*\).*/\1/p' "$1" | head -1; }

mkdir -p build
start build/lend-console.out
for d in DOCS WORK WORK/IN WORK/OUT; do say "mkdir $d"; done
say 'write --create --stdin WORK/IN/NOTE.TXT'; say 'what A4 is to read'; printf '\004' >&3; sleep 1
say 'write --create --stdin DOCS/README.TXT'; say 'not lent to anyone'; printf '\004' >&3; sleep 1
# KEYS.TXT fills the eight places with the image's key, as the bench board's card does (docs/lending.md, section 15):
# a lent key must still log in
say 'write --create --stdin KEYS.TXT'
for i in 1 2 3 4 5 6 7; do
    rm -f build/lend-fill$i build/lend-fill$i.pub
    ssh-keygen -q -t ed25519 -N '' -C '' -f build/lend-fill$i
    say "reader fill$i ssh-ed25519 $(cut -d' ' -f2 build/lend-fill$i.pub) a place taken"
done
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
say "net time 10.0.0.1 ${SNTP:-12300}" 3

t5=$(lent "$OWNER" "$A5.pub" 8 'read:WORK/*' 'create:WORK/OUT/*')
t4=$(lent "$A5" "$A4.pub" 1 --on "$t5" 'read:WORK/IN/*')
wide=$(token "$A5" "$A4.pub" $NOW 1 --on "$t5" 'read:WORK/IN/*' 'write:WORK/*')
away=$(lent "$A5" "$A4.pub" 1 --on "$t5" --scope 'key:ffff*' 'read:WORK/IN/*')
# `token` itself refuses what the board is about to: a block wider than the one before, and A4's seed on A5's token
"$TOKEN_TOOL" --op append --on "$t5" --to "$(cat "$A4.pub")" --until none --seed-in '16:WORK/IN/*' '17:WORK/*' < "$A5" > build/lend-wide.out
grep -q '"rule":"token.wider".*"effect":"17:WORK/\*"' build/lend-wide.out || { echo "lend.sh: token made a wider block"; cat build/lend-wide.out; exit 1; }
"$TOKEN_TOOL" --op append --on "$t5" --to "$(cat "$A4.pub")" --until none --seed-in '16:WORK/IN/*' < "$A4" > build/lend-notlast.out
grep -q '"rule":"token.not-last-key"' build/lend-notlast.out || { echo "lend.sh: token signed with a key the token does not name"; exit 1; }
[ -n "$t5" ] && [ -n "$t4" ] && [ -n "$away" ] || { echo "lend.sh: token made no token"; exit 1; }
{
    as "$A5" 'list WORK'
    sent "$OWNER" "$t5" "lend --stdin"
} > build/lend-a5.out
# a program A5 starts keeps what the token lends while it waits, though the owner's write makes the keys be read again
# (docs/lending.md, section 16)
as "$A5" 'start fail later 9000 WORK/OUT/L1.TXT' > build/lend-later.out
sent "$OWNER" 'by the owner' 'write --create --stdin WORK/T.TXT' >> build/lend-later.out
sleep 12
as "$A5" "said $(grep -o '"program":[0-9]*' build/lend-later.out | head -1 | cut -d: -f2)" >> build/lend-later.out
{
    as "$A5" 'list WORK'
    sent "$A5" 'made by A5' 'write --create --stdin WORK/OUT/R.TXT'
    as "$A5" 'peek DOCS/README.TXT'
    as "$A5" 'peek KEYS.TXT'
    sent "$A5" 'x' 'write --create --stdin DOCS/NEW.TXT'
} > build/lend-a5-does.out
{
    as "$A4" 'list WORK'
    sent "$A5" "$t4" "lend --stdin"
    as "$A4" 'peek WORK/IN/NOTE.TXT'
    sent "$A4" 'x' 'write --create --stdin WORK/OUT/A4.TXT'
    as "$A4" 'list WORK/OUT'
    as "$A4" 'peek DOCS/README.TXT'
} > build/lend-a4.out
{
    sent "$A5" "$wide" "lend --stdin"
    sent "$A5" "$away" "lend --stdin"
    as "$OWNER" lend
} > build/lend-wider.out
id5=$(id_of build/lend-a5.out)
id4=$(id_of build/lend-a4.out)
{
    as "$A4" "lend --no $id5"
    as "$A5" "lend --no $id4"
    as "$A4" 'peek WORK/IN/NOTE.TXT'
    as "$A5" 'list WORK'
    as "$OWNER" "lend --no $id5"
    as "$A5" 'list WORK'
    as "$OWNER" 'cat LOG.TXT'
} > build/lend-back.out
stop
cat build/lend-a5.out build/lend-a5-does.out build/lend-a4.out build/lend-wider.out build/lend-back.out | cut -c1-200
ok=0
# before the token: A5 may not log in; the owner's lend says what it lends
grep -q 'and from KEYS.TXT on the disk: 7' build/lend-console.out || ok=1
grep -q '"state":"waiting"' build/lend-later.out || ok=1
grep -q '^    written$' build/lend-later.out || ok=1
grep -q 'Permission denied' build/lend-a5.out || ok=1
grep -q 'lent: key:[0-9a-f]* may log in, and is lent 2; id ' build/lend-a5.out || ok=1
[ -n "$id5" ] || ok=1
# A5: WORK read, a file made under WORK/OUT; DOCS, KEYS.TXT and a write in DOCS refused
grep -q '"type":"entry","path":"WORK/IN"' build/lend-a5-does.out || ok=1
grep -q '"path":"WORK/OUT/R.TXT","changed":true,"created":true' build/lend-a5-does.out || ok=1
[ "$(grep -c 'PERMISSION_DENIED' build/lend-a5-does.out)" = 3 ] || ok=1
# A4: no login before; lent by A5; its note read; WORK/OUT and DOCS refused, and nothing written
[ "$(grep -c 'Permission denied' build/lend-a4.out)" = 1 ] || ok=1
grep -q 'lent: key:[0-9a-f]* may log in, and is lent 1; id ' build/lend-a4.out || ok=1
grep -q '"text":"what A4 is to read"' build/lend-a4.out || ok=1
[ "$(grep -c 'PERMISSION_DENIED' build/lend-a4.out)" = 3 ] || ok=1
grep -q '"path":"WORK/OUT/A4.TXT","changed":true' build/lend-a4.out && ok=1
# wider, and for another board: refused, and the list has the two tokens lent
grep -q 'not lent: it lends more than the key that lent it holds' build/lend-wider.out || ok=1
grep -q 'not lent: it is for another board' build/lend-wider.out || ok=1
[ "$(grep -c ' lends [12]$' build/lend-wider.out)" = 2 ] || ok=1
# taking back: A4 may not take back A5's; A5 takes back A4's; A4 is out, A5 is in until the owner takes back its own
grep -q 'lend --no is an owner' build/lend-back.out || ok=1
[ "$(grep -c 'taken back: ' build/lend-back.out)" = 2 ] || ok=1
[ "$(grep -c 'Permission denied' build/lend-back.out)" = 2 ] || ok=1
[ "$(grep -c '"type":"entry","path":"WORK/IN"' build/lend-back.out)" = 1 ] || ok=1
# the record: two lent, two taken back, and A5's file made under its key
[ "$(grep -c ' lend key:' build/lend-back.out)" = 2 ] || ok=1
[ "$(grep -c ' unlend [0-9a-f]' build/lend-back.out)" = 2 ] || ok=1
grep -q ' agent write WORK/OUT/R.TXT ' build/lend-back.out || ok=1
# the record names the token a lent key acted under (step 6), and a second reader holds each such line to its token
p5=$(printf %s "$id5" | cut -c1-16)
grep -q " agent write WORK/OUT/R.TXT .* token:$p5 " build/lend-back.out || ok=1
grep -q " agent lend key:[0-9a-f]* .* token:$p5 " build/lend-back.out || ok=1
grep -q " owner lend key:[0-9a-f]* .* token:" build/lend-back.out && ok=1
rm -f build/lend-log.txt build/lend-lent.txt
mcopy -n -i "$DISK" ::LOG.TXT build/lend-log.txt && mcopy -n -i "$DISK" ::LENT.TXT build/lend-lent.txt || ok=1
python3 tests/checklog.py build/lend-log.txt | tail -1
python3 tests/checklog.py build/lend-log.txt > /dev/null || ok=1
python3 tests/checklent.py build/lend-log.txt build/lend-lent.txt || ok=1
# and it can fail: without A5's token kept, A5's lines name a token it does not know
tail -n 1 build/lend-lent.txt > build/lend-lent-one.txt
python3 tests/checklent.py build/lend-log.txt build/lend-lent-one.txt > build/lend-lent-one.out && ok=1
grep -q 'names a token LENT.TXT does not hold' build/lend-lent-one.out || ok=1
# a full LENT.TXT (section 17): tokens that are over make room, and one that still lends does not
for k in c d; do rm -f build/lend-$k build/lend-$k.pub; ssh-keygen -q -t ed25519 -N '' -C '' -f build/lend-$k; done
tc=$(lent "$OWNER" build/lend-c.pub 8 'read:WORK/*')
td=$(lent "$OWNER" build/lend-d.pub 8 'read:WORK/IN/*')
full() {    # full <token> <file> [a token to begin with]: 8 KB and no more, in whole lines
    python3 -I -c "import sys; a = sys.argv; f = (a[3] + '\\n') if len(a) > 3 else ''; line = a[1] + '\\n'; open(a[2], 'w', newline='').write(f + line * ((8192 - len(f)) // len(line)))" "$@"
    mcopy -n -o -i "$DISK" "$2" ::LENT.TXT
}
again() {    # the disk started again, the token $1 lent by the owner, and the list
    start build/lend-full-console.out
    # the test's clock stands still, and the record has gone on: `back` has the board take it all the same (docs/clock.md)
    say 'net up'; say 'net ssh on' 4; say "net time 10.0.0.1 ${SNTP:-12300} back" 3
    sent "$OWNER" "$1" "lend --stdin"
    as "$OWNER" lend
    stop
}
full "$t5" build/lend-full.txt "$tc" || ok=1
again "$td" > build/lend-full.out
cut -c1-200 build/lend-full.out
grep -q 'lent: key:[0-9a-f]* may log in, and is lent 1; id ' build/lend-full.out || ok=1
[ "$(grep -c ' lends 1$' build/lend-full.out)" = 2 ] || ok=1
grep -q 'lends nothing' build/lend-full.out && ok=1
mcopy -n -o -i "$DISK" ::LENT.TXT build/lend-full-after.txt && printf '%s\n%s\n' "$tc" "$td" | cmp -s - build/lend-full-after.txt || ok=1
full "$tc" build/lend-live.txt || ok=1
again "$td" > build/lend-live.out
grep -q 'LENT.TXT is full of tokens that still lend' build/lend-live.out || ok=1
mcopy -n -o -i "$DISK" ::LENT.TXT build/lend-live-after.txt && cmp -s build/lend-live.txt build/lend-live-after.txt || ok=1
[ $ok = 0 ] && echo "a full LENT.TXT: tokens that are over make room, and those that still lend are kept"
exit $ok
