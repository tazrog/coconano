#!/usr/bin/env python3
"""build.py -- APEX from its sources to a Disk BASIC disk.

    python3 build.py            -> build/apex.dsk, and APEX<n>.DSK

What goes on the disk:

  APEX.BAS      RUN"APEX": LOADMs the game and starts it
  APEXGAME.BIN  the game itself (apex.asm and what it includes)
  APEXDATA.DAT  what the game reads into the extended memory itself
                (records: an address, 3 bytes, a count, 2, a format, 1, the
                bytes)
  APEXSCOR.DAT  the hall of fame, a sector, written back by the game

The extended memory, while the game runs:

  $00000  the masked pictures: the cars, the signs, the explosion, each at
          every size it is drawn at, each size in four places (a pixel
          apart), rows of (mask, data) byte pairs
  $E0000  the mountains, copied into RAM at PANRAM
  $F0000  the road's templates, the player's car's code and the sound's
          pages, copied into RAM at HIRAM

The screen is 128 x 96 in four colours (VDG CG3, SAM V 4: 3 KB a page), a
row two lines high.  Rows 0-39 are in colour set 1 (buff, cyan, magenta,
orange): the score lines, the sky, the mountains.  Rows 40-95 are the road,
in colour set 0 (green, yellow, blue, red).
"""
import math
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import fonts
import dsk as disk

BUILD = os.path.join(HERE, 'build')
VERSION = 1
GAME = 0x2A00
HIRAM = 0x8C00                   # the road's rows and the mountains, in RAM
XRAMI = 0xF0000                  #   (where they wait in the extended memory)
XSPR = 0x00000

# --- the road -----------------------------------------------------------------
NR = 56                          # road rows (r 1-56: screen row 39 + r)
HORIZ = 40                       # the road's first screen row
ZK = 3136                        # a row's distance: ZK / r (r 56: 56 units)
HW56 = 58                        # the road's half width at the foot, kerbs and all
RW56 = 52                        #   the asphalt's
PANROW = 20                      # the mountains' first row
PANH = 20                        #   their rows (to the horizon)
PANRAM = 0x6200                  #   in RAM (from XPAN in the extended memory)
XPAN = 0xE0000
# the colours: colour set 0 (the road), colour set 1 (the sky)
GRASS, YEL, BLUE, RED = 0, 1, 2, 3
BUFF, CYAN, MAG, ORA = 0, 1, 2, 3


def zrow(r):
    return ZK // r


def hw(r):
    return max(1, round(HW56 * r / NR))


def rw(r):
    k = round((HW56 - RW56) * r / NR)
    if r >= 3:
        k = max(1, k)
    return hw(r) - k


def cw(r):
    """the centre line's width (0: none)"""
    return 0 if r < 14 else (1 if r < 30 else (2 if r < 46 else 3))


