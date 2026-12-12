# An answer that is lent: a key's, or a program's

> **Status: built in QEMU (2026-12-04, 0.0.89), native backend; the LLVM backend is CI's; not on a real board.**
> Steps B and C of docs/independent.md, for the epic #105 and #109. Sections 1 to 7 are the design, written before the
> code and corrected where building it changed it: 1 is what there was; 2 the grant; 3 the supervisor program; 4 who
> may; 5 how it is built; 6 what it is not; 7 what is decided here for the owner to overrule. Section 8 is what was
> measured.

## 1. What there was

Three lines are asked and not refused (docs/asks.md): `purge <number>`, an agent's `undo <line>`, an agent's
`install <path> <sha256>`. Each waits for `yes <number>` from an owner's key that is not the asker's, or from the
console. So every one of them waits for a person, and an agent that is told "asked: 3" can only try again later.

Since 0.0.88 a key can be lent `undo:<path>` and puts back whole runs with nobody asked (docs/runs.md). What is left
is what cannot be put back (`purge`, `install`) and a single line of another key's.

## 2. `answer:<kind>:<path>`

A word of a line of `KEYS.TXT`, beside `read:` and `write:`:

```
agent ssh-ed25519 AAAA... answer:undo:WORK answer:purge:WORK
```

- **`<kind>`** is `undo`, `purge` or `install`: the three lines that can be asked. One word lends one kind.
- **`<path>`** is a directory or one file, never empty: the whole disk is not lent in one word.
- **What an ask is about** is one path, and the grant covers it or does not:

  | the ask | is about |
  |---|---|
  | `undo <line>` | the file that line of the record changed |
  | `purge <number>` | the file that version was a version of (the line of the record that left it) |
  | `install <path> <sha256>` | `<path>` |

  An ask whose path cannot be found in the record is no lent answer's: it waits for an owner.
- **It lends the answer and nothing else.** It gives no reading and no writing; `asks` shows such a key only the asks
  it may answer.

Three rules, from docs/independent.md:

1. **Never the key that asked.** As for an owner today.
2. **Narrower than whoever lent it.** `KEYS.TXT` is written by an owner or at the console, so today the lender holds
   everything. When a key lends a key (step F), an `answer:` is passed on only by a key that holds it, for the same
   path or one under it.
3. **The record has who answered**: `yes` or `no`, `ask-<number>`, under the key that gave it, with its role.

## 3. A program that answers

A key that answers is still someone who has to look. The first supervisor is a program file with a row
(docs/manifest.md), lent the answer by a line of `KEYS.TXT` that names it where a key's line has its key:

```
program GUARD.ELF read:WORK answer:undo:WORK
```

- **When.** At the moment an ask is made, the kernel looks for the first `program` line whose `answer:` covers it,
  and runs that file once, before the asker is answered.
- **What it is given.** Its arguments, and nothing on its input:
  `GUARD.ELF <kind> <path> <asker's key, sixteen digits> <asker's role> <ask's number>`.
- **What it may read to decide** is what its line lends with `read:`, and never more than its row says. Its line may
  hold `read:` and `answer:` words only: a line with any other word lends nothing at all.
- **Its answer is how it ends**: 0 is yes, 2 is no, anything else is no answer and the ask waits for an owner as
  before. 1 is what a program that trapped or ran out of memory ends with, so a program that failed has not
  answered. What it prints goes to the asker: it is the reason.
- **It has two seconds.** The kernel gives it its turns and does nothing else meanwhile; a program that has not
  ended by then, or that waits for the network, is ended and has not answered.
- **Only an approved file answers.** The file must have a row, the two approved as they are now, and the row must
  change no file and reach no network. A file with no row runs for a person (lent nothing), but it is not asked: a
  key that may write the top directory could put one there.
- **After a yes the line runs at once**, in the same command, under the asker's key: the asker does not run it again.
  After a no it is told so, with status 1.
- **In the record**: `yes` or `no`, `ask-<number>`, by `kernel`, with the program's name where a change has the name
  it came from. Which bytes that name was is the last `approve` line of that name: a file changed since does not run.
  The lines the program causes itself (what it read, what it was refused) carry its run, `GUARD.ELF:<number>`, an
  agent's role, and a key of sixteen zeros: no key is the one acting.

A model can supervise with the grant of section 2 on its key. That is the owner's risk to take per key
(docs/independent.md, decision 3).

## 4. Who may

| | `asks` | `yes`, `no` |
|---|---|---|
| the console, an owner's key | all | any ask but its own |
| a key lent `answer:<kind>:<path>` | the asks it may answer | those, but never its own |
| a program lent it | is not asked for a list | one ask, when it is made |
| any other agent's key, a reader's | no (status 126, as before) | no |

A `yes` or `no` from a key that was lent an answer, for an ask that answer does not cover, is refused with status
126 and is a line of the record (`refused-answer`).

## 5. How it is built

- **`src/keys.cho`**: `answer:undo:`, `answer:purge:`, `answer:install:` are kinds 9, 10 and 11 of a grant, which
  `covers` does not read. `keys.answers(gr, kind, path)` is the one question. `keys.supervisor(text, kind, path,
  ...)` finds the `program` line and gives back the file's name and its `read:` grants. A `program` line is not a
  key and is not counted as a line that could not be read.
