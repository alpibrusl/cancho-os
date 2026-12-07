# The board's temperature and supply: a design

> **Status: D1-D5 accepted by the owner, 2026-12-07; built (section 9). Not yet on the board (section 7).** Every fact below says where it came
> from: **board** (seen on the Pi 4), **read** (this repository, or a document named beside it), or **unverified**
> (believed, not checked).

## 1. What is asked

The owner, 2026-12-07, with the Pi 4 warm to the touch: is there a way to know the temperature, and to stop in case
of a dangerous value? And, the same day: the board's own voltage and current, beside the servos' (which `wheels` and
`tower` now say, `docs/wheels-tower.md` 7.1).

## 2. What is known

- **The Pi 4 runs hot under this kernel** (board, by touch; no number, nothing reads one yet).
- **Why.** `getc` (`src/kernel.cho`) puts core 0 to sleep (`wfi`) only when the network is off (`k[10] == 0`). With
  the network up, as `BOOT.TXT` brings it, core 0 polls the Ethernet controller without a pause, all the time. GENET's
  interrupts are all masked (read, `docs/genet.md`), so nothing would wake a sleeping core when a frame came.
  The other three cores are parked by the firmware (read, `docs/cores.md`).
- **The chip protects itself.** The Pi 4's firmware lowers the ARM's clock from about 80 °C and holds the chip under
  85 °C (read, the Raspberry Pi documentation, "Frequency management and thermal control"; unverified on this unit).
  No OS has to do it. What an OS adds is knowing it, saying it, and not starting what makes it worse.
- **The firmware says the temperature.** The mailbox's property tags (read, the firmware's "Mailbox property
  interface" page): `0x00030006` the temperature, `0x0003000a` the most it may reach, both in thousandths of a degree
  for id 0; `0x00030046` the throttled flags (bit 0 under-voltage now, bit 1 clock capped now, bit 2 throttled now,
  bit 3 the soft temperature limit now; bits 16-19 the same, since boot). All unverified on this board.
