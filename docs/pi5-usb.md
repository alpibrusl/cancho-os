# The Pi 5's USB

> **Status: decided 2026-12-09; the first step built 2026-12-15 (section 7), not yet run on the board.** The owner asked: "will USB work on the Pi 5 as on the Pi 4?" Mostly,
> yes. Everything above the controller is the Pi 4's: the xHCI rings, the hubs, the keyboard, the camera and the servo
> adapters. What is new is the controller underneath, and the addresses it is given. The four decisions are section 5,
> all taken as recommended.

## 1. What there is

- **On a Pi 4 the USB controller is a VL805** behind the BCM2711's PCIe bridge ([`usb.md`](usb.md)):
  - `pcie.cho` brings the link up and the firmware loads the VL805's program;
  - `xhci.cho` and `usb.cho` drive it as a plain xHCI;
  - above them are the hubs, `usb_kbd.cho`, the camera (`usb-isoch.md`, `uvc.md`) and the servo adapters.
- **On a Pi 5 there is no USB.** [`pi5.md`](pi5.md) says why the servo bus is missing there: the adapters are USB
  devices behind RP1.
- **RP1 is already reached**: `bcm2712_pcie.cho` opens it at start for the header console and the Ethernet, and its 4
  MB of registers are mapped at `0x1f_0000_0000`.

## 2. The facts

Read under Linux on the bench's Pi 5, 2026-12-09, from `/proc/device-tree`, `dmesg` and `lsusb`. Nothing was
written.

- **Two controllers inside RP1**, both `snps,dwc3` (Synopsys DWC3), `dr_mode` host:
  - `usb@200000` at RP1 `0x4020_0000`, so CPU `0x1f_0020_0000`, 1 MB;
  - `usb@300000` at RP1 `0x4030_0000`, so CPU `0x1f_0030_0000`, 1 MB.
  - Both lie inside the 4 MB of RP1 the kernel already maps.
- **Each is an xHCI with two USB 2 ports and one USB 3 port.**
  - Linux's `hcc params` are `0x0240fe6d`; bit 0 says the controller takes 64-bit addresses.
  - The xHCI version is 1.10.
- **No PHY, clock or reset** is named in the device tree for either. RP1's own firmware and the Pi's firmware have
  set them up before Linux starts.
- **What is plugged in on the bench**:
  - the first controller has a keyboard;
  - the second has a two-port FTDI serial adapter and a UVC camera.
- **The DMA address of RAM**: RP1's devices reach the Pi's RAM through the same inbound window the Ethernet uses. A
  RAM address `a` is `0x10_0000_0000 + a` for them ([`pi5-ethernet.md`](pi5-ethernet.md)).
  - On a Pi 4 the VL805 sees RAM at its own address.
  - So every address `xhci.cho` hands to the controller is wrong on a Pi 5 by that much: the context array, the
    rings and the data buffers.

**Linux's order**, from `drivers/usb/dwc3/core.c`, `core.h` and `host.c` (`rpi-6.12.y`, 2026-12-09). The DWC3's
own registers start at `+0xc100`. The xHCI's are at `+0`, as on any xHCI.

1. **The PHYs**: `GUSB2PHYCFG` (`+0xc200`) and `GUSB3PIPECTL` (`+0xc2c0`), set from the device tree.
   - `snps,dis_rxdet_inp3_quirk` is one bit of the USB 3 one.
2. **No core soft reset in host mode.** `dwc3_core_soft_reset` returns at once: the xHCI's own reset (HCRST) does it,
   and `xhci.cho` already does HCRST.
3. **`GCTL`** (`+0xc110`): the port's role set to host (`PRTCAPDIR` = 1, bits 12 and 13) and the clock gating bits.
4. **The bus**:
   - `GSBUSCFG0`/`GSBUSCFG1` (`+0xc100`, `+0xc104`): burst types, and `snps,axi-pipe-limit` 8;
   - `GTXTHRCFG` (`+0xc108`): `snps,tx-thr-num-pkt` 2, `snps,tx-max-burst` 8.
5. **`GUCTL1`** (`+0xc11c`), the device tree's quirks:
   - park mode off for SuperSpeed, high speed and full/low speed (bits 17, 16, 15);
   - the enhanced NAK for full speed (bit 19).
6. **Then the xHCI**: `xhci-plat` takes the same registers from `+0`, exactly as `xhci.cho` takes the VL805's.

