#!/usr/bin/env python3
"""build.py -- CHOMP from its sources to a Disk BASIC disk.

    python3 build.py            -> build/chomp.dsk (and everything on the way)

What goes on the disk:

  CHOMP.BAS     the loader: RUN"CHOMP" (CLEARs memory above $3000, then
                LOADMs and EXECs each of the files below in turn)
  CHOMP1..n     the extended memory's contents -- the sprites, the maze and
                every sound -- 20 KB a file; each one copies itself into the
                CoCo2 Nano's extended memory and returns to BASIC
  CHOMPG.BIN    the game, at $3000

The extended memory's layout (xmem.json says where each thing landed):

  $00000  "CHOMP" and a version byte: the game checks it
  $00010  the sprites, phase-A colours; the game makes a phase-B copy at
          GFXB itself (blue and orange swapped) when it starts
  ......  the maze pictures
  $20000  the sound streams
"""
import json, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'gameengine'))
import maze as M, gfx, sprites as S, sounds
from cge import disk

BUILD = os.path.join(HERE, 'build')
VERSION = 2
GFXA = 0x00010
SND = 0x20000

def rg6_cell(art, shift, phase=0):
    """A sprite at a SCREEN-pixel shift (0-7): (width in bytes, rows of
    (masks, data) bytes).  A mask bit 1 keeps the screen.

    A colour pixel is two screen pixels, and its colour comes from which of
    the two is lit -- the artifact colours.  Moved one screen pixel, a blue
    one would come out orange; so an odd shift is drawn from the picture with
    blue and orange swapped, and the two swaps cancel.  That lets a sprite
    move a screen pixel at a time, half the step a colour pixel would be."""
    cols = [x for r in art for x, c in enumerate(r) if c != '.']
    right = max(cols) if cols else 0
    w = (shift + 2 * right + 1) // 8 + 1
    out = []
    for y, r in enumerate(art):
        m, d = [0xFF] * w, [0] * w
        for x, c in enumerate(r):
            if c == '.':
                continue
            v = S.mix(c, x, y)
            if phase and v in (1, 2):
                v ^= 3
            if shift & 1 and v in (1, 2):
                v ^= 3
            for half in (0, 1):            # the colour pixel's left, then right
                px = 2 * x + half + shift
                bit = 7 - (px & 7)
                m[px >> 3] &= ~(1 << bit) & 0xFF
                if (v >> (1 - half)) & 1:
                    d[px >> 3] |= 1 << bit
        out.append((m, d))
    return w, out

def pack_rows(w, rows):
    """The bytes as the draw loop reads them: per line m0 m1 d0 d1 for each
    pair of bytes, then m d for an odd one."""
    b = bytearray()
    for m, d in rows:
        i = 0
        while i + 1 < w:
            b += bytes((m[i], m[i + 1], d[i], d[i + 1]))
            i += 2
        if i < w:
            b += bytes((m[i], d[i]))
    return bytes(b)

def delta_pieces(vals):
    """vals (-16..15) in records of up to 65535 samples: [(bytes, samples)],
    and the values as the decoder will make them.  Each record starts with a
    sample whole, then two 4-bit steps (-8..7) a byte, high nibble first."""
    per = 65535
    out, dec = [], []
    for k in range(0, len(vals), per):
        part = vals[k:k + per]
        cur = part[0]
        blob = bytearray([cur & 255])
        dec.append(cur)
        nib = []
        for v in part[1:]:
            d = max(-8, min(7, v - cur))
            cur += d
            dec.append(cur)
            nib.append(d & 15)
        for i in range(0, len(nib), 2):
            blob.append(nib[i] << 4 | (nib[i + 1] if i + 1 < len(nib) else 0))
        out.append((bytes(blob), len(part)))
    return out, dec

