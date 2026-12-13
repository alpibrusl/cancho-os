# The compiler on the board, step 2: the board builds its own kernel

> **Status: slices 1 and 2 built (2026-12-01, 0.0.67); the build has run once on the real Pi 4** (section 8: the same bytes as
> the Mac's). `install` (slice 3) is built in QEMU (2026-12-02, 0.0.76: section 9); the rest of slice 4 (`sendtree.sh`, a kernel the board built started on it) is not. Step 2 of issue #35. Step 1 is docs/compile.md (`check` and
> `authority` on the board); the room it needed is docs/blocks.md (#57). The facts below were measured on a Mac and in
> QEMU unless a line says the real Pi 4.

Issue #35, step 2: "the compiler, built natively, run on the board against the kernel's own source on the card,
producing `KERNEL8.IMG` through the same path as `put` (the old one kept in `OLD`, a line in the record), and
`restart`." Acceptance, from the issue:

1. the image the board builds from its card is **byte-identical** to the one another machine builds from the same
   source with the same compiler;
2. the board **restarts into it**;
3. a **second build** on the board gives the same bytes again.

## 1. What a build is today (measured, 2026-12-01)

`./build.sh` ends in one command of cancho's (`cancho build --std --target aarch64-none-elf --backend native --layout
board/pi.layout -o build/kernel8.img` and the files). Taken out of build.sh and run alone, on the Mac:

| | |
|---|---|
| files | 190 `.cho` (26 of `src/`, 19 tools and 2 more made by build.sh in `build/`, 76 + 46 of cancho's `compiler/` and `compiler/native/`, 14 of cancho-tools' `contract/`, 8 of cancho-ssh), `board/pi.layout`, `board/boot.S` |
| source | 9.7 MB on disk, 194 files |
| the command line | 20,809 bytes with this Mac's paths; **3,526 bytes** with the tree's own (`CC/NATIVE/EMIT.CHO`, ...) |
| time | 8.0 s |
| largest resident set | 608 MB |
| the image | 4,035,392 bytes, sha256 `ca3d8187...` with the owner's key: the 0.0.66 the real Pi 4 ran |

**Names do not matter.** The same 190 files copied into one tree under upper-case names as a FAT card holds them
(`SRC/KERNEL.CHO`, `CC/NATIVE/...`, `GEN/TOOLS/...`, `BOARD/BOOT.S`), built from there with relative paths: the
same 4,035,392 bytes, the same hash. The compiler reads modules by their `module` line, not by their file's name, and
nothing of a path reaches the image. So the card's tree can have its own names, and the Mac's comparison builds from
a copy of the card's tree.

## 2. What is missing, one by one

| | today | needed |
|---|---|---|
| **a. the command** | program 5 is `clifront.cho`: `check` and `authority`, nothing that writes | `build`, natively, with `--layout`: `cliimage.make` already needs no `Exec` (its row is `heap, io_write, err_write, args, fs_read(""), fs_write(""), file_read, file_write`) |
| **b. the line** | console 256 bytes, an SSH session's line 1,024, `ssh host cmd` 256 | 3,526 bytes of arguments |
| **c. the memory** | blocks up to 2 GB on the 4 GB Pi 4 (#57) | about 608 MB: `--memory 1G` |
| **d. the kernel's turn** | the kernel runs only when a program asks it something (`ksys.turn`, every 10 ms); `watch on` resets a board whose program asks nothing for 15 s | 8 s of computing on the Mac, so minutes on the board, asking nothing |
| **e. the output's room** | a program's file waits as a draft in the stage's first half: 4,193,280 bytes | today's image is 4,035,392 bytes (157,888 to spare), and the image with `build` in it is larger |
| **f. the output's way out** | `ksys` renames a draft to a name; `open_write` of a name (what `filewrite.store` does) is a draft that is never renamed, so it is lost | the image on the disk |
| **g. installing it** | only `put` over SSH changes `KERNEL8.IMG`; a program may not (`tool_kept`, 13) | the built image made the kernel, with the old one kept in `OLD` and a line in the record |
| **h. the source on the card** | `put` one file at a time over SSH, `mkdir` | 194 files in a tree |

## 3. The design

**a. A second compiler program, `build`.** cancho gains `compiler/clibuild.cho` (module `selfhost.clibuild`): a
`run(heap, io, args, fs)` that takes `build ... --backend native --layout L -o OUT`, reads the files as `cliprog` does
and calls `cliimage.make`. Anything else (no `--layout`, `--backend llvm`, `run`, `test`) is a usage error, status 2.
It is **its own program, not more of program 5**: its row writes, and a program whose row writes is refused to a key
that may only read (`reading`, `changes`). Keeping it apart leaves `check` and `authority` to readers as they are.
`cancho build ...` (and `build ...`, an `alias` like `check`) is program 8; the tools move to `first_tool()` 9.

**b. A line from a file: `@PATH`.** A word `@PATH` of a line that runs a program is replaced by the words of the file
`PATH` (up to 16 KB, spaces and line ends between words, nothing quoted). Read through `files.folder` and `may`, as any
name a line gives. It is the shell's, for every program, and the compiler sees the words as if typed: on the Mac,
`cancho $(cat BUILD.ARG)` is the same line. Where the longer line waits is decided with the draft's room (e).

**c. Memory:** nothing new. `--memory 1G build @BUILD.ARG`. If it is not enough, `programs.memory` says so.
*Since 2026-12-12 it is `--memory 2G`: the source grew past 1 GB ([`blocks.md`](blocks.md), 11).*

**d. The kernel's turn: the compiler reports its progress.** A computation of minutes that asks nothing holds the
shell: no SSH, no other program, and with `watch on` a reset after 15 s. The kernel does not take the processor back
(interrupts are polled, docs/issues/04), so the program must ask. Of the Mac's 8 s, the front end is 6.7 s (`cancho
check` of the same line) and the native backend 1.3 s; the front end's time is its loop over the functions
(`driver.build_module`). cancho gains `--progress` for `build` (alpibrusl/cancho#937): a flushed line on the standard
output every 64 functions of that loop (`progress: 640 functions`). Measured on the Mac for the kernel: 93 lines, at
most 0.19 s apart, the image the same bytes; but 1.9 s before the first line (reading, parsing, the signatures) and
2.2 s after the last (pruning, the native backend) with none. On a board ten times slower those two are near 20 s
each: measured in slice 2, and the next lines go there if they must. Each line is a lent call, so each is a turn for the kernel
(`ksys.turn`), and `ksys.out` starts the watchdog's count again. The standard output, not the error stream: the
driver already writes there, and a new label would change the row of every command that builds. Nothing of the image changes: the same command without it gives the same bytes. Judged by the
longest gap between two lines, measured in QEMU and then on the board: it must stay under 15 s.

**e. The draft's room: the whole stage, for a program that takes no input.** The stage is 8 MB because it must hold
any image the room below the tables holds (docs/memory.md); the draft has half of it because the other half holds a
program's input. `build` reads no input (`takes_input`, from its row), so its draft may have the stage less its last
third (5,592,405 bytes, enough for an image of 5.3 MB) — or less the line's room only, if `@` keeps the line small.
Decided in the code by the measured size of the image with `build` in it; refused with 27 as today when too big.

**f. The output: written as the tools write.** cancho's image writer (`cliimage.make`, what `cancho build --layout`
and the board's `build` both call) writes through `filewrite.replace`: `OUT.cancho-tmp` made new beside it, written,
kept, closed, renamed to `OUT`, all beneath the directory's handle (the bare target lends no path-taking
`open_write`). The other writers of the command line keep `filewrite.store`. On any system that is the better write (a reader never sees half an image); on the board
it is the draft and its rename, `files.store_as`, with the old `OUT` kept in `OLD` and a line in the record, and no
new way of writing the disk. `OUT` is not a name the board starts from (`BUILD/KERNEL8.IMG` is not at the top, so it
is not `tool_kept`).

**g. Installing: `install PATH SHA256`, at the console or by an owner's key.** The file `PATH` becomes `KERNEL8.IMG`
by `put`'s own writer (read back, hash checked twice, the old one in `OLD`, a line `install` in the record), but
**only if its SHA-256 is the one typed**. The hash is the owner's word for which image: the one another machine
built and booted in QEMU, which is what CLAUDE.md asks of any kernel the real board is given. A file of another hash
is refused with both hashes, and nothing is written. Then `restart`, typed: `install` does not restart by itself.

**h. The source: one tree, sent with `put`.** `board/sendtree.sh HOST DIR` makes the directories (`mkdir`) and
`put`s each file, checking each hash as `put` does. It makes the tree from a build's command line, as section 1 did
(the names given there), and writes `BUILD.ARG`. The build's own generated files (`GEN/`) are taken as they are:
the board does not run build.sh (its shell script), it runs the compiler.

## 4. Slices

1. **cancho:** `clibuild.cho`, `--progress`, `filewrite.store` through a temporary name. Judged on the host: the
   image of `cancho build` and of the compiler's `clibuild` entry built for the host are the same bytes; with and
   without `--progress` too.
2. **cancho-os, the line and the room:** program 8, `@PATH`, the draft's room. In QEMU's virt (3 GB):
   `--memory 1G build @BUILD.ARG` on a volume holding the tree, and the image's hash against the Mac's.
   CI: the same, on virt (raspi4b is not in the runner's QEMU), with the longest gap between progress lines.
3. **cancho-os, `install`:** a wrong hash refused, a right one written (`fsck_msdos -n`, the record by
   `tests/checklog.py`), then `restart` into it in QEMU's raspi4b with an SD card.
4. **The real Pi 4:** `sendtree.sh`, the build, its hash against the Mac's, `install`, `restart`, the second build.
   Timed. This is the issue's acceptance.

## 5. Decided with this document (the owner said go, 2026-12-01)

1. `build` is a program of its own (8), so readers keep `check` and `authority`.
2. `@PATH` is the shell's, for every program, not the compiler's.
3. The kernel gets its turns from the compiler's progress lines, not from a timer interrupt (docs/issues/04 stays).
4. The image is written to a temporary name and renamed, on every system: cancho's change, not the kernel's.
5. A built kernel is installed only under the hash the owner types.

## 6. Not in this

- `run` and `test` on the board (they start what was built: separate programs).
- LLVM on the board: the native backend only.
- Building cancho-tools or cancho-ssh from their own trees: their files are taken as the kernel's build takes them.
- The speed of the board's card reads (seen slow on the board's last card, which was failing: blocks.md section 9);
  measured again with step 4.

## 7. Built: slices 1 and 2 (2026-12-01, 0.0.67)

**In QEMU's `virt` (3 GB), over SSH: `--memory 1G build @BUILD.ARG --progress` writes `BUILD/KERNEL8.IMG`, 4,678,464 bytes, the
same bytes as the same compiler writes on a Mac from the same tree.** 7 min 20 s there (8 s on the Mac; QEMU here emulates the
processor). `fsck.fat -n` finds nothing wrong with the volume, and the record has the line (`write BUILD/KERNEL8.IMG`, by the
key, with the image's hash). CI's step is "the board builds its own kernel". Not seen on a board.

What differs from sections 3 and 4, and what the build found:

- **`@PATH` names a file by its path from the top** (`files.get_path`), 16 KB at most, one a line, for the console, an
  owner's key, and an agent's key that may read that file (since 2026-12-12, [`film-a.md`](film-a.md) 7); its words are kept in `k` (`table.splice_at`) for one program at a time and answered by `ksys.arguments`/`argument`.
  Refusals are `programs.at-file`. The keys the kernel keeps (`HOSTKEY.BIN`, `ISSUER.BIN`, `WIFI.BIN`) are refused to
  everyone, and a file an agent may not read is a `refused-read` in the record.
- **The draft's room** is to the kept line (8,355,840 bytes less 1 KB) while no line's input is collected or kept, and the
  4 MB less 1 KB it was otherwise (`ksys.draft_room`). The image with `build` in it is 4.68 MB natively: past the old room.
- **`board/tree.sh DIR [FOLDER]`** makes the tree and `BUILD.ARG` from `build/kernel.files`, which build.sh writes (192 files, 6 MB,
  3,553 bytes of arguments). Sending it to a board (`sendtree.sh`) is slice 4's.
- **A block held 64 arguments**: the 65th trapped (`programs.trap`). 1,024 now (alpibrusl/cancho#938); a block's heap begins
  at 263,168.
- **The build did not fit a block of 1 GB**, where the Mac's 608 MB resident said it would: with no paging every cell asked
  for must be there, and the bare allocator kept a freed block for its own size only. Measured with a `malloc` that counts as
  that allocator does: 1,360 MB. Three changes in cancho (alpibrusl/cancho#941, #938) bring it to 850 MB: the native back
  end's two tables are tried compact first (322 and 672 MB asked, 100 and 6 used: now 157 and 44); the allocator splits a
  larger free block; and a block's stack is a quarter of it, at most 64 MB (the owner's decision), so a 1 GB block has 960 MB
  of heap.
- **The progress lines are not yet enough for `watch on`.** Between two of them the Mac takes at most 0.19 s, but 1.9 s pass
  before the first and 2.2 s after the last (section 3d): in QEMU those are over a minute each, with no call of the kernel.
  QEMU's Pi cannot run the watchdog, so this is to be measured on the board (slice 4), with `watch off` until then.

## 8. On the real Pi 4 (2026-12-02, 0.0.67)

**The board built its own kernel: `--memory 1G build @BUILD.ARG --progress` over SSH wrote `BUILD/KERNEL8.IMG`, 4,678,464 bytes,
the same bytes as the same compiler writes on a Mac from the same tree** (compared by SHA-256). It took 12 min 25 s (8 s on
the Mac), from a new 64 GB card with a FAT32 volume of 512-byte clusters. The board did not restart, and listed the image
after.

- **The tree** (196 files, 6 MB) was sent with one `put` a file, each checked by the board against its SHA-256: 3 min 35 s
  through a second Pi. That loop is not in the repository yet (`sendtree.sh`).
- **Not measured: the watchdog.** Whether `watch` was on was not looked at, so section 7's question about the gaps before the
  first progress line and after the last is still open. In the first stretch the console did not echo a typed line for at
  least 8 s; later it answered `programs` and `uptime` between the compiler's calls.
- **The board was at 600 MHz.** The build above was 93 times the Mac's, evenly: 83 times before the first progress line, 87
  across them, 88 after the last. `authority` over the same tree took 534 s (7.2 s on the Mac); with `force_turbo=1` in
  `CONFIG.TXT` it took 242 s, 2.2 times faster, as 1,500 MHz to 600 would give. `board/config.txt` has the line now. The build
  itself has not been timed again.
- **The compiler in the kernel is built by cancho's own backend, and that is the rest.** The Mac's 7.2 s is a compiler built
  by LLVM. The same compiler built by the native backend takes 20.2 s for `authority` on the Mac and 27.6 s for the build
  (8.8 s by LLVM): 2.8 and 3.1 times. Against that the board's 242 s is 12 times a Mac, which is the two processors. A kernel
  built with `BACKEND=llvm` ran `authority` on the board in 141 s, with the same answer. The memory map was read and is not
  the cause: a program's block is in 2 MB and 1 GB blocks of cached memory.
- **While a program computes, the kernel answers nothing**, the network included: during `authority` another machine's SSH got
  "No route to host" for minutes. A program is given the processor until its next call (docs/programs.md, 13c), and the
  compiler makes none for long stretches.
- **Not done:** the image the board built has not been started on it (slice 4; `install` itself is section 9), so no kernel
  has yet built its successor.
- **Found on the way: a long listing never ended** (`ls` of a directory of two clusters or more; 30 ms for one cluster). Not
  the card and not the kernel: `dir_stat` asks the kernel three times, and told "later" at the second ask it went back to the
  first, which on this card takes more than the program's 10 ms turn (alpibrusl/cancho#948). With that compiler the same
  listings take 1 to 4 s (79 entries: 4 s). QEMU's card answers inside a turn, so no check here could see it.

## 9. Built: `install` (slice 3, 2026-12-02, 0.0.76)

`install PATH SHA256` (`src/install.cho`), as 3g has it: the file's SHA-256 is taken and must be the 64 digits typed, or
both are shown and nothing is written; then the bytes go through `put`'s own writer (`files.store_as`): hashed again
where they wait, read back from the disk and hashed a third time before `KERNEL8.IMG` means them, what was there to
`OLD`, and a line `install` in the record with the hash. Nothing restarts.

Who, with what was built since 3g was written (docs/asks.md):

| typed by | |
|---|---|
| the console, an owner's key | installs: the hash typed is that person's word for the image (decision 5) |
| an agent's key | is asked, and installs once an owner has said yes to that line, hash included |
| a reader's key | refused |

And it is a change like any other: `undo` of the line, at the console, puts the kernel that was there back
(docs/undo.md). Over SSH the shell does not remove a file the board starts from, so that undo is the console's.

Measured (`./install.sh`, QEMU's virt machine, 10 checks, both backends): a wrong hash refused with both hashes and the
kernel as it was; an agent's ask, an owner's yes, the install (the board's own `sum` reads the new hash; one version of
the old kernel's 100,000 bytes kept); `undo` at the console and the old kernel back, byte for byte as mtools reads it; an
owner's install with no ask, and the disk's `KERNEL8.IMG` the new image byte for byte; the record with each install
under the key that typed it; tests/checklog.py (which now counts `install` as a write) and `fsck`.

**Not shown, and it is the point of slice 3 as it was written:** nothing has been started from an installed kernel.
QEMU's machines are given the kernel with `-kernel` and read no `KERNEL8.IMG` from a card, so "then `restart` into it in
QEMU's raspi4b with an SD card" cannot be done there. It is the real Pi 4's to show (slice 4), where a kernel that does
not start cannot undo itself: the card is mended on another machine. A kernel that falls back by itself is #117.

