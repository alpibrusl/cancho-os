#!/bin/sh
# Host certificates and `@cert-authority` (docs/ssh-certificates.md 7.4, slice d), in QEMU's virt machine.
#   ./hostcerts.sh <disk image> <owner key> <reader key> [port]
# The image is written to; it must be a FAT volume, and mtools must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. Needs Python's asyncssh (PYTHON= names an interpreter that has it), ssh and ssh-keygen.
# Two CAs are made here, C (the fleet's) and D (another), and host keys, each served by tests/sshout.py (asyncssh) with
# a host certificate `ssh-keygen -s -h` made: port with C's for 10.0.0.1, serial 7; port+1 C's for other.example; port+2
# D's for 10.0.0.1; port+3 C's whose window passed in 2020; port+4 C's for 10.0.0.1 on another key. Each lets in one user
# key, U, and `port` and port+4 a certificate of the board's issuer too. Where OpenSSH's `sshd` is installed (CI;
# SSHD=required makes its absence a failure) it serves port+5 with C's certificate, serial 9, trusting the issuer.
# KNOWN.TXT starts empty; KEYS.TXT has a reader's key, and an agent's, made here, granted `ssh:tester@` on port, port+4
# and (sshd) `ssh:<this user>@` on port+5. As the owner over SSH unless said:
#   `known --ca <patterns> 10.0.0.1:<port>` before the board knows the date: C's fingerprint as `ssh-keygen -lf` gives it,
#   the serial and the principal, and that the date is not known; D's fingerprint named: nothing written; C's: the line,
#   which `ssh-keygen -F` finds for each port; a pattern with `!` and patterns that do not name the host: refused;
#   with the date unknown a run to `port` is refused host.no-date, no USERAUTH_REQUEST sent;
#   then `net time` and `issuer`. A run to `port` by U (--key-in): what OpenSSH's `ssh` with U and a known_hosts holding
#   only the same `@cert-authority` line gets, with the hybrid exchange, and with --pq off; port+1, port+2, port+3:
#   refused host.principal, host.other-ca, host.expired, status 255, and no USERAUTH_REQUEST to any of them, as
#   OpenSSH's `ssh` refuses them too; the agent, by the run's certificate (/dev/ssh): logs in to `port` and to sshd,
#   and the record has `ssh-host <host> <C's fingerprint> <serial>` for each, in the run;
#   `known --revoke 10.0.0.1:<port>` prints the key's and C's fingerprints; the key's named: `@revoked *` and the key,
#   after which `port` is refused host.revoked and port+4 (another key, the same CA) still logs in; C's named: then the
#   kernel gives the program no CA for port+4, which is refused ssh.host-unknown before a packet; `known --no --ca
#   <patterns>`: the line gone, and port+4 is still ssh.host-unknown;
#   a reader's key is refused `known --ca` by the shell.
# After the board is stopped: KNOWN.TXT is the two `@revoked` lines; the record has `known-ca`, two `known-revoked`, a
# `known-ca-removed` and the `ssh-host` lines, and its chain holds; `fsck.fat -n` finds nothing wrong.
# Prints `ok` or `FAILS` a check. Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; READER=$3; PORT=${4:-8880}
PY=${PYTHON:-python3}
W=build/hostcerts
rm -rf "$W"; mkdir -p "$W/out"
P1=$((PORT + 1)); P2=$((PORT + 2)); P3=$((PORT + 3)); P4=$((PORT + 4)); P5=$((PORT + 5)); SNTP=$((PORT + 10))
for k in ca_c ca_d h0 h1 h2 h3 h4 u agent; do ssh-keygen -q -t ed25519 -N "" -C "$k" -f "$W/$k" || exit 1; done
sign() { ssh-keygen -q -s "$W/$1" -h -I "$2" -n "$3" -V "$4" -z "$5" "$W/$2.pub" || exit 1; }
sign ca_c h0 10.0.0.1 -5m:+1h 7
sign ca_c h1 other.example -5m:+1h 11
sign ca_d h2 10.0.0.1 -5m:+1h 12
sign ca_c h3 10.0.0.1 20200101:20200102 13
sign ca_c h4 10.0.0.1 -5m:+1h 14
FC=$(ssh-keygen -lf "$W/ca_c.pub" | awk '{print $2}')
FD=$(ssh-keygen -lf "$W/ca_d.pub" | awk '{print $2}')
F0=$(ssh-keygen -lf "$W/h0.pub" | awk '{print $2}')
: > "$W/ca.pub"
$PY tests/sshout.py "$W/server.log" "$PORT:$W/h0:$W/u.pub:$W/ca.pub" "$P1:$W/h1:$W/u.pub" "$P2:$W/h2:$W/u.pub" "$P3:$W/h3:$W/u.pub" "$P4:$W/h4:$W/u.pub:$W/ca.pub" > "$W/server.out" 2>&1 & SERVER=$!
ME=$(id -un)
SSHD_BIN=$(command -v sshd || { [ -x /usr/sbin/sshd ] && echo /usr/sbin/sshd; })
SSHD_PID=
if [ -n "$SSHD_BIN" ]; then
    ssh-keygen -q -t ed25519 -N "" -C "h5" -f "$W/h5" || exit 1
    sign ca_c h5 10.0.0.1 -5m:+1h 9
    : > "$W/authorized"
    printf 'HostKey %s\nHostCertificate %s\nListenAddress 127.0.0.1\nPort %d\nPidFile none\nUsePAM no\nStrictModes no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nAuthorizedKeysFile %s\nTrustedUserCAKeys %s\nLogLevel DEBUG1\n' \
        "$PWD/$W/h5" "$PWD/$W/h5-cert.pub" $P5 "$PWD/$W/authorized" "$PWD/$W/ca.pub" > "$W/sshd_config"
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
PATS="[10.0.0.?]:$PORT,[10.0.0.?]:$P1,[10.0.0.?]:$P2,[10.0.0.?]:$P3,[10.0.0.?]:$P4,[10.0.0.?]:$P5"
printf '# made by hostcerts.sh\n' > "$W/known.txt"
mcopy -o -i "$DISK" "$W/known.txt" ::KNOWN.TXT || exit 1
printf 'reader looker ssh-ed25519 %s the reader\nagent ssh-ed25519 %s ssh:tester@10.0.0.1:%d ssh:tester@10.0.0.1:%d ssh:%s@10.0.0.1:%d the fleet\n' \
    "$(awk '{print $2}' "$READER.pub")" "$(awk '{print $2}' "$W/agent.pub")" $PORT $P4 "$ME" $P5 > "$W/keys.txt"
