#!/usr/bin/env python3
"""test_engine.py -- the CoCo2 Game Engine, end to end.

Each test is a small game: compiled, assembled, put on a disk, LOADMed and
EXECed by Microsoft's Disk Extended Color BASIC 1.1 on cocomini, and judged
by what it leaves in memory -- the screen page as the VDG would read it, the
VDG and SAM settings, numbers it printed.  Every run is bounded.

    python3 tests/test_engine.py [name ...]
"""
import json, os, shutil, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
import harness as h
from cge import build, modes, disk

WORK = tempfile.mkdtemp(prefix='cge_test_')
PASS, FAIL = [], []


def game(src, sprites=(), memory='32K', name='T'):
    d = os.path.join(WORK, name.lower() + '_' + memory)
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    open(os.path.join(d, 'game.cgs'), 'w').write(src)
    json.dump({'sprites': list(sprites)}, open(os.path.join(d, 'sprites.json'), 'w'))
    json.dump({'name': name, 'memory': memory}, open(os.path.join(d, 'project.json'), 'w'))
    return build.build(build.load_project(d), log=lambda *a: None)


def screen_of(files, secs=8, keys='', extra=()):
    info = files['info']
    mm = info['memmodel']
    n = 0x3000
    ff22, v, f, mem, scr = h.run(files['dsk'], info['name'], secs, keys, xmem=(mm == 2),
                                 dumps=[(0x0400, 0x200), (0x0E00, n)] + list(extra))
    return ff22, v, f, mem, scr


def check(name, ok, detail=''):
    (PASS if ok else FAIL).append(name)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': ' + str(detail)))


def text_at(mem, base, row, col, n):
    """Characters the VDG shows at a text page's row and column."""
    out = ''
    for i in range(n):
        b = mem.get(base + row * 32 + col + i, 0)
        b &= 0x7F
        out += chr(b) if 0x40 <= b <= 0x5F else chr(b - 0x40) if 0x60 <= b <= 0x7F else '?'
    return out


# --- the tests -------------------------------------------------------------------------
def t_modes():
    """Every bitmap mode: the VDG and SAM set as the table says, and pixels
    where PLOT and RECT put them."""
    for name in ('CG1', 'RG1', 'CG2', 'RG2', 'CG3', 'RG3', 'CG6', 'RG6', 'RG6A'):
        m = modes.get(name)
        top = (1 << m.bpp) - 1
        src = 'MODE %s, 1\nCLS 0\nPLOT 0, 0, %d\nPLOT %d, %d, %d\nRECT 5, 3, 7, 4, %d\nDO\nLOOP\n' % (
            name, top, m.w - 1, m.h - 1, top, 1)
        ff22, v, f, mem, _ = screen_of(game(src, name='M' + name))
        pg = h.page(mem, 0x0E00, m.page_bytes)
        want = [(0, 0, top), (m.w - 1, m.h - 1, top), (5, 3, 1), (11, 6, 1), (12, 6, 0), (4, 3, 0), (1, 0, 0)]
        bad = [(x, y, c, modes.get_pixel(m, pg, x, y)) for x, y, c in want if modes.get_pixel(m, pg, x, y) != c]
        hw = (ff22 & 0xF8) == m.ff22(1) and v == m.sam_v and f == 0x0E00
        check('mode %s' % name, not bad and hw, 'pixels %s; ff22 %s V %s F %s' % (bad, hex(ff22 or 0), v, hex(f or 0)))


