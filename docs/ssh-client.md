# The board logs in to another machine

> **Status: decided 2026-12-07 as proposed (section 7); slice (a) built, b to e not.** Slice 6 of cancho-ssh's `docs/client.md`, whose slices 1 to 5 are merged there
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
  that is not in `KNOWN.TXT` is refused (`ssh-host-key-refused`), and the refusal says to run `known`.
- **`known --no <host>[:<port>]`** takes a host away; `known` alone lists them.
- **Who.** The console, or an owner's key over SSH, as `approve` (decision 1, section 7). Each change is a version in
  `OLD` and a line in the record (`known <host:port> <fingerprint>`, `known-removed`), so what the board trusted and
  when is on the board.
- **How the program learns the keys.** A program may not read a kernel's name, and an agent's key has no grant on the
  top directory anyway. So the kernel reads `KNOWN.TXT` when it starts an `ssh` line, through `ssh_known`, and hands
  the program the keys listed under that host as words of its own after the line's (`--known <base64>`, each a public
  key, so nothing secret enters the kept line or the record). A line that itself names `--known` is refused before
  anything runs: the trusted keys come from the file alone.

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
- **An agent's key**: only with a grant **`ssh:<host>:<port>`**, a kind of its own in `src/keys.cho` (decision 3). A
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
or `ssh-failed` (a refusal by the protocol: the tag goes where the version goes). The command itself is the line's,
and is in the record already as the run's first line (docs/runs.md). The user key's fingerprint is not written: the
record says which board key ran it, and the remote machine's own log says which user key logged in there.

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
| b | `known <host>[:<port>]` and its second step, `--no`, the listing, versions and record lines | `./sshout.sh`'s first part |
| c | program 10, `ssh ... --key-in`, for the console and an owner's key; `--known` from the file | `./sshout.sh`; the secret not on the card or in a frame |
| d | `ssh:` grants for agents; the refusals and record lines | `./sshout.sh`'s second part; `filter-dump` |
| e | the real Pi 4 | docs/pi4.md, one board, one session |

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
