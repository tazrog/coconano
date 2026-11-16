#!/usr/bin/env python3
"""build.py -- NANO LEDGER, built.

    python3 build.py          -> build/ledger.dsk and LEDGER.DSK
    python3 build.py --demo   -> also build/demo.dsk: the program with two
                                 years of made-up transactions, to try the
                                 reports on

It writes font.asm (the 4x7 characters, below), assembles the program
(lwasm) and puts it on a disk:

    LEDGER.BAS   the loader: RUN"LEDGER"
    LEDGERH.BIN  the program's top part, for $8000 up: LOADMed at $2A00
                 with a few bytes at $7F00 that move it under the ROMs
    LEDGER.BIN   the rest, at $2A00

The ledger's own files (FINCAT.DAT, FINPAY.DAT, FINyyyy.DAT) are made by
the program the first time it saves.
"""
import datetime
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, 'build')
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import dsk as disk

# ---------------------------------------------------------------------------
# The font: 4 dots wide, 7 lines (1-7 of the cell's 8; line 0 is the gap
# between rows), and a dot's gap after it (a cell is 5 dots across).
# Capitals and figures are 6 high (lines 1-6), small letters 5 (lines 2-6)
# with their tails on line 7.
G = {}


def glyph(ch, *rows, top=1):
    rows = list(rows)
    out = [0] * 8
    for i, r in enumerate(rows):
        assert len(r) == 4, (ch, r)
        v = 0
        for k, c in enumerate(r):
            if c == '#':
                v |= 0x80 >> k
        out[top + i] = v
    G[ch] = out


def small(ch, *rows):
    """a small letter: 5 rows from line 2, a 6th is its tail"""
    glyph(ch, *rows, top=2)


