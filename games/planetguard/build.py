#!/usr/bin/env python3
"""build.py -- PLANET GUARD from its sources to a Disk BASIC disk.

    python3 build.py            -> build/planetguard.dsk

What goes on the disk:

  GUARD.BAS     RUN"GUARD": LOADMs the game and starts it
  PGGAME.BIN    the game itself (pg.asm and what it includes)
  PGDATA.DAT    what the game reads into the extended memory itself: the
                sounds, the compiled sprites, the mountains' tables (records:
                an address, 3 bytes, a count, 2, a format, 1, the bytes)
  PGSCORES.DAT  the hall of fame, a sector, written back by the game

The extended memory, while the game runs:

  $00000  the sounds, 15.7 kHz, as the ring's bytes (sounds.py)
  $F0000  the compiled sprites (copied to $9800)
  $F8000  the mountains' tables (copied to $E800)
"""
import math
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'gameengine'))
import art
import fonts
import sounds
from cge import disk

BUILD = os.path.join(HERE, 'build')
XSND = 0x00000
XSPR = 0xF0000
XHIGH = 0xF8000
SPRB = 0x9800
HIGHT = 0xE800
PTOP, GROUND = 34, 189
SCT, SCH = 2, 27
MBTOP, MBROWS = 144, 40          # the mountains' band: lines 144-183
MHI, MLO = 147, 181              # their peaks and valleys at most

# the enemies, by type (enemy.asm's OT_): frame, scanner colour (0 blue,
# 1 orange, 2 white), score
TYPES = [None,
         ('lander0', 0, 150), ('mutant0', 1, 150), ('bomber0', 2, 250),
         ('pod0', 1, 1000), ('swarm0', 1, 150), ('baiter0', 0, 200)]

VERSION = 6        # on the title, and in the disk's name: PGUARD6.DSK

STRINGS = {
    's_title': 'PLANET GUARD', 's_sub': 'DEFEND THE HUMANOIDS',
    's_press': 'FIRE OR SPACE TO START',
    's_keys1': 'STICK OR ARROWS FLY. SPACE FIRES',
    's_keys2': 'S SMART BOMB.  H HYPERSPACE',
    's_keys3': 'LEFT STICK: BOMB. PUSH UP: HYPER',
    's_swap': 'C: SWAP BLUE AND ORANGE',
    's_copy': 'A COCO2 NANO GAME.  VERSION %d' % VERSION,
    's_hof': 'HALL OF FAME', 's_p1': 'PLAYER ONE', 's_attack': 'ATTACK WAVE ',
    's_compl': 'COMPLETED', 's_bonus': 'BONUS X ', 's_over': 'GAME OVER',
    's_qual': 'YOUR SCORE HAS EARNED A PLACE', 's_hofl': 'IN THE HALL OF FAME',
    's_enter': 'ENTER YOUR INITIALS',
    's_ihelp1': 'UP AND DOWN CHANGE THE LETTER', 's_ihelp2': 'FIRE OR SPACE TAKES IT',
}
ROSTER = [('lander0', 'LANDER', '150'), ('mutant0', 'MUTANT', '150'), ('bomber0', 'BOMBER', '250'),
          ('pod0', 'POD', '1000'), ('swarm0', 'SWARMER', '150'), ('baiter0', 'BAITER', '200')]
# the hall of fame as it starts
HSDEF = [(21270, 'DRJ'), (18315, 'SAM'), (15920, 'LED'), (14285, 'PGD'), (12030, 'NAN'),
         (10115, 'COC'), (8460, 'HUM'), (6170, 'LND'), (4325, 'MUT'), (2400, 'POD')]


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


# ---------------------------------------------------------------------------
# the mountains
def mountains():
    """H[w], the mountains' line at each of the planet's 1024 columns: peaks
    and valleys joined at a slope of one line a column (a little flat at
    the turns), round the planet without a seam."""
    rnd = random.Random(1981)
    knots = []
    x, up, last = 0, True, MLO
    while x < 1024 - 30:
        if up:                          # a peak: anywhere from low to high
            h = rnd.randint(MHI, MLO - 10)
        else:                           # a valley below it
            h = rnd.randint(min(MLO, last + 5), MLO)
        knots.append((x, h))
        last = h
        x += rnd.randint(6, 20) if up else rnd.randint(4, 14)
        up = not up
    knots.append((1024, knots[0][1]))
    H = [0] * 1024
    for (xa, ha), (xb, hb) in zip(knots, knots[1:]):
        h = ha
        for w in range(xa, xb):
            H[w] = h
            if h != hb:
                h += 1 if hb > h else -1
    # no step of more than a line from a column to the next, round the planet
    # (a peak too sharp for its neighbours comes down to meet them)
    for _ in range(64):
        changed = False
        for w in list(range(1024)) + list(range(1023, -1, -1)):
            for n in (w - 1, (w + 1) % 1024):
                if H[w] > H[n] + 1:
                    H[w] = H[n] + 1
                    changed = True
        if not changed:
            break
    for w in range(1024):
        assert abs(H[w] - H[w - 1]) <= 1, w
        assert MBTOP <= H[w] < MBTOP + MBROWS
    return H


