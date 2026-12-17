# Programs kept apart by the processor, and loaded from the card

> **Status: built in QEMU (0.0.72): a program file runs at EL0 as a program of the table (sections 10 and 11), is
> answered every call (section 12), and is lent what its row says once a person has approved it (section 13,
> docs/manifest.md, which replaces the signatures of sections 4 and 6); what building changed in this design, section 9.
> On the real Pi 4 since 0.0.110 (section 14).**

Written 2026-11-30, before any code for it. The second of the three basic needs the owner named that day (several SSH
sessions: docs/sessions.md; this; programs on the other cores: docs/cores.md). The owner's decision for it: **both** —
every loaded program is kept apart by the processor, and a signature decides what it is granted.

## 1. What there is today

A program (the tools, `fetch`, `cancho`, `pages`, ...) is compiled *into the kernel's image* (docs/tools.md,
cancho `docs/bare-system.md`). It runs at the kernel's level, EL1, in a block of 64 MB of its own, on a stack of its own,
and reaches the kernel through ordinary calls: `file_read` compiles to a call of a function the compiler writes, which
calls `ksys`. A trap in it ends it alone (programs.md, section 5). What keeps it from writing the kernel's memory or a
device is **only the compiler**: it was checked when the image was built, and nothing else stops it.

So a program cannot be added without building a new image and `put`ting it (programs.md, section 10: "not a way to load a
new program"), and a program that was not checked by this kernel's build must never run as things are: at EL1 it could
do anything.

## 2. The shape

- **A program file**: an ELF executable made on any machine by cancho, `cancho build prog.cho --target aarch64-none-elf
  --program --emit obj` and `ld.lld -T board/program.ld` (cancho's `docs/program-target.md`, built 2026-11-30, alpibrusl/cancho#921).
  It is linked at **one virtual address for every program**, since each has a translation table of its own: nothing is moved and
  no relocation is applied. It holds no kernel: the functions of the runtime are a lent system's, and where a lent system calls the
  kernel's function, a program calls `@cancho_svc(OP, args...)`, which moves OP to x8 and the arguments to x0..x6 and does `svc #0`.
  OP is the operation's number in cancho's `syscode` (1 `out` ... 34 `cut`), the one table of both sides: `ksys` already has one
  function per operation, and it is given the same arguments (section 5). **Its row** (what `cancho authority` says
  of it) travels beside it, with the signature (section 4).
- **It runs at EL0**, the processor's level for programs, with a translation table of its own: its block is the only
  memory it can reach, code read-and-execute, the rest read-and-write and never executed. The kernel's memory and every
  device are in the table but marked for EL1 alone, so a load or a store there is a fault, which ends the program
  alone. The kernel never executes a program's page (PXN).
- **It asks the kernel by `svc`**, which lands in the kernel at EL1 with the program's registers saved. The kernel
  answers with the same `ksys` functions that answer a built-in program today, and every pointer and length the program
  gives is checked to be inside its block before anything is read or written (`user.span`, section 5). Nothing a program
  says is a kernel address.
- **The timer can take the processor back.** A program runs with interrupts *unmasked* at EL0 (the kernel keeps them
  masked at EL1, as always): when its 10 ms are over, the timer's interrupt lands in the kernel exactly as an `svc`
  does, between two of the program's instructions, never in the kernel's own code. So a program that loops without
  asking anything is still given back its turn, and `end` ends it, with no watchdog. The rule "no code runs behind
  cancho's back" holds: the interrupt only ever interrupts a program, and the kernel takes it as a call.
- **The signature decides what it is granted** (section 6): a file signed by an owner's key with `ssh-keygen -Y sign`
  gets the row in its header, as far as the session that runs it may; a file signed by an agent's key gets that key's
  grants; an unsigned file runs with nothing but its own memory, the clock and its session's output.

## 3. What the compiler must do (alpibrusl/cancho)

1. **`--program`**: a module with no `system` block, whose builtins become `svc` stubs instead of being refused. The
   stubs are the runtime's signatures (bare-system.md §2) with a body of three instructions (`mov x8, #n`, `svc #0`,
   `ret`); x0..x5 carry the arguments and x0 the answer, as the platform's calls do.
2. **The program file**: the header (section 4), the parts, the relocation list. Code that is position-independent
   (the native backend's `adrp`/`add` already are) and a list for the absolute words in data.
3. **The vector table and the way down**: two functions of the bare target's runtime, not boot.S (whose rule is boot
   and the fault stub only): `cancho_el0_run(regs, ttbr)` saves the kernel's registers, loads the program's, sets
   TTBR0 and `eret`s to EL0; the vector entries for "from EL0" save the program's registers into `regs` and return
   from `cancho_el0_run` with the reason (svc and its number, the timer, or a fault with ESR and FAR). The kernel sets
   VBAR_EL1 to the compiler's table (a new name in the `Cpu` row, `vbar_el1`, which `./authority.sh` shows). As a
   builtin of the `Cpu` capability, `cpu_run_el0(cpu, regs, ttbr)`, so only a function lent the `Cpu` can drop to EL0,
   and its row says so.
4. **Both backends** eventually; the native one first (cancho-os builds with it by default since 0.0.62).

## 4. The files

*Revised 2026-11-30, when cancho's side was designed: the custom container first written here became a plain ELF.*

| on the card | what |
|---|---|
| `NAME.ELF` | the program: an ELF executable for AArch64, linked at the address `board/program.layout` gives, entry `@cancho_program_start` |
| `NAME.ROW` | its row: the text `cancho authority` printed for it, one label a line |
| `NAME.SIG` | `ssh-keygen -Y sign -n cancho-os-program` of the two together (the SHA-256 of `NAME.ELF`, a new line, then `NAME.ROW`) |

The loader reads only the ELF's program headers (`PT_LOAD`: where each part goes, its length, whether it is code). The signature
is OpenSSH's SSHSIG, so the owner signs with the key they log in with, no tool of ours is needed, and `ssh-keygen -Y verify` on
any machine checks what the kernel checks. A row changed after signing, or an ELF, and the program runs unsigned (section 6).

## 5. The kernel

- **`src/user.cho`** (new, pure where it can be): reads an ELF's program headers (no trap on any bytes, like `fat` and `inet`,
  and tested against files other tools made: `llvm-readelf`'s reading of the same files), lays the parts out in a block, and
  answers `span(block, ptr, len)`: whether `[ptr, ptr+len)` is inside the program's address range, and where that is in the
  block's physical memory (the program's addresses are its table's, not the kernel's).
