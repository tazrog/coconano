#!/usr/bin/env python3
"""test_apex.py -- APEX's rules, run in cocomini off its own disk.

    python3 test_apex.py [name ...]

Each test starts the game as the board does (RUN"APEX", the data read off
the disk by the game itself) and plays it through the keyboard and the
right stick, setting a scene where a test needs one by writing the car, the
camera or the other cars into memory.  Needs basic/tools/cocomini and your
own Disk Extended Color BASIC ROMs in basic/build (ref16k.rom, disk11.rom).
"""
import os
import shutil
import struct
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build
import fonts
import harness

S = harness.syms()
FAILS = []
CR = 13                          # a car's record (defs.asm CR_SIZE)


def check(cond, what):
    print(('  ok   ' if cond else '  FAIL ') + what)
    if not cond:
        FAILS.append(what)


class T:
    """A game, from its title."""
    def __init__(self, dsk=None):
        self.g = harness.Game(dsk=dsk)
        for _ in range(80):
            self.g.step(30)
            if self.w('nframe') > 3:
                return
        raise RuntimeError('the title never came')

    def close(self):
        self.g.close()

    def w(self, n):
        return struct.unpack('>H', bytes(self.g.mem(S[n] if isinstance(n, str) else n, 2)))[0]

    def sw(self, n):
        return struct.unpack('>h', bytes(self.g.mem(S[n] if isinstance(n, str) else n, 2)))[0]

    def b(self, n):
        return self.g.mem(S[n] if isinstance(n, str) else n, 1)[0]

    def poke(self, n, data):
        self.g.poke(S[n] if isinstance(n, str) else n, data)

    def pokew(self, n, v):
        self.poke(n, [(v >> 8) & 255, v & 255])

    def score(self):
        return int(bytes(self.g.mem(S['score'], 3)).hex())

    def text(self, n, k=16):
        return ''.join(fonts.CHARS[c] if c < len(fonts.CHARS) else '~' for c in self.g.mem(S[n] if isinstance(n, str) else n, k))

    def msg(self):
        out = []
        for n in ('MSG1', 'MSG2'):
            m = self.g.mem(S[n], 17)
            out.append(''.join(fonts.CHARS[c] for c in m[:m.index(0xFF)]) if 0xFF in m else '')
        return out

    def until(self, cond, limit, every=4):
        for _ in range(limit // every):
            if cond():
                return True
            self.g.step(every)
        return cond()

    def start(self, joy=False):
        if joy:
            self.g.button(1); self.g.step(6); self.g.button(0)
        else:
            self.g.tap('space', 6)
        if not self.until(lambda: self.b('gstate') == 2, 400, 10):
            raise RuntimeError('play never began')

    def at(self, z, seg_index=None):
        """the camera at z (and its segment worked out from the track)"""
        segs, signs = build.track()
        acc = 0
        for k, (l, c) in enumerate(segs):
            if acc + l > z:
                break
            acc += l
        self.pokew('camz', z)
        self.poke(S['camz'] + 2, [0])
        self.pokew('camseg', S['SEGTAB'] + 3 * k)
        self.pokew('camrem', acc + l - z)
        # the first sign ahead
        for i, (sz, side, k2) in enumerate(signs):
            if sz >= z:
                break
        self.pokew('signp', S['SIGNS'] + 3 * i)

    def car(self, k, dz, x, v):
        z = (self.w('camz') + dz) & 0xFFFF
        rec = [z >> 8, z & 255, 0, v >> 8, v & 255, v >> 8, v & 255, (x >> 8) & 255, x & 255, (x >> 8) & 255, x & 255, 200, 1]
        self.poke(S['CARS'] + CR * k, rec)

    def cars_away(self):
        """every other car far off, standing a long way ahead"""
        for k in range(6):
            self.car(k, 30000 + 100 * k, 0, 0)

    def page(self):
        return self.g.mem(0x0110, 1)[0]


def page_of(code):
    """a sound page's high byte, from the table the game uses"""
    return T_pgtab[code]


T_pgtab = None


# ---------------------------------------------------------------------------
def t_title(t):
    print('the title')
    check(t.text('HUDTXT') == 'APEX GRAND PRIX ', 'the score lines say the game\'s name (%r)' % t.text('HUDTXT'))
    check(t.text(S['HUDTXT'] + 16, 14) == 'TOP 040000 APX', 'and the best score in the hall of fame')
    z0 = t.w('camz')
    t.g.step(240)
    check(t.w('camz') != z0 and t.w('v') > 1000, 'the car drives itself on the title (v %d)' % t.w('v'))
    check(t.page() == T_pgtab[build.SIL], 'and the title is silent')
    t.g.step(60)
    m = t.msg()
    t.g.step(32)
    m2 = t.msg()
    check('PRESS SPACE' in (m[0], m2[0]), 'PRESS SPACE OR FIRE on the title (%s)' % m)


def t_start(t):
    print('a game on the keys')
    t.start()
    t.g.step(8)
    check(t.b('qual') == 1 and t.b('tsec') == 85, 'the qualifying lap: 85 seconds')
    check(t.msg() == ['PREPARE TO', 'QUALIFY'], 'PREPARE TO QUALIFY (%s)' % t.msg())
    check(t.b('joymode') == 0, 'on the keys: the stick not read')
    check(t.text('HUDTXT') == 'TIME  85 QUALIFY', 'the time and QUALIFY in the score lines (%r)' % t.text('HUDTXT'))


def t_gears(t):
    print('the gears')
    t.start()
    t.cars_away()
    t.g.key('up', 1)
    t.g.step(300)
    v = t.w('v')
    check(v == build_v('VLO'), 'LO pulls to 170 km/h and no further (%d)' % v)
    check('LO 170KM' in t.text(S['HUDTXT'] + 16), 'LO and the speed in the score lines (%r)' % t.text(S['HUDTXT'] + 16))
    t.g.tap('space', 4)
    t.g.step(30)
    check(t.b('gear') == 1, 'the space bar changes up to HI')
    for _ in range(15):             # (kept on the first straight, in the middle)
        t.at(1000)
        t.pokew('plx', 0)
        t.g.step(60)
    check(t.w('v') > build_v('VLO') + 500, 'HI goes on past 170 (%d)' % t.w('v'))
    pg = t.page()
    check(pg in [T_pgtab[k] for k in range(9, 15)], 'the engine high at speed (page $%02X)' % pg)
    t.g.key('up', 0)
    t.g.key('down', 1)
    v0 = t.w('v')
    t.g.step(30)
    check(t.w('v') < v0 - 400, 'the brake slows it (%d to %d)' % (v0, t.w('v')))
    t.g.key('down', 0)
    t.g.tap('space', 4)
    t.g.step(20)
    check(t.b('gear') == 0, 'and the space bar back down to LO')


def build_v(name):
    for l in open(os.path.join(HERE, 'defs.asm')):
        p = l.split()
        if len(p) >= 3 and p[0] == name:
            return int(p[2])


def t_grass(t):
    print('the grass, steering, the bends')
    t.start()
    t.cars_away()
    t.at(1000)
    t.pokew('v', 4000)
    t.poke('gear', [1])
    t.pokew('plx', 160)
    t.g.step(100)
    check(t.b('offrd') == 1, 'out past the kerb: on the grass')
    check(t.w('v') <= build_v('VOFF') + 30, 'the grass slows it to 100 km/h (%d)' % t.w('v'))
    t.pokew('plx', 0)
    t.g.key('up', 1)
    t.g.step(20)
    t.g.key('right', 1)
    t.g.step(20)
    t.g.key('right', 0)
    check(t.sw('plx') > 20, 'right moves it right (%d)' % t.sw('plx'))
    # a bend to the right pulls it left
    segs, signs = build.track()
    z = 0
    for l, c in segs:
        if c >= 9:
            break
        z += l
    t.at(z + 100)
    t.pokew('plx', 0)
    t.pokew('v', 4400)
    t.g.key('up', 0)
    t.g.step(12)
    check(t.sw('plx') < -40, 'a bend to the right pulls it out to the left (%d)' % t.sw('plx'))


def t_crash(t):
    print('the other cars, the signs')
    t.start()
    t.cars_away()
    t.at(2000)
    t.pokew('v', 4000)
    t.poke('gear', [1])
    t.pokew('plx', 0)
    t.g.key('up', 1)
    t.car(0, 400, 0, 1600)
    sc = t.score()
    check(t.until(lambda: t.b('crasht') > 0, 200, 2), 'running into a slower car crashes')
    check(t.w('v') == 0, 'the car stops')
    t.g.step(2)
    check(t.page() in [T_pgtab[k] for k in (16, 17, 18, 19)], 'the crash is noise (page $%02X)' % t.page())
    check(t.until(lambda: t.b('crasht') == 0, 200), 'a new car after the crash')
    t.g.step(60)
    check(t.w('v') > 0, 'and it goes again')
    # passing: a car in the other lane
    t.cars_away()
    t.pokew('plx', -76)
    t.pokew('v', 4000)
    t.car(1, 500, 76, 1600)
    sc = t.score()
    t.g.step(90)
    check(t.b('crasht') == 0, 'a car in the other lane is passed, not hit')
    check(t.score() >= sc + 50, 'and passing it scores 50 (%d to %d)' % (sc, t.score()))
    # a car faster than the player goes by it
    t.cars_away()
    t.pokew('v', 800)
    t.car(2, -200, 0, 3000)
    t.pokew('plx', 0)
    t.g.key('up', 0)
    t.g.step(60)
    check(t.b('crasht') == 0, 'a faster car overtaking goes by without a crash')
    # a sign
    t.cars_away()
    segs, signs = build.track()
    sz, side, k2 = signs[5]
    t.at(sz - 400)
    t.pokew('plx', 300 if side else -300)
    t.pokew('v', 2000)
    check(t.until(lambda: t.b('crasht') > 0, 120, 2), 'out on the grass by a sign: into it')
    t.g.key('up', 0)


def t_qualify(t):
    print('qualifying, the grid, the lights')
    t.start()
    t.cars_away()
    t.g.step(30)
    t.at(0xFF00)
    t.pokew('v', 3000)
    t.g.step(30)
    check(t.b('lap') == 1, 'over the line: the lap starts')
    sc = t.score()
    t.pokew('lapf', 64 * 60)
    t.at(0xFF00)
    check(t.until(lambda: t.b('nextst') == 1, 120, 2), 'over it again: qualified')
    check(t.b('gridp') == 2, 'a 64-second lap: second on the grid (%d)' % t.b('gridp'))
    check(t.score() >= sc + 2000, 'and 2000 points for it')
    check(t.msg() == ['QUALIFIED', 'POSITION 2'], 'QUALIFIED, POSITION 2 (%s)' % t.msg())
    check(t.until(lambda: t.b('qual') == 0, 400), 'then the race')
    check(t.b('tsec') == 80 and t.b('lap') == 0 and t.w('startt') > 200, 'on the grid: 80 seconds, the lights')
    check(t.msg() == ['PREPARE TO', 'RACE'], 'PREPARE TO RACE')
    check(t.sw('plx') == 76, 'second on the grid: on the right')
    ahead = sum(1 for k in range(6) if ((t.w(S['CARS'] + CR * k) - t.w('camz')) & 0xFFFF) < 0x8000)
    check(ahead == 1, 'one car ahead of it on the grid (%d)' % ahead)
    t.g.key('up', 1)
    t.g.step(100)
    check(t.w('v') == 0, 'it does not move on the lights')
    check(t.until(lambda: t.w('startt') == 0, 200), 'then GO')
    t.g.step(30)
    check(t.w('v') > 0, 'and it goes')
    t.g.key('up', 0)


def t_race(t):
    print('the race\'s laps, the finish')
    t.start()
    t.cars_away()
    t.pokew('v', 3000)
    t.at(0xFF00)
    t.until(lambda: t.b('lap') == 1, 120, 2)
    t.pokew('lapf', 70 * 60)
    t.at(0xFF00)
    t.until(lambda: t.b('nextst') == 1, 120, 2)
    check(t.b('gridp') == 4, 'a 70-second lap: fourth on the grid (%d)' % t.b('gridp'))
    t.until(lambda: t.b('qual') == 0, 600)
    t.until(lambda: t.w('startt') == 0, 400)
    t.cars_away()
    t.pokew('v', 3000)
    t.at(0xFF00)
    t.until(lambda: t.b('lap') == 1, 120, 2)
    t.g.step(8)
    check(t.text('HUDTXT')[9:] == 'LAP 1/4', 'LAP 1/4 (%r)' % t.text('HUDTXT'))
    s0 = t.b('tsec')
    t.at(0xFF00)
    t.until(lambda: t.b('lap') == 2, 120, 2)
    check(t.b('tsec') in (s0 + 64, s0 + 65), 'a lap done: 65 seconds more (%d to %d)' % (s0, t.b('tsec')))
    check(t.msg() == ['EXTENDED PLAY', 'LAP 2'], 'EXTENDED PLAY (%s)' % t.msg())
    for lap in (3, 4):
        t.at(0xFF00)
        t.until(lambda: t.b('lap') == lap, 120, 2)
    check(t.msg()[1] == 'FINAL LAP', 'the last lap: FINAL LAP (%s)' % t.msg())
    t.at(0xFF00)
    t.g.step(4)
    t.poke('tsec', [50])
    sc = t.score()
    check(t.until(lambda: t.b('gstate') == 3, 120, 2), 'over the line after the fourth: finished')
    check(t.score() - sc in range(50 * 200, 50 * 200 + 30), 'and 200 points a second left (%d to %d)' % (sc, t.score()))
    check(t.msg() == ['FINISHED', 'BONUS 010000'], 'FINISHED, BONUS (%s)' % t.msg())


def t_timeup(t):
    print('the time running out')
    t.start()
    t.poke('tsec', [1])
    check(t.until(lambda: t.b('gstate') == 3, 120), 'the clock to 0: the game over')
    check(t.msg() == ['TIME UP', 'NOT QUALIFIED'], 'TIME UP, NOT QUALIFIED (%s)' % t.msg())
    check(t.until(lambda: t.b('gstate') == 1, 400, 10), 'then the hall of fame (a low score)')


def t_hof(t):
    print('the hall of fame')
    t.start()
    t.poke('score', [0x02, 0x10, 0x00])
    t.poke('tsec', [1])
    check(t.until(lambda: t.b('gstate') == 4, 600, 10), 'a score of 21000: a name for the hall of fame')
    check(t.b('hsr') == 3, 'fourth (%d)' % t.b('hsr'))
    t.g.tap('right', 4); t.g.step(10)
    t.g.tap('right', 4); t.g.step(10)
    t.g.tap('space', 4); t.g.step(10)
    t.g.tap('left', 4); t.g.step(10)
    t.g.tap('space', 4); t.g.step(10)
    t.g.tap('space', 4)
    check(t.until(lambda: t.b('gstate') == 1, 900, 10), 'three initials: the hall of fame')
    row = t.g.mem(S['HSTAB'] + 3 * 6, 6)
    check(row[:3] == bytes([0x02, 0x10, 0x00]) and row[3:] == fonts.code('C A'),
          'in it, fourth: 021000 "C A" (%s)' % row.hex())


def t_hofdisk(t, dsk):
    t.close()
    d = open(dsk, 'rb').read()
    k = d.find(b'APHF')
    row = d[k + 4 + 3 * 6:k + 4 + 4 * 6] if k >= 0 else b''
    check(row[:3] == bytes([0x02, 0x10, 0x00]), 'written onto the disk, in APEXSCOR.DAT (%s)' % row.hex())


def t_stick(t):
    print('the stick')
    t.start(joy=True)
    check(t.b('joymode') == 1, 'its button starts a game on the stick')
    t.cars_away()
    t.g.stick(32, 32)
    t.g.button(1)
    t.g.step(200)
    check(t.w('v') > 1500, 'the button is the throttle (%d)' % t.w('v'))
    t.g.stick(32, 0)
    t.g.step(20)
    check(t.b('gear') == 1, 'pushed up: HI')
    t.g.stick(32, 63)
    t.g.step(20)
    check(t.b('gear') == 0, 'pulled down: LO')
    t.g.stick(32, 32)
    t.pokew('plx', 0)
    t.g.stick(0, 32)
    t.g.step(16)
    a = t.sw('plx')
    t.pokew('plx', 0)
    t.g.stick(20, 32)
    t.g.step(16)
    b = t.sw('plx')
    check(a < b < 0, 'across: steers as far as it is pushed (%d, %d)' % (a, b))
    t.g.stick(32, 32)
    t.g.button(0)


def t_picture(t):
    print('the picture')
    t.start()
    t.cars_away()
    t.at(1000)
    t.pokew('plx', 0)
    t.g.step(40)
    f = t.g.last
    def px(x, y):          # (the 128 x 96 screen's pixel x, y)
        i = ((24 + 2 * y) * 320 + 32 + 2 * x) * 3
        return tuple(f[i:i + 3])
    check(px(64, 18) == (0x07, 0xE3, 0x99), 'the sky cyan (colour set 1) %s' % (px(64, 18),))
    check(px(2, 80) == (0x07, 0xFF, 0x00), 'the grass green (colour set 0) %s' % (px(2, 80),))
    check(px(30, 80) == (0x3B, 0x08, 0xFF), 'the road blue %s' % (px(30, 80),))
    check(px(64, 39) == (0xFF, 0x81, 0x00), 'the horizon orange %s' % (px(64, 39),))
    check(px(64, 40) != (0xFF, 0xFF, 0xFF), 'and the road\'s first row in colour set 0 already')
    check(px(50, 80) == (0xCC, 0x00, 0x3B) and px(48, 78) == (0xFF, 0xFF, 0x00), 'the car at the foot: its wing, red on yellow')


TESTS = [('title', t_title), ('start', t_start), ('gears', t_gears), ('grass', t_grass), ('crash', t_crash),
         ('qualify', t_qualify), ('race', t_race), ('timeup', t_timeup), ('stick', t_stick),
         ('picture', t_picture)]


def main():
    global T_pgtab
    want = sys.argv[1:]
    tmp = tempfile.mkdtemp(prefix='apex-test-')
    try:
        for name, fn in TESTS:
            if want and name not in want:
                continue
            t = T()
            if T_pgtab is None:
                T_pgtab = list(t.g.mem(S['PGTAB'], 32))
            try:
                fn(t)
            finally:
                t.close()
        if not want or 'hof' in want:
            dsk = os.path.join(tmp, 'apex.dsk')
            shutil.copy(os.path.join(HERE, 'build', 'apex.dsk'), dsk)
            t = T(dsk=dsk)
            if T_pgtab is None:
                T_pgtab = list(t.g.mem(S['PGTAB'], 32))
            t_hof(t)
            t_hofdisk(t, dsk)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print('FAILS', len(FAILS))
    for f in FAILS:
        print('  ', f)
    return 1 if FAILS else 0


if __name__ == '__main__':
    sys.exit(main())
