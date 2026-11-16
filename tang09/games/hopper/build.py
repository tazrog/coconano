#!/usr/bin/env python3
"""build.py -- HOPPER from its sources to a Disk BASIC disk.

    python3 build.py            -> build/hopper.dsk, and HOPPER<n>.DSK

What goes on the disk:

  HOPPER.BAS    RUN"HOPPER": LOADMs the game and starts it
  HOPGAME.BIN   the game itself (hopper.asm and what it includes)
  HOPDATA.DAT   what the game reads into the extended memory itself
                (records: an address, 3 bytes, a count, 2, a format, 1, the
                bytes): the pictures, the music's notes
  HOPSCORE.DAT  the hall of fame, a sector, written back by the game

The extended memory, while the game runs:

  $00000  the masked pictures (the frog and its like): each one's three
          bands x four positions x its rows of (mask, data) byte pairs
  $10000  the music, made from its notes by the game as it loads
  $F0000  the lane things' pictures and the still rows' images, copied
          into RAM at OBJB and STILLB
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import art
import fonts
import layout as L
import music
import dsk as disk

BUILD = os.path.join(HERE, 'build')
VERSION = 5
XSPR = 0x00000
XRAM = 0xF0000
OBJB = 0x9800                    # the lane things' pictures, in RAM
GAME = 0x2A00

BANDNO = {'s0': 0, 's1': 1, 'art': 2, 'mono': 3}
BG = {'road': 0x00, 'river': 0xAA}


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


def pack_row(pixels):
    """colour indices (4 a byte) -> bytes"""
    out = []
    for k in range(0, len(pixels), 4):
        b = 0
        for i in range(4):
            b = (b << 2) | pixels[k + i]
        out.append(b)
    return out


# ---------------------------------------------------------------------------
# the lane things: opaque, in four positions, their background in the bytes
# they only partly cover
OBJKINDS = []        # (name, rows of colour indices, background index)


def objects():
    car_rows = {k: art.grid(v, art.ART) for k, v in art.CARS.items()}
    kinds = [('car1', car_rows['car1'], 0), ('dozer', car_rows['dozer'], 0),
             ('car3', car_rows['car3'], 0), ('racer', car_rows['racer'], 0),
             ('truck', car_rows['truck'], 0)]
    for n, w in (('log3', 27), ('log4', 36), ('log6', 55)):
        kinds.append((n, art.grid(art.log(w), art.S0), 2))
    for g in (2, 3):
        for fr in ('turtle1', 'turtle2', 'turtle3', 'dive1', 'dive2'):
            rows = art.grid(art.TURTLE[fr], art.S0)
            kinds.append(('t%d%s' % (g, fr[-1] if fr.startswith('turtle') else fr[-1] + 'd'),
                          [sum((list(r) for _ in range(g)), []) for r in rows], 2))
    for fr in ('croc_shut', 'croc_open'):
        kinds.append((fr, art.grid(art.CROC[fr], art.S0), 2))
    return kinds


def obj_bytes(rows, bgc, s):
    """one position (s pixels in) of an object: nb bytes a row"""
    w = len(rows[0])
    nb = (w + 3 + 3) // 4
    out = []
    for r in rows:
        px = [bgc] * s + list(r) + [bgc] * (nb * 4 - s - w)
        out += pack_row(px)
    return nb, out


# ---------------------------------------------------------------------------
# the masked pictures: in each band, four positions, rows of (mask, data)
MASKED = []          # (name, rows of part letters, colour maps by band)


def masked_list():
    out = []
    for name, rows in art.frog_frames():
        out.append(('f_' + name, rows, art.FROGCOL))
    for name, rows in art.DEATH.items():
        out.append(('d_' + name, rows, art.DEATHCOL))
    for name, rows in art.frog_frames():        # (in the frog's order: MK_L_ + MK_F_)
        out.append(('l_' + name, rows, art.LADYCOL))
    out.append(('fly', [r.replace('y', 'S').replace('r', 'E') for r in art.FLY],
                {b: {'S': 1, 'E': 3} for b in ('s0', 's1', 'art')}))
    out.append(('crochead', [r.replace('g', 'B').replace('y', 'S').replace('r', 'E') for r in art.CROC_HEAD],
                {b: {'B': 0, 'S': 1, 'E': 3} for b in ('s0', 's1', 'art')}))
    # the snake and the otter: two pictures heading left, then two heading right
    for i, sn in enumerate((art.SNAKE1, art.SNAKE2)):
        out.append(('snake%d' % (i + 1), sn, {'s0': art.SNAKECOL['s0'], 's1': art.SNAKECOL['s1'],
                                             'art': art.SNAKECOL['s1']}))
    for i, sn in enumerate((art.SNAKE1, art.SNAKE2)):
        out.append(('snake%dr' % (i + 1), [r[::-1] for r in sn],
                    {'s0': art.SNAKECOL['s0'], 's1': art.SNAKECOL['s1'], 'art': art.SNAKECOL['s1']}))
    for i, ot in enumerate((art.OTTER1, art.OTTER2)):
        out.append(('otter%d' % (i + 1), ot, art.OTTERCOL))
    for i, ot in enumerate((art.OTTER1, art.OTTER2)):
        out.append(('otter%dr' % (i + 1), [r[::-1] for r in ot], art.OTTERCOL))
    return out


def masked_bytes(rows, cmap, s):
    w, h = len(rows[0]), len(rows)
    nb = (w + 3 + 3) // 4
    out = []
    for r in rows:
        data, mask = [], []
        for x in range(nb * 4):
            i = x - s
            ch = r[i] if 0 <= i < w else '.'
            if ch == '.':
                data.append(0)
                mask.append(3)
            else:
                data.append(cmap[ch])
                mask.append(0)
        db, mb = pack_row(data), pack_row(mask)
        for m, d in zip(mb, db):
            out += [m, d]
    return nb, out


def build_masked():
    """(xmem blob, [(name, address, nb, h)])"""
    blob = bytearray()
    table = []
    for name, rows, cmaps in masked_list():
        h = len(rows)
        addr = XSPR + len(blob)
        nb = None
        for band in ('s0', 's1', 'art'):
            for s in range(4):
                nb, b = masked_bytes(rows, cmaps[band], s)
                blob += bytes(b)
        table.append((name, addr, nb, h))
    assert len(blob) < 0x10000
    return bytes(blob), table


# ---------------------------------------------------------------------------
# the still rows' images: the hedge with its bays, and a sidewalk
def still_rows():
    hedge = art.grid(art.HEDGE, art.S0)
    home = []
    for r in range(12):
        row = [hedge[r][x % 8] for x in range(128)]
        if r == 0:
            row = [0] * 128
        for hx in L.HOME_X:
            bx = hx + 4 - L.BAYW // 2
            if r >= 3:
                for x in range(bx, bx + L.BAYW):
                    row[x] = 2
        home += pack_row(row)
    side = []
    for row in art.grid(art.sidewalk(), art.S1):
        side += pack_row(row)
    return bytes(home), bytes(side)


# ---------------------------------------------------------------------------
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


def rowcopy_asm():
    """ROWCPY: for each width n (1-16) a routine that copies n bytes a row
    for ten rows, from U (rows end to end) to X (32 bytes a row)"""
    L_ = ['; rowcopy.asm -- made by build.py: do not edit']
    L_.append('ROWCPY')
    L_ += ['        fdb     rc%d' % n for n in range(0, 17)]
    L_.append('rc0     rts')
    for n in range(1, 17):
        L_.append('rc%d' % n)
        for r in range(10):
            base = (r % 4) * 32 - 64
            if r and r % 4 == 0:
                L_.append('        leax    128,x')
            k = 0
            while k < n:
                left = n - k
                if left >= 4:
                    L_.append('        pulu    d,y')
                    L_.append('        std     %d,x' % (base + k))
                    L_.append('        sty     %d,x' % (base + k + 2))
                    k += 4
                elif left >= 2:
                    L_.append('        pulu    d')
                    L_.append('        std     %d,x' % (base + k))
                    k += 2
                else:
                    L_.append('        pulu    a')
                    L_.append('        sta     %d,x' % (base + k))
                    k += 1
        L_.append('        rts')
    # the same, cut: n bytes a row from rows ob_sk bytes longer
    L_.append('ROWCPK')
    L_ += ['        fdb     rq%d' % n for n in range(0, 17)]
    L_.append('rq0     rts')
    for n in range(1, 17):
        L_.append('rq%d' % n)
        for r in range(10):
            base = (r % 4) * 32 - 64
            if r and r % 4 == 0:
                L_.append('        leax    128,x')
            k = 0
            while k < n:
                left = n - k
                if left >= 4:
                    L_.append('        pulu    d,y')
                    L_.append('        std     %d,x' % (base + k))
                    L_.append('        sty     %d,x' % (base + k + 2))
                    k += 4
                elif left >= 2:
                    L_.append('        pulu    d')
                    L_.append('        std     %d,x' % (base + k))
                    k += 2
                else:
                    L_.append('        pulu    a')
                    L_.append('        sta     %d,x' % (base + k))
                    k += 1
            if r < 9:
                L_.append('        ldb     <ob_sk')
                L_.append('        leau    b,u')
        L_.append('        rts')
    return '\n'.join(L_) + '\n'


SPLITS = [24, 96, 108, 168, 180]  # the bands' first lines (where the mode changes)
FSLINE = 192                      # the field sync falls as line 192 begins
FSWAIT = 189                      # from here the interrupt looks for it


def lane_table(objidx, later=False):
    """the lanes' first state, LN_SIZE bytes each (defs.asm)"""
    out = []
    for i, ln in enumerate(L.LANES):
        row = ln['row']
        road = L.BAND[row] == 'art'
        kind = ln['kind']
        objs = []
        for k, x0 in enumerate(ln['xs']):
            fl = 0
            if kind == 'turt':
                kn = 't%d1' % ln['group']
                dive = list(ln.get('dive', []))
                if later and row == 4:
                    dive = dive + [0]
                if k in dive:
                    fl |= 1
            else:
                kn = kind
            if later and row == 3 and k == 1:      # a crocodile among the logs
                kn, fl = 'croc_shut', 2
            objs.append((x0 % L.WRAP, objidx[kn], fl))
        assert len(objs) <= 4
        v = round(ln['v'] * 256)
        rec = [row, 0x00 if road else 0xAA, 0, 0, (v >> 8) & 255, v & 255, len(objs),
               0 if road else (2 if kind == 'turt' else 1), 0, 0, DIVESEQ[0][1],
               1 if row == 9 else (2 if row == 13 else 0)]
        for o in objs:
            rec += list(o)
        rec += [0] * (24 - len(rec))
        rec += [max(L.OBJW[kind] * (ln.get('group', 1)), L.OBJW['croc'] if later and row == 3 else 0), 0]
        out += rec
    return out


