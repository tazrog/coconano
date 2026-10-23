#!/usr/bin/env python3
"""test_guard.py -- PLANET GUARD's rules, run in cocomini off its own disk.

    python3 test_guard.py [name ...]

Each test starts the game as the board does (RUN"GUARD", the data read off
the disk by the game itself) and plays it through the keyboard, the sticks
and the fire buttons, setting a scene where a test needs one by writing the
enemies and humanoids into memory.  Needs basic/tools/cocomini and your own
Disk Extended Color BASIC ROMs in basic/build (ref16k.rom, disk11.rom).
"""
import os
import shutil
import struct
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'gameengine'))
import build
import harness
import sounds
import fonts

S = harness.syms()
FAILS = []
OB, HU, BU = 16, 10, 10
PLX = 0x4000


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
            self.g.poke(S['nframe'], [0, 0])     # (all but what says the title is up)
        for _ in range(80):
            self.g.step(30)
            if self.w('nframe') > 3:
                return
        raise RuntimeError('the title never came')

    def close(self):
        self.g.close()

    def w(self, n):
        return struct.unpack('>H', bytes(self.g.mem(S[n], 2)))[0]

    def sw(self, n):
        return struct.unpack('>h', bytes(self.g.mem(S[n], 2)))[0]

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
        if not self.until(lambda: self.b('gstate') == 2, 400, 10):
            raise RuntimeError('play never began')

    def until(self, cond, frames, step=2):
        for _ in range(0, frames, step):
            self.g.step(step)
            if cond():
                return True
        return False

    def scene(self, hums=0):
        """Play, with nothing about: no enemies, shots or pieces, no lander
        due for a long while, no baiter; the ship still at PLX, line 100,
        facing right; the first `hums` humanoids walking, the rest gone."""
        self.poke('nowave', [1])
        self.poke('OBJS', bytes(32 * OB))
        self.poke('BULS', bytes(24 * BU))
        self.poke('PARTS', bytes(40 * 8))
        self.poke('LASERS', bytes(4 * 8))
        h = bytearray(10 * HU)
        for i in range(hums):
            x = (0xA000 + i * 0x0800) & 0xFFFF
            h[i * HU:(i + 1) * HU] = bytes([1]) + x.to_bytes(2, 'big') + bytes([184, 0, 0, 0, 0, 1, 0])
        self.poke('HUMS', h)
        self.pokew('plx', PLX)
        self.pokew('plvx', 0)
        self.poke('ply', [100])
        self.poke('plface', [0])
        self.poke('spos', [22])
        self.poke('carry', [0])
        self.poke('planet', [1])
        self.poke('plon', [1])
        self.poke('gstate', [2])
        self.poke('flash', [0])
        self.g.step(4)

    def obj(self, slot, t, x, y, st=0, h=0, dx=0, dy=0, by=None, t1=255, t2=0, k=0):
        rec = bytes([t, st]) + (x & 0xFFFF).to_bytes(2, 'big') + bytes([y, 0]) + \
            (dx & 0xFFFF).to_bytes(2, 'big') + (dy & 0xFFFF).to_bytes(2, 'big') + \
            bytes([t1, t2, h, k, y if by is None else by, 0])
        self.poke(S['OBJS'] + slot * OB, rec)

    def hum(self, i, st, x, y, vy=0, fy=None):
        rec = bytes([st]) + (x & 0xFFFF).to_bytes(2, 'big') + bytes([y, 0]) + \
            (vy & 0xFFFF).to_bytes(2, 'big') + bytes([y if fy is None else fy, 1, 0])
        self.poke(S['HUMS'] + i * HU, rec)

    def objs(self):
        m = self.g.mem(S['OBJS'], 32 * OB)
        return [m[i * OB:(i + 1) * OB] for i in range(32)]

    def hums(self):
        m = self.g.mem(S['HUMS'], 10 * HU)
        return [m[i * HU:(i + 1) * HU] for i in range(10)]


