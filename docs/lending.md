# What may be done, lent on, and answered by an agent

> **Status: design, its decisions made (2026-12-05). Steps 1 to 4 of section 8 are built (sections 11 to 13); step 3
> has run on the real Pi 4 (0.0.110, demonstration 2 with no person, 13 checks). Steps 5 and 6 are built in QEMU
> (section 14).** Asked for by the owner: agents that
> approve other agents' requests, keys that are temporary and limited as cancho-db's tokens are, and grants that say
> **what may be done**, not only under which directory. It is #110 (authority passed on narrower) and #59 (one token
> for the board and the database), and step 7 of docs/principals.md. Sections 1 and 2 are what there is, *read*
> from this repository and from cancho-token's `docs/spec.md`; 3 to 6 the proposal; 7 what it breaks; 8 an order;
> 9 what the owner decided; 10 what is left out; 11 to 13 what is built; 14 step 5; 15 the lent keys' own table; 16 a lent key's
> program.

## 1. What there is

- **A grant is a kind and a place.** `read:P`, `write:P`, `own:P`, `undo:P`, `net:host:port`, `listen:port`,
  `answer:<kind>:P`. Inside the kernel a file's grant is asked with one number: 1 to read, 2 to write (`ksys.may`).
  So `write:WORK` is everything at once: make a file, write over one, remove one, rename one, make a directory.
  There is no way to say "may add files here and change none".
- **A grant ends on a day** (`until:2026-12-31`) or, since step 4, at a minute (`until:2026-12-31T18:30Z`), and is
  taken to have ended when the board has not been told the date.
- **Who writes a grant** is whoever may write `KEYS.TXT`: the console, or an owner's key. An agent cannot give
  another agent anything.
- **An agent may answer an agent** (docs/answers.md, QEMU): `answer:undo:P`, `answer:purge:P`,
  `answer:install:P`, held by a key or lent to a program. **Not `approve`**: a program's row is said yes to by an
  owner's key or the console (docs/manifest.md).
- **The token** (cancho-token's `docs/spec.md`, the format cancho-db reads too): a chain of blocks. The first is
  signed by a root key; each names the key that signs the next; each holds effects (a kind and a target pattern), a
  scope and an expiry in milliseconds. What a token allows is what **every** block allows, so a block added can only
  narrow. A token is revoked by its id, and every token made from it goes with it.

## 2. What is wrong

1. **Scope without verbs.** The directory is said and the act is not.
2. **No lending.** Every key an agent could use was typed by the owner. Ten agents that start ten more is fifty
   lines by hand.
3. **A day is too long.** A key for one task should end with the task.
4. **The yes to a program is a person's.** Demonstration 2 ends on an owner's key for that reason.
5. **Two formats for one idea.** The board's line and the database's token both say "this key, these effects,
   until then", and a verifier of one cannot read the other.

## 3. A grant is an effect and a target

One shape for every grant, the token's: **an effect, and a pattern of what it is done to.**

| effect | done to | today it is part of |
|---|---|---|
| `list` | a directory: its names | `read:` |
| `read` | a file: its bytes | `read:` |
| `create` | a name that is not there: a new file, with its bytes | `write:` |
| `replace` | a file that is there: written over, what it held kept in `OLD` | `write:` |
| `remove` | a file: its name taken away, what it held kept | `write:` |
| `rename` | a file or a directory: both names are asked | `write:` |
| `mkdir` | a directory made | `write:` |
| `change` | a file changed in place, no version kept | `own:` |
| `run` | a program file started | (anyone who may read it) |
| `undo` | a line of the record put back | `undo:` |
| `purge` | a version given up for good | (asked) |
| `install` | a file made the kernel the board starts from | (asked) |
| `approve` | a program file's row said yes to | (an owner) |
| `dial` | `host:port` | `net:` |
| `listen` | a port | `listen:` |
| `use` | a part of the machine: `servo-read`, `servo-write`, `usb`, `screen`, `net-join` | (docs/principals.md) |
| `answer` | another effect and its target: `answer:approve:PROGRAMS/*` | `answer:` |

- **A target is a pattern as the token's is**: bytes, and a last `*` matches everything that begins so. `WORK/*`
  is everything under `WORK`; `WORK/NOTE.TXT` is that file; `PROGRAMS/SHOW.*` is one tool and its row. Letters
  are compared without their case, as FAT compares names.
- **The words there are stay, as short ways to say several**: `read:P` is `list` and `read` on `P` and `P/*`;
  `write:P` is those and `create`, `replace`, `remove`, `rename`, `mkdir`; `own:P` adds `change`. No line that
  works today stops working.
- **So the things that could not be said can**: `create:WORK/OUT/*` and nothing else is an agent that leaves
  results and can change none, not even its own; `read:WORK/* replace:WORK/PLAN.TXT` edits one file; `run:PROGRAMS/SHOW.ELF`
  starts one tool; `use:servo-read` reads an arm; `answer:approve:PROGRAMS/*` says yes to tools.
- **The kernel asks the effect, not a number.** Each call a tool or a program makes already ends in one function
  of `ksys` (`open`, `step`, `remove`, `rename`, `folder`, `dial`, `listener`): each names its effect there. A
  refusal says which effect on which name was not held, and is a line of the record (docs/refused.md).
- **A program's row is these effects too** (docs/manifest.md lends by the same numbers a key's line has): a row
  may be held to `create` where today it is held to `write`.

