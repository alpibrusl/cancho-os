# TLS with no system under it

> **Status: a spike, then a first slice designed** (task #56 of the epic, #60). Sections up to "The probe" are the
> spike as it was written (cancho at `f1fa983b`, the kernel 0.0.48, `83bc06e`): cancho's TLS client built for the bare
> target and run against OpenSSL's server on a Mac. Where something it said has since changed, the place says so.
> "The first slice" below is the design of the first program that makes a TLS connection from the board, written
> before its code; what building and measuring it found is added there, each figure saying how it was got.

## What was asked

cancho has TLS: `packages/tls` and `packages/x509` of the compiler's repository, over `std`'s X25519, P-256,
RSA, SHA-2, ChaCha20 and AES. It runs on Linux and macOS. Nobody knew what it costs where there is no system:
what it asks a system for, how large it is, how much memory and time a handshake takes, and what it does about
certificates on a board whose date is believed and not proved ([`clock.md`](clock.md)).

## What was found, in short

1. **The engine asks a system for nothing.** A connection is two slices the caller owns. Bytes from the network
   are given to it (`feed`) and bytes for the network taken from it (`take`). The random bytes, the date and the
   roots are arguments. Of the 1,039 functions of `packages/tls` and `packages/x509`, 1,029 have an empty row
   and ten have `heap`: the ones that open and close an engine of many connections. It is the shape `inet`,
   `fat` and cancho-ssh already have here.
2. **It did not build for the bare target then, for one reason** (cancho#969 has answered it since: see "The order
   of work"). `std.crypto` and `std.gcm` ask the processor
   whether it has SHA and AES instructions (`hw_sha256()`, `hw_aes_gcm()`), and those two builtins and the seven
   behind them are refused on the bare target. 21 places in three files. cancho-ssh met the same refusal and
   carries its own copy of SHA-256 for it. With those 21 places answered "no", the whole client builds, and the
   object asks for nothing but the two ends of the heap.
3. **It is not small and not slow.** About 312 KB of code and 111 KB of constants as an object of its own;
   338 KB more in the kernel's image, which already has half of the arithmetic for SSH. About 1.3 MB of memory
   for one connection. A connection is 5.3 to 5.7 million instructions: a few milliseconds of a Pi 4.
4. **The certificate checks are there and OpenSSL's server shows them**: a certificate that has ended, one for
   another name and one signed by nobody known are each refused, with a word for why. With no roots, nothing
   is trusted. With no date, every certificate is "not yet valid": refused, but by arithmetic and not by a rule.
5. **Two things nobody has listed** stand between this and a handshake on the board: the builtins of point 2
   (the compiler's), and a source of random bytes, which the language does not have as a builtin at all.

## What the client reaches

The probe is `tests/tls/bare.cho`: a store of roots loaded, a handshake started, bytes fed, a request sent, an
answer received, the end. Every call one connection makes, with nobody at the other end.

Built for the Mac to LLVM text and followed from `main` (`tests/tls/reach.py`, the method of cancho
`docs/bare-system.md` section 2), this is all of the runtime it reaches:

| what | the runtime's functions | on the bare target |
|---|---|---|
| regions and the heap | `cancho_region_take`, `_give`, `_init`, `_drop`, `cancho_arena_alloc`, `malloc`, `calloc`, `free`, `memmove` | there (cancho `docs/freestanding.md` section 8) |
| the trap | `cancho_trap` | there |
| does the processor have SHA-256 instructions | `cancho_hw_sha256` (asks macOS, `sysctlbyname`) | **refused** |
| SHA-256 by those instructions | `cancho_sha256_blocks`, `cancho_sha256_block_words` | **refused** |
| does it have AES and carry-less multiply | `cancho_hw_aes_gcm` | **refused** |
| AES-GCM by those instructions | `cancho_aes_ctr32`, `cancho_ghash_powers`, `cancho_gcm_tag`, `cancho_gcm_tag_diff` and what they call | **refused** |

No file, no clock, no socket, no argument, no stream. The compiler stops at the first refusal
(`std/crypto.cho:268`, `if hw_sha256() {`), so the list of all of them was made by reading: every call of the
nine builtins outside a comment.

| file | lines | what is there |
|---|---|---|
| `std/crypto.cho` | 268, 269, 284, 285 | SHA-256: the question, and the two builtins that hash by instruction |
| `std/gcm.cho` | 335, 434, 445, 494, 504, 577, 586 | AES-GCM: the question, seven times |
| `std/gcm.cho` | 340, 665, 666, 679, 683, 708, 709, 736, 740 | `ghash_powers`, `aes_ctr32`, `gcm_tag`, `gcm_tag_diff` |
| `packages/tls/server.cho` | 605 | the server choosing a suite (reached only through the engine of many connections) |

A call is refused if the function it is in is reached, whether or not the branch can be taken. So answering
"no" to the two questions is not enough by itself: the calls behind them must go too, or compile to something.

**Checked by doing it.** `tests/tls/soften.py` makes a copy of the library in which the two questions are
`false` and the seven other calls are taken out. It is the software path the library already has, alone. Built
from that copy with the compiler unchanged, the probe is an object for `aarch64-none-elf` whose only undefined
names are `__cancho_heap_start` and `__cancho_heap_end`. Linked into a copy of the kernel and called from its
`heap` command, it ran in QEMU as `virt`: the roots loaded, a key pair made, a ClientHello queued and fed back,
and the shell answered afterwards. That is the code running, not a handshake.

**What the compiler would have to change** (not done here; it is cancho's): on the bare target the two
questions are not a call into a system. Either they answer `false` there and the seven compile to a trap that
is never reached; or the instructions' support is written for the target and the question is answered by the
processor's own register (`id_aa64isar0_el1`, which the kernel may read: it is on `Cpu`'s list). The first is
a few lines and is all a Pi 4 can use. The second is what a Pi 5 would want. Either way `std.crypto.sha256`
builds, and cancho-ssh's copy of SHA-256 can go.

## What a lent system would have to answer

(As the spike found it. #49, #50 and #51 have answered every row since but the name looked up, which #51 answers
through the kernel's resolver; the hardware builtins are cancho#969. "The first slice" uses them.)

The host program, `tests/tls/client.cho`, is what a program on the board would be: it opens a connection, reads
the roots from a file, asks the date, draws random bytes, and carries bytes between the connection and the
engine. `cancho authority` gives its whole row: `args`, `clock`, `conn_read`, `conn_write`, `err_write`,
`fs_read("")`, `heap`, `io_write`, `net_out("")`. TLS adds no label to it: a program that speaks TLS to a host
has the row of a program that speaks to that host.

| what the program asks | the builtins | who plans it |
|---|---|---|
| a connection: open, read, write, close | `tcp_connect`, `conn_read`, `conn_write`, `conn_close` | #51, and these four are all the probe uses. A read that waits, a write that may take fewer bytes than it was given, and the end of the connection told apart from a failure. |
| the date | `clock_unix_ms` | #50. **Not said there:** what it answers when the board has not been told the date. It answers a whole number and nothing else. |
| how long something took | `clock_ms` | #50 |
| random bytes | **none** | #50 names "the source of random bytes", but the language has no such builtin and no effect for it. On a system a program reads `/dev/urandom` through its `Fs`, and so does the probe. **Nobody has listed this.** |
| the roots | `open_read`, `file_read`, `file_close` | lent today. (`fs_read`, which reads a whole file by its path and is what the probe uses, is not among what a lent system answers: a program for the board opens and reads.) |
| arguments, the two streams | `arg`, `write_bytes`, `write_err`, `flush_out` | lent today |
| memory | `box_slice`, regions | there. How much a program may have is #57. |
| more kinds of thing lent than three, and the row discharged at the block | | #49 |
| the hardware builtins on the bare target | the nine above | **nobody**: not #49, #50 or #51. It is the compiler's. |
| a name looked up | | #51 mentions it. The probe is given an address; the name is only what the certificate must say. |

Two more facts for those tasks:

- **Random bytes, how many.** One handshake takes 96 from its caller: 32 are the key of the exchange, 64 are
  public and must not be guessable. The kernel's pool holds 16 words, 64 bytes ([`random.md`](random.md)).
  So either the program is lent bytes as often as it asks and the pool refills between, or it is lent 32 once
  and stretches them itself, which `tls.seed` of the engine of many connections already does (ChaCha20, the key
  replaced after each block).
- **The loop of cancho's HTTP client** (`packages/http-client`, `examples/http_fetch_nb`) is written over the
  poller and connections that do not wait (read in its source, not built here). A fetch tool made from it asks
  for more than the four of #51. The probe's loop, which waits in `conn_read`, is about a hundred lines.

## Where TLS should run

In the program, not in the kernel.

- The engine holds no authority, so there is nothing of the kernel's to protect by keeping it there. A program
  lent a connection to one host can already send that host anything; that it encrypts first changes nothing the
  kernel decides.
- The kernel then never reads a certificate. Parsing what a stranger sends is the part most likely to be wrong,
  and a trap in the kernel is the board starting again.
- The grant stays what #51 says: `net:host:port`, checked before a packet leaves. What TLS adds is **which
  roots speak for that host**, and that is a file the grant names: `read:` on one directory of the card, with
  the roots in it. There is no store every program trusts. A program not granted the file trusts nobody, and
  the engine then refuses every server (`x509-unknown-issuer`, measured).
- What it costs: the record's line for a connection can say who, where to and how many bytes. It cannot say
  "and the certificate was checked", because the kernel did not check it. The program says so in its own answer.
  If that must be the kernel's word one day, the engine can be called from `ksys` instead: it is the same
  module either way.

## Certificates and the date

What the client checks, read in cancho `docs/x509-verify.md` and seen against OpenSSL's server (below): a path
from the server's certificate to a root of the store, every signature on it, that the name asked for is one the
certificate carries, and for every certificate of the path, the root too, that `notBefore <= now <= notAfter`
in whole seconds. `now` is an argument. It does not check whether a certificate was revoked, and says so.

What follows from a date that is believed ([`clock.md`](clock.md)): whoever can answer for the time server's
address can tell the board any date after 2023 that is not before the record's last line.

- A date told **too late** ends every certificate. Nothing is connected to. That is a refusal, not a breach.
- A date told **too early** makes a certificate that has ended good again. To use that, someone must also hold
  the key of such a certificate for the name, and stand between the board and the server. It is the same place
  on the network that answering for the time server needs. So on a board told the date by its neighbour, an
  ended certificate is only as dead as that neighbour is honest.
- The date not going back before the record's last line (0.0.47) is the one bound that does not depend on the
  neighbour. A fresh card has none.

So, proposed:

1. **With the date not known, nothing whose trust rests on dates is connected to**, and the program is told so
   by a rule (`tls.no-date`) before a packet leaves, as a grant with `until:` grants nothing then. Today's engine
   already refuses, but for the wrong reason: given 1 January 1970 it says `x509-not-yet-valid` (measured), and
   it says that after the connection is open and the server has answered.
2. **A connection made with a believed date claims that and no more.** The program's answer, and the record's
   line if the kernel is told, say "the chain held at the date the board believes", with where the date came
   from. Never "verified" alone.
3. **For a machine the owner knows, name its key and not its date.** A certificate named in the grant by its
   hash needs no date and no root, as an SSH key in `KEYS.TXT` needs none. This is what a board talking to a
   model on the next machine wants. cancho's client had exactly this before it had chains (cancho
   `docs/tls-core.md` section 5) and does not have it now: it is a change there, and until it exists such a
   server is reached with a root of the owner's own and rule 1.
4. **`clock_unix_ms`, lent with no date, answers 0**, and a program reads 0 as "not told". There is no pretend
   date (#50), and a whole number has no other way to say it.

## What it is not

- **Not a handshake on the board, or in QEMU.** The client ran on a Mac. In QEMU the bare build was called
  once with nobody at the other end.
- **Not a change to the compiler.** The bare build was got by changing a copy of the library, to find out
  whether anything else was in the way. Nothing else was.
- **Not reviewed.** cancho's TLS says of itself that it has had no independent review (cancho
  `docs/tls-pure.md`). Building it for another target does not change that.
- **Not a server.** A program that listens is #54. The engine of many connections (`tls.open`) holds the server
  too and is 88 KB larger; a client wants `tls_client` alone.
- **Not revocation**, and not a list of the world's roots on the card.
- **Not constant time by measurement.** The software AES is the bitsliced one and the library says which of its
  code is meant to be constant-time; nothing here tried it on an A72.

## Measured

On a Mac (Apple M4 Max, macOS 26.2), 2026-11-27. The other end is `openssl s_server` of OpenSSL 4.1.0 on the
same machine. `tests/tls/measure.sh` does all of it again but the rows marked (a), which need a tool that is
not kept here.

| what | result | how |
|---|---|---|
| the library as it is, for the bare target | refused at `std/crypto.cho:268` | `cancho build tests/tls/bare.cho ... --std --target aarch64-none-elf --emit obj` |
| the same with the 21 places answered "no" | builds; undefined: `__cancho_heap_start`, `__cancho_heap_end` | `soften.py`, the same command, `llvm-nm -u` |
| code the client adds, as an object | 311,924 bytes of code and 111,312 of constants (317,524 and 111,664 against 5,600 and 352 for `none.cho`) | `llvm-size -A` of the two objects, the `.text` and `.rodata` sections added up |
| the same for the engine of many connections, server included | 399,824 and 111,888 | the same, a probe over `tls.open` |
| what the kernel's image gains | 337,920 bytes: `kernel8.img` 779,600 without, 1,117,520 with | (a) a copy of this repository with the probe as a module called from `heap`, `./build.sh` |
| that kernel in QEMU as `virt` | boots; `heap` runs the probe and answers as before | (a) `MACHINE=virt ./test.sh about heap mem` |
| a handshake, `GET /hello.txt`, 72 bytes back | done; TLS 1.3, X25519, ECDSA P-256, AES-256-GCM (OpenSSL's choice) | `client 127.0.0.1 44331 board.test ca.pem 0 1 /hello.txt` |
| the same with the server offering ChaCha20-Poly1305 only, and with TLS 1.2 only | done | ports 44336 (`-ciphersuites TLS_CHACHA20_POLY1305_SHA256`) and 44337 (`-tls1_2`) |
| a file of 1 MiB | the same 1,048,621 bytes `curl` gets | `cmp` with `curl -i --http1.0` |
| a certificate that ended in 2021 | `refused x509-expired` | port 44332 |
| one for `elsewhere.test`, asked as `board.test` | `refused x509-name-mismatch` | port 44333 |
| one signed by a root the client was not given | `refused x509-unknown-issuer` | port 44334 |
| a good one, the file of roots empty | `refused x509-unknown-issuer` | `/dev/null` as the roots |
| a good one, the date given as 1 (1970), and as a day in 2020 | `refused x509-not-yet-valid` both | the fifth argument |
| instructions for one connection, software only | 5.70 million with AES-256-GCM, 5.34 million with ChaCha20-Poly1305 | macOS's `/usr/bin/time -l`, "instructions retired", 50 connections less a run of none, divided by 50 |
| the same with the processor's instructions | 5.23 million | the same, the library as it is |
| instructions to receive 1 MiB, software only | 342.5 million with AES-256-GCM, 105.3 million with ChaCha20-Poly1305 | 50 fetches of the file less 50 of the small one, divided by 50 |
| time for one connection, both ends on the Mac | 0.5 ms (500 in 0.25 to 0.26 s, software or not); the handshakes alone add up to 0.35 to 0.40 ms each | `time`; the probe's own clock, in whole milliseconds, summed |
| OpenSSL's client against the same server | 0.49 ms a connection (8,198 in 4 s) | `openssl s_time -new -time 3` |
| memory asked for at once, one connection | 1,760,990 bytes, the same after 1 MiB received and after 20 connections | (a) a counting `malloc` inserted into the program on the Mac |
| of which the connection's two slices | 81,960 and 187,703 bytes | the same; they are `tls_client.ints_len()` words and `bytes_len()` bytes |
| of which regions | 14 chunks of 64 KiB at the most at once, 917,504 bytes | the same: a chunk is asked for only when none is free, so the count is the most open at once |
| of which the probe's own rooms | 565,504 bytes: two of 256 KiB for the roots' file and store, 41,216 for bytes in and out | its source |
| the Mac's own file of roots, for scale | 128 certificates, 333,483 bytes of text | `/etc/ssl/cert.pem`; cancho's docs give 138,350 bytes for such a store once loaded |

## Estimated

None of this was measured. Each line says what it rests on.

- **Memory on the bare target, one connection: about 1.3 MB**, and the roots. The bare heap hands out blocks of
  32 bytes times a power of two with 16 bytes of header, so the two slices become 131,072 and 262,144; the 14
  region chunks are taken as they are. 1,310,720 bytes. A store for one root of the owner's own is a few
  kilobytes; the world's roots are 262,144 more as a block. The kernel's heap is 16 MB today
  ([`tools.md`](tools.md)), shared; a program's own block is #57.
- **A connection on a Pi 4: 2 to 6 ms of the processor.** 5.3 to 5.7 million instructions, measured, on a
  Cortex-A72 at 1.5 GHz retiring between 0.7 and 2 of them a cycle. That range is an assumption, not a figure
  for this code: it is long multiplications and checked arithmetic, and nobody has run it on the board. The
  Mac retires 4.6 a cycle on it (1.24 million cycles a connection).
- **Receiving on a Pi 4: 4 to 9 MiB a second with AES-256-GCM, 14 to 28 with ChaCha20-Poly1305**, by the same
  arithmetic with 1 to 2 instructions a cycle. Three times apart either way: a board without AES instructions
  should ask for ChaCha20 first. OpenSSL's server, left to choose, chose AES.
- **The Pi 4 has no AES or SHA instructions.** That is what is said of its processor (BCM2711) everywhere; it
  was not read from the board. `cpu_read(cpu, "id_aa64isar0_el1")` would say. The Pi 5's processor has them.
- **The time a handshake takes on the board will be the network's, not the arithmetic's**: two trips to the
  server and back, through a kernel that looks at its card when it wakes. Not estimated.

## Not measured, and it matters

- **The stack.** The verification of a chain is the deepest thing here and has never run on the bare target.
  The kernel's stack is 508 KiB. The first handshake in QEMU should be watched for it.
- **A chain with an RSA root, or a long one.** The test chain is one P-256 root and one certificate. RSA up to
  4,096 bits and P-384 are in the client and were not timed.
- **Resumption, a client's own certificate, ALPN.** In the client, not tried.
- **Anything on the Raspberry Pi.**

## The order of work for #56

As the spike wrote it, then what happened to each step (2026-12-02).

1. **In cancho: the bare target builds `std.crypto` and `std.gcm`.** **Done by cancho#969** (`hw_sha256()` and
   `hw_aes_gcm()` are the constant false on `aarch64-none-elf`, and the seven instruction builtins behind them build
   and trap if reached). `packages/tls` and `packages/x509` now build for the bare target with `--std` and the library
   as it is: no changed copy is carried anywhere.
2. **A handshake replayed in the kernel, with no network.** **Not done, and passed over**: it was the way to a first
   handshake while #49 to #51 did not exist. They do now, so the first handshake is a real one (step 4). A replay is
   still the way to the board's first true figures without a server beside it, and stays possible: the engine is the
   same module.
3. **With #50: real random bytes and the real date.** **#50 is done** (docs/clock.md, docs/random.md): a program reads
   `/dev/urandom` through its `Fs` (a handle seeded from the board's pool, docs/random.md), and `clock_unix_ms`
   answers 0 when the board has not been told the date (rule 4, as built). Rule 1 is this slice's.
4. **With #51: `openssl s_server` on another machine**, in QEMU as `virt` and on the board, the roots a file under a
   directory the key is granted. **This slice** ("The first slice", below), in QEMU only: there is no board on the
   link for it now.
5. **Afterwards, each its own change:** a server named by its certificate's hash (in cancho's client); ChaCha20 asked
   for first where there are no AES instructions; the connection's 270 KB made smaller for a client that makes one
   connection at a time (most of the 82 KB of words is the work area of one curve); a model reached over TLS by the
   agent's loop (docs/agent.md, decision 2), which is an owner's decision first (below).

## The first slice: `fetch https://`

Written before the code, after reading `src/programs.cho` (`fetch`), `src/agentprog.cho`, `src/ksys.cho` (`dial`,
`receive`, `send`, `may`, `/dev/urandom`), `src/run.cho` and, in cancho at #969, `packages/tls/client.cho` and
`packages/x509/verify.cho`.

### What it is

The smallest thing that makes a TLS connection from the board and that the next step can take as it is:

- **`src/tlsconn.cho`, a module of the kernel's image with no word of the kernel in it** (no `Mmio`, no `k`; it
  imports only the engine. Written first as importing `clock` too, which is pure; built, it writes the date itself, so
  that `programs.cho`, which imports it, still imports nothing of the kernel). It carries bytes between cancho's engine (`tls_client`) and a
  `Conn` the kernel lends, and is given the date, the random bytes and the roots by its caller. Four functions are
  the whole of a connection: `handshake`, `send_all`, `receive`, `finish`; and `roots` loads a file of roots into a
  store. Their rows are `conn_read` and `conn_write` and nothing else (`roots`: `fs_read("")`, `file_read`). The
  state is the caller's, as `inet`'s and the engine's are: the engine's two slices, a buffer for the wire and four
  words. This is what an agent asking a model over TLS would call: `agentprog`'s exchange is a request written and an
  answer read, and these are the same two things sealed.
- **`fetch` gains `https://`**, rather than a new program: `fetch https://<host>[:<port>][/<path>] --roots <file>`
  (port 443 if not said). The plain form is unchanged. A new program would be a new number, and the tools begin at
  `first_tool()` (10) with numbers other documents and tests name; `fetch` is already the program that gets a page.
  Its row grows by what TLS needs from a system and nothing else: `heap` (the engine's memory), `clock` (the date),
  `fs_read("")` and `file_read` (the roots, `/dev/urandom`) and `err_write` (the claim, below). None of those is a
  label the block does not already discharge: `docs/authority.txt` is not expected to change.
- **The library is cancho's, taken as the compiler's files are.** build.sh adds the ten files the client needs
  (`packages/tls`: record, message, slot, cident, client12, client; `packages/x509`: verify, names, x509, key) from
  `COMPILER` (the checkout of cancho the compiler is built from: `../cancho`, or CI's clone of `CANCHO_REF`), and a
  board's tree names them `CC/TLS/` and `CC/X509/` (docs/build.md). Nothing is copied into this repository and no pin
  is added: CI builds cancho's `main`, which must have #969 for this to build.

### The order things are refused in

Each before the next, and each with its rule on the program's error stream (a line `refused: <rule> <what>`) and
status 1:

1. `fetch` with words it does not take: the usage, status 2.
2. **`tls.no-date`**: `clock_unix_ms` answered 0 (rule 4: the board has not been told the date). **Before a packet
   leaves** (rule 1): every certificate is good only between two dates, so with no date nothing that rests on one is
   connected to. The engine would refuse too, given 0, but as `x509-not-yet-valid`, after the connection was opened
   and the server had answered (measured in the spike).
3. **`tls.no-roots`**: the file `--roots` names cannot be read, or holds no certificate, or is larger than 256 KB.
   Read through the program's `Fs`, so with the authority of the key it runs under: an agent's key reads only what its
   `read:` grants cover (`ksys.may`), and a refused read is a `refused-read` line of the record (docs/refused.md).
   There is no store every program trusts, and no default file: with no roots nobody is trusted, so nothing is
   connected to. Also before a packet leaves.
4. **`tls.no-random`**: `/dev/urandom` gave fewer than the 96 bytes a handshake takes (no generator, or the pool used
   up: docs/random.md). A program is never given bytes that look random and are not, so this is a refusal and not a
   weaker key.
5. **`net.not-granted`**: the kernel's own, at `tcp_connect`, as for any program (docs/network-out.md).
6. **The engine's**, after the connection is open: `tls.` and the engine's word, among them `tls.x509-expired`,
   `tls.x509-name-mismatch`, `tls.x509-unknown-issuer`, `tls.x509-not-yet-valid`. The connection is closed; the
   record's `net` line for it is written as for any connection.

### What a connection claims (rule 2)

When the chain held, one line on the error stream, before the first byte of the answer:

```
tls: 10.0.0.1 showed a chain to a root of ROOTS/CA.PEM that held at 2026-12-02 22:51:04 UTC, the date the board believes; handshake 47 ms
```

Which file's roots, and at which date, and that the date is believed. Never "verified" alone. What the line cannot
say is where the date came from: the address `net time` asked is the kernel's (`time` at the console says it) and is
not lent to a program. The record's line for the connection is the kernel's and says who, where and how many bytes; it
cannot say the chain held, because the kernel did not check it ("Where TLS should run").

### The host and its name

The host of the URL is both what is dialled and the name the certificate must carry. An address (`10.0.0.1`) is
matched against the certificate's `iPAddress` names, a name against its `dNSName`s, and a name is looked up by the
kernel's resolver as `tcp_connect` does for any program. The tests use an address: QEMU's network has no name for a
server on the host.

### Memory

Inside the program's own block (64 MB, docs/blocks.md), never the kernel's heap: the file of roots and the store
(256 KB each, the file's given back once loaded), the engine's two slices (`ints_len()` words and `bytes_len()` bytes:
81,960 and 187,703 bytes in the spike), 24,832 bytes of wire and 4 KB for the answer, and the engine's regions (917,504
bytes at most on the Mac, the spike). About 1.5 MB at the most, a fortieth of the block. The stack is the block's
quarter (16 MB); the spike's worry, the verification of a chain on the bare target's stack, is answered by running it.

### How it is shown

`./tls.sh <image> <owner key> <agent key> [port]`, in QEMU's `virt`, in CI on both backends:

- **Another implementation makes the certificates and serves them**: `tests/tls/pki.py` (Python's `cryptography`)
  makes a root, a second root nobody is given, and four servers' certificates; OpenSSL's `s_server -WWW` serves them
  on the host. The roots file is put on the card with mtools.
- **A page whose bytes are what curl gets**: `curl --cacert` asks the same server for the same files, and the bytes
  after the claim line must be curl's (the shell writes each line's end as `\r\n`, so curl's are compared made the
  same way). A small page and one of 23 KB, which is many records.
- **The three refusals**, each from a server set up for it: a certificate that ended in 2021, one for another name,
  one signed by the root nobody was given.
- **Before a packet leaves**: with the date not known, and again with a file of roots that is not there, a server
  that would have answered is asked: QEMU's `filter-dump` keeps every frame the board sent, and no connection may have
  been asked of those two ports; nor may the record have a line for them. The way `./netout.sh` judges
  `net.not-granted`.
- **An agent's key** granted `net:` to the good server and `read:ROOTS`: the page with `ROOTS/CA.PEM`; `tls.no-roots`
  with the same root under `OTHER/`, which it may not read, and a `refused-read` line for it; `net.not-granted` for a
  port it is not granted.
- **Each check able to fail**: a planted mistake for each, in this repository's code and in a copy of cancho's
  `x509`, and which check caught it, written below once run.

### Built (0.0.77), in QEMU

What building and running it found. Everything here is QEMU's `virt` machine on a Linux container (an
x86-64 machine of four cores, QEMU 8.2.2, OpenSSL 3.0.13), with cancho at #969 (`2ed2f43` of its `bare-hw` branch).
**Nothing here was seen on a board**: there was none on the link.

- `src/tlsconn.cho` (602 lines), `fetch`'s first lines (`programs.cho`), the call in `run.cho`, ten files more in
  build.sh's list (and `build/tls.files`, which `authority.sh` reads). `./authority.sh`: **as recorded**, on both backends;
  `docs/authority.txt` did not change, as expected (the block discharges every label `fetch` gained).
- `./tls.sh`, seventeen checks, **all hold on both backends**; `fsck.fat -n` finds nothing wrong with the volume, and
  `tests/checklog.py` holds the record's chain. `./netout.sh` (plain `fetch`) passes as before on both.
- **The board's own build** (docs/build.md) takes the ten files too: `board/tree.sh` made 216 files (6.6 MB, 205 before),
  and `--memory 1G build @BUILD.ARG` in QEMU wrote the same 5,194,688 bytes the host's compiler writes from the same
  tree, in 12.5 minutes on this machine (CI's step allows 25).
- The first run made a handshake, fetched the page and refused the three certificates as the spike's Mac did, with no
  change to the engine and none to the kernel's TCP.

**Each check can fail.** A mistake was planted, the kernel built and `./tls.sh` run, once for each (the mistakes in
cancho's `x509` were made in a copy of it, given to build.sh as `COMPILER`):

| the mistake | the checks that failed |
|---|---|
| rule 1 taken out (`now <= 0` made `now < 0`) | `nodate` (the engine said `tls.x509-not-yet-valid`, after connecting), the capture (a connection asked of the no-date port), the record (a line for it) |
| no roots taken as an empty store | `noroots` and `agent-other` (`tls.x509-unknown-issuer` instead), the capture, the record |
| the date given to the engine 400 days late | `hello` and `page` (claim and bytes), `agent`; `othername` and `unknown` too, which then said `x509-expired` first |
| one byte of each piece of the answer lost | `hello`, `page`, `agent` |
| the claim line not said | `hello` and `page` (the claim) |
| `may` saying yes to every read (the kernel's grants not asked) | `agent-other` (the agent read the roots it is not granted, and got the page), the record (no `refused-read`) |
| cancho's `x509`: the dates of a certificate not checked | `ended` |
| cancho's `x509`: the name not checked | `othername` |
| cancho's `x509`: a chain to nobody known taken | `unknown` |

A first version of the second mistake (the refusal skipped, the store's length left at minus one) made the program
trap where it sliced the store. The trap ended the program (`programs.trap`), and the board went on answering: the
block (docs/programs.md, slice 2) doing what it is for, seen by accident.

**Measured** (the image by `ls -l`; the rest by `./tls.sh`, the record and the program's own clock):

| what | native (the default) | LLVM |
|---|---|---|
| `kernel8.img` at 0.0.73 (`f3ec419`), the same compiler | 4,789,072 bytes | 3,894,824 bytes |
| `kernel8.img` with this slice | 5,194,688 bytes (+405,616) | 4,239,728 bytes (+344,904) |
| a handshake as the board's clock counts it in QEMU, the first after boot | 45 to 47 ms (6 runs) | 79 to 123 ms (6 runs) |
| the same, the second and third | 14 to 28 ms | 46 to 73 ms |

- The handshake's milliseconds are QEMU's, emulating the processor on another one, and include two trips through
  QEMU's network to OpenSSL and back. They say nothing of a Pi 4. Why the first is slower than the next was not
  found; that QEMU translates the engine's code the first time it runs is a guess. That the native backend's code is
  faster here than LLVM's is the opposite of the board's figures for other code (docs/ROADMAP.md, 0.0.62), and was not
  looked into.
- **Bytes on the wire**, from the record's line: a connection whose answer was 82 bytes (head and page) sent 411 bytes
  and got 1,419; one whose answer was 23,166 bytes, 410 and 24,525. A refused handshake sent 230 and got 768 (the server's flight, then the
  engine's alert).
- **Memory**: what `fetch https://` asks for itself is 524,288 bytes while the roots load (the file and the store),
  then 556,639 at once (the store, the engine's 81,960 and 187,703, the wire's 24,832: `tls_client.ints_len()` is
  10,245 words at #969, read by a program built on the host). The engine's regions were **not measured** on the bare
  target; the Mac's 917,504 at the most is the only figure. All of it is in the program's 64 MB block.
- **The stack**: the chain's verification ran on the block's quarter (16 MB) and nothing failed. How deep it went was
  not measured.

**Found on the way:**

- **A program's output is not passed on byte for byte.** The shell writes a program's line ends as `\r\n`, at the
  console and over SSH, so the page `fetch` prints is the server's bytes with `\r` added before each `\n`, and an HTTP
  head's `\r\n` arrives as `\r\r\n`. `./netout.sh` took the `\r` out before comparing and never saw it; `./tls.sh`
  compares with curl's bytes made the same way, which is exact. A program that writes a file of a page it fetched
  (`write`, through a draft) is not affected. Whether a program's output should be passed through unchanged is not
  decided here.
- `conn_write` taking a segment's worth (docs/agent.md, section 9) needs nothing new: the engine's records are given
  to the connection until all of them are taken.

**Not shown**: a host given by name and looked up (the tests use an address, for want of a name for the host in QEMU's
network); TLS 1.2 and ChaCha20-Poly1305 from the board (both on the Mac, in the spike); a chain with an RSA root or an
intermediate (since tried from a host, below: "The real chain, tried"); a large answer (the page of 23 KB is the largest; the TCP inbox of 256 bytes makes a large one slow,
docs/network-out.md); a date told too early making an ended certificate good again (the reason for rule 2's wording);
and anything on the board.

### The second slice: a request that carries something (0.0.79, in QEMU)

The first slice asks and reads. A hosted model is asked with a body and with a key in a header (docs/agent.md, section
11), and `tests/tls/client.cho` showed from a host that the service answers such a request in HTTP/1.0, unchunked. This
is the least that lets the board make one, written before the code and corrected where building it changed it.

```
fetch https://<host>[:<port>][/<path>] --roots <file> [--post <file>] [--header-in]
```

- **`--post <file>`** makes the request a `POST` whose body is the file, read whole through the program's `Fs` (so
  under the key's grants) **before anything is connected to**: at most 65,535 bytes, `Content-Length` said. A file that
  is not there, may not be read or is larger is `fetch.no-body`.
- **`--header-in`** adds header lines to the request, taken from the program's input: `name: value`, printable ASCII, a
  line each, 2,048 bytes in all. Anything else is `fetch.header`, said before a connection is asked for and without
  one byte of the input said back.
- **Why input, and not a file or a word of the line.** A header may be a secret. A word of the line is in the record
  and in the kept line; a file of the card that is written over or removed stays in `OLD` (docs/sealed.md, section 3).
  Input over SSH goes from the session to memory to the connection, inside TLS, and is on the card at no time.
  `ssh board fetch ... --header-in < lines` is how it is given; at the console what is typed is not shown, only each
  line's end (`ksys.secret_input`, since 2026-12-10: it was echoed before).
- **What `fetch` does with it.** The lines go into the request and nowhere else: never the output, never the error
  stream. The buffer the request was built in is written over before the answer is read into it, and the program's
  copy when it ends.
- **What the kernel does with it** (for every program, not this one alone): a byte of a program's input is given
  once, and the kernel's copy of it in the staging memory is written over as it is given (`ksys.key`).
- **Only with `https://`.** The plain `fetch <host> <port>` gains neither word: a header that may be a secret is not
  sent in the clear.
- **Who.** As `fetch https://` already: the console and an owner's key anywhere, an agent's key where its `net:` grant
  says, a reader's key never. `run.takes_input` says the line reads input only when it has `--header-in`, so every
  other `fetch` over SSH is as before.

**Measured** (`./tls.sh`, eight checks more, 25 in all; QEMU's virt machine, cancho's own backend, on a Mac; CI runs
both backends). The server is `tests/tls/echo.py`, Python's `ssl`, which keeps each request as it came:

1. `fetch https://10.0.0.1:<port>/v1/messages --roots ROOTS/CA.PEM --post BODY.TXT --header-in`, two lines as input,
   one a secret made for the run: the server was sent `POST /v1/messages HTTP/1.0`, `Host`, `Connection: close`,
   `Content-Length: 5773`, the two lines and the 5,773 bytes of the file, and nothing else. The board said the claim
   and the server's answer.
2. With no `--header-in`: the request has those four lines and no other.
3. Input with a line that has no colon: `refused: fetch.header`, status 1, none of the input said back. A body that
   is not there, and one of 70,000 bytes: `fetch.no-body`. The capture has no connection asked for any of the three.
4. **The secret** is in the request the server got and in nothing else: not in what the board said over SSH or on
   its console, not in the record, not in the frames QEMU kept, not in one sector of the card's image.

**On the real Pi 4, against the service** (2026-12-03, one board, one session, 0.0.79 built with cancho's own backend,
started from the card; the board's Ethernet through a second machine as before). The body, a request of 249 bytes for
Anthropic's Messages API, was sent with `put`; the three header lines, the owner's key among them, were given as
input over SSH and were not on the card:

```
ssh board 'fetch https://api.anthropic.com/v1/messages --roots ROOTS.PEM --post MSG2.TXT --header-in' < the three lines
tls: api.anthropic.com showed a chain to a root of ROOTS.PEM that held at 2026-12-03 08:31:03 UTC, the date the board believes; handshake 85 ms
HTTP/1.1 200 OK
```

and the model's answer in the body, unchunked: "Hello, cancho-os owner. Your bare-metal Pi 4 has reached me." (66 tokens
asked, 104 answered). A first request with room for 64 tokens was answered 200 too, with no text: the model had used
them. The key is not in what the board answered either time. Not checked on the board: the card and the record were
not searched for the key there (searching would put it in a line); that is what the test in QEMU does.

**Not shown**: an answer that is chunked or compressed, which
`fetch` gives as it came; a header line folded or longer than fits; that the SSH engine's own buffers no longer hold
the input once it is read (they are not written over; only the kernel's staging copy and the program's are); a body larger than 65,535 bytes.

### The owner's decisions (2026-12-03)

These were left open by the slice and decided by the owner on 2026-12-03 (docs/agent.md, section 11). None is built yet.

1. **A hosted model's API key** is a file of the card kept as `HOSTKEY.BIN` is: put there with `put` by the owner,
   its name in `files.secret`, so the shell never shows, copies or changes it and every tool, the agent's `read_file`
   included, is refused it. Only the agent's program reads it, and sends it only in the request's header to the one
   machine its key's `net:` grant names. Not a file under a directory a key may read: the model's tools read files and
   send them to the model.
2. **No store of the world's roots.** A small file of the owner's: the two or three roots the model's machine chains
   to, read under the key's `read:` grant as today. A change of the service's authority makes the handshake fail
   (`tls.x509-unknown-issuer`), which is the failure wanted; the owner then changes the file.
3. **The record carries the claim**: the kernel is to be told it, so the connection's line in `LOG.TXT` says the chain
   held and to which root, not only the program's answer.
4. **Where the date came from** is left for later: it matters only once the board has more than one way of knowing it.
5. **A reader's key runs no `fetch https://`**: it reaches no host (docs/network-out.md), and that stays so.

Before any of these is built, the real chain of the model's machine is to be tried against this engine from the host:
RSA keys and intermediate certificates were not shown by this slice (above, "Not shown"), and a public chain has both.

### The real chain, tried (2026-12-03, from a host, not the board)

**The engine accepts the chain of `api.anthropic.com`**, under either root it leads to. Measured once, on a Mac, with
`tests/tls/client.cho` built for that machine from cancho at `c4499c7` (`packages/tls`, `packages/x509`) and this
repository at 0.0.78. The machine's HTTPS is not intercepted: OpenSSL's own `s_client` showed a public authority as the
issuer. Nothing here ran in QEMU or on a board, and no key of the service was used: the request was `GET /` with none.

What the server sent, as OpenSSL 4.1 read it (TLS 1.3, the handshake signed `ecdsa_secp256r1_sha256`):

| | subject | issuer | key | signed with |
|---|---|---|---|---|
| 0 | `CN=api.anthropic.com` (the one name) | Google Trust Services, `WE1` | P-256 | ECDSA, SHA-256 |
| 1 | `WE1` (a CA, path length 0) | `GTS Root R4` | P-256 | ECDSA, SHA-384 |
| 2 | `GTS Root R4`, signed by another authority | `GlobalSign Root CA` | P-384 | RSA, SHA-256 |

So two roots end it: `GTS Root R4` itself (P-384, in the system's store) after certificate 1, and `GlobalSign Root CA`
(RSA, 2,048 bits) after certificate 2. Each was taken from macOS's store of roots into a file of its own
(`security find-certificate -c "<name>" -p /System/Library/Keychains/SystemRootCertificates.keychain`).

```
cancho build tests/tls/client.cho <cancho>/packages/tls/{record,message,slot,cident,client12,client}.cho \
    <cancho>/packages/x509/{verify,names,x509,key}.cho --std -o client
client <address> 443 api.anthropic.com <roots.pem> <seconds> 1 /
```

| the roots file holds | name asked, date | the client said |
|---|---|---|
| `GTS Root R4` | `api.anthropic.com`, now | `handshakes 1 of 1`, then the server's `HTTP/1.1 403` (329 bytes) |
| `GlobalSign Root CA` | the same | `handshakes 1 of 1`, the same answer |
| both | the same, three times | `handshakes 3 of 3` |
| `ISRG Root X1` (a public root of another authority) | the same | `refused x509-unknown-issuer` |
| `GTS Root R4` | the same, a date in 2030 | `refused x509-expired` |
| `GlobalSign Root CA` | the same, the last days of 2027 | `refused x509-expired` |

The 403 is the service's answer to a request with no `Host` line (the client asks in HTTP/1.0); the question was the
handshake and the chain. The first row is an intermediate and a P-384 root, with SHA-384 in the chain. The second is
that and an RSA root checking an RSA signature over a P-384 certificate. Neither was shown before.

**A wrong name could not be shown on that machine.** It chooses its certificate by the name asked: for
`api.example.com` it sent another site's chain (the client said `refused x509-unknown-issuer`, which is true of it), and
for a name it does not have it ended the handshake (`refused tls-alert`). So the name was tried where a server gives its
own certificate whatever is asked, `www.google.com`'s, whose chain is RSA all the way (a 2,048-bit certificate and
intermediate, `GTS Root R1` of 4,096 bits signed by the same `GlobalSign Root CA`, the handshake signed
`rsa_pss_rsae_sha256`):

| the roots file holds | name asked | the client said |
|---|---|---|
| `GlobalSign Root CA` | `www.google.com` | `handshakes 1 of 1` (94,859 bytes answered) |
| `GlobalSign Root CA` | `wrong-name.example.org` | `refused x509-name-mismatch` |
| `ISRG Root X1` | `www.google.com` | `refused x509-unknown-issuer` |

What this does not show:

- **Nothing of the board**, in this test: that is the next section. The handshakes above took 6 to 26 ms on the Mac.
- **The chain is the service's to change.** The certificate of `api.anthropic.com` seen here ends on 2027-02-17 and the
  one that ties `GTS Root R4` to GlobalSign on 2028-01-28. A file of roots with `GTS Root R4` alone outlives both; one
  with `GlobalSign Root CA` alone does not outlive the second. Which roots go in the owner's file is the owner's.
- **A server that speaks only TLS 1.2 without the extended master secret** is refused before its chain is looked at
  (`refused tls-extended-master-secret`: `badssl.com`, tried for the wrong name first). Not this service's case.
- One run, one day, one address of the service, one network.

### The same, on the real Pi 4 (2026-12-03)

**The board accepts the chain too.** One Raspberry Pi 4, one session, kernel 0.0.78 built by cancho's own backend, sent
with `board/put.sh` and started from the card. Its Ethernet goes to a second machine that lends it an address and
passes its packets on. The date was set with `net time` from a public time server; the roots are the same files as
above, sent with `put` (their SHA-256 on the card compared with the host's). Every line was typed over SSH under the
owner's key; what is quoted is the board's own answer.

| line | the board said |
|---|---|
| `fetch https://api.anthropic.com/ --roots ROOTS.PEM` (`GTS Root R4`) | `tls: api.anthropic.com showed a chain to a root of ROOTS.PEM that held at 2026-12-03 08:17:12 UTC, the date the board believes; handshake 95 ms`, then the server's `HTTP/1.1 404` |
| the same, twice more | `handshake 67 ms`, `handshake 72 ms` |
| `... --roots RSAROOT.PEM` (`GlobalSign Root CA`) | the same line, `handshake 68 ms` |
| `... --roots OTHER.PEM` (`ISRG Root X1`) | `refused: tls.x509-unknown-issuer api.anthropic.com` |
| `... --roots NONE.PEM` (no such file) | `refused: tls.no-roots NONE.PEM: no such file can be read, and nobody else is trusted` |
| `fetch https://<the service's address>/ --roots ROOTS.PEM` | `refused: tls.tls-alert`: the service ends a handshake that names no host it has |
| `fetch https://www.google.com/ --roots RSAROOT.PEM` | the chain line, `handshake 89 ms`, `HTTP/1.0 200 OK` and 95 KB; then `fetch: tls.tls-peer-closed: the answer may be cut short`, and the command fails |

This is the first time each of these happened on a board: a handshake at all, a host **looked up by name** (the
kernel's resolver, the name server DHCP gave), a chain with an intermediate, a P-384 root, an RSA root, and an answer of
95 KB. The handshake's time is the board's own count and includes the network; the first is the slowest. The stack
held: nothing trapped, and the board answered `about` afterwards.

The last row is the engine doing what it should: that server ends the connection without TLS's own closing message,
so nothing says the page is whole, and `fetch` says so and fails. A program that needs such a server's answer must
judge its length some other way (HTTP's own), which `fetch` does not.

Not shown on the board: a request that carries anything (a `POST`, a key), which `fetch` cannot make; the record's
lines for these connections, which were not read; a date told wrong; more than this one session.

### The hybrid group (0.0.105 in QEMU; on the real Pi 4 on 2026-12-05)

cancho's client has the post-quantum hybrid group X25519MLKEM768 (cancho `docs/mlkem.md`, `docs/tls-parity.md`
section 7): ML-KEM-768 with X25519, so that a connection kept today is not opened by a later quantum computer that
breaks X25519 alone. The certificate's signature and the handshake's are as they were; nothing here is about those.

**What was found first.** When cancho's change was merged, this kernel's client did not send the group, and nothing
said so. `tlsconn.handshake` called `tls_client.start`, and the setting's default of "offer" is the default of
cancho's *engine* (`tls.Engine`), which this kernel does not use: `tls_client.start` is the ClientHello of before
the group, to the byte. It was found by the check below, written before the change: a server with no other group
answered `tls.tls-alert`.

**What was built.** One call: `tls_client.start_pq(..., 1)`, "offer". The ClientHello lists the hybrid first and
carries two shares, the hybrid's 1,216 bytes and X25519's 32; the server takes one. A server without ML-KEM is
answered as before. Since 0.0.117 a word turns it off or requires it, and the claim says which group was agreed
("Off, offer, require", below).

**How it is shown** (`./tls.sh`, two checks of its forty-five then, in QEMU's virt machine, counted in CI on both
backends).

- `tests/tls/hybrid.go` is Go's `crypto/tls` (1.24 or later) with X25519MLKEM768 as its only group. `fetch` gets
  its page: there was nothing else to agree on.
- The capture of every frame holds the board's ClientHello to that server with a 1,216-byte share of group 0x11EC,
  and the server's ServerHello with 1,120 bytes of the same group. The judge is the frames, not what the board said.
- The other forty-three checks pass unchanged, against OpenSSL's `s_server` and Python's `ssl`, which see the larger
  ClientHello (1,470 bytes: it no longer fits one TCP segment) and answer with X25519 where their OpenSSL has no
  ML-KEM.

**On the real Pi 4** (2026-12-05, one board, one session, 0.0.106 built by cancho's own backend, the same image that
had passed `./tls.sh` in QEMU first, sent over the console with `board/send.py` and run from memory). The board's
Ethernet goes to a second machine that passes its packets on to the home network, where a Mac ran the servers. The
roots were made as `tls.sh` makes them (`tests/tls/pki.py`, for the Mac's address) and written to `ROOTS/CA.PEM` with
`write --create --stdin` over SSH, its SHA-256 on the card the host's. The date was set with `net time` from a public
time server. Every line was typed over SSH under the owner's key.

- `tests/tls/hybrid.go` (Go 1.27.4), listening on the network (`hybrid.go <port> <cert> <key> 0.0.0.0`), with
  X25519MLKEM768 as its only group: `fetch https://<the Mac>:<port>/x --roots ROOTS/CA.PEM` printed the chain line and
  the server's page, `agreed on X25519MLKEM768, the only group this server has`, eleven times of eleven.
- The bytes of every connection, each way, were kept on the Mac by `tests/tls/relay.py`, between the board and the
  server (it passes the bytes on and writes them down; `tcpdump` needs a password on that Mac, which was not given
  during the run), and parsed as TLS records by `tests/tls/hellos.py`: all eleven ClientHellos list 0x11EC first and carry its
  1,216-byte share and X25519's 32 (the handshake message is 1,440 bytes: the URL was an address, so no server
  name), and all eleven ServerHellos answer with 1,120 bytes of 0x11EC. `tls.sh`'s two byte checks hold on the same
  bytes. The judge is those bytes and the page, not what the board printed.
- The handshake, as the board's clock counted it, ten fetches in a row: **78, 78, 79, 81, 82, 83, 84, 95, 137 and
  322 ms** (median 82). Against the same program held to X25519 (`hybrid.go ... 0.0.0.0 x25519`; the board's
  ClientHello the same, the server's share X25519's 32 bytes), ten in a row: **41, 42, 43, 43, 44, 48, 50, 65, 273
  and 273 ms** (median 46). So the hybrid cost about 35 ms a handshake here, on a path through a second machine
  and Wi-Fi; the slow ones of each set are that path, as far as can be told from ten.
- **A public host:** `fetch https://www.cloudflare.com/cdn-cgi/trace --roots ROOTS.PEM` (`GTS Root R4`, Google's own
  file to the byte), three times: the chain line (handshake 148, 150 and 136 ms), then Cloudflare's own report of
  the connection, `tls=TLSv1.3` and `kex=X25519MLKEM768`. Those frames were not captured (they leave through the
  second machine, not the Mac): there the judge is the server's word, not a capture.

**Not shown.** More than one board or one session (a second session, 2026-12-07, is below: "On the board"). A capture by
`tcpdump` of the frames on the board's own wire on this day: the bytes above are the TCP streams as the Mac received
them (one was made on 2026-12-07, below). A middlebox that mishandles a ClientHello
of two segments would fail every `fetch` that offers the group (`--pq off` is the way round it since 0.0.117, below).
QEMU's times were 47, 15, 15 and 16 ms before the group and 52, 18, 18 and 24 ms after (measured in QEMU, one run
each).

### Off, offer, require (0.0.117, in QEMU)

The two things the section above left unbuilt, built: a word to change what the client does about the hybrid, and a
way to see which group a connection agreed on.

- **`--pq off|offer|require`** on `fetch` and on `agent https://...` (among `--roots` and `--key-in`), `offer` when not
  said, any other word the usage (status 2, nothing connected to). `tlsconn.pq_of` reads it and `tlsconn.handshake`
  passes it to `tls_client.start_pq`: `off` is the ClientHello of before the group to the byte; `require` sends the
  hybrid's share alone and is refused `tls.tls-pq-required` by a server that answers without it. `require` still lists
  X25519 among the supported groups, so that such a server says so with a HelloRetryRequest the client can name,
  and not with an alert that says nothing (cancho `docs/mlkem.md`, section 7.4).
- **The group, in the claim.** `fetch`'s line on the error stream ends `handshake <n> ms, group X25519MLKEM768` (or
  `X25519`, `secp256r1`, `secp384r1`); the agent's `tls` line has `"group"`, and its text form the same words.
  `tlsconn.group_name` reads it from the engine's state once the handshake is done.
- **Not in the record.** LOG.TXT's line for a connection is the kernel's, and the kernel lends a connection and never
  sees inside it: TLS is the program's. Putting the group there would take a call by which the program tells the
  kernel, and the kernel would be writing down what a program said, not what it saw. Not built; the claim line is
  where the group is said.

**How it is shown** (`./tls.sh`, seven checks more, fifty-two in all, in QEMU's virt machine, counted in CI on both
backends). `tests/tls/hybrid.go` runs twice: on port+11 with the hybrid alone, and on port+12 with X25519 alone.

- `--pq off` to the hybrid's server is refused by TLS (there is no group in common), and in the frames its
  ClientHello names no 0x11EC at all and carries X25519's 32-byte share.
- `--pq require` to the same server gets its page, the claim names X25519MLKEM768, and its ClientHello has the
  hybrid's 1,216-byte share and no X25519 share.
- The default to the X25519 server gets that page and the claim names X25519; `--pq require` there is refused
  `tls.tls-pq-required`, and so is the agent's (`agent.tls-refused`, its detail that rule).
- `--pq maybe` is the usage, and the frames have no connection asked of its port.
- The claims of the other pages name the group they agreed on: X25519 where the server's OpenSSL has no ML-KEM
  (CI's), X25519MLKEM768 where it has (OpenSSL 3.5 or later).

**OpenSSL's own server with the hybrid, in CI.** The job `hybrids` runs `./tls.sh` on Ubuntu 26.04, whose OpenSSL is 3.5,
with `PQ_SERVERS=1`: the two pages its `s_server` serves must then name X25519MLKEM768 in the claim (the main job's
runner has OpenSSL 3.0 and either group is taken there). The kernel is the main job's, built natively.

**On the board** (the real Pi 4, 2026-12-07, one board, a second session; 0.0.117 as this branch built it with cancho's
own backend, after `./tls.sh` had passed in QEMU, sent with `board/send.py` over the console and run from memory). The
setup was the one above: the Mac's `hybrid.go`, on one port with X25519MLKEM768 alone and on another with X25519
alone, the test root at `ROOTS/CA.PEM`, the date from `net time`; and the public hosts against `ROOTS.PEM`, the card's
copy of GTS Root R4. Every line was typed over SSH under the owner's key.

| `fetch` to | `--pq` | what the board said |
|---|---|---|
| the hybrid's server | not said | the page, `group X25519MLKEM768` |
| the hybrid's server | `off` | `refused: tls.tls-alert` (no group in common) |
| the hybrid's server | `require` | the page, `group X25519MLKEM768` |
| the X25519 server | not said | the page, `group X25519` |
| the X25519 server | `require` | `refused: tls.tls-pq-required` |
| the X25519 server | `off` | the page, `group X25519` |
| `api.anthropic.com` | not said, and `require` | its 404 for `/`, `group X25519MLKEM768` |
| `www.cloudflare.com/cdn-cgi/trace` | `require` | its page, `group X25519MLKEM768` |

**The real model's machine, with the hybrid.** `agent https://api.anthropic.com/v1/messages --roots ROOTS.PEM --key-in
--pq require` with a key that is not one (the words `not-a-real-key` as its input: no real key was typed for this) had
the `tls` line `{"ms":147,"group":"X25519MLKEM768"}` and then the service's own `401 authentication_error`
(`agent.model-refused`): the request went over the hybrid to the machine that answers the model, and was refused
for its key. A question answered by the model over it is not shown here: that needs the owner's key.

Ten handshakes each, as the board's clock counted them (ms; the first `fetch` after the start took 1,351 ms and is not
among them):

| to | group | times | median |
|---|---|---|---|
| the hybrid's server, `--pq require` | X25519MLKEM768 | 82 72 77 83 84 84 84 77 74 78 | 80 |
| the X25519 server, `--pq off` | X25519 | 38 34 37 31 41 31 50 69 33 40 | 37.5 |
| `api.anthropic.com`, not said | X25519MLKEM768 | 168 144 141 382 158 155 148 175 151 194 | 156.5 |

The hybrid costs the board about 43 ms a handshake against a server on the home network, as on 2026-12-05 (82 against
46). Measured on one board, in one session, through the Pi 5 that passes its packets on.

**The frames on the board's own wire** (2026-12-07, the same session, a second run of the same lines). `tcpdump` on
the Pi 5's Ethernet port, the board's only link, kept every TCP frame to and from the board; the frames of another
session's work on the board earlier that day were cut away and the rest deleted, and what is kept is the run's
minute. `tests/tls/hellos_pcap.py` put each connection's streams back together from the frames and read the hellos:

| to | `--pq` | ClientHello (bytes; shares) | the server's answer |
|---|---|---|---|
| the hybrid's server | not said | 1,440; 0x11EC 1,216 and 0x001D 32 | ServerHello, 0x11EC 1,120 |
| the hybrid's server | `off` | 218; 0x001D 32 alone, and no 0x11EC among its groups | alert 40, handshake failure |
| the hybrid's server | `require` | 1,404; 0x11EC 1,216 alone | ServerHello, 0x11EC 1,120 |
| the X25519 server | not said | 1,440; both | ServerHello, 0x001D 32 |
| the X25519 server | `require` | 1,404; 0x11EC alone | HelloRetryRequest for 0x001D, which the board refused |
| the X25519 server | `off` | 218; 0x001D alone | ServerHello, 0x001D 32 |
| `api.anthropic.com` (named in the hello) | not said | 1,466; both | ServerHello, 0x11EC 1,120 |
| `api.anthropic.com` | `require`, twice (`fetch`, and the agent) | 1,430; 0x11EC alone | ServerHello, 0x11EC 1,120 |
| `www.cloudflare.com` | `require` | 1,431; 0x11EC alone | ServerHello, 0x11EC 1,120 |

Every ClientHello listed 0x11EC, 0x001D, 0x0017, 0x0018 among its groups but the one with `off`. Here the judge is
the frames, as in QEMU.

**Not shown.** More than one board.

## What it needs of the tasks before it

(As the spike wrote it. #49, #50 and #51 are done: "The order of work".)

- **#49**: that a block can lend a connection, a clock and a random source, and that a program is lent only
  those its row names. For TLS the row is the whole manifest: `net_out` to one host, `clock`, the roots' file.
  Nothing in it says "TLS", and nothing needs to.
- **#50**: the date, with 0 for "not told"; and a random source, which has to be invented in the language
  first. 96 bytes a handshake, or 32 once.
- **#51**: the four connection builtins and nothing more for a program that waits. The grant `net:host:port`
  as written there. A name looked up is wanted by whoever fetches from the world, not by a board talking to its
  neighbour.
- **#57**, though it comes later: 1.3 MB for a connection is a twelfth of today's heap. Two programs that each
  speak TLS fit; a database's cache beside them is where it starts to matter.

## The probe

`tests/tls/`, none of it part of the kernel or of CI:

| file | what |
|---|---|
| `bare.cho` | the client's calls with nobody at the other end, for `aarch64-none-elf`. Built, not run. |
| `none.cho` | the same program without them, for the sizes |
| `client.cho` | a client for the machine it is built on: `client <address> <port> <name> <roots.pem> <seconds> <times> <path> [quiet]` |
| `soften.py` | the copy of the library that never asks the processor |
| `reach.py` | what a module reaches from `main` |
| `relay.py` | `relay.py <port> <to port> <dir>`: passes connections on to this machine's port and keeps each one's bytes both ways |
| `hellos.py` | `hellos.py <client bytes> <server bytes>`: the key shares of a ClientHello and a ServerHello, and `tls.sh`'s two hybrid checks |
| `hellos_pcap.py` | `hellos_pcap.py <capture>`: from an Ethernet capture, every TLS connection of the board (10.42.0.168): its name, the ClientHello's size, groups and shares, and the server's key share or alert |
| `certs.sh` | a root and four certificates, with OpenSSL |
| `measure.sh` | all of the above, run: `CANCHO=... CANCHO_SRC=<a checkout of cancho> sh tests/tls/measure.sh` |

`tests/tls/pki.py` is not the probe's: it makes the certificates `./tls.sh` serves in CI (Python's `cryptography`), with
every certificate for the address the board dials, since OpenSSL 3.0's command line cannot date one in the past.
