#!/usr/bin/env python3
"""build.py -- APEX GP from its sources.

    python3 build.py      -> build/APEXGP.BIN (the game) and build/APEXGP.DAT (its pictures)

Copy both into the same folder of the SD card (make card puts them in /GAMES).

What it makes:
  build/tables.asm   the tables the game includes: the road's rows, the track,
                     the signs, where every picture is in the SDRAM, the palette
  build/APEXGP.DAT   the pictures, read by the game into SDRAM from DATBASE:
                     the mountains, the player's car, the explosion, the logo,
                     and every other car and sign at each of NSIZE sizes
"""
import math
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
sys.path.insert(0, HERE)
import art
from PIL import Image

BUILD = os.path.join(HERE, 'build')

# --- the screen and the road ------------------------------------------------------
NR = 108                # road rows: dy 1-108 is screen row 71 + dy
HY = 71                 # the last sky row
HWB = 140               # the road's half width at the foot, kerbs and all
ZK = 8192               # distance of row dy: ZK / dy
ZCAR = round(ZK / NR)   # the player's car's rear is at the foot (76)
NSIZE = 36              # sizes of the cars and signs
DATBASE = 0x010000      # the data file in the SDRAM (pages 8-127)
TBASE = 0x300000        # the road's templates: 108 rows x 16 x 1280
PANOC = 0x280000        # the mountains, four copies a byte apart
TW = 1280

LAPLEN = 32768          # units round the track
SEGLEN = 128            # 256 segments


def hw(dy):
    return dy * HWB / NR


# --- the track: (segments, curvature) -------------------------------------------
# curvature is in 1/256 pixel per row per row on the screen; + bends right
TRACK = [
    (22, 0), (14, 4), (6, 0), (10, -10), (12, 0), (16, 6), (5, 0), (9, 11),
    (18, 0), (14, -6), (7, 5), (7, -5), (10, 0), (10, -11), (9, 0), (22, 3),
    (12, 0), (12, -7), (8, 0), (8, 8), (8, -8), (0, 0)]


def track():
    used = sum(n for n, c in TRACK)
    segs = TRACK[:-1] + [(256 - used, 0)]
    assert 256 - used > 0, used
    curv = []
    for n, c in segs:
        curv += [c] * n
    # ease each bend in and out over two segments
    out = curv[:]
    for i in range(256):
        a, b = curv[i - 1], curv[(i + 1) % 256]
        if curv[i] != a or curv[i] != b:
            out[i] = round((a + 2 * curv[i] + b) / 4)
    # the signs: chevrons on the outside before a bend, billboards and trees elsewhere
    signs = []
    pos = 0
    T = {'tang09': 4, 'cpu': 5, 'nano': 6, 'left': 7, 'right': 8, 'tree': 9}
    bb = ['tang09', 'cpu', 'nano']
    k = 0
    for i, (n, c) in enumerate(segs):
        start = pos * SEGLEN
        if c != 0 and abs(c) >= 5:
            side = -1 if c > 0 else 1          # outside of the bend
            kind = 'right' if c > 0 else 'left'
            for j in range(3):
                signs.append((start - 900 + j * 450, T[kind], side * 1750))
            for j in range(1, n, 3):
                signs.append((start + j * SEGLEN, T[kind], side * 1750))
        elif c == 0 and n >= 8:
            for j in range(2, n - 2, 4):
                signs.append((start + j * SEGLEN, T[bb[k % 3]], (1750 if k % 2 else -1750)))
                k += 1
                if j % 8 == 2:
                    signs.append((start + j * SEGLEN + 260, T['tree'], (-2300 if k % 2 else 2300)))
        else:
            for j in range(0, n, 4):
                signs.append((start + j * SEGLEN + 64, T['tree'], (2300 if j % 8 else -2300)))
        pos += n
    signs = sorted(((p % LAPLEN, t, x) for p, t, x in signs), key=lambda s: s[0])
    # none on the start line itself
    signs = [s for s in signs if not (LAPLEN - 600 < s[0] or s[0] < 300)]
    return out, signs


