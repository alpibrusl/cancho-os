# The Pi 5's Ethernet, and SSH over it

> **Status: decided 2026-12-08 as proposed (section "Decided"); built, and it works on the bench's Pi 5 (2026-12-08).** Asked for by the owner after the Pi 5 reached the shell on the header
> console ([`pi5.md`](pi5.md)). The aim is the Pi 4's session on the Pi 5: `net eth`, `net dhcp`, `net ssh on`, and
> `ssh` from another machine. Everything above the card (`inet`, DHCP, DNS, TCP, SSH) is the code the Pi 4 and QEMU
> already run; this document is about the card and the path to it.

## The facts

From Raspberry Pi's Linux tree (`rpi-6.12.y`): `rp1.dtsi`, `bcm2712.dtsi`, `bcm2712-rpi.dtsi`,
`bcm2712-rpi-5-b.dts`, and the drivers `macb_main.c`/`macb.h`, `clk-rp1.c`, `pinctrl-rp1.c`, `pcie-brcmstb.c`.
The driver will be written from OpenBSD's `if_cad.c` (ISC), the reference [`drivers.md`](drivers.md) chose; the
others give the addresses and the values. Nothing is copied.

- **The card is a Cadence GEM inside RP1**, at RP1's `0x100000`, which the path opened in `pi5.md` puts at
  `0x1f00100000` (16 KB). Linux treats it as a plain GEM with gigabit, 16-beat DMA bursts, and one thing of
  RP1's own: the transmit clock changes with the speed by itself (`MACB_CAPS_CLK_HW_CHG`), so the driver does not.
- **The transceiver** is at MDIO address 1, wired RGMII with both delays in the transceiver (`rgmii-id`). Its
  reset line is RP1's GPIO 32, low to reset, held 5 ms. Which chip it is, its ID registers will say.
- **GPIO 32** is pin 4 of RP1's second bank: its CTRL word at `0x1f000d4024` (function 5 is "software"),
  its output and output-enable at `0x1f000e4000`/`+4` (with set and clear aliases at `+0x2000`/`+0x3000`),
  its pad at `0x1f000f4014`.
- **Two clocks.** `clk_eth`, 125 MHz, from `pll_sys_sec` (the system PLL's 1 GHz divided by 8: `PLL_SYS_SEC` at
  `0x1f00020014`, divider in bits 8 to 12, held in reset by bit 16 while it changes); its control at `0x1f00018064` (enable bit 11, source in bits 5 to 9),
  divider `+4`, select `+0xc`. `clk_eth_tsu`, 50 MHz from the crystal, at `0x1f00018134`. The bus clock the card
  is read through is `clk_sys`, which the kernel already starts for the header console.
- **The card writes into the Pi's RAM through PCIe, the other way from the path `pi5.md` opened.** RP1 sees
  the Pi's RAM at PCI address `0x10_0000_0000` plus the RAM address (`dma-ranges`), so every address the card is
  given is above 4 GB, and its descriptors must be the 64-bit kind (`DMACFG` bit 30). On the Pi's side Linux
  opens an *inbound* window for it: `RC_BAR2_CONFIG_LO/HI` (`0x1000124034`/`38`, with a size code in the low
  bits) and, on this chip, `UBUS_BAR2_CONFIG_REMAP` (`0x10001240b4`/`b8`), plus a memory size in `MISC_CTRL`'s
  top bits. Whether the firmware leaves this window open is not known: it left the outbound one shut.
- **The board's address** is the firmware's to say, as on a Pi 4 (mailbox tag `0x10003`). The Pi 5's mailbox is
  at `0x107c013880`.
- **The generator SSH needs is the Pi 4's RNG200**, at `0x107d208000` on this chip (`bcm2712-rpi.dtsi`). The Pi 4
  driver (`rng_on`) is the one; only the address differs.

## What Linux sets, read on the bench's Pi 5 (2026-12-08)

Read-only, through `/dev/mem`, with Linux up and its Ethernet in use (the cable goes to the Pi 4). These are the
values the driver writes where the firmware has not.

- **The inbound windows are three, and the one the card needs is the second**: `RC_BAR2` `0x00000015`/`0x10` (PCI
  `0x10_0000_0000`, size code `0x15`), remapped by `UBUS_BAR2` `0x00000001`/`0` (to RAM address 0, bit 0 turning the
  remap on). The first is PCI 0 to `0x1f_0000_0000` (code 7, `UBUS_BAR1` `0x1`/`0x1f`), the third the MSI page
  (`0xff_ffff_f000` to `0x10_0013_0000`), which a polled driver does not need. `MISC_CTRL` reads `0x00263480`, as
  before the path was opened, so its memory size field is not what this needs.
