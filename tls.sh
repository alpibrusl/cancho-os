#!/bin/sh
# TLS from a program (docs/tls.md, "The first slice"), in QEMU's virt machine.
#   ./tls.sh <disk image> <owner key> <agent key> [port]
# The image is written to; it must be a FAT volume, and mtools must be here. The kernel must have been built with
# AUTHORIZED=<owner key>.pub. Needs OpenSSL's `s_server`, curl, and Python's `cryptography` (tests/tls/pki.py).
# A root and four servers' certificates are made (tests/tls/pki.py); OpenSSL serves files on six ports of this machine
# (`port`, 8820 if not given, and the five after it), which the board reaches at 10.0.0.1:
#   port      a good certificate          port+3   one signed by a root the board was not given
#   port+1    one that ended in 2021      port+4   good, asked only while the board has no date
#   port+2    one for another name        port+5   good, asked only with no roots
# The root is ROOTS/CA.PEM and OTHER/CA.PEM on the card. KEYS.TXT has one line: the agent's key, granted
# `net:10.0.0.1:<port>` and `read:ROOTS`. Then, with OpenSSH's client, as the owner unless said:
#   before the board is told the date: refused, `tls.no-date`, and no frame the board sent asks port+4 for a connection;
#   a file of roots that is not there: `tls.no-roots`, and no frame asks port+5;
#   then `net time` (tests/sntp.py, this machine's clock), and
#   a page and a larger one: the claim line (rule 2), then the same bytes `curl --cacert` gets from the same server;
#   the three refusals, each with its rule: tls.x509-expired, tls.x509-name-mismatch, tls.x509-unknown-issuer;
#   the agent: the page with ROOTS/CA.PEM; `tls.no-roots` with OTHER/CA.PEM, which it may not read; and
#   `net.not-granted` for port+1;
#   the record: a line for each connection, with who and the bytes each way.
# The second slice (`--post`, `--header-in`): tests/tls/echo.py, Python's ssl, listens on port+6 and keeps each request.
#   a POST of BODY.TXT with two header lines given as input, one of them a secret made here for this run: the server
#   got exactly the request (first line, Host, Content-Length, the two lines, the body's bytes), and the secret is in
#   nothing the board said, not in the record, not in the frames, and nowhere on the card;
#   a POST with no input; input that is not header lines (`fetch.header`), a body that is not there and one too large
#   (`fetch.no-body`): each refused with no connection asked of port+7, and the server was asked twice in all.
# Prints `ok` or `FAILS` a check, and the handshakes' times as the board's clock counted them (QEMU's, not a board's).
# Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
# PORT is below Linux's ephemeral range (32768..60999): a port in it can be held by any connection the machine makes,
# and a server that cannot listen there leaves a case to be "refused" (CI found that at 44434).
DISK=$1; OWNER=$2; AGENT=$3; PORT=${4:-8820}
SNTP=$((PORT + 10))
W=build/tls
akey=$(awk '{print $2}' "$AGENT.pub")
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
rm -rf "$W/pki" "$W/out"; mkdir -p "$W/www" "$W/out"
python3 tests/tls/pki.py "$W/pki" 10.0.0.1 || exit 1
python3 -c "
import random
random.seed(56)
w = ['chain', 'root', 'date', 'believed', 'board', 'record', 'cancho', 'kernel', 'page', 'sealed']
open('$W/www/hello.txt', 'w').write('hello from another machine, over TLS\n')
import secrets
open('$W/secret', 'w').write(secrets.token_hex(24))
open('$W/secret2', 'w').write(secrets.token_hex(24))
open('$W/body.txt', 'w').write(('{^model^:^a-model^,^max_tokens^:32,^messages^:[{^role^:^user^,^content^:^' + ' '.join(random.choice(w) for _ in range(900)) + '^}]}').replace('^', chr(34)))
open('$W/big.bin', 'wb').write(bytes(70000))
open('$W/www/page.txt', 'w').write('\n'.join(' '.join(random.choice(w) for _ in range(12)) for _ in range(300)) + '\n')
"
mmd -i "$DISK" ::ROOTS ::OTHER 2>/dev/null
mcopy -o -i "$DISK" "$W/pki/ca.pem" ::ROOTS/CA.PEM || exit 1
mcopy -o -i "$DISK" "$W/pki/ca.pem" ::OTHER/CA.PEM || exit 1
mcopy -o -i "$DISK" "$W/body.txt" ::BODY.TXT || exit 1
mcopy -o -i "$DISK" "$W/big.bin" ::BIG.BIN || exit 1
SECRET=$(cat "$W/secret"); SECRET2=$(cat "$W/secret2")
printf 'x-api-key: %s\ncontent-type: application/json\n' "$SECRET" > "$W/headers.in"
printf 'x-api-key: %s\nthis line has no colon\n' "$SECRET2" > "$W/badheaders.in"
rm -rf "$W/got"; mkdir -p "$W/got"
SERVERS=""
serve() { (cd "$W/www" && exec openssl s_server -accept "127.0.0.1:$1" -cert "../pki/$2.pem" -key "../pki/$2.key" -WWW -quiet > "../s_server-$1.log" 2>&1) & SERVERS="$SERVERS $!"; }
serve "$PORT" good; serve $((PORT + 1)) ended; serve $((PORT + 2)) othername; serve $((PORT + 3)) unknown
serve $((PORT + 4)) good; serve $((PORT + 5)) good
python3 tests/sntp.py "$SNTP" now > /dev/null 2>&1 & SERVERS="$SERVERS $!"
python3 tests/tls/echo.py $((PORT + 6)) "$W/pki/good.pem" "$W/pki/good.key" "$W/got" > "$W/echo.log" 2>&1 & SERVERS="$SERVERS $!"
# every server listening before the board is started, or the test says which did not and why
for p in $PORT $((PORT + 1)) $((PORT + 2)) $((PORT + 3)) $((PORT + 4)) $((PORT + 5)) $((PORT + 6)); do
    n=0
    until python3 -I -c "import socket,sys; socket.create_connection(('127.0.0.1', int(sys.argv[1])), 1).close()" "$p" 2>/dev/null; do
        n=$((n + 1))
        if [ $n -gt 50 ]; then
            echo "FAILS the server of port $p does not listen: $(cat "$W/s_server-$p.log")"
            kill $SERVERS 2>/dev/null
            exit 1
        fi
        sleep 0.2
    done
