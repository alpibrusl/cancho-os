# `range`: a distance from a sensor on the Pi 4's I2C pins

> **Built 2026-12-18 and run in QEMU's Pi 4 against a memory chip that stands for the sensor (section 5). No real
> sensor and no real board has run it.** It is for the arm: a VL53L4CD beside the gripper says how far the jaws are
> from what is under them, which a picture alone does not say.

## 1. What a person types

| line | does | prints |
|---|---|---|
| `range` | finds the sensor, starts it, measures once, stops it | `range: 123 mm, status 0, sigma 2 mm, signal 4520 kcps, 16 spads` |

`status` is the maker's: 0 a distance to believe, 1 one with a wide spread (sigma), 2 one from a weak return. Anything
else is `range: no distance (status N)`, and so is a measurement no detector took part in. The other answers say which
step did not happen: `nothing answers at 0x29 on pins 3 and 5`, `what answers at 0x29 is not a VL53L4CD: it says …`,
`the part did not say it had started`, `the part did not take its table`, `the part's first measurement did not come`,
`the part's timing could not be set`, `no measurement came`, each with why (it did not answer, it held the clock, the
controller did not finish, a second passed). On a board that is not a Pi 4: `this board has none`.

At the console and for an owner's key. It moves nothing, and it writes to nothing but the sensor.

## 2. The wires

| sensor | Pi 4 header |
|---|---|
| VIN | pin 1 (3.3 V) |
| GND | pin 9 |
| SDA | pin 3 (GPIO 2) |
| SCL | pin 5 (GPIO 3) |

The Pi's board has the two pull-up resistors these lines need. One sensor: every VL53L4CD starts at address 0x29, and a
second on the same wires needs its XSHUT pin held low while the first is given another address, which nothing here does.

## 3. The bus (`src/iic.cho`)

The chip's "BSC1" controller, with GPIO 2 and 3 given to it (their function ALT0), at 100 kHz. One capability, `ic`:
the function word of GPIO 0 to 9 and the controller's eight registers, on a Pi 4 only (`0xfe200000..0xfe200004`,
`0xfe804000..0xfe804020`). It shares no register with the pin that asks for the arm's supply (docs/kick.md: GPIO 23 is
in another function word, and is set, cleared and read through other words). Driving the two lines by hand through
that pin's capability was the other way, and was not taken: a function that reads a sensor would then hold the words
that switch the arm's supply.

Polled, every wait bounded by the clock (50 ms a message). A message is at most sixteen bytes, the controller's own
queue. It is begun first and its bytes given or taken after, as Linux's driver does. A register is read by two
messages with a stop between, the register's number written and then the bytes read, as the maker's driver does.

A Pi 3 has the same controller at an address that is RAM on a Pi 4, and no capability of this kernel names an address
twice: `range` is a Pi 4's.

## 4. The sensor (`src/tof.cho`, `src/range.cho`)

`tof.cho` is pure: the register numbers, the 91 bytes the part is given at its start, the arithmetic that turns a
measurement's time into the part's two words for it, and the table that turns the part's status into the driver's. They
are STMicroelectronics' own, from the driver it publishes for the part (VL53L4CD "ULD"). `tests/tof_gen.py` writes
them a second time in Python (the table by register number, the arithmetic in C's 32 bits) and
`tests/tof_test.cho` holds the module to it.

`range.cho` is the order of that driver, every line: wait until the part says it started; give it its table; one
measurement that sets its voltage, then stop; registers 0x08, 0x0b and 0x24; read its oscillator and set 50 ms a
measurement with no pause; start, wait for a measurement (a second at most), read the status, detectors, signal, sigma
and distance, acknowledge, stop. Nothing is kept between two lines, so a sensor that lost its power between them is no
different from one that did not. A line takes about 0.15 s of the sensor's time by its datasheet; that has not been
measured.

## 5. What was run, and what was not

`./range.sh`, twelve checks, in QEMU 9 or later. QEMU has the Pi 4's controller and no VL53L4CD, so what stands at
0x29 is a memory chip (`at24c-eeprom`) of 4,096 bytes talked to the sensor's way: it answers a register's number with
what its file holds, and keeps what is written. `tests/range.py` makes eight such files (a sensor that reads 123 mm,
one far away, another part, one that never starts, one with a status that is no distance, one with a warning, one no
detector answered in, one whose oscillator reads 0), and afterwards compares every byte of each file with what the
maker's driver, written the second time, would have left; a part that is not the sensor, or has not started, must be
left as it was. It also reads every register write the emulator saw: the function word with GPIO 2 and 3 as ALT0, no
other word of the pins after it, no controller but BSC1, no message over sixteen bytes, no address but 0x29. Without
the chip, and on a Pi 3 and on virt, the line says so.

What that does not show:

- **A distance.** The stand-in measures nothing; the number it "reads" was written into its file. Whether the sensor
  ranges, and how well near the gripper, is for the real part.
- **The real controller.** QEMU's does not model time, the clock divider, a held clock or a queue that fills. The
  divider (1500, the chip's 150 MHz to 100 kHz) and the two-messages read are from the chip's and the part's documents.
- **The wait for a measurement.** The stand-in is "ready" as soon as it has its table, because the table's own bytes
  say so; a real part makes the line wait.