- **Tables per program**: one more first-level and second-level table each, and third-level pages for the block's
  first 2 MB (code, constants and data at page granularity, so code is never writable); the rest of the block in 2 MB
  entries, EL0 read-write, never executable. Built when the program starts, freed with its block. The `tab` capability
  grows to hold four programs' tables.
- **The table of calls** (`svc` numbers, in x8): the operation's number in cancho's `syscode` (`system_files`, `system_glue`), the
  numbers the lent system's functions already have, so the compiler and the kernel read one table; 1000 is "the program has ended",
  its value in x0, and 1001 "how many arguments".
  `ksys` answers each as it does now; what changes is where the arguments come from (registers, checked spans) and that
  a call whose label is not in the program's granted row is answered "not permitted" before anything is done.
- **The shell**: a word that is not a command and names `NAME.ELF` on the card (in the session's directory, then
  `PROGRAMS/`) runs it, as a line's program is run now (programs.md 13): `run`, `start`, `programs`, `end`, `said` work
  on it unchanged. A file is written with `put` or `write`, as any file is; `put` of `NAME.ROW` and `NAME.SIG` beside it is the signing.
- **The record**: a line `load NAME.ELF <sha256> signed:<key>|unsigned` when one starts.

## 6. What a loaded program is granted

| the file is | it may |
|---|---|
| unsigned, or its signature does not verify | its own memory, the clock, write to its session; no file, no network, no other program |
| signed by an owner's key (the image's, or an `owner` line of KEYS.TXT) | what its row says, as far as the session that runs it may (a reader's session: reading only) |
| signed by an agent's key | what its row says, as far as that agent's `read:` `write:` `net:` `listen:` grants go |

The row is the program's promise, made when it was built and covered by the signature. The kernel cannot check the
code against it, so it enforces it at every call instead: a program whose header says `fs_read("DOCS")` and that asks
for `WORK/X` is refused as if it had no grant. `programs` shows each loaded program's row and signer.

## 7. Slices, each with what shows it

1. **The compiler's program target** (cancho, `docs/program-target.md`, alpibrusl/cancho#921): `--program`, `@cancho_svc`, the
   entry. Shown by every operation's number in the module, the same ten instructions from both backends (`llvm-objdump`), the
   refusals, and cancho-os's kernel images unchanged by it.
2. **Down to EL0 and back** (both repositories): `cpu_run_el0`, the vectors, the tables. Shown in QEMU: an unsigned
   program prints; one that reads a kernel address, writes its own code, or runs a device's register is ended with
   the fault named and the kernel goes on; one that loops forever is taken back by the timer and `end`ed, with `watch
   off`; the kernel's memory after is unchanged (a hash of `k`'s layout before and after).
