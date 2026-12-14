# The board logs in to another machine

> **Status: decided 2026-12-07 as proposed (section 7); slices (a) to (d) built, e not.** Slice 6 of cancho-ssh's `docs/client.md`, whose slices 1 to 5 are merged there
> (cancho-ssh `53b2af8`): a client with one Ed25519 key, the hybrid key exchange, `exec` or `shell`, re-keys either side
> starts, judged against OpenSSH, Dropbear, asyncssh and paramiko, and built for `aarch64-none-elf` and run under
> qemu. Written after reading, in this repository at `13a2c9b`: `docs/ssh.md`, `docs/network-out.md`, `docs/tls.md`
> (a secret as input), `docs/manifest.md` (`approve`), `docs/permissions.md`, `docs/principals.md`, `src/files.cho`
> (`kept_name`, `secret`) and `src/run.cho` (the programs' numbers). Sections 1 to 3 are what is asked and what is
> there; 4 is the design; 5 how it will be judged; 6 the slices; 7 what the owner is asked to decide; 8 what is left out.

## 1. What is asked

The kernel can be logged in to (docs/ssh.md) but cannot log in anywhere. An agent on the board that should run a
command on the Pi 5, or on a build machine, has no way to, and a person at the console has none either. The owner's
answer to "is there a safe way to store info in the OS" (2026-12-07) set the condition: **nothing secret is kept on
the card for this.** The card is plain FAT, and `HOSTKEY.BIN` is only as safe as the card is (docs/principals.md,
section 8); `docs/sealed.md`, the design that would change that, does not exist.

## 2. What the client needs, and what is secret

| | secret? | where it comes from |
|---|---|---|
| the user's key (an Ed25519 seed, 32 bytes) | **yes** | the program's input, every run (section 4.3) |
| the host keys the board trusts | no; what matters is that nobody can change them unseen | `KNOWN.TXT`, written by `known` (section 4.2) |
| the host, the port, the user name, the command | no | the line |
| 32 bytes of entropy a connection | yes, for that connection | the pool, through `/dev/urandom` (docs/random.md) |

So the one secret is never written down by the board: it arrives as input, is used, and is wiped, as `fetch
--header-in` and `agent --key-in` already do (docs/tls.md).

## 3. What there is

- **cancho-ssh's client** (`src/client.cho`, `kex_client.cho`, `auth_client.cho`, `channel_client.cho`) owns no socket,
  clock, file or heap, as its server does; the host loop is the same shape as `src/sshd.cho`'s. Its bare probe
  (`tests/probes/bare_client.cho`) is this program's loop with drivers in place of the kernel.
- **`ssh_known`** (cancho-ssh `examples/ssh/known.cho`) reads OpenSSH's `known_hosts`: plain names, `[host]:port`,
  `ssh-ed25519` only, and counts the hashed names it cannot match.
- **A program connects out** (docs/network-out.md): `tcp_connect`, `conn_read`, `conn_write` over the kernel's TCP,
  `may_connect` the one place a connection is allowed, a `net` line in the record for each.
- **A secret as input** (docs/tls.md): `ksys.key` writes over the kernel's copy of each byte as it gives it; the
  record and the kept line hold the words of a line, never its input.
- **The kernel's names** (`kept_name`, `secret` in `src/files.cho`): `LOG.TXT`, `APPROVED.TXT`, `HOSTKEY.BIN`, `OLD`
  are not written, copied onto or removed by the shell, `put` or a program. `APPROVED.TXT` is written by one
  command, `approve`, in two steps, the second naming a hash the first printed (docs/manifest.md, section 5).

## 4. The design

### 4.1 The program

`ssh` is a built-in program, as `fetch` and `agent` are: program 10, `src/sshprog.cho` over cancho-ssh's client files,
which `build.sh` takes from the same pinned checkout as the server's (`SSH_REF`). The tools then begin at
`first_tool()` 11, as they moved from 9 to 10 in 0.0.69.

```
ssh <host>[:<port>] <user> --key-in [--] <command ...>
```

- **One command, run and ended**: its output to the program's output, its errors to its errors, its exit status the
  program's (255 for a refusal, as OpenSSH's). No `shell` and no terminal: a program's input is collected before it
  runs (docs/tools.md), so nothing could be typed to a remote shell while it runs, and the kernel's shell has its own
  line editing. A command with no input sends `EOF` at once.
