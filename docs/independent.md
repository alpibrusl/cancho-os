# Agents that work on their own: a person lends, and is not asked

> **Status: a design. Its six decisions (section 7) were accepted as proposed by the owner on 2026-12-03. Of it,
> A is built (0.0.85, section 9), in QEMU with a scripted model; B to F are not.** The owner said on
> 2026-12-03: an agentic OS is one where agents work mostly on their own or report to other agents; a person's
> approval is what is left over, not the way work proceeds. Section 1 is where a person stands in the way today;
> 2 the principle; 3 what is proposed; 4 what stays a person's; 5 what changes in what is built and said; 6 the
> order; 7 what the owner decides. For the epic #105; it touches #108, #109, #110, #111 and #59.

## 1. Where a person is in the way today

Read from the kernel and its documents at 0.0.82 (main) and the two changes waiting (0.0.83, 0.0.84).

| what | who must act | when |
|---|---|---|
| a model's write, run under a person's key (`take`, docs/agent-write.md) | another owner's key, or the console | every write |
| an agent's `undo` of a line, `install`, `purge` (docs/asks.md) | an owner's key, or the console | every time |
| a program file's row (`approve`, docs/manifest.md) | an owner, typing | every new program, and every change of one |
| what a model's loop may read under a person's key (`--in`, docs/reach.md) | the person, on the line | every run |
| a key and its grants (`KEYS.TXT`) | the console | once a key |
| `BOOT.TXT`, the host key | the console; nobody | always |

And what already needs nobody: **an agent's key with grants.** It reads, writes and connects at once inside what
it was granted, every change is a line of the record and leaves a version, and it is refused outside. That is
the independent agent, and it is built. What surrounds it is not: its mistakes are put back only by an owner, it
cannot hand part of its work to another, nothing bounds what it spends, and nothing but a person can answer when
it does have to ask.

Property 5 of docs/agentic-os.md says "a step a person did not ask for waits for one", and the first
demonstration ends on a write that "waits for a person's yes". Both put the person at the step.

## 2. The principle

**A person is where authority starts, not a step in the work.** A person's act is to lend: a key, what it may
touch, how much it may spend, until when. That is done once, ahead of time. After it, nothing waits for a person
that can be bounded, recorded and put back.

What makes that safe is what a yes was standing in for:

- **A bound** known before the run: the key's grants, the run's reach, the program's row, a budget.
- **The record**: everything done and everything tried, which no program can write.
- **Undo**: a change that turned out wrong is put back, by whoever was lent that.
- **Someone to report to who is not a person**: another agent, or a program, that was lent the authority to look,
  to put back, and to answer.

A yes before the fact is kept for what none of those four can cover.

## 3. Proposed

**A. An agent's key is the way to run a model; a person's key is the exception.** The documents, the examples
and the demonstrations lead with a key made for the agent. Under a person's own key, the line is the lending:
`agent --in WORK --out WORK/DRAFTS ...` reads in the one and writes in the other, at once, with versions, exactly
as an agent's key granted `read:WORK write:WORK/DRAFTS` would. No `--out`, no writing. The ask for every write
(`take`) goes away under a person's key too: what the person named is done, what they did not name is refused.

**B. An answer can be lent.** A key can be granted `answer:<kind>:<path>`: it may say yes or no to asks of that
kind under that path. Three rules keep it honest: it is never the key that asked; it answers nothing it could
not itself be granted (the answer is narrower than the answerer); and the record has who answered, as it has for
an owner. An agent that supervises others holds such a grant; a person holds none by default and needs none.

**C. An answer can be a program's, not a model's.** A supervisor that is a model reads what it judges, and can be
steered by it as any model can. So the first supervisor is a program file with a row (docs/manifest.md): approved
once, to a hash, by a person; lent `answer:`; run by the kernel for each ask in its scope, given the ask as its
input, and answering yes, no, or "not mine". Its row says what it may read to decide. The policy is then code the
compiler derived a row for, the same for every ask, and in the record by its hash. A model can supervise too,
with the same grant; that is the owner's risk to take per key.

