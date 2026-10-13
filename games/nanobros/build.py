#!/usr/bin/env python3
"""build.py -- NANO BROS. from its sources to a Disk BASIC disk.

    python3 build.py            -> build/nanobros.dsk (and the previews)

What goes on the disk:

  NANOBROS.BAS   RUN"NANOBROS": LOADMs the game and starts it
  NBGAME.BIN     the game itself
  LEVEL1.DAT     1-1: its blocks, its map, its enemies, its music (as notes),
  ...            and every sprite in its colours
  LEVEL4.DAT     1-2 to 1-4, the same; the game reads each only once the one
                 before is finished, over its place in the extended memory

A level file is records: an extended-memory address (3 bytes), a count (2),
the bytes.  A count of 0 ends the file.  The game reads it with Disk BASIC's
own sector routine, then builds the level from it (see nb.asm).

The extended memory, while a level is played:

  $00000  the level, drawn eight times, each a pixel further on
  $20000  the tunes, made by the game from their notes and kept: the open
  $50000    air's, under the ground's, the castle's (7.86 kHz samples)
  $80000
  $B0000  the jingles (a life lost, a course done): the same for every level
  $C0000  the sprites, each in its four positions in a byte, with masks
  $D0000  the level file's data, as read off the disk
"""
import os
import struct
import subprocess
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'gameengine'))
import art
import levels
import music
from cge import disk

BUILD = os.path.join(HERE, 'build')
XLEV = 0x00000
XSPR = 0xC0000
XDAT = 0xD0000
VERSION = 1

# the cells' letters and the blocks they are
CELL = {' ': 'sky', '#': 'ground', 'B': 'brick', '?': 'question', 'M': 'question', 'C': 'brick',
        'H': 'hard', 'U': 'used', 'o': 'coin', '[': 'pipe_tl', ']': 'pipe_tr', '{': 'pipe_l',
        '}': 'pipe_r', 'P': 'pole_top', '|': 'pole', 't': 'castle_top', 'w': 'castle_wall',
        'D': 'castle_door_t', 'q': 'castle_door', 'W': 'castle_win', 'b': 'bush_l', 'n': 'bush_m',
        'd': 'bush_r', '^': 'hill_top', '/': 'hill_l', '\\': 'hill_r', 'm': 'hill_m', 'f': 'hill_f',
        'c': 'cloud_l', 'e': 'cloud_m', 'r': 'cloud_r', 'X': 'pipe_side_t', 'Y': 'pipe_side_b',
        '(': 'tree_l', '=': 'tree_m', ')': 'tree_r', '!': 'trunk',
        '%': 'cstone', '~': 'lava_t', '&': 'lava', '_': 'bridge', 'A': 'axe'}
# what a block does (nb.asm's F_ bits)
F_SOLID, F_BRICK, F_QUEST, F_COIN, F_POLE, F_EXIT, F_MUSH, F_MULTI = 1, 2, 4, 8, 16, 32, 64, 128
FLAGS = {'#': F_SOLID, 'B': F_SOLID | F_BRICK, '?': F_SOLID | F_QUEST, 'M': F_SOLID | F_QUEST | F_MUSH,
         'C': F_SOLID | F_QUEST | F_MULTI, 'H': F_SOLID, 'U': F_SOLID, 'o': F_COIN,
         '[': F_SOLID, ']': F_SOLID, '{': F_SOLID, '}': F_SOLID, 'P': F_POLE, '|': F_POLE,
         'X': F_SOLID | F_EXIT, 'Y': F_SOLID | F_EXIT,
         '(': F_SOLID, '=': F_SOLID, ')': F_SOLID, '%': F_SOLID, '_': F_SOLID, 'A': F_EXIT}
# fixed block numbers the game changes cells to
FIXED = [' ', 'U', '#']           # 0 sky, 1 a used block, 2 ground
LEVS = sorted(levels.LEVELS)
SPRN = 5120                       # the level file's room for its sprites (sound.asm's)

