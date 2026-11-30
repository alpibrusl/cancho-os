# cancho-os under QEMU, in a container (docs/release.md, "In a container"): `docker run -it -p 2222:22 ...` boots the
# kernel for QEMU's virt machine and gives its serial console to the terminal; port 22 is its SSH. The kernel is the one
# of the release image (cancho-os/qemu/kernel-virt.elf in it): the build context holds the image's files under
# cancho-os/ and this directory as container/ (release.yml makes it so). This file adds QEMU.
FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends qemu-system-arm dosfstools mtools \
 && rm -rf /var/lib/apt/lists/*
COPY cancho-os/qemu/kernel-virt.elf /cancho-os/kernel-virt.elf
COPY cancho-os/SHA256SUMS /cancho-os/SHA256SUMS
COPY container/start.sh /start.sh
EXPOSE 22
VOLUME /card
ENTRYPOINT ["/start.sh"]
