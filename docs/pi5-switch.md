# The Pi 5 between Linux and cancho-os, with the card left in

> **Status: decided 2026-12-09 (section 5, all four as recommended). Built: `restart` and `restart try` on a Pi 5,
> `board/pi5-two.sh`; on the bench's Pi 5 since 2026-12-14 (section 7).** The owner asked: "can we do it in a way that we
> don't need to reboot all the time?" Today every cancho-os test on the Pi 5 costs the owner three trips to the board:
> pull the card so Linux starts from the NVMe drive, put it back so a new kernel can be copied, then `sudo reboot`; and
> after the test, pull the card and the power again, since cancho-os cannot restart a Pi 5.

## 1. What there is

- **The bootloader starts from the card first** (`BOOT_ORDER=0xf461`, read with `vcgencmd bootloader_config`). So
  with the card in, the Pi 5 always starts cancho-os; Linux starts only when the card is out.
- **Linux on the NVMe drive** starts from its own first partition, `kernel_2712.img` with `initramfs_2712`, its root
  on the second partition by `PARTUUID`. The robot session uses this Linux, and `ssh pi` reaches it.
- **cancho-os's `restart`** ([`restart.md`](restart.md)) uses the watchdog of the power block, at `0xfe100000` on a Pi
  4. Its address is not in the kernel's list for a Pi 5, so the Pi 5 cannot restart itself.
- **`put`, `install` and `try`** ([`update.md`](update.md), [`successor.md`](successor.md)) already put a new kernel on
  the card over SSH.

## 2. The facts

Read under Linux on the bench's Pi 5, nothing written, and from Raspberry Pi's Linux (rpi-6.12.y):

- **The power block is the same one, at another address.** The device tree's `watchdog@7d200000` is
  `brcm,bcm2712-pm`, 0x308 bytes, so `0x107d200000` from the processor. Linux's `bcm2835_wdt.c` restarts with the same
  three words as a Pi 4: `PM_RSTS` (+0x20) gets the partition bits, `PM_WDOG` (+0x24) gets 10 ticks, and `PM_RSTC`
  (+0x1c) gets a full reset (`0x20`). Every write carries the password `0x5a000000`.
- **"tryboot" is a flag in the firmware.** Linux's `reboot "0 tryboot"` sends the firmware the mailbox tag
  `0x00038064` (`SET_REBOOT_FLAGS`) with bit 0 set, and then restarts. On the next start only, the firmware reads
  `tryboot.txt` instead of `config.txt`, on the same card. The flag clears itself, so the start after that is the
  normal one again.
- **Both files are on the same disk.** The firmware cannot read `config.txt` from the NVMe drive and `tryboot.txt`
  from the card. But a kernel on the card can mount its root on the NVMe drive, since the root is given by
  `PARTUUID`. Linux's own boot files are about 30 MB: the kernel, the initramfs, the device tree and `overlays/`.

## 3. The design

**Linux by default, cancho-os once.** The Pi 5's card holds both starts:

- `config.txt`, the normal start: **Linux**. It holds Linux's own boot files, copied from the NVMe drive, and Linux's
  settings. Its root stays on the NVMe drive.
- `tryboot.txt`, a start asked for once: **cancho-os**. It holds what `config.txt` has today: `kernel8.img` at
  `0x80000`, `pciex4_reset=0`, `os_check=0`, the console.

The loop is then:

| From | To | How | Who |
|---|---|---|---|
| Linux | cancho-os | `sudo reboot "0 tryboot"` | the owner (or section 5's fourth decision) |
| cancho-os | Linux | `restart` | anyone with the right, over SSH |
| cancho-os | cancho-os, a new kernel | `put`, then `restart try` | over SSH, no one at the board |
| power cut, or a kernel that hangs | Linux | the normal start | nothing to do |

### 3.1 `restart` on a Pi 5

The power block's three words at `0x107d200000`, in Linux's order. The kernel's list gains the range
`0x107d20001c..0x107d200028`, and nothing else in the block is read or written.

### 3.2 `restart try`

First the mailbox tag `0x00038064` with the word 1, then the same restart. The firmware then reads `tryboot.txt`:
cancho-os again, so a new kernel put on the card starts with no one at the board. On a Pi 4 and in QEMU, `restart try`
says it is a Pi 5 command and does nothing.

### 3.3 The card's two files

`board/pi5-two.sh` is run once under Linux, with no sudo, since the card is mounted for the owner. It:

1. copies `kernel_2712.img`, `initramfs_2712`, `bcm2712-rpi-5-b.dtb` and `overlays/` from `/boot/firmware` to the
   card;
2. writes `cmdline.txt` from Linux's own;
3. writes `config.txt` with Linux's settings, and `tryboot.txt` with cancho-os's (the `[pi5]` part of
   `board/config.txt`).

The repository's `board/config.txt` stays the one-card file for anyone else. Only the bench's card gets the two-file
form.

**A Linux kernel update** changes `/boot/firmware` and not the card. The card's older kernel would then start with
newer modules. So the script checks the card's kernel against `/boot/firmware/kernel_2712.img` by hash, and says
whether to copy again. It is also run before every `sudo reboot "0 tryboot"`.

## 4. What it will not do

- It does not change the bootloader's settings in the EEPROM. Section 5 gives that as the other way.
- No start from the NVMe drive by cancho-os: it reads the card only. Reading the NVMe drive is the SSD design's
  subject (PR 248), read only.
- `restart try` is not `try`. `try` keeps a kernel only if it comes up. `restart try` starts whatever is on the card.

## 5. Decided

The owner took all four as recommended on 2026-12-09.

1. **Linux is the default start.** A power cut, or a kernel that hangs, brings back the Linux the robot session uses.
2. **Both starts live on the card.** No EEPROM change, and no root needed to write.
3. **The commands are `restart`**, for the normal start, **and `restart try`**, for `tryboot.txt`.
4. **The owner types `sudo reboot "0 tryboot"`** to go from Linux to cancho-os. A sudoers line for it, so an agent
   could start it, is a security setting and the owner's alone.

## 6. How it is tried

1. Build, and QEMU on the three machines and both backends: `restart` unchanged on a Pi 4, and `restart try` refused
   there.
2. Under Linux: `board/pi5-two.sh`, then a look at the card's files. Nothing outside the card is written.
3. On the Pi 5, the owner present once:
   - `sudo reboot "0 tryboot"`, and cancho-os comes up;
   - `restart`, and Linux comes up with the card still in;
   - `sudo reboot "0 tryboot"` again;
   - `put` a new kernel, then `restart try`, and the new kernel comes up;
   - `restart`, and Linux again.

## 7. On the bench's Pi 5 (2026-12-14)

- **`sudo reboot "0 tryboot"`** started cancho-os from the card, and **`restart`** brought Linux back, the card left in.
- **`restart try` said `the firmware did not take the flag; no restart`.** The firmware had taken it: the plain `restart` typed
  after it came up as cancho-os. A set is answered without the mark an answered question's tag has, as the Wi-Fi chip's power
  line showed on a Pi 4 ([`wifi.md`](wifi.md), 22), and the kernel waited for that mark.
- **The change:** `firmware.tryboot` sets the flag, then asks for the flags (tag `0x00030064`) and goes by bit 0 of the answer.
  With it, `restart try` went from cancho-os to cancho-os. Over SSH, a `restart` or `restart try` that is refused now has
  status 1; it had 0.