mcopy -o -i "$DISK" "$W/keys.txt" ::KEYS.TXT || exit 1
SEED=$($PY -I - "$W/u" <<'EOF'
import sys
from cryptography.hazmat.primitives.serialization import load_ssh_private_key, Encoding, PrivateFormat, NoEncryption
k = load_ssh_private_key(open(sys.argv[1], 'rb').read(), None)
print(k.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption()).hex())
EOF
) || exit 1
# What OpenSSH's own client makes of the same servers, with only the `@cert-authority` line the board will write.
printf '@cert-authority %s %s\n' "$PATS" "$(cut -d' ' -f1,2 "$W/ca_c.pub")" > "$W/openssh_known"
hopts="-i $W/u -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$PWD/$W/openssh_known -o GlobalKnownHostsFile=/dev/null -o LogLevel=ERROR"
# (OpenSSH is told the host is 10.0.0.1, as the board is, and reaches it here through nc: its known_hosts name is then
# [10.0.0.1]:port, and the principal it wants 10.0.0.1)
host() { out=$1; p=$2; shift 2; ssh $hopts -o "ProxyCommand=nc 127.0.0.1 %p" -p "$p" tester@10.0.0.1 "$@" < /dev/null > "$W/out/$out.host" 2> "$W/out/$out.herr"; echo $? > "$W/out/$out.hst"; }
host whoami $PORT whoami
host principal $P1 whoami
host otherca $P2 whoami
host expired $P3 whoami
cp "$W/server.log" "$W/server.log.host"
opts="-p 5524 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -f build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5524-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$W/out/console.out" 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { out=$1; input=$2; shift 2; printf '%s' "$input" | ssh -i "${KEY:-$OWNER}" $opts cancho@127.0.0.1 "$@" > "$W/out/$out.out" 2> "$W/out/$out.err"; echo $? > "$W/out/$out.st"; }
H="10.0.0.1:$PORT"
say time
say 'net up' 2
say 'net ssh on' 4
as cafirst "" known --ca "$PATS" "$H"
as cawrong "" known --ca "$PATS" "$H" "$FD"
as cabang "" known --ca "[10.0.0.?]:$PORT,!bad" "$H"
as caother "" known --ca "[10.0.0.2]:$PORT" "$H"
as cayes "" known --ca "$PATS" "$H" "$FC"
as caagain "" known --ca "$PATS" "$H" "$FC"
as nodate "$SEED
" ssh "$H" tester --key-in -- whoami
say "net time 10.0.0.1 $SNTP" 3
say issuer 3
sed -n 's/^TrustedUserCAKeys: //p' "$W/out/console.out" | tr -d '\r' > "$W/ca.pub"
as certok "$SEED
" ssh "$H" tester --key-in -- whoami
as certpqoff "$SEED
" ssh "$H" tester --key-in --pq off -- whoami
as principal "$SEED
" ssh "10.0.0.1:$P1" tester --key-in -- whoami
as otherca "$SEED
" ssh "10.0.0.1:$P2" tester --key-in -- whoami
as expired "$SEED
" ssh "10.0.0.1:$P3" tester --key-in -- whoami
as caword "$SEED
" ssh "$H" --ca 0000000000000000000000000000000000000000000000000000000000000000 tester --key-in -- whoami
KEY=$W/agent as agentcert "" ssh "$H" tester -- whoami
[ -n "$SSHD_PID" ] && KEY=$W/agent as agentsshd "" ssh "10.0.0.1:$P5" "$ME" -- whoami
KEY=$READER as reader "" known --ca "$PATS" "$H"
as revfirst "" known --revoke "$H"
as revkey "" known --revoke "$H" "$F0"
as revoked "$SEED
" ssh "$H" tester --key-in -- whoami
as other "$SEED
" ssh "10.0.0.1:$P4" tester --key-in -- whoami
as revca "" known --revoke "10.0.0.1:$P4" "$FC"
as caoff "$SEED
" ssh "10.0.0.1:$P4" tester --key-in -- whoami
as nomore "" known --no --ca "$PATS"
as gone "$SEED
" ssh "10.0.0.1:$P4" tester --key-in -- whoami
sleep 2
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
kill $SERVER $CLOCK $SSHD_PID 2>/dev/null
rm -rf "$W/disk"; mkdir -p "$W/disk"
mcopy -n -i "$DISK" ::LOG.TXT "$W/disk/LOG.TXT" 2>/dev/null
mcopy -n -i "$DISK" ::KNOWN.TXT "$W/disk/KNOWN.TXT" 2>/dev/null
$PY -I - "$W" "$PORT" "$DISK" "$ME" "$FC" "$FD" "$F0" "$PATS" <<'EOF'
import os, re, subprocess, sys
w, port, disk, me, fc, fd, f0, pats = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6], sys.argv[7], sys.argv[8]
sshd = os.path.exists('%s/sshd.here' % w)
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + repr(shown)[:500]))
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
H = '10.0.0.1:%d' % port
out, err, st = board('cafirst')
held("`known --ca` with the date unknown: C's fingerprint, the serial, the principal, the date not known, and how to say yes",
     (b'certificate of the CA ssh-ed25519 ' + fc.encode()) in out and b'serial 7\n' in out and b'for 10.0.0.1\n' in out
     and b'does not know the date' in out and (b'known --ca ' + pats.encode() + b' ' + H.encode() + b' ' + fc.encode()) in out, out)