- **The hybrid is offered** (`pq_offer`); the group agreed and the number of key exchanges are said on the errors, as
  `examples/ssh` says them.
- **The loop is the bare probe's**: the network is read only when nothing else moved. `conn_read` answers
  `Failed(110)` after 10 seconds of silence (docs/network-out.md, "Waiting"); while the session is open that is "nothing
  yet", not an end, so a command that is quiet for a minute is waited on. The bound is the session's own: a command
  runs until the server ends it or the person ends the program (`end`).
- **Packets of 16 KiB**: the buffers are then about 34 KB, in the program's block; the window this side offers is the
  client's 1 MiB, and the kernel's inbox of 256 bytes (`inet.tcp_inbox`) is what limits speed, as it does `fetch`'s.

### 4.2 The hosts the board trusts: `KNOWN.TXT` and `known`

`KNOWN.TXT` is OpenSSH's `known_hosts`, one line a key, in the top directory (in `SYS` once docs/principals.md is
built). It is **the kernel's name**, as `APPROVED.TXT` is: the shell does not write, copy onto or remove it, `put` does
not, and a tool or a program that asks is answered 13. It is written by one command, in two steps, like `approve`:

```
> known 10.0.0.5:2222
10.0.0.5:2222 offers ssh-ed25519 SHA256:2pJ3q...Lw (asked just now; nothing is trusted yet)
to say yes: known 10.0.0.5:2222 SHA256:2pJ3q...Lw
> known 10.0.0.5:2222 SHA256:2pJ3q...Lw
known: [10.0.0.5]:2222 ssh-ed25519 AAAAC3Nz...
```