glyph(' ')
glyph('!', '.#..', '.#..', '.#..', '.#..', '....', '.#..')
glyph('"', '#.#.', '#.#.')
glyph('#', '.#.#', '####', '.#.#', '####', '.#.#')
glyph('$', '.#..', '.###', '#...', '.##.', '...#', '###.', '.#..')
glyph('%', '#..#', '...#', '..#.', '.#..', '#...', '#..#')
glyph('&', '.#..', '#.#.', '.#..', '##.#', '#.#.', '.#.#')
glyph("'", '.#..', '.#..')
glyph('(', '..#.', '.#..', '.#..', '.#..', '.#..', '..#.')
glyph(')', '.#..', '..#.', '..#.', '..#.', '..#.', '.#..')
glyph('*', '....', '#..#', '.##.', '####', '.##.', '#..#')
glyph('+', '....', '.#..', '.#..', '###.', '.#..', '.#..')
glyph(',', '.#..', '#...', top=6)
glyph('-', '###.', top=4)
glyph('.', '.#..', top=6)
glyph('/', '...#', '..#.', '..#.', '.#..', '.#..', '#...')
glyph('0', '.##.', '#..#', '#.##', '##.#', '#..#', '.##.')
glyph('1', '..#.', '.##.', '..#.', '..#.', '..#.', '.###')
glyph('2', '.##.', '#..#', '...#', '..#.', '.#..', '####')
glyph('3', '###.', '...#', '.##.', '...#', '...#', '###.')
glyph('4', '#..#', '#..#', '#..#', '####', '...#', '...#')
glyph('5', '####', '#...', '###.', '...#', '...#', '###.')
glyph('6', '.##.', '#...', '###.', '#..#', '#..#', '.##.')
glyph('7', '####', '...#', '..#.', '..#.', '.#..', '.#..')
glyph('8', '.##.', '#..#', '.##.', '#..#', '#..#', '.##.')
glyph('9', '.##.', '#..#', '#..#', '.###', '...#', '.##.')
glyph(':', '.#..', '....', '....', '.#..', top=2)
glyph(';', '.#..', '....', '....', '.#..', '#...', top=2)
glyph('<', '..#.', '.#..', '#...', '.#..', '..#.', top=2)
glyph('=', '####', '....', '####', top=3)
glyph('>', '#...', '.#..', '..#.', '.#..', '#...', top=2)
glyph('?', '.##.', '#..#', '..#.', '.#..', '....', '.#..')
glyph('@', '.##.', '#..#', '#.##', '#.##', '#...', '.###')
glyph('A', '.##.', '#..#', '#..#', '####', '#..#', '#..#')
glyph('B', '###.', '#..#', '###.', '#..#', '#..#', '###.')
glyph('C', '.###', '#...', '#...', '#...', '#...', '.###')
glyph('D', '###.', '#..#', '#..#', '#..#', '#..#', '###.')
glyph('E', '####', '#...', '###.', '#...', '#...', '####')
glyph('F', '####', '#...', '###.', '#...', '#...', '#...')
glyph('G', '.###', '#...', '#...', '#.##', '#..#', '.###')
glyph('H', '#..#', '#..#', '####', '#..#', '#..#', '#..#')
glyph('I', '###.', '.#..', '.#..', '.#..', '.#..', '###.')
glyph('J', '..##', '...#', '...#', '...#', '#..#', '.##.')
glyph('K', '#..#', '#.#.', '##..', '#.#.', '#..#', '#..#')
glyph('L', '#...', '#...', '#...', '#...', '#...', '####')
glyph('M', '#..#', '####', '####', '#..#', '#..#', '#..#')
glyph('N', '#..#', '##.#', '##.#', '#.##', '#.##', '#..#')
glyph('O', '.##.', '#..#', '#..#', '#..#', '#..#', '.##.')
glyph('P', '###.', '#..#', '#..#', '###.', '#...', '#...')
glyph('Q', '.##.', '#..#', '#..#', '#..#', '#.#.', '.#.#')
glyph('R', '###.', '#..#', '#..#', '###.', '#.#.', '#..#')
glyph('S', '.###', '#...', '.##.', '...#', '...#', '###.')
glyph('T', '###.', '.#..', '.#..', '.#..', '.#..', '.#..')
glyph('U', '#..#', '#..#', '#..#', '#..#', '#..#', '.##.')
glyph('V', '#.#.', '#.#.', '#.#.', '#.#.', '#.#.', '.#..')
glyph('W', '#..#', '#..#', '#..#', '####', '####', '#..#')
glyph('X', '#..#', '#..#', '.##.', '.##.', '#..#', '#..#')
glyph('Y', '#.#.', '#.#.', '#.#.', '.#..', '.#..', '.#..')
glyph('Z', '####', '...#', '..#.', '.#..', '#...', '####')
glyph('[', '.##.', '.#..', '.#..', '.#..', '.#..', '.##.')
glyph('\\', '#...', '.#..', '.#..', '..#.', '..#.', '...#')
glyph(']', '.##.', '..#.', '..#.', '..#.', '..#.', '.##.')
glyph('^', '.#..', '#.#.')
glyph('_', '####', top=7)
glyph('`', '#...', '.#..')
small('a', '.##.', '...#', '.###', '#..#', '.###')
glyph('b', '#...', '###.', '#..#', '#..#', '#..#', '###.')
small('c', '.###', '#...', '#...', '#...', '.###')
glyph('d', '...#', '.###', '#..#', '#..#', '#..#', '.###')
small('e', '.##.', '#..#', '####', '#...', '.###')
glyph('f', '..##', '.#..', '###.', '.#..', '.#..', '.#..')
small('g', '.###', '#..#', '#..#', '.###', '...#', '.##.')
glyph('h', '#...', '###.', '#..#', '#..#', '#..#', '#..#')
glyph('i', '.#..', '....', '##..', '.#..', '.#..', '###.')
glyph('j', '..#.', '....', '.##.', '..#.', '..#.', '..#.', '##..')
glyph('k', '#...', '#..#', '#.#.', '##..', '#.#.', '#..#')
glyph('l', '##..', '.#..', '.#..', '.#..', '.#..', '###.')
small('m', '#..#', '####', '####', '#..#', '#..#')
small('n', '###.', '#..#', '#..#', '#..#', '#..#')
small('o', '.##.', '#..#', '#..#', '#..#', '.##.')
small('p', '###.', '#..#', '#..#', '###.', '#...', '#...')
small('q', '.###', '#..#', '#..#', '.###', '...#', '...#')
small('r', '#.##', '##..', '#...', '#...', '#...')
small('s', '.###', '#...', '.##.', '...#', '###.')
glyph('t', '.#..', '###.', '.#..', '.#..', '.#..', '..##')
small('u', '#..#', '#..#', '#..#', '#..#', '.###')
small('v', '#.#.', '#.#.', '#.#.', '#.#.', '.#..')
small('w', '#..#', '#..#', '####', '####', '#..#')
small('x', '#..#', '#..#', '.##.', '#..#', '#..#')
small('y', '#..#', '#..#', '#..#', '.###', '...#', '.##.')
small('z', '####', '...#', '..#.', '.#..', '####')
glyph('{', '..#.', '.#..', '##..', '.#..', '.#..', '..#.')
glyph('|', '.#..', '.#..', '.#..', '.#..', '.#..', '.#..')
glyph('}', '.#..', '..#.', '..##', '..#.', '..#.', '.#..')
glyph('~', '.#.#', '#.#.', top=3)
glyph('\x7f', '####', '####', '####', '####', '####', '####')    # a block, for keys