# ---------------------------------------------------------------------------
def t_load():
    """the extended memory and the tables up in RAM after loading: the sounds
    doubled up as sounds.py says, the compiled sprites, the mountains"""
    tmp = tempfile.mkdtemp()
    y = os.path.join(tmp, 'x.bin')
    t = T(extra=['-Y', y])
    try:
        spr = open(os.path.join(HERE, 'build', 'spr.bin'), 'rb').read()
        hi, _ = build.high_tables()
        check(bytes(t.g.mem(0x9800, len(spr))) == spr, 'the compiled sprites are in place at $9800')
        check(bytes(t.g.mem(0xE800, len(hi))) == hi, 'the mountains\' tables at $E800')
    finally:
        t.close()
    x = open(y, 'rb').read()
    a = 0
    ok = True
    for name, pri, packed, ring, loops in sounds.encoded():
        ok &= x[a:a + len(ring)] == ring
        a += len(ring)
    check(ok, 'every sound in the extended memory as sounds.py made it, doubled (%d bytes)' % a)
    shutil.rmtree(tmp)


def t_title():
    """the title page, then the hall of fame, and a game from the space bar"""
    t = T()
    try:
        check(t.b('gstate') == 0, 'the title')
        t.g.shot(os.path.join(HERE, 'build', 'shot_title.png'))
        t.until(lambda: t.b('tpage') == 1, 600, 20)
        check(t.b('tpage') == 1, 'it turns to the hall of fame')
        t.g.step(10)
        t.g.shot(os.path.join(HERE, 'build', 'shot_hof.png'))
        t.start()
        check(t.b('gstate') == 2 and t.b('joymode') == 0, 'the space bar starts a keyboard game')
        check(t.b('lives') == 3 and t.b('bombs') == 3 and t.b('wave') == 1, 'three ships, three smart bombs, wave 1')
        hs = t.hums()
        check(sum(1 for h in hs if h[0] == 1) == 10, 'ten humanoids walking')
        t.g.step(60)
        t.g.shot(os.path.join(HERE, 'build', 'shot_play.png'))
    finally:
        t.close()


def t_fly():
    """the ship's thrust to its top speed, and turning round: the arcade's
    reverse, the ship gliding across the screen"""
    t = T()
    try:
        t.start()
        t.scene()
        t.g.key('right', 1)
        t.g.step(90)
        v = t.sw('plvx')
        check(v == 448, 'held right: up to the top speed (%d)' % v)
        t.g.key('right', 0)
        t.g.key('left', 1)
        t.g.step(4)
        check(t.b('plface') == 1, 'pushed left it turns round')
        t.g.step(90)
        check(t.sw('plvx') == -448 and t.b('spos') == 98,
              'and flies left at full speed, gliding to the screen\'s right (%d, %d)' % (t.sw('plvx'), t.b('spos')))
        t.g.key('left', 0)
        t.g.step(150)
        check(t.sw('plvx') == 0, 'let go, it slows to a stop')
        y0 = t.b('ply')
        t.g.key('up', 1); t.g.step(20); t.g.key('up', 0)
        check(t.b('ply') < y0, 'up climbs')
        t.g.key('up', 1); t.g.step(120); t.g.key('up', 0)
        check(t.b('ply') == 34, 'to the top of the playfield, no further (%d)' % t.b('ply'))
    finally:
        t.close()


def t_laser():
    """a lander in front of the ship, on its line: one shot, 150, in pieces"""
    t = T()
    try:
        t.start()
        t.scene()
        t.obj(0, 1, PLX + 40 * 64, 99, by=99)
        t.g.step(2)
        t.g.tap('space', 3)
        t.g.step(20)
        o = t.objs()[0]
        check(o[0] == 0, 'the lander is gone')
        check(t.score() == 150, 'scored 150 (%d)' % t.score())
        p = t.g.mem(S['PARTS'], 40 * 8)
        check(sum(1 for i in range(40) if p[i * 8]) > 0, 'its pieces flying')
        t.obj(0, 1, PLX - 40 * 64, 99, by=99)  # behind: the laser goes the way it faces
        t.g.tap('space', 3)
        t.g.step(20)
        check(t.objs()[0][0] == 1, 'one behind the ship is not hit')
    finally:
        t.close()


def t_abduct():
    """a lander over a humanoid drops onto it, carries it up, and the two at
    the top of the screen are a mutant; the humanoid is lost"""
    t = T()
    try:
        t.start()
        t.scene(hums=2)
        hx = 0xA000
        t.obj(0, 1, hx - 64, 140, st=1, h=1, dy=0x200)
        ok = t.until(lambda: t.hums()[0][0] == 2, 120)
        check(ok, 'it takes the humanoid')
        check(t.b('con') == 1 and t.b('cpri') == 8, 'the alarm sounds (the abduction\'s own, over the rest)')
        check(t.objs()[0][1] == 2, 'and carries it up')
        y1 = t.objs()[0][4]
        t.g.step(30)
        check(t.objs()[0][4] < y1, 'slowly rising')
        t.poke(S['OBJS'] + 4, [36])
        ok = t.until(lambda: t.objs()[0][0] == 2, 60)
        check(ok, 'at the top: a mutant')
        check(t.hums()[0][0] == 0 and t.hums()[1][0] == 1, 'the humanoid is gone, the other still walking')
        check(t.b('planet') == 1, 'the planet still there')
    finally:
        t.close()


