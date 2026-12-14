# The kick: a wire that says the kernel's loop is alive

> **Built 2026-12-08, run in QEMU, and run once on a real Pi 4 into the stop's own board (section 6).** Slice T3 of
> docs/training.md (5.1, "Who kicks"). The other end of the wire is cancho-hdl's `DESIGN=stop`. No switch is in any
> arm's supply: what the stop's output drove was an input of a Pi 5, which recorded it.

## 1. What it is for

If this board loses power or the kernel dies, the servos hold the last goal they took and nothing stops them
(docs/envelope.md 3.3). A stop outside the machine holds a switch in the arm's supply closed while a pin of this
board goes on changing, and opens it when the pin is still for 2 s or changes faster than every 10 ms.

## 2. What a person types

| line | does | prints |
|---|---|---|
| `arm power on` | makes GPIO 23 (header pin 16; ground is pin 14) an output, low | `the arm's supply is asked for: pin 16 changes every 250 ms while this loop is alive` |
| `arm power off` | makes it an input again | `the arm's supply is not asked for: pin 16 is still` |
| `arm rest` | torque off as before, then gives the supply up, whether or not every servo answered | as before |

At the console and for an owner's key, as the other `arm` lines. On QEMU's virt, which has no pins, both `arm power`
lines answer `this board has no pin for it`.

## 3. How it kicks

- **The pin is a function of the clock.** While it is an output, its level is the parity of the 250 ms slot the
  clock is in, written only in a slot's first 200 ms. So two edges are never closer than 50 ms, and a loop that
  passes every 10 ms makes an edge every 250.
- **Who calls it**: the kernel's own loop, where it waits for a key (`getc`, after the timer is polled), and the
  waits inside a step of the arm (`arm.step_core`: each cycle, the rest of a cycle, the read until the arm is there),
  and the wait of each cycle of a move of the gripper, the tower or the wheels (`src/body.cho`, `wait_until`). Nothing
  else.
- **Nothing is kept in the kernel's memory.** Whether the supply is asked for is the pin's own function word; the
  level is read from the pin. A restart leaves the pin an input: not asked for.
- **One capability, `pulse`**, cut in `main`: GPFSEL2, GPSET0, GPCLR0 and GPLEV0 of a Pi 3 and a Pi 4, one line of
  docs/authority.txt. It is lent to `getc`, the shell, `run`, the three functions of `src/arm.cho` that move or rest
  the arm, `armserve.serve`, and `body.command` for the moves under it. `src/kick.cho` is the only code that reads or writes through it.

## 4. What it stops, and what it does not

- A kernel that traps, halts, spins or restarts stops kicking.
- So does one whose loop is held for about 1.75 s or more by anything that does not come back to `getc`. That is a
  trip, by design, and after one the supply stays off until it is given up and asked for again. Section 6 has which
  ordinary lines did that on the board, at the first window and at this one.
- A program that drives the arm and then hangs while the kernel goes on is **not** stopped: the servos hold the last
  goal, as today, at the 30 % torque limit.
- With the stop wired, a first `arm step` with no `arm power on` before it finds servos with no supply and says a
  servo did not answer. The supply needs eight kicks (about 2 s) and the servos their own start.

## 5. As tested

In QEMU (raspi3b), with the emulator's trace of every write to a device's register as the witness
(`PINLOG=file ./test.sh ...`, read by `tests/kickwrites.py`, which shares no code with the kernel):

- nothing is written to the pin before `arm power on`; then low, then an output;
- while asked for, through a step of the arm too, the pin is set and cleared by turns, and no other pin is written;
- `arm power off` makes it an input and nothing follows; `arm rest` makes it an input;
- a kernel never asked writes the pin's function once, an input, at `arm rest`;
- `arm step`'s own checks (the bus's bytes, the positions, the far step that stops at 300 ms) are as before.

Run on a Raspberry Pi 5 under Linux (QEMU 10.0.11), native backend, 2026-12-08: 14 edges in one run of the lines CI
types. **Not shown**: the times of the edges (the trace has none; the stop's board is the judge of those); the LLVM
backend (CI builds it); a Pi 4's pin (QEMU's raspi3b is the Pi 3's block at the Pi 3's address); anything on a board.

