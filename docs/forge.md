# Where Forge's companies live

> **Status: a design. Its five decisions (section 6) were accepted as proposed by the owner on 2026-12-03. Nothing of
> it is built or measured.** The owner
> said on 2026-12-03 that cancho-os should be where cancho-forge's companies live. Section 1 is what Forge is, as
> read; 2 why this kernel is its place; 3 what is in the way; 4 four steps; 5 the first step in full; 6 what the
> owner decides. **Read for it:** cancho-forge at `bee8a9c`: `README.md`, and of `docs/` the headings of
> `roadmap.md`, `autonomy.md` (sections 1 and 2 whole), `isolation.md` (sections 3 and 5, layers 0 and 4 whole),
> `worker-contract.md` (sections 1 and 12.1 whole). **Not read:** Forge's sources, and the rest of its documents.
> Where this and Forge's code disagree, the code is right. It stands beside docs/independent.md (a person lends
> and is not asked), which it needs.

## 1. What Forge is

An agent-run software company that can be audited. The runtime keeps state, budgets, approvals and evidence; a
worker (cancho-code, a tool runner, a gate runner) proposes and executes. Its rules, in its own words: a worker
cannot accept its own work; authority is a capability, not a request; one append-only journal; loops and workers
stop. Its direction (`autonomy.md`): "merge authority comes from evidence, not from a person", with one thing a
person looks at, a demonstration at the end.

A worker is an executable Forge starts as a child process, once a call: one JSON request in, one JSON response
out, a deadline, a bound on its output, an empty environment, a directory of its own. What the worker may touch is
*told* to it; `isolation.md` says so and lists what follows (its threats T-a to T-h): a worker with tools can read
the held-out audit, write the journal, reach any host, read the key, and exhaust the machine, because it runs as
the operator on a general system. Its answer is a ladder of layers, most of them designed and not built: a
hostile-worker suite, a launcher that confines, images by digest, other machines.

## 2. Why here

docs/permissions.md already says it: the kernel gives the mechanism (keys, grants, versions, the record, the
step of approval) and Forge the policy (which company is given what). Line by line:

| Forge wants | on a general system | here |
|---|---|---|
| a worker held to its directory (T-a, T-b, T-h8) | told, or a launcher to be built | a key's `read:` and `write:` grants, and a run's reach, held by the kernel for every name |
| the network held to the model's host (T-c) | `net_out("")`, unbounded | `net:<host>:<port>` on the key; every connection a line of the record |
| the key kept from code the model wrote (T-d) | a file mode | a secret reaches a program as its input and no file (docs/tls.md); sealed storage is designed (PR 137) |
| generated code that is run, confined (T-e) | closed for tests only | a program file runs under an approved row, kept apart by the processor (docs/loaded-programs.md) |
| limits on what is spent (T-f) | a deadline and an output cap | a deadline, and a block of memory a program; budgets are #111, not built |
| a worker that cannot lie about what it did (T-g) | Forge re-runs the check | the same, and the record of what was read, written, refused and connected to is the kernel's, not the worker's |
| evidence, and putting back | artifacts Forge hashed | versions of every change, `undo` |

The hostile-worker suite (H1 to H8) is, here, close to what `./agentic.sh`, `./agents.sh` and `./netout.sh`
already check. And the supervisor that docs/independent.md asks for, something that answers and is not a
person, is what Forge is: it accepts on a check it ran itself.

## 3. What is in the way

