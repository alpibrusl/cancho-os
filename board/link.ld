/* RAM_BASE is where the board's RAM starts: build.sh links the same objects twice, with 0 for a
   Raspberry Pi (kernel8.img) and 0x40000000 for QEMU's virt machine (kernel-virt.elf). */
ENTRY(_start)
SECTIONS {
    . = RAM_BASE + 0x80000;
    __text_start = .;
    .text : { KEEP(*(.text.boot)) KEEP(*(.text.vectors)) *(.text .text.*) }
    . = ALIGN(4096);              /* page boundaries: each part gets its own permissions (milestone 3) */
    __text_end = .;
    .rodata : { *(.rodata .rodata.*) }
    . = ALIGN(4096);
    __rodata_end = .;
    .data : { *(.data .data.*) }
    . = ALIGN(16);
    __bss_start = .;
    .bss (NOLOAD) : { *(.bss .bss.* COMMON) }
    __bss_end = .;
    /* Eight 4 KB translation tables at an address the kernel can name: the bound of its `tab`
       capability is this range (src/kernel.cho), and the image below it is what `code` holds.
       7.5 MB for the image, from 0x80000 to 8 MB (docs/memory.md). */
    ASSERT(. <= RAM_BASE + 0x800000, "the kernel image has grown past 8 MB: move the tables, and the bounds in src/kernel.cho (docs/memory.md)")
    . = RAM_BASE + 0x800000;
    __tables = .;
    . += 8 * 4096;
    /* one page after the tables: its first word is the fault note (board/boot.S, `fault` in src/kernel.cho) */
    __fault_note = .;
    . += 4096;
    /* 64 KB a device reads and writes on its own (`dma` in src/kernel.cho): a network card's queues and packets */
    . = RAM_BASE + 0x810000;
    . += 0x10000;
    /* 8 MB where a kernel sent over the serial line waits (`stage` in src/kernel.cho, docs/load.md): a mark,
       its length, then the image. board/boot.S copies it from here. A file sent with `put` and a program's
       draft and input wait here too (docs/update.md, docs/tools.md). */
    __stage = .;
    . += 0x800000;
    __stage_end = .;
    /* 512 KB after the stage (since #198, docs/usb-isoch.md D1): the USB controller's rings and the scratchpad pages it asks for (`xhci` in src/kernel.cho,
       docs/usb.md, #94). Device memory, as `dma` is, so a controller reads and writes it on its own; the heap starts after it. */
    __xhci = .;
    . += 0x80000;
    /* 64 KB after them: an NVMe drive's queues and one data page (src/nvme.cho, docs/pi5-ssd.md 3.2), device memory too */
    __nvme = .;
    . += 0x10000;
    /* what cancho's runtime takes its region chunks from: the rest of the RAM the kernel maps */
    __mapped_start = RAM_BASE + 0x1000;
    __copier = RAM_BASE + 0x2000;
    /* cores 1 to 3 (docs/cores.md, 7.1): the landing page, where a core waits when it runs no cancho code, and their stacks,
       64 KB each; their mailboxes are at 0x4000. Core 0's stack is what is left below the image, 256 KB. */
    __landing = RAM_BASE + 0x1000;
    __cancho_core_stacks = RAM_BASE + 0x10000;
    __cancho_heap_start = ALIGN(4096);
    __cancho_heap_end = RAM_BASE + 0x2a100000;
    /* 256 MB above the heap where programs run, four blocks of 64 MB (`progs` in src/kernel.cho, docs/programs.md
       sections 6 and 12): the kernel's allocator never reaches it. Below 0x3b400000, where the firmware's memory for the GPU
       begins on a Pi 3 and a Pi 4 with no `gpu_mem` in config.txt (76 MB at the top of the first gigabyte). */
    __programs_end = RAM_BASE + 0x3a100000;
    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
