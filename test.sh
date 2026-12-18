#!/bin/sh
# Boot build/kernel8.img in QEMU, type the lines given as arguments (one per second),
# and print what the UART said. Portable: no `timeout` (macOS has none).
#   ./test.sh about 'echo ci'            QEMU raspi3b
#   MACHINE=raspi4b ./test.sh about      the same image as a Pi 4 (QEMU >= 9)
#   MACHINE=virt ./test.sh about         QEMU's virt machine (build/kernel-virt.elf), with a network card
#   MACHINE=virt UDP=hello ./test.sh 'net up' net     and a datagram sent to the kernel's echo port from here
#   MACHINE=virt TCP=hello ./test.sh 'net up' net     the same over a TCP connection (the host's stack opens it)
#   MACHINE=virt TCPFILE=path ./test.sh 'net up' net  a whole file over one, and whether it came back the same
#   MACHINE=virt DISK=image ./test.sh disk ls 'sum BIG.BIN'
#   MACHINE=virt DISKRW=image ./test.sh 'write NEW.TXT hello' 'copy BIG.BIN COPY.BIN'
#   SD=image ./test.sh disk ls           a Pi's SD card (the image is written to; its size must be a power of two)
#                                        the same, and the kernel may write to it: the file is changed
#                                        with that file as the machine's disk, read-only (docs/storage.md)
#   MACHINE=virt SSHKEY=key SSHCMD=about ./test.sh 'net up' 'net ssh on' net
#   MACHINE=virt DISKRW=image SSHKEY=key SSHCMD='write --create --stdin N.TXT' SSHSTDIN=file ./test.sh 'net up' 'net ssh on'
#                                        OpenSSH's client logs in with that key and runs the command
#                                        (SSHIN='about\nexit\n' types into a shell session instead)
#                                        after the second line typed, or after line SSHAT
#   MACHINE=virt DISKRW=image SSHKEY=key SSHPUT=file:NAME SSHAFTER='sum NAME' ./test.sh 'net up' 'net ssh on'
#                                        (after the second line given here), and what it answered
#   XHCI=1 MACHINE=virt ./test.sh pci    with a USB host controller (qemu-xhci) on the PCI bus (pci.cho, docs/usb.md)
#   NVME=image MACHINE=virt ./test.sh ssd 'ssd sum 0 8'    with an NVMe drive (read only) on it (nvme.cho, docs/pi5-ssd.md)
#   XHCI=1 USBDEV='-device usb-kbd' MACHINE=virt ./test.sh pci usb    and with those devices plugged into it
#   XHCI=1 USBDEV='-device usb-kbd' USBKEYS='a b' MACHINE=virt ./test.sh pci usb 'usb read 6 3'
#                                        those keys pressed on QEMU's keyboard half a second after each `usb read`
#   XHCI=1 USBSERVO=1 MACHINE=virt ./test.sh pci usb 'usb ping 5 1'
#                                        a serial adapter on the controller, and behind it something that answers
#                                        a ping as a servo does (tests/usb/peer.py)
#   XHCI=1 USBSERVO=bad MACHINE=virt ... the same, and servo 3 holds a range that is backwards
#   XHCI=1 USBSERVO=sim [BUSLOG=file] MACHINE=virt ...   the simulated servos SERVOS=1 has (build/servos), which take
#                                        writes, behind the adapter: the virt machine keeps its network card for them
#                                        (BODY=1 as well: the whole robot's bus, the tower at 7 and 8 and two
#                                        wheels at 9 and 10, docs/wheels-tower.md)
#   PCAP=file MACHINE=virt ... ./test.sh ...   every frame of the virt machine's card kept in `file` (QEMU's filter-dump)
#   SERVOS=1 ./test.sh 'servo scan'      with six simulated servos on the board's second serial
#                                        port (build/servos, from sim/servos.cho: see build.sh)
#   BUSLOG=file SERVOS=1 ./test.sh ...   the same, and every byte the board sent them is kept in the file
#   I2C=image MACHINE=raspi4b ./test.sh range    a memory chip of 4,096 bytes at 0x29 on the Pi 4's I2C pins, which answers
#                                        a register's number with what the image holds there and keeps what is written
#                                        (tests/range.py makes one that reads as a VL53L4CD: docs/range.md)
#   PINLOG=file ./test.sh ...            every write the board made to a device's registers, as the emulator saw it
#                                        (tests/kickwrites.py reads the pins' from it: docs/training.md, 5.1)
#   NET=1 ./test.sh 'net up' net         with the network peer on that port instead (build/netpeer, from
#                                        sim/netpeer.cho); what the peer saw is printed after the UART
set -u
cd "$(dirname "$0")"
MACHINE=${MACHINE:-raspi3b}
mkdir -p build
rm -f build/uart.in build/uart.out build/bus.in build/bus.out build/peer.txt
mkfifo build/uart.in
BUS="-serial null"
SIM=
if [ -n "${SERVOS:-}" ]; then
    # QEMU reads the port's input from bus.in and writes its output to bus.out
    mkfifo build/bus.in build/bus.out
    if [ -n "${BUSLOG:-}" ]; then
        # every byte the board put on the bus, kept for another tool to read (tests/buswrites.py)
        tee "$BUSLOG" < build/bus.out | ./build/servos > build/bus.in &
    else
        ./build/servos < build/bus.out > build/bus.in &
    fi
    SIM=$!
    BUS="-serial pipe:build/bus"
