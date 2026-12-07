# SSH

> **Status: works**, in QEMU on every change and on a real Pi 4 (one board, one session). The SSH
> implementation under it is unreviewed: for a network you trust, not for the internet.

## What is wanted

The kernel's shell over a connection that is encrypted and asks who is there. Port 23 (docs/network.md,
section 8) gives the shell to whoever reaches it, in the clear; it was built to be replaced by this.

## What is used

[cancho-ssh](https://github.com/alpibrusl/cancho-ssh): an SSH server in cancho that owns no socket, clock,
file or heap. It is given bytes and gives bytes back, which is the shape of everything in `src/inet.cho`.
It is not copied here: the build takes its eight files from a checkout pinned to a commit, as it takes the
compiler. Its own README says nobody but its author has read it, and that it should not guard anything
yet. That holds here too.

## The shape

- **`net ssh on`, at the serial console only**, opens port 22. `net ssh off` closes it. Since 0.0.64 up to
  four connections have a session at once (docs/sessions.md): one in hand, the others parked; before that, one
  connection at a time had the shell and a second waited until OpenSSH gave up on it.
- **`ssh_step` in `src/network.cho`** is the loop cancho-ssh's own `docs/cancho-os.md` describes, between
  `tcp_read`/`tcp_write` and the two things the shell already had: the line being typed and the queue of
  what it printed. It holds no hardware. Above it nothing changed: the same commands, the same `putc`.
- **Who may log in is built into the image.** There is no file to read. `AUTHORIZED=key.pub ./build.sh`
  writes the key's 32 bytes into a generated source file; with none, the port can be opened and nobody
  can log in, and the kernel says so. Only `ssh-ed25519` keys, since that is what cancho-ssh checks.
- **The host key is drawn when the port is first opened**, from the board's generator, and its public
  half is printed on the serial console in the form `known_hosts` wants. There is nowhere to keep it:
  after a restart it is another key, and a client that remembered the old one will object. A kernel
  with storage would keep it; this one has none yet.
- **No generator, no SSH.** With guessable numbers the keys of a session are guessable and what was
  said can be read afterwards. On a board whose generator has not been started the port stays closed.
  Each connection takes 32 bytes from the pool of random words, and the host key 32 once.
- **A terminal is the client's.** If the client asked for one, it sends each key as typed and echoes
  nothing, so the kernel echoes, and understands backspace, Ctrl-C and Ctrl-D. `ssh host command` runs
  the one command and ends with it.

## What is built, and what was measured

`src/sshd.cho` (about 300 lines) is the loop; `build.sh` takes cancho-ssh from a checkout (`SSH=path`, or
`../cancho-ssh`) and writes `build/authorized.cho` from `AUTHORIZED=`. The image grows from 140 KB to
291 KB. **`./authority.sh` says "as recorded"**: SSH, its cryptography and the loop added nothing to
what the kernel can touch.

In QEMU (`virt`, the connection through QEMU's own TCP), OpenSSH 10.0 on a Mac and whatever CI's runner has:

| | result |
|---|---|
| `ssh host about` with the key the image allows | the answer, exit status 0; about 6 s for the whole run, the boot included |
| a shell session, `ticks`, `mem`, `exit`, then `about` | the three answered, "bye", and no answer to what came after |
| the same with a terminal (`ssh -tt`) | each key echoed; backspace rubs out; Ctrl-C drops the line; Ctrl-D ends the session |
| a key that is not in the image | "Permission denied (publickey)" |
| `net ssh on` with no generator | "not without random numbers", and the port stays closed |
| in CI also: Linux's OpenSSH over SLIP and over the tap interface | a command answered; another key refused |

On the real Pi 4 (2026-11-26), on a home network, the image built with its owner's key and sent with
`load` (25 s for 291 KB): `net eth`, `net dhcp`, `net ssh on` printed the host key; from a Mac,
`ssh board about` answered in 0.19 s with status 0; a shell session ran `uptime`, `mem`, `random`, `net`
and `exit`; another key was refused.

**SHA-256's rotations** (2026-12-02, cancho-ssh#2, `SSH_REF` 99a44ad): cancho-ssh's `rotr32` cuts its word to 32 bits first,
which lets cancho's native backend (with cancho#966) write each rotation as one `ror`. The kernel hashes with that copy
(`put`'s two checks, the record's lines, `approved`, SSH itself); `sum` is cancho-tools' `hash`, with its own SHA-256, and does
not move. Built by cancho at `8ba8295`, the Pi image has 24 → **34** `ror w` (`objdump -b binary`), the ten of SHA-256 added to
ChaCha20's. The same code built for Linux on AArch64 and run under `qemu-aarch64 -one-insn-per-tb`: a digest of 16 KiB executes
2,661,208 → **2,217,112** instructions (−16.7 %, 3.0 a rotation), the same digest. With the image built so, `put` of 2 MB over SSH in QEMU (`virt`) is checked twice and stored, `sum` gives Linux's `sha256sum`, and `fsck.fat -n` finds nothing wrong. Measured in QEMU, as instructions; the time
on the Pi 4 is not measured.

## The hybrid key exchange

Since cancho-ssh#3 the server's first key exchange is `mlkem768x25519-sha256`: ML-KEM-768 (cancho's `std.mlkem`,
FIPS 203) and X25519 together, what OpenSSH has had since 9.9 and prefers since 10.0. A session's keys are then safe
while either holds, so traffic somebody keeps today is not opened by a later quantum computer breaking X25519. The
client's order chooses: one that has no hybrid gets `curve25519-sha256`, as before. **The login is not
post-quantum:** the host key and the people's keys are Ed25519.

The kernel's side did not change: `src/sshd.cho` is as it was, and the exchange draws its 32 more bytes from the
generator SSH already refuses to start without. While an exchange runs cancho-ssh takes a region of about 20 KB.
The image grows by 16,400 bytes built by cancho's own backend (5,546,944 to 5,563,344) and by 12,576 through LLVM.
`./authority.sh` says "as recorded".

`tests/hybrid.py` is the judge, in QEMU (`virt`), with asyncssh as the client, whose ML-KEM is OpenSSL's: a client
offering only the hybrid logs in and `about` answers, and its own log names the exchange; it types sixty lines into
a shell and asks for new keys after 512 bytes, and what comes back is what a session that never asks gets, the
second exchange the hybrid again; a client offering only `curve25519-sha256` gets the same bytes. Measured in
QEMU, on both builds: a login takes the client 0.06 to 0.09 s by the hybrid and 0.02 to 0.04 s by the other, on an
emulated processor; `./keys.sh` and `tests/sessions.py`, whose client is OpenSSH, pass as before.

**On the real Pi 4** (2026-12-05, one board, one session, 0.0.106): OpenSSH 10.0p2 on a Mac,
`ssh -v -o KexAlgorithms=mlkem768x25519-sha256`, reached the board through a second machine (`ProxyCommand`), and its
`-v` output said `kex: algorithm: mlkem768x25519-sha256`, the host key matched the one the console printed, the key
logged in and `about` answered. With no `-o`, OpenSSH 10 chose the same exchange by itself.

**New keys inside a session, on the board** (2026-12-07, one board, 0.0.117 run from memory). OpenSSH 10.0p2 on a
Mac, through the Pi 5, with `KexAlgorithms=mlkem768x25519-sha256` and `RekeyLimit=1K`, typed sixty lines into a shell:
its log named the hybrid for three exchanges of the one session, and the 2,611 bytes that came back were the bytes of
the same session with no new keys asked for.

**In CI with OpenSSH 10 (0.0.117, in QEMU).** The job `hybrids` runs on Ubuntu 26.04, whose OpenSSH is 10, against the
kernel the main job built natively: `tests/openssh_pq.py` logs in with nothing said about the exchange and OpenSSH's log
names `mlkem768x25519-sha256`; with that exchange alone and `RekeyLimit=1K` it types sixty lines into a shell, gets the
same bytes a session that never asks for new keys gets, and every exchange of the session, more than one, is the hybrid;
and `curve25519-sha256` alone still logs in. Tried first on a Mac with OpenSSH 10.0p2: three exchanges in the session.

**Not seen:** more than one session on the board. Whether a login on the board is slower by an amount a person notices is not
measured: ML-KEM's part is one encapsulation.

## What it does not do

- **No passwords, no forwarding, no file transfer:** cancho-ssh has none.
- **The board does not log in anywhere.** cancho-ssh has a client now; [`ssh-client.md`](ssh-client.md) is the design
  of a program that uses it, and nothing of it is built.
- **No post-quantum signatures.** Only the key exchange is hybrid (above).
- **No names.** Any user name is taken; the key decides.
- **The host key is kept, and a keys file is read, where there is a disk** (permissions.md, slice 2):
  that is QEMU's `virt` so far. On a real Pi, with no disk yet, both are as this file says above.
- **Port 23 is gone** ([`update.md`](update.md)): SSH is the only way in from the network.
- **File transfer** is `put`, the kernel's own command, not `scp` or `sftp`.
- **The window is small and the handshake slow:** a connection's inbox is 256 bytes, and a client's
  first message is about 1,500.
