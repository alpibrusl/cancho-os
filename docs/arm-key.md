# A model with a key moves the arm: `use:arm`

> **Designed 2026-12-06; approved and built 2026-12-07, in QEMU (section 7). Not yet on the board.**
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
- **One run at a time.** A model dials `arm` once for each request, so "holds it" means more than an open handle:
  the arm is the run's that dialed it first, until that run ends (`table.arm_at`, its number). Another run that
  dials it meanwhile, from the console or over SSH, is answered `-16`, and its model is told "this run may not use
  the arm". Two models never take turns with it. The console's own `arm step` and `arm rest` are not runs and still
  run between requests, so a person at the console can always stop the arm (`arm rest`, torque off).

## 3. What is recorded

Every request is a line of the run's record, as now (`arm-move 3,-102,97,-94,19 there`). The run's line names the key
by its sixteen digits, so the record says which key moved the arm, not only that a program did. The console shows
`arm, for a model: (key <8 digits>) ...` for a keyed run's requests (the first eight of those digits).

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

## 7. Built (2026-12-07)

- **The word** (src/keys.cho): `use:arm` exactly, kept as grant kind 13 with the text `arm`. No function that lends
  files, machines or ports reads kind 13. `keys.uses_arm` reads KEYS.TXT for a key: an `owner` or `agent` line with
  the key and the word, not ended by `until:`. A `reader` line never holds it.
- **The lending** (src/armline.cho, `lent`): a console line as before, or an SSH line whose key holds the word.
  `ksys.dial` reads KEYS.TXT as it is at every dial (`arm_keyed`), so a word taken out is the arm taken away at the
  next request.
- **The record** (src/armserve.cho): a keyed run's requests are written under its key and role, not the console's.

**Shown** by `./armkey.sh` (CI, both backends), against the simulated servos and tests/model.py. Fourteen checks:

| start | KEYS.TXT | what holds |
|---|---|---|
| granted | the owner's line with `use:arm` | over SSH: the pose, a move, the tower refused, a far move, the pose; every arm line of the record names the key as owner; the console shows the key's digits; only registers 40, 41, 42, 48 of servos 1 to 5 written |
| agent | an `agent` line with `read:WORK net:10.0.0.1:<port> use:arm` | the same, the record naming the key as agent |
| bare | the owner's line without the word | five times "this run may not use the arm"; no arm line in the record; nothing written to a servo |
| busy | as granted, and `agent --arm` typed at the console making far moves | the SSH run is refused while the console run holds the arm; in the record every request of the console run comes before any of the SSH run |

Run on a Mac at a load of 97. **The test can fail.** With the key's word ignored (any SSH line lent) and the one-run
rule taken out, the `bare` and `busy` checks fail (see the PR).

**Not shown here**, changed from section 5:

- **An agent key running `fetch` getting -13.** The lending still reads program 9 and the line `agent --arm ` first,
  unchanged from the console's. No program but the model's loop dials `arm` in any test.
- **The API key never on the card or the console.** In QEMU the model is plain HTTP, and `--key-in` is only for TLS.
  That is the board run's to show (section 5, item 2), with `grep` over the console's record and the card.
- An agent key's `use:arm` takes one of its four grants. To reach its model the line also needs a `net:` for it.
