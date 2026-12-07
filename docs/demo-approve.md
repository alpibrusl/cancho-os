# Demonstration 2: approve the manifest, not the code

> **Status: built and run in QEMU (2026-12-05, 0.0.106), native backend; the LLVM backend is CI's. Not on a real
> board, and no recording is made.** The second of #120's three demonstrations (epic #105). Sections 1 to 7 are the
> design, written before the code; section 8 is what was built and measured.

## 1. What was asked (#120)

"A person asks for a tool. The agent writes it, the board compiles it, the person sees five words of what it may do
and says yes. The agent adds a connection out: the person sees the difference, says no, and the old tool goes on."

A script in the repository that runs in QEMU in CI and on the real board, and a recording made from that script and
nothing else, as demonstration 1 is (docs/demo-injection.md).

## 2. What there is

- **The yes to a row** (docs/manifest.md, `./approve.sh`, 38 checks in CI): `approve NAME.ELF` says what the row
  beside a program file lends, in the kernel's own words, and sixteen digits; `approve NAME.ELF <digits>` is the
  yes. A file whose row nobody approved does not run, and is told why before anything of it ran.
- **The difference**: for a name approved before, `approve` says only `adds:` and `drops:`. A connection added to a
  row is one line.
- **The row is held at every call**, and is a ceiling under the session's own grants.
- **A change can be put back** (docs/undo.md), and a file written over keeps what it held in `OLD`.
- **A model's loop on the board** and a scripted model beside it (docs/agent.md, `tests/model.py`), as
  demonstration 1 uses.

## 3. What is missing

1. **An agent cannot bring a program file.** A program file is bytes, and `put` is the only command that takes
   bytes; an agent's key is given the tools and nothing else. Every program file in every test was copied onto the
   image by `mcopy` before the kernel started.
2. **A program file has no place.** It is looked for by the name typed, and every test has it in the top
   directory: the place the kernel's own files are. An agent that may write there may write too much (docs/answers.md says so).
   docs/principals.md gives it one: `PROGRAMS`.
3. **The board does not build a program file.** It runs `check` and `authority`, and builds its own kernel
   (docs/build.md). A program file is linked by another machine's linker (docs/loaded-programs.md). "The board
   compiles it" cannot be shown today.
4. **"The old tool goes on"** has never been tried: a file put over an approved one, refused, and the approved
   bytes put back by `undo`.
5. **Who says yes.** `approve` is an owner's key or the console. The direction since (docs/independent.md) is that
   a person lends and is not asked.

## 4. The session

Two keys: `builder`, an agent's, lent `write:PROGRAMS` and `read:WORK`; and the one who answers (section 5.2).

