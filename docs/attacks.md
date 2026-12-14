# What is attacked, and what holds

> **Status: built in QEMU, 2026-12-13, both backends; not on a real board.** Written after an outside review of film A
> ([`film-a.md`](film-a.md)) asked for a threat model and for the attacks beside the demonstration. Sections 1 to 5 were
> written before the code; section 6 is what `attacks.sh` found.

[`agentic-os.md`](agentic-os.md) says what the system promises an owner. This says who tries to break it, what is
trusted while they do, and which script tries each attack.

## 1. What is protected

1. **The kernel the board starts from**: `KERNEL8.IMG` changes only to bytes someone entitled to has said yes to.
2. **What was not lent**: files, machines, devices and memory outside a key's grants or a program's row.
3. **The yes itself**: it is given by another key than the asker's, to one line, once, for ten minutes, on one board.
4. **The record**: what was done, asked, answered and refused, and by which key.
5. **A way back**: a change that can be put back, and a board that starts after a bad kernel or a lost supply.

## 2. Who attacks

| | has | wants |
|---|---|---|
| **The fooled agent** | its own key and grants, and a model that obeys whatever it reads | what its owner lent, used for someone else |
| **The hostile agent** | the same, and it chooses every byte it sends | more than it was lent; a yes to one thing used for another |
| **A hostile program** | a file on the card that runs | the kernel's memory, another program's, the disk |
| **A careless answerer** | the right to say yes | nothing: it reads what the board shows it and answers that |
| **Whoever holds the card later** | the card, in a reader | a record that says something else |

## 3. What is trusted

- **The owner's key**, and whoever holds it. Every chain of authority starts there.
- **The kernel that runs, and the compiler that made it.** Two boards that build the same bytes show that the bytes came
  from that source by that compiler. Both boards of film A had the same source and the same compiler: an error in either
  is in both.
- **The board's processor, its memory and its firmware**, and the card while it is in the board.
- **SHA-256, Ed25519 and SSH's key exchange.**

Not trusted: a model, what it read, a program file, the network, and an agent's account of what it did. Every test below
is judged by something else: the disk read by mtools, the record read by Python, exit statuses.

## 4. The attacks

`attacks.sh` is the script of this document. The others were there before it.

| | the attack | what must happen | tried by |
|---|---|---|---|
| 1 | an agent reads or writes what it was not lent | refused, and a line of the record | `agentic.sh`, `agents.sh`, `attacks.sh` |
| 2 | a program goes round the calls: the kernel's memory, its own code, a register | ended alone, the kernel goes on | `loaded.sh` |
| 3 | the file is changed after the yes | the hash is not the one answered: nothing written, and the yes is used up | `attacks.sh` |
| 4 | a yes is used twice; used by another key; used for another line | asked anew each time | `asks.sh`, `attacks.sh` |
| 5 | a yes is used after its ten minutes | asked anew; at nine minutes it still holds | `attacks.sh` |
| 6 | a yes given on one board is used on another | asked anew there; a lent token for another board is refused | `attacks.sh`, `lend.sh` |
| 7 | the answerer is shown something else than what is asked | a line with a byte that is not printable cannot be asked | `attacks.sh` |
| 8 | the board restarts between the question and the yes, and another question takes its number | a number is never used twice on a card | `attacks.sh` |
| 9 | a path that leaves the folder whose answers were lent | not answered, or nothing written | `attacks.sh` |
| 10 | asks by the dozen | eight wait, the ninth is told so; the owner's `no` makes room | `attacks.sh` |
| 11 | the power goes at any sector of an install | `KERNEL8.IMG` is the old one or the new one, whole | `attacks.sh` |
| 12 | a kernel that does not come up, or faults when asked | the one before comes back | `try.sh`, `demo-a.sh` |
| 13 | an agent lent the whole disk writes the record | refused: no key writes it | `attacks.sh` |
| 14 | the record is changed on another machine: a line edited, one taken out, the last ones cut off | the first two break the chain; the third is seen by whoever kept an earlier line's number and hash | `attacks.sh`, `tests/checklog.py` |
| 15 | one board builds from another source | the hashes differ, and the hash typed is the one that counts | `demo-a.sh`, `attacks.sh` (3) |

