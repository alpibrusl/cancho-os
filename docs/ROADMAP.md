# Roadmap and decisions (2026-11-24)

## Decisions
- **Pure cancho, no Linux kernel.** First target: Raspberry Pi 4 (bare metal), developed on QEMU raspi3b.
  Pi 5 avoided for bare metal (I/O behind RP1 over PCIe, poorly documented).
- **Terminal = UART.** USB keyboard on the Pi (DWC2 / VL805 xHCI) is deferred indefinitely.
- **Toolchain:** since 2026-11-30 cancho's own backend by default (`./build.sh`): no clang, no linker,
  decided by the owner once its image had run the real Pi 4 (cancho's N8 and O4, docs/native-gap.md there).
  `BACKEND=llvm ./build.sh` is the earlier path, kept and built by CI: `cancho build --target aarch64-none-elf
  --emit obj`, then the boot stub and `ld.lld` with our own link script. Since 2026-11-28 also `BACKEND=native ./build.sh`: cancho's own backend
  assembles the boot stub and writes the image from `board/*.layout`, with no other tool (cancho
  epic #840, task N8; CI runs the whole session both ways, the
  native one allowed to fail until it fitted). Measured in QEMU: the image of 0.0.30 boots and logs in over
  SSH, 3.8 times the size of LLVM's, fitting the 2 MB below the tables only with mem2reg (cancho#873);
  the image of 0.0.52 is refused 1,200,936 bytes past them, so it waits for N9's register allocator.
  2026-11-28, 0.0.55: the tables moved to 8 MB and the stage grew to 8 MB (docs/memory.md, the owner's
  decision): the native image of cancho's main, 2,842,864 bytes as CI builds it, is placed and boots, measured in QEMU.
  With cancho#879 (N9, slice 3) it is 1,466,608 bytes, and CI's native run is required, no longer allowed to fail.
  The `runs` block of #71 was refused by the native backend until cancho#881: with it the native image is 1,482,992 bytes.

- **The compiler on the board, step 1 (2026-11-29, issue #35):** `check` and `authority` built into the image as a
  program (docs/compile.md): it fits (native image 4.3 MB of 7.5), the memory does not, except for programs of about
  10 KB with no `--std`, because cancho's driver asks for its state in one piece, 7 KB a token. The next step is
  the compiler's, not the kernel's. Measured in QEMU only.

## Tracks
1. **Pi kernel (this repo, active).**
2. **LG Gram (x86-64, later):** cancho as a UEFI application (PE/COFF). UEFI ConIn/ConOut give a
   terminal immediately; after ExitBootServices: GOP framebuffer + bitmap font + i8042 keyboard
   (Gram internal keyboard is very likely PS/2 via the EC; touchpad is I2C-HID). Same compiler
   gaps as the Pi, on x86-64.
3. **Not chosen, for reference:** cancho as PID 1 on a Linux kernel (Android model) — fastest way to
   a cancho-owned userland on real laptops/phones; rejected for now in favour of "no Linux".

## Direction (2026-11-24)
- **Independent of C and Linux, and only cancho runs here.** Bare metal on few boards rather than a
  guest of someone else's kernel. The loader, when there is one, accepts checked cancho and nothing else.
- **First real job: a robot's safety controller** (cancho-robot's SO-101 arms). The claim to earn: the
  only program that can move the arm is the safety core, for the whole machine and not for one process.
- **The human is the source of authority, not the operator:** grants, approves what cannot be undone,
  reads the record, holds the off switch.
- **Board for the robot: Pi 5.** Developed in QEMU on the Pi 3/4 models with a simulated servo bus, then
  moved. Needs from hardware: the debug UART for the console, a header UART behind RP1 for the bus.
  (2026-11-26, read from the robot's own Pi 5: its two servo adapters are USB devices, QinHeng CH343, behind
  a hub on RP1's USB controller. So the bus is not a header UART as assumed here. Either the adapters are
  rewired to a header UART, or the kernel needs a USB host stack: a decision still to be made, docs/pi5.md.)
- **The model stays on another machine** (cancho-gpu needs Metal or CUDA, which need macOS or Linux).

### Robot steps
1. ✅ Read-only bus in QEMU: second UART, Feetech PING and READ, six simulated servos (`servo scan`,
   `servo pos`).
2. ✅ Calibration and forward kinematics from cancho-robot, unchanged, on the bare target (`arm zero`,
   `arm pose`). `std.math` is pure cancho, so it needed nothing from a libc; what it did need was two
   fixes to the compiler's bare target (hosted support modules were written whenever `--std` was given,
   and statics are made with `calloc`). Inverse kinematics is not here yet: it comes with step 3.
