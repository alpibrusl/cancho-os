"""echo.py <port> <cert.pem> <key.pem> <directory>: a TLS server that keeps what it was asked (docs/tls.md, "The second slice").

Each request (its first lines and, by Content-Length, its body) is written as it came to <directory>/req-<n>.bin, and
answered `HTTP/1.0 200 OK` with one line saying how many bytes of body came. It says it has finished (close_notify)
before it closes. Python's ssl only: a second implementation, for the board's request to be read by.
"""
import socket, ssl, sys

port, cert, key, out = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', port))
s.listen(8)
n = 0
while True:
    c, _ = s.accept()
    try:
        c.settimeout(20)
        t = ctx.wrap_socket(c, server_side=True)
        data = b''
        while b'\r\n\r\n' not in data:
            more = t.recv(65536)
            if not more:
                break
            data += more
        head, _, body = data.partition(b'\r\n\r\n')
        length = 0
        for line in head.split(b'\r\n')[1:]:
            name, _, value = line.partition(b':')
            if name.strip().lower() == b'content-length' and value.strip().isdigit():
                length = int(value.strip())
        while len(body) < length:
            more = t.recv(65536)
            if not more:
                break
            body += more
        n += 1
        open('%s/req-%d.bin' % (out, n), 'wb').write(head + b'\r\n\r\n' + body)
        answer = b'got %d bytes of body\n' % len(body)
        t.sendall(b'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\n\r\n' % len(answer) + answer)
        t.unwrap().close()
    except (OSError, ssl.SSLError):
        c.close()
