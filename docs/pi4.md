# cancho-os on a real Raspberry Pi 4

> Moved from the README on 2026-12-04. What the board has done since is in the README's "Where it stands" and in the
> documents it links; this is the first boot and how to repeat it.

**It boots.** On 2026-11-26 version 0.0.17 ran on a real Raspberry Pi 4 Model B, from the
steps below, with the Pi's firmware of April 2021. One board, one session:

- `about` said `(Raspberry Pi 4)`; `help`, `echo` and `mem` answered as in QEMU.
- **The timer and the interrupt controller:** `ticks` rose by 100 a second, and over 21.006 s of
  another machine's clock `uptime` advanced 21.000 s.
- **The MMU and the caches** were on throughout. `crash null` gave `data abort: address not
  mapped`, with `far 0x0000000000000000`, and halted.
- **Floating point:** `arm zero` printed `gripper at x 391361 y -9 z 226469 um`, the same digits
  as in QEMU and as the reference it is checked against.
- `servo scan` found no servo, and `random` no generator: both as expected .

The console was a second Pi's header UART, read over SSH: three wires, pin 6 to pin 6 and pins 8
and 10 crossed.

**And it is on the network.** The same day, with the board cabled to a home router: `net eth` found
the card and the cable at 1000 Mb/s, `net dhcp` got an address from the router, `http example.com 80`
printed the page, and a Mac on the network pinged the kernel, used its TCP echo (200,000 bytes back
in 1 s) and its shell. [docs/genet.md](docs/genet.md).

**And it has a disk.** The card the board boots from: `disk` found it (a 128 GB card, a FAT32 volume),
`ls` listed the firmware's 43 files, a file was written and read back, written again with the first
version kept, and the SSH host key was the same after the kernel was started again. A 2.2 MB file reads
in 4 s. [docs/sdcard.md](docs/sdcard.md), and Linux's `fsck.fat` on another machine then found nothing wrong with it.
The board now boots this kernel from that card by itself, with the same host key after a power cycle.

**And it speaks the post-quantum hybrids.** On 2026-12-05 (one board, one session, 0.0.106 sent with `load`):
`fetch` agreed on X25519MLKEM768 with a server that has no other group, eleven times of eleven, the 1,216-byte and
1,120-byte shares seen in the bytes the server's machine received; handshakes of 78 to 322 ms (median 82) against 41
to 273 (median 46) with X25519 alone. `www.cloudflare.com` said `kex=X25519MLKEM768` of the board's connection. And
OpenSSH 10 logged in by `mlkem768x25519-sha256`. [docs/tls.md](tls.md) ("The hybrid group") and
[docs/ssh.md](ssh.md) ("The hybrid key exchange").

You need a Raspberry Pi 4, a microSD card and a USB-serial cable with **3.3 V** levels (a
5 V one damages the pins).

1. **Build the image** (the README, "Build and run"): `AUTHORIZED=~/.ssh/id_ed25519.pub ./build.sh` writes
   `build/kernel8.img`, about 5 MB, which that key may log in to.
2. **Put the firmware on the card.** The Pi's own firmware loads the kernel; it is not part
   of this repository. Either flash Raspberry Pi OS Lite with Raspberry Pi Imager, which
   leaves the firmware on the card's FAT partition (`bootfs`), or format the card FAT32 and
   copy four files from https://github.com/raspberrypi/firmware/tree/master/boot: `start4.elf`,
   `fixup4.dat`, `bcm2711-rpi-4-b.dtb`, and `overlays/disable-bt.dtbo` into a directory `overlays`.
   The last two are what `disable-bt` in `config.txt` needs: a card with only the first two was
   silent on the console and never reached the network (2026-12-02). If the card held one volume
   with no partition table before, clear its first sector's old header too (the first 440 bytes):
   Linux's `sfdisk` writes the table and leaves the rest of that sector as it was.
3. **Put the kernel on the card.** On a Mac with the card mounted as `bootfs`:

   ```
   board/card.sh pi4 /Volumes/bootfs && diskutil eject /Volumes/bootfs
   ```

   It copies `build/kernel8.img` and `board/config.txt`, replacing what is there, and then the board's closed
   files: the Wi-Fi chip's firmware, its settings, its regulatory table and its licence, as `CYW43455.BIN`, `.TXT`,
   `.CLM` and `.LIC`. Those are not in this repository; `board/firmware.sh` fetches each from a pinned place and
   refuses one whose SHA-256 is not the one it names ([wifi.md](wifi.md), section 4.3). `FIRMWARE=no board/card.sh ...`
   leaves them out, and the board then has no Wi-Fi. *(The script is new on 2026-12-04 and has not made a card yet:
   the one card there is was made by hand, by the two copies it does.)*

   `config.txt` is five lines: 64-bit, this kernel, the UART on, `disable-bt`, which
   puts the PL011 on GPIO14/15 instead of the Bluetooth chip, and `force_turbo=1`, which runs
   the processor at 1,500 MHz and not the 600 the firmware leaves it at.
4. **Wire the cable** to the 40-pin header: GND to pin 6, the cable's RX to pin 8 (GPIO14,
   the Pi's TXD), the cable's TX to pin 10 (GPIO15, the Pi's RXD). Leave the cable's power
   wire unconnected.
5. **Open the console, then power the Pi.** 115200 baud, 8N1:

   ```
   screen /dev/cu.usbserial-XXXX 115200      # macOS; the name depends on the cable
   picocom -b 115200 /dev/ttyUSB0            # Linux
   ```

   It should print ``cancho-os booted. type `help`.``, and `about` should say `(Raspberry Pi 4)`.
   Then `ticks`, `uptime`, `crash null`.

What QEMU does not model, so where a real board may differ:

- **The data cache.** The boot stub now empties the caches before the kernel turns them on
  (docs/load.md says what was seen without that). On the board it has run only at the start of
  kernels sent with `load`, not yet at a power-on.
- **The UART clock.** The divisor is for 48 MHz, the Pi 4's default. Garbage on the console
  points here (`init_uart_clock=48000000` in `config.txt` pins it).
- **The servo bus does not work on a Pi 4 header yet.** It is the mini UART, whose only
  header pins are the two the console uses. It has to move to another PL011 (UART3, on
  GPIO4/5) before a real arm can be read.
