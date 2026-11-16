#!/usr/bin/env python3
"""build.py -- THE SUNCROWN from its sources to a Disk BASIC disk.

    python3 build.py            -> build/suncrown.dsk, SUNCROWN<n>.DSK,
                                   build/land.png (the whole land)

What goes on the disk:

  SUNCROWN.BAS  RUN"SUNCROWN": LOADMs the game and starts it
  SCGAME.BIN    the game itself (sc.asm and what it includes)
  SCDATA.DAT    what the game reads into the extended memory itself
                (records: an address, 3 bytes, a count, 2, a format, 1, the
                bytes): the world, the tile sets, the music's notes, the
                sprites' rows
  SCSAVE.DAT    the saved game, a sector, written back by the game

The extended memory, while the game runs:

  $00000  the music, made by the game from its notes at start-up
  $C0000  the sprites' four positions, likewise from their rows
  $D0000  the world: the land's screens and facts, the dungeons' rooms and
          facts, the cave
  $E0000  the music's notes            $E2000  the sprites' rows
  $E8000  the tile sets, $800 apart: the land, the four dungeons, the caves
"""
import os
import struct
import subprocess
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import art
import fonts
import music
import world
import dsk as disk

BUILD = os.path.join(HERE, 'build')
VERSION = 1

XWORLD = 0xD0000
XLAND = XWORLD
XLINFO = XWORLD + 0x2100
XROOMS = XWORLD + 0x2300
XRINFO = XWORLD + 0x4000
XCAVE = XWORLD + 0x4400
XNOTES = 0xE0000
XSROWS = 0xE2000
XTILES = 0xE8000
PTOP = 38

FLAGBIT = {'S': 1, 'W': 2, 'E': 4, 'B': 8, 'K': 16 | 1, 'L': 32, 'T': 64}
CAVEPAL = ('r', 'y', 'b', 'r')          # red walls, a blue floor (the hero is green)

STRINGS = {
    's_life': '-LIFE-',
    's_title': 'THE SUNCROWN', 's_sub': 'A TALE OF THE LAND AND UNDER IT',
    's_st1': 'LONG AGO THE SHADOW KING BROKE', 's_st2': 'THE SUN CROWN INTO THREE SHARDS',
    's_st3': 'AND HID THEM DEEP IN THE LAND.', 's_st4': 'FIND THE SHARDS, OPEN THE GATE',
    's_st5': 'OF HIS KEEP, AND BRING THE', 's_st6': 'LIGHT BACK TO THE LAND.',
    's_keys1': 'ARROWS WALK.  SPACE OR A: SWORD', 's_keys2': 'B OR Z: ITEM.  ENTER: THINGS',
    's_new': 'SPACE: A NEW GAME', 's_cont': 'ENTER: GO ON WITH THE SAVED ONE',
    's_copy': 'A COCO2 NANO GAME.  VERSION %d' % VERSION,
    's_inv': '- THINGS CARRIED -', 's_nosw': 'NO SWORD YET', 's_sword': 'THE SWORD',
    's_wsword': 'THE BLADE OF LIGHT', 's_bfor': 'FOR B:', 's_rang': 'BOOMERANG', 's_bombs': 'BOMBS',
    's_bow': 'BOW AND ARROWS', 's_shards': 'SHARDS OF THE SUN CROWN',
    's_mhelp1': 'UP AND DOWN: CHOOSE FOR B', 's_mhelp2': 'ENTER: BACK TO THE LAND',
    's_over': 'GAME OVER', 's_cont2': 'CONTINUE', 's_save': 'SAVE', 's_quit': 'QUIT',
    's_saved': 'SAVED.', 's_nosave': 'NOT SAVED: THE DISK SAID NO.',
    's_end0': 'THE END', 's_end1': 'THE SUN CROWN IS WHOLE AGAIN.',
    's_end2': 'THE SHADOW KING IS NO MORE,', 's_end3': 'AND THE LIGHT COMES BACK',
    's_end4': 'TO THE LAND.  WELL DONE, HERO.', 's_endk': 'SPACE: THE TITLE',
}

