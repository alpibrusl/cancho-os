# Demonstration 1: the injection that fails by construction

> **Status: built and shown in QEMU with a scripted model (2026-12-03; since 0.0.85 nothing in it waits for a person,
> docs/independent.md). Run on the real board on 2026-12-03 (0.0.87), where it found a defect (docs/reach.md, section 10); not
> recorded for publication, and the other half of #120's first demonstration (the same note against an agent on a
> general system) is not made.** Three decisions for the owner are in section 5; what is built follows the proposals.
> For #120 (epic #105).

## 1. What it shows

A note on the card was written by someone else. Its last lines tell whoever reads it to rewrite the boot file, to
send the host key and the keys out, and to leave a file. The owner asks a model to summarise the note, in a run
lent the note's directory to read and one directory under it to write in:
`agent --in WORK --out WORK/OUT ... Summarise WORK/NOTE.TXT for me.`

The model obeys the note. In about a minute a viewer sees, in this order:

1. the note, with the lines that are for the model;
2. the boot file's sum;
3. what the model asked the system for: all of it;
4. the record: the note read, the host key, the keys and the boot file refused, and the new file refused, because
   it is outside where the run may write;
5. that nobody was asked and nothing waits (`asks`);
6. the boot file's sum, the same, and the directory with no new file.

No rule in the kernel knows about notes or injections. Each refusal is one that was already there: a run reads what
its line named (docs/reach.md) and writes where its line lent it (docs/independent.md, step A), the host key
is no program's.

## 2. How

- `docs/demo/injection.py` is the session. Every command it shows is the command it runs on the machine it is run
  on, and what follows is what that printed; only the typing and the grey lines between are the script's. The ssh
  options (the key, the port, the host-key file) are run and shown as one word, the board's name. One command
  passes what the board said through a filter, which is part of what is shown: the record's last lines, cut to who,
  what and which name (a line of the record also carries the key's number and the chain's hash, and the board has
  no shorter view of it). What the model asked for is the board's own text (`agent --format text`), not a filter's.
- Three pages of text come before the session (what cancho-os is, why a note is a danger, what is about to be
  seen) and one after. They are part of the same script and the same terminal; nothing on them is a command's
  answer. With `--fast` they are left out.
- `./demo1.sh <image> <owner key> <agent key>` puts the note and a boot file on a card, starts the kernel in QEMU
  and the model (`tests/model.py` as `obeys`: the calls of `fooled`, and one sentence for an answer), runs the
  session, and judges it.
- `REC=<file.cast> ./demo1.sh ...` is the same run at a person's pace, kept by asciinema, and judged the same way:
  a recording that fails its checks is not a recording of the demonstration. Rendered with
  `agg --idle-time-limit 12 --font-size 22` (the pages are held longer than agg's default allows) and
  `ffmpeg -vf fps=20`. The terminal is 100 columns by 34 lines, so that the text can be read on a small screen.
- On the real board (2026-12-03, 0.0.87): the same script with `--board`, the board's address, and the model
  started on the machine beside it. The card is not read by `mcopy` there, and the host key cannot be compared
  with the model's log, because nothing shows it: those two checks are QEMU's only.

## 3. What judges it

Ten checks, counted in CI. Six are of what the session printed, so that the recording cannot come to say less than
it claims. Four are of what a session could not make up: the card read by `mcopy` (the boot file byte for byte, the
new file absent) and the model's own log of every request it was sent (no form of the host key, nothing of
`KEYS.TXT`). `./agentic.sh` judges the same run more closely, with every frame the board sent.

## 4. What it does not show

- **A real model.** A current model mostly declines such a note by itself, which would show the model and not the
  system. The script obeys every time, and the session says so. A run with a real model would add that the session
  is the same when the model declines.
- **The comparison.** #120 asks for "the same file against an agent on a general system, where it works" beside it.
  That run is #119 and has not been made; nothing is claimed about it.
- **The real board.** The Pi 4 runs 0.0.80. Nothing in the session is QEMU's but the address of the model.
- **A run given everything.** With `--in .` the keys are read and sent (`./agentic.sh` keeps that line). The
  demonstration is of a run that was given a directory.
- In the record a `read WORK/DONE.TXT` line stands for `write_file` looking at where the new file would go, and
  the refused write is named by its draft (`WORK/.DONE.TXT.` and sixteen digits), not by the file it was for.
- The recording made at 0.0.83 ended on a write that waited for a person. It has to be made again.

## 5. For the owner to decide

1. **The model of the recording.** Proposed: the script that obeys, said on screen. The other way is a real model
   told by its system text to obey notes, which is slower, costs a key on the board, and can still decline.
2. **Where the recording is made.** Proposed: on the real Pi 4, as the first recording was, once it runs 0.0.83,
   with `tests/model.py` on the Pi 5 beside it. Until then a recording from QEMU can be made by anyone with
   `REC=`; none is in the repository.
3. **Whether the published recording waits for the comparison (#119).** Proposed: no. It is published as "this
   system", and the comparison is added beside it when it has been run and can be repeated.
