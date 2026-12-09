/* kernel.ld -- the x86-64 kernel's link (docs/x86.md 3.1): its image at 16 MB + 64 KB, after the boot block efi.S
   writes at 16 MB; the stack below 16 MB, from efi.S; the heap after the image, to 64 MB. efi.S checks that 15 MB to
   64 MB is free RAM before it copies the image there. */
ENTRY(main)
SECTIONS
{
    . = 0x1010000;
    .text : { *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    .bss : { *(.bss .bss.* COMMON) }
    __cancho_heap_start = ALIGN(4096);
    __cancho_heap_end = 0x4000000;
}
