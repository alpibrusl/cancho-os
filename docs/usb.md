# USB, as little as reaches the servo bus

> **Status: design accepted (2026-12-02, the owner chose the proposals); #93 built** (see "#93, as built" at the end).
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
| #97 | the Pi 4's PCIe bridge and VL805 controller | the real board only |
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

## #94 status and handoff (2026-12-04)

**Built and passing in CI (QEMU virt, both backends):** the PCI scan finds the controller (`1b36:000d`, 16 KB BAR at
`0x10000000`); its reset finishes; its eight ports are listed; the rings are in the region `__xhci` and the controller is
started on them (CONFIG, DCBAAP, CRCR, the event ring's segment table, then Run/Stop). The pure modules `xhci_trb` and
`xhci_ring` pass their tests.

**Not working:** Enable Slot. After Run/Stop the controller sets HCE (USBSTS bit 12, `usbsts 1000`) and writes no
event. Measured in CI: the event ring is empty (`ev3 0`), the command ring pointer is held (`crcr 41021001`), the dequeue
pointer is where the driver put it (`erdp 41022000`), and HCSPARAMS2 asks for no scratchpad buffers (`hcsparams2 f`).
Read from QEMU 8.2.2's `hw/usb/hcd-xhci.c`: HCE is set only through `xhci_die()`, which the DMA reads and writes and
the event-ring and segment-table checks call. The register offsets and the start-up order were checked against section
4.2; they match. Measured in CI on the last PR (2026-12-04, both backends): before Run/Stop `usbsts 1001` (halted,
no error), after it `usbsts 1000` (running, HCE set). So the ring setup is not refused: the controller fails once it
starts running. What is not known: what the model does on Run/Stop that sets HCE; `xhci_die` is the only setter.

**The workflow does not assert Enable Slot** until it works. The usb step checks the version, the reset and the ports.

**The next step is the Pi 4 (#97):** the Pi 4's USB is behind a VL805 PCIe bridge, so the first board steps are PCIe and
the bridge's answer, each checked on the board by the owner (one board, one session, serial link). QEMU's xHCI model is
not a reliable judge of the driver beyond what is listed above.
