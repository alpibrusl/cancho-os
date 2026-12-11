#!/bin/sh
# The board's SSH client (docs/ssh-client.md), in QEMU's virt machine. Second part, slices c and d: program 10, `ssh`,
# and an agent's `ssh:` grants; and slices c2a and c2b of docs/ssh-certificates.md (7.2, 7.3): a login by a run's
# certificate, and the command an agent's grant forces.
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
#   port+1 (a key that is not the one KNOWN.TXT lists): refused, said, nothing sent; port+2 (no key listed): refused
#   by the kernel (ssh.host-unknown), never connected to;
#   a line that names `--known` itself, an `@` word, and an input whose first line is not a key: refused;
#   at the console too, the seed typed and then Ctrl-D: the same answer as over SSH.
# The board is told the date (`net time`, tests/sntp.py) and makes its issuer (`issuer`), whose key `port` then trusts as a
# certificate authority (asyncssh judges the principals and the window). With no `--key-in`, the owner logs in by the
# run's certificate.
# KEYS.TXT (put on the card by mtools) has a reader's key, an agent's key granted only `net:` for the port, and a second
# agent's key, made here, granted only `ssh:tester@10.0.0.1:<port>` (docs/ssh-client.md 6.3, ssh-certificates.md 7.2). The
# reader's key and the first agent's are refused; the second agent's runs `whoami` by the run's certificate and gets what
# OpenSSH gets; with `--key-in` it is refused (ssh.key-in); as `root` the kernel issues no certificate (sign.no-user, at
# the open) and nothing connects; to port+3 (no grant) it is refused (ssh.not-granted) with no packet to that port in the
# frames. Its grant `ssh:tester@10.0.0.1:<port+4>:whoami` (slice c2b) forces a command: port+4 (asyncssh, A, the same
# authority) is asked `echo not this` and runs `whoami`, because the certificate says so. Where OpenSSH's `sshd` is
# installed (CI's runner; SSHD=required makes its absence a failure), it serves port+5 as the user the test runs as,
# trusting the issuer, and a grant `ssh:<that user>@10.0.0.1:<port+5>:whoami` gets that user's name for `echo not this`,
# and sshd's own log says `Accepted certificate ID "cancho-os:ssh:<run>" (serial <run>)` for that run; with no sshd
# those checks are not made, and the script says so.
# After the board is stopped: port+1 was never sent a USERAUTH_REQUEST, port+2 never connected to, and `port` saw eight
# connections and eight logins, one by a certificate whose key ID is `cancho-os:ssh:<run>` and serial the run's number,
# the run of an `issue` line and an `ssh-sign` line; the seed, in hexadecimal either case or as its 32 bytes,
# is nowhere on the card nor in any frame (filter-dump) nor in what the console said, where it was typed, nor is the issuer's seed anywhere but in ISSUER.BIN; the record
# has a `net` line a connection, of program `ssh`, an `ssh` line with its status a run, an `ssh-refused` line a refusal
# of the kernel, and its chain holds; `fsck.fat -n` finds nothing wrong.
# Prints `ok` or `FAILS` a check. Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; READER=$3; AGENT=$4; PORT=${5:-8860}
PY=${PYTHON:-python3}
W=build/sshrun
rm -rf "$W"; mkdir -p "$W/out"
for h in a b c; do ssh-keygen -q -t ed25519 -N "" -C "host $h" -f "$W/$h" || exit 1; done
ssh-keygen -q -t ed25519 -N "" -C "the logger" -f "$W/agent2" || exit 1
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
P1=$((PORT + 1)); P2=$((PORT + 2)); P3=$((PORT + 3)); P4=$((PORT + 4)); P5=$((PORT + 5)); SNTP=$((PORT + 10))
$PY tests/sshout.py "$W/server.log" "$PORT:$W/a:$W/u.pub:$W/ca.pub" "$P1:$W/b:$W/u.pub" "$P2:$W/c:$W/u.pub" "$P4:$W/a::$W/ca.pub" > "$W/server.out" 2>&1 & SERVER=$!
# OpenSSH's sshd on port+5, as this user, trusting the issuer's key once the board has said it (docs/ssh-certificates.md 7.3)
ME=$(id -un)
SSHD_BIN=$(command -v sshd || { [ -x /usr/sbin/sshd ] && echo /usr/sbin/sshd; })
SSHD_PID=
if [ -n "$SSHD_BIN" ]; then
    ssh-keygen -q -t ed25519 -N "" -C "host d" -f "$W/d" || exit 1
    : > "$W/authorized"; : > "$W/ca.pub"
    printf 'HostKey %s\nListenAddress 127.0.0.1\nPort %d\nPidFile none\nUsePAM no\nStrictModes no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nAuthorizedKeysFile %s\nTrustedUserCAKeys %s\nLogLevel DEBUG1\n' \
        "$PWD/$W/d" $P5 "$PWD/$W/authorized" "$PWD/$W/ca.pub" > "$W/sshd_config"
    [ "$(id -u)" = 0 ] && mkdir -p /run/sshd
    "$SSHD_BIN" -D -e -f "$PWD/$W/sshd_config" > "$W/sshd.log" 2>&1 & SSHD_PID=$!
    echo yes > "$W/sshd.here"
