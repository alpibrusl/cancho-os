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

## Speed, the second step: a read as long as the file's run (design, 2026-12-16)

**Where the time goes now.** A program's read of 32 KB (HASH asks in 32 KB) is walked a sector at a time
(`ksys.cho`, the file's clusters in turn, the FAT's sector between two), each sector through the four windows above. On
the Pi 4's card a cluster is one sector, so 32 KB is 64 sectors, four windows, four CMD18s, and the card's wait is paid
four times, of the 11 ms a 32 KB call took in docs/cores.md 9.3 (8,000,000 bytes in 2,697 ms, 245 calls). The windows are 16 sectors because they live in the kernel's state.

**Three steps, each measured on the Pi 4 before the next.** QEMU's card says nothing about a card's time (above), so
every number here is the board's; QEMU and the Pi 3's card in CI judge only that the bytes are the same.

1. **The model first.** `disk speed N` (console only) reads 256 sectors from the start in CMD18s of N sectors
   (1, 16, 64, 128), timed from the counter. If the wait is paid once a command, as section "Speed" found, 128
   sectors take about 800 + 128 x 41 us, 6 ms: 10.8 MB/s, against 4 MB/s with 16. If not, the steps below change.
2. **A run, read in one command.** Where a file's clusters follow each other on the card, a read of many sectors is
   one CMD18 of the whole run, up to the end of what was asked and at most 128 sectors, straight into a run buffer of
   64 KB (`disk.read_run`, kept apart from the four windows, which go on serving the FAT, directories and single
   sectors). The file's walk finds the run as it goes: it reads the FAT's sector anyway, and stops the run at the
   first cluster that does not follow. A run that fails is read again sector by sector, as a window that fails is.
   Expected: 32 KB of a file in one piece in about 3 ms (335 + 64 x 41 us), against the 4.8 ms `disk.read` takes now.
3. **The card's high-speed mode.** CMD6 asks the card whether it can run at 50 MHz and switches it; the controller's
   divider goes from 4 to 2. A block's data time is halved (41 to 21 us on four lines): 32 KB in about 2 ms. A card
   that says no stays at 25 MHz, and `disk` says which it is at.

**What shows each step.** On the Pi 4: `disk speed N` before and after, the SHA-256 of an 8,000,000-byte file the same as
this machine's, and section 9.3's table of docs/cores.md again, one HASH and three. In CI: the Pi 3 card steps as today
(read, write, copy, remove, read back, `fsck.fat` and `mcopy` the judges), and loaded.sh's HASH lines.

**Step 1, measured on the Pi 4** (2026-12-17, its own 59,376 MB card, FAT32, 25 MHz on four data lines), `disk speed N`:

| commands of | a sector | 128 KB |
|---|---|---|
| 1 block | 376 us | 1,326 KB/s |
| 16 blocks | 63 us | 7.9 MB/s |
| 64 blocks | 49 us | 10.2 MB/s |
| 128 blocks | 45 us | 10.9 MB/s |

The wait is paid once a command, as the model said, but it is shorter than section "Speed" found: about 335 us a command
and 41 us a block. So the card should be about 1 s of the 2.7 s HASH took of 8,000,000 bytes, and step 2 save about 0.3 s
of it. Where the rest goes is measured next.

**Before step 2: where HASH's time goes, measured.** Core 0 counts, for every read of a file through the kernel's
calls (a program's, or a tool's built into the kernel):

- the time in `disk.read` (the card's commands, and a window's words copied out into a sector);
- the time of the whole call (`disk.read`, the FAT's walk, and the sector's bytes copied one by one into the answer);
- the time the answer's bytes are written one by one into a program's memory (none for a built-in tool);
- the card's commands and the blocks they read.

The program's own time (HASH's SHA-256, and its waits for core 0) is what is left of its `for_ms`. `disk time`, at the
console, says the counts since it was last asked and sets them to none. The counts are six words at the end of the
windows' share of the kernel's state. They change no byte read: in CI, loaded.sh's HASH lines and the Pi 3 card's steps
stay as they are, and `disk time` after the built-in `hash` and after HASH.ELF says the calls were counted. On
the Pi 4: `disk time`, `start HASH.ELF` of the 8,000,000-byte file, `programs`, `disk time` again.