## 4. Lending: a block added by the one who holds

The board takes cancho-token's token as it is, with its own effects in it.

- **A line of `KEYS.TXT` is a first block.** The owner wrote it; its key is the one that may add to it.
- **A key that holds something lends less by signing a block**: the effects (each inside what it holds), an
  expiry in milliseconds, and the key of the one it lends to. It signs it wherever it is: no session on the board
  is needed to make one, and no owner is asked.
- **The one lent to may lend on**, by a block of its own, narrower again, unless the block it was given says
  `no-lending` (an effect nobody holds by default is the wrong shape: it is a flag of the block).
- **What a token allows is what every block allows**: the intersection, by construction. A block cannot name an
  effect its parent lacks and get it.
- **How the board learns of it.** Any session gives it: `lend` and the token's bytes, as `put` takes a file's. The
  board checks the chain down to a line of `KEYS.TXT`, keeps the token in `SYS`, and from then until the expiry
  the last block's key may log in, with what the token allows. A token is its own proof, so it does not matter
  who carried it. (A key the board has never seen opening a session only to show a token is left out: section 10.)
- **Ended three ways**: its expiry passes (and the board that does not know the time takes it to have passed, as
  today); `lend --no <id>`, by any key of its chain or an owner, which ends every token made from it; or a line
  of `KEYS.TXT` at its root removed.
- **The record says under which token.** A line names the key that acted, as today, and the token's id in a new
  last field. With the tokens kept, another tool can check each line against the token it names: cancho-db's L2,
  over the board's record.

## 5. An agent that says yes to a tool

> Recorded on the real Pi 4 (2026-12-05, 0.0.110): [`demo/approve-board.mp4`](demo/approve-board.mp4), typed by
> [`demo/approve.py`](demo/approve.py), which `./demo2-agents.sh` runs in CI and judges. Its 13 checks held on the
> board's session too.

- **`answer:approve:<pattern>`** is the fourth kind of answer, held by a key or lent to a program, as the other
  three are. `approve NAME.ELF` and its digits under such a key is the yes.
- **Not to what it brought.** The key that put the file or its row, or any key lent from it, is not the one that
  approves it: the record has who put it. An agent does not say yes to itself.
- **Not to more than it holds.** A row is approved only if every effect in it is one the approver itself holds.
  An agent lent `read:WORK/*` cannot let a tool dial out by saying yes to it. This is what replaces "a program is
  not what approves a program" (docs/manifest.md): the rule was there to stop authority being made from nothing,
  and this stops that directly.