# --- pictures into the data file ---------------------------------------------------
class Blob:
    def __init__(self):
        self.data = bytearray()

    def add(self, img):
        """img: a P image.  -> (physical address, w, h), 4-byte aligned."""
        while len(self.data) % 4:
            self.data.append(0)
        a = DATBASE + len(self.data)
        self.data += img.tobytes()
        return a, img.width, img.height


def scaled(img, k):
    s = (k + 1) / NSIZE
    w = max(1, round(img.width * s))
    h = max(1, round(img.height * s))
    return img.resize((w, h), Image.NEAREST)


def fcb(vals, per=16):
    out = []
    for i in range(0, len(vals), per):
        out.append('                FCB     ' + ','.join(str(v & 0xff) for v in vals[i:i + per]))
    return '\n'.join(out)


def fdb(vals, per=12):
    out = []
    for i in range(0, len(vals), per):
        out.append('                FDB     ' + ','.join(str(v & 0xffff) for v in vals[i:i + per]))
    return '\n'.join(out)


def a24(vals):
    """addresses, 3 bytes each"""
    b = []
    for v in vals:
        b += [v >> 16, (v >> 8) & 255, v & 255]
    return fcb(b, 15)


def build():
    os.makedirs(BUILD, exist_ok=True)
    blob = Blob()
    T = []                                  # tables.asm lines
    eq = lambda n, v: T.append('%-15s EQU     %s' % (n, v))

    # the pictures (the palette fills as they are drawn)
    pano = art.panorama()
    player = [art.car('player', s, p) for s in (0, -1, 1) for p in (0, 1)]
    boom = [art.explosion(i) for i in range(8)]
    logo = art.title_logo()
    kinds = ['yellow', 'blue', 'green', 'purple']
    cars = [art.car(k) for k in kinds]
    signs = [art.billboard(k) for k in ('tang09', 'cpu', 'nano', 'left', 'right')] + [art.tree()]

    pa = blob.add(pano)
    eq('PANSRC', '$%06X' % pa[0])
    eq('PANW', pano.width)
    eq('PANH', pano.height)
    eq('PANY', art.PAN_Y)
    eq('PANOC', '$%06X' % PANOC)
    eq('PANSZ', pano.width * pano.height)
    T.append('PANOTAB'); T.append(a24([PANOC + k * pano.width * pano.height for k in range(4)]))
    imgs = []
    pl = [blob.add(i) for i in player]
    bm = [blob.add(i) for i in boom]
    lg = blob.add(logo)
    eq('LOGOW', lg[1])
    eq('LOGOH', lg[2])
    tab = []
    for im in cars + signs:
        for k in range(NSIZE):
            tab.append(blob.add(scaled(im, k)))

    def imgtab(name, lst):
        T.append(name)
        b = []
        for a, w, h in lst:
            b += [a >> 16, (a >> 8) & 255, a & 255, w, h]
        T.append(fcb(b, 15))
    imgtab('PLAYIMG', pl)
    imgtab('BOOMIMG', bm)
    imgtab('LOGOIMG', [lg])
    imgtab('IMGTAB', tab)
    eq('NSIZE', NSIZE)
    assert len(blob.data) < (128 - 8) * 8192, len(blob.data)
    eq('DATPAGES', (len(blob.data) + 8191) // 8192)

    # the road's rows
    eq('NR', NR)
    eq('HY', HY)
    eq('ZCAR', ZCAR)
    eq('TBASE', '$%06X' % TBASE)
    zr = [0] + [round(ZK / dy) - ZCAR for dy in range(1, NR + 1)]
    sc = [0] + [round(hw(dy) * 64) for dy in range(1, NR + 1)]
    siz = [0] + [min(NSIZE - 1, max(0, round(dy * NSIZE / NR) - 1)) for dy in range(1, NR + 1)]
    radr = [0] + [TBASE + (dy - 1) * 16 * TW for dy in range(1, NR + 1)]
    hwt = [0] + [max(1, round(hw(dy))) for dy in range(1, NR + 1)]
    kwt = [0] + [max(1, round(hw(dy) * 0.10)) for dy in range(1, NR + 1)]
    lwt = [0] + [max(1, round(hw(dy) * 0.03)) if dy > 12 else 0 for dy in range(1, NR + 1)]
    gapt = [0] + [round(hw(dy) * 0.03) for dy in range(1, NR + 1)]
    thirdt = [0] + [round(hw(dy) / 3) for dy in range(1, NR + 1)]
    qwt = [0] + [max(1, round(hw(dy) * 0.1)) for dy in range(1, NR + 1)]
    T.append('ZRT'); T.append(fdb(zr))
    T.append('SCT'); T.append(fdb(sc))
    T.append('SIZT'); T.append(fcb(siz))
    T.append('RADR'); T.append(a24(radr))
    T.append('HWT'); T.append(fcb(hwt))
    T.append('KWT'); T.append(fcb(kwt))
    T.append('LWT'); T.append(fcb(lwt))
    T.append('GAPT'); T.append(fcb(gapt))
    T.append('THIRDT'); T.append(fcb(thirdt))
    T.append('QWT'); T.append(fcb(qwt))
    T.append('IDXOFF'); T.append(fdb([i * TW for i in range(16)]))
    T.append('ROWOFF'); T.append(fdb([y * 320 for y in range(180)]))
    # z (from the camera) -> row: z < 2048 by z/8, else by z/64 (0: too far)
    def dyof(z):
        if z < ZCAR:
            return NR
        d = round(ZK / z)
        return d if 1 <= d <= NR else 0
    T.append('DYA'); T.append(fcb([dyof(i * 8 + 4) for i in range(256)]))
    T.append('DYB'); T.append(fcb([dyof(i * 64 + 32) for i in range(256)]))
    # colours
    for n in ('GRASS', 'ASPH', 'KERB', 'CHK'):
        v = getattr(art, n)
        eq(n + '0', v[0])
        eq(n + '1', v[1])
    eq('LINEC', art.LINE)
    eq('SKY0', art.NAMES['sky0'])
    eq('INKC', art.INK)

    # the track
    curv, sg = track()
    eq('LAPLEN', LAPLEN)
    T.append('CURV'); T.append(fcb(curv))
    eq('NSIGN', len(sg))
    T.append('SIGNS')
    for p, t, x in sg:
        T.append('                FDB     %d' % p)
        T.append('                FCB     %d' % t)
        T.append('                FDB     %d' % (x & 0xffff))
    T.append('PALETTE'); T.append(fcb(art.palette_bytes(), 24))

    with open(os.path.join(BUILD, 'tables.asm'), 'w') as f:
        f.write('* tables.asm -- made by build.py: do not edit\n')
        f.write('\n'.join(T) + '\n')
    with open(os.path.join(BUILD, 'APEXGP.DAT'), 'wb') as f:
        f.write(blob.data)
    print('data: %d bytes, %d colours, %d signs' % (len(blob.data), len(art.PAL), len(sg)))
    r = subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'as09.py'), os.path.join(HERE, 'apexgp.asm'),
                        '-o', os.path.join(BUILD, 'APEXGP.BIN'), '-l', os.path.join(BUILD, 'apexgp.lst'),
                        '-s', os.path.join(BUILD, 'apexgp.sym')])
    if r.returncode:
        sys.exit(r.returncode)
    sym = {}
    for line in open(os.path.join(BUILD, 'apexgp.sym')):
        f = line.split()
        if len(f) >= 2:
            try:
                sym[f[0].upper()] = int(f[-1].replace('$', ''), 16)
            except ValueError:
                pass
    assert sym.get('DPEND', 0) <= 0x100, 'direct page full: %x' % sym['DPEND']
    assert sym.get('PROGEND', 0) <= 0x9000, 'the program runs into the font buffer: %x' % sym['PROGEND']
    print('program $1000-$%04X, direct page to $%02X' % (sym['PROGEND'], sym['DPEND']))


if __name__ == '__main__':
    build()
