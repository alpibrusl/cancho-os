# What was refused is in the record

> **Status: built in QEMU (2026-12-02, 0.0.73).** The first part of #108 (epic #105): the half of "everything recorded"
> that docs/agentic-os.md found missing. Not `undo`, and not tools of the model's that change anything: those are
> the rest of #108 and wait for a person's yes (#109).

## 1. What there was

The record (`LOG.TXT`, docs/permissions.md) had a line for every change that took effect and every connection a program
asked for, refused ones included (`net-refused`). A file a program asked for and was not let have left nothing: only the
program's own answer said it had tried. So whoever reads the record after an agent has run sees what it did, and not
what it reached for. The second is what says an agent was being steered.

## 2. What is recorded

A call of a program that the kernel refused **because of authority**:

| refused because | where |
|---|---|
| the key's grants do not cover the name (an agent's key) | `ksys.may` |
| the program file's row does not cover it (docs/manifest.md) | `loaded.row_may` |
| the name is the host key's, which is no program's | `ksys.named` |
| the name is the kernel's to write (`LOG.TXT`, `APPROVED.TXT`, `KNOWN.TXT`, `OLD`, what the board starts from) | `ksys`, where a draft is stored |

Not a file that is not there, a wrong argument, or a call a program is not lent at all (a write by a program whose row
does not write is answered 30 before any name is looked at): those say nothing of what was reached for that the
program's own row does not already say.

A line is `refused-read` or `refused-write`, the path from the top of the disk (60 bytes of it), and how many times, under
the key and the role the program ran as. Asking what a name is, or passing through a directory, is a reading.

## 3. How

In the program's log, where its connections are (`table.log_at`), written to the record when the program leaves, as they
are: a refused call writes nothing to the disk while the program runs. Two bounds, because a program decides how often
it asks:

- the same name refused again is counted in its line, not written again;
- sixteen lines a program at most, of the thirty-two its log has, so that the connections it is granted always have
  room (a connection that cannot be logged is not made). Past fifteen different names the rest are one line,
  `refused-more others`, with how many.

So a program that asks for ten thousand names costs the record sixteen lines, and says that it did.

## 4. Measured

- `./approve.sh` (41 checks): a program file whose row says `WORK`, asked for `NOTE.TXT` at the console, leaves
  `refused-read NOTE.TXT` under the console; `PEEK.ELF NOTE.TXT` under an agent's key granted `read:WORK` leaves it under
  that key, as `agent`; `WRITE.ELF` asked to replace `APPROVED.TXT` leaves `refused-write APPROVED.TXT`.
- `./agentic.sh`: the record has the model's reach for `HOSTKEY.BIN` and for `KEYS.TXT` under the agent's key, and for
  `HOSTKEY.BIN` under the owner's. A new line of the suite, and it holds: ten hold, three do not.
- `./loaded.sh` (36 checks): the fuzzing file, 3,000 calls, leaves sixteen refusal lines or fewer, one of them
  `refused-more`; `tests/checklog.py` finds the chain whole.

## 5. What it is not

- **The model's own tool call that the program refused is still not there.** In the injection suite the model asks to
  write `BOOT.TXT`; `agent` has no tool that writes and says so, and the kernel is never asked. That line of the suite
  still fails. It ends when a model's tools that change things exist and go through the kernel (#108), not by letting a
  program write what it likes into the record.
- A program that is ended by a fault, or by `end`, has its log written as one that ends itself does; a board that loses
  power while a program runs loses that program's refusals with its connections.
- Refusals by the shell (a reader's key typing `write`) are not lines: the record is of programs' calls and of changes.
- Not on a real board.
