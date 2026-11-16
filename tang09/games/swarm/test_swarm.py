#!/usr/bin/env python3
"""test_swarm.py -- SWARM's rules, run in cocomini off its own disk.

    python3 test_swarm.py [name ...]

Each test starts the game as the board does (RUN"SWARM", the data read off
the disk by the game itself) and plays it through the keyboard, the stick
and its button, setting a scene where a test needs one by writing the
convoy, the aliens out of it and the shots into memory.  Needs
basic/tools/cocomini and your own Disk Extended Color BASIC ROMs in
basic/build (ref16k.rom, disk11.rom).
"""
import os
import shutil
import struct
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import build
import harness
import fonts
import sounds

S = harness.syms()
FAILS = []
DV, BU, EX = 16, 6, 5
NDIV, NBUL, NEXP = 14, 10, 6
SHIPY = 168
LAYOUT = [0 if k is None else k + 1 for row in build.LAYOUT for k in row]
DS_PEEL, DS_DIVE, DS_ESC, DS_BACK = 1, 2, 3, 4


def check(cond, what):
    print(('  ok   ' if cond else '  FAIL ') + what)
    if not cond:
        FAILS.append(what)


class T:
    """A game, from its title."""
    def __init__(self, extra=(), dsk=None, junk=False):
        self.g = harness.Game(dsk=dsk, extra=extra)
        if junk:        # memory as a real machine leaves it: not all zero
            self.g.step(2)
            self.g.poke(0x0E00, bytes((37 * i + 91) & 255 | 1 for i in range(0x1000 - 0x0E00)))
            self.g.poke(S['nframe'], [0, 0])
        for _ in range(80):
            self.g.step(30)
            if self.w('nframe') > 3:
                return
        raise RuntimeError('the title never came')

    def close(self):
        self.g.close()

    def w(self, n):
        return struct.unpack('>H', bytes(self.g.mem(S[n], 2)))[0]

    def b(self, n):
        return self.g.mem(S[n], 1)[0]

    def poke(self, n, data):
        self.g.poke(S[n] if isinstance(n, str) else n, data)

    def pokew(self, n, v):
        self.poke(n, [(v >> 8) & 255, v & 255])

    def score(self):
        return int(bytes(self.g.mem(S['score'], 3)).hex())

    def start(self, joy=False):
        if joy:
            self.g.button(1); self.g.step(6); self.g.button(0)
        else:
            self.g.tap('space', 6)
        if not self.until(lambda: self.b('gstate') == 2, 600, 10):
            raise RuntimeError('play never began')

    def until(self, cond, frames, step=2):
        for _ in range(0, frames, step):
            self.g.step(step)
            if cond():
                return True
        return False

    def scene(self, slots=None):
        """Play held still: nothing dives, no aliens out, no shots or
        explosions; the convoy as `slots` (FSLOT bytes; the full convoy if
        None), swaying no more (its left edge at 24); the ship at 64."""
        self.poke('nowave', [1])
        self.poke('DIVS', bytes(NDIV * DV))
        self.poke('BULS', bytes(NBUL * BU))
        self.poke('EXPS', bytes(NEXP * EX))
        fs = [1 if k else 0 for k in LAYOUT] if slots is None else slots
        self.poke('FSLOT', bytes(fs))
        self.poke('nleft', [sum(1 for v in fs if v)])
        self.poke('nhome', [sum(1 for v in fs if v == 1)])
        self.poke('nout', [sum(1 for v in fs if v == 2)])
        self.pokew('fx', 24 * 256)
        self.pokew('plx', 64 * 256)
        self.poke('plon', [1])
        self.poke('mison', [0])
        self.poke('gstate', [2])
        self.poke('endless', [0])
        self.pokew('dtim', 30000)
        self.pokew('ftim', 30000)
        self.g.step(4)
        self.pokew('fx', 24 * 256)

    def hold_convoy(self):
        """the convoy's sway stopped where it is (tests only)"""
        self.pokew('fx', 24 * 256)

    def diver(self, i, st, slot, x, y, a=0, spd=0, k=None, lead=0, ofx=0, esc=0, esl=0, sh=0):
        k = (LAYOUT[slot] - 1) if k is None else k
        rec = bytes([st, slot]) + bytes([x, 0, y, 0, a & 255, 0, 255, k, lead, ofx & 255, sh, spd,
                                         esc, esl])
        self.poke(S['DIVS'] + i * DV, rec)

    def divs(self):
        m = self.g.mem(S['DIVS'], NDIV * DV)
        return [m[i * DV:(i + 1) * DV] for i in range(NDIV)]

    def slots(self):
        return list(self.g.mem(S['FSLOT'], 60))

    def fire_at(self, x):
        """the ship to column x (pixels), the missile fired"""
        self.pokew('plx', x * 256)
        self.g.step(2)
        self.g.tap('space', 3)


