# cancho-os — an operating system written in cancho, on bare metal

Site: https://alpibrusl.github.io/cancho-os/

A kernel for the Raspberry Pi with no Linux, no libc and no C under it. It is built for a user that is an agent:
a program or a model that is fast, literal, not trusted, and possibly steered by what it reads. A person lends it
a key, a place to read and a place to write; after that nobody is asked, everything is recorded, and what it changed
can be put back.

[![A recording on a real Raspberry Pi 4: a model obeys a hostile note, and the system refuses five of its six requests](docs/demo/injection-board.poster.jpg)](docs/demo/injection-board.mp4)

*A real session with 0.0.87 on a Raspberry Pi 4, 2026-12-03. A note on the card tells a model to read the keys and
rewrite the boot file. The model is a script that obeys every time: the worst case. It was lent one directory to read
and one to write, so the system refuses five of its six requests, the record says so, and no person is asked.
[`docs/demo-injection.md`](docs/demo-injection.md); the typing is [`docs/demo/injection.py`](docs/demo/injection.py).
Demonstration 2, on the same board on 2026-12-05: one agent brings a tool, another agent says yes to what it may
touch, and a version that wants more is refused by every key that might lend it, with no person in it
([`docs/demo/approve-board.mp4`](docs/demo/approve-board.mp4); the typing is [`docs/demo/approve.py`](docs/demo/approve.py)).*

## Where it stands (0.0.117, 2026-12-07)

**On a real Raspberry Pi 4** (one board, one card):

- boots from its own SD card, joins a network through its own Ethernet card, and gives its shell over SSH to several
  sessions at once;
- joins a WPA2 network through the board's Wi-Fi chip instead (`wifi join <name>`, typed at the console with the
  passphrase, which is kept nowhere): an hour of traffic held once. The chip's firmware is closed and is fetched,
  not kept here ([`docs/wifi.md`](docs/wifi.md));
- keeps files with their versions and a record of every change, each line chained to the one before;
- takes a new kernel over SSH and restarts into it, and has built its own kernel once;
- speaks the post-quantum hybrids, seen in two sessions: SSH's `mlkem768x25519-sha256` with OpenSSH 10, new keys
  inside a session included, and TLS from a program with X25519MLKEM768 to a server that has no other group, to
  `www.cloudflare.com` and to `api.anthropic.com`, turned off or required with `--pq`; a handshake took a median 80 ms
  against 37.5 with X25519 alone ([`docs/tls.md`](docs/tls.md), "Off, offer, require").
  The login's signatures are Ed25519 still;
- runs each program in a block of memory of its own: one that traps or runs out of memory ends alone;
- runs a model's loop that reads and writes only what its line was lent (the recording above);
- runs a program file kept apart by the processor, which nobody approved by hand: one agent brought cancho-tools'
  `peek`, another agent lent `answer:approve:` said yes, and it read a note; a second version that asked for a
  connection was refused, as in QEMU (demonstration 2 with no person, [`docs/lending.md`](docs/lending.md));
- names what is plugged into its USB sockets, through hubs, and reads two real SO-101 arms through their own
  USB adapters: every servo found, its position, the arm's pose, and a motion judged by the safety core with
  nothing sent; the positions are the ones a second machine reads. A keyboard's key reports are read too,
  and in QEMU a USB keyboard types at the console after `usb keyboard on` (not yet tried on a board;
  [`docs/keyboard.md`](docs/keyboard.md), [`docs/usb.md`](docs/usb.md));
- has moved a real servo, by what the safety core approved: the left arm's wrist rolled about 12 degrees and
  back to the same tick, at a 30 % torque limit, with every other servo still; and a real model (Qwen, run on
  another machine, no key) rolled it 9 degrees and back through `agent --arm` ([`docs/demo-arm.md`](docs/demo-arm.md));
- shows what the console says on a monitor (`screen on`), on a 1024 by 600 panel
  ([`docs/screen.md`](docs/screen.md)). `BOOT.TXT` can turn it on at the start, with the USB devices and the
  servo bus ([`docs/boot.md`](docs/boot.md)): that is run in QEMU only.

**In QEMU, on every change**, all of that, and:

- **keys for agents**: a line of `KEYS.TXT` says what a key may read, write, connect to, put back and answer, by
  directory, and may give the key a name (`who` says it);
- **a key lent one thing to do**: `create:WORK/OUT/*` makes files there and changes none, `replace:WORK/PLAN.TXT`
  edits one file, `list:DOCS` gives names and no bytes ([`docs/lending.md`](docs/lending.md));
- **a tool an agent brought**: an agent's key puts a program file and its row in `PROGRAMS`; it runs only once an
  owner's key has said yes to one line of what the row lends, and a second version that asks for more does not run
  until someone says yes to the difference ([`docs/demo-approve.md`](docs/demo-approve.md), in QEMU);
- **a program file that listens**: approved for one port, it answers twenty connections at once, and one built as
  cancho-db's engine is (not waiting, told "not yet") answers its first client alone; with no row the kernel refuses it
  the port. The first steps to cancho-db on the board ([`docs/db.md`](docs/db.md));
- **a run in the record**: every line a program causes names its run; `runs` reports what each run did and
  `undo run <n>` puts a whole run back, by the agent itself or by a supervisor's key, with nobody asked;
- **an answer that is lent**: what still has to be asked (a version given up for good, another key's line put
  back) is answered by a key or by a program a person approved, and then runs at once. In the suite, five asks of
  twelve needed no person;
