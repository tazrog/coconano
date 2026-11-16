#!/usr/bin/env python3
"""gen_palette.py -- Tang09's power-on palette, as three $readmemh files.

    0-15     the 16 PC text colours (black blue green cyan red magenta brown
             grey, then the bright eight) -- text attributes use these
    16-231   a 6x6x6 colour cube, index 16 + 36r + 6g + b, levels
             0 95 135 175 215 255 (the xterm-256 cube)
    232-255  24 greys, 8 to 238

    gen_palette.py OUTDIR  -> OUTDIR/palette_r.hex _g.hex _b.hex  (and .bin, R G B)
"""
import sys, os
out = sys.argv[1] if len(sys.argv) > 1 else '.'
vga = [0x000000, 0x0000AA, 0x00AA00, 0x00AAAA, 0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA,
       0x555555, 0x5555FF, 0x55FF55, 0x55FFFF, 0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF]
pal = [((c >> 16) & 255, (c >> 8) & 255, c & 255) for c in vga]
lv = [0, 95, 135, 175, 215, 255]
for r in range(6):
    for g in range(6):
        for b in range(6):
            pal.append((lv[r], lv[g], lv[b]))
for i in range(24):
    v = 8 + 10 * i
    pal.append((v, v, v))
assert len(pal) == 256
for ch, n in (('r', 0), ('g', 1), ('b', 2)):
    with open(os.path.join(out, 'palette_%s.hex' % ch), 'w') as f:
        f.write(''.join('%02X\n' % p[n] for p in pal))
with open(os.path.join(out, 'palette.bin'), 'wb') as f:
    f.write(bytes(v for p in pal for v in p))
print('gen_palette: 256 colours in %s' % out)
