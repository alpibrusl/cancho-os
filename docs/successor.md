# A kernel tried once, kept only if it comes up, and the old one back by itself if not

> **Status: design, nothing built.** Task #117 (epic #105). Sections 1 to 6 are the design; the owner decides
> section 7.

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

## 3. The way back is the firmware's, not ours

The Pi 4's boot chain has a **one-shot flag, "tryboot"**. The kernel sets it through the mailbox (tag `0x00038064`,
`SET_REBOOT_FLAGS`, value 1), tells the firmware a restart comes (tag `0x00030048`, as Linux does), then resets. On that
start, and only that one, `tryboot.txt` is read in place of `config.txt`; the flag is cleared before the firmware
starts, so the next start, however it comes, is a normal one. `tryboot.txt` is `config.txt` with two lines changed:

```
kernel=try8.img
cmdline=trycmd.txt
```

(Not a `[tryboot]` section in `config.txt`: that filter is for `autoboot.txt`. Put in `config.txt` on this board, its
lines were applied on a normal start, flag or not: measured, 5.2.)

`kernel8.img` is never touched by a try. Whatever the tried kernel does, **any reset brings the old one back**: a trap,
a hang the watchdog ends, the power cut by hand. The way back does not depend on the new kernel being right. It
depends on the boot chain, which is not ours, and on the watchdog being wound before the new kernel can hang (4).

The Pi 3's firmware has no such flag: `try` refuses there and says why. The Pi 5's is another path (`autoboot.txt`),
not in this document.

## 4. The design

**`try PATH SHA256`.** The same authority as `install` (the console, an owner's key; an agent's key asks). It:

1. checks the file's SHA-256 against the one typed, as `install` does; a wrong one changes nothing;
2. copies it to `TRY8.IMG` with `put`'s writer (read back, hashed again);
3. writes the record's line `try <hash> from <the running kernel's hash>`;
4. sets the tryboot flag, and resets as `restart` does.

**The tried kernel, from its first instructions.** It knows it is on trial from the command line the firmware hands
it, which `tryboot.txt` names (`trycmd.txt`, one word: `try`; to be confirmed once a try starts, 5.2). Then:

- **It winds the watchdog at once**: 16 s, the register's longest. Everything after that is under it.
- It keeps the watchdog fed **only while it is on its way up**, and stops feeding it at a deadline (60 s from the
  start, a constant of the kernel: nothing from the network or the card moves it).
- **Up** means, all of them: the card's file system read, the record's chain whole, the network up, SSH listening,
  and a line `try up` in the record. A check that fails is a reset, at once, with no line kept.
- Up, it makes itself the kept kernel: `TRY8.IMG` becomes `KERNEL8.IMG` by `install`'s writer, the old one to `OLD`,
  the line `kept <hash>`; then it stops the watchdog.

**The old kernel, after a try that did not keep.** At its start it reads the record. A last `try` with no `kept`
after it means the board came back: it writes `back <old hash>: <new hash> did not come up (the last line it wrote:
...)`, moves `TRY8.IMG` to `OLD`, and says so on the console and in `versions`. A try is never made twice by itself.

**What is not decided by a model.** The hash is the owner's word, as for `install`. An agent may ask for a try; it
cannot decide what "up" means, set the deadline, or keep a kernel the checks did not keep.

## 5. Shown how

### 5.1 In QEMU, in CI on both backends

QEMU loads the kernel itself, with no firmware, and its `raspi4b` resets at once, with no countdown. So the test
plays the firmware, from what the machine shows, not from what the kernel writes:

- `-d unimp` logs the mailbox's unknown tags: the line for `0x00038064` is the flag being set. The test starts the
  next QEMU with `TRY8.IMG` taken off the card if the flag was set, `KERNEL8.IMG` otherwise.
- The watchdog's 16 s is the test's: a QEMU that has not reset in 16 s after the deadline is stopped and counted as
  a reset.

Cases, each judged by the record's checker, `fsck.fat` and the card's files by `mtools`:

| tried | shown when |
|---|---|
| a good kernel (this one, rebuilt with another version) | `try up`, `kept`; `KERNEL8.IMG` is the new image byte for byte; the next start is the new one |
| a kernel that traps at once | the next start is the old one; `back` with the new hash; `TRY8.IMG` in `OLD` |
| a kernel that hangs before up | the same, after the deadline |
| a kernel that comes up without the network | the same: a check that fails |
| a wrong hash | nothing written; no flag set |
| an agent's `try` with no owner's yes | an ask; nothing written |

### 5.2 On the real Pi 4

1. **The firmware, first and alone.** With this kernel: does the board's bootloader take the flag, does `tryboot.txt`
   apply once, and how does the tried kernel know where it came from. Nothing else is built until this is measured.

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
   (`/chosen/bootloader`), which this kernel does not read. **The next step is the owner's:** from Raspberry Pi
   OS on another card, `vcgencmd bootloader_version`, and `rpi-eeprom-update` if it is old; then this table again.
2. The four tries of 5.1 on the board, from the Mac (`try` over SSH): the console and the record after each.
3. A kernel that hangs **in the firmware** (a file the firmware refuses): what the board does. If the firmware waits
   forever, that is the case section 6 cannot cover, and it says so.

## 6. What it will not show

- A kernel that hangs before its first instructions wind the watchdog, or that the firmware itself will not start:
  the watchdog is not wound yet. The hash checks make a damaged file unlikely; a kernel that is wrong from its first
  instruction is still a person's to mend.
- That the new kernel is good: only that it came up by the checks of section 4 and that a bad one does not keep.
- The Pi 3 and the Pi 5.

## 7. For the owner to decide

1. **The deadline**: 60 s proposed. The board's own build is not part of it.
2. **What "up" checks**: section 4's list. More checks keep fewer kernels.
3. **`install` stays** for the case `try` cannot reach (the Pi 3, a card mended elsewhere). Proposed: yes, and `try`
   is what an agent can ask for.
4. **Steps**: 5.2.1 on the real board first (no code but the flag and a reset), then 5.1 in CI, then the rest of
   5.2.
