# The compiler on the board, step 1: `check` and `authority`

> **Status: built (slice B of step 1 of issue #35); measured in QEMU only** (raspi3b and virt, QEMU 8.2, both
> backends). Not seen on a board. It answers what `cancho check` and `cancho authority` answer, byte for byte and
> with the same exit status, **for small programs only**: the compiler asks for its whole state at once, sized
> from the program, and a program of more than about 10 KB of source (any program with `--std`) asks for more
> than a program's block holds. Section 5 has the numbers, section 8 what that leaves for the next step.

Issue #35 asks what the kernel must provide for cancho to compile on the board. Step 1 is the compiler's front end:
over SSH, `check NAME.CHO` and `authority NAME.CHO` on files on the card print what `cancho check` and `cancho
authority` print on another machine for the same files. This document was written before the code, from the
measurements in sections 2 to 5, and corrected where the code showed otherwise.

## 1. What is typed

| typed | runs | |
|---|---|---|
| `check FILE... [--std] [--output json]` | `cancho check FILE...` | nothing is added to the line: what is typed is what is compared |
| `authority FILE... [--output json] [--target T]` | `cancho authority FILE...` | |
| `cancho check ...`, `cancho authority ...` | program 5, `cancho` | the same, written out |

`check` and `authority` are short names (`alias` in kernel.cho), as `ls` is `list`; neither was a word of the
shell. The program is `cancho` and its first argument is the command, as on any other machine, so the compiler's
own reading of its arguments (from the third word) is used unchanged. Paths are the card's, through `ksys` as a
tool's are: a path with `..` is collapsed or refused by the compiler itself (`walk`), before `ksys` is asked. The console takes lines of 128
bytes, an SSH command 1,024: a program of many files is checked over SSH.

## 2. What `check` and `authority` are, in the compiler (cancho `aa6397a`, main)

Read in `compiler/cli.cho` and `compiler/cliprog.cho`:

- `cancho check` and `cancho authority` are both `cliprog.program_command`, which reads the files
  (`load_program`), runs `driver.run_many` over them, and reports with `clibase.report_check`.
