#!/bin/sh
# What is attacked, and what holds (docs/attacks.md), in QEMU's virt machine.
#   ./attacks.sh <owner key> <agent key> <checker key> [quick]
# The kernel must have been built with AUTHORIZED=<owner key>.pub; `mcopy` and `mkfs.fat` must be here. Its disks are its
# own, in build/attacks. It takes a little over ten minutes: a yes is really left to run out (`quick` leaves that out).
# Judged by the disk as mtools reads it, by the record (tests/checklog.py) and by exit statuses, in tests/attacks.py: one
# line a claim, `ok` or `FAILS`. Exit 0 if all of them held.
cd "$(dirname "$0")" || exit 2
exec python3 -I tests/attacks.py "$@"
