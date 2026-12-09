/* kernel.ld -- the x86-64 kernel's link (docs/x86.md 3.1): its image at 32 MB + 64 KB, after the boot block efi.S
   writes at 32 MB; the stack below 32 MB, from efi.S; the heap after the image, to 72 MB; 72 MB to 80 MB is the memory USB's controller reads and writes
   (docs/x86-shell.md, section 7). efi.S checks that 31 MB to
   80 MB is free RAM before it copies the image there. */
ENTRY(main)
SECTIONS
{
    . = 0x2010000;
    .text : { *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    .bss : { *(.bss .bss.* COMMON) }
    __cancho_heap_start = ALIGN(4096);
    __cancho_heap_end = 0x4800000;
}
