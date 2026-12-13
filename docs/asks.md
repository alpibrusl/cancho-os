# A yes that is waited for

> **Status: built in QEMU (2026-12-02, 0.0.75), both backends; not on a real board.** Sections 1 to 5 are the design,
> written before the code; section 6 is what was measured. The first
> slice of #109 (epic #105). Not the signed token of #59: who may say yes is, here, an owner's key the board knows or
> the console. The design keeps that one question apart so that a token can answer it later.
>
> **Since 0.0.89 an answer can be lent** to an agent's key or to a program (`answer:<kind>:<path>`,
> docs/answers.md): where this document says "an owner", read "an owner, or whoever was lent that answer".

## 1. What there is today

What only a person may do is done at the serial console: `purge` answers an owner's key over SSH "taken at the serial
console only", and an agent's key is refused everything that is not a tool. That is safe, and it stops an agent's work
until someone walks to a cable. Nothing is asked, nothing waits, and whoever was refused is not told that a person
could have said yes.

## 2. The shape

- **An ask is a thing of its own.** A line that needs a person's yes is not refused: it becomes an ask, numbered, with
  the key that asked and the line exactly as typed. The command ends at once with `asked: 3`, and exit status 75 (try
  again later), which a loop can tell from a refusal.
- **Nothing is asked of a person in the middle of a command.** The asker runs the same line again. While no one has
  answered it says `still waiting`; after a no, that an owner said no; after a yes, it runs.
- **A yes is to that line, from that key, once, for ten minutes.** The first run of the same line by the same key
  after the yes uses it up. A second run is a new ask. A yes not used in ten minutes is over.
- **A yes is someone else's.** `yes 3` is taken from an owner's key that is not the key that asked, or from the
  console. So an owner's own ask needs another owner or the console (which is what it needed before), and an agent's
  needs any owner. An agent's key and a reader's cannot say yes, list asks, or say no; and no call of a program reaches
  any of this: there is no path from a program's output to a yes.
- **It is in the record**: `ask`, `yes` or `no`, each under the key that gave it, then the lines of what was done,
  under the key that did it.

## 3. What can be asked, in this slice

| the line | by | before |
|---|---|---|
| `purge <number>` (a version given up for good) | an owner's key over SSH, an agent's key | the console only |
| `undo <line>` (docs/undo.md) | an agent's key | an owner's key or the console (they still need no ask) |
| `install <path> <sha256>` (docs/build.md, section 9; since 0.0.76) | an agent's key | an owner's key or the console (they still need no ask) |


(`take`, a model's write held for a yes, was asked from 0.0.82 to 0.0.84; its code was removed in 0.0.89.)

They run, once the yes is there, as the line would at the console, and the record's lines for what they change carry the
asker's key and role. Nothing else is askable yet: a line of any other kind typed by an agent's key is refused as
before. `approve` is the next (it needs its own check of who is asking taken out of it).

## 4. The commands

```
agent$ ssh board purge 2
asked: 1. `purge 2` waits for a yes from an owner (`yes 1`, by another key or at the console); run it again then
owner$ ssh board asks
1 waiting key:8f3a12c4e0b19d77 agent: purge 2
owner$ ssh board yes 1
yes to ask 1: `purge 2`, once, for ten minutes
agent$ ssh board purge 2
purged: OLD/00000002.V, 25 clusters given back
agent$ ssh board purge 2
asked: 2. ...
```

`no <number>` refuses one; the asker is told at its next run, and the ask is gone.

## 5. Where it is kept

In the kernel's memory, eight asks at most (a ninth is told so): the number, its state, the key, when it was answered,
and the line (96 bytes; a longer line cannot be asked). Not on the disk: a restart forgets what was waiting and every
yes that was not used, which is the safe way for a yes to end. The record keeps what was asked and answered.

## 6. Measured (`./asks.sh`, QEMU's virt machine, 19 checks; CI runs it on both backends)

Four keys over SSH (an owner's, a second owner's, an agent's, a reader's) and the console; three files removed first, so
three versions are kept.

- An agent's `purge 1` is not refused: `asked: 1`, status 75. Again: still waiting, no second ask.
- An agent's key and a reader's cannot say yes or list what waits (status 126); a reader's asks nothing.
- An owner's `asks` shows the number, the key, that it is an agent's, and the line exactly. Until the yes, `versions`
  has all three.
- After `yes 1` the agent's same line runs: the version is given up. The same line again is a new ask, and so is
  another line: the yes was for once and for that line.
- `no 2`: the asker is told at its next run, with status 1, and nothing was given up.
- An owner's own `purge 2` is asked; its own `yes` is refused; the second owner's is taken, and the line runs.
- An agent's `undo` of an owner's removal is asked, answered at the console, and runs: the file is back, read by
  mtools. A line that is not askable (`remove`) is refused to the agent as before.
- The record has who asked, who said yes or no, and for what; the two owners' keys in ask 4 are different keys; what
  was done is under the key that did it. tests/checklog.py finds the chain whole; `fsck` finds nothing wrong.

**What the suite found.** A line run after a yes was run "as the console's would be", and the record said the console
had done it: the agent's purge had no key on it. Who did a thing and who allowed it are now two lines with two names
(`files.command`).

The ten minutes, the ninth ask and a restart in between are measured by `attacks.sh` (docs/attacks.md, 2026-12-13), and so
are two things decided there: a line with a byte that is not printable is not asked, and a number is not used twice on a
card.

## 7. What this is not

- **Not a person, proven.** Whoever holds an owner's key can say yes; an agent run with its owner's key is an owner.
  The rule that a yes is another key's stops one key from asking and answering, not one person's two keys or two
  agents. A key the board knows as a person's, and a yes signed away from the board, are #59.
- **Not a wait inside a program.** A program's call is not made to wait for a person; only a line of the shell is asked.
  A model's tool that changes something (#108) will end with "asked" the same way.
- **Not shown with what it costs.** `asks` shows the line; it does not yet say what `purge 2` would give up (which file's
  version, how many bytes), which a person should see before the yes.
- Nobody is told that an ask is waiting: an owner looks (`asks`). Not on a real board.
