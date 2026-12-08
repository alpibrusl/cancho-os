# The Pi 5

> **Status: runs on the bench's Pi 5** (2026-12-08): the shell answers on the 40-pin header's console (UART2 behind
> RP1, GPIO 4 and 5), `about` says `(Raspberry Pi 5)`. It took four things the first design did not have: RP1's PCIe
> path opened by the kernel, the order of that opening, a boot count on the green LED to see where it stopped, and a
> second console that cannot hang the kernel. The sections below are in the order it was found. QEMU has no Pi 5, so
> none of this is tested in CI beyond building.

## Where the facts are from

A Raspberry Pi 5 Model B Rev 1.1 running Raspberry Pi OS (Linux 6.18), read over SSH on 2026-11-26:
its device tree (`dtc -I fs /proc/device-tree`), `/proc/cpuinfo`, and its boot loader's settings
(`rpi-eeprom-config`). Nothing was written to it.

| what | on the Pi 5 | how it is known |
|---|---|---|
| the processor | Cortex-A76: `CPU part 0xd0b` | `/proc/cpuinfo`; it is how `detect` knows the board |
| where the chip's own devices are | child address `0` of `soc@107c000000` is `0x10_0000_0000` | the node's `ranges` |
| the console | a PL011 at `0x107d001000` ("UART10", the three-pin connector between the HDMI ports) | `serial@7d001000`, `arm,pl011` |
| its clock | 44,236,800 Hz, so 115,200 baud is a divisor of exactly 24 | `clk-uart`, `clock-frequency = <0x2a30000>` |
| the interrupt controller | a GIC-400: distributor `0x107fff9000`, CPU interface `0x107fffa000` | `interrupt-controller@7fff9000`, `arm,gic-400` |
| the timer | the virtual timer is private interrupt 11, which is number 27 | `timer`, third entry; the same as a Pi 4 |
| RAM | starts at 0; the first block ends at `0x3fc00000` | `memory@0` |

The Pi 4's interrupt controller is the same part at another address, and its console the same part
with another clock. So the Pi 5 is a new row in `detect`, two more ranges in two capabilities, and one
more divisor: no new driver.

## What the kernel has on a Pi 5

The console and the shell, the timer, the MMU with its memory map, the fault report, and the commands
that need no hardware (`arm zero`). Nothing else:

- **No servo bus.** On this robot the two servo adapters are USB devices (QinHeng CH343, `1a86:55d3`),
  behind a hub on the RP1 chip's USB controller. Reaching them needs a USB host stack, which does not
  exist here. The header's serial ports are behind RP1 too. So `servo scan` says the board has no
  second serial port, which for this kernel is true.
- **No network.** The Ethernet controller is a Cadence GEM inside RP1 (`ethernet@100000`, at
  `0x1f00100000` once the firmware has set up PCIe); [`drivers.md`](drivers.md) has the plan. Wi-Fi is
  further still.
- **No randomness.** The generator is there (`rng@7d208000`, an RNG200, at `0x107d208000`) and has no
  driver: the same one the Pi 4 is waiting for ([`random.md`](random.md)), and equally untestable here.

## The boot stub

One line was added to `board/boot.S`: before leaving EL2 it gives `SCTLR_EL1` a known value (the bits
that must be one, the MMU off). The architecture leaves that register undefined at reset, QEMU happens
to leave it zero, and a real processor need not. This matters as much on a Pi 4.

## What is not known, and a first boot will say

- **Where the firmware puts the image.** The kernel is linked for `0x80000`. Raspberry Pi's documentation
  does not state the Pi 5's default; `board/config.txt` asks for it with `kernel_address`.
- **Which exception level it is entered at.** The stub handles EL2 and EL1.
- **Whether the firmware insists on a device tree file** on the card. The documentation's summary says
  it checks for one (`os_check`); `config.txt` turns the check off, and the steps in the README copy the
  file anyway.
- **Whether the console's clock is running** when the kernel starts. The boot loader on this board
  prints on the same port (`BOOT_UART=1`), so it should be.
- **The data cache,** turned on without being invalidated first, as on the Pi 4.

