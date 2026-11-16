#!/usr/bin/env python3
"""build.py -- SWARM from its sources to a Disk BASIC disk.

    python3 build.py            -> build/swarm.dsk, SWARM<n>.DSK

What goes on the disk:

  SWARM.BAS     RUN"SWARM": LOADMs the game and starts it
  SWGAME.BIN    the game itself (sw.asm and what it includes)
  SWDATA.DAT    what the game reads into the extended memory itself: the
                sounds, the compiled sprites, the turned aliens and the
                explosions (records: an address, 3 bytes, a count, 2, a
                format, 1, the bytes)
  SWSCORES.DAT  the hall of fame, a sector, written back by the game

The extended memory, while the game runs:

  $00000  the sounds, 15.7 kHz, as the ring's bytes (sounds.py)
  $E0000  the turned aliens and the explosions, as bytes, phase A
  $E8000  the same with blue and orange swapped, phase B
  $F0000  the compiled sprites (copied to $9800)
  $F8000  the hum's eight pages (copied to $C600)
"""
import math
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import art
import fonts
import sounds
import dsk as disk

BUILD = os.path.join(HERE, 'build')
XSND = 0x00000
XBLT = 0xE0000
XBLTB = 0xE8000
XSPR = 0xF0000
XHUM = 0xF8000                  # the hum's pages (copied to $C600)
HUMP = 0xC600
SPRB = 0x9800
SPREND_MAX = HUMP

VERSION = 1        # on the title, and in the disk's name: SWARM1.DSK

STRINGS = {
    's_title': 'SWARM', 's_sub': 'MISSION: DESTROY THE SWARM',
    's_table': '- SCORE ADVANCE TABLE -', 's_convoy': 'CONVOY  CHARGER',
    's_press': 'FIRE OR SPACE TO START',
    's_keys1': 'ARROWS/STICK MOVE. SPACE FIRES',
    's_swap': 'C: SWAP BLUE AND ORANGE',
    's_copy': 'A COCO2 NANO GAME.  VERSION %d' % VERSION,
    's_bonus': 'BONUS SHIP FOR 7000 PTS',
    's_hof': 'HALL OF FAME', 's_p1': 'PLAYER ONE', 's_ready': 'READY',
    's_over': 'GAME OVER', 's_1up': '1UP', 's_high': 'HIGH SCORE',
    's_qual': 'YOUR SCORE HAS EARNED A PLACE', 's_hofl': 'IN THE HALL OF FAME',
    's_enter': 'ENTER YOUR INITIALS',
    's_ihelp1': 'UP AND DOWN CHANGE THE LETTER', 's_ihelp2': 'FIRE OR SPACE TAKES IT',
}
# the score table on the title: kind, in the convoy, charging
ROSTER = [(0, '60', '150'), (1, '50', '100'), (2, '40', '80'), (3, '30', '60')]
# what an alien is worth: in the convoy, and diving (the flagship's own
# dive is 150, 200, 300 or 800 by its escorts: see game.asm)
SC_CONVOY = [60, 50, 40, 30]
SC_DIVE = [150, 100, 80, 60]
FLAGPTS = [150, 200, 300, 800]
# the hall of fame as it starts
HSDEF = [(10000, 'SWM'), (8650, 'NAN'), (7300, 'COC'), (6120, 'DRV'), (5040, 'FLG'),
         (4180, 'ESC'), (3260, 'HRN'), (2410, 'EMS'), (1580, 'DRN'), (900, 'CVY')]

# the convoy: six rows of ten, the kind in each (None: no alien there)
LAYOUT = [[None, None, None, 0, None, None, 0, None, None, None],
          [None, None, 1, 1, 1, 1, 1, 1, None, None],
          [None, 2, 2, 2, 2, 2, 2, 2, 2, None],
          [3] * 10, [3] * 10, [3] * 10]
NSTAR = 40
PTOP, PBOT = 16, 184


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


def swapb(b):
    v = 0
    for s in (0, 2, 4, 6):
        p = (b >> s) & 3
        v |= {1: 2, 2: 1}.get(p, p) << s
    return v


# ---------------------------------------------------------------------------
# the compiled sprites
def full(b):
    return all((b >> s) & 3 for s in (0, 2, 4, 6))


