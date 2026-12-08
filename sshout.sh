#!/bin/sh
# The board's SSH client (docs/ssh-client.md), in QEMU's virt machine. First part, slice b: `known`, the hosts it trusts.
#   ./sshout.sh <disk image> <owner key> <reader key> [port]
# The image is written to; it must be a FAT volume, and mtools must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. Needs Python's asyncssh (PYTHON= names an interpreter that has it), and ssh-keygen.
# tests/sshout.py serves SSH on two ports of this machine (`port`, 8840 if not given, and the one after it), each with
# a host key made here for this run, A and B; the board reaches them at 10.0.0.1, and nothing listens on port+2.
# As the owner over SSH unless said:
#   before it starts, KNOWN.TXT is put on the card by mtools: a comment, and A's key under port+1 (whose server now offers B);
#   `known` lists that line;
#   at the console and over SSH, `known 10.0.0.1:<port>`: the fingerprint `ssh-keygen -lf` gives of A, nothing trusted;
#   a fingerprint that is not A's, and A's named to port+1 (which offers B): nothing written, each said;
#   nothing listening (port+2), a host that is not one: said, nothing written;
#   A's named to <port>: the line, which `ssh-keygen -F` then finds in KNOWN.TXT; the same again: already there;
#   the first step again (in KNOWN.TXT), and port+1's (ANOTHER key);
#   `known` lists both lines; `--no` of port+2: no line; `--no` of <port>: one line gone; then A's again; `--no` of port+1;
#   and after the board is stopped: KNOWN.TXT holds the comment and A's line; OLD holds what it was before each of the
#   four changes, the first being mtools' file; the record has four `known-hosts`, two `known` and two `known-removed`
#   lines and its chain holds (tests/checklog.py);
#   `fsck.fat -n` finds nothing wrong; and neither server was ever sent a USERAUTH_REQUEST or a public key.
# A reader's key (KEYS.TXT, put on the card by mtools too) is refused `known` by the shell, and asks no machine.
# Prints `ok` or `FAILS` a check. Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; READER=$3; PORT=${4:-8840}
PY=${PYTHON:-python3}
W=build/sshout
rm -rf "$W"; mkdir -p "$W/out"
ssh-keygen -q -t ed25519 -N "" -C "host A" -f "$W/a" || exit 1
ssh-keygen -q -t ed25519 -N "" -C "host B" -f "$W/b" || exit 1
FA=$(ssh-keygen -lf "$W/a.pub" | awk '{print $2}')
FB=$(ssh-keygen -lf "$W/b.pub" | awk '{print $2}')
$PY tests/sshout.py "$W/server.log" "$PORT:$W/a" "$((PORT + 1)):$W/b" > "$W/server.out" 2>&1 & SERVER=$!
n=0
until grep -q listening "$W/server.log" 2>/dev/null; do
    n=$((n + 1))
    if [ $n -gt 50 ]; then
        echo "FAILS the servers do not listen: $(cat "$W/server.out")"
        kill $SERVER 2>/dev/null
        exit 1
    fi
    sleep 0.2
done
AKEY=$(awk '{print $2}' "$W/a.pub")
printf '# made by sshout.sh, as another tool would\n[10.0.0.1]:%d ssh-ed25519 %s\n' $((PORT + 1)) "$AKEY" > "$W/before.txt"
mcopy -o -i "$DISK" "$W/before.txt" ::KNOWN.TXT || exit 1
printf 'reader looker ssh-ed25519 %s the reader\n' "$(awk '{print $2}' "$READER.pub")" > "$W/keys.txt"
mcopy -o -i "$DISK" "$W/keys.txt" ::KEYS.TXT || exit 1
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$W/out/console.out" 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { out=$1; shift; { ssh -i "${KEY:-$OWNER}" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } > "$W/out/$out.out"; }
H="10.0.0.1:$PORT"; H1="10.0.0.1:$((PORT + 1))"; H2="10.0.0.1:$((PORT + 2))"
# (the first key typed at boot stops BOOT.TXT's lines: `time` takes it)
say time
say 'net up' 2
say 'net ssh on' 4
as before known
say "known $H" 15
as first known "$H"
as wrong known "$H" "SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
as other known "$H1" "$FA"
as nobody known "$H2"
as badhost known "no/such:22"
as yes known "$H" "$FA"
as again known "$H" "$FA"
as listed known "$H"
as another known "$H1"
as list known
as no-none known --no "$H2"
as no-one known --no "$H"
as yes2 known "$H" "$FA"
as no-other known --no "$H1"
KEY=$READER as reader known "$H"
KEY=$READER as reader-list known
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER 2>/dev/null
rm -rf "$W/disk"; mkdir -p "$W/disk"
mcopy -n -i "$DISK" ::KNOWN.TXT "$W/disk/KNOWN.TXT" 2>/dev/null
mcopy -n -i "$DISK" ::LOG.TXT "$W/disk/LOG.TXT" 2>/dev/null
mdir -/ -b -i "$DISK" ::OLD > "$W/old.txt" 2>/dev/null
mcopy -n -i "$DISK" ::OLD/00000001.V "$W/disk/V1" 2>/dev/null
$PY -I - "$W" "$PORT" "$FA" "$FB" "$DISK" <<'EOF'
import os, re, subprocess, sys
w, port, fa, fb = sys.argv[1], int(sys.argv[2]), sys.argv[3].encode(), sys.argv[4].encode()
h, h1, h2 = b'10.0.0.1:%d' % port, b'10.0.0.1:%d' % (port + 1), b'10.0.0.1:%d' % (port + 2)
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + repr(shown)[:400]))
    bad += not yes
