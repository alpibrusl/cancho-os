# The Pi 5's SSD

> **Status: decided 2026-12-09 (the four decisions of section 5, as recommended). Built: the link brought up (3.1) and
> `nvme.cho` (3.2); the bench's drive read on its Pi 5, 2026-12-18 (3.1, "On the board").** Asked for by the owner: "could cancho-os read
> the Pi 5's SSD?" Yes, in four pieces, three of which reuse what exists. Now: read only, up to the FAT partition.

## 1. What there is

- **The SSD**: an M.2 NVMe drive of 256 GB on the Pi 5's own PCIe connector. It holds the Linux the bench's Pi 5
  starts when no card is in it: a FAT partition of 512 MB (`/boot/firmware`) and an ext4 partition of 238 GB (`/`).
- **The same PCIe controller, driven twice already**:
  - on a Pi 4, to the USB controller (`pcie.cho`): reset, link trained, windows set;
  - on a Pi 5, to RP1 (`bcm2712_pcie.cho`): opened as Linux leaves it, never reset.
- **A disk is one at a time** (`disk.cho`): `k[4170]` says which (virtio-blk, or the SD card). Everything above it
  (`fat.cho`, the files, the record, `BOOT.TXT`, `KEYS.TXT`) reads that one disk.
- **An NVMe driver that reads, tried in QEMU** (`nvme.cho`, 3.2), and no ext4 reader.

## 2. The facts

Read under Linux on the bench's Pi 5, 2026-12-09, from `/proc/device-tree`, `/sys` and `lsblk`. Nothing was written
and `/dev/mem` was not opened ([`pi5-wifi.md`](pi5-wifi.md), section 2, says why).

- **The controller is `pcie@1000110000`** (`brcm,bcm2712-pcie`, 0x9310 bytes), the one called `0001` by Linux. It is
  the same part as RP1's at `0x1000120000`, at another address.
- **One lane at Gen 3** (8 GT/s), because `config.txt` says `dtparam=pciex1_gen=3`. The device tree says
  `max-link-speed` 3.
- **Its outbound windows**:
  - PCI `0x8000_0000` is CPU `0x1b_8000_0000`, 2 GB, non-prefetchable;
  - PCI `0x4_0000_0000` is CPU `0x18_0000_0000`, prefetchable.
- **Its inbound window is RP1's**: PCI `0x10_0000_0000` is RAM 0, 64 GB. `bcm2712_pcie.inbound` already writes these
  values for the Ethernet, so a DMA address is the RAM address plus `0x10_0000_0000`.
- **Its resets are outside it**:
  - "rescal", `brcm,bcm7216-pcie-sata-rescal` at `0x107c119500` (0x10 bytes);
  - "bridge", `brcm,brcmstb-reset` at `0x107d504318` (0x30 bytes), line `0x2b`.
  - The Pi 4's bridge reset is a bit of the controller itself (`0x9210`). On the BCM2712 it is not.
- **The device behind it**: vendor `0x10ec`, device `0x5765` (Realtek RTS5765DL), class `0x010802` (NVMe).
  - 512-byte blocks.
  - At most 128 KB a command.
  - Linux runs it with 4 queues besides the admin queue, 1,024 entries each.
- **The firmware starts from the card first**: `BOOT_ORDER` is `0xf461` (card, then NVMe, then USB).

