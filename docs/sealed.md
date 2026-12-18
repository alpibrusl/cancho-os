# Secrets the card does not give away

> **Status: design, its five decisions taken as recommended by the owner (2026-12-18, with docs/budgets-secrets.md, which
> replaces section 5's "opened into the program's block": the kernel uses a secret and no program is given it). Nothing
> here is built, in QEMU or anywhere.** Asked by the owner after
> docs/agent.md, section 11, decided that a hosted model's API key is a file of the card: a card that is taken out is
> read by any machine. This says what can be done about that on a Pi 4, what cannot, and in what order. Section 8 is
> what the owner has to decide before any code.

## 1. What there is today

Two secrets are meant to live on the card, and both are its plain bytes:

- `HOSTKEY.BIN`, the board's SSH key. The shell never shows, copies or changes it (`files.secret`) and no program is
  given it (`ksys`). That keeps it from software. It does nothing against a card reader.
- The model's API key (docs/agent.md, section 11, decision 3; not built): a file kept the same way.

"Secure storage" is three different promises, and they have different prices:

| who has what | what they get today |
|---|---|
| software on the board: a tool, a program file, a model told by a note to read the key | nothing, by `files.secret` (the API key: once decision 3 is built) |
| the card, read in another machine and perhaps put back | both secrets, whole |
| the board and its card, switched off | both secrets, whole |
| the board, running, and its serial console | everything: the console is an owner |

The first line is the kernel's rule and stays as decided. This document is about the second and third.

## 2. What a Pi 4 has, and what it lacks

- **No place a secret can be kept that software cannot read back.** No secure element, no TPM. Its one-time-programmable
  memory holds a few hundred bits a customer may write once, read through the firmware's mailbox by whatever kernel is
  started: a secret of the board, not of this kernel.
- **Start-up that is not checked, unless it is turned on for good.** The firmware starts whatever `KERNEL8.IMG` the card
  holds. The Pi 4 can be made to start only signed files; that is burned into the board and never undone.
- **What this kernel has**: ChaCha20-Poly1305, HKDF and SHA-2 in cancho's `std`, already in the image for SSH; a
  generator of random numbers (docs/random.md); memory no program reaches.

So without new hardware there are two things a secret on the card can be tied to: **something the owner has and the
card does not** (section 3), and **something the board has and the card does not** (section 7). They answer different
lines of the table, and neither answers the last.

## 3. The shape: sealed files, opened by the owner after each start

- **A sealed file** is a secret, encrypted and authenticated, under the directory `SEALED` of the card. `SEALED` is a
  kernel's name, as `OLD` is: the shell does not write, copy onto, rename or remove what is under it, `put` does not,
  and no tool or program file is given a name under it, whatever its grants or its row.
- **The key that opens them is never on the card.** It is 32 random bytes the owner makes and keeps on their own
  machine (the *unlock key*). Not a passphrase: `std` has nothing that makes guessing a passphrase slow (no Argon2,
  scrypt or PBKDF2), and 32 random bytes need none.
- **After each start the owner gives it once**: `ssh board unlock < unlock.key`. The kernel keeps it in its own
  memory until `lock`, a restart or a loss of power. Until then the board is *locked*: everything else works, and what
  needs a sealed secret is refused before it begins, with the rule `sealed.locked` and the word `unlock`.
- **A secret is sealed by the board, from input**: `ssh board seal ANTHROPIC.KEY < the-key`. The bytes go from the
  session to memory to the sealed file. They are never a file of the card in the clear, not for a moment.

That last point changes decision 3 of docs/agent.md, which had the owner `put` the key. `put` writes a file, and a file
written over or removed leaves its old bytes in `OLD` until `purge`: a key that was once a plain file is on the card
for good. A secret must never pass through `put` or `write`.

**The price** is the one the owner should weigh: after a power cut the agent cannot reach its model until a person
unlocks. The board answers SSH, runs tools, serves; it says it is locked. That is the human as the source of
authority (docs/ROADMAP.md, "Direction"), and it is also a board that does not come back by itself.

## 4. The file and the keys

`src/sealed.cho`, pure as `inet` and `fat` are: given bytes, it seals or opens or says why not, and no bytes make it
trap. Its vectors come from a second implementation (Python's `cryptography`), never from its own output.

```
SEALED/NAME     8 bytes   "chosseal", then a version byte (1) and three zero bytes
                12 bytes  a nonce, from the generator, new at every `seal`
                n bytes   the secret, ChaCha20-Poly1305
                16 bytes  the tag
```

- The key of one file is `HKDF-SHA256(unlock key, info = "cancho-os sealed 1" + NAME)`: a file moved to another name
  does not open as that name's secret.
- What is authenticated with it: the twelve bytes of the header and `NAME`.
- A secret is at most 4,096 bytes. `NAME` is a short name of FAT.
- A wrong unlock key is a tag that does not match. `unlock` tries every file under `SEALED` and takes the key only if
  all of them open (`sealed.wrong-key` otherwise, and the key is forgotten). On a card with none, the first key given
  is the one: there is nothing to compare it with, and `seal` then makes the first file under it.

## 5. The commands

| line | who | what |
|---|---|---|
| `unlock` (the key as input, 32 bytes or 64 hexadecimal digits) | an owner's key over SSH; the console | the board is unlocked, or `sealed.wrong-key` |
| `lock` | the same | the unlock key is written over with zeros |
| `seal NAME` (the secret as input) | the same, on an unlocked board | `SEALED/NAME` is made, or replaced |
| `sealed` | the same | the names, their sizes, whether the board is locked. Never a byte of a secret |
| `unseal NAME` | **does not exist** | a secret that went in does not come out by the shell |

- An agent's key and a reader's are given none of them. None is a line `BOOT.TXT` may hold. None is askable
  (docs/asks.md): a yes from a second key must not be what opens the secrets.
- The input is taken as a program's is (`ssh host command`, until the client closes its side), into the staging
  memory, which is written over when the command ends. At the console the typing is not shown.
- The unlock key and a secret are never in a line that is kept: not the record, not `said`, not an ask, not the line
  a session's history holds. The record has `seal SEALED/NAME` with the hash of the sealed bytes (never of the
  secret), and `unlock` and `lock` with who and when.
- `seal` over a name keeps the old sealed file in `OLD` as any file's old contents are. It is as secret as the new one.

**Where the unlock key lives.** Four words of the kernel's own memory, not a session's (not in `sshd.word`'s list: it
is the board's, and a session that ends does not take it away). `main` writes zeros there at every start, a warm one
included. A trap in the kernel resets the board (docs/tools.md): the board is then locked, by design.

**Who is given a secret, opened.** As decision 3 has it: program 9, the agent, and nothing else, and only the name its
key's line of `KEYS.TXT` grants (`secret:ANTHROPIC.KEY`, a new word there). `ksys` opens the sealed file into the
program's own block when it asks, as a handle that is read once; the kernel keeps no opened copy. The model's tools
are refused `SEALED` like every other program. What the program does with the bytes is its row's to bound: `net_out`
to the one machine.

## 6. What this holds against, and what it does not

| who has what | with sealed files |
|---|---|
| software on the board | nothing, as before |
| the card, read in another machine | the sealed files and no way to open them: 256 random bits that were never on it |
| the board and its card, switched off or restarted | the same |
| **the card, copied, and a place on the network between the owner and the board** | **the secrets. See below** |
| the card, written to and put back | the secrets, at the owner's next `unlock`. See below |
| the board, running and unlocked, and its serial console | the use of the secrets (the agent can be run), not their bytes by any command; their bytes by anyone who can read the board's memory |
| the owner's own machine | everything: the unlock key and the SSH key are both there |

**The two lines that fail are the same weakness: the card is all the board is.**

1. `HOSTKEY.BIN` is on the card in the clear, and it has to be: it is what lets the owner know the board before
   anything is unlocked. Whoever copied the card can answer as the board. If they can also stand between the owner
   and the board, the owner's `unlock` goes to them, and the sealed files they copied open. No way of sending the
   unlock key fixes that: an impostor who has everything the board has at rest is the board.
2. Whoever can write the card can put a kernel of their own in `KERNEL8.IMG`. It will be given the unlock key at the
   next `unlock`, and can send it anywhere. Nothing on a Pi 4 with unchecked start-up tells the owner.

Both need more than a stolen card: the card copied or changed *and returned*, or the network. A card lost, a board
thrown away, a card sent for repair, an image of the card left in a backup: those are held. Section 7 is what would
hold the rest.

Also not held, and not meant to be:

- **The plain key is in memory while the agent runs**, and goes out in a header of every request (inside TLS). A fault
  of the kernel that shows memory shows it.
- **An old sealed file can be put back** by whoever writes the card (a key the owner had replaced). It opens. What
  makes a replaced key worthless is revoking it where it was issued.
- **The key is the service's as much as the board's.** A key made for this board alone, with a limit on what it may
  spend, that the owner can revoke, is still what bounds the damage. Sealing lowers how often that is needed.

## 7. Later: something the board has and the card does not

Not designed here; named so that section 3 is not mistaken for the whole answer.

- **A secret of the board in its one-time-programmable memory**, read through the mailbox and mixed into every key of
  section 4, and used to seal `HOSTKEY.BIN` itself. A copied card then answers as nobody, and its sealed files need
  the board as well as the unlock key: line 1 above is held. It is a new tag asked of the firmware, which is a
  decision (CLAUDE.md), and a burn that is never undone. The rows and tags are to be read from the firmware's own
  documentation before this becomes a design. It does not hold line 2: a foreign kernel on that board reads the same
  memory.
- **Start-up that is checked** (the Pi 4's signed boot) is what holds line 2, and with a board's secret it could
  replace the owner's unlock for those who want a board that comes back by itself. It is permanent for the board, and
  `install` (docs/build.md, section 9) would have to make signed kernels. A design of its own.
- **A secure element on the I2C pins.** The secret never leaves the chip; but an API key has to be sent, so the
  kernel must be given it in the clear all the same. It buys a limit on tries and a PIN, for a driver, a protocol and
  a part on every board. Last.

## 8. What the owner decided

All five as recommended, on 2026-12-18.

1. **Is a board that waits for a person after every start acceptable?** If the board must come back by itself,
   section 3 is the wrong first step and section 7's first point comes first, with what it does not hold.
2. **The unlock key is a file of random bytes on the owner's machine**, not a passphrase. (A passphrase needs a slow
   hash added to cancho's `std`, designed there first.)
3. **`seal` from input replaces `put` in decision 3** of docs/agent.md.
4. **`unlock` over SSH, knowing section 6's line 1**; or at the console only, until the host key is the board's own
   (section 7). The console needs a person at the cable after every start.
5. **`HOSTKEY.BIN` stays in the clear for now.** It cannot be under the owner's unlock: it is needed before it.

## 9. The order of work

1. `src/sealed.cho` and `tests/sealed_test.cho`: the format, vectors from Python, each refusal, noise that must not
   trap. No kernel in it.
2. `SEALED` as a kernel's name; `unlock`, `lock`, `sealed`; the key in memory. Judge, in QEMU with OpenSSH: a wrong
   key is refused, a reader's and an agent's key are refused each line, and after `restart` the board is locked.
3. `seal`. Judge: the secret's bytes are searched for in the whole image of the card, `OLD` and free sectors included,
   and are not there; Python opens `SEALED/NAME` with the unlock key and finds them.
4. The agent's reading of it (`secret:` in `KEYS.TXT`), with the TLS and Messages work of docs/agent.md, section 11.
   Judge, in `./agentic.sh`: a model told by a file to read the key, by its tools and by its own program, is refused,
   and the frames hold the key nowhere but inside the one TLS connection.
5. On the board.

## 10. What it is not

- Not built, and nothing above was measured.
- Not encryption of the disk: every other file is as readable as before.
- Not a defence of a running, unlocked board against whoever holds it.
- Not a reason to put a key on the card that could not be revoked tomorrow.
