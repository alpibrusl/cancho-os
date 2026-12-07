#!/bin/sh
# A model whose run's key holds `use:arm` moves the arm over SSH (docs/arm-key.md), in QEMU's virt machine, against the
# simulated servos and a model that is a script (tests/model.py, as armmodel.sh has it).
#   ./armkey.sh <empty FAT image> <owner key> [port]
# The kernel must have been built with AUTHORIZED=<owner key>.pub. Each start is on a copy of the image, with KEYS.TXT
# put there first:
#   granted   the owner's line says `use:arm`: `agent --arm` over SSH reads the pose, makes a move, is refused one into
#             the tower, makes a far one, reads the pose
#   bare      the owner's line without the word: the same run is refused the arm five times, and nothing is written
#   agent     an `agent` line that says `use:arm`, over SSH with that key, and not the owner's: as `granted`
#   busy      `granted`'s KEYS.TXT, and `agent --arm` typed at the console making 24 far moves, the SSH run asking
#             while it does: the arm is the console run's until it ends, so the SSH run is refused it five times
# Every byte put on the bus is kept in build/armkey/<start>-bus.log, for tests/buswrites.py; each start's console and
# SSH output is build/armkey/<start>.txt and its record build/armkey/<start>-LOG.TXT.
set -u
cd "$(dirname "$0")"
DISK=$1; OWNER=$2; PORT=${3:-8851}
D=build/armkey
rm -rf $D; mkdir -p $D/plans
[ -f "$OWNER" ] && [ -f "$OWNER.pub" ] || { echo "armkey.sh: no key at $OWNER (and $OWNER.pub)" >&2; exit 1; }
[ -f $D/agentkey ] || ssh-keygen -q -t ed25519 -N "" -C "armkey agent" -f $D/agentkey
python3 -I - $D/plans <<'PY'
import json, sys
near = {"a1": 5, "a2": 14, "a3": 33, "a4": -41, "a5": 44}
tower = dict(near, a1=60)
far = dict(near, a1=-30)
back = dict(near, a1=30)
json.dump([["arm_pose", {}], ["arm_move", near], ["arm_move", tower], ["arm_move", far], ["arm_pose", {}]],
          open(sys.argv[1] + "/arm.json", "w"))
json.dump([["arm_move", far], ["arm_move", back]] * 12, open(sys.argv[1] + "/long.json", "w"))
PY
python3 tests/model.py "$PORT" $D/asked.log /dev/null $D/plans > $D/server.log 2>&1 &
SERVER=$!
owner=$(awk '{print $1" "$2}' "$OWNER.pub")
agent=$(awk '{print $1" "$2}' $D/agentkey.pub)
ask="agent --arm --format text 10.0.0.1 $PORT plan-arm move the arm"
start() {
    name=$1; keys=$2; key=$3; shift 3
    cp "$DISK" $D/$name.img || exit 1
    printf '%s\n' "$keys" > $D/KEYS.TXT
    mcopy -o -i $D/$name.img $D/KEYS.TXT ::KEYS.TXT || exit 1
    XHCI=1 USBSERVO=sim MACHINE=virt DISKRW=$D/$name.img BUSLOG=$D/$name-bus.log SETTLE=120 SSHKEY=$key SSHAT=${AT:-5} \
        SSHCMD="$ask" ./test.sh pci usb 'usb bus 5' 'net up' 'net ssh on' "$@" | tr -d '\r' > $D/$name.txt
    mcopy -o -i $D/$name.img ::LOG.TXT $D/$name-LOG.TXT
}
start granted "owner $owner use:arm" "$OWNER"
start bare "owner $owner" "$OWNER"
start agent "owner $owner
agent mover $agent read:WORK net:10.0.0.1:$PORT use:arm" $D/agentkey
AT=6 start busy "owner $owner use:arm" "$OWNER" "agent --arm --format text 10.0.0.1 $PORT plan-long keep moving"
kill $SERVER 2>/dev/null
for n in granted bare agent busy; do python3 tests/buswrites.py $D/$n-bus.log > $D/$n-bus.judged; done
# Exit 0 if every check below held.
python3 -I - $D <<'PY'
import json, re, sys
d = sys.argv[1]
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[:400]))
    bad += not yes
def ssh_list(n):
    for l in open('%s/%s.txt' % (d, n)):
        if l.startswith('ssh: ["'):
            return json.loads(l[5:])
    return None
def record(n):
    return [l.split() for l in open('%s/%s-LOG.TXT' % (d, n)) if ' arm-' in l]
def writes(n):
    w = [l.split() for l in open('%s/%s-bus.judged' % (d, n)) if l.startswith('write ')]
    stray = [x for x in w if not (1 <= int(x[1]) <= 5 and x[2] in ('40', '41', '42', '48'))
             or x[2] == '41' and x[3] != '20' or x[2] == '48' and x[3] != '300']
    return w, stray
refused = 'error: this run may not use the arm'
def plan_answers(a):
    return (a is not None and len(a) == 5 and a[0].startswith('pose ') and a[1].startswith('there;')
            and a[2] == 'refused: collision.tower; cycles in which goals were written: 0'
            and a[3].startswith('there;') and a[4].startswith('pose ') and a[4] != a[0])
for n, role in (('granted', 'owner'), ('agent', 'agent')):
    a = ssh_list(n)
    held('%s: over SSH under a key with use:arm, the pose, a move, the tower refused, a far move, the pose' % n, plan_answers(a), a)
    r = record(n)
    held('%s: every arm line of the record names the key, as %s' % (n, role),
         len(r) >= 5 and all(x[2].startswith('key:') and len(x[2]) == 20 and x[3] == role for x in r), r)
    con = open('%s/%s.txt' % (d, n)).read()
    shown = re.findall(r'^arm, for a model: \(key ([0-9a-f]{8})\) ', con, re.M)
    held('%s: the console shows the key\'s digits for each request' % n,
         len(shown) == len(r) and len(set(shown)) == 1 and r[0][2][4:12] == shown[0], [shown, r[:1]])
    w, stray = writes(n)
    held('%s: what was written is only registers 40, 41, 42 and 48 of servos 1 to 5' % n, len(w) > 0 and not stray, stray)
a = ssh_list('bare')
held('bare: an owner\'s key without the word is refused the arm five times', a == [refused] * 5, a)
held('bare: and the record has no request of the arm', record('bare') == [], record('bare'))
w, stray = writes('bare')
held('bare: and nothing was written to a servo', w == [], w[:5])
a = ssh_list('busy')
held('busy: the SSH run asks while the console run holds the arm, and is refused', a is not None and len(a) == 5 and a[0] == refused, a)
r = record('busy')
who = [x[2] for x in r]
first_key = next((i for i, x in enumerate(who) if x.startswith('key:')), len(who))
held('busy: the two runs never take turns: every request of the console run comes before any of the SSH run',
     first_key > 0 and all(x == 'console' for x in who[:first_key]) and all(x.startswith('key:') for x in who[first_key:]), who)
w, stray = writes('busy')
held('busy: what was written is only registers 40, 41, 42 and 48 of servos 1 to 5', len(w) > 0 and not stray, stray)
sys.exit(1 if bad else 0)
PY
