# A model with a key moves the arm: `use:arm`

> **Designed 2026-12-06, not built.** It widens who can move the arm, so it waits for the owner's yes to this page.
> Builds on docs/demo-arm.md section 11 (`agent --arm`, the console's) and docs/principals.md (`use:<part>`,
> designed and not built).

## 1. Why

`agent --arm` lends the arm only to a line typed at the console (demo-arm.md, section 11), and the console has no
safe way to give a program a key. A key typed there passes through whatever records the serial line. So only a model
with no key can move the arm today, which on this bench means Ollama on the Mac. When that is busy, nothing moves.
A hosted model (Claude Haiku, which also reads pictures, for docs/seen.md section 7) takes its key as the program's
input over SSH (`--key-in`, docs/agent.md). That input is never written to the card and is written over before the
program ends.

## 2. What is lent

A new grant on a line of `KEYS.TXT`: **`use:arm`**. A run started over SSH under a key that holds it may dial `arm`
(src/armline.cho) exactly as a console line beginning `agent --arm ` may:

- **The same two requests, the same path.** `pose`, and `move a1 a2 a3 a4 a5`, which is `arm.step_core`: read the
  arm, `safety.approve`, write what it approved to servos 1 to 5 at the same acceleration and 30 % torque limit, and
  say `there` only when every joint is within 1.5 degrees. Nothing names a servo, a register or a packet.
  `use:arm` is not `use:servo-write` (principals.md), which stays unbuilt.
- **Only `agent --arm`.** As at the console, the lending is read from the line: program 9 (the model's loop), the
  line beginning `agent --arm `. Another program under the same key is answered `-13`.
- **Only a key the owner wrote it on.** An owner's key does **not** hold `use:arm` without the word, unlike the
  other `use:` parts principals.md gives owners by default. A key that moves hardware is one the owner chose to
  write. `KEYS.TXT` is changed at the console or by an owner, as now. An agent's key may be lent it too, and it then
  takes one of the key's four grants.
- **One run at a time.** A second run that dials `arm` while one holds it is answered `-16` (busy). The console's
  own `arm step` and `arm rest` still run between requests, so a person at the console can always stop the arm
  (`arm rest`, torque off).

## 3. What is recorded

Every request is a line of the run's record, as now (`arm-move 3,-102,97,-94,19 there`). The run's line names the key
by its sixteen digits, so the record says which key moved the arm, not only that a program did. The console shows
`arm, for a model (key <8 digits>): ...` as it does for its own runs.

## 4. What it does not change

- **The safety core.** Every move a keyed model asks is judged as a console one is: joint limits, the workspace,
  the tower and the tray.
- **The arm is still the left one**, adapter 1.1.2, the bus chosen at the console (`usb bus`). `use:arm` does not
  lend `use:usb`: a run cannot choose the adapter.
- **No key on the card.** The model's API key is the SSH session's input, read once and written over.

## 5. Shown when

1. **In QEMU** (CI, both backends; `armmodel.sh` with a scripted model behind the virt machine's network):
   - A key with `use:arm` runs `agent --arm` over SSH: pose, a move, one into the tower (refused), the pose.
   - The same key without the grant gets five "no such tool" answers, and nothing is written to a servo.
   - An agent key with `use:arm` running `fetch` dials `arm` and gets `-13`.
   - Two runs at once: the second gets `-16`.
   - The servo writes are only registers 40, 41, 42 and 48 of servos 1 to 5, as in section 11.
2. **On the board, with the owner at the arm.** The owner writes `use:arm` on their key at the console. Then
   `agent --arm` with Haiku (`--key-in`, the key from the owner's file on stdin) rolls the wrist 10 degrees and back.
   Servo 5 must end at the tick it began at, and the record must name the key.

## 6. What would show this wrong

- A run without `use:arm` moves anything, or one with it reaches something other than `step_core`. The QEMU judge
  reads every packet on the bus.
- The key's bytes appear anywhere: the record, the console, the card. The QEMU test searches the disk image and the
  console output for the test key.
