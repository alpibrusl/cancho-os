#!/bin/sh
# `try PATH SHA256` (docs/successor.md, 5.1), in QEMU's virt machine: a kernel tried once, kept only if it comes up, and
# the kept kernel back by itself if not.
#   ./try.sh <agent key>
# Each case is a new FAT volume in build/try. QEMU
# starts `-kernel` at every start, its own resets too: that is the kept kernel, as the firmware starts KERNEL8.IMG on the
# board. Where a tried kernel is not this one (it traps, or hangs) nothing in QEMU resets the machine, as the board's
# watchdog would: here that is played by stopping QEMU after 20 s and starting it again on the same volume.
# Judged by the console, by the record (tests/checklog.py), by the bytes mtools reads back and by fsck.
set -u
cd "$(dirname "$0")"
AGENT=$1
D=build/try
rm -rf $D; mkdir -p $D
# the flat image of this kernel (as load.sh makes it), and the same with every digit of its version a 9: a good kernel
python3 -I - build/kernel-virt.elf $D/this.img <<'PY' || llvm-objcopy -O binary build/kernel-virt.elf $D/this.img || exit 1
import struct, sys
e = open(sys.argv[1], "rb").read()
phoff, shnum = struct.unpack_from("<Q", e, 32)[0], struct.unpack_from("<H", e, 60)[0]
phnum = struct.unpack_from("<H", e, 56)[0]
if shnum != 0:
    sys.exit(3)
loads = [h for h in (struct.unpack_from("<IIQQQQQQ", e, phoff + 56 * i) for i in range(phnum)) if h[0] == 1]
open(sys.argv[2], "wb").write(e[loads[0][2]:loads[0][2] + loads[0][6]])
PY
version=$(grep -ao 'cancho-os [0-9]*\.[0-9]*\.[0-9]*:' $D/this.img | head -1)
marked=$(printf '%s' "$version" | sed 's/[0-9]/9/g')
# every place the version's digits are, not only the whole line: LLVM may copy the line from a second, partial copy
# it keeps of it (sixteen bytes at a time), and that copy must change too
digits=$(printf '%s' "$version" | sed 's/^cancho-os //; s/:$//')
LC_ALL=C sed "s/$(printf '%s' "$digits" | sed 's/\./\\./g')/$(printf '%s' "$digits" | sed 's/[0-9]/9/g')/g" $D/this.img > $D/good.img
# one that traps at its first instruction (udf), and one that never ends its first (b .)
python3 -I -c "import sys; open(sys.argv[1], 'wb').write(bytes(64)); open(sys.argv[2], 'wb').write(b'\x00\x00\x00\x14' * 16)" $D/trap.img $D/hang.img
sum() { python3 -I -c "import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], 'rb').read()).hexdigest())" "$1"; }
for k in this good trap hang; do sum $D/$k.img > $D/$k.sum; done
echo "$marked" > $D/marked.txt
akey=$(awk '{print $2}' "$AGENT.pub")
opts="-p 5522 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"

# a volume: this kernel as KERNEL8.IMG, the one to try as NEXT.IMG, and BOOT.TXT if asked (the network up, SSH on)
volume() {
    rm -f $D/$1.vol; mkfs.fat -F 16 -C $D/$1.vol 65536 > /dev/null    # (three kernels and an old one: 64 MB)
    mcopy -i $D/$1.vol $D/this.img ::KERNEL8.IMG && mcopy -i $D/$1.vol $D/$2.img ::NEXT.IMG || exit 1
    if [ "$3" = up ]; then printf 'net up\nnet ssh on\n' > $D/boot.txt; mcopy -i $D/$1.vol $D/boot.txt ::BOOT.TXT; fi
}
# QEMU on a volume, its console in $D/<case>.out (added to); stopped by `stop`
start() {
    rm -f $D/uart.in; mkfifo $D/uart.in
    qemu-system-aarch64 -M virt -cpu cortex-a57 -smp 4 -accel tcg,thread=single -m 3G -global virtio-mmio.force-legacy=false \
        -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 \
        -device virtio-net-device,netdev=n0 -device virtio-rng-device \
        -drive file=$D/$1.vol,format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
        -kernel build/kernel-virt.elf -serial stdio -display none -monitor none < $D/uart.in >> $D/$1.out 2>&1 &
    QEMU=$!
    exec 3> $D/uart.in
}
stop() { exec 3>&-; kill $QEMU 2>/dev/null; wait $QEMU 2>/dev/null; rm -f $D/uart.in; }
say() { printf '%s\r' "$1" >&3; sleep "${2:-1}"; }
# wait until the console of case $1 has had text $2 $3 times (1 if not given), at most $4 s; 0 if it has
upto() {
    t=0
    while [ "$(tr -d '\r' < $D/$1.out | grep -cF -- "$2")" -lt "${3:-1}" ]; do
        [ $t -ge "${4:-30}" ] && return 1
        sleep 1; t=$((t + 1))
    done
    return 0
}
# the record and the files of a volume, for the judge
out() {
    mkdir -p $D/$1.files
    for f in LOG.TXT KERNEL8.IMG TRY8.IMG; do mcopy -o -i $D/$1.vol ::$f $D/$1.files/$f 2> /dev/null; done
    if [ -f $D/$1.files/LOG.TXT ]; then python3 -I tests/checklog.py $D/$1.files/LOG.TXT $D/$1.files > $D/$1.log 2>&1; echo "checklog $?" >> $D/$1.log
    else echo 'no record; checklog 0' > $D/$1.log; fi
    if command -v fsck.fat > /dev/null; then fsck.fat -n $D/$1.vol > $D/$1.fsck 2>&1; else fsck_msdos -n $D/$1.vol > $D/$1.fsck 2>&1; fi
    echo "checker $?" >> $D/$1.fsck
}