If nothing at all is printed, the first three are where to look, in that order; garbage means the clock.

## A second console: UART2 on the header, behind RP1

> **Built** (`src/rp1_uart.cho`); **its first boot was silent,** and its set-up was then shown right under Linux (see the
> next section). The owner took the three decisions at the end of this
> section on 2026-12-08, all three as proposed; "As built" says where the code differs from the design.

### Why

The bench's Pi 5 cannot be a console on its debug connector. Measured on 2026-12-08 with a Debug Probe:
what the probe sends reaches Linux's login on that port, and the port sends at its speed (57,600 bytes
in 4.2 s at 115,200 baud), but its transmit contact carries nothing: 0 V at rest and while sending, with
two cables, each shown good by a loop on the probe. So on this board the kernel above prints to a wire
that goes nowhere. Other Pi 5s will not have this fault; this one has it.

The 40-pin header has serial ports too, all inside RP1. Under Linux, with `dtoverlay=uart2-pi5`, UART2 on
GPIO 4 and 5 (pins 7 and 29, ground on 9) talked to the same probe both ways on the same day. Those pins
are otherwise unused on the bench; GPIO 14 and 15 are UART0's, and there they are the Pi 4's console.

### The facts, from the same board's device tree and Linux's RP1 drivers

| what | value | from |
|---|---|---|
| RP1's registers, as the processor sees them | RP1's own `0x4000_0000 + x` is `0x1f_0000_0000 + x` (4 MB) | `rp1` `ranges`: BAR 1 of the PCIe device; the PCIe node's `ranges`: PCI address 0 is `0x1f_0000_0000` |
| UART2 | a PL011 (`arm,pl011-axi`) at RP1 `0x40038000`, so `0x1f00038000` | `serial@38000` |
| its clock | `clk_uart`, RP1 clock 15: registers `CTRL` +0x54, `DIV_INT` +0x58, `SEL` +0x60 of the clock block at `0x1f00018000`; source 2 is the crystal, 50 MHz | `clocks@18000`; `clk-rp1.c`; `clk_xosc`, `clock-frequency = 50,000,000` |
| the pins' function | GPIO *n*'s `CTRL` at `0x1f000d0004 + 8n`: `FUNCSEL` bits 0-4, and for a peripheral `OUTOVER` (12-13) and `OEOVER` (14-15) zero. UART2 is function 2 on GPIO 4 and 5 | `gpio@d0000`; `pinctrl-rp1.c`, `rp1_set_fsel` and its pin table |
| the pins' pads | GPIO *n*'s pad at `0x1f000f0004 + 4n`: input enable bit 6 set, output disable bit 7 clear | the same, `rp1_input_enable`, `rp1_output_enable` |
| whether RP1 can be reached | the PCIe controller's `MISC_PCIE_STATUS` at `0x1000124068`: link up (bit 4) and data link active (bit 5) | `pcie@1000120000`; `pcie-brcmstb.c`, `brcm_pcie_link_up` |

At 50 MHz, 115,200 baud is a divisor of 27 and 8/64 (`IBRD` 27, `FBRD` 8): 115,207 baud, 0.006 % fast.

### The design

1. **The firmware leaves PCIe up.** `board/config.txt` gains `pciex4_reset=0` under `[pi5]`, as
   [`drivers.md`](drivers.md) already plans for the Ethernet. Without it the firmware resets the link it
   used, and RP1 is not there.
2. **The kernel looks before it touches.** Reading RP1 with the link down is not safe: at best an external abort. So on a
   Pi 5, after the debug console is set up and before RP1 is read, the kernel reads `MISC_PCIE_STATUS`.
   Bits 4 and 5 both set: it goes on. Otherwise it says on the debug console that the header's console
   is not there, and why, and goes on with one console.
3. **It sets up UART2 itself,** and relies on nothing Linux or the firmware did: the UART clock from the
   crystal (`CTRL`: enable off, source 2, then `DIV_INT` 1, then enable on; `SEL` becomes non-zero when
   it runs), the two pins' function and pads, then the PL011 as for the other boards with the divisor
   above. The pads' pulls are left as they are: Linux runs with GPIO 5's pull-up on.