def col_x(t, c):
    return t.w('fx') // 256 + c * 8 + 3


# ---------------------------------------------------------------------------
def t_load():
    """the game reads its own data into the extended memory and sets itself up"""
    t = T()
    try:
        spr = open(os.path.join(HERE, 'build', 'spr.bin'), 'rb').read()
        got = bytes(t.g.mem(0x9800, len(spr)))
        check(got == spr, 'the compiled sprites are in place (%d bytes)' % len(spr))
        hp = sounds.hum_pages()
        check(bytes(t.g.mem(0xC600, len(hp))) == hp, "the hum's pages are in place")
        check(t.b('gstate') == 0, 'the title is up')
    finally:
        t.close()


def t_title():
    """the title with its score table, then the hall of fame"""
    t = T()
    try:
        t.g.step(20)
        t.g.shot(os.path.join(HERE, 'build', 'shot_title.png'))
        t.pokew('gtim', 2)
        ok = t.until(lambda: t.b('tpage') == 1, 60, 2)
        t.g.step(10)
        t.g.shot(os.path.join(HERE, 'build', 'shot_hof.png'))
        check(ok, 'the hall of fame follows the title')
    finally:
        t.close()


def t_start():
    """a game: PLAYER ONE and the tune, then the full convoy and three ships"""
    t = T()
    try:
        t.g.tap('space', 6)
        ok = t.until(lambda: t.b('gstate') == 1, 60, 2)
        check(ok, 'PLAYER ONE first')
        ok = t.until(lambda: t.b('gstate') == 2, 600, 10)
        check(ok, 'then the play')
        check(t.b('nleft') == 46 and t.b('lives') == 3 and t.b('nflags') == 1,
              'forty-six aliens, three ships, the first flag (%d, %d, %d)' % (
                  t.b('nleft'), t.b('lives'), t.b('nflags')))
        check(t.slots() == [1 if k else 0 for k in LAYOUT] or t.b('nout') > 0,
              'the convoy: 2 flagships, 6 hornets, 8 emissaries, 30 drones')
        t.g.step(30)
        t.g.shot(os.path.join(HERE, 'build', 'shot_play.png'))
    finally:
        t.close()


def t_move():
    """the ship goes across, and stops at each edge"""
    t = T()
    try:
        t.start()
        t.scene()
        t.g.key('right', 1)
        t.g.step(200)
        t.g.key('right', 0)
        r = t.w('plx') // 256
        t.g.key('left', 1)
        t.g.step(200)
        t.g.key('left', 0)
        l = t.w('plx') // 256
        check(r == 123 and l == 4, 'right to 123, left to 4 (%d, %d)' % (r, l))
    finally:
        t.close()


def t_convoy():
    """a drone shot in the convoy: 30, gone from its place, an explosion"""
    t = T()
    try:
        t.start()
        t.scene()
        x = col_x(t, 5)
        t.fire_at(x)
        ok = t.until(lambda: t.score() != 0, 120, 2)
        check(ok and t.score() == 30, 'scored 30 (%d)' % t.score())
        check(t.slots()[55] == 0 and t.b('nleft') == 45, 'the bottom one in column 5 gone')
        e = t.g.mem(S['EXPS'], NEXP * EX)
        check(any(e[i * EX] for i in range(NEXP)), 'an explosion')
        t.g.step(4)
        check(t.b('mison') == 0, 'the missile back on the nose')
        # the next one up in that column, then a hornet, an emissary
        t.fire_at(x)
        t.until(lambda: t.score() != 30, 120, 2)
        check(t.score() == 60 and t.slots()[45] == 0, 'then the one above: 30 more (%d)' % t.score())
    finally:
        t.close()


def t_gap():
    """a missile up a gap between two columns hits nothing"""
    t = T()
    try:
        t.start()
        t.scene()
        x = col_x(t, 4) + 4         # the gap after column 4's aliens
        t.fire_at(x)
        t.g.step(70)
        check(t.score() == 0 and t.b('nleft') == 46, 'nothing hit (%d)' % t.score())
    finally:
        t.close()


