# Programs on the other cores

Written 2026-11-30, before any code for it. The third of the three basic needs the owner named that day (docs/sessions.md,
docs/loaded-programs.md, this). The owner's decision: **the kernel stays alone on core 0; programs run on cores 1 to 3 and
ask the kernel by messages**. It reopens option (d) of docs/programs.md section 2, refused then because two cores would
share the kernel's state; in this shape they do not.

## 1. What there is today

The Pi 4 has four Cortex-A72 cores; the firmware parks three of them in a loop that waits for an address (the "spin
table" at 0xd8..0xf0). Since step 1 (section 7) the kernel gives that address, and cores 1 to 3 wake, turn their MMU on
and wait for work. Since steps 2 and 3 (sections 8 and 9) core N, 1 to 3, runs a program file when a line asks for it with `on N`;
since step 4 (section 10) each core takes its program back at its own tick, so `end` ends it within one, and a core that stops
answering is named by `cores` and given no more programs. Everything else runs on core 0: the kernel's loop, the network, every
other program in turns of 10 ms.

## 2. The rule

**The kernel's state is touched by core 0 only.** Cores 1 to 3 run programs and nothing of the kernel: no `ksys`, no
driver, no `k`. A program on core N that asks for something (`svc`, docs/loaded-programs.md) does not get an answer from
core N: core N writes the call into **its mailbox** and waits; core 0 sees it in its loop, answers it with the same
`ksys` function that answers a program on core 0, writes the answer, and wakes core N.

While core N waits, its program is stopped; so the program's memory, which the answer reads and writes, is touched by one
core at a time. The mailbox is the only memory both sides write, and each of its words has one writer: the asker writes
the call and sets "asked"; core 0 writes the answer and sets "answered". Ownership passes with a release store and is
taken with an acquire load, so nothing is shared *at the same time*. The rule of docs/issues/04 (no shared mutable state)
holds in that sense, and the design says so rather than claiming more.

## 3. The shape

- **A core's runner** (`src/core.cho`, new, and a few instructions of the compiler's runtime): what cores 1 to 3 run.
  Woken by core 0 with an address (the spin table on the Pi, PSCI `CPU_ON` on QEMU's virt), it turns its MMU on with the
  kernel's tables and attributes (so its caches agree with core 0's), sets its vectors, and loops: wait for a program in
  its mailbox; drop to it at EL0 (`cpu_run_el0`); when it comes back (a call, its time over, a fault), write why into the
  mailbox and wait. It holds a capability over its own mailbox and nothing else.
- **The mailbox**: a page per core, in memory both map (cut in `board/link.ld`, a capability whose bound is exactly
  those pages, shown by `./authority.sh`): the program's registers and table, the call and its answer, why it stopped,
  two flags.
- **Core 0's loop** (`getc`'s turn, beside the network and the sessions): for each core whose mailbox says "asked",
  answer the call as `ksys` would and set "answered"; for each that says "stopped", end or account the program; for each
  that is idle while a program waits for a core, give it one.
- **Which core a program runs on**: a loaded program (EL0, a program file) runs on core 1 when its line asks, `on 1`
  (section 8), else on core 0 in turns. Built-in programs (EL1) stay on core 0: they are not kept apart by the processor,
  so they never leave the core that holds the kernel.
- **Time**: each core has its own timer. A program on core N is taken back every 10 ms by its own core's timer, only to
  see whether core 0 wants the core for something else (`end`, a fourth program waiting); otherwise it goes on at once.
- **New `Cpu` names**: `sev`, `wfe`, the barriers (`dmb ish`) and `mpidr_el1` (which core this is), each in the row of the
  function that uses it.

## 4. Steps, each with what shows it

1. **Wake the cores**: in QEMU (raspi4b's spin table; virt's PSCI), each of cores 1 to 3 turns its MMU on and writes
   "up" in its mailbox; `cores` (a new command) lists them. On the real Pi 4 the same, with the firmware's spin table.
2. **One program on core 1**: a loaded program whose calls are answered by core 0; the same bytes as on core 0.
3. **Three at once**: three `hash` program files of three large files on cores 1 to 3 while SSH sessions are served
   by core 0; the wall time against one, measured (the hope: under 1.2 times one, against 3 times today).
