#!/usr/bin/env python3
"""The number a program file and its row are approved by (docs/manifest.md), made by another implementation.

    approval.py NAME.ELF NAME.ROW

The SHA-256 of: the file's SHA-256 in hexadecimal, a new line, the row's bytes. Prints its 64 digits; `approve` on the
board shows the first eight, and takes them back as the yes."""
import hashlib
import sys

elf = open(sys.argv[1], "rb").read()
row = open(sys.argv[2], "rb").read()
print(hashlib.sha256(hashlib.sha256(elf).hexdigest().encode() + b"\n" + row).hexdigest())
