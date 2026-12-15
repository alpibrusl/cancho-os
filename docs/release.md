# The OS as a signed image in a registry

Written 2026-11-30, before any code for it. The owner's choice of that day: ship cancho-os the way programs are shipped
today, as an OCI image, built by cancho-oci (alpibrusl/cancho-oci), so that a machine with `docker`, `crane`, `skopeo` or
cancho-oci's own `oci-pull` can fetch a version and check who made it. A container that *runs* cancho-os under QEMU is a
second step that takes its kernel from this image; it is not this.

A profile (docs/distribution.md) is published the same way, one image of its own beside this one: section 7 there.

## What the image holds

A `FROM scratch` image for `linux/arm64`, one layer, built by `oci-build` (reproducible: the same inputs give the same
digest on any machine):

| path in the image | what |
|---|---|
| `boot/kernel8.img` | the kernel for the Raspberry Pi 4 (and 3), with **no key built in** |
| `boot/config.txt` | `board/config.txt`, what the firmware reads |
| `qemu/kernel-virt.elf` | the same kernel for QEMU's `virt` machine |
| `card/BOOT.TXT.example` | lines a card can start with (`net eth`, `net dhcp`, `net ssh on`), to be renamed |
| `card/KEYS.TXT.example` | `owner ssh-ed25519 <your key>`: the line that lets its owner in |
| `SHA256SUMS` | of every file above |
| `AUTHORITY.txt` | `docs/authority.txt` at that commit: what the kernel can touch, as the compiler says |

Every path is under `cancho-os/` in the image. (A static Linux program as the entrypoint, which `docker run` would start
to print the version and check `SHA256SUMS`, is left for later: the first image has no entrypoint, which OCI allows.)

**No key is built into a released kernel.** A real person's key goes only into an image built for them (the rule of
CLAUDE.md). Whoever writes the card puts their own `owner` line in `KEYS.TXT` on it, on their own computer (the card is
FAT), and renames `BOOT.TXT.example`; the kernel reads both at its start. Until then the board is the console's alone.

## How it is made and checked

- **Built** by `.github/workflows/release.yml` on a tag `v*`: `./build.sh` (native backend, no `AUTHORIZED`), the tests of
  `qemu.yml` on that commit, then `oci-build` with the table above, `--source-date-epoch` the commit's time.
- **Signed** with `oci-sign` (Ed25519 over the manifest digest), by a key kept as the repository's secret
  `RELEASE_SEED`; its public half is in `docs/release.pub`, so `oci-sign verify` checks a pulled image with no network.
- **An SBOM** by `oci-sbom`: one entry per program in the image with its authority report.
- **Pushed** by `oci-push` to `ghcr.io/alpibrusl/cancho-os:<version>` and `:latest`, with the signature and SBOM attached
  as OCI artifacts (`oci-ref attach`).
- **Judged** by tools that are not cancho-oci: `crane validate` and `skopeo inspect` read the image; a step pulls it
  back with `crane export`, checks `SHA256SUMS` with `sha256sum`, and boots `qemu/kernel-virt.elf` from it to the
  shell (the same check as `qemu.yml`'s first). The digest is built twice and must be the same.

## Built so far (step 1, 2026-11-30)

`scripts/release.sh` and `.github/workflows/release.yml`. On this Mac, from main at 0253688 (0.0.64), with cancho-oci at
fb59bdb: the kernel built twice had the same SHA-256, and the image built from each had the same digest
(`sha256:abd75e5c...`); one gzip layer of 2,259,293 bytes; its files, taken out with `tar`, all check against
`SHA256SUMS`; the labels carry the version and the commit. The workflow does the same on every push and adds skopeo,
Docker and a boot of the QEMU kernel taken out of the image.

## In a container (option 1)

`container/Dockerfile` adds QEMU to the QEMU kernel taken out of the image, and `container/start.sh` boots it:

```
docker run -it -p 2222:22 -e OWNER_KEY="$(cat ~/.ssh/id_ed25519.pub)" -v cancho-card:/card cancho-os-qemu
ssh -p 2222 cancho@localhost
```

The terminal is the kernel's serial console. The first start makes a FAT card in `/card` (a volume, so its files and
`LOG.TXT` are kept), with `BOOT.TXT` turning on the network and SSH and `OWNER_KEY` as an `owner` line of `KEYS.TXT`. On
Linux on arm64 with `/dev/kvm` passed in, QEMU uses the processor's own virtualisation; elsewhere it emulates. The base is
Debian with QEMU, not a `FROM scratch` image of cancho-oci's: QEMU is a C program with libraries. The workflow builds it,
starts it with a key made there, logs in, writes a file and reads it back.

## Steps

1. The entrypoint program `cancho-os` (in `release/`), and `scripts/release.sh` that lays the files out and calls
   `oci-build`; run locally into a layout, read by `crane`/`skopeo`, the digest the same twice.
2. Signing and the SBOM, verified offline.
3. The workflow, first pushing to a registry inside the job (`registry:2`), then, once the owner says so, to `ghcr.io`.
4. A tag, and a card made only from a pulled image booting the Pi 4.

## Open

- cancho-oci's push over https to ghcr.io is "pulled once" in its own doc: pushing to ghcr.io is its first real use, and
  may find work for cancho-oci, which is done there.
- Who holds `RELEASE_SEED`, and whether the image should also carry a cosign-style signature for tools that expect it
  (cancho-oci says cosign interoperability is not done).