- **`check` generates the code.** Mode 5 of the driver checks the program, writes its LLVM text, prunes it and
  throws it away (`--help`: "`check` also generates the code and discards it, so a program it accepts is one
  `build` can compile"). A refusal of the code generator is a refusal of `check`.
- **`authority` is read from that code.** Modes 18 and 19 build the module as mode 5 does and read the labels
  from the pruned text (`authority.report`).

So there is no front end without code generation to build in: the LLVM text writer (`emit.cho` and what it
uses) is part of both commands. What is not is everything that starts another program: clang, the linker, the
native backend's assembler (`judge`, `make_through`), `run`, `test`.

`cli.run` takes an `Exec` and a `Clock`, which the kernel does not lend. **cancho gains one file**,
`compiler/clifront.cho` (148 lines, module `selfhost.clifront`): a `run(heap, args, fs, io)` with `check` and
`authority` only, reading the same options the same way and calling the same three functions. `--backend` is
answered "not in this build" (judging by a backend is the backend's code); a command it does not have is a usage
error with status 2. Its row is `heap, io_write, err_write, args, fs_read(""), file_read`: nothing that writes,
nothing that reaches out.

## 3. The files: what is built in

`build.sh` follows `import selfhost.` from `clifront.cho` through a checkout of cancho (`../cancho`, or
`COMPILER=`; CI's `/tmp/cancho`, the tree the compiler itself is built from), and passes the files with the
kernel's. Nothing of the compiler is copied here; `build/compiler.files` is the list.

| | files | lines |
|---|---|---|
| cancho's compiler, all of `compiler/cancho.files` | 142 | 92,303 |
| the closure of `clifront.cho` | 95 | 62,524 |
| of which the native backend (`compiler/native/`), imported by `cliprog` and `clibase` and reached by nothing `clifront` calls | 24 | 18,195 |
| of which `stdsource.cho`, the standard library's text for `--std` | 1 | 341 (886,474 bytes) |

What nothing reaches is not in the image: the native backend leaves out what no call reaches, and LLVM's link
has `--gc-sections`.

## 4. The image: it fits

Built by cancho `aa6397a`'s tree compiled by the compiler of N10 (the closure) and N10's own compiler (the build),
`mem` in QEMU's virt for the ends of code and constants:

| | before (ec35253) | with the compiler | grown by |
|---|---|---|---|
| native: `kernel8.img` | 1,454,320 bytes | 4,264,768 bytes | 2,810,448 |
| native: code / constants | 0x148000 / 0x1b000 | 0x25a000 / 0x1b7000 | 1.1 MB / 1.6 MB |
| LLVM: `kernel8.img` | 800,368 bytes | 3,268,856 bytes | 2,468,488 |
| LLVM: code / constants | 0xaa000 / 0x1a000 | 0x169000 / 0x1b6000 | 0.7 MB / 1.6 MB |
| the room for the image, to `.bss`'s end (docs/memory.md) | 7.5 MB | 7.5 MB | |

The constants are most of it: the library's text (886 KB, for `--std`) and the compiler's own texts (its usage,
which a usage error prints, as on any machine). The native image is 4.3 MB of the 7.5 MB (its `.bss` is the same few KB as before), and
still fits the 8 MB stage, so it can be sent with `put` and `load`. Building takes about 20 seconds more each way
(native 14 s to 33 s, LLVM 23 s to 43 s here).

## 5. The memory: it does not fit, except for small programs

`driver.run_many` asks for the compiler's whole state in one allocation before it parses (`ast.size_for` plus
`ast.emit_size`): 877 words of eight bytes for every token of the program, of which 800 are the four buffers the
code is written into (200 words a token each), and about 2.1 million words whatever the program. Measured on this
machine (the largest `mmap` of `clifront` built for the host; the same sizes are asked on the board):

| program | source | the state asked for | in a program's block (QEMU) |
|---|---|---|---|
| `wrong.cho` (tests/compile) | 366 bytes | 16.2 MB | answered as on the host |
| `hello.cho greet.cho` (tests/compile) | 1,007 bytes | 17.5 MB | answered as on the host |
| `src/clock.cho` | 6,400 bytes | 26.2 MB | answered as on the host |
| cancho's `examples/tour.cho` | 40,028 bytes | 52.2 MB | `programs.memory` |
| `src/fat.cho` | 32,374 bytes | 66.8 MB | `programs.memory` |
| `sim/netpeer.cho src/inet.cho` | 63,004 bytes | 111.9 MB | `programs.memory` |
| `hello.cho greet.cho --std` | 1,007 bytes and the library | 1,147.7 MB | `programs.memory` |
| cancho-tools' `hash`, with `contract/` and `--std` | | 1,426.8 MB | `programs.memory` |
| the kernel, with the tools, the compiler and `--std` | | 6,737.3 MB | |

A program's block is 64 MB, its heap the 48 MB below its stack, and its allocator gives powers of two: one
allocation can be 32 MB less a header. That is about 16 MB fixed and some 1.6 KB a byte of source: **about 10 KB of
source, with no `--std`**. On the host none of this is a cost, because pages that are never touched are never
there; with no paging, every byte asked for must be there.

What the block answers is what it answers for any program (docs/programs.md): `programs.memory`, a line in the
record, and the board goes on. A bigger block would not change the conclusion: `--std` alone asks for more than
the 960 MB the kernel maps, and every cancho-tools tool, and most programs, import the library.

## 6. Decisions

1. **Built into the image, not loaded from the card.** The image holds it with 3.2 MB to spare (native, the
   larger). Loading a program from the card needs what does not exist yet: a format for a program built apart, a
   place it is linked to or a relocation, and a check that what is loaded is checked cancho. That is the open
   question of separate programs, and it is not needed for this step.
2. **The program is cancho's own entry, not a copy.** One new file in cancho, `clifront.cho`, calls the functions
   `cancho check` and `cancho authority` call, so they cannot drift apart: the comparison with the host is a test of
   the kernel's lent system, not of a second front end.
3. **It runs in a program's block like the tools**, lent nothing the tools are not (its labels are a subset of
   theirs, discharged by the block: `docs/authority.txt` does not change).
4. **A key that may only read may run it** (`reading` in run.cho): its row changes nothing and reaches nowhere, as
   `changes` (which is false for it) says. An agent's key runs it as a program, every file it opens asked of the
   key's grants by `ksys.may`.
5. **The block is not grown for it.** Section 5: no block the kernel could give holds a program with `--std`; the
   cost belongs to the compiler's state, and so does the change.

## 7. What is compared

`.github/workflows/qemu.yml`, "the compiler, on the board and on this machine", both backends. A FAT32 volume of
`tests/compile/*.cho`, `src/clock.cho`, `src/inet.cho` and `sim/netpeer.cho`; for each of nine commands (a program
accepted, its authority as prose, as data and for `aarch64-none-elf`, a refusal located in a second file, the same
as data, a file with no `main`, a file not there, no file at all):

- over SSH on QEMU's virt, every byte of the answer and the exit status, against `cancho` on this machine run in a
  copy of the files;
- at the console of the Pi 3, from its SD card, all nine in one boot, the lines between the command and the next
  prompt against the same;
- `check netpeer.cho inet.cho` is answered `programs.memory`, and the console goes on.

Locally, with `COMPILER=/path/to/cancho` and the stamped compiler of N10: both backends passed every comparison,
and the steps around programs and tools (the lent system, the disk, the tools against this machine's, writing,
renaming, a program that goes wrong, a whole answer over SSH, the keys, an agent's key) still pass, both ways.

## 8. What is left, for the next step

- **The compiler's state** (cancho): sized to what a program uses, not 7 KB a token in advance; the four code
  buffers are words where they hold bytes, and their size (200 a token) is a bound, not a need. Until then
  nothing that imports the library is checked on the board. This is the "memory" item of issue #35 and the
  next step's first.
- `--std-dir` would read the library from the card instead of the image (886 KB of constants); with the state as
  it is it changes nothing, so it is not done.
- `./keys.sh` has a reader's key run `check` over SSH (it is not refused; the file it names is not cancho, and
  the compiler says so). An agent's key running it is not tested: `./agents.sh` passes, without it.
- Not tried on a real board.
