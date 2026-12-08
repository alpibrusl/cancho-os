# A screen: text on the Pi 4's HDMI

**Status (2026-12-04; built as 0.0.95, merged with Wi-Fi and USB as 0.0.98 and with the arms read over USB as 0.0.101, both run in QEMU only): `screen on` draws what the console says on a Pi 4's monitor; seen on one board, by its owner's photograph, and in QEMU by a screenshot (section 11). The first lines of a start are not shown, scrolling was not timed, and the font file's reader is not built.** What follows was written in order, and the first sections are the brief as it was before anything existed. This is ROADMAP
item 5 ("framebuffer via firmware mailbox + bitmap font"). It is also the second feature taken through the
pipeline of cancho-forge's `docs/feature-pipeline.md`; the first was Wi-Fi ([`wifi.md`](wifi.md)). What was
read is marked *read*; nothing here is marked *seen* yet.

## 1. What is wanted

What the kernel prints on the serial console also appears as text on a monitor plugged into the Pi 4's first
HDMI socket, from the kernel's first line, and it scrolls. The serial console stays what it is: the screen is a
second place the same bytes go, never the only one.

**Not part of this:** a keyboard (USB input is its own work, [`usb.md`](usb.md)), graphics, more than one
screen, changing the mode after start, the Pi 5, the Pi 3 on real hardware. No HDMI driver is written: the
firmware has already brought the screen up, and the kernel asks it for a block of pixels (*read*).

## 2. What the repository already has (read)

* **The mailbox.** `fw_ask` in `src/network.cho` (registers at `0xfe00b880` on a Pi 4) already sends a property
  message and reads the answer; `fw_clock` and `fw_memory` use it. The kernel asks four tags today and sets
  nothing, and the rule is that a new tag is a decision (CLAUDE.md).
* **One place all output goes.** Every byte the shell prints passes `base.putc`. A screen is a second sink there.
* **The memory map.** `memory_map` in `src/kernel.cho` decides what is mapped and how.
* **QEMU.** The local QEMU (11.1) has a `raspi4b` machine; whether its mailbox answers the screen's tags, and
  whether a screenshot can be taken from it without a person, is **not known** and is the first measurement.
  CI's QEMU (8) has no `raspi4b`: no CI test may need it.

## 3. What is missing

1. Asking the firmware for the pixels: size, depth, the buffer's address and its line length.
2. Mapping that buffer and holding it as a capability cut in `main`.
3. Drawing: a font, a character at a cell, a cursor, a new line, scrolling, clearing.
4. The second sink in `base.putc`, and a word in `about` that says a screen is there.

Items 3 and 4 need no hardware to check: a host test can draw into an array and compare. That is most of the
lines, and it is the part the builder is asked for.

## 4. Not known, to find out before the design

* **Where the buffer is.** The firmware chooses the address when asked. A capability's bounds are written in the
  source, so the kernel needs either a range the address is known to fall in on this board, or a way to ask for
  a fixed place. Which of the two the firmware allows is not known.
* **Whether a monitor must be plugged in at power-on** for the firmware to give a buffer at all, and what the
  answer looks like when none is.
* **The font.** It must be one whose licence allows committing it; which one is not chosen.
* **The cost of scrolling** a whole screen of pixels by copying, on this board. Not measured.

## 5. Decisions that are the owner's

1. **The new mailbox tags.** Getting a buffer means *setting* things through the mailbox (size, depth) for the
   first time; today the kernel sets nothing. The design will name each tag before any is sent.
2. **Who looks at the monitor.** In QEMU a screenshot can be compared by a program. On the board a person has
   to look, or a camera pointed at it; a claim "seen on the board" needs one of the two.

## 6. What is different from the Wi-Fi run

In the Wi-Fi run the builder (Forge) wrote 12 host steps, about 790 of 2,590 lines, and every request it was
given was written by hand in a session. Here the requests for the steps of section 3, items 3 and 4, are to be
written by Forge's own Specify role, and the measure is how many of them the builder then completes with no
hand edit. The rule for that run is written, and committed, before it.

## 7. The design of the part that needs no hardware *(designed 2026-12-04; nothing of it built)*

The hardware part (section 9) holds the pixels and is written by hand. Everything it has to *decide* is in three
modules that hold nothing, import nothing and touch no address, so each is judged on the build machine against
examples another implementation made. They are written at edition 12, the builder's compiler.