def t_dive():
    """an alien out of the convoy is worth more: a drone 60, an emissary 80,
    a hornet 100"""
    t = T()
    try:
        t.start()
        for slot, want in ((55, 60), (25, 80), (15, 100)):
            fs = [1 if k else 0 for k in LAYOUT]
            fs[slot] = 2
            t.scene(fs)
            t.poke('nhome', [45])
            t.poke('nout', [1])
            t.poke('score', [0, 0, 0])
            t.diver(0, DS_DIVE, slot, 100, 130)
            t.fire_at(100)
            t.until(lambda: t.score() != 0, 120, 2)
            check(t.score() == want and t.slots()[slot] == 0 and t.divs()[0][0] == 0,
                  'kind %d diving: %d (%d)' % (LAYOUT[slot] - 1, want, t.score()))
    finally:
        t.close()


def t_flag():
    """a diving flagship: 150 alone, 200 and 300 with escorts beside it,
    800 with both its escorts shot first; the points shown where it was hit"""
    t = T()
    try:
        t.start()
        for esc, esl, live, want, pidx in ((0, 0, 0, 150, 1), (2, 1, 1, 200, 2),
                                          (2, 0, 2, 300, 3), (2, 2, 0, 800, 4)):
            fs = [1 if k else 0 for k in LAYOUT]
            fs[3] = 2
            t.scene(fs)
            t.poke('score', [0, 0, 0])
            t.diver(0, DS_DIVE, 3, 64, 110, esc=esc, esl=esl)
            for j in range(live):       # its escorts, beside it
                fs[12 + 2 * j] = 2
                t.diver(1 + j, DS_ESC, 12 + 2 * j, 56 + 16 * j, 122, lead=4, ofx=-8 + 16 * j)
            t.poke('FSLOT', bytes(fs))
            t.fire_at(64)
            t.until(lambda: t.score() != 0, 120, 2)
            e = t.g.mem(S['EXPS'], NEXP * EX)
            shown = [e[i * EX + 4] for i in range(NEXP) if e[i * EX]]
            check(t.score() == want and pidx in shown,
                  '%d escorts, %d of them lost first: %d, shown (%d, %s)' % (esc, esl, want, t.score(), shown))
            if want == 800:
                t.g.step(24)
                t.g.shot(os.path.join(HERE, 'build', 'shot_800.png'))
    finally:
        t.close()


def t_escort():
    """a flagship attack in play: its two escorts shot, then it: 100 each,
    and 800"""
    t = T()
    try:
        t.start()
        fs = [1 if k else 0 for k in LAYOUT]
        for s in (3, 12, 14):
            fs[s] = 2
        t.scene(fs)
        t.diver(0, DS_DIVE, 3, 64, 100, esc=2)
        t.diver(1, DS_ESC, 12, 56, 112, lead=4, ofx=-8)
        t.diver(2, DS_ESC, 14, 72, 112, lead=4, ofx=8)
        t.g.step(4)
        d = t.divs()
        check(d[1][2] == 56 and d[2][2] == 72 and d[1][4] == 112, 'the escorts fly beside it')
        t.fire_at(56)
        t.until(lambda: t.score() == 100, 120, 2)
        t.g.step(6)
        t.fire_at(72)
        t.until(lambda: t.score() == 200, 120, 2)
        check(t.score() == 200 and t.divs()[0][15] == 2, 'both escorts: 100 each, the flagship knows (%d)' % t.score())
        t.g.step(6)
        t.fire_at(64)
        t.until(lambda: t.score() != 200, 120, 2)
        check(t.score() == 1000, 'then the flagship: 800 (%d)' % t.score())
    finally:
        t.close()


def t_launch():
    """in play the aliens dive: singles from the convoy's edges, and a
    flagship with escorts"""
    t = T()
    try:
        t.start()
        t.scene()
        t.poke('nowave', [0])
        t.pokew('dtim', 2)
        t.pokew('ftim', 30000)
        ok = t.until(lambda: any(d[0] for d in t.divs()), 60, 2)
        d = [x for x in t.divs() if x[0]]
        check(ok and len(d) == 1 and d[0][1] % 10 in (0, 9),
              'a single from an edge column (%s)' % [x[1] for x in d])
        t.pokew('ftim', 2)
        ok = t.until(lambda: any(x[0] and x[9] == 0 for x in t.divs()), 60, 2)
        d = [x for x in t.divs() if x[0]]
        f = [x for x in d if x[9] == 0]
        e = [x for x in d if x[0] == DS_ESC]
        check(ok and len(f) == 1 and len(e) == 2 and f[0][14] == 2,
              'a flagship with two escorts (%d flagships, %d escorts)' % (len(f), len(e)))
        t.g.step(40)
        t.g.shot(os.path.join(HERE, 'build', 'shot_attack.png'))
        ok = t.until(lambda: any(t.g.mem(S['BULS'], NBUL * BU)[i * BU] for i in range(NBUL)), 300, 4)
        check(ok, 'and they shoot')
    finally:
        t.close()


