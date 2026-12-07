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
# An agent's model over TLS (docs/agent.md, section 12): tests/tls/claude.py, Anthropic's Messages by Python's ssl, on
# port+8, wants a key made here for this run. `agent https://10.0.0.1:<port+8>/v1/messages --roots ... --key-in`:
#   before the date: `tls.no-date`; then a question answered after a read_file, the requests the server got read back
#   (the key's header, the version's, the system text at the top, the file's bytes in a tool_result); another key (the
#   server's 401: agent.model-refused); a model that declines (agent.model-declined); the certificate that ended
#   (agent.tls-refused, tls.x509-expired); no roots (tls.no-roots), no key given (agent.no-key) and a path that is
#   neither API's (agent.usage), each with no connection asked of port+9; the agent's key, granted port+8; and neither
#   key in anything the board said, the record, the frames or the card.
# The hybrid group (docs/tls.md, "The hybrid group"): tests/tls/hybrid.go, Go's crypto/tls (1.24 or later), on port+11,
# has X25519MLKEM768 and no other group. The page from it; and in the frames, the board's ClientHello to it carries a
# 1,216-byte share of group 0x11EC and the server's ServerHello answers with 1,120 bytes of the same group.
# `--pq` (docs/tls.md, "Off, offer, require"): the same program on port+12 has X25519 and no other group. `--pq off`
# to port+11 is refused and its ClientHello names no 0x11EC; `--pq require` there gets the page and its ClientHello
# has the hybrid's share alone; to port+12 the default gets the page on X25519 and says so, `--pq require` is refused
# (tls.tls-pq-required), and so is the agent's; `--pq maybe` is the usage, with no connection asked of port+13.
# PQ_SERVERS=1 says this machine's OpenSSL has ML-KEM (3.5 or later): the two pages must then name X25519MLKEM768.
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
open('$W/apikey', 'w').write('sk-test-' + secrets.token_hex(24) + chr(10))
open('$W/apikey2', 'w').write('sk-test-' + secrets.token_hex(24) + chr(10))
open('$W/hello-file.txt', 'w').write('agents first' + chr(10) + 'lent, not given' + chr(10))
open('$W/body.txt', 'w').write(('{^model^:^a-model^,^max_tokens^:32,^messages^:[{^role^:^user^,^content^:^' + ' '.join(random.choice(w) for _ in range(900)) + '^}]}').replace('^', chr(34)))
open('$W/big.bin', 'wb').write(bytes(70000))
open('$W/www/page.txt', 'w').write('\n'.join(' '.join(random.choice(w) for _ in range(12)) for _ in range(300)) + '\n')
"
mmd -i "$DISK" ::ROOTS ::OTHER 2>/dev/null
mcopy -o -i "$DISK" "$W/pki/ca.pem" ::ROOTS/CA.PEM || exit 1
mcopy -o -i "$DISK" "$W/pki/ca.pem" ::OTHER/CA.PEM || exit 1
mcopy -o -i "$DISK" "$W/body.txt" ::BODY.TXT || exit 1
mcopy -o -i "$DISK" "$W/big.bin" ::BIG.BIN || exit 1
mcopy -o -i "$DISK" "$W/hello-file.txt" ::HELLO.TXT || exit 1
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
if ! go build -o "$W/hybrid" tests/tls/hybrid.go > "$W/hybrid-build.log" 2>&1; then
    echo "FAILS tests/tls/hybrid.go was not built (Go 1.24 or later is needed): $(cat "$W/hybrid-build.log")"
    kill $SERVERS 2>/dev/null
    exit 1
