# The kick: a wire that says the kernel's loop is alive

> **Built 2026-12-08 and run in QEMU; on no board yet.** Slice T3 of docs/training.md (5.1, "Who kicks"). The other
> end of the wire is cancho-hdl's `DESIGN=stop`, which was measured on its own board from a Pi 5 (its
> `docs/fpga-experiments.md`). Nothing here has been wired to it, and no switch is in any arm's supply.

## 1. What it is for

If this board loses power or the kernel dies, the servos hold the last goal they took and nothing stops them
(docs/envelope.md 3.3). A stop outside the machine holds a switch in the arm's supply closed while a pin of this
board goes on changing, and opens it when the pin is still for 150 ms or changes faster than every 10 ms.

## 2. What a person types

| line | does | prints |
|---|---|---|
| `arm power on` | makes GPIO 23 (header pin 16; ground is pin 14) an output, low | `the arm's supply is asked for: pin 16 changes every 40 ms while this loop is alive` |
| `arm power off` | makes it an input again | `the arm's supply is not asked for: pin 16 is still` |
| `arm rest` | torque off as before, then gives the supply up, whether or not every servo answered | as before |

At the console and for an owner's key, as the other `arm` lines. On QEMU's virt, which has no pins, both `arm power`
lines answer `this board has no pin for it`.

## 3. How it kicks

- **The pin is a function of the clock.** While it is an output, its level is the parity of the 40 ms slot the clock
  is in, written only in a slot's first 30 ms. So two edges are never closer than 10 ms, and a loop that passes
  every 10 ms makes an edge every 40.
- **Who calls it**: the kernel's own loop, where it waits for a key (`getc`, after the timer is polled), and the
  waits inside a step of the arm (`arm.step_core`: each cycle, the rest of a cycle, the read until the arm is there).
  Nothing else.
- **Nothing is kept in the kernel's memory.** Whether the supply is asked for is the pin's own function word; the
  level is read from the pin. A restart leaves the pin an input: not asked for.
- **One capability, `pulse`**, cut in `main`: GPFSEL2, GPSET0, GPCLR0 and GPLEV0 of a Pi 3 and a Pi 4, one line of
  docs/authority.txt. It is lent to `getc`, the shell, `run`, the three functions of `src/arm.cho` that move or rest
  the arm, and `armserve.serve`. `src/kick.cho` is the only code that reads or writes through it.

## 4. What it stops, and what it does not

- A kernel that traps, halts, spins or restarts stops kicking.
- So does one whose loop is held for about 110 ms or more by anything that does not come back to `getc`: a long
  write to the card, a key exchange, `sum` of a large file, a command that waits on the network. That is a trip, by
  design. **How often honest work causes one is not measured**; it will be, on the board, before a switch is wired.
- A program that drives the arm and then hangs while the kernel goes on is **not** stopped: the servos hold the last
  goal, as today, at the 30 % torque limit.
- With the stop wired, a first `arm step` with no `arm power on` before it finds servos with no supply and says a
  servo did not answer. The supply needs eight kicks (about 320 ms) and the servos their own start.

## 5. As tested

In QEMU (raspi3b), with the emulator's trace of every write to a device's register as the witness
(`PINLOG=file ./test.sh ...`, read by `tests/kickwrites.py`, which shares no code with the kernel):

- nothing is written to the pin before `arm power on`; then low, then an output;
- while asked for, through a step of the arm too, the pin is set and cleared by turns, and no other pin is written;
- `arm power off` makes it an input and nothing follows; `arm rest` makes it an input;
- a kernel never asked writes the pin's function once, an input, at `arm rest`;
- `arm step`'s own checks (the bus's bytes, the positions, the far step that stops at 300 ms) are as before.

Run on a Raspberry Pi 5 under Linux (QEMU 10.0.11), native backend, 2026-12-08: 98 edges in one run of the lines CI
types. **Not shown**: the times of the edges (the trace has none; the stop's board is the judge of those); the LLVM
backend (CI builds it); a Pi 4's pin (QEMU's raspi3b is the Pi 3's block at the Pi 3's address); anything on a board.
