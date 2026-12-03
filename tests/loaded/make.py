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
  DIAL.ELF    asks for a connection to 10.0.0.1, port 9, and ends with what the kernel answered, made more than nothing
  FUZZ.ELF    3,000 calls of the kernel, every operation but the one that waits for typing, with arguments drawn from
              what is likeliest to be believed by mistake: handles that are not its, lengths of nothing, less than
              nothing and more than everything, pointers at the kernel, at nothing, at the last byte of its own
              memory, and the kernel's own names (`..`, HOSTKEY.BIN, OLD). The same 3,000 every time (FUZZ_SEED in the
              environment makes others). It ends with 90.
  BADW.ELF    a file whose code part says it is written and executed
  NOELF.ELF   not a program at all
"""
import os
import random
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


NAMES = b'10.0.0.1\0WORK\0NOTE.TXT\0..\0HOSTKEY.BIN\0KEYS.TXT\0OLD\0LOG.TXT\0WORK/COPY.TXT\0NEW.TXT\0x.cancho-lock\0x.cancho-tmp\0'


def name(text):
    """Where a name is in a program's data (after its first 16 bytes), and how long it is."""
    return 16 + NAMES.index(text), len(text)


def elf(code, code_flags=5):
    text = b''.join(struct.pack('<I', w) for w in code)
    data = struct.pack('<II', SVC, SVC) + bytes(8) + NAMES
    head = bytearray(64)
    head[0:8] = b'\x7fELF\x02\x01\x01\x00'
    struct.pack_into('<HHIQQQIHHHHHH', head, 16, 2, 183, 1, BASE, 64, 0, 0, 64, 56, 2, 0, 0, 0)
    at = data_at(len(code))
    ph = struct.pack('<IIQQQQQQ', 1, code_flags, 0x1000, BASE, BASE, len(text), len(text), 0x1000)
    ph += struct.pack('<IIQQQQQQ', 1, 6, at, BASE + at, BASE + at, len(data), 0x2000, 0x1000)
    body = bytes(head) + ph
    body += bytes(0x1000 - len(body)) + text
    body += bytes(at - len(body)) + data
    return body


def data_at(words):
    """Where a program's data is, in the file and from its first address: the page after its code, and 0x2000 at least."""
    return max(0x2000, (0x1000 + words * 4 + 0xfff) & ~0xfff)


def fuzz(calls):
    """The calls of FUZZ.ELF, one after another with no loop: every argument is a number written here."""
    rnd = random.Random(int(os.environ.get('FUZZ_SEED', '20261202')))
    top, stack_to = 0x4003000000, 0x4004400000
    words_of_a_call = 7 * 4 + 1
    data = BASE + data_at(calls * words_of_a_call + 8)
    numbers = [0, 0, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 23, 24, 25, 26, 255, 1024, 1025, 4096, 32768, 32769, 65536, 1 << 31, (1 << 63) - 1,
               (1 << 64) - 1, (1 << 64) - 2, 1 << 63, 1 << 62]
    places = [data, data + 16, data + 0x1ff8, top - 8, top, stack_to - 16, stack_to, kernel, 0, BASE - 1, BASE, (1 << 64) - 16, top + 0x100000]
    names = [name(t) for t in (b'WORK', b'NOTE.TXT', b'..', b'HOSTKEY.BIN', b'KEYS.TXT', b'OLD', b'LOG.TXT', b'WORK/COPY.TXT', b'NEW.TXT',
                               b'x.cancho-lock', b'x.cancho-tmp', b'10.0.0.1')]
    code = []
    for _ in range(calls):
        op = rnd.choice([o for o in range(1, 35) if o != 3] + [12, 12, 6, 7, 8, 9, 13, 14, 16, 27, 28, 30])
        regs = [rnd.choice(numbers) if rnd.random() < 0.6 else rnd.choice(places) for _ in range(6)]
        where = {1: 0, 2: 0, 6: 0, 8: 0, 24: 0, 5: 1, 7: 1, 9: 1, 14: 1, 16: 1, 17: 1, 20: 1, 21: 1, 25: 1, 26: 1, 30: 1, 10: 2, 33: 2}.get(op)
        if where is not None and rnd.random() < 0.7:
            # a pointer that is its own, and often a name the disk has
            at, n = rnd.choice(names)
            regs[where] = data + at
            regs[where + 1] = n if rnd.random() < 0.7 else rnd.choice(numbers)
            if op == 20:
                at, n = rnd.choice(names)
                regs[3], regs[4] = data + at, n
        if op not in (1, 2, 5, 6, 8, 23, 24, 27, 31) and rnd.random() < 0.8:
            regs[0] = rnd.randrange(0, 40)          # a handle that may be one
        if op == 30:
            regs[3] = rnd.choice([0, 1, 5])         # (it may wait, not for ever)
        if op in (1, 2) and regs[1] > 64:
            regs[1] = rnd.choice([0, 3, 64])        # (what it says is kept short: the console is read by a test)
        for r in range(6):
            words = address(r, regs[r])
            code += words + [0xd503201f] * (4 - len(words))        # nop
        code += address(8, op) + [SVC] + [0xd503201f] * 3
    return code + [movz(0, 90, 0)] + END


files = {
    'KREAD': address(1, kernel) + [0xf9400020] + END,                      # ldr x0, [x1]
    'KWRITE': address(1, kernel) + [0xf9000020] + END,                     # str x0, [x1]
    'WCODE': address(1, BASE) + [0xf9000020] + END,
    'XDATA': address(1, BASE + 0x2000) + [0xd61f0020],                      # br x1
    'PRIV': [0xd5381000] + END,                                            # mrs x0, sctlr_el1
    'MASK': [0xd50342df] + LOOP,                                           # msr daifset, #2
    'DIAL': address(0, BASE + 0x2000 + 16) + [movz(1, 8, 0), movz(2, 9, 0), movz(8, 24, 0), SVC, 0xcb0003e0] + END,
    'FUZZ': fuzz(3000),
    'KPTR': address(0, kernel) + [movz(1, 64, 0), movz(8, 1, 0), SVC, 0xcb0003e0] + END,   # then neg x0, x0
}
for name, code in files.items():
    open('%s/%s.ELF' % (out, name), 'wb').write(elf(code))
open(out + '/BADW.ELF', 'wb').write(elf(END, code_flags=7))
open(out + '/NOELF.ELF', 'wb').write(b'this is not a program\n' * 20)
