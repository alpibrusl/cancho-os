# An episode: a plan run on the arm a cycle at a time, and kept as a file

> **Built 2026-12-08 and run in QEMU against the simulated servos (`./episode.sh`, 26 checks). Not run on a real arm.**
> Slice T4 of docs/training.md (5.3 to 5.5), which this follows except where section 6 says it does not.

## 1. What it is for

Training needs the arm asked at every 50 ms cycle by something that is not a model, and what happened at each cycle
kept where a trainer can read it. `agent --arm` gives neither: its `move` is a whole step, answered once when the arm
is there, and what happened in between is not kept.

## 2. What is lent, and by whom

`EPISODE.ELF` is a program file of the card (`programs/episode.cho`), not part of the image. Its row is what the
compiler says of it:

    fs_read "TRAIN/IN"    fs_read "TRAIN/EP"    dir_write  file_write  dir_read  file_read
    net_out "arm:1"       conn_read  conn_write  io_write  args

`arm` is the name the kernel answers itself (src/armline.cho); no packet leaves the board. `approve EPISODE.ELF` shows
that line in words, **"to move the arm, by asking the safety core"**, and a person's yes to the file and its row is
what lends it. So there is no new grant: a program file may dial `arm` when its approved row names it (`loaded.turn`
asks the row before the kernel's function, as for any connection) and its line is the console's or a key's that holds
`use:arm` (docs/arm-key.md). One run at a time, as before. `agent --arm` is unchanged.

## 3. One more request: `step`

`step a1 a2 a3 a4 a5`, whole degrees, is **one cycle** of what `arm step` does in a loop (`arm.cycle_core`): read the
five joints, `safety.approve`, write the goals it approved. The answer is one line:

    cycle <ms> <five ticks read> ok <five ticks written>
    cycle <ms> <five ticks read> refused <rule> <joint, or 0>
    cycle <ms> no-answer <joint> <bus error>

- Positions and goals are the servos' own ticks: the goals are the numbers that went on the wire.
- **The kernel paces it**: a handle's cycle begins 50 ms after its last one began (`armserve`), the loop kicking
  meanwhile (docs/kick.md). The program does not sleep.
- The first cycle of a handle that writes goals also writes acceleration 20, torque limit 300 and torque on, as a
  step's first cycle does. Later cycles write goals only.
- The 300 ms rule does not apply: it is for a loop that goes on with an old request, and here each request is one
  cycle. If the program stops asking, nothing more is written and the servos hold the last goal, one small step away.
- The console and the record get **one line when a handle's cycles begin** (`arm-cycles`), not one a cycle: twenty
  lines a second to a card would be the cycle's time.

Nothing was added to the kernel's memory: the answer is packed in the handle's own words.

## 4. `EPISODE.ELF <plan> <name>`

- The plan is `TRAIN/IN/<plan>`: a line a request, five whole degrees and, if said, for how many cycles it is asked.
  1,000 requests and 4,000 cycles (200 s) at most. Its SHA-256 goes in the file.
- **The box** is `TRAIN/IN/BOX.TXT`, ten whole degrees: the least and the most each joint may be asked. A plan with a
  request outside it is refused before the arm is dialed. The safety core still judges every cycle.
- It ends by itself on the first of: the plan's end; a servo that did not answer; three cycles refused in a row; the
  board over its temperature bound.
- The file is `TRAIN/EP/<name>`, new: a name that is taken is refused before the arm is dialed. It is written once,
  whole, when the episode has ended (a draft, then a rename that never replaces).

      episode 1 plan P1.PLN sha256 <64 digits> requests 100 cycles 125
      box -45 70 0 40 10 50 -60 -20 30 60
      1 5 14 33 -41 44 cycle 9250 2148 2248 2348 2448 2548 ok 2172 2247 2347 2448 2548
      ...
      50 60 14 33 -41 44 cycle 12350 1955 2245 2346 2450 2548 refused collision.tower 0
      ...
      end plan-end cycles 125 written 124 refused 1

  A line a cycle: the request's number and angles, then the kernel's answer as it gave it.

## 5. What was measured (`./episode.sh`, QEMU's virt machine, the simulated servos behind a USB adapter)

A plan of 100 requests (125 cycles), one of them into the tower, run twice under two names:

- the goals `tests/buswrites.py` reads off the bus are the goals of the two files, in order, value for value: 1,240;
- besides goals, each episode wrote acceleration, torque limit and torque on to servos 1 to 5 once, and nothing was
  written outside the list of what may be;
- the request into the tower was refused by `collision.tower`, and nothing else was;
- between cycles: 50 ms least, middle and most, by the kernel's clock in QEMU;
- the same name again, a plan outside the box, and the same file with a row that does not name the arm: each refused,
  no file, and no byte on the bus;
- one line on the console and one in the record for each episode.

`./armkey.sh` (14 checks) and `./approve.sh` (41) pass unchanged.

## 6. Where it is not what docs/training.md said, and what it is not

- **The file is written at the end**, so an episode that is cut (power, `end`) leaves no file. A cycle's line cannot
  go to the card inside the cycle.
- **Each servo's load, voltage and temperature are not in the line**: their registers were to be read from the
  servo's own table and have not been.
- **The row lends writing under TRAIN/IN too.** A row with `dir_write` and no `fs_write` makes every `fs_read` place
  writable (docs/manifest.md, 4). The program writes only under TRAIN/EP, and under an agent's key the key's grants
  hold it; at the console the row is the only bound.
- **The file is the program's account.** The kernel does not sign it. What is judged from outside is the wire.
- Requests are whole degrees, which is coarse for a policy (a tick is 0.088 of a degree).
- The episode leaves the torque on at its end; `arm rest` is the console's.
- A plan is a list. A policy's weights (stage 1) are not read yet.
- Not run under an SSH key in a test: the lending is the same code `./armkey.sh` tries for `agent --arm`.
- The cycle's 50 ms was measured in QEMU only. On the real board the bus's own time is in it.