# the sprites, in the order nb.asm numbers them (SP_ equates)
# (a name ending _l is its picture turned to face left)
HERO = ['hero_stand', 'hero_walk1', 'hero_walk2', 'hero_walk3', 'hero_jump', 'hero_skid']
BIG = ['big_stand', 'big_walk1', 'big_walk2', 'big_walk3', 'big_jump', 'big_skid', 'big_crouch']
SPRITES = (HERO + [n + '_l' for n in HERO] + ['hero_dead'] + BIG + [n + '_l' for n in BIG] +
           ['goomba1', 'goomba2', 'goomba_flat', 'koopa1', 'koopa2', 'koopa1_l', 'koopa2_l', 'shell',
            'mushroom', 'coin1', 'coin2', 'coin3', 'piece', 'flag', 'bump_brick', 'bump_question',
            'lift', 'fire', 'flame', 'king1a', 'king1b', 'king2a', 'king2b'])


def sprite_art(name, lev):
    flip = name.endswith('_l')
    base = name[:-2] if flip else name
    rows = art.S[base]
    if art.LOOK[lev] == 2 and base in ('bump_brick', 'bump_question'):
        rows = art.S['bump2_' + base[5:]]
    if flip:
        rows = [r[::-1] for r in rows]
    return rows


def check_art():
    bad = []
    for name, rows in list(art.T.items()) + list(art.T2.items()) + list(art.T3.items()) + list(art.T4.items()):
        if len(rows) != 16 or any(len(r) != 8 for r in rows):
            bad.append('tile ' + name)
    for name, rows in art.S.items():
        if len(rows) not in (8, 16, 24, 32) or any(len(r) != 8 for r in rows):
            bad.append('sprite %s (%d rows, widths %s)' % (name, len(rows), sorted(set(len(r) for r in rows))))
    for name in art.GROUNDED:
        if not art.S[name][-1].strip('.'):
            bad.append('sprite %s does not stand on its bottom row' % name)
    for ch, g in art.FONT.items():
        if len(g) != 7 or any(len(r) != 3 for r in g):
            bad.append('glyph ' + ch)
    if bad:
        sys.exit('art: ' + '; '.join(bad))


# each level's blocks: its own first, then those it shares
TILESETS = {1: ('T',), 2: ('T2', 'T'), 3: ('T3', 'T'), 4: ('T4', 'T2', 'T')}


def tile_rows(name, lev):
    rows = None
    for ts in TILESETS[lev]:
        rows = getattr(art, ts, {}).get(name)
        if rows:
            break
    assert rows, ('no block', name, 'for level', lev)
    pal = art.PAL[lev]
    out = []
    for r in rows:
        v = 0
        for ch in r:
            v = (v << 2) | pal[ch]
        out.append(v)                     # 16 bits: two bytes, high first
    return out


def sprite_shifted(name, lev):
    """A sprite in its four positions in a byte: for each, rows of three
    (mask, data) byte pairs.  A mask bit 1 keeps the screen."""
    rows = sprite_art(name, lev)
    pal = art.PAL[lev]
    out = []
    for s in range(4):
        for r in rows:
            m, d = [0xFF] * 3, [0] * 3
            for x, ch in enumerate(r):
                if ch == '.':
                    continue
                p = x + s
                sh = 6 - 2 * (p & 3)
                m[p >> 2] &= ~(3 << sh) & 0xFF
                d[p >> 2] |= pal[ch] << sh
            for k in range(3):
                out += [m[k], d[k]]
    return bytes(out)


def sprite_source(lev):
    """every sprite, unshifted, in SPRITES order: a row is its colours (two
    bytes) and which of its pixels are drawn (two bytes, 11 for each)"""
    out = bytearray()
    pal = art.PAL[lev]
    for name in SPRITES:
        for r in sprite_art(name, lev):
            d = m = 0
            for ch in r:
                d <<= 2
                m <<= 2
                if ch != '.':
                    d |= pal[ch]
                    m |= 3
            out += struct.pack('>HH', d, m)
    return bytes(out)