3. **Every call** (here): the tools built as program files give the bytes the built-in tools give (the existing judges
   of docs/tools.md, run against both); a pointer outside the block is refused for every call (a fuzzing program that
   tries each `svc` with bad spans; nothing traps in the kernel).
4. **Signatures and grants**: `ssh-keygen -Y sign` files; the table of section 6, each row tried, and a file changed
   by one byte after signing runs unsigned.
5. **On the card**: `put` a program and its signature over SSH, run it by name; then on the real Pi 4.
6. (Later, a decision of its own) the built-in programs as files on the card, so that every program is kept apart
   and the image holds only the kernel.

## 8. What this is not

- Not a way to run Linux's binaries, or C. A program file is cancho, built by cancho.
- Not a promise about timing: a program's turn is still 10 ms on one core (docs/cores.md is about more cores).
- A signature says who vouched for the file, not that it is right: the row and the grants are what limit it.

## 9. What building it changed (2026-12-02, as it is built: #106)

Sections 2 to 5 were written before any code. Where they differ from what follows, this is what is being built.

- **A program's addresses are not the kernel's.** Section 2 has every program linked at one address and the kernel's
  memory "in the table but marked for EL1 alone". Both cannot hold at the address the compiler's own test uses
  (0x400000): on a Pi that is inside the kernel's data, which is mapped where it lies. A program is linked at
  **0x4000000000**, the 257th gigabyte: no board this kernel runs on has RAM or a device there (the Pi 5's are in the
  66th). So one top-level table serves the kernel and every program, and running a program is writing one of its 512
  entries and emptying the TLB; `TTBR0_EL1` is never changed, and the kernel never runs on a table in which its own
  memory is something else.
- **Its memory**: 48 MB for code, constants, data and heap (`board/program.ld` ends the heap there), then 8 MB of no
  memory, then **12 MB of stack**. In the kernel's memory the two lie one after the other, 60 MB of a 64 MB block
  (`user.room`). A stack that grows past its end, or a heap that does, meets an address with nothing behind it.
- **Three parts, said by the link script** (`PHDRS`): code read-and-execute, constants read-only, data read-and-write,
  each from a page of its own. Left to itself the linker put the table of addresses it fills in (`.got`, writable by
  its flags, never written) after the constants on their page, which made the constants writable; and kept unwinding
  data no program here reads. `user.judge` refuses a file in which two kinds share a page.
- **What a program says is an address** goes through one function, `user.span(ptr, n)`: where in the program's memory
  those bytes are, or that some of them are not in it. Two ranges, the 48 MB and the stack; a span from one into the
  other across the gap is refused.
- **The vector table stays in `board/boot.S`**, not in the compiler's runtime as section 3 has it. The compiler's own
  backend does not align a function to the 2 KB a table needs. `boot.S` already owns the vectors (all sixteen are
  faults today); its four entries for "from a program" save two registers and branch to the function the compiler
  writes, `cancho_el0_left`. Twenty instructions more in a file whose rule was "boot and the fault stub only": the rule
  becomes "boot, the fault stub, and the four entries a program comes back through".
- **The way down is `cpu_run_el0(cpu, "el0", regs)`** (alpibrusl/cancho, edition 15, being built): `regs` is 102 words
  (the 31 registers, the stack pointer, where it is, its flags, why it came back and for which address, the
  floating-point state), and the answer is which entry it came back through. It takes no table: there is one.
- **A call's arguments are copied.** `ksys` takes slices of the kernel's own memory, and cancho has no way to make a
  slice of an address, by design. So for each call the kernel reads the bytes the program named out of its block
  (through the `Mmio` whose bound is the blocks), calls the `ksys` function as it calls it for a built-in program, and
  writes back what the function wrote. A copy each way, and no pointer of a program's is ever a kernel's.

## 10. Built: slice 2, down to EL0 and back (2026-12-02, 0.0.70)

In QEMU's `virt`, on both backends: **`user NAME.ELF` runs a program file of the card at the processor's level for
programs, in memory of its own, and the kernel is entered again when it asks, when it does what it may not, and when the
timer says so.** Not on a real board yet. (The table below is as it was first built; section 11 is how it runs now.)

