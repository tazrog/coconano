#!/usr/bin/env python3
"""build.py -- TANK ZONE from its sources to a Disk BASIC disk.

    python3 build.py            -> build/tankzone.dsk

What goes on the disk:

  TANKZONE.BAS   RUN"TANKZONE": LOADMs the game and starts it
  TZGAME.BIN     the game itself (tz.asm and what it includes)
  TZDATA.DAT     the sounds and the reciprocal table, read by the game
                 itself into the extended memory (records: an address, 3
                 bytes, a count, 2, the bytes; a count of 0 ends it)

The extended memory, while the game runs:

  $00000  the sounds, 7867 Hz (sounds.py)
  $70000  65536 * 309 / Z for Z in eighths, as read (copied to $A000)
  $80000  every model turned to each of its angles (the game does this at
          power-up: x and z turned, y as it is, 16 bits each)
"""
import math
import os
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'gameengine'))
import fonts
import models
import sounds
from cge import disk

BUILD = os.path.join(HERE, 'build')
XSND = 0x00000
XRCP = 0x70000
XROT = 0x80000
F = 309                       # 128 / tan(22.5 degrees): a 45 degree view
VSZ = 11

# how often each model repeats as it turns (256: not at all)
AMASK = {'npyr': 63, 'wpyr': 63, 'tbox': 63, 'sbox': 63, 'saucer': 31}
PRI = {'cannon': 2, 'cannon_soft': 1, 'expl': 4, 'expl_soft': 3, 'ping': 1, 'boops': 2,
       'beeps': 3, 'bump': 2, 'saucer': 0, 'saucer_die': 2, 'missile': 0, 'fanfare': 5}
SN = {'cannon': 'SN_CANNON', 'cannon_soft': 'SN_CANNON2', 'expl': 'SN_EXPL', 'expl_soft': 'SN_EXPL2',
      'ping': 'SN_PING', 'boops': 'SN_BOOPS', 'beeps': 'SN_BEEPS', 'bump': 'SN_BUMP',
      'saucer': 'SN_SAUCER', 'saucer_die': 'SN_SAUCERD', 'missile': 'SN_MISSILE', 'fanfare': 'SN_FANFARE'}

# the gunsight, round the screen's middle (x0, y0, x1, y1)
RETIC = [(128, 76, 128, 88), (118, 76, 138, 76), (128, 104, 128, 116), (118, 116, 138, 116)]
# the windscreen broken: lines out from where it was hit, and across
CRACK = [(132, 122, 40, 60), (132, 122, 18, 150), (132, 122, 70, 191), (132, 122, 170, 191),
         (132, 122, 250, 168), (132, 122, 236, 70), (132, 122, 150, 49), (132, 122, 92, 49),
         (86, 85, 60, 120), (60, 120, 18, 150), (196, 96, 236, 70), (196, 96, 230, 120),
         (230, 120, 250, 168), (100, 157, 70, 191), (165, 160, 200, 175), (200, 175, 250, 168),
         (112, 98, 92, 49), (150, 100, 150, 49)]
STRINGS = {
    's_title': 'TANK ZONE', 's_over': 'GAME OVER',
    's_press': 'PRESS FIRE OR SPACE',
    's_keys': 'STICKS: TREADS.  KEYS: ARROWS, E D I K',
    's_copy': 'A COCO2 NANO GAME',
    's_range': 'ENEMY IN RANGE', 's_block': 'MOTION BLOCKED BY OBJECT',
    's_eleft': 'ENEMY TO LEFT', 's_eright': 'ENEMY TO RIGHT', 's_erear': 'ENEMY TO REAR',
    's_score': 'SCORE', 's_hiscore': 'HIGH SCORE',
    's_hihead': 'HIGH SCORES', 's_bonus': 'BONUS TANK AT 15000 AND 100000',
    's_great': 'GREAT SCORE', 's_enter': 'ENTER YOUR INITIALS',
    's_change': 'CHANGE LETTER WITH RIGHT STICK OR ARROWS',
    's_select': 'SELECT LETTER WITH FIRE OR SPACE',
}
# the name, in strokes on a 6 x 10 grid a letter, 8 apart (TANK ZONE)
GLYPH = {
    'T': [(0, 0, 6, 0), (3, 0, 3, 10)],
    'A': [(0, 10, 3, 0), (3, 0, 6, 10), (1, 6, 5, 6)],
    'N': [(0, 10, 0, 0), (0, 0, 6, 10), (6, 10, 6, 0)],
    'K': [(0, 0, 0, 10), (6, 0, 0, 6), (2, 4, 6, 10)],
    'Z': [(0, 0, 6, 0), (6, 0, 0, 10), (0, 10, 6, 10)],
    'O': [(0, 0, 6, 0), (6, 0, 6, 10), (6, 10, 0, 10), (0, 10, 0, 0)],
    'E': [(6, 0, 0, 0), (0, 0, 0, 10), (0, 10, 6, 10), (0, 5, 4, 5)],
}
LOGO_Y = 76
# the ten best as the table starts
HSDEF = [(30000, 'TZN'), (25000, 'NAN'), (20000, 'COC'), (17000, 'VEC'), (15000, 'TNK'),
         (12000, 'GUN'), (10000, 'ZON'), (8000, 'RAD'), (6000, 'MSL'), (4000, 'UFO')]