4. **Two consoles, the same words on both.** `putc` writes to the debug port and, when the second is
   there, to UART2. A key typed on either is read. A board whose debug connector works loses nothing;
   this board gains a console. Nothing is chosen in a file.
5. **The memory map** gains RP1's 4 MB window as device memory, on a Pi 5 only.
6. **The capabilities.** The console's `Mmio` gains UART2's registers (`0x1f00038000..0x1f00038048`).
   That range is spelled out in every function that prints: 263 places in 37 files today, changed
   together. The set-up gets its own `Mmio`, used once at boot: the PCIe status word, the three clock
   words, the two pins' control words and their two pads. `authority.sh` will show both.

### As built

- **The set-up's words are in `pins`,** not a new capability. `pins` already held the Pi 3's and Pi 4's
  pin-function word for the console and was lent only to `uart_init`; it now also holds the PCIe status
  word, the three clock words and the two pins' control and pad words. So no new capability crosses the
  kernel's signatures, and `docs/authority.txt` changed in two lines: `pins` and the console.
- **Where the second console's registers are kept:** `k[4537]` (`base.second_at()`), the first of eight
  numbered words added after the grants. The table of programs starts eight words later
  (`table.table_at()`); the kernel refuses to start if the two disagree.
- **What reads the console:** `base.rx_at` gives the console a byte waits at, first or second. The shell,
  a program's input, a move's stop key, BOOT.TXT's stop key, the screen's quiet and the Wi-Fi passphrase
  read through it. `load` does not: a kernel sent over the serial line comes on the first console only.
- **Messages.** With the link down the first console says `no console on the header: RP1 cannot be
  reached (PCIe status 0x…; config.txt needs pciex4_reset=0)`; when the clock does not start, `no console
  on the header: RP1's UART clock did not start`. On this bench neither line can be seen, since the
  first console does not transmit: no output on the header means one of them.
- **Checked:** both backends build, `authority.sh` passes, and the QEMU boards boot and run the CI's tests
  as before. None of them is a Pi 5, so the new code itself has not run.

### What it will not show

- RP1's other devices: Ethernet, USB, the other serial ports. This reaches one PL011 and two pins.
- Whether the bench's debug connector can be mended: that is a soldering iron's question.
- Anything in QEMU or CI beyond the build and `authority.sh`: no QEMU model has RP1. As for the rest of
  this file, the first boot is the test.

### Decided (2026-12-08, as proposed)

1. **Two consoles, or only UART2 on a Pi 5.** Proposed: two, so no Pi 5 needs a setting.
2. **The pins: GPIO 4 and 5.** UART0 on GPIO 14 and 15 is the usual header console, and the one a
   Pi 5 user would expect; on the bench it is taken by the Pi 4. Proposed: 4 and 5.
3. **The clock: set from the crystal every boot,** rather than read and kept. Proposed: set, so the
   divisor never depends on what ran before.

## The first boot, and what it did not say

> **Built** (`src/bcm2712_led.cho`), **not yet seen on the board.** The owner took the three decisions at the end on
> 2026-12-08, all three as proposed; "As built" says where the code differs from the design.

### What happened (2026-12-08)

The card held the image of PR 241, `board/config.txt` and the board's own `bcm2712-rpi-5-b.dtb`. With it in, the
Pi 5 did not start its Linux (no network), so the firmware took the card. Then nothing: no byte on the header's
console in several minutes, nor after `about` was typed there; the HDMI screen showed no signal; the green LED stayed
on, which is not one of the firmware's error codes.

The same afternoon, under Linux, the second console's set-up was done by hand through `/dev/mem`, word for word as
`rp1_uart.start` does it: the probe received the text at 115,200 baud. So the clock, the divisor, the pins and the
PL011 are right, and two explanations are left:

1. **RP1 cannot be reached at boot,** despite `pciex4_reset=0`. The kernel says so on the debug connector, which on
   this board does not transmit, and goes on with one console.
2. **The kernel stops before the console:** where the image is put, the exception level, the caches. No Pi 5 has run
   this kernel before.

