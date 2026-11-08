#!/usr/bin/env python3
"""make_icon.py -- the emulator's icon, icon.png: a CoCo's green text screen
saying COCO NANO and OK, in the VDG's own character set (build/charrom.hex,
which build.sh makes), in a dark rounded frame."""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
rows = [l.strip() for l in open(os.path.join(HERE, 'build', 'charrom.hex')) if l.strip() and not l.startswith('/')]
CG = [int(r, 16) for r in rows]
GREEN, DARK, FRAME = (0x07, 0xFF, 0x00), (0x00, 0x30, 0x00), (0x14, 0x1A, 0x24)

def glyph(ch):
    c = ord(ch.upper())
    return (c - 0x40) if 0x40 <= c < 0x60 else c if 0x20 <= c < 0x40 else 0x20

def main():
    s = 256
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([8, 8, s - 9, s - 9], radius=36, fill=FRAME + (255,), outline=(0x2D, 0x7D, 0xD2, 255), width=6)
    d.rectangle([36, 52, s - 37, s - 53], fill=GREEN + (255,))
    scale = 4                                   # each VDG dot 4 x 4 pixels
    def text(x0, y0, t):
        for i, ch in enumerate(t):
            g = glyph(ch)
            for r in range(12):
                bits = CG[g * 16 + r]
                for c in range(8):
                    if bits & (0x80 >> c):
                        x, y = x0 + (i * 8 + c) * scale, y0 + r * scale
                        d.rectangle([x, y, x + scale - 1, y + scale - 1], fill=DARK + (255,))
    text(48, 64, 'COCO')
    text(48, 112, 'NANO')
    text(48, 160, 'OK')
    d.rectangle([48 + 16 * scale + 8, 160 + 2 * scale, 48 + 24 * scale + 4, 160 + 10 * scale], fill=DARK + (255,))
    img.save(os.path.join(HERE, 'icon.png'))
    print('wrote icon.png')

if __name__ == '__main__':
    main()