**Still not known**: what the firmware leaves in `GCTL` and `GUCTL1` when cancho-os starts. The first build reads
`GSNPSID` (`+0xc120`, the core's version) and those two words, and says, before it writes anything.

## 3. The design

### 3.1 The controller: `rp1_dwc3.cho` (new, small)

- **Named for the chip**: RP1's DWC3. The DWC3 is Synopsys's, but these settings are RP1's.
- **What it does**: steps 3 to 5 above, from the values the bench's device tree gives, then hands the base address
  to `xhci.cho`.
- **What it does not do**: no PHY bring-up and no soft reset (steps 1 and 2), because neither the device tree nor
  Linux needs one. If the first run shows a port that never connects, `GUSB2PHYCFG` and `GUSB3PIPECTL` are the next
  thing read.

### 3.2 `xhci.cho` takes a third place

- **The controller's registers**: `0x1f_0020_0000` or `0x1f_0030_0000` on a Pi 5, beside `0x10000000` (QEMU) and
  `0x600000000` (a Pi 4). `pci.place` says which on the other two. On a Pi 5, `usb` says it.
- **Every address handed to the controller passes through one function**, `xhci.bus(k, a)`, which adds
  `0x10_0000_0000` on a Pi 5 and nothing elsewhere:
  - the context array;
  - the command and event rings and the segment table;
  - the scratchpad pages;
  - every TRB's buffer pointer.
  - Today these are written as the RAM address in a few places of `xhci.cho`, `xhci_ctx.cho`, `xhci_ring.cho`,
    `usb.cho` and `usb_dev.cho`. Each one changes once.
  - Addresses the controller writes back (event TRBs pointing at commands) are compared after the same change.
- **The rings stay in `__xhci`** (512 KB, device memory). Nothing in [`memory.md`](memory.md) moves.

### 3.3 Bounds

- `xh` gains the two controllers' xHCI registers and their DWC3 words:
  - `0x1f00200000..0x1f00201000`;
  - `0x1f0020c100..0x1f0020c300`;
  - and the same at `0x1f00300000`.
- The memory map already has RP1's 4 MB.

### 3.4 What is above, unchanged

Hubs, the keyboard, the camera, the servo adapters (FTDI and CH343), `servo scan` and `arm`: once `xhci.cho` works
on the Pi 5, they are the Pi 4's code. `servo scan` on a Pi 5 stops saying "no second serial port".

## 4. What it will not do

- **Device mode** (the Pi 5 as a USB gadget). Both controllers are host-only in the device tree.
- **Interrupts.** Polled, as on a Pi 4 ([`usb.md`](usb.md), decision D4).
- **Be tried in CI.** QEMU has no Pi 5. CI shows that QEMU's xHCI and the Pi 4's path are unchanged, with
  `xhci.bus` adding nothing there.

## 5. Decided

The owner took all four as recommended on 2026-12-09.

1. **Both controllers.** `usb` walks the first, then the second. On the bench the keyboard is on one, and the camera
   and the serial adapter on the other.
2. **Linux's DWC3 settings, from the device tree.** They are Raspberry Pi's fixes for RP1: park mode off, NAK, the AXI
   pipe limit and the thresholds. Host mode alone would run the controller in a way Raspberry Pi does not.
3. **One function for every DMA address,** `xhci.bus`. A place that was missed shows as a single grep, and QEMU and the
   Pi 4 see no change.
4. **After the SSD's first piece.** Both use the BCM2712's PCIe and RP1's inbound window, and the SSD is decided
   first.

## 6. How it is tried

1. Build, then QEMU on the three machines and both backends: `usb` on `virt` and on QEMU's Pi 4 unchanged.
2. **On the Pi 5, from the card**:
   - `usb` says the DWC3's version and what the firmware left in `GCTL`;
   - then the keyboard on the first controller, and the hub, FTDI and camera on the second.
3. **`servo scan` on the Pi 5** with the robot's adapters plugged in, then `arm` reading positions. Nothing is moved:
   the safety core's sending side is not built.

## 7. Built: the first step (2026-12-15)

What the design's first board run needs, and nothing that waits on what it will show:

- **`src/rp1_dwc3.cho`**: for each controller, reads `GSNPSID`, `GCTL` and `GUCTL1` and says them; refuses an address
  whose `GSNPSID` is not a DWC3's; sets `GCTL`'s port role to host only when it is not already. The bus, threshold and
  `GUCTL1` settings of section 2 are **not written yet**: the run says what the firmware leaves in them, and they are the
  next step.
- **`xhci.bus_offset(k)`**, kept by usb.cho in `st[26]`: `0x10_0000_0000` on a Pi 5, 0 elsewhere. It is added to every
  address the controller is given, high word included: the context array, its entries and the scratchpad pages; the
  command ring and its link; the event ring, its table and its dequeue pointer; input contexts; endpoint rings and their
  links; set-dequeue pointers; control, bulk and isochronous buffers. The command answer is matched against the
  command's address with it added, and the camera's events have it taken off before they are read.
  `grep -n 'st\[26\]\|+ off' src/usb*.cho src/uvc_stream.cho src/xhci.cho` lists every place.
- **`usb` on a Pi 5** walks the first controller, then the second (`usb.walk`). The second is walked last, so its state
  is the one kept for the commands after: on the bench that is where the serial adapter and the camera are.
  `pci.place` names it. The keyboard on the first controller is named by `usb` but is not the one kept.
- **The bounds**: the xHCI capability gains `0x1f00200000..0x1f0020d000` and `0x1f00300000..0x1f0030d000`, each a
  controller's xHCI registers and its DWC3 globals. That is wider than section 3.3, because the runtime and doorbell
  offsets are read from the controller and are not known until the board says them. `docs/authority.txt` records it.

In QEMU, on `virt`, where the offset is 0, CI's USB step passes unchanged: devices behind hubs, the camera's stream, the
serial adapter, `servo scan`, `arm pose`, and the keyboard.

**On the board, the first run** (section 6, step 2): `usb` should say both DWC3s and their words, then each
controller's xHCI version, slots and ports, then what is plugged in. If a port shows something that never leaves its
reset, `GUSB2PHYCFG` and `GUSB3PIPECTL` are what to read next (section 3.1). If commands get no answer, the offset is
what to check first.