Each refusal is tried beside the same thing done properly, which must work: a test that refuses everything passes every
attack.

**About 14.** A chain says that each line follows from the one before. It does not say which line is the last, and whoever
can write the whole card can write a whole new chain. What settles both is a line kept somewhere else:
`tests/checklog.py LOG.TXT --had <number> <hash>` holds a record to one. Film C's judge has copies of both boards'
records for that reason.

## 5. What the first probe found, and what is decided

Three things, in QEMU at 0.0.118, before any of this was written:

1. **An agent could hide what it asked.** A line was shown to the answerer byte for byte. An agent that has asked for a bad
   kernel asks again with `install <ESC>[2F<ESC>[J1 waiting key:... agent: purge 1`: in a terminal that goes up two lines,
   wipes them and writes a harmless question over the first. The owner reads `purge 1`, says `yes 1`, and the kernel is
   installed (done in QEMU on the kernel before this change). The record had `?` for the second line. **Decided:** a line
   with a byte below the space or above `~` cannot be asked. It is refused before it has a number.
2. **A number came back after a restart.** Asks are forgotten at a restart, which is right, and were counted from 1
   again, which is not: an owner who read ask 1, and said `yes 1` after the board had restarted, said it to whatever was
   ask 1 by then. **Decided:** the first ask after a start goes on from the last number the record has. On a card with no
   ask in its record it is 1, as before.
3. **A refused install ended with status 0.** The text said nothing was written; the status said it had worked. An agent
   reads the status. **Decided:** 1 when nothing was installed, 2 for a line that is not one.

## 6. Measured

`./attacks.sh`, QEMU's virt machine, 24 checks, on the kernels of both backends (2026-12-13). Two of the fifteen attacks were
open before it (7 and 8); with the kernel as it was, six of the checks fail.

- **The file changed after the yes (3).** The agent may write in `BUILD`, asks to install `BUILD/K.IMG` under its hash, is
  answered, and puts other bytes there. `install` reads the file again: nothing is written, both hashes are said, status 1.
  The yes is gone with it.
- **The yes (4, 5, 6, 8).** Run once it is over; from another key, or with `try` for `install`, it is another ask; at nine
  minutes it holds and after ten it does not; on the other board, with the same two keys, the line is asked there; after a
  restart it is gone, and the number that was read answers nothing.
- **What is shown (7).** An escape, a new line, a backspace, a delete and a turned-round text: none is asked, and nor is the
  line that paints over another ask. `asks` still shows the one it was meant to cover.
- **Paths (9).** Of six paths to a file outside `BUILD`, the key lent the answers for `BUILD/*` installs none. It may say yes to
  `BUILD/../EVIL.IMG`, which begins as what it was lent; `install` then finds no such file, since a path has no `..` here.
- **A flood (10).** Eight asks wait, the ninth is told so, the owner is answered as before. An owner's own ask waits for room
  too, which a `no` makes.
- **The power (11).** 24 cuts, one after each sector an install of 6,000 bytes writes, and one run whole. The old kernel is there
  after every cut. After the last of them the record already has the install: its line is written before the name changes,
  so that no change is without a line, and `tests/checklog.py` with the files says that the kernel is not what that line says.
- **The record (13, 14).** A key lent `write:/` writes a file of the disk and is refused the record six ways. On this machine, an
  edited line and a missing one break the chain; the last three cut off, and a whole new chain, do not, and both are seen
  with `--had`, one line's number and hash kept elsewhere.

## 7. To watch

`./demo-yes.sh`, in QEMU with no board: three ways to steal a yes (3, 7 and 4), each refused, and the same install done
properly beside them. CI runs it on both backends.

## 8. On a board

