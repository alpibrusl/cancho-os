#!/bin/sh
# The board's SSH client (docs/ssh-client.md), in QEMU's virt machine. Second part, slice c: program 10, `ssh`.
#   ./sshrun.sh <disk image> <owner key> <reader key> <agent key> [port]
# The image is written to; it must be a FAT volume, and mtools must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. Needs Python's asyncssh (PYTHON= names an interpreter that has it), ssh and ssh-keygen.
# Over the board's SSH a program's errors are part of what comes out: one stream.
# tests/sshout.py serves SSH on three ports of this machine (`port`, 8860 if not given, and the two after it), with host
# keys A, B and C made here for this run; each lets in one user key, U, made here from 32 random bytes (the seed) and
# answers a few commands itself. The board reaches them at 10.0.0.1. KNOWN.TXT, put on the card by mtools, lists A under
# both `port` and port+1 (which offers B), and nothing for port+2. As the owner over SSH, the seed as the input's first line:
#   `echo`, `whoami`, `cat` with input after the seed, `fail 3 TEXT` and `lines 3000` (about 190 KB) to `port`: what comes
#   out and the exit status are what OpenSSH's `ssh` with U gets from the same server, and the board says the exchange
#   was mlkem768x25519-sha256;
#   port+1 (a key that is not the one KNOWN.TXT lists) and port+2 (no key listed): refused, each said, nothing sent;
#   a line that names `--known` itself, an `@` word, no `--key-in`, and an input whose first line is not a key: refused;
#   at the console too, the seed typed and then Ctrl-D: the same answer as over SSH.
# A reader's key and an agent's (KEYS.TXT, put on the card by mtools; the agent is granted the port) are refused.
# After the board is stopped: neither port+1 nor port+2 was ever sent a USERAUTH_REQUEST, and the servers saw one login
# a run; the seed, in hexadecimal either case or as its 32 bytes, is nowhere on the card nor in any frame (filter-dump);
# the record has a `net` line a connection, of program `ssh`, and its chain holds; `fsck.fat -n` finds nothing wrong.
# Prints `ok` or `FAILS` a check. Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; READER=$3; AGENT=$4; PORT=${5:-8860}
PY=${PYTHON:-python3}
W=build/sshrun
rm -rf "$W"; mkdir -p "$W/out"
for h in a b c; do ssh-keygen -q -t ed25519 -N "" -C "host $h" -f "$W/$h" || exit 1; done
$PY -I - "$W" <<'EOF' || exit 1
import os, sys
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization as s
w = sys.argv[1]
seed = os.urandom(32)
key = Ed25519PrivateKey.from_private_bytes(seed)
open(w + '/seed', 'w').write(seed.hex() + '\n')
open(w + '/u', 'wb').write(key.private_bytes(s.Encoding.PEM, s.PrivateFormat.OpenSSH, s.NoEncryption()))
os.chmod(w + '/u', 0o600)
open(w + '/u.pub', 'wb').write(key.public_key().public_bytes(s.Encoding.OpenSSH, s.PublicFormat.OpenSSH) + b' the user\n')
EOF
SEED=$(cat "$W/seed")
P1=$((PORT + 1)); P2=$((PORT + 2))
$PY tests/sshout.py "$W/server.log" "$PORT:$W/a:$W/u.pub" "$P1:$W/b:$W/u.pub" "$P2:$W/c:$W/u.pub" > "$W/server.out" 2>&1 & SERVER=$!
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
printf '[10.0.0.1]:%d ssh-ed25519 %s\n[10.0.0.1]:%d ssh-ed25519 %s\n' $PORT "$AKEY" $P1 "$AKEY" > "$W/known.txt"
mcopy -o -i "$DISK" "$W/known.txt" ::KNOWN.TXT || exit 1
printf 'reader looker ssh-ed25519 %s the reader\nagent ssh-ed25519 %s net:10.0.0.1:%d the prober\n' \
    "$(awk '{print $2}' "$READER.pub")" "$(awk '{print $2}' "$AGENT.pub")" $PORT > "$W/keys.txt"