def t_rescue():
    """a humanoid shot free falls; the ship catches it (500) and puts it
    down on the ground (500)"""
    t = T()
    try:
        t.start()
        t.scene(hums=2)
        t.hum(0, 3, PLX + 2 * 64, 98, fy=60)
        ok = t.until(lambda: t.hums()[0][0] == 4, 30)
        check(ok and t.b('carry') == 1, 'caught')
        check(t.score() == 500, 'for 500 (%d)' % t.score())
        t.g.key('down', 1)
        ok = t.until(lambda: t.hums()[0][0] == 1, 150)
        t.g.key('down', 0)
        check(ok and t.b('carry') == 0, 'put down at the ground, walking again')
        check(t.score() == 1000, 'for 500 more (%d)' % t.score())
    finally:
        t.close()


def t_fall():
    """a humanoid falling far dies; one falling a little lands, for 250"""
    t = T()
    try:
        t.start()
        t.scene(hums=3)
        t.hum(0, 3, 0x2000, 100, fy=60)
        t.hum(1, 3, 0x2800, 170, fy=165)
        t.until(lambda: t.hums()[0][0] != 3 and t.hums()[1][0] != 3, 200)
        h = t.hums()
        check(h[0][0] == 0, 'from high: dead')
        check(h[1][0] == 1, 'from low: walking')
        check(t.score() == 250, 'for 250 (%d)' % t.score())
    finally:
        t.close()


def t_planet():
    """the last humanoid gone: the planet blows up and every lander is a mutant"""
    t = T()
    try:
        t.start()
        t.scene(hums=1)
        t.obj(1, 1, 0x1000, 80, by=80)
        t.obj(0, 1, 0xA000 + 64, 37, st=2, h=1, dy=-0x60)
        t.hum(0, 2, 0xA000 + 128, 42)
        ok = t.until(lambda: t.b('planet') == 0, 60)
        check(ok, 'the planet is gone')
        o = t.objs()
        check(o[0][0] == 2 and o[1][0] == 2, 'both landers mutants now')
        t.g.step(4)
        t.g.shot(os.path.join(HERE, 'build', 'shot_planet.png'))
    finally:
        t.close()


def t_pod():
    """a pod shot: 1000, and five swarmers out of it"""
    t = T()
    try:
        t.start()
        t.scene()
        t.obj(0, 4, PLX + 40 * 64, 99)
        t.g.step(2)
        t.g.tap('space', 3)
        t.g.step(12)
        n = sum(1 for o in t.objs() if o[0] == 5)
        check(t.score() == 1000, 'scored 1000 (%d)' % t.score())
        check(n == 5, 'five swarmers (%d)' % n)
    finally:
        t.close()


def t_sbomb():
    """a smart bomb: everything on the screen gone and scored, nothing off it"""
    t = T()
    try:
        t.start()
        t.scene()
        for i, dx in enumerate((30, 60, 90)):
            t.obj(i, 1, PLX + dx * 64, 60 + 20 * i, by=60 + 20 * i)
        t.obj(3, 1, PLX + 400 * 64, 60, by=60)
        t.g.step(2)
        t.g.tap('s', 3)
        t.g.step(8)
        o = t.objs()
        check([x[0] for x in o[:4]] == [0, 0, 0, 1], 'the three on the screen gone, the far one not')
        check(t.score() == 450 and t.b('bombs') == 2, 'scored 450, a bomb used (%d, %d)' % (t.score(), t.b('bombs')))
    finally:
        t.close()


def t_hyper():
    """hyperspace: somewhere else on the planet"""
    t = T()
    try:
        t.start()
        t.scene()
        t.g.tap('h', 3)
        t.g.step(6)
        x = t.w('plx')
        check(x != PLX or t.b('gstate') == 3, 'gone elsewhere (or, one time in eight, in pieces)')
    finally:
        t.close()


