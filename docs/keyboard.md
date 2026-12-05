# A keyboard: a USB keyboard types at the console

**Status (2026-12-05, later): a USB keyboard types at the console in QEMU (section 9.7): `usb`, then `usb keyboard on`. On a real board it is not tried. Earlier the same day: the driver and its join were designed against the USB layer as built (section 9). Before that (2026-12-04): the host part is built and is in this repository, in no kernel build. The 13 host items of section 5 were cut into 19 steps, and all 19 were built by a small-model builder and pass tests it never saw: four pure modules (`usb_desc`, `hid_kbd`, `keymap`, `typed`), 1,388 lines of cancho. The first run built 15 of 19 (one step not built, three built on it not judged); a second run of those four built them all (cancho-forge `docs/feature-pipeline.md`, sections 16 to 20). The modules are in `src/` and their tests in `tests/` (the builder's, `*_stepNN_test.cho`, and the held-out ones, `*_heldNN_test.cho`, made by `tests/keyboard/oracle.py`; 38 files, run in CI on any machine); `build.sh` does not name them. Nothing is joined to the controller, and nothing was run in QEMU or on a board.** Every fact
below is *read*: from this repository (file:line), or from the research of this run (`research.md`, cited as
R and its section, with the source it names). This is the third feature taken through the pipeline of
cancho-forge's `docs/feature-pipeline.md`, after Wi-Fi ([`wifi.md`](wifi.md)) and the screen.

## 1. The brief

**The sentence.** A USB keyboard plugged into the machine types at cancho-os's console.

**In.** From the bytes a USB device gives (its configuration descriptor, its 8-byte reports) to the bytes the
console's readers take as they take a serial key: judging whether a device is a keyboard this driver takes,
keys pressed and released, the byte or bytes of a key under its modifiers and a layout, repeat, the lamps, and
the place where typed bytes join what the console reads.

**Out.** The USB controller: xHCI start-up, ports, slots, transfers (#94, #97) are other people's work in
progress and are not designed here. Hubs. A screen: an unmerged branch draws console text on a monitor; `main`
has none and nothing here imports or needs it. Mice, media keys, the report protocol and its descriptor, a
keyboard on the Pi 5 (CLAUDE.md:89-90), more than one keyboard at a time.

**Done, in this round.** The pure modules of section 5 exist, each passes tests made from bytes another
implementation or a specification produced, on any machine, and one of those tests feeds recorded reports in
and reads the console's bytes out. Nothing goes to a board. Nothing is joined to xHCI.

**Done, later.** (a) In QEMU `virt`, in CI, both backends: a key sent to QEMU's `usb-kbd` by a script is a
line the shell runs. (b) On a Pi 4: a person types `about` on a USB keyboard and the console answers. (b)
needs the controller's PR 169 merged and what section 8 lists as not there, and is claimed only when seen,
one board, one session.

**Lines to rewrite when (a) lands** (they are not rewritten by this design):
`docs/ROADMAP.md:6` ("Terminal = UART. USB keyboard ... deferred indefinitely"); `docs/usb.md:9-16` ("One
purpose", "Not for: a keyboard"); `docs/usb.md:96-98` (D3, if the owner takes decision D8 below);
`docs/screen.md` section 1 ("Not part of this: a keyboard"), on its branch; the README and `docs/index.html`
where they say the console is the serial line only; CLAUDE.md's lines on kernel.cho's length and on USB.

## 2. What exists and what is missing

From `map.md` of this run (read at HEAD `5547dd7`).

* **No input layer.** Five places read the PL011 themselves through `con`: `getc`, the shell's keys
  (src/kernel.cho:169-220); BOOT.TXT's stop key (kernel.cho:1506-1509); `load` (kernel.cho:1356-1401, a file's
  bytes, not typing); `ksys.key`, a program's input (src/ksys.cho:78-114); `wifi.typed`, a passphrase
  (src/wifi.cho:823-840). A key is an `int` holding one byte; `getc` also answers -2 to -8, which are not keys.
* **What the shell does with a byte** (kernel.cho:1721-1806): 13 or 10 runs the line, 127 or 8 erases, 32 to
  126 is kept and echoed, anything else is dropped. No history, no cursor keys.
* **USB today**: `src/pci.cho`, `src/xhci.cho` (command `usb`, QEMU `virt` only), `src/xhci_trb.cho` and
  `src/xhci_ring.cho` (pure). Nothing is read from a device: no descriptor, no report (map part 2). CI says
  Enable Slot is "not yet asserted" (.github/workflows/qemu.yml:646-647). That is `main`. **PR 169** (branch
  `usb-enum-design`, not merged; its people's word of 2026-12-04, not read here) names every device, through
  hubs, in QEMU and on the Pi 4: `src/usb.cho` (port reset, slot, address, control transfers on endpoint 0,
  hubs), `src/xhci_ctx.cho` and `src/xhci_trb.cho` (pure, against `tests/usb/oracle.py`), `src/xhci.cho`.
  It configures no device but a hub, opens no endpoint but 0, and keeps nothing between two `usb` (section 8).
* **Room.** `src/kernel.cho` is 1,994 lines (1,995 on PR 169's branch, 1,998 once the screen merges) and `src/ksys.cho` 1,983, of the rule's 2,000. `getc` has 20
  parameters and is not lent `xh`; the `system ksys(...)` block lends 19 values of the compiler's 20
  (CLAUDE.md:238).
* **Missing**: the seam (no signature or buffer exists for "bytes handed up"); any reader of a descriptor; any
  reader of a report; a layout; repeat; a place where a byte that is not the UART's joins readers; a poll of
  the controller in `getc`; a way for a test to press a key (test.sh:53-54 starts QEMU with `-monitor none`).

## 3. The facts the design stands on

1. **A boot keyboard is known from three bytes of its interface descriptor**: class 3, subclass 1, protocol 1
   (offsets 5, 6, 7). Its report descriptor need not be read. *R2; HID 1.11 sections 4.2, 4.3, Appendix B, F.5.*
2. **A configuration is walked by length**: each descriptor begins with its length and its type, the next is
   at `offset + length`; a longer one than expected is legal and skipped by its own length, a shorter one is
   invalid. A length under 2 does not advance (an inference, not a quoted rule). A composite device has several
   interfaces: every one is looked at, not the first. *R4, R16; USB 2.0 section 9.5.*
3. **A device starts in the report protocol, not the boot protocol.** The host sets the boot protocol after
   configuring, every time. *R3; HID 7.2.6, F.3, F.4.* This changes the design: the driver sends Set_Protocol
   before it believes a report, and the layer below must offer a control request (section 4, the seam).
4. **The boot report is 8 bytes of state, not events**: byte 0 the eight modifiers, byte 1 to be disregarded,
   bytes 2 to 7 up to six keys in no order, each the usage number of page 7; 0 is an empty place, 1 to 3 are
   not keys. Presses and releases come from comparing two reports. *R1, R10; HID Appendix B.1, C.*
5. **Rollover**: with too many keys down all six places hold 1. Four readers (OpenBSD, FreeBSD, NetBSD,
   Linux's generic HID) ignore such a report and keep the keys they had; Linux's small `usbkbd.c` does not, and
   releases and presses every held key. *R10.* The design ignores the whole report.
6. **Repeat is the host's.** The keyboard only says what is down. Set_Idle(0) makes it speak only on a change;
   without it a boot keyboard sends the same report at every poll. *R9; HID Appendix C, F.3, 7.2.4.* So
   repeat needs a clock, and the design must be right whether or not Set_Idle was obeyed.
7. **The lamps are the host's too.** Caps Lock is a key like any other; the host keeps the state and may light
   the lamp with a one-byte Set_Report (bit 0 Num, 1 Caps, 2 Scroll). Set_Report is optional for the device.
   *R11; HID Appendix B.1, C, G; HUT footnote 6.* So a lamp that does not light is not an error.
8. **Get_Report is not to be relied on**: Linux marks every boot keyboard as not to be polled that way. *R16;
   Linux `usbhid/hid-core.c:997-1003`.* The design never asks it, so the seam needs no control transfer *in*.
9. **On a Pi 4 every USB 2 socket is behind a hub.** The VL805's USB 2 root hub has one port, and on it a
   four-port VIA hub. *R17; raspberrypi/linux issue 3962.* `docs/usb.md` D3 says hubs are out on `main`; PR 169 walks
   hubs, and on the board its `usb` names a keyboard as "port 1.4: 36b0:3006 class 00, full speed" (its
   people's word): behind the hub, as R17 said, and full speed, so the hub's translator carries it. Class 00
   at the device is fact 1: the class is at the interface. This does not change the host work.
10. **A usage names a position, not a character.** The Spanish keyboard sends the same numbers as the US one
    for different legends; nine ASCII characters are reached there only with AltGr and two only through a dead
    key. *R6, R7; HUT chapter 10; OpenBSD `ukbdmap.c`.* So the layout is data, apart from the code.
11. **What a serial terminal sends**: Enter 13, Backspace 127, Tab 9, Escape 27, Ctrl with a letter the
    letter's low five bits, an arrow three bytes (`ESC [ A` to `D`). *R8; Linux `keyboard.c`, `defkeymap.map`;
    the Ctrl rule from memory.* The shell today would keep `[A` of an arrow (map part 1).
12. **QEMU's `usb-kbd`**: one configuration of 34 bytes, interface 0, endpoint `0x81`, 8 bytes, high speed on
    `qemu-xhci`; one key event a report; a key can be sent with no display through a monitor (`sendkey`).
    *R14, R15; QEMU 8.2.2 `hw/usb/dev-hid.c`, `hw/input/hid.c`.* The bytes were computed from the source, not
    captured, and the monitor path was read, **not run**. PR 169's people saw it as `0627:0001` on port 5,
    the first port that is not SuperSpeed, which agrees with R14.
13. **An interrupt transfer's event carries no data**: the report is in the buffer, its length is what was
    asked less the residual, a short packet is data, and no report yet is no event at all. *R13; xHCI 1.2
    section 6.4.2.1 (1.2c was not fetched).*

**Not found, and the design does not need it:** the largest configuration a real keyboard gives; a list of
keyboards whose boot protocol is broken; a capture of a real keyboard's bytes (R, "Not found").

## 4. The parts

Names are by what a thing is. A HID keyboard is not a Pi's or a VL805's: none of these files is named for a
chip or a board, and none may read `k[1]` (the board).

| part | file | what it is | holds | row |
|---|---|---|---|---|
| descriptor walker | `src/usb_desc.cho` | USB's own descriptors as bytes; shared with any class (#95's serial line too) | nothing | `[]` |
| keyboard reader | `src/hid_kbd.cho` | is this a boot keyboard and where do its reports come from; reports to presses and releases; locks; the class requests' bytes | words of a slice it is handed | `[]` |
| layout | `src/keymap.cho` | a key and the modifiers to bytes; the tables | nothing | `[]` |
| typing | `src/typed.cho` | repeat, the queue of typed bytes, and the one function that joins the four | words of a slice it is handed | `[]` |
| console input | `src/console.cho` *(later)* | the five readers' one way to ask "does a key wait" and "take it": the UART, then the queue | `con`, `k` | `mmio` of the UART |
| the driver | `src/usb_kbd.cho` *(later)* | asks the layer below, calls the four pure modules, puts nothing on the console itself | `xh`, `k`, a buffer | what the layer below's functions need, and never `con` |

*(2026-12-05: a fifth pure module, `src/kbd_drive.cho`, holds what the driver decides; `usb_kbd` is lent `con`
after all, in its command only, never in its poll; `console` is two functions. Section 9.)*

**State is the caller's, at a place the caller names.** The screen run built a queue that wanted an array of
its own, and the kernel could not use it: its state is one array and no part of it can be lent
(`docs/screen.md` section 11, on its branch). So every function here that keeps anything takes a slice **and
the place in it where its words begin**, and judges that the words it needs are inside the slice before it
touches one. The kernel will give it a run of `k` (kernel.cho:1814 sets the length); a test gives it a small
slice. The words are not a session's: nothing goes in `sshd.word`'s list.

**Never, on any bytes or numbers** (all four pure modules): no trap. A length is judged before an index is
made from it; a slice too short is a refusal, not a read past its end; every number from outside (a length in
a descriptor, a count, a clock) is judged before arithmetic is done on it (CLAUDE.md:152-153). No capability,
no import of the kernel, no heap. Refusals are numbers that say why, never a word printed.

**The clock is an argument** (milliseconds since the start), as TCP's is (CLAUDE.md:34). A test moves time by
passing another number.

### The seam below: what the controller hands up and is asked for

> **No longer true as written (2026-12-05).** What follows was a proposal. The layer is built (cancho-os PR
> 171; `docs/usb.md`, "Endpoints, as built") and differs in four ways: S0 is done; S3 takes five numbers and
> not 8 setup bytes; S4's "nothing yet" is 0; S5, "gone", is **not built**. The notes in italics in the table
> ("Not in PR 169") are out of date: S2 and S4 exist. The offer of H3 was not taken: the layer computes the
> interval itself. Section 9 is the design against what is there; this text is kept as what was asked.

Proposed to the people of #94 and #97, to agree or object. A device is a small number the layer below gives
(its slot). **Before any of S1 to S5 (S0): the controller is left running and a device's slot is kept from
one poll to the next.** PR 169 does neither (each `usb` resets the controller and forgets the slots), so S0 is
the first thing asked of the layer below, and it is a change of that layer's shape, not an addition. Every answer is a number; nothing waits longer than a stated count (usb.md D4); bytes are
**copied into a slice the caller owns**, never lent in place, because the rings' memory is device memory the
controller writes on its own (usb.md D6) and the pure modules take slices.

| # | asked of the layer below | answers |
|---|---|---|
| S1 | **the configuration** of a device, by index, copied whole into a slice with room for 1,024 bytes (the layer asks 9 bytes, reads the total, asks again: R4) | the count of bytes; or refused: longer than the room, the device stalled, no answer in time, gone. *PR 169 has control transfers on endpoint 0; whether it reads a whole configuration of a device that is not a hub was not said* |
| S2 | **configure**: this configuration value, and open this endpoint (address, packet size, the descriptor's interval, as `hid_kbd` read them). Set_Configuration and Configure Endpoint belong together (R5; xHCI 4.3.5), so they are one request and the layer's. *Not in PR 169: only a hub is configured, and no endpoint but 0 exists* | done; or refused as above |
| S3 | **a control request with no data, or with up to 8 bytes out**: 8 setup bytes the class made. No request with data *in* is needed (fact 8) | done; stalled (a normal answer: fact 7); no answer in time; gone |
| S4 | **a report, if one came**: copied into a slice of 8, for this device and endpoint. Never waits. The layer keeps one transfer asked and asks again when it has handed one up. *Not in PR 169: it needs an interrupt-in endpoint context, a transfer ring of the device's own and Normal TRBs. A report is the event that names that transfer's TRB address, never "the next event", and an event is read last word first (both learned on the board; QEMU shows neither)* | a count above 0 (asked less the residual; a short packet is data); 0, nothing yet; or stalled, error, gone |
| S5 | **gone** is said by any of the above after the port said so (usb.md D5) | |

Also handed up when a device appears: its speed, as xHCI numbers it (1 full, 2 low, 3 high, 4 super); the
device's own, not its hub's (the board's keyboard is full speed behind a high-speed hub). Memory is the layer
below's to find: PR 169 gives a device one ring page (endpoint 0's) of two pages, 13 devices in the region,
and S4 needs a second ring and 8 bytes for the report in device memory, which changes that count. The
layer below needs to know nothing of HID. The interval field of the endpoint's context is arithmetic on two
numbers and is offered as a host step (H3) so both sides compute it one way; if #94 already has it, H3 is dropped.

Which class takes a device: each class has one pure question ("is this configuration mine, and what do I
need opened"). `hid_kbd`'s is H2. The asking of each class in turn is the layer below's, or a few lines above
it; it is not designed here.

### The seam above: where typed bytes join the console

One queue of bytes in the kernel's state (H10). The driver puts bytes in; a reader takes a serial byte if one
waits, else a byte of the queue. The keyboard never echoes and never calls `putc`: echo is the reader's, as it
is for a serial key, so what is typed shows wherever the console's output goes (the serial line on `main`; a
screen too where one exists, with no line of this feature knowing). A typed byte has no session: it is the
console's (`k[26] == 0`), which is decision D4. Which of the five readers take from the queue is decision D1;
the queue does not know its readers.

## 5. The work

Every item is **host**, **machine** or **decision**. The host items are in an order that builds; Cut sizes them.

### Host: pure, proven on any machine from bytes

Vectors never come from these modules' own output (CLAUDE.md:32). They come from: the HID specification's own
tables (Appendix C's twelve reports with their events; F.5's example report); QEMU 8.2.2's descriptors and
report sequences (R14, R15: computed from its source, to be replaced by a capture when one exists); a second
implementation in Python written from this section alone (as `tests/wifi/oracle.py`), which also makes
configurations that are cut, composite and wrong; the US table of Adafruit's and TinyUSB's files (MIT, written
independently, agreeing on all 95 characters: R7, R19); OpenBSD's `ukbd_keydesc_es` (BSD); Linux's formula
for H3 (as an oracle only: GPL, docs/drivers.md). A file written from a BSD or MIT source carries its notice.

**H1. `usb_desc`: one step of the walk.** Given bytes, how many of them count (`n`), and an offset: answers
the descriptor there as its length, its type and the offset of the next. Refuses, each with its own number:
the offset is below 0 or above `n`; fewer than 2 bytes are left (the end, when exactly 0 are left: a different
number, since it is not a fault); the length byte is under 2; the length runs past `n`. `n` above the slice's
length is refused before anything is read.

**H2. `usb_desc`: a configuration's header.** Given bytes and their count: refuses unless at least 9 bytes
count, byte 0 is at least 9 and byte 1 is 2. Reads the total length (bytes 2..3, low byte first), the
configuration value (byte 5) and the number of interfaces (byte 4). Refuses a total length under 9. Answers
the count the walk must use: the smaller of the total length and the bytes given; and says separately whether
the bytes given were fewer than the total (cut), which is not a refusal here.

**H3. `usb_desc`: an interrupt endpoint's interval for the controller.** Given a speed (1 to 4) and the
descriptor's interval byte (0 to 255): for speeds 1 and 2, an interval of 0 is taken as 1, and the answer is
the position of the highest set bit of `interval * 8` (so 10 gives 6), held to 3..10; for speeds 3 and 4 the
interval is held to 1..16 and the answer is one less. Refuses a speed outside 1..4 and an interval outside
0..255. *R12; xHCI 1.2 Table 6-12.*

**H4. `hid_kbd`: is this a keyboard this driver takes, and where do its reports come from.** Given a
configuration's bytes and count. Walks it with H1, beginning at the offset the header's own length byte says (byte 0, which H2 allows to be
more than 9), over the count H2 answered. An **interface** is a descriptor of type 4; a candidate is one
whose alternate setting (byte 3) is 0, class 3, subclass 1, protocol 1. An interface of class 3, subclass 1,
protocol 1 whose alternate setting is not 0 is not a candidate and counts only as "class 3 seen". A type-4
descriptor shorter than 9, or a type-5 shorter than 7, is a broken descriptor wherever the walk meets it. For the first candidate in the order of the bytes, the descriptors after it and
before the next type-4 descriptor are looked at for the first **endpoint** (type 5, length at least 7) whose
attributes' low two bits are 3 and whose address has bit 7 set; its packet size is bits 10..0 of bytes 4..5.
A candidate with no such endpoint, or whose first such endpoint's packet size is 0 (no further endpoint of
it is looked at), is passed over and the next candidate tried. **The walk stops at the first candidate that
has its endpoint: nothing after it is read**, so nothing after it, cut or broken, changes the answer. Answers the configuration value, the interface number, the endpoint's address, its packet size and its
interval byte. Refuses, each with its own number: H2 refused; a broken descriptor met before an answer (a
length byte under 2; a short type 4 or 5; a length that runs past the count when the configuration was
**not** cut): what was seen before it is not believed; no interface of class 3 at all ("not a HID device"); class 3 but none
with subclass 1 and protocol 1 ("a HID device that is not a boot keyboard": a mouse, or a keyboard with no
boot interface); candidates but none with a usable endpoint. Other endpoints (an interrupt OUT, HID 4.4) and
the HID descriptor itself are skipped: neither is used. A configuration that was cut (H2) is judged on what
is there: a descriptor whose length runs past the count is then the end of the bytes, not a broken
descriptor, and the answer is the one of the three "none" refusals that fits what was seen. Exactly one
byte left before the count follows the same rule (H1 is unchanged: it answers "fewer than 2 left", not "the
end", which is for 0 left): in a cut configuration it is the end of the bytes; in one that was not cut it is
a broken descriptor.

**H5. `hid_kbd`: the class requests' bytes.** Given an interface number (0 to 255, else refused) and a slice
with room for 8 (else refused), writes the setup bytes of: Set_Protocol(boot) `21 0B 00 00 ii 00 00 00`;
Set_Idle(0) `21 0A 00 00 ii 00 00 00`; Set_Report for the lamps `21 09 00 02 ii 00 01 00`, whose one data
byte is H7's lamp byte. *R3, R5, R11; HID 7.2.* One function each, or one with a number that picks: Cut's choice.

**H6. `hid_kbd`: two reports to presses and releases.** State: the last believed report's modifier byte and
six key places (7 words), and two counts: reports ignored as short, and as rollover, one a report. Given a
report's bytes and count, and a slice for events with room for 20 (else refused, nothing changed; a good
report cannot make more than 20, so no event is ever lost and nothing counts that). A report
of fewer than 8 bytes is ignored and counted; of more, the first 8 are used. Byte 1 is not read. A **key** is
a value of bytes 2..7 from 4 to 255 that is not `0xE0..0xE7`; 0, 2, 3 and `0xE0..0xE7` in those places are
not keys and are skipped. If any of bytes 2..7 is 1, the whole report is ignored, its modifiers too, and
counted (fact 5: the next good report says the state again, so nothing is lost). Otherwise the events, in this
order: each key of the old six, in the order of its places, that is not among the new six: released; each
modifier bit 0 to 7 that was set and is clear: usage `0xE0 + bit` released; each bit that was clear and is
set: pressed; each key of the new six, in the order of its places, that is not among the old six and was not
already given in this report (the same value twice is one press): pressed. Then the new report is the state.
An event is a usage and whether it is a press. A count is a word of the state: the module says its place
by a function that answers a number (as `xhci_trb` gives its constants), and whoever shows it (the `keyboard`
command of D6) reads the word. A count that has reached 1,000,000,000 is not raised. A second function forgets everything (the device went, or the
protocol was set again): the state is all zero and no event is given. *R10; HID Appendix C.*

**H7. `hid_kbd`: the locks.** State: one word, bit 0 Num, 1 Caps, 2 Scroll. Given a press of usage `0x53`,
`0x39` or `0x47` the bit is flipped; a release, or any other usage, changes nothing. It begins 0. The lamp
byte is that word as it is (bits 3 to 7 are 0), which is H5's data byte. Answers whether it changed, so the
driver knows to send it. *R11.*

**H8. `keymap`: the table's form, and the US table.** A layout is what one reader answers, for usages
`0x04..0x64` and three columns: plain, with Shift, with AltGr. It is **rules and short rows inside the
module**, not an array held or handed in: no literal is longer than 12 bytes. "Data apart from the code"
(fact 10) means this: the reader is the only function that knows a character of a layout, and H9 asks it. A
layout read from a file is not built. A place holds 0 (types nothing), 32 to 126 (that
character), or 128 to 255 (reserved for a dead key: types nothing today). A reader given a layout's number, a
usage and a column answers the place, and 0 for a layout, usage or column that does not exist. Layout 1 is
US: letters `0x04 + n` give `a + n` plain and `A + n` with Shift; the 21 rows of R7's US table; `0x2C` a
space in both; every AltGr place 0; `0x32` and `0x64` as `0x31` (`\` and `|`). The digit keys' plain places follow a rule
(`0x1E..0x26` are `1` to `9`, `0x27` is `0`); their Shift places are one run of 10 characters, and the
eleven keys `0x2D..0x31`, `0x33..0x38` two runs of 11 (plain, Shift). *R7; Adafruit, TinyUSB, OpenBSD.*

**H9. `keymap`: a pressed key to bytes.** Given a usage, the modifier byte as it is now, the locks, a
layout's number, a mode (0 plain, 1 sequences) and a slice with room for 4 (else refused, its one refusal): answers how many
bytes it wrote, 0 to 4. A mode that is not 1 is taken as 0. In this order. (a) Fixed keys, whatever the layout: `0x28` and `0x58` give 13; `0x29`
27; `0x2A` 127; `0x2B` 9. (b) Keys that are sequences, written only in mode 1 and answering 0 bytes in mode
0: `0x52`, `0x51`, `0x4F`, `0x50` (up, down, right, left) give `1B 5B` then `41`, `42`, `43`, `44`; `0x4A`,
`0x49`, `0x4C`, `0x4D`, `0x4B`, `0x4E` (Home, Insert, Delete, End, PageUp, PageDown) give `1B 5B`, then `31`,
`32`, `33`, `34`, `35`, `36`, then `7E`. (c) The keypad: `0x54..0x57` give `/ * - +`; `0x59..0x61`, `0x62`,
`0x63` give `1`..`9`, `0`, `.` when Num is on, and when it is off are the keys End, Down, PageDown, Left,
nothing, Right, Home, Up, PageUp, Insert, Delete of (b). (d) A row of the table: the column is AltGr if bit 6
is set, else Shift if bit 1 or 5 is set, else plain; when Caps is on and the row's plain place is `a..z`, plain
and Shift are exchanged. A place that is 0 or above 127 gives 0 bytes. (e) Ctrl (bit 0 or 4) on a character
from (d): `0x40..0x5F` and `0x61..0x7A` give the character's low five bits; a space gives one byte whose value is 0 (the answer is 1); any other gives no
byte (the answer is 0). Ctrl changes nothing in (a) to (c). (f) Left Alt and both GUI bits change nothing. Every other usage
(F1 to F12, Print Screen, Pause, the locks, `0x65` and above) gives 0 bytes. *R6, R7, R8.*

**H10. `typed`: the queue.** State: a count of bytes waiting, a count lost, and room for 64 bytes, one a
word, in order. Put: given 1 to 4 bytes, either all are added or none is, and none is when they do not fit:
the **newest** are the ones lost, and the count of lost is raised by the number of bytes not taken (a put of
3 refused adds 3; it stops at 1,000,000,000 and is read as H6's counts are) (the reverse of the screen's queue: of typing, what was typed
first is what is meant; and half a sequence is never left). Take: the oldest byte, or "none". How many wait.
Empty it. A byte outside 0..255 is refused.

**H11. `typed`: repeat.** State: the usage that repeats (0 for none) and when it is next due. Arguments each
call: the clock, the delay before the first repeat and the period after it (each 1 to 60,000 ms, else
refused; a clock below 0 or above 2^62 is refused, so no sum overflows). **Pressed** (called only for a press
that gave at least one byte): that usage repeats, due at the clock plus the delay; it replaces any other.
**Released**: if it is the usage that repeats, none does. **Due?**: if one repeats and the clock has reached
its time, answers that usage and sets the time to the old time plus the period, or to the clock plus the
period if that is still not after the clock: one repeat a call at most, and none made up for time the kernel
was away. **Forget**: none repeats. A key that types nothing never repeats; modifiers changing do not stop a
repeat. *R9.*

**H12. `typed`: the join, from a report to the console's bytes.** One state block at one place, 102 words:
H6's 9, H7's 1, H11's 2, H10's 66, four settings (a layout's number, a mode, the delay, the period) and the
20 places H6 writes its events in, which are the block's and not a slice of the function's own (a pure
module has no memory but what it is handed). **Begun**: given the slice, the place and the four settings,
refuses a block not inside the slice, a mode that is not 0 or 1, a layout below 1, a delay or a period
outside 1..60,000; else writes the settings and makes every other word 0. **Set**: the same four with the
same refusals, changing those four words only (D3, D9 and D10 are answered through it). A layout's number
H8 does not know is not refused: its rows type nothing. Fed and ticked take the block and the clock, and
give H11 the block's delay and period. **Fed** a report and the clock: H6; for each event in order:
a release goes to H11; a press goes to H7, then H9 with the *new* report's modifier byte (which H6 has already made the state's) and the locks as
they now are; bytes given go to H10 and, when at least one was given, the press to H11. Answers whether the
lamps changed. **Ticked** with the clock: asks H11; a usage due is given to H9 with the modifiers and locks
*as they are now* and its bytes to H10. **Gone**: H6 and H11 forget; the queue and the locks are kept. This
is the test of the sentence that needs no machine: R15's reports for `sendkey shift-a` (`02 00 00..`, `02 00
04 00..`, `02 00 00..`, `00 00 00..`) leave exactly byte `0x41` in the queue; `a` pressed at 0 and ticked every 10 ms to 590, with a
delay of 500 and a period of 50, leaves three (at 0, 500 and 550); Appendix C's twelve reports leave what the oracle says.

**H13. `keymap`: the Spanish table** (layout 2), from OpenBSD's `ukbd_keydesc_es` only (the second source's
extra AltGr places are left out: R7 found the two disagree and neither is the keycaps). Places that are not
ASCII are 0; the four dead keys are 128 grave, 129 circumflex, 130 acute, 131 diaeresis and type nothing, so
`` ` `` and `^` cannot be typed on it until dead keys are built. Ordered last: decision D3 may drop or
replace it and no other step changes. Layout 2 is layout 1 except these rows (usage: plain, Shift, AltGr),
and every other AltGr place is 0. They are R7's table less its es.map-only places; R7 is a reading of the
source, so the judge checks each against OpenBSD's file before the step is believed.

| usage | places | | usage | places | | usage | places |
|---|---|---|---|---|---|---|---|
| `0x1E` | `31 21 7C` | | `0x26` | `39 29 0` | | `0x33` | `0 0 0` |
| `0x1F` | `32 22 40` | | `0x27` | `30 3D 0` | | `0x34` | `130 131 7B` |
| `0x20` | `33 0 23` | | `0x2D` | `27 3F 0` | | `0x35` | `0 0 5C` |
| `0x21` | `34 24 7E` | | `0x2E` | `0 0 0` | | `0x36` | `2C 3B 0` |
| `0x23` | `36 26 0` | | `0x2F` | `128 129 5B` | | `0x37` | `2E 3A 0` |
| `0x24` | `37 2F 0` | | `0x30` | `2B 2A 5D` | | `0x38` | `2D 5F 0` |
| `0x25` | `38 28 0` | | `0x31`, `0x32` | `0 0 7D` | | `0x64` | `3C 3E 0` |

(Characters in hex, the dead keys' numbers in decimal. `0x22` stays `5 %`.)

### Machine: needs QEMU with the controller working, or the board

*(2026-12-05: M2 is built by the USB session. M1, M3, M4, M5 and M7 are designed again in section 9 against
what M2 turned out to be; where the two differ, section 9 holds. M6, M8 and M9 stand.)*

**M1. Console input in one module** (`src/console.cho`: "does a key wait", "take it", for the readers D1
names). *QEMU, any board; needs no controller.* It is what makes room in kernel.cho and ksys.cho. Shown by:
every suite of CI passing unchanged on both backends, and `./authority.sh`'s diff showing no reader lent more
than it was. Needs D5.

**M2. The seam's functions in the layer below** (S0 to S5), on PR 169's `src/usb.cho`. *QEMU `virt`.* Its
people's work. Not there today: S0 (the controller left running, the slot kept), S2 and S4; S1 and S3 stand
on its control transfers. Shown by `usb` printing QEMU's 34 configuration bytes as R14 computed them (which
also checks R14), and by `usb trace` showing the Configure Endpoint and the first transfer event.

**M3. `src/usb_kbd.cho`, the driver**: S1, H4, S2, Set_Protocol and Set_Idle through S3 (a stall of Set_Idle
is not a failure: fact 6), then S4 at every poll into H12. *QEMU `virt` with `-device usb-kbd`*: PR 169's
`XHCI=1 USBDEV='-device usb-kbd' MACHINE=virt ./test.sh` already attaches it (QEMU's Pi 4 has no PCIe bridge:
`virt` only). The driver's buffers are inside the region `xh` already bounds, so `docs/authority.txt` changes
only by the functions that now carry `xh`, and that diff is read. Shown by the
CI check of (a): test.sh gets a monitor socket in place of `-monitor none`, a script sends `sendkey` for
`about` and Enter, and the serial output holds `about`'s answer. R15's monitor path was not run: this is
where it is found right or wrong.

**M4. The poll in `getc`** (after M1): the driver's poll and H12's tick beside `net_poll`, before `wfi`;
nothing is by interrupt (PR 169 polls everything). kernel.cho has two to five lines left, so the poll is a
function of a module called from a line that already exists. The
tick is 10 ms and QEMU's interval 8 ms (R14). *QEMU `virt`.* Shown by a held key (`sendkey a 1500`) typing
more than one `a`, and by the count of lost bytes staying 0 in the M3 check. On a board: not measured.

**M5. The lamps**: Set_Report through S3 when H12 says they changed. *QEMU `virt`*: the device's `pcap=FILE`
holds the request and its byte (R19; the tool's behaviour is from memory). *The board*: a person sees the lamp.

**M6. A program's input and the passphrase take typed bytes** (after M1, if D1 says so). *QEMU `virt`.* Shown
by `write F` fed by `sendkey` and ended with Ctrl-D, then `sum F`. One limit is known before it is built:
`ksys.key` waits in a loop of its own when no program is in the table (ksys.cho:102-105) and is not lent
`xh`, so nothing would poll the controller there; whether that loop is ever reached with a keyboard on was
not checked.

**M7. A keyboard unplugged** (`device_del` in QEMU, usb.md D5): H12's "gone", so no key repeats for ever.
*QEMU `virt`.* Shown by a key held, the device removed, and no further byte.

**M8. A keyboard on the Pi 4.** *The board only.* Needs PR 169 merged (it reaches the board's keyboard
through the hub, full speed, and names it) and M2 to M4 on it. An interrupt endpoint through the hub's
translator has not been tried by anyone; nothing here has a view on it. Shown by a person typing `about`.

**M9. A capture of a real keyboard's configuration and reports**, from any machine that has one (`lsusb -v`,
`usbmon`: R19), added to H4's and H12's tests as they are. *A machine with a keyboard; no kernel.* It is
what turns "computed from QEMU's source" into "recorded".

### Decision: the owner's

Each has a recommendation; no host step waits for any of them.

**D1. Which readers a typed byte reaches** (map 6.3). Recommended: the shell's line, a program's input, the
passphrase; not BOOT.TXT's stop key (the controller is not up in the first second) and not `load` (a file).
The queue does not know its readers, so the answer changes M1 and M6 only.

**D2. Echo with no screen** (map 6.4). Recommended: yes; what is typed is echoed where the console's output
goes, which on `main` is the serial line only. The keyboard is then of use with a serial line attached, or on
a branch with a screen. No step depends on it.

**D3. The layout** (map 6.5). Recommended: US built first (three sources agree); Spanish as H13; chosen by a
number in the state, set by a command (D6); characters that are not ASCII dropped, as the shell drops them
today; dead keys not built until someone wants `` ` `` or `^` on a Spanish keyboard. The table's form (H8)
already holds them.

**D4. Does physical USB carry the console's authority** (map 6.6). Recommended: yes, as the serial header
does, **but only after the keyboard was turned on** at the serial console or by a line of BOOT.TXT (D6): a
board that never asked for a keyboard takes none. A thing that says it is a keyboard can be a machine that
types; the queue is bounded (H10), and the driver answers which device it took so the shell can say so on the
console. Whether that is also a line of the record is part of this decision.

**D5. Moving console input out of kernel.cho and ksys.cho** (map 6.7). Recommended: yes, M1, as its own
change before any keyboard line, since neither file can take five lines more.

**D6. A command, and BOOT.TXT** (map 6.8). Recommended: `keyboard` (what is plugged, the layout, the counts
of H6 and H10) for a reader's key too, since it changes nothing; `keyboard on` and `keyboard layout <name>`
console and owner only; `keyboard on` allowed in BOOT.TXT, as it changes no disk and restarts nothing.
Generic words: the command names no chip.

**D7. What "done" is** (map 6.9). Recommended: as section 1 says, three separate claims (host; QEMU in CI;
one board), each said only when it is true.

**D8. Hubs** (fact 9; reopens usb.md D3). Overtaken: PR 169 builds hubs, in QEMU and on the board. What is
left of the decision is merging it and rewriting usb.md D3 with it; nothing of this feature waits for more.

**D9. Keys that are sequences** (arrows, Home, Delete: fact 11). Recommended: mode 0 (they type nothing)
while the shell cannot read a sequence, mode 1 when a reader can. H9 builds both.

**D10. Repeat's times, and Num Lock at the start.** Recommended: 500 ms, then every 50 ms; Num off, every
lamp dark. They are arguments and a starting word, not code.

## 6. What this design does not do, and what would show it wrong

**It does not:**

* read a report descriptor or use the report protocol. A keyboard with no boot interface is refused by H4
  with its own number. How many real keyboards that is: not found (R16).
* show more than six keys at once, or media keys (they are not in boot reports: R16).
* handle two keyboards, a keyboard that is also a mouse on one interface, or an interrupt OUT endpoint.
* build dead keys, non-ASCII characters, Alt as a prefix, history or cursor movement in the shell.
* debounce: OpenBSD waits 20 ms for keyboards that send a release and a press of one key 10 ms apart (R10).
  Not built; such a keyboard would type a letter twice, and that is how it would be known.
* say anything about the Pi 5, or about low-speed devices behind a translator.
* design the controller. S1 to S5 are a proposal; H3 is an offer.

**Left out on purpose:** Get_Report (fact 8); Set_Idle with a time, to make the device do the repeating
(U-Boot does: R9), because repeat would then depend on a request a device may refuse; applying the modifier
byte of a rollover report (the specification says it is valid, two drivers drop it, and dropping it is one
rule less: the next report says it again).

**What would show it wrong:**

* A real keyboard's capture (M9) that H4 refuses or reads wrongly, or whose reports H6 turns into keys nobody
  pressed. No real keyboard's bytes have been seen by anyone in this run.
* QEMU's `usb-kbd` sending something other than R14 and R15 computed: then M2 and M3 fail first, and the
  vectors made from those sections are wrong, not only the code.
* A keyboard that stays in the report protocol after Set_Protocol, or stalls it: H6 would then read bytes
  that are not a boot report. QEMU cannot show this (its report is the same in both protocols: R14).
* The people of #94 finding S1 to S4 cannot be answered as stated: a controller that cannot copy a report out
  at a poll without waiting, or that must own the choice of configuration. Then the seam changes and the pure
  modules do not, since they take bytes.
* The order of events in H6 mattering to something: HID says the order inside a report means nothing, and H12
  uses the new report's modifiers for every press in it. A keyboard that puts Shift and a letter in one report
  types the capital; one that puts the release of Shift and a new letter in one report types it plain.
* The tick: if `getc` does not come round within a keyboard's interval on a board, reports queue in the
  controller, not here. Not measured anywhere.
* 64 bytes being too few while a program is away and the console's keys are left (`k[4178]`, kernel.cho:171):
  the count of lost bytes (H10) is how it would be seen.

## 7. Changed after the cut's questions *(2026-12-04; `cut.md` part 4)*

| # | question | answered in |
|---|---|---|
| 1 | H4: a cut configuration against "a walk that refuses" | H4: the walk stops at the first candidate with its endpoint; in a cut configuration a length past the count is the end, not a broken descriptor |
| 2 | H4: an alternate setting that is not 0; a short type 4; a short type 5 | H4: not a candidate, "class 3 seen"; both short ones are broken descriptors |
| 3 | where H4's walk begins | H4: at the header's own length byte |
| 4 | H6's third count; how counts are read | H6: the count is gone; a count is a word at a place the module says, read by whoever shows it |
| 5 | a layout: rules inside the module, or an array | H8: rules and short rows inside the module, no literal over 12 bytes |
| 6 | H13's rows and the dead keys' numbers | H13: the table of 22 rows; 128 to 131 named |
| 7 | H12: the delay and period, the layout and mode, the 20 events | H12: four settings in the block, written by "begun" and "set"; the events are 20 words of the block (102 in all) |
| 8 | H9: Ctrl and space; a mode that is neither 0 nor 1 | H9: one byte of value 0; taken as 0 (H12's "begun" refuses it) |
| 9 | H10: the count of lost | H10: raised by the bytes not taken |
| 10 | H4 and H1: exactly one byte left before the count | H4: the end when the configuration was cut, a broken descriptor when it was not; H1 does not change |

## 8. Checked against the controller as built *(2026-12-04; PR 169's people's status, taken as their word)*

*(2026-12-05: this section is about PR 169. Its list "Not there and needed" is no longer true: PR 171 built
all three, and answered both questions under "Not said". See section 9.)*

Rules of H1 to H13 are unchanged. What changed here:

| where | change |
|---|---|
| 1, "Done, later" | (b) needs PR 169 merged and the three things below, no longer "#97 and a hub" |
| 2, USB today; Room | PR 169's files and what it does and does not do; kernel.cho's count on its branch and with the screen |
| 3, fact 9 | hubs are built there; the board's keyboard is seen at port 1.4, full speed, device class 00 |
| 3, fact 12 | `0627:0001` on port 5 was seen by them: agrees with R14 |
| 4, the seam | **S0 added**: the controller left running, the slot kept (not so today). S1: stands on their control transfers, a whole configuration not said. S2 and S4: not there. S4: matched by the TRB address the event names; an event read last word first. Speed is the device's own. A second ring a device changes their count of 13 |
| 5, M2, M3, M4, M8 | on `src/usb.cho`; their test line; authority.txt; the poll in a module from a line that exists; M8's needs |
| 5, D8 | overtaken by PR 169 |

**Not there and needed, in their words:** a device that is not a hub configured (Set_Configuration); an
interrupt-in endpoint (Configure Endpoint, its context, a ring, Normal TRBs); the controller and the slots
kept between two `usb`. **Not said, to ask them:** whether a control transfer with a data stage *out* exists
(S3's lamps need one byte out; Set_Protocol and Set_Idle need none); whether `usb_desc` (H1, H2) repeats a
walk `src/usb.cho` already has for hubs, in which case one of the two should go.

## 9. The driver, against the layer as built *(designed 2026-12-05; nothing of it built or run)*

Read for this section, in this tree: `docs/usb.md` ("Endpoints, as built"), `src/usb_dev.cho`, `src/usb_cfg.cho`,
`src/typed.cho`, `src/hid_kbd.cho`, `src/kernel.cho:164-221` and `:1766-1768`, `src/table.cho:170-190`, `test.sh`,
`tests/usb/peer.py`. Nothing was built or run. What the board said is the USB session's word (usb.md, "On the
Pi 4": one board, one session).

### 9.1 What the layer gives, and what follows from it

* `usb_dev.configuration`, `open`, `request`, `receive` are S1 to S4 (usb_dev.cho:287-350). Each reads the kept
  state out of the controller's region, does one thing and keeps it again (about 3,800 register accesses a call,
  counted from `usb.recall` and `usb.keep`, **not timed**).
* `request` takes five numbers and the data, not 8 setup bytes; it waits up to a second (usb_dev.cho:21).
* `receive` with `us` 0 answers 0 when nothing came (usb_dev.cho:178-190, read). The coordinator's note says -10
  can mean the same; the design takes both as "nothing came".
* **There is no "gone"** (usb.md: "Gone (S5) is not built"). An unplugged device gives -14.
* **`usb` starts the controller over**: slots are numbered again and nothing stays opened (usb.md, "What is built
  here", 1). A driver's slot is then stale: `receive` answers -2, or -1.
* **Nothing lists devices.** `slot_at` wants a place a person typed. A slot that holds nothing answers -2 to
  `configuration`, so the driver asks slots 1 to 63 in turn.
* **The real keyboard is silent until asked**: SET_IDLE 0 and SET_PROTOCOL 0, in that order, then 187 reports in
  10 s (usb.md). The driver sends both, in the order that was seen to work; HID's own text has them the other way
  round (fact 3), and which one mattered is not known.

### 9.2 The pure part: `src/kbd_drive.cho`

Edition 12, imports nothing, every row `[]`, no trap on any numbers: as H1 to H13. It decides; it calls nobody.
The machine part does what it says and tells it each answer.

**Where its words are: a block of its own, 16 words, straight after `typed`'s 102.** Not an extension of
`typed`'s block: that module is built and judged at 102 words, `typed.begun` zeroes exactly those, and the
driver's words must outlive a `begun`. One run of 118 words of `k` holds both (9.3). Every function below that
takes the block refuses with -1, nothing changed, when `at < 0` or `at > len(d) - 16`.

| word | holds |
|---|---|
| 0 | state: 0 off, 1 looking, 2 found, 3 opened, 4 idle asked, 5 reading, 6 ended |
| 1..6 | slot; configuration value; interface; endpoint's address; packet size; interval byte |
| 7 | flags: 1 lamps due, 2 lamps refused, 4 idle stalled, 8 protocol stalled |
| 8 | errors in a row |
| 9 | the millisecond of the last poll |
| 10 | why: the layer's answer that ended it or lost it (0 none) |
| 11 | reports taken (not raised past 1,000,000,000) |
| 12..15 | settings: layout, mode, delay, period |

A seam answer is the number `usb_dev` gave: 0 or more, -1, -2, -3, -10, -14, -16, or any other below -10.

**Settled after the Cut's questions (2026-12-05); the functions' texts below say the same.**
1. *A block not inside the slice* answers -1 from every function that takes the block, K6, K9 and K10
   included; their "else 0" is for a block that is inside. K14 alone answers 0, as it says.
2. *An answer above 0* to action 1, 2, 3 or 5 is as 0 (the layer says "0 or more"). For action 5, -10 **is**
   an error and is counted, as meant: a keyboard that leaves a request unanswered for a second is failing, and
   a good report puts the count back to 0.
3. *Action 5 that loses or ends the keyboard* leaves the state 1 or 6 and word 10 the answer, in both cases, as
   K8 does. The state after not being 5 is the machine part's sign to call `typed.gone`.
4. *On reaching state 5* flag 1 is set when `lamps` is 1..7 and **cleared** otherwise (0, or outside 0..7).
5. *The first poll is always due*: on reaching state 5 word 9 becomes -1, which no `now` equals. (`begin`
   still leaves it 0; it is not read before state 5.)

Three functions that are not public, named so that two steps agree on them: `inside(d, at)`, true when
`at >= 0` and `at <= len(d) - 16`, the one judge of the block's place; `lose(d, at, got)`, K8's "lost" (words
1..8 become 0, word 10 `got`, the state 1); `fault(d, at, got)`, K8's "an error" (word 8 one more; at 3 the
state 6 and word 10 `got`), answering whether it ended. `received` and `answered` both call the last two.

**Settled after the Specify role's questions (2026-12-05).** Every reading it wrote into the requests stands;
none was changed.
1. *Word 7 holding a number outside 0..15* is read as 0, and the next write of a flag starts from 0.
2. *`fault` and word 8*: under 3 (a negative word too) it is raised by 1; "at 3" means 3 or more after that,
   and then the keyboard ends; a word already 3 or more is left and the keyboard ends.
3. *`setup`* answers 0 when it wrote the five numbers.
4. *`lost` from state 6* makes the state 1, as meant: `lost` is called only after a person typed `usb`, the
   keyboard is on and not off, and what the controller now names is looked at again.
5. *The helpers' types*: `inside` answers bool; `lose` answers int, always 0; `fault` answers bool, whether it
   ended. A fourth, `flags(d, at)`, answers word 7 as rule 1 reads it, and every function that reads a flag
   uses it.

Also confirmed as read: `answered` with action 5 and answer 0 does not put word 8 back to 0 (only a report
does); `due` asks only "not equal", so a clock that went back is due; `found` keeps its order, so `n` of -1
answers 2 before `m`'s length is looked at; `asked` answers 7 for the 13 bytes `usb keyboard ` alone.

**K1.** `pub fn room() -> [] int`: 118 (102 and 16). `pub fn most() -> [] int`: 4, the receives of one poll.

**K2.** `pub fn begin[&d](d: &!d [int], at: int) -> [] int`: words 0..11 become 0, words 12..15 become 1, 0,
500, 50 (the defaults of D3, D9, D10). Answers 0.

**K3.** `pub fn switch[&d](d: &!d [int], at: int, on: int) -> [] int`: `on` 1: from state 0 or 6, words 1..11
become 0 and the state 1; any other state is left (a keyboard being read is not disturbed, and one looked for
is looked for again by the machine part). `on` 0: words 0..11 become 0. Another `on`: -2. Answers the state after.

**K4.** `pub fn lost[&d](d: &!d [int], at: int) -> [] int` (the controller was started over): state 0 answers 0,
nothing changed. Any other: words 1..8 become 0, word 10 becomes 0, the state 1; answers 1.

**K5.** `pub fn found[&d, &m](d: &!d [int], at: int, slot: int, n: int, kb: int, m: &m [int]) -> [] int`: one
slot judged while looking; `n` is `configuration`'s answer for it, `kb` what `hid_kbd.boot_keyboard` answered on
those bytes (any negative number when it was not asked), `m` its five numbers. In this order: state not 1: -2;
`slot` outside 1..63: -3; `n` is -1: word 10 becomes -1, answers 2 (nothing is kept: stop asking); `n` below 0,
or `kb` below 0: answers 0 (the next slot); `len(m) < 5`: -4; any of `m[0]` outside 0..255, `m[1]` outside
0..255, `m[2]` outside 129..143, `m[3]` outside 1..1024, `m[4]` outside 0..255: answers 0. Else words 1..6
become `slot`, `m[0]`..`m[4]`, the state 2, answers 1 (taken: stop asking).

**K6.** `pub fn next[&d](d: &d [int], at: int) -> [] int`: what the machine part does now. State 2: 1 (open);
3: 2 (ask idle); 4: 3 (ask the boot protocol); 5: 4 (read); 0, 1, 6 or any other number: 0 (nothing). A block not inside the slice: -1.

**K7.** `pub fn answered[&d](d: &!d [int], at: int, action: int, answer: int, lamps: int) -> [] int`: the
layer's answer to action 1, 2, 3, or 5 (the lamps' request). Refused with -2, nothing changed, unless `action`
is `next`'s answer and 1..3, or is 5 with the state 5 and flag 1 set. Then:
An answer above 0 is taken as 0 in all four.
1 (open): 0 makes the state 3; anything else the state 6 and word 10 the answer.
2 (idle): 0 makes the state 4; -16 the state 4 and flag 4 (**a stall of SET_IDLE is not a failure**: fact 6);
anything else state 6 and word 10.
3 (protocol): 0 makes the state 5; -16 the state 5 and flag 8 (reports are read all the same; the flag is shown,
and H6 takes any 8 bytes without harm); anything else state 6 and word 10. On reaching 5: word 8 becomes 0, word
9 becomes -1 (the first poll is due), and flag 1 is set when `lamps` is 1..7 (a keyboard found again is told
the locks the console still has) and cleared otherwise.
5 (lamps): flag 1 is cleared whatever came. 0: no more. -16: flag 2 (never asked again: fact 7). -1 or -2: `lose`, as
K8's "lost". Any other below 0, -10 included: `fault`, as K8's "an error". Word 10 is the answer when either
leaves the state 1 or 6.
Answers the state after; when that is not 5 after action 5, the machine part calls `typed.gone`.

**K8.** `pub fn received[&d](d: &!d [int], at: int, got: int) -> [] int`: one `receive` judged. State not 5: -2.
`got` above 0: word 8 becomes 0, word 11 one more; answers 1 (feed it, and receive again). 0 or -10: answers 0
(nothing came: stop). -1 or -2 (**lost**: the controller was started over): words 1..8 become 0, word 10 `got`,
the state 1; answers 2. Any other (**an error**; the layer has already put the endpoint right): word 8 one more;
at 3 the state becomes 6 and word 10 `got`, answers 2; below 3 answers 0. An answer of 2 means the machine part
calls `typed.gone`.

**K9.** `pub fn due[&d](d: &!d [int], at: int, now: int) -> [] int`: 1 when the state is 5, `now` is 0..2^62
and `now` is not word 9; word 9 then becomes `now`. Else 0 (and -1 for a block not inside the slice). So a poll is once a millisecond at most, and a
driver that is not reading costs one comparison.

**K10.** `pub fn lamps[&d](d: &!d [int], at: int, changed: int) -> [] int`: when the state is 5, `changed` is 1
and flag 2 is clear, flag 1 is set. Answers 1 when the state is 5 and flag 1 is set, else 0 (and -1 for a block not inside the slice). Called
with 0 it only asks.

**K11.** `pub fn setup[&b, &o](b: &b [byte], out: &!o [int]) -> [] int`: 8 setup bytes as `request`'s five
numbers: `out[0]` byte 0, `out[1]` byte 1, `out[2]` bytes 2..3, `out[3]` bytes 4..5, `out[4]` bytes 6..7, each
pair low byte first. -1 when `len(b) < 8` or `len(out) < 5`. The bytes are `hid_kbd.request`'s (H5: pick 2 idle,
1 protocol, 3 lamps), which is reused as it is; nothing here makes a request's bytes.

**K12.** `pub fn asked[&l](line: &l [byte], n: int) -> [] int`: what a line that begins `usb` wants of the
keyboard. `n` below 0 or above `len(line)`: 0. The first `n` bytes exactly `usb` or `usb trace`: 1 (the
controller is started over). `usb keyboard`: 2. `usb keyboard on`: 3. `usb keyboard off`: 4. `usb keyboard
layout us`: 5. `usb keyboard layout es`: 6. Any other line whose first 13 bytes are `usb keyboard `: 7. Any
other: 0.

**K13.** `pub fn set[&d](d: &!d [int], at: int, which: int, value: int) -> [] int`: `which` 12 with 1..2, 13
with 0..1, 14 or 15 with 1..60,000: the word becomes the value, answers 0. Else -2.

**K14.** `pub fn word[&d](d: &d [int], at: int, i: int) -> [] int`: word `i` for 0..15, else 0 (and 0 for a
block not inside the slice): what the command and the tests read.

Its judge, as before: a second implementation written from this text, which makes sequences of calls and the
words after each; about a third in the request.

### 9.3 The machine part

**`src/usb_kbd.cho`** (the USB class's keyboard; no board's and no chip's name). It imports `usb_dev`,
`hid_kbd`, `typed`, `kbd_drive`, `table`, `base`. It holds nothing of its own: the 118 words in `k`, and inside
a call a region with 8 bytes for a report, 8 for a setup, 5 and 5 words, and 1,024 bytes for a configuration
while looking. It is lent `cpu` (the clock, and `usb_dev` asks it), `xh` and `k`; `con` only in the command.

*Where the 118 words are.* `table.table_room()` (table.cho:174) gains `+ kbd_drive.room()`, and the block is
at `table.splice_at(k) - kbd_drive.room()`: the pieces before it are placed from the front and those after it
from the end (table.cho:170-190), so nothing else moves. `kernel.cho:1815` does not change. Whether the
screen's piece (PR 166) sits in the same gap was **not checked**.

*Started* (after `usb keyboard on`, and after any `usb`):
1. If `typed`'s block was never begun (its word 78 is 0): `kbd_drive.begin`, then `typed.begun` with words
   12..15. Else `typed.settings` with them.
2. `kbd_drive.switch(1)`, or `lost` after a `usb`; `typed.gone` when `lost` answered 1.
3. For slot 1 to 63: `usb_dev.configuration(cpu, xh, k, slot, cfg, 1024)`; when it answered 0 or more,
   `hid_kbd.boot_keyboard(cfg, n, m)`; `kbd_drive.found`. Stop at 1 or 2.
4. While `kbd_drive.next` is 1, 2 or 3:
   1: `usb_dev.open(cpu, xh, k, slot, value, address, 3, packet, interval, 0, 0)`;
   2: `hid_kbd.request(2, iface, b)`, `kbd_drive.setup(b, f)`, `usb_dev.request(cpu, xh, k, slot, f[0], f[1], f[2], f[3], b, 0)`;
   3: the same with pick 1;
   then `kbd_drive.answered(action, answer, hid_kbd.lamps(k, block + 9))`.
   This is `usb read <place> hid` (usb_dev.cho:485-520) with `hid_kbd` choosing the interface and endpoint in
   place of `usb_cfg.find`, which takes the first interrupt endpoint of any interface.

*Polled* (`usb_kbd.poll(cpu, xh, k)`, from 9.4):
1. `kbd_drive.due(now)` with `base.uptime_ms`; 0: return, no register touched.
2. Up to `most()` times: `usb_dev.receive(cpu, xh, k, slot, rep, 8, 0)`; `kbd_drive.received`; on 1,
   `typed.fed(k, block, rep, got, now)` and `kbd_drive.lamps(1)` when it answered 1; on 2, `typed.gone` and
   stop; on 0, stop.
3. `typed.ticked(k, block, now)`.
4. When `kbd_drive.lamps(0)` is 1: `hid_kbd.request(3, iface, b)`, `setup`, `usb_dev.request` with one byte of
   data, `hid_kbd.lamps`'s; `kbd_drive.answered(5, answer, 0)`; `typed.gone` if the state is no longer 5.

*The command* (`usb_kbd.typed`, same arguments as `usb_dev.typed`): `kbd_drive.asked(line, n)`. 0: the line is
passed to `usb_dev.typed`. 1: passed, then "started" from step 2 if the state is not 0. 2: one line of what the
block holds (state, slot, endpoint, layout, reports, `typed`'s lost count, `hid_kbd`'s two, the flags, why).
3: started. 4: `switch(0)`, `typed.gone`. 5, 6: `set(12, ...)`, `typed.settings`. 7: the usage. Console and
owner only, as every `usb` line is (kernel.cho:1766): *default, the owner's to change* (D6 asked for a
reader's key too, and a word `keyboard` of its own; that needs a line kernel.cho does not have).

**No line added to `kernel.cho`; four changed.**

| line | now | becomes |
|---|---|---|
| 1768 | `usb_dev.typed(cpu, con, xh, k, pci.place(pc, k), line, n);` | `usb_kbd.typed(` the same `);` |
| 169 | `getc`'s signature and row | one more parameter, `xh`, and its `mmio` in the row |
| 172 | `while mmio_read32(con, uart + 0x18) & 16 != 0 \|\| k[4178] != 0 {` | `while console.none(cpu, con, xh, k) \|\| k[4178] != 0 {` |
| 220 | `return mmio_read32(con, uart) & 255;` | `return console.take(con, k);` |

and the call at 1527 passes `xh` (`shell_with` holds it). `let uart = k[0];` (170) is then unused and goes: one
line fewer. Whether the compiler takes a function with 21 region parameters was **not checked** (`shell_with`
has 28). **Nothing is done at boot by itself**: the keyboard is on when `usb` and `usb keyboard on` were typed,
at the serial console or as lines of BOOT.TXT (D4; *default, the owner's to change*). For BOOT.TXT the two
lines are added to `boot.allowed` (src/boot.cho:52, a pure module); that is a decision (CLAUDE.md), designed
for and not taken here.

**What `docs/authority.txt` would show:** by reading it, nothing: it lists the kernel's bounds once each
(line 20 is `xh`'s) and no bound changes; `getc` and the two new modules carry a bound the image already has.
**Not checked by running `./authority.sh`.**

### 9.4 M1, the least: `src/console.cho`

Two functions, and only `getc` uses them in this round.

* `none(cpu, con, xh, k)`: calls `usb_kbd.poll`, then answers true when the UART has no byte **and**
  `typed.waiting` is 0. It is the first operand of 172's `||`, so the poll runs on every pass, also while a
  console program is away (`k[4178]`); the keys then wait in the queue, 64 at most.
* `take(con, k)`: the UART's byte if it has one, else `typed.take`; 0 if neither (the shell drops 0).

That is all that must move for a typed byte to reach the shell's line. **The screen needs nothing more**: the
shell echoes a byte with `base.putc`, and the screen is a second place `putc`'s bytes go (screen.md 11), so
what is typed on the keyboard shows on the serial line and on the monitor by the code that is there. Not
checked against PR 166's tree beyond its document.

Not moved in this round (D1; *default, the owner's to change*): BOOT.TXT's stop key and `load` stay the
UART's; `ksys.key` (a program's input) and `wifi.typed` stay the UART's, so **a program that reads its input,
and a passphrase, cannot be typed on the USB keyboard yet**. Their lines can become `console`'s question the
same way (no line added to ksys.cho), but `ksys` is not lent `xh` and has one value left of 20, so while a
program waits in its own loop (ksys.cho:102-105) nothing would poll the keyboard. That is M6, as before.

Other defaults designed for, each the owner's to change: layout a setting, US at the start (D3); mode 0, so
arrows type nothing (D9); 500 ms and 50 ms, Num off (D10); echo wherever `putc` goes (D2); typed bytes are the
console's, with its authority (D4).

### 9.5 How each is shown

In QEMU, both backends, with `XHCI=1 USBDEV='-device usb-kbd' MACHINE=virt ./test.sh ...`. `test.sh:75` sends
`USBKEYS` only after a line that begins `usb read`: its pattern gains `"usb keyboard on"*`. `tests/usb/peer.py`
holds each key 60 ms.

| what | lines typed, and keys | the judge |
|---|---|---|
| a key is a line the shell runs | `pci`, `usb`, `usb keyboard on`; `USBKEYS='a b o u t ret'` | `about`'s answer in the serial output, which no serial byte asked for |
| Shift, and the layout | keys `shift-a b ret`; then `usb keyboard layout es` and `shift-2 ret` | the echo `Ab`; then `"` where US gives `@` |
| found again after `usb` | `usb`, `usb keyboard on`, `usb`; keys | the keys are typed; `usb keyboard` says reading |
| no keyboard | no `USBDEV`; `usb`, `usb keyboard on`, `usb keyboard` | "on, none found"; and before any `usb`: nothing is kept |
| `usb read` still works | `usb read 6 3` beside it | its eight reports, as CI has them today |
| repeat | a key held 1.5 s (`peer.py` needs a hold time it does not take today) | more than one of it in the echo |
| the lamps | key `caps_lock`, then `a ret` | the echo `A`; and the request on the wire, from QEMU's `pcap=` on the device (R19; **not checked** that CI's QEMU has it). `usb keyboard`'s own "lamps" is the driver's account, not a judge |
| a keyboard pulled out | QMP `device_del`, then `usb keyboard` | "ended, the device answered 14" and no key repeating |
| a Pi in QEMU | `./test.sh 'usb keyboard on'` on raspi3b | the shell goes on; what it says is the layer's (question 6 of 9.6) |

**Only the board can show:** a keyboard that is silent until asked now types (the two requests through
`usb_kbd`, not `usb read`); its three interfaces, the first taken; reports every 1 ms against a poll that comes
every 10 ms when the network is down, and whether a quick key is lost between two polls; the lamp lit; what a
poll costs while the network is up and `getc` does not sleep; a keyboard pulled out behind the hub; how repeat
feels. One board, one session, said so.

### 9.6 Open

**Not decided here, and why:**

1. **Idle before protocol, or after.** The board's one run had idle first and did not separate them; HID has
   the protocol first. Designed as the board had it. A run on the board with each alone would settle it.
2. **A stalled SET_PROTOCOL goes on reading** (flag 8). The other choice is to end. No device that stalls it
   has been seen by anyone here.
3. **Three errors in a row end it.** The number is a guess; what an unplugged keyboard gives, how often and
   how fast, was not measured.
4. **`usb keyboard`, not `keyboard`** (D6), and console and owner only: because the line exists. The owner's.
5. **BOOT.TXT's list** gaining `usb` and `usb keyboard on` (D4, D6): the owner's. Without it the keyboard is of
   use only after someone typed two lines on the serial line.
6. **Where the screen's words are in `k`**, and whether `getc` may take another parameter: not checked.
7. **A program's input and the passphrase** (9.4): left as M6.

**Where the layer as built does not give what this needs** (for the USB session):

1. **No "gone"** (S5). The driver infers it from three errors. A device plugged in later is seen only at the
   next `usb`, which someone must type on the serial line: with no serial line, a keyboard pulled out and put
   back does not come back.
2. **`usb` forgets what was opened.** Handled (K4, and "started" again), but every `usb` costs the keyboard its
   held keys, and a `usb read` of the keyboard's own device takes reports the driver then never sees.
3. **Nothing lists the devices kept.** The driver asks 63 slots; a "next slot that holds a device" would be one
   call in place of that.
4. **`request` waits up to a second**, inside `getc`'s loop when the lamps are asked. A wait given as an
   argument, as `receive` has, would bound it.
5. **What a call costs** (the state read and kept again each time) is not measured; the driver calls
   `receive` up to 1,000 times a second.
6. **Is `usb_dev.configuration` safe on a board with no controller** (a Pi 3, QEMU's Pi 4)? It reads the region
   before it knows. `usb read` there says "no device is kept" in CI, which suggests yes; not read to the end.
7. **One transfer asked at a time**: between two polls the controller holds at most one report. Whether a
   keyboard then keeps or drops a change is the device's; only the board says.
8. **Two ways to an interval**: `xhci_ctx.interval_of` is used, `usb_desc.interval` (H3) by nobody. One goes.
9. **`receive`'s "nothing came"**: 0 by the code; -10 was also said. K8 takes both; the document of the layer
   should say which.

### 9.7 As built (2026-12-05; QEMU `virt` only, nothing on a board)

**The pure part** is `src/kbd_drive.cho`, 421 lines: K1 to K14, cut into seven steps, each built by the
small-model builder from its request and judged by a test it never saw (`tests/kbd_drive_stepNN_test.cho` and
`tests/kbd_drive_heldNN_test.cho`; cancho-forge `docs/feature-pipeline.md` sections 24 and 25). **The machine
part** was written by the session from 9.3 and 9.4, not by the builder: `src/usb_kbd.cho` (227 lines) and
`src/console.cho` (29). It decides nothing; every `if` in it asks `kbd_drive`, `hid_kbd` or `typed`.

**What 9.3 and 9.4 said, and what building found.**

* `kernel.cho`: the four lines changed as the table says, line 170 gone, and one `import` more (`usb_dev`'s
  became `usb_kbd` and `console`): 1,995 lines, as before. `getc` takes its 21st region parameter; the compiler
  accepts it.
* `./authority.sh`: `docs/authority.txt` is unchanged, as read.
* The files of both editions build together (`kbd_drive`, `typed`, `hid_kbd`, `keymap`, `usb_desc` are edition
  12; the kernel's are 14).
* The block: `table.table_room()` gained `kbd_drive.room()`, and the 118 words are at
  `table.splice_at(k) - kbd_drive.room()`. Against PR 166's tree (the screen's words) this is still **not
  checked**.
* `test.sh` presses the keys after `usb keyboard on` as it did after `usb read`; `tests/usb/peer.py` takes
  `a=1500` to hold a key 1,500 ms.

**Shown in QEMU** (`XHCI=1 USBDEV='-device usb-kbd' USBKEYS='...' MACHINE=virt ./test.sh pci usb 'usb keyboard on' ...`;
the same lines are CI's):

```
> usb keyboard on
keyboard: read, slot 1, endpoint 129, layout us, reports 0, bytes lost 0, short 0, rollover 0, flags 0, why 0
> about
cancho-os 0.0.99: a kernel written in cancho (QEMU virt)
> Help
unknown command
> usb keyboard
keyboard: read, slot 1, endpoint 129, layout us, reports 24, bytes lost 0, short 0, rollover 0, flags 0, why 0
```

* `about` and Enter, pressed through QEMU's monitor, are the shell's line and are answered; shift gives the
  capital. Twelve presses, 24 reports, no byte lost.
* A key held 1,500 ms types 21 of itself: one, then after 500 ms one every 50 ms.
* `usb keyboard layout es`, `off`, a line that is none of them (the usage), and `usb` typed again while the
  keyboard is on (it is found and read again) answer as 9.3 says.
* The Pi 3 in QEMU (no controller): `usb keyboard on` answers `on, none found` with why -1, and the console
  works as before.

**Not shown, said plainly.**

* **Any real board.** The real keyboard needs both requests before it sends anything (usb.md), and the driver
  sends both, but no kernel with this driver has run on a Pi 4. What the wait costs there, with a poll every
  millisecond through the board's hub, is not measured.
* The lamps (M5): the request is made and sent when a lock changes; nothing looked at what QEMU's keyboard got.
* The Spanish layout through the whole path (only the setting was changed; the tables are judged on the host).
* A keyboard unplugged while it is read (M7), and `usb read` on the keyboard's device while the driver has it.
* BOOT.TXT: `usb keyboard on` is not on `boot.allowed`, so a board needs it typed at the serial console or
  over SSH first. That is the decision 9.3 left to the owner.
* A program's input, the passphrase, the key that stops BOOT.TXT: serial only, as designed for this round.
* The LLVM backend: built and run here with cancho's own backend only; CI builds both.
