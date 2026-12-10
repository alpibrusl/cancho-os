#!/bin/sh
# An agent's key and what it is granted (docs/permissions.md, slice 5), in QEMU's virt machine.
#   ./agents.sh <disk image> <owner key> <agent key>
# The image is written to. The kernel must have been built with AUTHORIZED=<owner key>.pub.
# At the console three directories and three files are made, and KEYS.TXT with one line: the agent's key, granted
# to read DOCS and to write WORK/OUT. Then, with OpenSSH's client and the agent's key:
#   what it is granted works (list, peek, write, replace, move, under those two directories);
#   everything else is refused: a file at the top, a directory beside the granted one, the top's listing, a write
#   where it may only read, KEYS.TXT itself, and every command of the shell's that is not a tool (`ls` and `cat`
#   are tools, and are refused what is not granted).
# The record must say an agent's key made the changes. Then the owner writes the file again without the grant to
# write, and the same write is refused. Last, a grant that ends on a day: refused when the day is over, refused
# while the board does not know the date, and (with SNTP=<port> of a machine that tells the time) allowed once it
# does. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; AGENT=$3
akey=$(awk '{print $2}' "$AGENT.pub")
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
# the same with a line of input, for `write`, which reads what it is to write
sent() { key=$1; text=$2; shift 2; echo "\$ ssh ($(basename "$key")) $*"; printf '%s\n' "$text" | ssh -i "$key" $opts cancho@127.0.0.1 "$@" 2>&1 | tr -d '\r' | sed 's/^/    /'; }