## 6. On a real Pi 4, into the stop's board (2026-12-08)

The kernel of this branch, sent into the board's memory (nothing written to its card). Header pin 16 to the stop's
`kick` (pin 76 of a Tang Nano 20K), pin 14 to its ground; the stop's `power` (pin 80) to GPIO 24 of a Pi 5, which
recorded every change with the time of its own kernel (cancho-hdl `tests/hardware/`). No servo was written to.

**The first window was too short.** With 40 ms slots and the stop at 150 ms, `arm power on` gave power 285 ms later
and 20 s of an idle console held it. Then, of fifteen ordinary lines typed with the supply asked for, seven tripped
it: `help`, `list`, `hash KERNEL8.IMG`, `peek BOOT.TXT`, `runs`, `heap`, `servo scan` (long output on the serial
port, the card, servos that do not answer). `uptime`, `ticks`, `mem`, `board`, `random 8`, `programs`, `who` did not.

**Why 2 s is enough.** A kernel that dies does not leave the arm moving: the servos hold the last goal, which the
safety core kept one small step from where the arm was. What the stop is for is an arm held torqued with nobody
there, and two seconds serves that as well as 150 ms. So the window was widened on both sides (250 ms slots here;
2 s without an edge, and 3 s of quiet after a trip, in the stop) and nothing was added to the loops that trip.

**With this window**, the same day, the same wiring:

| what | seen |
|---|---|
| `arm power on` | power 1.95 s after the line was typed |
| the same fifteen lines | fourteen held; `heap` (600 growing buffers, then a file) tripped |
| 45 s of an idle console | no change |
| `arm power off` | power gone 1.93 s after the line was typed |
| `crash null` with the supply asked for | power gone 1.87 s after the line was typed; the board restarted itself and came back on the card's kernel with the pin an input and no power |

**Not shown**: an episode's own work (card writes at every cycle's end, SSH sessions pulling files, a key exchange);
more than one run of each line; anything longer than a minute; a kernel that spins instead of trapping; a switch.

## 7. A program's turns, and `heap` (2026-12-08, later, the same Pi 4 and the stop's design from its flash)

With the supply asked for, `ls` dropped the power **three times of three**. The shell's loop answered -8 (a program's
turn is due) on every pass before it reached the kick, which stood after the timer's poll; `ls` on this card takes
turn after turn for more than 2 s. An episode that writes its file at its end (docs/episode.md) would have been
stopped the same way, with the torque on.

So the kick is now the first thing a pass of the loop does, and `heap` kicks as it goes. With that kernel:

| | |
|---|---|
| `ls` twice, `cat BOOT.TXT`, `heap`, `versions`, `sum KERNEL8.IMG`, `servo scan`, `servo pos`, `arm pose`, `help`, `disk`, `mem`, `uptime`, `about`, `ticks` | **fifteen of fifteen held** |
| 30 s with nothing typed | no change |
| `arm power off` | power gone 1.90 s later |

One run of each line. What is still true: one call of a program that takes more than 2 s inside the kernel (a long
write to the card) is not kicked through, and none was seen; and a program that goes on is kicked for, whatever it does.

## 7. The gripper's close tripped it (2026-12-14)

With the stop's board wired again and its output watched ten times a second, `gripper close` on empty jaws took 2.5 s and
the output fell 2.3 s after the line was typed: the moves of `src/body.cho` waited out each cycle in a loop of their own
that did not kick. A whole pick had run that morning with the supply asked for and the stop tripped in the middle of
it; nothing is switched by the stop yet, so nothing was lost. The waits of those moves kick now (section 3). In QEMU
the gripper's bus is on a machine with no pins, so the judge there is only that the gripper's own checks and this
document's are as before. On the board, the same day, with that kernel: two closes and two opens of the empty jaws, 2.5
and 2.2 s each, and the stop's output stayed high through all of them; it fell 2.4 s after `arm power off`.
