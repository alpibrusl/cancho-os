#!/bin/sh
# The OS as an OCI image (docs/release.md): the kernels build.sh made, with no key built in, and what a card needs,
# laid out and given to cancho-oci's `oci-build`.
#   OCI_BUILD=path/to/oci-build scripts/release.sh <layout dir>
# Prints the manifest digest. Run after `./build.sh` with AUTHORIZED unset: a kernel with a key in it is refused here,
# since a released image must hold nobody's key (CLAUDE.md). The same commit gives the same digest on any machine:
# every time in the image is the commit's (SOURCE_DATE_EPOCH, or `git log -1 --format=%ct`).
set -eu
cd "$(dirname "$0")/.."
OUT=$1
OCI_BUILD=${OCI_BUILD:-oci-build}
if grep -q byte_of build/authorized.cho; then
    echo "release.sh: build/authorized.cho has a key in it: build with AUTHORIZED unset for a release" >&2
    exit 1
fi
VERSION=$(sed -n 's/.*"cancho-os \([0-9.]*\): a kernel.*/\1/p' src/kernel.cho | head -1)
EPOCH=${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}
COMMIT=$(git rev-parse HEAD)
STAGE=build/release
rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE/boot" "$STAGE/qemu" "$STAGE/card" "$OUT/blobs/sha256"
cp build/kernel8.img "$STAGE/boot/kernel8.img"
cp board/config.txt "$STAGE/boot/config.txt"
cp build/kernel-virt.elf "$STAGE/qemu/kernel-virt.elf"
cp docs/authority.txt "$STAGE/AUTHORITY.txt"
# what a card can start with (src/boot.cho lists the lines it may hold): rename to BOOT.TXT on the card
printf 'net eth\nnet dhcp\nnet ssh on\n' > "$STAGE/card/BOOT.TXT.example"
# the line that lets its owner in over SSH: put your own key, and rename to KEYS.TXT on the card (docs/permissions.md)
printf 'owner ssh-ed25519 AAAA...your public key, as ssh-keygen wrote it... your name\n' > "$STAGE/card/KEYS.TXT.example"
(cd "$STAGE" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort | while read -r f; do
    if command -v sha256sum > /dev/null; then sha256sum "$f"; else shasum -a 256 "$f"; fi
done) > "$STAGE/SHA256SUMS"
set --
for f in $(cd "$STAGE" && find . -type f | sed 's|^\./||' | LC_ALL=C sort); do
    set -- "$@" --file "$f:cancho-os/$f"
done
"$OCI_BUILD" --root "$STAGE" --out "$OUT" --platform linux/arm64 "$@" \
    --label "org.opencontainers.image.title=cancho-os" \
    --label "org.opencontainers.image.version=$VERSION" \
    --label "org.opencontainers.image.revision=$COMMIT" \
    --label "org.opencontainers.image.source=https://github.com/alpibrusl/cancho-os" \
    --label "org.opencontainers.image.licenses=EUPL-1.2" \
    --label "org.opencontainers.image.description=cancho-os kernels (Pi 4 card, QEMU virt) and card files; no key built in" \
    --ref "$VERSION" --source-date-epoch "$EPOCH"
