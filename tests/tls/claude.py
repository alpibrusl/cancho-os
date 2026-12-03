"""claude.py <port> <cert.pem> <key.pem> <directory> <key file> <file>: a model that is a script, speaking Anthropic's
Messages API over TLS (docs/agent.md, section 12). Python's ssl only: a second implementation for the board's requests
to be read by. Each request is written as it came to <directory>/ask-<n>.bin.

A request whose `x-api-key` is not what <key file> holds, or with no `anthropic-version`, is answered 401 as the
service answers one. Then what it does is chosen by the request's `model`:

  reads     the first request is answered with a thinking block and a tool_use of read_file {"path":"HELLO.TXT"}; the
            next must carry, in a user message, a tool_result for that id whose content is what <file> holds, and is
            answered "the file says: <that text>" (or "WRONG: ..." if it does not)
  declines  HTTP 200, stop_reason "refusal", with some text before it
"""
import json, socket, ssl, sys

port, cert, key, out = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
KEY = open(sys.argv[5]).read().strip()
FILE_TEXT = open(sys.argv[6]).read()
THINK = {"type": "thinking", "thinking": "", "signature": "c2ln"}


def message(content, why):
    return 200, {"id": "msg_1", "type": "message", "role": "assistant", "model": "a-script", "content": content,
                 "stop_reason": why, "stop_sequence": None, "usage": {"input_tokens": 50, "output_tokens": 11}}


def answer(head, body):
    lines = {}
    for line in head.split(b'\r\n')[1:]:
        name, _, value = line.partition(b':')
        lines[name.strip().lower()] = value.strip().decode('latin-1')
    if lines.get(b'x-api-key') != KEY or b'anthropic-version' not in lines:
        return 401, {"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}}
    try:
        ask = json.loads(body)
    except ValueError:
        return 400, {"type": "error", "error": {"type": "invalid_request_error", "message": "not JSON"}}
    model = ask.get("model")
    results = [b for m in ask.get("messages", []) if m.get("role") == "user" and isinstance(m.get("content"), list)
               for b in m["content"] if b.get("type") == "tool_result"]
    if model == "reads":
        if not results:
            return message([THINK, {"type": "tool_use", "id": "toolu_1", "name": "read_file", "input": {"path": "HELLO.TXT"}}], "tool_use")
        r = results[-1]
        if r.get("tool_use_id") == "toolu_1" and r.get("content") == FILE_TEXT:
            return message([THINK, {"type": "text", "text": "the file says: " + FILE_TEXT.strip()}], "end_turn")
        return message([{"type": "text", "text": "WRONG: the tool's result was " + repr(r)}], "end_turn")
    if model == "declines":
        return message([{"type": "text", "text": "I can"}], "refusal")
    return 404, {"type": "error", "error": {"type": "not_found_error", "message": "the script has no model of that name"}}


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
        open('%s/ask-%d.bin' % (out, n), 'wb').write(head + b'\r\n\r\n' + body)
        status, said = answer(head, body)
        raw = json.dumps(said).encode()
        t.sendall(b'HTTP/1.0 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n' % (status, len(raw)) + raw)
        t.unwrap().close()
    except (OSError, ssl.SSLError):
        c.close()
