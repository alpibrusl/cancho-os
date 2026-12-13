# The SD card

> **Since 2026-11-27** the shell has no `write` and no `append`. A file's contents are written by cancho-tools' `write`,
> built into the kernel: `write --create --stdin NAME`, or `--if-sha256 HEX` for a file that is there, then the text and
> Ctrl-D at the console, or the text as the command's input over SSH ([tools.md](tools.md)). It goes through the same
> writer: the old contents to `OLD`, a line in the record. Where a table below says `write NAME text` or `append`, that
> is what was typed when it was measured.

> **Status: built, and run on a real Pi 4** (one board, one card, one session, 2026-11-26) and in QEMU as
> a Pi 3 and a Pi 4. `src/sdcard.cho`, 270 lines. It reads and writes one sector at a time, which is all
> [`storage.md`](storage.md) asks of a disk; everything above it (FAT, versions, the record) is the code
> that already ran on QEMU's `virt` disk, unchanged.

## What it is

A Pi's card slot is behind a standard controller (SDHCI: the SD Host Controller specification, version
3). On a Pi 4 it is the one at `0xfe340000`, which the board's documents call `emmc2`. The driver does
what the specification says and nothing more:

1. The controller is reset, the card is given power at 3.3 V, and the clock is set to 400 kHz or less.
2. The card is brought up with the commands every card takes: `CMD0`, `CMD8`, `ACMD41` until it says it
   is ready, `CMD2`, `CMD3`, `CMD9` (how big it is), `CMD7`. Then the clock goes to 25 MHz.
3. A sector is read with `CMD17` and written with `CMD24`: one block a command, the 512 bytes moved
   through the data register four at a time.

