#!/usr/bin/env python3
"""build.py -- TOWER SPY, built: TOWERSPY.DSK

    python3 build.py

It makes the pictures, the buildings and the tunes into data (art.py,
levels.py, music.py), compiles every sprite into 6809 code, assembles the
game (lwasm) and puts it all on a disk:

    TOWERSPY.BAS   the loader: RUN"TOWERSPY"
    TSPYC1.BIN     the code for $C000-$DFFF  (physical block $30)
    TSPYC2.BIN     the code for $E000-$FDFF  (block $31)
    TSPYSn.BIN     the compiled sprites and the building's pieces, one 8K
                   block each (blocks $20 up)
    TOWERSPY.BIN   $6000-$7FFF: the data and the start

Each of the block files is LOADMed at $4000 with its block put there
(POKE &HFFA2), as NANO LEDGER's CoCo 3 edition loads.  It needs a CoCo 3
with 512K (or the CoCo 3 Nano) and runs under Tandy's Disk Extended Color
BASIC or SUPER COCO NANO BASIC.

The same disk holds the CoCo 2 edition (build2.py): on a machine that is not
a CoCo 3 the loader goes on at line 200 and loads that instead.
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, 'build')
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'coco2', 'tools'))
import dsk as disk          # noqa: E402
import art                  # noqa: E402
import levels               # noqa: E402
import music                # noqa: E402
import build2               # noqa: E402

LWASM_FALLBACK = '/run/media/tazrog/BackupSSD/archiso-installed-linux/profile/airootfs/usr/local/bin/lwasm'
LWASM = os.environ.get('LWASM') or shutil.which('lwasm') or LWASM_FALLBACK

BANK0 = 0x20            # the first physical block of sprite code
WIN = 0x4000            # where a bank is seen (MMU slot 2)

# ---------------------------------------------------------------------------
# Compiled sprites.  The code is entered with U = the sprite's top-left
# byte + 128 on the screen (128 bytes a line), and writes each byte as it
# must be: an opaque pair with LDD #/STD, an opaque byte with LDA #/STA, a
# byte with one see-through dot with LDA/ANDA/ORA/STA.  Lines with nothing
# on them cost nothing.

U5 = 0x40               # indexed postbytes on U: 5-bit offset
U8 = 0xC8               #   8-bit offset
U16 = 0xC9              #   16-bit offset
U0 = 0xC4               #   no offset


def idx(off):
    if off == 0:
        return [U0]
    if -16 <= off <= 15:
        return [U5 | (off & 0x1F)]
    assert -128 <= off <= 127
    return [U8, off & 0xFF]


def variant(px, shift):
    """the dots shifted right by shift (0 or 1) as bytes: [(mask, data)]
    rows, trimmed to what has anything on it: (rows, xoff, yoff)"""
    h = len(px)
    w = len(px[0]) + shift
    nb = (w + 1) // 2
    grid = []
    for r in px:
        row = [0] * (nb * 2)
        mrow = [1] * (nb * 2)           # 1 see-through
        for x, c in enumerate(r):
            if c:
                row[x + shift] = c
                mrow[x + shift] = 0
        bytes_ = []
        for b in range(nb):
            m = (0xF0 if mrow[2 * b] else 0) | (0x0F if mrow[2 * b + 1] else 0)
            d = (row[2 * b] << 4) | row[2 * b + 1]
            bytes_.append((m, d))
        grid.append(bytes_)
    ys = [y for y in range(h) if any(m != 0xFF for m, d in grid[y])]
    xs = [b for b in range(nb) if any(grid[y][b][0] != 0xFF for y in range(h))]
    y0, y1, x0, x1 = ys[0], ys[-1] + 1, xs[0], xs[-1] + 1
    return [row[x0:x1] for row in grid[y0:y1]], x0, y0


def compile_sprite(rows):
    code = []
    base = 128                          # U - top-left, in bytes
    a = b = None                        # what A and B hold, if known
    for y, row in enumerate(rows):
        if all(m == 0xFF for m, d in row):
            continue
        lo = y * 128 - base
        if lo < -128 or lo + len(row) > 127:
            nb = y * 128 + 128
            d = nb - base
            code += [0x33] + ([U8, d & 0xFF] if -128 <= d <= 127 else [U16, (d >> 8) & 0xFF, d & 0xFF])
            base = nb
            lo = y * 128 - base
        x = 0
        while x < len(row):
            m, d = row[x]
            off = lo + x
            if m == 0xFF:
                x += 1
                continue
            if m == 0 and x + 1 < len(row) and row[x + 1][0] == 0:
                d2 = row[x + 1][1]
                if not (a == d and b == d2):
                    code += [0xCC, d, d2]
                    a, b = d, d2
                code += [0xED] + idx(off)
                x += 2
                continue
            if m == 0:
                if a == d:
                    code += [0xA7] + idx(off)
                elif b == d:
                    code += [0xE7] + idx(off)
                else:
                    code += [0x86, d, 0xA7] + idx(off)
                    a = d
                x += 1
                continue
            code += [0xA6] + idx(off) + [0x84, m, 0x8A, d, 0xA7] + idx(off)
            a = None
            x += 1
    code.append(0x39)
    return bytes(code)


class Banks:
    """8K blocks of data seen at $4000"""

    def __init__(self, first):
        self.first = first
        self.data = [bytearray()]

    def add(self, blob):
        if len(self.data[-1]) + len(blob) > 0x2000:
            self.data.append(bytearray())
        b = self.data[-1]
        at = WIN + len(b)
        b += blob
        return self.first + len(self.data) - 1, at


def build_sprites(banks):
    """the sprite table: for each sprite and variant (dir * 2 + x & 1)
    bank, code address, x offset (bytes), y offset (lines), save width
    (bytes, even), lines"""
    tab = []
    names = []
    for name, px in art.sprites():
        names.append(name)
        for d in (0, 1):
            p = px if d == 0 else art.flip(px)
            for s in (0, 1):
                rows, xo, yo = variant(p, s)
                bank, at = banks.add(compile_sprite(rows))
                sw = len(rows[0]) + (len(rows[0]) & 1)
                assert sw <= 16
                tab.append((bank, at, xo, yo, sw, len(rows)))
    return tab, names


def build_images(banks):
    """the building's pieces, raw bytes in a bank: {name: (bank, address)}"""
    out = {}

    def put(name, rows):
        packed = art.pack(rows)
        blob = bytes([len(packed[0]), len(packed)]) + b''.join(packed)
        out[name] = banks.add(blob)

    def put_raw(name, blob):
        out[name] = banks.add(blob)

    put('i_door_b', art.door(7, 13, 5))
    stars = [((x * 37 + 11) % 236 + 10, (x * 53 + 7) % 30) for x in range(26)]
    roofstars = [((x * 41 + 3) % 236 + 10, (x * 29 + 5) % 20) for x in range(16)]
    kinds = [('k_sky', art.sky_lines(stars)), ('k_roof', art.roof_lines(roofstars)),
             ('k_office', art.interior_lines()), ('k_garage', art.garage_lines()),
             ('k_ground', art.ground_lines())]
    # the floors of the roof, the offices and the garage, for a lift's shaft
    slabs = b''
    for name in ('k_roof', 'k_office', 'k_garage'):
        slabs += b''.join(art.pack(dict(kinds)[name][28:32]))
    put_raw('i_slabs', slabs)
    put('i_door_r', art.door(6, 14, 12))
    put('i_door_o', art.DOOR_OPEN)
    put('i_lamp', art.colour(art.LAMP_ROWS, art.LAMP_KEY))
    put('i_car', art.lift_car())
    put('i_getaway', art.img(art.GETAWAY, art.GETAWAY_KEY))
    put_raw('i_shaft', b''.join(art.pack([art.SHAFT_ROW])))
    # the plates: floor numbers 1-28 for storeys 29 down to 2, R and B
    plates = bytearray()
    for s in range(32):
        if s == 1:
            t = 'R'
        elif 2 <= s <= 29:
            t = str(30 - s)
        elif s == 30:
            t = 'B'
        else:
            t = None
        rows = art.plate(t) if t else [[14] * 8 for _ in range(7)]
        plates += b''.join(art.pack(rows))
    put_raw('i_plates', bytes(plates))           # 28 bytes each: 4 wide, 7 lines
    small = set(b for b, a in out.values())
    assert len(small) == 1, 'the small pictures must share a bank'
    out['img'] = (small.pop(), 0)
    banks.data.append(bytearray())          # the storeys' kinds from a bank of their own
    for name, lines in kinds:
        blob = b''.join(art.pack(lines))
        assert len(blob) == 32 * 128
        out[name] = banks.add(blob)
    return out