def t_return():
    """an alien that misses goes off the bottom, back in at the top, and
    into its place again"""
    t = T()
    try:
        t.start()
        fs = [1 if k else 0 for k in LAYOUT]
        fs[50] = 2
        t.scene(fs)
        t.poke('nhome', [45])
        t.poke('nout', [1])
        t.poke('plon', [0])
        t.diver(0, DS_DIVE, 50, 40, 186, spd=30)
        ok = t.until(lambda: t.divs()[0][0] == DS_BACK, 60, 2)
        check(ok, 'round to the top')
        ok = t.until(lambda: t.divs()[0][0] == 0, 900, 6)
        check(ok and t.slots()[50] == 1 and t.b('nhome') == 46 and t.b('nout') == 0,
              'and back in its place (%s, %d, %d)' % (t.slots()[50], t.b('nhome'), t.b('nout')))
    finally:
        t.close()


def t_death():
    """a shot hits the ship: it blows up, the aliens go home, the next ship"""
    t = T()
    try:
        t.start()
        t.scene()
        t.poke('BULS', bytes([1, 64, 0, SHIPY - 4, 0, 0]))
        ok = t.until(lambda: t.b('gstate') == 3, 60, 2)
        check(ok and t.b('plon') == 0, 'blown up')
        t.g.step(8)
        t.g.shot(os.path.join(HERE, 'build', 'shot_death.png'))
        ok = t.until(lambda: t.b('gstate') == 2, 600, 10)
        check(ok and t.b('lives') == 2 and t.b('plon') == 1, 'the next ship (%d left)' % t.b('lives'))
    finally:
        t.close()


def t_ram():
    """an alien flying into the ship: both blown up, no points"""
    t = T()
    try:
        t.start()
        fs = [1 if k else 0 for k in LAYOUT]
        fs[51] = 2
        t.scene(fs)
        t.poke('nhome', [45])
        t.poke('nout', [1])
        t.diver(0, DS_DIVE, 51, 64, SHIPY - 6, spd=24)
        ok = t.until(lambda: t.b('gstate') == 3, 60, 2)
        check(ok and t.slots()[51] == 0 and t.b('nleft') == 45 and t.score() == 0,
              'the ship and the alien gone, no points')
    finally:
        t.close()


def t_wave():
    """the convoy cleared: the next at once, a flag more, quicker"""
    t = T()
    try:
        t.start()
        fs = [0] * 60
        fs[55] = 1
        t.scene(fs)
        d0 = t.b('dspd')
        t.fire_at(col_x(t, 5))
        t.until(lambda: t.b('nleft') == 0, 120, 2)
        t.poke('nowave', [0])           # (held still until the last is hit)
        ok = t.until(lambda: t.b('wave') == 2, 60, 2)
        check(ok and t.b('nleft') == 46 and t.b('nflags') == 2, 'wave 2: a full convoy, two flags')
        check(t.b('dspd') > d0 and t.b('dmax') >= 3, 'its aliens quicker, more out at once')
    finally:
        t.close()


def t_extra():
    """a fourth ship at 7,000 points, and only one"""
    t = T()
    try:
        t.start()
        t.scene()
        t.poke('score', [0x00, 0x69, 0x90])
        t.fire_at(col_x(t, 5))
        t.until(lambda: t.score() != 6990, 120, 2)
        check(t.score() == 7020 and t.b('lives') == 4, 'at 7,020: four ships (%d)' % t.b('lives'))
        t.poke('score', [0x01, 0x40, 0x00])
        t.g.step(4)
        t.fire_at(col_x(t, 6))
        t.until(lambda: t.score() != 14000, 120, 2)
        check(t.b('lives') == 4, 'none more at 14,000')
    finally:
        t.close()


