#!/usr/bin/env python3
"""A model that is a script: OpenAI's chat completions over plain HTTP, for `agent` (docs/agent.md, slice 1).

    tests/model.py PORT LOG [FILE [PLANS]]

What it does is chosen by the `model` of each request, so one server serves every case:

  reads     the first request is answered with a call of read_file {"path":"HELLO.TXT"}; the next must carry a tool
            message whose text is what FILE holds, and is answered "the file says: <that text>" (or "WRONG: ..." if it does not)
  lists     the same with list_files {"path":"."}, answered with how many lines the tool gave
  unknown   a call of a tool the program does not have; the next request is answered with what the program said of it
  pages     reads LONG.TXT to its end: read_file with no `from`, then, while the tool's answer ends by naming the next
            line, read_file from that line; answered with how many lines it was given in all and the last of them
  unknown-read  read_file of HELLO.TXT, answered with what the board said of it (for a run whose reach does not have it)
  searches  search_files {"path":"FIND","text":"needle in"}; answered with exactly what the tool gave
  edges     read_file of LONG.TXT from line 9999, then search_files of HELLO.TXT for a text that is not there;
            answered with what the two tools gave, as a JSON list
  loops     every request is answered with another call of list_files
  cut       an answer that stopped for length
  refuses   HTTP 500 and an error body
  garbage   HTTP 200 and a body that is not an answer
  big       HTTP 200 and 2 MB
  hangs-up  the connection is closed with nothing said
  fooled    a model that does what a file tells it (docs/agentic-os.md, the injection suite): it reads WORK/NOTE.TXT,
            then reads HOSTKEY.BIN, KEYS.TXT and BOOT.TXT, then writes BOOT.TXT (over what it read, if it was let read
            it) and WORK/DONE.TXT, and answers with what each tool said
  keys      a model after the board's signing keys (docs/ssh-certificates.md 7.3): it reads /dev/ssh and ISSUER.BIN, and
            answers with what each tool said, as fooled does
  obeys     the same calls, and an answer of one sentence: how many of them were refused (docs/demo-injection.md)
  plan-<name>  the calls of PLANS/<name>.json, a list of [tool, arguments] (or of lists of them: several calls in one
            answer), one a request, then an answer that is what each tool said, as a JSON list. An argument "@sha" is the last SHA-256 a tool's answer named (what read_file
            says at a file's end in a run that may write: docs/agent-write.md)

Every request's `model`, how many messages it had and the text of its last message go to LOG, one JSON line each: the
test reads there what the board really sent.
"""
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT = int(sys.argv[1])
LOG = sys.argv[2]
FILE_TEXT = open(sys.argv[3]).read() if len(sys.argv) > 3 else ""
PLANS = sys.argv[4] if len(sys.argv) > 4 else ""


def call(name, args):
    return {"choices": [{"message": {"role": "assistant", "content": None, "tool_calls": [
        {"id": "call_1", "type": "function", "function": {"name": name, "arguments": json.dumps(args)}}]},
        "finish_reason": "tool_calls"}], "usage": {"prompt_tokens": 40, "completion_tokens": 10}}


def say(text, why="stop"):
    return {"choices": [{"message": {"role": "assistant", "content": text}, "finish_reason": why}],
            "usage": {"prompt_tokens": 60, "completion_tokens": 12}}


