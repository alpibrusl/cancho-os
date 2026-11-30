#!/bin/sh
# Boot cancho-os for QEMU's virt machine (the container's entrypoint, container/Dockerfile).
#   /card/card.img   its disk, a FAT volume: made here (64 MB) the first time, kept if /card is a volume
#   OWNER_KEY        an `ssh-ed25519 ...` public key: written to KEYS.TXT as an owner's, the first time
# The first time, BOOT.TXT gets `net up` and `net ssh on`, so the kernel serves SSH on port 22 at once. The kernel has no
# key built in: whoever has OWNER_KEY's private half logs in as its owner; with no OWNER_KEY only the console can.
set -eu
CARD=/card/card.img
if [ ! -f "$CARD" ]; then
    mkdir -p /card
    mkfs.fat -C -F 32 "$CARD" 65536 > /dev/null
    printf 'net up\nnet ssh on\n' > /tmp/BOOT.TXT
    mcopy -i "$CARD" /tmp/BOOT.TXT ::BOOT.TXT
    if [ -n "${OWNER_KEY:-}" ]; then
        printf 'owner %s\n' "$OWNER_KEY" > /tmp/KEYS.TXT
        mcopy -i "$CARD" /tmp/KEYS.TXT ::KEYS.TXT
    fi
fi
ACCEL="-cpu cortex-a57"
if [ -w /dev/kvm ] && [ "$(uname -m)" = aarch64 ]; then
    ACCEL="-accel kvm -cpu host"
fi
# shellcheck disable=SC2086
exec qemu-system-aarch64 -M virt $ACCEL -m 1G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp::22-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$CARD",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel /cancho-os/kernel-virt.elf -serial stdio -display none -monitor none
