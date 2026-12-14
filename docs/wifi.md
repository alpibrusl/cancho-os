# Wi-Fi on the Pi 4: the design, and the work cut into steps

> **Status: built, and run on one Pi 4 (2026-12-04, 0.0.93): the chip's firmware is started, the board joins a
> WPA2 network with `wifi join <name>` at the console, takes an address and gives its shell over SSH; it joined
> again after a restart and held an hour of traffic (sections 10 to 18). 0.0.94 changes which frames are read as
> events (section 19) and 0.0.95 names things for the chip and the board (section 20); neither has been on the
> board. Nothing but the board runs any of this: CI's QEMU has no Pi 4 with the chip, and checks the pure modules
> and the refusals.** Sections 1 to 9 are the design, written
> before the code, with what building changed marked where it changed. Every fact there says where it came from:
> **read** (a source file or a file of this repository, opened in the session that wrote this), **inferred**
> (reasoned from what was read, not stated by a source), or **unverified**. The research and the map of this
> repository behind the design were made by two model sessions and then read by a third.

## 1. What it is for

The Pi 4 reaches the network today through its Ethernet card ([`genet.md`](genet.md)), on a cable to the
Pi 5. Wi-Fi lets the board, and the arm on it, stand where there is no cable. Done means: after
`net wifi join <name>`, `net dhcp` gets an address from the home network and SSH works over it.

Only the station side, only WPA2 with a passphrase, only the Pi 4. No access point, no WPA3, no
Bluetooth, no power saving. The Pi 5 carries the same chip on another controller and other pins
(section 9); it is not part of this.

## 2. The hardware (read, unless marked)

| | |
|---|---|
| chip | CYW43455, a "FullMAC" chip: the 802.11 work is done by firmware inside it. It says `0x4345`, revision 6, when asked |
| how it is reached | SDIO, on the older of the Pi 4's two SD controllers (the Arasan one), registers at `0xfe300000`. The SD card is on the other one (`0xfe340000`, [`sdcard.md`](sdcard.md)) |
| pins | GPIO 34 to 39 on function ALT3; pull-ups on 35 to 39, none on 34 |
| power | the line `WL_ON` is not a GPIO of the processor: it is line 1 of the firmware's expander, reached through the mailbox as "GPIO 129" (tags `0x00030041` to read, `0x00038041` to set). **Seen on the board** (section 10): the firmware leaves it on when it starts the kernel. The kernel turns it off and on before it starts the chip (section 22) |
| interrupt | in-band, on the same interrupt line as the SD card's controller. Not used: this kernel polls |
| what the chip needs loaded | a firmware image (about 550 to 620 KB), a text file of radio settings ("NVRAM", 2 KB) and a regulatory table ("CLM", 2.7 KB) |

The firmware image is closed. Its licence (`LICENCE.cypress` in linux-firmware) allows distributing it
unchanged in object form for use with the chip, and forbids changing it. Linux distributions ship it as
a separate, unmodified file (Debian's `non-free-firmware`, Fedora's `brcmfmac-firmware`); Circle, a
bare-metal project, does not commit it and fetches it at a pinned commit.

## 3. What this repository already has, and what is missing (read)

**Used as it is.** The network above the card: `inet.cho` takes and gives Ethernet frames, which is what
the chip's firmware gives and takes. The polling loop (`net_pump`, `net_poll`), DHCP, DNS, SSH and TLS.
Reading a whole file from the card's top directory (`files.get`, long names). The heap for a 600 KB
buffer. `fw_clock` for the controller's base clock (clock id 1). `base.now_us` for timed waits.

**Must be extended.**

* `pins` is GPFSEL1 only. Wi-Fi needs GPFSEL3 (`0xfe20000c`) and the pull registers.
* `fw_ask` carries one argument word and asks four tags, none of which sets anything. `WL_ON` needs a
  two-word value and, to switch the chip, a tag that sets. CLAUDE.md: "a new tag is a decision".
* The network assumes one card, chosen by board (`k[1] == 4` means the Ethernet card). Wi-Fi is a second
  card on the same board: `card_send`, `card_recv`, the link kind `k[10]`, the address `k[19]`.
* The RNG is started inside `net eth`. A board that only joins Wi-Fi must start it too (SSH refuses
  without it).
* `boot.cho`'s list of lines allowed in BOOT.TXT has no Wi-Fi line.

