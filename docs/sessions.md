# Several SSH sessions at once

Written 2026-11-30, before any code for it. The first of three things the owner named that day as basic needs (several
sessions; programs isolated by the hardware and loaded from the card; programs on the other cores), in that order.

## What there is today

One SSH connection has the shell at a time (docs/ssh.md). A second client is not refused: its connection is accepted
by TCP (the table has 32 places) and then waits, unread, until the first one ends; OpenSSH gives up on it with "timed
out during banner exchange". So an agent that leaves a session open, or a person logged in at the board, keeps every
other key out.

Why: the session lives in one set of places that the rest of the kernel reads as "the session".

- cancho-ssh's state for the connection: `si` (ints) and `sb` (bytes, about 10 KB), allocated once in `shell_with`.
- `sx` (src/sshd.cho): the connection's 32 random bytes (64..96), what was read from it and not yet taken (96..352),
  and the key that logged in (608..640). The host key (0..64) and the keys that may log in (352..608) are not the
  session's: they are the server's.
- Words of `k`: the queue of what the shell printed (k[40..], k[27] of it, filled by `putc`), the line being typed
  (`rline`, k[31] bytes, k[32]), the connection (k[29]), cancho-ssh's count (k[4163]), the unread bytes (k[4161],
  k[4162]), "end when the output has gone" (k[4152]), held by a line's program (k[4159]), who logged in (k[4179],
  k[4165..4168], k[4184], k[4185]), a file being received (k[4258..4260]), a program's input being collected
  (k[4268..4272]) and what the session ends with (k[4279]).

Every command, `ksys`, `run` and the record read those places. That is the strength to keep: nothing outside
`sshd` has to learn that there is more than one session.

## The rule

**A session in hand, the others parked.** There is still exactly one session in the places above: the session *in
hand*. Up to `sessions.most()` (4) other sessions are *parked*: each one's copy of those places is in a store of
its own. Bringing a session into hand is two copies: the one in hand is written to its place in the store, the other
is read from its place into the shared places. The kernel's code is unchanged everywhere else; `src/sessions.cho`
(new) is the store and the copies, and `sshd.step` decides when to change hands.

**Hands change only between lines.** `sshd.step` is called from the network's turn in `getc`, which is the shell
waiting for a key. So when it runs, no command of the shell is half done. It changes hands only if, in addition:

- nothing is waiting to go to the client in hand (k[27] is 0, and cancho-ssh has nothing pending), so a session's
  output is never left in another's queue;
