#!/bin/sh
# The board's SSH, server and client, as ssh-audit sees them (docs/ssh-audit.md).
#
#   ./audit.sh DISK [PORT]
#
# DISK is a FAT image (it is written: KNOWN.TXT); build.sh has run. The kernel is booted on QEMU's virt with its port 22
# forwarded to 127.0.0.1:5524. ssh-audit (on the path, or $SSH_AUDIT) audits the server there, then listens on PORT
# (2222) as a server for `ssh-audit -c` while the board's client is started at the console against 10.0.0.1:PORT with a
# random key (`--key-in`), typed there. Each side is audited twice: once alone, where no line may be `[fail]` and the only
# `[warn]` lines may be the two curve25519 exchanges the owner kept (docs/ssh-audit.md, section 2), and once against the
# policy in tests/audit/ (every list exactly, in order, and the banner), which must pass.
# Prints `ok` or `FAILS` a check, seven of them. Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1; PORT=${2:-2222}
AUDIT=${SSH_AUDIT:-ssh-audit}
command -v "$AUDIT" > /dev/null 2>&1 || { echo "FAILS ssh-audit is not installed (pip install ssh-audit)"; exit 1; }
W=build/audit
rm -rf "$W"; mkdir -p "$W"
plain() { sed 's/\x1b\[[0-9;]*m//g'; }
# The board's client asks the host's key of KNOWN.TXT before it connects: any key will do, ssh-audit stops at KEXINIT.
ssh-keygen -q -t ed25519 -N "" -C "audit" -f "$W/host" || exit 1
printf '[10.0.0.1]:%d ssh-ed25519 %s\n' "$PORT" "$(awk '{print $2}' "$W/host.pub")" > "$W/known.txt"
mcopy -o -i "$DISK" "$W/known.txt" ::KNOWN.TXT || exit 1
SEED=$(python3 -c 'import os; print(os.urandom(32).hex())')
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5524-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$W/console.out" 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
say 'net up' 2
say 'net ssh on' 4
"$AUDIT" -n -p 5524 127.0.0.1 > "$W/server.txt" 2>&1
"$AUDIT" -n -p 5524 -P tests/audit/server.policy 127.0.0.1 > "$W/server-policy.txt" 2>&1
# the client: ssh-audit listens (one connection is all it needs), the board connects
"$AUDIT" -n -c -p "$PORT" -t 60 > "$W/client.txt" 2>&1 & A1=$!
sleep 2
say "ssh 10.0.0.1:$PORT tester --key-in -- whoami" 1
say "$SEED" 1
printf '\004' >&3
wait $A1
"$AUDIT" -n -c -p "$PORT" -t 60 -P tests/audit/client.policy > "$W/client-policy.txt" 2>&1 & A2=$!
sleep 2
say "ssh 10.0.0.1:$PORT tester --key-in -- whoami" 1
say "$SEED" 1
printf '\004' >&3
wait $A2
sleep 2
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
bad=0
held() {
    if [ "$2" = yes ]; then echo "ok    $1"; else echo "FAILS $1"; [ -f "$3" ] && plain < "$3" | head -60; bad=$((bad + 1)); fi
}
for side in server client; do
    out=$W/$side.txt
    if grep -q '^(kex)' "$out" && ! plain < "$out" | grep -q '\[fail\]'; then r=yes; else r=no; fi
    held "the $side, audited: no [fail] line" $r "$out"
    warns=$(plain < "$out" | grep '\[warn\]' | grep -v -E '^\((kex)\) curve25519-sha256(@libssh\.org)? +-- \[warn\] does not provide protection against post-quantum attacks$' | grep -c '^(')
    if grep -q '^(kex)' "$out" && [ "$warns" = 0 ]; then r=yes; else r=no; fi
    held "the $side, audited: no [warn] line but the two curve25519 exchanges kept" $r "$out"
    if plain < "$W/$side-policy.txt" | grep -q -E '^Result: .*Passed'; then r=yes; else r=no; fi
    held "the $side passes tests/audit/$side.policy: every list exactly, in order, and the banner" $r "$W/$side-policy.txt"
done
if grep -q "$SEED" "$W/console.out"; then r=no; else r=yes; fi
held "the key typed at the console was not shown there" $r
exit $bad
