#!/usr/bin/env python3
"""A second implementation of the words src/xhci_trb.cho and src/xhci_ctx.cho build, written from the bit positions
alone (Linux 6.6's xhci.h, read as a description). It prints the numbers tests/xhci_trb_test.cho and
tests/xhci_ctx_test.cho hold, so the modules are judged against this and never against their own output.

    python3 tests/usb/oracle.py
"""


def field(value, low, width):
    return (value & ((1 << width) - 1)) << low


def words(ws):
    return ", ".join("0x%x" % w for w in ws)


def setup(kind, request, value, index, length, cycle):
    trt = 0 if length == 0 else (3 if kind & 0x80 else 2)
    return [field(kind, 0, 8) | field(request, 8, 8) | field(value, 16, 16),
            field(index, 0, 16) | field(length, 16, 16),
            8,
            cycle | 1 << 6 | 2 << 10 | trt << 16]


def data(buffer, length, comes_in, cycle):
    return [buffer & 0xffffffff, buffer >> 32, length, cycle | 3 << 10 | comes_in << 16]


def status(comes_in, cycle):
    return [0, 0, 0, cycle | 1 << 5 | 4 << 10 | comes_in << 16]


def command(kind, pointer, slot, cycle):
    return [pointer & 0xffffffff, pointer >> 32, 0, cycle | kind << 10 | slot << 24]


def slot_context(route, speed, hub, ports, think, root, tt_slot, tt_port):
    return [field(route, 0, 20) | field(speed, 20, 4) | field(hub, 26, 1) | field(1, 27, 5),
            field(root, 16, 8) | field(ports, 24, 8),
            field(tt_slot, 0, 8) | field(tt_port, 8, 8) | field(think, 16, 2),
            0, 0]


def endpoint0(packet, ring, cycle):
    return [0, field(3, 1, 2) | field(4, 3, 3) | field(packet, 16, 16), (ring & 0xfffffff0) | cycle, ring >> 32, 8]


print("setup, device descriptor   ", words(setup(0x80, 6, 0x0100, 0, 18, 1)))
print("setup, set configuration   ", words(setup(0x00, 9, 1, 0, 0, 0)))
print("setup, hub descriptor      ", words(setup(0xa0, 6, 0x2900, 0, 8, 1)))
print("setup, port power on port 3", words(setup(0x23, 3, 8, 3, 0, 1)))
print("setup, port status, port 2 ", words(setup(0xa3, 0, 0, 2, 4, 0)))
print("setup, data going out      ", words(setup(0x21, 0x20, 0, 0, 7, 1)))
print("data, 18 bytes in          ", words(data(0x41026000, 18, 1, 1)))
print("data, 7 bytes out, high    ", words(data(0x600001000, 7, 0, 0)))
print("status out                 ", words(status(0, 1)))
print("status in                  ", words(status(1, 0)))
print("configure endpoint         ", words(command(12, 0x41025000, 2, 1)))
print("evaluate context           ", words(command(13, 0x41025000, 5, 0)))
print("disable slot               ", words(command(10, 0, 7, 1)))
print("slot, root port 1, high    ", words(slot_context(0, 3, 0, 0, 0, 1, 0, 0)))
print("slot, a hub of 4, think 1  ", words(slot_context(0, 3, 1, 4, 1, 1, 0, 0)))
print("slot, full speed at 1.2.1  ", words(slot_context(0x12, 1, 0, 0, 0, 1, 2, 1)))
print("slot, super speed, route   ", words(slot_context(0x54321, 4, 0, 0, 0, 2, 0, 0)))
print("endpoint 0, 8 bytes        ", words(endpoint0(8, 0x41028000, 1)))
print("endpoint 0, 512, high ring ", words(endpoint0(512, 0x141028000, 1)))