fi
"$W/hybrid" $((PORT + 11)) "$W/pki/good.pem" "$W/pki/good.key" > "$W/s_server-$((PORT + 11)).log" 2>&1 & SERVERS="$SERVERS $!"
"$W/hybrid" $((PORT + 12)) "$W/pki/good.pem" "$W/pki/good.key" 127.0.0.1 x25519 > "$W/s_server-$((PORT + 12)).log" 2>&1 & SERVERS="$SERVERS $!"
python3 tests/tls/claude.py $((PORT + 8)) "$W/pki/good.pem" "$W/pki/good.key" "$W/got" "$W/apikey" "$W/hello-file.txt" > "$W/claude.log" 2>&1 & SERVERS="$SERVERS $!"
# every server listening before the board is started, or the test says which did not and why
for p in $PORT $((PORT + 1)) $((PORT + 2)) $((PORT + 3)) $((PORT + 4)) $((PORT + 5)) $((PORT + 6)) $((PORT + 8)) $((PORT + 11)) $((PORT + 12)); do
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

say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey net:10.0.0.1:$PORT net:10.0.0.1:$((PORT + 8)) read:ROOTS the tls fetcher"
printf '\004' >&3; sleep 1
say 'net up'
say 'net ssh on' 4
as "$OWNER" nodate fetch "$(url $((PORT + 4)) hello.txt)" --roots ROOTS/CA.PEM
M="https://10.0.0.1:$((PORT + 8))/v1/messages"; N="https://10.0.0.1:$((PORT + 9))/v1/messages"; Q="What is in HELLO.TXT?"
as_in "$OWNER" m-nodate "$W/apikey" agent --in . "$N" --roots ROOTS/CA.PEM --key-in reads "$Q"
say "net time 10.0.0.1 $SNTP" 2
as "$OWNER" noroots fetch "$(url $((PORT + 5)) hello.txt)" --roots ROOTS/NONE.PEM
as "$OWNER" hello fetch "$(url "$PORT" hello.txt)" --roots ROOTS/CA.PEM
as "$OWNER" page fetch "$(url "$PORT" page.txt)" --roots ROOTS/CA.PEM
as "$OWNER" hybrid fetch "$(url $((PORT + 11)) x)" --roots ROOTS/CA.PEM
as "$OWNER" hybrid-off fetch "$(url $((PORT + 11)) x)" --roots ROOTS/CA.PEM --pq off
as "$OWNER" hybrid-require fetch "$(url $((PORT + 11)) x)" --pq require --roots ROOTS/CA.PEM
as "$OWNER" classic fetch "$(url $((PORT + 12)) x)" --roots ROOTS/CA.PEM
as "$OWNER" classic-require fetch "$(url $((PORT + 12)) x)" --roots ROOTS/CA.PEM --pq require
as "$OWNER" pq-bad fetch "$(url $((PORT + 13)) x)" --roots ROOTS/CA.PEM --pq maybe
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
as_in "$OWNER" m-reads "$W/apikey" agent --in . "$M" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$OWNER" m-text "$W/apikey" agent --in . --format text "$M" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$OWNER" m-wrongkey "$W/apikey2" agent --in . "$M" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$OWNER" m-declines "$W/apikey" agent --in . "$M" --roots ROOTS/CA.PEM --key-in declines "$Q"
as_in "$OWNER" m-ended "$W/apikey" agent --in . "https://10.0.0.1:$((PORT + 1))/v1/messages" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$OWNER" m-noroots "$W/apikey" agent --in . "$N" --roots ROOTS/NONE.PEM --key-in reads "$Q"
as "$OWNER" m-nokey agent --in . "$N" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$OWNER" m-usage "$W/apikey" agent --in . "https://10.0.0.1:$((PORT + 9))/v2/other" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$AGENT" m-agent "$W/apikey" agent "$M" --roots ROOTS/CA.PEM --key-in reads "$Q"
as_in "$OWNER" m-pq "$W/apikey" agent --in . "https://10.0.0.1:$((PORT + 12))/v1/messages" --roots ROOTS/CA.PEM --key-in --pq require reads "$Q"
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
# PQ_SERVERS=1: OpenSSL's s_server here has ML-KEM (3.5 or later), so the pages it served must have been agreed on the
# hybrid; otherwise either group (the runner of the main job has OpenSSL 3.0)
import os
groups = (b'X25519MLKEM768',) if os.environ.get('PQ_SERVERS') == '1' else (b'X25519', b'X25519MLKEM768')
for name in ('hello', 'page'):
    body, st = out(name)
    # (a program's output is the shell's, which writes each line's end as \r\n (ksys.out): curl's bytes are made so too)
    raw = open('%s/%s.curl' % (d, name), 'rb').read()
    want = raw.replace(b'\n', b'\r\n')
    line, _, rest = body.partition(b'\n')
    m = re.match(rb'tls: 10\.0\.0\.1 showed a chain to a root of ROOTS/CA\.PEM that held at (20\d\d-\d\d-\d\d \d\d:\d\d:\d\d) UTC, the date the board believes; handshake (\d+) ms, group (X25519|X25519MLKEM768)\r$', line)
    # (the date it says is the one tests/sntp.py told the board, this machine's: Python reads it back)
    told = m and datetime.datetime.strptime(m.group(1).decode(), '%Y-%m-%d %H:%M:%S').replace(tzinfo=datetime.timezone.utc).timestamp()
    held('%s: the claim says the chain held at the date the board believes, and the date, and the group (%s), before the answer' % (name, b' or '.join(groups).decode()),
         m is not None and abs(told - time.time()) < 600 and m.group(3) in groups, line)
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
m = re.match(rb'tls: .* handshake (\d+) ms, group \S+\r\n', body)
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
# The hybrid group: a server with no other group answered, and the frames show both shares of it.
body, st = out('hybrid')
line, _, rest = body.partition(b'\n')
held('hybrid: the page of a server whose only group is X25519MLKEM768 (Go\'s crypto/tls), after a claim that names it',
     st == 0 and line.startswith(b'tls: 10.0.0.1 showed a chain to a root of ROOTS/CA.PEM') and line.endswith(b' ms, group X25519MLKEM768\r')
     and rest.endswith(b'agreed on X25519MLKEM768, the only group this server has\r\n'), body)