4. **Stopping**: `end` of a program on core 2 that loops; a fault on core 3 ends its program alone; a core whose runner
   does not answer within a second is reported and not given programs again.
5. **On the Pi 4.**

Depends on docs/loaded-programs.md slice 2 (a program at EL0 whose calls are `svc`s); nothing here starts before it.

## 5. What this is not

- Not a kernel on every core: the owner chose against it, and the kernel's code keeps its single-core rule.
- Calls do not get faster: every call still goes through core 0, one at a time. Programs that compute gain (section 11); programs that
  mostly ask the kernel (a listing, a copy) gain little.
- Not real-time: core 0 answers in its loop, after the network and the sessions it serves.

## 6. What the compiler gives (2026-12-15)

The owner chose, on 2026-12-15, to change the compiler first, rather than keep cores 1 to 3 safe by rules nothing checks.
What was found: a kernel built with `--target aarch64-none-elf` keeps some of cancho's run-time state in single
variables of the image, one copy for every core (in the compiler, `compiler/runtime/bare.ll` and `syscode.cho`):

- the allocator's record (`cancho_bare_own`, reached through `cancho_bare_arena`), which every `box`, region and static uses;
- the end of the stack that every function checks first (`cancho_stack_end`), which is 0 for the kernel and a block's
  end while core 0 runs a program in a block;
- why the last trap was taken (`cancho_sys_why`), and what a trap does (`cancho_sys_on`, `cancho_runs_hook`).

A second core running cancho code would share all of these with core 0. With it, core 1 traps on its next call, or
allocates from inside a program's block. So the compiler gives the following, in edition 17.

**6.1 A record per core.** Each of cores 1 to 3 has its own copy of those words, and `tpidr_el1` holds its address. On
core 0 `tpidr_el1` is 0, which means today's variables; `main` sets it so first. The stack check, the
allocator and the trap read the register first. That costs core 0 one `mrs` and one comparison per function. A core's
allocator has no memory at all: anything that would allocate there traps, and the trap ends that core alone (6.5).

**6.2 Waking: `cpu_core_start(cpu, "core", n, f, m)`.** Core 0 gives core `n` (1 to 3) a function and an `Mmio` `m`, moved to it.
Core `n` runs `f(its own Cpu, m)`. `f` must be a function's name written there, not a variable, so `cancho authority` follows it and
counts its row. The builtin writes the function, the core's stack (the `n`th 64 KB above `__cancho_core_stacks`, which the link provides)
and its record into the core's slot; cleans the slot out of core 0's cache; writes "started" last; and wakes the core (`sev`). Cores 1 to 3
wait in `cancho_core_wait`, a function the compiler writes. The kernel's boot code branches there with x0 holding the core's number and the
top of the core's stack in `sp`, after the core is powered on: PSCI's `CPU_ON` on QEMU's virt, the spin table on a Pi 3 and a Pi 4. There
the core waits for "started", takes its stack, sets `tpidr_el1` and calls `f`. A core is started once and never comes back; a second
start of the same core traps.

**6.3 A shared piece: `share(m) -> (Mmio, Mmio)`.** A mailbox is memory both sides read, and today's rule is that no two capabilities hold
the same address (`narrow` refuses an overlap). `share` is the one exception: it turns a piece `main` cut into two capabilities with the same
bound, one for each side. The `Mmio` of `split`, every address, cannot be shared. It changes types only. The order of a hand-over is the
kernel's to write, with the next point.

**6.4 Three instructions.** `cpu_do(cpu, "wfe")`, `"sev"` and `"dmb_ish"`. The writer puts the data in the mailbox, then `dmb_ish`, then
sets the flag; the reader reads the flag, then `dmb_ish`, then the data. That is the release and acquire of section 2.

**6.5 A trap on another core.** A trap on core N goes to the kernel's vector, as on core 0. The boot code's fault entry reads `mpidr_el1`;
on cores 1 to 3 it parks the core rather than entering `main` again, since `main` is core 0's. Core 0 sees the core stop answering in its
mailbox (step 4 of section 4).

The compiler's side is cancho's `docs/cores.md` (edition 17). It was booted on QEMU's virt with four processors on both backends:
cores 1 to 3 each ran a function beside core 0, and the third, calling until its stack ran out, was stopped by its own check.