| the file | what happened |
|---|---|
| `HELLO.ELF` (cancho, `--program`) | its two lines, a sum made in a region of its own, value 7; one tick taken from it and given back |
| `REACH.ELF` goes deeper than its stack | ended at 0x40037ffff0, sixteen bytes below the stack, where there is no memory (class 36) |
| `LOOPS.ELF` asks nothing, for ever | taken back by the timer 501 times, and ended after five seconds |
| `KREAD.ELF`, `KWRITE.ELF`: the kernel's code read, written | ended at that instruction, the address said (class 36) |
| `WCODE.ELF` writes its own code | ended (36) |
| `XDATA.ELF` jumps into its data | ended (32: an instruction that may not be executed) |
| `PRIV.ELF` reads `sctlr_el1` | ended (0: no such instruction at its level) |
| `MASK.ELF` masks interrupts and loops | ended at the mask (24), before the loop |
| `KPTR.ELF` asks the kernel to print the kernel's memory | answered -14; nothing printed |
| `BADW.ELF` code that is written and executed; `NOELF.ELF` | refused as no program, before anything runs |

After all of it the first program runs again with the same bytes, and the kernel's commands answer.

**And the board is not deaf meanwhile (#114, its first half).** While `LOOPS.ELF` loops, another machine speaks to the
kernel's echo port three times: each answer comes within a hundredth of a second (0.008 s, 0.001 s, 0.007 s in QEMU), the
program still running. (loaded.sh allows two seconds, and a hundred more turns of LOOPS where it saw hundreds: a slow CI
runner gave 194 turns and one answer in 1.2 s on 2026-12-17, the kernel unchanged.) At each tick taken from a program the kernel turns the network (`network.net_pump`) before it
gives the processor back. A built-in program that computes still keeps the processor to itself: on the real Pi 4 the
compiler made the board unreachable for minutes (docs/build.md, section 8). That stays so until the compiler is a
program file too.

*Found by the check itself:* with no link up, turning the network at a tick trapped the kernel, at the first tick of the
first program. It is turned only with a link up, as the kernel's own loop does.

How it is made (`src/loaded.cho`, `src/user.cho`, `board/boot.S`):

- The file's head is read and judged; 60 MB of a block are emptied (no program reads what another left); each part is
  read from the card into its place; the tables are written past the 60 MB, where the program cannot reach.
- One entry of the kernel's top table (the 257th) is pointed at the program's tables and the TLB emptied; when the
  program has ended it is cleared again.
- `cpu_run_el0(cpu, "el0", regs)` (cancho, edition 15, alpibrusl/cancho#963). `docs/authority.txt` gains one line:
  `cpu("el0")`.
- Four entries of `boot.S`'s vector table, five instructions each, lead to the compiler's `cancho_el0_left`.
- **Calls answered**: how many arguments (one), what it writes, a flush, that it has ended. Every other is answered 38
  ("not here yet"): files, the clock and the network are slice 3.
- **The timer**: a program runs with interrupts unmasked. The tick lands in the kernel as a call does; the kernel takes it
  as it takes every tick (`timer.poll`) and goes on with the program. So the rule holds: no interrupt is taken in the
  kernel's own code.

*As first built, the same day, this was a command, `user NAME.ELF`, that ran the program to its end while the shell
waited, counted ticks to five seconds, and turned the network at each. Section 11 replaced it.*

## 11. Built: a loaded program is a program of the table (2026-12-02, 0.0.70)

**A line whose first word names a file `NAME.ELF` runs it as a line runs any program, and `start NAME.ELF`, `programs`,
`said` and `end` work on it unchanged.** `./loaded.sh`, nineteen checks, QEMU's `virt`, both backends.

- `run.program` answers one number for every program of the card (`run.of_the_card`); `run.inside`, which lends the
  kernel as a system to a built-in program, calls `loaded.turn` for these instead.
- **A turn** (`loaded.turn`) runs the program until one of four things, and writes which into the block's first word, where
  the table reads it as it reads a built-in program's:
  - the timer's tick: the program is "waiting", due at once, and counted a turn. The shell's loop then serves the
    network, the sessions and every other program before this one is entered again. So the turn is the processor's
    doing, at any instruction, where a built-in program's is the kernel's at a call;
  - a call that must wait (the kernel's function answered "later"): the program's counter is put back on the call, so
    that entered again it asks again, with what it asked;
  - it ended (call 1000), with its value;
  - a fault: why is 3 when the address is the gap below its stack, 1 when it stopped at the compiler's own trap, 4 (new:
    `programs.fault`, "fault") otherwise.
- **Its registers** wait in the block between turns (102 words at 1,024). The program's 60 MB begin 2 MB into the block,
  its tables follow them.
- **One table for all programs.** The kernel's top table points, from boot, at one second-level table (a page of the
  staging memory nothing else used). A turn copies the program's 512 entries into it, empties the TLB, and clears it
  again when the turn is over: while no program is inside, the 257th gigabyte maps nothing.
- **Calls**: what the program writes and its arguments are answered by the functions that answer a built-in program
  (`ksys.out`, `err`, `flush`, `arguments`, `argument`), so what it says goes where a program's goes: to its session, or
  kept for `said`. The bytes are copied, 4 KB at most a call.

Shown: `LOOPS.ELF` started, listed as running, still running fourteen lines later with a hundred more turns or more, what it said
kept, ended by `end`; `HELLO.ELF` run twice beside it; the nine files that misbehave each ended as section 10 has them,
now as `programs.stack` and `programs.fault`; the kernel's echo port answered within 0.02 s while it all runs.

What it is not yet:

- **Five calls of thirty-four.** No file, no clock, no network for a loaded program: each is answered 38. Slice 3
  (built since: section 12).
- **No signature, no row, no grants** (slice 4). Any key may run a file that is on the card: what an unsigned program can
  do is compute and write to who ran it, which is what section 6 gives an unsigned file. It can spend the processor, ten
  milliseconds at a time among the others.
- **`programs` says a stack of 16 MB** for it: a built-in program's. Its own is 12 MB.
- **`virt` only.** QEMU's Pi 4 has no card; the Pi 3's and the real Pi 4 are not tried.
- **The built-in programs are still part of the image** and still keep the processor until they call: the compiler on
  the real Pi 4 made the board unreachable for minutes (docs/build.md, section 8). That ends when they are files too.

Built before it: `src/user.cho` and `tests/user_test.cho` (the file read and judged, `span`, the tables' entries),
`board/program.ld`.

## 12. Built: every call (2026-12-02, 0.0.71)

A program file is answered every operation of the compiler's list (cancho `docs/program-target.md`): the number in x8, the
arguments from x0, and for each the function of `ksys` that answers a built-in program, given the same arguments. So a
handle, a grant, the host key's refusal, a wait, the record: each is the code a built-in program meets, and none was
written twice. What is new is only how bytes cross:

- **Nothing a program names is used where it is.** Bytes it gives (a path, a name, what it writes) are copied into the
  kernel's own buffer before the function is asked; bytes it is given (a file's, a name of a listing, an argument, the
  pairs of a wait) are copied out after. Every pointer goes through `user.span` first: -14 if any byte of it is not the
  program's. A length less than nothing is -22. A name longer than 1,024 bytes is -36, never cut.
- **32 KB a call.** A read or a write of more is answered with fewer bytes, which is what such a call may always
  answer; the tools ask again. (4 KB before; a hash of 200,000 bytes is seven calls.)
- **A call that must wait** is asked again when the program is entered again, as section 11 has it; the functions answer
  "later" before they have done anything, so asking again is asking once.
- **While it has a draft the timer does not take it back**, as a built-in program is not left then (the draft is in
  the staging memory, which is one).

**What a program file is not answered: anything that changes or reaches.** A file that begins to write (`step` to make
or add to one), a rename, a removal are answered 30, a system that is read only: the kernel lends the means to write
only to a program whose row says it writes (`k[4278]`), a row the compiler wrote when the image was built, and nobody
has written a file's. For the same reason a connection out (`dial`) and a port listened on (`listener`) are answered -13
here, before `ksys` is asked. So a program file today reads what the key that ran it may read, says it to whoever ran
it, and asks the time. That is this slice's decision, and it is slice 4's to end: a manifest (#107) is what will say
what a file writes and reaches, and a person's yes to it what lends it.

**Two things the tests found**, neither of which a test of the earlier slices could have:

- **A program's memory must begin at a whole 2 MB** (`user.placed`). Most of it is mapped in blocks of 2 MB, and the
  processor does not read the low 21 bits of such an entry; the blocks the kernel gives begin a megabyte off. So past
  its first 2 MB (mapped page by page, and right) a program's memory was a megabyte away from where the kernel copied
  a call's bytes. Still inside its own block: nothing of another's was reachable. `seek` built as a program file found
  it: its second file's buffer was the first that far in, and it read zeros.
- **A turn is a whole tick.** The shell's loop wakes at the timer and could enter a program before moving the timer's
  time on; the program was then taken back before its first instruction. One that had just waited asked its wait again
  from the start, at every tick, for ever. `loaded.turn` moves the time on before it enters.

And one the fuzzing file found in this slice's own code: a length of the pairs of a wait, times eight, overflowed, and
the kernel's own arithmetic check stopped the kernel. A program file could halt the board with one call. The length is
judged before it is multiplied.

Shown (`./loaded.sh`, a second run on a disk made writable; thirty-two checks with section 11's):

- `HASH.ELF`, `LIST.ELF`, `PEEK.ELF`, `SEEK.ELF`: cancho-tools' own sources built `--program`. Every line each says is
  the line the same tool built into the kernel says, of 200,000 bytes, a directory, a text, a word looked for in two
  files; the hash is the one Python gives the bytes.
- `PEEK.ELF HOSTKEY.BIN` is refused; `WRITE.ELF` writes nothing (errno 30); `CLOCK.ELF` asks the time twice;
  `DIAL.ELF` is answered -13.
- `FUZZ.ELF` (tests/loaded/make.py): 3,000 calls, every operation but the one that waits for typing, with the arguments
  likeliest to be believed by mistake: handles that are not its, lengths of nothing, less than nothing and more than
  everything, pointers at the kernel, at nothing, at the last byte of its own memory, the kernel's own names (`..`,
  `HOSTKEY.BIN`, `OLD`). It reaches its end, the kernel goes on, and afterwards the disk has the names it had, the
  five files looked at have the bytes they had, and another system's checker finds nothing wrong. Six other seeds were
  run by hand (`FUZZ_SEED`), with the same end.

What it is not yet:

- **3,000 calls are not all calls.** The fuzzing file shows no call it made stops the kernel, not that none can. The
  functions it reaches were written for programs the compiler had checked (a path held to its capability's prefix, a
  name held to one component, before the kernel is asked); a program file promises nothing, and the kernel's own
  refusals (`files.folder`, `named`) are now the only ones.
- **No connection, no write** (above); so `receive`, `send`, `take`, `write`, `write_at`, `cut`, `rename`, `remove`
  are reached only to refuse. They are not shown working for a program file.
- **Input** (`in`) is answered, and not shown: a program file's typing is not collected over SSH (`takes_input` knows
  only the image's tools).
- **`virt` only**, still; and the built-in programs are still part of the image.

## 13. Built: what a file is lent (2026-12-02, 0.0.72)

Slice 4, and not as sections 4 and 6 had it. Those gave a file what a signature made on another machine vouched for.
What is built is docs/manifest.md: the row beside the file is its manifest, a person says yes to the two on the board
(`approve`, to a hash of them), and the kernel holds the program to the row at every call. No signature is read. Why
the change: a signature says who vouched, on a machine the board cannot see; the yes is given here, to words the
person was shown, and is in the record. (Signed files may still come: they would be another way to the same yes.)

So section 12's decision is ended as it said it would be. A file with an approved row that changes files writes
(`./approve.sh`: the first write by a program file); one whose row names a machine connects to it. And it is narrower
than section 12 where nothing was said: a file with no row is lent nothing of the disk, and no longer reads what the
key that ran it may read. `./loaded.sh` gives its four tools their rows and approves them (35 checks).

## 14. On the real Pi 4: an error the bus kept (2026-12-05, 0.0.110)

The first program file run on a real board (demonstration 2, docs/lending.md) was approved and then ended at its first
instruction, as a fault. The answer now says what the processor said (`syndrome`, ESR_EL1's low 32 bits) and where it
was reaching (`address`, FAR_EL1), and on the Pi 4 it said `0xbf000002`, address 0: class 0x2f, an **SError**, an
error the bus reports later than the access that caused it. Not the program's: it had run one instruction.

- **Where it came from.** The kernel ran with every exception masked (board/boot.S, `0x3c5`), so an SError raised by
  something the kernel did waited, pending, and a program's level, which runs unmasked, was the first place it could be
  taken. On the Pi 4 a read through the PCIe bridge of what is not there gives one; QEMU's machine never does, which is
  why every suite passed.
- **What is changed.** The kernel unmasks SErrors once it has its stack and its note, and its own SError vector is a
  stub that counts the error, keeps its syndrome in the note (`__fault_note` + 8 and + 16) and returns to where the
  kernel was. So a program is ended only for what it did.
- **What it does not do.** It does not find which access raised it, and it does not stop one: an SError is reported
  too late to say. A kernel that goes on after one trusts that the access it came from was a probe; a write lost to a
  device would be lost the same way it was before.

## 15. How long a start takes (2026-12-17)

On the Pi 4, `start` answered about 580 ms after HASH.ELF's line ([`sdcard.md`](sdcard.md), "Before
step 2"), and reading its file takes about 3 ms of that. Before anything is made faster, the start is timed in its parts.
`disk time`, at the console, now says on a second line, since it was last asked:

- how many programs started, and the time from the line to the first instruction;
- of which emptying the program's memory: the 48 MB and the 12 MB of stack, written with zeros eight bytes at a time
  (`loaded.laid`), so that no program reads what another left;
- reading its parts from the file into that memory, a byte at a time;
- writing its tables;
- and what is left: finding the file, judging it against its row (`approved.judge`), and reading its head.

The counts are five more words after `disk time`'s six. They change nothing a program sees. In CI, loaded.sh checks
that no program started before the first `disk time`, and that HASH.ELF's start after it is counted, with its memory
emptied and its parts read in. On the Pi 4: `start HASH.ELF` of the 8,000,000-byte file, then `disk time`.

**Measured on the Pi 4** (2026-12-17, its card at 50 MHz; HASH.ELF of T3A.BIN, 8,000,000 bytes, on core 0; the same
start for ROBOT.TXT, to the microsecond):

| part of the start | ms |
|---|---|
| finding the file, judging it against its row, reading its head | 142 |
| emptying the program's 60 MB, eight bytes at a time | 189 |
| reading its parts into it, a byte at a time | 18 |
| writing its tables | 0.6 |
| the start, from the line to the first instruction | 349 |

The "about 580 ms" of [`sdcard.md`](sdcard.md) was the `for_ms` that `start` answers, which also holds the program's
first turn. Of HASH's 1,353 ms in all: the start 349, the reads of its file 472, the answers written into its memory 187,
and about 345 its own work and its turns. So the next steps are emptying the memory (189) and judging the file (142).

### Emptying faster (2026-12-17)

**Why it takes 189 ms.** `laid` writes 7,864,320 zeros of eight bytes, and each is one `mmio_write64`. The compiler
gives every one its checks: that the address is a multiple of eight and inside the capability's two ranges. Then the
loop adds eight to the place, compares it with the end, and jumps back. On the Pi 4 a write and its share of the loop
cost about 24 ns: 330 MB a second, far below what the Pi 4's memory takes.

**The change.** Eight writes each time round the loop, 64 bytes, with the place counted from the memory's start, not
added to it at each write. The room (60 MB) is a multiple of 64, so nothing is left over. Every write keeps its checks,
and the memory is emptied as before: no program reads what another left.

**What shows it**: in CI, loaded.sh's 74 checks, unchanged. On the Pi 4, `disk time` after HASH.ELF of T3A.BIN says
how long "emptying its memory" took, against 189 ms.

**If it is not enough**: a block could be emptied only where its program has touched it. That needs its 2 MB pieces
mapped when first touched, and every way the kernel writes into a program's memory to empty the piece first. That is
its own design.

**Measured on the Pi 4** (2026-12-17, HASH.ELF of T3A.BIN, the same board and card):

| | before | now |
|---|---|---|
| emptying the program's memory | 189 ms | 19 ms |
| the start, from the line to the first instruction | 349 ms | 179 ms |
| HASH, start to end | 1,353 ms | 1,184 ms |

Emptying is now near what the memory takes, so mapping memory when first touched is not needed for it. What is left of
the start is judging the file (142 ms).

### Answers written faster (2026-12-17)

**Why it takes 187 ms.** A call that gives a program bytes (`read`, `read_at`, `argument`, `next`, `receive`, `peer`,
`random`) has them in a kernel buffer first, then writes them into the program's memory one `mmio_write8` each, with its
checks. HASH reads 8,000,000 bytes: on the Pi 4 that copy is 187 ms of its 1,184 ([`sdcard.md`](sdcard.md)), about
23 ns a byte.

**The change.** Where the program's place is a multiple of eight, eight bytes are put together into one word and
written with one `mmio_write64`, the lowest byte first, as the processor keeps them (little-endian). The bytes before
the first such place and after the last whole word are written one at a time, as before. Every write keeps its checks,
the same bytes land in the same places, and a call that gives nothing writes nothing.

**What shows it**: in CI, loaded.sh's checks, unchanged: HASH as a program file says byte for byte what the built-in
hash says, and `disk time` says the answers were written. On the Pi 4, `disk time` after HASH.ELF of T3A.BIN says how
long "writing the answers into the programs" took, against 187 ms.

**Measured on the Pi 4** (2026-12-17, HASH.ELF of T3A.BIN; the digest it says, `said`, is the one the built-in `hash`
gives):

| | before | now |
|---|---|---|
| the answers written into HASH's memory | 187 ms | 15 ms |
| HASH, start to end (runs after the first since the board started) | 1,184 ms | 1,003 ms |

Of the 1,003 ms: the start 179 (of which judging the file 142), the reads of the file 471 (the card 433), the answers 15,
and about 340 HASH's own work and its turns.

### Where a program's time goes (2026-12-17)

On the Pi 4, HASH of 8,000,000 bytes takes 1,003 ms: its start 179, the reads of its file 471, its answers 15. Nothing
measures the other 340: its own work (SHA-256), and the time it is not inside at all.

**How a program on core 0 runs.** A turn enters it (its registers and its tables put in place), runs its code until
it calls or the timer's tick comes, answers a call at once and goes back in, and ends at the tick, or at a call made
when it has been inside 10 ms or more (`ksys.turn`: the call is asked again at its next turn). Between two turns the
kernel's own loop runs: the console, the network, the other programs.

**What is counted** (core 0 only; a program on cores 1 to 3 runs on its own core, docs/cores.md), and said on a third
line of `disk time`:

- the turns, and their time from entering to leaving;
- of which in the program's own code (`cpu_run_el0`, from going in to coming out);
- of which answering its calls and the timer's ticks;
- what is left of the turns: entering and leaving (the registers, the 512 words of its tables, the TLB);
- the kernel's own time between a turn that left its program due again and the next turn.

The counts are six more words after the starts'. They change nothing a program sees. In CI, loaded.sh checks that no
turn is counted before the first `disk time`, and HASH.ELF's after it. On the Pi 4: HASH.ELF of T3A.BIN, then `disk time`.

**Measured on the Pi 4** (2026-12-17, HASH.ELF of T3A.BIN, the third run since the board started: 989 ms start to end):

| | ms |
|---|---|
| the start (judging the file 138) | 175 |
| its 64 turns | 628 |
| of which its own code (SHA-256 of 8,000,000 bytes) | 135 |
| of which answering its calls (the reads of its file 463, of which the card 425) | 488 |
| of which entering and leaving | 6 |
| the kernel's own loop between a turn and the next | 63 |
| not counted by these: between its start and its first turn, and after it ends | about 120 |

So HASH's own work is a seventh of its time; the card is still the most (425 ms), then the start (175), then the
kernel's loop between turns (63, about 1 ms a turn), then the 120 ms these do not count yet.

### Judging a file faster (2026-12-17)

**Why it took 138 ms.** Before a program file runs, the kernel finds it and hashes it (SHA-256) to check its approved
row (`loaded.found`, `approved.judge`). On the Pi 4 that was 138 of HASH's 175 ms start. Timed part by part on the Pi 4
(a kernel built only to measure, HASH.ELF of 213,288 bytes):

| part | ms |
|---|---|
| finding the file (`found`) | 29 |
| finding which directory holds it, again (`program_dir`) | 20 |
| finding it again, reading it and hashing it (`digest_in`) | 54 |
| finding and reading its `.ROW` | 11 |
| finding and reading `APPROVED.TXT` | 12 |

Most of it is looking names up: eight lookups for one start, four in the top directory and four in `PROGRAMS`, and each
went through its directory to the end, even after the name, because a lookup also finds the free place and the last
cluster that one making a name needs.

**The change, in three parts.**

- A reader's lookup stops at the name (`disk.seek`; `disk.look` still goes to the end, for those who make a name).
  `program_dir`, `found`, `get_in` (and so `get`) and `digest_in` use it.
- `digest_in` reads the file as a program's reads have since step 2 (docs/sdcard.md): a run of sectors, extended while
  the next cluster follows on the card, up to 128, in one command (`disk.read_sectors`, the same `read_run`). Where the
  next cluster is not the following one, the run ends and the next starts there. Without a card (virtio), a sector at a
  time, as before.
- Each sector's bytes go to the hash in one call, whole blocks of 64 four bytes to a word, not a byte a call.

The same bytes are hashed and the same entry is found (a directory names a file once), so every judgment is the same.

**Measured on the Pi 4** (HASH.ELF of T3A.BIN, not the first run since the board started):

| | before | now |
|---|---|---|
| finding the file and judging it | 138 ms | 106 ms |
| a program's start | 175 ms | 142 ms |
| HASH, start to end | 989 ms | 938 ms |

Of the 32 ms: the bytes a call to the hash 3, the runs 5, the lookups stopping at the name 24.

**What shows it:** in CI, loaded.sh as before (a program file with a row nobody approved does not run, and `approve` shows
the same digits for HASH as another SHA-256 implementation makes of its bytes), and the SD card step (`sum`, `hash`, files
written, then fsck.fat, mcopy and the record's checker). By hand on the Pi 3 in QEMU: `sum` (the same `digest_in`) of a
file in 13 pieces on a FAT16 card, of a file in one piece and of a one-cluster file, each the host's SHA-256.