body, st = out('hybrid-off')
held('hybrid-off: --pq off, to the server that has only the hybrid, is refused by TLS, status 1, and no answer',
     body.startswith(b'refused: tls.') and body.count(b'\n') == 1 and st == 1 and b'HTTP/' not in body, body)
body, st = out('hybrid-require')
line, _, rest = body.partition(b'\n')
held('hybrid-require: --pq require gets the page of the hybrid\'s server, on X25519MLKEM768',
     st == 0 and line.endswith(b' ms, group X25519MLKEM768\r') and rest.endswith(b'agreed on X25519MLKEM768, the only group this server has\r\n'), body)
body, st = out('classic')
line, _, rest = body.partition(b'\n')
held('classic: the default, to a server that has only X25519, gets its page and says X25519',
     st == 0 and line.endswith(b' ms, group X25519\r') and rest.endswith(b'agreed on X25519, the only group this server has\r\n'), body)
refused('classic-require', 'tls.tls-pq-required')
body, st = out('pq-bad')
held('pq-bad: --pq maybe is the usage, status 2', st == 2 and body.startswith(b'fetch https://') and b'--pq off|offer|require' in body and b'tls: ' not in body, body)
hellos, asked, answered = [], 0, 0
at = 24
while at + 16 <= len(data):
    n = struct.unpack('<I', data[at + 8:at + 12])[0]
    f = data[at + 16:at + 16 + n]
    at += 16 + n
    if len(f) < 54 or f[12:14] != b'\x08\x00' or f[23] != 6:
        continue
    t = f[14 + (f[14] & 15) * 4:]
    payload = t[(t[12] >> 4) * 4:]
    src, dst = struct.unpack('>HH', t[0:4])
    # a ClientHello's key_share entry: the group, then 1,216 as a length; a ServerHello's whole extension: 51, its
    # length 1,124, the group, 1,120
    if f[26:30] == bytes([10, 0, 0, 2]) and dst == port + 11 and payload[:2] == b'\x16\x03' and payload[5:6] == b'\x01':
        hellos.append(payload)
        asked += b'\x11\xec\x04\xc0' in payload
    if f[26:30] == bytes([10, 0, 0, 1]) and src == port + 11 and payload[:2] == b'\x16\x03' and payload[5:6] == b'\x02' and b'\x00\x33\x04\x64\x11\xec\x04\x60' in payload:
        answered += 1
