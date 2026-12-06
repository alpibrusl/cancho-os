# The two cameras' descriptors, as read

Read on 2026-12-05 on the bench's Linux host (a Pi 5), from `/sys/bus/usb/devices/<port>/descriptors`, the cameras
moved there by the owner for the reading. One session, one host. Not read on cancho-os. `camera.descriptors.hex` is
the file's bytes as hex, one line: the device descriptor (18 bytes) and then the one configuration (1,155 bytes).
No string is in it (the serial number is a string, named there only by its index), so nothing of a device's
identity is.

**The two cameras are the same model, and their 1,173 bytes are the same byte for byte.** Maker 0x05a3, product
0x9230, USB 2.0, high speed. They sat behind one high-speed hub with the two servo adapters (full speed), as on the
robot.

**The device.** Class 0xEF, subclass 2, protocol 1 (the class is said by the interfaces, with an interface
association). Control endpoint packet 64. One configuration.

**The configuration: 1,155 bytes, two interfaces.** It is over the 1,024 bytes the layer keeps for a configuration
(`docs/usb.md:853`): the layer refuses this camera today, before anything of the video class is reached.

- Interface 0, video control (class 0x0E, subclass 1). UVC 1.00; its class part is 77 bytes. One interrupt
  endpoint, 0x83, 16 bytes, interval 6.
- Interface 1, video streaming (class 0x0E, subclass 2). Its class part is 935 bytes. The pictures come on endpoint
  0x81, **isochronous** (attributes 0x05: asynchronous). Alternate setting 0 has no endpoint; the others:

  | alternate | packet | a microframe | bytes a microframe |
  |---|---|---|---|
  | 1 | 128 | 1 | 128 |
  | 2 | 256 | 1 | 256 |
  | 3 | 800 | 1 | 800 |
  | 4 | 800 | 2 | 1,600 |
  | 5 | 800 | 3 | 2,400 |
  | 6 | 1,024 | 3 | 3,072 |

  Interval 1 on each (every microframe, 8,000 a second).

**Two formats, ten picture sizes each** (the tenth repeats the first):

| size | MJPEG, pictures a second | uncompressed YUY2 (16 bits a pixel), pictures a second |
|---|---|---|
| 1920 x 1080 | 30, 25, 20, 15, 10, 5 | 5 |
| 1440 x 1080 | 30, 20, 15, 10, 5 | 5 |
| 1280 x 960 | 30, 20, 15, 10, 5 | 5 |
| 1280 x 720 | 30, 20, 15, 10, 5 | 10, 5 |
| 1024 x 768 | 30, 20, 15, 10, 5 | 10 |
| 800 x 600 | 30, 25, 20, 15, 10, 5 | 10 |
| 720 x 544 | 30, 20, 15, 10, 5 | 15 |
| 640 x 480 | 30, 25, 20, 15, 10, 5 | 30, 25, 20, 15, 10, 5 |
| 320 x 240 | 30, 25, 20, 15, 10, 5 | 30, 25, 20, 15, 10, 5 |

The largest picture a camera says it may send: 4,147,789 bytes (MJPEG, 1920 x 1080); 614,400 for YUY2 at
640 x 480; 153,600 for YUY2 at 320 x 240.

**What follows, as arithmetic and nothing more.** YUY2 at 320 x 240 and 30 a second is 4,608,000 bytes a second;
alternate 3 carries 6,400,000 at most, alternate 2 carries 2,048,000. YUY2 at 640 x 480 and 30 a second is
18,432,000; alternate 5 carries 19,200,000. Two cameras behind one high-speed hub share one bus. What the bus has
left for them is the layer's number and is not measured.

**Not read.** The strings. The probe and commit answers (they need a camera asked, not only read). Whether the
camera sends what its descriptor says. Anything on cancho-os.