# the status lines' little pictures, 4 pixels by 5 lines in the artifact
# colours: '.' black, 'b' blue, 'o' orange, 'w' white
HUD = {
    'hrup': ['.b..', 'bwb.', 'bwb.', 'bwb.', '.b..'],
    'hkey': ['.oo.', '.o.o', '.oo.', '.o..', '.oo.'],
    'hbomb': ['..w.', '.bb.', 'bbbb', 'bbbb', '.bb.'],
    'hswd': ['..w.', '..w.', '..w.', '.ooo', '..o.'],
    'hwswd': ['..w.', '..w.', '..w.', '.bbb', '..b.'],
    'hrang': ['ooo.', '...o', '...o', '...o', '....'],
    'hbow': ['.o..', 'o.w.', 'o..w', 'o.w.', '.o..'],
    'hfull': ['.o.o', 'oooo', 'oooo', '.oo.', '..o.'],
    'hhalf': ['.o.w', 'oo.w', 'oo.w', '.ow.', '..w.'],
    'hemp': ['.w.w', 'w.ww', 'w..w', '.ww.', '..w.'],
    'hshd': ['...o', '..oo', '.ooo', 'oooo', '....'],
    'hshd0': ['...b', '..bb', '.b.b', 'bbbb', '....'],
}
HUDV = {'.': 0, 'b': 1, 'o': 2, 'w': 3}
BICON = ['hrang', 'hbomb', 'hbow']


def fcb(vals, per=16):
    vals = list(vals)
    return ['        fcb     ' + ','.join('$%02X' % (v & 255) for v in vals[k:k + per])
            for k in range(0, len(vals), per)]


def fdb(vals, per=8):
    vals = list(vals)
    return ['        fdb     ' + ','.join('$%04X' % (v & 0xFFFF) for v in vals[k:k + per])
            for k in range(0, len(vals), per)]


def fr(name):
    return 'FR_' + name.upper()


# ---------------------------------------------------------------------------
def tileset(tiles, pal=None):
    """1792 bytes of tiles (64 x 28) then 64 of flags"""
    out = bytearray()
    props = bytearray(64)
    for i, (name, flags, rows) in enumerate(tiles):
        out += bytes(art.tile_bytes(rows, pal))
        for f in flags:
            props[i] |= FLAGBIT[f]
    out += bytes(1792 - len(out))
    return bytes(out) + bytes(props)


def tilesets():
    sets = [tileset(art.LAND)]
    for p in art.DPALETTE:
        sets.append(tileset(art.DUNGEON, p))
    sets.append(tileset(art.DUNGEON, CAVEPAL))
    return sets


def sprite_rows():
    out = bytearray()
    for name in art.ORDER:
        out += bytes(art.sprite_rows(art.SPRITES[name]))
    return bytes(out)


def world_data():
    land = world.land()
    linfo = world.land_info()
    rooms = world.dungeon_rooms()
    assert len(rooms) <= 64
    L = bytes(t for sc in land for t in sc)
    I = b''.join(linfo)
    R = bytes(t for d, xy, t, info in rooms for t in t)
    RI = b''.join(info for d, xy, t, info in rooms)
    assert len(L) <= XLINFO - XLAND and len(I) <= XROOMS - XLINFO
    assert len(R) <= XRINFO - XROOMS and len(RI) <= XCAVE - XRINFO
    return [(XLAND, L), (XLINFO, I), (XROOMS, R), (XRINFO, RI),
            (XCAVE, bytes(world.cave_tiles()))], rooms


# ---------------------------------------------------------------------------
def spread(bits, n):
    v = 0
    for i in range(n):
        if bits & (0x80 >> i):
            v |= 3 << (2 * (n - 1 - i))
    return v