- **The first step asks the machine** for its key (a key exchange and nothing more: no login, no user key) and prints
  the fingerprint in OpenSSH's form, which the person compares with what the machine itself says
  (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`) by some other way than this network. **The second step names the
  fingerprint**: if the machine offers another key by then, nothing is written. There is no trust on first use: a host
  that is not in `KNOWN.TXT` is refused (`ssh-host-key-refused`), and the refusal says to run `known`. (As built,
  section 6.3: the kernel refuses it before the program runs, `ssh.host-unknown`, and nothing is connected to.)
- **`known --no <host>[:<port>]`** takes a host away; `known` alone lists them.
- **Who.** The console, or an owner's key over SSH, as `approve` (decision 1, section 7). Each change is a version in
  `OLD` and a line in the record (`known <host:port> <fingerprint>`, `known-removed`), so what the board trusted and
  when is on the board.
- **How the program learns the keys.** A program may not read a kernel's name, and an agent's key has no grant on the
  top directory anyway. So the kernel reads `KNOWN.TXT` when it starts an `ssh` line, through `ssh_known`, and hands
  the program the keys listed under that host as words of its own after the line's (`--known <base64>`, each a public
  key, so nothing secret enters the kept line or the record). A line that itself names `--known` is refused before
  anything runs: the trusted keys come from the file alone. (As built, section 6.2: `--known <64 hex>`, handed through
  the splice area as an `@` word the kernel puts after the host.)

### 4.3 The user's key, as input

`--key-in` reads one line of input: the seed as 64 hexadecimal digits (decision 2). At the console it is typed and
ended with Ctrl-D; over SSH it is `ssh board 'ssh 10.0.0.5 alice --key-in -- uptime' < alice.hex`. The program checks
the line before anything connects (64 digits and an end), makes the public key from the seed, and wipes its copy of
both when the connection ends (`ssh.forget`); `ksys.key` has already written over the kernel's copy. The key is never a
word of the line, never a file, and never in `OLD`, the record or a frame in the clear; section 5 searches for it.
Without `--key-in` there is nothing to log in with and the program says so.

### 4.4 Who may

- **The console and an owner's key**: any host in `KNOWN.TXT`.
- **A reader's key**: no (`ssh` is not in `reading`, since it reaches somewhere).
- **An agent's key**: only with a grant **`ssh:<user>@<host>:<port>`** (the user since slice c2a of
  docs/ssh-certificates.md, section 7.2), a kind of its own in `src/keys.cho` (decision 3). A
  login is more than a connection: it runs commands as somebody there. The grant also allows the connection, so an
  agent needs no `net:` for it; `may_connect` asks `keys.ssh_allows` for program 10 as it asks `net_allows` for others.
  A refusal is made before a packet leaves: `refused: ssh.not-granted 10.0.0.5:2222`.
- **A program file** (`NAME.ELF`, docs/loaded-programs.md) cannot run `ssh`: it is the kernel's built-in program, and a
  file's row lends connections, not logins.

### 4.5 What is recorded

The connection's `net` line, as every program's (docs/network-out.md), and one more when the program ends:

```
n ticks key:<16 hex> agent ssh 10.0.0.5:2222 <host key's 16 hex> <exit status> - <chain> ssh:<run>
```

The action is `ssh` (a login and its command), `ssh-refused` (no grant, or a host not known: the target says which),
or `ssh-failed` (a refusal by the protocol: the tag goes where the version goes). (As built, section 6.3: `ssh <host
word> - - <status>` and `ssh-refused <host word> <rule>`; neither the host key nor `ssh-failed` is written, since the
kernel does not see inside the session.) The command itself is the line's,
and is in the record already as the run's first line (docs/runs.md). The user key's fingerprint is not written: the
record says which board key ran it, and the remote machine's own log says which user key logged in there.

A host trusted by a CA (docs/ssh-certificates.md 7.4) adds `ssh-host <host word> <CA's fingerprint> <serial>` when the
kernel signs a login it let in, and a certificate the signer refuses is `ssh-refused <host word> host.<tag>`. `known --ca`,
`known --revoke` and `known --no --ca` are `known-ca`, `known-revoked` and `known-ca-removed` lines.

## 5. How it will be judged (written before the code)

- **`tests/known_test.cho`**: `KNOWN.TXT`'s lines read by `ssh_known` against lines `ssh-keygen` made, the fingerprint
  against `ssh-keygen -lf`, and no bytes of a file making it trap.
- **`./sshout.sh`**, in QEMU (`virt`), the server on the host side: asyncssh's (the hybrid, Python's ML-KEM being
  OpenSSL's) and OpenSSH's `sshd` where the runner has it. `known` writes the line and its record; a command's output
  and status come back, and are the bytes the same command gives `ssh` on the host; a host not in `KNOWN.TXT` and a host
  that offers another key are refused **before the user key's signature is sent** (the server's log has no
  `USERAUTH_REQUEST`); an agent with no `ssh:` grant is refused before a packet leaves (`filter-dump`, as `netout.sh`);
  a reader's key is refused; a line naming `--known` is refused.
- **The secret**: the seed is searched for, in hexadecimal and as its 32 bytes, in the whole card after the run and in
  every frame of the capture, as `./tls.sh` searches for its secrets; it is in neither.
- **The record**: `tests/checklog.py` reads the new lines and the chain holds.
- **`./authority.sh`** says "as recorded" or its diff is read in review: the program adds no capability to the kernel.
- **On the real Pi 4** (one board, one session), after QEMU: `known` and a command on the Pi 5.

## 6. Slices