- no file is being received (k[4258] is 0: `put`'s bytes arrive across many turns, into the staging memory);
- no program's input is being collected or read (k[4268] is 0): it is kept in the staging memory too, which there is
  one of. So a session running a program that reads its input (`write --stdin ...`) keeps the others waiting until
  that program ends: said in the test, and the price of one staging memory.

A client half way through its key exchange can be parked: everything cancho-ssh knows of it is in `si` and `sb`,
which are kept.

A session whose line's program is away (k[4159], docs/programs.md 13c) is held: its typing waits. It *can* be parked:
that is the point, since the program may run for minutes. When the shell's loop enters that program again, `run`
brings its session into hand first, so what the program prints goes to its own client. The entry already says
whether it came over SSH (word 7, a copy of k[26]); that word now names the session: its place plus one, plus eight
times the place's generation (a count of the sessions that place has held). A program whose session has ended, and
whose place another client now holds, finds the generation changed: it is run with no session in hand, and keeps what
it writes, as a line's program whose session went away does today. Its client never sees a stranger's output.

**Who gets the next turn.** Round robin over the sessions that have something: unread bytes on their connection
(`inet.tcp_readable`), bytes still to send, or a new connection waiting for a place. A session that has nothing is
not brought into hand, so an idle session costs nothing but a test of its connection each turn. The session in hand
keeps its turn while it has something and nobody else has; after eight rounds of `step` it gives way if another
session has something, so a client that sends without stopping cannot keep the others out.

**A new connection** to port 22 takes a free place. With all places taken it is closed at once (a TCP reset): an
OpenSSH client says "Connection reset" at once instead of hanging for its timeout. The pool of random words must
have the 32 bytes a session is owed, as today.

**What each place holds** (`sessions.words()` lists the words of `k`, in one place; a new word of the session is
added there or it is lost when hands change):

| | how big |
|---|---|
| cancho-ssh's `si` and `sb` | `sshd.ints()` words, `sshd.bytes()` bytes |
| `sx[64..352]` and `sx[608..640]` | 320 bytes |
| the words of `k` listed | 30 words |
| the line typed so far | `rline[0..k[31]]`, at most 1,024 bytes |
| the queue | not kept: hands change only when it is empty |
| cancho-ssh's bytes not yet given to TCP | kept in `sb`; the place says how many, so it is brought back to send them |

The store is in `k`, below the screen's words, which are its last (`sshd.store_at`): `k` is on the heap, four places are more
than a region's 64 KiB chunk, and no function's parameters change. About 12,000 words a place.

**Until 2026-12-14 the store and the screen shared words.** Both were counted back from the end of `k`: 49,110 words of
sessions, and the screen's 24,644 on top of the last of them. With a screen on, the end of the second place and all of the third
and the fourth were the screen's too. The room for both was always there; only the places were wrong. `tests/state_ends_test.cho`
marks every area in turn and fails if any word is taken twice.

Seen in QEMU, four sessions open on `virt`, with a test build whose `screen on` empties a grid of 128 by 37 as a real display's
start does: before, the third session never answered again, and the other three did; after, all four did.

## What stays one

- **One line runs at a time.** A command of the shell (`sum` of a 2 MB file, `ping`, a `check`) runs to its end
  before any other session is served, as on the console today. Programs (the tools, `fetch`, `cancho`, ...) take
  turns of 10 ms with the kernel's loop (docs/programs.md 13), and each turn of the loop serves every session that
  has something, so a session running a program does not hold the others. The kernel's own long commands do; the
  list of them is in the test.
- **The console** is not a session: it is served by `getc` as today, between the network's turns.
- **Who may do what** is per session: k[4179] and the key's words are among the words kept, and grants are read
  again before each line from `KEYS.TXT` (`load_grants`), as today. A reader and an owner logged in at once each
  keep their own role.
- **The record** names the key of each line, as today; lines from two sessions interleave in the order they ran.

## Shown when

`tests/sessions.py`, against the kernel in QEMU (`virt`) with OpenSSH, is the judge:

1. Two interactive sessions are open at once (`ssh -tt`), each with a different key; each runs `about` and gets the
   answer; each sees only its own output.
2. While session A runs a program that waits (`fail wait 5000`), session B logs in, runs `about` and gets it back in
   under a second; A gets its own answer after its program ends.
3. Four sessions open; a fifth connection is reset (OpenSSH exits at once, not after its timeout); when one of the
   four ends, a new one gets in.
4. A reader's key and an owner's key logged in at once: the reader is refused `write`, the owner's `write` is done,
   and the record names each line's key (`checklog.py` judges the file).
5. `ssh host command` from four clients started together: four answers, each the same bytes as when run alone.

And then on the real Pi 4, 1 and 2 with two clients through the jump host.

## Not done here

- The console's line and an SSH session's line still never run at the same time.
- A session that runs a long command of the kernel's own still holds everyone: the cure is that command becoming a
  program, one by one, not a scheduler inside the kernel.
- Programs still run on one core: the third of the three (docs/programs.md, option d, reopened by the owner) is the
  place for that.

## Measured

In QEMU as `virt`, at 0.0.64 (`tests/sessions.py`, OpenSSH's client on macOS): both sessions saw their own words;
while A's `fail wait 5000` waited, B's `about` came back in 0.10 s and A's program ended at 6.1 s; a fifth client was
refused in 0.006 s and, once one of four left, the next got in in 0.12 s; the reader was refused `write`, the owner's
`write` gave one line in the record with the owner's key and none named the reader's; four `about`s at once all came
back in 0.44 s, each the bytes one alone gives.

The test can fail: with `parkable` answering "no" whenever a session is in hand (the kernel before this), the second
client got "Connection timed out during banner exchange", what the real board says today, and eleven checks failed;
with the reset taken out, the fifth client waited 20 s for its timeout.

**On the real Pi 4** (2026-11-30, through the jump host, the owner's key; KEYS.TXT not changed, so 1, 2, 3 and 5):
0.0.64 passed 1, 2 and 3 (B's `about` in 0.12 s while A waited; the fifth refused in 0.23 s) and failed 5: of four
`about`s at once, one was always cut ("Connection closed"), three rounds of three. The jump host showed why: its end of
one connection was in `FIN-WAIT-2`. A session whose client had finished its side while the session was **parked** was
not counted as having anything to do (`wanted` took state 3, "the other end has finished", for a live connection), so it
was never brought into hand to end, and its place was held until the five minutes of quiet. QEMU had not shown it: there
each session's handshake is so quick that four clients rarely hold four places at once. 0.0.65 counts state 3 as
something to do; `tests/sessions.py` gained 6 (a connection sends its version, a session takes the turn from it, then it
sends only a FIN; four sessions held open together must all open), which fails on 0.0.64 (3 of 4) and passes on 0.0.65.
On the board 0.0.65 passed 1, 2, 3 and 5, and three more rounds of four at once gave four answers each, with no
connection left half closed.
