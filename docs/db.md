# cancho-db on the board, as a program installed after boot

> **Status: slices 1 and 2 shown (2026-12-06, QEMU `virt`, `./listen.sh`); 3 begun: this kernel's operations 35 and 36
> (3b, item 5), with alpibrusl/cancho#983; 4 to 6 not begun.** The first sibling to run
> on cancho-os; the others (cancho-web, cancho-gateway, cancho-hooks) follow the same path and are listed at the end.

## 1. The answer to "is it in the kernel?"

No. cancho-db is never part of the image, and the kernel is not built again to add it, update it or remove it.

- It is built on another machine, as a program file: `DB.ELF`, with cancho's `--program` target and `board/program.ld`
  (docs/loaded-programs.md, section 2), and its row `DB.ROW` beside it (what `cancho authority` says of it).
- It is put on the card after the board has booted: `board/put.sh ... build/DB.ELF DB.ELF`, and the same for `DB.ROW`.
- A person says yes to it once: `approve DB.ELF`, then `approve DB.ELF <digits>` (docs/manifest.md). The yes is kept in
  `APPROVED.TXT`, on the card, so it outlives a restart.
- It is started like any program file: `start DB.ELF DB/PAGES 5432 ...`. `programs` lists it, `end` stops it.
- It starts again after a restart through one line of `BOOT.TXT` (written at the console only, docs/boot.md). A program
  `BOOT.TXT` starts is the console's (docs/own-files.md).
- An update is a new `DB.ELF` put on the card and approved again: the digits are new, so the old yes does not cover it.
  Later, `pkg install` (docs/packages.md) does the same from a signed index.

So the kernel's part is what it already is for every program file: run it at EL0, in a block of its own, and answer
each call only as far as its approved row and the key that started it allow.

## 2. What is already there

