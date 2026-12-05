# hellos.py <c2s> <s2c>: the key shares of the ClientHello (first bytes the client sent) and of the ServerHello
# (first bytes the server sent), parsed from the TLS records, and tls.sh's own byte checks on the same bytes.
import struct, sys

def handshake(stream):
    # the first handshake message, put together from as many handshake records as it takes
    body, at = b'', 0
    while at + 5 <= len(stream) and stream[at] == 0x16:
        n = struct.unpack('>H', stream[at + 3:at + 5])[0]
        body += stream[at + 5:at + 5 + n]
        at += 5 + n
        if len(body) >= 4 and len(body) >= 4 + int.from_bytes(body[1:4], 'big'):
            break
    return body[0], body[4:4 + int.from_bytes(body[1:4], 'big')]

def extensions(msg, client):
    at = 2 + 32
    sid = msg[at]; at += 1 + sid
    if client:
        cs = struct.unpack('>H', msg[at:at + 2])[0]; at += 2 + cs
        cm = msg[at]; at += 1 + cm
    else:
        at += 2 + 1
    end = at + 2 + struct.unpack('>H', msg[at:at + 2])[0]; at += 2
    while at < end:
        t, n = struct.unpack('>HH', msg[at:at + 4])
        yield t, msg[at + 4:at + 4 + n]
        at += 4 + n

def shares(ext, client):
    out, at = [], 2 if client else 0
    while at < len(ext):
        g, n = struct.unpack('>HH', ext[at:at + 4])
        out.append((hex(g), n)); at += 4 + n
    return out

c, s = open(sys.argv[1], 'rb').read(), open(sys.argv[2], 'rb').read()
kind, ch = handshake(c)
assert kind == 1, kind
kind, sh = handshake(s)
assert kind == 2, kind
cks = [shares(v, True) for t, v in extensions(ch, True) if t == 51][0]
groups = [struct.unpack('>H', v[2 + i:4 + i])[0] for t, v in extensions(ch, True) if t == 10 for i in range(0, len(v) - 2, 2)]
sks = [shares(v, False) for t, v in extensions(sh, False) if t == 51][0]
print('ClientHello: %d bytes, supported groups %s, key shares %s' % (len(ch) + 4, [hex(g) for g in groups], cks))
print('ServerHello: key share %s' % sks)
asked = c[:2] == b'\x16\x03' and c[5:6] == b'\x01' and b'\x11\xec\x04\xc0' in c[:len(ch) + 4 + 10]
answered = s[:2] == b'\x16\x03' and s[5:6] == b'\x02' and b'\x00\x33\x04\x64\x11\xec\x04\x60' in s[:200]
print('tls.sh check, ClientHello has a 1,216-byte share of 0x11EC:', asked)
print('tls.sh check, ServerHello answers with 1,120 bytes of 0x11EC:', answered)