def level_data(lev):
    L = levels.LEVELS[lev]()
    W = L.w
    assert W <= 192
    # block numbers: the fixed ones first, then every other letter in use
    chars = list(FIXED)
    for r in L.g:
        for ch in r:
            if ch not in chars:
                chars.append(ch)
    assert len(chars) <= 64, len(chars)
    gfx = b''.join(struct.pack('>16H', *tile_rows(CELL[ch], lev)) for ch in chars)
    flags = bytes(FLAGS.get(ch, 0) for ch in chars) + bytes(64 - len(chars))
    cmap = bytearray()
    for c in range(W):
        col = [chars.index(L.g[r][c]) for r in range(levels.ROWS)]
        cmap += bytes(col + [0] * (16 - levels.ROWS))
    ens = sorted(L.enemies)
    enl = bytearray()
    for c, r, k in ens:
        enl += bytes([c, r, levels.KINDS.index(k)])
    enl += b'\xff'
    mode = {1: 0xE0, 2: 0xF8}[art.LOOK[lev]]   # CG6 colour set 0; RG6 colour set 1 (artifact)
    sky = {1: 0xAA, 2: 0x00}[art.LOOK[lev]]
    warp = L.warp or (255, 0, 255, 0)
    bridge = chars.index('_') if '_' in chars else 0
    hdr = bytes([ord('N'), ord('B'), lev, W, mode, sky, len(chars), levels.START[0], levels.START[1],
                 len(ens), L.main]) + bytes(warp) + bytes([bridge])
    # offsets from the start of the data, for nb.asm (fixed layout)
    blob = bytearray(hdr)                      # +0   16
    blob += flags                              # +16  64
    blob += gfx + bytes(64 * 32 - len(gfx))    # +80  2048
    blob += cmap + bytes(192 * 16 - len(cmap)) # +2128 3072
    blob += enl + bytes(256 - len(enl))        # +5200 256
    spr = sprite_source(lev)
    assert len(spr) <= SPRN, len(spr)
    blob += spr + bytes(SPRN - len(spr))       # +5456 the sprites, unshifted
    mus = music.level_music(lev)
    assert len(mus) <= 0x1700, ('music too long for MBUFN', len(mus))
    blob += mus                                # +5456+SPRN (10576) the music
    return L, chars, bytes(blob)


def sprite_data(lev):
    blob = bytearray()
    addr = {}
    for name in SPRITES:
        addr[name] = XSPR + len(blob)
        blob += sprite_shifted(name, lev)
    return addr, bytes(blob)


def records(parts):
    out = bytearray()
    for a, blob in parts:
        for k in range(0, len(blob), 0x4000):
            chunk = blob[k:k + 0x4000]
            out += bytes([(a + k) >> 16, ((a + k) >> 8) & 255, (a + k) & 255]) + struct.pack('>H', len(chunk))
            out += chunk
    out += b'\0\0\0\0\0'
    return bytes(out)


# --- previews ---------------------------------------------------------------------
RGB = {1: [(0x07, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x3B, 0x08, 0xFF), (0xCC, 0x00, 0x3B)],
       2: [(0, 0, 0), (0x30, 0x60, 0xFF), (0xFF, 0x81, 0x00), (0xFF, 0xFF, 0xFF)]}
for _lev, _look in art.LOOK.items():
    RGB.setdefault(_lev, RGB[_look])


def png(path, w, h, pix):
    raw = b''.join(b'\0' + bytes(pix[y * w * 3:(y + 1) * w * 3]) for y in range(h))
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                           + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def preview_level(lev, L, chars, path, cols=None):
    cols = cols or L.w
    W, H = cols * 16, levels.ROWS * 16
    pix = bytearray(W * H * 3)
    rgb = RGB[lev]
    for c in range(cols):
        for r in range(levels.ROWS):
            rows = tile_rows(CELL[L.g[r][c]], lev)
            for y in range(16):
                for x in range(8):
                    col = rgb[(rows[y] >> (14 - 2 * x)) & 3]
                    for dx in (0, 1):
                        o = ((r * 16 + y) * W + c * 16 + 2 * x + dx) * 3
                        pix[o:o + 3] = bytes(col)
    for c, r, k in L.enemies:
        if c >= cols:
            continue
        name = levels.PREVIEW.get(k)
        if not name:
            continue
        rows = art.S[name]
        top = r * 16 + 16 - len(rows)
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch == '.':
                    continue
                col = rgb[art.PAL[lev][ch]]
                for dx in (0, 1):
                    o = ((top + y) * W + c * 16 + 2 * x + dx) * 3
                    if 0 <= top + y < H:
                        pix[o:o + 3] = bytes(col)
    png(path, W, H, pix)