def t_death():
    """an enemy's shot into the ship: in pieces, a ship lost, back after"""
    t = T()
    try:
        t.start()
        t.scene()
        b = bytes([1]) + (PLX + 3 * 64).to_bytes(2, 'big') + bytes([101, 0, 0, 0, 0, 0, 40])
        t.poke('BULS', b)
        ok = t.until(lambda: t.b('gstate') == 3, 20)
        check(ok, 'the ship blown up')
        t.g.step(6)
        t.g.shot(os.path.join(HERE, 'build', 'shot_death.png'))
        ok = t.until(lambda: t.b('gstate') == 2, 300, 10)
        check(ok and t.b('lives') == 2, 'back, with a ship fewer (%d)' % t.b('lives'))
    finally:
        t.close()


def t_wave():
    """the wave's landers all gone: its end, 100 a humanoid left, then wave 2"""
    t = T()
    try:
        t.start()
        t.scene(hums=4)
        t.poke('wlrem', [0])
        t.poke('nowave', [0])
        ok = t.until(lambda: t.b('gstate') == 4, 30)
        check(ok, 'the wave is done')
        check(t.score() == 400, 'a bonus of 4 x 100 (%d)' % t.score())
        t.g.step(10)
        t.g.shot(os.path.join(HERE, 'build', 'shot_wave.png'))
        ok = t.until(lambda: t.b('gstate') == 2, 600, 10)
        check(ok and t.b('wave') == 2, 'then wave 2 (%d)' % t.b('wave'))
        check(t.b('wlrem') == 15, 'twenty landers, five of them on their way (%d still to come)' % t.b('wlrem'))
    finally:
        t.close()


def t_extra():
    """a ship and a smart bomb more at 10,000"""
    t = T()
    try:
        t.start()
        t.scene()
        t.poke('score', [0x00, 0x99, 0x00])
        t.obj(0, 1, PLX + 40 * 64, 99, by=99)
        t.g.step(2)
        t.g.tap('space', 3)
        t.g.step(20)
        check(t.score() == 10050, 'the score past 10,000 (%d)' % t.score())
        check(t.b('lives') == 4 and t.b('bombs') == 4, 'four ships, four smart bombs (%d, %d)' % (t.b('lives'), t.b('bombs')))
    finally:
        t.close()


def scores_on(dsk):
    """The hall of fame as it is on the disk's PGSCORES.DAT."""
    from cge import disk
    d = open(dsk, 'rb').read()
    for f in disk.files(d):
        if f[0].strip() == 'PGSCORES':
            return f
    return None


def t_hof():
    """game over with a great score: initials, into the hall of fame, onto the
    disk; and the next time the game is run, read back off it"""
    tmp = tempfile.mkdtemp()
    dsk = os.path.join(tmp, 'pg.dsk')
    shutil.copy(os.path.join(HERE, 'build', 'planetguard.dsk'), dsk)
    t = T(dsk=dsk)
    try:
        t.start()
        t.scene()
        t.poke('score', [0x05, 0x00, 0x00])
        t.poke('lives', [1])
        b = bytes([1]) + (PLX + 3 * 64).to_bytes(2, 'big') + bytes([101, 0, 0, 0, 0, 0, 40])
        t.poke('BULS', b)
        ok = t.until(lambda: t.b('gstate') == 6, 600, 10)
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
        if raw[k:k + 4] == b'PGHF':
            sec = raw[k:k + 256]
    check(sec is not None and sec[4:10] == bytes([0x05, 0, 0]) + fonts.code('BAA') and sum(sec) % 256 == 0,
          'the disk\'s PGSCORES.DAT holds it, whole')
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
        t.g.key('right', 1)
        t.g.step(30)
        f0, s0, p0 = t.w('nfield'), t.w('nframe'), t.w('nrend')
        t.g.step(300)
        f1, s1, p1 = t.w('nfield'), t.w('nframe'), t.w('nrend')
        t.g.key('right', 0)
        check(abs((f1 - f0) - 300) <= 6, '300 fields, %d counted (each reading lets a field by)' % (f1 - f0))
        check(abs((s1 - s0) - (f1 - f0) / 2) <= 2, 'a step every second field (%d steps)' % (s1 - s0))
        print('       %.1f pictures a second' % ((p1 - p0) / 5))
        check((p1 - p0) / 5 >= 18, 'at least 18 pictures a second flying about')
    finally:
        t.close()