| | what | shown by |
|---|---|---|
| a | `ssh_known` and the fingerprint available to the kernel (build.sh takes `examples/ssh/known.cho` and `examples/sshd/keys.cho` as it takes the server's files: decision 4); `KNOWN.TXT` a kernel's name. **Built**: `src/known.cho` (pure: a host's keys, the fingerprint, the line to add) | `tests/known_test.cho` (against `ssh-keygen -F` and `-lf`, and each byte of the file changed to seven values, and the file cut there: nothing traps); CI's `directories` step: the shell and `write` refuse `KNOWN.TXT`, a `refused-write` line, no file |
| b | `known <host>[:<port>]` and its second step, `--no`, the listing, versions and record lines. **Built**: `src/knownhost.cho` (section 6.1) | `./sshout.sh`'s first part (27 checks, counted in CI) |
| c | program 10, `ssh ... --key-in`, for the console and an owner's key; `--known` from the file. **Built**: `src/sshprog.cho`, `knownhost.prepare` (section 6.2) | `./sshrun.sh` (27 checks then, 32 with slice d's, counted in CI): the bytes and status OpenSSH's `ssh` gets; the secret not on the card or in a frame |
| d | `ssh:` grants for agents; the refusals and record lines. **Built** (section 6.3) | `./sshrun.sh`, more of it (32 checks); `filter-dump` |
| e | the real Pi 4 | docs/pi4.md, one board, one session |

### 6.1 Slice b, as designed (before the code), then measured

- **Where.** `src/knownhost.cho`, module `knownhost`: `mine(line, n)` and `command(...)`, reached from the shell's two
  loops in `kernel.cho` beside `approve` and `issuer`, with the network's values `net_command` has. `network.cho` (1,903
  lines) has no room for it, and it is not a network command: it writes a kernel's name. It is not on the reader's list
  (`reading`, run.cho), and an agent's session runs only programs, so it is the console's and an owner's, as `issuer`.
- **The probe** is the kernel's own, as `http` is (`network.net_http`): `resolve`, `inet.tcp_dial`, and a loop of
  `net_pump` with `k[39]` set, bounded at 10 seconds. cancho-ssh's client (`ssh_client`, already in the image with the
  server's files) is started with the user name `known`, a user key of zeros that is never used, 32 bytes drawn from the
  pool (`sshd.draw`, never printed) and `pq_offer`; it is fed what the connection reads and the connection is given what
  it has pending. When it asks about the host key (`want_host_key`), the key has signed the exchange
  (`kex_client.on_reply` verifies before it asks): the probe takes the 32 bytes, says no (`host_decide(false)`, which
  sends DISCONNECT and nothing that logs in), sends what is pending and closes. No user key is ever sent, signed with or
  offered. A refusal of the protocol, a connection refused, or 10 seconds are each said, and nothing is written.
- **The two steps.** `known <host>[:<port>]` prints `<host:port> offers ssh-ed25519 SHA256:...`, whether
  `KNOWN.TXT` already has that key for it, and the line that says yes. `known <host>[:<port>] SHA256:...` asks again,
  and writes only if the key offered now has that fingerprint, every character of it. A key already listed for that
  host is not written twice.
- **`known --no <host>[:<port>]`** takes away every line whose name is that host's as `known` writes it
  (`[host]:port`, or `host` for port 22), and says how many; a line with a hashed name, or one naming several hosts, is
  another tool's and left as it is (said). It asks nothing of the network. **`known`** alone shows the file's lines.
- **The writing** is `approve`'s: the whole file anew in the staging memory (what was there, minus what is taken away,
  plus the new line), `files.store_as(..., "KNOWN.TXT", ..., "known-hosts", false)`, which keeps what was there in `OLD`,
  reads the bytes back and adds a record line, then `ledger.note_from(who, "known", <host:port>, <fingerprint>)` or
  `ledger.note(who, "known-removed", <host:port>)`. So a change is two lines of the record, as an approval is. Not while
  a file is being received (`k[4258]`), as `approve`.
