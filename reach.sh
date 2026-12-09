#!/bin/sh
# The policy on the board (docs/policy.md, T8 slice 2): REACH.ELF asks the simulated arm a cycle at a time from what it
# reads, in QEMU's virt machine, and tests/reach_judge.py works out every request again from the file it kept.
#   CANCHO=path ./reach.sh <empty FAT image>
# programs/reach.cho (with programs/trainfile.cho and the vendored policy, kinematics, calibration and so101) is built
# as REACH.ELF with the row the compiler gives it, and approved at the console. The weights are round 1's policy
# (tests/reach/weights.txt, cancho-rl's c1_export.py); the simulated arm's rest and ranges are not the real arm's, so
# the box and the rest pose here are its own. Then:
#   R1.EP     three targets reached for, each a hold, 120 cycles of the policy and a walk home
#   again     the same name: refused, nothing asked of the arm
#   badw      weights a number short: refused before the arm is asked
# Exit 0 if every check held.
set -u
cd "$(dirname "$0")"
DISK=$1
CANCHO=${CANCHO:-cancho}
D=build/reach
rm -rf $D; mkdir -p $D
"$CANCHO" build programs/reach.cho programs/trainfile.cho src/policy.cho src/kinematics.cho src/calibration.cho src/so101.cho \
    --std --target aarch64-none-elf --program --emit obj -o $D/reach.o || exit 1
ld.lld -T board/program.ld $D/reach.o -o $D/REACH.ELF || exit 1
"$CANCHO" authority programs/reach.cho programs/trainfile.cho src/policy.cho src/kinematics.cho src/calibration.cho src/so101.cho --std --output json \
    | sed -n -e 's/.*{ "name": "\([a-z_]*\)", "argument": null,.*/\1/p' -e 's/.*{ "name": "\([a-z_]*\)", "argument": \("[^"]*"\),.*/\1 \2/p' > $D/REACH.ROW
grep -q '^net_out "arm:1"$' $D/REACH.ROW || { echo "reach.sh: the row does not name the arm" >&2; cat $D/REACH.ROW >&2; exit 1; }
cp tests/reach/weights.txt $D/W1.TXT
head -n 5061 tests/reach/weights.txt > $D/WBAD.TXT
cat > $D/T1.TXT <<'EOF'
# the simulated arm's own rest and ranges (`arm pose` in QEMU), and three points near its gripper, in micrometres
rest 5 14 33 -41 44
spans 884 3460 1056 3116 885 3057 2060 3773 0 4095
390000 30000 120000
350000 -20000 90000
380000 0 140000
EOF
printf '# the least and the most each joint may be asked, in degrees\n-45 70\n0 40\n10 50\n-60 -20\n30 60\n' > $D/BOX.TXT
mmd -i "$DISK" ::TRAIN ::TRAIN/IN ::TRAIN/EP || exit 1
mcopy -o -i "$DISK" $D/REACH.ELF $D/REACH.ROW :: || exit 1
mcopy -o -i "$DISK" $D/W1.TXT $D/WBAD.TXT $D/T1.TXT $D/BOX.TXT ::TRAIN/IN/ || exit 1
yes() { echo "approve $1.ELF $(python3 -I tests/approval.py $D/$1.ELF $D/$1.ROW | cut -c1-16)"; }
XHCI=1 USBSERVO=sim MACHINE=virt DISKRW="$DISK" SETTLE=120 ./test.sh pci usb 'usb bus 5' \
    'approve REACH.ELF' "$(yes REACH)" \
    'REACH.ELF W1.TXT T1.TXT R1.EP' '#wait 120' 'REACH.ELF W1.TXT T1.TXT R1.EP' '#wait 20' \
    'REACH.ELF WBAD.TXT T1.TXT R2.EP' '#wait 20' 'echo and the kernel went on' | tr -d '\r' > $D/console.txt
for f in R1.EP R2.EP; do mcopy -o -i "$DISK" ::TRAIN/EP/$f $D/$f 2> /dev/null; done
python3 -I tests/reach_judge.py $D/R1.EP $D/W1.TXT src/so101.cho
judged=$?
python3 -I - $D <<'PY'
import os, sys
d = sys.argv[1]
con = open(d + '/console.txt').read()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:300]))
    bad += not yes
held('the first run ended at its last target, and said so', 'reach R1.EP: end targets-end' in con,
     [l for l in con.split('\n') if l.startswith('reach')])
held('the same name again: refused before the arm was asked', 'TRAIN/EP has a file of that name' in con)
held('weights a number short: refused before the arm was asked, and no file made',
     'the weights are not' in con and not os.path.exists(d + '/R2.EP'))
held('the kernel went on', 'and the kernel went on' in con.split('echo and the kernel went on', 1)[-1])
sys.exit(1 if bad else 0)
PY
[ $? = 0 ] && [ $judged = 0 ]
