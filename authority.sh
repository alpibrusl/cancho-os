#!/bin/sh
# What the kernel can touch, checked two ways (what CI runs after build.sh):
#   1. `cancho authority` on the kernel is docs/authority.txt, line for line: the addresses each
#      capability holds, the system registers, and "never touches ... foreign code". A driver
#      that reaches for a new register changes this file, and the change is read in review.
#   2. A function lent one device cannot use another: a copy of the kernel in which `arm_zero`
#      (lent the console) writes to the servo bus with it must be refused, as a type mismatch.
# CANCHO names the compiler, as for build.sh.
set -eu
cd "$(dirname "$0")"
CANCHO=${CANCHO:-cancho}
SSH=$(cd "${SSH:-../cancho-ssh}" 2>/dev/null && pwd)
<<<<<<< HEAD
SOURCES="src/user.cho src/loaded.cho src/manifest.cho src/approved.cho src/undo.cho src/runs.cho src/pi_screen.cho src/hello.cho src/term.cho src/paint.cho src/answers.cho src/asks.cho src/install.cho src/arm.cho src/body.cho src/body_rules.cho src/armline.cho src/armserve.cho src/feetech.cho src/feetech_write.cho src/calibration.cho src/kinematics.cho src/so101.cho src/safety.cho src/inet.cho src/base.cho src/pci.cho src/pcie.cho src/xhci.cho src/xhci_trb.cho src/xhci_ctx.cho src/usb.cho src/usb_cfg.cho src/usb_dev.cho src/uvc.cho src/uvc_stream.cho src/xhci_iso.cho src/uvc_frame.cho src/uvc_pay.cho src/uvc_check.cho src/usb_desc.cho src/uvc_desc.cho src/uvc_ctl.cho src/uvc_probe.cho src/uvc_budget.cho src/sdhost.cho src/cyw43.cho src/sdio.cho src/cyw43_plane.cho src/cyw43_rom.cho src/cyw43_frame.cho src/cyw43_join.cho src/cyw43_link.cho src/network.cho src/sshd.cho src/fat.cho src/disk.cho src/ledger.cho src/files.cho src/sdcard.cho src/keys.cho src/who.cho src/clock.cho src/ksys.cho src/knet.cho src/table.cho src/timer.cho src/own.cho src/pages.cho src/programs.cho src/run.cho src/boot.cho src/record.cho src/known.cho build/authorized.cho $(echo "$SSH"/src/*.cho) $SSH/examples/ssh/known.cho $SSH/examples/sshd/keys.cho"
=======
SOURCES="src/user.cho src/loaded.cho src/manifest.cho src/approved.cho src/issuer.cho src/undo.cho src/runs.cho src/pi_screen.cho src/hello.cho src/term.cho src/paint.cho src/answers.cho src/asks.cho src/install.cho src/arm.cho src/armline.cho src/armserve.cho src/feetech.cho src/feetech_write.cho src/calibration.cho src/kinematics.cho src/so101.cho src/safety.cho src/inet.cho src/base.cho src/pci.cho src/pcie.cho src/xhci.cho src/xhci_trb.cho src/xhci_ctx.cho src/usb.cho src/usb_cfg.cho src/usb_dev.cho src/uvc.cho src/uvc_stream.cho src/xhci_iso.cho src/uvc_frame.cho src/uvc_pay.cho src/uvc_check.cho src/usb_desc.cho src/uvc_desc.cho src/uvc_ctl.cho src/uvc_probe.cho src/uvc_budget.cho src/sdhost.cho src/cyw43.cho src/sdio.cho src/cyw43_plane.cho src/cyw43_rom.cho src/cyw43_frame.cho src/cyw43_join.cho src/cyw43_link.cho src/network.cho src/sshd.cho src/fat.cho src/disk.cho src/ledger.cho src/files.cho src/sdcard.cho src/keys.cho src/who.cho src/clock.cho src/ksys.cho src/knet.cho src/table.cho src/timer.cho src/own.cho src/pages.cho src/programs.cho src/run.cho src/boot.cho src/record.cho src/known.cho build/authorized.cho $(echo "$SSH"/src/*.cho) $SSH/examples/ssh/known.cho $SSH/examples/sshd/keys.cho"
>>>>>>> origin/main
# cancho-agent's three modules, as build.sh copied them to build/agent (docs/agent.md), and the program that uses them
SOURCES="$SOURCES src/agentprog.cho build/agent/msg.cho build/agent/openai.cho build/agent/anthropic.cho build/agent/agent.cho"
# cancho-tools, as build.sh left them in build/tools (run it first), and what they share
TOOLS=$(cd "${TOOLS:-../cancho-tools}" 2>/dev/null && pwd)
SOURCES="$SOURCES $(ls build/tools/*.cho "$TOOLS"/contract/*.cho | tr '\n' ' ')"
# and the compiler's front end, the files build.sh followed from cancho's compiler/clifront.cho (docs/compile.md)
SOURCES="$SOURCES $(tr '\n' ' ' < build/compiler.files)"
# and TLS for programs: the module over a lent connection, and cancho's client as build.sh took it (docs/tls.md)
SOURCES="$SOURCES src/tlsconn.cho $(tr '\n' ' ' < build/tls.files)"
mkdir -p build
"$CANCHO" authority src/kernel.cho $SOURCES --std --target aarch64-none-elf | sed '/^provably pure/,$d' > build/authority.txt
if ! diff docs/authority.txt build/authority.txt; then
    echo "authority.sh: the kernel's authority is not docs/authority.txt (update it if the change is meant)" >&2
    exit 1
fi
# the first statement of arm_zero becomes a write to the bus through the console's capability
awk '{ print } /^fn arm_zero\[/ { print "    base.bus_put(con, k, 0);" }' src/kernel.cho > build/steal.cho
grep -q '^    base.bus_put(con, k, 0);$' build/steal.cho
if "$CANCHO" check build/steal.cho $SOURCES --std --target aarch64-none-elf --output json > build/steal.json 2>&1; then
    echo "authority.sh: a function lent the console wrote to the servo bus, and the compiler accepted it" >&2
    exit 1
fi
if ! grep -q '"rule": "type-mismatch"' build/steal.json; then
    echo "authority.sh: the stolen bus was refused, but not as a type mismatch:" >&2
    cat build/steal.json >&2
    exit 1
fi
echo "authority: as recorded; a function lent the console cannot write to the bus"
