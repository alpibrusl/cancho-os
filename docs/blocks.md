# A program's memory, and more of it (#57)

Written 2026-12-01, before the code (CLAUDE.md: design before code). Part of #60. The owner chose, on 2026-12-01, **the
RAM above the first gigabyte** (option B: "go straight to b") over growing the programs' range inside the first one,
and blocks **sized when a program starts** over fixed slots (proposed with B; taken as proposed).

## 1. What is there (0.0.65)

- **Four blocks of 64 MB**, `k[14] + 0x2a100000 .. + 0x3a100000` (docs/programs.md, 12c). `run.block_size()` is
  64 MB for every program; an entry of the table (`table.entry_at(slot)`) and a block are the same number.
- **The kernel maps 960 MB**, `k[14] + 0x820000 .. + 0x3c000000` (`memory_map`, kernel.cho), on every board. Nothing
  above it, whatever the board has.
- **The `runs` statement checks the block where it is reached** (cancho `docs/bare-system.md` 11e): `size` a power of
  two of at least 64 KiB, `at` a multiple of 16, the block inside one range of `progs`'s bound. Its stack is the top
  quarter. Nothing in the compiler changes for this document.
- **The allocator inside a block** (cancho `compiler/runtime/bare.ll`) gives chunks of 32 bytes times a power of two.
  A request is rounded up to the next one.
- `programs` already answers `memory: {all, free, largest}` and, for each program, `memory: {block, stack}`
  (`programs.v1`). They say 64 MB because nothing else exists.

## 2. What a program needs (measured)