elif [ -n "${NET:-}" ]; then
    mkfifo build/bus.in build/bus.out
    # the peer speaks once the kernel has booted: what it sent earlier, the bus's set-up would throw away
    (sleep 2; exec ./build/netpeer) < build/bus.out > build/bus.in 2> build/peer.txt &
    SIM=$!
    BUS="-serial pipe:build/bus"
fi
KERNEL=build/kernel8.img
if [ "$MACHINE" = virt ]; then
    # QEMU's own board: one serial port (no servo bus), RAM at 1 GB. A Cortex-A57 is how the kernel knows it.
    # SMP=4: four processors, as a Pi has, and cores 1 to 3 woken (docs/cores.md, 7.5); one otherwise. QEMU 8.2 (CI's)
    # takes a core's `wfe` as a yield, so a core with nothing to do spins through QEMU's loop and slows core 0 and the
    # network (a check that the network is answered within a second failed): four only where the cores are the test,
    # and on one host thread. TCG=multi gives each processor its own host thread, where a program loops on a core
    # (docs/cores.md 9.2): on one thread a looping core takes QEMU's whole slice each time core 0 waits.
    MACHINE="virt -cpu cortex-a57 -smp ${SMP:-1} -accel tcg,thread=${TCG:-single} -m 3G -global virtio-mmio.force-legacy=false -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=udp:127.0.0.1:5507-10.0.0.2:7,hostfwd=tcp:127.0.0.1:5507-10.0.0.2:7,hostfwd=tcp:127.0.0.1:5522-10.0.0.2:22 -device virtio-net-device,netdev=n0 ${PCAP:+-object filter-dump,id=f0,netdev=n0,file=$PCAP} ${NORNG:--device virtio-rng-device} ${DISK:+-drive file=$DISK,format=raw,if=none,id=d0,readonly=on -device virtio-blk-device,drive=d0} ${DISKRW:+-drive file=$DISKRW,format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0} ${DUMP:+-object filter-dump,id=f0,netdev=n0,file=$DUMP} ${XHCI:+-device qemu-xhci,id=xhci ${USBDEV:-}} ${NVME:+-drive file=$NVME,format=raw,if=none,id=nv,readonly=on -device nvme,drive=nv,serial=cancho-test} ${USBKEYS:+-qmp unix:build/qmp.sock,server=on,wait=off} ${USBSERVO:+-device usb-serial,chardev=servo -chardev socket,id=servo,path=build/servo.sock,server=on,wait=off}"
    KERNEL=build/kernel-virt.elf
    BUS=
fi
qemu-system-aarch64 -M $MACHINE -kernel $KERNEL -serial stdio $BUS ${SD:+-drive file=$SD,format=raw,if=sd} -display none -monitor none ${I2C:+-drive if=none,format=raw,file=$I2C,id=i2c0 -device at24c-eeprom,bus=i2c-bus.1,address=0x29,drive=i2c0,rom-size=4096,address-size=2} ${PINLOG:+-trace memory_region_ops_write -D $PINLOG} \
    < build/uart.in > build/uart.out 2>&1 &
