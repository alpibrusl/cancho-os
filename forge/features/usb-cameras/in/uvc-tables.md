# The video class's numbers this feature needs, and where each is from

Put here by the session on 2026-12-05, after a Cut asked for them and a Design rightly would not state them from
memory. **Source:** the Linux kernel's `include/uapi/linux/usb/video.h` (the master branch, read that day), which
names the section of the USB Video Class document each group is from. Names and values are that file's. The USB-IF
document itself was not opened: where this file and that document differ, the document holds, and nobody here has
compared them. Lines marked *(session's memory)* are in neither and are not checked.

## The payload header (the file's "2.4.3.3. Payload Header Information")

Byte 0 of a payload is the header's length in bytes, itself counted *(session's memory; at least 2)*. Byte 1 is bits:

| bit | value | name |
|---|---|---|
| 0 | 0x01 | FID: flips from one picture to the next |
| 1 | 0x02 | EOF: this payload ends a picture |
| 2 | 0x04 | PTS: a presentation time follows (4 bytes) |
| 3 | 0x08 | SCR: a source clock follows (6 bytes) |
| 4 | 0x10 | RES: reserved |
| 5 | 0x20 | STI: a still picture |
| 6 | 0x40 | ERR: an error in this payload |
| 7 | 0x80 | EOH: end of header |

The sizes of the PTS and SCR fields (4 and 6 bytes, PTS first) are *(session's memory)*.

## The probe and commit block (the file's "4.3.1.1. Video Probe and Commit Controls")

Fields in order, each little-endian (USB's rule). A camera that says UVC 1.00, as these two do, uses the first 26
bytes *(the cut at 26 for 1.00 is the session's memory; the file gives the whole structure, 34 bytes)*.

| offset | size | field |
|---|---|---|
| 0 | 2 | bmHint |
| 2 | 1 | bFormatIndex |
| 3 | 1 | bFrameIndex |
| 4 | 4 | dwFrameInterval (in units of 100 ns, as the frame descriptors' intervals are) |
| 8 | 2 | wKeyFrameRate |
| 10 | 2 | wPFrameRate |
| 12 | 2 | wCompQuality |
| 14 | 2 | wCompWindowSize |
| 16 | 2 | wDelay |
| 18 | 4 | dwMaxVideoFrameSize |
| 22 | 4 | dwMaxPayloadTransferSize |
| 26 | 4 | dwClockFrequency (not in a 26-byte block) |
| 30 | 1 | bmFramingInfo (not in a 26-byte block) |
| 31 | 1 | bPreferedVersion (not in a 26-byte block) |
| 32 | 1 | bMinVersion (not in a 26-byte block) |
| 33 | 1 | bMaxVersion (not in a 26-byte block) |

## Requests (the file's "A.8. Video Class-Specific Request Codes")

SET_CUR 0x01, GET_CUR 0x81, GET_MIN 0x82, GET_MAX 0x83, GET_RES 0x84, GET_LEN 0x85, GET_INFO 0x86, GET_DEF 0x87.

Control selectors of the streaming interface (the file's "A.9.7"): PROBE 0x01, COMMIT 0x02.

How a request is sent *(session's memory, all of this paragraph)*: request type 0x21 to set and 0xA1 to get (class,
to an interface); the request's value is the selector in its high byte and 0 in its low; its index is the streaming
interface's number; its length is the block's (26).

## Descriptor subtypes of the streaming interface (the file's "A.6")

INPUT_HEADER 0x01, OUTPUT_HEADER 0x02, STILL_IMAGE_FRAME 0x03, FORMAT_UNCOMPRESSED 0x04, FRAME_UNCOMPRESSED 0x05,
FORMAT_MJPEG 0x06, FRAME_MJPEG 0x07, COLORFORMAT 0x0d, FORMAT_FRAME_BASED 0x10, FRAME_FRAME_BASED 0x11.