out, err, st = board('cawrong')
held("D's fingerprint named: nothing written", b'nothing was written' in out and b'known: @' not in out, out)
for name, what in (('cabang', 'a pattern with `!`'), ('caother', 'patterns that do not name the host')):
    out, err, st = board(name)
    held(what + ': refused, nothing asked', (b'usage' in out or b'do not name' in out) and b'offers' not in out, out)
out, err, st = board('cayes')
line = '@cert-authority %s ssh-ed25519 %s' % (pats, open('%s/ca_c.pub' % w).read().split()[1])
held("C's fingerprint named: the line written, as OpenSSH writes it", (b'known: ' + line.encode() + b'\n') in out, out)
out, err, st = board('caagain')
held("the same again: already there", b'already in KNOWN.TXT' in out, out)
out, err, st = board('nodate')
held("the date unknown: refused host.no-date, status 255", st == 255 and b'host.no-date' in out + err, (out, err, st))
end = lambda st, kex: b'ssh: exchanged %s; exit status %d\n' % (kex, st)
out, err, st = board('certok')
hout, herr, hst = host('whoami')
held("by C's certificate, with no line for the host: what comes out is OpenSSH's (which has only the same line), then the hybrid exchange and the status",
     hst == 0 and hout == b'tester\n' and st == 0 and out == b'ssh: ' + H.encode() + b' is vouched for by a host certificate of the CA ' + fc.encode() + b'\n' + hout + end(0, b'mlkem768x25519-sha256'), (out, err, st, hout, herr))