From outside the board the two look the same. Two smaller facts from the same test: under Linux the UART clock is off
until a UART is opened (`CTRL` `0x40`), and `SEL` reads 1 whether it runs or not, so it says which source is chosen,
not that the clock started; with the clock running `CTRL` read `0x10000840`, bit 28 set.

### The idea: the green LED counts how far the kernel got

The green LED ("ACT") is not behind RP1. It is pin 9 of the chip's own always-on GPIO block, so the kernel can move it
from its first instructions, with the MMU off, before any console.

| what | value | from |
|---|---|---|
| the GPIO block | `gpio@7d517c00`, `brcm,brcmstb-gpio`, so `0x107d517c00`; banks of 15 and 6 pins | the device tree (`gio_aon`) |
| the LED | pin 9 of bank 0, `2712_STAT_LED`; lit when the pin is **low** | `led-act`: `gpios = <&gio_aon 9 GPIO_ACTIVE_LOW>` |
| bank 0's registers | `DATA` at +0x04 (bit *n*: pin *n*'s level), `IODIR` at +0x08 (bit *n* set: pin *n* is an input) | Linux's `gpio-brcmstb.c`: `GIO_DATA`, `GIO_IODIR`, given to `bgpio_init` as the data and "direction in" words |

### The design

1. **A count, blinked once per step.** At each step below the kernel turns the LED off for a second, blinks it *n*
   times (a fifth of a second on, a fifth off), and leaves it off. The last count seen is the last step reached; a
   board that stops between steps shows the count before and then nothing. Counting needs only the timer, which
   works from the first instruction.

   | count | reached |
   |---|---|
   | 1 | the kernel is running and knows it is on a Pi 5 (after `detect`) |
   | 2 | the debug console is set up |
   | 3 | the PCIe link to RP1 is up (if it is down: three **long** blinks, a second each, and the kernel goes on with one console) |
   | 4 | RP1's UART clock is running |
   | 5 | the second console is set up and has been written to |
   | 6 | the shell is waiting for a command |

2. **The LED is put back** after count 6: lit, as the firmware left it, so a running board looks as it does now.
3. **Only on a Pi 5.** On the other boards the calls do nothing: their LEDs are elsewhere, and QEMU has none.
4. **The capability.** The two words (`0x107d517c04..0x107d517c0c`) join `pins`, which already holds the second
   console's set-up words and is where the boot code is; `authority.sh` will show it.
5. **The clock check uses bit 28 of `CTRL`,** as observed running, instead of `SEL`: wait for it as now, and if it
   never comes, say so and go on with one console. Linux's driver has no name for that bit and does not wait for it,
   so this rests on one observation; if it is wrong, count 4 never shows, which is itself an answer.

### As built

- **Where the counts are:** 1 in `kernel_with`, right after the check of the state's layout and before the fault report
  (so a kernel that faults later and is entered again shows a 1 again, then stops); 2 in `uart_init`, after the debug
  console; 3, the long blinks, 4 and 5 in `rp1_uart.start`; 6 just before the shell starts, then the LED lit.
- **Both words are written:** `IODIR` bit 9 cleared (the pin an output) before `DATA`, so nothing rests on the firmware
  having left it so.
- **Count 5 follows a line** on both consoles: `a second console, on the header (GPIO 4 and 5)`.
- **The time it costs** is about fourteen seconds, not six: a second dark and two-fifths of a second per blink, 21
  blinks in all.
- **`uart_init` and `rp1_uart.start` take the processor** now, for the timer; the capabilities do not change otherwise.
- **The clock check** waits for `CTRL` bit 28, at most 100,000 reads, as the design says.
- **Checked:** both backends build, `authority.sh` passes with `pins` one range longer, and QEMU's Pi 3, Pi 4 and virt
  boot as before. None of them is a Pi 5.

### What it will not show

- The firmware's own steps: it shows those with its own codes on the same LED, before the kernel.
- Anything after the shell. This is for a board whose console cannot be seen, not a status light.
- A test in QEMU or CI beyond building: no QEMU board has this LED.

