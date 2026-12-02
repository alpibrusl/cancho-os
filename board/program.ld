/* A program's link (docs/loaded-programs.md): every program at one virtual address, since each has a translation table of
   its own. Three parts, each beginning on a page of its own and said outright, so that the loader never guesses: code
   (read and execute), constants (read), data (read and write). The heap is what is left of the program's 48 MB from
   0x4000000000 (`user.base`, `user.top`): the 257th gigabyte of addresses, where no board this kernel runs on has RAM or
   a device, so a program's addresses are never the kernel's (docs/loaded-programs.md, section 9). */
ENTRY(cancho_program_start)
PHDRS {
    code PT_LOAD FLAGS(5);
    constants PT_LOAD FLAGS(4);
    data PT_LOAD FLAGS(6);
}
SECTIONS {
    . = 0x4000000000;
    .text : { *(.text .text.*) } :code
    . = ALIGN(4096);
    /* the table of addresses the linker fills in is never written when the program runs: it is with the constants */
    .rodata : { *(.rodata .rodata.*) *(.got .got.*) } :constants
    . = ALIGN(4096);
    .data : { *(.data .data.*) } :data
    .bss : { *(.bss .bss.* COMMON) } :data
    . = ALIGN(4096);
    __cancho_heap_start = .;
    __cancho_heap_end = 0x4003000000;
    /DISCARD/ : { *(.eh_frame) *(.eh_frame_hdr) *(.comment) *(.note.*) }
}