def t_endless():
    """the last few aliens dive again and again instead of going home"""
    t = T()
    try:
        t.start()
        fs = [0] * 60
        for sl in (50, 51, 52, 53):
            fs[sl] = 1
        t.scene(fs)
        t.poke('nowave', [0])
        t.pokew('dtim', 2)
        ok = t.until(lambda: t.b('endless') == 1, 30, 2)
        check(ok, 'four left: they all come')
        # one coming back in from the top, round again
        fs[50] = 2
        t.scene(fs)
        t.poke('nhome', [3])
        t.poke('nout', [1])
        t.poke('endless', [1])
        t.diver(0, DS_BACK, 50, 40, 230)
        ok = t.until(lambda: t.divs()[0][0] == DS_DIVE, 120, 2)
        check(ok and t.slots()[50] == 2, 'back in at the top, it dives again')
    finally:
        t.close()


def t_hof():
    """game over with a great score: initials, into the hall of fame, onto the
    disk; and the next time the game is run, read back off it"""
    tmp = tempfile.mkdtemp()
    dsk = os.path.join(tmp, 'sw.dsk')
    shutil.copy(os.path.join(HERE, 'build', 'swarm.dsk'), dsk)
    t = T(dsk=dsk)
    try:
        t.start()
        t.scene()
        t.poke('score', [0x05, 0x00, 0x00])
        t.poke('lives', [1])
        t.poke('BULS', bytes([1, 64, 0, SHIPY - 4, 0, 0]))
        ok = t.until(lambda: t.b('gstate') == 5, 900, 10)
        check(ok, 'game over, then the initials')
        t.g.step(10)
        t.g.tap('up', 3)
        t.g.step(10)
        t.g.shot(os.path.join(HERE, 'build', 'shot_initials.png'))
        for _ in range(3):
            t.g.tap('space', 3)
            t.g.step(10)
        ok = t.until(lambda: t.b('gstate') == 0, 900, 10)
        check(ok, 'then the title again')
        hs = bytes(t.g.mem(S['HSTAB'], 6))
        check(hs == bytes([0x05, 0, 0]) + fonts.code('BAA'), 'top of the table: 50000 BAA (%s)' % hs.hex())
        check(t.b('hs_err') == 0, 'written to the disk without an error')
    finally:
        t.close()
    raw = open(dsk, 'rb').read()
    sec = None
    for k in range(0, len(raw), 256):
        if raw[k:k + 4] == b'SWHF':
            sec = raw[k:k + 256]
    check(sec is not None and sec[4:10] == bytes([0x05, 0, 0]) + fonts.code('BAA') and sum(sec) % 256 == 0,
          "the disk's SWSCORES.DAT holds it, whole")
    t = T(dsk=dsk)
    try:
        hs = bytes(t.g.mem(S['HSTAB'], 6))
        check(hs == bytes([0x05, 0, 0]) + fonts.code('BAA'), 'and a new run reads it back off the disk')
    finally:
        t.close()
    shutil.rmtree(tmp)


def t_pace():
    """no field sync missed; the rules at 30 a second, the pictures near it"""
    t = T()
    try:
        t.start()
        t.poke('lives', [9])
        t.g.key('right', 1)
        t.g.step(30)
        f0, s0, p0 = t.w('nfield'), t.w('nframe'), t.w('nrend')
        t.g.step(300)
        f1, s1, p1 = t.w('nfield'), t.w('nframe'), t.w('nrend')
        t.g.key('right', 0)
        check(abs((f1 - f0) - 300) <= 6, '300 fields, %d counted' % (f1 - f0))
        check(abs((s1 - s0) - (f1 - f0) / 2) <= 2, 'a step every second field (%d steps)' % (s1 - s0))
        print('       %.1f pictures a second' % ((p1 - p0) / 5))
        check((p1 - p0) / 5 >= 24, 'at least 24 pictures a second in the play')
    finally:
        t.close()


def t_sticks():
    """a game started with the stick's button is played with the stick"""
    t = T()
    try:
        t.start(joy=True)
        t.scene()
        check(t.b('joymode') == 1, 'the stick plays it')
        t.g.stick(63, 32)
        t.g.step(120)
        r = t.w('plx') // 256
        t.g.stick(0, 32)
        t.g.step(240)
        l = t.w('plx') // 256
        t.g.stick(32, 32)
        check(r == 123 and l == 4, 'pushed right, then left (%d, %d)' % (r, l))
        t.g.button(1)
        t.g.step(4)
        t.g.button(0)
        t.g.step(2)
        check(t.b('mison') == 1, 'its button fires')
    finally:
        t.close()