mcopy -o -i "$DISK" "$W/keys.txt" ::KEYS.TXT || exit 1
# What OpenSSH's own client gets from the same server, with the same key, before the board asks.
hopts="-p $PORT -i $W/u -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
host() { out=$1; shift; ssh $hopts tester@127.0.0.1 "$@" > "$W/out/$out.host" 2> "$W/out/$out.herr"; echo $? > "$W/out/$out.hst"; }
host echo echo hello from the server < /dev/null
host whoami whoami < /dev/null
printf 'what the board typed\nsecond line\n' | host cat cat
host fail fail 3 something went wrong < /dev/null
host lines lines 3000 < /dev/null
: > "$W/server.log.host"; cp "$W/server.log" "$W/server.log.host"
opts="-p 5523 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5523-10.0.0.2:22 \
    -object filter-dump,id=f0,netdev=n0,file="$W/frames.pcap" \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$W/out/console.out" 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
# as NAME INPUT WORDS...: the owner (or $KEY) over SSH; what comes out, what is said, and the exit status, apart.
as() { out=$1; input=$2; shift 2; printf '%s' "$input" | ssh -i "${KEY:-$OWNER}" $opts cancho@127.0.0.1 "$@" > "$W/out/$out.out" 2> "$W/out/$out.err"; echo $? > "$W/out/$out.st"; }
H="10.0.0.1:$PORT"
say time
say 'net up' 2
say 'net ssh on' 4
as echo "$SEED
" ssh "$H" tester --key-in -- echo hello from the server
as whoami "$SEED
" ssh "$H" tester --key-in -- whoami
as cat "$SEED
what the board typed
second line
" ssh "$H" tester --key-in -- cat
as fail "$SEED
" ssh "$H" tester --key-in fail 3 something went wrong
t0=$(date +%s)
as lines "$SEED
" ssh "$H" tester --key-in -- lines 3000
echo $(( $(date +%s) - t0 )) > "$W/out/lines.secs"
as changed "$SEED
" ssh "10.0.0.1:$P1" tester --key-in -- whoami
as unknown "$SEED
" ssh "10.0.0.1:$P2" tester --key-in -- whoami
as known "$SEED
" ssh "$H" --known 0000000000000000000000000000000000000000000000000000000000000000 tester --key-in -- whoami
as at "$SEED
" ssh "$H" tester --key-in -- echo @KEYS.TXT
as nokey "" ssh "$H" tester -- whoami
as notkey "not a key at all
" ssh "$H" tester --key-in -- whoami
KEY=$READER as reader "$SEED
" ssh "$H" tester --key-in -- whoami
KEY=$AGENT as agent "$SEED
" ssh "$H" tester --key-in -- whoami
say "ssh $H tester --key-in -- whoami" 1
say "$SEED" 1
printf '\004' >&3
sleep 8
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER 2>/dev/null
rm -rf "$W/disk"; mkdir -p "$W/disk"
mcopy -n -i "$DISK" ::LOG.TXT "$W/disk/LOG.TXT" 2>/dev/null
$PY -I - "$W" "$PORT" "$DISK" <<'EOF'
import re, subprocess, sys
w, port, disk = sys.argv[1], int(sys.argv[2]), sys.argv[3]
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + repr(shown)[:400]))
    bad += not yes
def read(name):
    try:
        return open('%s/out/%s' % (w, name), 'rb').read().replace(b'\r\n', b'\n')
    except OSError:
        return b''
def board(name):
    return read(name + '.out'), read(name + '.err'), int(read(name + '.st') or b'-1')
def host(name):
    return read(name + '.host'), read(name + '.herr'), int(read(name + '.hst') or b'-1')
end = lambda st: b'ssh: exchanged mlkem768x25519-sha256; exit status %d\n' % st
for name, what in (('echo', '`echo`'), ('whoami', '`whoami`'), ('cat', "`cat`, the input after the seed"),
                   ('fail', '`fail 3`, to the errors (no `--`)'), ('lines', '`lines 3000`, 190 KB')):
    out, err, st = board(name)
    hout, herr, hst = host(name)
    held(what + ": the exit status is OpenSSH's", st == hst, (st, hst, out[-300:]))
    held(what + ": what comes out is OpenSSH's, what is said after it, then the exchange and the status",
         out == hout + herr + end(hst) and len(hout + herr) > 0 and err == b'', (out[-300:], len(out), len(hout), herr, err))
