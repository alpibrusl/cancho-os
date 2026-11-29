# Files a program owns (cancho-os#55)

Written 2026-11-29, before any code for it, and built the same day (0.0.62). Part of epic #60, task 7. The rule below was
put to the owner in cancho-os#55 and accepted on 2026-11-29; the rest of this page is the design for it, what was changed
while building it (marked "(built)"), and what was measured at the end.

## What is wanted

A database keeps its pages in one file and changes them where they are: thousands of writes at offsets, a file
made shorter when a tail is torn, and a write made durable when the database asks. cancho-db does all of it through
the same calls on every system (`src/pager.cho`, `src/store.cho` in that repository):

| call | what cancho-db does with it |
|---|---|
| `open_rw(fs, path)`, `dir_open_append(dir, name)` | opens its page file, its log, its tokens and its statements, to change them |
| `open_new`, `dir_open_new` | makes them the first time |
| `file_pwrite`, `file_pread` | writes and reads a 4 KiB page at `id * 4096` |
| `file_write` | adds a record at the end of a log |
| `file_truncate` | cuts a torn tail off, or empties a file |
| `file_sync`, `dir_sync` | asks that what it wrote be kept |
| `file_size`, `file_lock` | how long a file is; that no one else writes it |
| `dir_remove` | takes away a copy it made (`stmts.new`) |

It never renames one of these files: an erasure that rewrites `stmts` copies the new contents back into `stmts` in
place and removes the copy (`finish_copy`).

Today the kernel answers none of the calls that change a file in place. A program can make a file whole through a
draft, and the kernel's one writer keeps what the name held as a version and adds a line to the record
([`tools.md`](tools.md), "The tools that write"). A page file written a thousand times would leave a thousand
versions. It cannot follow that rule, and should not pretend to.

## The rule

**A declared kind of file that is the program's own.** A grant names a directory (`own:DB`). Files under it are
exempt from versions. The record has one line when such a file is made and one when it is removed, and those lines
name the program's own log as the account of what happened inside. cancho-db's log is signed and hash-chained and
has three verifiers: that is a better record of a database than the kernel's could be. **Nothing else on the disk is
exempt.**

So every file of the disk lives under exactly one of two rules, and the kernel can say which from its path alone:

- **kept:** written whole, every write a version, every change a line of the record (as now);
- **own:** under a directory an `own:` word names; changed in place, no versions, a line when made and when removed.

## Who has an own directory

- **The word.** `own:<dir>` is a new word of `KEYS.TXT`, beside `read:`, `write:`, `net:` and `listen:`
  ([`permissions.md`](permissions.md), slice 5). It names a directory, never the top of the disk, never `OLD`, and
  never a directory whose path holds a name the kernel keeps (`HOSTKEY.BIN`, `LOG.TXT`, `KEYS.TXT`, `BOOT.TXT`, the
  files the board starts from). Such a word grants nothing, so a slip of the hand does not make the record's own
  directory exempt.
- **An agent** may change in place only under the `own:` directories of its own line. `own:` covers reading and
  writing under it, so `own:DB` needs no `write:DB` beside it.
- **An owner and the console** may change in place under any directory that an `own:` word names on any line of
  `KEYS.TXT`. Each of them can already write `KEYS.TXT`, so this gives them nothing they could not give themselves,
  and it leaves the declaration in one place. A program started by `BOOT.TXT` is the console's.
- **A reader** has no own directory.
- A file under a directory no `own:` word names is never changed in place, whoever asks: the calls below answer 30
  (read-only file system) for it, as they do today.

Which directories are own is read from `KEYS.TXT` when it is used, as the grants are now: a word taken out of the file
ends the exemption at the next open. A file already open stays open until it is closed.

## What a program may do there

Under an own directory, and only there:

| call | answered by the kernel |
|---|---|
| `open_new`, `dir_open_new` | the file is made on the disk at once, empty, and the record gains `own-make` |
| `open_rw`, `dir_open_append` | opens it; `dir_open_append` makes it first if it is not there (`own-make`) |
| `file_write` | at the handle's place, which for `dir_open_append` is the end |
| `file_pwrite` | at an offset; past the end, the file grows, and what lies between reads as zeros |
| `file_pread`, `file_read`, `file_size` | as for any file |
| `file_truncate` | to any length: shorter gives clusters back, longer adds zeros |
| `file_sync`, `dir_sync` | 0: there is nothing left to do (below, "How a write reaches the card") |
| `file_lock` | held: one program runs at a time, and the kernel holds no lock of its own on a page file |
| `dir_remove` | the file is taken away, its clusters given back, and the record gains `own-remove` |