DIVESEQ = [(0, 150), (3, 18), (4, 18), (5, 50), (4, 18), (3, 18)]


def spread(bits, n):
    v = 0
    for i in range(n):
        if bits & (0x80 >> i):
            v |= 3 << (2 * (n - 1 - i))
    return v


STRINGS = {
    's_1up': '1-UP', 's_hisc': 'HI-SCORE', 's_time': 'TIME', 's_start': 'START',
    's_over': 'GAME OVER', 's_round': 'ROUND CLEAR', 's_timen': 'TIME ',
    's_title': 'H O P P E R', 's_nano': 'A COCO NANO GAME', 's_press': 'SPACE OR FIRE',
    's_swap': 'C SWAPS COLOURS', 's_hof': 'HALL OF FAME', 's_great': 'A GREAT SCORE!',
    's_enter': 'YOUR INITIALS', 's_ihelp1': 'UP/DOWN: LETTER', 's_ihelp2': 'FIRE: NEXT',
    's_ver': 'VERSION %d' % VERSION,
}


def write_data(objtab, mtab, still_addrs):
    D = ['; data.asm -- made by build.py: do not edit', '']
    open(os.path.join(HERE, 'config.asm'), 'w').write(
        '; config.asm -- made by build.py: do not edit\nVERSION equ     %d\nQUICK   equ     %d\n'
        % (VERSION, 1 if os.environ.get('HOP_QUICK') else 0))
    objidx = {name: i for i, (name, addr, nb, w, bgc) in enumerate(objtab)}
    D.append('; the lane things: (picture address, bytes a row, width)')
    D.append('OBJT')
    for i, (name, addr, nb, w, bgc) in enumerate(objtab):
        D.append('        fdb     $%04X' % addr)
        D.append('        fcb     %d,%d' % (nb, w))
    for i, (name, addr, nb, w, bgc) in enumerate(objtab):
        D.append('OK_%-10s equ     %d' % (name.upper(), i))
    D.append('; and for drawing: each picture in its four places (8 bytes), its bytes a row, width')
    D.append('OBJS')
    for name, addr, nb, w, bgc in objtab:
        D += fdb([addr + k * nb * 10 for k in range(4)])
    D.append('OBJNB')
    D += fcb([nb for name, addr, nb, w, bgc in objtab])
    D.append('OBJWD')
    D += fcb([w for name, addr, nb, w, bgc in objtab])
    D.append('; the masked pictures: (address, bytes a row, rows)')
    D.append('MSKT')
    for name, addr, nb, h in mtab:
        D.append('        fdb     $%04X' % (addr & 0xFFFF))
        D.append('        fcb     %d,%d' % (nb, h))
    D.append('MSKTEND')
    for i, (name, addr, nb, h) in enumerate(mtab):
        D.append('MK_%-12s equ     %d' % (name.upper(), i))
    D.append('; each line\'s band (0 S0, 1 S1, 2 ART, 3 MONO), for the masked pictures')
    D.append('LINEBAND')
    D += fcb([BANDNO[L.BAND[y // L.ROWH]] for y in range(192)] + [2] * 64)
    D.append('LINEROW')
    D += fcb([min(y // L.ROWH, 15) for y in range(256)])
    D.append('ROWOFF')
    D += fdb([r * L.ROWH * 32 for r in range(16)])
    D.append('HIBIT')                  # a byte's first set bit from the left (0-7)
    D += fcb([(8 - v.bit_length()) if v else 0 for v in range(256)])
    D.append('CLRHI')                  # and the byte without it
    D += fcb([v & ~(1 << (v.bit_length() - 1)) if v else 0 for v in range(256)])
    D.append('COLGE')                  # columns c on (c 0-32), 4 bytes, column 0 at bit 7
    for c in range(33):
        m = 0
        for k in range(c, 32):
            m |= 1 << (31 - k)
        D += fcb([(m >> 24) & 255, (m >> 16) & 255, (m >> 8) & 255, m & 255])
    D.append('BIT16')
    D += fdb([1 << r for r in range(16)])
    # the bands, for the HS interrupt's split: from the field sync (seen on
    # line 192), the top band's mode and the lines to the first edge; then
    # at each edge (the line before the band begins) its mode and the lines
    # to the next; then 0: look for the next sync
    def spl(modes):
        out = [modes[0], 262 - FSLINE + SPLITS[0] - 1]
        for k, y in enumerate(SPLITS):
            nxt = SPLITS[k + 1] if k + 1 < len(SPLITS) else FSWAIT + 1
            out += [modes[k + 1], nxt - y]
        return out + [0]
    play = [L.MODEBYTE[L.BAND[0]]] + [L.MODEBYTE[L.BAND[y // L.ROWH]] for y in SPLITS]
    D.append('SPLTAB')
    D += fcb(spl(play)[:-1])
    D.append('SPLEND  fcb     0')
    D.append('ARTTAB')
    D += fcb(spl([L.MODEBYTE['art']] * len(play)))
    # the lanes (their first states are up with the pictures: still_addrs)
    lo = [255] * 16
    for i, ln in enumerate(L.LANES):
        lo[ln['row']] = i
    D.append('LANEOF')
    D += fcb(lo)
    mul = [min(255, round(128 * min(L.SPEEDMAX, L.SPEED0 * L.SPEEDUP ** k))) for k in range(L.SPEEDN)]
    D.append('SPEEDMUL')
    D += fcb(mul)
    D.append('SPEEDN  equ     %d' % len(mul))
    D.append('DIVESEQ')
    D += fcb([v for p in DIVESEQ for v in p])
    D.append('DIVEN   equ     %d' % len(DIVESEQ))
    D.append('BAYX')
    D += fcb(L.HOME_X)
    # the little pictures on the bottom line (a bit a pixel)
    D.append('LIFEIC')
    D += fcb([0b01001000, 0b11111100, 0b01111000, 0b11111100, 0b10000100])
    D.append('FLAGIC')
    D += fcb([0b01111000, 0b01111100, 0b01000000, 0b01000000, 0b11100000])
    D.append('BARPART')
    D += fcb([(1 << b) - 1 for b in range(8)])
    # the font: 5 x 7, in colour pixels (a cell of 8: 2 bytes a row) and in bits
    big = fonts.big_bytes()
    D.append('BIGC')
    bc = []
    for b in big:
        v = spread(b, 5) << 6
        bc += [(v >> 8) & 255, v & 255]
    D += fcb(bc)
    D.append('MONOC')
    D += fcb([b >> 1 for b in big])
    D.append('C_0     equ     %d' % fonts.CHARS.index('0'))
    D.append('C_SP    equ     0')
    for k, v in STRINGS.items():
        assert len(v) <= 16, k
        D.append(k)
        D += fcb(list(fonts.code(v)) + [0xFF])
    D.append('s_save  fcc     "SAVING THE HALL OF FAME..."')
    D.append('        fcb     0')
    for n in (10, 50, 200, 1000):
        D.append('SC%d' % n)
        D += fcb(bcd(n))
    D.append('HSTAB')
    for sc, nm in HSDEF:
        D += fcb(bcd(sc) + list(fonts.code(nm)))
    D.append('hs_trk  fcb     0')
    D.append('hs_sec  fcb     0')
    D.append('hs_drv  fcb     0')
    D.append('hs_err  fcb     0')
    # blue and orange swapped: by a byte, centred (index it signed)
    sw = []
    for b in range(256):
        v = 0
        for sh in (0, 2, 4, 6):
            q = (b >> sh) & 3
            v |= {1: 2, 2: 1}.get(q, q) << sh
        sw.append(v)
    D.append('SWAPT0')
    D += fcb(sw[128:] + sw[:128])
    D.append('SWAPTAB equ     SWAPT0+128')
    # the music and the sounds
    for k, (name, pats, loops) in enumerate(music.TRACKS):
        D.append('MU_%-8s equ     %d' % (name, k + 1))
    D.append('XNOTES  equ     $%05X' % music.XNOTES)
    D.append('XMUS    equ     $%05X' % music.XMUS)
    D.append(music.effects_asm())
    D.append('NOISE')
    n, bits = 0xACE1, []
    for _ in range(256):
        n = (n >> 1) ^ (0xB400 if n & 1 else 0)
        bits.append(0xFF if n & 1 else 0)
    bits += bits[:128]
    D += fcb(bits)
    D.append('CTAB')
    for v in range(3):
        for h in (music.AMP[v], -music.AMP[v]):
            D.append('        fcb     %d' % h)
            D.append('        fcb     ' + ','.join(str(music.corr(h, t)) for t in music.ET1))
            D.append('        fcb     ' + ','.join(str(h - music.corr(h, t)) for t in music.ET2))
    kt = [((256 - t) & 255) >> 4 for t in range(256)]
    kt = kt[128:] + kt[:128]
    D.append('KTAB')
    D += fcb(kt)
    D.append('CLAMP4')
    D += fcb([4 * max(0, min(63, v)) + 2 for v in range(-64, 64)])
    for k, v in still_addrs.items():
        D.append('%-8s equ     $%04X' % (k, v))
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


def build():
    os.makedirs(BUILD, exist_ok=True)
    # the lane things, end to end in RAM from OBJB
    objtab, oblob = [], bytearray()
    for name, rows, bgc in objects():
        addr = OBJB + len(oblob)
        nb = None
        for s in range(4):
            nb, b = obj_bytes(rows, bgc, s)
            oblob += bytes(b)
        objtab.append((name, addr, nb, len(rows[0]), bgc))
    home, side = still_rows()
    still = {'HOMEIMG': OBJB + len(oblob), 'SIDEIMG': OBJB + len(oblob) + len(home)}
    oblob += home + side
    # the lanes' first states, each round's (up here, out of the game's room)
    objidx = {name: i for i, (name, addr, nb, w, bgc) in enumerate(objtab)}
    for name, later in (('LANEINIT', False), ('LANEINIT2', True)):
        still[name] = OBJB + len(oblob)
        oblob += bytes(lane_table(objidx, later=later))
    still['OBJEND'] = OBJB + len(oblob)
    masked, mtab = build_masked()
    write_data(objtab, mtab, still)
    open(os.path.join(HERE, 'rowcopy.asm'), 'w').write(rowcopy_asm())
    mus = music.notes_blob()
    dat = records([(XSPR, masked, 0), (XRAM, bytes(oblob), 0), (music.XNOTES, mus, 0)])
    open(os.path.join(BUILD, 'HOPDATA.DAT'), 'wb').write(dat)
    game = lwasm('hopper.asm', os.path.join(BUILD, 'hopgame.bin'), 'decb', os.path.join(BUILD, 'hopper.sym'))
    s = syms(os.path.join(BUILD, 'hopper.sym'))
    assert s['dpend'] <= 0x0F00, 'the direct page is full: $%04X' % s['dpend']
    assert s['progend'] <= 0x8000, 'the game runs into $8000: $%04X' % s['progend']
    assert still['OBJEND'] <= s.get('VARLO', 0xC000), 'the pictures run into the variables'
    d = disk.blank()
    disk.put(d, 'HOPGAME', 'BIN', game, 2, False)
    disk.put(d, 'HOPDATA', 'DAT', dat, 1, False)
    disk.put(d, 'HOPSCORE', 'DAT', scores_sector(), 1, False)
    bas = '10 POKE 65497,0:CLEAR 200,&H29FF:LOADM"HOPGAME":EXEC\r'
    disk.put(d, 'HOPPER', 'BAS', bas.encode(), 0, True)
    open(os.path.join(BUILD, 'hopper.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'HOPPER%d.DSK' % VERSION), 'wb').write(d)
    print('game $2A00-$%04X (%d bytes), direct page to $%04X; lane pictures %d bytes '
          '($%04X-$%04X); masked pictures %d bytes; HOPDATA.DAT %d bytes; disk build/hopper.dsk' % (
              s['progend'], s['progend'] - GAME, s['dpend'], len(oblob), OBJB, still['OBJEND'],
              len(masked), len(dat)))


HSDEF = [(14760, 'KON'), (12310, 'FRG'), (10250, 'HOP'), (8940, 'LOG'), (7520, 'CAR'),
         (6100, 'NAN'), (4880, 'COC'), (3560, 'TRT'), (2240, 'LIL'), (1030, 'PAD')]


def scores_sector():
    b = bytearray(256)
    b[0:4] = b'HPHF'
    k = 4
    for sc, nm in HSDEF:
        b[k:k + 6] = bytes(bcd(sc)) + fonts.code(nm)
        k += 6
    b[255] = (-sum(b[:255])) & 255
    return bytes(b)


if __name__ == '__main__':
    build()
