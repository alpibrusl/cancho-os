# Wi-Fi on both Pis at boot

> **Status: decided 2026-12-08 (the four decisions of section 5, as recommended). Sections 3.1, 3.3 and 3.4 are built
> and work on the Pi 5 (2026-12-09, section 6). Section 3.2 is built and tried in QEMU, not yet on a board.** Asked for by the owner: "how difficult would it be for both the Pi 4 and
> the Pi 5 to start on Wi-Fi, so that no Ethernet has to be plugged in?" The Pi 5's card ([`pi5-card.md`](pi5-card.md))
> was the first step: a Pi 5 now has a `BOOT.TXT` to start from and files to load the chip's firmware from. This is
> the rest. The Pi 4's Wi-Fi is [`wifi.md`](wifi.md); what is said of it here is read from that file and from `src/`.

## 1. What there is

- **The Pi 4 joins a WPA2 network** with `wifi join <name>` at the console (0.0.93; [`wifi.md`](wifi.md), sections 10
  to 18). The firmware, its NVRAM and its CLM are files of the card (`CYW43455.BIN` and the others).
- **The passphrase is typed at the console and never kept**: [`wifi.md`](wifi.md), decision 3, waiting for
  [`sealed.md`](sealed.md), which is a design nobody has decided. So the Pi 4's Wi-Fi does not come back by itself
  after a restart, and `BOOT.TXT` has no Wi-Fi line ([`wifi.md`](wifi.md), decision 4).
- **The Pi 5 has no Wi-Fi.** `cyw43.cho` refuses any board but the Pi 4 (`if k[1] != 4`).

So two things are missing, one for both boards and one for the Pi 5:

1. A passphrase that is kept, so that `BOOT.TXT` can join.
2. The Pi 5's path to its chip.

## 2. The facts about the Pi 5

Read from the bench's Pi 5 under Linux on 2026-12-08: its device tree (`/proc/device-tree`), `/lib/firmware`, and
`dmesg`.

- **The chip is the Pi 4's**: Linux's driver reads "BCM4345/6" and the firmware says "7.45.265 (28bca26 CY)". It sits
  behind `mmc@1100000`, a `brcm,bcm2712-sdhci` controller at `0x1001100000` (0x260 bytes) with Broadcom's block beside
  it at `0x1001100400` (0x200). That is the card controller's kind (`0x1000fff000` and `+0x400`), which `sdcard.cho`
  now drives, and not the Pi 4's `sdhost` at `0xfe300000`.
- **Four data lines** (`bus-width` 4). `non-removable`: nothing to detect.
- **Its pins are GPIO 30 to 35** of the BCM2712's own pin controller (`brcm,bcm2712d0-pinctrl` at `0x107d504100`):
  30 the clock (no pull), 31 the command and 32 to 35 the data (pulled up), each set to function "sd2".
- **The chip's power is GPIO 28 of the GPIO block at `0x107d508500`** (`wl-on-reg`: a fixed 3.3 V regulator, enabled
  high). Linux waits **150 ms** after setting it (`startup-delay-us` 150000). On a Pi 4 the same line is behind the
  firmware's expander (line 129, by the mailbox).
- **The firmware files** Linux loads are named for the board (`brcmfmac43455-sdio.raspberrypi,5-model-b.bin`,
  `.clm_blob`, `.txt`), but they are links to the files a Pi 4 uses. The settings file (NVRAM) and the regulatory table
  (CLM) are byte for byte the Pi 4's (the same SHA-256 as `board/firmware.sh` names). The firmware is Cypress's
  "standard" build, where this kernel loads the "minimal" one ([`wifi.md`](wifi.md), decision 1). So one card's
  `CYW43455.BIN`, `.TXT` and `.CLM` serve both boards.

**Read under Linux on 2026-12-08** with `/dev/mem`, nothing written, while Linux used the chip:

- **The controller.**
  - Its capabilities word (`+0x40`, `0x15eac832`) names a 200 MHz base clock, as the card's does.
  - Linux runs it at 50 MHz (divider 2 in `+0x2c`, `0x00030207`), four lines, 1.8 V signalling, DDR50 (`+0x3c`,
    `0x800c0000`).
  - cfg `CTRL` is `0x80003c03`: bit 31 tells the controller a card is always there, since `non-removable`.
  - `SD_PIN_SEL` is "SD" (2).
- **WL_ON.** The GPIO block's bank 0 has pin 28 high (DATA `0xbc500002`) and an output (IODIR `0xcfffffff`: pins 28 and
  29 are outputs).