3. The safety core as the only holder of the bus; a motion request that goes through it or not at all.
   - ✅ Judging: `arm check` runs `safety.approve`, unchanged from cancho-robot, on the pose read from the
     bus, and sends nothing. Four verdicts held to the host in CI.
   - ✅ The bus on the real board: the Pi 4 reads both arms through their own USB adapters (0.0.100,
     docs/usb.md), with no second board between.
   - Sending: waits for cancho-robot's actuation core (its PR 27), so that the write path here is the one
     reviewed there, and for a simulator that moves.
   - ✅ "The only holder" is something the compiler shows (2026-11-25, issue 02): the bus is an `Mmio`
     capability over the mini UART's registers, and only a function lent it can reach them. `authority.sh`
     requires a function lent the console to be refused when it writes to the bus. When goals are sent,
     the unique reference to the bus goes to the safety gate and to nothing else.
4. Pi 5: console on the debug UART, addresses from the board's own device tree, then the bus behind RP1.
5. The real arm, read-only first, checked against LeRobot reading the same bus.

## No C (2026-11-24)
- There is no C in the repository. Every driver is cancho; `board/boot.S` keeps boot, the exception
  stub and nothing else (eleven primitives until 2026-11-25: they became cancho's `Mmio` and `Cpu` builtins).
- The compiler has a bare-metal target (`--target aarch64-none-elf`, cancho `docs/freestanding.md`):
  no libc in the object, regions from the memory the link script names. That closed issues 01 and 03.
- One `kernel8.img` for Pi 3 and Pi 4: the kernel reads MIDR_EL1 to tell them apart.
- 2026-11-25: the compiler has `Mmio` (cancho `docs/mmio.md`, edition 13), which closed issue 02: the
  hardware is seven capabilities that share no address, and `cancho authority` lists every address
  (docs/authority.txt). The translation tables moved to a fixed address (2 MB) so that a bound can name them
  (and to 8 MB on 2026-11-28, 0.0.55, so that the image has 7.5 MB: docs/memory.md).
- 2026-11-25, later: the compiler has `Cpu` (cancho `docs/cpu.md`, edition 14): system registers, `wfi`
  and the TLB flush are builtins, the row of a function names each register, and the kernel calls no
  foreign code. `cancho authority` says it is bounded. `board/boot.S` exports nothing.
- Next in the compiler: a rule that refuses a hosted builtin on the bare target instead of leaving it to
  clang; interrupt entry (issue 04) when preemption needs it. Found on the way: in cancho a narrowed `Fs` passes
  for a wider one (cancho `docs/mmio.md` 3), not fixed yet.
- `load` (docs/load.md): a kernel sent over the serial console replaces the running one. A tool for bringing up
  hardware on the real boards without moving the SD card for every build; `board/send.py` is the sender.
- A lent system (2026-11-27, cancho docs/bare-system.md): `tell`, a function written against `Io` and `Args` with
  nothing of the kernel in it, runs inside the kernel, answered by `src/ksys.cho`. The first step towards the tools
  of cancho-tools: streams and arguments. In QEMU.
- A lent system's files (2026-11-27): `count <path>`, a function written against `Fs`, reads a file of the card;
  `ksys` answers its opens and reads from the FAT volume, read only. Its count of a 300,000-byte file is what
  Python counts. In QEMU.
- A lent system's directories (2026-11-27): `names [path]`, written against `dir_list`, `dir_next` and `dir_stat`,
  lists a directory with each name's length and time; on volumes macOS made, both are what was put there. The
  hosted programs moved to `src/programs.cho`. In QEMU.
- The tools, inside the kernel (2026-11-27, docs/tools.md): cancho-tools' `hash`, `peek`, `seek` and `list`, built in as
  they are written. On the same files they answer the same bytes as the same tools on a Mac, but for FAT's time having
  no zone. Next: writing through `files` and the record, then keys for agents with grants. In QEMU.
- A tool that writes (2026-11-27, docs/tools.md): cancho-tools' `replace`, built in as it is written. Its temporary
  file is a draft in memory and its rename is one write through `put`'s writer: read back, the old contents in OLD,
  a line in the record. Same answers and same files as the same tool on a Mac; `fsck_msdos` and `checklog.py` judge
  the volume. `move` the same day: a name changed, never over another, recorded. In QEMU; the four tools that read
  ran on the real Pi 4. Then an input for programs (typed until Ctrl-D, or what an SSH client sends) and `write` in place of the shell's
  own `write` and `append`, which are gone. `count` and `names`, the two programs written here to try a lent system's files
  before the tools could be built in, are gone too: `hash` and `list` do what they did (0.0.42). Next: keys for agents with grants.
- An agent's key and its grants (2026-11-27, docs/permissions.md): a line of KEYS.TXT gives a key `read:` and
  `write:` on directories; its session runs only the tools, and everything they touch is asked about in one place.
  In QEMU, with OpenSSH, and on the Pi 4. Next: the shell's `ls`, `cat` and `sum` as the tools; signed statements and approval.
- A program that goes wrong no longer stops the board (2026-11-27, docs/tools.md): after a trap the kernel reports and
  the board resets by its watchdog; with `watch on` a program that never ends is ended the same way. On the Pi 4.
  Still wanted: the trap ending the program and not the kernel.
- `ls`, `cat` and `sum` are the tools (2026-11-27, 0.0.45): short names for `list`, `peek` and `hash` in their text
  form. One program lists a directory, and it is the one held to grants.
- The date (2026-11-27, docs/clock.md): `net time <address>` asks a machine on the network; files the kernel writes
  are dated and the record has a line for it. Believed, not proved.
- The clock and random bytes, lent to a program (2026-11-28, 0.0.52, epic #60 task #50): `clock_ms` and
  `clock_unix_ms` answered by the kernel; `/dev/urandom` from the board's generator; `now` and `random` are programs.
- A program connects out (2026-11-28, 0.0.53, epic #60 task #51, docs/network-out.md): `tcp_connect`, `conn_read`,
  `conn_write` and `conn_close` answered over the kernel's TCP; `net:<host>:<port>` grants for an agent's key, refused
  before a packet leaves; a line in the record for each connection with the bytes each way; `fetch` is a program.
- A program's whole answer over SSH (2026-11-28, 0.0.54, epic #60 task #58, its second part): the session's queue is
  sent while the program runs; 5,000 names listed over SSH are the bytes Linux's `list` gives.
- The kernel built with no clang and no linker runs the real board (2026-11-30, 0.0.62, cancho's N8, alpibrusl/cancho#849): the image
  cancho's own backend made (3,941,184 bytes, 1.15 of LLVM's) booted the Pi 4, logged in over SSH, read and wrote its card, was sent
  to itself with `board/put.sh` and restarted into itself. Against LLVM's image, the same day, by `board/measure.py`: a login 1.19 as
  long, `sum` of 2.2 MiB on the card 1.49, `arm pose` on the real arms 1.17, every answer the same. The board runs it now.
  Seen on the way, and open: after about fourteen hours up, the board's timer interrupts had stopped again, and this time the catch-up
  of 0.0.61 (`poll`) did not tick either, so `restart` never came (a `put` took 8 minutes instead of 30 s); `fail spin` with `watch on`
  reset it. Fixed in 0.0.63 (docs/clock.md, "The tick").
- Several SSH sessions at once (2026-11-30, 0.0.64, docs/sessions.md): up to four, one in hand and the others parked in
  words near the end of `k`, changing hands only between lines; a fifth is refused at once. A program's entry names its
  session, so what it prints goes to its own client. In QEMU, with OpenSSH (`tests/sessions.py`, in CI), and on the real Pi 4 (0.0.65, after a place held by a client
  that left while parked was found there and fixed). The first of the
  owner's three basic needs of 2026-11-30; next: programs isolated by the hardware and loaded from the card, then cores.
- The tick follows the counter (2026-11-30, 0.0.63, docs/clock.md, "The tick"): `src/timer.cho` makes the count of ticks from
  the ARM counter at every poll and writes the timer's deadline and control again before the core sleeps, so the two
  stops the Pi 4 had cannot stop the count, `restart` or the shell. `timer stop` (the console) puts the timer in the worst
  state there is; in QEMU (Pi 3, Pi 4, virt) the count goes on at a hundred a second, and CI checks it. `ticks` shows the
  timer's registers too. Not yet seen on the board through fourteen hours.
- A program's own files (2026-11-29, 0.0.62, epic #60 task #55, docs/own-files.md, with cancho's 11i): a directory an `own:`
  word of `KEYS.TXT` names holds files a program changes in place, with no versions and a line in the record only when
  one is made or removed. `pages`, cancho-db's way of writing, leaves on a volume in QEMU the bytes it leaves on macOS and
  Linux; a power cut after each of the 143 sectors it writes leaves the volume whole by fsck's and mcopy's judgement, and
  each sector of the page file old or new. Not tried on the board.
- Who a program is (2026-11-29, 0.0.60, epic #60, docs/programs.md section 15, slice 6): a program a key started holds the
  key, and is given what the key is now whenever `KEYS.TXT` changes and once a minute: a narrowed grant refuses its next
  write, a day that ends gives it nothing, and a key taken out ends it (`revoked`, a `revoke` line by the kernel).
  `fail draft` traps before its draft's rename and leaves nothing; `fail later` writes after a wait.
- A program that serves (2026-11-29, 0.0.59, epic #60 task #54, docs/programs.md section 14, slice 5, with cancho's
  listening lent): `serve <port>` answers every connection on its port; twenty at once from Linux's (and macOS's) stack
  are each echoed, while the shell, a hash and SSH go on; `end` resets every one. A program waits on its poller, and
  the shell's loop looks at what it watches without entering it. `listen:<port>` grants for an agent's key. On the real
  Pi 4, 1 KiB is echoed in 1.5 ms with nineteen more connections open.
- The kernel's turn at any call (2026-11-29, 0.0.58, epic #60, docs/programs.md section 13, slice 4, with cancho's
  "later" at every call): a program that has run 10 ms is told "later" at its next call and is due again at once, so
  two programs that compute go in turn with the shell between. A line's program gets turns too, and holds only its
  own session. In QEMU, `about` over SSH while two hashes of 16 MB run: at most 27.6 ms. On the real Pi 4 the bound
  is one SD read of 64 KiB (about 330 ms, at most 492 ms measured): a long call is not cut (13e, choice 3).
- Programs that stay (2026-11-29, 0.0.57, epic #60 task #52, docs/programs.md section 12, slice 3, with cancho's "later"):
  `start <line>` answers at once and the program waits in one of four blocks of 64 MB while the shell, SSH and the
  network go on; `programs`, `end <n>` (the same again changes nothing) and `said <n>`; a fifth is refused with
  NO_ROOM. While it runs, a program is who started it (role, key, grants), not whoever is typing. It waits on
  cancho's `Poller` for a time; `fail wait [ms]`. Not yet: a wait on a connection (slice 5), grants read again
  while a program runs and a key taken out (slice 6), `fail draft`.
- A program that fails ends alone (2026-11-28, 0.0.56, epic #60, docs/programs.md slice 2, with cancho's `runs`): a
  program runs in a block of 64 MB of its own; `fail trap`, `fail memory` and `fail deep` are each answered and
  recorded, and the board goes on, a hundred of each in one boot over SSH. `fail draft` is not built yet.
- What a tool is comes from the compiler (2026-11-27, 0.0.49, epic #60 task #49, the kernel's half): who may run a
  tool, and whether it is lent anything to write with, follow from its effect row, read at build time. `tally` and
  `jsonq` built in by two words in a list.
- A grant that ends on a day (2026-11-27, 0.0.47): `until:YYYY-MM-DD` on an agent's line; the date does not go
  back before the record's last line; a board not told the date takes such a grant to have ended.
- Long names (2026-11-26, docs/storage.md): read, written, replaced and removed; the pieces made here are the
  pieces macOS makes. With directories, a source tree can live on the card.
- Directories (2026-11-26, docs/storage.md): a name may be a path; `mkdir`, `ls <path>`.
- BOOT.TXT (2026-11-26, docs/boot.md): the lines the board types to itself at its start (the network, SSH, where
  the servo bus is), from a file written at the console only. With `put` and `restart`, an update needs nobody.
- A heap (2026-11-26): cancho's bare target got `malloc` and `free` (cancho docs/freestanding.md 8), asked for
  here so that cancho-tools, whose answers are JSON written through `std.json`, can be built into the kernel.
  `heap` tries it: JSON made and printed, 600 buffers checked, a 64 KiB block reused 20,000 times. In QEMU.
  Next: the tools themselves, with keys and grants for agents.
- The servo bus through another machine (2026-11-26, docs/netbus.md): `servo via <address> <port>` and
  `board/busbridge.py`, which passes on only packets that read. For reading real arms before the kernel has
  USB or the bus on its own pins. In QEMU against a made-up bus.
- `restart` (2026-11-26, docs/restart.md): the board started again through its watchdog; with `put`, an update
  with nobody at the board. No fallback from a kernel that does not boot.
- Update over SSH (2026-11-26, docs/update.md): `put` keeps a file sent over SSH only with the SHA-256 it was
  told, checked on arrival and again read back from the disk; the firmware's files are changed no other way
  over SSH. The open shell on port 23 is removed. Next: keys and grants for agents, with cancho-tools as what
  an agent calls.
- The SD card (2026-11-26, docs/sdcard.md): src/sdcard.cho, standard SDHCI, one data line, one block a command.
  Run on the real Pi 4 (read, written, versions, the record, the host key kept across a restart, SSH) and in
  QEMU as a Pi 3 and a Pi 4. Not yet judged by another system's checker on the real card. Next: a kernel
  written to the card; then grants for agents, and removing port 23.
- Versions and the record (2026-11-26, permissions.md slice 3): a write over a file and `remove` keep what was
  there in `OLD`; `purge` at the console only; every change a line in LOG.TXT, chained by SHA-256, added before
  the change's last sector (src/record.cho, pure). Checked by Python's hashlib and two systems' FAT checkers.
  In QEMU. Next: the Pi 4's SD controller.
- Keys and two roles (2026-11-26, permissions.md slice 2): HOSTKEY.BIN kept on the disk, KEYS.TXT read
  (src/keys.cho, pure), an owner's key runs anything and a reader's only what changes nothing. In QEMU.
  Next: versions and the record; then the Pi 4's SD controller, so that a real board has a disk at all.
- Writing, first slice (2026-11-26): a file added, added to, or copied, in QEMU, in the order permissions.md
  sets; judged by macOS's and Linux's own checkers. Next slice: the SSH host key and a keys file with two roles.
- Who may do what (docs/permissions.md, 2026-11-26, design only): keys instead of users, grants instead of
  permissions, every write a version, a record nobody can rewrite, approval for what cannot be undone. Decided
  with the first reading slice, so that writing is built to it.
- Storage (docs/storage.md, 2026-11-26), first slice: `src/fat.cho` (pure) reads FAT16 and FAT32, through
  virtio-blk on QEMU's virt: `disk`, `ls`, `cat`, `sum`, checked against volumes made by macOS's and Linux's
  tools. Next: writing; the Pi 4's SD controller on the real board; then the host key, the allowed keys and
  the kernel kept on the card.
- SSH (docs/ssh.md, 2026-11-26): the shell behind cancho-ssh on port 22, in QEMU (OpenSSH logs in, in CI) and
  on the real Pi 4 from a Mac. Keys that may log in are built into the image; the host key is new at every
  start. **Next: storage** (an SD card driver, then files), so that the host key, the allowed keys and a
  new kernel have somewhere to live; and port 23 removed.
- Pi 4, finished off on the board (2026-11-26): the card's real address from the firmware's mailbox (`board`
  prints what it says), the RNG200 generator (started by `net eth`), and the caches emptied in the boot stub.
- Pi 4 Ethernet (docs/genet.md): **works on the real board, 2026-11-26**: `net eth`, an address from a home
  router, example.com fetched, pinged and used from another machine. The first driver here written against
  hardware QEMU does not have, brought up with `load` in five builds.
- Pi 4: **booted on a real board 2026-11-26** (0.0.17; docs/pi4.md): console, timer, GIC, MMU,
  fault report, the arm's arithmetic. The first time anything here ran outside QEMU.
- Pi 5: written 2026-11-26 from a running board's device tree (docs/pi5.md): console, GIC, timer, MMU, shell.
  Never run: QEMU has no model, and the first boot needs a cable for the debug connector and an SD card.

## Milestones
1. ✅ UART shell (help/about/echo) — boots in QEMU; not yet tried on real hardware.
2. ✅ Exception vectors, GIC-400 (Pi 4) / local IRQ controller (Pi 3), ARM generic timer — 100 Hz tick,
   `uptime`/`ticks`/`crash` in the shell; boots in QEMU raspi3b and raspi4b; not yet tried on real hardware.
   Since 0.0.4 interrupts are masked and polled after `wfi`, and a fault re-enters `main`: no handler
   outside cancho. Preemption (milestone 4) will need real interrupt entry (docs/issues/04).
3. MMU: identity map, then kernel/user split.
   - ✅ Identity map with the MMU and caches on: code read+execute, constants read-only, data/heap/stack
     read+write and never executable (WXN), peripherals as device memory, page 0 unmapped. The map is
     decided and the tables are filled in cancho (`memory_map`, `map` in `src/kernel.cho`). `mem`,
     `crash null`, `crash write` in the shell. QEMU raspi3b and raspi4b; not yet on real hardware
     (the data cache is enabled without an invalidate first — check on a real Pi).
   - Kernel/user split (TTBR1 for the kernel, EL0, per-task tables): with milestone 4, which gives it a user.
4. Tasks, scheduler, capability-based IPC (seL4-like; cancho's effect rows ≈ capabilities).
5. Framebuffer via firmware mailbox + bitmap font (text on HDMI).
6. SD card (EMMC2) + FAT; load programs.
7. Userland ABI + small libc (or a Linux-syscall compatibility layer à la Asterinas) — needed
   before any clang-compiled C program can run. Until then, C only links *into* the kernel.

## Network (2026-11-26)
First slice built: IPv4 over SLIP on the second serial port, `ping` and a UDP echo answered, in QEMU
(docs/network.md). It starts on a serial line because QEMU's Pi 4 has no Ethernet controller, and
every milestone here boots in QEMU. Second slice (same day): QEMU's `virt` machine as a third board, a virtio-net driver, Ethernet
frames and ARP; `ping` from Linux over a tap interface in CI. Third slice (same day): TCP in `inet`, passive, port 7, a buffer of one segment whose room is the window
(state owned by the caller, so `inet` is still pure), and the kernel speaking first (`ping <address>`, with an ARP request
on the card). Fourth slice: the shell over a connection (port 23, off until `net shell on` at the console; `inet` gained a port
the caller reads and writes). Fifth slice: the kernel ends a connection (`exit`, five minutes idle) and opens one (`tcp_dial`; `http <address> <port>`).
Sixth slice (docs/addresses.md): the address is state; DHCP (`net dhcp`), a gateway, DNS (`lookup`, names in `ping` and `http`).
The kernel's network code moved to src/network.cho, its console and clock to src/base.cho.
Randomness (docs/random.md): virtio-rng and the Pi 3's generator feed a small pool, and connections begin at a random number;
the Pi 4's generator waits for a board. Next: SSH as its own package, cancho-ssh,
replacing the open port; a link on pins the console does not use; the Pi 4's Ethernet (GENET), testable only on the board.

## Prior art
seL4 (capabilities), Redox, Theseus, Hubris, Asterinas (Linux ABI in a Rust kernel),
rust-raspberrypi-OS-tutorials, bztsrc/raspi3-tutorial, Circle.

## Cautions
- Don't have agents translate Linux drivers: the result is likely a GPL derivative. Write from
  datasheets (BCM2711 peripherals, PL011, GIC-400, virtio spec).
