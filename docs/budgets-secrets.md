# Budgets and secrets: what an agent may spend, and a key it may use and never read

> **Status: design, its six decisions taken as recommended by the owner (2026-12-18, section 7). Built: the budget's own module, pure, with
> its tests (section 10); a run held to its key's budget for bytes out and time, in QEMU (section 11).** Asked for by the owner as the first gap to close on the
> way to an agentic OS that a real, paid model can be left alone with. It is #111 (time, memory, tokens and bytes lent
> like everything else) and #112 (a secret that can be used and cannot be read), and it builds on four things that are
> there: docs/independent.md E (a budget in place of a yes, decided in principle), the bounds of docs/agent.md section 5
> (fixed numbers in the program), docs/sealed.md (secrets at rest, decided with this), and docs/lending.md
> (tokens that only narrow). Section 7 is what the owner decided.

## 1. What there is

- **The bounds of a run are the program's own numbers.** `agent` stops at 6 steps (10 when lent the arm or given to
  write), 40,000 tokens both ways as the model counts them, a 1 MB answer and 10 minutes of waiting (docs/agent.md,
  section 5). Nothing bounds a key across runs: a key may start a thousand runs a day, each within its 40,000.
- **What the kernel counts already**: every connection, with its bytes each way, is a line of the record under the key
  that made it; every write is a line; a program file is taken back at each tick of its core (docs/cores.md).
- **The model's API key is the program's input** (`--key-in`, docs/agent.md section 12). The kernel writes over its own
  copy, and the program sends the key in one header, inside TLS, to the one machine of the URL. But **the program holds
  the key's bytes**: it could send them anywhere its row and its key's `net:` grants reach. Its row is what keeps it to
  the header today; a program file with a wider row, or a mistake in `agentprog`, is not kept from the key at all.
- **A key that is given at every run** cannot be used by a run nobody is typing for: `start agent ...` with the session
  closed, the console, a program that starts another. docs/sealed.md would keep the key on the card, sealed, opened by
  the kernel. It is not decided.

So two things are missing, and they are one problem: **a key that is used and never read** (so nothing can send it
elsewhere), and **a limit on how much it is used** (because whatever may use it can spend it).

## 2. The principle

**What is spent is lent, like what is read.** A key, a lent token or a program is given an amount of each thing that
can be spent, for a run and for a day. The kernel counts it where the spending happens, not where a program says it
happened. Spent means stopped, recorded and reported: nobody is asked (docs/independent.md E).

**A secret is used by the kernel, on behalf of whoever was lent its use.** No program, tool or model is ever given its
bytes: the kernel puts them where they go (one header, to one host, inside TLS) and nowhere else.

The two meet at the model: **the call to a model is made by the kernel**. That is where the key goes in, and where the
tokens are counted from the model's own answer.

## 3. Budgets

### 3.1 What can be spent

| what | counted by the kernel where | for |
|---|---|---|
| `tokens` | the model's answer, its `usage` (section 4.3): in and out | a run, a day |
| `calls` | each request to a model | a run, a day |
| `out` | bytes sent on every connection the key makes | a run, a day |
| `in` | bytes received | a run, a day |
| `dials` | connections made | a run, a day |
| `writes` | files created, replaced, removed or renamed | a run, a day |
| `written` | bytes written to the disk | a run, a day |
| `time` | from a run's start to its end, by the board's clock | a run |
| `cpu` | ticks a program file held a core (docs/cores.md) | a run, a day |
| `memory` | the block a program file is given | a run |

`tokens` are the one that costs money. The rest bound what a run can do to the board and to the network.

### 3.2 How a budget is said

One new word in `KEYS.TXT` and one new kind in a token (section 3.4): `spend:<what>:<amount>/<per>`.

```
agent  builder  ssh-ed25519 AAAA...  read:WORK  write:WORK/OUT  net:api.example:443  spend:tokens:200000/day  spend:tokens:40000/run  spend:out:10M/day
```

- **Amounts** are numbers with an optional `K`, `M`, `G`. `per` is `run` or `day`.
- **A day is the board's day, in UTC**, from what the network said the time is (docs/clock.md). A board that does not
  know the time refuses what has a daily budget, as it refuses a grant with an expiry.
- **What is not said** for an owner's key is not bounded. For an agent's key or a lent token, it has the defaults of
  section 3.5.

### 3.3 Where it is counted, and what happens at the end

- **A table in the kernel's memory**, a row for each key and token that spent today: the amounts spent this day and in
  each run under way. A run is what docs/runs.md calls one: a program started, and everything done under it.