def logo():
    out = []
    for i, c in enumerate('TANK ZONE'):
        for x0, y0, x1, y1 in GLYPH.get(c, []):
            for dx in (0, 1) if False else (0,):
                out.append((8 * i + x0 - 35, y0 - 5, 8 * i + x1 - 35, y1 - 5))
    return out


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


def sin9():
    v = [round(127 * math.sin(2 * math.pi * i / 512)) for i in range(512)]
    return v + v[:128]


def recip():
    out = []
    for i in range(4096):
        z = i * 8 + 4
        out.append(min(65535, round(F * 65536 / z)))
    return out


def radar_bg():
    w, h = 32, 33
    pix = [[0] * w for _ in range(h)]
    cx, cy, r = 16, 16, 15
    for a in range(0, 720):
        t = math.radians(a / 2)
        x, y = round(cx + r * math.sin(t)), round(cy - r * math.cos(t))
        pix[y][x] = 1
    for side in (-1, 1):            # the view's edges, near the rim
        t = math.radians(22.5 * side)
        for rr in range(10, 15):
            pix[round(cy - rr * math.cos(t))][round(cx + rr * math.sin(t))] = 1
    pix[cy][cx] = 1
    out = []
    for y in range(h):
        for b in range(4):
            out.append(sum(0x80 >> i for i in range(8) if pix[y][b * 8 + i]))
    return out


def model_data():
    """The models' descriptors and vertex lists, and their places in XROT."""
    lines, xa = [], XROT
    sizes = {}
    for name in models.ORDER:
        v, e = models.MODELS[name]
        nv, ne = len(v), len(e)
        assert nv * 6 <= 255 and (nv - 1) * VSZ <= 255, name
        am = AMASK.get(name, 255)
        rad = max(math.hypot(x, z) for x, y, z in v)
        lines.append('MD_%s fcb $%02X,$%02X,$%02X' % (name, nv, ne, nv * 6))
        lines.append('        fcb     $%02X,$%02X,$%02X' % (xa >> 16, (xa >> 8) & 255, xa & 255))
        lines.append('        fdb     $%04X' % (int(rad) + 1))
        lines.append('        fcb     $%02X' % am)
        lines.append('        fdb     MV_%s' % name)
        lines += fcb([(k * VSZ - 128) & 255 for a, b in e for k in (a, b)])
        vl = []
        for x, y, z in v:
            x4, z4 = round(x / 8), round(z / 8)     # (eighths: up to 1016 out)
            assert -127 <= x4 <= 127 and -127 <= z4 <= 127, name
            vl += [x4 & 255, z4 & 255, (y >> 8) & 255, y & 255]
        lines.append('MV_%s' % name)
        lines += fcb(vl)
        sizes[name] = (am + 1) * nv * 6
        xa += sizes[name]
    assert xa <= 0x100000
    lines.append('MODTAB')
    lines.append('        fdb     ' + ','.join('MD_' + n for n in models.ORDER) + ',0')
    lines.append('CHMODS  fdb     ' + ','.join('MD_' + n for n in models.CHUNKS))
    return lines, xa - XROT


