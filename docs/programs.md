# Programs that stay, and programs that fail

> **Status: slices 1 to 6 built (0.0.60); sections 12 to 15 are slices 3 to 6.** For #52 (a program that keeps running beside the shell) and #53 (a
> program that fails ends alone), of the epic #60. Every number here says how it was got; what was not measured is
> listed in section 8. The compiler changes it asks for are described, not made. Section 11 was left to the owner,
> who took what it proposed (2026-11-28); it now says what was decided.

## 1. What is missing

Today (0.0.48) `hosted` in `src/kernel.cho` runs a program inside the one `system ksys(...) in { }` block of the
image and comes back when the program has ended ([`tools.md`](tools.md), cancho `docs/bare-system.md`). Three
things follow from that:

- **Nothing else runs meanwhile.** The shell, the network and SSH are served from the shell's loop (`getc`), and
  the loop is not running while a program is.
- **A program that serves cannot exist.** cancho-db's engine waits for its connections in one loop
  (`poller_wait`, cancho-db `src/serve.cho`); here that wait would never return to anybody.
- **A trap in a program is a trap of the kernel.** Every check of the language ends in `udf #0xc11f`, the
  processor takes the exception, `board/boot.S` throws the stack away and enters `main` again, and `main` reports
  and resets the board. The kernel's state was in a region of the first `main`, so the second cannot go on.

What exists and is kept: interrupts stay masked and polled; no code runs behind cancho's back; the kernel has no
foreign function and `board/boot.S` gains no logic; a program is lent what it has and reaches the disk only by
asking `ksys`.

## 2. How a program that waits gives the processor back

### What the first user holds across a wait

cancho-db at `a92ea11`, `src/serve.cho`, read for this:

- `run` (line 1451) takes **twenty** borrowed parameters from its caller (the pager, the engine, the buffers of
  every connection) and holds, across `poller_wait` at line 1462: all twenty, a `Poller` and a `conns.Table`
  (both linear), one region and one borrow.
- There is a **second** place it waits: `writable` (line 276), which makes a poller of its own and waits up to
  the server's limit for one client to take bytes. It is called from `put` (line 307), which every answer to a
  client goes through.
- `conn_read` and `tcp_accept` do not wait there: they answer `Again`.

So what cancho-db holds across a wait is not one value. It is a stack: frames of several functions, each with
borrows of what its caller owns.

### The ways compared

**(a0) A stack for each program, and a switch the kernel writes.** The familiar one: a function `switch(from, to)`
the kernel calls where it likes, and `hosted` running once on each program's stack. Refused, for three reasons.
The kernel cannot write it: a switch changes the stack pointer, cancho has no way to say that, and the rule here
is no foreign function and no callable symbol in `boot.S`. It breaks the lending: each program's stack would be
inside its own open `system` block, and each block holds `con`, `k`, `h` as a unique borrow, so two unique borrows
of the kernel's state would be alive at once. And it lets the kernel be left in the middle of one of its own
functions, with its state half changed, which is the shared mutable state `docs/issues/04` keeps out.

**(a) A stack for each program, and the switch written by the compiler at the edge of the block.** The `system`
block becomes a block that can be left and entered again. A program runs on a stack in its own memory. It leaves
in three ways, all the same code: it ended, it waits, or it trapped. Leaving ends the lending, as the closing
brace does today; the kernel is entered again after the block. Entering the block again with a program that
waits lends again and goes on where the program was. The switch is a fixed run of instructions the compiler
writes into the module, as it writes `cancho_trap` and the functions of `syscode.cho`. The kernel calls nothing
foreign and `boot.S` does not change. This is the one recommended; the rest of the document is its detail.

**(b) The program written as a step function the kernel calls.** Honest about what is held: between two calls a
program is one value, and its type says what is in it. Refused for now, for what it costs and what it does not
save:

- cancho-db would be rewritten, not adjusted. The twenty borrows of `run` would have to become things the
  program owns, since a borrow cannot be kept in a value that outlives it; the loop's body would become the step;
  and `writable`, several calls deep, would have to become a state of every function above it.
- cancho-tools would not change (none of the nine waits), so nothing is learnt from them.
- It does not give #53. A trap in the middle of a step must still come back to the kernel, which needs the
  kernel's saved registers and the program's memory thrown away: half of a switch and all of section 5. With
  (a), the other half is the same twenty-five instructions.

**(b') The compiler turning a waiting program into steps.** The row already says which functions can wait (`poll`
is in theirs), so the compiler knows which to transform. But a frame kept across a wait holds borrows and open
regions, and making those into a value is the hard part of every language that has done it. It is a large change
to a compiler whose every new statement is known in ten places (`bare-system.md`, section 10). Not now. If it is
ever built, the system side of (a) (what `ksys` answers, the table of programs) does not change.

**(c) The wait as a call.** `ksys`'s waiting function could call one turn of the kernel's loop and return when
what was waited for is there. No switch and no compiler change. It serves exactly one waiting program: a second
that waits is called from inside the first's wait and sits on top of it, so the first cannot go on until the
second has ended. And a trap still ends everything. Refused.

**(d) A program on another core.** The Pi 4 has four and three are parked. Two cores means the kernel's state is
shared between two things running at once. Refused: it is the opposite of what this kernel is built on.

**(e) The processor's protection** (a lower exception level, a translation table for each program). The epic puts
it afterwards, as hardening. What (a) fixes on the way to it: a program's memory is one range of addresses, which
is what a table would map.

### Judged by what cancho's rules make checkable

| | (a0) kernel's switch | (a) the block's switch | (b) step function |
|---|---|---|---|
| what a program holds across a wait | its stack, and a share of the kernel's | its stack, all of it inside its own memory; handles; nothing of the kernel's | one value of a known type |
| the kernel's state while a program waits | lent to several at once | lent to nobody: the block is closed | lent to nobody |
| can the kernel be left half way through its own function | yes | no: a program is left only between two answers | no |
| what the lending of the block means with two programs alive | not sound | what it means today, for one at a time | what it means today |
| cancho-db's loop | unchanged | unchanged | rewritten |
| a trap ends the program alone | no | yes, by the same code | only with half of (a) added |
| asked of the compiler | a foreign function | sections 3 and 5 | nothing for waiting; section 5 for traps |

What (a) gives up against (b): what a waiting program holds is not written in a type. It is stated a level down
and checked there: everything it holds is inside its block or is a number in a table of the kernel's (section 5),
and `programs` lists both.

### What the lending means when two programs are alive

The compiler takes one `system` block and keeps what is lent in globals (`@cancho_sys_on`, `@cancho_sys_lent`,
`compiler/syscode.cho`). With (a) that stays one block and one set of globals, because **only one program is ever
inside the block**:

- A program that is left (waiting, ended or failed) has had `@cancho_sys_on` set to 0 on the way out. What was
  lent is back with the kernel, as after the closing brace.
- The functions the compiler writes for a hosted builtin load what is lent **each time they are called**
  (`system_open`). A program that is entered again is lent again and reads the new values. Nothing of what was
  lent the first time is kept on its stack: the only frames that cross a wait are the program's own and the
  compiler's small function, which loads again when it goes on.
- A function of `ksys` always runs to its end. A wait is not taken inside one: the function answers "later"
  (below), returns, and the compiler's function leaves the block. So no cancho function of the kernel is ever
  suspended, and none holds a borrow across a wait.
- What differs for each program is what the kernel chooses to lend it: its own table of handles (`h`), its own
  line. The kernel passes the ones of the program it is entering.

Two things of today's globals are a program's own and must move into its memory: `@cancho_sys_args`, the 16,384
bytes its arguments are copied to (1,024 of 256 bytes from cancho#938; 64 before: `arg` answers bytes that live there, and a program may
keep them across a wait while another program is given other arguments), and `@cancho_argc`.

### Waiting, and taking turns

- **"Later".** A function of the module may answer one number no operation uses (the least whole number). The
  compiler's function then leaves the block; when the program is entered again it asks the same function again
  with the same arguments. Before answering "later", `ksys` notes in the program's entry what it waits for (which
  handles, until when). The kernel enters it again when that is there or the time has come. Entering it too soon
  is harmless: it is told "later" again.
- **Which calls wait** is `ksys`'s choice: `poller_wait` with a time, `getchar` at a console with no key yet, a
  connection that is being made. For cancho-db that is `poller_wait`, in its two places.
- **The kernel's turn at any call.** A program that never waits but keeps asking (`hash` of a large file) would
  hold the board as long as it runs. So a function of `ksys` may also set a word, "others are due", when the
  program has had the processor longer than a slice; the compiler's function then leaves the block after the
  answer, keeps the answer, and returns it when the program is entered again. A program is never left anywhere
  else: not at an instruction, not by an interrupt.
- **A program that computes and asks for nothing** holds the board. The watchdog ends it with the board
  (`watch on`, [`tools.md`](tools.md)), as today. The count starts when a program is entered and stops when it is
  left.
- **Order.** The shell's loop does one pass of what `getc` does now (the console, the network, SSH), then enters
  one program that can go on, the one that has waited longest. So the console and SSH are looked at between any
  two turns of programs.

### What cancho-db needs changed