- **The board's voltages** (read, the same page): tag `0x00030003`, the voltage of id 1 (the ARM's core), 2, 3 and 4
  (the memory's controller, its supply and its inputs), in millionths of a volt. Unverified on this board.
- **The 5 V supply** has no reading of its own on a Pi 4: what the firmware says of it is bit 0 of the throttled
  flags, under-voltage now, and bit 16, under-voltage since boot (read, the Raspberry Pi documentation; it is said
  when the input falls under about 4.63 V, unverified here). On a robot whose battery also feeds the servos this is
  the number that matters: a motor's start can pull the board's supply down.
- **The Pi 4 has no current sensor** (read, its schematics and documentation): no OS can read what it draws. The Pi 5
  can (its power chip measures its rails; `docs/pi5.md` would need its own driver). What can be said here is the
  servos' current, register 69, which `wheels` and `tower` already read.
- **The kernel already asks the mailbox** one tag at a time: `fw_ask` in `src/network.cho` (the MAC address, the
  serial number, a clock's rate), with room for 8 bytes of answer. These three tags fit it.
- **The tick** is a hundred a second (read, `docs/clock.md`): the timer already wakes `wfi` every 10 ms.
- **The servos have their own temperature** (register 63), which `docs/wheels-tower.md` already checks for the
  wheels (55 °C). This page is about the board's chip, not the servos'.

## 3. `temp`

A console and SSH command, read only:

```
> temp
board: 71.4 C (the firmware's limit 85.0 C); core 0.8500 V, memory 1.1000 / 1.1000 / 1.1000 V
supply: no under-voltage now; since boot: under-voltage, clock capped
current: not measured on a Pi 4 (the servos' is: `wheels`, `tower`)
```

The tags, asked once each. On QEMU's virt machine there is no firmware: "no firmware to ask". QEMU's raspi
machines answer the mailbox; what they say for these tags is unverified (CI will show it).

## 4. The guard

- **A bound** (D2: 75 °C to begin), under the firmware's 80 °C, so the kernel acts before the firmware has to.
- **Checked before a move starts**: `arm step`, `arm hold`, `wheels spin`, `tower hold`, `tower look`, and a
  model's arm move. Over the bound, the move is refused before anything is written: `hot.board: 77.0 C, over 75 C`.
- **Checked once a second during a move** (a pulse of the wheels, a tower's creep, an arm step's cycles). Over the
  bound, the move ends as it ends on a key: the wheels written 0 and torque off; the arm and the tower hold where they
  are. Nothing goes limp because the board is warm (`arm rest` stays typed, never automatic, as `docs/demo-arm.md`
  says).
- **Said once at the console** when the temperature crosses the bound upward, and once when it is back under it
  less 5 °C, from the shell's loop, asked every 5 s. Not more often: a mailbox call each poll is work, and heat.
- **A lower bound for a test only**: `temp bound <c>`, typed at the console, lowers the bound until the next boot;
  it never raises it over D2's. This is how QEMU can be made "too hot" (section 6).
- **What it does not do** (D3): it does not stop the kernel, switch the board off or slow the clock. The firmware
  already slows it; a kernel that stopped would leave the servos as they were, and nothing could start it again but
  the power switch.

## 5. Cooler when nothing happens

The guard says the board is hot; this is what makes it less so. Three ways, D4 chooses:

- **a. Sleep until the next tick when a poll found nothing.** With the network up, after a pass that received
  nothing, `wfi` until the timer's next tick (at most 10 ms). Nothing new is needed but the condition in `getc`.
  The cost: a frame waits up to 10 ms for its poll, so an SSH `put` and an echo are slower; measured before and after.
- **b. Wake on a frame.** GENET's receive interrupt routed through the GIC (still masked in the CPU, as the timer's
  is: a pending interrupt wakes `wfi` without a handler, `src/timer.cho`), so a frame wakes the core at once.
  Unverified: the GIC line of GENET on the BCM2711 and how its interrupt bits are cleared; a step on the board.
- **c. A shorter tick when the network is up** (1 ms): no new device, ten times the wake-ups of (a).

Recommended: (a) now, measured on the board by `temp` before and after, and by the time `board/put.sh` takes for one
file; (b) after, if the 10 ms costs what the owner minds.

## 6. QEMU and CI

- `temp` on raspi4b and raspi3b: whatever QEMU answers, printed, and the kernel goes on; on virt, "no firmware to ask".
- The guard: `temp bound` under what QEMU reports, then `arm step` and `wheels spin` refused with `hot.board`, and
  nothing on the bus (`tests/buswrites.py`). If QEMU reports nothing usable, the guard's decision is a pure function
  (in `src/body_rules.cho`, with the other bounds) with host tests, and the refusal path is shown on the board.
- (a): the network tests (`UDP=`, `TCP=`, `TCPFILE=`, SSH) unchanged and still passing; a line printed of how long the
  `TCPFILE` echo took, before and after.

## 7. On the board, with the owner there

1. `temp`, idle with the network up: the number, the voltages, and whether the firmware says it has throttled or seen
   under-voltage since boot.
2. `temp` again right after `wheels spin 20 20 500` (robot raised): whether a pulse pulls the supply down.
3. The same after 10 minutes idle, with (a) built in: the number should fall. `board/put.sh` of one file, timed.
4. `temp bound` 5 °C under the reading, then `wheels spin 10 10 300`: refused, nothing moved.

## 8. Decisions

All five accepted by the owner, 2026-12-07 ("Accept all").


- **D1. `temp` and the guard.** Recommended: both, as sections 3 and 4, `temp` saying the voltages and the supply's
  flags as well as the temperature.
- **D2. The bound.** Recommended: 75 °C, lowered only by `temp bound` until the next boot.
- **D3. No stop.** Recommended: the kernel never stops itself, switches off or changes the clock for heat; the
  firmware's throttling is the chip's protection, the power switch the owner's.
- **D4. Cooler.** Recommended: (a) now, (b) later if wanted.
- **D5. Where.** Recommended: `fw_ask` moved from `network.cho` to its own `src/firmware.cho` (the mailbox is not
  the network's), the three reads in `src/temp.cho`, the rule in `src/body_rules.cho`.

## 9. As built

- **`src/firmware.cho`**: `fw_ask` and `fw_byte`, moved from `network.cho` (D5).
- **`src/temp.cho`**: four words of `k` under the timer's (the bound, when last asked, the last reading, whether
  the console was told). It holds `temp`, `temp bound <c>`, `refresh`, `hot` (from the last reading, no mailbox
  call), `refuse` (asks now and refuses), and `watch` (every 5 s while the shell waits).
- **`src/body_rules.cho`**: `board_bound` (75), `bound_ok` (1 to 75), `board_hot`, `board_cool` (5 under), with host
  tests.
- **Before a move.**
  - `wheels spin`, `tower hold` and `tower look` ask the board first (`temp.refuse`).
  - `arm step` and `arm hold` have it asked by the shell just before (console and SSH). The arm's step then refuses
    with the rule `hot.board`, as the core's rules refuse, before anything is written.
  - A model's arm move reads the last reading. `getc` hands the shell the 5 s check before a program's turn, so it
    is at most 5 s old.
- **During a move.**
  - `wheels spin` and `tower look` ask once a second and end as on a key: the wheels stopped and torque off, the
    tower holding where it is.
  - The arm's step does not ask during its cycles: it runs where the mailbox is not lent (`run`). It is checked at
    its start, and a step is at most a few seconds.
- **Sleep (5a).** `getc` sleeps to the next tick also with the network up, when the pass took no frame (the
  network's counts of frames answered and dropped did not change).
- **QEMU.** raspi3b and raspi4b answer 25.0 C, a limit of 99.0 C, voltages of 0 and no flags: QEMU's numbers, not a
  board's. virt has no firmware. CI checks raspi3b (`temp`, the bounds, `arm step` and `arm hold` refused, the two
  lines from the shell) and virt over SSH.
- **Not checked in QEMU.** The wheels' and the tower's refusals, because the simulated servos are on virt, which has
  no firmware. They use the same `refuse` as the arm. Step 4 of section 7 checks them on the board.