**Missing entirely.** Everything about SDIO (`sdcard.cho` has none of its commands and its state is the
disk's). The chip's bring-up. The framing between the host and the firmware. A place for a passphrase:
`docs/sealed.md` is referred to by three files and does not exist.

**No room.** `src/kernel.cho` is 1,997 lines, `ksys.cho` 1,984, `network.cho` 1,843. Wi-Fi is new
modules, and its command is a function of its own module, called from `network.net_command`.

## 4. The design

### 4.1 The parts

| module | holds | what it does | tested |
|---|---|---|---|
| `sdio.cho` | nothing (pure) | the arguments of CMD52 and CMD53, what an R5 answer means, the registers of function 0 | on the host |
| `cyw43_plane.cho` | nothing (pure) | the chip's inner bus: which window an address is in, the clock register's bits, the steps that halt and start a core, the size of the chip's memory from its bank registers, the NVRAM text packed and its length word | on the host |
| `cyw43_frame.cho` | nothing (pure) | the frames to and from the firmware: the 12-byte SDPCM header and its credit rule, the 16-byte command header, a named variable, the 4-byte data header, an event taken apart, the regulatory table cut into pieces, the scan request and one scan result | on the host |
| `cyw43_join.cho` | nothing (pure) | the list of commands that joins a WPA2 network, and what a sequence of events means: joined, wrong passphrase, no such network, lost | on the host |
| `sdhost.cho` | the new capability `wl` | the Arasan controller: reset, clock, one command, bytes in and out without DMA; every wait a bounded count | on the board only |
| `cyw43.cho` | `wl`, `pins`, `fw`, the heap | the order of everything: power, SDIO start, chip start, firmware in, commands, frames; `net wifi ...` | on the board only |

The split is the one `xhci_trb.cho` / `xhci_ring.cho` / `xhci.cho` already use: what can be wrong
without a board is in modules that hold nothing, with tests whose vectors come from another
implementation. The modules that hold a capability are kept to the order of calls.

`sdcard.cho` is **not** changed. It works on the real board and the disk depends on it; the two
controllers share about a hundred lines of pattern, and a shared core can be cut out later when both are
known to work. **Inferred**, and the main unknown of the hardware half: the reference drivers use DMA
on this controller and put a short pause after every register write. This kernel's SD driver uses
neither and has only met this controller's model in QEMU.

### 4.2 Authority

One new capability, `wl`, cut in `main`: the controller's registers (`0xfe300000..0xfe300100`), the function
word of GPIO 30 to 39 and the pull word of GPIO 32 to 47. *(Changed when it was built, 0.0.88: this said `pins`
would grow. `pins` is the console's and is lent to `uart_init` alone; the chip's pins are lent with the chip's
controller, to the one module that uses both, and the console's start is lent nothing new.)* `fw` does not grow, but what is asked through it does (Decision 2).
`docs/authority.txt` changes with them, and `./authority.sh` is the check.

*(Changed at step 22: `wl` is lent along the whole path of the network, as `bus` (the other link's port) already
was: to every function that may send or take a frame, the programs' own calls among them. No program is lent
it; the kernel's authority, which is the record, has not changed by a line.)*

### 4.3 The firmware files

Three files in the card's top directory, read with `files.get` into a heap buffer when Wi-Fi is first
asked for, never built into the kernel image and never committed here. A script (`board/firmware.sh`)
fetches them from RPi-Distro's `firmware-nonfree` at a pinned commit, checks each against a SHA-256
written in the script, and puts the licence text beside them. The kernel checks nothing about their
contents except their sizes: the chip either starts or does not.

Which firmware image is Decision 1, because it decides how much the kernel must do:

* The **"minimal"** build (7.45.241) names `idsup` among its features: the firmware does the WPA2
  key exchange itself. The kernel hands it the passphrase and waits for an event. No cryptography here.
* The **"standard"** build (7.45.265 and later, the default on Raspberry Pi OS) does not name it.
  **Unverified** whether it still does the exchange; if not, the kernel needs PBKDF2, HMAC-SHA1, the
  WPA2 key derivation and AES key unwrap, none of which cancho's std has (it has no SHA-1 outside the
  compiler and no AES decryption). About 600 to 900 lines more, and a second place for a secret to leak.

The design takes the minimal build and asks the firmware at start whether it will do the exchange
(reading the variable `sup_wpa`); if it says no, joining a protected network is refused with that
reason. Circle makes the same choice of build.

### 4.4 The link to the network

Wi-Fi is a third kind of link (`k[10] == 3`), not a variant of "the card": `link_send` and `link_recv`
get a third arm, and what is under them stays as it is. Frames from the firmware that are events (its own
ethertype `0x886c`) are taken out in `cyw43.cho` before the network sees anything. One link at a time, as
today: `net wifi join` while the Ethernet link is up is refused, and the other way round.

*(Changed when it was built, 0.0.91, section 16. Wi-Fi is not a third kind of link: it is a second card under the
link there was (`k[10] == 2`), told apart by where the card's registers are (`k[15]`, which for the chip is its
controller's place). The network module asks "is the link a card?" in about twenty places, for the 14 bytes in front of
a frame, for ARP, for DHCP; a third kind would have changed all of them, and a second card changes the two functions
under them, `card_send` and `card_recv`. The events are taken out in `cyw43_link.cho`, not `cyw43.cho`, which the
network module cannot import (it imports the network module). The command is `wifi join`, not `net wifi join`. And
a join is not refused while the Ethernet link is up: it takes the link over, and `net eth` takes it back.)*

### 4.5 Waiting

No interrupts. `net_poll` already runs whenever the kernel waits for a key; it asks the chip for one
frame header, and a length of zero means nothing is waiting. Every loop in the bring-up is a count with
a failure that names the step (`wifi: the chip did not answer CMD5`, `wifi: no HT clock after 1 s`):
on a board with no debugger the message is the only instrument.

### 4.6 The passphrase

Decision 3. This repository's rule (CLAUDE.md, [`tls.md`](tls.md)): a secret reaches the kernel as
input, never as a word of a line (lines are recorded) and never as a file, "until docs/sealed.md is
decided" (a version of every file is kept in `OLD`). The proposal follows it: the passphrase is typed at
the console after `net wifi join <name>`, with no echo, each byte written over once handed to the chip,
never shown and never kept. The cost: Wi-Fi does not come back by itself after a restart; somebody types
the passphrase again. Keeping it (a file treated as `HOSTKEY.BIN` is, or the 32-byte key the chip derives
from it) is what the sealed-file design is for, and is not decided here.

## 5. Decisions (the owner's)

1. **The firmware build and how it reaches the card**: the minimal build, fetched by a script at a pinned
   commit, not committed (section 4.3). The other choice is the standard build and a key exchange
   written here.
2. **The mailbox**: allow tag `0x00030041` (read the state of an expander line) and, only if the board
   shows it is needed, `0x00038041` (set it), each for line 129 alone.
3. **The passphrase**: typed at the console, not kept (section 4.6). Keeping it waits for the sealed-file
   design, which three documents refer to and nobody has written.
4. **BOOT.TXT**: no Wi-Fi line while the passphrase is not kept; one line, `net wifi join <name>`, once
   it is.
5. **Who runs the board steps**: each board step below needs the Pi 4, the Pi 5 as its console, and a
   Wi-Fi network whose name and passphrase may be typed into it.

## 6. The steps

Three kinds. **H**: a pure module and its test; built and judged on the host, no board. **B**: runs on
the board; done means a named line on the console, seen and kept. **D**: a decision above.

Every H step's vectors come from a second implementation: a Python script written from the published
format (not from this repository's code), kept in `tests/cyw43/`, in the way `tests/checklog.py` judges
the record.

| # | kind | what | done when | needs |
|---|---|---|---|---|
| 1 | H | `sdio.cho`: CMD52 and CMD53 arguments (write, function, block mode, incrementing, address, count), R5 errors | the test's vectors match the Python packing for 20 cases, among them address `0x1ffff`, count 511, function 2 | — |
| 2 | H | `cyw43_plane.cho`: window bytes for an address, the offset and 4-byte flag inside a window, the clock register's bits | vectors for addresses in three windows; `0x18000000` gives window bytes `00 00 18` | — |
| 3 | H | `cyw43_plane.cho`: NVRAM text packed (comments, blank lines and CRs out; `key=value\0`; a final `\0`; padded to 4) and its length word `(~words << 16) \| words` | a made-up 12-line file packs to the bytes the Python gives; the length word of 100 words is `0xff9b0064` | 2 |
| 4 | H | `cyw43_plane.cho`: the writes that halt a core and that start it, as a list of (address, value, wait-for) the driver will carry out; memory size from bank registers | the list for "halt the ARM core" equals the reference's order; three banks whose size field is `0x3f` give 1,572,864 bytes | 2 |
| 5 | H | `cyw43_frame.cho`: SDPCM header written and read; the length check; the credit rule (send only while the sequence is not the window) | a header round-trips; a bad check is refused; sequence 255 then 0 | — |
| 6 | H | `cyw43_frame.cho`: the command header, a get and a set, a named variable, an answer matched by its id, an error answer | bytes equal the Python's for `ver`, `cur_etheraddr`, `WLC_UP`; an answer with another id is "not mine" | 5 |
| 7 | H | `cyw43_frame.cho`: a data frame wrapped and unwrapped, with a data offset that is not zero | an Ethernet frame comes back whole with offsets 0 and 2 | 5 |
| 8 | H | `cyw43_frame.cho`: an event taken apart (ethertype `0x886c`, big-endian fields: type, status, reason, flags, address) | three events built by the Python give their fields; a frame of another ethertype is "not an event" | 7 |
| 9 | H | `cyw43_frame.cho`: the regulatory table cut into pieces of 1,400 with the first and last marked | 2,676 bytes give two pieces with flags `0x1002` and `0x1004` | 6 |
| 10 | H | `cyw43_join.cho`: the commands that join a WPA2 network, in order, each as (number or name, bytes) | the list for a name of 5 letters and a passphrase of 12 equals the Python's, written from the two references' order | 6 |
| 11 | H | `cyw43_join.cho`: what events mean. Joined is the supplicant's event with status 6 and nothing less; "accepted, then thrown out" is a wrong passphrase | seven event sequences give joined, wrong passphrase, no such network, lost, still waiting | 8 |
| 12 | H | `cyw43_frame.cho`: the scan request, and one scan result's name, channel and strength | a result built by the Python gives its three fields | 8 |
| 13 | D | Decisions 1 and 2 | answered | — |
| 14 | B | `wl`, the pins, `sdhost.cho`: reset, 400 kHz, CMD0, CMD5 | the console says `wifi: the chip answered, ocr <8 hex>`; if not, the state of line 129 is read and said | 1, 13 |
| 15 | B | CMD3, CMD7, 25 MHz, four data lines, block sizes, function 1 on; the chip's identity read through the window | `wifi: chip 4345 revision 6` | 2, 14 |
| 16 | B | CMD53 in both directions; the ARM core halted; memory sized; 4 KB written at the memory's start and read back | `wifi: memory <n> KB, 4096 bytes written and read back` | 4, 15 |
| 17 | B | the firmware file read from the card, written and read back; the NVRAM and its length word; the core started; the fast clock; function 2 ready | `wifi: firmware running` within 3 s; if not, the step that failed and the chip's own console text | 3, 16 |
| 18 | B | frames: one command and its answer | `wifi: firmware <version text>` and the board's Wi-Fi address | 5, 6, 17 |
| 19 | B | the regulatory table, the country, events on, up; a scan | `net wifi scan` lists the home network by name | 9, 12, 18 |
| 20 | D | Decision 3, and 5 for the network's name and passphrase | answered | — |
| 21 | B | the firmware asked whether it does the key exchange; join | `wifi: joined <name>`; a wrong passphrase says `wifi: the passphrase was refused` | 10, 11, 19, 20 |
| 22 | B | the link: data frames to and from the network, the third link kind *(a second card: section 16)*, the RNG started | `net dhcp` gets an address; `ping` of the router answers; SSH from the Mac logs in over Wi-Fi | 7, 21 |
| 23 | B | a restart, then the passphrase typed again | the board is back on SSH over Wi-Fi after one line at the console; with nobody there it stays off Wi-Fi and says so (Decision 4 changes this) | 22 |
| 24 | B | an hour of traffic: `put` of the kernel image ten times, the hashes compared | ten equal hashes, no frame refused for its check, credit never stuck | 22 |

Twelve steps can be built and judged with no board; nine need it; the rest are answers. Steps 1 to 12
do not depend on any board step, so they can all be done first. The order of the board steps is the
reference drivers' own.

### What each board step tells us that nothing else can

The rows marked **inferred** or **unverified** in this file are each settled by one board step, and by
nothing before it:

| not known | settled by |
|---|---|
| whether the firmware leaves the chip powered | 14 |
| whether this controller works without DMA and without pauses after register writes | 14 to 16 |
| the chip's memory size (800 KB by one source, computed by the others) | 16 |
| whether the minimal build starts with the Pi's NVRAM | 17 |
| where the chip's Wi-Fi address comes from | 18 |
| whether the firmware does the key exchange | 21 |

If step 21 says the firmware will not do the exchange, the design changes (section 4.3's other branch)
and Decision 1 is asked again.

## 7. Sources

Read for this file. Whose text a driver follows decides the kernel's licence ([`drivers.md`](drivers.md)
section 2): the permissively licensed ones are followed, the GPL one is read for facts only.

* Plan 9's `ether4330.c` and `emmc.c`, and Circle's port of them (`addon/wlan/`): the order of the
  bring-up, the SDIO command formats, the NVRAM packing, the frame headers.
* Embassy's `cyw43` crate (support for this chip on SDIO added 2026-10-27): the fixed addresses of this
  chip's cores, and two faults specific to it (section 8).
* georgerobotics' `cyw43-driver`: the join with the firmware's own key exchange, the timings.
* Linux `brcmfmac` (`sdio.c`, `chip.c`, `bcdc.c`, `fweh.h`, `firmware.c`, `feature.c`): register names,
  field layouts, the memory base `0x198000`, how the driver learns what the firmware can do.
* The Raspberry Pi kernel's device trees (`bcm2711-rpi-4-b.dts`, `bcm2711-rpi-ds.dtsi`,
  `bcm270x.dtsi`): the controller, the pins, the expander line.
* RPi-Distro `firmware-nonfree` and linux-firmware's `WHENCE` and `LICENCE.cypress`: the files, their
  sizes, the feature names in each build, the licence.

Not opened: 9front's copy of the driver (its server refuses automated reading), the Pi 4's schematic,
the chip's data sheet. `drivers.md` names OpenBSD's `bwfm` as the reference; it was not read for this
file and should be before `cyw43.cho` is written, since it is the one named there.

## 8. Faults other people met (read)

* **Function 2 enabled too early.** On this chip, enabling it before the firmware runs, or leaving the
  chip's interrupt status uncleared when the core is started, makes the firmware reset itself and
  function 2 never comes ready. The order in step 17 is the one that avoids it.
* **The NVRAM's length word.** If it is wrong or the write was lost, the firmware does not find its
  settings and never comes ready. It is read back before the core is started.
* **Accepted is not joined.** With a wrong passphrase the network still reports the join as done, and
  throws the station out a moment later. Step 11 exists for this.
* **Frames glued together.** The firmware may glue several frames into one unless told not to
  (`bus:txglom` = 0), first thing.
* **The data offset.** A received data frame may carry extra words before the Ethernet frame.
* **Sleep.** The standard build can put the chip's bus to sleep; power saving is switched off at start.

## 9. Not in this design

* **The Pi 5**: the same chip, on the processor's own controller at another address, other pins, the
  power line a plain GPIO. `wl_*` and `sdio.cho` would be shared; `sdhost.cho` and the power step are
  the Pi 5's own. No Pi 5 driver before its console has been seen on a board (CLAUDE.md).
* **The LG Gram**: an Intel card on PCIe, another driver altogether ([`drivers.md`](drivers.md)).
* **WPA3**: the Pi's firmware leaves the SAE exchange to the host; that is elliptic-curve work of its
  own size.
* **A second link at the same time**, an access point, Bluetooth.

## 10. What the board said *(one Pi 4, 2026-12-04, 0.0.88 run from memory, the card untouched)*

Steps 1 to 4 are in `src/sdio.cho` and `src/cyw43_plane.cho`, built by Forge's builder from requests and judged by
tests it never saw (`tests/*_held*_test.cho`; `tests/cyw43/oracle.py` makes both kinds). Steps 14 and 15 are
`src/sdhost.cho` and `src/cyw43.cho`, and `wifi` at the console:

```
> wifi
wifi: pins 34 to 39 were 00000000 pulls 00000555 (the controller's are 0003ffff, 00000554)
wifi: the controller's clock is 250000000 Hz
wifi: the chip answered, ocr b0ffff00
wifi: chip 4345 revision 6
```

| was not known | what was seen |
|---|---|
| whether the firmware leaves the chip powered | it does: the chip answered with line 129 never read or set. Setting it was needed later (section 22) |
| the pins | the firmware leaves all six as inputs, pulled up, 34 included: the kernel must take them, and does |
| the controller's clock | 250 MHz, by the question the card's controller is already asked about, for clock 1. The slow clock is 244 kHz |
| whether this controller works without a pause after a register write | **it does not, reliably.** With a pause of 20 microseconds after every write, 10 of 10 runs read the chip's identity; with none (`wifi fast`), 5 of 10, and the five that failed all failed at the first question (CMD5: nobody answered). The pause stays |
| whether it works without DMA | not asked yet: no data line has been used. The identity is read a byte at a time (CMD52) at the slow clock, which step 15 did not plan and which is enough for it. The fast clock, four data lines and block sizes move to step 16, where data first moves |

**One fault the board found and no test could.** The second `wifi` after a first that worked got no answer, with
or without pauses. A chip that has been set up takes no CMD0 and answers no CMD5: it has to be reset through its
own register (bit 3 of register 6 of function 0) first. QEMU has the controller and no chip, so every run there
ends at "nobody answered" and looks the same. With the reset, all 13 runs with pauses read the identity, runs without pauses between some of them.

**What a step on the board cost.** A kernel is sent over the serial line and runs from memory (eight minutes),
so the card keeps the kernel it had and a kernel that does not start costs a restart, not a visit. Two kernels
were sent.

## 11. Step 16 on the board *(the same Pi 4, 2026-12-04, 0.0.88 run from memory)*

```
> wifi
wifi: pins 34 to 39 were 0003ffff pulls 00000554 (the controller's are 0003ffff, 00000554)
wifi: the controller's clock is 250000000 Hz
wifi: the chip answered, ocr b0ffff00
wifi: chip 4345 revision 6
wifi: cores: common 18000000, processor 83e at 18002000 (reset at 18102000), sdio 18004000
wifi: memory 800 KB, 4096 bytes written and read back
```

12 of 12 runs ended with that last line, on the first kernel sent for this step.

| was not known | what was seen |
|---|---|
| whether this controller moves data without DMA | it does: four data lines, 25 MHz, 64 bytes a command, each word through the data register. 8 KB a run, both ways, every byte compared |
| the chip's memory size (800 KB by one source, computed by the others) | 800 KB, computed from the processor's own bank registers |
| where the chip's cores are | read from the chip's own table (`src/cyw43_rom.cho`), not written into the kernel. Only the memory's first address, `0x198000`, is a number from the references |
| pauses at the fast clock | none are made after the clock is raised, and nothing failed in 12 runs |

**What step 16 added that the plan of section 6 did not have.** The table of cores: the plan's step 4 gave the
writes that stop a core and never said where the core is. `cyw43_rom.cho` reads the table a word at a time and holds
nothing; its test is a table written by hand from the published layout, by the same session that wrote the
module, so it is the board's answer above (the addresses every reference names for this chip) that stands for a
second implementation, and not the test.

**Not tried by anything but the board**: `sdhost.data`, and in `cyw43.cho` everything after the chip's first
answer. QEMU's Pi 4 has no chip, so there this code is compiled and never run.

## 12. Step 17 on the board *(the same Pi 4, 2026-12-04, 0.0.88 run from memory)*

Decision 1 was answered by the owner on 2026-12-04: the minimal build, fetched by a script, not committed.
`board/firmware.sh` fetches the firmware (7.45.241, 548,728 bytes), the settings and the regulatory table from
RPi-Distro's `firmware-nonfree` at one commit and the licence from linux-firmware at one tag, and refuses a file
whose SHA-256 is not the one it names. They went to the card over SSH with `board/put.sh` as `CYW43455.BIN`,
`CYW43455.TXT`, `CYW43455.CLM` and `CYW43455.LIC`; the board's own `hash CYW43455.BIN` gave the script's number.

```
> wifi
...
wifi: memory 800 KB, 4096 bytes written and read back
wifi: firmware 548728 bytes, settings 1744 bytes packed
wifi: firmware running (its clock after 29 ms, its second function after 65 more)
```

12 of 12 runs ended with `firmware running`, on the first kernel sent for this step. Every byte of the firmware
and of the packed settings is read back from the chip and compared before the processor is started.

| was not known | what was seen |
|---|---|
| whether the minimal build starts with the Pi's settings file | it does, with the file as fetched and `cyw43_plane.nvram_pack`'s packing: 2,074 bytes of text become 1,744 |
| how long the firmware takes | under a tenth of a second from the processor's start to the second function ready |
| the faults of section 8 (the second function too early, the length word) | not met, with the order of step 17 as written there |

**What the times do and do not show.** On the first run after the kernel started, the chip's fast clock came 29
ms after the processor was started. On the eleven runs after it the clock was there at once (0 ms): the chip had
been left holding it by the run before, so on those runs it is the second function, which the chip's own reset
turns off and which came after 73 ms each time, that says the firmware started again.

**Still nothing but the board runs this.** And nothing has been said to the firmware yet: "running" is its clock
and its second function, not an answer to a command. Step 18 is the first command and its answer.

## 13. Step 18 on the board *(the same Pi 4, 2026-12-04, 0.0.88 run from memory)*

```
wifi: firmware running (its clock after 0 ms, its second function after 73 more)
wifi: firmware wl0: Nov  1 2021 00:37:12 version 7.45.241 (1a2f2fa CY) FWID 01-5209c09
wifi: address dc:a6:32:xx:xx:xx
```

(The last three bytes are left out here, as this repository's rule about a board's addresses asks; the console
says all six.) 12 of 12 runs gave both answers, on the first kernel sent for this step.

`src/cyw43_frame.cho` is the module of steps 5 to 8, built by Forge's builder and judged by tests it never saw; this
is the first time its bytes met the firmware. A question is one frame through the second function (12 bytes of
header, 16 of command, the name and room for the answer), and the answer is read as the references read a frame:
its first 12 bytes, then the rest.

| was not known | what was seen |
|---|---|
| where the chip's Wi-Fi address comes from | the chip itself: the settings file names another (`b8:27:eb:...`) and the firmware answers with one that has this board's maker's prefix, as its Ethernet has. Nothing sets it |
| whether frames are read right with no interrupt | they are: the second function is read until a frame is there |
| whether the headers the builder made are the firmware's | they are, for the header, a question and its answer; data frames and events have not met it yet |

Step 19 is next (the regulatory table, the country, the radio on, a scan). It is the first step that transmits.

## 14. Step 19 on the board *(the same Pi 4, 2026-12-04, 0.0.89 run from memory)*

```
wifi: the table of countries given, 2676 bytes in 2 pieces
wifi: country ES
wifi: the radio is on (after 1 ms)
wifi: looking
  Xxxxxxx-XXXXXX  channel 44  signal -71 dBm
  XXX_XXXX  channel 1  signal -83 dBm
  ...
  (no name)  channel 128  signal -68 dBm
wifi: 26 networks in 27 events, 2378 ms: the firmware said the scan is over
```

(The names are left out here: they are the networks of the house the board is in and of its neighbours. The
console says them.) The board transmitted for the first time: a scan asks on each channel who is there.

**Counts, one board, one session.** The first kernel sent for this step scanned on its first run, and then on
every second run only: 3 of 5, and the other 2 stopped at the very start with "the chip did not answer". A chip
whose radio had been on did not answer straight after its reset (section 10's), and did at the next `wifi`. The
second kernel waits 20 ms after the reset and would try five times: 6 of 6 runs scanned, and none needed a second
try, so it is the wait that mattered. Each scan took 2.2 to 2.4 s and gave 24 to 37 results (a network heard on
several channels, or twice, is said each time; nothing is put together yet).

What is in the kernel for it: `frame` (one frame read, if one waits), `said` (any command, with contents of any
length up to the buffer's, sent in pieces of 256 bytes), `asked` and `told` (a named setting read or set) and
`radio` (this step) in `src/cyw43.cho`. `src/cyw43_frame.cho` gained the builder's steps 9 and 12 (the table's pieces
and their 12 bytes; the scan's 72 bytes and when it is over), with the builder's tests and the held-out ones, and
one function written by hand, `escan_name`, with its own test.

| was not known | what was seen |
|---|---|
| whether a frame longer than one transfer can be sent in pieces | it can: the table's first piece is a frame of 1,448 bytes, sent as five transfers of 256 bytes and one of 168, and the firmware took it |
| whether events are read like answers | they are: channel 1, behind the 4 bytes a data frame has, and `event_read` (the builder's, step 8) read the firmware's own |
| where a network's name is in a scan's result (step 12 as it was built left this out: its layout had not been checked against anything) | as `escan_name` reads it: the name's length at 18 and the name at 19 of the network, the signal at 78, the channel at 88. The names are readable, the channels are ones that exist (1, 6, 11, 44, 64, 100, 116, 128) and the signals are between -46 and -90 dBm |
| how many bytes the list of wanted events has | 16 were given and taken; whether a longer list is needed for kinds above 127 was not tried |
| the three faults section 8 warns of | frames not glued (`bus:txglom` 0) is set first and was taken; the other two (a data frame's offset, power saving) do not matter before a network is joined |

**What this does not show.** That the country took: the firmware answered the setting without an error, and it was
not asked back, nor was a channel only some countries allow looked for. That the house's own network is among the
names: the session that ran this does not know which it is. Nothing is joined, so no data frame has met the
firmware yet. There is no `net wifi scan`: the scan is the last thing `wifi` does. And still nothing but the board
runs this.

## 15. Steps 20 and 21: `wifi join <name>` *(the same Pi 4, 2026-12-04, 0.0.90 run from memory)*

**Step 20 (Decision 3).** The owner was asked "joining a network with the name and passphrase typed at the
console?" and answered yes: the passphrase is typed, not shown, not kept (section 4.6). Decisions 4 and 5 beyond
that (what a restart does, a stored network) are not answered.

**Step 21, as far as it can go without a real passphrase.** The session that built this does not have the house's
passphrase and did not try a made-up one against a network that exists (they are the house's and its
neighbours'). What the board was given is a name nobody has, and a made-up passphrase:

```
> wifi join cancho-no-such-network
...
wifi: the radio is on (after 1 ms)
wifi: the passphrase (it is not shown), then Enter: 
wifi: asked to join; the firmware's events:
  event 0 status 3 reason 0 flags 0 after 2258 ms
wifi: no such network
```

3 of 3 runs, 2.24 to 2.26 s each to the event. A passphrase of five characters is refused before anything is sent
(`wifi: a WPA2 passphrase has 8 to 63 characters`), once of once. The console's record of the four runs holds
neither passphrase.

What is in the kernel for it: `src/cyw43_join.cho` (the builder's steps 10 and 11, with its tests and the held-out
ones), and in `src/cyw43.cho` `typed` (the passphrase read from the serial line's own register: no echo, and it is
no line, so it is not recorded) and `joined` (the firmware asked whether it does the exchange, the passphrase asked
for, the ten commands, the events read through `cyw43_join.join_next`). The passphrase is in three places for as long
as its command takes: where it is typed into, the command, and the frame; all three are written over when the
command is answered, and where it is typed into again when the ten are done. `wifi join` does not scan.

| was not known | what was seen |
|---|---|
| whether this firmware does the key exchange (section 4.3 said to ask it) | it answers the question (`sup_wpa`) without an error, and took the three settings of the exchange and the passphrase (commands 1 to 4 of the ten) |
| whether the builder's ten commands are ones the firmware takes | all ten were answered without an error, on each of the 3 runs |
| what the firmware says of a network nobody has | event 0 with status 3, about 2.2 s after the last command; `join_next` reads it as "no such network" |

**What this does not show.** A join. `wifi: joined <name>` has not been seen, and neither has `wifi: the passphrase
was refused`: rules 3 to 5 of `join_next` have met no firmware. That the passphrase's bytes in the frame are right
is shown only by the firmware taking the command. The passphrase is asked for at the serial console even when
`wifi join` is typed over SSH. `wifi join` does not refuse while the Ethernet link is up (section 4.4 asks for
that at step 22, when Wi-Fi becomes a link); nothing travels over Wi-Fi yet. Still nothing but the board runs this.

The owner's part, which finishes step 21: on the Pi 5, `sh cancho-os-console/join.sh "<the network's name>"` (a
script that exists only there: it asks for the passphrase without showing it and gives it to the board when the
board asks), or the same by hand at the console. Then step 22: data frames, the third kind of link, `net dhcp`.

### 15.1 The owner's two runs *(the same session, the same kernel)*

The owner ran the join against the house's network, typing the passphrase into the Pi 5's script. The first run
was refused and the second joined; the session that wrote this saw only the board's record, not what was typed, so
whether the first passphrase was mistyped is the likely reading and not a thing it saw.

```
wifi: asked to join; the firmware's events:          wifi: asked to join; the firmware's events:
  event 16 status 0 reason 0 flags 1 after 3272 ms     event 16 status 0 reason 0 flags 1 after 3264 ms
  event 0 status 0 reason 0 flags 0 after 3351 ms      event 46 status 6 reason 0 flags 0 after 3269 ms
  event 46 status 8 reason 15 flags 0 after 5782 ms  wifi: joined <the network's name>
  event 46 status 8 reason 14 flags 0 after 7276 ms
  event 6 status 0 reason 15 flags 0 after 7280 ms
wifi: the passphrase was refused
```

So step 21's two lines have both been seen, once each: one board, one session, one network (on a 5 GHz channel).
`join_next` (the builder's step 11) read the firmware's own events right both times: the key exchange's event with
status 6 is "joined", 3.3 s after the last command; a network that accepts and then throws the station out
(event 0 with status 0, then event 6) is "the passphrase was refused", after 7.3 s. Two things the events show that
the rules did not need: the link's event (16, flag 1) comes before either, and on the run that joined the "join was
tried" event (0) had not come when the keys were in place. What is still not shown: that the join holds (nothing
reads events after "joined", and nothing has travelled over it), and a network that is lost.

## 16. Step 22 on the board: the network over Wi-Fi *(the same Pi 4, 2026-12-04, 0.0.91 run from memory)*

```
wifi: joined <the network's name>
link up: the Pi 4's Wi-Fi, card dc:a6:32:xx:xx:xx, address 10.42.0.168
> net dhcp
address 192.168.1.13, mask 255.255.255.0, gateway 192.168.1.254, names from 192.168.1.254
it is lent for 43200 s, and asked for again when half of that is over
> ping 192.168.1.254
reply from 192.168.1.254 in 2471 us
> lookup example.com
example.com is 104.20.23.154
> net time 216.239.35.0
it is 2026-12-04 13:43:38 (UTC), by 216.239.35.0, which is believed
```

(The address the link line shows is the one the Ethernet had: nothing clears it, and `net dhcp` replaces it.)
One board, one session, one join:

| what | seen |
|---|---|
| `net dhcp` | an address of the house's network, once of once |
| `ping` of the router, from the board | 3 of 3, in 1.2 to 2.5 ms |
| `ping` of the board, from the Mac on the same network | 5 of 5, 3.8 to 8.7 ms |
| a name looked up, and the time asked of a server on the internet | once each |
| SSH from the Mac, the board's host key checked against the one it had on Ethernet | `about` and `net` each ran |
| a file of 5,436,352 bytes sent with `board/put.sh` and read back | the SHA-256 the board gives is the Mac's; 102 s with the write and the reading back, so about 53 KB a second |

**What stopped it first.** The first `net dhcp` over Wi-Fi was a trap, and the board restarted from its card:
`net_dhcp` and the name lookup give their frames to `card_send` themselves, not to `link_send`, and the first
build had put the chip's arm in `link_send` only, so the frame went to the Ethernet card's registers at the
chip's place, outside what `vio` grants. That is the capability's bound doing what it is for; the fix puts the
chip's arm inside `card_send` and `card_recv`, the only two places a card is touched. QEMU could not have shown
it: it has no chip.

**What else the session saw.** The first `wifi join` after that restart stopped at `the processor's memory was
not sized`, once; the next run got past it; not looked into. A passphrase of more than 64 bytes was answered `no
passphrase came` (the text given was not a passphrase); the kernel now says it was too long. And the chip is told
not to sleep between beacons after a join (command 86), which the firmware's answer to is not looked at.

What is in the kernel for it: `src/cyw43_link.cho` (one frame read; one Ethernet frame sent behind 16 bytes of
headers, or taken from behind them; an event that says the network is gone takes the link down), `sdhost.block`
(the data transfer with no clock, since the network's path is lent none), and `wl` beside `bus` in about sixty
signatures of `network.cho`, `ksys.cho`, `run.cho`, `loaded.cho` and `kernel.cho`.

**What this does not show.** More than one join's worth: no hour of traffic (step 24), no restart and join again
(step 23). What happens when the firmware will take no more frames (`cyw43_frame.may_send` says no and the frame is
dropped; the number it will take is only learnt from frames that arrive, and no run reached it that this session
saw). A frame longer than 2,048 bytes from the firmware is not read to its end. The network gone: the events that
take the link down have met no firmware. The lease asked for again at half time. And still nothing but the board
runs this.

## 17. Step 23 on the board: a restart, and joined again *(the same Pi 4, 2026-12-04, 0.0.92 on the card)*

Two things were added for it. A join that works now asks the network for an address at once (the shell does it,
when `wifi.report` answers 0 for a join): "one line at the console" is `wifi join <name>` and nothing after it.
And `net` on a Pi 4 whose chip has joined nothing says so:

```
link up: the Pi 4's Ethernet, card dc:a6:32:xx:xx:xx, address 10.42.0.168
Wi-Fi: not joined (`wifi join <name>` at the console, and the passphrase typed)
```

The kernel that had just joined from memory was put on the card over Wi-Fi (`board/put.sh`, 5,452,736 bytes, kept
with its SHA-256; what was there, 0.0.87, is `OLD/00000016.V`), and the board was restarted with `restart` over SSH.

| what | seen, 2 of 2 restarts |
|---|---|
| after the restart, nobody there | the board is on its Ethernet, as BOOT.TXT brings it; `net` says Wi-Fi is not joined |
| `wifi join <name>` and the passphrase | `wifi: joined`, then an address of the house's network without another line |
| SSH from the Mac to that address, the host key checked | `about` answers 0.0.92 |

The passphrase was not typed by a person each time: the owner typed it once into a script on the Pi 5 that keeps
it in its own memory and gives it to the board's question when asked to (`hold.sh`, which exists only there). To
the board it is the same serial line and the same bytes; what a person at the console sees was shown at step 21.

**What this does not show.** Decision 4 (whether the board should come back by itself) is not answered, and nothing
here does it: with nobody and no script, the board stays on Ethernet. The join after a restart is the join after a
cold start of the chip, which stopped once before (section 16, `the processor's memory was not sized`); it did not
on these two. Step 24, an hour of traffic, had not been run then (it has since: section 18.3).

## 18. Step 24: an hour of traffic

### 18.1 What was seen before it *(2026-12-04, 0.0.92 from the card)*

The board joined at about 15:11 and was left alone. At 16:01 it did not answer on its address, and `net` at the
console said `link down`, 3,029 s after its start. Nothing had been sent over it for forty minutes but what a
network sends everybody. The kernel takes the link down when the firmware sends one of four events (section 16's
"the network gone"), and that build kept neither which one nor when, printed nothing, and could not come back:
a link that is down is not read. So what happened is not known, only that it did. 0.0.93 notes the event in the
kernel's state, `net` says it, the link is not taken down, and an event that says the network is back is read.

### 18.2 The rule, written before the run

One board, one session, 0.0.93 run from memory, joined once at the start. For one hour from the join:

* every six minutes the Mac sends `build/kernel8.img` to the board over Wi-Fi with `board/put.sh` as `W24.IMG` (ten
  times; what was there goes to `OLD` each time) and asks the board for `sum W24.IMG`;
* the Mac pings the board every ten seconds.

**It passes** if all ten of these hold, and all three of these: each put answers `kept` within five minutes and
the board's hash is the Mac's; the board does not restart (its `uptime` at the end is more than an hour); and at
the end `net` over SSH on the Wi-Fi address answers `link up: the Pi 4's Wi-Fi`.

**Reported and not judged:** how many pings were lost, and what `net` says of the network going and coming back.
If the network goes and the firmware does not find it again, the puts after it fail and so does the run; the
event `net` then names is the finding.


### 18.3 The result *(2026-12-04, one board, one session, 0.0.93 from memory)*

**It passes.** Joined at 16:11:42, the run began at 16:11:49 and ended at 17:11:49.

* **Puts:** 10 of 10 answered `kept: 5452736 bytes`, each in 103 or 104 s, and each time the board's hash of
  `W24.IMG` was the Mac's.
* **No restart:** `uptime` at the end said 7,265 s (the kernel had been loaded before the join).
* **The link at the end:** `net` over SSH on the Wi-Fi address said `link up: the Pi 4's Wi-Fi`, 216,174 packets
  answered, 1,337 dropped (the last a frame for another card), and of TCP `0 sent again`.

Reported and not judged: 357 pings answered and 15 lost. Every lost one falls inside a put (one or two in each
of the ten), when the board is busy with the transfer; none between them. `net` printed no line about the network
going: in this hour no event said it was gone. So the loss of section 18.1 did not come again, and its cause is
still not known; it came on an idle link, and this hour was not idle. An idle hour has not been run on 0.0.93.

At 16:43 the session tried `net` over a second SSH connection while put 6 was running; it got no answer (the
board serves one connection) and put 6 was kept with an equal hash all the same.

## 19. Events from the events' channel only *(0.0.94, a review's finding; not run on the board)*

Until 0.0.93 `wlink.recv` read a frame as an event when it had the events' ethertype (`0x886c`), whichever
channel the firmware gave it on: its own (1) or the one for frames from the air (2). So anybody on the network
could send the board a frame that it read as the firmware saying "the network is gone" or "it is back". What that
changed was small, since 0.0.93 no longer takes the link down: the line `net` prints about the network going, and
its count. It is the fault Linux's driver for this chip had as CVE-2019-9503.

0.0.94 reads an event from channel 1 only. A frame of channel 2 with that ethertype goes to the network like any
other, which has no use for it. That the firmware gives its events on channel 1 was seen on the board: the scan's
27 and the join's are read from that channel alone (sections 14 and 15). What was not seen is an event of the
four that say the network is gone, on any channel: none came in the hour of section 18.3. `event_read` still
checks the ethertype and the length and not the vendor's bytes behind it; on the firmware's own channel nobody
else writes them.

Built, the pure modules' tests and the suites in QEMU held; the board has not run it.

## 20. Names, and a board that is not a Pi 4 *(2026-12-04, 0.0.95; a renaming, nothing new measured)*

Only one board has Wi-Fi here, and until this section everything about it was called "wifi" or "wl". That would
have been wrong on the day a second board came, so the names now say what each thing is for.

| what | named for | name |
|---|---|---|
| what a person types and reads | Wi-Fi, on any board | `wifi`, `wifi join <name>`, `wifi: ...` |
| the driver and its pure parts | the chip family (CYW43xxx, a FullMAC chip spoken to in SDPCM and BCDC frames) | `src/cyw43.cho`, `cyw43_frame`, `cyw43_join`, `cyw43_plane`, `cyw43_rom`, `cyw43_link`; tests `tests/cyw43_*`, `tests/cyw43/oracle.py` |
| the files on the card | the one chip they are for | `CYW43455.BIN`, `.TXT`, `.CLM`, `.LIC` (were `WIFI.*`) |
| the script that fetches them | the board, which says which chips it has | `board/firmware.sh <board> <directory>` (was `wifi-files.sh`); `board/card.sh <board> <volume>` calls it for a new card |
| the SD controller the chip is on, the SDIO commands | themselves | `sdhost.cho`, `sdio.cho`, as before |

The sections above were written before the renaming; the names in them were changed with the files, so a line that
says the board read `CYW43455.BIN` on a day before this one read a file then called `WIFI.BIN`. The requests and the
runs of the builder kept in cancho-forge (`spike/feature/wifi/`) keep the old names: they are evidence of what was
asked.

**What is still the Pi 4's alone, and not named so.** `cyw43.cho` holds the pins (34 to 39), the power line reached
through the mailbox and the controller's address, which are the board's and not the chip's; and `network.cho` says
`the Pi 4's Wi-Fi`. A second board with the same family of chip (a Pi 3 B+, a Pi 5, a Zero 2 W) needs those cut out
of `cyw43.cho` into a part of its own, its own case in `board/firmware.sh`, and its files beside these on the card. A
board with another chip needs another driver under the same three commands. None of that is built, and no second
board has been tried.

**A card made before this** has `WIFI.*` and not `CYW43455.*`: 0.0.95 will say the card has no file it can use until
they are put there again under the new names.

## 21. Joined at the start, with nobody there *(the same Pi 4, 2026-12-09, a BOOT.TXT line)*

With `wifi keep <name>` (docs/pi5-wifi.md 3.2) a BOOT.TXT line `net wifi join <name>` joins with no one at the
console. Three restarts of the Pi 4 with that line, after `net eth` and `net dhcp`, showed two things:

| what | seen |
|---|---|
| the chip's first start after a restart | 2 of 3: `the chip's table of cores was not read, step 2`, pins 34 to 39 found at `00000000`; the same line typed again at the console started it every time |
| the address asked for at once after the join | 3 of 3: `nobody on this network gave an address`; `net dhcp` typed after it was given one, lent for 43,200 s, and SSH from the Mac logged in over it |
| a second `net wifi join` line after one that worked | the chip started again over a running firmware: `the firmware did not start, step 12`, and the link was down |
| with the change below, two more restarts | 2 of 2: step 2 again, then `once more, from the chip's reset` started it; the first time joined, the address given at the second ask, SSH from the Mac over Wi-Fi; the second time the join itself was not taken (event 3 status 2, then event 0 status 1), and the same line typed at once after it joined, with the address at the third ask |
| a third restart, with five asks at once after the join | joined at the first start; the five asks unanswered; `net dhcp` typed just after, answered at once, and SSH over Wi-Fi |
| with the shell's ask, two more restarts, nobody at the console | 2 of 2 joined and given an address with nothing typed: the first after the chip started at once, the address at the ask a minute later; the second after `once more, from the chip's reset`, the address two minutes later; SSH from the Mac over Wi-Fi both times |

**The change.** Both are the shell's, around the line, and nothing in the driver changes:

- a join whose step 16 answers 8 (the table of cores not read) is done again from the chip's reset, twice at most,
  and says `wifi: once more, from the chip's reset`; so is a `net wifi join` the network did not take (67), since
  its passphrase is the kept one and nobody is asked again (a `wifi join` typed by a person is not);
  *Since 2026-12-13 every answer of step 16 is, but a processor this kernel does not know.* `the processor's memory was
  not sized` (section 16) stopped the first start after a restart once on 2026-12-12 and twice running on 2026-12-13, on
  the same Pi 4, with nobody there and the board left on its cable; the same line typed again joined.
- a join that worked and got no address leaves the next ask to the shell, while it waits, the way an address's
  renewal is asked (docs/network.md): in 5 s, then every minute until one is given. Asks made at once one after the
  other went unanswered (once five in a row), and a `net dhcp` typed just after them was answered at its first.

So one `net wifi join <name>` line is enough; it is never written twice. When the chip still does not start, the
board keeps the link it had before the line: with `net eth` and `net dhcp` above it, the cable.

**A card made before section 20** has an old `WIFI.BIN`, the chip's firmware under its old name. `wifi keep` then
joins and keeps nothing (`the card has a WIFI.BIN already`), and no command removes it, since the kernel keeps that
name to itself: it is deleted with the card in another computer.

## 22. The chip's power, cut before it is started (decision 2)

**Found on the real Pi 4** (2026-12-13), filming film A. A kernel on trial faulted, the board was reset, and the kept kernel
came back as it should, with no Wi-Fi: CMD5 and the address were answered, and then the identity was not read (`step 9`: the
window was put over the chip's first address and the byte there did not come). `wifi` typed again said the same, three times
of three, half an hour later. A reset of the board does not reach the chip: its power line is the firmware's, which leaves it
on, and the reset through the chip's own register did not mend this.

**The design.** What a Pi 5's chip has had from the start ([`pi5-wifi.md`](pi5-wifi.md), 3.1), and what Linux does on both:

- **Every start of the chip is from power off.** The line off, 10 ms, on, 150 ms, then the controller. It is the second half of
  decision 2: tag `0x00038041` for line 129 alone, "only if the board shows it is needed". `firmware.wl_on` is the one
  function that sets anything through the mailbox; it takes on or off, and no line's number.
- **On is asked whatever was answered to off**, so the chip is never left without power, and the console says which it was.
  The first try of this on the board left it off: the firmware does what it is told and does not mark the tag as answered,
  as it does a question's, and the kernel took that for a refusal. The message's own status is what counts, as in Linux.
- **Answers 3 to 6 are tried again too** (no answer, never ready, no address, no identity), twice at most, like those of
  step 16 (section 21).

**Seen on the board** (the same Pi 4, still in that state, the kernel run from memory): the power was cut, the chip said what it
is, its firmware ran, and it joined, at the first start.

## 23. Frames that are lost, and a join that is refused *(2026-12-14)*

**What was seen.** On the real Pi 5, joined at -52 dBm, the board was silent for up to 40 s at a time and lost about half of the
pings, answers coming as much as 34 s late, while its console answered in 0.02 s. On the real Pi 4 a restart's join was
refused three times (event 3 status 2, then event 0 status 1) and nothing asked again: the board had no network until a person
typed the line.

**What reading Linux's driver showed** (`brcmfmac/sdio.c`, for this chip). It does two things this kernel did not:

- **It says how much of a frame the chip must have ready before it can be read.** Three registers, set when the second function
  is on: 0x10008 = 0x60 words, bit 4 of 0x10009, 0x1001d = 0xd0. Without them the host can read ahead of the chip.
- **It ends a frame that was not read whole.** It stops the second function's transfer, ends the frame (bit 0 of 0x1000d) and
  waits for the count of bytes left (0x1001b, 0x1001c) to be 0. This kernel went on, and read the rest as the next header. It
  also said nothing: a read that failed and a chip with nothing to say looked the same.

**The design.**

- The three registers are set at every start of the chip (`cyw43.start`, step 13).
- A frame that was not read whole is thrown away as above (`cyw43_link.throw_away`). It is not asked for again: TCP does that.
- **What goes wrong is counted**, and `net` says it: frames read; frames the chip numbered that never came; headers not read;
  headers that do not add up; frames broken off; frames not sent; times the chip was never emptied.
- **A join from `BOOT.TXT` that was refused is asked again a minute later**, and every minute, by the shell while it waits: the
  line is typed again, as at the start. Not while the board has another link, somebody is in the middle of a line, or the
  arm's supply hangs on the loop's turns ([`kick.md`](kick.md)).

**Tried in QEMU**: the Pi 4 there has the controller and no chip, so a join is always refused. It was asked again by itself after a
minute, and a half-typed line was left alone.

**On the real Pi 5, the same evening** (2.4 GHz, channel 11, -52 dBm), from the Mac:

| kernel | pings | after 4,000 datagrams of 1,200 bytes |
|---|---|---|
| before this change | 299 of 300 | 148 of 150 |
| with the counts, without the three registers | 298 of 300 | 150 of 150 |
| with both | 300 of 300 | 149 of 150 |

With both, during an upload of 2,000,000 bytes: 200 of 200. Every count of a failure stayed 0, and none of 8,232 frames was missing.

**So the silences are not explained.** They were not there for any of the three kernels that evening, the old one included, and no
frame was lost between the chip and the kernel. What was seen when they were there, late answers and some answers twice, fits
frames waiting on the air. Linux's good numbers on that board do not compare: it joins at 5 GHz, channel 64. The next time it
happens, `net` says whether frames go missing on this side of the chip.

## 24. What is sent to everyone is often lost *(2026-12-14)*

**What was seen.** After most joins, on both boards, the router gave no address (sections 21 and 23). On the real Pi 5, joined at
2.4 GHz, `net dhcp` typed 15 times was answered 3 times. Of 200 datagrams the Mac sent to everyone on the network, about 100
reached the board (two runs: 104 and 99).

**Why that stops an address.** The kernel asked the router to answer "to everyone" (the flag 0x8000 of RFC 2131). Over the air
what is sent to everyone is sent once, and lost if it is not heard. What is sent to one station is sent again until the station
says it has it.

**The change.** The answer is asked for to this card (`inet.dhcp_direct`), and every other time to everyone, for a server that
can do nothing else. Four asks of 2.5 s, where there were two of 5.

**On the same Pi 5, minutes later: 15 of 15**, 2.1 s the slowest, most under one second. The address also came at the first ask
after the join.

**It is not the chip sleeping.** Sleeping between the network's beacons loses such frames, so the join now asks the chip, and says
what it answers. On the Pi 5: 0, never.

**It is the frames that come close together.** Datagrams of 100 bytes from the Mac to everyone, and how many more frames the
Pi 5 had read after them (a few of which are the network's own):

| one every | sent | read |
|---|---|---|
| 0.02 s | 200 | 72 |
| 0.05 s | 200 | 100 |
| 0.1 s | 150 | 73 |
| 0.25 s | 100 | 85 |
| 0.5 s | 60 | 57 |
| 1 s | 40 | 56 |

Sent to the board alone, one every 0.05 s, 200 of 200 came, twice. In the round at 0.25 s the Pi 4 counted 76, so it is not one
board's. Whether the router drops them or the chip does was not told apart: that takes a third machine listening at 2.4 GHz.