def write_font():
    data = []
    for c in range(32, 128):
        data += G[chr(c)]
    out = ['; font.asm -- made by build.py: the 4x7 characters 32-127, 8 bytes each,',
           '; the dots in bits 7-4 (bit 3 the gap to the next)', 'FONT']
    for i in range(0, len(data), 8):
        out.append('        fcb     ' + ','.join('$%02X' % v for v in data[i:i + 8]))
    open(os.path.join(HERE, 'font.asm'), 'w').write('\n'.join(out) + '\n')


def decb_segments(b):
    """a LOADM file's (address, bytes) segments and its start address"""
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


MOVER = """
        org     $7F00
mover   pshs    cc,d,x,u        ; LEDGERH: $2A00 up moved to $8000 up
        orcc    #$50
        sta     $FFDF           ; all RAM
        ldx     #$2A00
        ldu     #$8000
mv1     ldd     ,x++
        std     ,u++
        cmpx    #$2A00+LEN
        blo     mv1
        sta     $FFDE           ; the ROMs again, and back to BASIC
        puls    cc,d,x,u,pc
"""


def split_high(binf):
    """LEDGER.BIN (below $8000) and LEDGERH.BIN (the part from $8000, at
    $2A00, with its mover)"""
    segs, start = decb_segments(binf)
    low = [(a, d) for a, d in segs if a < 0x8000]
    high = [(a, d) for a, d in segs if a >= 0x8000]
    for a, d in low:
        assert a + len(d) <= 0x8000, 'a segment crosses $8000'
    image = bytearray()
    for a, d in sorted(high):
        off = a - 0x8000
        if len(image) < off:
            image += bytes(off - len(image))
        image[off:off + len(d)] = d
    if len(image) & 1:
        image += b'\0'
    assert len(image) <= 0x3FF0, 'the top part is past $BFEF: %d bytes' % len(image)
    assert 0x2A00 + len(image) <= 0x7F00, 'the top part will not load below the mover'
    src = os.path.join(BUILD, 'mover.asm')
    open(src, 'w').write('LEN     equ     %d\n' % len(image) + MOVER)
    out = os.path.join(BUILD, 'mover.bin')
    subprocess.run(['lwasm', '--format=raw', '-o', out, src], check=True)
    mover = open(out, 'rb').read()
    return decb_file(low, start), decb_file([(0x2A00, bytes(image)), (0x7F00, mover)], 0x7F00), len(image)


