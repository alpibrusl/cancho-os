#!/bin/sh
# What an agent's key may spend, held by the kernel (docs/budgets-secrets.md, section 3), in QEMU's virt machine, against
# the model that is a script (tests/model.py).
#   ./budgets.sh <disk image> <owner key> [port]
# The image is written to; it must be a FAT volume, and `mcopy` must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. Three agents' keys are made here for the test, with `ssh-keygen`, and are nobody's.
# KEYS.TXT gives each the model's port and HELLO.TXT, and:
#   timeless  `spend:time:0/run`: its run has no time, so the connection to the model is refused where it is asked for
#             (the agent says `budget.spent`), and no request reaches the model;
#   small     `spend:out:600/run`: its first request is more than 600 bytes, so the bytes past the budget are not sent
#             (122, a quota passed; the agent says `budget.spent`) and the model never has a whole request;
#   plain     no `spend:` word: an agent's defaults (40,000 tokens, 4 MB a run), which this run is well inside: the
#             model is asked twice and answers from the file.
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; PORT=${3:-8795}
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
D=build/budgets
rm -rf "$D"
mkdir -p "$D"
for n in timeless small plain; do
    ssh-keygen -q -t ed25519 -N '' -C "budgets test $n" -f "$D/$n" || exit 1
done
printf 'agents first\nlent, not given\n' > "$D/hello.txt"
mcopy -o -i "$DISK" "$D/hello.txt" ::HELLO.TXT || exit 1
python3 tests/model.py "$PORT" "$D/asked.log" "$D/hello.txt" > "$D/server.log" 2>&1 &
SERVER=$!
touch "$D/asked.log"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$D/console.out" 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; shift; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r'; }
grant="net:10.0.0.1:$PORT read:HELLO.TXT"

say 'write --create --stdin KEYS.TXT'
say "agent timeless ssh-ed25519 $(awk '{print $2}' "$D/timeless.pub") $grant spend:time:0/run"
say "agent small ssh-ed25519 $(awk '{print $2}' "$D/small.pub") $grant spend:out:600/run"
say "agent plain ssh-ed25519 $(awk '{print $2}' "$D/plain.pub") $grant"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
for n in timeless small plain; do
    before=$(wc -l < "$D/asked.log")
    as "$D/$n" "agent 10.0.0.1 $PORT reads What is in HELLO.TXT?" > "$D/$n.out"
    sleep 1
    after=$(wc -l < "$D/asked.log")
    echo $((after - before)) > "$D/$n.asked"
done
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER 2>/dev/null
wait $SERVER 2>/dev/null

ok=0
check() { if [ "$1" = yes ]; then echo "ok    $2"; else echo "FAILS $2: $(head -c 400 "$3")"; ok=1; fi; }
t=no; grep -q '"rule":"budget.spent"' "$D/timeless.out" && [ "$(cat "$D/timeless.asked")" = 0 ] && t=yes
check $t "a run with no time is refused (budget.spent), and the model is not asked" "$D/timeless.out"
s=no; [ "$(cat "$D/small.asked")" = 0 ] && grep -q '"rule":"budget.spent"' "$D/small.out" && s=yes
check $s "a run lent 600 bytes out does not send its first request whole: the model has no request from it" "$D/small.out"
p=no; [ "$(cat "$D/plain.asked")" = 2 ] && grep -q 'the file says: agents first' "$D/plain.out" && p=yes
check $p "a key with no spend: word runs inside an agent's defaults: the model is asked twice and answers from the file" "$D/plain.out"
exit $ok