def write_data():
    L = ['; data.asm -- made by build.py: do not edit', '']
    L.append('SIN9')
    L += fcb(sin9())
    L.append('RCP8')
    L += fdb([0, 65535] + [65536 // d for d in range(2, 256)])
    L.append('ATAN')
    L += fdb([round(math.atan(i / 128) * 65536 / (2 * math.pi)) for i in range(129)])
    L.append('FRT')                 # n * 256 / d for n, d under 16 (n <= d)
    L += fcb([0 if d == 0 else min(255, n * 256 // d) for n in range(16) for d in range(16)])
    L.append('LMASK')
    L += fcb([0xFF >> k for k in range(8)])
    L.append('RMASK')
    L += fcb([(0xFF << (7 - k)) & 0xFF for k in range(8)])
    L.append('DOTM')
    L += fcb([(0xC0 >> k) & 0xFF for k in range(8)])
    for k, v in (('M_NV', 0), ('M_NE', 1), ('M_NV6', 2), ('M_XA', 3), ('M_RAD', 6), ('M_AMASK', 8),
                 ('M_VPTR', 9), ('M_EDGE', 11)):
        L.append('%-8s equ     %d' % (k, v))
    ml, rotsize = model_data()
    L += ml
    # the battlefield
    L.append('NFIELD  equ     %d' % len(models.FIELD))
    L.append('F_X     equ     0')
    L.append('F_Z     equ     2')
    L.append('F_MOD   equ     4')
    L.append('F_YAW   equ     6')
    L.append('F_BLK   equ     7')
    L.append('F_SHL   equ     9')
    L.append('F_SIZE  equ     11')
    L.append('FIELD')
    for t, x, z, yaw in models.FIELD:
        L.append('        fdb     $%04X,$%04X,MD_%s' % (x, z, t))
        L.append('        fcb     $%02X' % yaw)
        L.append('        fdb     $%04X,$%04X' % (models.OB_BLOCK[t], models.OB_SHELL[t]))
    # the skyline
    # sorted by where they start, then again a turn on, so that a window
    # anywhere is one run through the list; SKYB: each 32 pixels' first
    segs = sorted(models.skyline_segments())
    segs2 = ([(u0 - 1024, h0, u1 - 1024, h1) for u0, h0, u1, h1 in segs if u1 > 1024] + segs +
             [(u0 + 1024, h0, u1 + 1024, h1) for u0, h0, u1, h1 in segs])
    L.append('SKY')
    for u0, h0, u1, h1 in segs2:
        L.append('        fdb     $%04X' % u0)
        L.append('        fcb     %d' % h0)
        L.append('        fdb     $%04X' % u1)
        L.append('        fcb     %d' % h1)
    L.append('SKYEND')
    L.append('SKYB')
    for k in range(64):
        i = 0 if k == 0 else next(n for n, s in enumerate(segs2 + [(99999,)]) if s[0] >= 32 * k)
        L.append('        fdb     SKY+%d' % (6 * i))
    assert max(u1 - u0 for u0, h0, u1, h1 in segs) < 32
    L.append('VOLC_U  equ     %d' % models.VOLCANO_U)
    L.append('VOLC_H  equ     %d' % models.VOLCANO_H)
    L.append('DISH_AT equ     %d' % models.DISH_AT)
    L.append('RETIC')
    for a in RETIC:
        L += fcb(a)
    L.append('        fcb     0')
    L.append('CRACK')
    for a in CRACK:
        L += fcb(a)
    L.append('        fcb     $FF')
    L.append('LOGO_Y  equ     %d' % LOGO_Y)
    L.append('LOGO')
    for a in logo():
        L += fcb(a)
    L.append('        fcb     $80')
    L.append('HSDEF')
    for sc, nm in HSDEF:
        bcd = int('%06d' % sc, 16)
        L += fcb([bcd >> 16, (bcd >> 8) & 255, bcd & 255] + list(fonts.code(nm)))
    L.append('RADARBG')
    L += fcb(radar_bg())
    L.append('TICON')
    L += fcb([0x38, 0x3F, 0xFE, 0x82, 0x7C])
    L.append('SMALLF')
    L += fcb(fonts.small_bytes())
    L.append('SMALLR')
    L += fcb([v >> 4 for v in fonts.small_bytes()])
    L.append('BIGF')
    L += fcb(fonts.big_bytes())
    L.append('C_0     equ     %d' % fonts.CHARS.index('0'))
    # the loader's step tables: by a packed byte (signed), 4 x a nibble's step
    order = list(range(128, 256)) + list(range(128))
    sgn = lambda n: n - 16 if n >= 8 else n
    L.append('DHIB')
    L += fcb([4 * sgn(v >> 4) for v in order])
    L.append('DHI     equ     DHIB+128')
    L.append('DLOB')
    L += fcb([4 * sgn(v & 15) for v in order])
    L.append('DLO     equ     DLOB+128')
    for k, v in STRINGS.items():
        L.append(k)
        L += fcb(list(fonts.code(v)) + [0xFF])
    # the sounds
    enc = sounds.encoded()
    L.append('SNDTAB')
    a = XSND
    recs = []
    for i, (name, ch, by, loops) in enumerate(enc):
        lv = [v >> 2 for v in by]
        packed, n = pack(lv)
        L.append('%-8s equ     %d' % (SN[name], i + 1))
        L.append('        fcb     $%02X,$%02X,$%02X' % (a >> 16, (a >> 8) & 255, a & 255))
        L.append('        fdb     $%04X' % len(by))
        L.append('        fcb     %d,%d,%d' % (ch, PRI[name], int(loops)))
        recs.append((a, packed, 2))     # (the engine in the ring has the +2)
        a += n
    assert a < XRCP
    L.append('ENGW0')
    L += fcb(sounds.engine_wave(*sounds.ENGW0))
    L.append('ENGW1')
    L += fcb(sounds.engine_wave(*sounds.ENGW1))
    open(os.path.join(HERE, 'data.asm'), 'w').write('\n'.join(L) + '\n')
    return recs, rotsize


def pack(lv):
    """Levels as the loader's packed sound: the first whole, then 4-bit steps
    (-8..7), the steps followed by the levels they make (so the packing
    never drifts).  Returns the bytes and how many samples they make."""
    acc = lv[0]
    out = bytearray([acc])
    k = 1
    while k < len(lv):
        pair = []
        for j in range(2):
            t = lv[k + j] if k + j < len(lv) else acc
            d = max(-8, min(7, t - acc))
            acc += d
            pair.append(d & 15)
        out.append((pair[0] << 4) | pair[1])
        k += 2
    return bytes(out), 1 + 2 * (len(out) - 1)


def records(parts):
    """(address, bytes, format): format 0 as they are (split into pieces),
    1 or 2 a packed sound (whole)."""
    out = bytearray()
    for a, blob, fmt in parts:
        step = 0x4000 if fmt == 0 else len(blob)
        for k in range(0, len(blob), step):
            chunk = blob[k:k + step]
            out += bytes([(a + k) >> 16, ((a + k) >> 8) & 255, (a + k) & 255]) + struct.pack('>H', len(chunk))
            out += bytes([fmt]) + chunk
    out += b'\0\0\0\0\0\0'
    return bytes(out)


def assemble():
    r = subprocess.run(['lwasm', '--format=decb', '-o', os.path.join(BUILD, 'tzgame.bin'),
                        '--list=' + os.path.join(BUILD, 'tz.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, 'tz.sym'), 'tz.asm'],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        sys.exit('lwasm:\n' + (r.stderr or r.stdout)[-4000:])
    return open(os.path.join(BUILD, 'tzgame.bin'), 'rb').read()


def syms():
    out = {}
    for l in open(os.path.join(BUILD, 'tz.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


def build():
    os.makedirs(BUILD, exist_ok=True)
    recs, rotsize = write_data()
    rc = recip()
    dat = records(recs + [(XRCP, b''.join(struct.pack('>H', v) for v in rc), 0)])
    snd = sum(len(p) for a, p, f in recs)
    open(os.path.join(BUILD, 'TZDATA.DAT'), 'wb').write(dat)
    game = assemble()
    s = syms()
    assert s['dpend'] <= 0x0F00, 'the direct page is full: $%04X' % s['dpend']
    assert s['progend'] <= 0x8000, 'the game runs into $8000: $%04X' % s['progend']
    assert s['gvend'] <= 0xA000, 'gvars run into RECIP'
    d = disk.blank()
    disk.put(d, 'TZGAME', 'BIN', game, 2, False)
    disk.put(d, 'TZDATA', 'DAT', dat, 1, False)
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"TZGAME":EXEC\r'
    disk.put(d, 'TANKZONE', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'tankzone.dsk'), 'wb').write(d)
    print('game $2A00-$%04X (%d bytes), direct page to $%04X; TZDATA.DAT %d bytes (sounds packed %d); '
          'turned models %d bytes; disk build/tankzone.dsk' % (
              s['progend'], s['progend'] - 0x2A00, s["dpend"], len(dat), snd, rotsize))


if __name__ == '__main__':
    build()