def sprite_asm():
    """spr.asm: SPRT (each frame's four shifts: drawing routine, rubbing-out
    routine, bytes, width, height), the routines, the bytes, and the list of
    the routines' colour operands (for the phase-B swap).  X points at a
    frame's fifth line, so 8-bit offsets reach all eight."""
    L = ['; spr.asm -- made by build.py: do not edit', '        org     $%04X' % SPRB, 'SPRT']
    for name in art.ORDER:
        rows0 = art.COMPILED[name]
        assert len(rows0) <= 8, name
        for s in range(4):
            rows = art.shifted(rows0, s)
            L.append('        fdb     D_%s_%d,E_%s_%d,B_%s_%d' % (name, s, name, s, name, s))
            L.append('        fcb     %d,%d' % (len(rows[0]), len(rows)))
    L.append('SPR_D0')
    for name in art.ORDER:
        for s in range(4):
            L.append('B_%s_%d' % (name, s))
            L += fcb([b for r in art.shifted(art.COMPILED[name], s) for b in r])
    L.append('SPR_D1')
    patches = []
    for name in art.ORDER:
        for s in range(4):
            rows = art.shifted(art.COMPILED[name], s)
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


# ---------------------------------------------------------------------------
# the turned aliens and the explosions: bytes in the extended memory
def blit_frames():
    """[(name, rows, dx, dy)]: dx, dy where the rows' top-left is from the
    thing's middle (colour pixels, lines)."""
    out = []
    for k in range(4):
        for a in range(16):
            rows, dx, dy = art.turned(k, a)
            out.append(('turn%d_%d' % (k, a), rows, dx, dy))
    for i, f in enumerate(art.ABOOM):
        out.append(('aboom%d' % i, f, -(len(f[0]) // 2), -(len(f) // 2)))
    for i, f in enumerate(art.PBOOM):
        out.append(('pboom%d' % i, f, -(len(f[0]) // 2), -(len(f) // 2)))
    return out


def blit_data():
    """The bytes (phase A) and XFT: for each frame and shift, its offset
    in the bank (2), width in bytes, height, dx, dy (each a byte)."""
    blob = bytearray()
    xft = []
    for name, rows, dx, dy in blit_frames():
        for s in range(4):
            b = art.shifted(rows, s)
            xft.append((len(blob), len(b[0]), len(b), dx, dy))
            blob += bytes(v for r in b for v in r)
    assert len(blob) < 0x8000
    return bytes(blob), xft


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
    v = 0
    for i in range(n):
        if bits & (0x80 >> i):
            v |= 3 << (2 * (n - 1 - i))
    return v


def smallc():
    return [spread(b, 3) << 2 for b in fonts.small_bytes()]


def bigc():
    out = []
    for b in fonts.big_bytes():
        v = spread(b, 5) << 6
        out += [(v >> 8) & 255, v & 255]
    return out


def stars():
    """NSTAR stars: across (colour pixel), down (0-167, the playfield's
    line less PTOP), colour (0 blue, 1 orange, 2 white), a twinkle group
    (0-3), and two bytes the game fills in (its byte across, its mask)."""
    rnd = random.Random(1979)
    out = []
    for i in range(NSTAR):
        out += [rnd.randrange(128), rnd.randrange(PBOT - PTOP), rnd.choice([0, 1, 2, 2]),
                rnd.randrange(4), 0, 0]
    return out


def write_data(sp, sprlen, xft):
    L = ['; data.asm -- made by build.py: do not edit', '']
    for i, name in enumerate(art.ORDER):
        L.append('FR_%-8s equ     %d' % (name.upper(), i))
    for k in ('SPR_PL', 'SPR_D0', 'SPR_D1'):
        L.append('%-8s equ     $%04X' % (k, sp[k]))
    L.append('SPR_PN  equ     %d' % sp['SPR_PN'])
    L.append('SPRLEN  equ     %d' % sprlen)
    names = [f[0] for f in blit_frames()]
    L.append('XF_TURN equ     %d' % names.index('turn0_0'))
    L.append('XF_ABOOM equ    %d' % names.index('aboom0'))
    L.append('XF_PBOOM equ    %d' % names.index('pboom0'))
    L.append('XFT')
    for off, w, h, dx, dy in xft:
        L.append('        fdb     $%04X' % off)
        L += fcb([w, h, dx, dy])
    # the convoy
    L.append('FLAYOUT')
    L += fcb([0 if k is None else k + 1 for row in LAYOUT for k in row])
    L.append('SCCON')
    for v in SC_CONVOY:
        L += fcb(bcd(v))
    L.append('SCDIV')
    for v in SC_DIVE:
        L += fcb(bcd(v))
    L.append('FLAGPT')
    for v in FLAGPTS:
        L += fcb(bcd(v))
    L.append('ROSTER')
    for i, (k, a, b) in enumerate(ROSTER):
        L.append('        fcb     FR_K%d1' % k)
        L.append('        fdb     r_a%d,r_b%d' % (i, i))
    L.append('        fcb     $FF')
    for i, (k, a, b) in enumerate(ROSTER):
        L.append('r_a%d' % i)
        L += fcb(list(fonts.code(a)) + [0xFF])
        L.append('r_b%d' % i)
        L += fcb(list(fonts.code(b)) + [0xFF])
    for i, v in enumerate(FLAGPTS):
        L.append('p_%d' % i)
        L += fcb(list(fonts.code(str(v))) + [0xFF])
    L.append('PTSTR   fdb     ' + ','.join('p_%d' % i for i in range(len(FLAGPTS))))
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
    # sine, signed, 256 to a turn, amplitude 127
    L.append('SIN8')
    L += fcb([round(127 * math.sin(2 * math.pi * i / 256)) for i in range(256)])
    L.append('STARS')
    L += fcb(stars())
    L.append('NSTAR   equ     %d' % NSTAR)
    L.append('SWAPTAB')
    L += fcb([swapb(b) for b in range(256)])
    # the loader's step tables: by a packed byte (signed), 4 x a nibble's step
    order = list(range(128, 256)) + list(range(128))
    L.append('DHIB')
    L += fcb([4 * sounds.STEPS[v >> 4] for v in order])
    L.append('DHI     equ     DHIB+128')
    L.append('DLOB')
    L += fcb([4 * sounds.STEPS[v & 15] for v in order])
    L.append('DLO     equ     DLOB+128')
    L.append('HSTAB')
    for sc, nm in HSDEF:
        L += fcb(bcd(sc) + list(fonts.code(nm)))
    L.append('hs_trk  fcb     0               ; the hall of fame on the disk: where')
    L.append('hs_sec  fcb     0')
    L.append('hs_drv  fcb     0')
    L.append('hs_err  fcb     0')
    enc = sounds.encoded()
    L.append('HUMP    equ     $%04X' % HUMP)
    L.append('HUMLEN  equ     %d' % len(sounds.hum_pages()))
    L.append('THROB1')
    L += fcb([(HUMP >> 8) + v for v in sounds.THROB1])
    L.append('THROB1L equ     %d' % len(sounds.THROB1))
    L.append('THROB2')
    L += fcb([(HUMP >> 8) + 4 + v for v in sounds.THROB2])
    L.append('THROB2L equ     %d' % len(sounds.THROB2))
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
    assert a < XBLT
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
    """SWSCORES.DAT as the game writes it: "SWHF", the table, a sum to 0."""
    b = bytearray(256)
    b[0:4] = b'SWHF'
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
    assert SPRB + len(spr) <= SPREND_MAX, 'the sprites run past $%04X: $%04X' % (
        SPREND_MAX, SPRB + len(spr))
    blob, xft = blit_data()
    blob_b = bytes(swapb(v) for v in blob)
    recs, sndend = write_data(sp, len(spr), xft)
    dat = records(recs + [(XSPR, spr, 0), (XBLT, blob, 0), (XBLTB, blob_b, 0),
                          (XHUM, sounds.hum_pages(), 0)])
    open(os.path.join(BUILD, 'SWDATA.DAT'), 'wb').write(dat)
    game = lwasm('sw.asm', os.path.join(BUILD, 'swgame.bin'), 'decb', os.path.join(BUILD, 'sw.sym'))
    s = syms(os.path.join(BUILD, 'sw.sym'))
    assert s['dpend'] <= 0x0F00, 'the direct page is full: $%04X' % s['dpend']
    assert s['progend'] <= 0x8000, 'the game runs into $8000: $%04X' % s['progend']
    assert s['VARHI'] <= 0xF200, 'the variables run into the byte lists: $%04X' % s['VARHI']
    d = disk.blank()
    disk.put(d, 'SWGAME', 'BIN', game, 2, False)
    disk.put(d, 'SWDATA', 'DAT', dat, 1, False)
    disk.put(d, 'SWSCORES', 'DAT', scores_sector(), 1, False)
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"SWGAME":EXEC\r'
    disk.put(d, 'SWARM', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'swarm.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'SWARM%d.DSK' % VERSION), 'wb').write(d)
    print('game $2A00-$%04X (%d bytes), direct page to $%04X, variables to $%04X; '
          'sprites %d bytes (to $%04X); turned aliens %d bytes; SWDATA.DAT %d bytes '
          '(sounds %d in the extended memory); disk build/swarm.dsk, SWARM%d.DSK' % (
              s['progend'], s['progend'] - 0x2A00, s['dpend'], s['VARHI'], len(spr),
              SPRB + len(spr), len(blob), len(dat), sndend, VERSION))


if __name__ == '__main__':
    build()
