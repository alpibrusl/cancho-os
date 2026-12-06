# cancho-os, as a product

Decisions only. How each thing is built is in `docs/`; where this file and `docs/ROADMAP.md` differ, the roadmap is
right and this file is to be mended.

## What it is for

An operating system for a user that is an agent: a program or a model that is fast, literal, not trusted, and possibly
steered by what it reads. A person lends it a key, a place to read and a place to write; after that nobody is asked,
everything is recorded, and what it changed can be put back (`README.md`; `docs/agentic-os.md`, `docs/independent.md`).

## Whom it serves first

The robot: the safety controller of cancho-robot's two arms, on one board with no Linux under it. The claim to earn is
that the only program that can move an arm is the safety core, for the whole machine (`docs/ROADMAP.md`, "Direction").

## What it will not do

- No C and no Linux under it; drivers are cancho (`CLAUDE.md`). A chip's closed firmware is fetched, never kept here.
- It is not shaped as Unix. Agents come first: authority is lent by a person and narrowed, not inherited from a user.
- The model does not run on the board.
- The kernel cannot move a servo until the safety core is the one holder of the bus.
- Drivers, card files and scripts are named for the chip, the board or the USB class; a user's commands stay general.

## Where it goes next

The order is the roadmap's. What Forge has been asked for is in [`features.tsv`](features.tsv); the first is the
robot's two USB cameras ([`features/usb-cameras/in/brief.md`](features/usb-cameras/in/brief.md)), which builds on the
USB host of `docs/usb.md`.

## What Forge needs to know to work here

- The gate is CI's (`.github/workflows/qemu.yml`): both backends build and every milestone boots in QEMU. Locally:
  `./build.sh`, then `./test.sh`; `./authority.sh` must agree with `docs/authority.txt`.
- The compiler is cancho's `main`, built for `aarch64-none-elf`; this repository pins no revision of it. cancho-ssh is
  taken at one commit, named in the CI file.
- `src/feetech.cho`, `calibration.cho`, `kinematics.cho`, `so101.cho` and `safety.cho` are cancho-robot's: a fault in
  one is cancho-robot's to mend, and an issue there is a `draft` (`siblings.tsv`).
- What cannot be tried in QEMU (the Pi 4's Ethernet, Wi-Fi, the SD card, USB devices) is tried on the board, and the
  board has one owner: nothing is sent to it without the owner's word.