- **The pin controller's first seven words** are `0x00006677 0x00000011 0x11004444 0x00001111 0x15555699 0x28588665
  0x0aaaa5aa`.
- **What they mean**, from Raspberry Pi's `drivers/pinctrl/bcm/pinctrl-bcm2712.c` (`rpi-6.12.y`, the D0 table
  `bcm2712_d0_gpio_pin_regs`):
  - A pin's function is 4 bits and its pull 2 bits. The pull is 0 none, 1 down, 2 up.
  - GPIO 28 to 31's functions are bits 16 to 31 of `+0x08`, and GPIO 32 to 35's are bits 0 to 15 of `+0x0c`.
  - GPIO 28 to 32's pulls are bits 20 to 29 of `+0x14`, and GPIO 33 to 35's are bits 0 to 5 of `+0x18`.
  - "sd2" is the first function of GPIO 30 to 35 (`PIN(30, sd2, gpclk0, ...)`), so its field value is 1.
- **The board agrees with the driver**: GPIO 30 to 35 read function 1, GPIO 28 reads 0 (a plain GPIO), GPIO 30 is not
  pulled, and GPIO 31 to 35 are pulled up. The kernel writes exactly these values.
- **Reading the eighth word (`0x107d50411c`) hung the board**, which Linux then restarted, although the device tree
  gives the block 0x20 bytes. Linux's driver uses `+0x00` to `+0x18` only. The kernel's bound for this block is the
  four words it writes (`+0x08`, `+0x0c`, `+0x14`, `+0x18`) and nothing else.

**Still not known**: whether the firmware leaves any of this set when cancho-os starts (seen on the first boot).

## 3. The design

### 3.1 The Pi 5's path to its chip

- **`sdhost.cho` gains the Pi 5**, as `sdcard.cho` did: `k[1] == 5` is the controller at `0x1001100000`. Its commands,
  its waits and its one-block transfers are the Pi 4's, since both are SDHCI. What differs is in two small functions:
  - where the controller is;
  - how its pins are taken: on a Pi 5, GPIO 30 to 35 are given function "sd2" with the pulls Linux sets.
- **WL_ON**: GPIO 28 is set as an output and driven high, then the kernel waits 150 ms. It is low for 10 ms first, so
  the chip starts from its reset as on a Pi 4.
- **`cyw43.cho` takes the Pi 5** in its one board check. Everything above the controller is the Pi 4's:
  - the bring-up and the firmware load;
  - the framing and the join;
  - the link as a network card (`cyw43_link`).
- **The chip's files are the Pi 4's** (section 2): `board/firmware.sh pi5` fetches the same four.
- **Bounds**: `wl` gains the controller (`0x1001100000..0x1001100100`), its cfg words, the pin controller's four words
  above (`0x107d504108..0x107d504110`, `0x107d504114..0x107d50411c`) and GPIO 28's data and direction words
  (`0x107d508504..0x107d50850c`). The memory map gains the controller's page on a Pi 5.

### 3.2 A passphrase that is kept (both boards)

- **`wifi keep <name>`** at the console is `wifi join <name>`, and once the join works, what the chip was given is
  written to the card as `WIFI.BIN`. A join that fails keeps nothing, so a passphrase mistyped is never kept.
- **What `WIFI.BIN` holds**: one byte for the name's length, the name, one byte for the passphrase's length, and the
  passphrase. It is made once: with a `WIFI.BIN` there already, `wifi keep` joins and says nothing was kept.
- **`WIFI.BIN` is a secret file, as `HOSTKEY.BIN` is**:
  - `files.secret` refuses it to every reader, `copy`, `put`, `OLD` and every key, owners included;
  - only the kernel reads it, to hand it to the chip;
  - a line of the record says it was kept, never what it holds.
- **`BOOT.TXT` gains one line, `net wifi join <name>`**: with a `WIFI.BIN` kept for that name, it joins with no one
  at the console, then asks for an address. Without one, the line says so before the chip is started, and the board
  goes on without Wi-Fi.
- **The passphrase itself is kept**, decision 1 (section 5).

What this does not change: a card taken out of the board is read by any machine. That is `HOSTKEY.BIN`'s state today,
and [`sealed.md`](sealed.md) is what would change it for both.

### 3.3 The chip's address on a Pi 5

- **A Pi 4's chip has its own address**: the firmware answers one with the board maker's prefix, and the settings
  file's (`b8:27:eb:...`) is never used ([`wifi.md`](wifi.md), section 12).
- **A Pi 5's chip has none.** On the first join it answered the settings file's address, which is the same for every
  board that loads that file. Two boards on one network would then share an address.
- **So on a Pi 5 the kernel gives the chip the board's address**, before the radio is turned on: `cur_etheraddr`, the
  setting Linux's driver writes. The address is the Ethernet's (the firmware's, which `rp1_gem` already asks for) plus
  one, as the board's own Linux gives `wlan0`. `wifi` asks the firmware for it itself, so `net eth` is not needed
  first. The setting is the first one sent, before the country, as in Linux's driver.
- If the firmware gives no address, nothing is set and the chip keeps the settings file's.

### 3.4 A join is told where to look

- **What was seen on the board (2026-12-09).** The first join, by name alone, worked. Every later one, with the
  settings file's address or with the board's, ended in event 0 with status 3: the firmware found no network of that
  name, while a scan a moment earlier showed it at -53 dBm. One try ended in status 1. The firmware's own search during
  a join misses the network often.
- **Linux's driver does not join by name alone.** It scans first, then sends the join with the access point and its
  channel: after the 36 bytes of the name come 16 more, the access point's six bytes, a count of zero, one channel, the
  channel, and two of padding (`cyw43_join.assoc_params`).
- **So `wifi join` scans first.** Only the networks with that name are shown. The strongest is the one the join is
  told, with the channel as the scan gave it. If the network is not seen, the join is still asked by name alone, as
  before.
- **Events 1, 3 and 7 are shown too**: joined, authenticated, associated. A join that fails then shows the step it
  stopped at, with that event's status and reason.

## 4. What it will not do

- An access point, WPA3, more than one network, or roaming.
- Bluetooth (the same chip; another controller).
- A Wi-Fi network named or a passphrase in any file of this repository or any image: they come from the console, once
  per card.
- Be tested in CI: QEMU has no chip. CI shows that the Pi 4's path and the refusals are unchanged.

## 5. Decided

The owner took all four as recommended on 2026-12-08.

1. **What is kept**:
   - **The passphrase itself (recommended).** It is the least code: the chip derives the key, as it does today.
   - **Or the 32-byte key derived from it** (PBKDF2-HMAC-SHA1, 4,096 rounds over the network's name). It is the same
     to anyone who reads the card, since that key joins the network as well as the passphrase does. It keeps only the
     words of a passphrase that may be used elsewhere. It needs SHA-1 and PBKDF2 in the kernel, which it does not
     have.
2. **Keeping it before [`sealed.md`](sealed.md) is decided** (recommended: yes). It reverses [`wifi.md`](wifi.md)'s
   decision 3, "never kept". `HOSTKEY.BIN` is already a plain secret of the card, and it is the price of a board that
   comes back on its own.
3. **The order**:
   - **First the Pi 5 joining from its console (recommended).** This is the new driver work, and it shows the chip and
     the pins.
   - **Then `wifi keep` and `BOOT.TXT`**, for both boards at once.
4. **No new file for the Pi 5's controller** (recommended): `sdhost.cho` gains it, as `sdcard.cho` gained the card.
   The other choice is a `bcm2712_sdio.cho`, named for the chip, if the two controllers turn out to need different
   code.

## 6. How it is tried

1. **Read under Linux on the Pi 5**, nothing written: the controller, its cfg words, the pin words for GPIO 28 to 35,
   and GPIO 28's state (`pi5_wifi.py`, a test helper, not committed).
2. Build, then QEMU on the three machines and both backends.
3. **On the Pi 5**, from the header console:
   - `wifi join <name>`, with the passphrase typed: "wifi: firmware running", then joined, then an address by
     `net dhcp`;
   - SSH in over Wi-Fi with the Ethernet cable out.

   Seen on the Pi 5, 2026-12-09, with sections 3.3 and 3.4: the scan found the network's access point on channel 11
   at -51 dBm. The join took under a second, with events 3, 7, 16 and then 46 status 6 (keys in place). `net dhcp`
   got an address on the home network, lent for 43,200 s. Then, from the Mac over Wi-Fi: ping 5 of 5, 8 to 19 ms;
   `ssh cancho@<address> uptime` and `net` answered. The Ethernet's cable was still in, but the Wi-Fi was the card.
   The 5 GHz network (channel 116, DFS) was not tried.
4. **On both boards**: `wifi keep`, a `BOOT.TXT` line, a restart, and SSH in with no cable and no one at the console.
