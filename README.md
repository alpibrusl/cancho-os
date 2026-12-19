# cancho-os — an operating system for agents, written in cancho, on bare metal

Site: https://alpibrusl.github.io/cancho-os/

A kernel for the Raspberry Pi with no Linux, no libc and no C under it, built for a user that is an agent: fast,
literal, not trusted, and possibly steered by what it reads. A person lends it a key, a place to read and a place to
write; after that nobody is asked, everything is recorded, and what it changed can be put back.

[![On a real Raspberry Pi 4: a model obeys a hostile note, and the system refuses five of its six requests](docs/demo/injection-board.poster.jpg)](docs/demo/injection-board.mp4)

*On a real Pi 4, 2026-12-03: a model obeys a hostile note and is refused five of six requests, because the run was
lent one directory to read and one to write ([`docs/demo-injection.md`](docs/demo-injection.md)). Three more: one agent
approves another agent's tool, and a wider version is refused ([`approve-board.mp4`](docs/demo/approve-board.mp4),
[`docs/lending.md`](docs/lending.md)); an agent on a Pi 5 lends one on a Pi 4 less than it holds, every file is followed
back to the owner, and the run is put back ([`film-c-board.mp4`](docs/demo/film-c-board.mp4),
[`docs/film-c.md`](docs/film-c.md)); two agents change the kernel, a Pi 4 and a Pi 5 each build it to the same bytes, and
the Pi 4 tries it, keeps the good one and comes back from a bad one ([`film-a-board.mp4`](docs/demo/film-a-board.mp4),
[`docs/film-a.md`](docs/film-a.md)).*

## Where it stands (0.0.118)

**On a real Raspberry Pi 4** (one board, one card):

- boots from its own SD card; Ethernet or Wi-Fi ([`wifi.md`](docs/wifi.md)); SSH for several sessions, with the
  post-quantum hybrids in SSH and TLS ([`ssh.md`](docs/ssh.md), [`tls.md`](docs/tls.md));
- versioned files and a record of every change, each line chained to the one before;
- a new kernel sent over SSH and a restart into it;
- programs in memory of their own; a tool one agent brings and another approves, and a key one agent lends another,
  narrower, by a signed token ([`lending.md`](docs/lending.md));
- a model's run that reaches only what it was lent;
- the robot over USB ([`usb.md`](docs/usb.md)): two SO-101 arms read; a wrist moved by what the safety core
  approved, by a script and by a real model ([`demo-arm.md`](docs/demo-arm.md)); the wheels driven a set distance
  and the tower turned ([`wheels-tower.md`](docs/wheels-tower.md)); a picture from its USB camera
  ([`uvc.md`](docs/uvc.md)), a camera's picture decoded to pixels by the kernel, and where a colour is in them, on a Pi 4 with three cameras ([`pixels.md`](docs/pixels.md)); a bottle taken by its cap, lifted and set down by the arm after those looks alone ([`gripper.md`](docs/gripper.md), sections 15 and 16);
- its own temperature and supply; above a bound no servo is written ([`temperature.md`](docs/temperature.md));
- approved program files that ask the arm a 50 ms cycle at a time and keep each cycle in one file, for training: from
  a plan ([`episode.md`](docs/episode.md)), or from a trained policy that reads the arm every cycle, so far measured in
  QEMU ([`policy.md`](docs/policy.md)); a pin that says the kernel's loop is alive, which a board outside reads, with no
  switch on the arm's supply yet ([`kick.md`](docs/kick.md)); a distance sensor on the Pi 4's I2C pins asked by
  `range`, run in QEMU against a stand-in and on no real sensor ([`range.md`](docs/range.md));
- the console on a monitor ([`screen.md`](docs/screen.md)).

**On a real Raspberry Pi 5** (one board, the same kernel image; [`pi5.md`](docs/pi5.md)):