# ---------------------------------------------------------------------------
# The font: 5x7 capitals, figures and a few marks, made for this game.
FONT = {
    ' ': [], '0': ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
    '1': ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    '2': ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    '3': ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    '4': ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    '5': ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
    '6': ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
    '7': ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    '8': ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    '9': ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    'A': ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    'B': ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    'C': ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    'D': ["11100", "10010", "10001", "10001", "10001", "10010", "11100"],
    'E': ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    'F': ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    'G': ["01110", "10001", "10000", "10111", "10001", "10001", "01111"],
    'H': ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    'I': ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    'J': ["00111", "00010", "00010", "00010", "00010", "10010", "01100"],
    'K': ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    'L': ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    'M': ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    'N': ["10001", "10001", "11001", "10101", "10011", "10001", "10001"],
    'O': ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    'P': ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    'Q': ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    'R': ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    'S': ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    'T': ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    'U': ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    'V': ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    'W': ["10001", "10001", "10001", "10101", "10101", "10101", "01010"],
    'X': ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    'Y': ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    'Z': ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    ':': ["00000", "01100", "01100", "00000", "01100", "01100", "00000"],
    '-': ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    '.': ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    ',': ["00000", "00000", "00000", "00000", "01100", "00100", "01000"],
    '!': ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
    '?': ["01110", "10001", "00001", "00110", "00100", "00000", "00100"],
    "'": ["00100", "00100", "01000", "00000", "00000", "00000", "00000"],
    '/': ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    '(': ["00010", "00100", "01000", "01000", "01000", "00100", "00010"],
    ')': ["01000", "00100", "00010", "00010", "00010", "00100", "01000"],
    '=': ["00000", "00000", "11111", "00000", "11111", "00000", "00000"],
    '*': ["00000", "00100", "10101", "01110", "10101", "00100", "00000"],
    '>': ["01000", "00100", "00010", "00001", "00010", "00100", "01000"],
    '<': ["00010", "00100", "01000", "10000", "01000", "00100", "00010"],
}


