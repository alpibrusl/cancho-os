# Approve the manifest, not the code

> **Status: built in QEMU (2026-12-02, 0.0.72), both backends; not on a real board.** Task #107 of the epic #105, and
> slice 4 of docs/loaded-programs.md, whose sections 4 and 6 this replaces: a person's yes, kept by the board, where
> those had a signature made elsewhere. Sections 1 to 6 are the design, written before the code and corrected where
> building it changed it; section 7 is what was measured; section 8 what it is not.

## 1. What there is today

A program file (`NAME.ELF`, docs/loaded-programs.md) runs at the processor's level for programs and is answered every
call. It is lent nothing that changes or reaches: a write is answered 30, a connection -13. It reads whatever the key
that ran it may read, though nobody has said what it is for. Nothing says what a file wants, so nothing can be lent.

A built-in program has a row: `cancho authority` of its sources, read by build.sh when the image is made. A file of the
card was built somewhere else, perhaps by an agent a minute ago, and nobody reads its code at the speed it is written.

## 2. The shape

- **The manifest is the row.** `NAME.ROW`, beside `NAME.ELF`: the labels `cancho authority` gave the program, one a
  line, `name` or `name "argument"` (what build.sh already makes of each tool's row). Nothing new is invented to say
  what a program wants: `fs_read "WORK"`, `file_write`, `net_out "10.0.0.1:8795"`.
- **A person says yes to it, once.** `approve NAME.ELF` shows what the row means in words and sixteen digits of a hash;
  `approve NAME.ELF <digits>` is the yes. Two lines, so that the yes is to what was shown: if the file or its row
  changed between them, the digits are others.
- **The yes is to a hash**: SHA-256 of the file's SHA-256 in hexadecimal, a new line, and the row's bytes. One byte of
  either changed, and it is a program nobody has approved.
- **The kernel holds the program to the row at every call.** It cannot check the code against the row, and does not
  try. A row that says less than the code does gains nothing: the call the row does not name is refused. A row that
  says more is what the person reads, and may refuse. So a forged row is not looked for; it does not work.
- **It is never more than the session's.** An approved row is a ceiling. Under an agent's key every name and every
  connection is also asked of that key's grants (`ksys.may`, as for a built-in program); a key that may only read runs
  only a program whose row changes nothing and reaches nowhere.

## 3. What a file is lent

| the file | it |
|---|---|
| has no `NAME.ROW` | runs, lent its own memory, its arguments, the clock and its session's output; no file, no connection |
| has a row, and the two were approved | runs, lent what the row says, as far as the session that runs it may |
| has a row nobody approved (new, or either file changed since) | **does not run**; it is told why, and what to type |

The third line is the difference from 0.0.71, where such a file ran and was refused call by call. A tool that stops
half way through is worse than one that does not begin, and "told before, not after" (docs/agentic-os.md, 2) is this:
the refusal comes before anything ran, names the rule (`loaded.not-approved`), and says `approve NAME.ELF`.

The first line is also narrower than 0.0.71, which let any file read. A file that says nothing of itself is lent
nothing that is the disk's.

## 4. The row, read by the kernel

`src/manifest.cho`, pure, never traps on any bytes, tested against rows the compiler wrote.

| label | lends |
|---|---|
| `io_write`, `err_write`, `io_read`, `args`, `heap`, `clock` | what every file has (its session, its arguments, the time) |
| `fs_read "P"` | reading under `P` (`""` is the whole disk) |
| `fs_write "P"`; or `fs_read "P"` in a row that has `file_write` or `dir_write` and no `fs_write` (a tool that writes through its directory: cancho-tools' `write` is `fs_read ""`, `file_write`, `dir_write`) | reading and writing under `P` |
| `net_out "host:port"` | a connection to it |
| `net_in "port"` | answering on it (1024 and up, never the kernel's own) |
| `poll`, `conn_accept`, `conn_read`, `conn_write` | nothing of their own: how a connection is used, as `file_read` is how a file is. Taken beside a `net_in` or `net_out`; a row with one and neither is refused, and says so (docs/db.md, 3b) |
| a place, a machine or a port with no bound (`net_out` alone) | nothing: nothing so wide is lent, and `approve` refuses the row |
| anything else (`ffi`, `exec`, `signals`, a device) | nothing: a row with one is refused by `approve`, since the kernel has nothing of the kind to lend a file |

They become grants of the kind a key has (`keys.cho`: `read:`, `write:`, `net:`, `listen:`), four at most, kept with the
program's entry of the table. One code then answers "may this name be opened" for a key and for a row. A row with more
than four bounded labels is refused by `approve`, said so.

The kernel's own names stay the kernel's whatever a row says: `HOSTKEY.BIN` is no program's, `LOG.TXT` and `OLD` are
not written, and `APPROVED.TXT` (below) is written by `approve` alone.

## 5. `approve`

```
> approve WRITE.ELF
WRITE.ELF 245792 bytes, with its row: 2b1b8783a4850d83
wants: to read and change files, anywhere on the disk
to say yes: approve WRITE.ELF 2b1b8783a4850d83
> approve WRITE.ELF 2b1b8783a4850d83
approved: WRITE.ELF 2b1b8783a4850d83
```

What is said after `wants:` is the grants the row became, the same numbers the kernel then holds the program to, not a
reading of the labels made for people: there is one meaning, and it is the enforced one. For a name approved before
with another row, only what differs (this is the kernel's own answer, QEMU, a connection added to the row):

```
> approve INWORK.ELF
INWORK.ELF 218456 bytes, with its row: f248491ff29765b9 (approved before as b23b45ff0f29dd9d)
adds:  a connection to 10.0.0.1:9
to say yes: approve INWORK.ELF f248491ff29765b9
```

`drops:` for what the row no longer has, and `the same as before; only its code changed` when what is lent is equal.
`approve` alone lists what is approved; `approve --no NAME.ELF` takes a yes back.

- **Who.** An owner's key over SSH, or the console. The shell gives an agent's key and a reader's no command that is
  not a program's, and `approve` asks again itself: a program is not what approves a program. (An agent holding the
  owner's key is the owner; that is #109's and #115's to end, not this.)
- **Where it is kept.** `APPROVED.TXT`, top directory, a line a program: the 64 digits, `NAME.ELF`, and what it is
  lent in the words a line of KEYS.TXT has (`read:/WORK net:10.0.0.1:9`). The words are in the line so that the next
  `approve` can say what differs without the old files. It is the kernel's name, as `LOG.TXT` is: an owner reads it;
  the shell does not write, copy onto or remove it, `put` does not, and a tool or a program file that asks is
  answered 13, whatever its row. Who said yes and when is in the record: a line `approve NAME.ELF <the 64 digits>`
  under the key (or the console), and one `approvals APPROVED.TXT` for the file, whose earlier contents are in `OLD`
  as any file's are.
- **The difference is of what is lent**: a grant that is there and was not, one that was and is not. "Wider" and
  "narrower" (`net_out("*")` where there was a host) are the compiler's to say (cancho#952); until then a bound that
  changed is shown as one dropped and one added, which is true and longer.

## 6. When a file is run

`loaded.begun`, before anything of the file is laid out, asks `approved.judge`: is there `NAME.ROW`? Then the file is
hashed (all of it, once a run), the row read and made into grants, and the number looked for in `APPROVED.TXT`. What
the row lends is kept in the program's block, in memory that is the kernel's, for as long as the program lives.

At a call (`loaded.turn`), before the kernel's function is asked: a path (`folder`, `open`), a name under a handle
(`step`, `stat`, `list`, `rename` both names, `remove`) is asked of the row's grants with what `ksys` would ask of a
key's (to read, to change, to pass through); `dial` and `listener` of its `net:` and `listen:`. Then the kernel's
function asks the session's own grants as it does for every program. The means to change a file (`k[4278]`) are
lent only to a file whose approved row changes files. A file with no row has no grants: every one of those calls is
answered -13.

## 7. What was measured (`./approve.sh`, QEMU's virt machine, 38 checks; CI runs it on both backends)

The files are cancho-tools' own `write`, `peek` and `hash` built `--program`, each with the row `cancho authority`
gives it, and files no compiler made (tests/loaded/make.py). The number `approve` shows is compared with one made by
tests/approval.py; what was written is read by mtools; connections are read from the frames QEMU kept.

1. `WRITE.ELF` with its row, before any yes: does not run; one answer, rule `loaded.not-approved`, naming `approve`.
2. `approve WRITE.ELF` says `to read and change files, anywhere on the disk` and the digits Python makes; wrong
   digits approve nothing; after the yes it runs and **writes**: `NEW.TXT` is on the disk with what was typed. It is the
   first write by a program file. A yes taken back (`--no`): it does not run again.
3. One byte of `HASH.ELF` changed on another machine: it does not run, and `approve` says only its code changed. A
   connection added to a row: it does not run, and `approve` shows the one line `adds:`.
4. **A row is a ceiling.** `INWORK.ELF` is `peek`'s code, which would read anything, with a row that says `WORK`:
   it reads `WORK/COPY.TXT` and is refused `NOTE.TXT` above it, at the console, which may read both.
5. **The forged row.** `FORGED.ELF` asks for a connection and its row says only `io_write`. Approved as its row has
   it, the call is answered -13 and the frames of that whole run hold no connection asked for by the board.
   `DIALS.ELF`, the same bytes with a row that names `10.0.0.1:9`: the board asked for that connection and no other.
6. An agent's key granted `read:WORK` runs `PEEK.ELF` (approved for the whole disk) under `WORK` and is refused above
   it; neither it nor a reader's key can `approve` or list; a reader's key runs a file that reads and is refused, before
   it runs, one whose row changes files (`loaded.reader`).
7. A file with no row prints and ends; one that opens a file is answered 13. A row that asks for foreign code is
   refused by `approve`, the label named, and the file does not run (`loaded.row`).
8. `APPROVED.TXT`: the shell will not copy onto it or remove it, and `WRITE.ELF`, approved to write anywhere, given the
   hash of what the file holds so that the tool has no reason of its own to refuse, is answered 13. The record has
   each yes with its 64 digits and the one taken back; tests/checklog.py finds its chain whole (22 lines); `fsck`
   finds nothing wrong with the disk.

`./loaded.sh` (35 checks now) runs its four tools with rows, approved at the console, and its fuzzing file with a row
that lends reading, so that its 3,000 calls reach the kernel's functions and not only the row's refusal.

**What the fuzzing file found in this slice's code.** The row's check made a path from the handle a call named before
asking whether it was a handle: a handle of any number indexed the table of handles, and the kernel's own check of
an index stopped the kernel. A program file with an approved row could halt the board with one call. A handle that
is none is now left to the kernel's function to refuse, as it does for every program. `tests/manifest_test.cho` (8
tests) has the row's reader with no disk under it: the compiler's own rows for `write` and `hash`, each refusal, and
2,000 rows of noise that must not trap.

## 8. What this is not

- Not a judgement of the code. A program approved to write under `WORK` may write nonsense there.
- Not #109: the yes is typed by whoever holds an owner's key, when they choose; nothing waits for it, and nothing
  asks a person who is not at the console or an SSH session.
- Not the difference the compiler will give (cancho#952), nor budgets (#111).
- Not built on the board: the row is made where the program is. The board's own `authority` of the sources says the
  same thing and could be compared, when the board builds program files (docs/build.md builds images).
- A call the row refused left no line in the record when this was built; since 0.0.73 it does (docs/refused.md).
- **Not measured**: what hashing a file at every run costs (245,792 bytes are hashed a byte at a time before `WRITE`
  begins; it was not timed). Not on a real board. The fuzzing file was not run with a row that lends writing, so the
  kernel's functions that change the disk have been reached by program files only through cancho-tools' `write`.
- `own:` (a program's own files, docs/own-files.md) and the random numbers' file are not in a row's words: a program
  file has neither unless its row's place covers the path.
- The yes is to sixteen digits of the 64: against a second file made to have the same ones between the showing and
  the yes, that is two to the sixty-fourth tries. All 64 may be typed.
- "A no leaves the old version in place" (#107) is not done: a file written over an approved one is a file nobody
  approved, and the old bytes are in `OLD`, to be put back by hand.
