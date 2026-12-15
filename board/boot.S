// The only assembly in cancho-os. Three jobs:
//   1. boot: leave EL2, enable FP/SIMD, set a stack, zero .bss, wake cores 1 to 3 (docs/cores.md, section 7), call main;
//      cores 1 to 3 go to `cancho_core_wait`, which the compiler writes, on their own stacks
//   2. exceptions: note which vector was taken and enter main again, which reports it (see kernel.cho)
//   3. start a kernel that was loaded over the serial line, in place of this one (docs/load.md), or one that is
//      tried (docs/successor.md), and reset QEMU's virt machine, which has no watchdog, for a try
// Nothing here is called by cancho: the kernel has no foreign function. What it needs from the link
// it reads as memory, at two addresses fixed here and named in its capabilities:
//   image + 0x10   two words, the end of the code and the end of the constants (inside `code`)
//   __fault_note   one word (8 MB + 32 KB above where RAM starts, docs/memory.md), the vector of the fault being reported, -1 for none (`fault`);
//                  then how many errors of the bus the kernel took and went on (`serror`), and the syndrome of the last
.section .text.boot, "ax"
.global _start
_start:
    b       boot
    .balign 16
    .quad   __text_end, __rodata_end
boot:
    mrs     x0, CurrentEL
    lsr     x0, x0, #2
    cmp     x0, #2
    b.ne    at_el1
    // EL2 -> EL1: AArch64 at EL1, no traps of FP to EL2, timers accessible
    mov     x0, #(1 << 31)
    msr     hcr_el2, x0
    mov     x0, #0x33ff
    msr     cptr_el2, x0
    mov     x0, #3
    msr     cnthctl_el2, x0
    msr     cntvoff_el2, xzr
    // SCTLR_EL1 is undefined at reset on a real processor: the bits that must be one, and the MMU off
    ldr     x0, =0x30d00800
    msr     sctlr_el1, x0
    mov     x0, #0x3c5            // EL1h, interrupts masked (they stay masked: the kernel polls, see kernel.cho)
    msr     spsr_el2, x0
    adr     x0, at_el1
    msr     elr_el2, x0
    eret
at_el1:
    mov     x0, #(3 << 20)        // CPACR_EL1.FPEN: no FP/SIMD traps
    msr     cpacr_el1, x0
    adr     x0, vectors
    msr     vbar_el1, x0
    isb
    // Cores 1 to 3: no emptying of caches (the shared levels are core 0's, and in use), and on to the function the compiler
    // writes, which waits for core 0 to give the core something to run, on the core's own 64 KB (docs/cores.md, 7.2)
    mrs     x0, mpidr_el1
    and     x0, x0, #3
    cbz     x0, 4f
    ldr     x1, =__cancho_core_stacks
    add     x1, x1, x0, lsl #16
    mov     sp, x1
    b       cancho_core_wait
4:
    // Whatever is in the caches is not ours: the firmware's, or an earlier kernel's. The kernel turns
    // them on later; they are emptied here, while they are off. Every level of data cache, every set
    // and way of it (the architecture's own recipe), then the instruction cache and the TLB.
    mrs     x0, clidr_el1
    ubfx    w3, w0, #24, #3           // how many levels there are
    cbz     w3, 9f
    mov     w10, #0                   // the level
5:  add     w2, w10, w10, lsl #1
    lsr     w1, w0, w2
    and     w1, w1, #7
    cmp     w1, #2
    b.lo    8f                        // no data cache at this level
    lsl     w11, w10, #1
    msr     csselr_el1, x11
    isb
    mrs     x1, ccsidr_el1
    and     w2, w1, #7
    add     w2, w2, #4                // log2 of a line's bytes
    ubfx    w4, w1, #3, #10           // ways, less one
    clz     w5, w4                    // where the way goes in the operand
    ubfx    w6, w1, #13, #15          // sets, less one
6:  mov     w7, w6
7:  lsl     w8, w4, w5
    orr     w8, w8, w11
    lsl     w9, w7, w2
    orr     w8, w8, w9
    dc      isw, x8
    subs    w7, w7, #1
    b.ge    7b
    subs    w4, w4, #1
    b.ge    6b
8:  add     w10, w10, #1
    cmp     w10, w3
    b.lo    5b