elif [ "${SSHD:-}" = required ]; then
    echo "FAILS OpenSSH's sshd is required (SSHD=required) and is not installed"
    kill $SERVER 2>/dev/null
    exit 1
else
    echo "(no OpenSSH sshd here: the checks against it are not made)"
fi
$PY tests/sntp.py "$SNTP" now > /dev/null 2>&1 & CLOCK=$!
n=0
until grep -q listening "$W/server.log" 2>/dev/null; do
    n=$((n + 1))
    if [ $n -gt 50 ]; then
        echo "FAILS the servers do not listen: $(cat "$W/server.out")"
        kill $SERVER $CLOCK $SSHD_PID 2>/dev/null
        exit 1
    fi
    sleep 0.2
done
AKEY=$(awk '{print $2}' "$W/a.pub")
printf '[10.0.0.1]:%d ssh-ed25519 %s\n[10.0.0.1]:%d ssh-ed25519 %s\n[10.0.0.1]:%d ssh-ed25519 %s\n' $PORT "$AKEY" $P1 "$AKEY" $P4 "$AKEY" > "$W/known.txt"
[ -n "$SSHD_PID" ] && printf '[10.0.0.1]:%d ssh-ed25519 %s\n' $P5 "$(awk '{print $2}' "$W/d.pub")" >> "$W/known.txt"
mcopy -o -i "$DISK" "$W/known.txt" ::KNOWN.TXT || exit 1
printf 'reader looker ssh-ed25519 %s the reader\nagent ssh-ed25519 %s net:10.0.0.1:%d the prober\nagent ssh-ed25519 %s ssh:tester@10.0.0.1:%d ssh:tester@10.0.0.1:%d:whoami ssh:%s@10.0.0.1:%d:whoami the logger\n' \
    "$(awk '{print $2}' "$READER.pub")" "$(awk '{print $2}' "$AGENT.pub")" $PORT "$(awk '{print $2}' "$W/agent2.pub")" $PORT $P4 "$ME" $P5 > "$W/keys.txt"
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
say "net time 10.0.0.1 $SNTP" 3
say issuer 3
# the issuer's key, as the console said it, is what port trusts
sed -n 's/^TrustedUserCAKeys: //p' "$W/out/console.out" | tr -d '\r' > "$W/ca.pub"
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
as ownercert "" ssh "$H" tester -- whoami
as notkey "not a key at all
" ssh "$H" tester --key-in -- whoami
KEY=$READER as reader "$SEED
" ssh "$H" tester --key-in -- whoami
KEY=$AGENT as agent "$SEED
" ssh "$H" tester --key-in -- whoami
KEY=$W/agent2 as agentssh "" ssh "$H" tester -- whoami
KEY=$W/agent2 as agentkeyin "$SEED
" ssh "$H" tester --key-in -- whoami
KEY=$W/agent2 as agentroot "" ssh "$H" root -- whoami
KEY=$W/agent2 as agentfar "$SEED
" ssh "10.0.0.1:$P3" tester --key-in -- whoami
KEY=$W/agent2 as agentforced "" ssh "10.0.0.1:$P4" tester -- echo not this
[ -n "$SSHD_PID" ] && KEY=$W/agent2 as agentsshd "" ssh "10.0.0.1:$P5" "$ME" -- echo not this
say "ssh $H tester --key-in -- whoami" 1
say "$SEED" 1
printf '\004' >&3
sleep 8
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER $CLOCK $SSHD_PID 2>/dev/null
rm -rf "$W/disk"; mkdir -p "$W/disk"
mcopy -n -i "$DISK" ::LOG.TXT "$W/disk/LOG.TXT" 2>/dev/null
mcopy -n -i "$DISK" ::ISSUER.BIN "$W/disk/ISSUER.BIN" 2>/dev/null
$PY -I - "$W" "$PORT" "$DISK" "$ME" <<'EOF'
import os, re, struct, subprocess, sys
w, port, disk, me = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
sshd = os.path.exists('%s/sshd.here' % w)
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
for name, rule, what in (('unknown', b'ssh.host-unknown', 'a host KNOWN.TXT has no key for'),
                         ('known', b'ssh.known', 'a line that names `--known` itself'),
                         ('at', b'ssh.at-word', 'a line with an `@` word')):
    out, err, st = board(name)
    held(what + ': refused by the kernel, ' + rule.decode(), rule in out + err and st != 0, (out, err, st))
