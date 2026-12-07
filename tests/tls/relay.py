# relay.py <listen port> <to port> <dir>: pass a TCP connection on to 127.0.0.1:<to port> and keep every byte
# each way, per connection: <dir>/<n>.c2s and <dir>/<n>.s2c (a user-space stand-in for a capture).
import os, socket, sys, threading, itertools
lp, tp, d = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
os.makedirs(d, exist_ok=True)
count = itertools.count(1)

def pipe(a, b, path):
    with open(path, 'wb') as f:
        while True:
            try:
                x = a.recv(65536)
            except OSError:
                x = b''
            if not x:
                break
            f.write(x); f.flush()
            try:
                b.sendall(x)
            except OSError:
                break
    try:
        b.shutdown(socket.SHUT_WR)
    except OSError:
        pass

ls = socket.socket(); ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ls.bind(('0.0.0.0', lp)); ls.listen(16)
while True:
    c, addr = ls.accept()
    n = next(count)
    s = socket.create_connection(('127.0.0.1', tp))
    print(n, addr, flush=True)
    threading.Thread(target=pipe, args=(c, s, f'{d}/{n}.c2s'), daemon=True).start()
    threading.Thread(target=pipe, args=(s, c, f'{d}/{n}.s2c'), daemon=True).start()