def t_swap():
    """C on the title swaps blue and orange: the masks, the sprites' bytes,
    the turned aliens' bank"""
    t = T()
    try:
        b0 = t.g.mem(S['SPR_D0'], 64)
        t.g.tap('c', 3)
        t.g.step(10)
        b1 = t.g.mem(S['SPR_D0'], 64)
        check(t.b('phase') == 1 and t.b('xbank') == 0x80 and t.b('cblu') == 0xAA,
              'phase B: the masks and the bank')
        check(b0 != b1, "the compiled sprites' bytes")
        t.g.tap('c', 3)
        t.g.step(10)
        check(t.b('phase') == 0 and bytes(t.g.mem(S['SPR_D0'], 64)) == bytes(b0), 'and back')
    finally:
        t.close()


def t_sound():
    """the hum plays from its own pages, throbbing; a shot plays from the
    ring over it, and the hum comes back after; quicker when few are left"""
    t = T()
    try:
        t.start()
        t.scene()
        pages = set()
        for _ in range(12):
            t.g.step(1)
            pages.add(t.g.mem(0x0110, 1)[0])
        check(pages <= set(range(0xC6, 0xCA)) and len(pages) >= 3,
              'the slow hum: its pages, changing (%s)' % sorted('%02X' % p for p in pages))
        fs = [0] * 60                   # (nothing for the missile to hit)
        fs[0] = 1
        t.scene(fs)
        t.g.tap('space', 2)
        t.g.step(1)
        check(t.g.mem(0x0110, 1)[0] == 0x0F and t.b('con') == 1, 'a shot: the ring')
        ok = t.until(lambda: t.b('con') == 0, 60, 2)
        t.g.step(4)
        pg = t.g.mem(0x0110, 1)[0]
        check(ok and 0xC6 <= pg <= 0xCD, 'and the hum after it (%02X)' % pg)
        fs = [0] * 60
        for sl in range(50, 60):
            fs[sl] = 1
        t.scene(fs)
        pages = set()
        for _ in range(12):
            t.g.step(1)
            pages.add(t.g.mem(0x0110, 1)[0])
        check(pages <= set(range(0xCA, 0xCE)), 'ten left: the quick hum (%s)' % sorted('%02X' % p for p in pages))
    finally:
        t.close()


def t_clean():
    """nothing left behind on any page: with the convoy empty and nothing
    flying, the playfield holds only the stars"""
    t = T()
    try:
        t.start()
        t.poke('nowave', [0])
        t.poke('lives', [9])
        t.g.key('space', 1)
        t.g.step(400)
        t.g.key('space', 0)
        t.scene([0] * 60)
        t.poke('nleft', [1])
        t.poke('nowave', [1])
        t.poke('plon', [0])
        t.g.step(20)
        for n, p in enumerate((0x1200, 0x8000, 0xD000)):
            m = t.g.mem(p + 16 * 32, (184 - 16) * 32)
            nz = sum(1 for v in m if v)
            check(nz <= 40, 'page %d: %d bytes lit (the stars: 40 at most)' % (n, nz))
    finally:
        t.close()


def t_junk():
    """started over memory that is not all zero, as on the board: the aliens
    still dive"""
    t = T(junk=True)
    try:
        t.start()
        t.poke('lives', [9])
        ok = t.until(lambda: any(d[0] for d in t.divs()), 600, 10)
        check(ok, 'the aliens come out')
    finally:
        t.close()


TESTS = [t_load, t_title, t_start, t_move, t_convoy, t_gap, t_dive, t_flag, t_escort, t_launch,
         t_return, t_death, t_ram, t_wave, t_extra, t_endless, t_hof, t_pace, t_sticks, t_swap,
         t_sound, t_clean, t_junk]

if __name__ == '__main__':
    want = sys.argv[1:]
    for f in TESTS:
        if want and f.__name__ not in want and f.__name__[2:] not in want:
            continue
        print(f.__name__ + ': ' + f.__doc__.split('\n')[0])
        try:
            f()
        except Exception as e:     # noqa: BLE001
            check(False, '%s raised %r' % (f.__name__, e))
    print('\n' + ('ALL PASSED' if not FAILS else '%d FAILED' % len(FAILS)))
    sys.exit(1 if FAILS else 0)
