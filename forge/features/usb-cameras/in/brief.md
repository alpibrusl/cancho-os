# The brief

**The sentence.** "cancho-os gives the robot pictures from its two USB cameras."

**Where it stands.** The robot has two cameras, each a USB device, plugged into the board that runs cancho-os (with the
two servo adapters and a keyboard: several devices behind hubs on one controller). cancho-os has a USB layer: it finds
the controller, walks the hubs, names each device and reads its descriptors, and moves bytes on control, bulk and
interrupt endpoints (`docs/usb.md`; `src/usb.cho`, `src/usb_dev.cho`, `src/usb_desc.cho`, `src/usb_cfg.cho`,
`src/xhci*.cho`). It has nothing for a camera: no video class, and (check this in the checkout, do not take it from
here) no isochronous endpoint, which is how most cameras send pictures.

**What is not in hand.** The two cameras' descriptors. Nobody has read them on this system: the cameras are on the
board, and a run on the board needs the owner's yes. So their class, formats, picture sizes, endpoints and packet
sizes are NOT KNOWN. On another machine, weeks ago, cameras of this bench answered as ordinary webcams and gave 640 by
480 pictures in a compressed format (MJPEG); whether these are the same two, and what else they offer, is not known.
Nothing in the design may rest on a number of a camera that is not read from its descriptor at run time.

**Decided for this round.** The cameras are taken to be USB Video Class devices (UVC), and anything else is refused
by name. This round is the part that needs no camera: everything that can be decided from bytes.

**In.** In new pure modules, named for the class (not for a camera or a board):
- reading a configuration descriptor for its video parts: the control and streaming interfaces, the formats and
  picture sizes a camera offers, the alternate settings of the streaming interface and what each costs the bus;
- choosing, for two cameras on one bus, a format, a size, a rate and an alternate setting for each, under a budget
  the layer below states, with a rule for when both do not fit;
- the bytes of the negotiation a camera expects before it sends (what is written, what the answer means, when it
  is a refusal);
- taking the stream apart: the header in front of each piece, putting pieces together into one picture, knowing a
  picture is whole, and what is done with a piece that is damaged, late or out of order;
- the seam: what the machine part must hand these functions and do with their answers, stated so the layer's
  people can agree or object.

**Out.** The machine part: nothing of `xhci*.cho`, `usb*.cho` or `kernel.cho` is changed; an isochronous endpoint,
if the checkout has none, is designed as a seam and marked machine. Decoding a compressed picture into pixels. Any
use of the pictures (the robot's programs). A board.

**Done, in this round.** The design document: the parts, and the work as a list where every item is host, machine
or decision, the host items stated precisely enough to build and to test without a camera. And, listed first among
the machine items, the one reading that would replace "not known" above: what to run on the board, and which lines
of its answer the design then depends on.

**Read since this brief was written (2026-12-05, after the first Design run).** The two cameras' descriptors, on
another host: `in/camera-descriptors.md` and `in/camera.descriptors.hex`. What "What is not in hand" says is not
known is now known as far as that file says, and no further. The rule above stands as it is: nothing may rest on a
number of a camera that is not read from its descriptor at run time; these bytes are what the pure functions are
tested on, not constants for them.