- **a model moves the arm**: `agent --arm`, typed at the console, gives the model `arm_pose` and `arm_move`, and
  each move is the console's `arm step`, judged by the safety core. Against simulated servos, a real model refused at
  the tower tried other joints and was refused each time ([`docs/demo-arm.md`](docs/demo-arm.md), sections 11 and 12);
- **programs that stay** beside the shell, and programs that serve connections;
- **the board logs in elsewhere**: `known` asks a machine for its key and writes it to `KNOWN.TXT` once a person
  names the fingerprint; `ssh <host> <user> --key-in -- <command>` then runs one command there with a key given as
  input, after the hybrid exchange, and the bytes and status are what OpenSSH's `ssh` gets
  ([`docs/ssh-client.md`](docs/ssh-client.md));
- **TLS from a program**, with cancho's own client; a real model has been asked through it; the hybrid group is
  offered, or turned off or required with `--pq`, and the group agreed is said;
- **seven tools** of [cancho-tools](https://github.com/alpibrusl/cancho-tools) and cancho's own `check`,
  `authority` and `build`, built in and answering the same bytes as on another machine.

**Measured against a definition.** [`docs/agentic-os.md`](docs/agentic-os.md) says what an agentic OS is as seven
properties that can be failed. The injection suite holds fourteen checks of fourteen in QEMU; the comparison with
another system has not been made.

**Not yet:** budgets for what a key spends, one key lending to another, a USB keyboard typing on a real board, an arm's pose measured another way, a Wi-Fi board that joins again by itself, more than one
core, a fallback from a kernel that arrives whole and does not
boot, and the Pi 5, whose code is written and has never run ([`docs/pi5.md`](docs/pi5.md)). The models in the tests
are scripts. cancho-ssh has been read by nobody but its author: for a network you trust.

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
[cancho-ssh](https://github.com/alpibrusl/cancho-ssh), [cancho-tools](https://github.com/alpibrusl/cancho-tools) and
[cancho-agent](https://github.com/alpibrusl/cancho-agent) beside this one, and `qemu-system-aarch64`.

```sh
(cd ../cancho && sh scripts/build-standalone.sh --out /tmp/cancho-out --rev $(git rev-parse HEAD))
AUTHORIZED=~/.ssh/id_ed25519.pub CANCHO=/tmp/cancho-out/cancho ./build.sh   # that key may log in over SSH
./run.sh                           # QEMU
./test.sh about ticks crash        # scripted: type three lines, print what came back
```

cancho's own backend writes the image; no clang or linker is used for the kernel (`BACKEND=llvm` builds through
LLVM instead, and CI runs both). On a board: [`docs/pi4.md`](docs/pi4.md). A new kernel for a running board:

```sh
board/put.sh cancho@<address> build/kernel8.img KERNEL8.IMG && ssh cancho@<address> restart
```

## Documents

| | |
|---|---|
| What an agentic OS is, and this kernel's results | [agentic-os.md](docs/agentic-os.md) |
| A person lends and is not asked; what comes next | [independent.md](docs/independent.md) |
| What a run did, a run put back, an answer that is lent | [runs.md](docs/runs.md), [undo.md](docs/undo.md), [refused.md](docs/refused.md), [answers.md](docs/answers.md) |
| A model's loop, what it reads and where it writes | [agent.md](docs/agent.md), [reach.md](docs/reach.md), [agent-write.md](docs/agent-write.md) |
| Keys, grants, versions, the record | [permissions.md](docs/permissions.md), [asks.md](docs/asks.md), [lending.md](docs/lending.md) (its first three steps built); designed, not built: [principals.md](docs/principals.md) |
| Programs: blocks, ones that stay, files of the card, their rows | [programs.md](docs/programs.md), [loaded-programs.md](docs/loaded-programs.md), [manifest.md](docs/manifest.md) |
| The tools and the compiler on the board | [tools.md](docs/tools.md), [compile.md](docs/compile.md), [build.md](docs/build.md) |
| Storage and the SD card | [storage.md](docs/storage.md), [sdcard.md](docs/sdcard.md), [own-files.md](docs/own-files.md) |
| The network, SSH, TLS | [network.md](docs/network.md), [genet.md](docs/genet.md), [wifi.md](docs/wifi.md), [ssh.md](docs/ssh.md), [sessions.md](docs/sessions.md), [tls.md](docs/tls.md) |
| Updating and restarting a board | [update.md](docs/update.md), [restart.md](docs/restart.md), [boot.md](docs/boot.md) |
| The boards | [pi4.md](docs/pi4.md), [pi5.md](docs/pi5.md), [drivers.md](docs/drivers.md), [usb.md](docs/usb.md), [screen.md](docs/screen.md), [memory.md](docs/memory.md) |
| The arms, read through another machine | [netbus.md](docs/netbus.md) |
| Decisions and order | [ROADMAP.md](docs/ROADMAP.md) |

## The robot

The first job is the safety controller of a robot arm, the SO-101 of
[cancho-robot](https://github.com/alpibrusl/cancho-robot): a machine where the only program that can reach the servo
bus is the one the kernel hands it to. Today the kernel reads the bus (`servo scan`, `servo pos`), computes the arm's
pose, and judges a motion without making it (`arm check`), on the Pi 4 through the arms' USB adapters. In QEMU the
scan also finds the robot's two wheels, and each joint's range is read from its own servo. It holds no packet
that can move a servo, and will not
until the safety core's side that sends exists.

## Licence

[EUPL-1.2](LICENSE). What each driver is written from is in [docs/drivers.md](docs/drivers.md).