def syms():
    out = {}
    for l in open(os.path.join(BUILD, 'ledger.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


# ---------------------------------------------------------------------------
# the ledger's files, as the program writes them (for the demo disk and the
# tests)

def pack_date(y, m, d):
    return ((y - 2000) << 9) | (m << 5) | d


def cat_file(cats, workdate, css=0):
    """cats: [(name, kind 0 spending 1 income, budget dollars)]"""
    body = bytearray()
    for i in range(64):
        if i < len(cats):
            n, k, b = cats[i]
            assert len(n) <= 11
            body += n.encode().ljust(12, b'\0') + bytes([k]) + b.to_bytes(2, 'big') + b'\0'
        else:
            body += bytes(12) + b'\xff' + bytes(3)
    hdr = b'FC' + bytes([1, 0]) + workdate.to_bytes(2, 'big') + bytes([css]) + bytes(9)
    return hdr + body


RP_NONE, RP_MON, RP_WK, RP_2WK, RP_YR = 0, 1, 2, 3, 4      # P_FLAG: how a payee recurs


def pay_file(pays):
    """pays: [(name, cat, last cents, recurs (RP_*; True is monthly), day,
    uses[, the packed date of its last entry])]"""
    body = bytearray()
    for p in pays:
        n, c, a, rp, day, uses = p[:6]
        last = p[6] if len(p) > 6 else 0
        body += n.encode().ljust(20, b'\0') + bytes([c]) + a.to_bytes(3, 'big') + bytes([int(rp), day])
        body += uses.to_bytes(2, 'big') + last.to_bytes(2, 'big') + bytes(2)
    hdr = b'FP' + bytes([1]) + len(pays).to_bytes(2, 'big') + bytes(11)
    return hdr + body


def year_file(year, recs):
    """recs: [(date, cat, cents, payee)] in date order (cat | $80: the amount
    the other way)"""
    body = bytearray()
    for d, c, a, p in recs:
        body += d.to_bytes(2, 'big') + bytes([c]) + a.to_bytes(3, 'big') + p.to_bytes(2, 'big')
    s = sum(body) & 0xFFFF
    hdr = b'FY' + bytes([1, year - 2000]) + len(recs).to_bytes(2, 'big') + s.to_bytes(2, 'big') + bytes(8)
    return hdr + bytes(body)


DEFCATS = [('Salary', 1, 0), ('Side Income', 1, 0), ('Interest', 1, 0), ('Housing', 0, 0),
           ('Utilities', 0, 0), ('Groceries', 0, 0), ('Dining Out', 0, 0), ('Transport', 0, 0),
           ('Fuel', 0, 0), ('Health', 0, 0), ('Insurance', 0, 0), ('Phone & Net', 0, 0),
           ('Shopping', 0, 0), ('Fun', 0, 0), ('Memberships', 0, 0), ('Gifts', 0, 0),
           ('Travel', 0, 0), ('Education', 0, 0), ('Kids', 0, 0), ('Pets', 0, 0),
           ('Taxes', 0, 0), ('Other', 0, 0)]


def demo_ledger(seed=7, end=(2026, 11, 9)):
    """two years of a made-up household: (cats, pays, {year: recs}, workdate)"""
    rnd = random.Random(seed)
    cats = [list(c) for c in DEFCATS]
    budgets = {'Groceries': 650, 'Dining Out': 200, 'Fuel': 180, 'Fun': 150, 'Shopping': 250,
               'Utilities': 220, 'Housing': 1650}
    for c in cats:
        c[2] = budgets.get(c[0], 0)
    ci = {c[0]: i for i, c in enumerate(cats)}
    pays = []
    pi = {}

    def payee(name, cat, rp=RP_NONE):
        if name not in pi:
            pi[name] = len(pays)
            pays.append([name, ci[cat], 0, int(rp), 1, 0, 0])
        return pi[name]
    recs = []

    def add(y, m, d, name, cat, cents, rp=RP_NONE):
        p = payee(name, cat, rp)
        recs.append((pack_date(y, m, d), ci[cat], cents, p))
        pays[p][2] = cents
        pays[p][4] = d
        pays[p][5] += 1
        pays[p][6] = max(pays[p][6], pack_date(y, m, d))
    y, m = end[0] - 2, end[1]
    while (y, m) <= (end[0], end[1]):
        last = end[2] if (y, m) == (end[0], end[1]) else 28
        grow = 1 + 0.004 * ((y - 2024) * 12 + m)
        if last >= 1:
            add(y, m, 1, 'Maple Street Rent', 'Housing', 165000, True)
        if last >= 15:
            add(y, m, 15, 'Acme Tools Payroll', 'Salary', int(268000 * (1.03 if y >= 2026 else 1)), True)
        if last >= 28 or (y, m) != (end[0], end[1]):
            add(y, m, min(last, 28), 'Acme Tools Payroll', 'Salary', int(268000 * (1.03 if y >= 2026 else 1)), True)
        if last >= 5:
            add(y, m, 5, 'City Power & Water', 'Utilities', int(rnd.randint(14000, 26000) * (1.3 if m in (1, 2, 7, 8) else 1)), True)
        if last >= 8:
            add(y, m, 8, 'Bluewave Internet', 'Phone & Net', 7999, True)
        if last >= 12:
            add(y, m, 12, 'Safe Harbor Insure', 'Insurance', 13450, True)
        if last >= 20:
            add(y, m, 20, 'Streamly', 'Memberships', 1599, True)
        for d in range(2, last + 1, 4):
            add(y, m, d, rnd.choice(['Fresh Market', 'Fresh Market', 'Corner Grocer', 'Bulk Barn']),
                'Groceries', int(rnd.randint(3500, 16000) * grow))
        for d in range(3, last + 1, 7):
            add(y, m, d, rnd.choice(['Gas & Go', 'Quick Fuel']), 'Fuel', int(rnd.randint(3000, 6500) * grow))
        for _ in range(rnd.randint(2, 6)):
            d = rnd.randint(1, last)
            add(y, m, d, rnd.choice(['Luigi Pizza', 'Taco Stand', 'Blue Plate Diner', 'Noodle House']),
                'Dining Out', rnd.randint(1500, 7500))
        for _ in range(rnd.randint(0, 3)):
            d = rnd.randint(1, last)
            add(y, m, d, rnd.choice(['Hardware Hut', 'Bookworm', 'Big Box Store']), 'Shopping',
                rnd.randint(1200, 15000))
        if rnd.random() < 0.6:
            add(y, m, rnd.randint(1, last), rnd.choice(['Cinema 6', 'Mini Golf', 'Arcade']), 'Fun',
                rnd.randint(1500, 6000))
        if rnd.random() < 0.25:
            add(y, m, rnd.randint(1, last), 'Dr. Patel', 'Health', rnd.randint(3000, 25000))
        if m == 12 and last >= 10:
            add(y, m, 10, 'Gift Shop', 'Gifts', rnd.randint(20000, 60000))
        if m == 7 and last >= 3:
            add(y, m, 3, 'Lakeside Cabins', 'Travel', 85000)
        if rnd.random() < 0.3:
            add(y, m, rnd.randint(1, last), 'Weekend Gigs', 'Side Income', rnd.randint(10000, 40000))
        if m in (3, 6, 9, 12) and last >= 30:
            add(y, m, 30, 'Credit Union', 'Interest', rnd.randint(800, 2500))
        m += 1
        if m == 13:
            m, y = 1, y + 1
    # every week, every two weeks, every year
    start = datetime.date(end[0] - 2, end[1], 6)
    stop = datetime.date(*end)
    for name, cat, cents, step, rp in (('Farm Box', 'Groceries', 3200, 7, RP_WK),
                                       ('Happy Paws Walker', 'Pets', 6000, 14, RP_2WK)):
        d = start
        while d <= stop:
            add(d.year, d.month, d.day, name, cat, cents, rp)
            d += datetime.timedelta(days=step)
    for yy in range(end[0] - 2, end[0]):
        add(yy, 11, 20, 'County Auto Tag', 'Transport', 9800, RP_YR)
        add(yy, 3, 14, 'Home Shield', 'Insurance', 112000, RP_YR)
    add(end[0], 3, 14, 'Home Shield', 'Insurance', 112000, RP_YR)
    # two refunds: a book taken back, and a deposit returned (R_NEG, $80 in
    # the category byte: the amount the other way).  A refund leaves the
    # payee's last amount and day as they were, as the program does.
    for (y, m, d), name, cat, cents in (((2026, 11, 8), 'Bookworm', 'Shopping', 2041),
                                       ((2025, 7, 20), 'Lakeside Cabins', 'Travel', 15000)):
        p = payee(name, cat)
        recs.append((pack_date(y, m, d), ci[cat] | 0x80, cents, p))
        pays[p][5] += 1
    recs.sort(key=lambda r: r[0])
    years = {}
    for r in recs:
        years.setdefault(2000 + (r[0] >> 9), []).append(r)
    cats = [tuple(c) for c in cats]
    pays = [tuple(p) for p in pays]
    return cats, pays, years, pack_date(*end)


def main():
    os.makedirs(BUILD, exist_ok=True)
    write_font()
    r = subprocess.run(['lwasm', '--format=decb', '-o', os.path.join(BUILD, 'ledger.bin'),
                        '--list=' + os.path.join(BUILD, 'ledger.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, 'ledger.sym'), 'fin.asm'],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        print(r.stdout[-8000:], r.stderr[-4000:])
        sys.exit(1)
    sym = syms()
    assert sym['lowend'] <= 0x8000, 'the low part runs past $7FFF: $%04X' % sym['lowend']
    assert sym['VARSEND'] <= 0xFE00, 'the variables run past $FDFF: $%04X' % sym['VARSEND']
    bas = '10 CLEAR 200,&H29FF:LOADM"LEDGERH":EXEC:LOADM"LEDGER":EXEC\r'
    binf = open(os.path.join(BUILD, 'ledger.bin'), 'rb').read()
    low, high, nhigh = split_high(binf)
    d = disk.blank()
    disk.put(d, 'LEDGER', 'BAS', bas.encode(), 0, True)
    disk.put(d, 'LEDGERH', 'BIN', high, 2, False)
    disk.put(d, 'LEDGER', 'BIN', low, 2, False)
    open(os.path.join(BUILD, 'ledger.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'LEDGER.DSK'), 'wb').write(d)
    print('code $2A00-$%04X and $8000-$%04X, variables $C000-$%04X' % (
        sym['lowend'], sym['progend'], sym['VARSEND']))
    if '--demo' in sys.argv:
        cats, pays, years, wd = demo_ledger()
        d2 = bytearray(d)
        disk.put(d2, 'FINCAT', 'DAT', cat_file(cats, wd), 1, False)
        disk.put(d2, 'FINPAY', 'DAT', pay_file(pays), 1, False)
        for y, recs in sorted(years.items()):
            disk.put(d2, 'FIN%d' % y, 'DAT', year_file(y, recs), 1, False)
        open(os.path.join(BUILD, 'demo.dsk'), 'wb').write(d2)
        open(os.path.join(HERE, 'LEDGDEMO.DSK'), 'wb').write(d2)
        print('demo: %d transactions, %d payees, years %s' % (
            sum(len(v) for v in years.values()), len(pays), ' '.join(map(str, sorted(years)))))


if __name__ == '__main__':
    main()