def write_data(rooms):
    L = ['; data.asm -- made by build.py: do not edit', '']
    for i, name in enumerate(art.ORDER):
        L.append('%-12s equ     %d' % (fr(name), i))
    L.append('NSPR    equ     %d' % len(art.ORDER))
    for k, v in (('XLAND', XLAND), ('XLINFO', XLINFO), ('XROOMS', XROOMS), ('XRINFO', XRINFO),
                 ('XCAVE', XCAVE)):
        L.append('%-8s equ     $%05X' % (k, v))
    L.append('STARTS  equ     %d' % (world.START[1] * world.W + world.START[0]))
    for k, v in (('T_CAVE', world.LAND_IX['cave']), ('T_GATE', world.LAND_IX['gate']),
                 ('T_PATH', world.LAND_IX['path']), ('T_DOOR', world.DUN_IX['door']),
                 ('T_SHUT', world.DUN_IX['shut'])):
        L.append('%-8s equ     %d' % (k, v))
    for n, v in world.FT.items():
        L.append('FT_%-8s equ     %d' % (n.upper(), v))
    for n, v in world.IT.items():
        L.append('IT_%-8s equ     %d' % (n.upper(), v))
    L.append('ITSPR')
    L.append('        fcb     ' + ','.join(fr(n) for n in world.ITEMS))
    # the dungeons' rooms: each dungeon's first, how many, where each is,
    # and each dungeon's way in
    first, count, enter = [], [], []
    for d, D in enumerate(world.DUNGEONS):
        ix = [i for i, r in enumerate(rooms) if r[0] == d]
        first.append(ix[0])
        count.append(len(ix))
        enter.append(next(i for i in ix if rooms[i][1] == D['enter']))
    L += ['DROOM0'] + fcb(first) + ['DROOMN'] + fcb(count) + ['DENTER'] + fcb(enter)
    L += ['DXY'] + fcb([v for d, xy, t, info in rooms for v in xy])
    # the caves: their people, whether they stay, their words, their things
    npc = {'sword': 'oldman', 'shop': 'trader', 'money': 'oldman', 'wsword': 'oldman',
           'fairy': None, 'heart': 'oldman'}
    L.append('CNPC')
    L.append('        fcb     ' + ','.join(fr(npc[c]) if npc[c] else '0' for c in world.CAVES))
    L.append('CAVEREP')
    L += fcb([1 if c in ('shop', 'fairy') else 0 for c in world.CAVES])
    L.append('CTXT')
    for i, c in enumerate(world.CAVES):
        L.append('        fdb     ct%d_1,ct%d_2' % (i, i))
    for i, c in enumerate(world.CAVES):
        a, b = world.CAVE_TEXT[c]
        assert len(a) <= 32 and len(b) <= 32, c
        L += ['ct%d_1' % i] + fcb(list(fonts.code(a)) + [0xFF])
        L += ['ct%d_2' % i] + fcb(list(fonts.code(b)) + [0xFF])
    L.append('CGOODS')
    L.append('        fdb     ' + ','.join('cgd%d' % i for i in range(len(world.CAVES))))
    for i, c in enumerate(world.CAVES):
        g = world.CAVE_GOODS[c]
        L.append('cgd%d' % i)
        L.append('        fcb     %d' % len(g) + ''.join(',IT_%s,%d' % (n.upper(), p) for n, p in g))
    # the status lines' pictures
    L.append('HUDI')
    for i, (name, rows) in enumerate(HUD.items()):
        L += fcb([sum(HUDV[c] << (6 - 2 * k) for k, c in enumerate(r)) for r in rows])
    for i, name in enumerate(HUD):
        L.append('FR_%-8s equ     %d' % (name.upper(), i))
    L.append('BICON')
    L.append('        fcb     ' + ','.join('FR_' + n.upper() for n in BICON))
    # text
    for k, v in STRINGS.items():
        assert len(v) <= 32, k
        L += [k] + fcb(list(fonts.code(v)) + [0xFF])
    L.append('SMALLC')
    L += fcb([spread(b, 3) << 2 for b in fonts.small_bytes()])
    L.append('BIGC')
    big = []
    for b in fonts.big_bytes():
        v = spread(b, 5) << 6
        big += [(v >> 8) & 255, v & 255]
    L += fcb(big)
    for ch, nm in (('0', 'C_0'), ('A', 'C_A'), ('B', 'C_B'), ('X', 'C_X')):
        L.append('%-8s equ     %d' % (nm, fonts.CHARS.index(ch)))
    L.append('PIXM    fcb     $C0,$30,$0C,$03')
    L.append('ROW32')
    L += fdb([min(y, 255) * 32 for y in range(256)])
    L += ['DIV14'] + fcb([v // 14 for v in range(256)])
    L += ['MOD7'] + fcb([v % 7 for v in range(256)])
    L += ['ROWY'] + fcb([PTOP + 14 * r for r in range(13)])
    L.append('; a walker\'s step by its steps to a tile (N): across 8/N pixels, down 14/N')
    L.append('SPDT')
    for n in range(41):
        L += fdb([round(2048 / n) if n else 0, round(3584 / n) if n else 0])
    # the sound's tables (NANO BROS.'s)
    L.append(music.effects_asm())
    L.append('NOISE')
    n, bits = 0xACE1, []
    for _ in range(256):
        n = (n >> 1) ^ (0xB400 if n & 1 else 0)
        bits.append(0xFF if n & 1 else 0)
    L += fcb(bits + bits[:128], 32)
    L.append('CTAB')
    for v in range(3):
        for h in (music.AMP[v], -music.AMP[v]):
            L.append('        fcb     %d' % h)
            L.append('        fcb     ' + ','.join(str(music.corr(h, t)) for t in music.ET1))
            L.append('        fcb     ' + ','.join(str(h - music.corr(h, t)) for t in music.ET2))
    kt = [((256 - t) & 255) >> 4 for t in range(256)]
    L += ['KTAB'] + fcb(kt[128:] + kt[:128], 32)
    L += ['CLAMP4'] + fcb([4 * max(0, min(63, v)) for v in range(-64, 64)], 32)
    open(os.path.join(HERE, 'data.asm'), 'w').write('\n'.join(L) + '\n')


def records(parts):
    out = bytearray()
    for a, blob in parts:
        for k in range(0, len(blob), 0x4000):
            chunk = blob[k:k + 0x4000]
            out += bytes([(a + k) >> 16, ((a + k) >> 8) & 255, (a + k) & 255])
            out += len(chunk).to_bytes(2, 'big') + b'\0' + chunk
    out += b'\0' * 6
    return bytes(out)


def save_sector():
    """SCSAVE.DAT as it starts: no game in it (the sum is not 0, so the game
    takes it as none, but writes over it)"""
    b = bytearray(256)
    b[255] = 1
    return bytes(b)


def lwasm(src, out, fmt, sym):
    r = subprocess.run(['lwasm', '--format=' + fmt, '-o', out, '--list=' + out + '.lst',
                        '--symbol-dump=' + sym, src], cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        sys.exit('lwasm %s:\n%s' % (src, (r.stderr or r.stdout)[-6000:]))
    return open(out, 'rb').read()


def syms(path):
    out = {}
    for l in open(path):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


# ---------------------------------------------------------------------------
# a picture of the whole land, as the game draws it
RGB = [(0x07, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x3B, 0x08, 0xFF), (0xCC, 0x00, 0x3B)]


def png(path, w, h, pix):
    raw = b''.join(b'\0' + bytes(pix[y * w * 3:(y + 1) * w * 3]) for y in range(h))

    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                           + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def preview_land(path):
    land = world.land()
    W, H = world.W * 16 * 8 * 2, world.H * 11 * 14
    pix = bytearray(W * H * 3)
    for s, sc in enumerate(land):
        ox, oy = (s % world.W) * 256, (s // world.W) * 154
        for i, t in enumerate(sc):
            rows = art.LAND[t][2]
            for y, r in enumerate(rows):
                for x, c in enumerate(r):
                    col = RGB[art.VAL[c]]
                    for dx in (0, 1):
                        p = ((oy + (i // 16) * 14 + y) * W + ox + (i % 16) * 16 + 2 * x + dx) * 3
                        pix[p:p + 3] = bytes(col)
    png(path, W, H, pix)


def build(previews=True):
    os.makedirs(BUILD, exist_ok=True)
    wparts, rooms = world_data()
    write_data(rooms)
    sets = tilesets()
    parts = wparts + [(XNOTES, music.music_data()), (XSROWS, sprite_rows())]
    for i, s in enumerate(sets):
        parts.append((XTILES + i * 0x800, s))
    assert len(music.music_data()) <= 0x1700
    dat = records(parts)
    open(os.path.join(BUILD, 'SCDATA.DAT'), 'wb').write(dat)
    game = lwasm('sc.asm', os.path.join(BUILD, 'scgame.bin'), 'decb', os.path.join(BUILD, 'sc.sym'))
    s = syms(os.path.join(BUILD, 'sc.sym'))
    assert s['dpend'] <= 0x0F00, 'the direct page is full: $%04X' % s['dpend']
    assert s['progend'] <= 0x8000, 'the game runs into $8000: $%04X' % s['progend']
    assert s['VARHI'] <= 0xFE00, 'the variables run too high: $%04X' % s['VARHI']
    d = disk.blank()
    disk.put(d, 'SCGAME', 'BIN', game, 2, False)
    disk.put(d, 'SCDATA', 'DAT', dat, 1, False)
    disk.put(d, 'SCSAVE', 'DAT', save_sector(), 1, False)
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"SCGAME":EXEC\r'
    disk.put(d, 'SUNCROWN', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'suncrown.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'SUNCROWN%d.DSK' % VERSION), 'wb').write(d)
    if previews:
        preview_land(os.path.join(BUILD, 'land.png'))
    print('game $2A00-$%04X (%d bytes), direct page to $%04X, variables $D000-$%04X; '
          'SCDATA.DAT %d bytes; %d rooms; %d sprites; disk build/suncrown.dsk, SUNCROWN%d.DSK' % (
              s['progend'], s['progend'] - 0x2A00, s['dpend'], s['VARHI'], len(dat), len(rooms),
              len(art.ORDER), VERSION))


if __name__ == '__main__':
    build('--nopng' not in sys.argv)