- the shell, on a console on the 40-pin header behind RP1, which the kernel reaches by opening the PCIe path itself;
- its own Ethernet port at 1 Gb/s, and SSH over it ([`pi5-ethernet.md`](docs/pi5-ethernet.md));
- Wi-Fi joined from the console with the board's own address, an address by DHCP, and SSH over it
  ([`pi5-wifi.md`](docs/pi5-wifi.md));
- the console on its HDMI monitor ([`screen.md`](docs/screen.md));
- its card, read and written, with the SSH host key kept on it across boots ([`pi5-card.md`](docs/pi5-card.md));
- its NVMe drive, read: the kernel brings the drive's PCIe link up itself, names the drive and its size, and gives a
  CRC-32 of any run of its blocks, about 200 MB/s ([`pi5-ssd.md`](docs/pi5-ssd.md)).

**In QEMU only**, on every change: keys for agents by directory and until a day; `runs` and `undo run`; answers lent
to a key or an approved program ([`answers.md`](docs/answers.md)); programs that stay and serve; a USB keyboard that
types at the console ([`keyboard.md`](docs/keyboard.md)); cancho-tools and the compiler running on the kernel; cores 1 to 3
woken at the start, each with its own MMU on, and given back before a new kernel is started; a program file run on core 1,
2 or 3 with `on N`, three at once, each through its core's own translation tables and taken back by its core's own tick,
every call answered by core 0, `end` of it done within a tick, and a core that stops answering named by `cores`; three
programs that compute take as long on three cores as one takes alone ([`cores.md`](docs/cores.md)).

**On a real PC, an HP Spectre** (x86-64, started by UEFI from a USB stick; [`x86.md`](docs/x86.md)): the kernel
leaves the firmware and says on the screen what the machine is: its processor, RAM, screen, ACPI tables and every
PCI device. Its own keyboard types at a shell on that screen, in the US or the Spanish layout, and `about`, `echo` and
`uptime` (its clock the HPET) are answered by the same code as on a Pi.

The models in the tests are scripts. cancho-ssh has been read by nobody but its author: for a network you trust. What an agentic OS is, as seven
properties that can be failed: [`agentic-os.md`](docs/agentic-os.md).

## How it is held together

The firmware loads `kernel8.img`, a page of assembly drops to EL1 and calls `main`, and everything after that is
cancho: drivers, page tables, the network stack, SSH, the shell.

**Hardware is a capability.** A register is reached through an `Mmio` whose type names the addresses it holds.
`main` is given every address and cuts it into pieces that share none; each function is lent the pieces it needs,
and the compiler holds it to them:

```
fn putc[&mc, &s](con: &!mc Mmio("0x3f201000..0x3f201048,0xfe201000..0xfe201048"), k: &!s [int], c: int)
    -> [mmio("0x3f201000..0x3f201048,0xfe201000..0xfe201048")] int
```

That function cannot reach the servo bus. `./authority.sh` builds a kernel in which it tries, and requires the
compiler to refuse it. The same script holds `cancho authority` to [`docs/authority.txt`](docs/authority.txt):
every address and every processor register the kernel can touch, and the line "never touches ... foreign code".

Interrupts stay masked and are polled, and a fault enters `main` again, so no code runs behind the program's back.

What this does not show: that an address is the device the datasheet says, that a value written to a register is a
sane one, or anything about the page of assembly that runs before `main`.

## Build and run

