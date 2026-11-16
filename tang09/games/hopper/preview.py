#!/usr/bin/env python3
"""preview.py -- HOPPER's screen made in Python, the way the game makes it
(the same bytes), and shown the way the Nano shows it: each line in its
band's mode, the artifact colours through the same filter cocomini uses.

    python3 preview.py OUT.png

For designing the pictures without the 6809, and for the tests to compare
the game's own screen against."""
import struct
import sys
import zlib

import art
import fonts
import layout as L

PAL = {'s0': [(0x07, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x3B, 0x08, 0xFF), (0xCC, 0x00, 0x3B)],
       's1': [(0xFF, 0xFF, 0xFF), (0x07, 0xE3, 0x99), (0xFF, 0x1C, 0xFF), (0xFF, 0x81, 0x00)]}


def blank():
    return bytearray(6144)


def put_pixels(scr, y, x, codes, transparent=True):
    """2-bit colour pixels at colour pixel x (may run off either edge: cut)"""
    for i, c in enumerate(codes):
        px = x + i
        if c is None or not 0 <= px < 128 or not 0 <= y < 192:
            continue
        a = y * 32 + px // 4
        sh = 6 - 2 * (px % 4)
        scr[a] = (scr[a] & ~(3 << sh)) | (c << sh)


def put_rows(scr, y, x, rows):
    for r, row in enumerate(rows):
        put_pixels(scr, y + r, x, row)


def fill_row(scr, row, byte):
    a = row * L.ROWH * 32
    scr[a:a + L.ROWH * 32] = bytes([byte]) * (L.ROWH * 32)


def text(scr, y, x, s, colour, big=True):
    """Text in a 2-bit band: font pixels in colour (0-3), on what is there"""
    rows = fonts.BIG if big else fonts.SMALL
    w = 5 if big else 3
    for k, ch in enumerate(s.upper()):
        g = rows[ch]
        for r, line in enumerate(g):
            put_pixels(scr, y + r, x + k * (w + 1), [colour if c == '#' else None for c in line])