def preview_sprites(lev, path):
    names = SPRITES
    W, H = len(names) * 20, 36
    pix = bytearray(bytes(RGB[lev][art.SKY[lev]]) * (W * H))
    for i, name in enumerate(names):
        rows = sprite_art(name, lev)
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch == '.':
                    continue
                col = RGB[lev][art.PAL[lev][ch]]
                for dx in (0, 1):
                    o = ((2 + y) * W + i * 20 + 2 + 2 * x + dx) * 3
                    pix[o:o + 3] = bytes(col)
    png(path, W, H, pix)


def font_bytes(lev, bg='B'):
    """The font in a level's colours: each glyph 7 bytes (four pixels each),
    in FONTCH's order.  Its background is the sky, or bg."""
    pal = art.PAL[lev]
    out = bytearray()
    for ch in FONTCH:
        for row in art.FONT[ch]:
            v = 0
            for p in row + '.':
                v = (v << 2) | pal['Y' if p == 'Y' else bg]
            out.append(v)
    return bytes(out)


FONTCH = ' 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-x.!@'


def write_data(sa):
    lines = ['; data.asm -- made by build.py: do not edit', '']
    for name in SPRITES:
        lines.append('SP_%-14s equ $%05X' % (name.upper(), sa[name]))
    lines.append('')
    lines.append('; each sprite: its rows, and the bytes of one of its four positions')
    for name in SPRITES:
        h = len(sprite_art(name, 1))
        lines.append('H_%-15s equ %d' % (name.upper(), h))
    lines.append('')
    lines.append('; each sprite\'s rows, in their order')
    lines.append('SPROWS')
    rows = [len(sprite_art(n, 1)) for n in SPRITES]
    for k in range(0, len(rows), 16):
        lines.append('        fcb     ' + ','.join(str(r) for r in rows[k:k + 16]))
    lines.append('NSPR    equ     %d' % len(SPRITES))
    lines.append('')
    lines.append(music.effects_asm())
    lines.append('; noise: a pseudo-random $00 or $FF a byte, 256 of them, then the first')
    lines.append('; 128 again (a run of up to 128 pairs reads on without wrapping)')
    lines.append('NOISE')
    n, bits = 0xACE1, []
    for _ in range(256):
        n = (n >> 1) ^ (0xB400 if n & 1 else 0)
        bits.append(0xFF if n & 1 else 0)
    bits += bits[:128]
    for k in range(0, 384, 32):
        lines.append('        fcb     ' + ','.join('$%02X' % v for v in bits[k:k + 32]))
    lines.append('; the font, glyphs in the order of FONTCH (7 bytes each), in each level\'s colours')
    lines.append('FONTCH  fcc     "%s"' % FONTCH)
    lines.append('NGLYPH  equ     %d' % len(FONTCH))
    lines.append('; the renderer\'s: twice a byte\'s lowest set bit, and the byte with it')
    lines.append('; cleared, each indexed by the byte as a signed offset from +128')
    lines.append('LOW2')
    lb = [2 * ((v & -v).bit_length() - 1) if v else 0 for v in range(256)]
    lb = lb[128:] + lb[:128]
    for k in range(0, 256, 32):
        lines.append('        fcb     ' + ','.join(str(x) for x in lb[k:k + 32]))
    lines.append('CLRLOW')
    cl = [v & (v - 1) for v in range(256)]
    cl = cl[128:] + cl[:128]
    for k in range(0, 256, 32):
        lines.append('        fcb     ' + ','.join('$%02X' % x for x in cl[k:k + 32]))
    lines.append("; the music's voices: for each, a rise then a fall, each its step, then")
    lines.append("; what the sample before an edge gets (CT1) and what the one after gets with")
    lines.append("; the step in it (the step less CT2), by the edge's place k (music.py's corr)")
    lines.append('CTAB')
    for v in range(3):
        for h in (music.AMP[v], -music.AMP[v]):
            lines.append('        fcb     %d' % h)
            lines.append('        fcb     ' + ','.join(str(music.corr(h, t)) for t in music.ET1))
            lines.append('        fcb     ' + ','.join(str(h - music.corr(h, t)) for t in music.ET2))
    lines.append("; an edge's place before the sample after it, 16ths, by its time's low")
    lines.append('; byte, as a signed offset from KTAB+128')
    kt = [((256 - t) & 255) >> 4 for t in range(256)]
    kt = kt[128:] + kt[:128]
    lines.append('KTAB')
    for k in range(0, 256, 32):
        lines.append('        fcb     ' + ','.join(str(x) for x in kt[k:k + 32]))
    import math
    lines.append("; the firebars' step out, 1/8 pixels (8 pixels between balls), by angle")
    for name, fn in (('COS8', math.cos), ('SIN8', math.sin)):
        v = [max(-127, min(127, int(round(64 * fn(2 * math.pi * k / 256))))) for k in range(256)]
        lines.append(name)
        for k in range(0, 256, 32):
            lines.append('        fcb     ' + ','.join(str(x) for x in v[k:k + 32]))
    lines.append('; a level (signed, -64..63, from CLAMP4+64) as a sample: 0..63, x 4')
    lines.append('CLAMP4')
    cl = [4 * max(0, min(63, v)) for v in range(-64, 64)]
    for k in range(0, 128, 32):
        lines.append('        fcb     ' + ','.join(str(x) for x in cl[k:k + 32]))
    lines.append('; ASCII 32-127 -> its glyph (a space if there is none)')
    idx = [FONTCH.index(chr(c)) if chr(c) in FONTCH else 0 for c in range(32, 128)]
    lines.append('FONTIDX')
    for k in range(0, 96, 16):
        lines.append('        fcb     ' + ','.join(str(v) for v in idx[k:k + 16]))
    for lev, bg, name in ((1, 'B', 'FONT1'), (2, 'B', 'FONT2'), (1, 'R', 'FONT3')):
        fb = font_bytes(lev, bg)
        lines.append(name)
        for k in range(0, len(fb), 14):
            lines.append('        fcb     ' + ','.join('$%02X' % v for v in fb[k:k + 14]))
    open(os.path.join(HERE, 'data.asm'), 'w').write('\n'.join(lines) + '\n')