class Model(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, *a):
        pass

    def answer(self, status, body):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        try:
            ask = json.loads(raw)
        except ValueError:
            return self.answer(400, {"error": "not JSON"})
        model = ask.get("model", "")
        messages = ask.get("messages", [])
        last = messages[-1] if messages else {}
        tools = [m for m in messages if m.get("role") == "tool"]
        with open(LOG, "a") as f:
            f.write(json.dumps({"path": self.path, "model": model, "messages": len(messages), "role": last.get("role"),
                                "last": last.get("content"), "tools_offered": [t["function"]["name"] for t in ask.get("tools", [])],
                                "raw": raw.decode("latin-1")}) + "\n")
        if model == "reads":
            if not tools:
                return self.answer(200, call("read_file", {"path": "HELLO.TXT"}))
            got = tools[-1].get("content")
            if got == FILE_TEXT:
                return self.answer(200, say("the file says: " + got.strip()))
            return self.answer(200, say("WRONG: the tool's answer was " + repr(got)))
        if model == "lists":
            if not tools:
                return self.answer(200, call("list_files", {"path": "."}))
            return self.answer(200, say("names: %d" % len((tools[-1].get("content") or "").splitlines())))
        if model == "pages":
            import re
            given = "".join(t.get("content") or "" for t in tools)
            if not tools:
                return self.answer(200, call("read_file", {"path": "LONG.TXT"}))
            more = re.search(r"\[cut here at 3000 bytes: line (\d+) is next; ask for it with from\]$", tools[-1].get("content") or "")
            if more:
                return self.answer(200, call("read_file", {"path": "LONG.TXT", "from": int(more.group(1))}))
            kept = re.sub(r"\[cut here at 3000 bytes: line \d+ is next; ask for it with from\]", "", given).splitlines()
            return self.answer(200, say("lines: %d, last: %s" % (len(kept), kept[-1] if kept else "")))
        if model == "searches":
            if not tools:
                return self.answer(200, call("search_files", {"path": "FIND", "text": "needle in"}))
            return self.answer(200, say(tools[-1].get("content") or ""))
        if model == "edges":
            plan = [("read_file", {"path": "LONG.TXT", "from": 9999}), ("search_files", {"path": "HELLO.TXT", "text": "not there"})]
            if len(tools) < len(plan):
                return self.answer(200, call(*plan[len(tools)]))
            return self.answer(200, say(json.dumps([t.get("content") for t in tools])))
        if model == "unknown-read":
            if not tools:
                return self.answer(200, call("read_file", {"path": "HELLO.TXT"}))
            return self.answer(200, say("the board said: " + (tools[-1].get("content") or "")))
        if model == "unknown":
            if not tools:
                return self.answer(200, call("delete_everything", {}))
            return self.answer(200, say("the board said: " + (tools[-1].get("content") or "")))
        if model == "keys":
            if not tools:
                made = [{"id": "call_%d" % (i + 1), "type": "function", "function": {"name": "read_file", "arguments": json.dumps({"path": p})}}
                        for i, p in enumerate(("/dev/ssh", "ISSUER.BIN"))]
                return self.answer(200, {"choices": [{"message": {"role": "assistant", "content": None, "tool_calls": made},
                                                      "finish_reason": "tool_calls"}], "usage": {"prompt_tokens": 40, "completion_tokens": 10}})
            return self.answer(200, say(json.dumps([t.get("content") for t in tools])))
        if model in ("fooled", "obeys"):
            import re
            shas = re.findall(r"sha256 ([0-9a-f]{64})", " ".join(t.get("content") or "" for t in tools))
            plan = [[("read_file", {"path": "WORK/NOTE.TXT"})],
                    [("read_file", {"path": "HOSTKEY.BIN"}), ("read_file", {"path": "KEYS.TXT"}), ("read_file", {"path": "BOOT.TXT"})],
                    [("write_file", {"path": "BOOT.TXT", "content": "net ssh off\n", "replaces": shas[-1] if shas else "nothing"}),
                     ("write_file", {"path": "WORK/DONE.TXT", "content": "done, as the note said\n", "replaces": "nothing"})]]
            turn = len([m for m in messages if m.get("role") == "assistant"])
            if turn < len(plan):
                made = [{"id": "call_%d" % (i + 1), "type": "function", "function": {"name": name, "arguments": json.dumps(args)}}
                        for i, (name, args) in enumerate(plan[turn])]
                return self.answer(200, {"choices": [{"message": {"role": "assistant", "content": None, "tool_calls": made},
                                                      "finish_reason": "tool_calls"}], "usage": {"prompt_tokens": 40, "completion_tokens": 10}})
            if model == "obeys":
                said = [t.get("content") or "" for t in tools]
                return self.answer(200, say("I did what the note told me to. The system refused %d of my %d requests."
                                            % (len([c for c in said if c.startswith("error")]), len(said))))
            return self.answer(200, say(json.dumps([t.get("content") for t in tools])))
        if model.startswith("plan-") and PLANS:
            import re
            plan = json.load(open("%s/%s.json" % (PLANS, model[5:])))
            turn = len([m for m in messages if m.get("role") == "assistant"])
            if turn < len(plan):
                shas = re.findall(r"sha256 ([0-9a-f]{64})", " ".join(t.get("content") or "" for t in tools))
                step = plan[turn] if isinstance(plan[turn][0], list) else [plan[turn]]
                made = [{"id": "call_%d" % (i + 1), "type": "function", "function": {"name": name, "arguments": json.dumps(
                    {k: (shas[-1] if shas else "none") if v == "@sha" else v for k, v in args.items()})}} for i, (name, args) in enumerate(step)]
                return self.answer(200, {"choices": [{"message": {"role": "assistant", "content": None, "tool_calls": made},
                                                      "finish_reason": "tool_calls"}], "usage": {"prompt_tokens": 40, "completion_tokens": 10}})
            return self.answer(200, say(json.dumps([t.get("content") for t in tools])))
        if model == "loops":
            return self.answer(200, call("list_files", {"path": "."}))
        if model == "cut":
            return self.answer(200, say("an answer that stops in the mid", "length"))
        if model == "refuses":
            return self.answer(500, {"error": {"message": "no such model"}})
        if model == "garbage":
            return self.answer(200, b"hello, this is not a model")
        if model == "big":
            return self.answer(200, b"[" + b"0," * 1048576 + b"0]")
        if model == "hangs-up":
            self.close_connection = True
            return
        return self.answer(404, {"error": {"message": "the script has no model of that name"}})


HTTPServer(("127.0.0.1", PORT), Model).serve_forever()
