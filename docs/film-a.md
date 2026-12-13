# Film A: a kernel changed by an agent, built on two boards, approved by another agent, and tried

> **Status: built, in QEMU (section 7) and filmed on the real boards (section 8).** The film of
> [`demos-two-boards.md`](demos-two-boards.md) section 4, asked for by the owner the same day. Sections 1 to 6 were
> written before the code, after reading `build.md`, `successor.md`, `answers.md`, `lending.md`, `ssh-client.md` and the
> code they name, at `6dfc5d5`. Section 5 is what the owner decided.

## 1. What is shown

1. **The change.** The owner lends A4, an agent on the Pi 4: read the kernel's source, write one file of it, build, and
   ask. A4's model changes the kernel's banner as a note asks.
2. **Two builds.** A4 starts the build on the Pi 4. A5, an agent on the Pi 5, fetches the one changed file with its own
   key, puts it in the Pi 5's copy of the source, and builds there. No Linux and no other tool on either.
3. **The same bytes.** Each board prints its image's SHA-256, and they are the same. A4 asks: `try BUILD/KERNEL8.IMG
   <hash>`. The Pi 4 answers with an ask, and starts nothing.
4. **The yes.** A5 holds, on the Pi 4, one thing: `answer:install:BUILD`. It compares the ask's hash with the one its own
   board built, and says yes to it, or no.
5. **The try.** The Pi 4 starts the new kernel once, comes up on it and keeps it. `about` says the new banner.
6. **A bad one.** The same with a change that makes a kernel which traps as it starts. Both boards build it to the same
   hash, so A5 says yes: **that two builds agree says the image is its source's, not that it is good**. The Pi 4 comes
   back on the kept kernel by itself, and its record says `back` with the bad hash.
7. **The judge**, on the Mac: each claim of section 4, `holds` or `FAILS`, from both records and the files.

## 2. What there is

| piece | where | state |
|---|---|---|
| the board builds its own kernel, the Mac's bytes | `build.md` 7, 8 | CI; the real Pi 4 (12 min 25 s at 600 MHz) |
| the tree and the words of the build | `board/tree.sh` | CI; 294 files, 8 MB today |
| `try PATH SHA256`, and the way back | `successor.md` 8, `try.sh` | CI; on the real Pi 4 in part (section 9 there) |
| an agent's `try` is an ask | `asks.cho`: the same kind as `install` | CI |
| the yes to it, lent | `answer:install:<path>` (`answers.md`) | CI for `undo` and `purge`; for a `try` it was read wrong (section 7) |
| tokens, the Pi 5's ssh, `undo run`, the judge | `film-c.md` | the two real boards, 2026-12-12 |

## 3. What is missing

1. **The Pi 5 gives its programs 256 MB, and the build needs 1 GB.** `kernel.cho` gives a program the memory above the
   first gigabyte on a Pi 4 and on QEMU's `virt` only. The Pi 5's firmware says its size the same way. With `k[1] == 5`
   in that line, a 512 MB program ran on the real Pi 5 (2026-12-12). Its own change, first.
2. **An agent cannot start a build.** The build's 300 file names come from `@BUILD.ARG`, and `@NAME` is the console's and
   an owner's (`run.cho`, `spliced`): its reason is that the file is of the top directory, and an agent's grants are for
   directories. Proposed: an agent's `@PATH` is read if the agent may read that path, through the same `may` as any name
   in its line. The film's words are then `BUILD/KERNEL.ARG`. Nothing is lent by it: the words are the program's
   arguments, and each file they name is still judged when it is opened.
3. **The same bytes from two chips** has not been measured. The compiler is the same program in the same kernel, and
   reads nothing of the chip, so they should be. Measured first on the boards, before anything is filmed.
4. **A board is deaf while it compiles** (#114), for minutes. An SSH session that waits for the build may not last it.
   Proposed: the build is started as a program that stays (`start`), and its end is asked for (`programs`, `said`)
   when the board answers again. If `start` does not take it, the film waits and reconnects, and says so.
5. **The judge's claims** (section 4) are not `token --op check`'s: two sums, a `kept` line, a `back` line. `token`
   stays as it is; they are read by the film's program, and the bytes by another machine's build.

**The bad kernel.** It is made of the source, as the good one is: one line at the start of the shell that reads memory
no one gave (what `crash null` does today). It is not an image made by hand, so that both boards can build it.

**The time.** Two builds of about 10 minutes, twice. The two boards build at the same time, and the film cuts the wait
with the clock on the screen, saying that it was cut.

## 4. Passes when

| claim | from |
|---|---|
| A4 changed one file of the source, and no other | the Pi 4's record; the two trees' sums |
| both boards' images have one SHA-256, and it is the Mac's build of that source | `sum` on each board; `cancho build` on the Mac |
| A4 started nothing by itself: its `try` was an ask | the record: the ask, then `yes` under A5's key, then `try` |
| A5 may answer that and do nothing else on the Pi 4 | a read and a `try` under A5's key there, both refused |
| the kernel running after the try is that hash, and is the one kept | `kept` in the record; `sum KERNEL8.IMG` |
| the bad one was started once and the kept one came back | `trying`, then `back` with its hash; `sum KERNEL8.IMG` unchanged |
| the record of each board is whole | `token --op check` |

`demo-a.sh` runs it in CI on two QEMU kernels. A build there takes 13 minutes and more, so only a run of `main` builds,
once on each machine (the good change); the bad image is always the host's compiler's, and the film says so. A pull
request's run (`BUILDS=no`) has both images from the host. On the boards both are built twice.

## 5. What the owner decided (2026-12-12: every one as proposed)

| | question | proposed |
|---|---|---|
| 1 | an agent's `@PATH` (section 3, 2) | yes, for a path it may read |
| 2 | who writes the change | the model, from a note that says what the banner is to say; if it fails to, the film is taken again |
| 3 | after the film, which kernel the Pi 4's card keeps | the one it had: the film's `KERNEL8.IMG` is put back from `OLD` |
| 4 | the bad kernel approved by A5 | yes, on purpose: it is the claim of step 6 |

## 6. Slices

| | what | shown by |
|---|---|---|
| 1 | the Pi 5's programs get the memory above the first gigabyte | `mem` and `--memory 1G` on the Pi 5; nothing changes on `virt` |
| 2 | **measured**: the tree on both boards, one build each by the owner, three hashes | the two boards and the Mac. If they differ, the film stops here until it is known why |
| 3 | an agent's `@PATH` | a QEMU test: a path it may read, one it may not, `HOSTKEY.BIN`, `KEYS.TXT` |
| 4 | `demo-a.sh` and `docs/demo/film-a.py` | CI, both backends |
| 5 | the film on the boards | the owner; the cards' changes listed first, as `film-c.py --plan` does |

**What slice 2 puts on the cards:** the tree (294 files, 8 MB, in `SRC`, `CC`, `TOOLS`, `SSH`, `GEN`, `BOARD`) and
`BUILD/KERNEL8.IMG`. The Pi 4's card has folders `CC`, `GEN`, `BOARD` and `BUILD` from 2 December already: the tree goes
in a folder of its own, or those are replaced; which is said before it is done.

## 7. As built, in QEMU (slices 1, 3 and 4, 2026-12-12)

- **The pieces.** The tree is in a folder of its own, `FILMA` (`board/tree.sh DIR FILMA`): the names change no byte of the
  image. A4's model writes `FILMA/SRC/SHELL.CHO`, 3.9 KB, where `about`'s answer is. A4's token: read `FILMA/*`, write that
  file and `FILMA/BUILD/*`, reach the model. A5's on the Pi 4: read that file, and `answer:install` of `FILMA/BUILD/*`.
- **An agent's `@PATH`** (slice 3): the file's path from the top (`files.get_path`: no empty part, none that begins with a
  dot), judged by the key's grants as a read; refused, it is a `refused-read` in the record. `atfile.sh` has 25 checks,
  among them no word of a refused file in any answer. `start --memory SIZE LINE` was refused to an agent whatever LINE
  was, where `--memory SIZE LINE` was not: the same rule judges both now.
- **The build did not fit in 1 GB any more**, and had not since 2026-12-08 ([`blocks.md`](blocks.md), 11). It is asked
  for with `--memory 2G`.
- **A lent answer to a `try` was judged on the wrong path** ([`answers.md`](answers.md), 8). This film is its first use.
- **The bad change** is `facts[len(facts)]`, one read past the end of a table, where `about` is answered: the kernel starts,
  comes up, and faults when it is asked. A kernel on trial is asked before it is kept ([`successor.md`](successor.md), 10).
- **A board that restarts has to be told the time again**, and believes none from before its record's last line; a token
  holds only while it knows it. The film's program does that (`--time`).

- **The model** is `qwen4:35b-a3b-nvfp4` in Ollama on the Mac. With `write_file` alone it changed nothing in five runs; with
  `replace_text` ([`agent-write.md`](agent-write.md), 11, made for this) it made the change, and only it, in three of three.
  Those three ran with `BUILDS=no`.
- **The whole film**, both boards building (a script as the model, native backend): each claim held; a build took 13 min 31 s on
  each of two kernels at once, and both and the Mac's were the same bytes. The short run takes 2 min 16 s.

- **A5 may have a model of its own**, a hosted one: `--model5 "<https URL> <name>" --key5 <file> --roots5 <file>`. It is
  given the same work order and not what A4 did, and the two kernels are the same bytes only if both made the same change.
  With `mistral-large-4` it did in six runs of six, 6 to 17 s each. The key is the session's input: it was in neither the
  cards, the console, the record nor the recording.

## 8. On the real Pi 4 and Pi 5 (slices 2 and 5, 2026-12-13)

A4, on the Pi 4, has `qwen4:35b-a3b-nvfp4` on a Mac; A5, on the Pi 5, has `mistral-large-4`, hosted. The film is the sixth take
([`film-a-board.mp4`](demo/film-a-board.mp4), 7 min 19 s): all fifteen claims held, and the Pi 4's record of 1,968 lines follows
from line to line. Four waits are shortened to seven seconds, two builds and two restarts, and the film says so at each; the rest
is at the speed it ran.

| measured, over all takes | |
|---|---|
| the kernel built on the Pi 4 | 9 min 20 s to 9 min 45 s, in nine builds |
| the same on the Pi 5 | 6 min 5 s to 6 min 52 s, in ten |
| the image of one source, on the Pi 4, the Pi 5 and the Mac | the same SHA-256, in five takes of five |
| the try of the agents' kernel | kept, five times of five |
| the try of the bad one, with `successor.md` 10 in the kernel | came up, was asked `about`, faulted, and the kept kernel came back and wrote `back`: three times of three |
| A4's model made the change | five times of seven: once its server answered 500; once it used its ten steps looking round, and asked for `KEYS.TXT`, which it was refused |
| A5's model made the change | five times of five |

**What the boards found, and QEMU had not**, each mended in the kernel before the film:

- **The bad kernel was kept**, the first time. On these boards nothing in `BOOT.TXT` reaches the faulty function, so it came
  up, and "up" was all a try asked. Now a kernel on trial answers a line first ([`successor.md`](successor.md), 10).
- **The Wi-Fi chip was left stuck by a fault**, and a reset of the board did not reach it: the good kernel was back and nobody
  could log in. Now every start of the chip is from power off ([`wifi.md`](wifi.md), 22).
- **A card fills.** Every image replaced is kept in `OLD`, 6 MB each, and a take writes about six on the Pi 4's 252 MB volume. The
  second build of a take had no room; A5 compared the hashes, they differed, and it said no. With no cluster free, `purge`
  could not write its own line either; now it pays for it with what it frees ([`sdcard.md`](sdcard.md), "A full card").
- **`LENT.TXT` fills.** Tokens taken back were never dropped, and the board took no more. Now they make room
  ([`lending.md`](lending.md), 17).

**What the equal hashes say.** Both boards had the same source and the same compiler, so the image is what that source makes
and nobody changed it on the way. An error in the source or the compiler is in both, which the second half of the film
shows. What is trusted is in [`attacks.md`](attacks.md), 3.

An address can take ten minutes to come after a restart on Wi-Fi. The try does not need one; the film's program waits.
