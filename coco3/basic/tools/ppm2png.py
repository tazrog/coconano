#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""ppm2png.py IN.ppm OUT.png [SCALE]: a P6 PPM (cocomini3 -o) as a PNG"""
import sys, zlib, struct
d = open(sys.argv[1], 'rb').read().split(b'\n', 3)
w, h = map(int, d[1].split()); px = d[3]; s = int(sys.argv[3]) if len(sys.argv) > 3 else 2
rows = b''
for y in range(h * s):
    r = px[(y // s) * w * 3:(y // s + 1) * w * 3]
    rows += b'\0' + b''.join(r[x * 3:x * 3 + 3] * s for x in range(w))
def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b) & 0xffffffff)
open(sys.argv[2], 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w * s, h * s, 8, 2, 0, 0, 0))
                              + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))