def mono_bits(scr, y, x, rows):
    """1-bit pictures in the green band: x in screen pixels (0-255)"""
    for r, line in enumerate(rows):
        for i, c in enumerate(line):
            px = x + i
            if c == '#' and 0 <= px < 256:
                scr[(y + r) * 32 + px // 8] |= 0x80 >> (px % 8)


def scene(frog=(L.COLS[L.START_COL], L.START_ROW, 'sit_up'), homes=(), t=0, time_left=1.0, lives=3):
    """A screen of the first round, t fields in"""
    scr = blank()
    # the score line
    text(scr, 2, 4, '1-UP', 3)
    text(scr, 2, 46, 'HI-SCORE', 3)
    text(scr, 13, 4, '00120', 2)
    text(scr, 13, 52, '04630', 2)
    # the homes: the hedge, its bays water
    hedge = art.grid(art.HEDGE, art.S0)
    for r in range(12):
        row = [hedge[r][x % 8] for x in range(128)]
        if r == 0:
            row = [0] * 128               # (the mode changes on the line above)
        put_pixels(scr, 24 + r, 0, row)
    for i, hx in enumerate(L.HOME_X):
        bx = hx + 4 - L.BAYW // 2
        for r in range(4, 12):
            put_pixels(scr, 24 + r, bx, [2] * L.BAYW)
        if i in homes:
            put_rows(scr, 25, hx, art.grid(art.FROG_SIT[::-1], {'B': 0, 'S': 1, 'E': 3}))
    # the river and the road
    for ln in L.LANES:
        row = ln['row']
        y0 = row * L.ROWH
        band = L.BAND[row]
        fill_row(scr, row, 0xAA if band == 's0' else 0x00)
        pos = ln['v'] * t
        kind = ln['kind']
        for x0 in ln['xs']:
            x = int(x0 + pos) % L.WRAP
            if kind.startswith('log'):
                rows = art.grid(art.log(L.OBJW[kind]), art.S0)
            elif kind == 'turt':
                rows = art.grid(art.TURTLE['turtle1'], art.S0)
                rows = [sum(([c for c in r] for _ in range(ln['group'])), []) for r in rows]
            elif kind == 'croc':
                rows = art.grid(art.CROC['croc_shut'], art.S0)
            else:
                rows = art.grid(art.CARS[kind], art.ART)
            for xx in (x, x - L.WRAP):
                put_rows(scr, y0 + 1, xx, rows)
        if row == 9:
            put_pixels(scr, y0, 0, [3] * 128)          # the road's kerbs
        if row == 13:
            put_pixels(scr, y0 + 11, 0, [3] * 128)
    # the sidewalks
    sw = art.grid(art.sidewalk(), art.S1)
    for row in (8, 14):
        put_rows(scr, row * L.ROWH, 0, sw)
    # the bottom line: frogs left, the time
    fr = ['.#..#.', '######', '.####.', '######', '#....#']
    for k in range(lives):
        mono_bits(scr, 183, 4 + 10 * k, [l.replace('.', ' ') for l in fr])
    tl = ['###.#.#...#.###', '.#..#.##.##.#..', '.#..#.#.#.#.##.', '.#..#.#...#.#..', '.#..#.#...#.###']
    mono_bits(scr, 183, 224, tl)
    bar = int(150 * time_left)
    for y in range(183, 188):
        for x in range(218 - bar, 218):
            scr[y * 32 + x // 8] |= 0x80 >> (x % 8)
    # the frog
    fx, frow, fname = frog
    fy = frow * L.ROWH + 1
    fr = dict(art.frog_frames())[fname]
    for r, line in enumerate(fr):
        band = L.BAND[(fy + r) // L.ROWH]
        put_pixels(scr, fy + r, fx, [None if c == '.' else art.FROGCOL[band][c] for c in line])
    return scr


def render(scr, phase=1):
    """The screen as the Nano shows it: 256 x 192 RGB rows"""
    out = []
    for y in range(192):
        band = L.BAND[y // L.ROWH]
        line = scr[y * 32:(y + 1) * 32]
        if band in PAL:
            row = []
            for x in range(256):
                b = line[x // 8]
                c = (b >> (6 - 2 * ((x // 2) % 4))) & 3
                row.append(PAL[band][c])
            out.append(row)
        elif band == 'mono':
            out.append([(0x07, 0xFF, 0x00) if line[x // 8] & (0x80 >> (x % 8)) else (0, 0, 0)
                        for x in range(256)])
        else:                       # the artifact filter (cocomini.c's)
            bits = [(line[x // 8] >> (7 - x % 8)) & 1 for x in range(256)]
            yt = [0, 64, 128, 191, 255]
            row = []
            for x in range(256):
                d2 = bits[x - 2] if x >= 2 else 0
                d1 = bits[x - 1] if x >= 1 else 0
                on = bits[x]
                p1 = bits[x + 1] if x < 255 else 0
                p2 = bits[x + 2] if x < 254 else 0
                l = yt[d1 + 2 * on + p1]
                t = (d2 + 2 * on + p2) - (2 * d1 + 2 * p1)
                flip = (x & 1) ^ (phase == 1)
                a = -t if flip else t
                cl = lambda v: max(0, min(255, v))
                row.append((cl(l - 32 * a), l, cl(l + 32 * a)))
            out.append(row)
    return out


def png(rows, path, scale=3):
    h, w = len(rows), len(rows[0])
    raw = b''
    for r in rows:
        line = b''.join(bytes(c) * scale for c in r)
        raw += (b'\0' + line) * scale

    def ch(t, x):
        return struct.pack('>I', len(x)) + t + x + struct.pack('>I', zlib.crc32(t + x) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w * scale, h * scale, 8, 2, 0, 0, 0))
                           + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'build/preview.png'
    png(render(scene(frog=(L.COLS[6], 11, 'hop_up'), homes=(1, 3), t=40, time_left=0.7)), out)
    print(out)