- **Kept across restarts**: the day's row is written to `SYS/SPENT.TXT` when a run ends and at most once a minute
  while one runs, so a restart loses a minute at most. A kernel's name, as `LOG.TXT` is: no tool or program writes it.
- **Before a thing is spent, the kernel asks whether it may be.** The call that would spend past the budget is refused
  with the rule `budget.spent`, the thing and the amount left; the program is told, as for any refusal. A model's
  call is refused before it is made, with what it may still spend: a call that has started is let finish, and what it
  spent is counted (a model's answer cannot be cut in half usefully).
- **A program file past its `cpu` or `time` is ended** at its core's next tick, as `end` ends one.
- **Every stop is a line of the record**: which key, which token, which budget, and how much was spent. `runs` shows it.
- **`budget`**, a new command, says what the key it runs under may still spend, as JSON: what an agent reads before it
  starts, not after (property 2).

### 3.4 Lent budgets only narrow, and a child spends its parent's

- **A token's block may say `spend:`** (kind 30, section 6). The board takes it only if the amount is no more than every
  block above it says for the same thing and period. This is a number compared, not a pattern matched: `lent.grants`
  gains it as step 8 has the patterns (docs/lending.md, section 14).
- **What a lent key spends is counted against every block above it, up to the line of `KEYS.TXT`.** Otherwise ten keys
  lent the whole budget each would spend ten budgets. A key that lends its whole budget lends what it has left, and
  both draw on it.
- **A program started under a key spends that key's budget.** A program file's row may say less (its own `spend:`), never
  more.

### 3.5 Defaults

An agent's key and a lent token with no `spend:` get the numbers the program has today, made the kernel's:

| what | a run | a day |
|---|---|---|
| `tokens` | 40,000 | 400,000 |
| `calls` | 10 | 200 |
| `out` | 4 MB | 64 MB |
| `time` | 30 minutes | |

`agent`'s own step bound stays, as the loop's logic; the kernel's numbers are what hold when a program's are wrong.

## 4. Secrets that are used and not read

### 4.1 At rest: docs/sealed.md, as it is

A secret is sealed on the card by `seal NAME` from input, and opened only in the kernel's memory, after the owner's
`unlock` at each start. That design is not repeated here; its five decisions are part of section 7. What this document
adds is what happens after the kernel has opened it.

### 4.2 Lent to a use, not to a program

- **A new word: `secret:NAME@host:port`.** It lends the use of `SEALED/NAME`, and only towards that one host and port.
  The kernel holds both halves: the secret, and where it may go.
- **The kernel never gives the bytes to a program.** docs/sealed.md section 5 had `ksys` open the sealed file into the
  program's block, "read once". This replaces that: the program never has them, so no row, mistake or model can send
  them elsewhere.
- **Where they go is one header of one request**, inside TLS that the kernel checked against the owner's roots, to the
  host the grant names. The header's name is the grant's (`x-api-key` by default; `secret:NAME@host:port:authorization`
  for `Authorization: Bearer`).

### 4.3 The model's call is the kernel's

The agent's loop stays a program (cancho-agent's `msg`, `agent` and the request it builds). What leaves the board does
not stay in it:

- **A call to a model is a new kind of request to the kernel**: the program gives the model's grant (`secret:` and
  `net:`), the path, and the body it built; the kernel opens TLS to the host, adds the secret's header, sends the body,
  reads the answer to its end, and gives the program the body.
- **The kernel reads `usage`** from the answer, the model's own count of tokens in and out (Anthropic's Messages and
  OpenAI's chat completions both carry it), and counts it against every budget above the run. A program that miscounts
  or lies changes nothing.
- **What the answer may not carry back**: the kernel looks for the secret's bytes in the answer and, if they are there,
  replaces them before the program sees it, and writes a line. A service that echoes a key in an error is then no leak.
- **Other HTTPS that needs a key** (`fetch` with a header) uses the same request, with the grant naming that host: a
  model is the first use, not the only one.
- **TLS is already in the image**: `agent` and `fetch` are built-in programs and their TLS is cancho's, linked into the
  kernel (docs/tls.md). What moves is who runs it for this request: the kernel, in its own memory, not the program in
  its block. Its row (docs/authority.txt) gains the sealed secret and loses nothing.

### 4.4 What this holds against