**What the text is.** A grid of `cols` by `rows` cells, each one byte, and a place where the next byte goes. The
kernel's output is bytes: printable ASCII, `\r`, `\n`, a backspace when a typed character is taken back, a tab.
It sends no escape sequences. Bytes above 126 can come from a file that is shown.

| step | module | what | decided here |
|---|---|---|---|
| 1 | `outq` | a queue of bytes in an `[int]` array: put one, take one, how many wait, how many were lost | when it is full the **oldest** byte is lost and counted: the latest lines are the ones a person wants |
| 2 | `term` | the grid's state begun for a size, and one byte applied to it: where the place moves, which cell changed, whether the grid must go up a line | `\r` to column 0; `\n` down a line, the column kept; backspace one left, never past column 0, the cell not changed; tab to the next column that is a multiple of 8, never past the last; 32 to 126 written and the place moved right; any other byte written as byte 127 (a block). A byte written in the last column leaves the place *past* it, and the next written byte goes to column 0 of the line below first |
| 3 | `term` | the grid moved up one line: every line takes the one below, the last is spaces | |
| 4 | `paint` | how many cells fit a display of `w` by `h` pixels with cells of `cw` by `ch`, and the margin left and above so that the grid is centred | at most 255 columns and 255 rows |
| 5 | `paint` | a colour as the word a pixel holds, for a depth of 32 or 16 bits and either order of red and blue | 32 bits: alpha 255 |
| 6 | `paint` | the byte offset in the buffer of a cell's top left pixel, from the margins, the cell's size, the line's length in bytes and the depth | |
| 7 | `paint` | one row of one character's shape read from a font table, and that row as `cw` pixel words of two colours | the table: characters 32 to 127 in order, `ch` rows each, each row `(cw + 7) / 8` bytes, the leftmost pixel the highest bit of the first byte |
| 8 | `paint` | the plan for moving the picture up one line of text: which bytes are copied where, and which are filled with the background | |
| 9 | `bdf` | a font file in the BDF format read: the size of its cells, and the table of step 7 written from it | a character the file does not have is left blank; a file that is not BDF, or whose characters are not all one size, is refused with a number that says why |

Each step is one request to the builder, in this order; steps 2 and 3 share a file, and 4 to 8 another.

**Step 9, cut again** *(2026-12-04, after the run of section 10: as one step its request was 18,900 bytes and the
builder's reply was cut off)*. Three steps in its place, each adding to `src/bdf.cho`:

| step | module | what |
|---|---|---|
| 9 | `bdf` | the small readings every later step needs: the next line of the file from a place, a line's words, a word read as a number, a row of hex digits read as bytes |
| 10 | `bdf` | the file's first line and its `FONTBOUNDINGBOX` judged: the cell's size, the table's length, and the refusals that need no character |
| 11 | `bdf` | the characters: each one of 32 to 127 judged for its size and its rows, and the table written; the refusals as in the first request, in the order the file gives them |

What the format is, and every refusal's number, stay as the first request 9 stated them (cancho-forge
`spike/feature/screen/issues/09.md`): the cut changes how the work is divided, not what is right.

## 8. Who writes what, this time