def t_sticks():
    """a game from a stick's button: the right stick flies it, the left
    stick's button is the smart bomb"""
    t = T()
    try:
        t.g.stick(32, 32)
        t.start(joy=True)
        check(t.b('joymode') == 1, 'the sticks fly it')
        t.scene()
        t.g.send('j 0 63')
        t.g.step(30)
        check(t.sw('plvx') > 100, 'the right stick pushed right: away to the right (%d)' % t.sw('plvx'))
        t.g.send('j 0 32')
        y0 = t.b('ply')
        t.g.send('j 1 0')
        t.g.step(15)
        t.g.send('j 1 32')
        check(t.b('ply') < y0, 'pushed up: up')
        t.g.button(1, 1); t.g.step(4); t.g.button(0, 1)
        t.g.step(6)
        check(t.b('bombs') == 2, 'the left button: a smart bomb')
    finally:
        t.close()


def t_swap():
    """C on the title swaps blue and orange, in the colours and the sprites"""
    t = T()
    try:
        d0 = S['SPR_D0']
        before = bytes(t.g.mem(d0, 16))
        t.g.tap('c', 3)
        t.g.step(10)
        after = bytes(t.g.mem(d0, 16))
        sw = build.swaptab()
        check(t.b('cblu') == 0xAA and t.b('cora') == 0x55, 'blue and orange swapped')
        check(after == bytes(sw[b] for b in before), 'and in the sprites')
        t.g.step(10)
        t.g.shot(os.path.join(HERE, 'build', 'shot_swapped.png'))
    finally:
        t.close()


def t_shoot():
    """an enemy on the screen shoots at the ship"""
    t = T()
    try:
        t.start()
        t.scene()
        t.obj(0, 2, PLX + 60 * 64, 70, by=70, t1=2)
        ok = t.until(lambda: any(b[0] == 1 for b in [t.g.mem(S['BULS'] + i * BU, 1) for i in range(4)]), 30)
        check(ok, 'a shot is fired')
        b = t.g.mem(S['BULS'], BU)
        dx = struct.unpack('>h', bytes(b[5:7]))[0]
        dy = struct.unpack('>h', bytes(b[7:9]))[0]
        check(dx < 0 and dy > 0, 'toward the ship: left and down (%d, %d)' % (dx, dy))
    finally:
        t.close()


def t_mine():
    """a bomber lays mines, and a mine in the ship's way blows it up"""
    t = T()
    try:
        t.start()
        t.scene()
        t.obj(0, 3, 0xC000, 80, by=80, t1=2, dx=32)
        ok = t.until(lambda: t.g.mem(S['BULS'], 1)[0] == 2, 30)
        check(ok, 'the bomber lays a mine')
        m = bytes([2]) + (PLX + 4 * 64).to_bytes(2, 'big') + bytes([101, 0, 0, 0, 0, 0, 100])
        t.poke(S['BULS'] + BU, m)
        ok = t.until(lambda: t.b('gstate') == 3, 20)
        check(ok, 'the ship flies into a mine: in pieces')
    finally:
        t.close()