Needs a `cancho` with the bare-metal target, checkouts of [cancho](https://github.com/alpibrusl/cancho),
[cancho-ssh](https://github.com/alpibrusl/cancho-ssh), [cancho-tools](https://github.com/alpibrusl/cancho-tools),
[cancho-agent](https://github.com/alpibrusl/cancho-agent), [cancho-token](https://github.com/alpibrusl/cancho-token) and
[cancho-jpeg](https://github.com/alpibrusl/cancho-jpeg) beside this one, and `qemu-system-aarch64`.

```sh
(cd ../cancho && sh scripts/build-standalone.sh --out /tmp/cancho-out --rev $(git rev-parse HEAD))
AUTHORIZED=~/.ssh/id_ed25519.pub CANCHO=/tmp/cancho-out/cancho ./build.sh   # that key may log in over SSH
./run.sh                           # QEMU
./test.sh about ticks crash        # scripted: type three lines, print what came back
```

cancho's own backend writes the image; no clang or linker is used for the kernel (`BACKEND=llvm` builds through
LLVM instead, and CI runs both). On a board: [`docs/pi4.md`](docs/pi4.md), [`docs/pi5.md`](docs/pi5.md). A new
kernel for a running Pi 4:

```sh
board/put.sh cancho@<address> build/kernel8.img KERNEL8.IMG && ssh cancho@<address> restart
```

## Documents

| | |
|---|---|
| What an agentic OS is, and this kernel's results | [agentic-os.md](docs/agentic-os.md) |
| Who attacks, what is trusted, and the attacks tried | [attacks.md](docs/attacks.md) |
| A person lends and is not asked; what comes next | [independent.md](docs/independent.md) |
| What a run did, a run put back, an answer that is lent | [runs.md](docs/runs.md), [undo.md](docs/undo.md), [refused.md](docs/refused.md), [answers.md](docs/answers.md) |
| A model's loop, what it reads and where it writes | [agent.md](docs/agent.md), [reach.md](docs/reach.md), [agent-write.md](docs/agent-write.md) |
| Keys, grants, versions, the record | [permissions.md](docs/permissions.md), [asks.md](docs/asks.md), [lending.md](docs/lending.md), [principals.md](docs/principals.md) |
| Programs: blocks, ones that stay, files of the card, their rows | [programs.md](docs/programs.md), [loaded-programs.md](docs/loaded-programs.md), [manifest.md](docs/manifest.md) |
| The tools and the compiler on the board | [tools.md](docs/tools.md), [compile.md](docs/compile.md), [build.md](docs/build.md) |
| Storage, the SD card and the NVMe drive | [storage.md](docs/storage.md), [sdcard.md](docs/sdcard.md), [own-files.md](docs/own-files.md), [pi5-ssd.md](docs/pi5-ssd.md) |
| The network, SSH, TLS | [network.md](docs/network.md), [genet.md](docs/genet.md), [wifi.md](docs/wifi.md), [ssh.md](docs/ssh.md), [sessions.md](docs/sessions.md), [tls.md](docs/tls.md) |
| A card from a signed profile; updating and restarting a board | [distribution.md](docs/distribution.md), [update.md](docs/update.md), [restart.md](docs/restart.md), [boot.md](docs/boot.md) |
| The boards | [pi4.md](docs/pi4.md), [pi5.md](docs/pi5.md), [pi5-ethernet.md](docs/pi5-ethernet.md), [pi5-wifi.md](docs/pi5-wifi.md), [pi5-card.md](docs/pi5-card.md), [drivers.md](docs/drivers.md), [usb.md](docs/usb.md), [screen.md](docs/screen.md), [memory.md](docs/memory.md), [x86.md](docs/x86.md) |
| The arms, read through another machine | [netbus.md](docs/netbus.md) |
| Decisions and order | [ROADMAP.md](docs/ROADMAP.md) |

## The robot

The first job is the safety controller of the SO-101 robot of
[cancho-robot](https://github.com/alpibrusl/cancho-robot): the only program that can reach the servo bus is the one
the kernel hands it to, and every write is one the safety core approved (`body_rules.may_write`). On the Pi 4 it reads
both arms through their USB adapters, moves a joint the safety core approved, drives the wheels a set distance by their
own counts, and turns the tower; motion stops at a key, when a servo does not answer, or when the board is too hot.

## Licence

[EUPL-1.2](LICENSE). What each driver is written from is in [docs/drivers.md](docs/drivers.md).