# 1 a wrong hash: nothing written, no restart
volume wrong good no; start wrong; upto wrong 'cancho-os booted'
say "try NEXT.IMG $(cat $D/trap.sum)"
# the kernel reads the whole of NEXT.IMG (4.8 MB) to hash it: its answer is waited for, not a fixed time
upto wrong 'nothing was written' 1 60
say 'about' 2
stop; out wrong

# 2 a good kernel, up within its deadline: kept
volume good good up; start good; upto good 'ssh is on port 22' 1 60
say "try NEXT.IMG $(cat $D/good.sum)"
upto good 'KERNEL8.IMG is now it' 1 120
say 'about' 2
# cores 1 to 3, given back by the kept kernel before it started this one, and woken again by it (docs/cores.md, 7.3)
say 'cores' 2
stop
# and the next start, by QEMU's `-kernel` again: nothing is tried
start good; upto good 'cancho-os booted' 3 60; sleep 2; stop; out good

# 3 a kernel that traps at once, and 4 one that hangs: the watchdog played, and the kept kernel back
for c in trap hang; do
    volume $c $c no; start $c; upto $c 'cancho-os booted'
    say "try NEXT.IMG $(cat $D/$c.sum)"
    upto $c 'trying ' 1 60; sleep 20; stop
    start $c; upto $c 'back on the kept kernel' 1 60; sleep 2; stop; out $c
done

# 5 a good kernel that does not come up: no BOOT.TXT, no network. Its own deadline resets it, in the same QEMU
volume nonet good no; start nonet; upto nonet 'cancho-os booted'
say "try NEXT.IMG $(cat $D/good.sum)"
upto nonet 'back on the kept kernel' 1 270; sleep 2; stop; out nonet

# 6 an agent's key asks, and nothing is written until an owner's yes
volume agent good no; start agent; upto agent 'cancho-os booted'
say 'write --create --stdin KEYS.TXT'; say "agent ssh-ed25519 $akey read:/ the assistant"
printf '\004' >&3; sleep 1
say 'net up'; say 'net ssh on' 4
{ ssh -i "$AGENT" $opts cancho@127.0.0.1 "try NEXT.IMG $(cat $D/good.sum)" < /dev/null 2>&1; echo "[exit $?]"; } | tr -d '\r' > $D/agent.ssh
sleep 1; stop; out agent

# 7 a card with one cluster less than a try needs (the kernel twice, and 64 clusters), and 8 one with exactly that
# (filled after a first start, which writes the host key)
fill() {
    start $1; upto $1 'kept on the disk as HOSTKEY.BIN' 1 60; sleep 1; stop
    python3 -I - "$D/$1.vol" "$D/good.img" "$D/$1.fill" "$2" > $D/$1.txt <<'PY'
import os, struct, sys
d = open(sys.argv[1], "rb").read()
per, reserved, copies, entries = d[13], struct.unpack_from("<H", d, 14)[0], d[16], struct.unpack_from("<H", d, 17)[0]
total, table = struct.unpack_from("<H", d, 19)[0] or struct.unpack_from("<I", d, 32)[0], struct.unpack_from("<H", d, 22)[0]
clusters = (total - reserved - copies * table - entries * 32 // 512) // per
free = sum(1 for c in range(2, clusters + 2) if struct.unpack_from("<H", d, reserved * 512 + c * 2)[0] == 0)
need = -(-os.path.getsize(sys.argv[2]) // (per * 512)) * 2 + 64
open(sys.argv[3], "wb").write(bytes((free - need + int(sys.argv[4])) * per * 512))
print("%d KB free, and %d KB are" % (need * per // 2, (need - int(sys.argv[4])) * per // 2))
PY
    mcopy -i "$D/$1.vol" "$D/$1.fill" ::FILL.BIN || exit 1
}
volume full good up; fill full 1; start full; upto full 'ssh is on port 22' 2 60
say "try NEXT.IMG $(cat $D/good.sum)"; upto full 'the board does not restart' 1 60; say 'about' 2; stop; out full
volume exact good up; fill exact 0; start exact; upto exact 'ssh is on port 22' 2 60
say "try NEXT.IMG $(cat $D/good.sum)"; upto exact 'KERNEL8.IMG is now it' 1 120; say 'about' 2; stop; out exact

python3 -I - $D <<'PY'
import os, re, sys
d = sys.argv[1]
def r(n):
    p = os.path.join(d, n)
    return open(p, 'rb').read().decode('latin-1').replace('\r', '') if os.path.exists(p) else ''
h = {k: r(k + '.sum').strip() for k in ('this', 'good', 'trap', 'hang')}
marked = r('marked.txt').strip()
bad = 0
def held(what, yes, shown=''):
    global bad
    print(('ok    ' if yes else 'FAILS ') + what + ('' if yes else ': ' + str(shown)[-900:]))
    bad += not yes
def acts(case):
    return [l.split(' ')[4] for l in r(case + '.files/LOG.TXT').splitlines() if len(l.split(' ')) > 4]
def whole(case):
    return r(case + '.log').rstrip().endswith('checklog 0') and r(case + '.fsck').rstrip().endswith('checker 0')
def same(case, name, k):
    return r(case + '.files/' + name) == r(k + '.img') and r(k + '.img') != ''
c = r('wrong.out')
held('a wrong hash: nothing written, no restart', 'nothing was written' in c and 'trying' not in c and c.count('cancho-os booted') == 1
     and not os.path.exists(d + '/wrong.files/TRY8.IMG') and 'try' not in acts('wrong') and whole('wrong'), c[-600:])
c = r('good.out')
held('a good kernel is tried: `trying` its hash, started, and on trial', ('trying ' + h['good']) in c and 'on trial:' in c and marked in c, c[-1500:])
held('up within its deadline, it is kept: KERNEL8.IMG is the tried image byte for byte, and the record says try, trying, kept',
     'this kernel is up, and KERNEL8.IMG is now it' in c and same('good', 'KERNEL8.IMG', 'good') and acts('good')[-3:] == ['try', 'trying', 'kept'] and whole('good'), [acts('good'), r('good.log')[-400:]])
held('the tried kernel has cores 1 to 3 up again: the kept kernel gave them back before starting it, and it woke them',
     c.split('KERNEL8.IMG is now it')[-1].count(': up, its MMU on') == 3, c[-800:])
held('the next start tries nothing', c.count('trying ') == 1 and c.count('cancho-os booted') >= 3, c[-800:])
for k in ('trap', 'hang'):
    c = r(k + '.out')
    held('a kernel that %ss is tried once; the next start is the kept one, which says so; KERNEL8.IMG is as it was' % ('trap' if k == 'trap' else 'hang'),
         ('trying ' + h[k]) in c and ('back on the kept kernel: the kernel tried, %s, did not come up' % h[k]) in c and c.count('trying ') == 1
         and same(k, 'KERNEL8.IMG', 'this') and acts(k)[-3:] == ['try', 'trying', 'back'] and whole(k), [acts(k), c[-900:]])
c = r('nonet.out')
held('a kernel that comes up without the network is not kept: its deadline resets the machine, the kept kernel says so',
     'on trial:' in c and 'is not up after 180 s' in c and ('back on the kept kernel: the kernel tried, %s, did not come up' % h['good']) in c
     and same('nonet', 'KERNEL8.IMG', 'this') and acts('nonet')[-3:] == ['try', 'trying', 'back'] and whole('nonet'), [acts('nonet'), c[-900:]])
s = r('agent.ssh')
held("an agent's `try` is an ask (status 75): nothing written, no restart", s.startswith('asked: 1. `try NEXT.IMG ' + h['good']) and '[exit 75]' in s
     and not os.path.exists(d + '/agent.files/TRY8.IMG') and 'trying' not in r('agent.out') and whole('agent'), s)
c = r('full.out')
held('a card one cluster short of room for two kernels: refused before anything is written, with what is needed and what is free',
     'no room to keep it: a try needs ' + r('full.txt').strip() in c and 'trying' not in c and c.count('cancho-os booted') == 2
     and not os.path.exists(d + '/full.files/TRY8.IMG') and same('full', 'KERNEL8.IMG', 'this') and 'try' not in acts('full') and whole('full'), [r('full.txt'), c[-900:]])
c = r('exact.out')
held('a card with exactly that room: tried, and kept', same('exact', 'KERNEL8.IMG', 'good') and acts('exact')[-3:] == ['try', 'trying', 'kept'] and whole('exact'), [acts('exact'), c[-900:]])
sys.exit(1 if bad else 0)
PY