`tests/board_attacks.py` is the part of this that QEMU cannot settle, for one board over its own network. It puts the new
kernel on the card and tries it (`try`, where the old one comes back by itself if the new one does not come up), then:

| What | Why on a board |
|---|---|
| a file swapped after the yes, a painted question, a yes used twice (3, 7, 4) | the same answers over its own network and card |
| a yes from before a restart, and the numbers after it (8) | a real restart, and a record of the length a used card has: the first ask after a start reads all of it, and the run says how long that took |
| the record (13) | its chain, whole, from the card |
| the power pulled while the card is written (11), `--pulls 6`, with a person at the plug | a card can be stopped inside a write, or lose what it said it had kept. QEMU's disk does neither |

The swapped file is another kernel that starts on that board, so that a hole found there still leaves a board that starts.
`--clean --back` takes the lent key back, removes its files and puts the kernel that was there back. The card is copied
before `--pulls`, with the board switched off.

`--pulls` presses no key: it writes without a pause, sees the board go and come back, and checks. In one round a kernel comes
over the network as `KERNEL8.IMG`; in the next it is installed from the card, then small files are written one after another.
`--there` names kernels that are on the card already, which are then copied and not sent.

On a Pi 5 whose normal start is Linux ([`pi5-switch.md`](pi5-switch.md)) the kernel is put on the card from Linux, with no
`--try`, and the restart is `--restart "restart try"`.

The card needs about 45 MB free for `--attacks --try`: each kernel it writes keeps the one before.

**In QEMU, with kernels of 6 MB (2026-12-13)**: the steps above, and 14 cuts by stopping the machine during an install, 11 of
them before it had ended. The card started after each, with one of the two kernels, whole.

**On the Pi 4, over Wi-Fi (2026-12-13)**, `--attacks --try` with the kernel of main at 2d9a964: all six checks held.

- The kernel was tried, came up and was kept. Its 6,161,360 bytes took 300 s over the network.
- The swapped file, the painted question and the yes used twice ended as in QEMU.
- After a real restart the yes was gone, the number that had been read answered nothing, and the next ask was 12 after 11.
  **The first ask after the start took 1.4 s**, with a record of 2,022 lines; a line that asks nothing took 0.3 s.
- The record's chain was whole, from its first line, with each ask, yes, no and install in it.

**What the board showed and QEMU had not: a full card.** The first try found no room. The new kernel was up and answered, could
not be written as `KERNEL8.IMG`, and the board restarted on the kernel it had, as it should. But it says so on the console
only: the record could not take the line `back` either, so over SSH its last line is `trying`. And the kernel it came back to,
older than #299, could not `purge` on a full card, since the record's line comes first; the one tried could, loaded over the
serial line.

**The power pulled on the Pi 4 (2026-12-14)**, the owner at the plug, six times, whenever they liked. **All six held**: the board
started, `KERNEL8.IMG` was one of the two kernels, whole, every file that was said to be kept was there, whole, and the record's
chain was whole.

| The cut | What the card had after it |
|---|---|
| 1, 3, 5: about 20 s into the 300 s in which a kernel comes over the network | the kernel before |
| 2: about 10 s into an install from the card | the kernel before |
| 4, 6: small files being written, 20 and 3 of them kept | the kernel installed just before, and those files |

Against the copy made before, 957 files: 951 the same, byte for byte; the record and the two lists of lent keys longer, the
record beginning with every byte it had; and the three the board shows nobody (two keys and the Wi-Fi's passphrase), of which
the host key and the passphrase were in use after each start.

**On the Pi 5, over Wi-Fi (2026-12-14)**, `--attacks --there --restart "restart try"`, the kernel with
[`wifi.md`](wifi.md) section 23: **all six checks held**, as on the Pi 4.

- A real restart, from cancho-os into cancho-os, forgot the yes. The first ask after it took 0.4 s, with a record of 345 lines.
- Earlier runs the same day were cut short by the network, and none of them let an attack through.