- **Judged by** `./sshout.sh`, first part, in QEMU's virt machine as the owner over SSH: asyncssh's server on this
  machine (`tests/sshout.py`, with a host key made for the run); the first step's fingerprint is `ssh-keygen -lf`'s of
  that key; a wrong fingerprint writes nothing; the second step writes the line `ssh-keygen -F` finds; again writes
  nothing more; a server with another key is not taken for it; `--no` takes it away; and after the run `KNOWN.TXT`
  (by `mcopy`), `OLD`'s versions, `checklog.py` and `fsck.fat -n` agree; the server's log shows no `USERAUTH_REQUEST`.
- **Measured** (2026-12-07, QEMU's virt machine on this container, the compiler of cancho `d826520a`, cancho-ssh `53b2af8` (the workflow's pin),
  both backends): `./sshout.sh` passes its 27 checks with the native image and with LLVM's, in about 25 seconds. The
  fingerprint the first step prints is `ssh-keygen -lf`'s, every character; the line written is the one `ssh-keygen -F`
  finds; across the run the two servers were connected to nine times and sent neither a USERAUTH_REQUEST nor a public
  key. Three things the design did not say, found while building it: a reader's key is refused the listing too (`known`
  alone is not on the reader's list, and the file is a kernel's name); `undo` of a `known` line says that a host is taken
  back with `known --no` (as an `approve` line's does); and the asking needs nine words of the pool (eight for the
  client, one for TCP's first number), or it says the generator has not given enough yet. `./undo.sh` and `./keys.sh`
  still pass, and `./authority.sh` says "as recorded": the command adds no capability to the kernel.

### 6.2 Slice c, as built, then measured

- **Where.** `src/sshprog.cho`, module `sshprog`, run by `run.inside` as program 10; `first_tool()` is 11. It is a
  program like `fetch`: lent `args`, `fs` (for `/dev/urandom` only), `io` and the network, and reaching the host
  through `tcp_connect`, `conn_read` and `conn_write`, so `may_connect` and the connection's record line are the ones
  every program has. Its input is taken as `agent`'s is (`takes_input`, the word `--key-in`), and it is not on the
  reader's list.
- **The keys KNOWN.TXT lists**, without a new lent function (`ksys.cho` has no room): before the line is put in the
  table, `knownhost.prepare` refuses a key that is neither the console's nor an owner's (`ssh.not-granted`), a word
  `--known` (`ssh.known`) and any `@` word (`ssh.at-word`), reads `KNOWN.TXT` and writes `--known <64 hex>` for each key
  listed under the host (sixteen at most) into the splice area (`table.splice_at`, docs/build.md), then puts ` @` after
  the host word. `ksys.argument` gives those words where the `@` stands, as for `build @FILE`. Hexadecimal, not base64:
  the program reads it with what it reads the user key with. The `@` is in the line, so the kept line and the run's
  first record line show it; the keys do not appear there.
- **The program**: the host and port; the `--known` words; the user; `--key-in`, `--pq`, `--`; the command (16 KB at
  most). The key line is read and checked before anything connects; 32 bytes are drawn from `/dev/urandom`; then
  cancho-ssh's client, `exec` of the command, and the bare probe's loop (section 4.1). A host key not in the list is
  said with its fingerprint and refused; the server's banner is shown with its control characters taken out. The last
  line, on the errors, says the exchange (`mlkem768x25519-sha256` when the hybrid was agreed) and the exit status, or
  the refusal's tag; the status is the program's, 255 for a refusal.
- **Judged by** `./sshrun.sh`, a script of its own beside `./sshout.sh`, against the same asyncssh servers
  (`tests/sshout.py`, which now also lets one user key in and answers `echo`, `whoami`, `cat`, `fail N` and `lines N`
  itself): each command's bytes and status are compared with what OpenSSH's `ssh` gets from the same server with the
  same key, the refusals are checked, and the seed is searched for on the card and in every frame.
- **Measured** (2026-12-08, QEMU's virt machine on this container, the compiler of cancho `d826520a`, cancho-ssh
  `53b2af8`, both backends): `./sshrun.sh` passes its 27 checks with the native image and with LLVM's. What comes out of
  `echo`, `whoami`, `cat` (with input after the key line), `fail 3` and `lines 3000` (189,000 bytes, in about 2 seconds
  from the line being typed over SSH to the status) is what OpenSSH's `ssh` gets, byte for byte, and so is the status;
  the server logged six logins, each after `mlkem768x25519-sha256`; a host whose key is not the one listed and a host
  with no key listed were connected to and sent no USERAUTH_REQUEST; the seed is in neither the card nor the frames (in
  hexadecimal either case, or its 32 bytes); the record has a `net` line a connection, the run's (`ssh:<run>`), and its
  chain holds. Four things the design did not say, found while building it:
  - Over the board's SSH a program has one stream: what the program writes to its errors comes out with its output
    (the program keeps them apart; the session does not). The comparison is with OpenSSH's output followed by its errors.
  - A server that closes the channel, or disconnects, after the exit status is the ordinary end: cancho-ssh's client
    calls that `ssh-host-closed` (`ended_cleanly`), and the program says the status, not a refusal.
  - At the console the key is not shown as it is typed, only its line's end (`ksys.secret_input`, 2026-12-10): it was
    echoed until ssh-audit's run showed its 64 digits in the console's log. `./sshrun.sh` checks that it is nowhere in
    what the console said. Over SSH nothing is echoed.
  - A line with no host word gets no `@`, and the program gives its usage.
  The `ssh` record line of section 4.5 is slice d's (6.3): in slice c a run's record was its `net` lines. `./sshout.sh` still
  passes its 27, and `./authority.sh` says "as recorded".

### 6.3 Slice d, as designed (before the code), then measured

Section 4.4 and 4.5, made exact against what slice c built:

- **The grant.** `ssh:<host>:<port>` (since slice c2a `ssh:<user>@<host>:<port>`: docs/ssh-certificates.md, 7.2) in an
  `agent` line of KEYS.TXT is kind 14 in `src/keys.cho`, kept as `net:` is
  (`host:port`, 62 bytes at most, the port from 1 to 65535) but with **no `*.`**: a login is to one machine, and
  `KNOWN.TXT` matches a host as typed (section 8). `keys.ssh_allows(gr, host, port)` answers it; no other function reads
  kind 14, so it lends no file, and it is no `net:`: `fetch` to the same port is not let by it. A program file's row
  cannot make one (its labels have no word for a login, section 4.4).
- **Before the line runs** (`knownhost.prepare`): an agent's key is let only if `ssh_allows` holds for the line's host
  and port (port 22 when none is typed); otherwise `ssh.not-granted`, nothing connected. A `net:` grant for the same
  port does not let it. A host `KNOWN.TXT` lists no key for is now refused here too, `ssh.host-unknown`, for every
  key: slice c connected to it and refused its key, which sent a packet that told nobody anything.
- **The connection** (`ksys.may_connect`): while program 10 is inside under an agent's key, the connection is let by an
  `ssh:` grant and by nothing else; for every other program, as before. The program connects only to its line's host,
  which `prepare` judged, so this is the second judge of the same thing, as `may` is for files.
- **The record.** A refusal of `prepare` is a line `ssh-refused <host word> <rule>` (the rule where a change has its
  source), under the key that typed it, outside any run. When a run of program 10 ends, the kernel adds `ssh <host
  word> - - <status>` (the status where a change has its size: 255 when the program refused, which its errors say
  why; `-` when it ended in a trap), in its run, after its `net` line. Section 4.5's host key and `ssh-failed` are
  not written: the kernel does not see inside the session (as for TLS, docs/tls.md), so which key the host offered and
  the protocol's tag are what the program says on its errors, and the status says it failed.
- **Judged by** `./sshrun.sh`, more of it: a second agent key, made by the script, with only `ssh:10.0.0.1:<port>`,
  runs `whoami` and gets OpenSSH's bytes; the same key to port+3 (no grant) and the first agent key (only `net:` for
  the port) are refused with `ssh.not-granted`; the frames have no packet to port+3, and the servers saw one connection
  a login; port+2 (no key listed) is refused with `ssh.host-unknown` and never connected to; the record has an
  `ssh-refused` line for each refusal of the kernel, an `ssh` line with its status for each run, and its chain holds.