Checked under Linux on 2026-12-08, through `/dev/mem`, 32 bits at a time: pin 9 is an output (`IODIR` bit 9 clear);
Linux lighting the LED reads as `DATA` bit 9 clear and putting it out as set, so it is lit when low; writing bit 9 of
`DATA` directly moved it the same way. The firmware leaves it lit at the hand-over, which is the light seen on the
silent boot.

### Decided (2026-12-08, as proposed)

1. **Every boot, or only when asked** (a line in BOOT.TXT, say). Proposed: every boot on a Pi 5 for now. It costs about
   six seconds, and the board this is for has no other way to say anything.
2. **The steps:** the six above, or fewer. Proposed: the six, so a stop at any step that touches new hardware has a
   count of its own.
3. **Leave it in once the console works,** or take it out. Proposed: keep it, off by default from then on (decision 1
   becomes "only when asked"), since the next Pi 5 change can stop early too.

## The second boot: counts 1 to 4, then nothing

### What the LED said (2026-12-08)

With the count built in, the owner counted 1, 2, 3 and 4 and nothing after. So on the bench's Pi 5 the kernel runs,
knows the board, sets up the debug console, finds the PCIe link to RP1 up (`pciex4_reset=0` works), and starts RP1's
UART clock (`CTRL` bit 28 comes). It then stops before count 5: in the PL011's set-up, or writing the line after it.
The probe received one zero byte, as the pin changed function, and nothing more.

### Why, most likely: UART2's other clock

Linux's device tree gives each RP1 UART two clocks (`rp1.dtsi`, `serial@38000`): `uartclk`, which the kernel starts,
and `apb_pclk`, the clock its registers are read and written with: `pll_sys_pri_ph`, the primary phase output of RP1's
system PLL. Linux sets that PLL to 1 GHz and the phase output to 100 MHz before any driver runs (`assigned-clocks` on
`clocks@18000`), which is why the same writes worked under Linux. What the firmware leaves when it hands over is not
known. If that output is off, the UART's registers do not answer: the access stalls, or the "transmit FIFO full" flag
never clears and `putc` waits for ever. Either one is a stop between counts 4 and 5.

| what | value | from |
|---|---|---|
| the system PLL | `CS` at `0x1f00020000` (bit 31: locked; bits 0-5: reference divider), `PWR` +4 (bits 0-5: power-downs), `FBDIV_INT` +8, `FBDIV_FRAC` +0xc, `PRIM` +0x10 | `clk-rp1.c`: `PLL_SYS_*`, offsets from the clock block at `0x1f00018000` |
| how Linux starts it | if not locked: `PWR` all power-downs (0x3f), `FBDIV_INT` 20, `FBDIV_FRAC` 0, `CS` reference divider 1; then `PWR` only `DSMPD` (bit 2); then wait for the lock | `rp1_pll_core_on`: 50 MHz × 20 = 1 GHz |
| its primary output | `PRIM` bits 16-18 and 12-14 are two post-dividers (1 GHz / 5 / 1 = 200 MHz); bit 4 enables the phase output, bits 0-1 its phase | `rp1_pll_set_rate`, `rp1_pll_ph_on`; `pll_sys_pri_ph` divides by 2 more: 100 MHz |

### The design

1. **Before the PL011 is touched, the bus clock.** If the PLL is not locked, it is started as Linux starts it and
   waited for, at most 100,000 reads; if it does not lock, the first console says so and the board goes on with one.
   If either post-divider is zero, they are set to 5 and 1. Then the phase output is enabled, phase 0. A PLL that is
   already locked is not reset: RP1's own bus may be running from it.
2. **A new count, 5,** once that is done. The second console becomes 6 and the shell 7.
3. **A second console cannot stop the kernel.** `putc` waits a bounded time for the second console's FIFO; if it stays
   full, the second console is dropped (its word set to 0) and the board goes on with the first.
4. **The capability:** `pins` gains the five PLL words, `0x1f00020000..0x1f00020014`.

### As built

