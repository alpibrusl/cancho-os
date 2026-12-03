# The board's tools as the model's tools

> **Status: a design, with decisions for the owner (2026-12-03). Way C is built (0.0.81, docs/agent.md section 13),
> by the owner's word. For the real thing the owner chose A (2026-12-03): it is asked of the compiler in
> alpibrusl/cancho#970, and nothing of it is built. Decisions 3 and 4 are open.** Section 1 is what there was before. Slice 3 of docs/agent.md, whose
> decision 6 asked for "a design of its own for a program asks the kernel to run a tool". Sections 1 to 3 are what
> was found by reading the kernel, the compiler and cancho-tools; section 4 the three ways; section 5 what is
> proposed; section 6 what the owner decides.

## 1. What there is today

`agent` (program 9) gives the model two tools written in `src/agentprog.cho`: `read_file`, the first 3,000 bytes of a
file, and `list_files`, sixty names. A model asked about `SRC/KERNEL.CHO` (1,994 lines) sees its first forty and
cannot ask for more. It cannot search.

The kernel has nine tools of cancho-tools built in, as programs 10 and up: `hash`, `peek`, `seek`, `list`, `replace`,
`move`, `write`, `tally`, `jsonq`. They are what an agent over SSH uses. Each has a row the compiler derived, a
schema for what it answers, and refusals that name their rule.

## 2. How a model would know them

This part is already made, in cancho-tools, and is not this kernel's to write:

- `generated/mcp/tools.cho` (generated from each tool's `introspect`) holds, for each tool, its name, a description,
  an input schema (the `tools/list` result of MCP, about 35 KB for ten tools), and tables that say which property is
  which flag and which are operands.
- `server/mcp.cho` has the functions that check a call against those tables and make its arguments (`argv_for`,
  `faults`). They perform `heap` and nothing else. They are private there today, in a program's file.

So the model is given the tool list in every request, as the Messages API has it (`name`, `description`,
`input_schema`), and never a command line to guess at. A model has seen bash and has not seen this kernel: a tool
that takes a line would be answered with `ls -la`.

## 3. What is in the way

**A program cannot start a program, and cannot call a tool as a function either.**

- A tool is `run(heap, args, fs, io)`: it reads its options from an `Args` and writes its answer to an `Io`. cancho
  has no way to make an `Args` from byte strings, or an `Io` that writes into memory. Both come only from the one
  `system` block (docs/bare-system.md of cancho: "One `system` block in a program. A second is refused"; a nested one
  is refused too). Hosted code captures a program's output only by starting a process.
- Inside a tool the options are read through `Args` everywhere (`cli.text(args, parsed, ...)`), so there is no core
  function that takes options and gives back bytes.
- The kernel can keep what a program said (`start`, `said`): the last 4,096 bytes, as a ring. A tool's answer is a
  JSON document of up to 65,536 bytes whose beginning matters.
- The table has four entries, and the agent is in one. No wait means "that other program has ended".
- A line of the kernel is split at spaces with no quoting, 1,024 bytes, 255 an argument: a pattern with a space in
  it cannot be an argument of a line.
- `src/kernel.cho` is at 1,994 lines of its 2,000 and `src/ksys.cho` at 1,936.

## 4. Three ways

| | what it is | what it needs | what it costs |
|---|---|---|---|
| **A. In the language** | cancho gains a way to lend a function an `Args` made of byte strings and an `Io` that writes to a buffer. The agent then calls `tool_peek.run` as the function it is. | A change to the compiler (alpibrusl/cancho), not to this kernel. | The agent's row becomes, by the compiler's own derivation, exactly what the tools it calls perform: the manifest stays a fact. A tool that traps ends the agent. Waits for the compiler. |
| **B. In the kernel** | The agent asks the kernel to run a tool; the kernel runs it as its own program, in its own block, under the agent's key, and gives back what it said. | A way to ask (no operation of a lent system means "run a program"); a wait for "that entry ended"; the answer kept from its beginning, 64 KB; arguments kept as a list, not a line; the entry kept until read. In the two fullest files of the kernel. | A tool that traps ends only itself, and the record has a line for each run. The largest of the three, and it makes the first thing in this kernel that is like a process starting a process. |
| **C. In the program** | `agentprog`'s own tools grow: `read_file` takes a range, and a `search_files` is added, written here over `Fs`. | Nothing but `src/agentprog.cho` and its tests. | Days less than A or B. Two implementations of reading a range and of searching (cancho-tools' and this), which can come to differ; the model's tools are then not the board's. |

Whichever way, **only tools that change nothing** are offered in this slice: `peek`, `seek`, `list`, `hash`
(`tool_rows.writes` is false for each, and none reads input). `jsonq` and `tally` read input and wait for the way
input reaches a tool. `write`, `replace` and `move` are decision 5 of docs/agent.md and issue 109: a person's yes.

## 5. Proposed

1. **Now: C, as far as it is the same thing.** `read_file` gains `from` and `to` (lines, as `peek --lines` counts
   them) and says where the rest begins, so a model can read a file to its end; `search_files` gives a literal
   pattern's matches with their line numbers, bounded as `seek` is. Named and described so that A can replace what
   is under them without the model's side changing. This is what makes the agent useful on a source tree this week.
2. **Then: A, asked of the compiler.** An issue in alpibrusl/cancho for a lent `Args` and a capturing `Io`. It is
   also what would let a tool be tested in-process, which cancho-tools cannot do today. When it is there, the four
   read-only tools are called as functions, the tool list comes from cancho-tools' generated tables (moved into a
   module there), and step 1's two functions are removed.
3. **Not B**, unless A is refused: it is the most code in the kernel's fullest files, for something the language
   can say better.

## 6. For the owner to decide

1. **C now, or wait for the real thing?** C is quick and is duplication, said above.
2. **A or B for the real thing?** A changes the compiler and keeps the kernel as it is. B keeps the compiler as it
   is and gives the kernel programs that start programs.
3. **May the tool list be cancho-tools' own, 35 KB in every request?** That is about 9,000 tokens a step before a
   word is asked. The alternative is the four read-only tools' entries only (a few KB), chosen at build time.
4. **A tool that traps ends the agent (A).** Accepted, with the trap said as the run's error? Or is that a reason
   for B?

## 7. Not in this design

Tools that change something; a tool's input; MCP on the board (cancho-agent has a client; it needs a process or a
second kind of connection); several tools at once.
