# A screen: text on the Pi 4's HDMI

**Status: a brief and a map. Nothing is designed, nothing is built, nothing was measured.** This is ROADMAP
item 5 ("framebuffer via firmware mailbox + bitmap font"). It is also the second feature taken through the
pipeline of cancho-forge's `docs/feature-pipeline.md`; the first was Wi-Fi ([`wifi.md`](wifi.md)). What was
read is marked *read*; nothing here is marked *seen* yet.

## 1. What is wanted

What the kernel prints on the serial console also appears as text on a monitor plugged into the Pi 4's first
HDMI socket, from the kernel's first line, and it scrolls. The serial console stays what it is: the screen is a
second place the same bytes go, never the only one.

**Not part of this:** a keyboard (USB input is its own work, [`usb.md`](usb.md)), graphics, more than one
screen, changing the mode after start, the Pi 5, the Pi 3 on real hardware. No HDMI driver is written: the
firmware has already brought the screen up, and the kernel asks it for a block of pixels (*read*).

## 2. What the repository already has (read)

* **The mailbox.** `fw_ask` in `src/network.cho` (registers at `0xfe00b880` on a Pi 4) already sends a property
  message and reads the answer; `fw_clock` and `fw_memory` use it. The kernel asks four tags today and sets
  nothing, and the rule is that a new tag is a decision (CLAUDE.md).
* **One place all output goes.** Every byte the shell prints passes `base.putc`. A screen is a second sink there.
* **The memory map.** `memory_map` in `src/kernel.cho` decides what is mapped and how.
* **QEMU.** The local QEMU (11.1) has a `raspi4b` machine; whether its mailbox answers the screen's tags, and
  whether a screenshot can be taken from it without a person, is **not known** and is the first measurement.
  CI's QEMU (8) has no `raspi4b`: no CI test may need it.

## 3. What is missing

1. Asking the firmware for the pixels: size, depth, the buffer's address and its line length.
2. Mapping that buffer and holding it as a capability cut in `main`.
3. Drawing: a font, a character at a cell, a cursor, a new line, scrolling, clearing.
4. The second sink in `base.putc`, and a word in `about` that says a screen is there.

Items 3 and 4 need no hardware to check: a host test can draw into an array and compare. That is most of the
lines, and it is the part the builder is asked for.

## 4. Not known, to find out before the design

* **Where the buffer is.** The firmware chooses the address when asked. A capability's bounds are written in the
  source, so the kernel needs either a range the address is known to fall in on this board, or a way to ask for
  a fixed place. Which of the two the firmware allows is not known.
* **Whether a monitor must be plugged in at power-on** for the firmware to give a buffer at all, and what the
  answer looks like when none is.
* **The font.** It must be one whose licence allows committing it; which one is not chosen.
* **The cost of scrolling** a whole screen of pixels by copying, on this board. Not measured.

## 5. Decisions that are the owner's

1. **The new mailbox tags.** Getting a buffer means *setting* things through the mailbox (size, depth) for the
   first time; today the kernel sets nothing. The design will name each tag before any is sent.
2. **Who looks at the monitor.** In QEMU a screenshot can be compared by a program. On the board a person has
   to look, or a camera pointed at it; a claim "seen on the board" needs one of the two.

## 6. What is different from the Wi-Fi run

In the Wi-Fi run the builder (Forge) wrote 12 host steps, about 790 of 2,590 lines, and every request it was
given was written by hand in a session. Here the requests for the steps of section 3, items 3 and 4, are to be
written by Forge's own Specify role, and the measure is how many of them the builder then completes with no
hand edit. The rule for that run is written, and committed, before it.