def out(name):
    text = open('%s/out/%s.out' % (w, name), 'rb').read().replace(b'\r\n', b'\n')
    body, _, status = text.rpartition(b'[exit ')
    return body, int(status.split(b']')[0])
before = open('%s/before.txt' % w, 'rb').read()
other = before.split(b'\n')[1]
body, st = out('before')
held("`known` lists the line another tool wrote (the comment is not shown)", body == other + b'\n', body)
offer = h + b' offers ssh-ed25519 ' + fa + b' (asked just now; nothing is trusted yet)\nto say yes: known ' + h + b' ' + fa + b'\n'
body, st = out('first')
held("the first step over SSH: A's fingerprint as ssh-keygen -lf gives it, nothing trusted", body == offer, body)
console = open('%s/out/console.out' % w, 'rb').read().replace(b'\r\n', b'\n')
held('the first step at the console: the same', offer in console, console[-600:])
body, st = out('wrong')
held('a fingerprint that is not what is offered: nothing written', body == h + b' offers ' + fa + b' now, not the key named: nothing was written\n', body)
body, st = out('other')
held("A's fingerprint named to a machine that offers B: nothing written", body == h1 + b' offers ' + fb + b' now, not the key named: nothing was written\n', body)
body, st = out('nobody')
held('nothing listening: said, nothing written', body == b'no connection to 10.0.0.1 port %d: refused, or no answer\n' % (port + 2), body)
body, st = out('badhost')
held('a host that is not one: the usage', body.startswith(b'usage: known'), body)
line = b'[10.0.0.1]:%d ssh-ed25519 ' % port + open('%s/a.pub' % w, 'rb').read().split()[1]
body, st = out('yes')
held("the yes to A's fingerprint: the line", body == b'known: ' + line + b'\n', body)
body, st = out('again')
held('the same again: already there', body == b'already in KNOWN.TXT, as it is\n', body)
body, st = out('listed')
held('the first step again: in KNOWN.TXT', body == h + b' offers ssh-ed25519 ' + fa + b' (in KNOWN.TXT)\n', body)
body, st = out('another')
held("port+1's first step: B, and KNOWN.TXT has ANOTHER key for it", body == h1 + b' offers ssh-ed25519 ' + fb + b' (asked just now; KNOWN.TXT has ANOTHER key for it, and this one is not trusted)\nto say yes: known ' + h1 + b' ' + fb + b'\n', body)
body, st = out('list')
held('`known` lists both lines', body == other + b'\n' + line + b'\n', body)
body, st = out('no-none')
held('`--no` of a host with no line: nothing changed', body == b'KNOWN.TXT has no line for [10.0.0.1]:%d: nothing was changed\n' % (port + 2), body)
body, st = out('no-one')
held('`--no` of the host: one line gone', body == b'no longer known: [10.0.0.1]:%d (1 line)\n' % port, body)
body, st = out('yes2')
held('and the yes again', body == b'known: ' + line + b'\n', body)
body, st = out('no-other')
held('`--no` of port+1: the line another tool wrote, gone', body == b'no longer known: [10.0.0.1]:%d (1 line)\n' % (port + 1), body)
known = open('%s/disk/KNOWN.TXT' % w, 'rb').read() if os.path.exists('%s/disk/KNOWN.TXT' % w) else b''
held("KNOWN.TXT holds the comment and A's line", known == before.split(b'\n')[0] + b'\n' + line + b'\n', known)
f = subprocess.run(['ssh-keygen', '-F', '[10.0.0.1]:%d' % port, '-f', '%s/disk/KNOWN.TXT' % w], capture_output=True)
held('ssh-keygen -F finds A under [10.0.0.1]:%d' % port, f.returncode == 0 and line in f.stdout, f.stdout + f.stderr)
old = open('%s/old.txt' % w, 'rb').read()
v1 = open('%s/disk/V1' % w, 'rb').read() if os.path.exists('%s/disk/V1' % w) else b''
held("OLD keeps a version a change: four, the first mtools' file", old.count(b'.V') == 4 and v1 == before, (old, v1))
log = open('%s/disk/LOG.TXT' % w, 'rb').read().decode('latin-1').splitlines()
acts = [l.split(' ')[4] for l in log if len(l.split(' ')) > 5]
held('the record: four known-hosts, two known, two known-removed', (acts.count('known-hosts'), acts.count('known'), acts.count('known-removed')) == (4, 2, 2), acts)
held("each `known` line names the host and A's fingerprint", all(('known %s %s' % (h.decode(), fa.decode())) in l for l in log if l.split(' ')[4:5] == ['known']), [l for l in log if ' known ' in l])
c = subprocess.run([sys.executable, 'tests/checklog.py', '%s/disk/LOG.TXT' % w], capture_output=True)
held('the chain of the record holds (tests/checklog.py)', c.returncode == 0, c.stdout[-300:])
server = open('%s/server.log' % w).read().split('\n')
body, st = out('reader')
held("a reader's key: refused by the shell", body == b'this key may only read: that needs an owner\'s key\n', body)
body, st = out('reader-list')
held("and refused the listing too (it reads a kernel's name)", body == b'this key may only read: that needs an owner\'s key\n', body)
held('the servers were asked nine times: the console once, and the eight first and second steps over SSH that reached one', sum(1 for s in server if s.startswith('connect')) == 9, server)
held('and never sent a USERAUTH_REQUEST or a public key', not any(s.startswith(('auth', 'key')) for s in server), server)
fs = subprocess.run(['fsck.fat', '-n', sys.argv[5]], capture_output=True)
held('fsck.fat -n finds nothing wrong', fs.returncode == 0, fs.stdout[-300:])
print('%d checks failed' % bad if bad else 'every check held')
sys.exit(1 if bad else 0)
EOF