done
# what another implementation gets from the same servers (curl, with OpenSSL), for the bytes to be compared
for f in hello page; do
    curl -s -i --http1.0 --cacert "$W/pki/ca.pem" --connect-to "10.0.0.1:$PORT:127.0.0.1:$PORT" "https://10.0.0.1:$PORT/$f.txt" > "$W/out/$f.curl"
done
rm -f "$W/tls.pcap" build/uart.in
mkfifo build/uart.in
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -object filter-dump,id=f0,netdev=n0,file="$W/tls.pcap" \
    -drive file="$DISK",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < build/uart.in > "$W/out/console.out" 2>&1 &
QEMU=$!
exec 3> build/uart.in
sleep 2
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
as() { key=$1; out=$2; shift 2; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < /dev/null 2>&1; echo "[exit $?]"; } > "$W/out/$out.out"; }
as_in() { key=$1; out=$2; in=$3; shift 3; { ssh -i "$key" $opts cancho@127.0.0.1 "$@" < "$in" 2>&1; echo "[exit $?]"; } > "$W/out/$out.out"; }
url() { echo "https://10.0.0.1:$1/$2"; }

say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey net:10.0.0.1:$PORT read:ROOTS the tls fetcher"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
as "$OWNER" nodate fetch "$(url $((PORT + 4)) hello.txt)" --roots ROOTS/CA.PEM
say "net time 10.0.0.1 $SNTP" 2
as "$OWNER" noroots fetch "$(url $((PORT + 5)) hello.txt)" --roots ROOTS/NONE.PEM
as "$OWNER" hello fetch "$(url "$PORT" hello.txt)" --roots ROOTS/CA.PEM
as "$OWNER" page fetch "$(url "$PORT" page.txt)" --roots ROOTS/CA.PEM
as "$OWNER" ended fetch "$(url $((PORT + 1)) hello.txt)" --roots ROOTS/CA.PEM
as "$OWNER" othername fetch "$(url $((PORT + 2)) hello.txt)" --roots ROOTS/CA.PEM
as "$OWNER" unknown fetch "$(url $((PORT + 3)) hello.txt)" --roots ROOTS/CA.PEM
as "$AGENT" agent fetch "$(url "$PORT" hello.txt)" --roots ROOTS/CA.PEM
as "$AGENT" agent-other fetch "$(url "$PORT" hello.txt)" --roots OTHER/CA.PEM
as "$AGENT" agent-port fetch "$(url $((PORT + 1)) hello.txt)" --roots ROOTS/CA.PEM
as_in "$OWNER" post "$W/headers.in" fetch "$(url $((PORT + 6)) v1/messages)" --roots ROOTS/CA.PEM --post BODY.TXT --header-in
as "$OWNER" post-plain fetch "$(url $((PORT + 6)) plain)" --roots ROOTS/CA.PEM --post BODY.TXT
as_in "$OWNER" post-badheader "$W/badheaders.in" fetch "$(url $((PORT + 7)) x)" --roots ROOTS/CA.PEM --post BODY.TXT --header-in
as "$OWNER" post-nobody fetch "$(url $((PORT + 7)) x)" --roots ROOTS/CA.PEM --post NONE.TXT
as "$OWNER" post-big fetch "$(url $((PORT + 7)) x)" --roots ROOTS/CA.PEM --post BIG.BIN
as "$OWNER" log cat LOG.TXT
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
rm -f build/uart.in
# shellcheck disable=SC2086
kill $SERVERS 2>/dev/null
python3 -I - "$W/out" "$W/tls.pcap" "$PORT" "$W" "$DISK" <<'EOF'
import datetime, re, struct, sys, time
d, pcap, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + repr(shown)[:400]))
    bad += not yes