def frames():
    """[(equate name, art, shifts)] in the game's frame order."""
    out = []
    dn = 'ULDR'                      # the game's directions: 0 up 1 left 2 down 3 right
    for d in dn:                     # PAC + d*3 + stage (0 shut, 1 half, 2 wide)
        out += [('PAC_%s0' % d, S.PAC['C'], 8), ('PAC_%s1' % d, S.PAC[d + '1'], 8),
                ('PAC_%s2' % d, S.PAC[d + '2'], 8)]
    for i, a in enumerate(S.DEATH):
        out.append(('DIE%d' % i, a, 8))
    for c, name in enumerate(('red', 'pink', 'cyan', 'orange')):
        for f in (1, 2):             # GHOST + c*8 + (f-1)*4 + d
            for d in dn:
                out.append(('G%d%d%s' % (c, f, d), S.ghost(S.GHOSTS[name], f, d), 8))
    for f in (1, 2):
        out.append(('BLUE%d' % f, S.ghost('B', f, face='P'), 8))
    for f in (1, 2):
        out.append(('FLASH%d' % f, S.ghost('W', f, face='O'), 8))
    for d in dn:
        out.append(('EYES_%s' % d, S.ghost('B', 1, d, eyes_only=True), 8))
    for n in S.FRUIT_ORDER:
        out.append(('FR_' + n.upper(), S.FRUIT[n], 1))
    for v in ('200', '400', '800', '1600'):
        out.append(('GP' + v, points_art(v, 'W'), 1))
    for v in ('100', '300', '500', '700', '1000', '2000', '3000', '5000'):
        out.append(('FP' + v, points_art(v, 'P'), 1))
    out.append(('LIFE', S.PAC['L1'], 1))
    return out

FONT = {   # 3 x 5, rows top down, bits left to right
    ' ': (0, 0, 0, 0, 0), '!': (2, 2, 2, 0, 2), '-': (0, 0, 7, 0, 0), '.': (0, 0, 0, 0, 2),
    ':': (0, 2, 0, 2, 0), '/': (1, 1, 2, 4, 4), "'": (2, 2, 0, 0, 0), '(': (1, 2, 2, 2, 1),
    ')': (4, 2, 2, 2, 4), '"': (5, 5, 0, 0, 0), ',': (0, 0, 0, 2, 4),
    '0': (7, 5, 5, 5, 7), '1': (2, 6, 2, 2, 7), '2': (7, 1, 7, 4, 7), '3': (7, 1, 3, 1, 7),
    '4': (5, 5, 7, 1, 1), '5': (7, 4, 7, 1, 7), '6': (7, 4, 7, 5, 7), '7': (7, 1, 1, 2, 2),
    '8': (7, 5, 7, 5, 7), '9': (7, 5, 7, 1, 7),
    'A': (2, 5, 7, 5, 5), 'B': (6, 5, 6, 5, 6), 'C': (3, 4, 4, 4, 3), 'D': (6, 5, 5, 5, 6),
    'E': (7, 4, 6, 4, 7), 'F': (7, 4, 6, 4, 4), 'G': (3, 4, 5, 5, 3), 'H': (5, 5, 7, 5, 5),
    'I': (7, 2, 2, 2, 7), 'J': (1, 1, 1, 5, 2), 'K': (5, 5, 6, 5, 5), 'L': (4, 4, 4, 4, 7),
    'M': (5, 7, 7, 5, 5), 'N': (6, 5, 5, 5, 5), 'O': (2, 5, 5, 5, 2), 'P': (6, 5, 6, 4, 4),
    'Q': (2, 5, 5, 6, 3), 'R': (6, 5, 6, 5, 5), 'S': (3, 4, 2, 1, 6), 'T': (7, 2, 2, 2, 2),
    'U': (5, 5, 5, 5, 7), 'V': (5, 5, 5, 5, 2), 'W': (5, 5, 7, 7, 5), 'X': (5, 5, 2, 5, 5),
    'Y': (5, 5, 2, 2, 2), 'Z': (7, 1, 2, 4, 7),
}