mkdir -p build
start build/agents1.out
for d in DOCS WORK WORK/OUT WORK/OTHER; do say "mkdir $d"; done
say 'write --create --stdin DOCS/README.TXT'; say 'what the agent may read'; printf '\004' >&3; sleep 1
say 'write --create --stdin SECRET.TXT'; say 'not for the agent'; printf '\004' >&3; sleep 1
say 'write --create --stdin WORK/OTHER/MINE.TXT'; say 'beside what is granted'; printf '\004' >&3; sleep 1
say 'write --create --stdin KEYS.TXT'; say "agent builder ssh-ed25519 $akey read:DOCS write:WORK/OUT listen:7001 the builder"; printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
{
    as "$AGENT" 'list DOCS'
    as "$AGENT" 'peek docs/readme.txt'
    sent "$AGENT" 'made by an agent' 'write --create --stdin WORK/OUT/R.TXT'
    as "$AGENT" 'replace --old agent --new AGENT WORK/OUT/R.TXT'
    as "$AGENT" 'move WORK/OUT/R.TXT DONE.TXT'
    as "$AGENT" 'hash WORK/OUT/DONE.TXT'
} > build/agents-yes.out
{
    as "$AGENT" 'hash SECRET.TXT'
    as "$AGENT" 'peek KEYS.TXT'
    as "$AGENT" 'list .'
    as "$AGENT" 'list WORK'
    as "$AGENT" 'hash WORK/OTHER/MINE.TXT'
    as "$AGENT" 'seek agent WORK/OTHER/MINE.TXT'
    as "$AGENT" 'hash OLD/00000001.V'
    sent "$AGENT" 'x' 'write --create --stdin DOCS/NEW.TXT'
    sent "$AGENT" 'x' 'write --create --stdin WORK/OTHER/NEW.TXT'
    sent "$AGENT" 'x' 'write --create --stdin TOP.TXT'
    as "$AGENT" 'replace --old read --new write DOCS/README.TXT'
    as "$AGENT" 'move DOCS/README.TXT GONE.TXT'
} > build/agents-no.out
{
    as "$AGENT" ls
    as "$AGENT" 'cat SECRET.TXT'
    as "$AGENT" 'remove DOCS/README.TXT'
    as "$AGENT" 'copy SECRET.TXT WORK/OUT/S.TXT'
    as "$AGENT" 'net ssh off'
    as "$AGENT" restart
    as "$AGENT" 'fail trap'
} > build/agents-shell.out
as "$OWNER" 'cat LOG.TXT' > build/agents-log.out
# programs that stay (docs/programs.md, 12d): the owner starts one that waits; the agent starts two tools, sees only
# its own, may not end the owner's or start `fail`; what its tools change is under its grant, and the record names it.
# Every line that runs a program is given a number too (docs/programs.md, 13c): the numbers are read from the answers.
number() { grep -o '"program":[0-9]*' "$1" | head -1 | cut -d: -f2; }
as "$OWNER" 'start fail wait' > build/agents-start.out
first=$(number build/agents-start.out)
{
    cat build/agents-start.out
    as "$AGENT" 'start move WORK/OUT/DONE.TXT D2.TXT' > build/agents-move.out
    cat build/agents-move.out
    as "$AGENT" 'start move WORK/OUT/D2.TXT DONE.TXT'
    as "$AGENT" 'start fail wait'
    as "$AGENT" "end $first"
    as "$AGENT" "said $(number build/agents-move.out)"
} > build/agents-programs.out
as "$AGENT" programs > build/agents-theirs.out
{
    as "$OWNER" programs
    as "$OWNER" "end $first"
    as "$OWNER" "end $first"
    as "$OWNER" 'cat LOG.TXT'
} > build/agents-owner.out
# a program that serves (docs/programs.md, 14d): the agent may listen on the port its line grants (7001) and on no other;
# no key may listen on the kernel's own port (22)
{
    as "$AGENT" 'start serve 7001' > build/agents-serve1.out
    cat build/agents-serve1.out
    as "$AGENT" 'start serve 7002' > build/agents-serve2.out
    cat build/agents-serve2.out
    as "$OWNER" 'start serve 22' > build/agents-serve3.out
    cat build/agents-serve3.out
    sleep 1
    as "$AGENT" "said $(number build/agents-serve2.out)"
    as "$OWNER" "said $(number build/agents-serve3.out)"
    as "$AGENT" programs
    as "$AGENT" "end $(number build/agents-serve1.out)"
} > build/agents-serve.out
# who a program is, read again while it runs (docs/programs.md, 15c): one that writes later, with its grant as it is, writes,
# recorded with the agent's key; another, still waiting when the grant is narrowed below, is refused its write
as "$AGENT" 'start fail later 1500 WORK/OUT/L1.TXT' > build/agents-later1.out
sleep 3
as "$AGENT" "said $(number build/agents-later1.out)" >> build/agents-later1.out
as "$AGENT" 'start fail later 6000 WORK/OUT/L2.TXT' > build/agents-later2.out
# the grant to write is taken away: the owner writes the file again with `read:` where `write:` was
sent "$OWNER" "agent builder ssh-ed25519 $akey read:DOCS read:WORK/OUT the builder" "write --if-sha256 $(printf '%s\n' "agent builder ssh-ed25519 $akey read:DOCS write:WORK/OUT listen:7001 the builder" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1) --max-diff-lines 0 --stdin KEYS.TXT" > build/agents-change.out
{
    sent "$AGENT" 'again' 'write --create --stdin WORK/OUT/R2.TXT'
    as "$AGENT" 'hash WORK/OUT/DONE.TXT'
} > build/agents-after.out
sleep 9
as "$AGENT" "said $(number build/agents-later2.out)" >> build/agents-later2.out
as "$OWNER" 'ls WORK/OUT' > build/agents-ls.out
# a grant that ends on a day (docs/permissions.md): one whose day is over grants nothing; one whose day is to come
# grants nothing either while the board has not been told the date; and once it has (SNTP names the port of a machine
# that says what time it is, tests/sntp.py: without it this part is left out), it grants what it says. SNTP2, a second one
# three days on, is the day that ends while a program runs (docs/programs.md, 15c).
sha() { { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1; }
line2="agent builder ssh-ed25519 $akey read:DOCS read:WORK/OUT the builder"
line3="agent builder ssh-ed25519 $akey read:DOCS until:2020-01-01 the builder"
line4="agent builder ssh-ed25519 $akey read:DOCS until:2999-12-31 the builder"
{
    sent "$OWNER" "$line3" "write --if-sha256 $(printf '%s\n' "$line2" | sha) --max-diff-lines 0 --stdin KEYS.TXT"
    as "$AGENT" 'list DOCS'
    sent "$OWNER" "$line4" "write --if-sha256 $(printf '%s\n' "$line3" | sha) --max-diff-lines 0 --stdin KEYS.TXT"
    as "$AGENT" 'list DOCS'
} > build/agents-until.out
: > build/agents-dated.out
: > build/agents-moment.out
if [ -n "${SNTP:-}" ]; then
    say "net time 10.0.0.1 $SNTP" 3
    as "$AGENT" 'list DOCS' > build/agents-dated.out
    # a grant that ends at a moment (docs/lending.md 6): the board is at 14:40:12; one that ended at 14:40 grants
    # nothing, though its day is not over; one that ends at 14:45 grants what it says
    line5="agent builder ssh-ed25519 $akey read:DOCS until:2026-11-27T14:40Z the builder"
    line6="agent builder ssh-ed25519 $akey read:DOCS until:2026-11-27T14:45Z the builder"
    {
        sent "$OWNER" "$line5" "write --if-sha256 $(printf '%s\n' "$line4" | sha) --max-diff-lines 0 --stdin KEYS.TXT"
        as "$AGENT" 'list DOCS'
        sent "$OWNER" "$line6" "write --if-sha256 $(printf '%s\n' "$line5" | sha) --max-diff-lines 0 --stdin KEYS.TXT"
        as "$AGENT" 'list DOCS'
    } > build/agents-moment.out
fi
# the agent's key taken out while a program it started waits: the program is ended, why `revoked`, and the record says so
{
    as "$AGENT" 'start fail later 60000 DOCS/L3.TXT' > build/agents-later3.out
    cat build/agents-later3.out
    as "$OWNER" 'remove KEYS.TXT'
    sleep 1
    as "$OWNER" programs
    as "$OWNER" 'cat LOG.TXT'
    as "$AGENT" programs
} > build/agents-revoke.out
# a day that ends while a program runs: its grant `until:` the board's date, and then the date told to the board is three
# days on (a second machine that says the time, SNTP2); within a minute the program is given nothing, and its write is refused
: > build/agents-expired.out
if [ -n "${SNTP2:-}" ]; then
    {
        sent "$OWNER" "agent builder ssh-ed25519 $akey write:WORK/OUT until:2026-11-27 the builder" 'write --create --stdin KEYS.TXT'
        as "$AGENT" 'start fail later 65000 WORK/OUT/L4.TXT' > build/agents-later4.out
        cat build/agents-later4.out
    } > build/agents-expired.out
    say "net time 10.0.0.1 $SNTP2" 3
    sleep 70
    as "$AGENT" "said $(number build/agents-later4.out)" >> build/agents-expired.out
fi
stop
cat build/agents-yes.out build/agents-no.out build/agents-shell.out build/agents-log.out build/agents-programs.out build/agents-theirs.out build/agents-owner.out build/agents-serve.out build/agents-change.out build/agents-after.out build/agents-ls.out build/agents-until.out build/agents-dated.out build/agents-moment.out build/agents-later1.out build/agents-later2.out build/agents-revoke.out build/agents-expired.out | cut -c1-240
ok=0
# what is granted
[ "$(grep -c '"ok":true' build/agents-yes.out)" = 6 ] || ok=1
grep -q '"path":"WORK/OUT/R.TXT","changed":true,"created":true' build/agents-yes.out || ok=1
grep -q '"path":"WORK/OUT/R.TXT","to":"WORK/OUT/DONE.TXT","changed":true' build/agents-yes.out || ok=1
grep -q '"text":"what the agent may read"' build/agents-yes.out || ok=1
[ "$(grep -c '"ok":false\|"type":"error"' build/agents-yes.out)" = 0 ] || ok=1
# what is not: twelve commands, each refused, none answered
[ "$(grep -c '^\$ ssh' build/agents-no.out)" = 12 ] || ok=1
[ "$(grep -c '"ok":false' build/agents-no.out)" = 12 ] || ok=1
[ "$(grep -c '"ok":true\|"type":"hash"\|"type":"match"\|"type":"entry"' build/agents-no.out)" = 0 ] || ok=1
grep -q 'not for the agent\|beside what is granted' build/agents-no.out && ok=1
# (`ls` and `cat` are the tools `list` and `peek`: an agent may type them, and they are held to its grants)
[ "$(grep -c "this key is an agent's" build/agents-shell.out)" = 5 ] || ok=1
[ "$(grep -c "io.permission-denied" build/agents-shell.out)" = 2 ] || ok=1
grep -q 'not for the agent' build/agents-shell.out && ok=1
# the record: three changes by an agent's key; and what it reached for and was refused, each said to be refused
# (docs/refused.md; until 0.0.73 a refused call left no line), never as a change
[ "$(grep ' key:[0-9a-f]* agent ' build/agents-log.out | grep -vc ' agent refused-')" = 3 ] || ok=1
for t in 'refused-read SECRET.TXT' 'refused-read KEYS.TXT' 'refused-read WORK/OTHER/MINE.TXT' 'refused-write TOP.TXT' 'refused-write DOCS/NEW.TXT' 'refused-write DOCS/README.TXT'; do
    grep -q " agent $t " build/agents-log.out || { echo "the record has no line: $t"; ok=1; }
done
grep -q ' agent move WORK/OUT/DONE.TXT WORK/OUT/R.TXT ' build/agents-log.out || ok=1
grep -v ' agent refused-' build/agents-log.out | grep -q 'NEW.TXT\|TOP.TXT\|GONE.TXT' && ok=1
# programs that stay: the agent's two are started and end; it sees two programs, not the owner's, which it may not
# end; `fail` is not its to start; the owner sees all three and ends its own once; the record names the agent
[ "$(grep -c '"command":"start","schema":"start.v1","data"' build/agents-programs.out)" = 3 ] || ok=1
grep -q "this key is an agent's" build/agents-programs.out || ok=1
grep -q '"rule":"programs.not-yours"' build/agents-programs.out || ok=1
grep -q '"path":"WORK/OUT/DONE.TXT","to":"WORK/OUT/D2.TXT","changed":true' build/agents-programs.out || ok=1
[ "$(grep -c '"type":"program"' build/agents-theirs.out)" = 2 ] || ok=1
grep -q '"line":"fail wait"' build/agents-theirs.out && ok=1
[ "$(grep -c '"type":"program"' build/agents-owner.out)" = 3 ] || ok=1
grep -q "\"program\":$first,\"changed\":true,\"was\":\"waiting\"" build/agents-owner.out || ok=1
grep -q "\"program\":$first,\"changed\":false" build/agents-owner.out || ok=1
[ "$(grep -c ' key:[0-9a-f]* agent start move ' build/agents-owner.out)" = 2 ] || ok=1
grep -q ' key:[0-9a-f]* agent move WORK/OUT/D2.TXT WORK/OUT/DONE.TXT ' build/agents-owner.out || ok=1
grep -q ' key:[0-9a-f]* owner end fail ' build/agents-owner.out || ok=1
# read again while it runs: written under the grant it had; refused under the grant it was narrowed to, and not made
grep -q '^ *written$' build/agents-later1.out || ok=1
grep -q ' key:[0-9a-f]* agent write WORK/OUT/L1.TXT ' build/agents-revoke.out || ok=1
grep -q '^ *refused: 13$' build/agents-later2.out || ok=1
grep -q 'L2.TXT' build/agents-ls.out && ok=1
# taken out: ended, revoked, with a line; and the key logs in no more
grep -q "\"program\":$(number build/agents-later3.out),.*\"state\":\"ended\",\"why\":\"revoked\"" build/agents-revoke.out || ok=1
grep -q ' kernel kernel revoke key:[0-9a-f]* ' build/agents-revoke.out || ok=1
grep -q 'Permission denied' build/agents-revoke.out || ok=1
if [ -n "${SNTP2:-}" ]; then
    grep -q '^ *refused: 13$' build/agents-expired.out || ok=1
fi
# serving: 7001 is listened on; 7002 and 22 are refused where the program asks for them, and end
grep -q '"line":"serve 7001".*"listens":\[7001\]' build/agents-serve.out || ok=1
[ "$(grep -c '^ *refused: listen.not-granted 7002' build/agents-serve.out)" = 1 ] || ok=1
[ "$(grep -c '^ *refused: listen.not-granted 22' build/agents-serve.out)" = 1 ] || ok=1
grep -q '"line":"serve 7002".*"state":"ended","value":1' build/agents-serve.out || ok=1
grep -q '"changed":true,"was":"waiting"' build/agents-serve.out || ok=1
# after the grant is narrowed: the write is refused, the read still answered, and nothing was made
grep -q '"path":"KEYS.TXT","changed":true' build/agents-change.out || ok=1
grep -q '"ok":false' build/agents-after.out || ok=1
grep -q '"type":"hash","path":"WORK/OUT/DONE.TXT"' build/agents-after.out || ok=1
grep -q 'DONE.TXT' build/agents-ls.out || ok=1
grep -q 'R2.TXT\|NEW.TXT' build/agents-ls.out && ok=1
# a grant whose day is over, and one whose day cannot be told to have come: both refused, nothing listed
[ "$(grep -c '"path":"KEYS.TXT","changed":true' build/agents-until.out)" = 2 ] || ok=1
[ "$(grep -c 'io.permission-denied' build/agents-until.out)" = 2 ] || ok=1
grep -q '"type":"entry"' build/agents-until.out && ok=1
if [ -n "${SNTP:-}" ]; then
    grep -q '"type":"entry","path":"DOCS/README.TXT"' build/agents-dated.out || ok=1
    # the moment that is past: refused; the one to come: listed, once
    [ "$(grep -c '"path":"KEYS.TXT","changed":true' build/agents-moment.out)" = 2 ] || ok=1
    [ "$(grep -c 'io.permission-denied' build/agents-moment.out)" = 1 ] || ok=1
    grep -q '"type":"entry","path":"DOCS/README.TXT"' build/agents-moment.out || ok=1
fi
exit $ok
