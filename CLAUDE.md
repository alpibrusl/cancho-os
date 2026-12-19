# cancho-os — context for agents

Goal: an OS written in cancho (https://github.com/alpibrusl/cancho), no Linux underneath.
Read README.md (build, layout) and docs/ROADMAP.md (decisions, tracks, milestones) first.

Rules of the road
- Everything is cancho (`src/`), drivers included. `board/boot.S` holds only boot, the exception
  stub and the start of a kernel loaded over the serial line (docs/load.md; it is reached by a fault, not
  called), and exports nothing to cancho: never add logic or a callable symbol there. The kernel has no
  `extern fn` and no `Ffi`; `cancho authority` must keep saying it never touches foreign code. There is no C in this repository: do not add any.
- Hardware is a capability. A register is reached through an `Mmio` whose bound is exactly the
  registers the driver uses (cancho docs/mmio.md, edition 13); `main` cuts the eight and is the only
  place a bound is chosen. A new register means widening one bound there and in the signatures that
  carry it, and `./authority.sh` then fails until docs/authority.txt is updated: read that diff in review.
  Never lend a function a capability it does not need. System registers go through `Cpu`
  (cancho docs/cpu.md, edition 14): `cpu_read(cpu, "name")`, and the row lists each name.
- Interrupts stay masked and are polled after `wfi`; a fault re-enters `main`, which reports it.
  So no code runs behind cancho's back and there is no shared mutable state (docs/issues/04).
- Every milestone must boot in QEMU in CI (.github/workflows/qemu.yml) with a scripted shell check.
- The compiler must have `--target aarch64-none-elf` (cancho docs/freestanding.md). In the cancho repo:
  `sh scripts/build-standalone.sh --out /tmp/cancho-out --rev $(git rev-parse HEAD)`, then
  `CANCHO=/tmp/cancho-out/cancho ./build.sh`. The seed alone (`seed-build.sh`) is too old until a reseed.
- `./build.sh` uses cancho's own backend by default since 2026-11-30 (no clang or linker for the kernel; the owner's
  decision after it ran the real Pi 4); `BACKEND=llvm` builds through LLVM. CI builds and runs both: a change must pass both.
- QEMU 8.x has only raspi3b; raspi4b needs QEMU ≥ 9. One kernel8.img serves both: the kernel reads
  MIDR_EL1 (`detect` in kernel.cho). A new board is a new branch there, from its datasheet.