- **Measured** (2026-12-08, QEMU's virt machine on this container, the compiler of cancho `d826520a`, cancho-ssh
  `53b2af8`): `./sshrun.sh` passes its 32 checks with the native image and with LLVM's, as designed, nothing found
  that the design did not say. The agent key with only `ssh:` gets OpenSSH's bytes and status for `whoami`, after the
  hybrid exchange, with no `net:` grant (so `may_connect` let it by `ssh:`); the agent key with only `net:` for the same
  port, and the `ssh:` key to port+3, are refused with `ssh.not-granted`, and the capture has no packet to port+3; the
  servers counted seven connections and seven logins on the port, none from a refused line; port+2 was never
  connected to. The record has ten `ssh` lines (statuses 0, 0, 0, 3, 0, 255, 255, 255, 0 and 0: the five commands,
  the host whose key is not listed, no `--key-in`, a line that is not a key, the agent, the console), each in its
  run, and five `ssh-refused` lines with their rules in no run; `checklog.py` holds the chain, and `fsck.fat -n` finds
  nothing wrong. `tests/keys_test.cho` has the grant's own test (no `*.`, not a `net:`, not a path). `./sshout.sh`
  passes its 27, `./netout.sh` passes, and `./authority.sh` says "as recorded".

## 7. What the owner was asked to decide