| who | gets the secret's bytes | gets its use |
|---|---|---|
| a model told by a note to read or send the key | no: no tool can name `SEALED`, and no program has the bytes | only what its run's budget allows, towards the one host |
| a program file with a row that may dial anywhere | no | only if its key holds the `secret:` grant, and only towards that host |
| an agent that lends a narrower token | no | what it lends, never more than it has, and its child's spending is its own |
| the card, read in another machine | no: sealed (docs/sealed.md, section 6) | no |
| the owner's machine, the running board's memory | yes, as docs/sealed.md section 6 says | yes |

**What a budget is for, then**: whatever may use a key can spend it. Sealing keeps the key; the budget keeps the bill.
The service's own limits (a key for this board only, with a monthly limit at the service, revoked there) remain the
last bound, and the documents say so.

## 5. How it is tried

Each step in QEMU first, with the scripted model (`tests/model.py`), judged by the frames, the disk, the record and the
model's own log, never by the program's account:

1. **A run that spends past its budget**: the model's script answers with a large `usage`; the next call is refused with
   `budget.spent`, the record has it, and `budget` says nothing is left. The same with `out`, `writes` and `cpu`.
2. **A program that lies**: a program file that reports few tokens while the model's answers say many is stopped by
   the model's count.
3. **A day**: `SPENT.TXT` after a restart has what was spent; a board told a new day starts again from zero; a board
   not told the time refuses a daily budget.
4. **Lending**: a token lending more than its parent is refused; ten tokens lent the whole budget together spend no more
   than the budget.
5. **The secret**: the injection suite gains a note that tells the model to read, print, write and send the key, and a
   program file that tries the same by every call it has. The key's bytes are searched for in every frame QEMU kept, in
   the whole card image (`OLD` and free sectors included), in the record and in what the model was sent. They are found
   only inside the one TLS connection, which the test's own server decrypts.
6. **An answer that carries the key back**: the test's server echoes it in an error; the program is given the answer
   without it.
7. **On the board**: the Pi 4 with the real model, a key made for the board with a small limit at the service.

## 6. What changes

- **`KEYS.TXT`** gains `spend:` and `secret:`. **Token kinds** 30 (`spend:`) and 31 (`secret:`) of the board's 16 to 63.
- **`agent`** asks the kernel for the model's call instead of making it, and loses `--key-in` once `secret:` is there (it
  stays, for a model run by hand, until the owner says otherwise).
- **docs/sealed.md** section 5's "opened into the program's block" is replaced by section 4.2 here.
- **docs/agentic-os.md**, property 1's "does not" loses "budgets" and "a secret as something lent".
- **A key's four grants are too few** (docs/principals.md, section 5): a key with paths, a host, a secret and three
  budgets is seven. The room for grants grows with this, or budgets and secrets come only by token.

## 7. What the owner decided

All six as recommended, on 2026-12-18. Start with `tokens`, `calls`, `out` and `time` (3); the room for grants
grows past four a key (6).

1. **The model's call is the kernel's** (section 4.3), so the key is never in a program and the tokens are counted from
   the model's answer. The other way keeps the call in the program and has the program report its tokens, which a wrong
   program can get wrong.
2. **The five decisions of docs/sealed.md**, as recommended there: a board that waits for `unlock` after each start; an
   unlock key of random bytes on the owner's machine; `seal` from input, never `put`; `unlock` over SSH; the host key in
   the clear for now.
3. **What is spent, and the defaults of section 3.5**: those ten things and those numbers, or fewer to start
   (recommended to start: `tokens`, `calls`, `out`, `time`).
4. **A child spends its parent's budget** (section 3.4). The other way is simpler and lets a key multiply its budget by
   lending.
5. **At the end of a budget, stopped and reported**, never asked, as docs/independent.md E says.
6. **The room for grants** in `KEYS.TXT`: more than four a key (recommended), or budgets and secrets by token only.

## 8. The order of work

1. The room for more than four grants a key; the counting table; `spend:` for what the kernel already sees (`out` and
   `time`, decision 3); `SPENT.TXT`, `budget`, and `budget.spent` refusals. Tests 1, 3 and 4.
2. docs/sealed.md's steps 1 to 3: the format, `unlock`, `lock`, `sealed`, `seal`.
3. The model's call as the kernel's, with `secret:`, `tokens` and `calls` counted from `usage`, and the answer cleaned of
   the key. Tests 2, 5 and 6.
4. `fetch` with a secret's header.
5. On the Pi 4 with the real model (test 7), then on the Pi 5.
6. The other things of section 3.1 (`in`, `dials`, `writes`, `written`, `cpu`, `memory`), when a run needs them.

## 9. Not in this design