9:  msr     csselr_el1, xzr
    dsb     sy
    ic      iallu
    tlbi    vmalle1
    dsb     sy
    isb
    ldr     x0, =_start
    mov     sp, x0
    ldr     x0, =__bss_start
    ldr     x1, =__bss_end
1:  cmp     x0, x1
    b.hs    2f
    str     xzr, [x0], #8
    b       1b
2:  ldr     x0, =__fault_note         // no fault is being reported
    mov     x1, #-1
    str     x1, [x0]
    str     xzr, [x0, #8]             // and no error of the bus has been taken
    str     xzr, [x0, #16]
    // Whether this start is a try (docs/successor.md, 4): the kept kernel started this one through `chain` with x20 the
    // word below. The last word of the stage says so, on every start: a start by the firmware, or by QEMU, writes 0,
    // so a word left in memory by a try before a reset never says it of the kept kernel.
    ldr     x0, =__stage_end
    sub     x0, x0, #8
    ldr     x1, =0x656e6f6465697274   // "triedone"
    cmp     x20, x1
    b.eq    3f
    mov     x1, #0
3:  str     x1, [x0]
    // Cores 1 to 3 (docs/cores.md, 7.2), now that .bss is empty and no core can find the last kernel's records there. The
    // landing page's code is written (the same bytes from every kernel), core 0's word there says its tables are not made
    // yet, and each core's entry is this kernel's start: a core waiting in the landing page, given back by the kernel
    // before, takes it. Then QEMU's virt is asked to power each core on (PSCI), and a Pi 3's or a Pi 4's firmware is given
    // the same address in its spin table. A Pi 5 (a Cortex-A76) is not woken.
    // Not on a Pi 5 (a Cortex-A76): its firmware's secure monitor (BL31) is in the low pages, where the landing page
    // would be, and its cores are not woken. Nothing below the image is written there.
    mrs     x0, midr_el1
    ubfx    x0, x0, #4, #12
    cmp     x0, #0xd0b
    b.eq    8f
    adr     x0, landing
    adr     x1, landing_end
    ldr     x2, =__landing
5:  ldr     w3, [x0], #4
    str     w3, [x2], #4
    cmp     x0, x1
    b.lo    5b
    ldr     x2, =__landing
    ldr     x3, =_start
    str     xzr, [x2, #0x800]
    str     xzr, [x2, #0x810]         // each core's status: a board's RAM keeps what was there before (a core waiting
    str     xzr, [x2, #0x820]         // here clears its own as it leaves, and writes it again when it comes back)
    str     xzr, [x2, #0x830]
    str     x3, [x2, #0x818]
    str     x3, [x2, #0x828]
    str     x3, [x2, #0x838]
    dsb     sy
    .quad   0x2a1103f1d503209f        // `sev`, then `mov w17, w17`, which changes nothing here: as data, as `hvc` is below
    lsr     x0, x2, #30
    cbz     x0, 7f
    mov     x19, #1
6:  ldr     x0, =0xc4000003           // CPU_ON: which core, where it starts, and a word for it
    mov     x1, x19
    ldr     x2, =_start
    mov     x3, #0
    // `hvc #0`, written as data as the reset's below is
    .quad   0x2a0903e9d4000002
    add     x19, x19, #1
    cmp     x19, #4
    b.lo    6b
    b       8f
7:  mrs     x0, midr_el1
    ubfx    x0, x0, #4, #12
    cmp     x0, #0xd03                // a Cortex-A53, a Pi 3
    b.eq    9f
    cmp     x0, #0xd08                // a Cortex-A72, a Pi 4
    b.ne    8f
9:  mov     x0, #0xe0
    str     x3, [x0]
    str     x3, [x0, #8]
    str     x3, [x0, #16]
    dsb     sy
    .quad   0x2a1103f1d503209f        // `sev`, then `mov w17, w17`, which changes nothing here: as data, as `hvc` is below
8:
    mov     x1, #0x2c0                // which may now be taken (`serror`), and not kept for a program to be blamed for:
    msr     daif, x1                  // debug, interrupts and fast interrupts stay masked, the bus's errors do not
    mov     x0, #0
    mov     x1, #0
    bl      main
park:
    wfe
    b       park

// ---- a kernel loaded over the serial line (docs/load.md) --------------------
// x4 is where it waits: the mark, its length, the image. The image goes where this one is, and is started
// as the firmware would start it, except that it is entered at EL1.
chain:
    str     xzr, [x4]                 // the mark is used once
    ldr     x7, [x4, #8]              // how many bytes
    // What this kernel wrote is partly still in the data cache: write it out, and empty the cache, so
    // that the next kernel does not find this one's data when it turns the cache on again.
    // (All the RAM this kernel maps, to the end of its heap and the programs' block above it: its state lives in the heap, and what is
    // left in the cache from there comes back over the next kernel's when the cache is on again. Seen
    // on a real Pi 4, where a loaded kernel woke up with its predecessor's address and counters.)
    ldr     x0, =__mapped_start
    ldr     x1, =__programs_end      // and the block programs run in, above it
1:  dc      civac, x0
    add     x0, x0, #64
    cmp     x0, x1
    b.lo    1b
    dsb     sy
    // Translation and both caches off: the image about to be replaced is mapped read-only.
    mrs     x0, sctlr_el1
    bic     x0, x0, #(1 << 0)
    bic     x0, x0, #(1 << 2)
    bic     x0, x0, #(1 << 12)
    msr     sctlr_el1, x0
    isb
    ic      iallu
    dsb     sy
    isb
    // The loop that copies cannot run from the image it overwrites: it is moved below the stack first.
    adr     x0, copier
    adr     x1, copier_end
    ldr     x2, =__copier
    mov     x3, x2
2:  ldr     w8, [x0], #4
    str     w8, [x3], #4
    cmp     x0, x1
    b.lo    2b
    add     x0, x4, #16               // from
    ldr     x1, =_start               // to
    mov     x9, x1                    // and where to start it
    br      x2
copier:
3:  ldrb    w8, [x0], #1
    strb    w8, [x1], #1
    subs    x7, x7, #1
    b.ne    3b
    br      x9
copier_end:

// ---- the landing page (docs/cores.md, 7.3) ---------------------------------
// Copied to __landing by core 0 at every start; a core comes here from the fault entry with its MMU off and the vector in x0.
// It clears its entry, says it is here (1 + the vector) and waits, with `wfe`, for an entry: a started kernel's `_start`.
// Its words are at +0x800 + 16 n for core n. These bytes are the same from every kernel: a core waiting here while the next
// kernel copies them over runs on undisturbed.
landing:
    mrs     x1, mpidr_el1
    and     x1, x1, #3
    adr     x2, landing
    add     x2, x2, #0x800
    add     x2, x2, x1, lsl #4
    str     xzr, [x2, #8]
    add     x0, x0, #1
    str     x0, [x2]
    dsb     sy
1:  wfe
    ldr     x3, [x2, #8]
    cbz     x3, 1b
    str     xzr, [x2]
    dsb     sy
    br      x3
landing_end:

// ---- exceptions ------------------------------------------------------------
// The kernel itself takes nothing on purpose: its interrupts are masked and polled. So every
// vector from the kernel's own level is a fault (the four from a program's are below). The stub notes which vector, throws the stack away and calls
// main a second time; main sees the note, reads ESR, ELR and FAR itself, reports
// and returns here.
// A fault while reporting a fault parks the core.
.macro fault kind
    .balign 0x80
    mov     x0, #\kind
    b       fault_entry
.endm

// From a program (docs/loaded-programs.md, section 9): its x0 and x1 put on the kernel's stack, which of the four it
// was in x0, and on to the function the compiler writes, which keeps the rest and returns into the kernel where
// `cpu_run_el0` was called (cancho docs/cpu.md, section 7). Nothing else is done here.
.macro left kind
    .balign 0x80
    sub     sp, sp, #16
    str     x0, [sp]
    str     x1, [sp, #8]
    mov     x0, #\kind
    b       cancho_el0_left
.endm

// An error the bus reports later than the access that caused it (an SError). On the Pi 4 a read through the PCIe
// bridge of what is not there gives one, long after the kernel has gone on. With it masked, as everything was, it
// waited until the processor went down to a program and was taken there: the program was ended for it, at its first
// instruction. Now the kernel takes it: counted, its syndrome kept, and the kernel goes on where it was. Nothing is
// written but two words of the note, and x0 and x1 are given back.
.macro serror
    .balign 0x80
    sub     sp, sp, #16
    str     x0, [sp]
    str     x1, [sp, #8]
    ldr     x0, =__fault_note
    ldr     x1, [x0, #8]
    add     x1, x1, #1
    str     x1, [x0, #8]
    mrs     x1, esr_el1
    str     x1, [x0, #16]
    ldr     x0, [sp]
    ldr     x1, [sp, #8]
    add     sp, sp, #16
    eret
.endm

.section .text.vectors, "ax"
.balign 0x800
vectors:
    fault 0                       // current EL, SP0: sync / irq / fiq / serror
    fault 1
    fault 2
    fault 3
    fault 4                       // current EL, SPx
    fault 5
    fault 6
    serror                        // an error of the bus, taken by the kernel and counted (docs/loaded-programs.md, section 14)
    left 0                        // a program (EL0, AArch64): it asked, or it faulted
    left 1                        // its time is over, or a device wants the kernel (irq)
    left 2                        // fiq
    left 3                        // serror
    fault 12                      // lower EL, AArch32
    fault 13
    fault 14
    fault 15
    .balign 0x80

fault_entry:
    // A core that is not 0 (docs/cores.md, 7.3): it trapped, on purpose when core 0 asks for it back, or it faulted. Its own
    // first level of data cache is cleaned and emptied (the shared levels are core 0's), its MMU and caches are turned off,
    // and it goes to the landing page, out of this image, with the vector in x0.
    mrs     x5, mpidr_el1
    and     x5, x5, #3
    cbz     x5, 3f
    msr     csselr_el1, xzr
    isb
    mrs     x1, ccsidr_el1
    and     w2, w1, #7
    add     w2, w2, #4                // log2 of a line's bytes
    ubfx    w4, w1, #3, #10           // ways, less one
    clz     w5, w4                    // where the way goes in the operand
    ubfx    w6, w1, #13, #15          // sets, less one
1:  mov     w7, w6
2:  lsl     w8, w4, w5
    lsl     w9, w7, w2
    orr     w8, w8, w9
    dc      cisw, x8
    subs    w7, w7, #1
    b.ge    2b
    subs    w4, w4, #1
    b.ge    1b
    dsb     sy
    mrs     x1, sctlr_el1
    bic     x1, x1, #(1 << 0)
    bic     x1, x1, #(1 << 2)
    bic     x1, x1, #(1 << 12)
    msr     sctlr_el1, x1
    isb
    ic      iallu
    dsb     sy
    isb
    ldr     x1, =__landing
    br      x1
3:
    // A kernel loaded over the serial line (docs/load.md)? The kernel marks it and faults on purpose.
    ldr     x4, =__stage
    ldr     x5, [x4]
    ldr     x6, =0x6f6863616e6163     // "canacho", the mark
    mov     x20, #0                   // (not a try)
    cmp     x5, x6
    b.eq    chain
    // A kernel tried (docs/successor.md, 4): the same, and the started one is told it is on trial (`boot`, above)
    ldr     x6, =0x7972746e6163       // "cantry"
    ldr     x20, =0x656e6f6465697274  // "triedone"
    cmp     x5, x6
    b.eq    chain
    mov     x20, #0
    // QEMU's virt machine asked to reset (a try's restart there): PSCI's SYSTEM_RESET, which QEMU answers itself
    ldr     x6, =0x74657365726e6163   // "canreset"
    cmp     x5, x6
    b.ne    4f
    str     xzr, [x4]
    ldr     x0, =0x84000009
    // `hvc #0`, then `orr w9, wzr, w9`, which changes nothing: written as data, since the assembler cancho's own backend
    // has (cancho docs/native-backend.md) takes no `hvc`; the second word keeps the number below 2^63
    .quad   0x2a0903e9d4000002
    b       park
4:
    ldr     x4, =__fault_note
    ldr     x5, [x4]
    cmn     x5, #1
    b.ne    park                  // already reporting one
    str     x0, [x4]
    ldr     x0, =_start
    mov     sp, x0
    mov     x0, #0
    mov     x1, #0
    bl      main
    b       park