Not yet, each answered 30: renaming an own file, or renaming anything into an own directory (cancho-db does not), and a
tool's draft there (a name that ends `.lexsys-tmp`: a tool's `write` into an own directory). The shell's `put`, its writer
for the tools' drafts (`files.store_as`), `copy` onto an own file and `remove` of one refuse it with "that is a program's
own"; `ls`, `cat` and `sum` read one as any file. (built: `purge` was on this list, but it acts on versions, and an own file
has none; `mkdir` under an own directory is the shell's as anywhere.)

A file's place in the directory is kept with its handle (the sector of its entry and which entry), so a change of
length writes that one entry and does not walk the directory again. (built: an own file is a handle of kind 10, or 11 when
it was opened to add to, in `ksys`'s table; `src/own.cho` changes the disk and `ksys` asks it whether a name is one. A
handle's other words are its first cluster, its length and the place `file_write` is at. Two handles on one file see each
other's changes of length.)

## How a write reaches the card

- **Every call is on the card before it answers.** The kernel keeps nothing of a write in memory: the sectors it
  changes are written to the card, and the read cache (`disk.cached`) is brought up to date, before the call returns.
  `file_sync` then has nothing left to do and answers 0, which is true. This is slower than keeping writes until a
  sync, and simpler to argue about at a power cut: what a program was told was written, was. The cost is measured
  and said.
- (built) **The record's lines** are `own-make` and `own-remove` with the file's path, who, and `-` where a version and a
  hash would be: what the file holds is the program's to account for.
- **Inside the file's length**, a sector is written where it is. A write that covers part of a sector reads the
  sector first.
- **Past the end**, free clusters are taken, written, and chained in the table (both copies), and the entry's length
  is written last. FAT32's count of free clusters is set to "not known", as the kept writer does.
- **Shorter**, the entry's length is written first, and then the chain is cut and the clusters after it are given
  back (both copies of the table), and the free count is brought up.
- **A write never touches a sector of another file**: the clusters it writes are the file's own or were free.

## A power cut, at each moment

FAT has no way to change a file's length and its chain in one write. What each moment leaves, and what a checker
(`fsck.fat -n`) says of it:

| cut | the disk | the checker |
|---|---|---|
| inside the file's length, mid-way through a write | each sector written holds the new bytes, each not yet written the old | nothing wrong; which pages are torn is the program's to find, as on any disk |
| past the end: clusters taken, not yet chained (built: `disk.take` marks a cluster the last of a chain before it links it, and the two can be in different sectors of the table) | the file as it was | clusters marked used that no file names: "lost clusters", given back if asked |
| past the end: chained, length not yet written | the file as it was | the chain is longer than the length: the chain is cut back if asked |
| shorter: length written, chain not yet cut | the file at its new length | the chain is longer than the length, as above |
| between the two copies of the table | the first copy is the new one | the copies differ |
| (built) while the record's line for a file made or removed is added | `LOG.TXT` as it was, or with its line | the record's writer grows `LOG.TXT` in the same order (the chain, then the length), so the same as above, for `LOG.TXT` |
| (built) between a change and FAT32's count of free clusters | the change made | the count, which FAT calls a hint, is one or more off |

In none of these is a byte of another file changed, or a cluster in two files at once. (built: the last two rows were
found by the cuts on FAT32 and added; nothing else was.) That is what "the file
system is whole" means here, and it is what the test below checks after every cut. A checker's finding about the
one own file being changed, of the kinds in the table, is allowed; any other finding fails the test.

## Shown when

1. **The same bytes as Linux.** A program, `pages` (`src/pages.cho`), writes a page file the way cancho-db does:
   pages at offsets, one past the end with a gap, one rewritten, the file cut short and grown again, a log added to,
   a file removed, a sync after each. It is written for a system, as the tools are, and built twice: into the
   kernel, and for Linux in CI. The file it leaves on the board is, byte for byte, the file it leaves on Linux
   (SHA-256 of both), and `fsck.fat -n` finds nothing wrong after it. (built: after it, not after each step; every
   moment between its writes is what item 2 judges.)
2. **A cut at every write.** `disk cut <n>`, at the console, stops the kernel after it has written `n` more sectors:
   every write after that is refused, as a card with no power would refuse it, and the board stops. A script runs
   `pages` with `n` from 1 to the number of sectors it writes, each time on a fresh copy of the volume, and after
   each judges the volume with `fsck.fat -n` and `mdir`: only the findings the table above allows, and every other
   file on the volume as it was, byte for byte.
3. **Refusals.** An agent with no `own:` word, or one for another directory, is refused every call above (13). An
   owner's program is refused in a directory no `own:` word names (30). `own:/`, `own:OLD` and `own:` with a kept name
   in its path grant nothing. The shell's `put` and `remove` of an own file are refused. A file outside an own
   directory still cannot be opened to change in place.
4. **The record.** `LOG.TXT` gains `own-make` and `own-remove` lines and nothing for the writes between them, and
   `tests/checklog.py` still finds every line following from the one before.

Not shown in this slice, and said so: cancho-db's own recovery after a cut. cancho-db does not run on the board yet
(it needs a program's own memory, task #57). Here the kernel shows that a cut never leaves the file system broken and
that the own file holds, sector by sector, either what was there or what was written; that is what a database's
recovery starts from.

## What was measured

At the commit that builds this (0.0.62), with the compiler of cancho's branch `own-files` (its 11i):

| what | where | result |
|---|---|---|
| `pages DB` at the console, `hash DB/P` and `hash DB/L` | QEMU `virt`: a FAT16 volume of 16 MB made by a Python script of ours (clusters of 2 KiB), and a FAT32 volume of 40 MB made by macOS's `newfs_msdos` (clusters of 512 bytes) with a file macOS wrote | the SHA-256 the same program built for macOS gives its own files, on both; 143 sectors written on FAT16, 186 on FAT32 |
| both volumes afterwards | macOS's `fsck_msdos -n`, and macOS mounting them | nothing to fix; `DB/P` (20,490 bytes), `DB/L` (1,473), `AGENT/P` and `AGENT/L` are the macOS files byte for byte |
| `pages WORK` (no `own:` names it) | the console | step 1 refused: nothing made |
| `remove DB/P`, `copy BIG.BIN DB/C` | the console | "that is a program's own", twice; `DB/P` as it was |
| an agent's key (`own:AGENT read:WORK`): `pages DB`, then `pages AGENT` | OpenSSH's client | refused at step 1 with status 1; then all ten steps, status 0, and the same bytes as macOS |
| `record`, and `cat LOG.TXT` | the console | every line follows; three `own-make` and one `own-remove` for each of the two runs, none for the writes between |
| `./own-cut.sh`: a cut after 1, 2, ... sectors, each on a fresh copy, until `pages` ends whole | macOS's `fsck_msdos -n` and a mount, `tests/checklog.py`, `tests/own_states.py` | FAT16: 143 cuts, 51 with nothing to say and 92 with only "too many clusters allocated" for a file under `DB` and "orphaned clusters". FAT32: 185 cuts, 40 and 145, which add the free count's hint and, while the record's line is added, `LOG.TXT`'s chain (the table's last two rows, added for them). On both, after every cut: `BIG.BIN` and `KEYS.TXT` as they were, the record following, `DB/P` at a length its history has and each sector of it old or new |
| the cuts again on FAT32 made by Linux's `mkfs.fat` (clusters of 512 bytes), judged by `fsck.fat` 4.2 and `mcopy` (dosfstools and mtools, as Linux's, on this Mac) | the same judges, in Linux's words | 191 cuts: 33 with nothing to say, 158 with only a chain longer than its length (a file under `DB`, or `LOG.TXT`), unused clusters reclaimed, the two copies of the table differing, and the free count's hint; after every one the same as above |
| the same, with the order broken on purpose (the length written before the bytes) | the same judges | the seventh cut is refused: "P's sector 0 is in no state of the file". The judges can fail. |
| in CI | Linux's `fsck.fat -n`, `mcopy` and `mdir`, on FAT32 (clusters of 512 bytes) and FAT16 made by `mkfs.fat`; the cuts on FAT32 | (as the run says) |

**What a write costs.** Every call is on the card before it answers, so a page of 4 KiB inside the file's length is eight
sectors written, and one that grows the file is those and the table's sector in each of its two copies and the directory's
entry: eleven. Part of a sector is read before it is written. `file_sync` costs nothing. Not timed on the board yet: on the
Pi 4's card a sector written alone has not been measured (docs/sdcard.md measures reads).

## Limits

- A file of FAT is 4 GiB less one byte at most. The card's free space is the other limit.
- One draft at a time, as now; own files do not use the draft.
- Twenty-four handles a program, as for anything else it opens (built: not eight own files; there is no count of
  their own).
- A cluster is found from the file's first each time a call begins (`own.nth`): a call at the end of a file of `n`
  clusters reads the table `n / 128` (FAT32) or `n / 256` (FAT16) sectors first, from the read cache when it holds them.
