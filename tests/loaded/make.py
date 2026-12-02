#!/usr/bin/env python3
"""Program files no compiler would make (docs/loaded-programs.md, slice 2): each does one thing a program may not.

    tests/loaded/make.py DIR KERNEL-ADDRESS

Each is an ELF executable of two parts at the programs' address (0x4000000000): a page of code, and two pages on a
page of data. They are written as words of machine code, since cancho has no way to say any of this.

  KREAD.ELF   reads eight bytes at KERNEL-ADDRESS (the kernel's own code)
  KWRITE.ELF  writes there
  WCODE.ELF   writes over its own first instruction
  XDATA.ELF   jumps into its data
  PRIV.ELF    reads a register that is the kernel's (sctlr_el1)
  MASK.ELF    masks interrupts, then loops for ever
  KPTR.ELF    asks the kernel to print 64 bytes at KERNEL-ADDRESS, and ends with what the kernel answered, less than nothing made more
  BADW.ELF    a file whose code part says it is written and executed
  NOELF.ELF   not a program at all
"""
import struct
import sys

out, kernel = sys.argv[1], int(sys.argv[2], 0)
BASE = 0x4000000000


def movz(reg, imm16, shift):
    return 0xd2800000 | (shift // 16) << 21 | imm16 << 5 | reg


def movk(reg, imm16, shift):
    return 0xf2800000 | (shift // 16) << 21 | imm16 << 5 | reg


def address(reg, value):
    words = [movz(reg, value & 0xffff, 0)]
    for shift in (16, 32, 48):
        part = value >> shift & 0xffff
        if part:
            words.append(movk(reg, part, shift))
    return words


SVC = 0xd4000001
END = [movz(8, 1000, 0), SVC]           # the program has ended, its value in x0
LOOP = [0x14000000]                     # b .


def elf(code, code_flags=5):
    text = b''.join(struct.pack('<I', w) for w in code)
    data = struct.pack('<II', SVC, SVC) + bytes(8)
    head = bytearray(64)
    head[0:8] = b'\x7fELF\x02\x01\x01\x00'
    struct.pack_into('<HHIQQQIHHHHHH', head, 16, 2, 183, 1, BASE, 64, 0, 0, 64, 56, 2, 0, 0, 0)
    ph = struct.pack('<IIQQQQQQ', 1, code_flags, 0x1000, BASE, BASE, len(text), len(text), 0x1000)
    ph += struct.pack('<IIQQQQQQ', 1, 6, 0x2000, BASE + 0x2000, BASE + 0x2000, len(data), 0x2000, 0x1000)
    body = bytes(head) + ph
    body += bytes(0x1000 - len(body)) + text
    body += bytes(0x2000 - len(body)) + data
    return body


files = {
    'KREAD': address(1, kernel) + [0xf9400020] + END,                      # ldr x0, [x1]
    'KWRITE': address(1, kernel) + [0xf9000020] + END,                     # str x0, [x1]
    'WCODE': address(1, BASE) + [0xf9000020] + END,
    'XDATA': address(1, BASE + 0x2000) + [0xd61f0020],                      # br x1
    'PRIV': [0xd5381000] + END,                                            # mrs x0, sctlr_el1
    'MASK': [0xd50342df] + LOOP,                                           # msr daifset, #2
    'KPTR': address(0, kernel) + [movz(1, 64, 0), movz(8, 1, 0), SVC, 0xcb0003e0] + END,   # then neg x0, x0
}
for name, code in files.items():
    open('%s/%s.ELF' % (out, name), 'wb').write(elf(code))
open(out + '/BADW.ELF', 'wb').write(elf(END, code_flags=7))
open(out + '/NOELF.ELF', 'wb').write(b'this is not a program\n' * 20)
