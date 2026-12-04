# What a run did, and putting a run back: `runs`, `undo run`

> **Status: design (2026-12-04).** Step D of docs/independent.md (epic #105; the rest of #108). Nothing here is built.
> Section 8 has what the design decides that the owner may want decided otherwise.

## 1. What there is

The record (`LOG.TXT`, docs/permissions.md) has a line for everything done and tried: who, what, to what, the version
left, the bytes, the SHA-256. `undo <line>` puts one change back (docs/undo.md). A model's run writes at once inside
what it was lent (docs/independent.md, section 9).

What is missing is the run. The record says a key wrote `WORK/OUT/A.TXT`; it does not say that this write, those two
reads and that refusal were one run of `agent`, and that the `remove` between them was the same key in another session.
It cannot be worked out afterwards: a second session is served while a program waits (docs/sessions.md), and a
program's reads and connections are written to the record in groups, not as they happen. So today nobody, person or
agent, can ask "what did that run do" and be given an answer the record stands behind, and "put that run back" is
reading the record by eye and typing `undo` line by line.

A supervisor that is not a person (steps B and C) needs both as one line each.

## 2. A run in the record

**A run is one program entered from one line, from its start to its end**, whoever typed the line: a person, an agent's
key, the console. A program that stays (`start`) is one run for as long as it lives.

**Its number is the number of the record's line that began it.** No counter is kept anywhere else, so the number
means the same after a restart, on another machine reading the card, and to `tests/checklog.py`.

- A program that stays already has that line: `start`.
- A line's program is given one, `run`, with the program's name where the target is, the first time the run leaves
  anything in the record. A run that touched nothing leaves nothing, as today: `about` under the console is not a run
  the record knows.

**Every line a run causes carries its number**, in a field of its own, the twelfth of a line, before the chain:

```
57 961 key:<id> owner run agent - 3 67108864 - 57 <chain>
58 961 key:<id> owner read WORK/NOTE.TXT - 1 - - 57 <chain>
59 964 key:<id> owner write WORK/OUT/A.TXT - 3 6 <sha256> 57 <chain>
60 965 key:<id> owner remove WORK/OLD.TXT - 4 - - - <chain>
61 965 key:<id> owner refused-write WORK/B.TXT - 2 - - 57 <chain>
```

Line 60 is the same key at the shell, in another session: its field is `-`. That is the whole of what is added to
the record: one field, and one line a run.

- The chain is unchanged: each line still follows from the one before by the SHA-256 of its text, whatever its fields.
- **Old lines stay as they are**, eleven fields, and belong to no run. A reader takes both. Nothing on a card is
  rewritten, and a record that began before this goes on from where it is.
- A line made *for* a program by the kernel (its `fail-trap`, its `end`, a `revoke` that ended it) carries the run too.
- What the shell does when a program is not inside its block carries none, even between two calls of a run.

**Put right with it:** a refused write is recorded today under the name of the draft (`WORK/.B.TXT.<16 hex>`), which
is how a tool writes (docs/agent-write.md) and nothing a reader asked about. The line has the name that was asked,
`WORK/B.TXT`.

## 3. `runs`

Read from the record alone, as JSON lines, by any key that may read `LOG.TXT` (an owner, the console; an agent's key
that was granted it).

`runs` gives the last sixteen, the latest last; `runs <first>` sixteen from that line on:

```
{"type":"run","run":57,"program":"agent","by":"key:<id>","role":"owner","from":961,"to":965,"alive":false,
 "lines":4,"read":1,"written":1,"refused":1,"net":{"connections":2,"sent":9775,"received":1004},
 "changed":["WORK/OUT/A.TXT"],"undone":false}
{"type":"end","ok":true,"command":"runs","schema":"runs.v1","runs":1,"record":{"lines":61,"follows":true}}
```

- `changed` is the files the run wrote, moved or made, each once, eight at most and then `"more":<n>`.
- `refused` counts what it tried and was not let do: for a supervisor, the first thing to look at.
- `alive` is the kernel's own table, not the record: the run's program is still entered or waiting.
- `undone` is true when a later `undo-run` line names it and no later line undoes that.
- `follows` is whether the chain held over everything read; a run from a record that does not follow is shown, and
  the answer says so. A supervisor decides what that is worth.

`runs <n> --lines` gives the run's own lines, each as an object with the record's fields by name: the long answer to
"what did it do", with nothing left to parse out of text.

The whole record is read each time. That is a second on a record of some thousands of lines on the board, and is
said in section 7.

## 4. `undo run <n>`

Everything run `n` changed is put back, the latest first, each by the operation `undo <line>` already is: the shell's
own `remove` and `copy`, a version kept of whatever is taken away, a line in the record for every step.

- **Checked before anything is touched.** For every file the run changed, the run's last change to it must still be
  what the disk holds: its SHA-256, taken now, is the line's; a moved file still has the name it was given; a new one
  is still there. If one is not, **nothing is changed**, and the answer names each such file and the later line that
  changed it. A later change is never lost, by one undo or by many.
- **Not while it is alive.** A run that could still write is refused: `end` it first.
- **Judged by the disk.** After the steps every file is read again and must hold what it held before the run (or be
  gone, if the run made it). The answer has each file and which it is; if any is not what it should be the answer
  says NOT undone, for which, and what the file held is in `OLD`.
- **One line says it.** `undo-run <program> run-<n>`, after the steps' own lines, with how many files were put back.
  So a run's undoing is itself in the record and can be read by `runs`, and each of its steps can be undone.
- What a run did that is not a change of a file is not undone, and the answer counts it: bytes that went to another
  machine, what a program's own files hold (docs/own-files.md: no versions), a yes it was given.
- Sixty-four changes at most in one `undo run`. A run that changed more is refused with the number, and is put back
  by line. A bound that is said, not a loop over a record of any length inside the kernel.

The answer is JSON (`undo-run.v1`): the run, each file with `was` and `now`, what could not be undone and why, `ok`.

## 5. Who may

| | `runs` | `undo run` |
|---|---|---|
| the console, an owner's key | all | any run |
| an agent's key, its own runs | its own | **yes, with no ask**, where its `write:` grants still cover every file |
| a key granted `undo:<path>` | where it may read `LOG.TXT` | a run whose changes are all under `<path>` |
| a reader's key | no | no |

- **`undo:<path>` is a grant like `write:`**, in `KEYS.TXT`, narrower than or equal to what its giver holds. It lets
  a key put back what *other* keys' runs changed under that path, and nothing else: it cannot write a byte there that
  the record did not already hold. That is the grant a supervisor is made with.
- **Its own runs** means the run's `run` line carries this key. A key cannot undo another key's run without the grant,
  whatever its role but an owner's.
- An undo by a key is made by the kernel for it and checked against the grant first, file by file; the lines in the
  record carry that key. The shell's own rules still hold: the kernel's names, `BOOT.TXT`, a program's own files are
  refused to it as to anyone.
- `undo <line>` takes the same rule: today it is an owner's or the console's; it becomes also an agent's for a line of
  its own run, and a key's with `undo:` over the path.

## 6. How it is built

Small, and in this order; each in QEMU with the scripted model before the next.

1. **The field.** `ledger.record_add` writes twelve fields; the kernel has one word, "the run now" (0 when the shell
   is the one acting), set where a program's block is entered and cleared where it is left, and kept in the program's
   entry between. The `run` line is made on the first line a run causes. `undo`, `record`, `tests/checklog.py` take
   eleven fields or twelve. The refused write's name.
2. **`runs`**, in a file of its own (`src/runs.cho`): one pass over the record, sixteen runs held, the chain checked
   on the way as `record` does.
3. **`undo run`**, in `src/undo.cho`: the pass that collects, the check, the steps (the code of `undo <line>`, made to
   be called), the reading again.
4. **`undo:`** in `src/keys.cho`, and the rule of section 5 for `undo <line>` and `undo run`.

**Shown by** (`./runs.sh`, both backends, the scripted model):

- two runs under one key and a shell command between them from a second session: `runs` gives each its own lines and
  the command to neither;
- a run that wrote three files, one of them twice, and was refused one: `undo run` and every file holds what it held,
  compared byte for byte by another tool; the refusal and the connections are counted as not undone;
- one of its files changed afterwards by hand: `undo run` changes nothing and names it;
- a run that is alive: refused; after `end`: done;
- an agent's key undoes its own run with nobody asked; it is refused another key's; a key with `undo:WORK` undoes the
  agent's run under `WORK` and is refused one that also wrote outside it;
- `asks` has no line at any point: the count of asks that reached a person is 0;
- a record with lines from before this (eleven fields) and after: `record` and `tests/checklog.py` find it whole,
  `undo` of an old line still works.

## 7. What it is not

- **Not all at once.** `undo run` is many steps. A power cut in the middle leaves some files back and some not; the
  record says which, and `undo run` again does the rest (what is already back passes the check as nothing to do).
  Argued, not to be tried in this step.
- **Not the question.** The `run` line has the program's name, not its line: a line can be long, and what a person
  asked a model is theirs to keep off a card. `programs` has the line while the run is alive.
- **Not fast on a long record.** One pass, every time. An index is not built until it is measured to be needed.
- **Not a judgment.** `runs` reports; whether a run was wrong is a supervisor's to say (step C).
- **Not for runs before this.** Old lines belong to no run.

## 8. Decided here, for the owner to overrule

1. **A twelfth field** and not a mark inside an old one: every reader of the record changes once, by one field, and no
   old line changes meaning. The other way (the run inside the role, `owner.57`) keeps eleven fields and breaks every
   check that reads the role.
2. **The run's number is its line's number**: nothing to keep across a restart, at the cost of numbers that are not
   1, 2, 3.
3. **One more line a run** (`run`), only for runs that leave anything.
4. **`undo run` is all or nothing at the check**, and never forces: there is no `--force` that loses a later change.
5. **An agent undoes its own runs with no ask** (decision 5 of docs/independent.md, proposed there).
6. **The program's name and not its line** in the record.