- **A program that answers** is lent the answer by a line that names it, as docs/answers.md has for the other
  kinds. What it decides by is its own code, which was itself approved.
- **Demonstration 2 with no person in it**: `builder` puts a tool, `checker` (lent `answer:approve:PROGRAMS/*`
  and `read:WORK/*`) says yes; the second tool asks for `dial`, which `checker` does not hold, and the board
  refuses the yes whatever `checker` wants.

## 6. Time

- **An expiry is a moment**, in milliseconds, written `until:2026-12-05T18:30Z` in a line and as the token's
  number in a block. `until:2026-12-31` keeps meaning the end of that day.
- **The board's clock is what a machine on the network said** (docs/clock.md). A grant that ends does not hold
  on a board that has not been told the time. A board told a wrong time is a board whose grants end wrongly:
  that is as true of this as of cancho-db, whose spec says the time is the server's claim.

## 7. What it breaks

- **The grant's numbers.** Kinds 1 to 7 in `keys.cho`, `ksys.may`'s 1 and 2, the manifest's reading of a row,
  `APPROVED.TXT`'s words: all become effects. It is the widest change since grants were built.
- **Refusals' texts**, which tests read: a refusal gains the effect's name.
- **The record**: a field more (the token), with the name's field of docs/principals.md.
- **`KEYS.TXT`'s room**: a line of twelve words is short for effects written one by one; the short words keep
  most lines short.
- **Nothing a line means today.** That is the constraint on every step of section 8.

## 8. An order

1. **Effects in the kernel**: the table of section 3, the short words as sets of them, `ksys` asking by effect.
   No new word yet: every test must pass unchanged. This is the step that can go wrong.
2. **The new words**: `list:`, `create:`, `replace:`, `remove:`, `rename:`, `mkdir:`, `run:`, and patterns that
   end in `*` or name one file.
