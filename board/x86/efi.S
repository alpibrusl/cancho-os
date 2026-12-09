// efi.S -- BOOTX64.EFI: what UEFI starts from a stick, and what the Pi's firmware does for boot.S, nothing more
// (docs/x86.md 3.1). A PE32+ header written by hand, as Linux's EFI stub is, before code that is position
// independent until the kernel is copied to its address:
//   1. takes the screen (GOP), the ACPI root (the configuration table) and the memory map from the firmware;
//   2. checks that 31 MB to 80 MB is free RAM in the map (the stack, the boot block, the kernel and its heap), and
//      that the screen is at 80 MB or above, where the kernel may write; if not, says why on the firmware's console
//      (and, for the memory, the map's pieces there and the large free ones) and goes back to it after a minute;
//   3. leaves the firmware (ExitBootServices), writes the boot block at 32 MB, copies the kernel to 32 MB + 64 KB,
//      sets the stack below 32 MB and calls the kernel's `main`.
// No firmware function is called after step 3. The kernel's flat image is included (kernel.bin), and its `main`
// is given by the build as KMAIN. Calls into the firmware follow the Microsoft x64 convention: rcx, rdx, r8, r9,
// then the stack, with 32 bytes of shadow space and the stack aligned to 16.

#define BLOCK      0x2000000
#define KERNEL_AT  0x2010000
#define FREE_FROM  0x1f00000
#define FREE_TO    0x5000000
#define MAP_ROOM   0xbf00

    .text
image_start:
// ---- the DOS header: "MZ", and at 0x3c where the PE header is
    .ascii  "MZ"
    .org    0x3c
    .long   pe_header - image_start

// ---- the PE header
    .org    0x40
pe_header:
    .ascii  "PE\0\0"
    .short  0x8664                          // machine: x86-64
    .short  2                               // sections: .text and .reloc
    .long   0                               // time stamp
    .long   0                               // symbol table
    .long   0                               // symbols
    .short  optional_end - optional_start   // the optional header's size: 240
    .short  0x0022                          // an executable image, large addresses
optional_start:
    .short  0x020b                          // PE32+
    .byte   0, 0                            // linker version
    .long   text_end - text_start           // size of code
    .long   text_end - text_start           // size of initialized data
    .long   0                               // size of uninitialized data
    .long   efi_main - image_start          // entry point
    .long   text_start - image_start        // base of code
    .quad   0x10000000                      // image base (it runs wherever it is put: no address is absolute before step 3)
    .long   0x1000                          // section alignment
    .long   0x1000                          // file alignment: a section's place in the file is its place in memory
    .short  0, 0, 0, 0, 0, 0                // OS, image and subsystem versions
    .long   0                               // Win32 version
    .long   image_end - image_start         // size of image
    .long   text_start - image_start        // size of headers
    .long   0                               // checksum
    .short  10                              // subsystem: an EFI application
    .short  0                               // DLL characteristics
    .quad   0, 0, 0, 0                      // stack and heap reserve and commit
    .long   0                               // loader flags
    .long   16                              // data directories
    .quad   0, 0, 0, 0, 0                   // export, import, resource, exception, certificate
    .long   reloc_start - image_start       // base relocations: one empty block, for firmware that wants the table
    .long   reloc_used_end - reloc_start
    .quad   0, 0, 0, 0, 0, 0, 0, 0, 0, 0    // the other ten
optional_end:

// ---- the sections
    .ascii  ".text\0\0\0"
    .long   text_end - text_start           // virtual size
    .long   text_start - image_start        // virtual address
    .long   text_end - text_start           // raw size
    .long   text_start - image_start        // raw place
    .long   0, 0
    .short  0, 0
    .long   0xe0000060                      // code, initialized data; execute, read, write
    .ascii  ".reloc\0\0"
    .long   reloc_end - reloc_start
    .long   reloc_start - image_start
    .long   reloc_end - reloc_start
    .long   reloc_start - image_start
    .long   0, 0
    .short  0, 0
    .long   0x42000040                      // initialized data, discardable, read

    .org    0x1000
text_start:

