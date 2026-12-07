# USB, as little as reaches the servo bus

> **Status: design accepted (2026-12-02, the owner chose the proposals); #93 built** (see "#93, as built" at the end);
> **#97's first half built and run on one Pi 4** (0.0.96; see "#97, as built"), which also found why
> #94's controller stopped in QEMU. **What is plugged in is named, through hubs, in QEMU and on that Pi 4**
> (0.0.97; see "A device named, as built"). **A device is used: endpoints opened, and on that Pi 4 a ping answered
> by every servo of both arms through their own adapters, and a real keyboard's reports read** (0.0.99; see
> "Endpoints, as built"). **Both arms are read through their adapters by the commands that read an arm** (0.0.100;
> see "#95, as built"): servos found, positions, the pose, and a motion judged. **The positions are the ones a second
> reader gets** (see "The positions, checked"); the pose is not checked. **The scan reaches the wheels** (0.0.102, QEMU only;
> see "The whole robot on its two buses"). **Each arm's ranges are read from its own servos** (0.0.103, QEMU only; see
> "An arm brings its own ranges" at the end). A keyboard types at the console in QEMU, by the driver on top of this layer ([`keyboard.md`](keyboard.md) 9.7); on a board that is not tried. Nothing that moves a servo exists here.
> **The camera before its stream** (descriptors, configuration, probe and commit, by control transfers) is
> [`uvc.md`](uvc.md) (#196, #197).
> **Isochronous IN (the camera's stream) is built and ran on one Pi 4** (#198): [`usb-isoch.md`](usb-isoch.md), "As built".
> Every fact here says where it came
> from: **measured** (a run of QEMU 8.2.2 in this session), **read** (a file of QEMU 8.2.2's source, or a
> file of this repository), or **from memory** (not yet checked against a document). The owner's decisions
> are listed in "Decisions" and are not made by this file.

## What USB is for here

One purpose: a serial line to the robot's servo bus. The robot's two servo adapters are QinHeng CH343
devices (`1a86:55d3`), behind a hub on the Pi 5's RP1 controller ([`pi5.md`](pi5.md)). Today the kernel
reads that bus through another machine ([`netbus.md`](netbus.md)).

Not for: a keyboard (the terminal stays on the UART, [`ROADMAP.md`](ROADMAP.md) "Decisions"), storage,
or network adapters ([`drivers.md`](drivers.md), section 5).

## What is built, and what each step can show

The epic's tasks, in order, with where each one can be checked:

| task | what | checked in |
|---|---|---|
| #92 | this document | nowhere needed |
| #93 | a PCI bus on `virt` (ECAM), the xHCI controller found on it | QEMU `virt`, CI, both backends |
| #94 | an xHCI controller started, the devices on its ports named | QEMU `virt`, CI |
| #95 | a serial line over bulk transfers, bytes both ways | QEMU, **see decision D2: the test device is not CDC-ACM** |
| #96 | the servo bus over the serial line, against the simulated servos | QEMU, CI |
| #97 | the Pi 4's PCIe bridge and VL805 controller (first half built, see the end) | the real board only |
| #98 | the real adapter and the real arm, read only | the real board only |

## What was measured and read

### QEMU's `virt` machine (measured: QEMU 8.2.2, Debian's package, in this session)

- The devices exist: `-device help` lists `qemu-xhci`, `usb-serial`, `usb-kbd`, `usb-storage` and
  `usb-hub`.
- With `-device qemu-xhci`, `info pci` shows a host bridge `1b36:0008` at bus 0, device 0, and the
  controller as `USB controller: PCI device 1b36:000d`, interrupt pin A, with one 64-bit memory BAR of
  16 KB (QEMU prints that BAR's end as `0x3ffe`).
- `info usb`, with a `usb-serial` and a `usb-kbd` on the controller, names them `QEMU USB Serial` (12 Mb/s)
  and `QEMU USB Keyboard` (480 Mb/s). It does not print vendor or product IDs; those are below.
- The PCI windows, decoded from the machine's device tree (`-machine virt,dumpdtb`, read with `dtc`):
  - ECAM, the configuration space: base `0x4010000000`, 256 MB, buses 0 to 255.
  - I/O: `0x3eff0000`, 64 KB.
  - 32-bit memory: `0x10000000`, 0x2eff0000 bytes.
  - 64-bit memory: `0x8000000000`, 0x8000000000 bytes.

### The kernel's device map on `virt` (read: `src/kernel.cho`)

For the `virt` board (part `0xd07`), `k[7]..k[8]` is `0x8000000..0xa200000`, and that range is what
`peripherals` maps as device memory. So **no PCI window and no ECAM is mapped today**, and the ECAM is
above 4 GB, where the kernel's map gives no device range at all. #93 therefore changes the map, not only
the bounds of a capability. That is also why #93 can be tried without disturbing the virtio devices:
their range (`0xa000000..0xa004000`) does not overlap any PCI window.

### QEMU's `usb-serial` is not CDC-ACM (read: QEMU 8.2.2, `hw/usb/dev-serial.c`)

The source of the Debian package (`qemu_8.2.2+ds.orig.tar.xz`, Ubuntu noble) says the device is an
**FTDI FT232BM emulation**: vendor `0x0403`, product `0x6001`, two bulk endpoints, and FTDI's vendor
requests (`FTDI_SET_BAUD` and the rest). It is not the class the robot's adapters use. Task #95 assumes
otherwise, and that is corrected in decision D2.

QEMU 8.2.2 has no CDC-ACM device that the source shows, so the class the robot needs cannot be exercised
in QEMU as it stands.

### The robot's adapters and the Pi 4 (repository and issues, not measured here)

- The adapters are `1a86:55d3`, and the robot's computer names them `/dev/ttyACM0` and `/dev/ttyACM1`: the
  names of Linux's `cdc_acm` driver ([`pi5.md`](pi5.md), epic #99). Whether the standard class requests
  are enough for the CH343 at 1,000,000 baud is not known and can only be answered on the board (#98).
- The Pi 4's USB ports hang off a VL805 xHCI controller behind the Broadcom PCIe bridge (#97, epic #99).
  That is from the issues and **from memory**; it must be read from the board's own device tree before a
  line of #97 is written.
- [`network.md`](network.md) says QEMU's `raspi4b` lists a USB controller and no VL805 (QEMU 11.1.3, not
  re-measured here). This design does not use that controller: it is not xHCI, and CI's QEMU does not run
  `raspi4b` at all ([`blocks.md`](blocks.md), section 8, and `qemu.yml`).

## Decisions

On 2026-12-02 the owner said "go with the proposals": D1 and D3 to D7 are accepted as proposed, and D2 and D8 are
the owner's decisions as marked, with (a) for D2. A change to any of them is the owner's to make.

- **D1. The host controller is xHCI only.** (Proposal.) The Pi 4's VL805 and QEMU's `qemu-xhci` are both
  xHCI. EHCI, OHCI and UHCI are not built. A device behind an older controller is refused with its rule.
- **D2. The class is CDC-ACM for the robot, and QEMU's test device is FTDI.** (**Owner's decision.**) The
  epic's "one class" must become one of:
  - (a) two classes: CDC-ACM for the adapters, and FTDI for the QEMU test device, the FTDI class built only
    into the test image (a build flag, shown by `cancho authority`);
  - (b) CDC-ACM only, with the serial line tested in QEMU by something the source does not yet provide,
    and #95's QEMU test moved to the board;
  - (c) a CDC-ACM device model added to QEMU, which is outside this repository and would be a QEMU patch.
  
  The proposal is (a), because it lets #95 and #96 run in CI, and the FTDI class is never in the image that
  goes to a board. The cost is code that exists only to be tested, which the owner should weigh.
- **D3. Hubs are out of #93 to #96.** (Proposal; the owner decides whether hubs become a task.) On the Pi 5
  the robot's adapters are behind a hub, and nothing here can test that. A hub on the Pi 4 is not known
  to be needed: #98 finds out. A device behind a hub is refused with its rule until then.
- **D4. Waiting is polled.** (Proposal.) The kernel's interrupts stay masked and are polled after `wfi`
  ([`CLAUDE.md`](../CLAUDE.md), "Rules of the road"). The controller's event ring is read from the shell's
  loop, and from a program's calls through `ksys` (which begin with `turn`, so a program that asks for a
  transfer is told "later" while the kernel is busy). Every wait has an end: a transfer that does not
  finish in a stated time is refused with its rule. The time is measured in QEMU and then on the board,
  since the board is slow (the issue's note of 2026-12-02).
- **D5. A line that goes away is refused.** (Proposal.) A port-status change on the event ring marks the
  device gone. A program holding its line is told so on its next call, with a rule, and the kernel goes
  on. Tested in QEMU with `device_del`, as #95 says.
- **D6. Memory for the controller is `dma`-like, and bounded.** (Proposal.) The rings, the device contexts
  and the transfer buffers are memory the controller writes on its own. The `dma` capability is 64 KB on
  `virt` and is shared with virtio and the SD card, which is probably too small for an xHCI with a device
  on it. The proposal is a new region, uncached like `dma` ([`genet.md`](genet.md) explains why), with its
  bound named in `main` and the new ranges in `docs/authority.txt`. Its size and alignment must come from
  the xHCI specification, not from this document (**from memory**: the rings and contexts need 64-byte
  alignment, and a data buffer must not cross a 64 KB boundary).
- **D7. A program is lent a line, not a device.** (Proposal, as the epic says.) A program's row names one
  controller's registers and one region; a line is a handle with a bound (which adapter, which speed). No
  program is lent the controller's registers as a whole.
- **D8. Writing to the arm stays refused.** (**Owner's decision**, as the epic and #98 say.) The serial
  line can carry any byte, so the kernel's bus path (`transact`, as `busbridge` does for the network)
  passes on only packets that read, and refuses a write with its rule until the owner decides who may write,
  under which key and within which limits.

## Refusals

Names are proposals, to be set when the code is written; each refusal has one, as everywhere in the
kernel:

- `usb-no-controller`: no xHCI controller was found on the PCI bus (or the device tree names none).
- `usb-no-device`: nothing is on the port asked for.
- `usb-unsupported-class`: the device is not one of the classes D2 names.
- `usb-timeout`: a transfer did not finish in its time (D4).
- `usb-gone`: the device was taken away (D5).
- `usb-write-refused`: a write to the bus was asked for and refused (D8).

## What QEMU can show, and what only the board can

- **QEMU can show:** PCI enumeration on `virt`, the controller's start, the devices named, bulk transfers
  both ways, the FTDI class (D2a), unplugging, and the bus's read packets against the simulated servos.
- **QEMU cannot show:** a CDC-ACM device at all (the source has none), the CH343's own behaviour, the
  Pi 4's PCIe bridge, the VL805, the Pi 4's real speed, or any hub on a real port.
- **The board can show:** the controller and the adapter on the real port, and the real arm (#97, #98).
  Nothing goes to the board until its image has booted in QEMU ([`load.md`](load.md)).

## What is not known, and what would settle it

- Whether the CH343 takes the standard CDC requests at 1,000,000 baud, or needs its vendor requests:
  Linux's two drivers for the family (**from memory**) and the adapter itself (#98).
- Whether the Pi 4's VL805 is reset by the firmware's mailbox (the tag #97 names), and what the Pi 4's
  device tree says about its ranges: the board's own device tree, read on the board.
- The xHCI register layout and the timing its reset needs: the specification, which is not yet read.

## What was read for this document

- **Read:** QEMU 8.2.2's `hw/usb/dev-serial.c` (Ubuntu noble's source package); the QEMU 8.2.2 device tree
  of `virt` (decoded with `dtc`); `src/kernel.cho` (the device map of the `virt` board); and
  [`pi5.md`](pi5.md), [`drivers.md`](drivers.md), [`netbus.md`](netbus.md), [`network.md`](network.md),
  [`genet.md`](genet.md) and [`ROADMAP.md`](ROADMAP.md) of this repository.
- **Not yet read** (the epic asks for them, and they are needed before #93 is written): the xHCI
  specification; the USB 2.0 specification's chapter on enumeration; the USB CDC PSTN subclass; the Linux
  drivers `cdc_acm.c` and the CH34x family's driver for the CH343.

## #93, as built (2026-12-02)

`src/pci.cho` (the listing and the BAR setting, with `read32`/`write32` on the ECAM), the `pci` command in `shell_with`
(console and owner only: it writes a device's BAR and command register), the PCI windows and the configuration space
mapped as device memory on **virt only** (`memory_map`, `k[1] == 1`), and a `pci` capability cut in `main`.

Measured in QEMU 8.2.2 (`XHCI=1 MACHINE=virt ./test.sh pci`, both backends):

```
device 0: 1b36:0008 class 060000
device 1: 1b36:000d class 0c0330
  memory at 0x10000000, 16384 bytes
  xHCI version 0100, operational registers at 64
```

- Without `XHCI=1`: the same bridge line and `no USB controller on the PCI bus`. On a Pi: `no PCI bus on this board`.
- The version and operational offset are read through the new mapping, so the window is mapped and decoding.
- A second `pci` gives the same lines: re-reading a BAR does not disturb the device.

What the design decided in the build, which the proposals did not say:

- **The capability's bounds.** `narrow` takes the bounds as literals and each source must be a literal superset, so the
  PCI windows went into the remainder of the first cut and the programs' last piece is cut again: `progs` and `pc` are
  split from one literal. The window `0x10000000..0x3eff0000` is cut around the programs' literal `0x2a100000..0x3a100000`,
  so no two pieces share an address. `docs/authority.txt` gained the one line the authority check showed.
- **Addresses.** No firmware gives the windows an address on virt, so the kernel gives a memory BAR the first free
  address from `0x10000000` up, aligned to its size, below `0x2a100000`. One bus (bus 0), one function per device.
- **Not yet.** Bus 1 and beyond, multi-function devices, I/O BARs, 64-bit BARs above 4 GB, and interrupts (the controller
  is polled, D4). The xHCI itself is #94.


## #94, the rings: the design before the kernel code (Rev 1.2c)

Read from xHCI Rev 1.2c (Intel document 868295, the copy the owner supplied). Page numbers are the document's.
Nothing here is built into the kernel yet: the pure parts are `src/xhci_trb.cho` (TRBs, p. 427 to 474) and
`src/xhci_ring.cho` (the producer and consumer cursors, pp. 161 to 170).

### The registers the rings need

Offsets are from the controller's base (its BAR, 0x10000000 on virt). The capability registers give the rest:
DBOFF (p. 353, offset 0x14) is the doorbell array; RTSOFF (p. 354, offset 0x18) is the runtime register set.

| register | where | size | what software writes | page |
|---|---|---|---|---|
| USBCMD | operational + 0x00 | 32 | R/S (bit 0), HCRST (bit 1), INTE (bit 2) | 359 to 362 |
| USBSTS | operational + 0x04 | 32 | HCH (bit 0, read), CNR (bit 11, read); HSE, EINT, HCE RW1C | 363 to 365 |
| CRCR | operational + 0x18 | 64 | the command ring's pointer (bits 63:6) and RCS (bit 0), written while CRR is 0 | 367 to 368 |
| DCBAAP | operational + 0x30 | 64 | the device context base address array (64-byte aligned) | 369 |
| CONFIG | operational + 0x38 | 32 | MaxSlotsEn (bits 7:0), written before R/S | 369 to 370 |
| IMAN (interrupter 0) | runtime + 0x20 | 32 | IE (bit 1); IP (bit 0) is RW1C | 391 |
| ERSTSZ | runtime + 0x28 | 32 | the number of valid ERST entries | 393 |
| ERSTBA | runtime + 0x30 | 64 | the ERST's address (64-byte aligned); writing it starts the event ring | 393 to 394 |
| ERDP | runtime + 0x38 | 64 | the address of the last event TRB processed, bit 3 EHB RW1C | 394 to 395 |
| doorbell 0 | doorbell + 0 | 32 | the command ring: DB Target 0 | 396 |
| doorbell n | doorbell + 4n | 32 | DB Target 1 (control endpoint 0 enqueue update) | 396 |

The order at start (pp. 161, 164, 368): write CONFIG's MaxSlotsEn; CRCR and DCBAAP; ERSTSZ, then ERDP, then ERSTBA
last (ERSTBA starts the event ring state machine); then R/S. Every 64-bit register is written low dword first.

### The structures in memory

- **Command ring:** TRBs of 16 bytes, the last one a Link TRB back to the first (`xhci_ring.producer_next` says
  when). 64-byte aligned (p. 368). A command's data buffer must not cross a page boundary (p. 449).
- **Event ring:** an ERST of 16-byte entries (p. 474): segment base in bits 63:6, which must be 64-byte aligned,
  and the segment size in TRBs, 16 to 4096 (p. 474). One segment is enough to start.
- **Device context base address array:** 64-byte aligned, entry 0 is the scratchpad pointer, entries 1 to MaxSlots
  the device contexts (p. 404; not yet read in full).

### The memory decision (for the owner)

*(Changed at 0.0.96: the real controller asks for 31 scratchpad pages, and the region is 256 KB: see "#97, as built".)*
All of it fits in 64 KB, and it has to be memory the controller reads and writes on its own, so it is device memory
like `dma`, not heap. The layout (`docs/memory.md`, `board/virt.layout`, `board/pi.layout`) has no such room:

- `dma` (0x810000 to 0x820000) is shared with virtio and the SD card, so a ring there would be overwritten by them
  and they by it, whenever both run.
- A new 64 KB region after `dma` would move `stage` up and change the stage bound, which is written in every
  signature that carries it, and the heap start, which is in `docs/memory.md`'s table.
- The heap is normal memory, not device memory, and a controller on a real Pi may not see the CPU's cache.

So the choice is for the owner: **(a)** a new 64 KB region after `dma` in the layout, the stage and heap bounds moved
by it (the change `docs/memory.md` describes for the stage, once more); or **(b)** the top 64 KB of the stage
(an 8 MB stage becomes 8 MB less 64 KB), with the same bound changes. Either is mechanical, and neither is made here.

### Not done, and why

- No kernel code: the region and the bounds are the owner's choice above, and every kernel change is checked only by CI here.
- The Device Context layouts (section 6.2, pp. 406 to 426) and the slot and endpoint states (section 4.5, pp. 82 to 90)
  are not read yet; they are needed for Address Device and the first control transfer.

## #97, the Pi 4's bridge: the design before the code (2026-12-04)

> Nothing here is built and nothing was run on the board. Every fact is **read**: from the device tree file
> `bcm2711-rpi-4-b.dtb` of a Raspberry Pi OS firmware directory (SHA-256 beginning `75761b73`, taken apart with
> `dtc`), from Linux 6.6's `drivers/pci/controller/pcie-brcmstb.c` and `drivers/reset/reset-raspberrypi.c`, or from
> this repository. Linux's files are read as a description of the hardware; no line of them is copied. The file is
> not the one on the board's own card, and the Pi's firmware changes a tree before it hands it on: step 1 below is
> what checks the board against it.

### What #97 is cut into

#97 asks for `usb` naming a plugged device. That needs a slot enabled, an address given and a descriptor read,
which is #94's and is not there: in QEMU the controller halts before it answers Enable Slot. So #97 is two halves:

- **First half, designed here:** the bridge up, the VL805 found behind it, its firmware asked for, the controller
  reset and its ports listed. `usb` already does the last two on QEMU's virt machine.
- **Second half, not designed:** a device named. It waits for #94.

### The hardware (read)

| what | where | from |
|---|---|---|
| the bridge's registers | `0xfd500000`, `0x9310` bytes (bus `0x7d500000`, moved by the parent's `ranges`) | the tree, `pcie@7d500000` |
| memory the processor reaches devices through | processor `0x600000000`, PCI `0xc0000000`, 1 GB | its `ranges` |
| memory a device reaches the board's RAM through | PCI 0 is RAM 0, 3 GB | its `dma-ranges` |
| the VL805 | bus 1, device 0, function 0; reset by the firmware | `pci@0,0`, `usb@0,0`, `resets` |
| the firmware's reset | mailbox tag `0x00030058`, one word: `0x100000` (bus 1 << 20) | `reset-raspberrypi.c` |

The bridge is already inside the memory the kernel maps as peripherals on a Pi 4 (`0xfc000000` up). The window
at `0x600000000` is not: it is above 4 GB.

Registers of the bridge that are used, all 32 bits, from `pcie-brcmstb.c`:

| name there | offset | used for |
|---|---|---|
| `RGR1_SW_INIT_1` | `0x9210` | bit 1 resets the bridge; bit 0 holds the device in reset (PERST#) |
| `MISC_HARD_PCIE_HARD_DEBUG` | `0x4204` | bit 27 cleared: the link's transceiver on |
| `MISC_MISC_CTRL` | `0x4008` | bits 12, 13, 10, 7 set; bits 20, 21 clear (bursts of 128 bytes); bits 27 to 31: the size of RAM a device may reach |
| `MISC_RC_BAR2_CONFIG_LO`, `_HI` | `0x4034`, `0x4038` | where that RAM is on the PCI side, and its size in the low 5 bits |
| `MISC_RC_BAR1_CONFIG_LO`, `BAR3` | `0x402c`, `0x403c` | low 5 bits cleared: two windows not used |
| `MISC_CPU_2_PCIE_MEM_WIN0_LO`, `_HI` | `0x400c`, `0x4010` | the PCI address of the outbound window |
| `MEM_WIN0_BASE_LIMIT`, `BASE_HI`, `LIMIT_HI` | `0x4070`, `0x4080`, `0x4084` | its processor address, in megabytes |
| `RC_CFG_PRIV1_ID_VAL3` | `0x043c` | low 24 bits `0x060400`: the bridge says it is a bridge |
| `RC_CFG_VENDOR_SPECIFIC_REG1` | `0x0188` | bits 2, 3 cleared: little-endian |
| `MISC_PCIE_STATUS` | `0x4068` | bit 7 it is a root; bits 4 and 5 both set is "link up" |
| `MISC_REVISION` | `0x406c` | read and said |
| `EXT_CFG_INDEX`, the data window | `0x9000`, `0x8000` | the configuration space of a device on bus 1 |

The bridge's own configuration space (bus 0, device 0) is the first 4 KB of its registers. A device behind it is
read by writing bus << 20 | device << 15 | function << 12 to the index and reading the 4 KB at `0x8000`.

Not used, and why: the link's speed and its spread clock (`brcm,enable-ssc`, set through the MDIO registers) and
the power-saving bits are left as the reset leaves them; interrupts and MSI are not set up (the controller is
polled, D4). If the link does not come up without one of these, the board says so at step 2.

### The order (what Linux's driver does, in this kernel's words)

1. Bridge in reset (bit 1), device held in reset (bit 0); wait 200 microseconds; bridge out of reset.
2. Transceiver on; wait 200 microseconds.
3. `MISC_CTRL`; the inbound window: PCI 0, 4 GB (3 GB is rounded up to a power of two; the size's code is 17);
   the two unused windows closed.
4. Refused if the status does not say "root".
5. The class set; the outbound window: processor `0x600000000`, PCI `0xc0000000`, 1 GB; little-endian.
6. Device out of reset; wait 100 ms; then up to 100 ms more, looking every 5 ms for "link up". No link: said, and
   nothing after it is done.
7. The bridge's configuration: primary bus 0, secondary and subordinate 1; memory base and limit `0xc0000000` to
   `0xc00fffff`; memory and bus-master on.
8. Bus 1, device 0: vendor, device and class read and said (the VL805 is `1106:3483`, class `0c0330`: **from
   memory**, the board's answer is the check). Its first BAR is sized as `pci.list` sizes one, given PCI
   `0xc0000000`, memory and bus-master on.
9. The firmware told the controller was reset (the tag above), 1 ms waited. A board whose VL805 has its own
   memory chip needs nothing from this; one without it gets the controller's program from the Pi's firmware here.
   Which this board is, is not known.
10. The controller's registers are then at processor `0x600000000`: its version and where its operational
    registers begin are read and said, as on virt. `usb` after that is the code there is: reset, ports.

The controller's rings stay where they are (64 KB after the stage, below 1 GB): PCI 0 is RAM 0, so the addresses
the controller is given are the addresses the kernel uses.

### What changes in this repository

- **`src/pcie.cho`** (new): steps 1 to 9. Authority: the bridge's registers, the firmware's mailbox (which
  `network.cho` already asks), the clock for the waits. Every wait a bounded count.
- **`src/pci.cho`**: `list` on a Pi 4 calls it instead of saying "no PCI bus on this board".
- **`src/xhci.cho`**: the controller's registers are at the address the board gives (`0x10000000` on virt,
  `0x600000000` on the Pi 4), not at one constant.
- **`src/kernel.cho`**: the `pc` and `xh` pieces cut in `main` grow by the bridge's registers and by 4 KB at
  `0x600000000`. `memory_map` maps that gigabyte as device memory on a Pi 4 with one entry of the top table: no new
  table. The file is at 1,994 lines of 2,000, so nothing else goes there.
- **`docs/authority.txt`** changes with them: the kernel reaches `0xfd500000..0xfd509310` and
  `0x600000000..0x600001000`, which it did not. `./authority.sh` is the check.

### The steps on the board, each a kernel run from memory, the card untouched

| step | what | shown when |
|---|---|---|
| 1 | `pci` looks and writes nothing: revision, status, the reset register | three numbers; whether the Pi's firmware left the bridge up is known |
| 2 | order steps 1 to 6 | "link up", or which step stopped it, 5 runs of 5 |
| 3 | order steps 7, 8 | `pci` lists the bridge and `1106:3483` |
| 4 | order steps 9, 10, then `usb` | version and ports; with the hub plugged in, one port says connected, and unplugged it does not |
| 5 | with nothing plugged in the board boots, joins the network and serves SSH as before; `pci` is typed twice | same lines both times |

Before any of them the same image boots in QEMU and says, on the Pi 3 and on virt, what it said before. QEMU's
`raspi4b` is tried too (QEMU 11, on one machine; CI's QEMU has no Pi 4): what it answers at the bridge's address
is not known and is written here when it is.

### What only the board can say

- Whether the Pi's firmware leaves the bridge up and the VL805 with its program (step 1), and whether resetting
  the bridge then loses it until the tag is sent.
- Whether the link comes up with the spread clock and the speed left alone.
- Whether the tag is answered, and how long the controller takes after it. Linux waits 200 microseconds to 1 ms.
- Whether the VL805 halts as QEMU's controller does when #94's code enables a slot. If it does not, the halt is
  QEMU's or this driver's on QEMU, and #94 learns something.

### Not in it

A device named or spoken to (#94, #95); hubs; interrupts; a second device on the bus; the Pi 5, whose USB is
another controller. `pci` stays for the console and an owner's key: it writes registers. Nothing here moves a
servo, and the hub's devices are only ever counted as "a port that says connected".

### For the owner

1. **The board is shared with the Wi-Fi work.** These steps run kernels from memory and change no file of the
   card, but a restart ends a Wi-Fi join, and two sessions cannot use the console at once.
2. **The device tree read is not the board's own file.** Step 1 is the check. If the owner would rather the
   card's file be read first, that is one `hash` on the board.
3. **The hub stays plugged in for step 4 and is unplugged once**, by a person, to see the port change.

## #97, as built: what the board said (2026-12-04, one Pi 4, 0.0.96 run from memory, the card untouched)

`src/pcie.cho` (new, 207 lines) is the order above; `pci.list` calls it on a Pi 4; `xhci.cho` takes the
controller's address from `pci.place`; `kernel.cho` grew by one line (1,995). `docs/authority.txt` changed in two
lines, the two pieces that grew, as the design said.

The first kernel sent, the first `pci` typed, a USB hub with servo adapters and cameras on a blue port:

```
> pci
bridge: revision 00000304 status 00000080 reset 00000001
bridge: link up after 100 ms
bus 0 device 0: 14e42711 class 00060400 (vendor and device in one number, as all here)
bus 1 device 0: 11063483 class 000c0330
  memory at 0x600000000, 4096 bytes
  the firmware was told the controller was reset, and answered
> usb
xHCI 100: 32 slots, 5 ports
reset done
  port 1: connected, speed not reported, powered
  port 2: connected, speed not reported, powered
  port 3: empty, powered
  port 4: empty, powered
  port 5: empty, powered
controller running
```

The same lines came from each kernel sent after it, each after a restart from the card: three runs of three.

| what only the board could say | what it said |
|---|---|
| whether the Pi's firmware leaves the bridge up | it does not: the status says "root" and no link, and the device is held in reset |
| whether the link comes up with the spread clock and the speed left alone | it does, within the first 100 ms that are waited |
| whether the tag is answered | it is. Whether this board needed it is not known: nothing was tried without it |
| what is behind the bridge | `1106:3483`, class `0c0330`, 4,096 bytes of registers: the VL805, as remembered |
| the controller | xHCI 1.00, 32 slots, 5 ports; two say connected with the hub in |
| a second `pci` | "already set up, and left as it is", and the same two devices: nothing is reset twice |
| the network meanwhile | the board kept its address and answered three pings of three |

**What the real controller showed that QEMU's does not**, and what was done (each is #94's):

1. **It says a port changed before it answers a command.** An event of type 34 comes first. The driver reads past
   events that are not the answer; before, the first event was taken for it.
2. **It wants memory the driver did not give it.** Its second parameter word is `fc000031`: 31 scratchpad pages,
   which the specification says a controller is given before it runs. With none, Enable Slot got no answer. 31
   pages are 124 KB and the region the layout kept for the rings was 64 KB. **The owner chose (2026-12-04) to grow
   the region:** it is 256 KB now (`__xhci`, `0x1020000..0x1060000`; the heap starts 192 KB later), the array of
   page addresses is at `+0x4000` and the pages from `+0x5000`, 59 at most. QEMU's controller asks for none.
3. **A reset after the first never finished**, for as long as the board was up: "command 2 status 11". Stopping
   the controller first, as the specification asks, did not change it. Giving it its pages did: the controller had
   been run without them, and that is what it did not come back from.
4. **"speed not reported"** on both connected ports: the speed is read at once after the reset, before the port
   has settled. Not fixed.

With the pages, on the board (the third kernel; a USB keyboard was added to the hub's devices meanwhile):

```
> usb
xHCI 100: 32 slots, 5 ports
reset done
  port 1: connected, speed not reported, powered
  port 2: connected, speed not reported, powered
  port 3: empty, powered
  port 4: empty, powered
  port 5: empty, powered
controller running
  an event of type 34, its first word 1000000 (type 34: a port changed; the port is the word's top byte)
enable slot: slot 1, completion code 1
```

and the same eleven lines from a second `usb`. So the real controller gives a slot, as QEMU's does: #94's next
step (an address for the device, its descriptor) has a board to run on.

**And one fault of this kernel's that the board led to.** The Pi 4's path set the device's bus-master bit, as
Linux does, and the controller ran. The path for QEMU's virt machine never set it, so QEMU's controller was not
allowed to read the rings it was given and stopped with an error: the halt #94 had not explained. With the bit set
(`pci.cho`, one line), in QEMU:

```
controller running
enable slot: slot 1, completion code 1
```

and the same after a second `usb`. CI asserts both now.

**In QEMU:** the Pi 3 and virt say what they said. QEMU's `raspi4b` (QEMU 11, one machine) has nothing at the
bridge's address: `pci` and `usb` typed there end in a fault ("data abort", address `fd504068`), as `net eth` does
on that machine. It boots and does everything else. CI's QEMU has no Pi 4.

**What the design said that was not done, or done otherwise:**

- Step 1 (a kernel that only looks) was not sent alone: every `pci` prints the three numbers before it writes
  anything, and the first line above is them.
- "5 runs of 5" for the link: 3 of 3. A run costs a restart and eight minutes of serial line.
- `pci` does not say the controller's version; `usb` does.
- The hub was not unplugged: nobody was at the board. That a port says "empty" without it is not shown.
- One send of a kernel failed its checksum, because a line was typed at the console while it travelled. The
  kernel refused it and went on, which is what `load` is for.
- The board was restarted from its card three times. A kernel the Wi-Fi work had run from memory (0.0.95) was replaced
  by the first one sent here; the card's own kernel (0.0.92) was not touched and is what the board runs now.

**Not done:** a device named or spoken to (the second half: #94's Address Device and the first descriptor); the
Pi 5; interrupts; anything that moves a servo.

## A device named, and the hubs walked: the design before the code (2026-12-04)

> Built since: see "A device named, as built" below, which also says what building it changed. This section is
> the design as it was written before the code. It is the rest of #94 (an address for a device, its descriptor), #97's second half (the
> board names what is plugged in), and one thing no task of the epic has: hubs. Every fact says where it came
> from: **header** (Linux 6.6's `drivers/usb/host/xhci.h`, read as a description of the controller; no line is
> copied), **measured** (this document, above), or **from memory** (the USB 2.0 specification's chapters 9 and 11,
> not opened in this session: the copy of the xHCI specification the rings were designed from is not on this
> machine). What is from memory is checked by QEMU's devices first and by the board after.

### Why hubs cannot wait

On a Pi 4 the controller's port 1 is not a socket: it is a hub inside the VL805, and the four sockets' USB 2 wires
hang off it (**from memory**; that port 1 says connected with nothing plugged in is not measured: the owner's hub
was never out). The servo adapters are full-speed devices, so they are behind that hub whatever socket they are in, and
on this board behind the owner's hub as well. Without a hub driver the kernel can name two things: the hub inside,
and the owner's hub on the blue socket's fast wires.

### What `usb` will say

```
> usb
xHCI 100: 32 slots, 5 ports
port 1: 2109:3431 class 09, high speed: a hub of 4 ports
  port 1.2: xxxx:xxxx class 09, high speed: a hub of 4 ports
    port 1.2.1: 1a86:55d3 class 02, full speed
    port 1.2.3: xxxx:xxxx class ef, high speed
port 2: xxxx:xxxx class 09, super speed: a hub of 4 ports
```

One line a device: where it is, its vendor and product, its class, its speed. The numbers are the device's own
answer to the standard question (its device descriptor), so they are the numbers `lsusb` prints on any machine.
`2109:3431` and `1a86:55d3` are **from memory** and from this document's first section; the board is the check.

### The order, for one device

1. **Its port is reset.** A root port: bit 4 of its register written, then waited for until the "reset changed"
   bit (21) is set and the port says enabled (bit 1); a fast port (USB 3) trains by itself and is only waited
   for. The change bits are cleared by writing them. Its speed is then bits 10 to 13: 1 full, 2 low, 3 high,
   4 super (**header**). This is also why the ports said "speed not reported": nothing had reset them.
2. **A slot** (Enable Slot, which there is).
3. **Its contexts.** One page for the device's context, whose address goes into the array at the slot's number;
   one page for the input context: the two flags "slot" and "endpoint 0" (bits 0 and 1 of the second word), then
   the slot's context (route, speed in bits 20 to 23, one context entry, the root port in bits 16 to 23 of the
   second word) and endpoint 0's (type 4, three retries, the packet size for the speed: 8 low, 64 high, 512
   super, and 8 for a full-speed device until it says; the address of its ring with the cycle bit) (**header**).
   Contexts are 32 bytes, or 64 when bit 2 of the first capability word says so: both are built.
4. **Address Device** (command 11) with the input context. The controller gives the device its address itself.
5. **The question.** Three transfer TRBs on endpoint 0's ring: setup (type 2, the 8 bytes in the TRB itself, "data
   comes in"), data (type 3, 18 bytes, in), status (type 4, out, with the interrupt bit); the slot's doorbell rung
   with 1; a transfer event (type 32) waited for. The 8 bytes are `80 06 00 01 00 00 12 00`: the device descriptor
   (**from memory**). Completion 1 or 13 (short) is an answer.
6. A full-speed device whose descriptor says a packet size other than 8 is told so (Evaluate Context, command 13)
   before anything else is asked of it.

### A hub

Told apart by class 9. Then, all **from memory** but the context bits:

1. Its first configuration descriptor (9 bytes) for the configuration's number; `SET_CONFIGURATION`.
2. Its hub descriptor (`a0 06 00 29 ...`; type `2a` for a fast hub) for how many ports. A fast hub is told its
   depth (`SET_HUB_DEPTH`).
3. The controller is told the slot is a hub and how many ports it has (Configure Endpoint, command 12, with the
   slot's context alone: bit 26 of its first word, the ports in bits 24 to 31 of its second) (**header**).
4. Each port: power on (`SET_FEATURE` 8), 100 ms; its status (4 bytes); if something is there, reset
   (`SET_FEATURE` 4), waited for through its status, the changes cleared.
5. What is behind it gets the order above, with its **route** (4 bits a hub deep, the port at each) in the slot's
   context, the same root port, and, for a slow or full-speed device behind a high-speed hub, that hub's slot and
   port (the third word of the slot's context) (**header**).

A hub's own interrupt endpoint is not used: `usb` asks each port once. Five hubs deep at most, as USB allows.

### Memory

The region has 64 pages; 5 are the arrays and rings, and the Pi 4's controller takes 31. Of the 28 left: one for
the input context, one for a transfer's data, and two a device (its context, endpoint 0's ring): **13 devices**.
More than that are said ("no room for the device on port ...") and not addressed. Every `usb` resets the
controller and starts over, so nothing is kept between two.

### What changes in this repository

- **`src/xhci_ctx.cho`** (new, pure): the contexts as words in an array, for both sizes. **`src/xhci_trb.cho`**:
  the three transfer TRBs, Configure Endpoint, Evaluate Context, Disable Slot. Both tested on the host against
  vectors a second implementation in Python makes, as the Wi-Fi modules are.
- **`src/usb.cho`** (new): the order, the hub, the lines. `xhci.cho` keeps the controller's start and the rings.
- **`src/kernel.cho`**: no new line. The call of `usb` lends the clock (`cpu`) as well: the waits here are times.
- **Authority**: nothing new. `docs/authority.txt` does not change.

### The steps, each in QEMU's virt machine in CI before the board

| step | what | QEMU shows | the board shows |
|---|---|---|---|
| 1 | the pure parts | host tests | nothing |
| 2 | a device on a root port named | `-device usb-kbd`: QEMU's keyboard, by QEMU's own numbers | the hub inside and the owner's hub, by number |
| 3 | a hub's ports counted and powered | `-device usb-hub`: 8 ports | the hub inside: 4 |
| 4 | devices behind one hub named | a keyboard on `usb-hub`'s port 1 | whatever is in a socket directly |
| 5 | hubs behind hubs | two `usb-hub`s and a `usb-serial` | the two servo adapters, the cameras, the keyboard |

### What it writes to a device

Only what naming it needs: a reset of its port, an address, and for a hub its configuration and its ports' power
and reset. A device that is not a hub is not configured, and no endpoint but 0 is ever used. **The servo adapters'
USB side is reset; nothing is sent down the servo bus**, and nothing can be: no serial line exists here yet (#95).

### What only the board can say

- Whether the hub inside the VL805 behaves as a hub behind port 1, and its numbers.
- Whether full-speed devices behind high-speed hubs answer with the hub's slot and port in their context.
- Whether the owner's hub is two hubs (one on each kind of wire), as USB 3 hubs are (**from memory**).
- How long a port's reset takes on real devices; QEMU's take none.

### Not in it

A serial line (#95); a device configured; interrupts; unplugging while `usb` runs; isochronous anything; the
keyboard's keys.

### For the owner

1. **Thirteen devices** is what the region holds. If the hub's devices are more, the region grows again or
   devices that are not hubs give their slot back once named.
2. **The specification is not on this machine.** The facts marked "from memory" are checked by QEMU and the board
   and by nothing else until a copy is read.
3. **The numbers are compared with `lsusb`** by plugging the hub into another machine once. A person does that.

## A device named, as built (2026-12-04, 0.0.97; QEMU on every change, and one Pi 4, the kernel run from memory, the card untouched)

### What `usb` says on the board

The Pi 4 with the owner's hub on a blue socket (two servo adapters and two cameras on the hub) and a keyboard in
another socket:

```
> usb
xHCI 100: 32 slots, 5 ports
reset done
controller running
port 1: 2109:3431 class 09, high speed: a hub of 4 ports
  port 1.1: 05e3:0610 class 09, high speed: a hub of 4 ports
    port 1.1.1: 05a3:9230 class ef, high speed
    port 1.1.2: 1a86:55d3 class 02, full speed
    port 1.1.3: 05a3:9230 class ef, high speed
    port 1.1.4: 1a86:55d3 class 02, full speed
  port 1.4: 36b0:3006 class 00, full speed
port 2: 05e3:0626 class 09, super speed: a hub of 4 ports
port 3: empty
port 4: empty
port 5: empty
```

**Measured**, three runs with the same lines:

- **The two servo adapters are named**: `1a86:55d3`, class 02, full speed, the number this document's first section
  has for them. They are two hubs from the controller.
- Port 1 is the hub inside the controller's chip, `2109:3431`, with the four sockets' slower wires: what the design
  had from memory. The owner's hub is two hubs, `05e3:0610` on those wires and `05e3:0626` on the fast ones (port
  2), with nothing on the fast one.
- A full-speed device behind a high-speed hub answers with that hub's slot and port in its context: the adapters
  and the keyboard do.
- One run is 20 commands and 74 control transfers, every one answered with success, in **1.45 s**, of which 0.6 s
  are waits the code makes (200 ms after the controller starts, 200 ms after each hub's ports are powered). A
  port's reset was over within 50 ms each time.
- Eight devices have a slot; the region has room for 13.

### In QEMU, in CI

`XHCI=1 USBDEV='...' MACHINE=virt ./test.sh pci usb usb`: three of QEMU's hubs in a row, a keyboard, two
tablets, a disk and a network card, each named twice by QEMU's own numbers, where it is and its speed; and with
nothing plugged in, eight ports that say `empty`. The host tests are `tests/xhci_trb_test.cho` (10) and
`tests/xhci_ctx_test.cho` (7), against the numbers of `tests/usb/oracle.py`.

### What building it changed

- **An event is read last word first.** The first two kernels on the board named some devices and not others,
  differently each run. `usb trace` showed why: events with the "new" bit set and the three words before it
  still empty. The kernel read the four words in order while the controller was writing them. Now the last word
  is read until it says the event is new, and only then the event. QEMU writes an event at once, so QEMU could
  not show this.
- **Each command's answer is the event that names that command**, not the next one.
- **`usb trace`** prints every command, control transfer and event of the run with its time in milliseconds, and
  each reset of one of the controller's ports. It is what found the line above.
- **A second way to address a device** is there and was never taken on the board: reset again, a slot with no
  address sent, the first 8 bytes of the descriptor asked at address 0, another reset, then the address. It was
  written when the hub inside looked as if it refused the short way; that was the reading above. It runs in QEMU
  only when the source is changed to force it (done once, by hand; CI does not).
- A full-speed device is asked the first 8 bytes of its descriptor before the whole, since its packet size is in
  them. The keyboard's is not 8, and the controller took the new size.
- `usb` still prints `reset done` and `controller running`, and says `empty` for a port of the controller with
  nothing on it. A hub's empty ports are not listed.
- The Enable Slot line of 0.0.96 is gone; the event ring is 256 events and the whole region is emptied at each
  `usb`.

### Not done, and said so

- **Nobody unplugged anything.** A port of a hub going empty, or a device that appears, was not shown on the board.
- **The numbers were not compared with `lsusb`** on another machine. A person does that.
- **No device was refused or broken**: a device that does not answer, a hub five deep, a fourteenth device and a
  low-speed device are code that has not run on a real one. QEMU ran none of them either.
- A hub's 16th port and beyond are not asked.
- Nothing on the hub's fast side: a super-speed device behind a super-speed hub was not seen.
- `usb` takes no interrupt and keeps nothing: what is plugged in later is seen by the next `usb`.
- No serial line (#95): the adapters are named and nothing is said to them after their descriptor.
- The LLVM backend was run in QEMU; the board ran the native one.
- QEMU's Pi 4 has no bridge: `usb` there faults, as `net eth` does.


## Endpoints, and a controller that stays: the design before the code (2026-12-04)

> Nothing here is built. It is what the arms' serial line (#95) and the keyboard ([`keyboard.md`](keyboard.md),
> PR 170) both stand on, and neither of them: no key is decoded here and no servo packet is made here. The
> keyboard design asks for it as requests S0 to S5 (its section 4); this section answers them, and its two
> questions. Facts are marked as before: **header** (Linux 6.6's `xhci.h`, read as a description), **measured**,
> **from memory**.

### What is missing today

`usb` resets the controller, names what is plugged in, and forgets: nothing is kept, no device but a hub is
configured, and endpoint 0 is the only endpoint. A keyboard's reports come on an interrupt endpoint; a serial
adapter's bytes go and come on two bulk endpoints.

### What is built here

1. **The controller is left running and what `usb` found is kept** (S0). The state of a run (the rings' places,
   each slot's device) is written into two pages of the region the controller already has, so no word of the
   kernel's own state is needed and `kernel.cho` grows by no line. A later command reads it back. `usb` itself
   still starts over: reset, name, keep.
2. **A device's configuration, whole** (S1): 9 bytes for the length, then all of it, copied into the caller's
   slice (1,024 bytes at most).
3. **Configure and open** (S2), one request: `SET_CONFIGURATION`, then Configure Endpoint (command 12) with one
   endpoint coming in (interrupt or bulk) and, when asked, one bulk endpoint going out. An endpoint's context:
   its type in bits 5:3 of the second word (2 bulk out, 6 bulk in, 7 interrupt in), three tries, its packet
   size, its ring, and for an interrupt endpoint its interval in bits 23:16 of the first word (**header**). The
   interval is a power of two of 125 µs: a high-speed descriptor's value less one; a full- or low-speed one's
   milliseconds turned to that scale, between 3 and 10 (**from memory**, xHCI 6.2.3.6; the keyboard design's H3
   says the same and one of the two will go). The slot's context is given the highest endpoint's number.
4. **A control request with no data, or with up to 8 bytes out** (S3). Their first question: a data stage going
   out does not exist today; it is built here (the bytes are put in the data page before the three TRBs).
   A stall is an answer and is said; the endpoint is then put right (Reset Endpoint, command 14, and Set TR
   Dequeue Pointer, command 16) so the next request is heard (**header**; **from memory** that a control
   endpoint needs both).
5. **What came in, if anything did** (S4): never waits. One transfer (a Normal TRB, type 1, with "interrupt on
   short packet") is kept asked on the endpoint's ring; when its event has come the bytes are copied to the
   caller's slice, the count is what was asked less what the event says was left, and another is asked.
6. **Bytes out** on the bulk endpoint, waited for a stated time, and **bytes in waited for** a stated time (the
   same as 5 with a wait): what a serial line needs.
7. **Every event goes to its own box.** Today an event that is not the one waited for is dropped. With two
   devices asked at once that loses a report. Each transfer event is put in the box of its slot and endpoint
   (endpoint 0, in, out); whoever waits looks in its box.

Their second question: `usb.cho` walks no descriptor (a hub's port count is one byte at a fixed place), so
`usb_desc` repeats nothing and stays. The serial side needs one small walk of its own (the first bulk endpoint
each way), in `src/usb_cfg.cho`, pure.

**Gone** (S5) is not built: a device unplugged behind a hub answers with the controller's error (a transaction
error), not with "gone". A `usb` says what is there now.

### Two commands to show it, neither a feature

- **`usb read <place> [seconds]`**: the device at `<place>` (as `usb` prints it: `1.4`) is configured, its first
  interrupt endpoint coming in is opened, and each thing that comes is printed as bytes for that long (5 s
  unless said). A keyboard prints 8 bytes a key change. It decodes nothing.
- **`usb ping <place> <id>`**: for a serial adapter (class 02, CDC): its line set to 1,000,000 bits a second, 8
  bits, no parity (`SET_LINE_CODING`, **from memory**, CDC PSTN 6.3.10), its two bulk endpoints opened, **one ping
  packet** for that servo sent (`feetech.ping`, the six bytes `servo scan` already sends on the other bus), and
  what comes back in 100 ms printed as bytes. **A ping moves nothing and writes nothing to a servo.** No other
  packet can be typed: the command takes an id, not bytes.

### Memory

Of the region's 64 pages the controller's own take 5 and the Pi 4's scratchpad 31. Of the 28 left: 2 for the
kept state, 1 input context, 1 data page; then pages are handed out as asked: 2 a device (its context,
endpoint 0's ring) and 1 for each further endpoint's ring. The board today: 8 devices (16), a keyboard's
endpoint (1), two adapters' two each (4): 21 of 24. **Twelve devices** at most now, not thirteen. When the pages
are out it is said and the device or endpoint is not opened.

### What changes in this repository

- `src/xhci_ctx.cho`, `src/xhci_trb.cho`: an endpoint's context, its number and interval; the Normal TRB and
  the two commands that put a stalled endpoint right. `src/usb_cfg.cho` (new, pure): the first endpoint of a
  kind in a configuration. Host tests against `tests/usb/oracle.py`.
- `src/usb.cho`: the kept state, the boxes, the data stage out.
- `src/usb_dev.cho` (new): the requests above as functions a class driver calls, and the two commands.
- `src/kernel.cho`: one line changed (the `usb` line passes the rest of what was typed), none added.
- Authority: nothing new.

### Shown in QEMU before the board

A keyboard's reports, with keys pressed through QEMU's monitor; a serial device's bytes out, into a file QEMU
writes. The board then: the keyboard's reports with a person pressing keys, and a ping down each adapter.

### Not in it

A key decoded or typed at the console (PR 170); `servo scan` over USB (#95: it needs the bus's timing and the
echo of a half-duplex line looked at); isochronous anything (a camera); interrupts; unplugging seen as it
happens; two endpoints coming in on one device; streams.

### For the owner

1. **A ping is sent down a real adapter** by `usb ping`. It is the packet `servo scan` sends today and it cannot
   move a servo; nothing else can be sent from the console.
2. **Twelve devices**, and pages for about eight endpoints, is what the region holds. More needs the region to
   grow again.

## Endpoints, as built (2026-12-04, 0.0.99; QEMU on every change, and one Pi 4, the kernel run from memory, the card untouched)

What the design above says is built as it says, with the changes listed under "What building it changed".

**For a class driver** (`src/usb_dev.cho`; every one takes the controller's piece and the kernel's state, and
answers 0 or more, or a refusal: -1 nothing is kept, -2 no such device or endpoint, -3 no room, -10 no answer in
time, -14 an error on the wire, -16 a stall):

| | |
|---|---|
| `slot_at(root, depth, route)`, `what(slot, which)` | the device at a place; its speed, class, vendor and product |
| `configuration(slot, out, room)` | its configuration, whole, copied out (S1; up to the data page, 4,096 bytes, since #197) |
| `open(slot, value, address, attributes, packet, said, out_address, out_packet)` | configured, one endpoint in and, when asked, one bulk endpoint out (S2) |
| `request(slot, kind, what, value, index, data, n)` | a control request, with bytes going out when `n` is not 0 (S3; 64 at most since #197) |
| `answer(slot, kind, what, value, index, out, n)` | a control request whose data comes in: the count that came (#197, docs/uvc.md) |
| `receive(slot, out, room, us)` | what came on the endpoint in; `us` 0 never waits (S4) |
| `send(slot, data, n, us)` | bytes out |

The keyboard design's two questions: a data stage going out exists (`request`); and `usb_desc.cho` repeats nothing
of `usb.cho`, which walks no configuration (`usb_cfg.cho` finds one endpoint of a kind and no more).

**Two commands**, which are the proof and not the drivers: `usb read <place> [seconds] [hid]` opens a device's first
interrupt endpoint and prints each report as bytes; `usb ping <place> <id>` sets a serial adapter's line, sends one
ping (the packet `servo scan` sends: it reads, it moves nothing) and prints what comes back in 100 ms. Nothing
else can be sent from the console.

### In QEMU (CI, both backends)

- A keyboard, keys pressed through QEMU's monitor: `a`, `b` and shift with `c` come as eight reports of 8 bytes,
  the press and the release of each.
- A serial device with a script on its far end that answers a ping as a servo does: the ping goes out and the
  answer comes back, behind the two status bytes QEMU's device puts first. That device refuses the request that
  sets the line (a stall); the endpoint is put right and the next request is answered.
- `usb read` before `usb`: "no device is kept at that place". The Pi 3 and QEMU's Pi 4: as before.

### On the Pi 4

`usb` names the same nine devices as 0.0.97 did, twice in a row, and the controller is left running between
commands.

```
> usb ping 1.1.2 1
the line: 1000000 bits a second, 8 bits, no parity
sent: ff ff 01 02 01 fb
came: ff ff 01 02 00 fc
```

- **Every servo answered, first try**: ids 1 to 7 on the adapter at 1.1.2 and ids 1 to 6 on the one at 1.1.4,
  each with its own id, no error bit and a right checksum. Id 7 on the second: "nothing in 100 ms", which is what
  an id nobody holds should give. Thirteen pings, thirteen answers.
- **The adapter does not give back what was sent**: only the servo's six bytes came. `servo scan` over USB (#95)
  has no echo to drop on these adapters.
- **The keyboard** (1.4, three interfaces; the first is a boot keyboard, endpoint 81, 8 bytes, every 1 ms).
  Opened and read as it is: **0 reports in 10 s with keys pressed**, the endpoint running and no error. Asked
  first for no idle reports and for the boot protocol (`usb read 1.4 10 hid`: the HID class's SET_IDLE 0 and
  SET_PROTOCOL 0, both taken): **187 reports of 8 bytes in 10 s**, up to four keys held in one, each release
  seen. So this keyboard says nothing on its first interface until asked, and **a keyboard driver must send
  both requests** (which of the two it needed was not separated). QEMU's keyboard answers without them.
- Interrupt transfers to a full-speed device behind the board's own hub work, as bulk and control did.
- `usb read` now prints the device's configuration and, at the end, the endpoint's context and the
  controller's status: that is how the silence was told apart from an endpoint that had stopped.
- A camera asked for a ping is refused before anything is sent: its configuration is longer than 1,024 bytes.
  (0.0.99 on the board said "no room" for that; the sentence was made plain after the run.)

### What building it changed

- **A device takes one endpoint in and one out**, opened once: a second `open` of the same device gives the
  endpoints already there. A device with two interfaces to read (a keyboard with a second report) is not served.
- **The trace is not kept between commands**: it is `usb trace`'s own run.
- **The line is set with the CDC class's requests** only. An adapter of another maker's own protocol (FTDI,
  CP210x, CH340 without CDC) would open and stay at its own speed; the arms' adapters are CDC.

### Not done, and said so

- Anything unplugged while the controller runs (it is seen at the next `usb`).
- `servo scan`, `servo pos` and `arm` still go through the mini UART or the second board: #95 puts them on these
  two functions. Timing of an answer was not measured: the 100 ms is a wait, not a result.
- One board, one hub, two adapters of one kind. The card still holds 0.0.92.

## #95, the arms' bus over USB: the design before the code (2026-12-05)

> Nothing here is built. It joins what cancho-robot gave this kernel (the codec, calibration, kinematics and the
> safety core's judgement, vendored unchanged) to the adapters the Pi 4 now reaches. It reads; it sends nothing
> that moves a servo, and `feetech_write.cho` is still not in this repository.

### What there is

`servo scan`, `servo pos`, `arm pose` and `arm check` end in one function, `transact`: a packet out, the servo's
status packet in, decoded by `feetech.decode`. It has two ways to the bus: the mini UART (which on a Pi 4 is the
console's pins, so no arm is there) and another machine over the network (`net bus`, docs/netbus.md). The arms on
the owner's bench are read through that second machine. Since 0.0.99 a ping goes down each arm's own USB adapter.

### What is built here

1. **A third way to the bus, chosen by a person**: `usb bus <place>` checks that the device there is a serial
   adapter, sets its line (1,000,000 bits a second, 8 bits, no parity), opens its two endpoints and keeps its
   slot as the servo bus. `usb bus off` forgets it. `usb` (which resets the controller) forgets it too, and
   says nothing: the place may hold another device afterwards.
2. **`transact` asks the USB driver first.** When a bus is kept, the packet goes out on the adapter's endpoint
   and what comes back is given to `feetech.decode` as it comes, until it answers or the time is up. Nothing
   else of the four commands changes: the same packets, the same calibration, the same judgement.
3. **One bus at a time.** The two arms are two adapters; the commands read the one chosen. Which arm an adapter
   holds is told by the servos' own registers and not by the place (cancho-robot's rule); the kernel's table of
   spans is still the left arm's.

### Where it is kept

The slot is one word of the state the USB driver already keeps in the controller's region: no word of the
kernel's own state. `kernel.cho` gains the controller's piece in the signatures of the five functions and of the
function that runs a command, and three lines in `transact`; two blank lines go, so it stays under 2,000.

### What a packet is, still

Only what `feetech.cho` builds: PING, READ, SYNC READ. `usb_dev.exchange` takes bytes, so the guarantee is the
one the UART path has: the kernel links no function that builds a packet that writes.

### Shown in QEMU before the board

QEMU's serial device with the script that answers as servos do, extended to answer READ of the position
register: `usb bus 5`, then `servo scan`, `servo pos`, `arm pose`. The two status bytes QEMU's device puts first
are dropped by `feetech.decode`'s search for the header, or the test says they are not.

Then the board: `usb bus 1.1.2`, `servo scan`, `servo pos`, `arm pose`, `arm check`; the same for `1.1.4`.

### Not in it

Both arms at once; the arm told from its registers; a timing measurement worth the name; anything that writes.

## #95, as built (2026-12-05, 0.0.100; QEMU on every change, and one Pi 4, the kernel run from memory, the card untouched)

Built as designed above. `usb bus <place>` names an adapter as the servo bus; `transact` asks the USB driver
first; `usb bus off` and `usb` forget it. `kernel.cho` is 1,997 lines.

### In QEMU (CI, both backends)

QEMU's serial device, its far end answering as servos 1 to 6 (`tests/usb/peer.py`): `servo scan` finds six and
gets no answer from 7 and 8; `servo pos` reads the six positions the script holds; `arm pose` computes from them
the pose the UART path computes from the same ticks. A keyboard named as a bus is refused. Before a bus is named
and after `usb bus off` the commands say what they said before. The mini UART's simulated bus (`SERVOS=1`) still
answers as it did.

### On the Pi 4, two real SO-101 arms

```
> usb bus 1.1.4
the line: 1000000 bits a second, 8 bits, no parity
the servo bus is this adapter: servo scan, servo pos, arm pose and arm check read it
> servo scan
servo 1: present
  ...
servo 6: present
servo 7: no answer
servo 8: no answer
6 servos found
> arm pose
joint 1: -27164 mdeg
  ...
gripper at x 128280 y 53383 z 287876 um
> arm check 0 0 0 0 0
approved, slowed to 9 per mille of the step
goals: -26918 -89901 94605 -73741 -117821 mdeg
nothing was sent
```

- **The adapter at 1.1.4**: servos 1 to 6, none at 7 and 8. **The adapter at 1.1.2**: servos 1 to 8 (an arm and
  the two servos of the tower). All six positions read on each, first try; a pose and a judgement from each.
- **Every command, both arms, no failed read**: 16 pings, 12 position reads for `servo pos`, 12 for `arm pose`,
  12 for `arm check`. That is 52 exchanges, not a measurement of reliability.
- So the Pi 4 reads the arms with no second board between: `net bus` and the Pi 5's bridge are no longer the
  only way.

### What this does not show

- **The poses are not checked against anything.** The kernel's table of spans is the left arm's calibration, used
  for both adapters; which adapter holds which arm was not told from the servos' registers, and no other program
  read the same arms at the same moment to compare. The ticks are the servos'; the degrees and the gripper's
  place are right only for the arm whose calibration that is.
- **No timing.** An exchange was given 20 ms and never ran out of it; how long one takes was not measured.
- **Nothing moves.** The kernel links no function that builds a packet that writes. `arm check` judges and says
  "nothing was sent".
- One bus at a time; one board; the card still holds 0.0.92.

## The positions, checked against a second reader (2026-12-05; one Pi 4 with 0.0.100, one Pi 5, both arms)

The question was whether the ticks `servo pos` prints are the servos' or something this kernel's USB path makes of
them. The arms were left where they lay, with no torque, and read from two machines one after the other.

- **First, the Pi 4**: `usb bus <place>` and `servo pos` for each adapter, twice, three seconds apart.
- **Then the adapters were moved by hand to a Pi 5** running Linux, and read by `tests/usb/readarm.py`, twice, two
  seconds apart. That script is on pyserial and shares no code with this kernel or with cancho-robot: it builds
  the packet, sums it and frames the answer itself. It can build a ping and a read of register 56 and refuses
  any other instruction.

| servo | adapter at 1.1.2, Pi 4 | the same, Pi 5 | adapter at 1.1.4, Pi 4 | the same, Pi 5 |
|---|---|---|---|---|
| 1 | 1929 | 1929 | 1863 | 1863 |
| 2 | 456 | 456 | 1054 | 1054 |
| 3 | 3034 | 3034 | 3057 | 3057 |
| 4 | 1080 | 1080 | 2070 | 2070 |
| 5 | 2146 | 2146 | 695 | 695 |
| 6 | 2066 | 2066 | 2052 | 2052 |

Twelve of twelve the same tick, and each machine's two readings the same as each other. The Pi 5 also read the
first adapter's servos 7 and 8 (1464 and 3182), which `servo pos` does not ask for, and got no answer from 7 and 8
on the second, as `servo scan` on the Pi 4 had said.

**What this shows.** The position this kernel prints is the one the servo gives: the codec, the adapter's line and
the xHCI path add and lose nothing for this register.

**What it does not show.**

- **Not at the same moment.** Minutes and a move of two plugs lay between the readings. Arms that do not move give
  the same tick; a reading that was late or that belonged to another servo's question would not have shown here
  unless it also changed the number.
- **One pose of each arm**, so nothing about ticks near 0 or 4095, or a servo that turns.
- **Not the degrees and not the gripper's place.** `arm pose` still uses the left arm's spans for both adapters.
  Each arm needs its own table, and then a pose measured another way.
- The script was tested without hardware for its two packets and its framing, and then against these twelve
  servos; nothing else.

## The whole robot on its two buses (2026-12-05; designed, then built as 0.0.102, QEMU only)

### What the second reader found

The same day, the same script's packets asked ids 1 to 20 on each adapter from the Pi 5 for the model (register
3), the mode (33), the position (56) and the speed (58). Reads only.

| adapter | ids that answer | mode | what they are |
|---|---|---|---|
| the one at 1.1.2 on the Pi 4 | 1 to 6 | 0, goes to a place | the **left** arm: its owner moved it and these six changed |
| | 7 and 8 | 0 | the tower's two |
| the one at 1.1.4 | 1 to 6 | 0 | the right arm |
| | 9 and 10 | 1, turns at a speed | the two wheels; torque off, the speed asked for 0 |

All eighteen are model 777. `servo scan` stopped at id 8, so this kernel had never seen a wheel; `servo pos`
stopped at 6, so it had never read the tower's two.

### The design

- **`servo scan` asks ids 1 to 12.** For each one present it reads the mode, one byte at register 33, and says
  `present, a wheel` when it is 1. A servo whose mode is 0, or that does not answer that read, is `present` as
  before. The mode is the servo's own word: nothing in the kernel says which id is a wheel.
- **`servo pos` asks 1 to 12.** 1 to 6 are an arm and are printed whether they answer or not, as before; 7 to 12
  are printed only when they answer.
- **Nothing else changes.** `arm pose` and `arm check` read 1 to 6. No new packet: a ping and a read are what
  `feetech.cho` has, and `board/busbridge.py` already passes both. Twelve and not 253, because each id that is
  silent costs its 20 ms and the bridge's.
- **A wheel has no pose.** Its position is a place in a turn, not an angle of the robot; what is useful of a wheel
  (its speed, and that it stops) belongs with the safety core's side that sends, which does not exist.

### As built

`servo_scan` and `servo_pos` became one function of `src/kernel.cho`, `servo_list`, which left the file at 1,984
lines. In QEMU, both backends: `tests/usb/peer.py` now answers as 1 to 6 and as two wheels at 9 and 10. The scan
says `8 servos found`, `servo 9: present, a wheel`, and `servo pos` adds `servo 9: position 2090` and
`servo 10: position 2100`; 7, 8, 11 and 12 are `no answer` in the scan and absent from the positions. The second
serial port's six simulated servos and the bridge's six made-up ones give what they gave, with four more
`no answer` lines.

**Not done.** Not run on the board: the adapters were on the Pi 5 when this was built. The speed of a wheel is
not read. Which adapter is which arm is known to a person and to this page, not to the kernel: `arm pose` still
uses the left arm's spans for both.

## An arm brings its own ranges (2026-12-05; designed, then built as 0.0.103, QEMU only)

### What was found

`arm pose` turns ticks into degrees with the middle of each joint's range, and `arm check` takes the ends of the
ranges as the joints' limits. The ranges were a table in `src/kernel.cho`, copied from cancho-robot's
`tests/fixtures/calibration/xle_left.json`, and used for whichever adapter was the bus.

The second reader asked both arms for registers 9 to 12, where a calibration leaves the lowest and highest tick
a servo may go to. Reads only.

| joint | the adapter with the tower's two | the adapter with the wheels | the kernel's table |
|---|---|---|---|
| 1 | 771 to 3065 | 884 to 3460 | 884 to 3460 |
| 2 | 428 to 2752 | 1056 to 3116 | 1056 to 3116 |
| 3 | 836 to 3053 | 885 to 3057 | 885 to 3057 |
| 4 | 896 to 3206 | 2060 to 3773 | 2060 to 3773 |
| 5 | 448 to 3648 | 0 to 4095 | 0 to 4095 |

So the table was one arm's, number for number, and that arm is the one on the wheels' adapter. Its owner moved
the other arm as "the left". Either the file's name or the word is the other way round; this page does not say
which. What it shows is that every pose printed for the adapter at 1.1.2 used the other arm's ranges.

### The design

- **`read_joints` asks each servo for its range before its position**: one read of four bytes at register 9, then
  the two bytes at 56 as before. The degrees are computed from that servo's own range. Ten exchanges for a pose
  where there were five.
- **`arm pose` says the range beside each angle**, so what was believed can be read off the console.
- **`arm check` takes its limits from the same ranges**, as it took them from the table.
- **A range that is empty, backwards or past tick 4095 is refused**: the joint is named, and no pose and no
  verdict is computed. A range that is wrong and plausible is believed: the kernel cannot tell.
- **The table leaves the kernel.** Nothing in it knows which arm an adapter is.
- No new packet: a read. `board/busbridge.py` passes it as it is.

**What this decides and what it leaves.** For a pose that is only printed, the servo's word is enough. Whether
limits that guard a motion may come from a register that anything able to write the bus could change is a
question for the safety core's side that sends, in cancho-robot, and is not answered here. Nothing moves today.
`arm check` still uses one mount, the one the table's arm has in cancho-robot's tests, for both adapters.

### As built

`span_min` and `span_max` are gone and `arm_pose` goes through `read_joints`, as `arm_check` did:
`src/kernel.cho` is at 1,964 lines. The three far ends the tests have (`sim/servos.cho` on the second serial
port, `board/busbridge.py --fake`, `tests/usb/peer.py`) now hold the old table's numbers in registers 9 to 12, so
every pose and every verdict CI compares is the number it was: the sixteen lines `build/expect` computes on the
host, the pose over the bridge, `joint 1: -14241 mdeg` and the gripper's place over USB. New in CI: the range
said beside the angle, and `USBSERVO=bad`, a far end whose servo 3 holds 3057 to 885: joints 1 and 2 are said,
`joint 3: the range the servo holds is not usable`, and nothing after it, for `arm pose` and for `arm check`.

**Not done.** Not run on the board. A real arm's pose is still not measured another way. The gripper, servo 6,
is not part of a pose and its range is not read. How long ten exchanges take was not timed.