- **`src/runs.cho`**: one pass over the record finds what an `undo` or a `purge` is about.
- **`src/asks.cho`**: an ask keeps who answered it. `answer` takes an agent's key that holds an `answer:`. `gate`
  answers 2 when it has just made an ask, and says nothing yet.
- **`src/answers.cho`** (new) stands between the shell and `asks.gate`: for a new ask it finds the supervisor, checks
  its approval and its row, runs it as a line's program is run (`run.hosted`) with the role of an agent, no key, and
  the grants of its line, reads how it ended, and gives the answer to `asks`. With no supervisor, or none that
  answered, it says what `asks.gate` said before. `run.finish` gives the program its turns until it ends.
- The kernel's one call of `asks.gate` becomes one call of `answers.gate`.

## 6. What it is not

- **Not a judgement of the supervisor's code.** A person approved its row, not its rule. A supervisor that says yes
  to everything in its path is as wide as its path.
- **Not a wait for a program.** The supervisor has two seconds, in which the board answers nobody else: one ask
  is one pause of every session. A rule that needs longer is not a rule for this.
- **Not a chain.** A supervisor's own lines are never asked: it changes nothing. Supervisors of supervisors are step F.
- **Not a budget** (#111): nothing counts how many asks a program answered.
- **`take`** (a model's write held for a yes, docs/agent-write.md) is not lent: nothing has made that ask since
  0.0.85, and its code is removed here.
- Still in memory, eight asks, forgotten at a restart (docs/asks.md, section 5).

## 7. Decided here, for the owner to overrule

1. **The lending is a line of `KEYS.TXT`**, for a program as for a key: one file says who holds what.
2. **A supervisor reads and decides; it never changes or connects.** A row that does either is not asked.
3. **A file with no row is not asked**, though it runs for a person.
4. **A supervisor that fails has not answered**, and the ask waits for an owner, who sees it in `asks`. The design
   first had a failure as a no; but 1 is also what the kernel answers when there is no block of memory to run the
   program in, and a no that nobody gave is worse than a wait.
5. **Yes runs the line at once.** The asker's loop does not have to come back.
6. **The first `program` line that covers an ask is the one asked**, and only that one.
7. **`take` is removed.**

## 8. As built (0.0.89)

**Shown** (`./answers.sh`, 20 checks, QEMU's virt machine, native backend; `KEYS.TXT` has an agent's key granted
`WORK`, a second agent's key lent `answer:purge:WORK`, and `program GUARD.ELF read:WORK answer:undo:WORK`; the
program is `tests/loaded/guard.cho`, built `--program`, its row the compiler's: `args`, `clock`, `fs_read ""`,
`io_write`). An owner removes files; the agent asks to put them back and to give versions up.

- Before anyone approved the program it is not asked, and the ask waits for an owner with status 75, as before.
- Approved, it is asked when the ask is made. Yes: the file is back in the same command, status 0, and the asker ran
  the line once. No, for a name its rule keeps, and for everything while a file it reads is there: the asker is told
  it was the program, status 1, and nothing changed.
- A program that traps, and one that computes for a minute, have not answered: the asker is told how it ended, the
  ask waits, the next command of that session runs, and `programs` has no program left.
- An ask about a file at the top, which no line covers, runs no program.
- The key lent `answer:purge:WORK` is shown one ask of the five that wait, and what it is about; its yes is taken
  and the asker's `purge` then runs. Its yes to an `undo` and to a `purge` outside `WORK` are refused with 126, each
  a `refused-answer` line of the record; it cannot answer its own ask. An agent's key lent nothing is told what it
  was told before.
- The yes to the program taken back (`approve --no`), it is not asked again.
- The record: each answer of the program by `kernel` with `GUARD.ELF` beside it; the key's answer under that key;
  what a yes let run under the asker's key; and the program's own lines under its run, an agent's role and a key of
  zeros, among them one `refused-read ELSE.TXT` for every time it ran: it tries, each time, to open a file its line
  does not lend. Another implementation finds the chain whole; `fsck` finds nothing wrong.
- **Of twelve asks, five were answered with no person**: four by the program, one by the key.

`tests/keys_test.cho` has the words and the `program` line with no disk under them (two tests of fifteen).
`./asks.sh` holds its nineteen: nothing changed for a key that was lent no answer.

**What building it changed.** A program file never ends in its first turn: reading and hashing it uses the turn
up, and the program is away when it first calls the kernel. So "one turn" became two seconds of turns
(`run.finish`). And a failure is no answer, not a no (decision 4).

**Not done, and said so:**

- **`asks <number>`** says what an ask is about, and not what a yes would cost (which version, how many bytes).
- **Nobody is told** that an ask waits or that a supervisor broke: an owner looks (`asks`).
- **The two seconds were not measured** against a real rule on a real board; in QEMU the test program answers well
  inside them. While they last no other session is answered.
- **A model as supervisor** (a key with `answer:`, run by a model's loop) is what section 2 allows and was shown only
  with a key typed by a script.
- `install` with a lent answer was not run: the grant is read by the same code as the other two and has a unit test.
  *Run since (2026-12-12), and wrong for `try`, which the same grant answers: the path was read from the line's eighth
  byte, after `install `, so an ask to `try HOMEWORK/N.IMG` was taken to be about `WORK/N.IMG`, and the one it was lent was not
  shown. It is read after the word now; `answers.sh` has both.*
- Not on a real board; the LLVM backend by CI only.