out, err, st = board('ownercert')
hout, herr, hst = host('whoami')
held("the owner with no `--key-in`: by the run's certificate, what comes out is OpenSSH's, then the exchange and the status",
     out == hout + herr + end(hst) and st == hst == 0 and err == b'', (out, err, st))
out, err, st = board('notkey')
held("an input whose first line is not a key: nothing sent", b'is not a key' in out and st == 255, (out, err, st))
out, err, st = board('reader')
held("a reader's key: refused", st != 0 and b'whoami' not in out and b'tester' not in out, (out, err, st))
out, err, st = board('agent')
held("an agent's key with only `net:` for the port: refused by the kernel, ssh.not-granted",
     st != 0 and b'ssh.not-granted' in out + err and b'tester' not in out, (out, err, st))
out, err, st = board('agentssh')
hout, herr, hst = host('whoami')
held("an agent's key with `ssh:tester@` for the port, by the run's certificate: what comes out is OpenSSH's, then the exchange and the status",
     out == hout + herr + end(hst) and st == hst == 0 and err == b'', (out, err, st))
out, err, st = board('agentkeyin')
held("the same key with `--key-in`: refused by the kernel, ssh.key-in", st != 0 and b'ssh.key-in' in out + err and b'tester' not in out, (out, err, st))
out, err, st = board('agentroot')
held("the same key as `root`, whom no grant names: the kernel issues no certificate (sign.no-user), status 255",
     st == 255 and b'sign.no-user' in out + err and b'root\n' not in out, (out, err, st))
out, err, st = board('agentfar')
held("the same key to a port it has no `ssh:` for: refused by the kernel, ssh.not-granted",
     st != 0 and b'ssh.not-granted' in out + err and b'tester' not in out, (out, err, st))
out, err, st = board('agentforced')
held("its grant for port+4 forces `whoami`: asked `echo not this`, what comes out is the user's name, then the exchange and the status",
     out == b'tester\n' + end(0) and st == 0 and err == b'' and b'not this' not in out, (out, err, st))
if sshd:
    out, err, st = board('agentsshd')
    # the exchange is whatever that sshd agrees: OpenSSH before 9.9 has no mlkem768x25519-sha256
    held("OpenSSH's sshd, trusting the issuer: the grant's `whoami` runs, not `echo not this`",
         re.fullmatch(re.escape(me.encode()) + rb'\nssh: exchanged [a-z0-9@.-]+; exit status 0\n', out) is not None
         and st == 0 and err == b'', (out, err, st))
console = read('console.out')
held('at the console, the seed typed and Ctrl-D: the user named, and the same end', b'\ntester\n' in console and end(0) in console, console[-600:])
held('at the console, the seed typed was not shown: it is nowhere in what the console said (hex either case)',
     all(x not in console for x in (open('%s/seed' % w).read().strip().encode(), open('%s/seed' % w).read().strip().upper().encode())), console[-600:])