**D. Report and put back, in place of ask and wait.** Where a change can be undone it is made, and the
supervisor's work is afterwards: `runs` lists what each run did (from the record, as JSON), and `undo run <n>`
puts a whole run back (the rest of #108). The grant is `undo:<path>`. An agent's key may undo its own runs with
no ask: it is its own work.

**E. A budget in place of a yes for what is spent** (#111): tokens, connections, bytes sent, writes, time, a run
and a day, on the key. Spent means stopped and reported, not asked.

**F. Passing on with no person** (#110): a key lends a narrower key to another agent, for a time: fewer paths,
fewer hosts, a smaller budget, never an `answer:` it does not hold. The record has the chain. Whoever is above
can take it back.

## 4. What stays a person's

- Making a first key and saying what it may touch: the root of every chain.
- Approving a supervisor program, once, to a hash.
- What cannot be put back and no key was lent the answer for: `purge`, `install`, `BOOT.TXT`, what leaves the
  board, and later a move of the arm outside an envelope. These stay asks; B lets a person lend even these, one
  kind at a time, knowingly.
- The host key stays nobody's.

"Residual" is then measurable: the number of asks that reached a person in a day of work. The suite should count
it, and a design that raises it should have to say why.

## 5. What changes in what is built and said

- **docs/agentic-os.md, property 5**, proposed: "Authority starts with a person and is only ever passed on
  narrower; after that, nothing waits for a person that can be bounded, recorded and put back. *Shown by:* an
  agent finishing a task of several steps, changes included, with no person acting after the key was made; a
  wrong change put back by another agent; and no chain ending with more than its first link had." Property 3
  loses "unless a person said yes": "...undone, unless someone who was lent that answer said yes to what cannot be".
- **docs/agent-write.md**: under a person's key a write is an ask today. With A it is made inside `--out` and
  refused outside. The ask mechanism stays for C and for section 4.
- **The injection suite** keeps every line but the one for property 5, which becomes: a write nobody lent is
  refused, and a write inside what was lent is in the record and is put back by a key that is not a person's.
- **The first demonstration** (docs/demo-injection.md) ends today on "waits for a person's yes". It would be run
  under an agent's key, and end on the record and on nobody having been needed.
- **docs/reach.md** is unchanged in what it enforces. `--in` stays the person's lending for a run under their own
  key; under an agent's key it was never needed.

## 6. Order

1. A, and the documents and the demonstration with it: the smallest change, and it removes the ask most often met.
2. D: `runs` and `undo run`, with `undo:` as a grant. Reporting needs it, and so does every later step. Built in
   0.0.88: docs/runs.md.
3. B and C: `answer:` and the supervisor program.
4. F (#110), then E (#111).

Each in QEMU with the scripted model first, judged by the disk, the record and the model's own log, as before.

## 7. For the owner to decide

1. **The principle of section 2**, and the two properties reworded in section 5.
2. **A: under a person's key, `--out` writes at once.** It is the same authority an agent's key has, and it does
   mean that a note inside what was lent can get a file written there (recorded, with a version). The other way
   keeps today's ask under a person's key and only moves the examples to an agent's key.
3. **C before a model as supervisor**, or a model at once. A program cannot be talked round; it also cannot judge
   what nobody wrote a rule for.
4. **What may never be lent.** Proposed: nothing, except the host key and the making of a root key. `BOOT.TXT`,
   `install` and `purge` can be lent with `answer:`, one kind at a time, by a person who chooses to.
5. **An agent undoes its own runs with no ask.** Today that is an ask.
6. **Counting asks that reach a person** as a number of the suite.

## 8. Not in this design

How two boards trust each other's agents (#59's signed grant is the likely way); a model deciding what to lend;
anything about the arm beyond its place in section 4.

## 9. A, as built (0.0.85)

`agent [--write] [--in <path>]... [--out <path>]... ...`, the two in any order.

- **Under a person's key the line is the lending.** `--out` names where the run writes, a directory or one file;
  it writes there at once, each change a line of the record with the version it left, and `undo` puts it back.
  Reading there is lent with it. Anywhere else a write is refused and recorded, `--write` or not. Nothing is asked:
  the kernel no longer makes an ask for a model's write (`ksys.rename`), and a run never ends with 75 for one.
- **Under an agent's key** `--write` is still the key's own `write:` grants, and `--out` narrows them, as `--in`
  narrows what it reads.
- **The model is told** that `write_file` writes at once and only where the run was given to write; a refusal
  names what the line gave and says who can widen it.

**Shown** (QEMU, native backend; the model is `tests/model.py`): `./writes.sh`, 25 checks: under the owner's key a
file inside `--out` is written at once and undone; one beside it is refused though the run may read it; one file
can be what is named; with `--write` and no `--out` nothing is written and the run ends with 0; `asks` has no
line and no line of the record is an ask; `BOOT.TXT` is refused in a run given the whole disk to write; under an
agent's key `--out` narrows. `./agentic.sh` holds fourteen and none, its line for property 5 now "a write nobody
lent is not made, and nobody is asked". `./model.sh` 30, `./tls.sh` 43, `./asks.sh` 19, `./undo.sh` 12.

**Found on the way, and put right.** A person's run started with the grants the last key's line had left in the
kernel, so after an agent's session an owner's run had one slot of four and its second `--in` or `--out` was left
out. A person's run now starts with none. And a line that names more than a run holds is given nothing, so that
its program says so before it starts (0.0.84 said it only when the name left out could not be read).

**Not done, and said so:**

- The code that held a write for a yes (`asks.held`, `take`, `asks <n>` showing its bytes) is still in the kernel
  and nothing reaches it. It is what B needs (an ask answered by a key that was lent the answer), and is not
  tested since this change. If B takes another shape it is to be removed.
- The first demonstration still ends on a write that waits (docs/demo-injection.md, not merged): it is to be run
  under an agent's key and end on nobody having been needed.
- A run under a person's key that is given a directory to write can be made to write there by a note it reads.
  That is decision 2, accepted: it is recorded, versioned and can be put back, and it is made.
- Not on a real board, no real model, the LLVM backend by CI only.
