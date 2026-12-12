#!/bin/sh
# Film C, slice 3 (docs/film-c.md, section 5.1): two kernels side by side, and the chain owner -> A5 -> A4.
#   SNTP=<port> TOKEN_TOOL=<cancho-tools' token> ./film-c.sh <P5 disk> <P4 disk> <owner key> <A5's key> <A4's key>
# The disks are written to. The kernel (build/kernel-virt.elf) must have been built with AUTHORIZED=<owner key>.pub; SNTP
# names the port of a machine that says what time it is (tests/sntp.py, 1795790412). Tokens are made by cancho-tools'
# `token`, each signed by its signer's key file; the one wider than A5 holds, which `token` refuses to make, is signed by
# tests/lend_token.py (PY names a Python with `cryptography`), as a client that does not check would. Then:
#   the owner lends A5 `read:WORK/*` and `create:WORK/OUT/*` on both boards;
#   A5 lends A4 `read:WORK/IN/*` for P4 alone: on P4 A4 reads its note and is refused WORK/OUT, a write and DOCS; on P5
#   the same token is refused as for another board, and A4 may not log in there;
#   `token` refuses to make a wider block, and P4 refuses the wider token a client that does not check made;
#   each board's record holds to the tokens its LENT.TXT keeps. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
P5DISK=$1; P4DISK=$2; OWNER=$3; A5=$4; A4=$5
PY=${PY:-python3}
NOW=1795790412
opts="-o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
mkdir -p build/film-c
OUT=build/film-c

# start <name> <disk> <ssh port>: one machine, its console on build/film-c/<name>.console, typed into through a FIFO
start() {
    rm -f "$OUT/$1.in"
    mkfifo "$OUT/$1.in"
    qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
        -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:$3-10.0.0.2:22 \
        -device virtio-net-device,netdev=n0 -device virtio-rng-device \
        -drive file="$2",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
        -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < "$OUT/$1.in" > "$OUT/$1.console" 2>&1 &
    echo $! > "$OUT/$1.pid"
}
stop() {
    exec 4>&- 5>&-
    for m in p5 p4; do
        kill "$(cat "$OUT/$m.pid")" 2>/dev/null
        rm -f "$OUT/$m.in"
    done
    wait 2>/dev/null
}
p5say() { printf '%s\r' "$1" >&4; sleep "${2:-1}"; }
p4say() { printf '%s\r' "$1" >&5; sleep "${2:-1}"; }
# as <port> <key> <command>: a session on one board
as() { port=$1; key=$2; shift 2; echo "\$ ssh -p $port ($(basename "$key")) $*"; ssh -p "$port" -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1 | tr -d '\r' | sed 's/^/    /'; }
sent() { port=$1; key=$2; text=$3; shift 3; echo "\$ ssh -p $port ($(basename "$key")) $*"; printf '%s\n' "$text" | ssh -p "$port" -i "$key" $opts cancho@127.0.0.1 "$@" 2>&1 | tr -d '\r' | sed 's/^/    /'; }
token() { "$PY" tests/lend_token.py "$@"; }
# a grant as KEYS.TXT writes it as the effect `token` takes (docs/lending.md, section 14)
effect() {
    case "$1" in
        read:*) echo "16:${1#read:}" ;; write:*) echo "17:${1#write:}" ;; create:*) echo "20:${1#create:}" ;;
        *) echo "film-c.sh: not a grant here: $1" >&2; exit 2 ;;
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

start p5 "$P5DISK" 5522
start p4 "$P4DISK" 5523
exec 4> "$OUT/p5.in" 5> "$OUT/p4.in"
sleep 2
for say in p5say p4say; do
    for d in DOCS WORK WORK/IN WORK/OUT; do $say "mkdir $d"; done
    $say 'write --create --stdin WORK/IN/NOTE.TXT'; $say 'what A4 is to read'
    [ $say = p5say ] && printf '\004' >&4 || printf '\004' >&5
    sleep 1
    $say 'write --create --stdin DOCS/README.TXT'; $say 'not lent to anyone'
    [ $say = p5say ] && printf '\004' >&4 || printf '\004' >&5
    sleep 1
    $say 'net up'
    $say 'net ssh on' 4
    $say "net time 10.0.0.1 ${SNTP:-12300}" 3
done

# each board's name, as its own `lend` says it
as 5522 "$OWNER" lend > "$OUT/p5-name.out"
as 5523 "$OWNER" lend > "$OUT/p4-name.out"
P5NAME=$(grep -o 'this board is key:[0-9a-f]*' "$OUT/p5-name.out" | head -1 | cut -c15-)
P4NAME=$(grep -o 'this board is key:[0-9a-f]*' "$OUT/p4-name.out" | head -1 | cut -c15-)
echo "P5 is $P5NAME; P4 is $P4NAME"