def points_art(text, colour):
    """A score shown where something was eaten: 3 x 5 digits a colour
    pixel apart, centred in a cell 16 wide (4 bytes)."""
    w = 4 * len(text) - 1
    left = max(0, (16 - w) // 2)
    g = [['.'] * 16 for _ in range(12)]
    for i, ch in enumerate(text):
        for y, bits in enumerate(FONT[ch]):
            for x in range(3):
                if bits & (4 >> x):
                    g[4 + y][left + 4 * i + x] = colour
    return [''.join(r) for r in g]

def glyph_bytes(ch):
    """A character as five RG6 bytes in white: 3 colour pixels and a gap."""
    out = []
    for bits in FONT[ch]:
        v = 0
        for x in range(3):
            if bits & (4 >> x):
                v |= 3 << (6 - 2 * x)
        out.append(v)
    return out

# --- the tile map ---------------------------------------------------------------------
T_WALL, T_DOOR, T_DOT, T_PILL, T_SLOW, T_NOUP, T_HOUSE = 1, 2, 4, 8, 16, 32, 64
def tilemap():
    """32 x 31 bytes: columns 28-31 are the tunnel's hidden run, wall on every
    other row."""
    out = bytearray()
    for y in range(M.H):
        for x in range(32):
            c = M.MAZE[y][x] if x < 28 else ('T' if M.MAZE[y][0] == 'T' else 'X')
            f = 0
            if M.is_wall(c): f |= T_WALL
            if c == '-': f |= T_DOOR
            if c == '.': f |= T_DOT
            if c == 'o': f |= T_PILL
            if c == 'T': f |= T_SLOW
            if (x, y) in M.NO_UP: f |= T_NOUP
            if (x, y) in M.HOUSE: f |= T_HOUSE
            out.append(f)
    return bytes(out)

# --- the arcade's tables, by level ------------------------------------------------------
def spd(pct):
    """A speed in 1/256 pixel a frame: 100% is 75.76 pixels a second."""
    return round(pct / 100 * 75.7575 / 60 * 256)

def level_rows():
    """One row for each of levels 1-21 (21 and on are all alike)."""
    rows = []
    fright = [6, 5, 4, 3, 2, 5, 2, 2, 1, 5, 2, 1, 1, 3, 1, 1, 0, 1, 0, 0, 0]
    flashes = [5, 5, 5, 5, 5, 5, 5, 5, 3, 5, 5, 3, 3, 5, 3, 3, 0, 3, 0, 0, 0]
    elroy = {1: 20, 2: 30, 3: 40, 4: 40, 5: 40, 6: 50, 7: 50, 8: 50, 9: 60, 10: 60, 11: 60,
             12: 80, 13: 80, 14: 80, 15: 100, 16: 100, 17: 100, 18: 100}
    fruit = [0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6] + [7] * 9
    for L in range(1, 22):
        if L == 1:   p, pf, g, gf, t, e1, e2, sched = 80, 90, 75, 50, 40, 80, 85, 0
        elif L <= 4: p, pf, g, gf, t, e1, e2, sched = 90, 95, 85, 55, 45, 90, 95, 1
        elif L <= 20: p, pf, g, gf, t, e1, e2, sched = 100, 100, 95, 60, 50, 100, 105, 2
        else:        p, pf, g, gf, t, e1, e2, sched = 90, 90, 95, 60, 50, 100, 105, 2
        ed = elroy.get(L, 120)
        rows.append(dict(pac=spd(p), pacf=spd(pf), ghost=spd(g), ghostf=spd(gf), tunnel=spd(t),
                         e1dots=ed, e1=spd(e1), e2dots=ed // 2, e2=spd(e2),
                         fright=fright[L - 1] * 60, flashes=flashes[L - 1], fruit=fruit[L - 1],
                         sched=sched,
                         lim=(0, 30, 60) if L == 1 else (0, 0, 50) if L == 2 else (0, 0, 0),
                         dottime=240 if L < 5 else 180))
    return rows

SCHED = [[7, 20, 7, 20, 5, 20, 5], [7, 20, 7, 20, 5, 1033, 1 / 60], [5, 20, 5, 20, 5, 1037, 1 / 60]]
FRUIT_PTS = [0x0100, 0x0300, 0x0500, 0x0700, 0x1000, 0x2000, 0x3000, 0x5000]   # BCD

# --- putting it together --------------------------------------------------------------------
def build():
    os.makedirs(BUILD, exist_ok=True)
    xm = bytearray(0x40000)
    xm[0:6] = b'CHOMP' + bytes([VERSION])
    at = GFXA
    lines = ['; data.asm -- made by build.py: do not edit', '']
    # sprites
    recs = []
    for i, (name, art, nsh) in enumerate(frames()):
        widths, blobs = [], []
        for s in range(nsh):
            w, rows = rg6_cell(art, s)
            widths.append(w)
            blobs.append(pack_rows(w, rows))
        stride = max(len(b) for b in blobs)
        base = at
        for b in blobs:
            xm[at:at + len(b)] = b
            at += stride
        rows = len(art)
        recs.append((name, rows, nsh, base, stride, widths + [widths[-1]] * (8 - len(widths))))
        lines.append('F_%-10s equ %d' % (name, i))
    nframes = len(recs)
    lines.append('NFRAMES equ %d' % nframes)
    lines.append('')
    lines.append('; a frame: rows, shifts, xmem address (3), bytes a shift, width at each shift (8)')
    lines.append('FRAMES')
    for name, rows, nsh, base, stride, ws in recs:
        assert stride < 256, (name, stride)
        lines.append('        fcb %d,%d,$%02X,$%02X,$%02X,%d,%d,%d,%d,%d,%d,%d,%d,%d,0,0  ; %s'
                     % (rows, nsh, base >> 16, (base >> 8) & 255, base & 255, stride, *ws, name))
    # the maze pictures
    def put(blob):
        nonlocal at
        a = at
        xm[at:at + len(blob)] = blob
        at += len(blob)
        return a
    full = gfx.maze_screen(dots=True).bytes()
    bare = gfx.maze_screen(dots=False).bytes()
    white = bytes((b | ((b & 0x55) << 1)) & 0xFF for b in bare)     # blue pairs (01) to white (11)
    mz_full, mz_white = put(full), put(white)
    gfx_end = at
    gfxb = (gfx_end + 0xFF) & ~0xFF
    lines += ['', 'VERSION equ %d' % VERSION, 'MZ_FULL equ $%05X' % mz_full, 'MZ_WHITE equ $%05X' % mz_white,
              'GFXA equ $%05X' % GFXA, 'GFXLEN equ $%05X' % (gfx_end - GFXA), 'GFXB equ $%05X' % gfxb,
              'PHB_OFS equ $%05X' % (gfxb - GFXA)]
    snd_at = (gfxb + (gfx_end - GFXA) + 0xFF) & ~0xFF       # after the phase-B copy's room
    # sounds
    snd = bytearray()
    lines += ['', '; a sound: xmem address (3), length (2), loops', 'SOUNDS']
    streams = sounds.streams()
    # the loops (the siren channel) first, then the effects: each kind is
    # delta-coded on the disk, and decoded into its own format as it loads
    assert [l for _, _, l in streams] == sorted([l for _, _, l in streams], reverse=True)
    sir_vals, eff_vals = [], []
    for name, data, loops in streams:
        if loops:
            sir_vals += [(b - 130) // 4 for b in data]
        else:
            eff_vals += [(b - 256 if b > 127 else b) // 4 for b in data]
    sir_pieces, sir_dec = delta_pieces(sir_vals)
    eff_pieces, eff_dec = delta_pieces(eff_vals)
    decoded = bytes(130 + 4 * v for v in sir_dec) + bytes((4 * v) & 255 for v in eff_dec)
    for i, (name, data, loops) in enumerate(streams):
        a = snd_at + len(snd)
        data = decoded[len(snd):len(snd) + len(data)]
        snd += data
        lines.append('S_%-9s equ %d' % (name, i))
        lines.append('        fcb $%02X,$%02X,$%02X,$%02X,$%02X,%d,0,0  ; %s %d bytes'
                     % (a >> 16, (a >> 8) & 255, a & 255, len(data) >> 8, len(data) & 255, int(loops), name, len(data)))
    regions = [(0, bytes(xm[:gfx_end])), (snd_at, bytes(snd))]
    # CHOMPD.DAT: records of format (0 bytes, 1 siren deltas, 2 effect
    # deltas), xmem address (3), count (2), payload -- the signature last
    dat = bytearray()
    def rec(fmt, addr, count, payload):
        dat.extend(bytes((fmt, addr >> 16, (addr >> 8) & 255, addr & 255, count >> 8, count & 255)) + payload)
    for o in range(16, gfx_end, 65535):
        blob = bytes(xm[o:min(gfx_end, o + 65535)])
        rec(0, o, len(blob), blob)
    at = snd_at                      # (a delta record's count is its bytes)
    for blob, n in sir_pieces:
        rec(1, at, len(blob), blob); at += n
    for blob, n in eff_pieces:
        rec(2, at, len(blob), blob); at += n
    assert at == snd_at + len(snd)
    rec(0, 0, 6, bytes(xm[0:6]))
    # the font, the tile map, the levels
    lines += ['', '; the font: five RG6 bytes a character, white, from " " (32) to "Z" (90)', 'FONT']
    for c in range(32, 91):
        ch = chr(c)
        lines.append('        fcb %s  ; %r' % (','.join('$%02X' % b for b in glyph_bytes(ch if ch in FONT else ' ')), ch))
    lines += ['', '; the tile map, 32 x 31: 1 wall, 2 door, 4 dot, 8 energizer, 16 tunnel, 32 no-up, 64 house',
              'TILES0']
    tm = tilemap()
    for y in range(M.H):
        lines.append('        fcb ' + ','.join('$%02X' % b for b in tm[32 * y:32 * y + 32]))
    lines += ['', '; levels 1-21: speeds (1/256 px a frame) pac, pac frightened, ghost, ghost frightened,',
              '; tunnel, elroy 1, elroy 2 (2 bytes each); elroy dots 1 and 2, fright frames (2), flashes,',
              '; fruit, schedule, house dot limits pinky inky clyde, no-dot release frames (2)', 'LEVELS']
    for r in level_rows():
        lines.append('        fdb %d,%d,%d,%d,%d,%d,%d' % (r['pac'], r['pacf'], r['ghost'], r['ghostf'],
                                                       r['tunnel'], r['e1'], r['e2']))
        lines.append('        fcb %d,%d' % (r['e1dots'], r['e2dots']))
        lines.append('        fdb %d' % r['fright'])
        lines.append('        fcb %d,%d,%d,%d,%d,%d' % (r['flashes'], r['fruit'], r['sched'], *r['lim']))
        lines.append('        fdb %d' % r['dottime'])
    lines += ['', '; scatter / chase: 7 phases in frames, then chase for good', 'SCHEDS']
    for sc in SCHED:
        lines.append('        fdb ' + ','.join(str(max(1, round(s * 60))) for s in sc))
    lines += ['', 'FRUITPTS', '        fdb ' + ','.join('$%04X' % v for v in FRUIT_PTS)]
    # phase B: blue and orange swapped, a byte at a time
    swap = []
    for b in range(256):
        v = 0
        for k in range(4):
            p = (b >> (2 * k)) & 3
            if p in (1, 2):
                p ^= 3
            v |= p << (2 * k)
        swap.append(v)
    lines += ['', '; blue <-> orange, for phase B', 'SWAPTAB']
    for k in range(0, 256, 16):
        lines.append('        fcb ' + ','.join('$%02X' % v for v in swap[k:k + 16]))
    open(os.path.join(HERE, 'data.asm'), 'w').write('\n'.join(lines) + '\n')
    json.dump({'gfx_end': gfx_end, 'gfxb': gfxb, 'snd': snd_at, 'snd_len': len(snd), 'frames': nframes,
               'mz_full': mz_full, 'mz_white': mz_white},
              open(os.path.join(BUILD, 'xmem.json'), 'w'), indent=1)
    # the whole of it as one file, for cocomini -x while developing
    flat = bytearray(snd_at + len(snd))
    for a, blob in regions:
        flat[a:a + len(blob)] = blob
    open(os.path.join(BUILD, 'xmem.bin'), 'wb').write(flat)
    # the game
    lw = 'lwasm'
    r = subprocess.run([lw, '--format=decb', '-o', os.path.join(BUILD, 'chomp.bin'),
                        '--list=' + os.path.join(BUILD, 'chomp.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, 'chomp.sym'), 'chomp.asm'],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        sys.exit('lwasm:\n' + (r.stderr or r.stdout)[-4000:])
    game = open(os.path.join(BUILD, 'chomp.bin'), 'rb').read()
    # the disk: the loader, the game, its data
    d = disk.blank()
    disk.put(d, 'CHOMPG', 'BIN', game, 2, False)
    disk.put(d, 'CHOMPD', 'DAT', bytes(dat), 1, False)
    # POKE 65497,0 is SAM R1: the 6809 at 1.79 MHz for the load as well.  The
    # Nano's picture and its disk (handed over through HALT) do not mind.
    bas = '10 POKE 65497,0:CLEAR 200,&H2FFF:LOADM"CHOMPG":EXEC\r'
    disk.put(d, 'CHOMP', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'chomp.dsk'), 'wb').write(d)
    print('xmem: graphics %d, sounds %d at $%05X; CHOMPD.DAT %d bytes; game %d bytes ($3000-$%04X), %d frames'
          % (gfx_end, len(snd), snd_at, len(dat), len(game), 0x3000 + len(game), nframes))


if __name__ == '__main__':
    build()