**What this leaves out:** no core but 0 runs `main` or holds the kernel's capabilities; a core holds only its own processor
and the piece it was given. Locks are not added: nothing is written by two cores at once, and the barriers
make the hand-over between them ordered.

## 7. Step 1: waking the cores, and giving them back (2026-12-15)

The owner's choice, on 2026-12-15: a kernel that replaces itself (`load`, docs/load.md; `try`, docs/successor.md) first
takes cores 1 to 3 out of its image, and the kernel it starts wakes them again. The other way, refusing `load` and `try`
while the cores are awake, would stop the way kernels reach the boards.

**7.1 Where things are.** Counted from where RAM starts (0 on a Pi, 1 GB on QEMU's virt), in the half megabyte below the
image that only the stack had:

| | | |
|---|---|---|
| 0x1000 .. 0x2000 | the landing page: where a core waits when it is not running cancho code | device memory in the map |
| 0x2000 | the copier, as before | |
| 0x4000 .. 0x7000 | the mailboxes, a page each for cores 1, 2 and 3 | |
| 0x7000 .. 0xd000 | each core's two translation tables, for the program it runs (section 8.1) | |
| 0x10000 .. 0x40000 | the stacks of cores 1, 2 and 3, 64 KB each (`__cancho_core_stacks`) | |
| 0x40000 .. 0x80000 | core 0's stack, 256 KB | measured: 45 KB in an SSH session and a TLS fetch |

The landing page, the mailboxes and the tables are one capability, `cores`, cut in `main` like the others, and `share`d: core 0 keeps
one, and each core is given one with the same bound. Each word has one writer, as section 2 says.

**7.2 Waking** (board/boot.S, once core 0 has emptied `.bss`, so a core can never read the record of the kernel before):

- the landing page's code is written there (the same bytes from every kernel, so a core already waiting in it is not
  disturbed), and each core's entry word there is set to `_start`;
- on QEMU's virt, PSCI's `CPU_ON` for cores 1 to 3 (a core already on, waiting in the landing page, answers "already on"
  and takes its entry instead);
- on a Pi 3 or a Pi 4 (the processor says which: Cortex-A53 or A72), the firmware's spin table at 0xe0, 0xe8 and 0xf0,
  then `sev`;
- a Pi 5 is not woken: its firmware's way (PSCI through `smc`) is not one QEMU can show. Nor is anything written below
  its image: its device tree reserves 0x0..0x80000 for the firmware's secure monitor (`atf@0`, BL31), where the landing
  page, the mailboxes and the stacks of cores 1 to 3 are on a Pi 3 and a Pi 4. On the real Pi 5, with this: `cores` says
  "cores 1 to 3: not woken on a Pi 5", `mem` maps the landing page as before, and `restart` starts Linux again.