- Direction and the robot steps are in docs/ROADMAP.md ("Direction"). `src/feetech.cho`, `calibration.cho`,
  `kinematics.cho`, `so101.cho`, `safety.cho` and `policy.cho` (the trained network, used only by `programs/reach.cho`) are vendored from cancho-robot: change them there. Since 0.0.107 the kernel can write to a servo
  (the owner's decision, 2026-12-05; docs/demo-arm.md): `feetech_write.cho` has one importer, `src/arm.cho`, and there one
  caller, `write_one`, which refuses anything `body_rules.may_write` does not list. The arm's goals are only those
  `safety.approve` wrote; the wheels (9, 10), the tower (7, 8) and the gripper (6) are written only by `src/body.cho`'s console
  commands (docs/wheels-tower.md, the owner's D1, 2026-12-07; docs/gripper.md, G1, 2026-12-12). Keep it so: no second function that builds a packet that writes, no
  write outside that list, and CI's `tests/buswrites.py` is the judge of the wire.
- `SERVOS=1 ./test.sh 'servo scan'` attaches `sim/servos.cho` (built for the host by build.sh).
- The network (docs/network.md): `src/inet.cho` is pure and must stay so (no capability, no trap on any
  bytes); its packets are checked against vectors a second implementation built, never against itself.
  `NET=1 ./test.sh 'net up' net` attaches `sim/netpeer.cho`; `sudo ./ping.sh` is Linux-only (CI).
  TCP's state is the caller's (two slices the shell allocates) and its clock an argument: keep it so.
  A new vector comes from the second implementation, never from `inet`'s own output (tests/tcp_test.cho).
  A change to TCP is tried against a real stack before it is believed: `MACHINE=virt TCPFILE=... ./test.sh`
  (QEMU's own TCP) here, `sudo ./ping.sh` (Linux's) in CI. Twice every test passed and a real stack
  showed the code wrong (docs/network.md, section 7): never take back window that was offered.
- The Pi 4's Ethernet (docs/genet.md) runs only on the real board: QEMU's raspi4b has no GENET and `net eth`
  faults there, so no test may type it. Change it only with the board on the serial link, and send builds
  with `board/send.py` (docs/load.md). `dma` is mapped as device memory on purpose: a card writes it.
  The network's only way in is SSH: the open shell on port 23 was removed (docs/update.md) and stays out.
- Storage (docs/storage.md): `src/fat.cho` is pure like `inet` (given a sector, says what it means; no trap
  on any bytes) and its tests use sectors of volumes other tools made, read by a second implementation.
  Three layers, each importing only the ones before it: `src/disk.cho` (the driver, the table, directories,
  the writer), `src/ledger.cho` (LOG.TXT on the disk), `src/files.cho` (the commands, the kernel's own files, `put`). A change is tried against real images before it is
  believed: `MACHINE=virt DISK=img ./test.sh ... 'sum NAME'` and the checksum from another tool.
  Writing follows docs/permissions.md: the directory sector that names new data is written LAST, nothing
  that is on the disk is changed in place, and a write is believed only when another system's checker
  (`fsck.fat -n`, macOS `fsck_msdos -n`) finds nothing wrong and another system reads the bytes back.
  A write over a file or a `remove` gives what was there a name in `OLD` first and changes the file's own
  entry last; only `purge`, at the console, frees a version. Directories are walked with their own table
  buffer (`wt`), never the writer's `tab`, whose cached sector `w[5]` tracks.
- The record (docs/permissions.md, slice 3): `src/record.cho` is pure and makes and checks LOG.TXT's lines;
  its vectors come from Python's `hashlib`, and `tests/checklog.py` is the judge of a real file. Every
  command that changes the disk calls `record_add` after its data is on the disk and before the one
  sector that makes the change take effect, and stops if the line could not be added. The line format is
  what other tools read: do not change a field without changing `checklog.py` and the doc. `OLD`, `LOG.TXT`,
  `HOSTKEY.BIN`, `APPROVED.TXT`, `KNOWN.TXT`, `LENT.TXT` and `UNLENT.TXT` are names the shell does not change
  (`kept_name` in files.cho); each of the last four has one writer.
- Keys lent by a token (docs/lending.md, section 14): cancho-token's reader (`TOKEN=` for build.sh, `TOKEN_REF` in
  CI) and `src/lent.cho`, pure, decide what a token lends; `src/lendcmd.cho` is `lend` and the only writer of
  `LENT.TXT` and `UNLENT.TXT`. The board reads kinds 16 to 63 only. A token never grants more than the line it
  starts from: change `lent.grants` with `tests/lent_gen.py`'s cases and `lend.sh` beside it. A lent key's
  record lines end with `token:<16 hex>` before the chain (`base.lent_at()`); `tests/checklent.py` judges them.
- The SD card (docs/sdcard.md): `src/sdcard.cho` is standard SDHCI with 32-bit register access only, every
  wait a bounded count, and it is started the first time a disk is wanted, never at boot. QEMU's raspi4b has
  its card on the other controller: `-device sd-card,drive=...,bus=main-system-bus/generic-sdhci/sd-bus`
  puts one on `emmc2`. `SD=image ./test.sh` is the Pi 3 in QEMU, which CI runs. The real card is the one
  the board boots from: a wrong write there can stop it booting, so change the write path only after
  QEMU and a checker have passed it, and never write `KERNEL8.IMG` or the firmware's files in a test.
  Reads go through four windows of 16 sectors in `k` (`disk.cached`, one CMD18 each: docs/sdcard.md, "Speed"); a
  write updates a window that holds its sector (`disk.written`): any new way of writing the card must go through `disk.write`.
- The distance sensor (docs/range.md): `src/iic.cho` is the Pi 4's I2C on header pins 3 and 5 (BSC1), with a capability of
  its own, `ic` (the function word of GPIO 0 to 9 and the controller): never reach those pins through `pulse`, which holds the
  pin that asks for the arm's supply. `src/tof.cho` is pure and holds the maker's numbers for a VL53L4CD; `tests/tof_gen.py` is
  their second writing, and a new number comes from the maker's driver through it. `range` (`src/range.cho`) keeps nothing
  between two lines. `./range.sh` is the judge (twelve checks, counted in CI's `hybrids` job, whose QEMU has a Pi 4), against a
  memory chip: it has run on no real sensor and no real board, so say exactly that until it has.
- The NVMe drive (docs/pi5-ssd.md, 3.2): `src/nvme.cho` reads and never writes (the owner's decision 1: the bench Pi 5's
  SSD is its Linux). It runs on virt only so far (`NVME=image MACHINE=virt ./test.sh ssd`); its queues and its own words
  are `__nvme`, 64 KB of device memory (`nq`), never `k`. A write command is a decision, not a convenience.
- Who may do what (docs/permissions.md): a session's role is k[4179] (2 an owner's key, 1 a reader's); a
  new shell command must be put on the reader's list in `reading` (kernel.cho) only if it changes nothing
  and reaches nowhere. `HOSTKEY.BIN` and `ISSUER.BIN` (the board's CA, `issuer`: docs/ssh-certificates.md 7.1) are never shown, copied or changed by the shell (`secret` in files.cho).
  `./keys.sh` is the test, with OpenSSH and three keys.
- Several SSH sessions (docs/sessions.md): one session in hand (the places the kernel has always read), up to
  `sshd.most()` parked in the last `sshd.store_room()` words of `k`. A NEW word of `k` that belongs to a session goes in
  `sshd.word`'s list, or it is lost when hands change. Hands change only in `sshd.step`, only when `parkable` (no queue,
  no `put`, no program input: one staging memory). k[26] and an entry's word 7 hold `sshd.tag` (place, generation);
  `run.go_on` enters a line's program only when `sshd.holds` its session. `tests/sessions.py` is the judge.
- SSH (docs/ssh.md) is cancho-ssh, pinned by `SSH_REF` in the workflow and taken from `../cancho-ssh` (or
  `SSH=`) by build.sh: change it there, never copy it here. `src/sshd.cho` is the loop and must keep its two
  rules (read the connection only when nothing else moved; keep what `feed` and `tcp_write` did not take).
  Its first key exchange is `mlkem768x25519-sha256` since 0.0.104 (docs/ssh.md, "The hybrid key exchange"); `tests/hybrid.py`
  is the judge, with asyncssh, because OpenSSH on the main job's runner has no hybrid: a change to the exchange is tried with it.
  The `hybrids` job (Ubuntu 26.04, the main job's native kernel) is the other judge: `tests/openssh_pq.py` with OpenSSH 10
  (its default exchange, and new keys inside a session) and `PQ_SERVERS=1 ./tls.sh` with OpenSSL 3.5's s_server.
  `./audit.sh` (docs/ssh-audit.md, seven checks counted in CI) is ssh-audit against the server and the client: no `[fail]`, no
  `[warn]` but the two curve25519 exchanges the owner kept, and each side exactly its `tests/audit/` policy: a change to
  an algorithm list in cancho-ssh changes the policy in the PR that moves `SSH_REF`.
  A real person's public key goes into an image, never into the repository: `AUTHORIZED=` writes
  `build/authorized.cho`, and `build/` is ignored. SSH must refuse to start without a generator.
- The firmware's mailbox (`fw`, docs/genet.md) can set things as well as answer: the kernel asks four tags
  (three about the board, one clock's rate for the SD card) and sets nothing. A new tag is a decision, not a convenience. Never write a real board's serial number or
  full card address into a doc, a test or a commit.
- The README and the site (`docs/index.html`) are short and say what is true now: when something lands, rewrite
  the lines it makes stale, do not add a section. Detail lives in `docs/`. They name one version, the kernel's banner in
  `src/kernel.cho`, and no other (`scripts/site-version.sh`, CI job `site`): raising the version means reading
  "Where it stands" and "What it does today" again. A recording says its date, not its version.
- A real Pi 4 has booted it (docs/pi4.md): one board, one session. Say exactly that, and
  keep "measured in QEMU" on everything that was not seen on the board.
- The Pi 5 (docs/pi5.md) is the one board whose code no test runs: QEMU has none. Do not describe it as
  working, and do not add a Pi 5 driver (RP1, the RNG200, USB) before the console has been seen on a real board.
- Files, none near 2,000 lines (network.cho, at 1,560, is the one to watch): `src/kernel.cho` (boot, memory, shell, servo and arm; 1,650), `src/base.cho`
  (console output, clock, bus bytes), `src/network.cho` (links, generator, session, network commands). A
  new network command goes in `network.net_command`, never in the shell's loop.
- The kernel's address, mask, gateway and name server are k[4154..4157] (docs/addresses.md); nothing may
  assume 10.0.0.2. DHCP and DNS answers are parsed by `inet` and must have a no-trap test like the others.
- The hosts the board's client trusts (docs/ssh-client.md, 4.2 and 6.1): `KNOWN.TXT` is written by `known` alone
  (`src/knownhost.cho`), in two steps, the second naming the fingerprint offered then. Its asking is a key exchange and
  nothing more (cancho-ssh's client told no at `want_host_key`): never let it reach a login. `./sshout.sh` is the judge
  (27 checks, counted in CI), with asyncssh's servers, whose logs must show no USERAUTH_REQUEST.
  Program 10, `ssh <host>[:<port>] <user> [--key-in] [--] <command>` (`src/sshprog.cho`, docs/ssh-client.md 6.2), logs in
  with a key that is the input's first line (never a word, never a file), or without `--key-in` by the run's certificate
  (`/dev/ssh`, handle kind 13, `src/signer.cho`, docs/ssh-certificates.md 7.2: the run's seed stays in `h`, the kernel signs
  only a request its five rules allow, `issue`/`ssh-sign` lines; an agent's `--key-in` is refused, `ssh.key-in`; 7.3: the rules are
  `src/signjudge.cho`, pure, with `tests/signer_test.cho`'s hostile requests, and a new rule goes there; the certificate names the line's
  user alone, under an agent's key only one its grant lends, whose `:<command>` is forced; every refusal of `/dev/ssh` is in the record), to a host `KNOWN.TXT` lists: `knownhost.prepare`
  refuses `--known` and `@` words, puts the listed keys in the splice area and an `@` after the host, so the trusted keys
  come from the file alone. An agent's key only with `ssh:<user>@<host>:<port>` (kind 14, `keys.ssh_allows`, docs/ssh-client.md 6.3),
  judged twice: `prepare` before the line runs, `ksys.may_connect` for program 10 (a `net:` grant lets no login, an `ssh:`
  no other connection); a host `KNOWN.TXT` lists no key and no CA for is refused there, `ssh.host-unknown`. Each refusal of
  `prepare` is an `ssh-refused` line, each run's end an `ssh` line with its status. `./sshrun.sh` is the judge (44 checks,
  counted in CI): bytes and status as OpenSSH's `ssh` gets them, the seed on neither the card, a frame nor the console (typed there, it is not shown: `ksys.secret_input`).
- Hosts a CA vouches for (docs/ssh-certificates.md 7.4, slice d): `@cert-authority` and `@revoked` lines of `KNOWN.TXT` are
  read by `known.cas_for`/`revoked_for` (OpenSSH's patterns) and given as `--ca`/`--revoked` words by `prepare` (a revoked CA
  is left out). Whether a host key, with its certificate, is trusted is `src/hostjudge.cho`, pure, and it is asked twice: by
  program 10 at `want_host_key`, and by the signer before it signs (a request to `/dev/ssh` carries the server's certificate
  after its first 128 bytes); never trust a host in one place only. `known --ca`, `known --no --ca` and `known --revoke` are
  `src/knownca.cho` (two steps, as `known`; the shell writes no `!` and only `@revoked *`), over `src/knownask.cho`.
  `./hostcerts.sh` is the judge (32 checks, counted in CI), with asyncssh's and OpenSSH's servers and OpenSSH's `ssh`.
- A picture's pixels (docs/pixels.md): `src/campix.cho` over cancho-jpeg's decoder, pure, taken by build.sh from `../cancho-jpeg`
  (or `JPEG=`) and pinned by `JPEG_REF` in both workflows: change it there, never copy it here. `pixels <path>` and
  `usb cam <place> pixels` say numbers (size, CRC-32, means, time; a colour's place) and never a byte of a picture or a pixel: keep that. Its
  memory is boxed for the line and given back, every size judged before it is asked for (`pixel_room`). `./pixels.sh` is the
  judge (eighteen checks, counted in CI), with Pillow; its pictures are made from numbers, never a camera's. With ` spot` and a
  colour's bounds after either command it says where the colour is, one line as cancho-robot's `spot` tool does: `src/spot.cho` is
  vendored from cancho-robot (change it there), `campix.yuv` is JFIF's arithmetic in whole numbers and `tests/pixels.py` has the same.
- `tcp_connect` is a name of cancho's prelude, and `where` a keyword: `inet` says `tcp_dial`.
  A command that waits on the network (`http`) sets k[39] so `session` leaves the shell's connection alone.
- Randomness (docs/random.md): `rng_word` reads the generator, the pool at k[4136..] is what other code takes
  from. QEMU's raspi4b has no RNG200 and reading 0xfe104000 there faults: do not add the Pi 4 driver without
  a real board to try it on. Never print or reuse a word taken from the pool.
- The servo bus through another machine (docs/netbus.md): `servo via` sets k[4262] (address) and k[4263] (port);
  `transact` then calls `network.bus_exchange`. `board/busbridge.py` must keep passing on ONLY packets that read
  (instructions 1, 2, 0x82): it is the one thing between a network and the arm's motors. Never add a write there.
- The heap (cancho docs/freestanding.md, section 8): the compiler's bare runtime has `malloc` and `free` over the
  memory the regions use, so `std.buffer`, `std.vec`, `std.json` build here. `heap` in the shell tries it. The kernel
  holds the `Heap` capability and lends it only to what needs it: keep regions for anything with a known size, and
  never use the heap in a path that must not fail (no memory left is a trap, not an answer).
- Paths (docs/storage.md, "Directories"): `files.folder` walks a path and refuses a part that begins with a dot
  (`..` would reach the kernel's own names); the kernel's names are checked for names of the TOP directory only,
  and nothing is written under `OLD` (`under_old`). A new command that takes a name must go through `paths`.
- Long names (docs/storage.md, "Long names"): `disk.place` decides short or long and leaves the short form in the
  `name` buffer and the number of pieces in o[9]; `disk.named_at` writes the pieces and the entry into ONE sector.
  A sector passed over while looking for a row must get `fat.close_end`, or the directory ends before the new
  name (macOS's checker found that). A name is taken away with `disk.unname`, pieces first.
- A lent system (cancho docs/bare-system.md): `hosted` in kernel.cho is the ONE `system ksys(con, vio, dma, stage, k, line, h) in { }`
  block of the image (the compiler takes one, and no `return` inside it); `which` picks the program, and the programs are cancho-tools' and `tell`
  (`src/programs.cho`, which imports nothing of the kernel; the kernel's own check of a lent system). `src/ksys.cho` answers a
  hosted program's streams, arguments and files; its functions' first parameters are what is lent, in that order. Its files are
  the disk's: read through `disk`, and changed only as the paragraph on a program's writes below says (a draft, then
  `files.store_as`; `files.rename`). `HOSTKEY.BIN` is refused there too (`files.secret`).
  A listing (`list`, `next`) keeps only how many names it has given and walks the directory again each time; names that begin
  with a dot are not given, as `named` opens none. `stat` answers one thing a call (kind, length, time): `fat.changed` reads
  FAT's date and time as UTC, and its vectors are Python's `calendar.timegm`.
  A trap in a hosted program is a trap of the kernel: one that takes a path from a person refuses `..` itself (the tools do),
  because the language traps on it. The kernel's rows carry `io_write`, `args`, `fs_read("")`, `dir_read`, `file_read` up to
  `main` until the compiler discharges them, and `docs/authority.txt` shows that.
- The block that lends the system discharges what its module answers (cancho docs/bare-system.md, section 12): do
  NOT put a hosted label (`io_write`, `args`, `fs_read("")`, `dir_write`, ...) in the row of `hosted`, `shell` or
  `kernel`; the compiler refuses it. `authority.sh` asks for `--target aarch64-none-elf`, and `docs/authority.txt`
  says the kernel never touches the console, the filesystem or the command line: a tool does, through `ksys`.
- What a tool is comes from the compiler, not from the kernel (docs/tools.md): `build.sh` has the list of names and
  writes `build/tools/rows.cho` from `cancho authority` of each (name, whether it writes, whether it reads input, and
  the one `run` whose row is theirs together). `program`, `changes`, `takes_input` and `help` in kernel.cho read that
  table: do not add a tool's name, or a list of which tools write, to kernel.cho. A tool is added in build.sh's list.
- The tools (docs/tools.md): cancho-tools' `hash`, `peek`, `seek`, `list`, `write`, `replace` and `move` are built in as they are, from `../cancho-tools`
  (or `TOOLS=`), pinned by `TOOLS_REF` in the workflow: change a tool there, never here. build.sh turns each into a module in
  `build/tools/` (text only: a `module` line, `run` made public, `main` left out); `program` in kernel.cho says which word runs
  which. A new one is believed when its answers are the same bytes as the same tool's on another machine (the CI steps do
  that). authority.sh needs build.sh to have run.
- A program that is not part of the image (docs/loaded-programs.md, sections 9 to 11): a line whose first word is `NAME.ELF`
  is program `run.of_the_card()`, and `run.inside` calls `loaded.turn` for it instead of lending the kernel as a system. The
  file is an ELF made by `cancho build --program` and `board/program.ld`, at 0x4000000000 (never an address the kernel has
  anything at). `src/user.cho` is pure and must stay so: it judges the file, answers `span` (EVERY pointer a program gives
  goes through it; a call's bytes are copied, never used in place), and computes the tables' entries. A turn ends at the
  timer's tick (the four "from a program" entries of `board/boot.S` lead to the compiler's `cancho_el0_left`; the kernel's
  own interrupts stay masked), at a call that must wait, at its end, or at a fault, and the state goes in the block's
  first word as a built-in program's does. The shared second-level table is a page of the staging memory
  (`loaded.shared`: 0x7f0000 into it; keep the input and the kept line clear of it). `./loaded.sh` with `tests/loaded/` is
  the judge (thirty-six checks, counted in CI), and `tests/loaded/make.py` makes the files that misbehave.
  Every call (section 12) is answered by the function of `ksys` a built-in program is answered by, never by code of its own:
  a NEW operation goes in `loaded.turn` with its pointer's register in `pr`, its bytes copied in or out, and FUZZ.ELF run
  again (`FUZZ_SEED=n` for others). Arithmetic on a number a program gave can stop the kernel (cancho checks it): judge
  the number first. A program file is lent what its row says (`NAME.ROW`, docs/manifest.md) and only once
  a person approved the file and the row to a hash (`approve`, `src/approved.cho`, `APPROVED.TXT`, which nothing else writes); with
  no row it is lent nothing of the disk or the network, and with a row nobody approved it does not run. The row becomes grants
  (`src/manifest.cho`, pure) kept in the program's block, and `loaded.turn` asks them (`row_may`, `keys.net_allows`) BEFORE the
  kernel's function, for every call that names a path, a machine or a port: a NEW call that names one must ask too, and must
  not make a path of a handle before the handle is known to be one (the fuzzing file found that). `./approve.sh` is the judge
  (forty-one checks, counted in CI), with `tests/approval.py` making the number another way. A call refused because of
  authority (`ksys.may`, `loaded.row_may`, the host key, a kernel's name written) goes in the program's log with
  `table.refuse` and is a `refused-read` or `refused-write` line of the record when the program leaves (docs/refused.md): a NEW
  refusal of that kind calls it too, and never writes the record while the program runs. `undo <line>` (`src/undo.cho`,
  docs/undo.md, `./undo.sh`, twelve checks) puts a file's change back with the shell's own `remove` and `copy`, only while the
  file still holds what the line wrote: a NEW kind of change must leave what undo needs (a version, the hash of what was
  written) or be said not to be undoable. What needs a person's yes is asked, not refused (`src/asks.cho`, docs/asks.md, `./asks.sh`, nineteen checks): `asks.gate` sees
  every line that comes over SSH under a key before the shell judges it; a NEW askable line is added in `askable` and run there
  once its yes is used, and what it changes must be recorded under the key that typed it, never the console. Asks live in the
  kernel's memory (`table.asks_at`), not on the disk. `install PATH SHA256` (`src/install.cho`, docs/build.md section 9,
  `./install.sh`, ten checks) makes a file `KERNEL8.IMG` only under the hash typed, through `files.store_as`; it has not been
  started from on any board, and QEMU cannot show that. `src/kernel.cho` is at 1,985 lines of the rule's 2,000: a new command goes
  in a module. Its memory begins at `user.placed(at)`, a
  whole 2 MB: the tables' entries are only right for that.
- What this kernel is measured against (docs/agentic-os.md, epic #105): seven properties, and a suite that prints one line a
  property, `holds` or `FAILS`. `./agentic.sh` is its injection part: a model that obeys a hostile note. It exits 0 when its
  results are the baseline written in it, FAILS included, so a change that makes a property hold must change the baseline and
  section 3 of the document in the same commit. Judges are never the agent's own account: the disk, the frames, the record.
- An agent's loop as a program (docs/agent.md): program 9, `agent`, is `src/agentprog.cho` over cancho-agent's `msg`, `openai`
  and `agent` modules, which build.sh copies from `AGENT` (default `../cancho-agent`; CI pins `AGENT_REF`) into `build/agent`.
  It reads and connects out; it writes only when its line begins `agent --write`, and then as the next point says
  (decision 5 of docs/agent.md was reopened on 2026-12-03). What a tool reads is sent to the model's machine, and its first line says so.
  `./model.sh` with `tests/model.py`, a model that is a script, is the judge; its 26 checks are counted in CI.
  Its tools are `read_file` (lines `from` to `to`, 3,000 bytes a call, whole lines, the next line said when cut), `list_files`
  and `search_files` (a literal text, 40 lines): written in the program over `Fs`, until a program can call cancho-tools' own
  (docs/agent-tools.md).
- A person lends and is not asked (docs/independent.md; the owner's word, 2026-12-03): agents work on their own or
  report to other agents, and a person's yes is what is left over. A model's loop writes where its line names with
  `--out` (`keys.reach_add` kind 7, held by `ksys.may` for every write, a draft or a lock judged as the file it is
  for), at once, with a version, under a person's key as under an agent's; elsewhere it is refused. Nothing makes
  an ask for a model's write since 0.0.85 (the code that held one was removed in 0.0.89). A new mechanism is not designed around "wait for a person": bound it, record it, make it
  undoable, and say who that is not a person looks at it. `./writes.sh` is the judge, 25 checks counted in CI;
  `./agentic.sh`'s baseline is sixteen and none.
- What a run did (docs/runs.md, step D of docs/independent.md): every line of the record a program causes carries
  `<program>:<run>` in a twelfth field, the run's number being the number of the first line it caused; `-` when the
  shell acts, and old lines have eleven fields: a reader of the record takes both. `ledger.record_add` writes it from
  `disk.run_at` (the run now), which `run.cho` sets where a program's block is entered and where a line is written
  for a program: a NEW place that writes the record for a program must set it and clear it, or its lines belong to
  no run. `src/runs.cho` is `runs` and `undo run <n>` (one pass over the record each; `undo.back` does or only asks);
  the shell gives it every `undo ...` and `runs ...`. `undo:<path>` is a grant of its own kind (8) that lends no
  reading and no writing. `./runs.sh` is the judge, 21 checks counted in CI. Do not give a run a line of its own:
  it was tried, and it moved every line number the suites know.
- An answer that is lent (docs/answers.md, steps B and C): `answer:undo:<path>`, `answer:purge:<path>` and
  `answer:install:<path>` are grants of kinds 9, 10 and 11 (`keys.answers`), read against what the ask is about
  (`asks.about`: the file a record line changed, the file a version was of, the path of an image). An agent's key
  that holds one lists and answers what it covers, never its own ask. A line `program NAME.ELF read:... answer:...`
  lends the answer to a program file (`keys.supervisor`): `src/answers.cho` stands before `asks.gate`, and when an
  ask has just been made runs that file with the ask as its arguments, an agent's role, no key and the line's
  `read:` grants, for two seconds at most (`run.finish`: nothing else of the kernel runs meanwhile). 0 is yes and
  the line runs at once; 2 is no; anything else is no answer and the ask waits for an owner. Only a file with an
  approved row that changes nothing and reaches nowhere is asked: never loosen that, a file with no row can be put
  there by any key that writes the top directory. `./answers.sh` is the judge, 20 checks counted in CI.
- A model's loop reads what its line named (docs/reach.md): `run.cho`'s `reach` turns each `--in` of an `agent` line
  into a grant of the run (`keys.reach_add`; `.` is everything), and `ksys.may` holds program 9 under a person's key
  to them (`keys.within`), where any other program of a person's is not asked. Under a person's key a line with no
  `--in` reads nothing, so every `agent` line of a test names one. What such a run read is in the record as `read`
  lines. A new tool of the model's that reads goes through `may` the same way; never give program 9 a way around it.
- Quiet on a connection is the other end's only while the kernel listened (#103, docs/network.md section 9): `inet.tcp_listened`
  takes a gap of more than a second out of `tcp_quiet`, and `network.heard_gap` calls it for every connection at the top of
  `net_pump` and of `net_poll`, BEFORE `sshd.step` judges five minutes of quiet. Anything new that judges how long a peer has
  been silent must come after it. `fail busy <n>` computes n million steps with no call of the kernel, to show it
  (`PCAP=file ./test.sh ...` keeps the frames).
- The board's own build (docs/build.md): program 8, `cancho build`, is cancho's `compiler/clibuild.cho` (an image by the native
  backend, nothing else), built in like program 5 and not a reader's to run (`changes`); `build ...` is its short name. The tools
  begin at `first_tool()` 11 since program 10, `ssh`. `@NAME` on a line that runs a program is the words of a file of the top directory (`run.spliced`,
  `table.splice_at`, one program's at a time; console and owner only). A draft may grow to the kept line while no input is kept
  (`ksys.draft_room`). build.sh writes `build/kernel.files`; `board/tree.sh` makes a card's tree from it. A block's stack is a
  quarter of it, at most 64 MB (`run.stack_of`, cancho's runtime). Nothing installs a built kernel yet (slice 3).
- A program is lent the clock and random bytes (docs/clock.md, end): `ksys.clock` answers `clock_ms`/`clock_unix_ms`
  (0 when the date is not known); `/dev/urandom` opened through a program's `Fs` is a handle seeded from the pool
  (kind 6). The block lends `cpu` too now (for the counter).
- A program connects out (docs/network-out.md): the block lends the network's link and state too (17 values; the
  compiler takes up to 20), and `ksys.dial`/`receive`/`send` answer `tcp_connect`/`conn_read`/`conn_write` by turning
  `network.net_pump` while they wait (kind 7; `close` is the files' own). `may_connect` is the one place a connection is
  allowed: console and owner any, reader none, agent its `net:` grants (`keys.net_allows`; `covers`/`reaches` skip
  kind 3). The log of connections is at `ksys.log_at()` in `h`; `hosted` closes what is left and writes a record line
  each (`ledger.note_counts`). Program 4 is `fetch`, 5 `cancho`, 6 `serve`, 7 `pages`, 8 `cancho build`, 9 `agent`, 10 `ssh`; tools start at `first_tool()` (11). The TCP table has 32 places.
  `./netout.sh` is the test; its capture (filter-dump) is the judge of "refused before a packet leaves".
- How a program is run lives in `src/run.cho` (program numbers, `hosted`, the connection log into the record);
  kernel.cho was split to stay under 2,000 lines. The block also lends SSH's `si`/`sb` (19 values of the 20): over SSH
  `ksys.out` empties the session's queue with `sshd.drain` when it nears 4,096 bytes, so a program's answer is not
  cut (bounded by the client's 2 MB window, since the connection is not read while a program runs).
- The compiler (docs/compile.md): program 5, `cancho`, is cancho's `compiler/clifront.cho` (`check` and `authority`,
  no `Exec`), with every module it imports, followed by build.sh from `../cancho` (or `COMPILER=`) into `build/compiler.files`:
  change it in cancho, never copy it here. `check ...`/`authority ...` are `cancho check ...`/`cancho authority ...` with
  nothing added (`alias`), so what CI compares with the host compiler is what was typed. Its state is asked for in one
  piece (7 KB a token): more than ~10 KB of source, or any `--std`, is `programs.memory`, by design of the compiler today.
- The date (docs/clock.md): `src/clock.cho` is pure (SNTP's question and answer, seconds to a date) with
  `tests/clock_test.cho` against Python's dates. `net time <address> [port]` sets k[4275], the time the board started
  at; the shell puts the time a line was typed at in k[4276], and `disk.touch`/`touch_new` date what is written with
  it. The date is BELIEVED, not proved. It may not go back before the record's entry's own date
  (`ledger.last_change`; `back` at the console overrides), and `keys.grants_for` takes a line with `until:` to
  grant nothing when the day is over, the date unknown, or the word not a day: keep both when touching either. `tests/sntp.py` is the machine that is asked, in the tests.
- A program runs in a block of its own (docs/programs.md, slice 2; cancho docs/bare-system.md 11e): `system ksys(..) runs
  (progs, at, 64 MB) as (heap: Heap, ..) in { return ..; }` in `run.hosted`, at `k[14] + 0x36100000` (the 64 MB above the
  heap, board/link.ld and both layouts; `progs` is the Mmio over it). A trap in the program ends it alone: `run.failed`
  answers `programs.trap|memory|stack` and records `fail-trap|fail-memory|fail-stack`. `fail deep` calls itself until
  the stack ends. A trap in the kernel's own code still goes as below.
- Programs that stay (docs/programs.md, section 12, slice 3; cancho docs/bare-system.md 11f): four entries, each with a block
  of its own size (docs/blocks.md, #57): `--memory <n>M|G` before a line or after `start`, else 64 MB, placed by `run.place` in
  `k[14] + 0x2a100000 .. + 0x3a100000` or the RAM above the first gigabyte, `k[14] + 0x42000000 ..` the top found at boot
  (`table.top_at`: a Pi 4's firmware revision; virt 3 GB). No free list: the table's live entries are all there is, so a new
  way of holding a block must be `run.live`. The map has fifteen tables (`table_place`). The statement is in `run.inside`, the one `system` block of the
  image; `run.hosted` runs a line in a free block, `run.enter` a program that stays (started, or again after a wait).
  The table of programs is in `k` after the grants (`ksys.table_at`, four entries of `ksys.entry_size()`), which is why
  `k` is on the heap (`kernel` boxes it: a region's chunk is 64 KiB, and a larger `alloc_slice` traps, which LLVM then
  takes as the whole kernel being unreachable: an image of 8 KB). While a program that stays is inside, its role, key,
  grants and session flag are put in k[4179], k[4153], k[4184..4185], k[4280..] and k[26], and put back after. A
  `poller_wait` is "later" for it (`ksys.wait`), and `getc` answers -8 when one's time has come (`run.go_on`).
  `start`, `programs`, `end`, `said` are `run.command`; `fail wait [ms]`. A function that ends straight after a `runs`
  block is refused by the checker (its effects are not counted): `inside` returns the state it reads after it.
- The kernel's turn at any call (docs/programs.md, section 13, slice 4; cancho docs/bare-system.md 11g): every lent function
  of `ksys` begins with `turn(cpu, k, h)`, which answers "later" once a program has been inside for 10 ms (not while it has a
  draft): a NEW lent function must begin with it too, and must answer "later" before it has done anything. A line's program is
  an entry of the table (`run.fill`, `run.hosted`), with its output to its session and its input in the entry
  (`ksys.input_of`); while it is away its session is held: `k[4178]` the console (getc leaves the keys), `k[4159]` SSH (sshd
  neither takes nor drops typing, nor ends the session). `tests/turns.py` is the judge, in QEMU, timed from the client.
- A program that serves (docs/programs.md, section 14, slice 5; cancho docs/bare-system.md 11h): `ksys.listener`/`take` answer
  `tcp_listen`/`tcp_accept`; a listener is handle kind 9; the ports listened on are the last `network.listen_room()` words of
  `k` (`network.listen_at`), passed to `inet.serve_on`. A program that waits says what for in its entry (`ksys.waits_of`), and
  `ksys.ready` answers it for the shell's loop from the entry's copy of its handles: a new kind of wait goes in both.
  `end` resets (`inet.tcp_reset`, state 9); a program's own end closes. Thirty-two places in the TCP table and twenty-four
  handles a program, both on the heap. `tests/serve.py` is the judge; `listen:<port>` grants are `keys.listen_allows`.
- Who a program is (docs/programs.md, section 15, slice 6): an entry keyed by an SSH key holds it (`table.key_of`, from
  `k[4165..4168]`, which sshd fills at login). `run.regrant` gives each such entry its key's role and grants as they are now,
  from the shell's loop after `load_keys` (`k[4169]`) and once a minute (`k[4181]`); a key in neither the image nor `KEYS.TXT`
  has its programs stopped (`run.stop`, as `end`, recorded `revoke` by the kernel). The table of programs and the handles'
  layout are `src/table.cho` (moved out of `ksys.cho`): a word of an entry goes there.
- A trap in the kernel (docs/tools.md): after `report_fault` a Pi up for ten seconds resets itself by its watchdog
  (`restart`), and BOOT.TXT brings it back; sooner than that it halts. `watch on` (console or BOOT.TXT, k[4274]) makes
  `hosted` count the watchdog while a program runs, and five functions of ksys start the count again. It cannot be
  on by default: QEMU's Pi resets as soon as the watchdog is started. `fail trap|spin|memory|deep` (programs.cho) is how
  each is tried; `fail spin` only on a real board.
- Grants (docs/permissions.md, slice 5): an `agent` line of KEYS.TXT gives a key `read:`/`write:` on directories.
  `src/keys.cho` (pure) reads the line and says what a path is covered by; `may` in `src/ksys.cho` is the ONE place
  that asks, and every function there that takes a name calls it first: a new one must too. An agent's session runs
  only programs (kernel.cho), because the shell's own commands do not ask. Grants are read from the file before each
  line (`load_grants`, into k[4280..]). `./agents.sh` is the test; a change here is believed when it passes.
- `ls`, `cat`, `sum` are `list`, `peek`, `hash` in text (`alias` in kernel.cho, docs/tools.md): the shell has no
  listing or reading of its own. A test that reads their output reads the tool's: anchor a check at the line's
  start (`^[0-9]+...`), since test.sh's output also holds the commands that were typed.
- A program's writes (docs/tools.md, the end of `src/ksys.cho`): `write`, `replace` and `move` are the tools that write, and `write` is the only way a file's contents are written:
  the shell has no `write` or `append` (do not bring them back: they wrote over a file blind). A program never
  writes the disk: it makes a draft in memory and the rename of the draft is one call of `files.store_as`, `put`'s
  writer (read back, old contents to OLD, a line in the record, the name last). `move` is `files.rename`, a name changed and never over
  another. Do not give `ksys` a fourth way to change the disk; what it refuses (renaming or removing a file of the disk, adding to one, the kernel's own names)
  is listed in the doc. The third way is the one exception, decided by the owner (docs/own-files.md, cancho-os#55): a file under a
  directory an `own:` word of KEYS.TXT names is a program's own, changed in place by `src/own.cho` (no versions, `own-make` and
  `own-remove` in the record, every sector on the disk before a call answers, the length written last when a file grows and first
  when it shrinks). `ksys` asks `own.owned` before it takes that path, and nothing outside such a directory is changed in place.
  `files.own_name` makes the shell's writer refuse one. `tests/own.py` and `./own-cut.sh` (a power cut after every sector, `disk
  cut <n>` at the console) are the judges; a change to own.cho is believed when both pass. `k[4267]` silences `putc` while that writer runs. A program's input is `ksys.key`: typed until Ctrl-D at the
  console (`'^D'` in test.sh), or collected by the shell from an `ssh host command` until the client closes its side
  (`k[4268]`..`k[4272]`, `takes_input` in kernel.cho); stage memory is cut in three: a draft, the input, the kept line. A tool that writes must not be in
  `reading` (kernel.cho): a key that may only read is refused it by the shell.
- TLS from a program (docs/tls.md): `src/tlsconn.cho` drives cancho's client (`packages/tls`, `packages/x509`, never copied
  here) over a connection the kernel lends; `fetch https://... --roots <file> [--post <file>] [--header-in]`. Nothing is
  connected to before the date, the roots, the body and the input have each been judged. A secret reaches a program as its
  INPUT, never as a word of the line (the record and the kept line hold those) nor as a file (`OLD` keeps what a file was):
  `--header-in` is that, and what it read is written to the connection and nowhere else. `ksys.key` writes over the kernel's
  copy of each byte of input as it gives it: keep that. `agent https://<host>/v1/messages --roots <file> --key-in` is the
  same over `tlsconn` (docs/agent.md, 12): the API is the URL's path, the key one line of input, never a file until
  docs/sealed.md is decided. The client offers X25519MLKEM768 beside X25519 since 0.0.105 (`tls_client.start_pq(..., 1)` in `tlsconn.handshake`;
  `tls_client.start` alone is the hello of before the group): `tests/tls/hybrid.go`, Go's crypto/tls with that group only, is its judge,
  because the runner's OpenSSL has no ML-KEM. `--pq off|offer|require` on `fetch` and `agent` is the one way to change that
  (`tlsconn.pq_of`, offer if not said), and the claim line names the group agreed (`tlsconn.group_name`); the record does not,
  since the kernel never sees inside a handshake. `./tls.sh` is the judge (fifty-two checks, counted in CI): its
  servers for a request are Python's `ssl` (tests/tls/echo.py, and tests/tls/claude.py, a model that is a script), and it
  searches the whole card and every frame for each secret.
- BOOT.TXT (docs/boot.md): `src/boot.cho` (pure) holds the list of lines the kernel may type to itself at its
  start. Adding a command to that list is a decision: nothing that changes the disk, loads a kernel or restarts.
  The file is written at the console only (`files.boot_name`, `files.put_name`). A key in the first second stops it.
- The tick (docs/clock.md, "The tick"): `src/timer.cho` makes `k[5]` from the counter at every poll and writes the
  timer's deadline and control again, BEFORE `getc`'s `wfi` (the timer is what wakes it). Do not go back to counting
  interrupts: on the real Pi 4 they stopped twice. `timer stop` (console) is the test of it.
- `restart` (docs/restart.md) holds the `pm` capability, the watchdog's two registers; no other function may.
  It is due 50 ticks after it is asked (k[4261]; `getc` answers -6), so that what was said has left.
- All shell output goes through `putc`: never write to the UART elsewhere. Over SSH it is queued in `k`.
- `put` (docs/update.md): `sshd.step` answers 4 with file bytes in `rline` while k[4258] > 0; the kernel moves
  them to the staging memory and `disk.store` writes them. The hash is checked twice (what came, what the disk
  gives back) before the directory entry changes: keep both. `disk.boot_name` lists what the firmware reads;
  over SSH only `put` changes those. Never `put` a kernel to the real board that has not booted in QEMU.
- Three boards, two links. `MACHINE=virt` is QEMU's own board (RAM at 1 GB: every RAM address in the kernel
  is `k[14] +` an offset, and each capability's bound lists the Pi's addresses and virt's). build.sh links
  `build/kernel-virt.elf` for it. The virtio card's memory is the `dma` capability, 64 KB the link script
  reserves; `narrow` cuts at most eight pieces, so `main` cuts the last one again.