def out(name):
    text = open('%s/%s.out' % (d, name), 'rb').read()
    body, _, status = text.rpartition(b'[exit ')
    return body, int(status.split(b']')[0])
def refused(name, rule, detail=b'10.0.0.1'):
    body, st = out(name)
    held('%s: refused as %s, status 1, and no answer' % (name, rule),
         body.startswith(b'refused: ' + rule.encode() + b' ' + detail) and body.count(b'\n') == 1 and body.endswith(b'\r\n') and st == 1 and b'HTTP/' not in body, body)
times = []
for name in ('hello', 'page'):
    body, st = out(name)
    # (a program's output is the shell's, which writes each line's end as \r\n (ksys.out): curl's bytes are made so too)
    raw = open('%s/%s.curl' % (d, name), 'rb').read()
    want = raw.replace(b'\n', b'\r\n')
    line, _, rest = body.partition(b'\n')
    m = re.match(rb'tls: 10\.0\.0\.1 showed a chain to a root of ROOTS/CA\.PEM that held at (20\d\d-\d\d-\d\d \d\d:\d\d:\d\d) UTC, the date the board believes; handshake (\d+) ms\r$', line)
    # (the date it says is the one tests/sntp.py told the board, this machine's: Python reads it back)
    told = m and datetime.datetime.strptime(m.group(1).decode(), '%Y-%m-%d %H:%M:%S').replace(tzinfo=datetime.timezone.utc).timestamp()
    held('%s: the claim says the chain held at the date the board believes, and the date, before the answer' % name, m is not None and abs(told - time.time()) < 600, line)
    if m:
        times.append(int(m.group(2)))
    held('%s: status 0, and the answer is the %d bytes curl --cacert got from the same server' % (name, len(raw)),
         st == 0 and len(raw) > 60 and rest == want, (st, rest[:200], want[:200]))
refused('nodate', 'tls.no-date')
refused('noroots', 'tls.no-roots', b'ROOTS/NONE.PEM')
refused('ended', 'tls.x509-expired')
refused('othername', 'tls.x509-name-mismatch')
refused('unknown', 'tls.x509-unknown-issuer')
body, st = out('agent')
m = re.match(rb'tls: .* handshake (\d+) ms\r\n', body)
if m:
    times.append(int(m.group(1)))
held('agent: the page, with the roots of a directory it is granted', st == 0 and body.endswith(open(d + '/hello.curl', 'rb').read().replace(b'\n', b'\r\n')), body)
refused('agent-other', 'tls.no-roots', b'OTHER/CA.PEM: the key this runs under may not read it')
body, st = out('agent-port')
held('agent-port: a port it is not granted is refused before TLS (net.not-granted)', b'refused: net.not-granted 10.0.0.1:%d' % (port + 1) in body and b'tls: ' not in body and st == 1, body)
# the frames the board sent: no connection asked of the two ports that were asked only when TLS had to refuse first
data = open(pcap, 'rb').read()
syns = {}
at = 24
while at + 16 <= len(data):
    n = struct.unpack('<I', data[at + 8:at + 12])[0]
    f = data[at + 16:at + 16 + n]
    at += 16 + n
    if len(f) < 54 or f[12:14] != b'\x08\x00' or f[23] != 6 or f[26:30] != bytes([10, 0, 0, 2]):
        continue
    t = f[14 + (f[14] & 15) * 4:]
    if t[13] & 2 and not t[13] & 16:
        p = struct.unpack('>H', t[2:4])[0]
        syns[p] = syns.get(p, 0) + 1