QEMU=$!
exec 3> build/uart.in
PEER=
if [ "${USBSERVO:-}" = sim ]; then python3 tests/usb/peer.py sim build/servo.sock "./build/servos${BODY:+ body}${CAP:+ cap $CAP}" ${BUSLOG:-} & PEER=$!
elif [ -n "${USBSERVO:-}" ]; then python3 tests/usb/peer.py servo build/servo.sock $([ "$USBSERVO" = bad ] && echo bad) & PEER=$!; fi
sleep 2
# Is the shell done with what was typed? Its prompt ends the console, and the last line typed is a line of it as often as it
# was typed: the kernel shows a line as it reads it, and a prompt is also there for a moment between two lines typed ahead,
# which a busy machine makes long (tests/settle.sh).
last=
times=0
settled() {
    [ "$(tail -c 3 build/uart.out | od -An -c | tr -d ' ')" = '\n>' ] || return 1
    [ -z "$last" ] || [ "$(tr -d '\r' < build/uart.out | sed 's/^> //' | grep -acxF -e "$last")" -ge "$times" ]
}
first=1
typed=0
at=0
for line in "$@"; do
    at=$((at + 1))
    # (`#wait <s>` is typed to nothing: it waits for the prompt, at most <s> seconds, after a command that runs
    # longer than the one second between lines)
    case "$line" in "#wait "*)
        w=0
        while [ "$w" -lt "$(( ${line#\#wait } * 5 ))" ] && ! settled; do
            sleep 0.2; w=$((w + 1))
        done
        continue ;;
    esac
    # (`^D` is the key that ends what is typed to a program that reads its input)
    if [ "$line" = "^D" ]; then printf '\004' >&3; else printf '%s\r' "$line" >&3; fi
    # (how often this line has been typed so far; the key of `^D` is not shown)
    last=$line; times=0
    [ "$line" = "^D" ] && last=
    [ -n "$last" ] && times=$(seen=0; n=0; for l in "$@"; do n=$((n + 1)); [ "$n" -gt "$at" ] && break; [ "$l" = "$line" ] && seen=$((seen + 1)); done; echo "$seen")
    case "$line" in "usb read"*|"usb keyboard on") [ -n "${USBKEYS:-}" ] && { sleep 0.5; python3 tests/usb/peer.py keys build/qmp.sock $USBKEYS; } ;; esac
    sleep 1
    typed=$((typed + 1))
    if [ "$typed" = "${SSHAT:-2}" ] && [ -n "${SSHKEY:-}" ]; then
        # OpenSSH's client logs in to the kernel (docs/ssh.md) with the key the image was built to allow.
        # SSHCMD is run as `ssh host command`; SSHIN is typed into a shell session.
        opts="-p 5522 -i $SSHKEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
        if [ -n "${SSHCMD:-}" ]; then
            # (SSHSTDIN, a file, is the command's input: what a program that reads is given)
            ssh $opts cancho@127.0.0.1 "$SSHCMD" < "${SSHSTDIN:-/dev/null}" > build/ssh.out 2>&1
            code=$?
            tr -d '\r' < build/ssh.out | sed 's/^/ssh: /' >> build/peer.txt
            echo "ssh: exit status $code" >> build/peer.txt
        fi
        if [ -n "${SSHPUT:-}" ]; then
            # SSHPUT=file[:NAME] sends a file with board/put.sh; then SSHAFTER, if set, is run as a command
            putname=""
            if [ "${SSHPUT#*:}" != "$SSHPUT" ]; then putname=${SSHPUT#*:}; fi
            board/put.sh $opts cancho@127.0.0.1 "${SSHPUT%%:*}" $putname 2>&1 | tr -d '\r' | sed 's/^/ssh: /' >> build/peer.txt
            if [ -n "${SSHAFTER:-}" ]; then
                ssh $opts cancho@127.0.0.1 "$SSHAFTER" < /dev/null 2>&1 | tr -d '\r' | sed 's/^/ssh: /' >> build/peer.txt
            fi
        fi
        if [ -n "${SSHIN:-}" ]; then
            printf "$SSHIN" | ssh -T $opts cancho@127.0.0.1 2>&1 | tr -d '\r' | sed 's/^/ssh: /' >> build/peer.txt
        fi
        sleep 1
    fi
    if [ -n "$first" ] && [ -n "${UDP:-}" ]; then
        # after the first line (`net up`): a datagram from this machine to the kernel's echo port
        printf "udp echo: '%s'\n" "$(printf '%s' "$UDP" | nc -u -w 1 127.0.0.1 5507)" > build/peer.txt
    fi
    if [ -n "$first" ] && [ -n "${TCP:-}" ]; then
        printf "tcp echo: '%s'\n" "$(printf '%s' "$TCP" | nc -w 5 127.0.0.1 5507)" >> build/peer.txt
    fi
    if [ -n "$first" ] && [ -n "${TCPFILE:-}" ]; then
        nc -w 20 127.0.0.1 5507 < "$TCPFILE" > build/tcp.echo
        if cmp -s "$TCPFILE" build/tcp.echo; then
            echo "tcp echo: $(wc -c < build/tcp.echo | tr -d ' ') bytes came back the same" >> build/peer.txt
        else
            echo "tcp echo: $(wc -c < build/tcp.echo | tr -d ' ') bytes came back, NOT what was sent" >> build/peer.txt
        fi
    fi
    first=
done
# The last line's answer: each line is given a second, which a slow answer outlasts (the native kernel's `hash` of a file
# on the Pi 3's SD card). Wait until every line was read and the shell's prompt is back, for at most SETTLE seconds
# (10 when not set).
waited=0
while [ "$waited" -lt "${SETTLE:-10}" ] && ! settled; do
    sleep 1
    waited=$((waited + 1))
done
exec 3>&-
kill $QEMU 2>/dev/null
wait $QEMU 2>/dev/null
[ -n "$SIM" ] && { kill $SIM 2>/dev/null; wait $SIM 2>/dev/null; }
[ -n "$PEER" ] && { kill $PEER 2>/dev/null; wait $PEER 2>/dev/null; }
rm -f build/uart.in build/bus.in build/bus.out
tr -d '\r' < build/uart.out
if [ -f build/peer.txt ]; then cat build/peer.txt; fi
