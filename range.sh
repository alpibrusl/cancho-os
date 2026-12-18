#!/bin/sh
# `range` (docs/range.md) in QEMU's Pi 4, with a memory chip at 0x29 standing for the distance sensor:
#   ./range.sh
# tests/range.py makes eight files a sensor might be (a good one, another part, one that never starts, ...); the kernel
# is asked `range` with each on its I2C pins, and the script then reads what the kernel said and every byte it left
# changed in the file, against the maker's driver written a second time (tests/tof_gen.py). Needs QEMU 9 or later
# (raspi4b, its bcm2835-i2c and at24c-eeprom). Nothing here measures a distance: only a real sensor does.
# Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
PYTHON=${PYTHON:-python3}
D=build/range
rm -rf $D; mkdir -p $D
"$PYTHON" tests/range.py make $D || exit 1
PINLOG=$D/pins.log I2C=$D/good.img MACHINE=raspi4b ./test.sh range range > $D/good.txt 2>&1
for c in far other asleep nothing warned dark clock; do
    I2C=$D/$c.img MACHINE=raspi4b ./test.sh range > $D/$c.txt 2>&1
done
MACHINE=raspi4b ./test.sh range > $D/absent.txt 2>&1
MACHINE=raspi3b ./test.sh range > $D/pi3.txt 2>&1
MACHINE=virt ./test.sh range > $D/virt.txt 2>&1
"$PYTHON" tests/range.py judge $D