Decided on 2026-12-07: all four as proposed. The console and an owner's key write `KNOWN.TXT`; the key is 64
hexadecimal digits of input; `ssh:<host>:<port>` is a grant of its own; `ssh_known` is taken from cancho-ssh's example
at build time. The questions as they were put:

1. **Who writes `KNOWN.TXT`**: the console and an owner's key (as `approve`, proposed), or the console only (as
   `BOOT.TXT` and `purge`). The console only is safer against a stolen owner's key; it also means trusting a new host
   needs somebody at the board.
2. **The key's form on input**: 64 hexadecimal digits (proposed: one line, easy to check, what `examples/ssh` reads as
   32 raw bytes in hex), or OpenSSH's own private key file (`-----BEGIN OPENSSH PRIVATE KEY-----`, unencrypted only,
   since the board has nothing to decrypt it with that would not also be input).
3. **`ssh:` as a grant of its own** (proposed), or a login allowed by `net:` alone.
4. **`ssh_known` from cancho-ssh's example** (taken at build time, as the server's files are), or moved into
   cancho-ssh's package first (a change there, with its own gate).

## 8. Left out

- **Storing the key.** Until `docs/sealed.md` is written and decided, the key is input every time. An agent that logs
  in on its own is given the key by whatever starts it, which is then where the key lives: not this design's.
  [`ssh-certificates.md`](ssh-certificates.md) is the answer for agents (decided 2026-12-07, not built): a key per run, made and held by the
  kernel, under a certificate the board signs, so that no agent holds a key at all.
- **A shell, a terminal, input streamed while the command runs, forwarding, `scp`/`sftp`.**
- **Keys other than Ed25519**, hashed names in `KNOWN.TXT` (they are counted and said, not matched), certificates.
- **Names looked up**: `<host>` is matched in `KNOWN.TXT` as typed, and a name is resolved as `tcp_connect` resolves it
  (docs/network-out.md, "Names"); a host trusted by address is not trusted under a name that resolves to it.