3. **`answer:approve:`**, with the two rules of section 5, and demonstration 2 run with `checker`.
4. **An expiry that is a moment.**
5. **The token**: read and checked (pure, with cancho-token's reader, section 14), `lend`,
   `lend --no`, the last key logging in.
6. **The record's field**, and the board's record checked against its tokens by another tool.
7. **`use:`** (docs/principals.md, step 3) is the same table and can come at any point after 1.

## 9. What the owner decided

The six questions were put to the owner on 2026-12-05, each with a recommendation, and the answer was yes to
all six as recommended ("accepted, build it"). They are kept as they were asked.

1. **The table of effects**: is it the right cut? `create` apart from `replace` is the one that matters most;
   `list` apart from `read`, and `mkdir` apart from `create`, could be folded. Recommended: as the table has it.
2. **cancho-db's token as it is**, or a format of the board's own? Recommended: as it is, so that one verifier
   and one token serve both (#59); the board's effects are new kinds in it, which cancho-db's spec must then list.
3. **May the one lent to lend on by default?** Recommended: yes, narrower only; `no-lending` to stop it.
4. **How long may a lent key last at most?** Recommended: a day, unless the block's parent is a line of
   `KEYS.TXT` that says longer. A lent key is for a task.
5. **The two rules for an agent's yes** (not what it brought; not more than it holds). Recommended: both.
6. **How many lent keys at once.** The table of keys holds eight today. Recommended: thirty-two, in memory of
   their own.

## 10. Not in this design

- **A key the board does not know presenting its own token** at login. It needs a session opened for a stranger,
  and there are four sessions.
- **Budgets** (#111): how much a key may spend, of time, bytes or calls.
- **A lent key's home** (`HOME/<name>`): a lent key has no name of its own yet.
- **The compiler saying "narrower"** of two bounds (cancho#952): a block that narrows `dial:10.0.0.1:*` to one
  port is checked here by the pattern alone.
- **Secrets** (#112): a token is not a secret, but the key that signs one is, and where an agent on the board
  keeps its key is docs/sealed.md's.

## 11. As built (0.0.108): steps 1 and 2

- **Four words more in a line of `KEYS.TXT`** (and in a `program NAME.ELF` line of it): `list:`, `create:`,
  `replace:`, `rename:`.
  What follows is one name, or ends in `*` and is every name that begins so. Letters are compared without their
  case.
- **The kernel asks by what is done.** Listing a directory asks `list`. A draft that becomes a file asks `create`
  when the name is not there and `replace` when it is; a file whose name is changed asks `rename`, of both names.
  `read:`, `write:` and `own:` answer what they always did: `effects.sh` and the older `agents.sh` both pass.
- **A draft and a lock are judged as the file they are for** (`keys.plain_name`), so a key lent one file can
  write it with the tools, which write beside the file first.
- **`read:WORK/*` is `read:WORK`.** A `*` anywhere else in `read:`, `write:` or `own:` is not a grant.
- **Run in QEMU** (`effects.sh`, both backends in CI): `adder`, lent `read:WORK create:WORK/OUT/*`, makes a file
  and is refused when it writes over it, edits it, renames it, or makes one elsewhere. `editor`, lent
  `read:WORK replace:WORK/PLAN.TXT list:DOCS`, edits that file, lists `DOCS`, and is refused a new file, another
  file, a rename, and the bytes of a file in the directory it may only list. The owner's key then reads the
  disk: two changes, and the record has a refusal for each of the rest.

**Narrower than the design, and said here:**

- **No `remove:`, `mkdir:`, `run:` or `change:` yet.** No program removes a file of the disk or makes a
  directory today, so nothing would ask them; an agent's key runs the tools and no other program.
- **A refusal does not name the effect.** The record says `refused-write` or `refused-read`, as before.
- **A pattern with `*` must be inside a directory** (`create:WORK/*`, not `create:W*`), except for `list:`: a
  name at the top that begins so could be one the kernel keeps.
- **A program's row has none of the four words.** A row is what the compiler says a program performs
  (`fs_read`, `fs_write`, a host, a port), and the kernel makes `read:`, `write:`, `net:` and `listen:` of it. So
  a program an owner runs cannot yet be held to `create` alone; under an agent's key it is held to what the key
  is lent, which may be.
- **`put` is still `write:`'s.** A key with `create:PROGRAMS/*` and no `write:` cannot `put` a file.
- **Four grants a line still** (twelve was decided in docs/principals.md and is not built).

## 12. As built (0.0.109): step 3, an agent says yes to a tool

- **`answer:approve:<path>`** in a line of `KEYS.TXT` lends the yes to the program files under `path`
  (`answer:approve:PROGRAMS/*`). The key may then type `approve`, `approve NAME.ELF` and the yes with its digits.
- **Three things are asked before the yes is written**, in this order, and each refusal says which:
  1. the key is lent the yes to that file where it is (`PROGRAMS/NAME.ELF`, or the top directory);
  2. **it may not write the file or its row.** This is stricter than "not the key that put it" (section 5): a
     key that could put the file is never the one that approves it, so no record has to be read to decide, and
     a key that may write `PROGRAMS` cannot say yes to anything there;
  3. **it holds every grant the row asks for** (`keys.holds`): the same right or more on the same path or one
     above it, the same machine and port, the same listening port. The refusal names the first it does not hold.
- **An agent does not take a yes back**: `approve --no` stays an owner's or the console's. The reason is what
  APPROVED.TXT holds: the number, the file and what was lent, not whose yes it was, so a key that could take back
  its own yes could take back an owner's too. The refusal says so, as of demonstration 2's second recording.
- **The record has the yes under the agent's key**, as it has an owner's.
- **Run in QEMU** (`demo2-agents.sh`, 15 checks, both backends in CI): `builder` brings a tool and cannot say yes
  to it; `checker`, lent `answer:approve:PROGRAMS/* read:WORK`, says yes and the tool runs; builder's second tool
  asks for a connection too, and checker's yes is refused because it holds no connection; `wide`, which holds
  the connection but may also write `PROGRAMS`, is refused as well. No person's key does anything but read.
- **Not built**: a supervisor program that answers (a `program NAME.ELF` line with `answer:approve:` is read, and
  nothing yet asks it); lending the yes on (step 5). Raised by two viewers of the recording, and not built:
  - **a yes that names who gave it**, so that it ends when that key loses the yes or what it lent, and its
    giver may take it back;
  - **refusals kept somewhere**: the record holds what changed on the card, so an agent trying for more than it
    holds leaves no line;
  - **tries meant to break it**, judged as the demonstrations are: a file or row changed after the yes, a yes
    replayed, a path that climbs out of what was lent.
  - What a yes means, said exactly: the program may act within its row, and every call is held to it. It is not a
    finding that the program's code is safe.

## 13. As built: step 4, an expiry that is a moment

- **`until:2026-12-05T18:30Z`** ends a line's grants at that moment, in UTC: they hold at 18:29:59 and not at
  18:30:00. `until:2026-12-05` still holds through that day. A line of `KEYS.TXT` and a `program NAME.ELF` line take
  both.
- **A word that is nearly a moment grants nothing**: an hour past 23 or a minute past 59, seconds, no `Z`, a small
  `t`. A slip of the hand ends a grant early; it never makes one last.
- **A board not told the time** takes a moment to have passed, as it does a day.
- **To the minute, and read when it is asked.** A session's command asks at that moment; a program that runs has
  its grants read again once a minute (docs/programs.md), so it may act for up to a minute after its moment.
- **Run in QEMU** (`agents.sh`, both backends in CI): the board told it is 14:40:12; a line `until:` 14:40 of the
  same day lists nothing, one `until:` 14:45 lists `DOCS`.

## 14. Step 5: a key lent by a token

The token is cancho-token's (alpibrusl/cancho-token, pinned by `TOKEN_REF` in CI), unchanged: the bytes cancho-db
reads. The board reads only its own kinds, 16 to 63 (cancho-token's spec, section 5), and a database's token is not
one it takes.

**The kinds.** Each is a word of `KEYS.TXT`; the effect's target is the path after it, read as the word reads it.

| kind | word | kind | word |
|---|---|---|---|
| 16 | `read:` | 22 | `rename:` |
| 17 | `write:` | 23 | `undo:` |
| 18 | `own:` | 24 | `answer:undo:` |
| 19 | `list:` | 25 | `answer:purge:` |
| 20 | `create:` | 26 | `answer:install:` |
| 21 | `replace:` | 27 | `answer:approve:` |
| 28 | `ssh:` | 29 | `net:` |

30 to 63 are not read yet (`listen:` and `use:` among them): a token that lends one is refused.

**What a token grants its holder** (`src/lent.cho`, `lent.grants`). The holder is the key the last block names.
Nothing, with the reason, unless all of these hold, in this order:

1. the bytes are one token whose kinds are all 16 to 63;
2. its chain verifies under a key of the image or of an `owner` or `agent` line of `KEYS.TXT`: that line is its root;
3. no prefix of it was taken back (`lend --no`, below);
4. no block has ended, and the board knows the time;
5. some block ends within a day of now (the owner's decision 4, section 9). A day for every token: a root line that
   says longer does not make it longer yet;
6. no block names another key than the holder as its principal (all zeros names none);
7. every block's scope matches the board's name (`*` matches every board);
8. every effect of the last block is allowed by every block (cancho-token's rule: the same kind, a pattern that
   matches its target), is a word of the table, makes a grant `KEYS.TXT` would take, fits the four a key holds,
   and, when the root is an agent's line, is held by that line as `keys.holds` reads it for a yes (section 12).

So a token is never wider than the line it starts from, and a block never wider than the one before. One effect too
many refuses the whole token: an agent that asks for more learns it, and is lent nothing.

**Built and tested** (`tests/lent_test.cho`, CI): 29 tokens signed by Python's `cryptography` (`tests/lent_gen.py`),
each with its answer written beside it: the owner lends A5 two grants and A5 lends A4 one; A4 asking for a wider kind,
another place, or a wider pattern; ended, not told the time, two days, for ever; a chain signed by a stranger or out of
order, a byte changed; a database's kind; another principal, another board; A5's token taken back and A4's with it;
an agent's line lending what it holds and not what it does not; a kind not read, a path not taken, five grants. Thirteen
changes to `lent.cho`, each one check left out, all fail the tests.

**On the board** (`src/lendcmd.cho`, run in QEMU by `lend.sh`, both backends in CI):

- **`lend --stdin`**, from any owner's or agent's session, with the token in hexadecimal as what the client sends
  (`printf %s $TOKEN | ssh board lend --stdin`): a line over SSH is 256 bytes at most, and a token of two blocks is
  some 650 digits. `lend <hex>` takes a short one on the line. The board checks it as above, at the time the line was
  typed, and keeps it in `LENT.TXT`, one token a line. It answers the holder (`key:` and eight bytes of its SHA-256,
  as the record names a key), how many grants, and the token's id; or `not lent:` and why. The record has a line
  `lend key:<holder>` under the key that gave it.
- **The holder logs in.** `load_keys` adds the holder of every kept token that passes, as an agent's key, to a
  table of thirty-two of their own (section 15). Each line the holder types is granted what
  `lent.grants` answers at that moment, with the time; a key that `KEYS.TXT` grants something is granted that instead.
  The time is not at hand where keys are loaded, so a holder whose token has ended still opens a session, and is
  granted nothing in it.
- **`lend --no <id>`**, by an owner's key, the console, or a key of that token's chain (its root, or a key one of its
  first blocks names): the id goes into `UNLENT.TXT`, and every kept token with that prefix grants nothing from then
  on. A4 cannot take back the token A5 was lent; A5 can take back A4's.
- **`lend`** alone lists the kept tokens: holder, id, and what each lends now or why it lends nothing; and the
  board's own name, which a token's scope matches.
- **The board's name** is `key:` and eight bytes of its SSH host key's SHA-256. A board that draws a new host key at
  each start has a new name each time: a token for it by name needs the key kept (`HOSTKEY.BIN`).
- `LENT.TXT` and `UNLENT.TXT` are names the shell does not write; `lend` alone does.
- **The record names the token** (step 6). A line a lent key made has one field more, before its chain: `token:` and
  the first sixteen digits of the token's id, the id `lend` answered and `lend --no` takes. The kernel keeps the id
  where it loads the key's grants (`base.lent_at()`), beside the key's own digits, and the field is written only on a
  line of that key: a line of a program that stays, written while another key's session is on, has none. Lines of a
  key `KEYS.TXT` grants, of an owner, and of the console are as they were. `undo`, `runs` and `tests/checklog.py`
  take the longer line.
- **Checked by another reader**: `tests/checklent.py` reads `LOG.TXT` and `LENT.TXT` off the card and holds every
  line that names a token to it: the token is kept, its holder is the key the line names, and a file the line
  changed (`write`, `copy`, `remove`, `rename`, `mkdir`) is one every block lends with an effect that does it.
  `lend.sh` runs it, and runs it again with A5's token left out to see it fail. It shares nothing with the board's
  reader and does not check signatures or times: the board did, when it took the token.

**Narrower than the design, and said here:** no `no-lending`; a day for every token; `LENT.TXT` read up to 8 KB,
about a dozen tokens of two blocks.

## 15. Lent keys in a table of their own (decision 6)

**Found on the real Pi 4** (`board/lend-board.sh`, 2026-12-10): the owner lent A5 a token and the board answered
`may log in`, but A5 was refused at login. The table of keys that may log in held eight, shared by the image's keys,
`KEYS.TXT`'s lines and the holders of lent tokens. The bench board's image has one key and its `KEYS.TXT` seven, so
no holder ever had a place. In QEMU the card's `KEYS.TXT` is shorter, and every test passed.

**The design** (the owner's decision 6: thirty-two, in memory of their own):

- **Where.** `sx`, the SSH state the kernel already keeps, grows by 1032 bytes: `sx[640]` is how many lent keys there
  are, and `sx[648..1672]` holds thirty-two keys of 32 bytes. The eight places at `sx[352..608]` stay what they were:
  the image's keys and `KEYS.TXT`'s lines, with their roles. Sessions park `sx[64..352]` and `sx[608..640]`, so the
  new table is one for all sessions, as the eight are.
- **Filled** by `load_keys`, each time it runs: the count is set to 0, then `lendcmd.admit` adds the holder of every
  kept token that passes, while there are fewer than thirty-two. A holder that already has a place, in either table,
  is not added twice. A key `KEYS.TXT` lists keeps its line's role: its line counts, not the token.
- **Who may log in.** A key in either table. A key found only in the lent table is an agent's key (role 3), in the
  session (`sshd`) and for a program that stays (`run.regrant`), as a holder was before.
- **`lend` says what is true.** After it keeps a token, it answers `may log in` only if the holder already has a place
  or one is free. When the thirty-two are all taken, it answers that the token is kept, and that its holder may not log
  in until a token is taken back (`lend --no`).

**Shown how.** `lend.sh` in QEMU fills `KEYS.TXT` to the eight places before the owner lends A5, as the bench board's
card is, and A5 must still log in, and A4 after it. `LENT.TXT` is read up to 8 KB, under thirty tokens of one block, so the
thirty-two cannot be filled today; the check is there for when the file is read further.

## 16. A program a lent key started keeps what the token lends

**Found in QEMU** (2026-12-10): A5, lent `create:WORK/OUT/*`, starts `fail later 9000 WORK/OUT/L1.TXT`; the owner then
writes any file. The write makes `load_keys` run, and `run.regrant` reads again what each program's key is granted. It
read only `KEYS.TXT`, where A5 has no line, so the program was given nothing, and its write was `refused: 13`. Without
the owner's write it was `written`; with no write at all, the regrant a minute later would have done the same.

**The design.** `regrant` grants a program's key as a session's line is granted (`load_grants`): what `KEYS.TXT` grants
it, and when that is nothing and the key is an agent's, what a kept token lends it now (`lendcmd.lent_grants`, at the
board's time). So a token taken back still ends the program (its key leaves the lent table, as before), a token that has
ended gives it nothing, and a token that still holds keeps it what it lends. The search through `LENT.TXT` is the one
`lendcmd.granted` makes for a session; only `granted` writes the token's id where the record reads it (section 14), so
a regrant never changes what the session's next line is recorded under.

**Shown how.** `lend.sh`: A5 starts `fail later` into `WORK/OUT`, the owner writes a file while it waits, and the
write is `written`.

## 17. A full LENT.TXT gives up the tokens that are over

**Found on the real Pi 4** (2026-12-13), filming film A: `LENT.TXT` held seventeen tokens, every one taken back, and the
board took no more. It is read up to 8 KB and nothing ever left it, so a board could be lent to some seventeen times.

**The design.** When a new token does not fit, `lend` leaves out of the file it writes the tokens that can lend nothing again:
those taken back, and those that have ended by the time the board believes. A token that still lends is never left out, nor
one refused for another reason, which a change of `KEYS.TXT` may mend. If the new one still does not fit, it is refused and
the file is as it was. Nothing is done while there is room.

- **Nothing is lost.** The file as it was is a version in `OLD`, as with every file written over. A reader of the record
  that holds a line to its token (`tests/checklent.py`) finds an older one there.
- **A token left out stays taken back**: its id is in `UNLENT.TXT`, which this does not touch.

**Shown how.** `lend.sh` fills `LENT.TXT` with A5's token, taken back, and one that still lends: the next is taken, and the
list is the two that lend. Filled with one that still lends, the next is refused and the file is unchanged.