def road_pixels(r, p):
    """the road across row r, kerb to kerb, phase p (0, 1: the stripes)"""
    h, a, c = hw(r), rw(r), cw(r)
    out = []
    for x in range(-h, h):
        d = x + 0.5
        if abs(d) >= a:
            out.append(RED if p != 1 else YEL)
        elif p == 0 and c and -(c // 2) <= x < -(c // 2) + c:
            out.append(YEL)
        else:
            out.append(BLUE)
    return out


def pack(pixels):
    out = []
    for k in range(0, len(pixels), 4):
        b = 0
        for i in range(4):
            b = (b << 2) | pixels[k + i]
        out.append(b)
    return out


def templates():
    """each row's road as bytes, in its two phases and four places: the road
    starting s pixels into its first byte, with 33 bytes of grass before it
    and after it (each template's grass after is the next one's before), so
    that any 32 bytes from its first 33 + n are a whole row, n the most
    bytes the row takes in any of the four places"""
    blob, tab = bytearray(bytes(33)), {}
    for r in range(1, NR + 1):
        for p in range(2):
            px = road_pixels(r, p)
            for s in range(4):
                row = [GRASS] * s + px
                row += [GRASS] * (-len(row) % 4)
                tab[r, p, s] = (HIRAM + len(blob) - 33, len(row) // 4)
                blob += bytes(pack(row)) + bytes(33)
    return blob, tab


# --- the mountains: 256 pixels round, PANH rows, the last at the horizon ---------
def panorama():
    rnd = random.Random(7)
    W = 256
    rows = [[CYAN] * W for _ in range(PANH)]
    # clouds
    for cx, cy, cw_ in ((30, 1, 22), (110, 3, 16), (170, 0, 26), (226, 4, 14)):
        for y in range(3):
            half = cw_ // 2 - abs(1 - y) * 4
            for x in range(cx - half, cx + half):
                rows[cy + y][x % W] = BUFF
    # far mountains (magenta, snow on the high ones), then near hills (orange)
    def ridge(peaks, x):
        h = 0.0
        for px_, ph, pw in peaks:
            d = min(abs(x - px_), W - abs(x - px_))
            h = max(h, ph - d * ph / pw)
        return h
    far = [(40, 13, 30), (92, 9, 26), (150, 16, 28), (200, 11, 24), (240, 8, 20)]
    near = [(10, 5, 30), (70, 6, 36), (128, 4, 30), (180, 6, 34), (230, 5, 28)]
    for x in range(W):
        hf = ridge(far, x) + rnd.random() * 0.6
        hn = ridge(near, x) + rnd.random() * 0.5
        for y in range(PANH):
            up = PANH - y            # rows above the horizon, 1 at the foot
            if up <= hn:
                rows[y][x] = ORA
            elif up <= hf:
                rows[y][x] = BUFF if up > hf - 2.2 and hf > 9 else MAG
    # the row at the horizon: orange all along
    rows[-1] = [ORA] * W
    blob = bytearray()
    for s in range(4):
        for y in range(PANH):
            px = [rows[y][(x + s) % W] for x in range(W + 128)]
            blob += bytes(pack(px))      # 96 bytes: 64 round, then 32 again
    return blob


# --- the pictures ---------------------------------------------------------------
COL = {'g': 0, 'y': 1, 'b': 2, 'r': 3, '.': None}


def mirror(half):
    return [h + h[::-1] for h in half]


def double(rows):
    out = []
    for r in rows:
        rr = ''.join(c + c for c in r)
        out += [rr, rr]
    return out


PCAR = double(mirror([
    '...yyyyyyyy',
    '...rrrrrrrr',
    '.......y..y',
    'rrrr...yrrr',
    'yyyy..yrrrr',
    'rrrr.yrrrrr',
    'yyyy.yrrryy',
    'rrrr.yrrrrr',
    'yyyy..yyyyy',
]))
OCAR = [r.translate(str.maketrans('yr', 'ry')) for r in PCAR]


def sign(word):
    W, H = 28, 16
    rows = [['.'] * W for _ in range(H)]
    for y in range(11):
        for x in range(W):
            rows[y][x] = 'r' if y in (0, 10) or x in (0, W - 1) else 'y'
    x0 = 1 + (26 - (len(word) * 4 - 1)) // 2
    for k, ch in enumerate(word):
        for yy, line in enumerate(fonts.SMALL[ch]):
            for xx, c in enumerate(line):
                if c == '#':
                    rows[3 + yy][x0 + 4 * k + xx] = 'r'
    for y in range(11, H):
        for x in (5, 6, 21, 22):
            rows[y][x] = 'r'
    return double([''.join(r) for r in rows])


def boom(seed, rad):
    rnd = random.Random(seed)
    W, H = 22, 9
    rows = []
    for y in range(H):
        line = ''
        for x in range(W):
            dx, dy = (x - 10.5) / 11, (y - 6) / 6
            d = math.hypot(dx, dy) + rnd.random() * 0.35
            line += 'y' if d < rad * 0.45 else ('r' if d < rad else '.')
        rows.append(line)
    return double(rows)


# the kinds, as the game numbers them: sized ones (drawn at the size of the
# row they stand on) and the ones only ever drawn at the foot
KINDS = [('car', OCAR, True), ('sign1', sign('APEX'), True), ('sign2', sign('NANO'), True),
         ('pcar', PCAR, False), ('boom1', boom(1, 0.95), False), ('boom2', boom(2, 1.1), False)]
SIZER = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 18, 20, 23, 26, 29, 32, 36, 40, 44, 48, 52, 56]
SZIDX = [0] + [max(i for i, s in enumerate(SIZER) if s <= r) for r in range(1, NR + 1)]


def scale(rows, r):
    H, W = len(rows), len(rows[0])
    w, h = max(1, round(W * r / NR)), max(1, round(H * r / NR))
    return [[rows[min(H - 1, int((y + 0.5) * H / h))][min(W - 1, int((x + 0.5) * W / w))]
             for x in range(w)] for y in range(h)]


def masked(img, s):
    """rows of (mask, data) pairs, the picture s pixels into its first byte"""
    w = len(img[0])
    nb = (w + s + 3) // 4
    out = bytearray()
    for row in img:
        px = [None] * s + [COL[c] for c in row] + [None] * (nb * 4 - s - w)
        for k in range(0, nb * 4, 4):
            m = d = 0
            for p in px[k:k + 4]:
                m = (m << 2) | (3 if p is None else 0)
                d = (d << 2) | (0 if p is None else p)
            out += bytes([m, d])
    return nb, out


def sprites():
    """the masked pictures into the extended memory; their records"""
    blob, recs, kbase = bytearray(), [], []
    for name, rows, sized in KINDS:
        kbase.append(len(recs))
        for r in (SIZER if sized else [NR]):
            img = scale(rows, r)
            rec = [len(img[0]), len(img)]
            nbs, adrs = [], []
            for s in range(4):
                nb, b = masked(img, s)
                nbs.append(nb)
                adrs.append(XSPR + len(blob))
                blob += b
            recs.append(rec + nbs + [a for ad in adrs for a in ((ad >> 16) & 255, (ad >> 8) & 255, ad & 255)])
    return blob, recs, kbase


def compiled(name, img, left):
    """a picture as code: draws it with X at the page's row its top is on,
    left pixel `left` (the player's car never moves across).  Opaque bytes
    are stored (two at a time where they can be), part ones masked in, the
    empty ones left alone; X moves down 4 rows at a time so every offset
    fits in a byte."""
    s, col0 = left & 3, left >> 2
    nb, data = masked(img, s)
    out = [name]
    for y in range(len(img)):
        if y and y % 4 == 0:
            out.append('        leax    128,x')
        row = [(data[2 * (y * nb + k)], data[2 * (y * nb + k) + 1]) for k in range(nb)]
        k = 0
        while k < nb:
            m, d = row[k]
            off = (y % 4) * 32 + col0 + k
            if m == 0 and k + 1 < nb and row[k + 1][0] == 0:
                out.append('        ldd     #$%02X%02X' % (d, row[k + 1][1]))
                out.append('        std     %d,x' % off)
                k += 2
                continue
            if m == 0:
                out.append('        lda     #$%02X' % d)
                out.append('        sta     %d,x' % off)
            elif m != 0xFF:
                out.append('        lda     %d,x' % off)
                out.append('        anda    #$%02X' % m)
                out.append('        ora     #$%02X' % d)
                out.append('        sta     %d,x' % off)
            k += 1
    out.append('        rts')
    return out


# --- the track: 65536 units round, the start line at 0 -------------------------------
# (length, curvature): curvature in 1/128 pixel a row a row, + right
TRACK = [(7000, 0), (5000, 4), (3000, 0), (3500, -6), (4000, 3), (6000, 0), (3000, 9),
         (2500, 0), (3000, -5), (4000, -3), (4000, 0), (2500, 7), (2500, -7), (3000, 0),
         (5000, 5), (None, 0)]
RAMP = 600


def track():
    trk = TRACK[:-1] + [(65536 - sum(l for l, c in TRACK[:-1]), 0)]
    segs = []
    for l, c in trk:
        if c == 0:
            segs.append((l, 0))
            continue
        steps = [round(c * k / 3) or (1 if c > 0 else -1) for k in (1, 2)]
        segs += [(RAMP // 2, steps[0]), (RAMP // 2, steps[1]), (l - 2 * RAMP, c),
                 (RAMP // 2, steps[1]), (RAMP // 2, steps[0])]
    assert sum(l for l, c in segs) == 65536
    # the signs: along the straights each side in turn, on the outside of
    # the bends
    signs, z, k = [], 0, 0
    for l, c in trk:
        if c == 0:
            for d in range(400, l - 300, 1100):
                signs.append((z + d, k & 1, k % 3 == 2))
                k += 1
        else:
            for d in range(300, l, 650):
                signs.append((z + d, 0 if c > 0 else 1, k % 2 == 0))
                k += 1
        z += l
    return segs, signs


# --- the sound -------------------------------------------------------------------
# The interrupt plays a 256-byte page over and over, a sample a line (61.4
# Hz round); the game picks the page.  A page of k periods sounds at k x
# 61.4 Hz.  Each sample is its level x 4 + 2.
ENG, SIL = 30, 31                # an effect's step: the engine's own page; silence


def sound_pages():
    """the pages by code: 1-14 the engine's pulse (a third high) at k
    periods; 16-19 noise, loud to soft; 31 silence"""
    pages = {SIL: [32] * 256}
    for k in range(1, 15):
        pages[k] = [40 if (i * k) % 256 < 85 else 28 for i in range(256)]
    rnd = random.Random(5)
    for n, amp in enumerate((15, 15, 9, 5)):
        pages[16 + n] = [32 + rnd.randint(-amp, amp) for i in range(256)]
    return pages


# effects: steps of (page code, fields)
FX = [('beepl', [(7, 20)]),
      ('beeph', [(14, 40)]),
      ('crash', [(16, 1), (17, 1)] * 10 + [(17, 1), (18, 1)] * 10 + [(18, 1), (19, 1)] * 15),
      ('squeal', [(8, 1), (ENG, 1), (9, 1), (ENG, 1)]),
      ('offrd', [(19, 1), (ENG, 1), (19, 1), (ENG, 1)]),
      ('pass', [(10, 2), (12, 2), (14, 3)]),
      ('lap', [(12, 6), (14, 6), (12, 6), (14, 12)]),
      ('shift', [(18, 2), (ENG, 1), (19, 2)])]


# --- the asm side ----------------------------------------------------------------
def fcb(vals, per=16):
    out = []
    vals = list(vals)
    for k in range(0, len(vals), per):
        out.append('        fcb     ' + ','.join('$%02X' % (v & 255) for v in vals[k:k + per]))
    return out


def fdb(vals, per=8):
    out = []
    vals = list(vals)
    for k in range(0, len(vals), per):
        out.append('        fdb     ' + ','.join('$%04X' % (v & 0xFFFF) for v in vals[k:k + per]))
    return out


def bcd(n, digits=6):
    v = int('%0*d' % (digits, n), 16)
    return [(v >> 16) & 255, (v >> 8) & 255, v & 255]


STRINGS = {
    's_t1': 'APEX GRAND PRIX', 's_top': 'TOP',
    's_press1': 'PRESS SPACE', 's_press2': 'OR FIRE',
    's_prep': 'PREPARE TO', 's_qual': 'QUALIFY', 's_race': 'RACE',
    's_qd': 'QUALIFIED', 's_pos': 'POSITION', 's_notq': 'NOT QUALIFIED',
    's_ext': 'EXTENDED PLAY', 's_final': 'FINAL LAP', 's_fin': 'FINISHED',
    's_bonus': 'BONUS', 's_over': 'GAME OVER', 's_timeup': 'TIME UP',
    's_go': 'GO!', 's_time': 'TIME', 's_lap': 'LAP', 's_km': 'KM',
    's_lo': 'LO', 's_hi': 'HI', 's_n1': '1', 's_n2': '2', 's_n3': '3',
    's_hof': 'BEST DRIVERS', 's_great': 'A NEW RECORD', 's_enter': 'YOUR INITIALS',
    's_ih1': 'LEFT RIGHT', 's_ih2': 'SPACE TAKES IT', 's_hofp': 'PRESS SPACE  V%d' % VERSION,
}
HSDEF = [(40000, 'APX'), (32000, 'KON'), (26000, 'GPX'), (20000, 'NAN'), (15000, 'COC'),
         (11000, 'RAC'), (7000, 'LAP'), (3000, 'PIT')]


def write_data(tab, recs, kbase, panadr, pgadr, codehi):
    D = ['; data.asm -- made by build.py: do not edit']
    D.append('NR      equ     %d' % NR)
    D.append('HORIZ   equ     %d' % HORIZ)
    D.append('PANROW  equ     %d' % PANROW)
    D.append('PANH    equ     %d' % PANH)
    D.append('ZNEAR   equ     %d' % zrow(NR))
    D.append('ZFAR    equ     %d' % zrow(1))
    # each road row: half width, the step in distance from the row below,
    # its distance, (64 - half width) x 128, the last start of a whole row
    # in its templates (32 + the most bytes), the templates' addresses (2
    # phases x 4 places, each 32 bytes of grass before its road), and
    # (filled in as it is drawn) the road's place across
    D.append('ROWI')
    for r in range(0, NR + 1):
        if r == 0:
            D += fcb([0] * 26)
            continue
        dz = zrow(r) - (zrow(r + 1) if r < NR else 0)
        k = ((64 - hw(r)) * 128) & 0xFFFF
        v = [hw(r), dz >> 8, dz & 255, zrow(r) >> 8, zrow(r) & 255, k >> 8, k & 255]
        v += [32 + max(tab[r, 0, s][1] for s in range(4))]
        for p in range(2):
            for s in range(4):
                a_ = tab[r, p, s][0] + 1
                v += [a_ >> 8, a_ & 255]
        v += [0, 0]
        D += fcb(v)
    # distance to a row: near (to 1024, by 4s), far (1024-3135, by 16s)
    def rof(dz):
        if dz < zrow(NR):
            return 0
        return max(1, min(NR, round(ZK / dz)))
    D.append('RTABN')
    D += fcb([rof(4 * i + 2) for i in range(256)])
    D.append('RTABF')
    D += fcb([rof(1024 + 16 * i + 8) if 1024 + 16 * i < zrow(1) else 0 for i in range(132)])
    D.append('SZIDX')
    D += fcb(SZIDX)
    D.append('SPREC')
    for rc in recs:
        D += fcb(rc)
    D.append('KBASE   fdb     ' + ','.join('SPREC+%d' % (18 * k) for k in kbase))
    D.append('KSIZED')
    D += fcb([1 if s else 0 for n, rr, s in KINDS])
    for k, (n, rr, s) in enumerate(KINDS):
        D.append('K_%-6s equ     %d' % (n.upper(), k))
    segs, signs = track()
    D.append('SEGTAB')
    for l, c in segs:
        D += fcb([l >> 8, l & 255, c])
    D.append('SEGEND')
    D.append('SEGLAST equ     SEGEND-3')
    D.append('SIGNS')
    for z, side, k2 in signs:
        D += fcb([z >> 8, z & 255, side | (2 if k2 else 0)])
    D.append('SIGNEND')
    # the mountains: each place's rows
    D.append('PANA    fdb     ' + ','.join('$%04X' % a for a in panadr))
    D.append('PANRAM  equ     $%04X' % PANRAM)
    D.append('PCARC   equ     $%04X' % codehi)
    D.append('PCARH   equ     %d' % len(PCAR))
    D.append('PANEND  equ     $%04X' % (PANRAM + 4 * PANH * 96))
    D.append('XPAN    equ     $%05X' % XPAN)
    # the engine: its page (x 16) by its revs (0-63): 2 at rest to 14
    D.append('KTAB')
    D += fcb([round(16 * (2 + 12 * k / 63)) for k in range(64)])
    # revs by speed (v/64), in each gear
    D.append('RPML')
    D += fcb([min(63, round(v * 64 * 63 / 2720)) for v in range(80)])
    D.append('RPMH')
    D += fcb([min(63, round(v * 64 * 63 / 4800)) for v in range(80)])
    # squares, for the drift (v/256 squared)
    D.append('VSQ')
    D += fdb([v * v for v in range(20)])
    # steering's strength by speed (v/256)
    D.append('STEERK')
    D += fcb([0, 1, 1, 2, 2, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4])
    # the effects: their steps (page code, fields), $FF the end
    D.append('ENG     equ     %d' % ENG)
    D.append('SIL     equ     %d' % SIL)
    for k, f in enumerate(FX):
        D.append('FX_%-6s equ     %d' % (f[0].upper(), k + 1))
    D.append('FXTAB   fdb     ' + ','.join('fx_' + n for n, st in FX))
    for n, st in FX:
        D.append('fx_' + n)
        D += fcb([v for s in st for v in s] + [0xFF])
    # the pages by code
    D.append('PGTAB')
    D += fcb([pgadr.get(c, pgadr[SIL]) >> 8 for c in range(32)])
    # the font: 5 x 7, a byte a row (bits 7-3), and a nibble as 4 pixels
    D.append('BIGF')
    D += fcb(fonts.big_bytes())
    D.append('EXPN')
    D += fcb([sum(3 << (6 - 2 * i) for i in range(4) if n & (8 >> i)) for n in range(16)])
    D.append('C_0     equ     %d' % fonts.CHARS.index('0'))
    D.append('C_SP    equ     0')
    D.append('C_SL    equ     %d' % fonts.CHARS.index('/'))
    D.append('C_A     equ     1')
    for k, v in STRINGS.items():
        assert len(v) <= 16, k
        D.append(k)
        D += fcb(list(fonts.code(v)) + [0xFF])
    D.append('s_save  fcc     "SAVING THE HALL OF FAME..."')
    D.append('        fcb     0')
    D.append('HSTAB')
    for sc, nm in HSDEF:
        D += fcb(bcd(sc) + list(fonts.code(nm)))
    D.append('hs_trk  fcb     0')
    D.append('hs_sec  fcb     0')
    D.append('hs_drv  fcb     0')
    D.append('hs_err  fcb     0')
    # the bands, for the HS interrupt's split: from the field sync (seen on
    # line 192), the top band's mode and the lines to the first edge; then
    # at the edge the next mode and the lines to where it looks for the
    # sync again; then 0
    FSLINE, FSWAIT, EDGE = 192, 189, 2 * HORIZ
    D.append('SPLTAB')
    D += fcb([0xC8, 262 - FSLINE + EDGE - 1, 0xC0, FSWAIT + 1 - EDGE])
    D.append('SPLEND  fcb     0')
    D.append('ALLS0')
    D += fcb([0xC0, 262 - FSLINE + EDGE - 1, 0xC0, FSWAIT + 1 - EDGE, 0])
    open(os.path.join(HERE, 'data.asm'), 'w').write('\n'.join(D) + '\n')


def records(parts):
    out = bytearray()
    for a, blob, fmt in parts:
        step = 0x4000
        for k in range(0, len(blob), step):
            chunk = blob[k:k + step]
            out += bytes([(a + k) >> 16, ((a + k) >> 8) & 255, (a + k) & 255]) + len(chunk).to_bytes(2, 'big')
            out += bytes([fmt]) + chunk
    out += b'\0\0\0\0\0\0'
    return bytes(out)


def lwasm(src, out, fmt, sym):
    r = subprocess.run(['lwasm', '--format=' + fmt, '-o', out, '--list=' + out + '.lst',
                        '--symbol-dump=' + sym, src], cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        sys.exit('lwasm %s:\n%s' % (src, (r.stderr or r.stdout)[-4000:]))
    return open(out, 'rb').read()


def syms(path):
    out = {}
    for l in open(path):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


def scores_sector():
    b = bytearray(256)
    b[0:4] = b'APHF'
    k = 4
    for sc, nm in HSDEF:
        b[k:k + 6] = bytes(bcd(sc)) + fonts.code(nm)
        k += 6
    b[255] = (-sum(b[:255])) & 255
    return bytes(b)


def build():
    os.makedirs(BUILD, exist_ok=True)
    hi, tab = templates()
    codehi = HIRAM + len(hi)
    src = ['; pcar.asm -- made by build.py: do not edit', '        org     $%04X' % codehi]
    src += compiled('pcarc', scale(PCAR, NR), 64 - len(PCAR[0]) // 2)
    open(os.path.join(BUILD, 'pcar.asm'), 'w').write('\n'.join(src) + '\n')
    code = lwasm(os.path.join(BUILD, 'pcar.asm'), os.path.join(BUILD, 'pcar.bin'), 'raw',
                 os.path.join(BUILD, 'pcar.sym'))
    hi += code
    hi += bytes(-(HIRAM + len(hi)) % 256)          # the sound's pages, each on a page
    pgadr = {}
    for c, pg in sorted(sound_pages().items()):
        pgadr[c] = HIRAM + len(hi)
        hi += bytes(4 * v + 2 for v in pg)
    pan = panorama()
    panadr = [PANRAM + s * PANH * 96 for s in range(4)]
    hiend = HIRAM + len(hi)
    spr, recs, kbase = sprites()
    write_data(tab, recs, kbase, panadr, pgadr, codehi)
    open(os.path.join(HERE, 'config.asm'), 'w').write(
        '; config.asm -- made by build.py: do not edit\nVERSION equ     %d\nHIEND   equ     $%04X\n' % (VERSION, hiend))
    dat = records([(XSPR, spr, 0), (XRAMI, bytes(hi), 0), (XPAN, bytes(pan), 0)])
    open(os.path.join(BUILD, 'APEXDATA.DAT'), 'wb').write(dat)
    game = lwasm('apex.asm', os.path.join(BUILD, 'apexgame.bin'), 'decb', os.path.join(BUILD, 'apex.sym'))
    s = syms(os.path.join(BUILD, 'apex.sym'))
    assert s['dpend'] <= 0x0F00, 'the direct page is full: $%04X' % s['dpend']
    assert s['progend'] <= PANRAM, 'the game runs into the mountains: $%04X' % s['progend']
    assert hiend <= s['VARLO'], 'the road rows run into the variables: $%04X' % hiend
    assert s['VARHI'] <= 0xFF00, 'the variables run past $FEFF'
    d = disk.blank()
    disk.put(d, 'APEXGAME', 'BIN', game, 2, False)
    disk.put(d, 'APEXDATA', 'DAT', dat, 1, False)
    disk.put(d, 'APEXSCOR', 'DAT', scores_sector(), 1, False)
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"APEXGAME":EXEC\r'
    disk.put(d, 'APEX', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'apex.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'APEX%d.DSK' % VERSION), 'wb').write(d)
    print('game $2A00-$%04X (%d bytes), direct page to $%04X; road rows, the car, the sound %d bytes '
          '($%04X-$%04X); variables $%04X-$%04X; pictures %d bytes; APEXDATA.DAT %d bytes' % (
              s['progend'], s['progend'] - GAME, s['dpend'], len(hi), HIRAM, hiend,
              s['VARLO'], s['VARHI'], len(spr), len(dat)))


if __name__ == '__main__':
    build()