server = open('%s/server.log' % w).read().split('\n')
mine = server[len(open('%s/server.log.host' % w).read().split('\n')) - 1:]
held('port+1 was asked and never sent a USERAUTH_REQUEST; port+2 was never connected to',
     any(s == 'connect %d' % (port + 1) for s in mine) and not any(s == 'connect %d' % (port + 2) for s in mine)
     and not any(re.match(r'(auth|key|login) %d' % p, s) for s in mine for p in (port + 1, port + 2)), mine)
held("the board's runs connected eight times and logged in eight times as tester, with the hybrid exchange; root never asked",
     sum(1 for s in mine if s == 'connect %d' % port) == 8
     and sum(1 for s in mine if s == 'login %d tester' % port) == 8
     and sum(1 for s in mine if s == 'kex %d mlkem768x25519-sha256' % port) == 8
     and not any(s.startswith('auth %d root' % port) or s.startswith('login %d root' % port) for s in mine), mine)
seed = bytes.fromhex(open('%s/seed' % w).read().strip())
card = open(disk, 'rb').read()
frames = open('%s/frames.pcap' % w, 'rb').read()
for name, blob in (('the card', card), ('the frames', frames)):
    held('the seed is nowhere in %s (hex either case, or its bytes)' % name,
         all(x not in blob for x in (seed, seed.hex().encode(), seed.hex().upper().encode())), name)
held('there were frames to search', len(frames) > 100000, len(frames))
issuer = open('%s/disk/ISSUER.BIN' % w, 'rb').read() if __import__('os').path.exists('%s/disk/ISSUER.BIN' % w) else b''
held("the issuer's seed is on the card once (ISSUER.BIN), and in no frame (hex either case, or its bytes)",
     len(issuer) == 32 and card.count(issuer) == 1 and all(x not in frames and x not in card for x in (issuer.hex().encode(), issuer.hex().upper().encode()))
     and issuer not in frames, len(issuer))
def tcp_ports(blob):
    # pcap: a header of 24 bytes, then a record header of 16 and an Ethernet frame each
    big = blob[:4] == b'\xa1\xb2\xc3\xd4'
    at, ports = 24, []
    while at + 16 <= len(blob):
        n = struct.unpack('>I' if big else '<I', blob[at + 8:at + 12])[0]
        f = blob[at + 16:at + 16 + n]
        at += 16 + n
        if len(f) >= 34 and f[12:14] == b'\x08\x00' and f[23] == 6:
            ihl = (f[14] & 15) * 4
            if len(f) >= 14 + ihl + 4:
                ports.append(struct.unpack('>HH', f[14 + ihl:14 + ihl + 4]))
    return ports
ports = tcp_ports(frames)
held('no packet went to port+3, which no grant lets; packets went to the port the grant names',
     not any(d == port + 3 for s, d in ports) and any(d == port for s, d in ports), len(ports))
log = [l.split(' ') for l in open('%s/disk/LOG.TXT' % w, 'rb').read().decode('latin-1').splitlines()]
H, P2, P3 = '10.0.0.1:%d' % port, '10.0.0.1:%d' % (port + 2), '10.0.0.1:%d' % (port + 3)
P4, P5 = '10.0.0.1:%d' % (port + 4), '10.0.0.1:%d' % (port + 5)
nets = [l for l in log if len(l) > 11 and l[4] == 'net' and l[10].startswith('ssh:')]
held("the record: a `net` line a connection, each the run's of program `ssh` (eight to port, one to port+1, port+4, port+5)",
     sorted(l[5] for l in nets) == sorted([H] * 8 + ['10.0.0.1:%d' % (port + 1), P4] + [P5] * sshd),
     [' '.join(l[:12]) for l in log])
sshs = [(l[3], l[5], l[8]) for l in log if len(l) > 11 and l[4] == 'ssh' and l[10].startswith('ssh:')]
want = [('owner', H, s) for s in ('0', '0', '0', '3', '0')] + [('owner', '10.0.0.1:%d' % (port + 1), '255'),
        ('owner', H, '0'), ('owner', H, '255'), ('agent', H, '0'), ('agent', H, '255'), ('agent', P4, '0')] + \
       [('agent', P5, '0')] * sshd + [('console', H, '0')]
