# What a run did, and putting a run back: `runs`, `undo run`

> **Status: built in QEMU (2026-12-04, 0.0.88), native backend; the LLVM backend by CI only; not on a real board.**
> Step D of docs/independent.md (epic #105; the rest of #108). Section 8 has what was decided here that the owner may
> want decided otherwise; section 9 what was built, measured, and left.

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

**Its number is the number of the first line of the record it caused.** No counter is kept anywhere else, so the
number means the same after a restart, on another machine reading the card, and to `tests/checklog.py`. A run that
touched nothing leaves nothing, as today: `about` under the console is not a run the record knows.

**Every line a run causes carries its program's name and its number**, in a field of its own, the twelfth of a line,
before the chain:

```
57 961 key:<id> owner read WORK/NOTE.TXT - 1 - - agent:57 <chain>
58 964 key:<id> owner write WORK/OUT/A.TXT - 3 6 <sha256> agent:57 <chain>
59 965 key:<id> owner remove WORK/OLD.TXT - 4 - - - <chain>
60 965 key:<id> owner refused-write WORK/B.TXT - 2 - - agent:57 <chain>
```

Line 59 is the same key at the shell, in another session: its field is `-`. That is the whole of what is added to
the record: one field. No line is added, so a record is as long as it was.

- The chain is unchanged: each line still follows from the one before by the SHA-256 of its text, whatever its fields.
- **Old lines stay as they are**, eleven fields, and belong to no run. A reader takes both. Nothing on a card is
  rewritten, and a record that began before this goes on from where it is.
- A program that stays is a run from its `start` line, which is the first line it causes.
- A line made *for* a program by the kernel (its `fail-trap`, its `end`, a `revoke` that ended it) carries the run too.
- What the shell does when a program is not inside its block carries none, even between two calls of a run.

**Put right with it:** a refused write is recorded today under the name of the draft (`WORK/.B.TXT.<16 hex>`), which
is how a tool writes (docs/agent-write.md) and nothing a reader asked about. The line has the name that was asked,
`WORK/B.TXT`.

## 3. `runs`

Read from the record alone, as JSON lines, by any key that may read `LOG.TXT` (an owner, the console; an agent's key
that was granted it).

`runs` gives the last eight, the latest last; `runs <first>` eight from that run on:

```
{"type":"run","run":57,"program":"agent","by":"key:<id>","role":"owner","from":961,"to":965,"alive":false,
 "lines":3,"read":1,"changes":1,"refused":1,"net":{"connections":0,"sent":0,"received":0},
 "changed":["WORK/OUT/A.TXT"],"undone":false}
{"type":"end","ok":true,"command":"runs","schema":"runs.v1","runs":1,"record":{"lines":60,"follows":true}}
```

- `read` and `refused` count names, each once a line of the record; `refused` is, for a supervisor, the first thing to
  look at.
- `changed` is the files the run wrote, moved, removed or made, each once, four at most and then `"more":<n>`.
- `alive` is the kernel's own table, not the record: the run's program is still entered or waiting.
- `undone` is true when a later `undo-run` line names it.
- `follows` is what the kernel found when it read the record at its start; a supervisor decides what a record that
  does not follow is worth.

`runs <n> --lines [<from line>]` gives the run's own lines, twenty a call, each as an object with the record's
fields by name, and then how many more there are.

Eight and twenty because what the shell says over SSH waits in a queue of 4,096 bytes. The whole record is read each
time; section 7 says so.

## 4. `undo run <n>`

Everything run `n` changed is put back, the latest first, each by the operation `undo <line>` already is: the shell's
own `remove` and `copy`, a version kept of whatever is taken away, a line in the record for every step.

- **Checked before anything is touched.** For every file the run changed, the run's last change to it must still be
  what the disk holds: its SHA-256, taken now, is the line's; a moved file still has the name it was given; a new one
  is still there. If one is not, **nothing is changed**, and the answer names each such file and the later line that
  changed it. A later change is never lost, by one undo or by many.
- **Not while it is alive.** A run that could still write is refused: `end` it first.
- **Judged by the disk.** After each step the file is read again and must hold what it held before that change (or
  be gone, if the change made it), as `undo <line>` judges it. A step the disk does not bear out stops the rest: the
  answer says NOT all undone and at which line, and what each file held is in `OLD`.
- **One line says it.** `undo-run <program> run-<n>`, after the steps' own lines. So a run's undoing is itself in
  the record and is what `runs` reads, and each of its steps can be undone.
- What a run did that is not a change of a file is not undone, and the answer counts it: bytes that went to another
  machine, what a program's own files hold (docs/own-files.md: no versions), a yes it was given.
- Sixty-four changes at most in one `undo run`. A run that changed more is refused with the number, and is put back
  by line. A bound that is said, not a loop over a record of any length inside the kernel.

The answer is JSON (`undo-run.v1`): the run, its program, how many changes were put back of how many, how many of its
lines are not changes of a file; a refusal names its rule and, for a file changed since, each file and its line.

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
- `undo <line>` is not changed by this: an owner's or the console's, and an ask under any other key (section 9).

## 6. How it is built

- **The field.** `ledger.record_add` writes twelve fields. The kernel has "the run now" (`disk.run_at`: 0 the shell
  is the one acting, -1 a run with no line yet, else its number), set where a program's block is entered
  (`run.enter`) and where a line is written for a program (`stop`, `note_program`), cleared where it is left, and kept
  in the program's entry between (`table.run_of`). `undo` and `tests/checklog.py` take eleven fields or twelve, and
  thirteen since a lent key's lines name its token (docs/lending.md, section 14).
- **`runs` and `undo run`** are `src/runs.cho`: one pass over the record for either. `undo run` calls `undo.back`,
  which is `undo <line>` made to be called, and to be asked without doing.
- **`undo:`** is a grant's kind of its own in `src/keys.cho` (8), which `covers` does not read: it lends no reading
  and no writing.
- The shell gives `undo ...` and `runs ...` to `runs.command`; an agent's session, which otherwise runs only
  programs, is let through to it.

## 7. What it is not

- **Not all at once.** `undo run` is many steps. A power cut in the middle leaves some files back and some not; the
  record says which, and the rest is put back by line: `undo run` again refuses, since the files already back no
  longer hold what the run left. Argued, not tried.
- **Not the question.** The record has the program's name, not its line: a line can be long, and what a person
  asked a model is theirs to keep off a card. `programs` has the line while the run is alive.
- **Not fast on a long record.** One pass, every time. An index is not built until it is measured to be needed.
- **Not a judgment.** `runs` reports; whether a run was wrong is a supervisor's to say (step C).
- **Not for runs before this.** Old lines belong to no run.

## 8. Decided here, for the owner to overrule

1. **A twelfth field** and not a mark inside an old one: every reader of the record changes once, by one field, and no
   old line changes meaning.
2. **The run's number is its first line's number**: nothing to keep across a restart, at the cost of numbers that are
   not 1, 2, 3.
3. **No line of its own for a run.** The first design gave each run a `run` line. It doubled the record for every
   `write` typed at the shell and moved every line number the suites and people had learnt; the program's name in the
   field says the same with no line.
4. **`undo run` is all or nothing at the check**, and never forces: there is no `--force` that loses a later change.
5. **An agent undoes its own runs with no ask** (decision 5 of docs/independent.md, proposed there).
6. **The program's name and not its line** in the record.

## 9. As built (0.0.88)

**Shown** (`./runs.sh`, 21 checks, QEMU's virt machine, native backend; the model is `tests/model.py`; KEYS.TXT has
an agent's key granted `WORK` and a supervisor's key granted `undo:WORK` and nothing else; the record begins with a
line of eleven fields made by Python):

- four runs, each numbered by its first line, which names its program; every line a program caused carries its run,
  and a `copy` the owner typed while the first was alive carries none;
- `runs` gives the first run its key and role, four changes of three files, what it read, one refusal, its
  connections; an agent's key is given its own runs and not the owner's; `--lines` gives the lines as objects;
- the supervisor is refused a run that also wrote outside `WORK`, the agent another key's run: nothing changed;
- a file of a run removed by hand afterwards: `undo run` names it and touches nothing of the run;
- the agent puts its own run back, four changes, the latest first: two files gone and one holding what it held, read
  by mtools; a second time, refused; the supervisor puts back the agent's other run under `WORK`, recorded under the
  supervisor's key;
- a program that stays is a run from its `start` line; alive it is refused, after `end` it is done;
- `asks` has no line at any point and no line of the record is an ask: asks that reached a person, 0;
- the kernel and `tests/checklog.py` find the chain whole across the old line and the new; `fsck` finds nothing.

`./undo.sh` 12, `./writes.sh` 25, `./model.sh` 31, `./asks.sh` 19, `./demo1.sh` 10 and `./agentic.sh` (fourteen and
none) hold with it, their record lines where they were.

**Put right with it.** A refused write was recorded under its draft's name; it has the name that was asked
(`table.refuse`). The injection suite's line for property 5 reads that name.

**Not done, and said so:**

- `undo <line>` under an agent's key is still an ask (`asks.gate`); only `undo run` has the rule of section 5.
- A run's undoing that is itself undone still shows the run as `undone`.
- The chain is not checked again by `runs`: it says what the kernel found at its start.
- Not on a real board, no real model, the LLVM backend by CI only. On the board the record has thousands of lines
  and `runs` reads them all: not measured.
- The code that held a write for a yes (`asks.held`, `take`) is still unreached; it waits for step B.
