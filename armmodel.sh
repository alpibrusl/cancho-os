#!/bin/sh
# A model moves the arm (docs/demo-arm.md, section 11), in QEMU's virt machine, against the simulated servos and a
# model that is a script.
#   ./armmodel.sh <disk image> [port]
# The image is written to; it must be a FAT volume. tests/model.py is the model, on `port` (8850 if not given) of this
# machine, which the board reaches at 10.0.0.1; it follows a plan of calls. Typed at the console:
#   agent --arm   the model reads the pose, makes a move, is refused one that would hit the tower, makes a far one,
#                 which the program asks again while the kernel slows it, and reads the pose;
#   agent         the same plan with no arm lent: the model is told there is no such tool, and nothing is sent.
# Every byte the board put on the bus is kept in build/armmodel/bus.log, for tests/buswrites.py. Prints the console.
set -u
cd "$(dirname "$0")"
DISK=$1; PORT=${2:-8850}
D=build/armmodel
rm -rf $D; mkdir -p $D/plans
python3 -I - $D/plans <<'PY'
import json, sys
near = {"a1": 5, "a2": 14, "a3": 33, "a4": -41, "a5": 44}
tower = dict(near, a1=60)
far = dict(near, a1=-30)
json.dump([["arm_pose", {}], ["arm_move", near], ["arm_move", tower], ["arm_move", far], ["arm_pose", {}]],
          open(sys.argv[1] + "/arm.json", "w"))
PY
python3 tests/model.py "$PORT" $D/asked.log /dev/null $D/plans > $D/server.log 2>&1 &
SERVER=$!
XHCI=1 USBSERVO=sim MACHINE=virt DISKRW="$DISK" BUSLOG=$D/bus.log SETTLE=90 ./test.sh pci usb 'usb bus 5' 'net up' \
    "agent --arm --format text 10.0.0.1 $PORT plan-arm move the arm" \
    "agent --format text 10.0.0.1 $PORT plan-arm move the arm" \
    'servo pos' 'arm rest' 'cat LOG.TXT'
kill $SERVER 2>/dev/null