efi_main:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    mov     %rsp, %rbp
    and     $-16, %rsp
    sub     $64, %rsp
    mov     %rcx, image_handle(%rip)
    mov     %rdx, system_table(%rip)
    mov     64(%rdx), %rax
    mov     %rax, con_out(%rip)
    mov     96(%rdx), %rax
    mov     %rax, boot_services(%rip)

    lea     said_start(%rip), %rsi
    call    say

    // 1. the screen: LocateProtocol(&GOP, NULL, &gop); its mode, the mode's information
    lea     gop_guid(%rip), %rcx
    xor     %edx, %edx
    lea     gop(%rip), %r8
    mov     boot_services(%rip), %rax
    call    *320(%rax)
    lea     said_no_screen(%rip), %rsi
    test    %rax, %rax
    jnz     refuse
    mov     gop(%rip), %rax
    mov     24(%rax), %rax
    mov     24(%rax), %rbx
    mov     %rbx, fb_base(%rip)
    mov     32(%rax), %rbx
    mov     %rbx, fb_size(%rip)
    mov     8(%rax), %rax
    mov     4(%rax), %ebx
    mov     %rbx, fb_width(%rip)
    mov     8(%rax), %ebx
    mov     %rbx, fb_height(%rip)
    mov     12(%rax), %ebx
    mov     %rbx, fb_format(%rip)
    mov     32(%rax), %ebx
    mov     %rbx, fb_line(%rip)
    // format 3 is "no pixels, only the firmware's drawing": the kernel cannot use it
    cmpq    $3, fb_format(%rip)
    jae     refuse
    // the screen, every line of it, at 80 MB or above and below 1 TB
    lea     said_screen_where(%rip), %rsi
    mov     fb_base(%rip), %rax
    cmp     $FREE_TO, %rax
    jb      refuse
    mov     fb_line(%rip), %rax
    imul    fb_height(%rip), %rax
    shl     $2, %rax
    add     fb_base(%rip), %rax
    mov     $0x10000000000, %rbx
    cmp     %rbx, %rax
    ja      refuse

    // the ACPI root: the configuration table's entry for ACPI 2.0, else for 1.0 (a GUID and a pointer, 24 bytes)
    lea     acpi20_guid(%rip), %rdi
    call    config_table
    test    %rax, %rax
    jnz     1f
    lea     acpi10_guid(%rip), %rdi
    call    config_table
1:  mov     %rax, acpi_root(%rip)

    // 2 and 3. the map, the check of 31 MB to 80 MB, and leaving; a map that changed in between is asked again
    movl    $3, tries(%rip)
get_map:
    movq    $MAP_ROOM, map_size(%rip)
    lea     map_size(%rip), %rcx
    lea     map(%rip), %rdx
    lea     map_key(%rip), %r8
    lea     desc_size(%rip), %r9
    lea     desc_version(%rip), %rax
    mov     %rax, 32(%rsp)
    mov     boot_services(%rip), %rax
    call    *56(%rax)
    lea     said_no_map(%rip), %rsi
    test    %rax, %rax
    jnz     refuse
    call    check_free
    test    %eax, %eax
    jnz     not_free
    mov     image_handle(%rip), %rcx
    mov     map_key(%rip), %rdx
    mov     boot_services(%rip), %rax
    call    *232(%rax)
    test    %rax, %rax
    jz      left
    decl    tries(%rip)
    jnz     get_map
    lea     said_not_left(%rip), %rsi
    jmp     refuse

// The firmware is left: nothing of it is called again.
left:
    cli
    mov     $BLOCK, %rsp
    mov     $BLOCK, %rdi
    movabs  $0x31584f48434e4143, %rax       // "CANCHOX1"
    mov     %rax, 0(%rdi)
    mov     fb_base(%rip), %rax
    mov     %rax, 8(%rdi)
    mov     fb_size(%rip), %rax
    mov     %rax, 16(%rdi)
    mov     fb_width(%rip), %rax
    mov     %rax, 24(%rdi)
    mov     fb_height(%rip), %rax
    mov     %rax, 32(%rdi)
    mov     fb_line(%rip), %rax
    mov     %rax, 40(%rdi)
    mov     fb_format(%rip), %rax
    mov     %rax, 48(%rdi)
    mov     acpi_root(%rip), %rax
    mov     %rax, 56(%rdi)
    mov     map_size(%rip), %rax
    mov     %rax, 64(%rdi)
    mov     desc_size(%rip), %rcx
    mov     %rcx, 72(%rdi)
    xor     %edx, %edx
    div     %rcx
    mov     %rax, 80(%rdi)
    movq    $(kernel_end - kernel), 88(%rdi)
    // the map after the block's first 256 bytes
    lea     map(%rip), %rsi
    lea     0x100(%rdi), %rdi
    mov     map_size(%rip), %rcx
    cld
    rep movsb
    // the kernel to its address
    lea     kernel(%rip), %rsi
    mov     $KERNEL_AT, %rdi
    mov     $(kernel_end - kernel), %rcx
    rep movsb
    mov     $KMAIN, %rax
    call    *%rax
