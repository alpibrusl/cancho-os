# `servo temp`: each servo's temperature, supply and load

> **Built 2026-12-11**, asked for by the owner after round 6's first run on the arm (docs/rounds.md): the shoulder fell
> behind its goal while lifting the arm over the basket, and nothing on the board could say whether the servo was hot.

## What it says

```
servo 2: temperature 38 C, supply 12.1 V, load 41.3 %
```

One line per servo, 1 to 6 always and 7 to 12 when they answer, as `servo pos` does. It is ONE read of four bytes
from register 60 of each servo (the STS3215's memory table):

| register | what | how it is said |
|---|---|---|
| 60-61 | present load | bits 0 to 9: tenths of a percent of the servo's torque; bit 10, its direction, is not said |
| 62 | present voltage | tenths of a volt |
| 63 | present temperature | degrees C |

It only reads: the packet is `feetech.read` (instruction 2), which `board/busbridge.py` passes and `tests/buswrites.py`
does not count as a write. A servo that does not answer is said as `servo pos` says it.

## On the board

2026-12-11, 21:40, the kernel of this change taken by `try` and kept: the left arm (1 to 6) and the tower (7, 8),
torque off, half an hour after round 6's run, said 37 to 39 C, 12.3 to 12.4 V, no load.

## What it is not yet

- Nothing refuses a move because a servo is hot: the board's own temperature has a bound (docs/temperature.md);
  a servo's does not. The servos' own firmware has its limit (register 13, the maximum temperature), and cuts its
  torque over it. A bound of the kernel's is a decision of its own.
- `EPISODE.ELF` and `REACH.ELF` do not record it in their files.

## The test

`SERVOS=1 ./test.sh 'servo temp'` in CI: `sim/servos.cho` answers 31 C, 12.0 V and 12.5 % of load times the id, with
bit 10 set, so a reading that kept the direction bit in the load would say 140 % and fail.
