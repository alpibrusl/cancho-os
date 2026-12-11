# The Pi's shell on the PC (docs/x86.md 3.2b)

> **Status: decided 2026-12-09 (section 6, all three as recommended); section 5's first step built the same day:
> `src/shell.cho` answers `about`, `echo` and `uptime` on every board, the PC's clock is `src/hpet.cho`; run on the
> Spectre (its HPET: 14,318 ticks a millisecond). Step 2 built and run in QEMU (`usb`, `ls`; MBR and GUID sticks).** Asked for by the owner on 2026-12-09, once 3.2a's small shell typed on the
> HP Spectre: why the Pi's commands are not there. Layouts stay US and Spanish.

## 1. Why the Pi's shell does not simply build for x86-64

The Pi's shell is `src/kernel.cho`'s `shell`, with `files.cho`, `disk.cho`, `fat.cho`, `run.cho` and `ksys.cho`
under it. One kernel already serves three boards (QEMU's `virt`, the Pi 4, the Pi 5), by `k[1]` and by ranges that
name all three boards' addresses in one literal:

- **Rows are literal addresses.** `shell` takes 19 `Mmio` pieces, each a literal such as
  `Mmio("0x9000000..0x9000048,0x3f201000..0x3f201048,0xfe201000..…")`. cancho has no row a function is generic over,
  by design (cancho `docs/effect-polymorphism.md`), so a function written for the Pi's addresses cannot be handed the
  PC's.
- **The clock is ARM's.** `ksys.cho` names `cpu("cntvct_el0")` and `cpu("cntfrq_el0")` 39 times, `run.cho` 11, the
  kernel 9. x86-64 has no such registers.
- **Programs run in ARM's EL0**, with ARM's page tables and `tlbi` (`run.cho`). On a PC that is 3.3's ring 3.
- **The files are the SD card's or virtio's** (`disk.cho`, `k[4170]`). The PC's files are on the USB stick, behind
  Intel's xHCI, and `xhci.cho`'s rows name the Pi 4's and `virt`'s addresses.

So "the Pi's commands on the PC" is three things: a shell that does not hold the Pi's hardware, a way to the stick's
files, and a clock. Programs (`run`, the tools, SSH) come with 3.3 and 3.4.

## 2. The shell apart from the hardware

**A. The PC as a fourth board of the one kernel.** Its ranges are added to every literal; its clock behind the
same functions with an `x86` arm. *Against*: the PC's machine range is most of the address space (its devices are
wherever its firmware put them), so every Pi function's row would name it, and the Pi's authority report stops being
exact; ARM's registers would be in the x86 image as code that traps; `kernel.cho` and `ksys.cho` are already near the
2,000 lines.

**B. A pure shell, served by each board (recommended).** The way `fat.cho` and `inet.cho` already are: no
capability, given bytes and saying what they mean. The shell becomes a state that takes what was typed and answers
what to print and what it needs: *read sector N*, *write sector N*, *the time*. Each board's kernel loop serves the
needs with its own drivers, whose rows stay exact. The commands that are only text over files (`help`, `about`, `ls`,
`disk`, `record`, `versions`, `who`, `uptime`, `time`, `mem`, `authority`) move into it once, for every board.

**C. Two copies.** The PC gets its own shell, written again. *Against*: two shells drift; every command is written
twice.

## 3. The stick's files

**A. USB mass storage on Intel's xHCI (recommended).** Bulk-only transport and SCSI's READ(10) and WRITE(10), under
`disk.cho` as a third kind of disk, read with `fat.cho` as the SD card is. The xHCI's rings and the USB enumeration
are `xhci.cho` and `usb.cho`'s; reused only as pure parts or with the PC's own rows (2.B's rule). Writes work: the
record, `keys`, files kept.

**B. Files read through UEFI** by `efi.S` before it leaves the firmware, into memory. Faster to `ls`, but read-only
and a copy: nothing written survives a restart, and it is the firmware's code reading.

## 4. The clock

**HPET (recommended)**, a counter in memory the ACPI table `HPET` names: an `Mmio` read, no compiler work. q35 has
one; the Spectre's table list (3.1's report) says whether it does. *Else* the TSC through `rdtsc`, a new `cpu`
literal in cancho, calibrated against the HPET or the ACPI timer.

## 5. In order

1. The clock (HPET) and the shell's state made pure, with `help`, `uptime` and the reports; the Pi runs it too, and
   its tests pass unchanged.
2. The stick: xHCI on the PC, then mass storage, then `ls` and `disk` on the Spectre.
3. Writes and the record on the stick.

Each is tried in QEMU `q35` (a USB stick as `-device usb-storage`) on both backends before the Spectre.

## 6. Decided

The owner took all three as recommended on 2026-12-09.

1. **The shell is pure, served by each board** (2.B). *Why*: each board's rows stay exact, and a command is written
   once.
2. **The stick's files by USB mass storage** (3.A). *Why*: writes survive, and no firmware code reads them.
3. **The clock is the HPET** (4). *Why*: an `Mmio` read; no compiler work.

## 7. Step 2, the stick: how

- **Memory the controller reads and writes**: the last 8 MB of the kernel's verified window, 72 MB to 80 MB, taken
  from the heap (which ends at 72 MB). The kernel narrows it as its own piece, `Mmio("0x4800000..0x5000000")`, so the
  row of everything that hands memory to the controller says exactly that. A PC's DMA is cache-coherent: no cleaning.
- **The firmware gives the controller up first**: xHCI's USB Legacy Support capability, "OS owned" set and "BIOS
  owned" waited for, its SMIs disabled, as Linux's `xhci_bios_handoff` does. UEFI used the controller to read the stick
  the kernel came from.
- **The register half is the PC's own** (`src/x86_xhci.cho`): reset, rings, a root port reset, one slot, control and
  bulk transfers, with the HPET as the clock. Its rows name the PC's pieces. **The halves that say what bytes mean are
  the Pi's, shared**: `xhci_trb.cho`, `xhci_ring.cho`, `xhci_ctx.cho`, `usb_cfg.cho`, `fat.cho`.
- **One device, on a root port**: the first port with something on it that is mass storage (class 8, SCSI, bulk-only).
  No hub is walked: the Spectre's ports are the controller's own.
- **Mass storage** (`src/usb_bot.cho`, pure): bulk-only transport's command and status wrappers, SCSI's INQUIRY,
  READ CAPACITY(10) and READ(10). Tested on the machine that builds it.
- **`ls`**: the stick's first sector, its FAT partition (by its MBR, or by its GUID table through `src/gpt.cho`: the
  first basic data partition, as macOS makes a stick), the top directory's names and sizes, by `fat.cho`.
- **In QEMU**: `q35` with `qemu-xhci` and a `usb-storage` stick that edk2 boots from, as the Spectre does.
