#!/bin/sh
# board/x86/build.sh -- build/BOOTX64.EFI, cancho-os's first piece on a PC (docs/x86.md 3.1): the kernel in cancho for
# x86-64 with no system under it, linked at 32 MB + 64 KB, made flat, and included in efi.S's PE image.
#   board/x86/build.sh                 the kernel by cancho's own backend
#   BACKEND=llvm board/x86/build.sh    the kernel through LLVM (cancho writes the object with clang)
# Tools: CANCHO (a compiler with --target x86_64-none-elf, alpibrusl/cancho#1024, and its ports, cancho#1030), CLANG, LLD, OBJCOPY, NM.
set -eu
cd "$(dirname "$0")/../.."
CANCHO=${CANCHO:-cancho}
CLANG=${CLANG:-clang}
LLD=${LLD:-ld.lld}
OBJCOPY=${OBJCOPY:-llvm-objcopy}
NM=${NM:-llvm-nm}
FILES="src/x86_kernel.cho src/x86_machine.cho src/x86_screen.cho src/hpet.cho src/shell.cho src/x86_xhci.cho src/x86_stick.cho src/usb_bot.cho src/fat.cho src/gpt.cho src/xhci_trb.cho src/xhci_ctx.cho src/i8042.cho src/scan1.cho src/keymap.cho src/paint.cho src/spleen.cho"
mkdir -p build/x86
if [ "${BACKEND:-native}" = native ]; then
    "$CANCHO" build $FILES --target x86_64-none-elf --backend native --emit obj -o build/x86/kernel.o
else
    "$CANCHO" build $FILES --target x86_64-none-elf --emit obj --clang "$(command -v "$CLANG")" -o build/x86/kernel.o
fi
"$LLD" --gc-sections -T board/x86/kernel.ld build/x86/kernel.o -o build/x86/kernel.elf
# the image as it is in memory, its zeroed data included, so efi.S's one copy is all the loading there is
"$OBJCOPY" -O binary --set-section-flags .bss=alloc,load,contents build/x86/kernel.elf build/x86/kernel.bin
KMAIN=0x$("$NM" build/x86/kernel.elf | awk '$3 == "main" { print $1 }')
[ "$KMAIN" != 0x ] || { echo "board/x86/build.sh: no main in the kernel" >&2; exit 1; }
"$CLANG" --target=x86_64-none-elf -c board/x86/efi.S -I build/x86 -DKMAIN="$KMAIN" -o build/x86/efi.o
"$OBJCOPY" -O binary --only-section=.text build/x86/efi.o build/BOOTX64.EFI
ls -l build/BOOTX64.EFI