halt:
    hlt
    jmp     halt

// rdi: a GUID. Answers in rax the pointer of the configuration table's entry with it, or 0.
config_table:
    mov     system_table(%rip), %rdx
    mov     104(%rdx), %rcx
    mov     112(%rdx), %rsi
    mov     (%rdi), %r8
    mov     8(%rdi), %r9
1:  test    %rcx, %rcx
    jz      3f
    cmp     (%rsi), %r8
    jne     2f
    cmp     8(%rsi), %r9
    jne     2f
    mov     16(%rsi), %rax
    ret
2:  add     $24, %rsi
    dec     %rcx
    jmp     1b
3:  xor     %eax, %eax
    ret

// Whether FREE_FROM to FREE_TO is covered by pieces of the map the system may take once the firmware is left
// (types 3 and 4, the firmware's boot code and data, and 7, free): eax 0 if so, 1 if not. A cursor is moved to the
// end of any such piece that holds it, until it passes FREE_TO or no piece holds it.
check_free:
    mov     desc_size(%rip), %r11
    cmp     $40, %r11
    jb      5f
    mov     $FREE_FROM, %r10
1:  cmp     $FREE_TO, %r10
    jae     4f
    lea     map(%rip), %rsi
    mov     map_size(%rip), %rcx
    xor     %r8d, %r8d
2:  cmp     %r11, %rcx
    jb      3f
    mov     (%rsi), %eax
    cmp     $3, %eax
    je      6f
    cmp     $4, %eax
    je      6f
    cmp     $7, %eax
    jne     7f
6:  mov     8(%rsi), %rdx
    cmp     %r10, %rdx
    ja      7f
    mov     24(%rsi), %rax
    shl     $12, %rax
    add     %rdx, %rax
    cmp     %r10, %rax
    jbe     7f
    mov     %rax, %r10
    mov     $1, %r8d
7:  add     %r11, %rsi
    sub     %r11, %rcx
    jmp     2b
3:  test    %r8d, %r8d
    jnz     1b
5:  mov     $1, %eax
    ret
4:  xor     %eax, %eax
    ret

// rsi: a line of ASCII ending in 0, said on the firmware's console (OutputString takes UTF-16).
say:
    lea     wide(%rip), %rdi
    mov     $255, %ecx
1:  movzbl  (%rsi), %eax
    test    %eax, %eax
    jz      2f
    mov     %ax, (%rdi)
    inc     %rsi
    add     $2, %rdi
    dec     %ecx
    jnz     1b
2:  movw    $0, (%rdi)
    sub     $40, %rsp
    mov     con_out(%rip), %rcx
    lea     wide(%rip), %rdx
    call    *8(%rcx)
    add     $40, %rsp
    ret

// 31 MB to 80 MB is not free: the pieces of the map in it, and the free pieces of 48 MB or more anywhere, said, so
// a photograph of the screen tells where the kernel could go.
not_free:
    lea     said_not_free(%rip), %rsi
    call    say
    lea     said_in_range(%rip), %rsi
    call    say
    xor     %edi, %edi
    call    dump
    lea     said_free_big(%rip), %rsi
    call    say
    mov     $1, %edi
    call    dump
    lea     said_not_free(%rip), %rsi
    jmp     refuse

// edi 0: every piece of the map that meets 31 MB to 80 MB; edi 1: every free piece (type 7) of 48 MB or more.
// One line each: its type, its start and its pages, in hexadecimal.
dump:
    push    %rbx
    push    %r12
    push    %r13
    mov     %edi, %r13d
    lea     map(%rip), %rbx
    mov     map_size(%rip), %r12
1:  cmp     desc_size(%rip), %r12
    jb      3f
    test    %r13d, %r13d
    jnz     4f
    mov     8(%rbx), %rax
    cmp     $FREE_TO, %rax
    jae     2f
    mov     24(%rbx), %rcx
    shl     $12, %rcx
    add     %rcx, %rax
    cmp     $FREE_FROM, %rax
    jbe     2f
    jmp     5f