out, err, st = board('changed')
held("a key that is not KNOWN.TXT's: refused, said, status 255",
     st == 255 and b'which is not the key KNOWN.TXT lists for it' in out, (out, err, st))
out, err, st = board('unknown')
held('a host KNOWN.TXT has no key for: refused, said, status 255',
     st == 255 and b'KNOWN.TXT lists no key for it' in out, (out, err, st))
for name, rule, what in (('known', b'ssh.known', 'a line that names `--known` itself'),
                         ('at', b'ssh.at-word', 'a line with an `@` word')):
    out, err, st = board(name)
    held(what + ': refused by the kernel, ' + rule.decode(), rule in out + err and st != 0, (out, err, st))
out, err, st = board('nokey')
held('no `--key-in`: the usage, status 255', b'there is nothing to log in with' in out and st == 255, (out, err, st))
out, err, st = board('notkey')
held("an input whose first line is not a key: nothing sent", b'is not a key' in out and st == 255, (out, err, st))
for name in ('reader', 'agent'):
    out, err, st = board(name)
    held("a%s %s's key: refused" % ('n' if name == 'agent' else '', name), st != 0 and b'whoami' not in out and b'tester' not in out, (out, err, st))
console = read('console.out')
held('at the console, the seed typed and Ctrl-D: the user named, and the same end', b'\ntester\n' in console and end(0) in console, console[-600:])
server = open('%s/server.log' % w).read().split('\n')
mine = server[len(open('%s/server.log.host' % w).read().split('\n')) - 1:]
held('port+1 and port+2 were asked and never sent a USERAUTH_REQUEST',
     any(s == 'connect %d' % (port + 1) for s in mine) and any(s == 'connect %d' % (port + 2) for s in mine)
     and not any(re.match(r'(auth|key|login) %d' % p, s) for s in mine for p in (port + 1, port + 2)), mine)
held("the board's runs logged in six times as tester, with the hybrid exchange",
     sum(1 for s in mine if s == 'login %d tester' % port) == 6
     and sum(1 for s in mine if s == 'kex %d mlkem768x25519-sha256' % port) == 6, mine)
seed = bytes.fromhex(open('%s/seed' % w).read().strip())
card = open(disk, 'rb').read()
frames = open('%s/frames.pcap' % w, 'rb').read()
for name, blob in (('the card', card), ('the frames', frames)):
    held('the seed is nowhere in %s (hex either case, or its bytes)' % name,
         all(x not in blob for x in (seed, seed.hex().encode(), seed.hex().upper().encode())), name)
held('there were frames to search', len(frames) > 100000, len(frames))
log = [l.split(' ') for l in open('%s/disk/LOG.TXT' % w, 'rb').read().decode('latin-1').splitlines()]
nets = [l for l in log if len(l) > 11 and l[4] == 'net' and l[10].startswith('ssh:')]
held("the record: a `net` line a connection, eight, each the run's of program `ssh`",
     len(nets) == 8 and sorted(l[5] for l in nets) == ['10.0.0.1:%d' % port] * 6 + ['10.0.0.1:%d' % (port + 1), '10.0.0.1:%d' % (port + 2)],
     [' '.join(l[:12]) for l in log])
c = subprocess.run([sys.executable, 'tests/checklog.py', '%s/disk/LOG.TXT' % w], capture_output=True)
held('the chain of the record holds (tests/checklog.py)', c.returncode == 0, c.stdout[-300:])
fs = subprocess.run(['fsck.fat', '-n', disk], capture_output=True)
held('fsck.fat -n finds nothing wrong', fs.returncode == 0, fs.stdout[-300:])
print('(190 KB of `lines 3000` came in %s s, from the owner typing the line to the status)' % read('lines.secs').strip().decode())
print('%d checks failed' % bad if bad else 'every check held')
sys.exit(1 if bad else 0)
EOF