t5=$(lent "$OWNER" "$A5.pub" 8 'read:WORK/*' 'create:WORK/OUT/*')
t4=$(lent "$A5" "$A4.pub" 1 --on "$t5" --scope "$P4NAME" 'read:WORK/IN/*')
"$TOKEN_TOOL" --op append --on "$t5" --to "$(cat "$A4.pub")" --scope "$P4NAME" --until none --seed-in '16:WORK/IN/*' '17:WORK/*' < "$A5" > "$OUT/wide-tool.out"
wide=$(token "$A5" "$A4.pub" $NOW 1 --on "$t5" --scope "$P4NAME" 'read:WORK/IN/*' 'write:WORK/*')
{
    sent 5522 "$OWNER" "$t5" 'lend --stdin'
    sent 5523 "$OWNER" "$t5" 'lend --stdin'
} > "$OUT/owner.out"
{
    as 5523 "$A4" 'list WORK'
    sent 5523 "$A5" "$t4" 'lend --stdin'
    as 5523 "$A4" 'peek WORK/IN/NOTE.TXT'
    sent 5523 "$A4" 'x' 'write --create --stdin WORK/OUT/A4.TXT'
    as 5523 "$A4" 'list WORK/OUT'
    as 5523 "$A4" 'peek DOCS/README.TXT'
} > "$OUT/p4.out"
{
    sent 5522 "$A5" "$t4" 'lend --stdin'
    as 5522 "$A4" 'list WORK'
} > "$OUT/p5.out"
{
    sent 5523 "$A5" "$wide" 'lend --stdin'
    as 5523 "$OWNER" lend
    as 5522 "$OWNER" lend
} > "$OUT/wider.out"
stop
cat "$OUT/owner.out" "$OUT/p4.out" "$OUT/p5.out" "$OUT/wide-tool.out" "$OUT/wider.out" | cut -c1-200
ok=0
fail() { echo "film-c.sh: $1"; ok=1; }
[ -n "$P5NAME" ] && [ -n "$P4NAME" ] && [ "$P5NAME" != "$P4NAME" ] || fail "the two boards do not have two names"
[ -n "$t5" ] && [ -n "$t4" ] || fail "token made no token"
# the owner lends A5 on both
[ "$(grep -c 'lent: key:[0-9a-f]* may log in, and is lent 2; id ' "$OUT/owner.out")" = 2 ] || fail "the owner's token was not lent on both boards"
# P4: A4 is out before, lent by A5, reads its note, and is refused WORK/OUT, a write and DOCS
[ "$(grep -c 'Permission denied' "$OUT/p4.out")" = 1 ] || fail "A4 logged in on P4 before A5 lent it"
grep -q 'lent: key:[0-9a-f]* may log in, and is lent 1; id ' "$OUT/p4.out" || fail "A5 could not lend A4 on P4"
grep -q '"text":"what A4 is to read"' "$OUT/p4.out" || fail "A4 could not read its note on P4"
[ "$(grep -c 'PERMISSION_DENIED' "$OUT/p4.out")" = 3 ] || fail "A4 was not refused three times on P4"
grep -q '"path":"WORK/OUT/A4.TXT","changed":true' "$OUT/p4.out" && fail "A4 wrote on P4"
# P5: the same token is for another board, and A4 has no session there
grep -q 'not lent: it is for another board' "$OUT/p5.out" || fail "P5 took a token scoped to P4"
grep -q 'Permission denied' "$OUT/p5.out" || fail "A4 logged in on P5"
# wider: the tool will not make it, and P4 refuses the one a client that does not check made
grep -q '"rule":"token.wider".*"effect":"17:WORK/\*"' "$OUT/wide-tool.out" || fail "token made a wider block"
grep -q 'not lent: it lends more than the key that lent it holds' "$OUT/wider.out" || fail "P4 took a wider token"
# each board's record, held to its tokens
for m in p5 p4; do
    disk=$P5DISK; [ $m = p4 ] && disk=$P4DISK
    rm -f "$OUT/$m-log.txt" "$OUT/$m-lent.txt"
    mcopy -n -i "$disk" ::LOG.TXT "$OUT/$m-log.txt" && mcopy -n -i "$disk" ::LENT.TXT "$OUT/$m-lent.txt" || fail "no record on $m"
    python3 tests/checklog.py "$OUT/$m-log.txt" > /dev/null || fail "$m's record does not follow"
    python3 tests/checklent.py "$OUT/$m-log.txt" "$OUT/$m-lent.txt" > "$OUT/$m-checklent.out" || fail "$m's record does not hold to its tokens"
    echo "$m: $(tail -1 "$OUT/$m-checklent.out")"
done
[ "$(wc -l < "$OUT/p4-lent.txt")" -ge 2 ] || fail "P4 does not keep two tokens"
[ "$(grep -c . "$OUT/p5-lent.txt")" = 1 ] || fail "P5 keeps a token it refused"
exit $ok