4:  cmpl    $7, (%rbx)
    jne     2f
    cmpq    $12288, 24(%rbx)
    jb      2f
5:  lea     line(%rip), %rdi
    movl    $0x70797420, (%rdi)             // " typ"
    movl    $0x20202065, 4(%rdi)            // "e   "
    mov     (%rbx), %eax
    add     $7, %rdi
    mov     $2, %ecx
    call    hex
    movl    $0x20746120, (%rdi)             // " at "
    add     $4, %rdi
    mov     8(%rbx), %rax
    mov     $16, %ecx
    call    hex
    movl    $0x67617020, (%rdi)             // " pag"
    movw    $0x7365, 4(%rdi)                // "es"
    movb    $0x20, 6(%rdi)
    add     $7, %rdi
    mov     24(%rbx), %rax
    mov     $8, %ecx
    call    hex
    movl    $0x000a0d, (%rdi)               // "\r\n"
    lea     line(%rip), %rsi
    call    say
2:  add     desc_size(%rip), %rbx
    sub     desc_size(%rip), %r12
    jmp     1b
3:  pop     %r13
    pop     %r12
    pop     %rbx
    ret

// rax in hexadecimal, ecx digits, to rdi; rdi left after them.
hex:
    lea     (%rdi,%rcx), %rdi
    push    %rdi
1:  dec     %rdi
    mov     %eax, %edx
    and     $15, %edx
    add     $48, %edx
    cmp     $58, %edx
    jb      2f
    add     $39, %edx
2:  mov     %dl, (%rdi)
    shr     $4, %rax
    dec     %ecx
    jnz     1b
    pop     %rdi
    ret

// rsi: why. Said, a minute to read it (or photograph it), and back to the firmware with "load error".
refuse:
    call    say
    mov     $60000000, %ecx
    mov     boot_services(%rip), %rax
    call    *248(%rax)
    movabs  $0x8000000000000001, %rax
    mov     %rbp, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret

    .p2align 3
gop_guid:       .long 0x9042a9de
                .short 0x23dc, 0x4a38
                .byte 0x96, 0xfb, 0x7a, 0xde, 0xd0, 0x80, 0x51, 0x6a
acpi20_guid:    .long 0x8868e871
                .short 0xe4f1, 0x11d3
                .byte 0xbc, 0x22, 0x00, 0x80, 0xc7, 0x3c, 0x88, 0x81
acpi10_guid:    .long 0xeb9d2d30
                .short 0x2d88, 0x11d3
                .byte 0x9a, 0x16, 0x00, 0x90, 0x27, 0x3f, 0xc1, 0x4d

said_start:         .asciz "cancho-os: started by UEFI; taking the screen, the memory map and ACPI, then leaving the firmware\r\n"
said_no_screen:     .asciz "cancho-os: the firmware gave no screen with pixels (GOP)\r\n"
said_screen_where:  .asciz "cancho-os: the screen is below 80 MB or above 1 TB, where the kernel does not write\r\n"
said_no_map:        .asciz "cancho-os: the firmware gave no memory map that fits 48 KB\r\n"
said_not_free:      .asciz "cancho-os: the memory from 31 MB to 80 MB is not free, and the kernel runs there\r\n"
said_in_range:      .asciz "cancho-os: what the map has from 31 MB to 80 MB:\r\n"
said_free_big:      .asciz "cancho-os: the free pieces of 48 MB or more:\r\n"
said_not_left:      .asciz "cancho-os: the firmware would not be left (ExitBootServices)\r\n"

    .p2align 3
image_handle:   .quad 0
system_table:   .quad 0
boot_services:  .quad 0
con_out:        .quad 0
gop:            .quad 0
fb_base:        .quad 0
fb_size:        .quad 0
fb_width:       .quad 0
fb_height:      .quad 0
fb_line:        .quad 0
fb_format:      .quad 0
acpi_root:      .quad 0
map_size:       .quad 0
map_key:        .quad 0
desc_size:      .quad 0
desc_version:   .quad 0
tries:          .quad 0
wide:           .fill 256, 2, 0
line:           .fill 64, 1, 0
    .p2align 4
map:            .fill MAP_ROOM, 1, 0

    .p2align 4
kernel:
    .incbin "kernel.bin"
kernel_end:

    .p2align 12
text_end:
reloc_start:
    .long   0                               // one block, for page 0, with no entries
    .long   8
reloc_used_end:
    .p2align 12
reloc_end:
image_end:
