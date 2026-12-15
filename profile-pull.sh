#!/bin/sh
# A signed profile as an image, and back (docs/distribution.md, 7), in QEMU's virt machine.
#   CANCHO=path SSH=path OCI=path/to/cancho-oci/build [REGISTRY=host:port] ./profile-pull.sh <disk image>
# The image is written to; it must be an empty FAT volume, and `mcopy` and `ssh-keygen` must be here. Keys are made for the
# test, as the publisher's and the owner's. A profile of this kernel is signed; scripts/profile-image.sh packs it, twice,
# to the same digest, and refuses a folder that is not the profile's. With REGISTRY (a registry inside the job, plain HTTP)
# `oci-push` sends the image and `oci-pull` fetches it back by its tag; without, the built layout is read. The files are
# taken out of the image, `card` writes a card from them with the firmware given beside, and the board's `profile` says
# the card is the profile's, signed by its publisher. Exit 0 if all of that held.
set -u
cd "$(dirname "$0")"
DISK=$1
CANCHO=${CANCHO:-cancho}
SSH=${SSH:-../cancho-ssh}
OCI=${OCI:-../cancho-oci/build}
D=build/profile-pull
rm -rf $D; mkdir -p $D/pub $D/fw $D/bad
h() { (sha256sum "$1" 2> /dev/null || shasum -a 256 "$1") | cut -c1-64; }
bad=0
say() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAILS $2"; bad=1; fi; }

"$CANCHO" build card/card.cho src/keys.cho src/clock.cho src/profiles.cho src/sshsig.cho "$SSH/src/sha256.cho" --std -o build/card > $D/build.txt 2>&1 || { cat $D/build.txt; exit 1; }
ssh-keygen -q -t ed25519 -N "" -C "a test publisher" -f $D/publisher
ssh-keygen -q -t ed25519 -N "" -C "the owner" -f $D/owner
cp build/kernel8.img $D/pub/KERNEL8.IMG
cp board/config.txt $D/pub/CONFIG.TXT
printf 'not a program a board can run, only bytes a profile names\n' > $D/pub/TOOL.ELF
printf 'args null\nio_write null\n' > $D/pub/TOOL.ROW
printf 'firmware that is not ours to publish\n' > $D/fw/CHIP.BIN
{
    echo "profile test 1"
    echo "kernel KERNEL8.IMG $(h $D/pub/KERNEL8.IMG)"
    echo "file CONFIG.TXT $(h $D/pub/CONFIG.TXT)"
    echo "program TOOL $(h $D/pub/TOOL.ELF) $(h $D/pub/TOOL.ROW)"
    echo "firmware CHIP.BIN $(h $D/fw/CHIP.BIN) https://example.org/chip.bin"
    echo "boot net up"
} > $D/pub/PROFILE.TXT
ssh-keygen -Y sign -q -f $D/publisher -n cancho-os-profile $D/pub/PROFILE.TXT && mv $D/pub/PROFILE.TXT.sig $D/pub/PROFILE.SIG
pack() { CARD=build/card OCI_BUILD="$OCI/oci-build" SOURCE_DATE_EPOCH=1765756800 scripts/profile-image.sh "$1" "$2" acme $D/publisher.pub 2> "$2.err"; }

# the publisher's check, and the packer that runs it
build/card --check $D/pub --publisher acme $D/publisher.pub > $D/check.txt
[ $? = 0 ] && grep -q '"name":"CHIP.BIN","state":"named","from":"https://example.org/chip.bin"' $D/check.txt; say $? "card --check: a signed folder, its firmware named and not needed"
cp -R $D/pub/. $D/bad/; printf 'changed\n' >> $D/bad/CONFIG.TXT
a=$(pack $D/bad $D/layout-bad); [ $? != 0 ] && [ -z "$a" ] && [ ! -e $D/layout-bad/index.json ]; say $? "a folder with a file that is not the profile's: no image built"
a=$(pack $D/pub $D/layout); b=$(pack $D/pub $D/layout2)
[ -n "$a" ] && [ "$a" = "$b" ]; say $? "the image, twice: the same digest ($a)"
python3 -I - $D/layout > $D/files.txt <<'PY'
import json, sys, tarfile
d = sys.argv[1]
blob = lambda g: open(d + '/blobs/sha256/' + g.split(':')[1], 'rb')
top = json.load(open(d + '/index.json'))['manifests'][0]
print('ref', top['annotations']['org.opencontainers.image.ref.name'])
m = json.load(blob(top['digest']))
for layer in m['layers']:
    for t in tarfile.open(fileobj=blob(layer['digest']), mode='r:*'):
        if t.isfile():
            print('file', t.name)
PY
[ "$(cat $D/files.txt)" = "$(printf 'ref test-1\nfile profile/CONFIG.TXT\nfile profile/KERNEL8.IMG\nfile profile/PROFILE.SIG\nfile profile/PROFILE.TXT\nfile profile/TOOL.ELF\nfile profile/TOOL.ROW')" ]
say $? "it is tagged test-1 and holds the profile, its signature and what it carries: no firmware, no key, no BOOT.TXT"

# the registry, and back
if [ -n "${REGISTRY:-}" ]; then
    "$OCI/oci-push" --image $D/layout --registry "$REGISTRY" --repo cancho-os-profile --tag test-1 --plain-http > $D/push.txt 2>&1; say $? "oci-push: sent to $REGISTRY as cancho-os-profile:test-1"
    mkdir -p $D/pulled/blobs/sha256
    "$OCI/oci-pull" --registry "$REGISTRY" --repo cancho-os-profile --ref test-1 --out $D/pulled --plain-http > $D/pull.txt 2>&1; say $? "oci-pull: fetched back by its tag, every blob checked against its digest"
    grep -q "\"digest\":\"$a\"" $D/pulled/index.json; say $? "what was fetched is the image that was built ($a)"
    FROM=$D/pulled
else
    echo "(no REGISTRY: the built layout is read as a pulled one would be)"
    FROM=$D/layout
fi
mkdir -p $D/got
python3 -I - $FROM $D/got <<'PY'
import json, os, sys, tarfile
d, out = sys.argv[1], sys.argv[2]
blob = lambda g: open(d + '/blobs/sha256/' + g.split(':')[1], 'rb')
m = json.load(blob(json.load(open(d + '/index.json'))['manifests'][0]['digest']))
for layer in m['layers']:
    for t in tarfile.open(fileobj=blob(layer['digest']), mode='r:*'):
        if t.isfile() and t.name.startswith('profile/') and '/' not in t.name[8:]:
            open(os.path.join(out, t.name[8:]), 'wb').write(tarfile.open(fileobj=blob(layer['digest']), mode='r:*').extractfile(t.name).read())
PY
mkdir -p $D/card
build/card $D/got $D/card --publisher acme $D/publisher.pub --owner $D/owner.pub --firmware $D/fw > $D/card.txt; s=$?
[ $s = 0 ] && cmp -s $D/card/KERNEL8.IMG build/kernel8.img && cmp -s $D/card/CHIP.BIN $D/fw/CHIP.BIN; say $? "card, from the files taken out of the image and the firmware given beside: the card written"

# the board
for f in $D/card/*; do mcopy -o -i "$DISK" "$f" ::$(basename "$f") || exit 1; done
MACHINE=virt DISK="$DISK" SETTLE=60 ./test.sh profile 'echo and the kernel went on' | tr -d '\r' > $D/board.txt
grep -q '"type":"profile","name":"test","version":1,"signed":true,"publisher":"acme"' $D/board.txt && grep -q '"type":"end","ok":true' $D/board.txt
say $? "the board: the card is the profile's, signed by the publisher its owner trusts"
exit $bad
