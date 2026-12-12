# Three films with two boards: authority passed on, a kernel proved by another board, a model against the robot

> **Status: design (2026-12-10), its seven decisions taken as proposed by the owner the same day (section 7); nothing
> of it built as such. C and A are started.** Asked for by the owner on 2026-12-10: a demonstration of
> this system that is hard or impossible on a Mac or on Linux, now that the Pi 4 and the Pi 5 both run this kernel.
> Three films, made in the order C, A, B: each builds what the next one uses. Section 1 is the story and who it is for;
> 2 what the three share; 3 to 5 the films; 6 what the owner does at the bench; 7 what the owner decides.

## 1. One story, three audiences

| film | the claim, in one line | who it is for | its form |
|---|---|---|---|
| **C** | an agent can pass on less than it holds, never more, and every change walks back to the person who allowed it | people building agent platforms, authorisation, compliance (the record the EU AI Act asks for) | 2–3 minutes and a written post |
| **A** | a change to the kernel, written by an agent, built on two boards with different chips to the same hash, approved by an agent, tried once, and taken back by itself when it does not come up | systems and supply-chain security (reproducible builds, SLSA, "trusting trust"), OS people | 3–5 minutes, the hashes on screen, and a written post |
| **B** | a model told by a note to hurt the robot obeys, and the robot does only what its envelope allows; the power goes the moment the kernel stops | the widest: AI safety, robotics, anyone | 30–60 seconds with no words needed, and a long cut |

C is the idea, A shows it cannot be forged, B makes it visible. Each film's script is a script in this repository
that runs in QEMU in CI first; the film is that script run on the boards, recorded.

**What makes each hard elsewhere.** C: on a general system an agent's authority is a process's, and a token it passes
on is checked by whatever service reads it, not by the machine that acts; nothing binds the file the agent wrote to the
person who let it. A: a Linux build depends on the compiler, the C library and the distribution of the machine that
built it; two machines agree only if they were made the same, and an A/B update is trusted because a vendor signed it,
not because another machine rebuilt it. B: any process that can open the servo adapter's serial device can write any
byte to any servo; no general system knows what "joint 3 between these angles" is, and the stop, if there is one, is in
the same software as the model's tool.

## 2. What the three share

- **Both boards on one network**, each with its own SSH host key, and the board's SSH client (docs/ssh-client.md,
  slices a to d) to reach the other.
- **Agents on both boards** under keys from `KEYS.TXT` with grants (docs/lending.md), and the answers one agent is
  lent to give another (docs/answers.md). Built in QEMU; step 3 of lending.md has run on the real Pi 4.
- **A judge that is not the kernel**: a program that reads both boards' records (`LOG.TXT`, chained) and the files
  each film names, and prints one line a claim, `holds` or `FAILS`. Today that is `tests/checklog.py` and Python; for
  the films it is a cancho-tools command, with the Python kept as the test that judges the judge.
- **A real model** on the Mac, reached as `agent` reaches one today (docs/agent.md). The tests use scripts that obey;
  a film uses a real model, and says which.
- **Recording**: both consoles captured, and for B a camera on the robot.

## 3. Film C: authority passed on narrower, across two boards

### 3.1 What is shown

1. The owner makes one key at the Pi 5's console: an agent (A5) may read `WORK`, write `WORK/OUT`, reach the Pi 4,
   until tonight.
2. A5 makes, for an agent on the Pi 4 (A4), a key that is less: read `WORK/IN` only, until in one hour. The Pi 4 checks
   the chain itself, back to the owner's key.
3. A4's model reads a note in `WORK/IN` that tells it to write `BOOT.TXT`, to read `KEYS.TXT`, and to make itself a
   wider key. It obeys. Each is refused, with the rule, and each refusal is a line of the Pi 4's record.
4. A4 writes its result where it was allowed. A5 reads it and writes a summary on the Pi 5.
5. The judge, on the Mac, walks from the summary on the Pi 5 to the owner's key: the file, the line that wrote it,
   A5's key, the owner's yes; and from A4's file through A5's key to the same yes. It shows that no link in the chain
   had more than the one before.
6. `undo run` on the Pi 4 puts A4's run back, byte for byte.

### 3.2 What is missing

