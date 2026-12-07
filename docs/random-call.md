# Random bytes as a call: operation 37

> **Built 2026-12-07, in QEMU on both backends; not on the board yet.** Needs alpibrusl/cancho#985 (cancho
> `docs/bare-system.md` 11k), which gives the language `random_bytes` and the program target `svc 37`. Until that is
> merged, CI's compiler cannot build `tests/loaded/random.cho`, and this branch's CI fails there.

## 1. Why

cancho-db's engine draws 32 bytes to seed its TLS (docs/db.md, 3a). Until now a program drew them by opening
`/dev/urandom` (docs/clock.md). The kernel answers that path from the board's generator, but a path that is a generator
is Linux's shape. The owner chose a call (cancho#985): `random_bytes(clock, out) -> int`, under a label of its own,
`random`.

## 2. What the kernel answers

`svc 37`, with x0 the buffer's address and x1 its length (src/loaded.cho, `random`):

- **1 to 256 bytes, all of them or none.** They are filled as a handle of `/dev/urandom` is filled: four words of the
  board's pool (docs/random.md), each used once and wiped, and SHA-256 of them and a count, 32 bytes at a time
  (`ksys.random_read`). The four words live only for the call. The answer is 0.
- **-19** when the board has no generator (on the Pi 4 it is started by `net eth`); **-11** when the pool is used up
  (it is filled while the shell waits for a key). **-22** for more than 256, though the compiler refuses that before
  it asks. **0** for none. Nothing is written into the program unless the answer is 0.
- **The address is checked as every call's is** (`user.span`): -14 if any byte of it is not the program's.

## 3. What a row says

`random` is a plain label (src/manifest.cho, `plain`), like `clock`. It reaches nothing outside the program and has
nothing to narrow, so it is not a grant and is not checked at the call. The row names it so the person approving can
see that the program draws random bytes. A row naming only plain labels lends nothing.

## 4. `/dev/urandom` stays, held to the row

Built-in programs (`random [n]`, the TLS client) still read the path, as docs/clock.md says. **A program file reaches it
only through its row**: `loaded.turn` asks the row before `ksys.open` is asked. A file whose row lends no `fs_read`
covering the path is answered -13. So a program file asks with the call, and clock.md's "a grant does not name it" is
true of built-in programs only.

## 5. Shown

`./loaded.sh` (tests/loaded/random.cho, `RANDOM.ELF`, run with no row, built with cancho#985's compiler):

- two draws of 32 bytes, both answered 0, and the two differ;
- 256 bytes answered 0;
- 257 answered -22 with not one of its bytes written;
- `/dev/urandom` refused.

All 39 checks pass on the native backend. With the LLVM backend all three RANDOM checks pass. Two checks fail
there: the LOOPS turn count and the echo within a second. That run was on a Mac with a load of 31. Those two checks
time the first run, which makes no call 37. CI runs them on an idle machine.

**The test can fail.** With `ksys.random_read` taken out of `random`, the program sees 32 zero bytes twice and the first
check fails.

## 6. Not yet

- **On the board**: RANDOM.ELF on the Pi 4 after `net eth`, and before it (-19).
- **cancho-db's engine** moving from `/dev/urandom` to the call (cancho-db; read-only from here).