held('the capture: the board\'s ClientHellos to port %d with the hybrid offered and required have a 1,216-byte share of group 0x11EC, and the ServerHellos answer with 1,120 bytes of it' % (port + 11),
     len(hellos) == 3 and asked == 2 and answered == 2, (len(hellos), asked, answered))
# (a ClientHello's key_share entry of X25519: the group 0x001D, then 32 as a length)
held('the capture: with --pq off the ClientHello names no 0x11EC at all, and with --pq require it has no share but the hybrid\'s',
     len(hellos) == 3 and b'\x11\xec' not in hellos[1] and b'\x00\x1d\x00\x20' in hellos[1] and b'\x11\xec\x04\xc0' in hellos[2] and b'\x00\x1d\x00\x20' not in hellos[2],
     [len(h) for h in hellos])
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
# an agent's model over TLS (docs/agent.md, section 12)
import json
apikey, apikey2 = open(w + '/apikey', 'rb').read().strip(), open(w + '/apikey2', 'rb').read().strip()
def lines(name):
    body, st = out(name)
    got = []
    for l in body.replace(apikey, b'<key>').replace(apikey2, b'<key>').decode('latin-1').splitlines():
        try:
            got.append(json.loads(l))
        except ValueError:
            got.append({'type': 'not-json', 'line': l})
    return got, st
def failed(name, rule, status=1, detail=None):
    got, st = lines(name)
    errs = [l['error'] for l in got if l.get('type') == 'error']
    end = got[-1] if got else {}
    held('%s: refused as %s, an end line that is not ok, status %d' % (name, rule, status),
         len(errs) == 1 and errs[0].get('rule') == rule and end.get('type') == 'end' and end.get('ok') is False and st == status
         and (detail is None or detail in errs[0].get('detail', '')), got)
failed('m-nodate', 'tls.no-date')
got, st = lines('m-reads')
kinds = [l.get('type') for l in got]
held('m-reads: where what is read goes and that it is TLS, the claim, the tool, the answer, the end: in that order, status 0',
     kinds == ['model', 'tls', 'tool', 'answer', 'end'] and st == 0 and got[0].get('tls') is True and got[0].get('roots') == 'ROOTS/CA.PEM'
     and got[0].get('host') == '10.0.0.1' and got[0].get('port') == port + 8, got)
if kinds == ['model', 'tls', 'tool', 'answer', 'end']:
    held('m-reads: the claim is the chain, the roots, the date the board believes and the group', got[1].get('roots') == 'ROOTS/CA.PEM' and abs(got[1].get('held_at', 0) - time.time()) < 600 and got[1].get('ms', -1) >= 0
         and got[1].get('group') in ('X25519', 'X25519MLKEM768'), got[1])
    times.append(got[1].get('ms'))
    held('m-reads: read_file of HELLO.TXT, 29 bytes, and the answer is the model\'s, made from the file',
         got[2].get('name') == 'read_file' and got[2].get('args') == {'path': 'HELLO.TXT'} and got[2].get('bytes') == 29 and got[2].get('cut') is False
         and got[3].get('text') == 'the file says: agents first\nlent, not given' and got[4].get('ok') is True and got[4].get('steps') == 2 and got[4].get('tokens') == 122, got[2:])
asks = [open(n, 'rb').read() for n in sorted(glob.glob(w + '/got/ask-*.bin'), key=lambda n: int(n.rsplit('-', 1)[1][:-4]))]
def parts(raw):
    head, _, body = raw.partition(b'\r\n\r\n')
    return head.split(b'\r\n'), body
h1, b1 = parts(asks[0]) if asks else ([], b'')
h2, b2 = parts(asks[1]) if len(asks) > 1 else ([], b'{}')
held('m-reads: the first request the server got is a POST of /v1/messages with the host, the length, the version and the key in x-api-key, and no line more',
     h1 == [b'POST /v1/messages HTTP/1.0', b'Host: 10.0.0.1', b'Connection: close', b'Content-Type: application/json', b'Content-Length: %d' % len(b1),
            b'anthropic-version: 2023-06-01', b'x-api-key: ' + apikey], [l.replace(apikey, b'<key>') for l in h1])