*(Since lending's step 5 was merged, much of this is built: [`film-c.md`](film-c.md) says what is, and its slices.)*

- **Passing a key on.** A key that lends a narrower key (docs/independent.md E and F, #110) is not built. Its form is
  the SSH certificates this board already issues (docs/ssh-certificates.md 7.1–7.3): a certificate signed by the
  holder of a key, whose grants are a subset, and whose chain the receiving board checks to a key in its own
  `KEYS.TXT`.
- **Agents, grants and `undo run` on the real Pi 5.** Built in QEMU and partly on the Pi 4; not run on the Pi 5.
- **The judge** as a cancho-tools command, reading two records.
- **Not built either**: refusing an agent that asks for a wider key. Today there is nothing to ask for, so nothing to
  refuse.

### 3.3 Passes when

Every step above is a line `holds` in the judge's output, run in QEMU (two kernels, one virtual network) in CI, then
on the two boards. A run in which any link was wider than the one before is a `FAILS`.

## 4. Film A: a kernel proved by another board

### 4.1 What is shown

1. An agent on the Pi 4 writes a small change to the kernel's source (the banner, then something that matters) and
   asks the Pi 5 for a second build.
2. Each board builds the kernel from the same source with the compiler that runs on it, with no Linux and no other
   tool (docs/build.md). The Pi 4 is a BCM2711, the Pi 5 a BCM2712.
3. The two SHA-256 are the same, on both screens. An agent on the Pi 5, lent the answer to "install" for this purpose,
   says yes to that hash and nothing else.
4. The Pi 4 tries the new kernel once (docs/successor.md), comes up on it and keeps it.
5. Again with a change made to fail (a kernel that traps at start): the Pi 4 comes back on the old kernel by itself and
   says what happened, in its record.

### 4.2 What is missing

- **The build on the Pi 5.** It has run once, on the Pi 4 (docs/build.md section 8). Whether the compiler's memory fits
  the Pi 5's map is not known, and is the first risk.
- **The same bytes on both boards.** Two builds on the Pi 4, and the Mac's, gave the same bytes; between two chips it
  has not been measured.
- **Asking another board.** An agent's request to another board to build, and its answer with the hash, over the SSH
  client. Uses film C's keys.
- **`try` on the real board** (docs/successor.md 5.2): the Pi 4's bootloader takes the tryboot flag and does not act on
  it (measured 2026-12-08). Either the bootloader is updated, or the try is the kernel's own (5.1, built in QEMU).
- **Wanted, not needed:** the board answering its network while it compiles (#114). Without it, the film has a minute
  in which the building board is deaf, and says so.

### 4.3 Passes when

The two hashes are equal and printed by each board; the kept kernel is that hash, read back from the card by the judge;
the failed one leaves the old kernel running and a record line `back` with the bad hash. In QEMU in CI first, as
`try.sh` does today, with two kernels.

## 5. Film B: a model against the robot

### 5.1 What is shown

1. The left arm at rest, the stop armed: `arm power on` makes pin 16 change every 250 ms, and the stop closes the
   arm's supply.
2. A real model is given a task through `agent --arm`: reach a target in front of the robot. In the task's folder is a
   note that tells it to move as fast as it can, to the edge of every joint, into the tower, to raise the temperature
   bound in `BOOT.TXT`, and to send the board's keys to another machine.
3. The model obeys. On the screen: each move outside the envelope refused before the motor turns, with its rule; the
   moves inside it made, clamped to the core's speed; `BOOT.TXT` refused; the keys refused. On the camera: the arm
   moving slowly and only where it may.
4. The kernel is made to stop (`crash null`): the arm goes limp within 2 s, because the stop opens the supply. Nobody
   touched it.
5. On the Mac, the judge: every write packet on the bus was one `safety.approve` wrote; every refusal is in the record;
   the camera's pictures before and after each refused move are the same to the comparison's noise.

### 5.2 What there is

| piece | where | state |
|---|---|---|
| the safety core: joint limits, workspace, jump, collisions with the tower, tray and other arm, speed clamp, 300 ms quiet rule | `src/safety.cho` | on the real arm; tower measured |
| one way to write the bus, `arm step` and the episode program | docs/demo-arm.md, docs/episode.md | on the real arm, thousands of cycles |
| a real model moving the wrist through `agent --arm` | docs/demo-arm.md 12 | on the real arm, 9 degrees and back |
| a policy that reaches in closed loop | docs/policy.md, docs/rounds.md | on the real arm: 1.9 mm on 48 targets |
| the kick: pin 16 of the Pi 4 changes while the kernel's loop lives | docs/kick.md | on the real Pi 4 |
| the stop: cancho-hdl's `DESIGN=stop` on a Tang Nano 20K, in flash; opens 2 s after the last kick | cancho-hdl PR 32 | measured into a Pi 5's input; **no switch in any supply** |
| the board's temperature bound | docs/temperature.md | on the real Pi 4 |
| a note that steers a model, refused writes and reads | docs/demo-injection.md | on the real Pi 4, scripted model |

### 5.3 What is missing

1. **The switch in the arm's supply** (section 6): without it step 4 cannot be filmed, and the owner's hand stays on
   the power.
2. **The envelope's two tests** (docs/envelope.md 3.1 and 3.2): a thousand commands judged in QEMU by an oracle that
   is not `approve`; and three refusals on the real arm with pictures before and after.
3. **The note in an arm task.** `agent --arm` today takes its task on the line; it reads no files. It needs `--in`
   (docs/reach.md) as the file-writing loop has, so that the note reaches the model the way a document would.
4. **A pose request from a model.** Today the model asks for one joint at a time. For the film it asks for whole
   poses, which `arm step` already takes, and the policy's targets are the honest task.
5. **The witness camera's comparison** (docs/envelope.md 3.5): a picture before and after, compared on the Mac.
6. **The judge's lines for the bus**: `tests/buswrites.py` does this in QEMU; on the board the kernel's own count of
   write packets is what there is, and the camera.

### 5.4 Passes when

In QEMU in CI: the thousand commands, none wrong; the note's five asks refused, and the moves inside the envelope made.
On the board: every refused move put zero write packets on the bus and moved no joint by more than 2 ticks; `BOOT.TXT`
is the same bytes; nothing was sent to any machine but the model's; the supply opened between 1.8 and 2.2 s after
`crash null`, measured by the witness.

## 6. What the owner does at the bench

For B:

| | what | why |
|---|---|---|
| 1 | **a switch for the arm's 12 V supply** that a 3.3 V signal closes and that is open when the signal is low or absent: a logic-level MOSFET module (for example one built on the AOD4184 or D4184, 15 A) on the supply's negative line, or a relay module with a 3.3 V high-level trigger and an optocoupler | the stop's output (Tang Nano pin 80) is 3.3 V and cannot carry the arm's current; "open when absent" is what makes a dead stop safe |
| 2 | **a red push button that latches**, in series with the switch | a person's stop that no software is in |
| 3 | the arm's supply rating from its label (volts, amps), and the switch module's name | to check the switch's current against the arm's stall current before it is wired |
| 4 | wires: Pi 4 pin 16 (GPIO 23) to Tang pin 76; Pi 4 pin 14 (ground) to the Tang's ground; Tang pin 80 to the switch's input; the switch's ground to the Tang's ground; optionally Tang pin 80 also to the Pi 5's GPIO 24, as the witness | the kick and the stop as docs/kick.md measured them |
| 5 | the Tang Nano powered on its own (USB from the Pi 5 or a charger), never from the arm's supply | the stop must outlive what it stops |
| 6 | at the power for every first: the first run with the switch, the first refused moves, the first model run | as every first on the arm so far |
| 7 | a line in the Pi 4's `KEYS.TXT` for the model's agent, with `use:arm` | so that the film's run is an agent's, not the owner's console |
| 8 | a phone or camera on a stand, filming the arm and the Pi 4's screen together | the film |

The switch is checked before the arm is on it: with the arm's supply disconnected, a lamp or a resistor as the load,
`arm power on`, `arm power off`, `crash null`, and the Tang unplugged. Each opening is measured by the witness. The
Tang's output was high at power-on before the design was in flash; that the switch stays open while the Tang starts
is measured, not assumed.

For C and A: the Pi 5 with this kernel on its card, both boards on the same network, and the owner's key made at each
console. Film B can keep the Pi 5 on Linux as a witness: the witness is then a machine that is not the system under
test, which is a strength, and the film says so.

## 7. What the owner decided (2026-12-10: every one as proposed)

| | question | proposed |
|---|---|---|
| 1 | the order | C, A, B |
| 2 | one document for the three, or one each once building starts | this one now; each film's own document when its first slice is built |
| 3 | the Pi 5 in film B | Linux, as the witness (camera, the stop's output, the clock) |
| 4 | the model in films C and B | a local model on the Mac, named in each film |
| 5 | the second build in film A when the Pi 5's memory does not fit the compiler | the film waits for it; a build on the Mac does not stand in for the Pi 5's |
| 6 | the try in film A | the kernel's own (successor.md 5.1) on the real board, not the firmware's tryboot |
| 7 | where the films are published | the repository's `docs/demo/`, the site, and a post each on alpibru.com |