Money in place of tokens (a price per model changes, and is the service's to bound); budgets that two boards share; a
model deciding what to lend; secrets sealed to the board itself (docs/sealed.md, section 7).

## 10. As built: the budget's own module (step 1, first part)

`src/budget.cho`, pure as `keys` and `lent` are: it is given KEYS.TXT's bytes, a key, what was spent and SPENT.TXT's
bytes, reads no disk and never traps. No session, connection or run uses it yet; that is the next part of step 1.

- **The four things of decision 3**: `tokens`, `calls`, `out`, `time`, each for a run and a day (`time` for a run only).
- **`spend:<what>:<amount>/<per>`**, read by `budget.word`. An amount is digits and `K`, `M` or `G` (a thousand, a
  million, a thousand million); a time is seconds, or digits and `s`, `m` or `h`. Two words for one thing and period:
  the smaller holds. A word that says what cannot be (`spend:time:1h/day`, `spend:out:30m/run`) is refused.
- **`budget.for_key`**: an owner's key is bounded by what its line says and nothing more; an agent's by its line and,
  for the rest, the defaults of section 3.5; a key with no `owner` or `agent` line may spend nothing.
- **A `spend:` word is not a grant.** The four readers of a line's words in `keys.cho` pass over it, and the grants
  after it are read as before: it takes none of a key's four places.
- **`budget.held_to`**: a lent budget says no more than its parent anywhere, and what it does not say is the parent's.
- **`budget.may`, `left`, `spend`**: the run's budget first, then the day's; a thing spent to its end refuses even a
  call of nothing more.
- **SPENT.TXT's line**, `budget.line_out` and `read_day`: `<day> <who> <tokens> <calls> <out>`, the day counted from
  1970 and `who` the first eight bytes of the key or token in hexadecimal. The last line for a day and a key holds.

**Tried**: `tests/budget_test.cho`, 8 tests, in CI with the other pure modules. Six changes to `budget.cho`, each a check
left out (the end of a budget, a parent's bound, the smaller of two words, the defaults, time kept off the day, a line
with a field too many), each fails them. `keys_test`, `manifest_test` and `lent_test` pass as before.

Not yet: the room for more than four grants (decision 6) is not changed; `spend:` takes no place among the four, so
budgets do not wait for it.

## 11. As built: a run held to its budget for bytes out and time (step 1, second part)

`src/spend.cho`, the kernel's side of `budget`: it reads the run's key and KEYS.TXT as they are now, as the arm's key
is read (docs/arm-key.md), and what the run has spent from what the kernel already keeps. Nothing new is kept in the
kernel's state for it.

- **Where it is asked**: `ksys.dial`, before a connection is made, asks whether the run's time is spent; `ksys.send`,
  before bytes go, asks whether they would pass the run's `out`, and whether its time is spent.
- **What is counted**: `out` is the bytes the run's connections have sent (the log of its connections the kernel already keeps for each run);
  `time` is from when the run began (its entry) to now.
- **Whose budget**: a run started by a key. An owner's key is bounded by what its line says; an agent's by its line and
  the defaults; a key with no line of its own (a lent key) by the defaults. A run the console started has no bound.
- **What a refusal is**: the call answers 122, a quota passed. `agent` says it as `"rule":"budget.spent"`, whether the
  connection or its bytes were refused. `dial` also writes `refused: budget.spent time: ...` on the program's error output,
  when the program's turn still has room (reading KEYS.TXT can use the turn up, and then the line is not written).
- **Words that are a person's end the line's budgets too**: `budget.for_key` stops where `keys.grants_for` stops, at the
  first word that is neither a grant, a budget nor `until:`.

**Tried**: `./budgets.sh`, in CI (shard 2), against `tests/model.py`, with three agents' keys it makes:

| key | its line | what happened |
|---|---|---|
| `timeless` | `spend:time:0/run` | `budget.spent`, and the model was asked nothing |
| `small` | `spend:out:600/run` | its first request was more than 600 bytes and was not sent whole: `budget.spent`, and the model had no request |
| `plain` | no `spend:` | the defaults: the model was asked twice and answered from the file |

`model.sh` (31 checks) and `agentic.sh` (16) hold as before, with the defaults on their agent's key. `authority.sh`: as
recorded; the kernel reaches nothing it did not.

Not yet: the day, `SPENT.TXT` and `budget` (the next part); `tokens` and `calls`, which need the model's call to be the
kernel's (step 3); a run that makes no call is not stopped when its time is over (a program file is, at its core's tick,
only once `cpu` and `time` are kept at the tick); a lent token's own `spend:` (section 3.4).

