# A change can be put back: `undo`

> **Status: built in QEMU (2026-12-02, 0.0.74).** The second part of #108 (epic #105), after docs/refused.md: undo as an
> operation over what the board already keeps. Not yet: a model's tools that change things, the undo of a whole run, and
> the changes that cannot be undone (they wait for a person's yes, #109).

## 1. What there was

Every write over a file keeps what was there (`OLD/0000000N.V`), and the record (`LOG.TXT`) has a line for each change:
who, what, to what, which version it left, and the SHA-256 of what was written (docs/permissions.md). Putting a change
back was done by hand: read the record, find the version, `remove`, `copy`. An agent that may change things is only
safe to let run if putting back is one line, and cannot itself lose anything.

## 2. `undo <line>`

The line is the record's number for the change.

| the line is | undo |
|---|---|
| `write`, `put`, `copy` over a file (it left a version) | the file holds what the version holds |
| `write`, `put`, `copy` of a new name (no version) | the name is gone |
| `remove` | the file is back, from the version |
| `move` | the file has the name it had |
| anything else (`net`, `start`, `approve`, `purge`, `undo`) | nothing, and it says why: bytes sent cannot be taken back; a yes is taken back with `approve --no`; a version given up is gone |

Three rules:

- **A later change is never lost.** A written file is put back only while it still holds what that line wrote (its
  SHA-256, taken now, is the line's). If something changed it since, undo refuses and says to undo the later line first.
  A removed file is put back only while its name is free.
- **Undo is a change like any other.** It is made by the shell's own `remove` and `copy`: what is taken away goes to
  `OLD`, each step is a line of the record, and a line `undo <target> line-N` follows them. So an undo can be undone
  (its lines, the later first), and nothing undo does is outside the record.
- **Judged by the disk.** After the steps the file is read again: it must hold the version's bytes (or be gone). If it
  does not, undo says NOT undone, and what the file held is in `OLD`.

An owner's key or the console. What the shell will not remove (the kernel's names, a program's own files, what only the
console changes) undo does not remove either: the refusal is the shell's.

## 3. Measured (`./undo.sh`, QEMU's virt machine, 12 checks; CI runs it on both backends)

A file made, written over, 100,000 bytes removed, a copy made; then:

- undo of the first write is refused (the second would be lost); undo of the second: the file reads `one`;
- undo of the removal: the 100,000 bytes are back, compared byte for byte by another tool; undone again, refused;
- undo of the copy: the name is gone;
- the undo of the write, undone (two lines, the later first): the file is gone, then reads `two`, as mtools reads it;
- a line that is none, one that is no change of a file, no number: said; `LOG.TXT` cannot be removed;
- after `purge 1`, the undo that needs that version changes nothing and says it was given up;
- the record has each undo with the line it undid; tests/checklog.py finds its chain whole and the files holding what
  their last lines say; `fsck` finds nothing wrong.

## 4. What it is not

- **Not one step.** Putting an overwritten file back is a `remove` and then a `copy`. Between the two the name is
  missing; a power cut there leaves both contents in `OLD` and the record saying which. It was argued, not tried.
- **Not a whole run** (since 0.0.88 `undo run <n>` is: docs/runs.md). `undo` takes one line. Undoing everything a key did since a time is the record read backwards
  with this operation; it is not built.
- **Not for programs or models.** No call of a program undoes anything, and `agent` still has no tool that changes
  anything. This is the ground for lifting that (#108): what such a tool changes is then undoable by construction.
- **Not for what leaves the board**, and not for a program's own files (docs/own-files.md), which have no versions.
- **It costs disk**: an undo keeps what it takes away. Nothing is purged by itself.
- A directory made (`mkdir`) is not undone. Not on a real board.
