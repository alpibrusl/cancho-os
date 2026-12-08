# The Pi 5's card

> **Status: built and tried on the bench's Pi 5, 2026-12-08** ([On the board](#on-the-board)). Asked for by the owner as the first step towards both Pis starting on
> Wi-Fi by themselves: without its card the Pi 5 has no `BOOT.TXT` to start from, no `HOSTKEY.BIN` (so a new SSH host
> key every boot, [`pi5-ethernet.md`](pi5-ethernet.md)), and no files. The Pi 4's card driver is
> [`sdcard.md`](sdcard.md); this is what a Pi 5 needs on top of it.

## The facts

From Raspberry Pi's Linux tree (`rpi-6.12.y`): `bcm2712.dtsi`, `bcm2712-rpi-5-b.dts`, `bcm2712-rpi.dtsi`, and the
driver `drivers/mmc/host/sdhci-brcmstb.c`.

- **The card's controller is the BCM2712's own, not RP1's**: `sdio1`, a standard SDHCI controller at `0x1000fff000`
  (0x260 bytes), with a block of Broadcom's own beside it at `0x1000fff400` ("cfg"). `sdcard.cho` already drives
  this kind of controller on a Pi 4 (at `0xfe340000`) and in QEMU's Pi 3.
- **The cfg block** has, among others, `SD_PIN_SEL` at `+0x44` (bits 0 and 1: the pins carry an eMMC or an SD card;
  Linux sets "SD"), and `CTRL` at `+0x0`, whose bits 30 and 31 can fake a card being present.
- **The card's power and its signalling voltage are two pins of the always-on GPIO block**, the one the green LED is
  on (`0x107d517c00`, bank 0): pin 4 switches the card's 3.3 V on (high: on), pin 3 sets the signalling at 1.8 V
  (high) or 3.3 V (low). Pin 5 says whether a card is in (low: yes).
- **The controller's clock** (`clk_emmc2`) is the firmware's; on a Pi 4 the kernel asks the firmware for it (clock 12)
  through the mailbox, which a Pi 5 now answers too ([`screen.md`](screen.md), section 14). The controller's own
  capabilities word (`+0x40`, bits 8 to 15) also names a base clock in MHz.

**Not known**, and why it matters:

- **The state the firmware leaves.** It read `kernel8.img` from this card, so the controller and the card are up when
  the kernel starts. Whether it left the card at 1.8 V (the faster modes Linux uses here, SDR50 and SDR104) is the
  question: a card at 1.8 V does not go back to 3.3 V on a command, only when its power is cut. `sdcard.cho` starts a
  card at 3.3 V.
- **Whether `SD_PIN_SEL` must be written**, or the firmware left it on "SD".

## The design

- **`sdcard.cho` gains the Pi 5**: `k[1] == 5` is the controller at `0x1000fff000`; the rest of its start (reset,
  400 kHz, CMD0, CMD8, ACMD41, CMD2, CMD3, ...) and its reading and writing are the Pi 4's. Its registers join `vio`
  (`0x1000fff000..0x1000fff100`, as the Pi 4's slot is `0xfe340000..0xfe340100`).
- **The card's clock** from the firmware's clock 12, as on a Pi 4; if the firmware does not answer, from the
  capabilities word.
- **At boot on a Pi 5**, where the kernel already has `pins` (as the Ethernet's preparation is): the card's power cut
  (pin 4 low) for 10 ms with the signalling at 3.3 V (pin 3 low), then power on again and 10 ms more; `SD_PIN_SEL`
  set to "SD" if it is not. The card then starts as a new card at 3.3 V whatever the firmware left, which is what
  `sdcard.cho` expects. The cfg word and pins 3 to 5 join `pins`.
- **Nothing above the driver changes**: `disk`, `fat`, `files`, `BOOT.TXT`, `KEYS.TXT`, `HOSTKEY.BIN` are the Pi 4's.
- **The same speed as the Pi 4's driver**: four data lines, one block a command, polled, no DMA, at 3.3 V. No 1.8 V
  modes.

## What it will not do

- Use the faster 1.8 V modes, DMA, or the command queue Linux uses on this controller.
- Be tested in CI: QEMU has no Pi 5. CI proves the other boards unchanged.

## How it is tried

1. **Read first, under Linux on the bench's Pi 5** (read-only, as for the Ethernet): the controller's state, clock,
   power and capabilities words, the cfg words, pins 3 to 5, and `clk_emmc2`'s rate. Those are Linux's values; the
   firmware's are seen by the first boot.
2. Build, QEMU on the three machines and both backends.
3. On the Pi 5, over the header console: `ls` (the card's files), `cat` of a small file, then a `write` and its read
   back, then a restart: `BOOT.TXT` runs, and the SSH host key is the same as before the restart.

## Decided

The owner took both on 2026-12-08.

1. **Cutting the card's power at boot** to bring it back to 3.3 V, rather than first trying it as the firmware left it.
   It costs 20 ms and is what Linux does when it starts; it also means the kernel never depends on what the firmware
   chose.
2. **The file's name**: no new file; the Pi 5 is a third board in `sdcard.cho`, as the controller is the same kind.

## Linux's values on the bench's Pi 5

Read with `/dev/mem` while Linux ran from the card, nothing written:

- The controller at 1.8 V and its fastest mode: Linux's `ios` says SDR104, 200 MHz, signalling 1.80 V; the controller's
  second control word (`+0x3c`) has 1.8 V signalling (bit 19) and the preset values on. So the card is left at 1.8 V,
  and cutting its power at boot is needed, not only tidy.
- The capabilities word (`+0x40`) names a 200 MHz base clock (bits 8..15: `0xc8`).
- `SD_PIN_SEL` is already "SD" (2); cfg `CTRL` is `0x40003c03`.
- The always-on pins as the design said: pin 3 high (1.8 V), pin 4 high (power on), pin 5 low (a card is in); 3 and 4
  are outputs, 5 an input.

## As built

- `sdcard.cho`: `k[1] == 5` is the controller at `0x1000fff000`; its clock is the firmware's clock 12 and, if the
  firmware does not answer, the capabilities word's. `sdcard.power` cuts the card's power for 10 ms at 3.3 V and gives
  it back for 10 ms more, after setting `SD_PIN_SEL` to "SD" if it is not; the kernel calls it at boot on a Pi 5,
  before the MMU is on, where it already has `pins`.
- `disk.cho` looks for a Pi 5's card as for a Pi 3's and a Pi 4's.
- **The memory map** gains the controller's page (`0x1000fff000..0x1001000000`, device memory) on a Pi 5. The first try
  on the board had not mapped it: the boot went quiet after `cancho-os booted`, as the first read of `BOOT.TXT` faulted.
- Bounds: `vio` gains `0x1000fff000..0x1000fff100`, `pins` gains `SD_PIN_SEL` (`0x1000fff444..0x1000fff448`).

## On the board

The bench's Pi 5, at the header console, 2026-12-08:

- `disk`: an SD card of 61,067,264 sectors (29,818 MB); a FAT32 volume at sector 80.
- `ls` gives the card's three files; `cat config.txt` its 736 bytes.
- `copy config.txt PI5TEST.TXT`, then `sum` of both: the same; `disk` counts 12 sectors written.
- `net eth` (for the random generator), `net ssh on`: "new, and kept on the disk as HOSTKEY.BIN". After the power was
  cut and given back: "read from the disk: the same as before the restart", and the same key.

QEMU has no Pi 5; its Pi 3 reads the card as before, on both backends. (QEMU's Pi 4 does not wire a card to `emmc2`,
before this change as after it.)

