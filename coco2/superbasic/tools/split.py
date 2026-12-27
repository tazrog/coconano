#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""split.py ALL.rom LISTING COCOBAS.ROM DSUPER.ROM -- the assembled 32K less
a page ($8000-$FEFF) as the two files the Nano's card takes, stamped: both
with the same number, made from what is in them, so that halves of different
builds know each other for strangers; the second with the sum of its bytes
from $E000 up (boot3.asm's PART2).  Then checks what the Nano's firmware
(coco2/src/sd/sd_store.v) and the hardware need of them."""
import re, sys, zlib
allrom, lst, one, two = sys.argv[1:5]
d = bytearray(open(allrom, 'rb').read())
def need(ok, what):
    if not ok:
        sys.exit('split.py: ' + what)
need(len(d) == 0x7F00, 'the ROM is %d bytes, not 32512' % len(d))
at = lambda a: a - 0x8000
need(d[at(0xC008):at(0xC00E)] == b'S2\0\0\0\0' and d[2:4] == b'\0\0', 'the stamps are not where they should be')
stamp = (zlib.crc32(bytes(d)) & 0xFFFF) or 1
for a in (0x8002, 0xC00A):
    d[at(a):at(a) + 2] = stamp.to_bytes(2, 'big')
s = 0
for b in d[at(0xE000):]:
    s += b
d[at(0xC00C):at(0xC00C) + 2] = (s & 0xFFFF).to_bytes(2, 'big')
a, b = bytes(d[:0x4000]), bytes(d[0x4000:])
need(a[:2] == b'EX', 'the first ROM does not start "EX"')
need(0xA0 <= a[0x3FFE] <= 0xBF, 'the first ROM has no reset vector')
need(b[:2] == b'DK' and b'DISK EXTENDED' in b[:0x2000], 'the second ROM does not look like a disk ROM')
need(0x2000 <= len(b) < 0x4000, 'the second ROM is not between 8K and 16K')
need(not 0xA0 <= b[-2] <= 0xBF, 'the second ROM ends like a BASIC')
# it runs from ROM: nothing may be stored, incremented ... into it
bad = []
for l in open(lst):
    m = re.match(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+)\):(\d+)\s+(.*)$', l)
    if m and len(m[2]) >= 6 and not m[2].startswith(('17', '16')):
        op = m[2][2:] if m[2][:2] in ('10', '11') else m[2]
        if op[:2].upper() in ('B7', 'F7', 'BF', 'FF', 'FD', '70', '73', '74', '76', '77', '78', '79', '7A', '7C', '7F') \
           and re.search(r'\b(st[abdsuxy]|clr|inc|dec|com|neg|[al]s[lr]|ro[lr]|lsr)\b', m[5], re.I):
            t = int(op[2:6], 16)
            if 0x8000 <= t < 0xFF00:
                bad.append('%s:%s %s' % (m[3], m[4], m[5]))
need(not bad, 'stores into the ROM:\n  ' + '\n  '.join(bad))
open(one, 'wb').write(a); open(two, 'wb').write(b)
print('stamp %04X, sum %04X: %d + %d bytes' % (stamp, s & 0xFFFF, len(a), len(b)))