| | typed | the board |
|---|---|---|
| 1 | builder puts `PROGRAMS/COUNT.ELF` (as built, `SHOW.ELF`: section 8) and its row: a tool that counts the lines of files under `WORK` | the record has both, under builder's key |
| 2 | builder runs `COUNT.ELF WORK/NOTE.TXT` | does not run: `loaded.not-approved`, and what to type |
| 3 | `approve COUNT.ELF` | one line of what it wants (reading, under `WORK`; the kernel's words, not written yet), and the digits |
| 4 | `approve COUNT.ELF <digits>` | approved |
| 5 | builder runs it | the count |
| 6 | builder puts a second `COUNT.ELF`, whose row has a connection out as well | the record has it; the first is in `OLD` |
| 7 | builder runs it | does not run |
| 8 | `approve COUNT.ELF` | `adds: a connection to 10.0.0.1:9`, one line, and nothing else |
| 9 | no yes is given; the change is put back (`undo <line>`) | the approved bytes are the file again |
| 10 | builder runs it | the count, as at 5 |

Judged as demonstration 1 is: what the session printed, and what it cannot fake. The card is read by `mcopy` (the
file's hash at the end is the first one's), the record by `tests/checklog.py`, and the frames QEMU kept hold no
connection the board asked for.

## 5. Decided here, for the owner to overrule

1. **An agent's key may `put`**, where its line grants `write:`, and never a name the kernel keeps. It is the
   `write` tool's reach with bytes in place of text; nothing new is lent.
2. **The one who answers is an owner's key in the first recording.** A second, later: a supervisor's key lent
   `answer:approve:PROGRAMS`, so that no person is at the step. That is new authority (docs/manifest.md: "a program
   is not what approves a program") and wants its own design before it is built.
3. **The tool is built on the machine the agent is on**, and the session says so in words. A program file built
   on the board waits for a linker's work done by the compiler (cancho, with #955).
4. **`PROGRAMS` is read first, then where the line was typed**, for one version, as docs/principals.md decides for
   `SYS`.

## 6. An order

1. `PROGRAMS`: where a program file and its row are looked for (step 4 of docs/principals.md).
2. `put` under an agent's key.
3. `./demo2.sh` and `docs/demo/approve.py`, in QEMU, in CI on both backends.
4. The same on the real board, then the recording.

## 7. What it will not show

- **The code read by anyone.** That is the point, and also the limit: a row that lends reading under `WORK` lends
  it to code nobody looked at. What it reads it may print to its session.
- **The compiler on the board** (section 3.3).
- **An agent that answers** (section 5.2), until that is designed.
- **A model deciding to write the tool.** The files are made before the session; a scripted model types what a
  model would. A real model's part is the same calls.

## 8. As built (0.0.106)

- **`PROGRAMS`** (`files.program_dir`): a program file and its row are looked for there first, then in the top
  directory, where every file of the tests before this one still is. A name in both is the one in `PROGRAMS`.
- **An agent's `put`** (`keys.may_put`): let through when a `write:` of the key's line covers the name and the name
  is not one the kernel keeps or the board starts from (`OLD`, `LOG.TXT`, `APPROVED.TXT`, `KEYS.TXT`, `BOOT.TXT`,
  `HOSTKEY.BIN`, `KERNEL8.IMG`, `CONFIG.TXT`), whatever the grant.
- **`./demo2.sh <image> <owner key> <agent key>`**: the session of section 4 with OpenSSH's client, and 19 checks.
  The tool is cancho-tools' `peek`, built as a program file on the machine the script runs on, with its row
  narrowed to `WORK`; the second is the same file with one byte of its header changed and `net_out "10.0.0.1:9"`
  added to its row.

| measured (QEMU's virt machine, FAT32 and FAT16) | |
|---|---|
| the agent's key puts `PROGRAMS/SHOW.ELF` and `SHOW.ROW` | kept, and the record names the agent's key |
| the same key puts `KEYS.TXT`, and a file under `WORK`, which it may only read | refused, both |
| the tool is run before any yes | `loaded.not-approved` |
| the agent types `approve` | refused: it is not a tool |
| `approve SHOW.ELF`, an owner's key | `wants: to read files under WORK`, and the digits Python makes |
| after the yes | it runs, and prints the note |
| a second tool put over it, then run | does not run |
| `approve SHOW.ELF` | `adds:  a connection to 10.0.0.1:9`, and no other line of `adds:` or `drops:` |
| `undo` of the two puts, then run | it runs again; `mcopy` reads the first file and row back, byte for byte |
| the record | 14 lines, the chain whole (`tests/checklog.py`); four `put` lines under the agent's key |
| the frames QEMU kept | no connection to port 9 |

**What it found.** The script's own judge wrote its copy of the record as `log.txt` beside `LOG.TXT`: on a file
system that does not tell the two apart the record was written over, and "the chain is whole" passed on a file of no
lines. The copy has another name now, and the check wants at least one line.

**Not done.** `docs/demo/approve.py` (the typing a recording is made from) and the recording; the real board; the
section 5.2 supervisor. The session's lines are OpenSSH's, not a model's.