def scy(y):
    return SCT + min(SCH - 1, max(0, (y - 32) * SCH // 160))


def high_tables():
    H = mountains()
    moff = [H[w % 1024] * 32 for w in range(1024 + 128)]
    smt = []
    for j in range(128):
        blk = H[(j % 64) * 16:(j % 64) * 16 + 16]
        smt.append(scy(round(sum(blk) / 16)) * 32)
    blob = b''.join(v.to_bytes(2, 'big') for v in moff + smt)
    return blob, {'MOFF': HIGHT, 'SMT': HIGHT + 2 * len(moff)}


# ---------------------------------------------------------------------------
# the compiled sprites
def full(b):
    return all((b >> s) & 3 for s in (0, 2, 4, 6))


def sprite_asm():
    """spr.asm: SPRT (each frame's four shifts: drawing routine, rubbing-out
    routine, bytes, width, height), the routines, the bytes, and the list of
    the routines' colour operands (for the phase-B swap)."""
    L = ['; spr.asm -- made by build.py: do not edit', '        org     $%04X' % SPRB, 'SPRT']
    for name in art.ORDER:
        for s in range(4):
            rows = art.shifted(name, s)
            L.append('        fdb     D_%s_%d,E_%s_%d,B_%s_%d' % (name, s, name, s, name, s))
            L.append('        fcb     %d,%d' % (len(rows[0]), len(rows)))
    L.append('SPR_D0')
    for name in art.ORDER:
        for s in range(4):
            L.append('B_%s_%d' % (name, s))
            L += fcb([b for r in art.shifted(name, s) for b in r])
    L.append('SPR_D1')
    patches = []
    for name in art.ORDER:
        for s in range(4):
            rows = art.shifted(name, s)
            draw, erase = ['D_%s_%d' % (name, s)], ['E_%s_%d' % (name, s), '        clra']
            for r, row in enumerate(rows):
                for c, b in enumerate(row):
                    if not b:
                        continue
                    off = (r - 4) * 32 + c
                    lab = 'P%d' % len(patches)
                    patches.append(lab)
                    draw.append('%-8s lda     #$%02X' % (lab, b))
                    if not full(b):
                        draw.append('        ora     %d,x' % off)
                    draw.append('        sta     %d,x' % off)
                    erase.append('        sta     %d,x' % off)
            draw.append('        rts')
            erase.append('        rts')
            L += draw + erase
    L.append('SPR_PL')
    for k in range(0, len(patches), 8):
        L.append('        fdb     ' + ','.join(p + '+1' for p in patches[k:k + 8]))
    L.append('SPR_PN  equ     %d' % len(patches))
    L.append('SPREND')
    return '\n'.join(L) + '\n'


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


# ---------------------------------------------------------------------------
# the fonts, spread to colour pixels: a font pixel is a colour pixel (white:
# 11), painted with a colour mask by the game
def spread(bits, n):
    """The first n pixels of a font row (bits 7 down) as colour pixels."""
    v = 0
    for i in range(n):
        if bits & (0x80 >> i):
            v |= 3 << (2 * (n - 1 - i))
    return v


def smallc():
    out = []
    for b in fonts.small_bytes():
        out.append(spread(b, 3) << 2)            # 3 pixels, then a gap
    return out


def bigc():
    out = []
    for b in fonts.big_bytes():
        v = spread(b, 5) << 6                    # 5 pixels in the first of 8
        out += [(v >> 8) & 255, v & 255]
    return out


def swaptab():
    out = []
    for b in range(256):
        v = 0
        for s in (0, 2, 4, 6):
            p = (b >> s) & 3
            p = {1: 2, 2: 1}.get(p, p)
            v |= p << s
        out.append(v)
    return out


def write_data(sp, hi_syms, hilen, sprlen):
    L = ['; data.asm -- made by build.py: do not edit', '']
    for i, name in enumerate(art.ORDER):
        L.append('FR_%-8s equ     %d' % (name.upper(), i))
    for k in ('SPR_PL', 'SPR_D0', 'SPR_D1'):
        L.append('%-8s equ     $%04X' % (k, sp[k]))
    L.append('SPR_PN  equ     %d' % sp['SPR_PN'])
    L.append('SPRLEN  equ     %d' % sprlen)
    L.append('HILEN   equ     %d' % hilen)
    for k, v in hi_syms.items():
        L.append('%-8s equ     $%04X' % (k, v))
    L.append('MBTOP   equ     %d' % MBTOP)
    L.append('MBROWS  equ     %d' % MBROWS)
    L.append('OFRAME  fcb     0,' + ','.join('FR_%s' % t[0].upper() for t in TYPES[1:]))
    L.append('OW      fcb     0,' + ','.join(str(art.size(t[0])[0]) for t in TYPES[1:]) + ',0')
    L.append('OH      fcb     0,' + ','.join(str(art.size(t[0])[1]) for t in TYPES[1:]) + ',0')
    L.append('OSCOL   fcb     0,' + ','.join(str(t[1]) for t in TYPES[1:]) + ',0')
    L.append('OSCORE')
    for t in TYPES[1:]:
        L += fcb(bcd(t[2]))
    L.append('SC250')
    L += fcb(bcd(250))
    L.append('SC500')
    L += fcb(bcd(500))
    L.append('ROSTER')
    for i, (fr, nm, pts) in enumerate(ROSTER):
        L.append('        fcb     FR_%s' % fr.upper())
        L.append('        fdb     r_n%d,r_p%d' % (i, i))
    L.append('        fcb     $FF')
    for i, (fr, nm, pts) in enumerate(ROSTER):
        L.append('r_n%d' % i)
        L += fcb(list(fonts.code(nm)) + [0xFF])
        L.append('r_p%d' % i)
        L += fcb(list(fonts.code(pts)) + [0xFF])
    for k, v in STRINGS.items():
        assert len(v) <= 32, k
        L.append(k)
        L += fcb(list(fonts.code(v)) + [0xFF])
    L.append('SMALLC')
    L += fcb(smallc())
    L.append('BIGC')
    L += fcb(bigc())
    L.append('C_0     equ     %d' % fonts.CHARS.index('0'))
    L.append('PIXM    fcb     $C0,$30,$0C,$03')
    L.append('ROW32')
    L += fdb([min(y, 255) * 32 for y in range(256)])
    L.append('SCY')
    L += fcb([scy(y) for y in range(256)])
    L.append('SCRO')                 # by a line / 4: its scanner line x 32
    L += fdb([scy(4 * k) * 32 for k in range(64)])
    L.append('SXT')                  # by a scanner pixel: its byte, its mask
    sxt = []
    for k in range(64):
        sxt += [k // 4, [0xC0, 0x30, 0x0C, 0x03][k % 4]]
    L += fcb(sxt)
    L.append('SIN8')
    L += fcb([round(127 * math.sin(2 * math.pi * i / 256)) for i in range(256)])
    # an explosion's sixteen ways out: across in 4/64ths, down in 16ths
    L.append('EXD')
    ex = []
    for k in range(16):
        a = 2 * math.pi * (k + 0.5) / 16
        ex += [round(22 * math.cos(a)), round(40 * math.sin(a))]
    L += fcb(ex)
    # materializing: eight dots coming in (across in pixels, down in lines)
    L.append('MATD')
    L += fcb([12, 0, -12, 0, 6, -9, -6, -9, 6, 9, -6, 9, 0, -13, 0, 13])
    L.append('SWAPTAB')
    L += fcb(swaptab())
    # the loader's step tables: by a packed byte (signed), 4 x a nibble's step
    order = list(range(128, 256)) + list(range(128))
    L.append('DHIB')
    L += fcb([4 * sounds.STEPS[v >> 4] for v in order])
    L.append('DHI     equ     DHIB+128')
    L.append('DLOB')
    L += fcb([4 * sounds.STEPS[v & 15] for v in order])
    L.append('DLO     equ     DLOB+128')
    # the hall of fame as it starts (the disk's copy, if whole, replaces it)
    L.append('HSTAB')
    for sc, nm in HSDEF:
        L += fcb(bcd(sc) + list(fonts.code(nm)))
    L.append('hs_trk  fcb     0               ; the hall of fame on the disk: where')
    L.append('hs_sec  fcb     0')
    L.append('hs_drv  fcb     0')
    L.append('hs_err  fcb     0')
    # the sounds
    enc = sounds.encoded()
    L.append('SNDTAB')
    a = XSND
    recs = []
    for i, (name, pri, packed, ring, loops) in enumerate(enc):
        L.append('SN_%-6s equ     %d' % (name.upper(), i + 1))
        L.append('        fcb     $%02X,$%02X,$%02X' % (a >> 16, (a >> 8) & 255, a & 255))
        L.append('        fdb     $%04X' % (len(ring) // 2))
        L.append('        fcb     %d,%d,0' % (pri, int(loops)))
        recs.append((a, packed, 3))
        a += len(ring)
    assert a < XSPR
    open(os.path.join(HERE, 'data.asm'), 'w').write('\n'.join(L) + '\n')
    return recs, a


def records(parts):
    """(address, bytes, format): format 0 as they are (split into pieces),
    3 a packed sound (whole)."""
    out = bytearray()
    for a, blob, fmt in parts:
        step = 0x4000 if fmt == 0 else len(blob)
        for k in range(0, len(blob), step):
            chunk = blob[k:k + step]
            out += bytes([(a + k) >> 16, ((a + k) >> 8) & 255, (a + k) & 255]) + len(chunk).to_bytes(2, 'big')
            out += bytes([fmt]) + chunk
    out += b'\0\0\0\0\0\0'
    return bytes(out)


def scores_sector():
    """PGSCORES.DAT as the game writes it: "PGHF", the table, a sum to 0."""
    b = bytearray(256)
    b[0:4] = b'PGHF'
    k = 4
    for sc, nm in HSDEF:
        b[k:k + 6] = bytes(bcd(sc)) + fonts.code(nm)
        k += 6
    b[255] = (-sum(b[:255])) & 255
    return bytes(b)


def build():
    os.makedirs(BUILD, exist_ok=True)
    open(os.path.join(HERE, 'spr.asm'), 'w').write(sprite_asm())
    spr = lwasm('spr.asm', os.path.join(BUILD, 'spr.bin'), 'raw', os.path.join(BUILD, 'spr.sym'))
    sp = syms(os.path.join(BUILD, 'spr.sym'))
    assert SPRB + len(spr) <= 0xBC00, 'the sprites run into the variables: $%04X' % (SPRB + len(spr))
    hi, hi_syms = high_tables()
    assert HIGHT + len(hi) <= 0xF200
    recs, sndend = write_data(sp, hi_syms, len(hi), len(spr))
    dat = records(recs + [(XSPR, spr, 0), (XHIGH, hi, 0)])
    open(os.path.join(BUILD, 'PGDATA.DAT'), 'wb').write(dat)
    game = lwasm('pg.asm', os.path.join(BUILD, 'pggame.bin'), 'decb', os.path.join(BUILD, 'pg.sym'))
    s = syms(os.path.join(BUILD, 'pg.sym'))
    assert s['dpend'] <= 0x0F00, 'the direct page is full: $%04X' % s['dpend']
    assert s['progend'] <= 0x8000, 'the game runs into $8000: $%04X' % s['progend']
    assert s['VARHI'] <= 0xD000, 'the variables run into page C: $%04X' % s['VARHI']
    d = disk.blank()
    disk.put(d, 'PGGAME', 'BIN', game, 2, False)
    disk.put(d, 'PGDATA', 'DAT', dat, 1, False)
    disk.put(d, 'PGSCORES', 'DAT', scores_sector(), 1, False)
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"PGGAME":EXEC\r'
    disk.put(d, 'GUARD', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'planetguard.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'PGUARD%d.DSK' % VERSION), 'wb').write(d)
    print('game $2A00-$%04X (%d bytes), direct page to $%04X, variables to $%04X; '
          'sprites %d bytes; PGDATA.DAT %d bytes (sounds %d in the extended memory); '
          'disk build/planetguard.dsk, PGUARD%d.DSK' % (
              s['progend'], s['progend'] - 0x2A00, s['dpend'], s['VARHI'], len(spr),
              len(dat), sndend, VERSION))


if __name__ == '__main__':
    build()