- **`bus_clock` in `rp1_uart.cho`,** between counts 4 and 5, as designed; the PLL's five words are in `pins`.
- **`putc` waits at most a million reads** of the second console's flags, then drops it.
- **The count is 1 to 7** now: the table above (section "The first boot") is one short; 5 is the bus clock, 6 the
  second console, 7 the shell. About seventeen seconds in all.
- **Checked:** both backends build, `authority.sh` passes, QEMU's Pi 3, Pi 4 and virt boot as before.

### What it will not show

- What the firmware left, unless the next boot gets to count 7: a dropped second console and a stall look alike from
  the LED, and the PLL's state is not counted. If count 5 comes and 6 does not, that is the next question.

## The third boot: all seven counts, still no text

### What the LED said (2026-12-08)

The owner counted seven groups: the kernel reaches the shell, and the bus clock's step no longer stops it. The header
still sent nothing, not even an answer to `about`. Count 6 comes after a line is written to the second console, and
`putc` now drops a second console whose FIFO stays full, so two cases look the same: UART2 never sends (and was
dropped), or it sends and the bytes do not reach pin 7.

### The design: a report after count 7

Three more groups, each of **one or two** blinks, a second dark before each, then the LED lit:

| group | one blink | two blinks |
|---|---|---|
| A | RP1's system PLL was locked when the kernel came to it | it was not, and the kernel started it |
| B | the second console is still there after the boot | it was dropped: its FIFO stayed full |
| C | GPIO 4's `CTRL` reads function 2 | it reads something else |

A is kept in the word after the second console's (`k[4538]`, the second of the eight numbered words): 1 or 2, 0 before
`bus_clock` has run. B and C are read when the report is blinked. Only on a Pi 5, like the count; it adds about six
seconds.

**As built:** `bcm2712_led.report`, called after count 7; the PLL's word is `base.arrival_at()`, set by
`rp1_uart.bus_clock`. Both backends build, `authority.sh` passes, QEMU's Pi 3, Pi 4 and virt boot as before.

## The fourth boot: the report said 1, 2, 2

### What it means (2026-12-08)

A: the system PLL read as locked. B: the second console was dropped, its FIFO full. C: GPIO 4's `CTRL` did not read
function 2 after the kernel wrote it. One explanation fits all three, and the earlier counts too: **every read from
RP1's window returns all ones.** That is what a PCIe controller gives for a request nobody answers. Then bit 31 (the
lock), bit 28 (the UART clock running) and bit 5 (the FIFO full) all read set, function 2 never reads back, and nothing
the kernel writes arrives. The PCIe status word that said the link was up is the controller's own register, not RP1's.

So the link is up, but the path from the processor's window at `0x1f_0000_0000` to RP1's registers is not open when the
firmware hands over: the controller's outbound window, the root port's memory window and command word, or RP1's own
BAR and command word. Linux sets all of them when it starts. Circle, the other kernel that runs bare on a Pi 5, does
not rely on the firmware either: its `bcmpciehostbridge.cpp` brings the controller up itself, sets the outbound
window, opens the root port (`enable_bridge`) and turns RP1's memory decoding on (`enable_device`) before it touches
RP1 at `0x1F00xxxxxx` (its `bcm2712.h`), and its `config.txt` for the Pi 5 has no `pciex4_reset` line at all.

## Opening the path to RP1

> **Built** (`src/bcm2712_pcie.cho`), **not yet booted on the board.** The owner took the decisions at the end on
> 2026-12-08, as proposed.

### The facts

The controller between the processor and RP1 is the same Broadcom part as the Pi 4's, which `pcie.cho` already sets up
for the VL805; Linux drives both with `pcie-brcmstb.c`. On the Pi 5 it is `pcie@1000120000` (`brcm,bcm2712-pcie`,
`0x9310` bytes of registers, as on the Pi 4).

