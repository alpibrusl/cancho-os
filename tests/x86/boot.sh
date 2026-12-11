#!/bin/sh
# tests/x86/boot.sh -- build/BOOTX64.EFI started by UEFI in QEMU (a q35 PC with edk2's firmware), as a stick would be
# on a PC (docs/x86.md 3.1 and 3.2a). The kernel's log is read back from its memory (32 MB + 48 KB) and checked line by
# line; then the shell is typed at through the keyboard (QEMU's i8042, by the monitor's `sendkey`), and what it answered
# is read the same way. A picture of its screen is kept in build/x86/screen.ppm.
#   FIRMWARE   edk2's code for x86-64: /usr/share/OVMF/OVMF_CODE_4M.fd on Ubuntu (the default),
#              /opt/homebrew/share/qemu/edk2-x86_64-code.fd from Homebrew's QEMU
#   VARS       its variables, copied before the run: /usr/share/OVMF/OVMF_VARS_4M.fd on Ubuntu; none on Homebrew
set -eu
cd "$(dirname "$0")/../.."
FIRMWARE=${FIRMWARE:-/usr/share/OVMF/OVMF_CODE_4M.fd}
VARS=${VARS-/usr/share/OVMF/OVMF_VARS_4M.fd}
QEMU=${QEMU:-qemu-system-x86_64}
W=build/x86/run
rm -rf "$W"
mkdir -p "$W/esp/EFI/BOOT"
cp build/BOOTX64.EFI "$W/esp/EFI/BOOT/BOOTX64.EFI"
# two files for `ls` to find: one with a short name, one with a long one (made-up contents)
printf 'notes kept on the stick\n' > "$W/esp/NOTES.TXT"
printf 'a file with a long name\n' > "$W/esp/A file with a long name.txt"
set -- -drive if=pflash,format=raw,readonly=on,file="$FIRMWARE"
if [ -n "$VARS" ]; then
    cp "$VARS" "$W/vars.fd"
    set -- "$@" -drive if=pflash,format=raw,file="$W/vars.fd"
fi
# the stick on QEMU's xHCI, started from by edk2 as the Spectre's firmware starts from its stick
# a UAS device with no disk on the first port, as a laptop has its camera on one: the stick is looked for past it
"$QEMU" -machine q35 -m 1024 "$@" -device qemu-xhci,id=xhci -device usb-uas,bus=xhci.0,port=1 \
    -drive if=none,id=stick,format=raw,readonly=on,file=fat:"$W/esp" -device usb-storage,bus=xhci.0,port=2,drive=stick,bootindex=0 \
    -display none \
    -serial file:"$W/serial.log" -monitor unix:"$W/monitor",server,nowait -no-reboot &
qemu=$!
trap 'kill $qemu 2>/dev/null || true' EXIT
# a line to QEMU's monitor, the connection held a second so the command is done before it closes
say() { { printf '%s\n' "$1"; sleep 1; } | nc -U -w 2 "$W/monitor" > /dev/null 2>&1 || true; }
# the log, read until the line `want` is in it, for `secs` seconds at most
wait_for() {
    want=$1
    secs=$2
    i=0
    while [ $i -lt "$secs" ]; do
        sleep 1
        i=$((i + 1))
        [ -S "$W/monitor" ] || continue
        rm -f "$W/log.bin"
        say "pmemsave 0x200c000 16384 $W/log.bin"
        sleep 1
        if [ -f "$W/log.bin" ] && tr -d '\000' < "$W/log.bin" | grep -q "$want"; then
            return 0
        fi
    done
    return 1
}
# a line typed at the keyboard, a key at a time, then Enter (only letters, digits and spaces)
type_line() {
    printf '%s\n' "$1" | fold -w1 | while IFS= read -r c; do
        case $c in
            ' ') say "sendkey spc" ;;
            *) say "sendkey $c" ;;
        esac
    done
    say "sendkey ret"
}
wait_for '^the keyboard is read' 90 || echo "the shell did not start"
type_line "help"
wait_for 'help, machine, pci' 20 || echo "help did not answer"
type_line "keys es"
wait_for '^keys: Spanish' 20 || echo "keys es did not answer"
type_line "nada"
wait_for '^not a command here' 20 || echo "a word not a command did not answer"
type_line "ls"
wait_for '^NOTES.TXT ' 30 || echo "ls did not answer"
type_line "about"
wait_for '(a PC, x86-64)$' 20 || echo "about did not answer"
type_line "uptime"
wait_for '^[0-9]*\.[0-9][0-9][0-9] s$' 20 || echo "uptime did not answer"
say "screendump build/x86/screen.ppm"
sleep 1
say quit
tr -d '\000' < "$W/log.bin" > "$W/log.txt" 2>/dev/null || true
cat "$W/log.txt"
grep -q 'cancho-os: started by UEFI' "$W/serial.log" || { echo "FAIL: efi.S did not start"; exit 1; }
for want in \
    '^cancho-os on x86-64, started by UEFI' \
    '^processor: [A-Za-z]' \
    '^memory: 10[0-9][0-9] MB the system may use' \
    '^screen: [0-9]* x [0-9]*, ' \
    '^ACPI tables (XSDT, [0-9]*):.* FACP .*MCFG' \
    '^keyboard: the FADT says an i8042 is there' \
    '^PCI: configuration space at 0x' \
    '^  00:00\.0  8086:29c0  class 060000  host bridge' \
    '^  00:1f\.2  8086:2922  class 010601  SATA' \
    '^PCI: [0-9]* functions' \
    '^the keyboard is read; help says what the shell knows' \
    '^> help$' \
    '^help, about, echo <text>, uptime, ls, usb, machine, pci, keys us, keys es, clear, restart$' \
    '^> keys es$' \
    '^keys: Spanish$' \
    '^> nada$' \
    '^not a command here; help says which are$' \
    '^clock: the HPET, [0-9]* ticks a millisecond$' \
    '^usb: xHCI 1b36:000d, [0-9]* ports, taken from the firmware and running$' \
    '^usb: port [0-9]*: .*; the next port$' \
    '^usb: port [0-9]*, speed [0-9], 46f4:0001, mass storage: QEMU QEMU HARDDISK, [0-9]* MB$' \
    '^usb: FAT[0-9]* from sector [0-9]*; ls says what is on it$' \
    '^> ls$' \
    '^EFI/$' \
    '^NOTES.TXT  *24$' \
    '^A file with a long name.txt  *24$' \
    '^> about$' \
    '^cancho-os 0\.0\.[0-9]*: a kernel written in cancho (a PC, x86-64)$' \
    '^> uptime$' \
    '^[0-9]*\.[0-9][0-9][0-9] s$'; do
    grep -q "$want" "$W/log.txt" || { echo "FAIL: no line matching: $want"; exit 1; }
done
echo "PASS: the kernel started by UEFI read the machine, said what it is, and its shell answered the keyboard"
