#!/bin/sh
# A board's closed files (docs/wifi.md, section 4.3): fetched, checked, and left in a directory. They are not part of
# this repository and never will be: a Wi-Fi chip's firmware is closed, and its licence (kept beside it) allows passing
# it on unchanged for use with the chip and nothing else. This is how Linux distributions carry it too.
#   board/firmware.sh <board> <directory>          boards: pi4, pi5
# Each file is named for the CHIP it is for, not for the board or for "Wi-Fi": another board with another chip adds its
# own files and its own case below, and a card may hold several. board/card.sh calls this for a new card; to a running
# board:   board/put.sh [ssh options] cancho@<board> <directory>/CYW43455.BIN   (and .TXT, .CLM, .LIC)
# pi4 and pi5 (the same chip, and Raspberry Pi's Linux gives a Pi 5 the very same settings file and table, docs/pi5-wifi.md):
# the CYW43455's three files from RPi-Distro's firmware-nonfree at one commit, the licence from linux-firmware at
# one tag; each is refused unless its SHA-256 is the one written here. CYW43455.BIN is the "minimal" build, 7.45.241,
# which does the WPA2 key exchange itself (Decision 1). A file that was refused is left as <name>.part, to be looked at.
set -eu
[ $# -eq 2 ] || { echo "usage: board/firmware.sh <board> <directory>   (boards: pi4, pi5)" >&2; exit 2; }
board=$1; out=$2
case "$board" in pi4|pi5) ;; *) echo "firmware.sh: no closed files are known for the board '$board' (boards: pi4, pi5)" >&2; exit 2 ;; esac
mkdir -p "$out"
rpi=https://raw.githubusercontent.com/RPi-Distro/firmware-nonfree/b1833f18a816cf8fd73ca86e27f9eecea11bf991/debian/added-firmware
lic="https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/LICENCE.cypress?h=20241110"
sum() { if command -v sha256sum > /dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
take() {
    curl -sfL -o "$out/$1.part" "$2" || { echo "firmware.sh: $1 could not be fetched" >&2; exit 1; }
    [ "$(sum "$out/$1.part")" = "$3" ] || { echo "firmware.sh: $1 is not the file this script names (its SHA-256 differs)" >&2; exit 1; }
    mv "$out/$1.part" "$out/$1"; echo "$1  $(wc -c < "$out/$1" | tr -d ' ') bytes"
}
take CYW43455.BIN "$rpi/cypress/cyfmac43455-sdio-minimal.bin" 3075cb0bdc4b28ed4f08e01b1a216d0ebc70f4022d9d3272a4a43b3c90456e60
take CYW43455.TXT "$rpi/brcm/brcmfmac43455-sdio.txt" ca709be81a78bdb6932936374f39943acbd7af07fae6151011127599a3ce9e3d
take CYW43455.CLM "$rpi/cypress/cyfmac43455-sdio.clm_blob" 9823842cae9fb9a5dd1e5fb31f595516ec7deee341354bef30bb3026eee29cc1
take CYW43455.LIC "$lic" ae0db6cc4db33941148df0f67de53e76a77b1b5a46b3165edb7040aa2750015f