out, err, st = board('certpqoff')
held("the same with --pq off: curve25519-sha256 carries the certificate too", st == 0 and out.endswith(b'tester\n' + end(0, b'curve25519-sha256')), (out, err, st))
for name, tag in (('principal', b'host.principal'), ('otherca', b'host.other-ca'), ('expired', b'host.expired')):
    out, err, st = board(name)
    hout, herr, hst = host(name)
    held("%s: refused %s, status 255; OpenSSH's ssh refuses it too (%d)" % (name, tag.decode(), hst),
         st == 255 and tag in out + err and b'tester' not in out and hst == 255 and b'Host key verification failed' in herr, (out, err, st, herr))
out, err, st = board('caword')
held("a line that names `--ca` itself: refused by the kernel, ssh.known", st != 0 and b'ssh.known' in out + err, (out, err, st))
out, err, st = board('agentcert')
held("the agent, by the run's certificate, to a host only C vouches for: logs in", st == 0 and b'\ntester\n' in b'\n' + out, (out, err, st))
if sshd:
    out, err, st = board('agentsshd')
    held("OpenSSH's sshd with C's host certificate, the agent by the run's certificate: logs in (the login bound to the certificate)",
         st == 0 and out.startswith(b'ssh: 10.0.0.1:%d is vouched for' % (port + 5)) and (b'\n' + me.encode() + b'\n') in out, (out, err, st))
