# Isochronous IN on xHCI: the camera's stream (#195)

> **Status: built and run on one Pi 4** (#198, 2026-12-06; three cameras at once, #215, section 14; the design accepted the same day, D1 to D4 as recommended):
> section 13. Epic #194: the robot's USB camera takes a picture on cancho-os.
> This is the part between a camera that is configured (#197) and the pure modules Forge already built
> (`uvc_pay`, which starts "where a completion has been read into bytes, a length and a status"). It ends in a
> **cut table** (section 9): each item is host-pure (built and tested without a board, by Forge), machine (needs
> the board) or a decision (the owner's).
>
> Every fact says where it came from, as in [`usb.md`](usb.md): **header** (Linux 6.6's `drivers/usb/host/xhci.h`,
> `xhci-ring.c`, `xhci-mem.c` and `xhci-pci.c`, and the Raspberry Pi kernel's `rpi-6.6.y` copies of them, read as a
> description of the controller; no line is copied), **measured** (this repository's documents, with where), or
> **from memory** (the xHCI specification, not on this machine: the copy [`usb.md`](usb.md) was designed from is
> not here, so section numbers below are from memory too). What is from memory is checked on the board (#198) and
> by a reading of the specification before the code.

## 1. What the camera asks for (measured)

From the descriptors read on the Pi 5 (Forge's case, `spike/feature/webcam2/in/camera-descriptors.md` in
cancho-forge) and from `usb` on the Pi 4 ([`usb.md`](usb.md), "A device named, as built"):

- `05a3:9230`, **high speed**, behind the owner's high-speed hub `05e3:0610`, behind the VL805's own hub. A
  high-speed device behind high-speed hubs: no transaction translator.
- Video streaming interface 1; pictures on endpoint `0x81`, isochronous, asynchronous (attributes `0x05`),
  **bInterval 1** (every microframe, 8,000 a second). Alternate 0 has no endpoint.
- wMaxPacketSize of alternates 1 to 6: `0x080`, `0x100`, `0x320`, `0xb20`, `0x1320`, `0x1400`. Bits 10:0 are the
  packet, bits 12:11 the extra transactions in a microframe (USB 2.0, **from memory**). So the most a microframe
  carries: 128, 256, 800, 1,600, 2,400, 3,072 bytes.
- Its configuration is 1,155 bytes: the layer's `configuration` refuses it today (`room` is 1,024). That is #197's
  (section 8, M6).

## 2. What is there, and what is not

There (read, `src/`): the controller running and kept between commands; one event ring of 256 events, polled;
endpoint rings of 128 TRBs on one page each, the page's other half the bytes; `open` (configure, one endpoint in,
one bulk out); `receive` keeps one Normal TRB asked; every transfer event is put in its slot's **box**, which holds
**the last event only** (`usb.event`); `xhci_ctx.kind_of` already says 5 for an isochronous endpoint that comes in;
`interval_of` answers 0 for one.

Not there: an isochronous endpoint's context; the Isoch TRB; a ring kept full of transfers; an event that is
handed up as one interval each; a picture's worth of memory the controller writes; stopping an endpoint.

The box is the reason isochronous cannot reuse `receive`: an isochronous endpoint completes up to 8,000 transfers
a second, each with its own status, and a box keeps one.

## 3. The shape: one TD a microframe, a ring kept full, events read in a loop

- **One TD is one interval.** Each TD is ONE Isoch TRB (no chain), its buffer the most that interval may carry.
  bInterval 1 is one interval a microframe.
- **The ring is one page**: `tds` TDs (255 at most, H3) at TRB 0 to `tds − 1`, a Link TRB at `tds` back to 0 with
  Toggle Cycle, as the other rings (`xhci_ring.producer_next` with `n` = `tds + 1`). Every TD has its own buffer **slot** in the stream's
  buffer memory: TD `i` writes at `buffers + i * slot`.
- **Every TD asks for an event** (Interrupt On Completion, and Interrupt on Short Packet; no Block Event Interrupt).
  A camera's payload is almost always shorter than the slot, so the event is a Short Packet event nearly every
  time (**header**: Linux sets ISP on every isochronous IN TRB). Events are the only way the controller tells
  software how many bytes an interval got; there is no length written back into the TRB (**from memory**).
- **Scheduled "as soon as possible"** (Start Isoch ASAP, bit 31 of the TRB's control word), Frame ID 0. No
  MFINDEX reading, no Isochronous Scheduling Threshold, no frame arithmetic (**header**: Linux uses SIA whenever a
  driver asks ASAP or the controller lacks Contiguous Frame ID capability). Decision D3.
- **A capture is one command that loops**: it fills the ring, rings the doorbell, then reads events until the
  picture ends, a time is up, or too many pictures were dropped; each event's interval is handed to `uvc_pay.take`
  and its TD put back on the ring. Interrupts stay masked (usb.md D4); the loop is the poll. While it runs nothing
  else of the kernel runs (as `usb read` today).

Why not fewer events (BEI on most TDs, an event every Nth): a TD without an event has no length (**from memory**),
and a payload's length is what `uvc_frame` needs. Event rate is then the interval rate: section 7 says what the
board must show.

## 4. The endpoint's context (host-pure, item H1)

The five words `xhci_ctx.endpoint` writes, for an isochronous endpoint that comes in. Bit positions **header**
(`xhci.h`: `EP_MULT`, `EP_INTERVAL`, `EP_MAX_ESIT_PAYLOAD_HI`, `ERROR_COUNT`, `EP_TYPE`, `MAX_BURST`,
`MAX_PACKET`, `EP_AVG_TRB_LENGTH`, `EP_MAX_ESIT_PAYLOAD_LO`); values **header** (`xhci-mem.c`,
`xhci_endpoint_init` and the functions it calls):

- packet `p` = wMaxPacketSize & `0x7ff`; extra transactions `m` = (wMaxPacketSize >> 11) & 3.
- interval exponent `E` = bInterval − 1 at high speed; bInterval − 1 + 3 at full speed (a full-speed isochronous
  bInterval is frames, the controller's field is microframes).
- **Max Burst** = `m` at high speed (the extra transactions go in Max Burst, not in Mult); 0 at full speed.
- **Mult** = 0 (only super speed sets it).
- **CErr** = 0 (isochronous is not retried; every other endpoint here has 3).
- **Max ESIT Payload** `x` = `p * (m + 1)`; **Average TRB Length** = `x`.
- type 5 (isochronous in).

| word | bits | value |
|---|---|---|
| 0 | 9:8 Mult, 23:16 Interval, 31:24 Max ESIT Payload Hi | `(E << 16) \| (((x >> 16) & 255) << 24)` |
| 1 | 2:1 CErr, 5:3 type, 15:8 Max Burst, 31:16 Max Packet Size | `(5 << 3) \| (m << 8) \| (p << 16)` |
| 2 | 0 DCS, 31:4 dequeue low | `(ring & 0xfffffff0) \| cycle` |
| 3 | dequeue high | `(ring >> 32) & 0xffffffff` |
| 4 | 15:0 Average TRB Length, 31:16 Max ESIT Payload Lo | `(x & 0xffff) \| ((x & 0xffff) << 16)` |

**Refusals, in this order, first one met; nothing written on a refusal:** `o` shorter than 5 words: −1;
`attributes & 3` is not 1 (not isochronous): −2; bit 7 of the address is 0 (OUT is not designed): −3; speed not 1
(full) or 3 (high) (low has no isochronous endpoint; super needs its companion descriptor, not designed): −4; `p` is
0, or over 1,023 at full speed, or over 1,024 at high speed: −5; `m` is 3, or `m` not 0 at full speed: −6;
bInterval not 1 to 16: −7; `ring & 15` not 0: −8; `cycle` not 0 or 1: −9. Answers 0.

Worked from the rows above, to be checked by the judge's own second implementation and not taken from here:
alternate 3 (`0x320`, high speed, bInterval 1, ring `0x1050000`, cycle 1) gives words `0x0`, `0x03200028`,
`0x1050001`, `0x0`, `0x03200320`; alternate 6 (`0x1400`) gives word 1 `0x04000228` and word 4 `0x0c000c00`.

The slot's context must name endpoint 3 as its last (`xhci_ctx.with_entries`, 3; `0x81` is index 3:
`xhci_ctx.index_of`).

## 5. The Isoch TRB (host-pure, item H2)

One TD of one interval. Bit positions **header** (`TRB_TYPE`, `TRB_TLBPC`, `TRB_TBC`, `TRB_SIA`, `TRB_FRAME_ID`,
`TRB_ISP`, `TRB_IOC`, `TRB_BEI`, `TRB_CHAIN`, `TRB_LEN`, `TRB_TD_SIZE`, `TRB_INTR_TARGET`); values **header**
(`xhci_queue_isoc_tx` and the two functions above it):

- packets in the TD `t` = ⌈length / p⌉ (`p` the packet, as section 4); **TLBPC** = `t − 1` (high and full speed
  both; the last burst is the only burst below super speed); **TBC** = 0.
- SIA 1, Frame ID 0; ISP 1; IOC 1; BEI 0; Chain 0; TD Size 0 (one TRB); interrupter 0; type 5.

| dword | value |
|---|---|
| 0 | `buffer & 0xffffffff` |
| 1 | `(buffer >> 32) & 0xffffffff` |
| 2 | `length & 0x1ffff` |
| 3 | `(1 << 31) \| ((t − 1) << 16) \| (5 << 10) \| (1 << 5) \| (1 << 2) \| cycle` |

**Refusals, in order:** `o` shorter than 4: −1; `length` not 1 to 4,096: −2; `p` not 1 to 1,024: −3; `buffer`
under 0, or `(buffer & 0xffff) + length` over `0x10000` (a buffer may not cross 64 KB, usb.md D6, **from
memory**): −4; `cycle` not 0 or 1: −5. Answers 0.

Worked (the judge checks it its own way): buffer `0x1048000`, length 800, packet 800, cycle 1: dword 3
`0x80001425`; length 3,072, packet 1,024: `0x80021425`.

## 6. Reading an event into intervals (host-pure, items H3 and H4)

### H3: the stream's geometry

- **The slot** for a Max ESIT Payload `x`: the smallest power of two that is `x` or more, at least 64; `x` not 1 to
  3,072: −1. (128 → 128, 800 → 1,024, 1,600 → 2,048, 3,072 → 4,096.) A power of two of 4,096 or less never
  crosses 64 KB when the buffers start on a page.
- **How many TDs** a ring holds with `room` bytes of buffers: `min(255, room / slot)`; under 2: −2 (one TD would
  leave the controller nothing while software puts the first back). `room` under 0: −1. *(Corrected 2026-12-06: the
  design gave no answer for `slot` under 1, which divides by zero. Checked after `room`, before the count: −3. Forge's
  run found it; cancho-forge `docs/feature-pipeline.md` section 62.)*
- **Where TD `i`'s buffer is**: `buffers + i * slot`; `i` not 0 to `tds − 1`: −1.

### H4: one transfer event, as the intervals it says

The capture loop calls this for each transfer event of the stream's slot and endpoint 3. It is the whole of
"the machine maps the controller's bits to ok, missed, error" (`uvc_pay`'s seam) that is not a register read.

**In:** the event's completion code `c` (bits 31:24 of its status), its residual `r` (bits 23:0), its TRB pointer
`q` (`xhci_trb.pointer_of`); the ring's address `ring`; `tds` (the TDs, H3); `expect`, the index of the oldest TD
not yet handed up; `asked`, the length every TD asked (the slot, or `x`: the loop's choice, the same for all);
`skipping`, 1 after a Missed Service event until a TD is named. **Out** (in a caller's slice `w` of 6 words, written
only when the answer is not negative): `w[0]` how many TDs from `expect` on were missed (each handed up as
`n` 0, status 1, missed); `w[1]` the named TD's index, or −1; `w[2]` its byte count; `w[3]` its status for
`uvc_pay` (0 ok, 2 error); `w[4]` the new `expect`; `w[5]` the new `skipping`.

**The answer**, by the code (numbers **header**, `xhci.h`; meanings **header**, `process_isoc_td` and
`handle_tx_event`):

| `c` | what | answer | w |
|---|---|---|---|
| 23 Missed Service | one or more TDs were not serviced; which ones is learnt from the next event that names a TD | 1 | w[0] 0, w[1] −1, `w[5]` 1, `w[4]` = `expect` |
| 15 Ring Overrun, 14 Ring Underrun | the ring was empty when an interval came (for IN: overrun) | 2 | as for 23, `w[5]` unchanged |
| 26 Stopped, 27 Stopped Length Invalid, 28 Stopped Short Packet | the endpoint was stopped (Stop Endpoint) | 3 | the named TD is not handed up; `w[4]` = its index |
| 1 Success, 13 Short Packet | the TD is done | 0 | `w[2]` = `asked − r`, `w[3]` 0 |
| 3 Babble, 4 USB Transaction Error, 6 Stall, 18 Bandwidth Overrun, 31 Isoch Buffer Overrun, 36 Split Transaction Error | the TD is done in error | 0 | `w[2]` 0, `w[3]` 2 |
| any other | not one this design expects | −5 | nothing written |

*(Order, added 2026-12-06, which the design did not say; Forge section 62: the code is classified first, so a code of
no row is −5 whatever its pointer; then the TD check below.)*

For answers 0 and 3, the TD is named: `q` must be `ring + 16 * i` with `i` in 0 to `tds − 1`, else **−3**
(an event that is not about this ring, or a Link TRB). Then `w[1]` = `i`, `w[0]` = `(i − expect)` mod `tds`, and for
answer 0 `w[4]` = `(i + 1)` mod `tds`; `w[5]` = 0.

A gap (`w[0]` over 0) with `skipping` 0 is still handed up as missed: an interval that gave no event is a picture
the loop cannot trust. The loop counts those apart (section 7), because it means events were lost.

**Refusals, in order, before the table:** `w` shorter than 6: −1; `tds` not 2 to 255, `expect` not 0 to `tds − 1`,
`asked` not 1 to 4,096, or `skipping` not 0 or 1: −2. After the table, for answer 0 with code 1 or 13: `r` over
`asked`: −4 (more left than asked: the event is not one of these TDs).

**From memory, to be settled by the specification:** that a Missed Service event's own TRB pointer is not to be
relied on (the table does not read it); that Stopped Short Packet's residual holds the bytes transferred, not
left (**header** says so for Linux; the table does not hand that TD up, so the difference does not reach
`uvc_pay`).

## 7. The machine part (items M1 to M8)

### M1, memory (decision D1)

The region is 256 KB (`__xhci`); on the board 21 of its 24 handed-out pages were used with 8 devices
([`usb.md`](usb.md), "Endpoints ... Memory"). A stream needs one page for its ring and `tds * slot` bytes of
buffers: 64 TDs of 1,024 bytes (alternates 1 to 3) is 64 KB, 8 ms of slack at one interval a microframe. That does
not fit. Section 10, D1.

The VL805 may read TRBs past the end of a ring's page (**header**: the Raspberry Pi kernel gives it the
`ZHAOXIN_TRB_FETCH` quirk, which allocates ring segments twice their size): the page after the stream's ring is
memory the controller may read, never a register.

### M2, opening the stream

1. The camera configured (`SET_CONFIGURATION`, #197) and probed and committed (`uvc_probe`, #197), which says the
   alternate (`uvc_budget.one_camera`).
2. **Configure Endpoint** with an input context whose drop flags have bit 3 (if the endpoint was open) and whose
   add flags have bits 0 (the slot) and 3, the slot's context naming 3 entries, endpoint 3's context from H1 with
   a fresh ring. Completion 1 goes on; **8 (Bandwidth Error)** is refused with a new rule, `usb-no-bandwidth`, and
   the camera asked for a lower alternate is the caller's choice; anything else is the layer's existing refusal.
3. `SET_INTERFACE` (interface 1, the alternate), `uvc_ctl.setup` kind 3, sent by `usb_dev.request`.

Order (**header**: Linux checks the bandwidth with the controller before it sends `SET_INTERFACE`): controller
first, then the device.

A stream is restarted the same way, with a fresh ring: never by Set TR Dequeue Pointer. **Header**: the VL805 has
two quirks about that command (`EP_CTX_BROKEN_DCS`, `AVOID_DQ_ON_LINK`), and a fresh ring has neither.

### M3, the events of a stream

`usb.event` today puts a transfer event in a box and the box keeps one. The capture loop reads the event ring
itself (it calls `usb.event` with `want` 32 and reads `e`), and **is the only waiter while the stream runs**: no
control request is waited for between M2's last step and M5's first. An event of the stream that some other waiter
takes (there should be none) is counted in one word of the kept state and lost.

### M4, the capture loop (`src/uvc_stream.cho`, new)

1. `tds` TDs on the ring (H2, H3), the doorbell rung once with target 3.
2. Until the state block says a picture was delivered and `uvc_check.judge` passed, or `time` passed, or `drops`
   pictures were dropped: an event (a bounded wait); H4; each of `w[0]` missed intervals handed to `uvc_pay.take`
   as `n` 0, status 1; the named TD's `w[2]` bytes copied from its slot into the caller's `src` and handed to
   `take` with `w[3]`; that TD put back on the ring at the producer's place and the doorbell rung.
3. Answer 2 (the ring ran empty): every TD the loop holds is put back and the doorbell rung.
4. Then M5.

It counts, and `usb cam` prints: intervals, payloads, empty intervals, missed, in error, gaps without a Missed
Service event, ring-empty events, the most TDs it was behind.

### M5, stopping

**Stop Endpoint** (command 15: slot in bits 31:24, endpoint 3 in bits 20:16, Suspend 0; **header**), the stopped
events read and dropped (answer 3), then `SET_INTERFACE` alternate 0 (`uvc_ctl.setup` kind 4). The ring is left as it
is; M2 makes a new one next time.

### M6, the configuration's room

1,155 bytes do not fit `configuration`'s 1,024 (**measured**, usb.md line 856). The caller's room is raised to
2,048, in #197.

### M7, a control transfer with data in

The probe's GET needs a control request whose data comes in to the caller (Forge's case calls it seam 2). `request`
sends data out only. #197.

### M8, the command

`usb cam <place> [alternate]`: M2, M4, M5, then the picture's size and CRC-32 (`uvc_check`) printed and its bytes
written to a file of the card through `files.store_as`, so that a person can fetch it (#199). **The picture shows
the home: it is never sent anywhere by the kernel, and never committed.**

## 8. What the board must show (#198)

- The controller takes the context of section 4 (Configure Endpoint answers 1) for alternate 1 first, then 3.
- Events come one a TD: the counts of M4 for 1 second with the camera streaming and nothing read from it.
- **How far behind the loop falls**: the copy of a payload is a read of uncached memory a word at a time; at 8,000
  events a second the loop has 125 µs for each. The "most TDs behind" count is the measure; if it reaches `tds`, the
  ring runs empty (answer 2) and pictures drop. This is the number that decides D1's size and D2's alternate.
- Missed Service and its following event: whether a gap is named as the table says (one run that provokes it: a
  loop that waits 20 ms on purpose).
- Stop Endpoint answers, and a second `usb cam` opens the stream again.

## 9. The cut

| item | kind | what | needs |
|---|---|---|---|
| H1 | **host** | an isochronous IN endpoint's five context words (section 4) | nothing |
| H2 | **host** | one Isoch TRB (section 5) | nothing |
| H3 | **host** | slot size, TDs a ring holds, a TD's buffer (section 6) | nothing |
| H4 | **host** | one transfer event as intervals for `uvc_pay` (section 6) | nothing |
| H5 | **host** | Stop Endpoint command TRB (15; slot 31:24, endpoint 20:16, Suspend bit 23 = 0, cycle bit 0), in `xhci_trb`'s shape; refusals: `o` under 4 −1, slot not 1 to 255 −2, endpoint not 1 to 31 −3, cycle not 0 or 1 −4 | nothing |
| H6 | **host** | an input context's first two words for one endpoint: drop flags (word 0) `1 << dci` when `drop` is 1, else 0; add flags (word 1) `1 \| (1 << dci)`; refusals: `dci` not 2 to 31 −1, `drop` not 0 or 1 −2, then `o` shorter than 2 −3 *(the −3 added 2026-12-06: the design had none; Forge section 62)* | nothing |
| M1 | machine | the stream's memory (D1) | the decision |
| M2 | machine | opening: Configure Endpoint, `SET_INTERFACE` | H1, H6, #197, the board |
| M3 | machine | the events read by the loop alone | the board |
| M4 | machine | the capture loop, `uvc_stream.cho` | H2, H3, H4, `uvc_pay`, the board |
| M5 | machine | stopping | H5, the board |
| M6 | machine | a configuration of 1,155 bytes | #197 |
| M7 | machine | a control request with data in | #197 |
| M8 | machine | `usb cam` | all of it; #199 |
| D1 | decision | memory for a stream | the owner |
| D2 | decision | the first alternate | the owner |
| D3 | decision | SIA, not Frame IDs | the owner |
| D4 | decision | an event every TD | the owner |

H1 to H6 are effect row `[]`, in pure modules: H1 and H6 in `xhci_ctx`, H2 and H5 in `xhci_trb` (both already there
and tested against `tests/usb/oracle.py`), H3 and H4 in a new `src/xhci_iso.cho`. Their tests come from a second
implementation (the judge's), never from the code's output.

## 10. Decisions (the owner's)

On 2026-12-06 the owner accepted all four as recommended: D1 (a), D2 alternate 2 with MJPEG 320 x 240 at 5 a
second, D3 SIA, D4 an event every TD. A change to any of them is the owner's to make.

- **D1, memory.** (a) The region grows again, 256 KB to 512 KB (`__xhci`; heap start moves, as at 0.0.96): 1 page
  ring, 16 pages buffers (64 TDs of 1 KB, or 16 of 4 KB). (b) A separate region for streams only, uncached like
  `dma`, 64 KB, bound named in `main` and `docs/authority.txt`. **Recommendation: (a)**: one region the controller
  owns, as now, and no new capability. Either changes `docs/memory.md`'s table.
- **D2, the first alternate.** **Recommendation: alternate 2 (256 bytes a microframe, 2 MB a second) with MJPEG
  320 x 240 at 5 a second** for the first picture: a slot of 256, the fewest bytes to copy per event, no extra
  transactions (Max Burst 0). Then 3 (800), then 4 to 6 only if section 8 shows the loop keeps up.
- **D3, ASAP scheduling (SIA).** **Recommendation: yes**, as above. Frame IDs need MFINDEX and IST and buy nothing
  for one camera.
- **D4, an event every TD.** **Recommendation: yes**, as above.

## 11. Not in it

Isochronous OUT; super speed; more than three cameras (section 14); streams; interrupts; a picture decoded; the camera's interrupt endpoint
`0x83` (its status, not needed for a picture); the camera unplugged while it streams (an error interval, then the
loop's time ends it).

## 12. What would show this wrong

- Configure Endpoint answers 17 (Parameter Error) or 8 for alternate 1: a context word is wrong (section 4), or the
  VL805 counts bandwidth otherwise.
- Events do not come one a TD, or carry a residual that does not match the bytes in the slot (the payload header's
  first byte is its length: `uvc_frame.header` refuses one that does not fit).
- A Missed Service event's next event names a TD the table does not expect.
- The loop falls behind at alternate 2: then D1's ring is too small or the copy too slow, and the design changes
  to fewer events (D4) or a faster copy, not to a bigger alternate.

## 13. As built (#198), and what the board showed

`src/xhci_iso.cho` is Forge's H1 to H6 (cancho-forge PR 173: `slot_size`, `tds_in_ring`, `td_buffer`, `isoch_trb`,
`iso_endpoint`, `stop_endpoint`, `input_flags`, `event_intervals`) with its tests, unchanged. They went in one module,
not into `xhci_ctx` and `xhci_trb` as section 9 said: Forge built them so. `src/uvc_stream.cho` is M2 to M5;
`usb cam <place> stream [seconds]` (`uvc.cho`) probes and commits, then runs it on D2's alternate 2.

What building it decided:

- **D1, (a):** the region is 512 KB (`__xhci`, `board/link.ld` and both `.layout` files; the bound `xh` holds and
  `docs/authority.txt` say `0x1020000..0x10a0000`). Devices' pages run to the region's `0x5e000` (56 pages, 24 before);
  the stream's ring is at `0x5e000` and its buffers from `0x5f000`, 64 KB of them, the same pages every run; the kept
  state moved to the last two pages, `0x7e000`.
- **One TD place is always free.** The first board run filled the ring: 255 TDs came back, one Ring Overrun event
  followed and nothing more. When TD 254's event came the loop gave it back and wrote the Link TRB with the next lap's
  cycle at once, before the controller had read that Link TRB for the lap it was finishing; the controller then found
  the Link TRB not its own and the ring empty. With 254 TDs asked of 255 places the Link TRB is written only after the
  controller has passed it.
- M3 as designed: the loop reads the event ring itself; nothing else waits while it runs. Stopping is Stop Endpoint,
  SET_INTERFACE 0, and a Configure Endpoint that drops endpoint 3 (drop flag only), so the next run adds it to a slot
  where it is not open. If the add is refused (an endpoint left open by a run that did not stop), it is tried once
  more with the drop flag too.
- Each payload is copied out of its buffer only to read its header (`uvc_frame.header`): nothing of a picture is kept.

**What the board showed** (the Pi 4, 2026-12-06, one session, the kernel run from memory over the serial line, the
camera `05a3:9230` at 1.1.3 behind the owner's hub; MJPEG 320 x 240 at 5 a second; alternate 2, 255 TDs of 256 bytes):

| run | intervals | payloads | bytes | missed | in error | ring empty | headers refused | pictures ended (EOF) | FID changes |
|---|---|---|---|---|---|---|---|---|---|
| 2 s | 15,989 | 15,989 | 202,252 | 0 | 0 | 0 | 0 | 4 | 5 |
| 10 s | 79,985 | 79,985 | 1,067,500 | 0 | 0 | 0 | 0 | 45 | 46 |
| 1 s, straight after, no reset | 7,996 | 7,996 | 95,952 | 0 | 0 | 0 | 0 | 0 | 0 |

- Configure Endpoint answered 1 for alternate 2 (section 8's first point, for alternate 2; alternates 1 and 3 were not
  tried). Stop Endpoint, SET_INTERFACE 0 and the drop answered 1 each time, and a second stream opened with no reset.
- An event a microframe: 7,994 to 7,999 intervals a second against 8,000. "Most events in a row" was 1 in every run:
  each event was handled before the next one came, so the loop is never behind at alternate 2.
- Every payload had a header that reads; no empty intervals (the camera sends a 12-byte header when it has no data).
  For about the first second it sends headers only (95,952 = 7,996 x 12); then pictures, about 4.5 a second over 10 s.
- The servo adapters at 1.1.2 and 1.1.4 answered `usb ping` after it; `mem` shows the region at 512 KB.

**Not shown yet:** a Missed Service event and the gap after it (section 8's run that waits 20 ms on purpose was not
built); alternates other than 2; a picture assembled (#199). QEMU has no isochronous device, so CI checks the
command's refusals and `xhci_iso`'s tests; the stream itself is the board's alone.

## 14. Three cameras at once (#215): the design

The robot has three cameras and needs pictures from all of them in the same seconds, not one after another. Each
works alone (docs/uvc.md section 9, three places on the Pi 4). This section is what changes so that up to three stream
together; everything a single stream does (sections 3 to 7, 13) stays, run once per camera.

- **The command.** `usb cam <place> [<place> [<place>]] [probe | stream [seconds] | picture [count] | pixels [spot ...]]` (`pixels`: docs/pixels.md): one to three
  places, each written as `usb` prints it, no place twice. Each camera is looked at, probed and committed in turn (a
  refusal names its place and nothing streams); then all stream together for the seconds, or until every camera has
  `count` pictures that passed `uvc_check.judge`. One place is the command of before, with the same output. The
  kernel's shell line does not change: the places are read in `uvc.typed`.
- **Memory (D1's region, no growth).** The stream area `0x5e000..0x7e000` (32 pages) is cut in three, ten pages a
  stream: stream `i`'s ring at `0x5e000 + i * 0xa000` (one page), its buffers the nine pages after it (36 KB: 144 TDs
  of 256 bytes, `xhci_iso.tds_in_ring`). One stream alone keeps the same cut: 144 TDs is 18 ms of microframes ahead,
  against 32 ms before; section 13 showed the loop never more than one event behind, so 18 ms is a wide margin.
  Two pages stay unused before the kept state.
- **Opening (M2, per camera, in place order).** Configure Endpoint, then SET_INTERFACE, for each. If camera `j` is
  refused (code 8 is `usb-no-bandwidth`, named with its place), every camera opened before it is closed again
  (SET_INTERFACE 0, the endpoint dropped) and nothing streams: all or none. Rings are filled and the doorbells rung
  only once all are open, so their first seconds overlap.
- **The loop (M3, M4).** One loop reads the one event ring. A transfer event goes to the stream whose slot and
  endpoint it names (`xhci_trb.slot_of`, `endpoint_of`); an event no stream owns is counted once for the run. Each
  stream has its own producer place and cycle, `expect` and `skipping`, counts (the 32 of section 13) and picture
  state block, so H4 and `uvc_pay.take` see exactly what they saw with one camera. The copy buffer for a payload's bytes
  is shared: a payload is handed to `uvc_pay.take` before the next event is read.
- **Pictures.** Each stream builds in its own picture memory and keeps its own last whole picture: three of each,
  boxed for the line (256 KB each, 1.5 MB of the heap; `uvc.typed` is lent the heap to box them, and the kernel's
  line shrinks to one call). With `picture`, the run ends when every camera has `count` judged whole, or at the time
  (3 + 2 * count seconds, as one camera); each camera's results and its kept picture are printed after
  `camera <place>`, in place order.
- **Stopping (M5).** Every stream is stopped in place order: Stop Endpoint, SET_INTERFACE 0, the drop.
- **The rate.** Three streams at alternate 2 are 24,000 events a second, three times section 13's. The counts say
  whether the loop keeps up: "most events in a row" (now for the run) and missed intervals per camera. If it does not,
  the answer is a faster copy or fewer events (D4), not a larger ring.

What the board must show: three cameras, 10 seconds, each with missed 0 and in error 0; then `picture` with one
picture from each, rebuilt on the Pi 5 and checked by size, SHA-256, CRC-32 and markers; the servo adapters still
answer `usb ping` after. Not in it: a fourth camera (the area has room for three of ten pages), alternates other
than 2, cameras on different controllers.

### As built (#215), and what the board showed

Built as above, with two changes the board forced. Both are about the one event ring of 256 events, which three
cameras at alternate 2 fill in about 10 ms if the loop stops reading it.

- **The rings run down before anything is stopped.** When the time is up or the pictures are in, the loop gives no TD
  back and reads on until each stream's ring has said it is empty (200 ms at most). Up to 3 x 143 TDs are still asked
  at that moment; their events came while Stop Endpoint waited for its answer, and the first run of three ended with
  "Stop Endpoint: 0" and a board that answered nothing until it was powered off. Measured since: 429 intervals taken,
  3 rings empty, in about 18 ms.
- **No CRC-32 in the loop.** `uvc_check.judge` computes the CRC-32 bit by bit, about a thousand steps a byte. Inside the
  loop it held the loop up to 158 events behind with pictures of 2 KB (3 behind without it), and a larger picture
  filled the event ring: the board stopped as above, at the first Stop Endpoint, twice. In the loop a delivered
  picture is now judged as `judge` judges it less the CRC-32 (`uvc_stream.markers_only`: whole, then
  `uvc_check.markers`); the CRC-32 is taken after the run, of the picture each camera kept (`uvc_stream.checked`).
  Each picture's line says "whole" or the refusal; only the kept one has a CRC-32.

Nothing here guards against the event ring filling: anything that holds the loop for ~10 ms with three cameras
would do the same. The counts say how close a run came ("most events in a row").

**What the board showed** (the Pi 4, 2026-12-06, one session, the kernel run from memory over the serial line; the
cameras `05a3:9230` at 1.1.1 and 1.1.3 behind the owner's hub and at 1.3 on the VL805's own hub; MJPEG 320 x 240 at 5 a
second, alternate 2, 144 TDs of 256 bytes each):

| run | camera | intervals | missed | in error | pictures whole | most events in a row (the run's) |
|---|---|---|---|---|---|---|
| `stream 10` | 1.1.1 / 1.1.3 / 1.3 | 79,978 each | 0 | 0 | - | 3 |
| `stream 10`, again | 1.1.1 / 1.1.3 / 1.3 | 79,985 / 79,980 / 79,979 | 0 | 0 | - | 3 |
| `picture 3` (9 s) | 1.1.1 / 1.1.3 / 1.3 | | 0 | 0 | 3 / 3 / 6 | 3 |
| `picture 2` (7 s) | 1.1.1 / 1.1.3 / 1.3 | | 0 | 0 | 1 / 3 / 4 | 3 |

- Configure Endpoint answered 1 for all three at alternate 2: the VL805 has room for 3 x 256 bytes a microframe, two
  of them behind one high-speed hub. Stop Endpoint, SET_INTERFACE 0 and the drop answered 1 for each, every run.
- Each kept picture was rebuilt on the Pi 5 from the console's hex: its size and SHA-256 as the kernel printed them,
  its CRC-32 the same by Python's `zlib`, FF D8 first and FF D9 last, and PIL decodes it at 320 x 240. Two of the three
  were nearly black (a dark room at 21:00); the owner looked at them.
- Most pictures were refused by `uvc_check.markers` (-43: the camera pads after FF D9, docs/uvc.md section 9), so a
  camera's first whole picture could take several seconds; with three cameras the run waited for the slowest. #221
  corrected the rule; the board has not run it yet.

Not shown: the servo adapters with three cameras streaming (the bus was not asked during a run); alternates other
than 2; a camera unplugged during a run.

## What was read for this document

**Read:** this repository's `docs/usb.md`, `src/usb.cho`, `src/usb_dev.cho`, `src/xhci_ctx.cho`, `src/xhci_trb.cho`,
`src/xhci_ring.cho`; Forge's camera case (cancho-forge `spike/feature/webcam2/`, the descriptors and the stages'
design whose section 3.2 is `uvc_pay`'s seam); Linux 6.6's `xhci.h`, `xhci-ring.c` (`xhci_queue_isoc_tx`,
`xhci_get_isoc_frame_id`, `process_isoc_td`, `skip_isoc_td`, `handle_tx_event`), `xhci-mem.c`
(`xhci_endpoint_init` and its helpers), `xhci-pci.c`; the Raspberry Pi kernel's `rpi-6.6.y` `xhci-pci.c`
(the VL805's quirks), `xhci-ring.c` and `xhci-mem.c` (what two of them do). **Not read:** the xHCI specification
(sections 4.11 and 6.4.1.3, from memory); the USB 2.0 chapters on high-bandwidth isochronous endpoints.