| what | value | from |
|---|---|---|
| the controller | `0x10_0012_0000` | `bcm2712.dtsi`, `pcie2` |
| its registers that differ from the Pi 4's | the hard-debug word at `0x4304` (Pi 4 `0x4204`), the interrupt block at `0x4400`; the device's reset is another register (`perst_set_7278`) | `pcie_offsets_bcm7712`, `bcm2712_cfg` |
| its registers that are the Pi 4's | status `0x4068`; the outbound window `0x400c` (PCI address, low), `0x4010` (high), `0x4070` (CPU base and limit in MB, low 12 bits each), `0x4080`, `0x4084` (their high bits); config index `0x9000`, data `0x8000` | `pcie_offsets_bcm7712`; `brcm_pcie_set_outbound_win` |
| what Linux maps | CPU `0x1f_0000_0000` is PCI `0`, ~4 GB, 32-bit, not prefetchable | `ranges` of `pcie2` |
| what RP1 is reached at | RP1's `0x40_0000_0000 + 0x4000_0000`, 4 MB, is PCI `0` | `rp1_target` `ranges` in the Pi 5's board file |
| what Circle does | sets the outbound window, then the root port (bus numbers 0/1/1, memory base and limit, command: memory, bus master), then RP1 (its BARs, command: memory, bus master) | `bcmpciehostbridge.cpp`: `pcie_set_outbound_win`, `enable_bridge`, `enable_device` |