def t_baiter():
    """a wave gone on too long: a baiter comes for the ship"""
    t = T()
    try:
        t.start()
        t.scene()
        t.obj(31, 1, 0x0000, 60, by=60)        # (two landers far off: no new group)
        t.obj(30, 1, 0x1000, 60, by=60)
        t.pokew('wtime', t.w('wbait') - 2)
        t.poke('nowave', [0])
        ok = t.until(lambda: any(o[0] == 6 for o in t.objs()), 30)
        check(ok, 'a baiter')
        o = next(o for o in t.objs() if o[0] == 6)
        x = struct.unpack('>H', bytes(o[2:4]))[0]
        d = ((x - PLX + 0x8000) & 0xFFFF) - 0x8000
        check(abs(d) < 200 * 64, 'close to the ship (%d pixels)' % (d // 64))
    finally:
        t.close()


def t_clean():
    """nothing left on any of the three screens after explosions and shots
    are over (each page rubs out its own dots: their lists once overlapped)"""
    t = T()
    try:
        t.start()
        t.scene()
        t.poke('planet', [0])
        for i in range(4):
            t.obj(i, 1, PLX + (30 + 20 * i) * 64, 60 + 25 * i, by=60 + 25 * i, t1=2 + i)
        t.g.step(40)
        t.g.tap('space', 3)
        t.g.step(220)
        t.poke('plon', [0])
        t.poke('OBJS', bytes(32 * OB))
        t.poke('BULS', bytes(24 * BU))
        t.g.step(20)
        left = []
        for base in (0x1200, 0x8000, 0xD000):
            m = t.g.mem(base + 32 * 32, 160 * 32)
            left.append(sum(1 for b in m if b))
        check(left == [0, 0, 0], 'the playfield clean on every page (%s bytes left)' % left)
    finally:
        t.close()


def t_cleared():
    """the screen cleared of landers: two seconds later more come in, most of
    them on the screen, over the humanoid there"""
    t = T()
    try:
        t.start()
        t.scene(hums=10)
        t.poke('wlrem', [10])
        t.pokew('wltim', 0x7FFF)
        t.pokew('wtime', 1000)
        for i in range(3):                           # (three far off: not "nearly none")
            t.obj(31 - i, 1, PLX + (400 + 50 * i) * 64, 60, by=60)
        t.poke('nowave', [0])
        ok = t.until(lambda: t.b('wlrem') == 5, 120, 4)
        check(ok, 'a group comes')
        cam = t.w('camx')
        on = 0
        for o in t.objs():
            if o[0] == 7 and ((struct.unpack('>H', bytes(o[2:4]))[0] - cam) & 0xFFFF) < 128 * 64:
                on += 1
        check(on == 3, 'three of them materializing on the screen (%d)' % on)
        ok = t.until(lambda: any(h[0] == 2 for h in t.hums()), 600, 10)
        check(ok, 'and one carries a humanoid off')
    finally:
        t.close()


def t_recall():
    """every lander of the wave already in, the rest far off, the screen
    empty: two seconds later three of them are back, on the screen (one
    carrying a humanoid off is left to it)"""
    t = T()
    try:
        t.start()
        t.scene(hums=10)
        t.poke('wlrem', [0])
        for i in range(4):
            t.obj(i, 1, PLX + (300 + 60 * i) * 64, 60, by=60)
        t.obj(4, 2, PLX + 520 * 64, 60, by=60)
        t.obj(5, 1, 0xA000, 120, st=2, h=1, dy=-0x60)      # carrying humanoid 1 up
        t.hum(0, 2, 0xA000 + 64, 125)
        t.poke('nowave', [0])
        t.g.step(150)
        cam = t.w('camx')
        o = t.objs()
        on = sum(1 for x in o if x[0] in (1, 2, 7) and ((struct.unpack('>H', bytes(x[2:4]))[0] - cam) & 0xFFFF) < 128 * 64)
        check(on == 3, 'three are back on the screen (%d)' % on)
        check(o[5][0] == 1 and o[5][1] == 2, 'the one carrying a humanoid is left to it')
        check(t.b('gstate') == 2, 'and the wave goes on')
    finally:
        t.close()


def t_opening():
    """a wave's start: five landers, three of them on the screen; ten in
    the first wave; the next five eight seconds on"""
    t = T()
    try:
        t.start()
        t.g.step(8)
        cam = t.w('camx')
        o = t.objs()
        n = sum(1 for x in o if x[0] in (1, 7))
        on = sum(1 for x in o if x[0] in (1, 7) and ((struct.unpack('>H', bytes(x[2:4]))[0] - cam) & 0xFFFF) < 128 * 64)
        check(n == 5 and on == 3, 'five at once, three on the screen (%d, %d)' % (n, on))
        check(t.b('wlrem') == 5, 'five still to come (%d)' % t.b('wlrem'))
        w = t.w('wltim')
        check(200 <= w <= 240, 'the next group eight seconds on (%d steps)' % w)
    finally:
        t.close()


def t_junk():
    """started over memory that is not all zero, as on the board: landers
    still come, and keep coming"""
    t = T(junk=True)
    try:
        t.start()
        t.g.step(8)
        n = sum(1 for x in t.objs() if x[0] in (1, 7))
        check(n == 5, 'five landers at once (%d)' % n)
        t.poke('lives', [9])
        ok = t.until(lambda: t.b('wlrem') == 0, 1200, 10)
        check(ok, 'five more after (%d still to come)' % t.b('wlrem'))
    finally:
        t.close()


TESTS = [t_load, t_title, t_fly, t_laser, t_abduct, t_rescue, t_fall, t_planet, t_pod, t_sbomb,
         t_hyper, t_death, t_clean, t_junk, t_opening, t_cleared, t_recall, t_shoot, t_mine, t_baiter, t_wave, t_extra, t_hof, t_pace, t_sticks, t_swap]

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
