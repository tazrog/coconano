#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""tokdump.py: the program bytes from a cocomini3 -d 2601:N dump, a line
at a time, tokens in <hex>, for comparing tokenizers."""
import sys
for dump in sys.stdin.read().split('\n'):
    if ':' not in dump: continue
    b = bytes(int(x, 16) for x in dump.split(':')[1].split())
    i = 0
    while i + 4 <= len(b):
        link = b[i] << 8 | b[i+1]
        if link == 0: break
        num = b[i+2] << 8 | b[i+3]; i += 4; s = ''
        while b[i]:
            c = b[i]; i += 1
            if c == 0xff: s += '<ff%02x>' % b[i]; i += 1
            elif c >= 0x80: s += '<%02x>' % c
            else: s += chr(c)
        i += 1
        print(num, s)