The link itself is up when the kernel starts (count 3); bringing it up again from reset needs more than the Pi 4 did
(the PHY's MDIO writes in `brcm_pcie_post_setup_bcm2712`, a reset controller for the "rescal" block, another register
for the device's reset), none of it known to work bare.

### What Linux sets, read on the bench's Pi 5 (2026-12-08)

`lspci` (no root) and the controller's words through `/dev/mem` (reads only):

| what | value under Linux |
|---|---|
| the outbound window 0 | PCI `0x0` (`0x400c`, `0x4010` both 0); CPU base and limit `0x4070` = `0xfff00000`, high words `0x4080` = `0x4084` = `0x1f`: CPU `0x1f_0000_0000` to `0x1f_ffff_ffff` |
| window 1 | PCI `0x4_0000_0000` from CPU `0x1c_0000_0000` (the 64-bit prefetchable range; unused here) |
| misc control `0x4008` | `0x00263480` |
| the root port | command `0x0006` (memory, bus master); buses `0x00010100`; memory window `0x00400000` = PCI `0` to `0x4fffff` |
| RP1 | `1de4:0001`; BAR0 `0x410000` (16 KB), **BAR1 `0x0` (4 MB, the peripherals)**, BAR2 `0x400000` (64 KB, SRAM); command `0x0406` |
| the config index `0x9000` | `0x00100000`: bus 1, device 0 |
| `0x9210` | reads all ones: not the Pi 4's reset word on this chip; not touched |

So the design's numbers stand, with the root port's window to `0x4fffff` as Linux has it (it also covers BAR0 and
BAR2) and RP1's command as Linux writes it.

### The design

0. **First, read what Linux sets** (done, above), on the same board, through `/dev/mem`, reads only: the outbound window's five
   words, the root port's bus numbers, memory window and command, and through the index RP1's identity, BARs and
   command. A helper script, as for the LED. This gives the values to write, and shows which of them the firmware's
   hand-over lacks once the kernel reads them too.
1. **No reset.** The link is up, so the kernel does not take it down: it opens what is behind it.
2. **The outbound window:** CPU `0x1f_0000_0000` to `0x1f_003f_ffff` is PCI `0` (4 MB, all of RP1's peripherals).
3. **The root port** (the controller's own configuration, its first 4 KB): bus 1 behind it, PCI `0` to `0x3fffff` as
   its memory window, memory and bus master on.
4. **RP1** (bus 1, device 0, through the index): read its identity first (Raspberry Pi's vendor number, `0x1de4`; all
   ones means no answer, and the kernel stops here with one console). Then its 4 MB BAR at PCI `0`, and memory and bus
   master on. Which BAR that is, step 0 says.
5. **A new module, `bcm2712_pcie.cho`,** named for the chip, called from `rp1_uart.start` after the link check and
   before RP1 is touched. Its registers join `pins`, like the rest of the set-up: the window's five words, the index
   and data words, the root port's three. `pcie.cho` is left as it is: its registers, its window and its device are
   the Pi 4's.
6. **The LED's report** changes to: A, RP1 answered its identity; B, the path had to be opened (it was closed at the
   hand-over); C, GPIO 4's `CTRL` reads function 2 (as now, so all ones is ruled out). The count gains no step.

### As built

- **`bcm2712_pcie.open`,** called from `rp1_uart.start` right after count 3. It reads RP1's identity first; if it is
  not Raspberry Pi's, the first console says so and the board goes on with one console. If everything already reads
  as Linux leaves it, nothing is written.
- **Its words are in `pins`:** the root port's command, buses and memory window, the window's five words with the
  status word, the index, and RP1's first eight configuration words. `0x9210` is not among them.
- **What it found is kept** in `k[4539]` (`base.path_at()`): 1 open already, 2 opened, 3 RP1 did not answer.
- **The report** after count 7 is now the design's: A, RP1 answered; B, the path was open already; C, GPIO 4 reads
  function 2 (only looked at when RP1 answered).
- **Checked:** both backends build, `authority.sh` passes, QEMU's Pi 3, Pi 4 and virt boot as before.
- **The fifth boot (2026-12-08) reported 2, 2, 2:** RP1 did not answer. The first build asked RP1 for its identity
  before the root port was told that bus 1 is behind it, so the request was never forwarded. Now the window and the
  root port come first, then the identity, then RP1's BARs and command.

- **The sixth boot (2026-12-08) reported 1, 2, 1** and the header printed `a second console, on the header (GPIO 4
  and 5)` and the shell's prompt; `about` typed on the probe answered `cancho-os 0.0.118: a kernel written in cancho
  (Raspberry Pi 5)`. B = 2: the firmware hands over with the path closed, every time. The banner came twice in that
  recording, as if the kernel started twice; why is not known yet.

### What it will not show

- RP1's interrupts (the MSI controller), the Ethernet, USB: only the path for the processor's reads and writes.
- Whether the firmware ever opens the path: decision B of the report shows it once.

### Decided (2026-12-08, as proposed)

1. **Open the path without a reset,** or bring the link up from reset as Linux and Circle do. Proposed: without; a
   reset is the next step only if this fails.
2. **Read Linux's values first** (step 0), at the cost of one more trip through Linux. Proposed: yes; it replaces
   guesses about the BAR and the window with numbers from this board.
3. **A module of its own** (`bcm2712_pcie.cho`) rather than a Pi 5 branch inside `pcie.cho`. Proposed: its own.

## What a first boot needs

- **A cable for the debug connector**: three pins (JST-SH, 1 mm), 3.3 V, 115,200 baud. Raspberry Pi's
  Debug Probe has one. SSH is no use: it is Linux's, and Linux is not running. On the bench's Pi 5 the
  debug connector does not transmit; once the second console is built, the probe's three-wire cable on
  pins 7 (yellow, the probe's input), 9 (black) and 29 (orange, the probe's output) is the console.
- **A microSD card.** This board's boot order is `0xf461`: the SD card first, then NVMe. So with a card
  in, the Pi boots the card, and with it out, the Linux on the NVMe drive, untouched.

## Trying it

You need a microSD card and a cable for the **debug connector** (three pins, between the HDMI ports;
Raspberry Pi's Debug Probe has one). The 40-pin header's pins are not the console here.

1. `./build.sh`.
2. Format the card FAT32 and copy three files to it: `build/kernel8.img`, `board/config.txt`, and
   `bcm2712-rpi-5-b.dtb` from https://github.com/raspberrypi/firmware/tree/master/boot (the kernel does
   not read it; the boot loader may want it there). A Pi 5 needs no `start.elf`: its firmware is in the
   board's own memory.
3. Connect the cable, open the console at 115200 baud, put the card in and power the Pi. The boot
   loader prints first, on the same port. Then: ``cancho-os booted. type `help`.``, and `about` should
   say `(Raspberry Pi 5)`.

A Pi 5 tries the SD card before its other disks by default (`BOOT_ORDER=0xf461`: check yours with
`rpi-eeprom-config`). So what is installed on an NVMe drive is not touched, and boots again when the
card is taken out.