A core that enters `_start` drops to EL1 and sets its vectors as core 0 does; it does not empty the caches (the shared
levels are core 0's), and goes to `cancho_core_wait` on its own stack. Then `main`, once its MMU is on, starts each
core with `cpu_core_start` on the core's runner (`src/cores.cho`). The runner turns its MMU on with the kernel's tables
(the same `mmu_on`), writes "up" in its mailbox, and waits (`wfe`); each time it wakes it counts it, and looks whether
core 0 asked for the core back.

**7.3 Giving back.** Before `load` or `try` starts another kernel, core 0 asks each core that is up for itself back (a
word in its mailbox, then `sev`) and waits, for at most a second, until the landing page says the core is there. The
runner then traps on purpose (`trap()`), and the trap goes where any trap of another core goes: board/boot.S's fault
entry sees a core that is not 0, cleans and empties that core's own first-level cache, turns its MMU and caches off, and
jumps to the landing page. There the core writes which vector brought it (its status word), clears its entry, and waits
for an entry with `wfe`. Nothing it runs is in the image any more, so the copy of the next kernel cannot reach it. A
fault of a core while it runs (section 6.5) goes the same way: the core stops, and core 0 sees why.

A core given back stays in the landing page until a kernel starts: the compiler starts a core once (section 6.2), so a
`try` that is refused after the cores were given back leaves them there until the next start.

**7.4 `cores`**, a command: for each of cores 1 to 3, what its mailbox and the landing page say: running with its MMU on
(and how many times it woke, after core 0 sends an event), stopped by a fault (which vector), or not started.

**7.5 What shows it**, in QEMU's virt (`SMP=4 ./test.sh`, and try.sh), raspi3b and raspi4b, both backends:
`cores` says three cores up with their MMU on, and each count rises between two `cores`; after `try` of the same image,
`cores` in the started kernel says the three are up again (try.sh, case 2). Each of those hand-backs is a runner's trap
taken by the fault entry, so the way a core that faults leaves this image is the one the test goes through.

## 8. Step 2: a program on core 1 (2026-12-15)

The owner's choices, on 2026-12-15: a program goes to core 1 only when asked, `on 1 NAME.ELF ...` (or `start on 1 NAME.ELF ...`);
every other program stays on core 0 in turns, as before. Core 1 had no timer until step 4 (section 10), so a program there
ran until it called the kernel, ended or faulted. And the compiler first, for two things a core needs (cancho's `docs/cores.md`, edition 17):
the cache instructions for code one core writes and another runs (`dc_cvau`, `ic_iallu`), and a way down to a program whose
registers are in a mailbox (`cpu_run_el0_in`), since a core has no allocator to make a slice for them.

**8.1 What core 1 is given.** Two more pages for each of cores 1 to 3, after the mailboxes: a top translation table and a
second-level one, at 0x7000 + 0x2000 (n - 1) and the page after (0x7000 .. 0xd000 in all, counted from where RAM starts).
They are part of the `cores` capability, so a core's share reaches them; core 0 writes them and the core only walks them.

- The top table is the kernel's (RAM + 0x800000) with one entry changed: the 257th gigabyte, where a program's addresses
  are, points at the core's own second-level table rather than at the one core 0 fills for its own turns (`loaded.shared`).
- The second-level table is the program's 512 entries, copied from its block, as a turn on core 0 copies them into the
  shared one. The third-level tables they point at are in the block, so the core walks the program's own.

So core 0 runs its own programs in turns while core 1 runs one: each core reaches a program's addresses through its own
tables, and neither changes the other's.

**8.2 The mailbox.** After step 1's words (+8 the state, +16 "give yourself back", +24 sctlr_el1, +32 the count):

| word | written by | what |
|---|---|---|
| +40 | core 0 | how many times core 0 has said "go": the program's registers and tables are ready, or its call is answered |
| +48 | the core | how many of those it has finished: the program left, and +56 says why |
| +56 | the core | why the program left, as `cpu_run_el0` answers it |
| +1024 .. +1840 | whoever holds them | the program's 102 registers |

Counts, not flags, so no word is written by both: the core runs while +40 is more than +48, and core 0 touches the
registers only while the two are equal. Each side writes its data, then `dmb_ish`, then its count, and reads the other's
count, then `dmb_ish`, then the data (section 6.4).

**8.3 The core's loop** (`cores.runner`): it waits with `wfe` for "give yourself back" or for +40 to move past +48. On a
"go" it puts its own top table in `ttbr0_el1`, empties its TLB (`tlbi_vmalle1`) and its instruction cache (`ic_iallu`), and
goes down with `cpu_run_el0_in(cpu, "el0", box, mailbox + 1024)`. When the program leaves, it writes why, then its count,
then `sev`. Its virtual timer is off from the start, so nothing but the program takes the core back.

**8.4 Core 0's side.** Two halves, so that each runs where its capabilities are:

- `loaded.turn`, in the program's own context (its session, its handles, its row), answers it from its block exactly as it
  answers a program on core 0: a call by the same `ksys` function, its end, or a fault, ended with the same line. A call's
  bytes are copied in and out through the block, so core 0 needs none of core 1's tables. Until core 1 has given the
  program back, its turn is nothing: it is "waiting", due again, as a program the timer took back is.
- `cores.serve` (through `run.serve_core`), in the shell's loop, which holds both the block and the mailbox, moves the registers between them. The
  first time, it also writes core 1's two tables and cleans each 64-byte line of the program's code out to where core 1
  fetches instructions (`dc_cvau`): the pages its tables let it execute, not its heap and stack. It runs once a pass while a program on core 1 is alive, and before each line.

The block's words after its registers say where the program is: +2048 1 if it is core 1's, +2056 0 not begun, 1 its
registers wait in the block for core 1, 3 core 1 has them, 2 they are back for `turn`; +2064 why it left; +2072 1 once its
tables and code were given to core 1. The kernel's word `table.core_at(1)` says what core 1 holds: -1 not up, 0 nothing,
else the block (its address, and the power of two of its size), which no other program is given until core 1 has left it.

`end` of a program on core 1 ends it in the table at once; core 1 stays its until the program next calls the kernel, and
then is free. Refused, with what to do: `on 1` while core 1 holds a program or is not up (one processor, or a Pi 5);
`load` and `try` while core 1 holds a program, since the core would come back into an image that is being replaced.
`cores` says how many times core 1 was sent a program and had it back, and whether it runs one now.

**8.5 What shows it** (loaded.sh, a third run, in QEMU's virt with four processors, both backends): `on 1 HELLO.ELF` prints
what `HELLO.ELF` prints; `on 1 HASH.ELF BIG.BIN` says, byte for byte, what the built-in `hash` says, every call answered by
core 0; `on 1 KREAD.ELF` is ended where it read the kernel's memory, with the line core 0 gives, and core 1 is free again;
`start on 1 LOOPS.ELF` holds core 1, `on 1` is then refused and `cores` says it runs, while core 0 runs `HELLO.ELF` and
answers; and with one processor `on 1` is refused. Then on the Pi 4.

## 9. Step 3: programs on cores 2 and 3, three at once (2026-12-16)

Step 2's shape, for each of the three cores: `on 1`, `on 2` or `on 3` before a program file's name (and `start on N`) runs it
on that core; every other program stays on core 0 in turns. Each core runs one program at a time, so three program files
run at once, each on its own core, while core 0 answers their calls and the lines typed meanwhile.

**9.1 What changes.** What section 8 says of core 1 holds for each core N, with N where it said 1:

- The kernel's words: `table.core_at(n)`, three of the five spare words after the shell's saved ones, so the kernel's state
  is no larger. Each is -1 not up, 0 free, else the block of the program core N holds.
- The block's word +2048 is the number of the core its program runs on (0: core 0, in turns).
- `cores.serve` moves one core's program between its block and its mailbox, with that core's two tables; `run.serve_core`
  calls it for cores 1, 2 and 3 in turn, once a pass and before each line, as it did for core 1.
- A block no core has left yet is given to no other program, and a new block may begin where it ends (an ended program's
  block a core still holds is not free, and is not in the way either); `load` and `try` are refused while any core holds one.
- Refused, with what to do: `on N` while core N holds a program or is not up (one processor, or a Pi 5), and `on` with a
  number that is not 1, 2 or 3, which is no command.
- `cores` gives each core's counts: how many times it was sent a program, how many it gave back, and whether it runs one now.

**9.2 What shows it** (loaded.sh's third run, QEMU's virt with four processors, both backends): `on 2 HELLO.ELF` and
`on 3 HELLO.ELF` print what `HELLO.ELF` prints; `on 3 HASH.ELF BIG.BIN` says what the built-in `hash` says; with
`LOOPS.ELF` started on each of cores 1 to 3, `cores` says all three run, `on 2` is refused, and core 0 still runs
`HELLO.ELF` and answers; then three `HASH.ELF`s of three files, started on cores 1, 2 and 3 one after another, each say
what the built-in `hash` says of its file.

**9.3 Three at once, timed.** `programs` gives an ended program's `for_ms`, from its start to its end, measured by core 0.
Three `start HASH.ELF` lines, run on core 0 in turns, then the same three with `on 1`, `on 2` and `on 3`, then one alone,
and `programs` after each. On the Pi 4 (2026-12-16, main at 85b5f01, the SHA-256 of one 8,000,000-byte file on the card,
each line a second apart):

| run | `for_ms` of each |
|---|---|
| one alone on core 0 | 2,697 |
| one alone on core 1 | 2,857 |
| three on core 0, in turns | 7,864, 7,792, 6,907 |
| three on cores 1, 2 and 3 | 7,734, 7,580, 6,736 |

Three take as long on three cores as on one. HASH reads its file in 64 KB calls, about 125 a file, and core 0 answers
every call and reads the card for it: the card's reads are the time, and core 0 does all of them. QEMU's virt machine
with 32 MB files shows the same (about 17 s each for three, 6.5 s for one).

## 10. Step 4: stopping a program on a core, and a core that does not answer (2026-12-16)

Until this step a program on cores 1 to 3 went back to core 0 only when it called the kernel, ended or faulted: `end` of one
that loops without calling waited for ever, and its core with it. Core 0's programs are taken back by its timer, a tick each
(docs/programs.md); this gives cores 1 to 3 the same.

**10.1 A tick on each core.** Before a core goes down to its program it sets its own virtual timer a tick ahead (the
counter's frequency over 100, as core 0's tick), and turns it off when the program is back. The timer's interrupt reaches
the core through the interrupt controller, as core 0's does, so each core enables it in the controller's registers that are
its own:

- the Pi 4's GIC-400 and QEMU's virt GIC: the enable bit and the priority of private interrupt 27, and the CPU interface's
  control and priority mask, which each core has its own copy of at the same address;
- the Pi 3's per-core block: the core's own timer control word, 0x40000040 + 4 n, set to the virtual timer.

So the cores' capability (`cores.start`'s `Mmio`) holds the interrupt controller's addresses as well as the landing page and
the mailboxes, and core 0 cuts its own share of it into the two it had before: `irq` and the mailboxes. No other address
changes hands; the controller's shared registers (the distributor's control) are written by core 0 alone.

A program taken back by its core's tick comes back as one taken back by core 0's: why it left is 1, its turn is counted, and
core 0 sends it down again at its next pass. Between the two, `end` ends it. So a program on a core that loops is ended
within a tick of `end`, and its core is free for the next. Whether it was ended is read from the kernel's table of programs,
not from the block's first word alone. Core 0 waits for that tick (up to 50 ms) before the next line, so `end 14` and
then `on 1 HELLO.ELF` runs HELLO on core 1 (before the wait, that line was refused on the Pi 4 and in QEMU).

**10.2 A core that does not answer.** Core 0 writes the counter into the mailbox (+64) when it says "go". A core whose
program has not come back a second after that, when it has a tick, has stopped answering: `cores` says so, with how long it
has been, and `on N` is refused for it (`cores.core-deaf`). Its program is ended at core 0's next pass, so that a line
waiting for it (`on N` in front) is answered; the program's block stays the core's until a restart, since the core may still
be using it. Nothing a program does at EL0 can stop its core's tick, so this is shown with `cores deaf N`, at the console
only: core 0 asks core N (+72) to stop answering, and it waits with its timer off. On the Pi 4 (2026-12-16), before the
program was ended, `cores deaf 3` of a free core and then `on 3 HELLO.ELF` held the console until the board was started again.

**10.3 What shows it.** In loaded.sh's run on four processors: LOOPS.ELF on core 1, then `end` of it, then HELLO.ELF on core
1 again, which step 3 refused; the same on cores 2 and 3 at once; and `cores deaf 3`, after which `cores` names core 3 and
`on 3 HELLO.ELF` is refused while cores 1 and 2 still run programs; and `cores deaf 2` of a free core, after which
`on 2 HELLO.ELF` is ended a second later and the console answers. On the Pi 4: LOOPS on a core, `end` of it, and HELLO.ELF
on that core after.

## 11. A program that only computes, timed (2026-12-16)

Section 9.3 timed HASH, which reads its file through core 0 a call at a time: three on three cores took as long as three
on one. WORK.ELF (tests/loaded/work.cho) is the other kind: `WORK.ELF N` steps Park and Miller's generator N million times
and asks the kernel nothing until it says where it ended, so core 0 answers no call between its first line and its last.
Every core gives the same line (`work 10 million: 893153735`, `work 500 million: 936925694`), which Python works out too.

`WORK.ELF 500` with `start`, `programs` after each run, in QEMU's virt machine with four processors on this machine's
(TCG=multi, one host thread a processor):

| run | `for_ms` of each |
|---|---|
| one alone on core 0 | 1,714 |
| one alone on core 1 | 2,002 |
| three on core 0, in turns | 4,873, 5,069, 4,974 |
| three on cores 1, 2 and 3 | 2,032, 2,088, 1,947 |

Three that compute take as long on three cores as one does on one: 1.04 times one on core 1, and 1.22 times one on core 0,
where three on core 0 take 2.9 times. A program on core 1 takes 17 percent longer than on core 0: at each tick its core
gives it back (10.1), and it waits for core 0's next pass to be sent down again.

loaded.sh runs `on 1 WORK.ELF 10` and checks its line; the times are this machine's and are not checked.