def font_asm():
    out = ['; font.asm -- made by build.py: 5x7 characters 32-95, 7 bytes each (bits 7-3)', 'font']
    for c in range(32, 96):
        g = FONT.get(chr(c), FONT['?'] if chr(c) not in ' ' else [])
        rows = [int(r, 2) << 3 for r in g] + [0] * (7 - len(g))
        out.append('        fcb     ' + ','.join('$%02X' % v for v in rows))
    return '\n'.join(out) + '\n'


# ---------------------------------------------------------------------------

def gen_data(tab, names, imgs, nbanks):
    out = ['; gen.asm -- made by build.py', '']
    for i, n in enumerate(names):
        out.append('S_%-10s equ     %d' % (n.upper(), i))
    for n, (bank, at) in imgs.items():
        out.append('%-12s equ     $%04X' % (n.upper(), at))
        out.append('%-12s equ     $%02X' % ('B' + n.upper(), bank))
    out.append('NBANKS       equ     %d' % nbanks)
    out.append('')
    out.append('; the sprites: bank, code, x offset, y offset, save width, lines, -, -')
    out.append('sprtab')
    for bank, at, xo, yo, sw, h in tab:
        out.append('        fcb     $%02X' % bank)
        out.append('        fdb     $%04X' % at)
        out.append('        fcb     %d,%d,%d,%d,0' % (xo, yo, sw, h))
    out.append('')
    out.append('; palettes: RGB at full, fading, black, the lights out; then composite')
    out.append('pals')
    for p in art.palettes():
        out.append('        fcb     ' + ','.join('$%02X' % v for v in p))
    return '\n'.join(out) + '\n'


def syms(path):
    out = {}
    for l in open(path):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


def decb_segments(b):
    segs, i = [], 0
    while True:
        t = b[i]
        n = int.from_bytes(b[i + 1:i + 3], 'big')
        a = int.from_bytes(b[i + 3:i + 5], 'big')
        if t == 0xFF:
            return segs, a
        segs.append((a, bytes(b[i + 5:i + 5 + n])))
        i += 5 + n


def decb_file(segs, start):
    out = bytearray()
    for a, data in segs:
        for k in range(0, len(data), 0xFF00):
            part = data[k:k + 0xFF00]
            out += bytes([0]) + len(part).to_bytes(2, 'big') + (a + k).to_bytes(2, 'big') + part
    return bytes(out + bytes([0xFF, 0, 0]) + start.to_bytes(2, 'big'))