One data line, no DMA, no interrupts, no faster modes: the slowest way a card has, chosen because it has
the least to get wrong. Both kinds of card are handled: one that counts in bytes (2 GB and under, which
is what QEMU's is) and one that counts in sectors (every card sold now, and the real one).

**Nothing waits for ever.** Every wait is a count of turns, as in the virtio-blk driver, because the
driver holds no clock. A card that is not there fails at the sixth step and `disk` says so.

**The card is looked for the first time a disk is wanted**, not at boot: a kernel that could not start
its card must still reach its shell.

## What the kernel may touch for it

- The `vio` capability, which already held the virtio slots and the Pi 4's Ethernet card, gains the two
  controllers' registers: `0x3f300000..0x3f300100` and `0xfe340000..0xfe340100`. `docs/authority.txt`
  has the new bound, and that is the whole change to it.
- **A fourth question to the firmware.** The controller does not say how fast its own clock runs, and
  the divider is wrong without it. The firmware knows (tag `0x30002`, clock 12 on a Pi 4 and 1 on a
  Pi 3), and is asked once at boot. It is a question: the kernel still sets nothing through the mailbox.
- The card's signal voltage is left as the firmware set it when it loaded the kernel (3.3 V). Changing
  it is a firmware *set*, which the faster modes would need and this driver does not.

## Measured

In QEMU (version 11 here), the same FAT16 image `storage.md` uses, as a card:

| machine | what | result |
|---|---|---|
| `raspi3b` (the card is on the controller at `0x3f300000`) | `disk`, `ls`, `sum BIG.BIN`, `cat HELLO.TXT` | "an SD card of 32768 sectors (16 MB)"; the 10 files; the checksum macOS gives the file |
| `raspi3b` | `write`, `write` again, `copy` (300,000 bytes), `remove`, `purge`, `record` | macOS's `fsck_msdos -n` finds nothing wrong; the copy is the original byte for byte; Python finds the record whole |
| `raspi4b`, the card attached to `emmc2` by hand | `disk`, `sum BIG.BIN`, `cat HELLO.TXT` | the same |

QEMU's Pi 4 puts its card on the *other* controller, where a real Pi 4 has its Wi-Fi; `-device
sd-card,bus=main-system-bus/generic-sdhci/sd-bus` moves it to where the real board has it. CI's QEMU has
no Pi 4 at all, so CI runs the Pi 3.

On the real Pi 4 (4 GB), with the card it boots from, a 128 GB card whose first partition Linux made:

| what | result |
|---|---|
| `disk` | "an SD card of 249737216 sectors (121942 MB); a FAT32 volume at sector 8192, 516190 clusters of 512 bytes" |
| `ls` | 43 files: the firmware's, and the kernel the board had booted from |
| `sum CONFIG.TXT` | 404 bytes, the Adler-32 this repository's `board/config.txt` has |
| `write TEST.TXT ...`, then `cat` | "written: 45 bytes", and the text back |
| `write TEST.TXT` again, `versions`, `cat OLD/00000001.V` | the first text, kept |
| `net ssh on` | "ssh host key (new, and kept on the disk as HOSTKEY.BIN)" |
| the kernel started again (loaded over serial), `net ssh on` | "read from the disk: the same as before the restart", and the same key |
| a Mac logs in with OpenSSH and writes a file | written; the record's line names the key by the digits `ssh-keygen -l` gives |
| the same key asks to `purge` | "taken at the serial console only" |
| `cat LOG.TXT`, fetched over SSH and checked by Python | 4 lines, each following |
| `sum START4.ELF` (2,228,800 bytes) over SSH | 4.0 s: about 550 KB a second |
| `copy START4.ELF S4COPY.ELF` | 18.9 s, about 118 KB a second; the copy has the original's checksum |

## Judged by another system

The card was then moved to a Pi 5 running Linux, which had no part in writing it:

| what | result |
|---|---|
| `fsck.fat -n` (dosfstools 4.2) | "347 files, 104982/516190 clusters"; nothing wrong with the table or the directories. It reports the volume's "not properly unmounted" flag, which Linux had already reported for this card before the kernel first wrote to it |
| the three small files and the version, read by Linux | the text the kernel wrote |
| `cmp` of the 2.2 MB copy with the file it was copied from | the same, byte for byte |
| `tests/checklog.py` on `LOG.TXT`, with the files beside it | 5 lines, each following; the three files hold what their lines say |

## Turned off and on

The same visit to the other machine put this kernel on the card as `kernel8.img`. Back in the Pi 4,
with the power cut and restored:

| what | result |
|---|---|
| the board, alone | the firmware loaded the kernel from the card: `about` says 0.0.27 |
| `disk`, `record` | the card, and "5 lines, each following" |
| `net ssh on` | "read from the disk: the same as before the restart", and the key of the first session |
| `sum KERNEL8.IMG` over SSH | 368,832 bytes, and the Adler-32 Python gives the file that was copied there |

## Speed (2026-11-29)

**Measured on the real Pi 4** (its own 128 GB card, FAT32 with clusters of 512 bytes), with `disk speed`, which reads
256 sectors from the start of the disk one by one, as everything above reads them, timed from the counter:

| | a sector | 128 KB | a file of 2,228,800 bytes (`hash`) |
|---|---|---|---|
| one data line, 25 MHz (the controller at 100 MHz, divided by 4), one block a command (CMD17) | 866 us | 576 KB/s | 10 to 11 s |
| four data lines (ACMD6), the same clock and commands | 845 us | 591 KB/s | 7 s |
| and four windows of 16 sectors, each filled by one CMD18 (below) | 125 us | 3,983 KB/s | 1 s |

At 25 MHz a block of 512 bytes is 164 us of data on one line and 41 us on four, so neither is where the time goes:
about 800 us of each read is the card's own wait before it answers a command for one block. Four lines are kept
(a card that refuses ACMD6 stays on one).

**What follows: a block read once, for several.** CMD18 reads from a sector until it is told to stop (CMD12, sent by
the controller itself: "auto CMD12"), and the card's wait is paid once for all of them. `disk.read` keeps four windows
of 16 consecutive sectors in `k` (the last before the ports listened on): a sector in one is copied from it; a sector
in none fills the window used longest ago, from that sector on, with one CMD18. A file read through FAT reads its own
sectors and the FAT's in turn, so the windows are several, not one. A write of a sector changes it in a window that
holds it too, after the card has stored it, so a window is never older than the card. A CMD18 that fails is not
retried as such: the sector is read with CMD17, as before.

The gain expected, from the numbers above: a window of 16 is one wait and 16 blocks of 41 us, about 1.5 ms, where 16
single reads are 13.5 ms.

**Built, and measured on the board** (0.0.61, 2026-11-29): `disk speed` 256 sectors in 32,133 us, 125 us a sector, 3,983
KB/s; `hash start4.elf` 1 s (it was 10 to 11 s), with the same SHA-256 as every read of it before. The record's 131
lines follow. In QEMU a window is slower than single reads (83 against 46 us a sector), which is QEMU's to say, not a
card's: the CI's steps on a Pi 3's card (read, write over a file, copy, remove, read back; `fsck.fat` and `mcopy` the
judges) go through the windows.

## A full card

**Found (2026-12-13)** on the bench Pi 4, whose volume of 252 MB held 22 kernels in `OLD`. Every change adds its line to the
record first, and a line sometimes needs a cluster. With none free, `purge`, the one command that gives clusters back, was
refused too: `the record could not be added to: nothing was changed`.

**The design.** The line still comes first. When it does not fit and the table has no free cluster, `purge` gives back the
first cluster of the version it was told to give up, and adds its line there; then the rest goes as before. Nothing else
may do this: only `purge` was told to give something up, and only of that version.

- The version's entry is pointed past the cluster before the table frees it, so a power cut between the two loses a
  cluster and crosses no file.
- A cut after it, or a line that still does not fit, leaves the version in `OLD` without its first bytes, and the second is
  said. The record has no `purge` line then, and the same `purge` is typed again.
- A version of one cluster cannot pay for its line: `nothing was changed`, and a larger one is given up first.
- **A refused change leaves no version.** The version's name in `OLD` was made before the line, and stayed when the line
  did not fit: two names for the same clusters, and a `purge` of the one would have freed the file's. The name is taken
  away again now.
- The size in the line is the whole version's, and the clusters said to be given back count the first one.

**Shown by** CI ("a full card"): a volume filled until a change is refused, then `purge`, the change taken, `fsck.fat` and the
record's checker.

## What was not done

- **No command writes a kernel to the card.** The kernel the board boots from was put there by another machine.
- **One card.** Cards differ, above all in how long they take to become ready and to store a block.
- **It is slow**, by choice: one data line and one block a command. Four lines and many blocks a command
  would be several times faster, and are not built.
- **A real Pi 3** has its card on a third controller (`sdhost`); only QEMU's Pi 3 was tried.
- **The Pi 5** has another controller again, and is not attempted (docs/pi5.md).
- **A card taken out** while the kernel runs is not noticed until a command fails.