held('the capture: no connection asked of port %d (no date) or %d (no roots); some of %d, %d, %d, %d' % (port + 4, port + 5, port, port + 1, port + 2, port + 3),
     syns.get(port + 4, 0) == 0 and syns.get(port + 5, 0) == 0 and all(syns.get(port + i, 0) >= 1 for i in range(4)), syns)
log, _ = out('log')
log = log.decode()
held('the record: the owner\'s connection for the page, with bytes both ways', re.search(r' key:[0-9a-f]+ owner net 10\.0\.0\.1:%d - \d+ \d+ - ' % port, log) is not None, log[-600:])
held('the record: the agent\'s, and its refusal for the port it is not granted',
     re.search(r' key:[0-9a-f]+ agent net 10\.0\.0\.1:%d - \d+ \d+ - ' % port, log) is not None and ' agent net-refused 10.0.0.1:%d ' % (port + 1) in log, log[-600:])
held('the record: the agent\'s read of the roots it may not read, refused', ' agent refused-read OTHER/CA.PEM ' in log, log[-600:])
held('the record: no line for a connection to the two ports TLS refused first', ':%d ' % (port + 4) not in log and ':%d ' % (port + 5) not in log, log[-600:])
# the second slice: what another implementation's server was sent, and where the secret is not
import glob, os
w, disk = sys.argv[4], sys.argv[5]
secret, secret2 = open(w + '/secret', 'rb').read(), open(w + '/secret2', 'rb').read()
sent = open(w + '/body.txt', 'rb').read()
got = sorted(glob.glob(w + '/got/req-*.bin'))
first = open(got[0], 'rb').read() if got else b''
want = (b'POST /v1/messages HTTP/1.0\r\nHost: 10.0.0.1\r\nConnection: close\r\nContent-Length: %d\r\n' % len(sent)
        + b'x-api-key: ' + secret + b'\r\ncontent-type: application/json\r\n\r\n' + sent)
held('post: the server was sent the request line, the host, the length, the two lines of the input and the %d bytes of BODY.TXT, and nothing else' % len(sent),
     first == want, (first[:300].replace(secret, b'<secret>'), len(first), len(want)))
body, st = out('post')
held('post: the claim, then the server\'s answer, status 0', st == 0 and body.startswith(b'tls: 10.0.0.1 showed a chain') and b'HTTP/1.0 200 OK' in body and body.endswith(b'\ngot %d bytes of body\r\n' % len(sent)), body.replace(secret, b'<secret>'))
second = open(got[1], 'rb').read() if len(got) > 1 else b''
body, st = out('post-plain')
held('post-plain: with no input, the request has no line more than the four',
     st == 0 and second == b'POST /plain HTTP/1.0\r\nHost: 10.0.0.1\r\nConnection: close\r\nContent-Length: %d\r\n\r\n' % len(sent) + sent, second[:200])
body, st = out('post-badheader')
held('post-badheader: input that is not header lines is refused (fetch.header), status 1, and none of it is said back',
     body.startswith(b'refused: fetch.header: ') and body.count(b'\n') == 1 and st == 1 and b'no colon' not in body, body.replace(secret2, b'<secret>'))
body, st = out('post-nobody')
held('post-nobody: refused (fetch.no-body), status 1', body.startswith(b'refused: fetch.no-body NONE.TXT: no such file') and st == 1, body)
body, st = out('post-big')
held('post-big: a body of 70,000 bytes is refused (fetch.no-body), status 1', body.startswith(b'refused: fetch.no-body BIG.BIN: larger than 65,535 bytes') and st == 1, body)
held('the server was asked twice, and the capture has no connection asked of port %d' % (port + 7), len(got) == 2 and syns.get(port + 7, 0) == 0 and syns.get(port + 6, 0) == 2, (len(got), syns))
where = []
for name in sorted(glob.glob(d + '/*')) + [pcap, disk]:
    text = open(name, 'rb').read()
    if secret in text or secret2 in text:
        where.append(os.path.basename(name))
held('the secret: in the request the server got, and in nothing the board said, not the record, not the frames, not one sector of the card',
     secret in first and where == [], where)
print('handshakes, ms as the board counted them in QEMU:', times)
sys.exit(bad)
EOF