def t_semigraphics():
    for name in ('SG4', 'SG8', 'SG12', 'SG24', 'SG6'):
        m = modes.get(name)
        cmax = 2 if name == 'SG6' else 8
        # each in a byte of its own: a byte's blocks share one colour
        pts = [(0, 0, 3 if cmax > 2 else 2), (63, m.h - 1, cmax), (5, 1, 1), (10, m.h // 2, 2)]
        src = 'MODE %s\nCLS 0\n' % name + ''.join('PLOT %d, %d, %d\n' % p for p in pts) + 'DO\nLOOP\n'
        ff22, v, f, mem, _ = screen_of(game(src, name='S' + name))
        pg = h.page(mem, 0x0E00, m.page_bytes)
        bad = [(x, y, c, modes.get_pixel(m, pg, x, y)) for x, y, c in pts if modes.get_pixel(m, pg, x, y) != c]
        # (0,1) shares (1,1)'s byte in SG4, so it is dark but in its colour
        check('mode %s' % name, not bad and v == m.sam_v and (ff22 & 0x80) == 0,
              'pixels %s V %s ff22 %s' % (bad, v, hex(ff22 or 0)))


def t_text():
    src = 'MODE TEXT\nCLS\nTEXT 3, 2, "HELLO, NANO!"\nTEXT 0, 15, -1234, " ", 32767\nDO\nLOOP\n'
    ff22, v, f, mem, _ = screen_of(game(src, name='TXT'))
    a = text_at(mem, 0x0E00, 2, 3, 11)
    b = text_at(mem, 0x0E00, 15, 0, 11)
    check('TEXT in text mode', a == 'HELLO, NANO!'[:11] and b == '-1234 32767', (a, b))


def t_arith():
    src = '''MODE TEXT
CLS
DIM A(10), B(5) AS BYTE
TABLE T = 10, 20, 30
TABLE BYTE TB = 7, 8, 9
CONST TEN = 10
X = 7 * -6 : TEXT 0, 0, X
X = -100 / 7 : TEXT 8, 0, X
X = -100 MOD 7 : TEXT 16, 0, X
X = 1000 * 30 : TEXT 24, 0, X
FOR I = 0 TO 10 : A(I) = I * I : NEXT
TEXT 0, 1, A(10), " ", A(3) + A(4)
FOR I = 5 TO 0 STEP -1 : B(I) = 300 + I : NEXT
TEXT 0, 2, B(5), " ", T(2), " ", TB(1), " ", TEN * 2
N = 0 : WHILE N < 5 : N = N + 1 : WEND : TEXT 0, 3, N
N = 0
DO
  N = N + 3
LOOP UNTIL N > 20
TEXT 8, 3, N
IF N = 21 AND NOT (N < 0) THEN TEXT 16, 3, "YES" ELSE TEXT 16, 3, "NO"
IF N > 100 OR N < 0 THEN
  TEXT 20, 3, "BAD"
ELSEIF N = 21 THEN
  TEXT 20, 3, "GOOD"
ELSE
  TEXT 20, 3, "BAD"
END IF
CALL TWICE : TEXT 0, 4, Q
TEXT 8, 4, MIN(3, -2), " ", MAX(3, -2), " ", ABS(-9), " ", SGN(-5)
TEXT 0, 5, HIT(0, 0, 10, 10, 9, 9, 5, 5), " ", HIT(0, 0, 10, 10, 10, 0, 5, 5)
K = 0
FOR I = 1 TO 200 : R = RND(6) : IF R < 0 OR R > 5 THEN K = K + 1
NEXT
TEXT 0, 6, "RND OUT OF RANGE ", K
GOTO DONE
TEXT 0, 7, "GOTO FAILED"
DONE:
TEXT 0, 8, (5 + 3) * 2 - 6 / 3, " ", 7 AND 12, " ", 5 OR 2, " ", 6 XOR 3
DO
LOOP
SUB TWICE
  Q = 21 * 2
END SUB
'''
    ff22, v, f, mem, _ = screen_of(game(src, name='ART'), secs=10)
    row = lambda r: text_at(mem, 0x0E00, r, 0, 32).rstrip('`').strip()
    want = {0: '-42', 1: '100 25', 2: '49 30 8 20', 3: '5', 4: '42'}
    got = [text_at(mem, 0x0E00, 0, 0, 3), text_at(mem, 0x0E00, 0, 8, 3), text_at(mem, 0x0E00, 0, 16, 2),
           text_at(mem, 0x0E00, 0, 24, 5)]
    ok = got == ['-42', '-14', '-2', '30000']
    check('arithmetic', ok, got)
    r1, r2 = text_at(mem, 0x0E00, 1, 0, 6), text_at(mem, 0x0E00, 2, 0, 10)
    check('arrays, tables, CONST', r1 == '100 25' and r2 == '49 30 8 20', (r1, r2))
    r3 = text_at(mem, 0x0E00, 3, 0, 24)
    check('WHILE, DO UNTIL, IF', r3.startswith('5') and '21' in r3 and 'YES' in r3 and 'GOOD' in r3, r3)
    r4 = text_at(mem, 0x0E00, 4, 0, 20)
    check('SUB, MIN MAX ABS SGN', r4.startswith('42') and r4[8:20] == '-2 3 9 -1   '[:12], r4)
    r5 = text_at(mem, 0x0E00, 5, 0, 4)
    check('HIT', r5 == '-1 0', r5)
    r6 = text_at(mem, 0x0E00, 6, 0, 18)
    check('RND in range', r6 == 'RND OUT OF RANGE 0', r6)
    r7, r8 = text_at(mem, 0x0E00, 7, 0, 11), text_at(mem, 0x0E00, 8, 0, 8)
    check('GOTO, precedence, AND OR XOR', r7 != 'GOTO FAILED' and r8 == '14 4 7 5', (r7, r8))


def sprite_cg6():
    f = [[0, 1, 1, 0, 2, 2], [1, 3, 3, 1, 0, 2], [0, 1, 1, 0, 2, 0]]
    return {'name': 'BALL', 'mode': 'CG6', 'w': 6, 'h': 3, 'transparent': 0, 'align': 'pixel', 'frames': [f]}


def t_sprites():
    sp = sprite_cg6()
    f = sp['frames'][0]
    pos = [(0, 0), (13, 5), (30, 9), (51, 14), (-3, 20), (124, 25), (60, -1), (70, 190)]
    src = 'MODE CG6\nCLS 2\n' + ''.join('SPRITE BALL, %d, %d\n' % p for p in pos) + 'DO\nLOOP\n'
    ff22, v, fa, mem, _ = screen_of(game(src, [sp], name='SPR'), extra=[(0x0D00, 0x100), (0x2600, 0x100)])
    m = modes.get('CG6')
    pg = h.page(mem, 0x0E00, m.page_bytes)
    exp = bytearray(m.page_bytes)
    for i in range(len(exp)):
        exp[i] = 0xAA
    for px, py in pos:
        for y in range(3):
            for x in range(6):
                X, Y = px + x, py + y
                if f[y][x] and 0 <= X < 128 and 0 <= Y < 192:
                    modes.set_pixel(m, exp, X, Y, f[y][x])
    bad = [i for i in range(len(exp)) if exp[i] != pg[i]]
    check('sprites: every pixel offset, transparency, clipping', not bad,
          '%d bytes differ, first at row %d' % (len(bad), bad[0] // 32) if bad else '')


def t_sg_sprite():
    f = [[1, 1, 0, 0], [1, 1, 0, 3], [0, 0, 3, 3], [0, 0, 3, 3]]
    sp = {'name': 'BLK', 'mode': 'SG4', 'w': 4, 'h': 4, 'transparent': 0, 'align': 'byte', 'frames': [f]}
    src = 'MODE SG4\nCLS 0\nPLOT 0, 10, 5\nSPRITE BLK, 0, 5\nSPRITE BLK, 31, 0\nDO\nLOOP\n'
    ff22, v, fa, mem, _ = screen_of(game(src, [sp], name='SGS'))
    m = modes.get('SG4')
    pg = h.page(mem, 0x0E00, 512)
    ok = modes.get_pixel(m, pg, 0, 10) == 1 and modes.get_pixel(m, pg, 3, 11) == 3 and \
        modes.get_pixel(m, pg, 2, 12) == 3 and modes.get_pixel(m, pg, 62, 0) == 1 and pg[0] & 0x80
    check('semigraphics sprite, cells and clipping', bool(ok), [hex(pg[5 * 32 + i]) for i in range(2)])


def t_flip():
    src = 'MODE CG3, 0, 2\nCLS 1\nFLIP\nCLS 3\nFLIP\nCLS 2\nDO\nLOOP\n'
    files = game(src, name='FLP')
    p1 = files['info']['page1']
    ff22, v, f, mem, _ = screen_of(files)
    m = modes.get('CG3')
    shown = h.page(mem, f, m.page_bytes)
    drawn = h.page(mem, 0x0E00 if f == p1 else p1, m.page_bytes)
    check('FLIP: two pages', f == 0x0E00 and all(b == 0xFF for b in shown) and all(b == 0xAA for b in drawn),
          'F=%s shown %02x drawn %02x' % (hex(f or 0), shown[0], drawn[0]))


def t_slots():
    for mm in ('32K', '64K', 'NANO'):
        src = ('MODE CG6\nCLS 0\nFOR I = 0 TO 127 STEP 8 : RECT I, I, 4, 60, 3 : NEXT\nSAVESCREEN 1\nCLS 1\n'
               'SAVESCREEN 0\nLOADSCREEN 1\nDO\nLOOP\n')
        files = game(src, name='SL' + mm[:2], memory=mm)
        ff22, v, f, mem, _ = screen_of(files)
        m = modes.get('CG6')
        pg = h.page(mem, 0x0E00, m.page_bytes)
        ok = modes.get_pixel(m, pg, 0, 0) == 3 and modes.get_pixel(m, pg, 8, 50) == 3 and \
            modes.get_pixel(m, pg, 5, 0) == 0 and modes.get_pixel(m, pg, 127, 191) == 0
        check('screen slots, %s' % mm, ok, files['info'].get('slots'))


def t_keys():
    src = 'MODE TEXT\nCLS\nTEXT 0, 0, "PRESS"\nDO\nLOOP UNTIL KEY("Q")\nTEXT 0, 1, "GOT Q"\nDO\nLOOP UNTIL KEY(SPACE)\nTEXT 0, 2, "GOT SPACE"\nDO\nLOOP\n'
    ff22, v, f, mem, _ = screen_of(game(src, name='KEY'), secs=10, keys='\\w\\wA\\w\\wQ\\w\\w \\w')
    r = text_at(mem, 0x0E00, 1, 0, 5), text_at(mem, 0x0E00, 2, 0, 9)
    check('KEY', r == ('GOT Q', 'GOT SPACE'), r)


def t_end():
    src = 'MODE CG6\nCLS 3\nWAIT 10\nEND\n'
    files = game(src, name='END')
    info = files['info']
    ff22, v, f, mem, scr = h.run(files['dsk'], 'END', 10, '\\w\\wPRINT 6*7\\r')
    check('END: back to BASIC', any(l.strip() == '42' for l in scr) and f == 0x0400 and v == 0, (scr[-6:], v, f))


def t_cas():
    """The tape: CLOADM on Extended BASIC alone, no disk at all."""
    src = 'MODE TEXT\nCLS\nTEXT 0, 0, "FROM TAPE"\nDO\nLOOP\n'
    files = game(src, name='TAPE')
    import subprocess, re
    r = subprocess.run([h.COCO, '-t', '25', '-T', files['cas'], '-k', 'CLOADM:EXEC\\r',
                        '-d', '0E00:20', h.MSROM], capture_output=True, text=True, timeout=300)
    mem = {}
    for l in r.stdout.split('\n'):
        m = re.match(r'([0-9a-f]{4}): (.*)', l)
        if m:
            for i, b in enumerate(m[2].split()):
                mem[int(m[1], 16) + i] = int(b, 16)
    t = text_at(mem, 0x0E00, 0, 0, 9)
    check('.cas: CLOADM and EXEC on Extended BASIC', t == 'FROM TAPE', t)


def t_devices():
    """The emulator has no stick or speaker: JOY gives 0-63, FIRE 0 or -1,
    and SOUND comes back after its time."""
    src = ('MODE TEXT\nCLS\nT = FRAMES\nSOUND 200, 20\nT = FRAMES - T\nJ = JOY(0) : K = JOY(3) : B = FIRE(0)\n'
           'TEXT 0, 0, T\nIF J >= 0 AND J <= 63 AND K >= 0 AND K <= 63 THEN TEXT 0, 1, "JOY OK"\n'
           'IF B = 0 OR B = -1 THEN TEXT 0, 2, "FIRE OK"\nDO\nLOOP\n')
    ff22, v, f, mem, _ = screen_of(game(src, name='DEV'), secs=8)
    t = text_at(mem, 0x0E00, 0, 0, 3).strip()
    ok = t.isdigit() and 19 <= int(t) <= 22 and text_at(mem, 0x0E00, 1, 0, 6) == 'JOY OK' and \
        text_at(mem, 0x0E00, 2, 0, 7) == 'FIRE OK'
    check('SOUND timing, JOY and FIRE values', ok, (t, text_at(mem, 0x0E00, 1, 0, 6), text_at(mem, 0x0E00, 2, 0, 7)))


def t_examples():
    """The examples build, and each comes up in its mode."""
    ex = os.path.join(os.path.dirname(HERE), 'examples')
    for d, mode in (('blank', 'CG6'), ('starter', 'CG6'), ('breakout', 'CG6'), ('spaceraid', 'CG6'),
                    ('snake', 'SG4'), ('artifact', 'RG6A'), ('cityflight', 'CG3'), ('mapper', 'CG3')):
        files = build.build(build.load_project(os.path.join(ex, d)), outdir=os.path.join(WORK, d), log=lambda *a: None)
        m = modes.get(mode)
        ff22, v, f, mem, _ = h.run(files['dsk'], files['info']['name'], 8, xmem=files['info']['memmodel'] == 2)
        check('example %s runs in %s' % (d, mode), v == m.sam_v and (ff22 & 0xF0) == (m.ff22(0) & 0xF0),
              (hex(ff22 or 0), v))


def t_artifact():
    """PMODE 4 in artifact colours: colour set 1, the bit pairs, ARTIFACT 1
    swapping blue and orange for drawing and sprites alike, POINT still
    giving the colour asked for -- and through the Nano's filter, the colours."""
    f = [[1, 1, 2, 2, 3, 0], [2, 1, 3, 2, 1, 0]]
    sp = {'name': 'ART', 'mode': 'RG6A', 'w': 6, 'h': 2, 'transparent': 0, 'align': 'pixel', 'frames': [f]}
    src = ('MODE RG6A\nCLS 0\nRECT 0, 0, 40, 20, 1\nRECT 40, 0, 40, 20, 2\nSPRITE ART, 3, 30\n'
           'P1 = POINT(5, 5) : P2 = POINT(45, 5)\n'
           'ARTIFACT 1\nRECT 0, 100, 40, 20, 1\nRECT 40, 100, 40, 20, 2\nSPRITE ART, 3, 130\n'
           'Q1 = POINT(5, 105) : Q2 = POINT(45, 105)\nARTIFACT 0\n'
           'POKE &H7000, P1 : POKE &H7001, P2 : POKE &H7002, Q1 : POKE &H7003, Q2\nDO\nLOOP\n')
    ff22, v, fa, mem, _ = screen_of(game(src, [sp], name='ARTF'), extra=[(0x7000, 4)])
    m = modes.get('RG6A')
    pg = h.page(mem, 0x0E00, m.page_bytes)
    exp = bytearray(m.page_bytes)
    for x in range(40):
        for y in range(20):
            modes.set_pixel(m, exp, x, y, 1)
            modes.set_pixel(m, exp, x + 40, y, 2)
            modes.set_pixel(m, exp, x, y + 100, 2)          # swapped
            modes.set_pixel(m, exp, x + 40, y + 100, 1)
    for y in range(2):
        for x in range(6):
            if f[y][x]:
                modes.set_pixel(m, exp, 3 + x, 30 + y, f[y][x])
                modes.set_pixel(m, exp, 3 + x, 130 + y, {1: 2, 2: 1}.get(f[y][x], f[y][x]))
    bad = [i for i in range(len(exp)) if exp[i] != pg[i]]
    check('RG6A is PMODE 4 with colour set 1', (ff22 & 0xF8) == 0xF8 and v == 6, hex(ff22 or 0))
    check('RG6A pixels, and ARTIFACT 1 swapping them', not bad, '%d bytes differ, first row %d' % (
        len(bad), bad[0] // 32) if bad else '')
    pts = [mem.get(0x7000 + i) for i in range(4)]
    check('POINT gives the colour asked for, either way', pts == [1, 2, 1, 2], pts)
    rows = modes.render(m, pg, 0)
    check('through the Nano\'s filter: blue, orange; then swapped', rows[10][40] == modes.AZURE and
          rows[10][120] == modes.ORANGE_A and rows[110][40] == modes.ORANGE_A and rows[110][120] == modes.AZURE,
          (rows[10][40], rows[10][120], rows[110][40], rows[110][120]))


def t_pmodes():
    """PMODE 0-4 by their BASIC names, in both colour sets."""
    for n in range(5):
        for css in (0, 1):
            m = modes.get('PMODE%d' % n)
            src = 'MODE PMODE%d, %d\nCLS 1\nDO\nLOOP\n' % (n, css)
            ff22, v, f, mem, _ = screen_of(game(src, name='PM%d%d' % (n, css)))
            pg = h.page(mem, 0x0E00, m.page_bytes)
            check('PMODE %d colour set %d (%s)' % (n, css, m.name), (ff22 & 0xF8) == m.ff22(css) and v == m.sam_v
                  and all(modes.get_pixel(m, pg, x, y) == 1 for x, y in ((0, 0), (m.w - 1, m.h - 1))),
                  (hex(ff22 or 0), v))


def t_four_colours():
    """A sprite may use every colour of the mode and see-through (-1) as well."""
    f = [[0, 1, 2, 3, -1, 0], [3, 2, 1, 0, -1, 3]]
    sp = {'name': 'FOUR', 'mode': 'CG6', 'w': 6, 'h': 2, 'align': 'pixel', 'frames': [f]}
    for bg in (0, 2):
        src = 'MODE CG6\nCLS %d\nSPRITE FOUR, 9, 20\nSPRITE FOUR, 30, 40\nDO\nLOOP\n' % bg
        ff22, v, fa, mem, _ = screen_of(game(src, [sp], name='FOUR%d' % bg))
        m = modes.get('CG6')
        pg = h.page(mem, 0x0E00, m.page_bytes)
        got = [[modes.get_pixel(m, pg, px + x, py + y) for x in range(6)] for y in range(2) for px, py in ((9, 20), (30, 40))]
        want = [[c if c >= 0 else bg for c in f[y]] for y in range(2) for _ in range(2)]
        check('all four colours and see-through, on colour %d' % bg, got == want, got)


def t_xarrays():
    """On the Nano, big arrays go to its extra memory by themselves (and IN
    XMEM sends one there): values written and read back, and they start at 0."""
    src = """MODE TEXT
CLS
DIM BIG(20000), SMALL(10)
DIM B(3000) AS BYTE IN XMEM
FOR I = 0 TO 20000 STEP 997 : BIG(I) = I * 3 : NEXT
S = 0
FOR I = 0 TO 20000 STEP 997 : S = S + BIG(I) - I * 3 : NEXT
B(2999) = 300 : B(0) = 7
SMALL(4) = 99
TEXT 0, 0, "SUM ", S, " ZERO ", BIG(5), " ", B(1)
TEXT 0, 1, "LAST ", BIG(19940), " B ", B(2999), " ", B(0), " SMALL ", SMALL(4)
DO
LOOP
"""
    files = game(src, name='XARR', memory='NANO')
    info = files['info']
    ff22, v, f, mem, _ = screen_of(files, secs=12)
    r0, r1 = text_at(mem, 0x0E00, 0, 0, 16), text_at(mem, 0x0E00, 1, 0, 30)
    check('big arrays put in extra memory by themselves', info['xarrays'] == ['B', 'BIG'] and
          info['xmem_bytes'] >= 43000, (info['xarrays'], info['xmem_bytes']))
    check('extra-memory arrays: written, read back, start at 0', r0.rstrip() == 'SUM 0 ZERO 0 0' and
          r1.startswith('LAST -5716 B 44 7 SMALL 99'), (r0, r1))


def t_view():
    """VIEW: slots 0 and 1 side by side, seen from x pixels in, in every
    memory model.  VIEW 0 is slot 0 and VIEW 128 slot 1; between, each row
    must be the end of slot 0's row and the start of slot 1's."""
    A = 'FOR I = 1 TO 20 : RECT I * 6, 30 + I, 5, 9, I AND 3 : NEXT : RECT 0, 80, 128, 10, 2'
    B = 'FOR I = 0 TO 15 : RECT I * 8, I * 5, 6, 30, I AND 3 : NEXT : LINE 0, 95, 127, 0, 3'
    m = modes.get('CG3')
    for mm in ('32K', '64K', 'NANO'):
        got = {}
        for x in (0, 4, 20, 68, 124, 128):
            src = ('MODE CG3\nSLOTS 2\nCLS 0\n%s\nSAVESCREEN 0\nCLS 0\n%s\nSAVESCREEN 1\nCLS 0\n'
                   'VIEW %d\nDO\nLOOP\n' % (A, B, x))
            ff22, v, f, mem, _ = screen_of(game(src, name='VW%s%d' % (mm[:2], x), memory=mm))
            got[x] = h.page(mem, 0x0E00, m.page_bytes)
        pa, pb = got[0], got[128]
        bad = []
        for x in (4, 20, 68, 124):
            c = x // 4
            want = bytearray()
            for r in range(96):
                want += pa[r * 32 + c:r * 32 + 32] + pb[r * 32:r * 32 + c]
            if got[x] != want:
                bad.append(x)
        check('VIEW across two screens, %s' % mm, not bad and pa != pb and any(pa) and any(pb),
              'wrong at x = %s' % bad)




def t_live():
    """The Nano simulator's machine (cocomini -G, as the simulator window
    runs it): the picture in the Nano's colours with its border, the stick
    and button reaching the game exactly, the sound at two pitches, and 60
    fields a second."""
    import struct, subprocess, threading, time
    from cge import nanosim
    files = game('MODE CG3\nCLS 1\nSOUND 100, 30\nSOUND 200, 30\nDO\n'
                 '  IF JOY(0) = 50 AND JOY(1) = 13 AND FIRE(0) THEN CLS 3 ELSE CLS 1\n'
                 '  VSYNC\nLOOP\n', name='LIVE')
    wav = os.path.join(WORK, 'live.raw')
    p = subprocess.Popen([nanosim.COCOMINI, '-A', 'cat > ' + wav, '-G', nanosim.CHARROM, '-X',
                          '-c', h.DECB, '-D', files['dsk'], '-k', 'LOADM"LIVE":EXEC\\r', h.MSROM],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
    got = {'n': 0, 'f': None}

    def reader():
        while True:
            buf = b''
            while len(buf) < nanosim.FRAME:
                c = p.stdout.read(nanosim.FRAME - len(buf))
                if not c:
                    return
                buf += c
            got['n'] += 1
            got['f'] = buf
    threading.Thread(target=reader, daemon=True).start()

    def px(x, y):
        f = got['f'] or bytes(nanosim.FRAME)
        i = (y * nanosim.FW + x) * 3
        return tuple(f[i:i + 3])

    def send(line):
        p.stdin.write((line + '\n').encode())
    t0 = time.time()
    try:
        time.sleep(7)
        before, border = px(160, 120), px(8, 120)
        send('j 0 50'); send('j 1 13'); send('b 0 1')
        time.sleep(0.8)
        pressed = px(160, 120)
        send('b 0 0')
        time.sleep(0.8)
        let_go = px(160, 120)
        send('j 0 49'); send('b 0 1')                 # one off: not the game's 50
        time.sleep(0.8)
        off_one = px(160, 120)
        rate = got['n'] / (time.time() - t0)
    finally:
        try:
            send('q'); p.stdin.close()
        except OSError:
            pass
        try:
            p.stdout.read()                      # (it blocks on a frame nobody reads)
            p.wait(timeout=10)
        except subprocess.TimeoutExpired:
            p.kill()
    check('simulator: the picture in the Nano colours, with its border',
          before == modes.YELLOW and border == modes.GREEN, (before, border))
    check('simulator: the stick and button reach the game exactly',
          pressed == modes.RED and let_go == modes.YELLOW and off_one == modes.YELLOW,
          (pressed, let_go, off_one))
    check('simulator: 60 fields a second', 55 <= rate <= 65, '%.1f' % rate)
    raw = open(wav, 'rb').read()
    a = struct.unpack('<%dh' % (len(raw) // 2), raw[:len(raw) // 2 * 2])
    loud = [i for i, v in enumerate(a) if abs(v) > 2000]
    hz = []
    if loud:
        s0, s1 = loud[0], loud[-1]
        for lo, hi in ((s0, (s0 + s1) // 2), ((s0 + s1) // 2, s1)):
            seg = a[lo + 1000:hi - 1000]
            ups = sum(1 for i in range(1, len(seg)) if seg[i - 1] < 0 <= seg[i])
            hz.append(ups * 22050 / max(1, len(seg)))
    secs = (loud[-1] - loud[0]) / 22050 if loud else 0
    check('simulator: the sound, two notes of half a second, the second higher',
          len(hz) == 2 and 150 < hz[0] < hz[1] < 6000 and 0.85 < secs < 1.2, (hz, secs))


TESTS = {k[2:]: v for k, v in sorted(globals().items()) if k.startswith('t_')}

if __name__ == '__main__':
    if not h.have_roms():
        print('needs coco2/basic/build/ref16k.rom and disk11.rom, and tools/cocomini')
        sys.exit(0)
    for n in (sys.argv[1:] or TESTS):
        try:
            TESTS[n]()
        except Exception as e:
            import traceback
            traceback.print_exc()
            check(n, False, e)
    shutil.rmtree(WORK, ignore_errors=True)
    print('%d passed, %d failed' % (len(PASS), len(FAIL)))
    sys.exit(1 if FAIL else 0)