* **The requests** (the functions' names and signatures, the rule for every input, the wrong ones included) are
  written from section 7 by an agent that is handed this document, the builder's bounds and one request of the
  Wi-Fi run as the pattern, and nothing else.
* **The judge** is a second implementation in Python, written by another agent from the requests alone. It makes
  each step's examples; about a third go into the request and the rest are a test the builder is never shown.
* The session that wrote this design changes neither. It runs the harness, and where a file does not compile it
  hands the compiler's words back to the agent that wrote it. Every such hand-back is counted.

The rule for the run is written before it, in cancho-forge's `docs/feature-pipeline.md`.

## 9. What the firmware said, in QEMU and on the board *(2026-12-04; a probe, `src/screen.cho`; one board, one session)*

`screen` asks five things and sets nothing. `screen on` sets the size the firmware named, 32 bits a pixel, and asks
for the buffer: the first time this kernel sets anything through the mailbox (tags `0x48003` the display's size,
`0x48004` the buffer's, `0x48009` its offset, `0x48005` the depth, `0x48006` the order of the colours, `0x40001`
the buffer, `0x40008` its line's length, in one message, as the firmware's documentation asks). The owner said to
go on with the screen on 2026-12-04; these are the tags that meant.

| where | `screen` before | `screen on` |
|---|---|---|
| QEMU 11, `raspi4b` | 640 by 480, 16 bits | 640 by 480, 32 bits, order 1, 2,560 bytes a line, the buffer at `0x3c100000`, 1,228,800 bytes |
| QEMU 11, `raspi3b` | the same | the same |
| QEMU, `virt` | `no firmware to ask` | |
| the board, started with no monitor | the display 0 by 0 | not asked |
| the board, a panel on the second HDMI socket that the firmware did not see | 656 by 512, the buffer 2 by 2 | 656 by 512, order 0, 2,624 bytes a line, the buffer at `0xfea7f000`, 1,343,488 bytes; the panel showed its own "no signal" |
| the board, the same panel after `config.txt` forced that socket on at 1024 by 600 | 1024 by 600, the buffer 2 by 2 | 1024 by 600, order 0, 4,096 bytes a line, the buffer at `0xfe967000`, 2,490,368 bytes; the panel showed the firmware's coloured square from power-on |

**What that settles of section 4.**

* **Where the buffer is.** The firmware answers a bus address: the top two bits are its own, and the memory is at
  the low thirty (`0x3e967000`). It is not at one place: on the board both buffers *end* at `0x3ebc7000` and begin
  as far below as their size, so a larger display begins lower (1920 by 1080 at 32 bits would begin near
  `0x3e3de000`, by this arithmetic and not by measurement). QEMU puts it elsewhere (`0x3c100000`). The kernel maps
  nothing between `0x3c000000` and `0x40000000` on a Pi today, and those addresses are in the piece cut for
  virt's PCI windows. So the screen needs a piece of its own, a range and not an address, and the kernel must
  refuse a buffer the firmware puts outside it.
* **A monitor at power-on.** With none, the firmware names no display (0 by 0). With one it does not recognise it
  names 656 by 512 and gives a buffer nobody sees. The panel here (7 inch, 1024 by 600) does not say what it is,
  and the socket is the second: four lines of `config.txt` on that card force it (`hdmi_force_hotplug:1=1`,
  `hdmi_group:1=2`, `hdmi_mode:1=87`, `hdmi_cvt:1=1024 600 60 6 0 0 0`). They are that card's and that panel's,
  and are not in `board/config.txt`.
* **The order of the colours** is the firmware's to say: asked for 1, the board answered 0 and QEMU 1. The
  drawing must use what was answered.

Nothing has been drawn. The line's length on the board (4,096 for 1,024 pixels) is four bytes a pixel with no
padding; the buffer is 608 lines long for a display of 600.

## 10. The nine steps, put to the builder *(2026-12-04)*

Eight of the nine are built and pass tests the builder never saw: `outq`, `term` and `paint`, 374 lines, in a
staging repository and not here yet. Step 9 (the font file) was not built: the request was too long for the
builder's reply. The requests, the judge, the run and its reading are in cancho-forge,
`docs/feature-pipeline.md` sections 11 and 12, and `spike/feature/screen/`. Two faults of section 7 came back
from the agent that wrote the requests: byte 127 is "a block" in step 2 and blank in step 9; and the grid is
bytes, not numbers, because 255 by 255 numbers do not fit one array.

## 11. Text on the panel *(2026-12-04, 0.0.95; one board, one session, the kernel run from memory)*

**What was built.** `src/pi_screen.cho` (named for the board: a Pi's firmware gives the pixels; another board's
screen is another module under the same command) asks for the buffer and writes pixels, and nothing else in it
decides anything: `term` says where each byte goes and when the grid goes up, `paint` gives every offset, colour and
row of a character. `base.putc` puts each byte the console says in a queue at the end of the kernel's state, and
the shell's loop (`tick`) draws what waits there before every key. `screen on` asks for the buffer; `screen` alone
still only asks what the firmware says.

**Authority.** One new piece, `px`, `0x3c000000..0x3eff0000`, cut out of the piece that was virt's PCI windows (which
now ends at `0x3c000000`); `docs/authority.txt` carries it. A Pi maps `0x3c000000..0x3f000000` as device memory. A
buffer the firmware puts anywhere else is refused before a pixel is written.