**Measured on the Pi 4** (2026-12-17, the same card; HASH.ELF of T3A.BIN, 8,000,000 bytes, on core 0, its second run
after the board started; the first took 3,753 ms, of which 1,653 before HASH's first instruction). HASH asks in 32 KB:
245 reads.

| where | ms of 2,681 |
|---|---|
| `start`'s answer: loading HASH.ELF and its first turn (the start alone is 349 ms: [`loaded-programs.md`](loaded-programs.md), section 15) | about 600 |
| `disk.read`: the card's commands and a window's words copied out | 1,173 |
| the rest of the reads: the volume and the FAT's walk each call, a sector's bytes copied one by one into the answer | 499 |
| the answers' bytes written one by one into HASH's memory | 187 |
| what is left: HASH's own work (SHA-256) and its turns | about 220 |

The reads' counts were the same in both runs, to the millisecond. The card's commands were about 1,470 of 16 blocks
for the reads (1,793 in all, about 323 of them loading HASH.ELF): about 23,500 blocks for a file of 15,625 sectors,
so some sectors are read from the card more than once.

So the card is the largest part, and HASH's own work the smallest. Step 2 stands, with one change: a run is copied from its
buffer into the answer as words, not bytes, so that the 499 ms of copying shrink with the 1,173 ms of the card. The
copy into the program's memory (187 ms) and starting a program (349 ms, [`loaded-programs.md`](loaded-programs.md), section 15) are their own steps, after it.

**Step 2, as built (2026-12-17).** A read of a file (`ksys.read_at`) goes a run at a time, not a sector at a time.
At the cluster it is in, `disk.file_run` counts the sectors the read still needs from there, and while the next cluster
follows the one before on the card (the FAT says so, through the windows) and the run stays at most 128 sectors, it adds
that cluster to the run. Then:

- the whole run is one CMD18 into the run buffer: 128 sectors of 128 words after `disk time`'s six counts, in the
  windows' share of the kernel's state (64 KB of the card's bytes; QEMU's virtio disk, and a command that fails, fill it
  sector by sector through `disk.read`, as before);
- the bytes asked are copied out of it into the answer a word at a time, four bytes from each word, not through a
  sector's bytes first;
- the buffer is not kept after the call: a write goes to the card before the call returns, so the next read finds it
  there, and the four windows keep the FAT, the directories and the volume's two sectors, which the data no longer
  pushes out of them.

`disk time` counts the run's command and blocks with the windows', and its time in `disk.read`'s column.
**What shows it**: the same bytes (loaded.sh's HASH lines, the Pi 3 card's steps in CI), and on the Pi 4 `disk time`
after HASH.ELF of the same 8,000,000-byte file: about 245 commands for the file's reads, not 1,470.

**Step 2, measured on the Pi 4** (2026-12-17, the same card and file, HASH.ELF of T3A.BIN on core 0, its second run
after the board started; `hash` and `sum` of the file, one through the new reads and one through the old, give the same
SHA-256):

| where | ms before | ms now |
|---|---|---|
| HASH, start to end (`for_ms`) | 2,681 | 1,804 |
| the 245 reads of the file | 1,672 | 806 |
| of which `disk.read`: the card's commands, and a run's words | 1,173 | 764 |
| of which the rest: the volume, the FAT's walk, the copy into the answer | 499 | 41 |
| the answers written one by one into HASH's memory | 187 | 187 |

The card read about 15,700 blocks for the file's 15,625 sectors (about 23,500 before) in about 255 commands (about 1,470
before); 764 ms is near the model's 245 x 335 us + 15,625 x 41 us, 722 ms. Of the 1,804 ms, about 350 are starting
HASH.ELF and 187 the copy into its memory: those are the next steps, with the card's high-speed mode (step 3) for the
764.

**Step 3, as built (2026-12-17): the card's high-speed mode.** After the card has its four data lines and before its
clock goes up, `sdcard.start` asks it with CMD6 (SWITCH_FUNC, the SD Physical Layer Specification, 4.3.10):

- first in mode 0, which only asks: argument 0x00fffff1, function 1 of group 1 (high speed), the other groups as they
  are. The card answers 64 bytes on the data lines. Bit 401 says whether it has high speed, and bits 379..376 the
  function it would choose.
- if it would choose 1, again in mode 1, argument 0x80fffff1, which switches it; its answer's bits 379..376 must be 1
  again.
- then the controller's high-speed bit (bit 2 of +0x28, the host control register), and the clock at 50 MHz, or the
  nearest below it the divider gives (the Pi 4's controller runs at 100 MHz: its divider goes from 4 to 2).

A card that says no, or a CMD6 that fails, is left at 25 MHz, as before. The kernel keeps which it is in k[4183] with
the data lines: 1 or 4, plus 16 at high speed. `disk speed N` says the card's clock.

**What shows it**: on the Pi 4, `disk speed N` says 50,000,000 Hz, a block's time falls from 41 to about 21 us, and
HASH.ELF of T3A.BIN gives the same SHA-256 as `sum` with its reads timed by `disk time`. In CI, the Pi 3 card's steps
and loaded.sh's HASH lines, unchanged, whichever QEMU's card answers.

**Step 3, measured on the Pi 4** (2026-12-17, the same card and file; the controller at 100 MHz, the card switched
and at 50 MHz on four data lines; `hash` and `sum` of T3A.BIN give the same SHA-256 as before):

| | 25 MHz (step 2) | 50 MHz |
|---|---|---|
| `disk speed 16`, a sector | 63 us | 40 us |
| `disk speed 128`, a sector; 128 KB a second | 45 us; 10.9 MB/s | 24 us; 20.3 MB/s |
| HASH.ELF of T3A.BIN, start to end (second run) | 1,804 ms | 1,351 ms |
| its 245 reads | 806 ms | 471 ms |
| of which `disk.read` | 764 ms | 433 ms |

A block's time is about 21 us now, as the model said. Of HASH's 1,351 ms, the card is 433: the program's start (349 ms,
[`loaded-programs.md`](loaded-programs.md), section 15) and the copy into its memory (187 ms) are the other large parts.

**Later, if the numbers ask for it: DMA.** The controller can move the blocks itself (SDMA, or ADMA2's list), so that
core 0 does not wait on the data port while the card sends; with programs on cores 1 to 3 that is time core 0 could
answer them. It changes what the kernel may touch (the controller writing RAM), so it is its own design.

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
- **A real Pi 3** has its card on a third controller (`sdhost`); only QEMU's Pi 3 was tried.
- **The Pi 5** has another controller again, and is not attempted (docs/pi5.md).
- **A card taken out** while the kernel runs is not noticed until a command fails.