def assemble():
    r = subprocess.run(['lwasm', '--format=decb', '-o', os.path.join(BUILD, 'nbgame.bin'),
                        '--list=' + os.path.join(BUILD, 'nb.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, 'nb.sym'), 'nb.asm'],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        sys.exit('lwasm:\n' + (r.stderr or r.stdout)[-4000:])
    return open(os.path.join(BUILD, 'nbgame.bin'), 'rb').read()


def build(previews=True):
    os.makedirs(BUILD, exist_ok=True)
    check_art()
    lv = {}
    for lev in LEVS:
        L, chars, blob = level_data(lev)
        sa, sblob = sprite_data(lev)
        lv[lev] = (L, chars, blob, sa)
        open(os.path.join(BUILD, 'LEVEL%d.DAT' % lev), 'wb').write(records([(XDAT, blob)]))
        if previews:
            preview_level(lev, L, chars, os.path.join(BUILD, 'level%d.png' % lev))
            preview_sprites(lev, os.path.join(BUILD, 'sprites%d.png' % lev))
    write_data(lv[1][3])
    game = assemble()
    d = disk.blank()
    disk.put(d, 'NBGAME', 'BIN', game, 2, False)
    for lev in LEVS:
        disk.put(d, 'LEVEL%d' % lev, 'DAT', open(os.path.join(BUILD, 'LEVEL%d.DAT' % lev), 'rb').read(), 1, False)
    # POKE 65497,0: SAM R1, the 6809 at 1.79 MHz for the load as well
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"NBGAME":EXEC\r'
    disk.put(d, 'NANOBROS', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'nanobros.dsk'), 'wb').write(d)
    end = 0x2A00 + sum(0 for _ in ())
    print('game %d bytes; %s; disk build/nanobros.dsk' % (len(game), ', '.join(
        'LEVEL%d.DAT %d' % (lev, os.path.getsize(os.path.join(BUILD, 'LEVEL%d.DAT' % lev))) for lev in LEVS)))
    return lv


if __name__ == '__main__':
    build()
