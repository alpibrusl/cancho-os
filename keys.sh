#!/bin/sh
# Who may log in, and the host key kept (docs/permissions.md, slice 2), in QEMU's virt machine.
#   ./keys.sh <disk image> <owner key> <reader key> <a key that is in neither place>
# The image is written to. The kernel must have been built with AUTHORIZED=<owner key>.pub.
# The first start: KEYS.TXT is made at the console with the reader's key in it, SSH is turned on, and
#   each says who it is (`who`: the reader by the name its line gives it); the owner writes a file (and the record must say which key did); the reader lists files, and is refused when it writes (by the shell or by a tool) or asks for the host key;
#   the stranger is not let in.
# The second start, of the same disk: the host key must be the one the first start made. Then the owner
#   removes KEYS.TXT, and the reader is no longer let in.
# Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; READER=$3; STRANGER=$4
# every key must be there: a key that is no file is refused by ssh itself, and "not let in" would then show nothing
for key in "$OWNER" "$READER" "$STRANGER"; do
    [ -f "$key" ] && [ -f "$key.pub" ] || { echo "keys.sh: no key at $key (and $key.pub)" >&2; exit 1; }
done
rkey=$(awk '{print $2}' "$READER.pub")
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
start build/keys1.out
say 'net up'
say 'write --create --stdin KEYS.TXT'
say "reader looker ssh-ed25519 $rkey the reader"
printf '\004' >&3; sleep 1
say 'net ssh on' 4
say who
{
    as "$READER" who
    as "$OWNER" who
    sent "$OWNER" 'written by an owner' 'write --create --stdin O.TXT'
    as "$READER" ls
    sent "$READER" 'written by a reader' 'write --create --stdin R.TXT'
    as "$READER" 'replace --old owner --new reader O.TXT'
    as "$READER" 'ping 10.0.0.1'
    as "$READER" 'tally O.TXT'
    as "$READER" 'check O.TXT'
    as "$READER" 'cat HOSTKEY.BIN'
    as "$OWNER" 'copy HOSTKEY.BIN STOLEN.BIN'
    as "$OWNER" 'cat O.TXT'
    as "$STRANGER" about
} > build/keys-ssh.out
say net
stop
start build/keys2.out
say 'net up'
say 'net ssh on' 4
as "$OWNER" 'cat O.TXT' >> build/keys-ssh.out
as "$OWNER" ls > build/keys-ls.out
{
    as "$OWNER" 'remove KEYS.TXT'
    as "$READER" ls
} > build/keys-gone.out
stop
tr -d '\r' < build/keys1.out | grep -E "^written|^ssh is on|^ssh host key|^ssh on port"
cat build/keys-ssh.out
tr -d '\r' < build/keys2.out | grep -E "^ssh is on|^ssh host key"
first=$(tr -d '\r' < build/keys1.out | grep '^ssh host key' | sed 's/.*ssh-ed25519 //')
second=$(tr -d '\r' < build/keys2.out | grep '^ssh host key' | sed 's/.*ssh-ed25519 //')
ok=0
[ -n "$first" ] && [ "$first" = "$second" ] && echo "the host key is the same after the restart" || ok=1
grep -q "new, and kept on the disk as HOSTKEY.BIN" build/keys1.out || ok=1
grep -q "read from the disk: the same as before the restart" build/keys2.out || ok=1
grep -q "and from KEYS.TXT on the disk: 1" build/keys1.out || ok=1
grep -q '^    {"ok":true,"command":"write","schema":"write.v1","data":{"path":"O.TXT","changed":true,"created":true,"bytes":20' build/keys-ssh.out || ok=1
grep -q "^    20[[:space:]].*[[:space:]]O.TXT$" build/keys-ssh.out || ok=1
# (the shell's `write`, the tool `replace`, which writes through a lent system, and `ping`)
[ "$(grep -c "this key may only read: that needs an owner's key" build/keys-ssh.out)" = 3 ] || ok=1
# (`cat` is the tool `peek`, refused the file by the kernel; `copy` is the shell's, which says why)
[ "$(grep -c "the host key and the issuer.s are kept by the kernel" build/keys-ssh.out)" = 1 ] || ok=1
grep -q "^    peek: io.permission-denied" build/keys-ssh.out || ok=1
[ "$(grep -c "^    1[[:space:]]written by an owner" build/keys-ssh.out)" = 2 ] || ok=1
grep -q "Permission denied" build/keys-ssh.out || ok=1
# who each is (docs/principals.md): the reader by the name its line gives it, the key built into the image by none
grep -q "^    looker, a reader's key (key:[0-9a-f]\{16\})$" build/keys-ssh.out || ok=1
grep -q "^    an owner's key with no name (key:[0-9a-f]\{16\})$" build/keys-ssh.out || ok=1
tr -d '\r' < build/keys1.out | grep -q "^the console: nobody's key, and it may do everything$" || ok=1
# a tool the kernel has no line for (docs/tools.md): the compiler says `tally` only reads, so a reader may run it
grep -q '^    {"ok":true,"command":"tally"' build/keys-ssh.out || ok=1
# and the compiler's `check` (docs/compile.md), which changes nothing and reaches nowhere: O.TXT is not cancho
grep -q '^    O.TXT:1:1: error: ' build/keys-ssh.out || ok=1
# and neither refused write left a file behind
cat build/keys-ls.out
grep -q "[[:space:]]O.TXT$" build/keys-ls.out || ok=1
grep -q "[[:space:]]R.TXT$\|[[:space:]]STOLEN.BIN$" build/keys-ls.out && ok=1
# a key is taken away by removing the file that gave it (what the file held is kept as a version)
cat build/keys-gone.out
grep -q "^    removed; what it held is OLD/00000001.V" build/keys-gone.out || ok=1
grep -q "Permission denied" build/keys-gone.out || ok=1
exit $ok