**The link at start is down** (read on the bench's Pi 5 under cancho-os, 2026-12-18, nothing written): the
controller's status word was `0x1e08f`, PHY link 0 and data link 0, with RP1's link up on the same start. Starting from
the card, the firmware does not touch this controller, so the kernel brings the link up itself (3.1). Rescal's status
bit read 0 at the same time, while RP1's link ran; it is read again, and said, only if the link does not come up.

**Linux's order for `brcm,bcm2712-pcie`**, read from `drivers/pci/controller/pcie-brcmstb.c`, `reset-brcmstb.c` and
`reset-brcmstb-rescal.c` (`rpi-6.12.y`, 2026-12-09). Offsets are from the controller, `0x1000110000`.

1. **"rescal"** (`0x107c119500`): bit 0 of `+0x0` set, then `+0x8` bit 0 waited for, then bit 0 of `+0x0` cleared.
   - The reset is *shared*: RP1's controller names the same one.
   - Linux runs it once for all of them.
2. **The bridge held in reset, 100 to 200 us, then let go.** On the BCM2712 this is the "bridge" reset controller
   (`brcmstb-reset`, line `0x2b`):
   - its bank is 1 and its bit 11;
   - set `0x107d504330`, clear `0x107d504334`, status `0x107d504338`;
   - not the controller's own `+0x9210`, as on a Pi 4.
3. **The SerDes powered**: bit `SERDES_IDDQ` of `HARD_DEBUG` cleared, at `+0x4304` here (the Pi 4's is elsewhere),
   then 100 to 200 us.
4. **Windows and the rest of `brcm_pcie_setup`**, as on a Pi 4 except:
   - bursts of 512 bytes (code 2);
   - ten inbound windows rather than three.
5. **`post_setup` for the BCM2712**:
   - the PHY told its reference clock is the 54 MHz crystal: seven MDIO writes after `SET_ADDR 0x1600`, through
     `+0x1100` to `+0x1108`, then 100 to 200 us;
   - `+0x184c`'s clock period 0x12;
   - the UBUS bridge set to answer ones on a failed read (`+0x40a4`, `+0x4170`);
   - two timeouts (`+0x40a8`, `+0x405c`);
   - QoS fixes (`+0x416c`, `+0x40a0`).
6. **The link**:
   - the generation limited if asked;
   - `CLKREQ#` ignored (`HARD_DEBUG`);
   - PERST# let go: bit 2 of `+0x4064` *set*, since on this chip 1 means "not in reset";
   - 100 ms, then `+0x4068` bits 4 and 5 (the PHY link, the data link) looked for.
7. **The quirk `AVOID_BRIDGE_SHUTDOWN`**: Linux never puts this controller's bridge back into reset once it has run.

**Two consequences for this kernel**:
- **"rescal" is not run again.** RP1's link (the header console, the Ethernet) already runs on its calibration when
  the kernel starts, and running it again could cut them. If the SSD's link does not come up, this is the first
  thing looked at, with the console on the Pi 4's side.
- **The words touched are exactly the ones above**: the reset block's three words for line `0x2b`, and rescal's
  status word (`+0x8`, read only, to say whether it is calibrated). Nothing else of either block is read.

## 3. The design

Four pieces, each one tried on the board before the next one is built.

### 3.1 The link (`bcm2712_pcie.cho`)

`bcm2712_pcie.ssd_open`, in the file named for the chip, since this is the chip's other controller. `ssd` calls it on a
Pi 5 before anything of `nvme.cho`.

- **If the link is up**, it is left as it is. That is the case for a second `ssd` on the same start.
- **If it is down**, which is how the firmware leaves it (section 2), it is brought up in Linux's order, without
  running "rescal":
  - the bridge held in reset for 200 us, through line `0x2b` of the reset controller;
  - the SerDes powered;
  - `MISC_CTRL`, and inbound window 1 from the device tree's `dma-ranges`: PCI `0x10_0000_0000` is RAM 0, 64 GB;
  - at most generation 3, and the class of a bridge;
  - outbound window 0: CPU `0x1b_8000_0000` is PCI `0x8000_0000`;
  - `post_setup`: the PHY's 54 MHz clock in seven MDIO writes, the clock period, ones for a failed read, the two
    timeouts, the AXI fixes;
  - CLKREQ# not listened to, PERST# let go, 100 ms, then the link looked for every 5 ms for up to 100 ms more;
  - once it is up, the device tree's `clkreq-mode`, "safe".
  - Left out: the QoS map of `brcm,fifo-qos-map` (priorities only) and MSI (everything is polled).
- **Then the drive**: the root port given bus 1 and PCI `0x8000_0000` to `0x800f_ffff`; the device on bus 1 must be
  class `0x010802`, with a BAR0 of memory of at most 16 KB, which goes at PCI `0x8000_0000`; memory and bus master on.
- **Each step that stops says so**: the bridge staying in reset, a PHY that does not take its clock, no link after
  200 ms (with the status word and rescal's), nothing behind the link, a class that is not NVMe, a BAR that does not fit.
- **Bounds**: `pc`, the handle that holds virt's PCI bus and the Pi 4's bridge, gains on a Pi 5:
  - the controller's registers, `0x1000110000` to `0x1000119310`;
  - rescal's status word, `0x107c119508`, read only when the link does not come up;
  - the bridge reset's three words, `0x107d504330` to `0x107d50433c`;
  - the drive's registers through the window, 16 KB at `0x1b_8000_0000`.
  - The memory map gains the controller's pages and, for the drive, the gigabyte at `0x1b_8000_0000` as one block: 16 KB
    there would take two more of the 15 translation tables, which a Pi 5 already fills (the first try on the board
    said "memory map refused"). `pins` loses the two words the first, read-only `ssd` used.

**On the board** (the bench's Pi 5, 2026-12-18, the kernel started once from the card by `tryboot.txt`; reads only):

```
ssd: the link is down (status 0x1e08f); bringing it up
ssd: link up after 100 ms, generation 3, 1 lane
ssd: an NVMe drive, model SPCC M.2 PCIe SSD, firmware VC400618
ssd: namespace 1, 500118192 blocks of 512 bytes (244198 MB); read only
ssd: 2048 blocks from 16384, crc32 03c6faa6, read in 4978 us
ssd sum FROM COUNT: blocks past the drive's end
```

- **The size is Linux's**: `/sys/block/nvme0n1/size` says 500,118,192 blocks. The first partition starts at block 16,384,
  as Linux says too.
- **1 MB in about 5 ms**, a command of 4 KB at a time, polled: about 200 MB/s.
- **The reads are byte-exact**: the same runs read by `dd` under Linux, as root, give the same CRC-32s. Block 0 is
  `1a197ced` and the last eight blocks are `c71c0011` in both. The two runs from block 16,384 match once one bit is
  cleared: Linux, running from this drive, mounts the FAT partition as `/boot/firmware` and sets its "dirty" bit at
  byte `0x41` of the partition's first block. cancho-os read it after Linux's clean unmount, with that bit clear.
- **Linux came back** with `restart` each time, the card left in.

### 3.2 The drive (`nvme.cho`, new)

NVMe is a standard, as virtio is, and the drive's own controller needs nothing of its own. It is the least NVMe that
reads and writes blocks:

- the controller disabled, then given its admin queue and enabled;
- "identify" for the controller and for namespace 1: the model, the size, the block size;
- one I/O queue pair;
- read and write commands of one 4 KB page each (one PRP entry, no lists).

Everything is polled, as the card and the network are: no interrupts and no MSI.

**Memory.** The queues and one data page come to 20 KB: admin and I/O queues of 4 KB each, plus a page for the data.
`dma` (64 KB, uncached) is mostly taken on a Pi 5 by the Ethernet's rings, so they have 64 KB of their own (decision 4):
`__nvme`, right after the xHCI's rings ([`memory.md`](memory.md)). Right after `dma` would have moved the stage; here
only the heap's start moves, by 64 KB.

**Built in QEMU (2026-12-17).** `src/nvme.cho`, 350 lines, on QEMU's `virt` with `-device nvme`:
- **On virt, found on the PCI bus by its class** (`0x010802`, `pci.open_class`), and its registers put at `0x10100000`, inside
  virt's PCI window and clear of where `pci` puts an xHCI controller. Memory and bus-master are then switched on.
- **Brought up once**, at the first `ssd`: the controller disabled, its queues emptied, the admin queue given, enabled
  (NVM commands, 4 KB pages); namespace 1 identified; one I/O queue pair of 64 entries made. Every wait is bounded by the
  controller's own timeout (CAP.TO), and a command by a second.
- **The driver's own words are in `__nvme`** (its last page), not in `k`: the queues' heads, tails and phases, the
  next command's number, the doorbells' stride, the namespace's size and block size.
- **Reads only**: a read is one command of at most a 4 KB page (one PRP entry). There is no write command in the file.
- **At the console** (on virt, and on a Pi 5 after 3.1):
  - `ssd` says the model, the firmware and namespace 1's size. The serial number is never said;
  - `ssd sum FROM COUNT` reads COUNT blocks from block FROM and says their CRC-32 and the time the reads took.
- **Tried**: CI gives QEMU a 16 MB image of random bytes, read only, and checks three sums against Python's `zlib` over
  the same bytes of the image, a read past the end refused, and the drive beside an xHCI controller that still runs.
  On the Mac, 300 blocks read in about 1.3 ms in QEMU (a measure of QEMU, not of a drive).

### 3.3 A second disk

- **The card stays the system's disk.** `BOOT.TXT`, the keys, the record, `HOSTKEY.BIN` and the programs are all on
  it, and nothing about them changes.
- **The SSD is a second disk** with its own commands at the console:
  - `ssd` brings it up and says the model, the size and the partitions;
  - `ssd ls [path]` lists a directory;
  - `ssd cat <file>` shows a file.
- **The same `fat.cho` reads its FAT partition.** `fat.cho` holds no hardware already, and it gets a "read sector"
  of the SSD in place of the card's.

### 3.4 ext4, read only (`ext4.cho`, new, no hardware)

- **What Linux's root needs**:
  - the superblock and the group descriptors;
  - inodes;
  - extent trees (Raspberry Pi OS uses extents, not the old block maps);
  - linear and hashed directories, read as linear.
- **Pure, like `fat.cho`**: given "read block n", it answers files and directories. So it is tested on images made
  on the Mac, in CI, with no board.
- **Not in it**: the journal is not replayed. A file system Linux did not unmount cleanly is read as it is, and the
  commands say so (the superblock's state).

## 4. What it will not do

- **Write to the SSD**, until decision 1 says otherwise. It is the bench's Linux, which the robot session and every
  card cycle depend on.
- **Start cancho-os from the SSD.** The firmware can, by `BOOT_ORDER`, but then there would be no card for
  `BOOT.TXT`. That is its own design.
- **More than one namespace, interrupts, or more than one I/O queue.**
- **Try the BCM2712's link in CI.** The PCIe link and the BCM2712 resets are tried only on the board.
  - QEMU's `virt` has an NVMe device (`-device nvme`), so CI can try `nvme.cho` itself.
  - That needs a small path to `virt`'s own PCIe (its ECAM window). The kernel reaches `virt`'s devices through
    virtio-mmio today, not PCIe.

## 5. Decided

The owner took all four as recommended on 2026-12-09: read only; the link, `nvme.cho` and the FAT partition now,
ext4 later; the console only; the queues in a second uncached area after `dma`.


1. **Read only, or also write?**
   - **Read only (recommended).** The SSD is the Linux the bench needs.
   - Writing is one command more in `nvme.cho` and is cheap later. Writing ext4 is not cheap.
2. **How far now?**
   - **Up to the FAT partition (recommended)**: the link, `nvme.cho`, `ssd`, and `ssd ls` of the FAT partition. That
     shows the whole path with code that exists above it.
   - **Or also ext4 now**, to read Linux's own files (`/home`, `/etc`). It is the largest piece, a file of its own,
     and it is tested off the board.
3. **The console only, or a grant too?**
   - **The console only at first (recommended)**, as `wifi join` and `usb` are.
   - A `use:ssd` grant in [`principals.md`](principals.md) would lend it to a program or an SSH key later.
4. **Where the 20 KB of queues go?**
   - **A second uncached area of 64 KB after `dma` (recommended).** [`memory.md`](memory.md) gains a line, and
     nothing already in `dma` moves.
   - **Or inside `dma`**, if the Ethernet's rings leave room. They do not on a Pi 5 today, so something would have
     to shrink.

## 6. How it is tried

1. **Linux's steps** for `brcm,bcm2712-pcie` read from `pcie-brcmstb.c`, and written into section 2 (done,
   2026-12-09).
2. **QEMU `virt` with `-device nvme`**, through `virt`'s ECAM: `nvme.cho` identifies the drive and reads blocks, on both
   backends (done, 2026-12-17, 3.2); a FAT image comes with the second disk (3.3).
3. **On the Pi 5, from the card**:
   - `ssd` says whether the link was up at start (it was down, 2026-12-18), brings it up, then says the model and
     256 GB;
   - `ssd ls` lists `/boot/firmware`'s files.
4. **If decision 2 says ext4**: images made on the Mac (`mkfs.ext4` under Docker or Colima) in CI, then `ssd ls /`
   and `ssd cat /etc/os-release` on the board.
5. **After each run on the board**: the Pi 5 still starts Linux from the SSD when the card is out.