| program | asks for | rounded by the allocator | the block that holds it (heap = 3/4) |
|---|---|---|---|
| cancho-tools, `fail` | under 32 MB | | 64 MB (today's) |
| `check` of cancho-os's `src/fat.cho` (cancho#916 after #928) | 15.3 MB | 16 MB | 64 MB |
| `check` of cancho-os's whole kernel | 278.4 MB in one piece | 512 MB | **1 GB** |

The last row is what #916 was for: the compiler on the board, checking the kernel itself. It cannot be had in the
first gigabyte at all (256 MB is all of the programs' range there).

## 3. How much RAM a board has

| board | RAM | where the kernel learns it |
|---|---|---|
| the real Pi 4 (this project's one board) | **4 GB** (revision `0x00c03111`, read 2026-12-01: bits 20-22 = 4) | the firmware's revision, tag 0x10002 |
| QEMU `raspi4b` (CI) | 2 GB (revision `0x00b03115`: bits 20-22 = 3) | the same tag, which QEMU answers |
| QEMU `raspi3b` (CI), a Pi 3 | 1 GB | the same tag (bits 20-22 should be 2; not read yet) |
| QEMU `virt` (CI) | what `-m` says: test.sh says 1 GB today | see section 4, decision 2 |

The tag is one the kernel already asks (`network.put_board`), so this is **no new question to the firmware**
(CLAUDE.md: "A new tag is a decision"). The revision's bits 20-22 are the size: 0 256 MB, 1 512 MB, 2 1 GB,
3 2 GB, 4 4 GB, 5 8 GB (bit 23 says the code is of the new kind; every Pi 3 and Pi 4 has it).

On a Pi 4 the RAM above the first gigabyte starts at `0x40000000`. In the first 4 GB of addresses, the
peripherals take `0xfc000000 .. 0x100000000` ("low peripheral" mode, the one this kernel uses). So a 4 GB Pi 4 has
**`0x40000000 .. 0xfc000000`, 3,008 MB**, above the kernel's 960 MB. A 2 GB one has `0x40000000 .. 0x80000000`.
An 8 GB one has more above `0x100000000`, which this design does not use (no such board has been seen).

## 4. The design

**The ranges.** Programs get two ranges, as offsets from `k[14]`, as every RAM address in the kernel is:

- *low*: `0x2a100000 .. 0x3a100000`, as today, on every board;
- *high*: `0x42000000 .. top`, where `top` is the smaller of the board's RAM and `0xfc000000`. None on a Pi 3 or a 1 GB
  board. (The design said `0x40000000`; built, it is 32 MB higher: section 8.)

`top` is put in a word of `k` at boot (on a Pi, from the revision). The kernel's heap is unchanged: the high range is
added, not taken from anything.

**The map.** `memory_map` maps the high range read-write, normal memory, cached, as a line of `mem`:
`0x42000000 - 0xfc000000  rw-  programs`. It needs one more translation table on a Pi 4 and two on `virt`, where it
does not begin on a gigabyte (section 8).

**The capability.** `progs`'s bound is `0x2a100000..0x3a100000,0x42000000..0xfc000000`. The second range holds a Pi 4's
high range, and `virt`'s: its low range (`0x6a100000..0x7a100000`) and its high one, `0x82000000..0xfc000000`. On `virt`
`top` is `0xfc000000` less where RAM starts, since the bound ends there. `main` cuts it, as now, and `./authority.sh` shows
the new bound in `docs/authority.txt`.

**A block for a program.** It is cut when the program starts. Its size is a power of two of at least 64 MB:

- `start --memory <n>M|<n>G <line>` asks for that size;
- a line run at once may begin with the same `--memory <size>` (decision 1);
- without it, 64 MB, as today.

The kernel keeps **no free list**. What is free is the two ranges minus the blocks of the live entries (at most
four). To place a block of size `s`, try as places each range's start and each live block's end. The first,
lowest address where `[at, at + s)` stays inside one range and overlaps no live block is taken. (No alignment is
needed beyond the 16 bytes `runs` asks.) Each entry keeps its block's `at` and `size` (two words of `src/table.cho`).
Nothing else is new state, so nothing can disagree with the table.

**No room is said before anything runs** (docs/programs.md, section 4; #57's "agents first"). When no place fits,
`start` and a line both answer `programs.no-room` with the size asked and the largest that would fit, as a number,
and the program is not entered. The table keeps four entries.

**What is shown.**

- `programs` answers `memory: {all, free, largest}` from the ranges and the live blocks, and each program's own
  `{block, stack, at}`.
- `mem` adds the high range's line.
- The record's `start` line already carries a number of bytes (`ledger.note_counts`): it becomes the block's size.

**What does not change.** The compiler; the stack being the top quarter of a block; the kernel's heap; the four
entries; a program's failure (`programs.trap|memory|stack`) freeing its block whole.

## 5. Decided with this document (proposed; the owner may change any)

1. **A line run at once takes `--memory <size>` first**, the same word as `start`'s. Proposed, so that
   `--memory 1G check src/kernel.cho ...` needs no `start`. *Against:* a word the shell reads before the program's.
2. **`virt` is given 3 GB** (`-m 3G` in every script, the Python judges and the release container; built, 3 GB is what
   reaches `0xfc000000`) and the kernel takes `virt` to have it,
   since `virt` has no firmware to ask. Proposed because QEMU only reserves RAM a program touches, and CI already
   runs `virt` that way for everything else. *Against:* a `virt` started by hand with less RAM traps on the first
   program that reaches past it. The alternative is reading QEMU's device tree, more code, for a test board.
3. **The high range starts at `0x40000000`** (built as `0x42000000`, section 8), a gigabyte the Pi's bound then shares with `virt`'s first gigabyte (the
   bounds of every capability already list both boards' addresses). Proposed: on `virt`, the bound would also cover
   the kernel's own memory, but the kernel only ever passes it the addresses it cut. *Against:* starting at
   `0x80000000` keeps `virt`'s kernel out of the bound, but costs the real Pi 4 a gigabyte and leaves QEMU's
   2 GB `raspi4b` with no high range to test.
4. **A block is at least 64 MB.** A smaller `--memory` is raised to it, and the answer says so. Proposed, because
   `cat` of any file needs 64 MB (docs/programs.md, decision 8).

## 6. Shown, and judged

- **QEMU `raspi4b` (2 GB) and `virt` (4 GB)**:
  - `mem` lists the high range;
  - `programs` says `all` is 256 MB plus the high range;
  - `start --memory 1G fail wait` is placed at `k[14] + 0x40000000`, and `programs` lists it with `at` and its
    block.
- **Two programs each fill their own block** (#57): two `start --memory 512M fail memory` each end with
  `programs.memory` and their own block's size. Then the kernel's `heap` check passes, and a third program's
  `hash` gives the SHA-256 `shasum` gives.
- **No room**: four started programs of 1 GB on a 2 GB `raspi4b` give two placed and two `programs.no-room` with
  `largest` 0. On `virt`, `--memory 4G` gets `no-room` with the largest that fits.
- **The compiler**: on `virt`, `--memory 1G check` of cancho-os's kernel files (from a FAT volume macOS made) answers
  what the host's `cancho check` answers, byte for byte. In 64 MB, it answers `programs.memory`, as today.
- **The real Pi 4**:
  - `mem` and `programs` show 3,008 MB above;
  - the largest block, measured (it should be 2 GB, at `0x40000000`), written here;
  - a 1 GB `fail memory` there and back, and the board still answering.

  Then, if the card holds the sources, the kernel's own `check` in 1 GB, timed.
- **Judged by:** the same judges as today (OpenSSH, `tests/checklog.py`, `fsck.fat -n`, `shasum`), and the host
  compiler for the compiler's answer. `./authority.sh` shows the bound.

## 7. Not in this

- **8 GB boards** (RAM above `0x100000000`): not seen, so not mapped.
- **A stack smaller than a quarter.** A 1 GB block gives 256 MB of stack, which no program uses (the deepest seen is
  10,896 bytes, docs/programs.md, section 8). It is the compiler's rule (`bare-system.md` 11e); changing it is
  cancho's.
  *Done since (2026-12-01, the owner's decision, 0.0.67): a quarter, at most 64 MB, for the compiler's build (docs/build.md, section 7).*
- **A better allocator inside a block** (powers of two, never split): the reason 278 MB needs 1 GB.
  *Since alpibrusl/cancho#941 (2026-12-01) it splits a larger free block; it still never joins two.*
- **More than four programs**, and a database's cache of pages (cancho-db is the epic's end, docs/programs.md,
  section 9).
- **The cache when a kernel is loaded over the serial line**: `chain` cleans the caches up to the heap's end, not the
  programs' ranges. A new kernel trusts nothing in a program's block, so nothing there is read before it is
  written. Noted, not changed.

## 8. Built (2026-12-01, 0.0.66)

As section 4 says, with these differences, each found while building it:

- **The high range starts at `0x42000000`, not `0x40000000`.** `main` cuts every capability out of one, and no two may
  share an address. The first 32 MB above the gigabyte are the Pi 3's local interrupt registers (`0x40000040`, in `irq`)
  and `virt`'s kernel pieces (its tables, fault note, `dma` and `stage`, up to `0x41020000`). The real Pi 4 gives up
  32 MB of 3,008.
- **Fifteen translation tables, not eight.** `virt`'s high range begins inside a gigabyte twice (at `0x82000000`, and at
  `0xc0000000` it ends short of the next), so it needs two more tables. With eight, `memory_map` was refused and the
  kernel ran without its MMU (seen in QEMU). Tables 8 to 14 are the seven pages after the fault note, `0x809000` to
  `0x810000`, which nothing used (`table_place` in kernel.cho); `tab`'s bound has them.
- **`--memory` is taken off before `alias`**, which turns `check` into the compiler's word: taken off after, a line
  `--memory 256M check ...` was "unknown command".
- **`virt` has 3 GB**: enough to reach `0xfc000000`, where the bound ends.
- **A long line goes over SSH.** The console keeps 255 characters of a line and refuses a longer one whole (0.0.113), and an `ssh host command` is cut at 256 by cancho-ssh, so
  the compiler's line of 25 files is typed into an SSH session, whose line is 1,024.

**Measured in QEMU (2026-12-01):**

| | raspi4b (2 GB) | virt (3 GB) | raspi3b (1 GB) |
|---|---|---|---|
| `mem`'s new line | `0x42000000 - 0x80000000` | `0x82000000 - 0xfc000000` | none |
| `programs`: `all` | 1,308,622,848 | 2,315,255,808 | 268,435,456 |
| `largest` with nothing alive | 512 MB | 1 GB | 256 MB |

- On raspi4b: a 512 MB block is placed at `0x42000000` and a 64 MB one at `0x2a100000`. Then 1 GB is refused with
  `programs.no-room`, `largest` 256 MB (480 MB are left above).
- On virt: two `--memory 512M fail memory` each end with `programs.memory` and their block's size. The kernel's `heap`
  check after them: 0 bytes wrong.
- **The compiler**: `ksys` and its imports (16 of the kernel's files and cancho-ssh's 8, with the library), from a FAT
  volume. In the default 64 MB, `check` answers `programs.memory`. In 128 MB and in 256 MB it answers as the host does
  (nothing, status 0). `--memory 256M authority` gives the host's 12 lines, the same bytes.
- `check netpeer.cho inet.cho`, which CI used as the program too big for a block, now fits in 64 MB (cancho#916). CI's
  case for "too big" is now `ksys`'s.
- Both backends: cancho's own (the default) and `BACKEND=llvm`.

**The real Pi 4:** section 9.

## 9. On the real Pi 4 (2026-12-01, 0.0.66)

One board (4 GB, the firmware's revision says so), one session, the image built by cancho's own backend:

- `programs` with nothing alive: `all` 3,388,997,632 bytes; `largest` 2 GB, placed at `0x42000000`.
- `--memory 512M fail memory` and `--memory 256M fail memory` each ended with `programs.memory` and their block's
  size, and the board went on; the kernel's `heap` check after them: 0 bytes wrong.
- **The compiler:** `--memory 256M authority` of `ksys` and its imports (the 25 files of section 8, from the card)
  gave the host's 12 lines, the same bytes. With `watch on` it was reset first: a program that asks the kernel nothing
  for 15 s is ended, as designed (docs/build.md, section 3d, is what a longer computation needs).
- **Slow, and why it is not the compiler:** `authority` took 32.6 s and `check` 54 s, against 0.14 s on a Mac. The
  card was failing: later the same session every read gave an error, the board stopped booting, and Linux on another
  board then failed to read the same sectors of that card (9,984 to 10,240) and could not format it. These times are
  of that card and are to be measured again on a good one.
- `ls` of a directory on that card (`list --long`) did not end. Whether that is the kernel's or the failing card's is
  not known yet: tried again on a good card.

## 10. The Pi 5 (2026-12-12)

The high range is a Pi 5's too: its RAM starts at 0 and has no peripherals below 4 GB, and its firmware says how much
there is in the same word of the revision (bits 20 to 22). So `k[1] == 5` takes the Pi 4's line, with the same end at
`0xfc000000`: the capability's bound and the map do not change. Before this a program on a Pi 5 had the low range's
256 MB at most.

On the real Pi 5, with this change on that morning's kernel: cancho-db's server, started with `--memory 512M`, served
logins and queries over the network. A block of 1 GB, which `build` needs (docs/build.md), has not been tried there yet.

## 11. 2 GB on QEMU's virt machine, for the kernel's own build (2026-12-12)

The kernel's build stopped fitting in a block of 1 GB on 2026-12-08: the source was 196 files when it was measured at
850 MB (docs/build.md, 7), and is 294. CI's step "the board builds its own kernel" ended with `programs.memory` on every
run of `main` from then on; it runs only after a merge, and no pull request showed it.

A real Pi 4 places a block of 2 GB at `0x42000000` (section 9). `virt` had 3 GB of RAM and no room for one: its high
range, `0x82000000 .. 0xfc000000`, is 1,952 MB. But there its low range ends at `0x7a100000`, and nothing is between the
two: the 32 MB that section 8 keeps free above the first gigabyte are others' addresses on a Pi only. So on `virt` range 0 goes
to the top and range 1 is empty (`run.range_end`), and the map's line `programs` begins where the first 960 MB end. The
capability's bound is as it was: its second range already held all of it.

| `virt`, 3 GB | before | now |
|---|---|---|
| `mem`'s line | `0x82000000 - 0xfc000000` | `0x7c000000 - 0xfc000000` |
| `programs`: `all` | 2,315,255,808 | 2,448,424,960 |
| `largest` with nothing alive | 1 GB | 2 GB, at `0x6a100000` |

After `--memory 2G fail memory` the kernel's `heap` check finds 0 bytes wrong. Nothing changes on a Pi.

Measured: `--memory 2G build @BUILD.ARG` over SSH wrote the image this machine's compiler writes from the same tree, the
same bytes (6,144,976), in 13 min 30 s of QEMU on a Mac.