**Seen.**

| where | what |
|---|---|
| QEMU 11 `raspi4b`, a screenshot taken by QEMU's monitor | `screen on: 640 by 480, 80 by 30 characters, colours in order 1`; `mem` and `help` after it: the lines wrap at column 80 and the picture had gone up, the prompt on the last line |
| QEMU 11 `raspi3b` | the same line; no picture taken |
| QEMU `virt` | `screen: this board has no firmware to ask, or it did not answer` |
| the board, the 1024 by 600 panel | `screen on: 1024 by 600, 128 by 37 characters, colours in order 0`, then `about`, `help` and `uptime` answered at the console as before. **The owner's photograph of the panel** shows light text on dark blue: what the console had said before the screen was on (the queue's latest bytes, from `net dhcp` on), then `screen on`, `about`, `help` wrapped at the panel's right edge, `uptime` and a prompt |

The blue is the colour asked for, with the order of colours the firmware answered (0 on the board, 1 in QEMU), so
the order is read the right way round in both.

**Not seen, not done.**

* **The picture going up on the board.** 37 lines had not been filled when the photograph was taken. After a line
  goes up every cell is drawn again from the grid (606,000 pixel writes on this panel); how long that takes on the
  board is not measured.
* **The first lines of a start.** The queue begins when the shell's loop first runs, so what the kernel says before
  its first prompt is not kept. `screen on` is typed, or is a line of `BOOT.TXT`; it is not done by itself.
* **What is printed while a command runs** appears when the prompt comes back, not as it is printed.
* **`outq` and `paint.scroll_plan` are built and tested and not used.** The queue needs an array of its own and the
  kernel's state is one array with no way to lend a part of it, so the queue in `base.putc` is nine lines written by
  hand with the same rule (full, the oldest byte is lost). That is a fault of section 7, which gave the step a
  shape the kernel could not take. The plan for a scroll waits for the measurement above.
* **The font** is Spleen 8x16 2.3.0 (BSD 2-Clause; `board/SPLEEN.LICENSE`), as a table in `pi_screen.cho` made once
  from `spleen-8x16.bdf` by the Python judge's reading of the format (`tests/screen/oracle.py`), since step 9 was
  not built. The real file was accepted by that reader as it is. Character 127, which the font does not have, is
  drawn as a block by hand.
* **No test in CI turns a screen on**: CI's QEMU has no `raspi4b`. CI runs the pure modules' tests and compiles the
  rest.

## 12. A greeting when the screen comes on *(2026-12-06, asked for by the owner)*

The panel showed only what the console said, so a board that had just started looked like any terminal. Now
`screen on`, when it has the buffer, says the system's name in large letters and two lines under it, so that whoever
looks at the board sees what it is.

* **Where.** `src/hello.cho` holds the text and nothing else (no state, no device); `pi_screen` says it right after
  `screen on: ...`. It goes through the console like every other line, so the serial log has it too, once a screen.
* **When.** Only when a screen comes on: at a board's start that is BOOT.TXT's `screen on`, the first line of the
  card's file, so the greeting is at the top of the panel. A machine with no screen (QEMU's virt, a board with no
  monitor) prints nothing new, and no test of the console changes.
* **What.** Plain ASCII, 53 columns, so that it fits the panel's 128 and an 80-column terminal on the serial line:
  the name drawn with figlet's `slant` font, then "an operating system built for agents, written in cancho" and
  "authority is lent, not given. type `help`.".

## 13. The screen must not cost the console its characters *(designed and built 2026-12-06, 0.0.116; shown on one Pi 4)*

