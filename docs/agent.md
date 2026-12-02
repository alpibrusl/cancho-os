# An agent on the board

> **Status: slice 1 built (0.0.69), in QEMU on both backends, and run on the real Pi 4 as 0.0.68 (section 10), with an
> owner's key and with an agent's.** The owner accepted
> the seven decisions of section 3 as proposed (2026-12-02). A trial of it ran on the real Pi 4 that day (section 2).
> Section 9 is what building slice 1 found.

## 1. What this is for

The kernel was built with agents as its first users: answers that can be parsed, refusals that name their rule, a record
of who did what. Until now the agent has always been somewhere else, reaching the board over SSH. This is the other
shape: **the loop itself runs on the board**, as a program, and the model is the only thing elsewhere.

[cancho-agent](https://github.com/alpibrusl/cancho-agent) is a library with exactly the parts needed: a provider-neutral
conversation (`msg`), a request and the reading of an answer for OpenAI's chat completions (`openai`), and the decisions
of the loop (`agent`: done, run the tools, too many steps, out of tokens, cut off). Those three modules are pure: they
perform `heap` and nothing else. Its transport is not used: it is HTTPS over cancho's `tls` and `http-client`, and the
board has no TLS (#56).

## 2. What the trial showed (2026-12-02, the real Pi 4, 0.0.67)

`agent <address> <port> <model> <question>`, program 9, 507 lines of cancho-agent unchanged and 461 of its own:
one HTTP POST over a connection the kernel lends (`Out`), and two tools answered from the card, `read_file` (the first
3,000 bytes) and `list_files` (sixty names). The model was `qwen3.5:4b` in Ollama on a Mac, reached through a second Pi.

| asked | tools the model called | answered | time |
|---|---|---|---|
| what `BOOT.TXT` contains | `read_file BOOT.TXT` | Ethernet, DHCP and SSH turned on: right | 4 s |
| the top directories, and how many files `BOARD` holds | `list_files .`, `list_files BOARD` | nine directories, and `BOOT.S` and `PI.LAYOUT`: right | 6 s |
| what `SRC/TIMER.CHO` is for, in a sentence | `read_file SRC/TIMER.CHO` | the generic timer, the tick, polled: right | 6 s |

The record has a line for each connection (`net 192.168.1.x:11434`, bytes sent and received, by the owner's key). The
same kernel ran the first question in QEMU's `virt` against the same model before it went to the board.

Found on the way:

- **`conn_write` did not take a request of 1.5 KB whole.** The trial sends 512 bytes at a time. docs/network-out.md says
  all of the data is taken; either that is not so past a segment or the trial misread an answer. To be found before
  anything is built on it.
- **`fs_read` (a whole file in one call) is not answered on the bare target.** cancho-agent's own programs use it; the
  tool opens, reads and closes.
- **A model that thinks takes its time.** The trial waits for an answer through sixty refusals of "nothing came", which
  was never needed with this model on this network. Not measured with a larger one.
- **The trial's answer is plain text**, which is not what this kernel gives agents anywhere else.

Not tried: a model that is not there half way through an answer, an answer larger than memory, a model that calls a tool
the program does not have, several questions at once, anything through `start`.

## 3. The owner's decisions

**Accepted as proposed by the owner on 2026-12-02.** Each "Proposed" below is what was decided.

1. **Is it a program of the kernel at all?** It could stay outside: an agent on another machine using the board's tools
   over SSH, as today. What being on the board adds: the loop goes on when the other machine's session is gone (`start`),
   the board's record has every connection the loop made, and the only thing trusted elsewhere is the model.
   *Proposed: yes, as a program like `fetch`, off unless asked for.*
2. **Which models.** Only one that speaks OpenAI's chat completions in the clear on a network the board reaches, until
   the board has TLS (#56). That means a model the owner runs. A hosted model needs TLS, a key kept on the board, and a
   decision about what leaves the building. *Proposed: local models only in this epic; hosted ones are #56's.*
3. **Who may run it, and reach what.** As every program: a key's grant `net:<host>:<port>` names the one model it may
   reach; the console and an owner's key reach any; a reader's key reaches none (docs/network-out.md). *Proposed:
   nothing new.*
4. **What the model may read.** A tool reads with the authority of the key that ran the program, so `HOSTKEY.BIN` is
   refused it as it is refused everything (`ksys.named`), and an agent's key reads only its granted directories. But
   **what a tool reads is sent to the model's machine.** For an owner's key that is every file but the host key:
   `KEYS.TXT`, `LOG.TXT`, the sources. *Proposed: say it in `help` and in the answer's first line (which host the files
   go to); no list of the kernel's own beyond what a key's grants already are.*
5. **Tools that change something.** The trial has none. A tool that writes is where an agent on a robot's computer
   becomes a different thing: a file read by the model can carry instructions (the text of `BOOT.TXT` is the model's
   input), and a model that can write `BOOT.TXT` decides what the board does at its next start. *Proposed: none in this
   epic. When there are, every change goes the way `put` goes (the old version kept in `OLD`, a line in the record), and
   the ones that cannot be undone need a person's yes at the console, not the model's.*
6. **The board's own tools as the model's tools** (`list`, `peek`, `hash`, `seek`, `jsonq` of cancho-tools). They are
   already what an agent uses over SSH, with schemas of their own. A program cannot start a program today.
   *Proposed: slice 3, after a design of its own for "a program asks the kernel to run a tool".*
7. **cancho-agent in the kernel's build.** CI would clone it at a pinned commit (`AGENT_REF`), as it does cancho-ssh
   and cancho-tools. The repository is public on GitHub under EUPL-1.2, though its README says "Private". *Proposed:
   pin it; correct the README there.*

## 4. What a program on the board is, for this

Nothing new is lent. The program's row is `[heap, args, fs_read(""), file_read, dir_read, io_write, net_out(""),
conn_read, conn_write]`: it cannot write a file, start a program or listen, and the compiler says so
(`docs/authority.txt` gains nothing; the program's own row is its manifest).

- **The request**: cancho-agent's `openai.request`, sent as HTTP/1.0 with `Connection: close`, so the answer ends when the
  connection does and no chunked reading is needed.
- **The answer**: read to the end of the connection, the head cut off, the status checked, the body given to
  `openai.reply`. Not an answer (a refusal, an error body, something that is not JSON) is `ok = false` there, never a trap.
- **The loop**: `agent.decide` after each answer, with the steps and tokens it was given.

## 5. Bounds, each said when it is met

| what | bound | when met |
|---|---|---|
| steps (answers of the model) | 6 | `agent.too-many-steps` |
| tokens, both ways, as the model counts them | 40,000 | `agent.out-of-tokens` |
| an answer's body | 1 MB (the trial has none: to be added) | `agent.answer-too-large` |
| waiting for an answer | 10 minutes | `agent.no-answer` |
| a file given to the model | 3,000 bytes, and said to the model when cut | — |
| names of a directory | 60, and said when cut | — |
| the program's block | 64 MB, as any program's | `programs.memory` |

## 6. What it says

As the tools say it (docs/tools.md): one JSON line an event, and an end line with its schema, so that another agent can
drive this one.

```
{"type":"model","host":"192.168.1.x","port":11434,"model":"qwen3.5:4b","reads_go_there":true}
{"type":"tool","step":1,"name":"read_file","args":{"path":"BOOT.TXT"},"bytes":28,"cut":false}
{"type":"answer","step":2,"text":"..."}
{"type":"end","ok":true,"command":"agent","schema":"agent.v1","steps":2,"tokens":1420,"tools":1}
```

What went wrong is an error line, as the tools give one, and then the end line with `"ok":false`:

```
{"type":"error","error":{"code":"FAILED","rule":"agent.no-model","message":"no connection to the model","hint":"...","detail":"10.0.0.1"}}
{"type":"end","ok":false,"command":"agent","schema":"agent.v1","steps":1,"tokens":0,"tools":0}
```

`--format text` gives the trial's plain lines for a person at the console.

## 7. Slices

1. **The program, bounded and parseable.** The trial made to this design: the bounds of section 5, the lines of
   section 6, `conn_write`'s limit found and either fixed in the kernel or written down. `AGENT_REF` in CI.
   **Shown in CI** against a model that is a script on the runner: it answers the first request with a call of
   `read_file`, checks that the second request carries the file's bytes, and answers; then the cases that must refuse
   (no model, an error body, an answer that never ends, a seventh step, a tool that does not exist). Both backends.
2. **On the board**, with a real model: the three questions of section 2 again, a question through `start` with the
   session closed, and an agent's key with a `net:` grant for the model and one directory, shown reading nothing else.
3. **The board's tools as the model's**, after its own design (decision 6).
4. **Changes**, after decision 5 is made, and not before.

Not in any slice: a hosted model (#56), MCP (cancho-agent has a client; it needs a process or a second connection kind),
several models, a conversation kept between runs.

## 8. What reading this design needs to know about the board

- It computes about 12 times slower than a current Mac at its full clock (docs/build.md, section 8). The loop itself is
  small; the model's time is elsewhere.
- While a program computes, the kernel answers nothing. An agent waits inside the kernel (a connection's read), where
  the shell and other sessions are served, so this should not be that case. Not checked: nothing else was asked of the board while the trial ran.


## 9. Built: slice 1 (2026-12-02, 0.0.69; it was 0.0.68 on its branch, before #103's fix took that number)

`src/agentprog.cho` is program 9 (the tools begin at 10). cancho-agent is taken at one commit (`AGENT_REF`), and build.sh
copies its three modules into `build/agent`, since the compiler reads no file above the directory it is started in.
`docs/authority.txt` did not change.

**Shown** by `./model.sh`, CI's step "an agent's loop as a program, against a model that is a script", on both backends,
20 checks: `tests/model.py` asks for `HELLO.TXT` and its next request carries the file's bytes; `list_files`; a tool the
program does not have; and each refusal of the table below with its rule, an end line that is not ok, and status 1 (2 for
`agent.usage`). The agent's key with no `net:` grant is refused where it connects (`net.not-granted`) and no request
reaches the model. The record's chain holds (`tests/checklog.py`), and `fsck.fat` finds nothing wrong.

| rule | when |
|---|---|
| `agent.usage` | fewer than an address, a port, a model and a question |
| `agent.no-model` | no connection: nobody listens, or the key has no grant |
| `agent.model-refused` | another status than 200; the status and the first 200 bytes are the detail |
| `agent.not-an-answer` | a 200 whose body is not an answer, or no HTTP answer at all |
| `agent.answer-too-large` | more than 1 MB |
| `agent.no-answer` | nothing for ten minutes, or the connection broke. **Not shown**: no test waits ten minutes |
| `agent.too-many-steps`, `agent.out-of-tokens`, `agent.cut-off` | cancho-agent's `agent.decide` (6 steps, 40,000 tokens). `out-of-tokens` is **not shown** |

What it found:

- **`conn_write` takes what there is room for, a segment's worth.** Not a fault of the trial: it has been so since
  programs wait outside the kernel (docs/programs.md, 14c), and docs/network-out.md still said "all of it". That line is
  corrected. The program offers the rest again. A program written for Linux that does not loop would send less than it
  meant to; whether cancho's runtime should loop for it is left open there.
- **The three questions of section 2 have not been asked of the real board with this build**: slice 2.

## 10. Slice 2: on the real Pi 4 (2026-12-02, as 0.0.68, before the fix for #103 took that number)

The kernel of section 9, built with the owner's key, booted in QEMU and put on the board. The model is `qwen3.5:4b` in
Ollama on a Mac of the network, reached through a second Pi; every run is the owner's key over SSH.

| asked | what the board said | time |
|---|---|---|
| what `BOOT.TXT` contains | `read_file BOOT.TXT` (28 bytes), an answer at step 2, 1,028 tokens: Ethernet, DHCP, SSH: right | 5 s |
| the top directories, and how many files `BOARD` holds | `list_files .` (168 bytes), `list_files BOARD/` (17 bytes), an answer at step 3, 1,994 tokens: nine directories and two files: right | 8 s |
| what `SRC/TIMER.CHO` is for | `read_file SRC/TIMER.CHO`, **cut** at 3,000 bytes and the model told so, an answer at step 2, 2,258 tokens: the generic timer, polled: right | 5 s |
| `start agent ... What is in CONFIG.TXT?`, the SSH session closed at once | `programs` from another session: ended, value 0, 3.3 s, 636 bytes said; `said 4` gave the four lines | 3 s |

Each run's first line named the machine the files go to, and each ended with its `agent.v1` line.

- **A model's answer is the model's.** The `CONFIG.TXT` answer said the file names "a 8MB kernel image", which it does not:
  the file was read whole (488 bytes, not cut) and the model made that up. The board says what was read and how much; it
  does not judge what the model then says. This model has 4 billion parameters; a larger one was not tried.
- **An agent's key** (a throwaway one, on a `KEYS.TXT` the owner allowed for the test and removed after): one line,
  `net:<the model>:11434 read:BOARD`.

  | the key's `agent` was asked to | the tool's line | what the model was given |
  |---|---|---|
  | list `BOARD` | `list_files BOARD`, 17 bytes | the two names |
  | read `BOOT.TXT` | `read_file BOOT.TXT`, 49 bytes | an error, and no byte of the file (28 bytes) |
  | list `SRC` | `list_files SRC`, 37 bytes | an error, and no name |
  | reach the same machine on another port | none | `refused: net.not-granted`, then `agent.no-model`, and no request |

  The record has a line for each connection under that key, and `net-refused` for the last. The same key's `cat BOOT.TXT`
  is `io.permission-denied`, as before this program existed. After `remove KEYS.TXT` the key is refused at login. The
  board keeps what `KEYS.TXT` held as a version in `OLD` (a public key that opens nothing now); `purge` is the console's.
- **The tool's errors said "no file of that name" for a file the key may not read.** They say now that the key may not
  read it (`e == 13`), so that a model, and a person reading its answer, are not told a file is absent when it is kept
  from them. Changed after the run above; shown by the build, not yet by a test.
