# Programs on the other cores

Written 2026-11-30, before any code for it. The third of the three basic needs the owner named that day (docs/sessions.md,
docs/loaded-programs.md, this). The owner's decision: **the kernel stays alone on core 0; programs run on cores 1 to 3 and
ask the kernel by messages**. It reopens option (d) of docs/programs.md section 2, refused then because two cores would
share the kernel's state; in this shape they do not.

## 1. What there is today

The Pi 4 has four Cortex-A72 cores; the firmware parks three of them in a loop that waits for an address (the "spin
table" at 0xd8..0xf0) and the kernel never gives one. Everything runs on core 0: the kernel's loop, the network, every
program in turns of 10 ms. Two programs that compute (two `hash`es) take twice as long as one.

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
- **Which core a program runs on**: a loaded program (EL0, a program file) starts on a free core of 1 to 3 if there is one,
  else on core 0 in turns as today. Built-in programs (EL1) stay on core 0: they are not kept apart by the processor,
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
- Calls do not get faster: every call still goes through core 0, one at a time. Programs that compute gain; programs that
  mostly ask the kernel (a listing, a copy) gain little.
- Not real-time: core 0 answers in its loop, after the network and the sessions it serves.
