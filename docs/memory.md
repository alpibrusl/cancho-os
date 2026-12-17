# The kernel's memory: where the image ends and what comes after it

> **Status: built (0.0.55); measured in QEMU only** (raspi3b and virt, QEMU 8.2; this runner has no raspi4b).
> A real Pi 4 has booted the kernel of the layout before this one; **this layout has not been on a board.**

## Why it moved

The firmware loads `kernel8.img` at 0x80000. Until 0.0.54 the kernel's eight translation tables sat at a fixed
2 MB (they were put at a fixed address on 2026-11-25, docs/ROADMAP.md, so that a capability's bound can name them),
and everything of the image, code, constants, data and `.bss`, had to end below them: 1.5 MB.

- Through LLVM the kernel grew from 349,232 bytes (0.0.30) to 790,888 (0.0.52); at 0.0.54, built by cancho's main
  of today (f85df62), it is 746,488.
- Built by cancho's own backend (`BACKEND=native ./build.sh`), the kernel of 0.0.54 did not fit: with cancho's main
  merged with its register-allocator branch (N9, cancho#875, not merged), the layout refused it "past a `limit` of
  the layout, by 566,208 bytes", so its image and `.bss` end at 0x28a3c0. CI's native run failed for that reason.
- After the tables came the fault note, the 64 KB `dma`, and the 2 MB `stage`, where a kernel sent with `load`
  waits (docs/load.md), a file sent with `put` (docs/update.md) and a program's draft and input (docs/tools.md).
  So a kernel bigger than 2 MB could not be loaded or `put` either, even had it been placed.

The project's owner decided to move the tables up and grow the stage. The numbers are chosen here.

## The map, before and after

Offsets from where RAM starts (`k[14]`: 0 on a Pi, 0x40000000 on QEMU's virt). Every capability's bound lists
both: `0x800000..0x808000,0x40800000..0x40808000` is the tables on a Pi and on virt.

| | before (to 0.0.54) | from 0.0.55 |
|---|---|---|
| page 0 | unmapped (a null dereference faults) | the same |
| the stack, down from the image; `__mapped_start` 0x1000, `__copier` 0x2000 | 0x1000 .. 0x80000 | the same |
| since cores 1 to 3 run (docs/cores.md, 7.1): their landing page (`__landing`, device memory), the copier, their mailboxes, their translation tables (two pages each, docs/cores.md 8.1), their stacks (`__cancho_core_stacks`), and core 0's stack, 256 KB down from the image | | 0x1000 .. 0x2000, 0x2000, 0x4000 .. 0x7000, 0x7000 .. 0xd000, 0x10000 .. 0x40000, 0x40000 .. 0x80000 |
| the image: code, constants, data, `.bss` (`code` reads 0x80001 ..) | 0x80000 .. at most **0x200000** (1.5 MB) | 0x80000 .. at most **0x800000** (7.5 MB) |
| eight translation tables (`tab`) | 0x200000 .. 0x208000 | 0x800000 .. 0x808000 |
| the fault note, its first word (`fault`, board/boot.S) | 0x208000 .. 0x208008 | 0x808000 .. 0x808008 |
| `dma`, mapped as device memory | 0x210000 .. 0x220000 | 0x810000 .. 0x820000 |
| `stage` | 0x220000 .. 0x420000 (**2 MB**) | 0x820000 .. 0x1020000 (**8 MB**) |
| the controller's rings and its scratchpad pages (`__xhci`, 256 KB since 0.0.96, 512 KB since #198 for a camera's stream: docs/usb-isoch.md D1; device memory, docs/usb.md, #94) | none | 0x1020000 .. 0x10a0000 |
| an NVMe drive's queues and one data page (`__nvme`, 64 KB since 2026-12-17; device memory; [`pi5-ssd.md`](pi5-ssd.md), 3.2) | none | 0x10a0000 .. 0x10b0000 |
| the heap (`__cancho_heap_start` .. `_end`) | 0x420000 .. 0x3c000000 (1,002,307,584 bytes) | 0x10b0000 .. 0x3c000000 (989,134,848 bytes) |
| the peripherals | as before | as before |

`mem` prints the map the kernel made. In QEMU (raspi3b), for the image of 0.0.55 built by cancho's own backend
with N9 (an image of LLVM differs in where its code and constants end, and nothing else):

```
  0x1000 - 0x80000  rw-  stack
  0x80000 - 0x26c000  r-x  kernel code
  0x26c000 - 0x286000  r--  kernel constants
  0x286000 - 0x810000  rw-  kernel data
  0x810000 - 0x820000  rw- device  a card's memory
  0x820000 - 0x3c000000  rw-  kernel data and heap
  0x3f000000 - 0x40200000  rw- device  peripherals
```

On virt each RAM address is 0x40000000 more (`0x40810000 - 0x40820000  rw- device  a card's memory`), and the
symbols of the LLVM link say the same: `__tables` 0x800000, `__fault_note` 0x808000, `__stage` 0x820000,
`__stage_end` and `__cancho_heap_start` 0x1020000; on virt 0x40800000 and so on, `__cancho_heap_end` 0x7c000000.

## The numbers, and why each

- **The tables at 8 MB (0x800000).** 7.5 MB for the image: 3.5 times what cancho's backend made of the kernel
  of 0.0.54 with N9 (2,139,072 bytes to the end of `.bss`), 2.7 times the image cancho's main makes of 0.0.55
  (2,838,768 bytes), ten times LLVM's (766,672 bytes to the end of `.bss`). 8 MB is a multiple of 2 MB, so the walk of `map` gives the RAM after the stage 2 MB blocks again from
  0xa00000, as it did from 0x400000 before.
- **Everything after the tables moves by the same 6 MB.** The fault note, `dma` and the stage keep their order and
  their offsets from one another, so every address inside `dma` moved by exactly 0x600000 (`k[14] + 0x217000`, the
  disk's queue, became `k[14] + 0x817000`, and so on) and `dma` keeps its 64 KB alignment: nothing inside it
  falls differently against a page or a 2 MB block than before.
- **The stage is 8 MB.** It must hold any image the room below the tables holds, 16 bytes in (the mark and the
  length, docs/load.md): 7.5 MB and 16 bytes at least. The next size that is a power of two is 8 MB, and the half
  that is left over is the room a program's draft and its input are given (below).
- **Nothing new is reached.** The top of the RAM the kernel maps, 0x3c000000 (960 MB, below the GPU's share on a
  Pi 3, and well inside the 1 GB QEMU's virt is given here), is where it was: the move changes which part of what
  the kernel already mapped read-write is what, and the heap is 12 MB (12,582,912 bytes) smaller for it. Below
  0x80000 nothing changed: page 0 unmapped, the stack, the copier at 0x2000. What the firmware leaves in low RAM
  (the stub that parks cores 1 to 3, the device tree it places) the kernel does not read, and the heap already
  covered whatever was above 0x420000. On QEMU's virt the ELF still begins at 0x80000, so QEMU still puts its device
  tree in the half megabyte below it (QEMU's `hw/arm/boot.c`; not measured here), where the stack is.
- **The tables are enough.** `map` had eight 4 KB tables (`next_table`); fifteen since the programs' RAM above the first gigabyte (docs/blocks.md, section 8), the seven more in the pages after the fault note, `0x809000` to `0x810000`. The most a map needs is seven: the top
  table, one for each gigabyte that holds RAM or peripherals (two on a Pi 3, a Pi 4 and virt), and one for each
  2 MB block that holds more than one permission: the first (stack and the start of the code), the one where the
  code ends, the one where the constants end, and the one at 8 MB (the image's data, the tables, the fault note,
  `dma` and the stage's first 1.9 MB). A bigger image cannot make more than those, since each end is one block.
  (Counted from `map`, not measured: `mem` would print a range the tables could not map.)

## The limits

| | before | from 0.0.55 | why |
|---|---|---|---|
| a kernel `load`ed (docs/load.md) | 1 KB to 2,097,136 bytes ("1 KB to 2 MB") | 1 KB to **8,388,592** bytes ("1 KB to 8 MB") | the stage less its 16 bytes of mark and length, as before |
| a file `put` over SSH (docs/update.md) | 1 to 2,097,136 bytes | 1 to **8,388,592** bytes | it waits in the stage at the same place |
| a program's draft (`ksys.write`, 27 past it; docs/tools.md) | 1,047,552 bytes (from 16 to 1 KB short of 1 MB) | **4,193,280** bytes (from 16 to 1 KB short of 4 MB) | the stage's first half: the draft is written while the input it may be made from waits in the second |
| a program's input, collected over SSH (`ksys.input_room`) | 983,040 bytes, 1 MB in | **4,128,768** bytes, 4 MB in | the second half, less the last 64 KB |
| the line kept while the input is collected (`ksys.line_at`) | the last 32 KB | the last 32 KB | unchanged |

One of the old numbers was said wrongly elsewhere and is corrected there: docs/tools.md gave a draft "2 MB less a
little", and it was 1 MB less a little.

A kernel of this layout cannot be bigger than 7.5 MB, but `load` takes up to the stage's 8 MB: it is the stage that
bounds what can be received, and an image is copied to 0x80000 from 0x820010, a lower address, a byte at a time
forward, so the copy never overwrites a byte it has not read yet, whatever its length (board/boot.S, `copier`).

What a bigger file costs is time: the serial line moved 127,464 bytes in 11.2 s on the real Pi 4 (docs/load.md),
so a full stage would take about twelve minutes there; over SSH a `put` is bounded by the network instead.

## What changed, file by file

- `board/link.ld` (its `ASSERT` is now 8 MB), `board/pi.layout` and `board/virt.layout` (`limit 0x800000`, the
  tables `at 0x800000`, `dma` `at 0x810000`, the stage `skip 0x800000`). `board/boot.S` changes only a comment: it
  names the tables, the fault note and the stage by their symbols, never by address.
- Five bounds, in `main` (`narrow`) and in every signature that carries one: `tab`, `code`, `fault`, `dma`, `stage`.
  `docs/authority.txt` changed in exactly those five lines and in nothing else.
- The addresses those functions use, `k[14] +` an offset: `next_table`, `map`, `mmu_on`'s `ttbr0_el1`, `memory_map`,
  `report_fault` (an address in the image is below 8 MB now), the fault note's two reads, `load`, `put`, the
  virtio and GENET queues (src/network.cho), the disk's queue (src/disk.cho), and the stage's users (src/ksys.cho,
  src/kernel.cho).

## What was measured

At the commit that adds this file, QEMU 8.2.2 (raspi3b and virt; no raspi4b on this machine).

The compilers: cancho's main at f85df62 (what CI's `CANCHO_REF: main` builds today), and the same merged with its
register-allocator branch (N9, cancho#875, not merged). Sizes are of `kernel8.img` built with no key in it (CI builds
it with one, which adds 32 bytes through LLVM and 4,096 natively); "the end" is where `.bss` ends, which is what the
link and the layout hold below 8 MB.

| the kernel | 0.0.54, the tables at 2 MB | 0.0.55, the tables at 8 MB |
|---|---|---|
| through LLVM (cancho's main) | 746,488 bytes | 746,488 bytes (with a key, the end at 0x13b2d0); boots |
| cancho's own backend, cancho's main | refused, "past a `limit` of the layout, by 1,283,008 bytes" | 2,838,768 bytes (constants end at 0x335000); boots |
| cancho's own backend, with N9 | refused, by 566,208 bytes | 2,121,968 bytes (constants end at 0x286000); boots |

Every step of `.github/workflows/qemu.yml` that runs here was run for each of the three images of 0.0.55, in a copy
of the repository, in the workflow's order, built as CI builds them (with a key: 746,520, 2,842,864 and 2,126,064
bytes). For LLVM, eight steps were run a second time after faults of the script that ran them here, not of the kernel
(a compiler's path it had mangled, a file of 300,000 bytes a later step had replaced, `-nic none`, and the
network tools this machine lacked at first):

| | through LLVM | native, cancho's main | native, with N9 |
|---|---|---|---|
| steps run | 32 | 32 | 32 |
| passed | 31 | 30 | 31 |
| `ping, from Linux's own stack` | not run here: this machine's kernel has no SLIP line discipline (`SLIP_set_disc(1): Invalid argument`) | the same | the same |
| `a tool writes a file` | passed | failed at one line: `hash` typed one second after a `replace` on the Pi 3's SD card had not answered when QEMU was stopped. With ten more lines of time after it, the same commands on the same volume answer, and the hash is the one wanted | passed |

So CI's native run stays allowed to fail (`continue-on-error`) although its image is now placed: it is required once a
whole run of it has passed on the runner, which this machine could not show.

On the runner it then did: cancho-os#70's push run passed every step of the native session, and with cancho#879
(N9, slice 3: the native kernel 1,466,608 bytes, about a third fewer instructions) the native run is required
(2026-11-28). The PR that made it so is the first run that judges it. Its first runs failed in the build, not the boot:
#71 gave a program a block of its own (`system ... runs`), which cancho's native backend refused until cancho#881
(2026-11-29). With it the native kernel of 0.0.55 is 1,482,992 bytes, and boots and passes the session's steps, measured in QEMU.
On the runner the next run then failed at the line of the table above: `hash TEXT.TXT` after a `replace` on the Pi 3's
SD card had not answered when test.sh stopped QEMU, one second after typing it. test.sh now waits after the last line
until the shell's prompt is back, at most `SETTLE` seconds (10): a 3 MB `hash` on the SD card, natively, is lost with
`SETTLE=0` and answered, the right digest, three seconds later with the wait. A short session ends as soon as before.

(QEMU here has no `efi-virtio.rom`, which virt's default card asks for: `load.sh` on virt was run from a copy with
`-nic none`, which is not committed. `ping over Ethernet` ran, as root, and passed for each.)

What the bigger room and stage do, each tried on both sides of its limit:

| | result |
|---|---|
| `load` of the native image (2,121,968 bytes; past 0.0.54's 2,097,136) on raspi3b, `./load.sh` | "received 2121968 bytes", "starting it", `about` says 0.0.99 |
| CI's `load.sh` step with the image of cancho's main (2,842,864 bytes), raspi3b and virt | started, 0.0.99, on both |
| CI's `put` step with that image as KERNEL8.IMG, over SSH | "kept: 2842864 bytes, read back from the disk with the SHA-256 that was given" |
| `load 8388593` | "usage: load <bytes>, a kernel of 1 KB to 8 MB" |
| `load 8388592`, and the native image with zeros to that length, then `go` and its Adler-32 (raspi3b) | "received 8388592 bytes", "starting it", 0.0.99 answers, `ticks` counts, `crash null` is reported; 5 minutes 16 seconds in all |
| the layout: the native kernel with a constant that makes it end at 0x7ff3c0 | placed, 7,844,080 bytes; boots, `mem` says "0x7fb000 - 0x810000  rw-  kernel data", `crash null` is reported |
| the same, one page longer (the end at 0x8003c0) | refused: "the image has grown past a `limit` of the layout, by this many bytes (960)" |
| the link: the LLVM kernel with a constant that makes it end at 0x7ff2d0 (`__bss_end`) | linked, 7,840,696 bytes; boots, `crash write` is reported |
| the same, one page longer | refused by ld.lld: "the kernel image has grown past 8 MB: move the tables, and the bounds in src/kernel.cho (docs/memory.md)" |
| `replace` on a Pi 3's SD card, files of 2,000,000, 4,193,280 and 4,193,281 bytes, with 0.0.54 | all three refused, `"rule":"io.write-failed"` (each is past the draft's 1,047,552 bytes) |
| the same with 0.0.55 | the first two replaced, the third refused; `fsck.fat -n` finds nothing wrong, the files are the bytes Python's `replace` gives, and `tests/checklog.py` finds both lines and both files as the record says |
| `put` over SSH of 8,388,593 bytes (virt, LLVM) | "a file of 1 to 8388592 bytes: that is the memory it waits in" |
| `put` of 8,388,592 random bytes as MAX.BIN, then `sum MAX.BIN` | "kept: 8388592 bytes, read back from the disk with the SHA-256 that was given", the SHA-256 this machine gives; `fsck.fat -n` finds nothing wrong and mcopy reads the same bytes; 24.5 s in all |
| `ssh host 'write --create --stdin INMAX.TXT'` with 4,128,769 bytes of input | "the input is longer than a program may be given here (4,128,768 bytes): nothing was run" |
| the same with 4,128,768 bytes | written, `"bytes":4128768`; mcopy reads the same bytes, `fsck.fat -n` and `tests/checklog.py` find nothing wrong |
| `./authority.sh` before docs/authority.txt was changed | fails, with the five bounds as the whole difference |

## What it does not do

- **It has not been on a board.** Every number here was measured in QEMU. On a Pi 4 the only things that could
  differ are the firmware's (what it leaves in low RAM, which the kernel does not read) and the caches,
  which QEMU does not have: `chain` in board/boot.S cleans the caches from `__mapped_start` to the heap's end, the
  same range as before.
- **It does not make the room grow by itself.** A kernel past 7.5 MB is refused by the link (`ASSERT`) and by the
  layout (`limit`), and the tables move again, with the five bounds.