| needed by the engine | on the board | where |
|---|---|---|
| a program file, kept apart by the processor | EL0, 48 MB of memory and 12 MB of stack, a fault ends it alone | docs/loaded-programs.md 10, 11 |
| every call of the compiler's list, checked | yes, 32 KB a call | docs/loaded-programs.md 12 |
| a row approved by a person, held at every call | yes; ran on the real Pi 4 in demonstration 2 | docs/manifest.md |
| listening, accepting, the poller, reading and writing a connection | for built-in programs: `serve`, 20 connections on the Pi 4 | docs/programs.md 14 |
| pages changed in place, as cancho-db writes them | `own:` directories; `pages` (cancho-db's way of writing) in QEMU | docs/own-files.md |
| the clock | yes; `net time` on the board | docs/clock.md |
| randomness | the RNG200; `/dev/urandom` for built-in programs; operation 37 for program files | docs/random.md, docs/random-call.md |

## 3. What is missing, found 2026-12-06

cancho-db at `08b6785`, its server (`proxy/engine.cho` and the files `scripts/check.sh` builds it with), built with the
compiler these images use (alpibrusl/cancho at `7f95567`):

- **For the host it builds**: 1,529,912 bytes.
- **With `--target aarch64-none-elf --program` it stops at the first call the target does not lend**:
  `listener_nonblocking`, `proxy/engine.cho` line 166. The whole list was then found by building it with a compiler
  changed, on this machine only, to go on past that refusal: the `; needs-system` lines of what it wrote name every
  call the engine and its TLS make that this target does not lend. There are three (corrected 2026-12-06: reading the
  sources had found five; `conn_nodelay` and `conn_connect_status` are not reached).

### 3a. In the compiler (alpibrusl/cancho; not this repository)

Three calls lent on the program target, each answered by the kernel through `svc`:

| call | used by | what the kernel answers |
|---|---|---|
| `listener_nonblocking` | `proxy/engine.cho` | marks the listener: `tcp_accept` on it then answers "later" (-11) when nobody is waiting, instead of parking the program |
| `conn_nonblocking` | `std.conns` | the same for a connection: `conn_read` answers "later" when nothing has come |
| `conn_peer` | `std.conns` | the other end's address and port, which the connection's place in `tcp` already holds |

Not "0, and no call" as first written: the engine accepts and reads until it is told "later" (cancho-db
`src/serve.cho`, `accept_all`), and a program the kernel parks in `tcp_accept` would stop after its first client until a
second came, the first never answered. The compiler side: alpibrusl/cancho, `docs/bare-system.md` 11j (operations 35
`peer` and 36 `nonblocking`); this kernel's side: section 3b, item 5.

And one call that is new on every target: **randomness** (`random_bytes`, or the name the compiler's owner chooses). The
engine reads 32 bytes of `/dev/urandom` to seed its TLS (`proxy/engine.cho`, `random`). That is a file read, which the
program target lends, so the build is not refused for it. *Corrected 2026-12-07:* this said the board has no such path.
It has one: the kernel answers `/dev/urandom` from the generator (docs/clock.md). A program file reaches the path only
if its row lends an `fs_read` covering it (docs/random-call.md, section 4). A path that is a generator is still Linux's
shape. The call is `random_bytes`, operation 37 (alpibrusl/cancho#985). It is answered from the RNG200 (docs/random.md)
and refused (-19) when the generator has not started.

### 3b. In this kernel

1. **A program file that listens had never been shown** (now it has: section 6, slice 1). `loaded.turn` passes `listener` and the connection calls to
   `ksys`, as it does for built-in programs, but no test runs a file that listens (`./loaded.sh` and `./approve.sh` have
   none). First step: `LISTEN.ELF`, an echo like `serve`, with the row `net_in "7000"`.
2. **The row's connection labels** (done: section 6, slice 2). The engine's row has `poll`, `conn_accept`, `conn_read`, `conn_write`. `manifest.lend`
   knows none of them, so `approve` refuses the row. They say how a connection is used, as `file_read` says how a file is,
   and the place is a `net_in` or `net_out`: they become labels of manner (`manifest.manner`), lent only beside a bounded
   `net_in` or `net_out`.
3. **An own directory for a program file.** `own:` is a word of a key's line, and a program `BOOT.TXT` starts is the
   console's, so the engine may change `DB/` in place if `KEYS.TXT` has `own:DB` on some line. Shown so far only for the
   built-in `pages`. Shown for `DB.ELF` before anything else is said of it.
4. **Randomness answered** (3a): the call, held to the generator's state. **Done** in QEMU (docs/random-call.md:
   operation 37, `RANDOM.ELF` in `./loaded.sh`); it waits on alpibrusl/cancho#985 for CI's compiler.
5. **Operations 35 and 36** (3a): `peer`, from the connection's entry of `tcp`; `nonblocking`, a mark on the handle, after
   which `take`, `conn_read` and `conn_write` answer -11 for it where they would wait. **Done** (`src/knet.cho`; the mark is
   the sixth word of the handle, free for a connection and a listener). Shown by `AGAIN.ELF` (tests/loaded/again.cho), the
   echo in the engine's shape, in `./listen.sh`: alone, its first client is answered; then twenty at once; and it names the
   other end of all 21 (`10.0.0.1`, QEMU's side, and each client's own port). With `take` still making a marked listener
   wait, its first client is never answered and none of the twenty is: the test fails, as it should.

### 3c. In how it is built (cancho-db is read-only from here)

The engine's row today is:

```
args clock conn_accept conn_read conn_write dir_read err_write file_read file_write fs_read "" fs_write "" heap net_in "" poll
```

`approve` refuses it, rightly: `net_in ""` is every port, and `fs_write ""` is the whole card. The row the board should see
is:

```
args clock conn_accept conn_read conn_write dir_read err_write file_read file_write fs_write "DB" heap net_in "5432" poll
```

Two bounded labels (the kernel holds four). Getting there needs the engine's capabilities narrowed before the engine is
given them: `narrow(fs, "DB")` and `narrow(net, "5432")` (cancho `docs/net-bounds.md`: a program that only listens may
narrow its one `Net`). Two ways; the owner chose A (2026-12-06, cancho-db#155):

- **A (proposed). In cancho-db**: its `main` becomes a thin one that splits the world, narrows, and calls a `pub fn run`
  that takes the narrowed capabilities and the seed. The board's build and cancho-db's own CI then build the same
  server; the seven `Fs("")` and ten `Net("")` in its signatures take the bound as a parameter. A change in cancho-db,
  asked there as an issue.
- **B. Here**: `programs/db.cho`, a `main` of our own that does the narrowing and the seeding (from the new call) and
  calls the engine. Nothing changes in cancho-db, but this file repeats the engine's `main` (its arguments, its tables, the TLS
  identity), and drifts from it.

A is proposed because a narrowed engine is worth having on every machine, not only this one, and B copies code.

## 4. What it costs, to be measured (not yet)

- **Memory.** The engine takes its tables from `places=N` (16 without it). Whether 16 places fit in 48 MB, with the TLS
  engine, is measured first in QEMU (`programs` says what is used), and the default written here.
- **Writes.** Every write to an own file is on the card before the call answers (docs/own-files.md). A commit is several
  such writes. Commits a second, measured on the Pi 4 against the same engine on the Pi 5 (Linux), and said.
- **Its turns.** A program file is taken back at every tick; the shell and SSH answer between. The bound measured for
  `serve` (docs/programs.md 14) measured again with the engine busy.

## 5. Security, as it is on the board

- **Clients come over TLS.** The engine takes connections from other machines only through TLS with a root key
  (`proxy/engine.cho`, header: "through TLS only"). On the board every client is another machine, so `tls=DB/TLS` and a
  root file are not optional here; that is why randomness is in 3a.
- **A login by challenge**: the key never crosses the wire (cancho-db `docs/m3-engine.md` 6de).
- **The certificate and key** (`DB/TLS/chain.pem`, `key.pem`) are put on the card by an owner. Who else may read them is
  what the keys' `read:` grants say, as for any file; no agent's line should name `DB`. Checked in slice 5.
- **An agent starts the engine** only with a key whose line has `listen:5432` and `own:DB`, and the row is still the
  ceiling. Approving it is a person's (docs/lending.md: an agent may hold `answer:approve:` for named programs).

## 6. Slices, each with what shows it

1. **A program file that listens** (here, no compiler change: `tcp_listen` and the poller are lent already). `LISTEN.ELF`
   with `net_in "7000"`, approved. *Shows:* in QEMU `virt`, twenty `nc` at once each given back its bytes; `end` resets
   them; a file with no `net_in` is answered -13 at `listener`. *Judged by:* Linux's `nc` and TCP, `./approve.sh`.
   **Shown** (`./listen.sh`, tests/listen.py, CI): twenty connections of the host's TCP at once, each given back its 1 KiB
   (34 to 441 ms for all twenty, four runs, both backends); `end` closes all twenty; `BARE.ELF`, the same code with no row, is answered
   -13 and says "not granted". Found: `LISTEN.ELF 7001` never reaches the kernel. The program holds `Ports("7000")`, and
   the compiler's own bound stops it with a trap before `listener` is asked; nothing answers on 7001.
2. **The connection labels in the row** (here). *Shows:* `approve` of the engine's narrowed row gives its words; a row
   with `conn_read` and no `net_in` or `net_out` is refused, and says why. **Shown** for LISTEN's row (the same four
   labels the engine's has): `approve` shows "wants: to answer on port 7000", and the yes lends `listen:7000`. The row
   less its port is refused with "uses connections but names no port it answers on" (`manifest.read`'s -5;
   tests/manifest_test.cho). The engine's own row waits for slice 4.
3. **The three calls lent, and randomness** (cancho; then here, operations 35 and 36). *Shows:* the engine built
   `--program` with no error; `RANDOM.ELF` draws twice, differently, and is refused before `net eth` starts the
   generator.
4. **The narrowed engine** (cancho-db, A; or here, B). *Shows:* `cancho authority` gives the row of section 3c.
5. **`DB.ELF` in QEMU `virt`.** Put, approved, started over SSH with `places=4`. *Shows:* cancho-db's own wire tests
   (`tests/engine_wire.py`, `engine_drivers.py`) run from the host against the board's address and pass as they do
   against the host's engine; the log the board wrote is accepted by cancho-db's three verifiers; `end`, then `start`
   again, and the rows are there. *Judged by:* PostgreSQL's clients (psql, psycopg 3), cancho-db's verifiers.
6. **`DB.ELF` on the Pi 4.** The same, over Ethernet. Then `restart`: the `BOOT.TXT` line starts it again and a client
   reconnects. A power cut mid-commit (the board's power taken by hand, the owner at the board) and the page file still
   accepted by the verifiers. *Judged by:* the same, and fsck of the card in the Pi 5.

## 7. What this is not

- **Not in the image.** No line of build.sh names cancho-db; its sources are never on the board.
- **Not a service manager.** One line of `BOOT.TXT` starts it; nothing restarts it if it fails. `programs` and the
  record say that it ended, and why.
- **Not several processes.** One program, one stack, no threads; cancho-db's engine needs no more (docs/programs.md 10).
- **Not reachable from beyond the network it is on.** No address translation, no port opened elsewhere.

## 8. The other siblings, by the same path

Found the same way (the sources and the `std` modules they import; none was built for the board):

| sibling | needs, beyond section 3 |
|---|---|
| cancho-web | nothing of its own: a library. A program that serves with it needs what slice 1 shows |
| cancho-gateway | `tcp_connect_start` (a connection out begun without waiting), and signals: `SIGHUP` reloads its certificates, `SIGTERM` stops it. On the board those would be words (`end`, and a reload), not signals |
| cancho-hooks | the same as the gateway, file modes (`dir_mode`, `dir_own_mode`), randomness read from `/dev/urandom` in four places, and a PostgreSQL to keep its state in: on the board, `DB.ELF` |

So cancho-db first, cancho-web with it, then the gateway, and cancho-hooks last, since it needs the engine running.