- **The card**: ID `0x00070109`. `NCFGR` `0x0156044a`: full duplex, gigabit, FCS removed, MDC divided by 96 (from
  200 MHz, about 2 MHz), a 128-bit bus (bits 21 and 22, the card's own), receive checksum on; no offset before the
  frame. `DMACFG` `0x70180f10`: 16-beat bursts, the largest packet memories, transmit checksum on, 1,536-byte
  receive buffers, 64-bit addresses, and the extended descriptors Linux's timestamps need (bits 28, 29).
  `TBQPH`/`RBQPH` both `0x10`: the rings are seen at PCI `0x10_…`, which says the window above is the one in use.
- **Clocks**: `clk_eth` control `0x10000800` (on, bit 11; running, bit 28; source 0, `pll_sys_sec`), divider 1,
  select 1; `clk_eth_tsu` the same, from the crystal. (`PLL_SYS_SEC` was read at a wrong address and is not known;
  Linux asks it for 125 MHz.)
- **GPIO 32**: CTRL `0x85` (function 5), output high and enabled (bank 1's `OUT`/`OE` both `0x11`): out of reset.
  Its pad `0x56`.
- **RNG200**: control `0x7fff`, running, as the Pi 4's `rng_on` leaves its own.

What the driver does differently from Linux: no checksum offload and no extended descriptors (four-word ones,
16 bytes), and two bytes before each frame, as on the Pi 4.

## The design

- **A new file, `src/rp1_gem.cho`**, named for the chip and where it sits: `gem_start`, `gem_send`, `gem_recv`,
  `gem_link`, `gem_phy_read`/`write`. About 250 lines, the size of `genet_*`. `network.cho` stays under 2,000
  lines and only gains the three places that choose the card: `card_send`/`card_recv` and `net_eth` take
  `k[1] == 5` to `rp1_gem`, as `k[1] == 4` goes to GENET.
- **`net eth` on a Pi 5**, in order:
  1. the inbound window: read; if it is not Linux's, written with Linux's values (`bcm2712_pcie.inbound`,
     beside `open`). A card that writes through a closed window writes nowhere and says nothing, so this is
     checked, not assumed;
  2. `pll_sys_sec` and the two clocks, each only if it is not already running;
  3. the transceiver reset: GPIO 32 low 5 ms, then high, then 5 ms more;
  4. the card: stopped, statistics cleared, interrupts all masked, the board's address set, every frame
     taken (as on the Pi 4), the FCS removed, two bytes before each frame so the IP header is aligned;
     `DMACFG` 64-bit, 2 KB receive buffers, 16-beat bursts;
  5. the rings, in `dma` where GENET's are on a Pi 4: sixteen 2 KB receive buffers at `0x810000`, eight
     transmit at `0x818000`, and their descriptors (16 bytes each) at `0x81e000`, which nothing uses. The card
     is given each address plus `0x10_0000_0000`: that offset is `k[14]`'s place, as `0x40000000` is QEMU's;
  6. the card's other queues pointed at one empty descriptor each, so they never run (as `if_cad.c` does);
  7. the transceiver over the card's `MAN` register: negotiation restarted, then up to five seconds for the
     cable, and the speed and duplex the two ends agreed written into `NCFGR`.
  It prints what the Pi 4 prints: `GEM, transceiver <id>`, then `cable in, 1000 Mb/s`.
- **Polled, like everything here.** No interrupt is unmasked.
- **No new capability.** The card's 16 KB join `vio` ("the network card's registers, whichever the board has");
  GPIO 32's words, the two clocks, `PLL_SYS_SEC` and the inbound window join `pins`, where RP1's clocks, pins
  and the outbound window already are; the RNG200's address joins `rng`; the Pi 5's mailbox joins `fw`.
  `docs/authority.txt` changes by those ranges and nothing else.
- **`dma` is already uncached on every board** ([`genet.md`](genet.md)), so what the card writes is what the
  kernel reads. Through PCIe that still holds: the kernel reads the descriptor's "done" bit before the frame,
  and the card writes the frame before the bit.
- **SSH needs nothing new** past the card and the generator: `net ssh on` draws the host key from the pool, as on
  a Pi 4.

## As built

- **`src/rp1_gem.cho`** (286 lines): `prepare`, `start`, `link`, `send`, `recv`, `phy_read`. `network.cho` gains
  `gem_eth` (what `net eth` does on a Pi 5) and the `k[1] == 5` branches in `card_send`/`card_recv`; `rng_on` takes
  the Pi 5's RNG200 address.
- **One change from the design: the window, the clocks and the transceiver's reset are done at boot**, right after the
  header console, not by `net eth`. `net eth` is not given `pins`, and threading it through the shell's commands
  for this would widen every one of them. `rp1_gem.prepare` runs only when the path to RP1 is open, and
  `k[base.inbound_at()]` (k[4540]) says whether the window was shut: `net eth` prints so when it was.
- **No other queues are set up**: this card has one (`DCFG6`'s queue bits read 0 under Linux), so the design's step 6
  is not needed.
- **A send descriptor is read back after it is written**, before the card is told to look: the kernel has no barrier
  instruction, and a read of the same word cannot return before the write has reached RAM.
- **The made-up address**, when neither the firmware nor the card has one, is `02:63:61:6e:63:05`, one past the Pi 4's,
  so the two boards can share a cable.
- `docs/authority.txt` changed by the four widened bounds (`vio`, `pins`, `rng`, `fw`) and nothing else.
- QEMU on `raspi3b`, `raspi4b` and `virt` boots to the shell on both backends.

## Tried on the bench's Pi 5 (2026-12-08)

The Pi 5's cable straight to the Mac's Ethernet port (the Mac given `10.42.0.2` by hand; nobody on that cable hands
out addresses), the header console on the probe as before.

- `net eth` printed "the window into RAM was shut; opened at boot", then `GEM, transceiver 600d84a2` and
  `cable in, 1000 Mb/s`: the firmware leaves the inbound window shut, as it leaves the outbound one, so opening it
  was needed. The transceiver's ID is Broadcom's BCM54213PE, the Pi 4's.
- `net address 10.42.0.1`, then from the Mac: `ping` 14 of 14 answered, 2 to 17 ms (polled: the shell looks at the
  card between keys, as on the Pi 4).
- `net ssh on`, then from the Mac `ssh` with the key built into the image ran `about` ("cancho-os 0.0.118 ...
  (Raspberry Pi 5)") and `echo hola`, 0.22 s for the whole connection.
- The first `net eth` said connections begin at the counter's value; after `net address` the line said the RNG200.
  The generator was started in `net eth` and its pool was still empty when the line was printed (the line asks for
  words in the pool, not a generator); by the next line it had them.

## What it will not do

- **Keep the host key across boots.** The Pi 5's card reader is not driven yet, so there is no `HOSTKEY.BIN`:
  each boot has a new host key, and `ssh` will warn that it changed. The card is the next step after this one.
- **Be tested in CI.** QEMU has no RP1. CI proves the other boards are unchanged on both backends; the Pi 5
  proves the driver, on the bench.
- **Use the card's interrupts, its checksum offload, jumbo frames, or its timestamp unit.**

## How it is tried

1. Build, QEMU on the three machines and both backends, then the card.
2. **The cable.** On the bench the Pi 5's port goes to the Pi 4, and under Linux the Pi 5 is the one that hands out
   addresses there (`10.42.0.1`). Under cancho-os nobody on that cable answers DHCP, and the Mac cannot reach
   that cable at all. `net address` would give the Pi 5 an address there, but only the Pi 4 could talk to it.
   So for the first try the cable goes to the router (the Pi 4 is off the network meanwhile), and goes back after.
3. On the Pi 5, over the header console: `net eth`, `net dhcp`, `net ssh on`; from the Mac, `ssh` to the
   address DHCP gave. Its own lines say how far it got; the LED count is not needed for this.

## Decided (2026-12-08, as proposed)

The owner took all four as they stand.

1. **The file's name, `rp1_gem.cho`** (the chip it is inside, and what it is), against `cadence_gem.cho` (only what it
   is, if the same card turns up on another board).
2. **A new host key each boot** until the card reader is driven: accepted for this step, or the card first?
3. **The LED count stays on every boot** for now (about 23 s). It could be skipped once the header console is
   up (counts 6, 7 and the report), which keeps it for the boot that fails before the console and saves about
   half; or kept as it is until the count is made something asked for.
4. **The cable to the router for the test**, which takes the Pi 4 off its network (and the robot session's way to
   it) while the Pi 5 is tried.
