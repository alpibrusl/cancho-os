#!/bin/sh
# A signed profile as an OCI image (docs/distribution.md, 7): the folder a publisher signed, checked by `card --check`,
# and only what the profile carries laid out and given to cancho-oci's `oci-build`. Firmware is named, never carried.
#   CARD=path/to/card OCI_BUILD=path/to/oci-build scripts/profile-image.sh <profile folder> <layout dir> NAME KEY.pub
# NAME and KEY.pub are the publisher's, as `card` takes them. Prints the manifest digest. The image is tagged
# `<profile>-<version>` and holds `profile/PROFILE.TXT`, `profile/PROFILE.SIG` and each file the profile carries, under
# its own name. The same folder gives the same digest on any machine: every time in the image is SOURCE_DATE_EPOCH, or the
# commit's (`git log -1 --format=%ct`).
set -eu
cd "$(dirname "$0")/.."
IN=$1; OUT=$2; PUBLISHER=$3; KEY=$4
CARD=${CARD:-build/card}
OCI_BUILD=${OCI_BUILD:-oci-build}
if ! "$CARD" --check "$IN" --publisher "$PUBLISHER" "$KEY" > build/profile-check.txt; then
    cat build/profile-check.txt >&2
    echo "profile-image.sh: $IN is not a signed profile whose files it carries: nothing is built" >&2
    exit 1
fi
# what it carries: kernel and file lines by name, a program's two files; `card --check` has read every line already
CARRIED=$(awk '$1 == "kernel" || $1 == "file" { print $2 } $1 == "program" { print $2 ".ELF"; print $2 ".ROW" }' "$IN/PROFILE.TXT")
NAME=$(awk 'NR == 1 { print $2 "-" $3 }' "$IN/PROFILE.TXT")
EPOCH=${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}
STAGE=build/profile-stage
rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE/profile" "$OUT/blobs/sha256"
set --
for f in PROFILE.TXT PROFILE.SIG $CARRIED; do
    cp "$IN/$f" "$STAGE/profile/$f"
done
for f in $(cd "$STAGE" && find . -type f | sed 's|^\./||' | LC_ALL=C sort); do
    set -- "$@" --file "$f:$f"
done
"$OCI_BUILD" --root "$STAGE" --out "$OUT" --platform linux/arm64 "$@" \
    --label "org.opencontainers.image.title=cancho-os profile $NAME" \
    --label "org.opencontainers.image.version=$NAME" \
    --label "org.opencontainers.image.source=https://github.com/alpibrusl/cancho-os" \
    --label "org.opencontainers.image.licenses=EUPL-1.2" \
    --label "org.opencontainers.image.description=a cancho-os profile, signed by its publisher: write a card from it with card (docs/distribution.md)" \
    --ref "$NAME" --source-date-epoch "$EPOCH"
