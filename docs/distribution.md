# A profile: what a board is given, signed by who gives it

Written 2026-12-15, before any code for it, at the owner's question of how cancho-os is distributed and what stands in
the place of a Linux distribution. The owner said to write it and build it.

## 1. What a distribution is for, here

A Linux distribution chooses a kernel and its patches, builds thousands of programs against shared libraries,
resolves which version of each fits which, runs install scripts as root, and signs the result. On cancho-os most of
that has nothing to do:

| a distribution's work | on cancho-os |
|---|---|
| a kernel, patched and configured | one kernel a version, the same bytes for the Pi 3, 4 and 5, built twice to the same digest (docs/release.md) |
| shared libraries and their versions | none: a program file is one static executable, its libraries compiled in |
| install scripts, as root | none: there is no root, and installing is copying files |
| choosing programs, and signing that choice | **this is what is left** |
| deciding what each program may touch | **and this**: every program's row says it, and the kernel holds it to the row (docs/manifest.md) |

So the work a distribution keeps here is a choice and a policy: these programs, at these hashes, each lent what its row
says, with this kernel, these firmware files and these lines to start with. That is a **profile**. Its author signs
it, and a board checks the signature against publishers its owner trusts.

A robot's board, a board that serves a database, a board an agent builds on: each is a profile. Two profiles can share
every file and differ only in which programs they carry and which lines start the board.

## 2. What a profile is

Two files on the card, beside the files they name:

- **`PROFILE.TXT`**, one line each, words separated by one space:

  ```
  profile robot 3
  kernel KERNEL8.IMG 236d6465...(64 hex digits)
  program HASH 8a1f...(the ELF's) 77c0...(the row's)
  file CONFIG.TXT 5e2b...
  firmware CYW43455.BIN 1a9c... https://.../brcmfmac43455-sdio.bin
  boot net dhcp
  boot net ssh on
  ```

  `profile NAME VERSION` comes first, once. `kernel` names the kernel the card starts. `program NAME` names `NAME.ELF`
  and `NAME.ROW`, each by its SHA-256. `file` is any other file the profile carries. `firmware` is a file the profile
  names but does not carry, with where it is fetched from (section 4). `boot` lines are the card's `BOOT.TXT`, in order.
  Names are a card's top directory, 8.3, upper case. A line it does not know makes the file refused, not passed over:
  a profile read differently by two readers would say two things.

- **`PROFILE.SIG`**, what `ssh-keygen -Y sign -n cancho-os-profile` writes for `PROFILE.TXT`, with an Ed25519 key.
  OpenSSH's own format (its `PROTOCOL.sshsig`), so a publisher needs nothing of cancho's to sign, an agent can sign
  with the key it already has, and `ssh-keygen -Y verify` checks the same file on any other machine.

**Who is trusted** is a line of `KEYS.TXT`, which only an owner changes:

```
publisher alpibru ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI...
```

A `publisher` line is not a key that logs in, as an `issuer` line is not: the shell's keys never include it. A profile
signed by a key with no `publisher` line is said to be unsigned. Nothing is installed or approved by a signature: it
only says who chose these bytes.

## 3. On the board: `profile`

`profile` reads `PROFILE.TXT` and `PROFILE.SIG`, checks the signature against the `publisher` lines, hashes every file
the profile names, and answers in lines an agent reads (cancho-tools' shape, `profile.v1`):

```
{"type":"profile","name":"robot","version":3,"publisher":"alpibru","signed":true}
{"type":"entry","kind":"kernel","name":"KERNEL8.IMG","state":"same"}
{"type":"entry","kind":"program","name":"HASH","state":"same","approved":false}
{"type":"entry","kind":"firmware","name":"CYW43455.BIN","state":"missing"}
{"type":"end","ok":false,"command":"profile","schema":"profile.v1","same":2,"differ":0,"missing":1,"signed":true}
```

A file is `same`, `differs` or `missing`. `ok` is true when the profile is signed by a trusted publisher and every
file is the same. Nothing is changed: `profile` reads. A program whose files are the profile's is not by that approved:
`approved` says whether a person or an agent with the grant already said yes to that row (docs/manifest.md).

The owner and a reader's key may run it: it says what is on the card and changes nothing, and the files it reads are
ones they may read (the host key and the Wi-Fi's passphrase are never in a profile, and are refused if named).

## 4. Off the board: writing a card

`card`, a cancho program for the machine that writes the card (`card/card.cho`), from a folder that holds a profile and
the files it carries:

```
card PROFILE-FOLDER OUT-FOLDER --publisher NAME KEY.pub --owner KEY.pub [--firmware FOLDER]
```

It checks the signature against the publisher's key it is given, hashes every file, and refuses if any differs. It
then writes into `OUT-FOLDER`, which must hold none of them yet, every file of the profile, each `firmware` file found in the
firmware folder by name and checked by its hash, `BOOT.TXT` from the `boot` lines, and `KEYS.TXT` with the owner's
line and the publisher's. The folder is then copied onto a FAT card by any means.

`card` fetches nothing. A `firmware` line says where the file is published, so a person or an agent fetches it there
and gives the folder; a file whose hash is not the profile's is refused. Firmware that is not open (the Wi-Fi chip's,
the Raspberry Pi's start files) is then never in anything this project publishes.

## 5. Moving a board to another profile

A new `PROFILE.TXT` and `PROFILE.SIG` are sent with `put`, with the files that changed. `profile` says what differs.
The kernel, if it is one of them, is started with `try` (docs/successor.md), which keeps it only if it comes up and
goes back by itself if not. Programs whose rows changed are not run until approved again, as now.

## 6. Built in this change

1. `src/sshsig.cho`: OpenSSH's signature format read and checked, pure, never trapping on any bytes; judged by
   signatures `ssh-keygen` made and every damage to them.
2. `src/profiles.cho`: `PROFILE.TXT` read, pure, shared by the kernel and `card`.
3. `publisher` lines in `keys.cho`, read as `issuer` lines are.
4. `src/profile.cho`: the `profile` command.
5. `card/card.cho`, and `profile.sh`, which makes a profile with a key made for the test, signs it with `ssh-keygen`,
   writes a card with `card`, boots it in QEMU and asks `profile`; then damages each thing in turn.

## 7. For the owner to decide

1. **The publisher's key.** Who holds the key that signs this project's profiles, and where (a repository secret, as
   `RELEASE_SEED` was proposed in docs/release.md, or a key that never leaves one machine). Until then the tests sign
   with a key made for them, and nothing is published.
2. **The first profiles.** Proposed: `base` (the kernel, `config.txt`, the network and SSH on), and `robot` (`base` and
   the arm's programs), published with each release.
3. **Firmware.** Proposed as above: named by hash, fetched by whoever writes the card, never carried.