held("the record: an `ssh` line a run, in its run, with the run's status", sshs == want,
     (sshs, [' '.join(l[:12]) for l in log if len(l) > 4 and l[4].startswith('ssh')]))
refused = [(l[3], l[5], l[6], l[10]) for l in log if len(l) > 10 and l[4] == 'ssh-refused' and l[10] == '-']
held("the record: an `ssh-refused` line a refusal of the kernel, its rule, in no run (six)",
     refused == [('owner', P2, 'ssh.host-unknown', '-'), ('owner', H, 'ssh.known', '-'), ('owner', H, 'ssh.at-word', '-'),
                 ('agent', H, 'ssh.not-granted', '-'), ('agent', H, 'ssh.key-in', '-'), ('agent', P3, 'ssh.not-granted', '-')], refused)
# slice c2a: what the kernel issued and signed, and what the server saw
issues = [(l[3], l[5], l[6], l[10]) for l in log if len(l) > 11 and l[4] == 'issue']
signs = [(l[3], l[5], l[6], l[10]) for l in log if len(l) > 11 and l[4] == 'ssh-sign']
denied = [(l[3], l[5], l[6]) for l in log if len(l) > 11 and l[4] == 'ssh-refused' and l[10] != '-']
issued = [('owner', H, 'tester'), ('agent', H, 'tester'), ('agent', P4, 'tester')] + [('agent', P5, me)] * sshd
held("the record: an `issue` line a certificate, naming the line's user, each the first of its run, which is its number; none for root",
     [i[:3] for i in issues] == issued
     and all(i[3] == 'ssh:%s' % l[0] for i, l in zip(issues, [l for l in log if len(l) > 11 and l[4] == 'issue'])), issues)
held("the record: an `ssh-sign` line a signature, in the run that issued",
     signs == [(i[0], i[1], i[2], i[3]) for i in issues] if len(issues) == len(issued) else False, (signs, issues))
held("the record: root's run has `ssh-refused <host> sign.no-user` (the open, slice c2b), and no `issue` or `ssh-sign`",
     denied == [('agent', H, 'sign.no-user')], denied)
certs = [s.split(' ') for s in mine if s.startswith('cert %d ' % port)]
held("`port` let in a certificate for each of the owner's and the agent's runs, as tester, key ID `cancho-os:ssh:<run>`, serial the run's number, no command forced",
     len(issues) == len(issued) and [(c[2], c[3], c[4], c[5]) for c in certs] == [('tester', 'cancho-os:' + i[3], i[3][4:], '-') for i in issues[:2]], (certs, issues))
forced = [s.split(' ') for s in mine if s.startswith('cert %d ' % (port + 4)) or s.startswith('exec %d ' % (port + 4))]
held("port+4 let in the agent's certificate with `force-command whoami`, and ran `whoami`",
     len(issues) == len(issued) and forced == [['cert', str(port + 4), 'tester', 'cancho-os:' + issues[2][3], issues[2][3][4:], 'whoami'],
                                                ['exec', str(port + 4), 'whoami']], (forced, issues))
if sshd:
    said = open('%s/sshd.log' % w, 'rb').read().decode('latin-1')
    run = issues[3][3][4:] if len(issues) > 3 else '?'
    held("sshd's own log: `Accepted certificate ID \"cancho-os:ssh:<run>\" (serial <run>)` for the run that issued, and no other",
         re.findall(r'Accepted certificate ID "([^"]*)" \(serial (\d+)\)', said) == [('cancho-os:ssh:' + run, run)],
         re.findall(r'Accepted[^\n]*', said))
c = subprocess.run([sys.executable, 'tests/checklog.py', '%s/disk/LOG.TXT' % w], capture_output=True)
held('the chain of the record holds (tests/checklog.py)', c.returncode == 0, c.stdout[-300:])
fs = subprocess.run(['fsck.fat', '-n', disk], capture_output=True)
held('fsck.fat -n finds nothing wrong', fs.returncode == 0, fs.stdout[-300:])
print('(190 KB of `lines 3000` came in %s s, from the owner typing the line to the status)' % read('lines.secs').strip().decode())
print('%d checks failed' % bad if bad else 'every check held')
sys.exit(1 if bad else 0)
EOF
