# An episode: a plan run on the arm a cycle at a time, and kept as a file

> **Built 2026-12-08 and run in QEMU against the simulated servos (`./episode.sh`, 26 checks); one episode of 80 cycles on
> the real left arm, the owner at its power (section 7).**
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
  lines a second to a card would be the cycle's time. It is written before the first cycle, in a pass of its own.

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

## 7. One episode on the real arm (2026-12-08, a Pi 4, the left arm, the owner at its power)

The kernel sent to the board's memory; `EPISODE.ELF`, its row, the plan and the box put on the card over SSH (`put`,
each read back with its hash) and the file approved at the console, where the number shown was the one
`tests/approval.py` gives. The arm folded at rest. The plan, inside a box of a few degrees round that pose: the rest
pose for 20 cycles, the wrist's roll 5 degrees out for 30, back for 30. `arm check` had approved each before.

| | |
|---|---|
| how it ended | `end plan-end cycles 80 written 80 refused 0`; the plan's hash in the file is the plan's |
| between cycles | 50 ms for 78 of 79; **161 ms once, after the first cycle**, which is the one that writes the record's line to the card |
| the wrist's roll, in ticks | read 2153; goal 2207 from cycle 21: 2182 five cycles later, **2200 and no further**; goal 2150 from cycle 51: 2174, then **2155 and no further** |
| the other four joints | goals 2 to 9 ticks from where they were read; three did not move a tick, the second moved 3 |
| the stop's output | on 2 s after `arm power on`, **no change through the episode and its file**; off after `arm rest`, which gives the supply up |

What that says and does not: at this acceleration and 30 % torque limit a joint stops 5 to 7 ticks (about half a
degree) short of a goal a few degrees away, and does not move at all for a goal under 10 ticks away. That is what
stage 0 is to fit, and one episode of one joint is not a fit. Nothing judged this from outside: no camera, no tap; the
positions are the servos' own. The stop's output drove no switch.

A second episode the same day, to be seen: the wrist's roll 26 degrees out and back in two steps each way, 120
cycles, `end plan-end cycles 120 written 120 refused 0`. One request of 30 degrees was refused by `ik.jump` in
`arm check` (24 passed, 29 did not), so a plan steps. Read: 2155 to **2437 ticks, 24.8 degrees**, and back to 2155.
After a new goal the reading did not change for about four cycles (200 ms), then moved some 20 ticks a cycle and
stopped 9 to 10 ticks short each time. One gap of 160 ms after the first cycle, as before; the stop's output did not
change. The other four joints did not move a tick.

**The 160 ms was the record's line**, written inside the first cycle. It is now written in a pass before it (section
3). In QEMU every gap is 50 ms, as it was. On the board, the same plan run again with that change (one episode, 120
cycles written, none refused, the wrist to 2437 ticks and back to 2155): the first gap 55 ms, every other 50, and the
stop's output on for the 17 seconds the supply was asked for.

## 8. Episodes as a table

`train/ep2csv.cho` is a cancho program for the trainer's machine: `ep2csv <files>` writes one CSV, a row a cycle, from
any number of files of `EPISODE.ELF` and `REACH.ELF` together. Counting, filtering and joining are left to a general tool:

    cancho build train/ep2csv.cho --std -o build/ep2csv
    build/ep2csv TRAIN/EP/*.EP | table --group status,rule --agg count

| columns | |
|---|---|
| `file` | the file, as it was named |
| `kind` `source` `sha256` | from the first line: `episode` and its plan, or `reach` and its weights, and that one's hash |
| `request` `a1`..`a5` | the request's number (a reach's target, 0 on the way home) and its five whole degrees |
| `ms` | the kernel's clock when the cycle began |
| `read1`..`read5` | the five ticks read; empty if a servo did not answer |
| `status` | `ok`, `refused`, `no-answer` or `not-here` |
| `goal1`..`goal5` | the five ticks written, when `ok` |
| `rule` `joint` `error` | the rule that refused and its joint (0 for none); or the joint that did not answer and the bus's error |
| `end` | why the file's run ended, the same in all its rows |

The box, the spans, the rest pose and a reach's target points are not in it: they are the file's, not a cycle's.

Every file is judged before the first row is written. One that is not an episode, has a line this section does not
name, has no `end` line, or whose `end` line counts other cycles than it has (it was cut) gives no rows at all, status
2, and its name and line on standard error. A change to the format is a change here in the same pull request.
`tests/ep2csvjudge.py` is the judge (27 checks in CI, on files it makes). On the bench's 112 files, which are not in the
repository, every cell is the judge's own reading of it.