For waiting: nothing. Its `poller_wait` is answered by a function of `ksys` that says "later" until a connection
has something or the time is over. What it needs beside that is other tasks of the epic: the poller, listener and
connection operations in the lent system (#51, #54), the clock (#50), a file changed in place (#55).

## 3. What the compiler must do

In alpibrusl/cancho. Described here so that it can be judged; none of it is made.

**The statement.** The block names where the program lives. The words are the owner's to choose (section 11):

```
system ksys(con, vio, dma, stage, pm, k, line, h) runs (mem, at, size) as (heap, args, fs, io) in {
    which_tool.run(heap, args, fs, io)
}
```

- `mem` is a capability over the memory programs live in (section 6), `at` and `size` whole numbers: the block of
  this program. The first bytes of the block are the compiler's: the state of the program, its saved registers,
  its allocator and its arguments.
- **Reaching the statement** reads the state. *Fresh*: the stack is set at the top of the block, what is lent is
  stored, and the body starts on that stack. *Waiting*: what is lent is stored and the program goes on.
  *Ended or failed*: nothing runs.
- **After the statement**, in every case, nothing is lent. The state word says which of three happened, and
  beside it are the value the body ended with, or why it failed and at which address.
- **The body sees nothing of the function around it** except whole numbers and booleans, which are copied when
  the program starts, and it assigns to nothing outside itself. It runs across several calls of that function,
  whose own variables are gone by the second. Its value is kept in the block. This needs the capabilities the
  block makes (`as (...)`, #49 and `bare-system.md` section 4): with them the body has no reason to name anything
  else.

**The switch.** The registers a function must keep for its caller, by the processor's calling rules: x19 to x28,
x29, x30, the stack pointer, and d8 to d15. Twenty-one words. They are stored in the save area of the one that
leaves and loaded from the save area of the one that comes: twenty-five instructions (a probe in assembly ran exactly
that run, section 8; it is not kept in this repository, which holds no assembly beyond `board/boot.S`). The kernel's save area is one global of the module, `@cancho_sys_back`; a program's is in its
block. A program's very first entry loads a stack pointer and a return address the statement put there.

**The functions of `syscode.cho`.** Each becomes, around the call of the module's function:

1. *enough stack left?* If the stack pointer is nearer than a fixed margin to the end of the program's stack, a
   trap, taken as the program's (below). The module's function runs on the program's stack, and the kernel's own
   code must not be what overruns it.
2. `@cancho_sys_on` to 2 and the allocator to the kernel's (section 6); the call; the allocator back and
   `@cancho_sys_on` to 1.
3. the answer is "later": leave the block; when entered again, load what is lent and go to 2.
4. "others are due" is set: clear it, leave the block; when entered again, return the answer.

**The trap.** `cancho_trap` is defined in `build_module` of `compiler/driver.cho` (line 341 at `f1fa983b`): one
`udf #0xc11f`, and LLVM writes it in line wherever a check fails (the image of 2026-11-27 has 8,322 `udf` and no
call of `cancho_trap`: counted in its disassembly). For the bare target, in a module that has a `system` block,
it becomes a function that is not written in line:

```
cancho_trap:
    if @cancho_sys_on == 1:        a program was running
        state of the program = failed; why = @cancho_sys_why; where = the address that called
        @cancho_sys_on = 0
        switch to @cancho_sys_back      (the kernel goes on after the block)
    else:
        udf #0xc11f                     (as today: the vector, `main` again, the report, the reset)
```

A trap site stays one instruction, a call where a `udf` was. `@cancho_sys_why` is 1 unless the place that traps
says otherwise: the allocator of `compiler/runtime/bare.ll` stores 2 before its three traps (no memory left), and
the check of the stack stores 3. Since the block is found after `cancho_trap` is written, the driver writes the
globals of `syscode.system_globals` for every module of this target, or writes the trap among the constants.

**The stack's end.** Section 5 needs a program's stack never to leave its block. Proposed: at the start of every
function, for this target, the stack pointer is compared with a global, `@cancho_stack_end`, and below it is a
trap with why 3. The global is the program's while it runs and the kernel's while the kernel does. The margin of
step 1 above and a zone left unused below the limit cover the frame of the function that is being entered: the
largest frame of the 583 functions of the image of 2026-11-27 is 3,040 bytes and the median 80 (read from its
disassembly: what each function takes from the stack pointer). What the check costs is not measured (section 8).
The other way, a page that is not mapped below each stack, is in section 11.

**The allocator.** Section 6.

**Two backends.** The LLVM backend is the one the kernel is built with. The backend of cancho's own (cancho#840)
writes instructions itself and needs the same switch and the same check when it reaches this target.

## 4. What a running program is to the system

There are no processes here, no owner of a process, and no signals. A running program is an entry in a table of
the kernel's, and everything about it is in the entry:

| | |
|---|---|
| its number | counted from 1 since the board started; never used twice in one boot |
| the line it was started with | the word that names the program, and its arguments |
| who started it | `console`, or `key:` and sixteen digits of the key's fingerprint, as the record writes it |
| in which role | `owner`, `reader` or `agent` |
| under which grants | for an agent, the `read:` and `write:` of its line of `KEYS.TXT` (and, with #51 and #54, hosts and ports) |
| what its row says | from the table #49 makes at build time: what it can touch at all |
| its memory | where its block is, how large, how much is used, how deep its stack has been |
| what it holds | open files and directories, a draft, a port it listens on, connections |
| its state | `running`, `waiting` (and for what), `ended` (and its status), `failed` (and why) |
| its session | the SSH session or the console it answers, or none |

**Who a program is, is in its entry, not in the session.** Today `may` in `src/ksys.cho` asks the session's role
(`k[4179]`) and the grants the shell loaded for the line just typed. A program that stays outlives the line, and
is entered while another key's session is being served. So before the kernel enters a program it puts the
entry's who, role and grants where `may` and the record read them, and takes them back after. A program never
acts as whoever happens to be typing.

**Grants are lent for a time.** The entry does not keep a copy made at the start for ever. Its grants are read
again from `KEYS.TXT` when the file changes and when the day changes ([`clock.md`](clock.md)): a grant that was
narrowed is narrower for the running program at its next call, and a grant whose day is over grants nothing, and
the program's next call that needs it is refused with 13 as any is. What happens to a program whose key is no
longer in the file is section 11.

**Two ways to run a line.**

- *As today*: a line that names a program runs it, and that session takes no other line until the program has
  ended. What is new is that everything else goes on: the console, another program, the network. If the session
  closes, the program is ended (why: `session`).
- *`start <line>`*: the program is started and the answer comes at once, with its number. It has no input (its
  first read is the end) and its output is kept, the last 4,096 bytes of it, in its block, where `said <n>` reads
  it until the block is used again.

**The commands.** Each answers in the form of cancho-tools, so that an agent reads them as it reads `hash`.

`start --memory 8388608 db serve 5432`, by an agent's key:

```
{"ok":true,"command":"start","schema":"start.v1","data":{"program":3,"line":"db serve 5432","by":"key:da8e761b716a82a8","role":"agent","memory":8388608,"stack":262144,"grants":{"read":["DATA"],"write":["DATA"],"listen":[5432]}}}
```

and when there is no room, before anything runs:

```
{"ok":false,"command":"start","schema":"start.v1","error":{"code":"NO_ROOM","rule":"programs.memory","message":"8388608 bytes were asked for and the largest free block is 6291456","hint":"ask for less with --memory, or end a program: `programs` lists them","asked":8388608,"largest":6291456}}
```

`programs`:

```
{"type":"program","program":2,"line":"hash BIG.BIN","by":"console","role":"owner","state":"running","for_ms":412,"memory":{"block":1048576,"used":70656,"stack":5568},"holds":{"files":1,"directories":1,"draft":false,"listens":[],"connections":0},"session":"console"}
{"type":"program","program":3,"line":"db serve 5432","by":"key:da8e761b716a82a8","role":"agent","state":"waiting","waits":{"for":"connections","until_ms":655},"for_ms":86120,"memory":{"block":8388608,"used":2228224,"stack":14208},"holds":{"files":2,"directories":1,"draft":false,"listens":[5432],"connections":4},"session":null}
{"type":"end","ok":true,"command":"programs","schema":"programs.v1","programs":2,"memory":{"all":33554432,"free":24117248,"largest":16777216}}
```

An agent's key is shown the programs it started and no others; an owner and the console see all.

`end 3`:

```
{"ok":true,"command":"end","schema":"end.v1","data":{"program":3,"changed":true,"was":"waiting","closed":{"files":2,"directories":1,"draft":false,"listens":[5432],"connections":4},"memory":8388608}}
```

The same line again, since a retried command that had landed must say so and change nothing:

```
{"ok":true,"command":"end","schema":"end.v1","data":{"program":3,"changed":false,"was":"ended","why":"asked","by":"key:da8e761b716a82a8"}}
```

and by a key that neither started it nor is an owner's:

```
{"ok":false,"command":"end","schema":"end.v1","error":{"code":"DENIED","rule":"programs.not-yours","message":"program 3 was started by another key","hint":"the key that started it, an owner's key or the console can end it","program":3}}
```

A number that was never given answers `programs.no-such`. `end` runs no code of the program: it is not asked to
stop and cannot refuse. Section 5 is why nothing needs it to.

**A program that failed**, to the one who ran it, on the session it was run from, in place of its last line:

```
{"ok":false,"command":"fail","schema":"program.v1","error":{"code":"FAILED","rule":"programs.trap","message":"the program trapped: a check of the language failed","hint":"the board goes on; nothing the program had open is left open","program":7,"why":"trap","at":"0x400a51c4","memory":{"block":1048576,"used":65536,"stack":1424}}}
```

`rule` is `programs.trap`, `programs.memory` (it asked for more than its block: `used` and `block` say how much)
or `programs.stack`. `at` is the address the trap was reached from; the build keeps the map that turns it into a
function's name.

**The record.** `start`, `end` and a failure each add a line to `LOG.TXT`, in the format it has
([`permissions.md`](permissions.md)): who, role, the action, the program's word as the target, why in the next
field, its number where a version's is.

```
41 86120 key:da8e761b716a82a8 agent start db - 3 8388608 - 77c1...
58 91377 key:da8e761b716a82a8 agent end db asked 3 8388608 - 0b9e...
59 91502 console owner fail fail trap 7 1048576 - 5d20...
```

A program run the first way that ends by itself leaves no line, as today: what it changed has its own lines. With
no disk there is no record and the answers are the same. `tests/checklog.py` must learn the three words before
the kernel writes them.

## 5. A trap ends the program alone

### The argument

A trap in a program switches to the kernel, which finds the program failed. No code of the program runs again:
nothing is unwound, no `defer` of its runs, its regions are not given back, its linear values are never closed.
That is sound only if nothing the program had is still held anywhere, and nothing the kernel has is half changed.
Everything a program can own or hold, and why none of it is left:

| what | where it is | why nothing survives |
|---|---|---|
| its stack | at the top of its block | the block is the kernel's again; the check of the stack's end (section 3) is what keeps it inside |
| what it boxed (`Heap`) | its block | while a program runs the allocator has only its block (section 6); the lists of free pieces are in the block too |
| its regions | chunks of 64 KiB from the same allocator | the same |
| its arguments | its block | moved there (section 2) |
| a `static` | the image, not written | the compiler writes every `static` as constant (cancho `docs/unsafe-and-global-state.md`): a program has no state outside its block |
| the capabilities of the block | words that mean something only while the block is open | the program is never entered again, so nothing asks with them |
| open files, directories, listings | numbers into its own table of handles, in the kernel | the kernel clears the table, as `hosted` clears `h` before every program today |
| the draft of `src/ksys.cho` | a mark and a length in that table; its bytes wait in `stage` | the mark is cleared. A draft that was never renamed was never on the disk ([`tools.md`](tools.md)) |
| the lock it took | a handle and nothing else | cleared with the table |
| its input over SSH | `stage`, counted in `k[4268]`.. | the counts are set to none |
| a port it listens on, its connections, its poller (#51, #54) | the kernel's tables of the network, each entry marked with the program's number | the kernel closes each: the other end is sent a reset, not left waiting |
| what it printed and is not sent yet | the kernel's queue of the session | it is the kernel's and is sent; the failure follows it |
| what it was lent of the kernel (`con`, `k`, `h`, ...) | the kernel | touched only inside a function of `ksys`, and a trap there is not this case (below) |
| a pointer of the kernel's into the program's memory | none | a function of `ksys` takes a program's bytes as a borrow for the call (`&p [byte]`), and the kernel's state is whole numbers: the checker refuses to keep the borrow |
| the watchdog's count | the watchdog | stopped when the program is left |

What can be left is what the program **finished** before it failed. A function of `ksys` runs whole or not at
all, so a file is the old one or the new one, with its version and its line in the record, and never part of
each. A program that meant two changes and trapped between them has made one. That is what a board that loses
power leaves too, and the record says who and when.

"Nothing of the program is left" then rests on four statements, each the compiler's or one function's:

1. A program writes only inside its block. The language gives it no address: its memory comes from an allocator
   that has only the block, and its stack is checked.
2. The kernel keeps no reference into the block (the borrow checker, on `ksys`'s signatures).
3. Everything else a program holds is a number in a table, and one function of the kernel empties a program's
   tables. It is the only way a program is ended: by itself, by `end`, by a failure, by its session closing.
4. A program is left only between two answers of the kernel, never inside one.

### The case that must still stop the kernel

- **A trap in the kernel's own code while it answers a program**: a function of `ksys`, or anything it calls. Its
  state may be half changed: a sector written and its table not, a line of the record half made. `cancho_trap`
  finds `@cancho_sys_on` at 2 and does what it does today.
- **A trap with nothing lent** (`@cancho_sys_on` at 0): the shell's own code.
- **Any exception the processor takes** (an abort, an undefined instruction that is not the trap's): through the
  vector to `main`, as today, whoever was running. In cancho code that passed the checker this is the compiler's
  mistake or the hardware's, and neither is a program's failure. `board/boot.S` does not change.

The two are told apart by one word, `@cancho_sys_on`, which only code the compiler writes changes, in four
places: 1 where a program is entered, 0 where it is left, 2 before a function of the module is called and 1
after. A check the compiler's function makes itself before asking the kernel (a path outside the `Fs` it was
opened through, a name that is not one component, too little stack left) is made at 1: it is the program's fault
and ends the program. So a path with `..` in it, which today a tool must look for because the language traps on
it, stops being a way to reset the board.

A function of `ksys` must therefore never trap on what a program gives it: a handle that is not open, a length
that is too large, a name of any bytes. That is already the rule (`held`, `may`, and `inet` and `fat` trap on no
bytes at all). It becomes the line between a program's failure and the kernel's, and wants a test of its own.

## 6. Memory

**Where.** Not the kernel's heap. A range of RAM beside it, cut in `board/link.ld` as `__stage` is and held by
`main` as a capability whose bound is exactly that range, so that `./authority.sh` shows it. The kernel's
allocator never reaches it and a program's never reaches outside its block.

**A block.** One run of bytes, a power of two in size, 64 KiB at least:

```
low   the compiler's: state, saved registers, allocator, arguments         168 + 416 + 16,384 bytes, and the state's words
      the kernel's: the program's last 4,096 bytes of output
      boxes and regions, growing up
      (unused)
high  the stack, growing down from the top                                 its size fixed when the program starts
```

**The allocator.** `compiler/runtime/bare.ll` keeps three globals (`cancho_bare_next`, `cancho_bare_free`, the
forty-eight lists of `cancho_bare_bins`) and reads its limits from two symbols of the link. They become one
record, fifty-two words (416 bytes), reached through one pointer, `@cancho_bare_arena`. The kernel's record is a
global, as now. A program's is in its block, with the block's ends as its limits. The pointer is the program's
while it runs (`@cancho_sys_on` at 1) and the kernel's otherwise; the compiler's functions change it around every
call of the module (section 3). So a region the kernel opens while answering takes a chunk of the kernel's
memory and has given it back before the answer: no chunk of the kernel's is ever in a program's lists, or a
program's in the kernel's.

**How its size is chosen.** By the one who starts it: `--memory` to `start`, or the size the table of programs
(#49) gives its word, or 64 MB (decision 8, as changed). The stack is a quarter of it, at most 64 MB (since 0.0.67, docs/build.md). Both are in the answer
of `start` and in `programs`. What was measured (section 8): the deepest call of seven tools used 10,896 bytes of
stack, the kernel's own frames included.

**No room is told before the program runs.** The kernel cuts blocks out of the range itself and knows what is
free, so `start` refuses with the number asked and the largest free (section 4). It never asks the kernel's heap
for a program's block, where no memory left is a trap.

**When a block is exhausted.** The allocator's trap, with `@cancho_sys_on` at 1 and why 2: the program fails with
`programs.memory`, the block is free again whole, and the one who ran it is told how much it had. A hundred
failing programs take and give back the same block.

**What belongs to #57 and is not decided here:** how large the range is and how much of a Pi 4's memory the
kernel maps; `mem` saying what each program has; a better allocator inside a block than lists of powers of two
that are never split or joined; a database's cache of pages.

## 7. What changes in the kernel

No code is written for this document. For judging its size:

- `hosted` takes a program's number and is called for a start and for every turn; the block is the new statement.
- The shell's loop (`shell`, `getc`) gains one answer of `getc` ("a program can go on") and enters that program.
  `getc` no longer sleeps (`wfi`) while a program can go on.
- A table of programs in the kernel's state, and a table of handles for each (`ksys.handle_room()` whole numbers:
  2,619 with eight handles).
- `src/ksys.cho`: "later" from `key`; who a program is, taken from its entry. One function that empties a
  program's tables.
- Commands `start`, `programs`, `end`, `said`; three words in `src/record.cho` and `tests/checklog.py`.
- `fail` in `src/programs.cho` gains `deep` (it calls itself until the stack ends), `draft` (a draft, then a trap)
  and `wait`.

## 8. Measured, and not

**Measured (2026-11-27).**

- *A saved context is 168 bytes*: twenty-one words, counted from the calling rules of the processor (x19 to x28,
  x29, x30, the stack pointer, d8 to d15). A probe in assembly that saves and loads exactly these ran (it was not kept:
the switch that is built is the compiler's, and is measured again there).
- *A switch is 25 instructions.* The probe in `qemu-system-aarch64` 11.1.3 as `virt`, with `-icount shift=0`,
  where the counter moves one for every sixteen instructions: 125,000 for a million turns of an empty loop of two
  instructions (2,000,000 instructions), 3,687,500 for a million turns with a switch there and a switch back
  (59,000,000: 25 for each switch, 9 for the two calls and the loop). This counts instructions. It is not time.
- *On one real processor*, an Apple M4 Max, the same twenty-five instructions in a program of macOS: 11.1 to
  11.5 ns for a switch there and back, five runs of a hundred million. Not a Pi's processor, and not tried on one.
- *The stack the tools use.* A build of the kernel's tree as it stood that day (it called itself 0.0.49), in
  QEMU as `virt`, on a FAT16 volume macOS made with a file of 297,716 bytes and a directory of ten names. After
  each command the stack's memory (520,192 bytes, from 4 KiB to the image) was read out with QEMU's `pmemsave`,
  and the lowest word that had changed, or was not zero, was taken as how deep the stack had been:

  | command | bytes of stack, the kernel's own frames included |
  |---|---|
  | the shell at its prompt | 2,112 |
  | `tell`, `about` | 1,448 |
  | `hash` (21 bytes; 297,716 bytes) | 5,568; 5,544 |
  | `seek` | 5,888 |
  | `list --long` | 6,736 |
  | `peek` | 7,456 |
  | `move` | 10,144 |
  | `replace`, with a file written | 10,896 |

  A word the stack wrote zero into, in memory that was zero, is not seen: the numbers can be a little low, not
  high. `write` was not measured to its end.
- *Frames.* In that image, 583 functions; the largest takes 3,040 bytes of stack, the median 80.
- *Trap sites.* 8,322 `udf` in that image, and no call of `cancho_trap`.
- *What moves into a block*: 16,384 bytes of arguments, 416 of allocator, 168 of registers.

**Measured when slice 2 was built (2026-11-28).**

- *The check of the stack's end at every function* (decision 2): one call of `cancho_stack_check`, nine
  instructions with the call, at 6,166 places of the image (`llvm-objdump -d`). The image of 0.0.56 (as first built, before 0.0.55 of #70 was merged in) was 866,368 bytes,
  against 808,544 for 0.0.54 built with the same compiler before it had `runs`. During one `hash` of 300,000 bytes in
  QEMU as `virt` the check ran about 63,500 times (`-d exec,nochain` with `-dfilter` on it, against a run of `tell`),
  about 1.5% of the command's 39 million instructions. In a module with no block that runs, LLVM finds the end is
  always 0 and leaves the check out.

**Not measured, and wanted before the code that depends on it.**

- A switch on a Raspberry Pi 4.
- The stack cancho-db's engine uses, on a system, under its own tests: it decides the default for a program that
  is not a tool.
- The longest single answer of `ksys` (a file of 4 MB, the largest draft since 0.0.55
  (docs/memory.md), written and read back by `files.store_as`): it is the
  least the bound on the shell's answer can be.
- One pass of the shell's loop with the network up and nothing to do: what every turn of a program pays.
- The margin of stack the kernel's own answers need (step 1 of section 3). 10,896 bytes is the whole of the
  deepest chain seen, program and kernel together, so it is under that.

## 9. An order of slices

Each boots in QEMU in CI. The first two are the compiler's and change nothing a program can see.

1. **The trap is a call, and the allocator is behind one pointer** (cancho). `cancho_trap` not written in line for
   this target; `bare.ll`'s record. *Shows:* the compiler's own gate; this kernel built with it passes every test
   it passes now; the image's size before and after. *Judged by:* the same judges as today (`fsck.fat`, OpenSSH,
   `checklog.py`), finding nothing new.
2. **A block that is left by a trap** (cancho, then here). The statement with `runs`, the switch, the check of
   the stack; a program runs on its own stack in its own block and still runs to its end. *Shows:* `fail trap`,
   `fail memory` and `fail deep` over SSH each answer the failure, and the same session then lists a directory;
   the board does not reset; a hundred of each in one boot and the free memory is what it was; `fail trap` in the
   kernel's own code (`crash`) still resets. `fail draft`, which makes a draft and traps before the rename, leaves
   no file and no tool's lock or draft (`.cancho-lock`, `.cancho-tmp`). *Judged by:* OpenSSH's client for the session, `tests/checklog.py` for
   the three lines, `fsck.fat -n` for the volume, and the seven tools' answers still the same bytes as on another
   machine.

   *Built* (2026-11-28, 0.0.56; cancho `docs/bare-system.md` 11e). `run.hosted` runs every program in the block of
   64 MB above the kernel's heap (`progs`, `k[14] + 0x36100000`, below the firmware's memory for the GPU). In QEMU as a Pi 3 from an SD card: `fail trap`,
   `fail memory` and `fail deep` each answered with `programs.trap`, `programs.memory` and `programs.stack`, the board
   not reset (one boot), `hash` after them the SHA-256 `shasum` gives, and the record's three lines followed by
   `tests/checklog.py`. In QEMU as `virt`, over one session of OpenSSH's client: a hundred of each, 300 answers, then
   the volume listed in the same session; the console answered after. `crash` still halts the board. `./keys.sh`,
   `./agents.sh`, `./netout.sh` and `./authority.sh` (with the new range in `docs/authority.txt`) pass. Not built
   yet: `fail draft` (the kernel lends `fail` nothing to write with; the draft is in the table `hosted` clears before
   each program, so it is gone with the program), and "the free memory is what it was" is shown only by the
   compiler's own test (cancho `tests/probes/bare_runs.cho`: a hundred of each in one block, the words on each side
   of it untouched).
3. **A program that waits** (here). "Later", the table of programs, `start`, `programs`, `end`, `said`.
   `fail wait` waits for a key that never comes. *Shows:* it is listed as waiting while `ls` answers at the
   console and over SSH; `end` ends it, and the same `end` again says so and changes nothing; an agent's key is
   refused another key's program. *Judged by:* OpenSSH; `./agents.sh` and `./keys.sh` with the new lines.

   *Built* (2026-11-29, 0.0.57; section 12; cancho `docs/bare-system.md` 11f). See 12f.
4. **The kernel's turn at any call** (cancho for the word, here for the slice). *Shows:* two `hash` of 16 MB
   files started together both end with the SHA-256 `sha256sum` gives, and while they run a third session's
   `about` is answered within a bound; the bound is measured from the other machine, a hundred times, and written
   here. `fail spin` is still ended by the watchdog, on a real board.

   *Built* (2026-11-29, 0.0.58; section 13; cancho `docs/bare-system.md` 11g). See 13f.
5. **A program that serves** (with #54). A program in `src/programs.cho` that answers what it is sent, on a port.
   *Shows:* twenty connections of Linux's `nc` at once, each given back its bytes, while files are listed over
   SSH and a second program runs; the shell's bound measured again. `end` of it: every `nc` sees its connection
   closed, and `tcpdump` on the other machine sees the resets. *Judged by:* Linux's `nc` and TCP, OpenSSH.

   *Built* (2026-11-29, 0.0.59; section 14; cancho `docs/bare-system.md` 11h). See 14f.
6. **Who a program is** (here). The entry's who and grants in `may` and in the record; grants read again while a
   program runs. *Shows:* a program started by an agent writes under its grant while an owner's session is being
   served, and the record's line names the agent; the grant taken out of `KEYS.TXT` and the program's next write
   is refused with 13. *Judged by:* `./agents.sh`, `checklog.py`.

   *Built* (2026-11-29, 0.0.60; section 15). See 15f.
7. **cancho-db's engine** is the epic's own end, not a slice of this.

The epic lists #52 before #53. Slice 2 is #53's and comes first here because a wait is the same leaving as a
trap, with a way back: built in this order, nothing is built twice.

## 10. What this is not

- **Not processes.** No address space for each program, no `fork`, no user a program runs as, no signal a
  program can catch or refuse. A program is an entry; `end` is the kernel emptying it.
- **Not a scheduler that interrupts.** A program is left only when it asks the kernel for something. One that
  computes and asks for nothing is ended by the watchdog, with the board.
- **Not protection by the processor.** What keeps a program inside its block is the compiler that built it into
  this image. A program compiled elsewhere and loaded is not this design, and neither is a compiler that is
  wrong.
- **Not threads.** One program has one stack. cancho-db's engine needs no more.
- **Not two SSH sessions at once.** `src/sshd.cho` holds one connection's state. A program that serves and one
  session beside it is what #52 asks for.
- **Not a program started by a program.** Only a line starts one.
- **Not undoing what a failed program finished.** What it wrote is a version and a line in the record, and is
  undone as any write is.
- **Not a way to load a new program** without building an image, or to move a servo.

## 11. Decided (2026-11-28)

Each of these was open for the owner, who took what this document proposed. Where it proposed nothing, the choice
is the one stated, and the reason.

1. **The words of the statement** are `runs (mem, at, size)`, as in section 3, with the rule that the body names
   nothing of the function around it but whole numbers and booleans copied at the start. It is the one new thing in
   the language, and is designed in the compiler's `docs/bare-system.md` before it is built.
2. **The stack's end is a check at every function**, for this target: an overrun is the program's failure and
   statement 1 of section 5 rests on it. Its cost, measured when it was built: section 8.
3. **The order is #53's half first** (section 9): a block left by a trap, then a block left to wait.
4. **A program whose key is taken out of `KEYS.TXT` while it runs is ended** (why: `revoked`), with a line in the
   record.
5. **An agent may `start` a program that stays**, one its row and grants cover; it sees and ends only its own. An
   owner and the console see and end every one.
6. **The kernel takes its turn after 10 ms**, the tick it has, at the next call of `ksys`. No row promises to ask
   often enough: a program that computes and asks for nothing is still the watchdog's.
7. **A program with no session keeps its last 4,096 bytes of output** in its block, read with `said <n>`.
8. **Programs live in a range of their own** beside the kernel's heap, held by `main` as a capability whose bound
   `./authority.sh` shows. A program gets 1 MB and a stack of 256 KiB unless it is started with more; #57 decides
   how large the range is (designed in docs/blocks.md, 2026-12-01). *Changed when slice 2 was built (2026-11-28), by the owner:* 64 MB, the stack a quarter of
   it. In 1 MB `cat` of any file failed: it asks `peek` for up to 16 MB of text, held at once, which the allocator's
   powers of two make a block of 32 MB; in QEMU 1, 4 and 16 MB failed it, and 64 MB answers as 0.0.54 did.
9. **The native backend** (cancho#840) writes the switch and the check when it builds this target with a `runs`
   block; until then it refuses such a block (`unsupported-by-backend`), and the kernel's programs that stay are
   built and tested with LLVM.

## 12. Slice 3 in detail: a program that waits (proposed 2026-11-29)

Section 9 gives slice 3 as "here", but slice 2 left two things in the compiler that a program which waits needs,
and the range of section 6 holds one block. What follows is what slice 3 builds, in two pull requests (cancho
first), and four choices the owner took as proposed (12e).

### 12a. What is there after slice 2 (0.0.56)

- **One block.** `progs` is 64 MB, `0x36100000..0x3a100000` above `k[14]`, and `run.block_size()` is the whole of
  it. A second program alive at once has nowhere to be.
- **The statement knows four states**: fresh, running, ended, failed (cancho `docs/bare-system.md` 11e). A block
  that is reached while its program is in the middle of something is not one of them.
- **Every wait is a loop inside `ksys`.** `key` turns until the console has a key; `receive`, `dial` and `send`
  turn the network until the connection answers or ten seconds pass (`wait_patience`). None returns until it is
  done, so a program waiting holds the board, as section 1 says.
- **Nothing a program can be lent waits for a time.** The system block answers `getchar`, the files, the clock,
  and `tcp_connect`, `conn_read`, `conn_write`. cancho's own way of waiting, a `Poller` (`poller_new`,
  `poller_add_conn`, `poller_wait` with a time, `std/net.cho`), is not lent on this target. It is what cancho-db
  waits with (section 2).
- **The arguments are the kernel's.** `@cancho_sys_args` (16,384 bytes) and `@cancho_argc` are globals of the
  module: a program that keeps an argument across a wait would find another program's there (section 2).
- **Who is running is the session's.** `may` reads the role at `k[4179]` and the grants the shell put at
  `k[4280..]` for the line just typed.

### 12b. The compiler (alpibrusl/cancho)

1. **"Later".** A function of the module that answers the least whole number (`-9223372036854775808`) to a call
   the compiler marks as one that may wait makes the compiler's function leave the block: the state word becomes
   4, *waiting*, the program's registers are kept in its block (the switch slice 2 built), and the kernel goes on
   after the statement. Reaching the statement again with a block whose state is 4 lends again and switches back
   into the program, whose compiler function asks the same function again with the same arguments. The calls
   that may wait are `poller_wait` and `getchar` (12e, choice 3). Every other call is as today.
2. **A poller, lent.** `poller_new`, `poller_add_conn` and `poller_wait` are answered by the system block on this
   target, as the files are: three more functions of the module, `@lexs_poller_new` and so on. A poller is a
   handle in the program's table like a file; what it holds is handles of connections. `poller_wait` with nothing
   added and a time is how a program waits for a time.
3. **The arguments move into the block.** `@cancho_sys_args` and `@cancho_argc` become words of the block's head
   (section 6 already counted 16,384 bytes for them), read through `@cancho_sys_block` as the allocator's record
   is. A module with no `runs` keeps the globals as they are.
4. **A probe and a test**, as slice 2 had: `tests/probes/bare_runs.cho` gains a program that waits twice and one
   that waits and then traps; the command test checks the order of what the two print against the order the
   probe's kernel entered them.

### 12c. The kernel (here)

- **Four blocks of 64 MB.** The range grows to 256 MB, `0x2a100000..0x3a100000`, and the heap ends at
  `0x2a100000` (`board/link.ld`, `pi.layout`, `virt.layout`): 688,783,360 bytes of heap where there are 890,109,952
  (from `0x1020000`, `docs/memory.md`). Blocks are slots: the
  first free one is taken, and `start` with none free answers `NO_ROOM` (section 4) before anything runs.
- **The table of programs**, four entries in the kernel's state: the fields of section 4's table, and for each a
  table of handles of its own (`ksys.handle_room()`, 2,619 whole numbers with eight handles). `programs` and
  `end` read it.
- **`start <line>`** makes an entry and enters it once; the answer (`start.v1`) comes when the program first
  waits or ends. **`programs`**, **`end <n>`** and **`said <n>`** answer as in section 4. A started program has no
  input; what it writes goes to the last 4,096 bytes of its block (decision 7), not to a session.
- **A line that names a program runs as today**: the session waits for it to end, and its waits are loops in
  `ksys` (12e, choice 2).
- **The shell's loop.** After one pass of what `getc` does (the console, the network, SSH) it enters one waiting
  program whose time has come or whose connection has something, the one that has waited longest. `getc` does not
  `wfi` while one of them can go on; while all wait for a time, it sleeps no longer than until the nearest.
- **Who is running is the entry's.** Before a program is entered, its role, its key's fingerprint and its grants
  are put at `k[4179]`, where the record reads who, and `k[4280..]`; after, the session's are put back (12e,
  choice 4). Grants read again while a program runs, and a key taken out (decision 4), stay in slice 6.
- **`fail wait`** waits on a poller with nothing in it, with no end of time. **`fail draft`** (left from slice 2)
  comes with it.
- **The record** gains `start` and `end` (section 4's lines); `tests/checklog.py` learns them first.

### 12d. Shown, and judged

- In QEMU as `virt`, over one session of OpenSSH's client: `start fail wait` answers at once with its number;
  `programs` lists it as waiting; `ls` and `hash` answer in the same session and at the console; `end` ends it,
  and the same `end` again says `"changed":false`; a second `start` takes the block back.
- Four started at once are listed; a fifth is refused with `NO_ROOM`; `end` of one lets the fifth start.
- An agent's key starts one, does not see an owner's in `programs`, and is refused `end` of it
  (`programs.not-yours`): `./agents.sh` and `./keys.sh` with new lines.
- A started program that writes a file under an agent's grant, entered while an owner's session is being served:
  the record's line names the agent, and `tests/checklog.py` follows it.
- Everything slice 2 shows, unchanged; the seven tools' answers the same bytes as on another machine.
- **Measured and written here:** the switch on a real Pi 4 (section 8 wants it), and one pass of the shell's loop
  with nothing to do, from the counter, in QEMU and on the board; and, before the heap is made smaller, the most of
  it the kernel has used in CI's runs (the allocator's `cancho_bare_next` at the end of each), which is not known.

### 12e. Decided (2026-11-29)

The owner took all four as proposed.


1. **Four fixed blocks of 64 MB**, the range 256 MB and the heap 192 MB smaller, against blocks of the size
   `start --memory` asks for (#57). Proposed: four fixed now; sizes are #57's, and the table already says how
   large each is.
2. **Only `start` waits in slice 3.** A program run as a line keeps its session and the board until it ends, as
   today, and the session goes on with the next line when it has. Proposed, because a line that waits beside the
   shell is the same work as the kernel's turn at any call, and slice 4 is that.
3. **What a program waits on is cancho's `Poller`**, lent by the compiler (12b, 2), and not a word of the
   kernel's. Proposed, because it is what cancho-db waits with, so slice 5 adds connections to the same poller
   instead of a second way of waiting. `fail wait` waits on an empty one, not for a key (section 9 said a key: a
   started program has no input, so its first key is the end).
4. **Who a program is comes into slice 3** from slice 6, only as far as putting the entry's role, key and grants in
   place while it runs. Proposed, because a started program is entered while another key's session is served,
   and without it would act as that key.

### 12f. Built (2026-11-29, 0.0.57)

As 12b and 12c say, with these differences, each found while building it:

- **`fail wait` waits for a time, not a key** (12e, choice 3), and `fail wait <ms>` for so many milliseconds, so that
  a program entered again when its time has come is shown. Run as a line, a wait with no end of time is refused
  (22: nothing could end it), and a timed one waits in `ksys.wait`, the network turned meanwhile.
- **Watching a connection answers 95** (not supported) until slice 5; `poller_add_conn` is lent, and refused by the
  kernel, not the compiler.
- **A program may not wait while it has a draft** (16): the draft's bytes are in `stage`, which a program run meanwhile
  may need.
- **`k` is on the heap.** With the table (four entries of 7,245 words: the line, the 4,096 bytes kept, the grants,
  the handles) it is 265 KB, more than a region's chunk of 64 KiB; a region asked for more traps, and LLVM, seeing the
  allocation always trap, left out the whole kernel (an image of 8,424 bytes). `kernel` boxes it now.
- **A function that ends straight after a `runs` block** has its row refused by the checker (the block's effects are
  not counted when nothing follows it). `run.inside` reads the block's state after it and returns it. A note for the
  compiler, not a change made here.
- **`fail draft` is not built**: `fail` is lent nothing to write with, and lending it that is a change of its row
  that belongs with slice 6.
- **The image** is 892,608 bytes.

**Shown, in QEMU as `virt`:**
- At the console:
  - `start fail wait` answers at once with `start.v1` and its number;
  - `programs` lists it as waiting while `about` answers;
  - `said` shows what each wrote;
  - `end 1` ends it, and `end 1` again says `"changed":false`;
  - `end 9` answers `programs.no-such`;
  - four are alive at once, and a fifth is refused with `NO_ROOM`.
- Two programs that wait 2,500 and 1,200 ms are entered again when their time comes. Each has ended 2,509 and
  1,205 ms after it started, while the console answered.
- Over one session of OpenSSH's client (the step "a program that waits, beside the shell" in CI):
  - five starts, one `NO_ROOM`, and `end` twice;
  - in the same session, the volume is listed and `hash` gives the SHA-256 `shasum` gives;
  - the console then lists four programs waiting.
- `./agents.sh`, with new lines:
  - an agent's key starts two `move`s, which are under its grant and recorded with its key;
  - it sees its two programs and not the owner's;
  - it is refused `end` of the owner's (`programs.not-yours`) and `start fail wait`;
  - the owner sees all three and ends its own;
  - the record has `start` and `end` with who.
- `./keys.sh` and `./authority.sh` pass, the latter with the new range in `docs/authority.txt`.

**On the real Pi 4** (2026-11-29, over SSH through the second board):
- `start fail wait`, `start fail wait 3000` and `start hash TEST.TXT` were answered at once;
- `programs` listed two waiting and one ended, while `ls` and a `fail trap` were answered beside them;
- the timed one had ended after 3,130 ms;
- `said` showed what each wrote, and `hash`'s SHA-256 is the one `shasum` gives;
- `end` ended the first, and `end` again changed nothing;
- the record said all of its 109 lines follow.

**Not measured yet** (section 8 still wants them): a switch on a real Pi 4, and one pass of the shell's loop with
nothing to do.

## 13. Slice 4 in detail: the kernel's turn at any call (proposed and decided 2026-11-29)

Decision 6 (section 11) says what slice 4 is: the kernel takes its turn after 10 ms, at the program's next call of
`ksys`, and a program that asks for nothing is still the watchdog's. Slice 3 built the leaving and the coming back for
two calls; slice 4 makes it every call. Two pull requests again, cancho first, and five choices for the owner (13e).

### 13a. What is there after slice 3 (0.0.57)

- **Two calls may be "later"**: `getchar` and `poller_wait` (cancho `docs/bare-system.md` 11f). Every other call
  of a program runs to its end inside `ksys`, however long it takes.
- **A started program is entered once and runs until it waits or ends.** `start hash BIG.BIN` holds the board for
  the whole file: nothing else is answered until it is done.
- **A line's program holds its session and the board** until it ends (12e, choice 2).
- **`hash` reads 64 KiB a call** (cancho-tools `tools/hash/hash.cho`): 256 calls for 16 MB. **`peek`, under `cat`,
  asks for its whole file in one read** (up to 16 MB, decision 8's note): one call.
- **One SSH connection at a time** has the shell (`docs/ssh.md`, "The shape"); the console is the other way in.
- **A program may not wait while it has a draft** (12f): the draft is in `stage`, which is the kernel's, one for all.

### 13b. The compiler (alpibrusl/cancho)

1. **"Later" after every call.** Each function the system block writes for a call (`system_glue`, `system_files`:
   all 30) checks the answer for the least whole number, as ops 3 and 30 do now, and leaves the block by
   `@cancho_runs_waiter`; entered again, it asks again from `lent`. `stat` asks three times, so each of its three
   asks gets its own check. With no program running, or with no `runs` block in the module, nothing changes: the
   check is a compare and a branch never taken.
2. **The rule a lent function keeps**: it answers "later" before it has done anything, so that asking again is
   the same as asking once. That is the kernel's to keep, not the compiler's to check; the compiler's document says
   it.
3. **A probe and a test**: `tests/probes/bare_runs_turns.cho`, two programs that each write a letter in a loop of
   `clock` calls; the system answers "later" every third call; the serial shows the letters interleaved in the
   order the probe's kernel entered them, and each program's count at the end is its own.
4. **Measured**: the size of `bare_runs.cho`'s object before and after, and the time of a call with the check, in
   QEMU, from the counter.

### 13c. The kernel (here)

- **A turn.** When a program is entered, its entry gets the time (`k[e + 13]`, now unused while it is alive). Each
  lent function of `ksys` begins with `turn(k, now)`: if a program is inside, has had 10 ms, and holds no draft, the
  function answers "later" and the entry's `until` becomes now, so it is due at once. Nothing else in `ksys`
  changes.
- **Whose turn.** The shell's loop is as slice 3 built it: one pass of `getc`, then the due program whose `until` is
  the oldest. A program that was given a turn is due at once, so two that compute go in turn, with a pass of the
  shell between each 10 ms.
- **A line's program gets turns too** (13e, choice 2): it is entered as a program that stays whose output goes to
  its session (as now), and the session reads its next line only when the program has ended. The console and
  other programs go on meanwhile. Over SSH the connection is still turned (window, keep-alive), and nothing typed is
  taken as a line until then.
- **What does not get a turn**: a program with a draft (until the draft is stored or dropped; 13e, choice 4), and
  one call that is long (`peek`'s one read of a whole file: 13e, choice 3).
- **`fail spin`** asks for nothing, so it gets no turn; `watch on` still ends it on a real board.

### 13d. Shown, and judged

- In QEMU as `virt`, a disk with two files of 16 MB made by another machine: `start hash A.BIN` and
  `start hash B.BIN` answered at once; `programs` lists both as running; both end with the SHA-256 `sha256sum`
  gives; and while they run, `about` over the same SSH session is answered a hundred times, each answer's time
  measured by the client (OpenSSH, from a script on the other machine) and the largest written here. The bound
  expected: two turns of 10 ms and a pass of the shell, about 25 ms.
- The same with `hash A.BIN` typed as a line over SSH, and `about` at the console meanwhile.
- `fail spin` on the real Pi 4 with `watch on`: the watchdog still ends it.
- Everything slice 3 shows, unchanged; the seven tools' answers the same bytes as on another machine.
- **Measured and written here:** the same two hashes and the bound on the real Pi 4; the time of a turn (leaving
  and entering again) from the counter, in QEMU and on the board.

### 13e. Decided (2026-11-29)

The owner took all five as proposed.


1. **Every call may be "later"**, against a list of the calls that may. Proposed: every call. A list is one more
   thing to keep in step with the kernel, and the rule of 13b, 2 makes every call safe to ask again.
2. **A line's program gets turns in slice 4**, against only started ones. Proposed: in slice 4, as 12e, choice 2
   said it would be. Without it, `hash BIG.BIN` typed over SSH still holds the console.
3. **A long call is not cut.** `peek`'s one read of a whole file is one call and gets no turn inside it. The
   other way is a read that answers what it has after 10 ms (a short read, which the language's `file_read`
   allows); proposed: not now, since `peek` would have to be read for whether it takes a short read, and that is
   cancho-tools' to change.
4. **No turn while a draft is open**, against a draft kept in the program's own block. Proposed: no turn, as slice 3
   has it; a draft in the block is the program's memory changing who owns the bytes, which belongs with `fail draft`
   (slice 6's row change).
5. **One SSH connection stays.** Proposed: yes; a second at once is `inet`'s and sshd's change, not this slice's,
   and the console is the second way in that the bound is measured beside.

### 13f. Built (2026-11-29, 0.0.58)

As 13b and 13c say, with these differences, each found while building it:

- **A line's program is an entry of the table**, filled as `start` fills one (`run.fill`), entered by `run.enter`,
  and freed when it ends. Its output goes to its session; its input (the console's keys, or what an SSH client sent)
  is kept in the entry across its turns (`ksys.input_of`). So a line is given a number too: `programs` lists it while
  it is away, and `end` ends it (its session is then given the status of a program that failed).
- **The holds** are two words: `k[4178]` the console's, `k[4159]` SSH's (sshd.cho reads it, and does not import the
  table). While the console is held `getc` leaves the keys in the UART for the program; while SSH is held sshd
  neither takes nor throws away what is typed, and a `ssh host command` session does not end until the program has.
  If the SSH connection goes while its program is away, the program stays as a started one does (`run.loose`).
- **`key` at the console, with nothing typed**, is "later" too, so that a line that reads its input does not hold
  the board while a person thinks.
- **A turn waits for nothing.** A program given a turn is due at once (`ksys.soon`); `enter` clears the mark, so
  that a `poller_wait` asked again is a new wait, not one whose time has come. `programs` shows it as `running`,
  with the turns it was given.
- **`getc` asks for a program that can go on after its pass of the network**, not before, so that two programs
  that are always due do not keep the SSH session from being served.
- **An entry holds 1,024 bytes of its line** (an SSH line's length), against 256: a line's program entered again
  has all of it. `start` with a line longer than its room is refused (`programs.line-too-long`); before, it trapped
  in the kernel's own code.
- **The image** is 3,377,208 bytes, of which slice 4 is 4,112 bytes and more: it was 3,368,792 bytes with the same
  compiler before slice 4. The rest since 0.0.57's 892,608 is cancho's own compiler, which grew on its main (program
  5, `cancho`).

**Shown, in QEMU as `virt`** (`tests/turns.py`, the step "the kernel's turn at any call" in CI), two files of 16 MB
of random bytes on a FAT16 volume another machine made:

| | LLVM | cancho's own backend |
|---|---|---|
| `start hash A.BIN`, `start hash B.BIN` | answered at once, `running` | the same |
| `about` over the same SSH session, 100 times, timed by the client | min 22.2, median 23.5, p95 24.8, max 27.6 ms | min 19.5, median 35.5, p95 37.7, max 38.7 ms |
| each hash | 3.0 s, 128 turns, the SHA-256 `hashlib` gives | 4.7 s, 142 and 144 turns, the same |
| `ssh host 'hash A.BIN'` with `about` typed at the console meanwhile | 11 answers at the console, the longest 12.6 ms; status 0, the right hash | 69 answers, the longest 19.8 ms; the same |

The bound 13d expected (two turns of 10 ms and a pass of the shell, about 25 ms) is what LLVM's kernel gives. A
turn, leaving and entering again with a pass of the shell between, is at most the 2.2 ms over 20 ms of the least
`about`, measured from the client and so with SSH's own time in it. Also shown: a line at the console that reads
its input (`write --stdin`, typed and ended with Ctrl-D); a line over SSH that reads 266,669 bytes and writes them,
whose SHA-256 is `shasum`'s; `./agents.sh`, `./keys.sh` and `./authority.sh` (with `docs/authority.txt` unchanged);
every check of slice 3's step.

**On the real Pi 4** (2026-11-29, over SSH through the second board), with the two files already on its card that
are the same 2,228,800 bytes (`start4.elf` and its copy), against 16 MB in QEMU, so as not to write 32 MB to the
card the board boots from:

| | |
|---|---|
| `about`, 100 times, nothing running | min 4.8, median 6.2, p95 11.0, max 15.8 ms |
| `about`, 100 times, both hashes running | min 4.8, median 7.4, p95 369.1, max 491.6 ms |
| each hash | 11.5 and 10.9 s, 34 turns each; the two SHA-256 the same |

**What the board shows that QEMU did not:** a turn comes between two calls, and on the board one call, a read of
64 KiB from the SD card, takes about 330 ms (2,228,800 bytes in 34 turns of one read each). So the bound on a real
board is the longest call, not the 10 ms: 13e's choice 3 (a long call is not cut), measured. A read that answers
what it has after 10 ms, which the language's `file_read` allows, is what would bring it down; `hash` reads until
the end, so it would take a short read, and `peek` would have to be read for it first (cancho-tools).

`fail spin` with `watch on` (BOOT.TXT) on the board: the session stopped answering, the watchdog reset the board
after about 15 seconds, BOOT.TXT brought it back on 0.0.58, and the record said all of its 115 lines follow.

**Not measured yet:** a turn from the counter on the board (the least `about` above is SSH's time and the shell's
together); the SHA-256 of the board's two files by another machine.

## 14. Slice 5 in detail: a program that serves (proposed and decided 2026-11-29)

Section 9 gives slice 5 with #54: a program that answers on a port, twenty connections of Linux's `nc` at once, while
files are listed over SSH and a second program runs; and `end` of it closes every one. Two pull requests again,
cancho first, and six choices for the owner (14e).

### 14a. What is there after slice 4 (0.0.58)

- **The kernel's TCP takes a connection on two ports**: 7 (its own echo, `inet`) and the one the shell passes
  (`k[30]`, 22 while SSH is on). A SYN to any other port is answered with a reset (`inet.serve`).
- **Eight places** in the connection table (`tcp`, `bufs`, `inbox` of the shell, `inet.tcp_count`): SSH's and the
  ones programs dialled share them.
- **Eight handles a program**, files and connections and pollers together (`ksys.handles`).
- **A connection out** (`ksys.dial`, `receive`, `send`) waits inside `ksys`, turning the network, for up to ten
  seconds (`wait_patience`). A turn comes at the next call, not during that wait.
- **A poller watches nothing**: `watch` answers 95 (12f), so `poller_wait` is a wait for a time.
- **The compiler lends none of `tcp_listen`, `tcp_accept`, `poller_add_listener`, `listener_close`** on this target
  (cancho `compiler/bare.cho`, `served`).

### 14b. The compiler (alpibrusl/cancho)

1. **Listening, lent.** `tcp_listen` (and `tcp_listen_on`, whose address the system may refuse), `tcp_accept`,
   `poller_add_listener` and `listener_close` answered by the system block on this target, as `tcp_connect` is:
   four more functions of the module, `listen` (a port and a backlog: a handle, or minus why), `accept` (a listener:
   a connection's handle, or minus why, or "later"), `watch` again for a listener, and `close`. The port is held to
   the `net_in` bound first, as a host is held to `net_out`'s, on every target the same.
2. **"Later" where a wait is.** `tcp_accept` with nobody waiting, and `conn_read` with nothing come, may answer
   "later" (11g already lets every call); the compiler's part is only that the answers are laid out as the
   runtime's (`Accepted`, `Received`), and that `Again` is never answered, since a program here is entered again
   instead.
3. **A probe**: a program that listens, is told "later" by `accept` twice, then accepts one connection and reads
   what the probe's system hands it; booted in QEMU as `virt`, by LLVM and by cancho's own backend.

### 14c. The kernel (here)

- **Ports a program listens on.** `inet.serve` takes a list of ports instead of one (the shell's, 22, and the
  programs'), so that a SYN to a port a program listens on is taken. A connection taken on a program's port waits in
  the table until the program accepts it; a listener has as many as its backlog, and a SYN past that is reset.
- **Thirty-two places** in the table (14e, choice 3), and **twenty-four handles a program** (a listener, a poller,
  twenty connections and two files).
- **Who owns a place**: a word for each place of the table saying which entry's handle holds it (SSH's, a program's,
  or one waiting to be accepted), so that `accept` takes only a connection on its own port that nobody holds.
- **A wait the kernel watches** (14e, choice 2): `watch` records a connection or a listener and what is wanted in the
  poller's handle; `poller_wait` answers what is ready, or "later". While the program is away the shell's loop asks,
  at each pass, whether any of what its poller watches is ready (data in `inbox`, a connection to accept, the other
  end closed, room to write), and the program is due when one is or when its time comes. `conn_read` with nothing
  come and `accept` with nobody waiting are "later" in the same way, without a poller.
- **A connection out waits outside too.** `receive`, `send` and `dial` of a program that stays are "later" while
  they wait, instead of turning the network inside `ksys` (the turn of slice 4 comes during them).
- **`serve <port>`** in `src/programs.cho`: answers each connection with what it is sent, on one poller, until it is
  ended. Its row is `net_in("")`, `poll`, `io_write`.
- **Grants.** An agent's key may listen only on a port its line grants (`listen:<port>`, a new word of `KEYS.TXT`,
  read by `keys.cho`); an owner and the console on any port above 1023 that the kernel does not use (22, 7); a key
  that may only read on none.
- **`programs`** lists the ports a program listens on, and how many connections it holds.
- **`end`** of a program that serves resets every connection it holds and every one waiting to be accepted on its
  ports (14e, choice 4); the record has a line for each, as for a connection out.

### 14d. Shown, and judged

- In QEMU as `virt`: `start serve 7000`; twenty connections of Linux's `nc` (or Python's sockets, on macOS) at once
  through QEMU's forwarded port, each sending its own bytes and given back the same; meanwhile `ls` over SSH and a
  `hash` of 16 MB started, both answered right, and `about` timed by the client as in 13d.
- `end` of it: every client sees its connection reset, and the capture of QEMU's network (filter-dump, read by
  `tcpdump` or Python) has a RST for each; the record has the lines.
- An agent's key: `start serve 7001` with a grant for 7001 answers; `start serve 7002` is refused before anything
  listens (`programs.not-granted`), and a SYN to 7002 is reset. `start serve 22` is refused for every key.
- Everything slice 4 shows, unchanged.
- **Measured and written here**: the time to echo 1 KiB on one connection while nineteen are open, from the client;
  the same on the real Pi 4.

### 14e. Decided (2026-11-29)

The owner took all six as proposed.


1. **Which ports.** Proposed: an owner and the console any port from 1024 that the kernel does not use, an agent only
   what `listen:` grants, a reader none. The other way: no grants for listening, owners only.
2. **How a waiting program learns that something is ready.** Proposed: the kernel looks, at each pass of the shell,
   at what the program's poller watches, without entering it. The other way is to enter it at each pass and let it
   ask (simpler, but a switch each pass for every program that serves).
3. **The table's size.** Proposed: thirty-two places (about 60 KB more of the kernel's memory), against growing it
   when asked, which `inet`'s fixed slices do not allow.
4. **`end` resets** what a program holds (a RST each), against closing each as the program would (a FIN, and waiting
   for the other end). Proposed: a reset, since `end` is the owner taking it away, not the program finishing.
5. **A connection out waits outside `ksys` too** (14c), in this slice. Proposed: yes, since `serve` and a program that
   dials are the same wait; without it a started program that dials holds the board for up to ten seconds.
6. **One echo program, `serve`**, and not cancho-db, which is the epic's own end (section 9, 7). Proposed: `serve`.

### 14f. Built (2026-11-29, 0.0.59)

As 14b and 14c say, with these differences, each found while building it:

- **The module's two functions are `listener` and `take`**, since `listen` and `accept` are names of cancho's
  prelude. `conn_detach` and `conn_attach` are lent too (`bare.ll`'s own: the ticket is the handle), because
  `std.conns`, which `serve` keeps its connections in, uses them.
- **A refusal is where the port is asked for**, not before the program starts (14d said `programs.not-granted`
  at `start`): `start serve 7002` with no grant for it starts, its `tcp_listen` is answered 13, it says
  `refused: listen.not-granted 7002`, and it ends with 1. What a program may listen on is known only when it asks.
- **A backlog is not counted**: a connection on a port listened on waits in the table until it is taken, and the
  table's thirty-two places are the bound.
- **The record has one line a port**, not one a connection: `net-in`, `*:<port>`, with how many connections were
  taken where a version is and the bytes they brought where a size is, when the program ends. A line each would make
  a program that serves for a day write without end, and the log of a program's connections is 32 long.
- **`dial` leaves while its connection opens** and is asked again; it is the one call that has done something
  before its "later" (it holds the place in the table), so the entry keeps the handle and `dialled` answers how it
  went (11g's rule, kept by the kernel for this call).
- **The connections' table and the handles are on the heap**, as `k` is: with thirty-two places and twenty-four
  handles each is more than a region's chunk of 64 KiB, and the first boot trapped in the kernel's own code.
- **A RST is a state of `inet`'s table** (9, `tcp_reset`), sent by the next `tcp_flush`; its bytes are a vector built
  by Python's `struct` (tests/tcp_test.cho), as is a SYN taken on the second of a list of ports (`serve_on`).
- **The image** is 3,396,888 bytes.

**Shown, in QEMU as `virt`** (`tests/serve.py`, the step "a program that serves" in CI):

| | LLVM | cancho's own backend |
|---|---|---|
| `start serve 7000` | listens on 7000, waits on its poller | the same |
| twenty connections at once, 1 KiB each | each given back its own, 1.7 s for all | the same, 2.6 s |
| `ls` and `start hash` of 16 MB meanwhile | answered; the SHA-256 `hashlib` gives | the same |
| `about`, 100 times, meanwhile | median 23.1, p95 29.0, max 29.4 ms | median 28.9, p95 37.4, max 39.6 ms |
| 1 KiB echoed, nineteen more open, 100 times | median 0.9, max 1.0 ms | median 1.0, max 1.1 ms |
| `programs` | `"listens":[7000]`, `"connections":20` | the same |
| `end` | every client sees its end; the capture has a RST from 7000 for each of the twenty | the same |

`./agents.sh`, with a `listen:7001` grant: the agent's `serve 7001` listens; its `serve 7002` and the owner's `serve
22` are each refused where they ask (`refused: listen.not-granted`) and end with 1. `./netout.sh` (a connection out
that now leaves while it opens), `./keys.sh`, `./authority.sh`, `tests/turns.py` in both ways, and every check of
slices 3 and 4 pass.

**On the real Pi 4** (2026-11-29, through the second board, whose own stack is the client):

| | |
|---|---|
| twenty connections at once, 1 KiB each | each given back its own, 12 ms for all |
| 1 KiB echoed, nineteen more open, 100 times | min 1.5, median 1.5, max 1.5 ms |
| `programs` | `"connections":20` |
| `end` | every client sees its end; the record has `net-in *:7000` with 20 connections and 122,880 bytes, and all of its 121 lines follow |

**Not shown yet:** connections forwarded by OpenSSH (#54 names them); `tcp_listen_on`; the capture of the board's
own network (on the board, the clients' ends are the judge).

## 15. Slice 6 in detail: who a program is (proposed and decided 2026-11-29)

Section 9 gives slice 6: the entry's who and grants in `may` and in the record, and grants read again while a program
runs; decision 4 (section 11) says a program whose key is taken out of `KEYS.TXT` is ended, why `revoked`. Slice 3 put
the first half in place (12e, choice 4). What is left is the second half, and `fail draft`, left from slice 2. One pull
request, here only, and six choices for the owner (15e).

### 15a. What is there after slice 5 (0.0.59)

- **An entry is who started it**: role, whether by a key, the key's fingerprint, the session flag and the grants
  are copied into it at `start` (or when a line runs) and put in place while it is inside; `may` and the record read
  them there. `./agents.sh` shows an agent's two `move`s recorded with its key while the owner types.
- **The copy never changes.** When `KEYS.TXT` is written (by a tool, `put`, `remove`, `copy`), the shell reads the keys
  again (`load_keys`), but an entry keeps the grants it started with. A key taken out of the file can log in no more,
  and its programs go on as before.
- **`until:`** is looked at when the grants are read, so a program started the day before keeps the day's grant.
- **An entry does not hold its key**, only the fingerprint's first eight bytes, which is not enough to find its line
  in the file again (`keys.grants_for` takes the 32 bytes).
- **`fail` is lent nothing to write with**, so `fail draft` (slice 2) is not built.
- **`ksys.cho` is 1,997 lines**, three short of the rule's 2,000.

### 15b. The kernel (here)

- **The table of programs moves out of `ksys`** into `src/table.cho` (15e, choice 6): where the entries are and what
  each word is, `due`, `ready` and what they ask. `ksys` keeps only what is lent and imports it.
- **An entry holds its key** (32 bytes in 4 words) when a key started it.
- **Grants read again** (15e, choice 1): whenever the shell has read the keys again (`load_keys`, after any change of
  `KEYS.TXT`), and once a minute while a program a key started is alive, each such entry is given what its key is now:
  its role and its grants, as `keys.grants_for` reads them at that moment (an `until:` day that is over grants nothing).
- **A key taken out** (in neither the image nor `KEYS.TXT`): its programs are ended, as `end` ends them (what they hold is
  reset), the entry's why is `revoked`, and the record has a line for each, `revoke`, naming the key (decision 4).
- **A key whose role changed**: its programs take the new role at their next entry (15e, choice 3); one that was an
  owner's and is now an agent's has the agent's grants and no more.
- **`fail draft <path>`**: `fail` is lent to write (its row gains what a tool that writes performs), makes a draft of
  `path`, and traps before the rename; nothing of it is left on the disk (15e, choice 4).
- **`fail later <ms> <path>`**: waits, then writes one line to `path`, so that a grant can be changed while it waits and
  its write meets what is granted then (15e, choice 5).

### 15c. Shown, and judged

- `./agents.sh`, with new lines:
  - the agent starts `fail later 3000 WORK/OUT/L.TXT` under its grant; meanwhile the owner writes `KEYS.TXT` with
    `read:` for `WORK/OUT`; when the program wakes its write is refused with 13, and no `L.TXT` is there;
  - the same with the grant left as it is: the write is made, and the record's line names the agent's key;
  - the agent starts `fail wait`; the owner takes the agent's line out of `KEYS.TXT`; `programs` shows it ended, why
    `revoked`, and the record has `revoke` with the key; `tests/checklog.py` follows the chain.
- `fail draft T.TXT` at the console and over SSH: answered with `programs.trap`; `ls` shows no `T.TXT` and no name with
  the draft's marks; `fsck.fat -n` finds nothing; the record has `fail-trap` and no write.
- A grant with `until:` the day before the board's date, read again within a minute: the program's next write is
  refused (the date from `tests/sntp.py`, as `./agents.sh` sets it).
- Everything slices 2 to 5 show, unchanged.

### 15d. Not in this slice

- A grant taken out does not reach into a call already made: a write being stored is finished (it is one call of
  `files.store_as`); the next one meets the new grant.
- The keys built into the image cannot be taken out by `KEYS.TXT`: they are the owner's way back.

### 15e. Decided (2026-11-29)

The owner took all six as proposed.


1. **When grants are read again.** Proposed: at every change of `KEYS.TXT`, and once a minute for `until:`. The other way
   is at every entry of a program, which reads the file from the card at every turn (on the Pi 4 a read of a sector is
   milliseconds).
2. **A key taken out ends its programs with their connections reset**, as `end` does. Proposed: yes (decision 4 said
   ended; this says how).
3. **A role that changed applies to programs already running.** Proposed: yes, at their next entry. The other way keeps
   the role a program started with, which would let a key demoted from owner keep an owner's program.
4. **`fail draft` by lending `fail` to write**, against a program of its own for it. Proposed: lend `fail`, since `fail`
   is the one program whose job is to go wrong, and a reader's key is already refused it.
5. **A program that writes later, for the test**: proposed `fail later <ms> <path>`, under `fail` for the same reason.
6. **`ksys.cho` split**: proposed the table of programs into `src/table.cho`. The other way is to raise the 2,000-line rule,
   which `CLAUDE.md` says not to.

### 15f. Built (2026-11-29, 0.0.60)

As 15b says, with these differences, each found while building it:

- **The key goes into the entry from `k`**: sshd packs the 32 bytes of the key that logged in into `k[4165..4168]` when
  the session begins, and `fill` copies them; an entry started at the console has none, and is never read again.
- **`regrant`** runs in the shell's loop when `load_keys` has marked that the keys were read (`k[4169]`), or a minute after
  it last ran (`k[4181]`) while a program a key started is alive. A key is found in the kernel's own table of keys (the
  image's and `KEYS.TXT`'s, `sx` from 352): not found, its programs are stopped; found, they take its role (owner, agent,
  reader) and, for an agent, its grants as `keys.grants_for` reads them at the board's date.
- **A revocation is the kernel's line in the record**: `kernel kernel revoke key:<fingerprint> - <program> <block>`,
  and the entry says `"why":"revoked"`. `end` and a revocation are one function, `run.stop`.
- **An agent may run `fail later`**, and no other `fail`: it writes only through what the key is granted, which is what
  15c tries. `run.agent_runs` says so, for a line and for `start`.
- **`fail draft`'s draft is the `write` tool's**: a new file `<name>.cancho-tmp` beside the name, written, then the trap
  before its rename. The trap is after the directory is closed (a value of the language cannot be left open by it).
- **`src/table.cho`** holds the handles' layout, the table of programs and what the shell's loop asks of it (`due`,
  `ready`); `ksys.cho` is 1,767 lines.
- **The image** is 3,401,176 bytes.

**Shown, in QEMU as `virt`** (`./agents.sh` with two machines that say the time, and the step "a draft that is never on
the disk" in CI):
- the agent's `fail later 1500 WORK/OUT/L1.TXT` under its grant: `written`, and the record's line names the agent's key;
- its `fail later 6000 WORK/OUT/L2.TXT`, with the grant narrowed to `read:WORK/OUT` while it waits: `refused: 13`, the
  program ends with 13, and there is no `L2.TXT`;
- its `fail later 60000 DOCS/L3.TXT`, and the owner's `remove KEYS.TXT` meanwhile: the program is ended, `"why":"revoked"`,
  the record has `kernel kernel revoke key:…` with its number, and the key logs in no more;
- its `fail later 65000 WORK/OUT/L4.TXT` under `write:WORK/OUT until:2026-11-27`, and the board then told a date three days
  on: within the minute the program is given nothing, and its write is `refused: 13`, with `KEYS.TXT` not changed;
- `fail draft T.TXT` at the console and `fail draft S.TXT` over SSH: both `programs.trap` (status 1 over SSH); neither
  name nor any tool's lock or draft on the volume; macOS's `fsck_msdos` finds nothing; the record has the two `fail-trap` and
  no write. `fail later 500 L.TXT`: written, and recorded.
- The same with cancho's own backend; and `tests/serve.py`, `tests/turns.py` in both ways, `./netout.sh`, `./keys.sh`,
  `./authority.sh` and every check of slices 3 to 5.

**Not shown yet:** a key whose role changed (owner to agent) while its program runs, which `regrant` handles as it
handles grants; on the real Pi 4, which runs 0.0.59.