try:
    a1, a2 = json.loads(b1), json.loads(b2)
except ValueError:
    a1, a2 = {}, {}
told = open('docs/agent.md').read().split('```text\n')[1].split('\n```')[0]
held('m-reads: its body is a Messages request: the system text of docs/agent.md at the top with what the run was given, one user message, the three tools with input_schema, 4096 tokens',
     a1.get('system') == told + '\n\nThis run was given: --in .. A file outside that is refused, whoever asks and however often.' and a1.get('max_tokens') == 4096 and a1.get('model') == 'reads' and a1.get('messages') == [{'role': 'user', 'content': 'What is in HELLO.TXT?'}]
     and [t.get('name') for t in a1.get('tools', [])] == ['read_file', 'list_files', 'search_files'] and all('input_schema' in t for t in a1.get('tools', [])), b1[:300])
m2 = a2.get('messages', [])
held('m-reads: the second carries the model\'s tool_use back (and nothing of its thinking), then the file\'s bytes in a tool_result for that id',
     len(m2) == 3 and m2[1] == {'role': 'assistant', 'content': [{'type': 'tool_use', 'id': 'toolu_1', 'name': 'read_file', 'input': {'path': 'HELLO.TXT'}}]}
     and m2[2] == {'role': 'user', 'content': [{'type': 'tool_result', 'tool_use_id': 'toolu_1', 'content': 'agents first\nlent, not given\n'}]}, m2[1:])
body, st = out('m-text')
held('m-text: a person\'s lines: where what is read goes, the claim, the tool, the answer', st == 0 and b'is sent to 10.0.0.1)' in body and b'(tls: 10.0.0.1 showed a chain to a root of ROOTS/CA.PEM that held at ' in body
     and b'tool: read_file' in body and b'the file says: agents first' in body, body.replace(apikey, b'<key>'))
failed('m-wrongkey', 'agent.model-refused', detail='401')
failed('m-declines', 'agent.model-declined')
failed('m-ended', 'agent.tls-refused', detail='tls.x509-expired')
failed('m-noroots', 'tls.no-roots', detail='ROOTS/NONE.PEM')
failed('m-nokey', 'agent.no-key')
failed('m-usage', 'agent.usage', status=2)
failed('m-pq', 'agent.tls-refused', detail='tls.tls-pq-required')
got, st = lines('m-agent')
held('m-agent: the agent\'s key, granted that port and the roots\' directory, is answered', st == 0 and [l.get('type') for l in got] == ['model', 'tls', 'tool', 'answer', 'end'] and got[-1].get('ok') is True, got)
held('the model\'s server was asked %d times in all, and the capture has no connection asked of port %d (no date, no roots, no key, no such API)' % (len(asks), port + 9),
     len(asks) == 8 and syns.get(port + 9, 0) == 0 and syns.get(port + 8, 0) == 8 and syns.get(port + 13, 0) == 0, (len(asks), syns))
held('the record: the owner\'s connections to the model and the agent\'s, with bytes both ways',
     re.search(r' owner net 10\.0\.0\.1:%d - \d+ \d+ - ' % (port + 8), log) is not None and re.search(r' agent net 10\.0\.0\.1:%d - \d+ \d+ - ' % (port + 8), log) is not None, log[-800:])
keys_at = []
for name in sorted(glob.glob(d + '/*')) + [pcap, disk]:
    text = open(name, 'rb').read()
    if apikey in text or apikey2 in text:
        keys_at.append(os.path.basename(name))
held('the keys: the right one in every request the server got, and neither in anything the board said, the record, the frames or one sector of the card',
     len(asks) == 8 and sum(apikey in a for a in asks) == 7 and sum(apikey2 in a for a in asks) == 1 and keys_at == [], keys_at)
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