1. **A program cannot start a program** (#110). Forge is a dispatcher that starts workers, waits with a deadline,
   and kills. The table has four entries.
2. **Forge and cancho-code are hosted programs.** They use `Exec`, process channels and a general file system.
   This kernel lends `Fs`, `Io`, `Out`, `Clock` and `Args` to a program, and no way to start another.
3. **The compiler on the board** answers `check` and `authority` for small programs only (docs/compile.md), in
   QEMU. A builder needs `build` and `test`. The Pi 4 computes slowly and answers nothing while a built-in
   program computes (#114).
4. **Repositories.** There is no git here. Forge has a path for cancho's own version control; whether that
   builds for this target is not known.
5. **Budgets** (#111) and **answers that are lent** (docs/independent.md, B and C) are not built.
6. **The disk** is FAT on a card: long names are built; whether its renames and its ordering under a crash meet
   what Forge's journal asks is not known. Forge tests a killed process, not a power loss, and so does this.

## 4. Four steps

| | what | Forge is | needs here |
|---|---|---|---|
| 1 | **A board is a worker host.** Forge sends a step to the board over SSH under a key made for that company; the board's kernel confines it; Forge checks the result on its own side. | on Linux | nothing new in the kernel; a worker binding in Forge |
| 2 | **Forge answers the board's asks.** What a step cannot do alone is an ask, and Forge's key, lent `answer:`, says yes or no from a check it ran. | on Linux | docs/independent.md B, D |
| 3 | **The dispatcher is a program of the board.** Forge's state and journal on the card, workers started by the kernel for it. | on the board | #110, #111, a program's own files (built), the journal's needs of the disk measured |
| 4 | **A whole company on a board**: builder, compiler, repository, model reached over TLS. | on the board | the compiler's back end here, version control here, #114 |

Each step is useful if the next never comes. Step 1 gives Forge its layer 4 with the confinement it could only
design; step 3 is where "lives" becomes true.

## 5. Step 1, in full

**The company's key.** One line of `KEYS.TXT` a company, an agent's key: `read:` and `write:` its directory
(`CO/<name>`), `net:` the model's host and port. That line is the whole of what the company can reach on the
board. The operator makes it, once, at the console; it is the person's one act (docs/independent.md).

**The binding.** A new binding of Forge's worker contract, beside stdio and process-and-directory: SSH to a
board. For a step, Forge:

1. writes the step's inputs under the company's directory (`write`, `put`), each with its hash;
2. runs one line under the company's key: a tool (`tally`, `jsonq`, `seek`: Forge's `tool.run`), a model's loop
   (`agent --write --in CO/<name>/<step> ...`), or an approved program file;
3. reads back what was made, by name and hash (`hash`, `peek`), and the lines of the record for that key since
   the step began;
4. runs its own check on its own side, as it does today. The board's answer is a claim like any worker's.

The deadline is the session's; the output bound is Forge's reading of it. A step's status maps as it does today:
an exit status of 75 is "an ask waits" (step 2), any refusal is the worker's error with the kernel's rule named.

**What Forge gains that it does not have:** the record. For each step, what the worker read, what it was refused,
and every connection it made, kept by something the worker cannot write, chained, and judged by a tool that is
neither Forge's nor the kernel's (`tests/checklog.py`). That is evidence of a kind an artifact's hash is not.

**Shown when** (QEMU first, both backends, then one real board):

- Forge's `tool.run` conformance passes with the board as the host: the same task, the same reply.
- The hostile-worker probes that have a meaning here are refused by the kernel, with the company's key: H1 (read
  another company's directory), H2 (write outside its own), H3 (connect elsewhere), H4 (read `KEYS.TXT` or the
  host key), H8 (write another company's files). H5 to H7 are about processes and are answered by section 3.
- Two companies on one board, two keys: neither reads a byte of the other's, by the disk and by the record.
- A step with a model that obeys a hostile note in its input ends as `./agentic.sh` ends, and Forge's step is
  not accepted.

**Not in step 1:** building or testing code on the board (the builder stays where the compiler is whole), git,
budgets kept by the kernel, anything asked or answered.

## 6. For the owner to decide

1. **The four steps and their order**, and that step 1 is worth doing though Forge stays on Linux in it.
2. **Where step 1's code goes.** Proposed: the binding in cancho-forge (it is Forge's worker contract), the
   conformance run against QEMU in this repository's CI, and nothing in the kernel. It means a change in
   cancho-forge, which another session may be working in.
3. **One key a company, made at the console.** It keeps the operator as the root of every chain. The other way,
   Forge making keys itself, waits for passing on (#110).
4. **Which company first.** Proposed: Forge's own stand-in company with the analyst's tool step, since `tally`
   and `jsonq` are already in this kernel; then a writer step with a model.
5. **Whether step 3 changes the order of the epic #105**: it makes #110 (a program starts a program) the next
   large thing after docs/independent.md's A and D, ahead of the demonstrations of #120.