out, err, st = board('reader')
held("a reader's key: refused `known --ca`", st != 0 or b'offers' not in out, (out, err, st))
out, err, st = board('revfirst')
held("`known --revoke`: the key's fingerprint and C's", f0.encode() in out and fc.encode() in out and b'known --revoke ' + H.encode() in out, out)
out, err, st = board('revkey')
held("the key's fingerprint named: `@revoked *` and the key", (b'known: @revoked * ssh-ed25519 ' + open('%s/h0.pub' % w).read().split()[1].encode() + b'\n') in out, out)
out, err, st = board('revoked')
held("then `port`: refused host.revoked, status 255", st == 255 and b'host.revoked' in out + err, (out, err, st))
out, err, st = board('other')
held("port+4, another key the same CA certified: still logs in", st == 0 and out.endswith(b'tester\n' + end(0, b'mlkem768x25519-sha256')), (out, err, st))
out, err, st = board('revca')
held("C's fingerprint named to `--revoke`: `@revoked *` and C", (b'known: @revoked * ssh-ed25519 ' + open('%s/ca_c.pub' % w).read().split()[1].encode() + b'\n') in out, out)
out, err, st = board('caoff')
held("then port+4: a revoked CA is not given to the program, so the kernel refuses it, ssh.host-unknown, before it connects",
     st != 0 and b'ssh.host-unknown' in out + err, (out, err, st))
out, err, st = board('nomore')
held("`known --no --ca`: the CA's line gone", b'no longer trusted' in out, out)
out, err, st = board('gone')
held("then port+4: refused by the kernel, ssh.host-unknown", st != 0 and b'ssh.host-unknown' in out + err, (out, err, st))
known = open('%s/disk/KNOWN.TXT' % w).read()
held("KNOWN.TXT: the comment and the two `@revoked` lines",
     known == '# made by hostcerts.sh\n@revoked * ssh-ed25519 %s\n@revoked * ssh-ed25519 %s\n' % (open('%s/h0.pub' % w).read().split()[1], open('%s/ca_c.pub' % w).read().split()[1]), known)
server = open('%s/server.log' % w).read().split('\n')
mine = server[len(open('%s/server.log.host' % w).read().split('\n')) - 1:]
held("port+1, port+2 and port+3 were asked, and never sent a USERAUTH_REQUEST",
     all(any(s == 'connect %d' % (port + i) for s in mine) for i in (1, 2, 3))
     and not any(re.match(r'(auth|key|login) %d ' % (port + i), s) for s in mine for i in (1, 2, 3)), mine)
held("`port` was sent a USERAUTH_REQUEST only by the runs that trusted it (three), never with the date unknown or after its key was revoked",
     sum(1 for s in mine if s.startswith('auth %d ' % port)) == 3, mine)
log = [l.split(' ') for l in open('%s/disk/LOG.TXT' % w, 'rb').read().decode('latin-1').splitlines()]
hosts = [(l[3], l[5], l[6], l[7]) for l in log if len(l) > 11 and l[4] == 'ssh-host']
want = [('agent', H, fc, '7')] + [('agent', '10.0.0.1:%d' % (port + 5), fc, '9')] * sshd
held("the record: `ssh-host <host> <C's fingerprint> <serial>`, for each login by a run's certificate", hosts == want, (hosts, want))
runs = [l[10] for l in log if len(l) > 11 and l[4] == 'ssh-host']
signs = [l[10] for l in log if len(l) > 11 and l[4] == 'ssh-sign']
held("each `ssh-host` line in the run of an `ssh-sign` line", runs == signs and len(runs) == len(want), (runs, signs))
kn = [(l[4], l[5], l[6]) for l in log if len(l) > 6 and l[4] in ('known-ca', 'known-revoked', 'known-ca-removed')]
held("the record: `known-ca`, two `known-revoked`, `known-ca-removed`",
     kn == [('known-ca', pats, fc), ('known-revoked', H, f0), ('known-revoked', '10.0.0.1:%d' % (port + 4), fc), ('known-ca-removed', pats, '-')], kn)
c = subprocess.run([sys.executable, 'tests/checklog.py', '%s/disk/LOG.TXT' % w], capture_output=True)
held('the chain of the record holds (tests/checklog.py)', c.returncode == 0, c.stdout[-300:])
fs = subprocess.run(['fsck.fat', '-n', disk], capture_output=True)
held('fsck.fat -n finds nothing wrong', fs.returncode == 0, fs.stdout[-300:])
print('%d checks failed' % bad if bad else 'every check held')
sys.exit(1 if bad else 0)
EOF