def assemble():
    r = subprocess.run([LWASM, '--format=decb', '-o', os.path.join(BUILD, 'tspy.bin'),
                        '--list=' + os.path.join(BUILD, 'tspy.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, 'tspy.sym'), 'tspy.asm'],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        print(r.stdout[-8000:], r.stderr[-8000:])
        sys.exit(1)
    return open(os.path.join(BUILD, 'tspy.bin'), 'rb').read(), syms(os.path.join(BUILD, 'tspy.sym'))


def main():
    os.makedirs(BUILD, exist_ok=True)
    banks = Banks(BANK0)
    tab, names = build_sprites(banks)
    banks.data.append(bytearray())
    imgs = build_images(banks)
    nbanks = len(banks.data)
    assert BANK0 + nbanks <= 0x30, 'too many sprite banks'
    lev, counts = levels.asm()
    open(os.path.join(HERE, 'gen.asm'), 'w').write(gen_data(tab, names, imgs, nbanks))
    open(os.path.join(HERE, 'levels.asm'), 'w').write(lev)
    open(os.path.join(HERE, 'music.asm'), 'w').write(music.asm())
    open(os.path.join(HERE, 'font.asm'), 'w').write(font_asm())
    binf, sym = assemble()
    segs, start = decb_segments(binf)
    mem = {}
    for a, data in segs:
        for k, v in enumerate(data):
            assert (0x6000 <= a + k < 0x8000) or (0xC000 <= a + k < 0xFE00), \
                'code or data outside $6000-$7FFF and $C000-$FDFF: $%04X' % (a + k)
            mem[a + k] = v
    assert 0x6000 <= start < 0x8000

    def part(lo, hi, at, st):
        used = [a for a in mem if lo <= a < hi]
        a0, a1 = min(used), max(used) + 1
        return decb_file([(at + a0 - lo, bytes(mem.get(a, 0) for a in range(a0, a1)))], st)

    files = [('TSPYC1', part(0xC000, 0xE000, 0x4000, 0x4000), 0x30),
             ('TSPYC2', part(0xE000, 0xFE00, 0x4000, 0x4000), 0x31)]
    for i, b in enumerate(banks.data):
        files.append(('TSPYS%d' % i, decb_file([(WIN, bytes(b))], WIN), BANK0 + i))
    main_part = part(0x6000, 0x8000, 0x6000, start)
    # a CoCo 3 with 128K has blocks $30-$3F only, and $20 is $30 again
    # the CoCo 2 edition: its own files, and the loader's lines from 200
    files2, lines2 = build2.build(LWASM, FONT, decb_segments, decb_file, syms)
    lines = ['10 CLS:PRINT"TOWER SPY":PRINT"LOADING...":CLEAR 200,&H2DFF',
             '20 IF PEEK(&HFFFE)<>140 THEN 200',
             '25 POKE&HFFA2,&H20:POKE&H4000,85:POKE&HFFA2,&H30:POKE&H4000,170:'
             'POKE&HFFA2,&H20:M=PEEK(&H4000):POKE&HFFA2,58:IF M<>85 THEN PRINT"TOWER SPY NEEDS 512K":END']
    n = 30
    for name, f, blk in files:
        lines.append('%d POKE&HFFA2,%d:LOADM"%s"' % (n, blk, name))
        n += 10
    lines.append('%d POKE&HFFA2,58:LOADM"TOWERSPY":EXEC' % n)
    assert n < 200
    lines += lines2
    bas = '\r'.join(lines) + '\r'
    d = disk.blank()
    disk.put(d, 'TOWERSPY', 'BAS', bas.encode(), 0, True)
    for name, f, blk in files:
        disk.put(d, name, 'BIN', f, 2, False)
    disk.put(d, 'TOWERSPY', 'BIN', main_part, 2, False)
    for name, f in files2:
        disk.put(d, name, 'BIN', f, 2, False)
    open(os.path.join(BUILD, 'towerspy.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'TOWERSPY.DSK'), 'wb').write(d)
    hi = max(a for a in mem if a >= 0xC000)
    lo = max(a for a in mem if a < 0x8000)
    print('code $C000-$%04X (to $FDFF), data $6000-$%04X (to $7FFF), %d sprite banks (%s bytes)' % (
        hi, lo, nbanks, '+'.join(str(len(b)) for b in banks.data)))
    print('levels (lifts, doors, lamps, files):', counts)
    print('variables end $%04X' % sym.get('VAREND', 0))


if __name__ == '__main__':
    main()
