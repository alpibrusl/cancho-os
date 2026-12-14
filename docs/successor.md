# A kernel tried once, kept only if it comes up, and the old one back by itself if not

> **Status: 5.1 built** (`try`, `src/trial.cho`, the boot stub's try; `try.sh` in CI on both backends). 5.2 steps 2
> and 3, on the board, are next. Task #117 (epic #105). Section 8 says where the build differs from sections 4 and 5;
> section 9, the watchdog fed in long waits and the deadline of 180 s, found on the board.

## 1. What is asked

#117, "shown when":

- An agent proposes a change to the kernel's source; the board builds it; a second machine's build has the same
  hash; a person says yes to that hash; the board runs it.
- A kernel that does not boot (made on purpose) is tried once, and the board comes back on the old one and says what
  happened.
- Twice in a row: a kernel builds its successor, which builds its own.

This document is the middle line: **trying a kernel and coming back**. The first and third need it; the rest of them
(an agent's change, the build on the board, the second builder) is docs/build.md.

## 2. What there is

- `put` and `install PATH SHA256` (docs/update.md, docs/build.md 9) make a file `KERNEL8.IMG` only under the hash
  given: read back from the card, hashed twice, the old one in `OLD`, a line in the record. An agent's `install` is
  an ask that an owner answers.
- `restart` (docs/restart.md) resets the board with the power block's watchdog, which the kernel otherwise never
  winds.
- **Missing**: the board starting a kernel it has not kept. Today `install` then `restart` puts all of the board on
  the new image: if it does not come up, the card must be mended on another machine.

## 3. The way back: the firmware only ever starts the kept kernel

The firmware starts `KERNEL8.IMG` at every start, and a try never changes it. **A try is the kept kernel starting the
new one itself**, the way `load` and `go` start a kernel sent over the serial line (docs/load.md): the image in
`stage`, a mark and its length in front, a fault on purpose, and the boot stub copies it over the running kernel and
jumps to it. That path is built and has started kernels on the real Pi 4 many times (`run-send.sh`).

So **any reset during a try brings the kept kernel back**: a trap, a hang the watchdog ends, the power cut by hand.
The way back depends on nothing the new kernel does, and on no flag of the firmware's.

(First the firmware's own one-shot flag, "tryboot", was tried: section 5.2 step 1. On the bench's Pi 4, a revision
1.1, the flag is taken and reads back, but the start after it is the normal one: its EEPROM bootloader must keep the
flag, and could not be checked or updated without another card. The way chosen here needs neither, and works on a
Pi 3 too.)

## 4. The design

**`try PATH SHA256`.** The same authority as `install` (the console, an owner's key; an agent's key asks). It checks
the file's SHA-256 against the one typed, as `install` does (a wrong one changes nothing), copies it to `TRY8.IMG` with
`put`'s writer, writes the record's line `try <hash> from <the running kernel's hash>`, and restarts.

**The kept kernel, at its start.** Before the network, USB or anything else, it reads the record. A last `try` with
nothing after it is a try to make now: it writes `trying <hash>`, reads `TRY8.IMG` into `stage`, hashes it there (it
must be the hash of the `try` line), **winds the watchdog** (16 s, the register's longest) and starts it. So the new
kernel starts from a board the firmware has just started, touched only by the SD card's reads.

A last `trying` with nothing after it means the try did not come up and the board was reset: the kept kernel writes
`back <its hash>: <the new hash> did not come up`, moves `TRY8.IMG` to `OLD`, and says so on the console and in
`versions`. A try is never made twice by itself.

**The tried kernel.** It knows it is on trial from that last `trying` line. It feeds the watchdog **only while it is on
its way up**, and stops at a deadline (180 s from its start, section 9, a constant: nothing from the network or the card moves it).
**Up** means, all of them: the card's file system read, the record's chain whole, the network up, SSH listening. Up,
it writes `try up`, makes `TRY8.IMG` the kept kernel by `install`'s writer (`KERNEL8.IMG`, the old one to `OLD`, the
line `kept <hash>`), and stops the watchdog. A check that fails is a reset, at once.

**What is not decided by a model.** The hash is the owner's word, as for `install`. An agent may ask for a try; it
cannot decide what "up" means, set the deadline, or keep a kernel the checks did not keep.

## 5. Shown how

### 5.1 In QEMU, in CI on both backends

A reset in QEMU starts the `-kernel` image again, which is the kept kernel: as on the board. QEMU's Pi resets the
moment its watchdog is started, without counting (base.cho, `watchdog`), so in QEMU the kernel does not wind it and the
test plays its 16 s: a QEMU that has not reset 16 s after the deadline is stopped and started again with the same
`-kernel` and the same card.

Cases, each judged by the record's checker, `fsck.fat` and the card's files by `mtools`:

| tried | shown when |
|---|---|
| a good kernel (this one, rebuilt with another version) | `try up`, `kept`; `KERNEL8.IMG` is the new image byte for byte; the next start is the new one |
| a kernel that traps at once | the next start is the old one; `back` with the new hash; `TRY8.IMG` in `OLD` |
| a kernel that hangs before up | the same, after the deadline |
| a kernel that comes up without the network | the same: a check that fails |
| a wrong hash | nothing written; no restart |
| an agent's `try` with no owner's yes | an ask; nothing written |

### 5.2 On the real Pi 4

1. **The firmware's flag (done, and not used).** Does the board's bootloader take the one-shot "tryboot" flag, so
   that the firmware itself starts the new kernel once (`tryboot.txt` in place of `config.txt`).

   **Measured (2026-12-08), the bench's Pi 4 (revision 1.1, `c03111`), `tryboot` and `tryboot now` at the console
   (two images that differ only in their banner):**

   | what | result |
   |---|---|
   | `[tryboot]` with `kernel=try8.img` in `config.txt`, a normal `restart` | the board started `try8.img`: the section applied with no flag (the filter is `autoboot.txt`'s) |
   | `tryboot.txt` instead, a normal `restart` | `kernel8.img`; reboot flags 0 |
   | `tryboot now`: tag `0x38064` set to 1 | taken; read back (tag `0x30064`) as 1 |
   | the same, and tag `0x30048` (a restart comes) before the reset | answered; the start after it was `kernel8.img` again, flags 0 |
   | the command line the firmware hands the kernel | the firmware's own words and `config.txt`'s; on a try, `trycmd.txt`'s would follow |

   **So the flag is taken but not acted on, on this board.** Its revision is 1.1: there the reset cuts the power
   supply too, and the documentation says the bootloader keeps the tryboot state in its EEPROM, which must not be
   write protected. Either this board's EEPROM bootloader is older than tryboot, or it cannot write its EEPROM. Not
   known yet: the bootloader's version is in the device tree the firmware hands the kernel
   (`/chosen/bootloader`), which this kernel does not read. **So the way back is section 3's**, which needs no flag.
2. The tries of 5.1 on the board, from the Mac (`try` over SSH): the console and the record after each.
3. The watchdog wound before the jump, with a kernel that hangs at once: the board back on the kept one within 20 s.

## 6. What it will not show

- A kept kernel that does not start: `KERNEL8.IMG` is only ever a kernel that came up once, as a try.
- That the new kernel is good: only that it came up by the checks of section 4 and that a bad one does not keep.
- A start by the firmware of the new kernel before it is kept: a try starts from the kept kernel's hands, after the SD
  card's reads. What only a cold start shows is seen at the first start after `kept`.
- The Pi 5.

## 7. For the owner to decide

1. **The deadline**: 60 s proposed, 180 s since section 9. The board's own build is not part of it.
2. **What "up" checks**: section 4's list. More checks keep fewer kernels.
3. **`install` stays** for a card mended elsewhere. Proposed: yes, and `try` is what an agent can ask for.
4. **Steps**: 5.1 in CI first, then 5.2 steps 2 and 3 on the board.

## 8. As built (5.1)

- **`try PATH SHA256`** is `install`'s command (`src/install.cho`), and its authority (`asks.cho`: an agent's key asks, an
  owner's key and the console do not). It writes `TRY8.IMG` with the line `try`, whose `contents` is the hash, and
  restarts in half a second, as `restart` does. A wrong hash, or no such file, writes nothing and does not restart.
- **The kept kernel, at the start of its shell** (`trial.start`, before BOOT.TXT, the network and USB): the record's
  last line is read. `try` last: the line `trying TRY8.IMG <hash>` (the hash in its `from` field), `TRY8.IMG` read into
  the stage and hashed there, the watchdog wound (a Pi: 16 s) and the kernel started by the boot stub's `chain`, as
  `go` starts one, with the mark `cantry`. `trying` last: the line `back TRY8.IMG <hash>`, and the console says so.
  `TRY8.IMG` stays where it is (the record says what became of it); the next `try` puts it in `OLD`.
- **How the tried kernel knows**: the boot stub writes the stage's last word at every start, `triedone` when `chain`
  was given the mark `cantry`, 0 otherwise. So a word left in memory by a try never says it of a start by the
  firmware or by QEMU.
- **The tried kernel**: `trial.start` sets its deadline (60 s from there) and keeps the hash of the `trying` line. While
  the shell waits it has a turn each second (`trial.due`, `trial.tick`): up is the network up and SSH listening on
  port 22; then `TRY8.IMG` is written as `KERNEL8.IMG` by `put`'s writer under that hash (the line `kept`), the stage's
  word cleared and the watchdog stopped. Past its deadline, a reset. Between the two, on a Pi, the watchdog fed.
  A fault while on trial is a reset at once (`kernel_with`), not the halt a fault is otherwise in the first ten seconds.
  The card's file system read and the record's chain whole are checked by the writer that keeps it.
- **A reset on QEMU's virt machine**, which has no watchdog: the mark `canreset` and a fault, and the boot stub calls
  PSCI's `SYSTEM_RESET` (`hvc`), which QEMU answers by starting `-kernel` again. Only a try asks for it there.
- **`try.sh`** (CI, both backends): the cases of 5.1, each on a new volume, judged by the console, by `tests/checklog.py`
  (`try` and `kept` are writes it checks), by the bytes `mtools` reads back and by `fsck.fat`. A kernel kept is not
  started from the card in QEMU: QEMU starts `-kernel` at every start; that is the board's to show (5.2).

## 9. On the real Pi 4: the watchdog in a long line, and a longer deadline

**Found (2026-12-10)**, trying `main`'s kernel on the bench Pi 4 three times: each try went back to the kept kernel,
and none said `is not up after 60 s`. The console showed the tried kernel running `BOOT.TXT` (pci, usb, the screen,
Ethernet, then `net wifi join`), and starting again with no word just after `wifi: joined`. There the kernel asks for an
address (`network.net_dhcp`): two asks, each waited for up to 5 s for an offer and 5 s for the answer, which this network
did not give at once. The watchdog counts 16 s at most, and the tried kernel fed it only between lines (`trial.tick`,
from the shell's loop). The Wi-Fi brought up and an address unanswered are more than 16 s in one line, so the watchdog
reset the board; and `net ssh on`, which "up" needs, is the last line of that `BOOT.TXT`, after more than a minute.

**The design.**

- **Fed in the long waits.** `trial.alive` winds the watchdog again when the kernel is on trial and its deadline has
  not passed, and does nothing otherwise. It is called inside the waits that can last longer than 16 s in one line:
  each turn of `net_dhcp`'s waits for an offer and for an answer (a `net dhcp`, a join's, or the renewal the shell makes
  while it waits), and before each bring-up of the Wi-Fi chip in `net wifi join`.
- **A hang is still a reset.** Past the deadline `alive` feeds nothing, so a kernel on trial is reset at most 16 s
  after its deadline, whatever it is doing. The waits end by the counter, which a hang does not stop.
- **Kept: the watchdog stopped for the write.** Once up, `keep` writes `TRY8.IMG` as `KERNEL8.IMG`, 6 MB a sector
  at a time, which is longer than 16 s on the board: the second try of this section was up (`net ssh on` answered)
  and was reset in that write, with no `kept`. So `keep` stops the watchdog first and says so on the console. The
  writer points `KERNEL8.IMG` at the new bytes only once it has read them back, so a reset or a power cut before that
  leaves it as it was, and the record's last line, `trying`, brings the kept kernel back at the next start. A hang
  in the write is no longer ended by the watchdog: the power cut by hand does it.
- **The deadline is 180 s**, a constant as before: what the bench board's `BOOT.TXT` takes to reach `net ssh on`,
  over a minute, with room. Nothing from the network or the card moves it; an agent cannot set it.
- **QEMU** has no watchdog (`virt`), and QEMU's Pi resets the moment its watchdog is started: `try.sh` shows the
  deadline (a kernel with no network, reset after 180 s) and that nothing else changed. That the watchdog is fed in a
  long wait is shown on the board: a try of a kernel whose `BOOT.TXT` joins the Wi-Fi, kept.

## 10. A line answered before it is kept

**Found (2026-12-13)**, in film A's second take on the real Pi 4 ([`film-a.md`](film-a.md)). The kernel with a mistake
made on purpose was to fault while it came up, as it had in QEMU. The bench board's `BOOT.TXT` has no line that reaches
the faulty function, so the network came up, SSH listened, and the kernel was kept. It then faulted at each `about`, and
the board restarted on it each time. The owner's `install` of the kernel before it mended the card, over SSH.

**The design.** "Up" was two facts about the network. Now the tried kernel also answers a line: once the network is up and
SSH listens, its shell asks itself `about`, the way a typed line is run, and only then is it kept.

- **A fault while it answers is a fault on trial**: a reset at once, and the kept kernel back (section 8).
- **A hang while it answers** is the watchdog's, at most 16 s later: nothing feeds it inside the line.
- **One line, a constant**, which nothing from the network or the card chooses, and which changes nothing. It goes through the
  shell's own path, so what every command needs is used once before a kernel is kept.
- **What it says**: that the kernel came up and answers. A fault in another command is that command's, and is found by
  whoever runs it; the kernel before is in `OLD`, and `install` puts it back.

**`trying` is looked for, not only last.** The kept kernel knew a try had failed by finding `trying` as the record's last
line. A kernel that comes up before it faults writes lines of its own (the time it believed, a file an agent read), so
the kept kernel came back and wrote no `back`. It now passes over such lines, 256 at most, to a `trying` with no `try`,
`kept` or `back` after it. A `try` still has to be the last line to be started.

**Shown by** `demo-a.sh` (CI, both backends): its bad kernel comes up whole and faults only when it answers `about`. And by
film A on the real Pi 4.

## 11. Room to keep it

**Found (2026-12-13)** on the bench Pi 4, whose card was nearly full ([`attacks.md`](attacks.md), section 8). `TRY8.IMG` took the
last of it. The new kernel came up and answered, could not be written as `KERNEL8.IMG`, and the board restarted on the kept
one, as it should. But only the console said why: the record had no room for the line `back`, so over SSH the try looked
unfinished.

**The design.** A try writes the kernel twice, and what each name held stays in `OLD`. So `try` counts the free clusters first:
twice the file, and 64 more for the record's lines and the folders. With fewer it is refused with status 1, the room it needs
and the room there is; nothing is written and the board does not restart. The count stops once there is enough, so a card with
room is asked little. An agent's `try` is asked as before, and refused when its yes is used.

**Shown by** `try.sh`: a card one cluster short is refused and left as it was; a card with exactly that room keeps the kernel.
