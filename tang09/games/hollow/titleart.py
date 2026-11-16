#!/usr/bin/env python3
"""titleart.py -- THE HOLLOW KING's title picture: 256 x 192, two colours
(the CoCo's PMODE 4 with the buff colour set: 0 black, 1 buff).  On a real
CoCo 2's composite picture the dithered glows (the moon's, the skull's) come
out in artifact colour; on the Nano's HDMI they are buff and black.

    python3 titleart.py      -> build/title.png (to look at) and the bytes
                                build.py puts on the disk as HKTITLE.DAT

A woodcut: the title over a night sky and a moon, Greyhollow Abbey on its
hill with its bell tower empty, and below the ground, cut away, the Pit with
a crowned skull glowing in it.
"""
import math
import os
import random
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 256, 192
FONT_T = '/usr/share/fonts/opentype/urw-base35/P052-Bold.otf'
FONT_S = '/usr/share/fonts/opentype/urw-base35/P052-Roman.otf'
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def dither(img, x, y, v):
    """grey v (0-1) at pixel x, y by an ordered dither"""
    if v * 16 > BAYER[y & 3][x & 3] + 0.5:
        img.putpixel((x, y), 1)


def picture():
    img = Image.new('1', (W, H), 0)
    d = ImageDraw.Draw(img)
    rng = random.Random(7)
    # ---- the title
    ft = ImageFont.truetype(FONT_T, 31)
    fs = ImageFont.truetype(FONT_S, 13)
    fsm = ImageFont.truetype(FONT_S, 10)

    def centre(text, y, font):
        w = d.textlength(text, font=font)
        d.text(((W - w) / 2, y), text, font=font, fill=1)
    centre('THE', 2, fs)
    centre('HOLLOW KING', 12, ft)
    d.line([(26, 47), (230, 47)], fill=1)
    for x in (22, 234):                       # little diamonds at the rule's ends
        d.polygon([(x, 44), (x + 3, 47), (x, 50), (x - 3, 47)], fill=1)
    # ---- the sky: stars and the moon
    for _ in range(70):
        x, y = rng.randrange(W), rng.randrange(52, 112)
        img.putpixel((x, y), 1)
    mx, my, mr = 198, 76, 15
    d.ellipse([mx - mr, my - mr, mx + mr, my + mr], fill=1)
    for cx, cy, r in ((192, 71, 3), (203, 82, 2), (199, 69, 1)):    # its marks
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=0)
    for y in range(my - 26, my + 27):         # a faint halo
        for x in range(mx - 26, mx + 27):
            r = math.hypot(x - mx, y - my)
            if mr + 1 < r < 26:
                dither(img, x, y, 0.22 * (1 - (r - mr) / (26 - mr)))
    # ---- the hill and the abbey, black against the sky, edged in buff
    ground = 122
    hill = [(0, ground)]
    for x in range(0, W + 1, 4):
        hill.append((x, ground - 10 * math.exp(-((x - 100) / 70) ** 2)))
    hill.append((W, ground))
    d.polygon(hill + [(W, H), (0, H)], fill=0)
    d.line(hill[1:-1], fill=1)
    base = 112
    # the nave: a long roof, buttresses, lancet windows
    d.polygon([(52, base), (52, 97), (92, 84), (132, 97), (132, base)], fill=0, outline=1)
    for x in range(58, 130, 10):
        d.rectangle([x, 101, x + 3, 108], fill=1)
        d.polygon([(x, 101), (x + 1.5, 98), (x + 3, 101)], fill=1)
    # the bell tower: tall, with its belfry open and empty
    d.rectangle([132, 74, 150, base], fill=0, outline=1)
    d.polygon([(130, 74), (141, 52), (152, 74)], fill=0, outline=1)
    d.line([(141, 52), (141, 46)], fill=1)                      # its cross
    d.line([(138, 49), (144, 49)], fill=1)
    d.rectangle([136, 79, 146, 92], fill=0, outline=1)          # the empty belfry
    d.arc([136, 76, 146, 86], 180, 360, fill=1)
    d.line([(141, 79), (141, 82)], fill=1)                      # (the beam, with nothing on it)
    d.rectangle([139, 98, 143, 108], fill=1)
    # gravestones and a dead tree
    for gx in (30, 38, 168, 177, 186):
        gy = ground - 3 + (gx % 3)
        d.rectangle([gx, gy - 6, gx + 4, gy], fill=0, outline=1)
        d.arc([gx, gy - 9, gx + 4, gy - 3], 180, 360, fill=1)
    tx = 222
    d.line([(tx, ground), (tx, ground - 24)], fill=1)
    for ex, ey, k in ((-8, -30, 0), (7, -33, 0), (-4, -36, 1), (10, -24, 1)):
        d.line([(tx, ground - 16 + 4 * k), (tx + ex, ground + ey)], fill=1)
    # ---- the ground cut away: the Pit, and the king in it
    d.line([(0, ground + 1), (W, ground + 1)], fill=1)
    for y in range(ground + 2, ground + 6):   # earth: a band of dither
        for x in range(W):
            dither(img, x, y, 0.35)
    for _ in range(40):                       # bones and stones in the earth
        x, y = rng.randrange(W), rng.randrange(ground + 7, 170)
        if abs(x - 128) > 40:
            d.line([(x, y), (x + rng.choice((-2, 2)), y + rng.choice((-1, 1)))], fill=1)
    sx, sy = 128, 156                         # the skull's middle
    for y in range(ground + 6, 181):          # its cold glow
        for x in range(60, 197):
            r = math.hypot((x - sx) * 0.8, y - sy)
            if r < 44:
                dither(img, x, y, 0.5 * (1 - r / 44) ** 1.5)
    d.ellipse([sx - 15, sy - 16, sx + 15, sy + 12], fill=1)    # the skull
    d.rectangle([sx - 9, sy + 6, sx + 9, sy + 16], fill=1)     # its jaw
    d.ellipse([sx - 10, sy - 6, sx - 3, sy + 2], fill=0)       # the eyes, hollow
    d.ellipse([sx + 3, sy - 6, sx + 10, sy + 2], fill=0)
    img.putpixel((sx - 6, sy - 2), 1)
    img.putpixel((sx + 6, sy - 2), 1)
    d.polygon([(sx, sy + 3), (sx - 2, sy + 7), (sx + 2, sy + 7)], fill=0)   # the nose
    for k in range(-7, 9, 3):                 # the teeth
        d.line([(sx + k, sy + 10), (sx + k, sy + 15)], fill=0)
    d.line([(sx - 9, sy + 12), (sx + 9, sy + 12)], fill=0)
    crown = [(sx - 15, sy - 14), (sx - 15, sy - 26), (sx - 9, sy - 19), (sx - 4, sy - 30), (sx, sy - 20),
             (sx + 4, sy - 30), (sx + 9, sy - 19), (sx + 15, sy - 26), (sx + 15, sy - 14)]
    d.polygon(crown, fill=1)
    d.line([(sx - 15, sy - 16), (sx + 15, sy - 16)], fill=0)
    for jx in (sx - 8, sx, sx + 8):           # its jewels
        img.putpixel((jx, sy - 15), 0)
    # ---- the words at the foot
    d.rectangle([0, 181, W, H], fill=0)
    centre('BENEATH GREYHOLLOW ABBEY', 180, fsm)
    return img


def pmode4(img):
    """the picture as PMODE 4 bytes: 32 a line, the leftmost pixel the top bit"""
    out = bytearray()
    for y in range(H):
        for xb in range(0, W, 8):
            b = 0
            for k in range(8):
                b = (b << 1) | (1 if img.getpixel((xb + k, y)) else 0)
            out.append(b)
    return bytes(out)


def main():
    os.makedirs(os.path.join(HERE, 'build'), exist_ok=True)
    img = picture()
    big = img.convert('RGB').resize((W * 3, H * 3), Image.NEAREST)
    px = big.load()
    for y in range(big.size[1]):
        for x in range(big.size[0]):
            if px[x, y] != (0, 0, 0):
                px[x, y] = (255, 236, 196)       # buff, as the 6847 shows it
    big.save(os.path.join(HERE, 'build', 'title.png'))
    return pmode4(img)


if __name__ == '__main__':
    print(len(main()), 'bytes')