**What the board showed.** With `screen on` in `BOOT.TXT`, a line of 250 characters typed at once on the serial
console (as the console's script on the other machine types every line) arrived with the first 60 or so whole and then
about every other character gone. The same line typed two characters every 50 ms arrived whole (docs/demo-arm.md,
section 12). That makes the first try at a model's question an unknown model's name and a scrambled question: no
harm, by chance. A line that lost the right characters is another command, and the line-too-long rule of 0.0.113
cannot see it, since the line is shorter, not longer.

**Why.** The shell's loop calls `pi_screen.tick` before every character it reads. Each tick that has a byte queued
decodes the whole font from hex (1,520 bytes), copies the grid of 4,736 cells out of the kernel's state and back, and
draws: about two characters' time at 115,200 baud. The PL011 keeps 32 characters while it waits, so after about 64
the line loses one in two. A line that wraps makes the tick redraw every cell, which is longer again. QEMU's serial
port waits instead of losing, and the virt machine has no screen: CI cannot see it.

**The rule.** What the console reads comes before what the screen draws; the screen only mirrors it, and
`base.putc`'s queue (8,192 bytes, the oldest lost and counted when full) already lets it fall behind.

1. **The screen draws when the console has been quiet for 50 ms.** Each character read from the serial port is
   stamped (`pi_screen.typed`). The shell's loop ticks the screen only when the last was 50 ms ago or more. While it
   waits for a character, `getc` returns a new value, -9, when the screen is on, has something to draw, and the
   console is quiet, and the loop ticks it. A person types slower than one key in 50 ms, so the echo stays live.
   A line that comes at once is drawn when it ends. `screen on` itself (the buffer asked for) is not held back.
2. **A tick gives way to a character.** While it applies the queue, every 32 bytes, and while it redraws the whole
   grid, between rows, the tick looks at the serial port's flags. If a character is waiting, it stops: the bytes not
   yet applied stay queued, and the row it had reached is kept (+15 of the screen's numbers, the row + 1, 0 when none
   is due). The next tick goes on from there. A row is 128 cells, well under the 32 characters' time the port keeps.
3. **Nothing else changes.** No new command, no new authority: `tick` already holds the console's `Mmio`, and reads
   only its flags register.

**Shown when.** On the board, with the screen on, the same 250-character `echo` typed at once comes back whole,
twice. A line of 600 characters typed at once is refused whole as too long (none of it lost silently). The panel
still shows each line after it ends, which the owner checks by looking. The model's question is typed at once and
runs. In QEMU, on both backends, every existing test passes; the screen tests of the `raspi` machine still find
their text.

**What would show this wrong.** A line typed at once still loses characters with the screen on: then something
other than the screen takes the time, and the same line with the screen never turned on (a card without `screen on`)
tells the two apart.

**As built, on the board** (the Pi 4, one session, the kernel run from memory, the card untouched; `BOOT.TXT` turns
the screen on): the 250-character `echo` typed at once came back whole twice, where the kernel before lost about one
character in two; a line of 600 characters typed at once was refused whole (`console.line-too-long`) and the next
line ran. In QEMU (`raspi3b`, the screen on) a 240-character line comes back whole, and CI's console tests pass.
Not measured: how long a tick and a whole redraw take, and the panel's text, which the owner looks at.

**A defect of this, found 2026-12-07.** `write --create --stdin KEYS.TXT` typed at the console stopped the board after
one character: no console, no SSH, no watchdog. While a console program is away, what is typed waits at the serial
port for it. The screen had that one character's echo to draw, the port had a character waiting, so `tick` drew
nothing; but `getc` answered -9 at once every time, before it could let the program have its turn, so nobody read the
port again. Fixed: -9 only while the port has nothing waiting. Not shown in QEMU, whose serial port is handed the
whole line at once; shown on the board by the same line (docs/arm-key.md, section 7).

## 14. The Pi 5's HDMI *(asked for by the owner 2026-12-08; built and shown on the bench's Pi 5 the same day)*

**What is there.** On the Pi 4 nothing here drives HDMI: the firmware brings the monitor up before the kernel starts,
and `screen on` asks it, through the mailbox, for a buffer to draw in (sections 9 and 11). On the bench's Pi 5 the
monitor shows the firmware's own screen at power-on and goes black when cancho-os starts, so the firmware has brought
it up there too. What `screen` lacks on a Pi 5 is the mailbox: `sent` (and `firmware.fw_ask`, which `net eth` uses for
the board's address) knows the Pi 3's and the Pi 4's, and answers "no firmware" on a Pi 5. The Pi 5's mailbox is the
same part at `0x107c013880` (`bcm2712.dtsi`), and `fw` already holds that address since the Ethernet change.

**Not known, and the first try says:**

- whether the Pi 5's firmware still answers the framebuffer tags (`0x40001` and the rest). Linux on a Pi 5 does not
  ask it: it drives the display itself (KMS);
- where it puts the buffer. On a Pi 4 it is below 1 GB, inside `px` (`0x3c000000..0x3eff0000`); a Pi 5 has no
  memory set aside for the GPU, so the buffer may be anywhere. `screen on` refuses a buffer outside `px` and never
  writes it, so a wrong guess costs nothing;
- whether the firmware's answer carries a bus alias in its top bits, as on a Pi 4 (masked by `& 0x3fffffff`).

**The design, in two steps.**

1. **The mailbox on a Pi 5.** `sent` and `fw_ask` take `k[1] == 5` to `0x107c013880`; nothing else changes. Then
   on the board: `screen` (asks and sets nothing) says what the firmware names; `screen on` asks for the buffer and
   either draws or says why not. For that try only, a test image (not committed) prints the buffer's address and size
   when it refuses them. `net eth` gets the board's own address from the firmware as on a Pi 4.
2. **`px` where the Pi 5's firmware puts the buffer**, if step 1 shows it outside: a second range in the same bound,
   mapped as device memory on a Pi 5 only, sized from what was measured. Designed after step 1, with the numbers.

**If the firmware does not answer the framebuffer tags on a Pi 5**, there is no small step: the display would need a
driver for the BCM2712's display pipeline (HVS and the HDMI controller), larger than anything in `drivers.md`. That
is a decision for the owner then, not now.

**Decisions for the owner.** Step 1 as written, with its one board try (the monitor on the Pi 5, the card moved as
before).

**What the board said (2026-12-08, the mailbox step in a test image).** `screen`: "the display 1920 by 1080, the
buffer 1920 by 1080, 16 bits a pixel, order 0, 3840 bytes a line". So the Pi 5's firmware answers the mailbox and has
the monitor up. `screen on` was refused ("not the one asked for"); the whole answer, printed by the test image: the
sizes as asked (1920 by 1080), the depth answered as 32 and the order 0, but the buffer at `0x3f800000`, `0x3f4800`
bytes (4,147,200), and `0xf00` (3,840) bytes a line. That is 16 bits a pixel: the firmware said 32 and gave the
16-bit buffer it already had. The buffer is also outside `px`, and outside what the kernel maps on a Pi 5.

**Step 2, proposed.**

- **`px` gains `0x3f400000..0x40000000`**, mapped as device memory on a Pi 5 only, and taken by `screen on` only on a Pi 5.
  On a Pi 3 those addresses are its peripherals (its USB controller is at `0x3f980000`), so the range is never accepted
  there. No other bound holds anything in it.
- **The depth**, one of:
  (a) one line under `[pi5]` in `board/config.txt`, `framebuffer_depth=32`, so the firmware's own buffer is 32 bits and
  the drawing is the Pi 4's, unchanged; tried first on the card with the test image, which then says where a 32-bit
  buffer is put;
  (b) drawing in 16 bits when the firmware gives 16 (`paint` already computes 16-bit pixels; `cell` and the clearing
  would take the depth from the answer). Works whatever the firmware's setting is, and costs about 30 lines.

**Decided and built (2026-12-08).** The owner left the choice to the proposal's author: (b), drawing in 16 bits, since it
needs nothing from the card and works whatever the firmware's setting. As built:

- `screen on` takes the depth from the line's length (`pitch`), not from the depth the firmware names: 32 bits when the
  line holds four bytes a pixel, 16 when it holds two, refused otherwise. `k[p + 17]` keeps it.
- At 16 bits a cell's row is four 32-bit writes of two pixels each, the left one in the low half; the left margin is
  made even so every write is aligned. The colours are `paint.pixel` at the depth answered; the background is cleared
  eight bytes (four pixels) at a time.
- `px` is `0x3c000000..0x3eff0000,0x3f400000..0x40000000`; the second range is mapped (device memory) on a Pi 5 only,
  and a buffer there is taken only on a Pi 5. `docs/authority.txt` changed by that range alone.
- The mailbox on a Pi 5 (`sent`, `fw_ask`) as step 1 said.

**On the board.** `screen on`: "1920 by 1080, 240 by 67 characters, colours in order 0"; the owner read the greeting,
the prompt and `echo`'s answer on the monitor. QEMU's Pi 3 and Pi 4 still draw at 32 bits (640 by 480).
