#!/usr/bin/env python3
"""test_tankzone.py -- TANK ZONE's rules, run in cocomini off its own disk.

    python3 test_tankzone.py [name ...]

Each test starts the game as the board does (RUN"TANKZONE", the data read
off the disk by the game itself, the models turned at power-up) and then
plays it through the keyboard, the sticks and the fire buttons, putting the
enemy where a test needs it by writing its place into memory.  Needs
basic/tools/cocomini and your own Disk Extended Color BASIC ROMs in
basic/build (ref16k.rom, disk11.rom).
"""
import math
import os
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build
import harness
import models
import sounds

S = harness.syms()
FAILS = []


def check(cond, what):
    print(('  ok   ' if cond else '  FAIL ') + what)
    if not cond:
        FAILS.append(what)


class T:
    """A game, from its title."""
    def __init__(self, extra=(), junk=False):
        self.g = harness.Game(extra=extra)
        if junk:        # memory as a real machine leaves it: not all zero
            self.g.step(2)  # (junk="zero" does the same with zeros, for comparing)
            fill = (lambda n: bytes(n)) if junk == "zero" else \
                (lambda n: bytes((37 * i + 91) & 255 | 1 for i in range(n)))
            self.g.poke(0x0E00, fill(0x1000 - 0x0E00))
            self.g.poke(0x9B00, fill(S['gvend'] - 0x9B00))
            self.g.poke(S['nframe'], [0, 0])     # (all but what says the title is up)
        for _ in range(80):
            self.g.step(30)
            if self.w('nframe') > 3:
                return
        raise RuntimeError('the title never came')

    def w(self, n):
        return struct.unpack('>H', bytes(self.g.mem(S[n], 2)))[0]

    def sw(self, n):
        return struct.unpack('>h', bytes(self.g.mem(S[n], 2)))[0]

    def b(self, n):
        return self.g.mem(S[n], 1)[0]

    def poke(self, n, *vals):
        a = S[n] if isinstance(n, str) else n
        self.g.send('w %x %s' % (a, ' '.join('%x' % (v & 255) for v in vals)))

    def pokew(self, n, v):
        self.poke(n, (v >> 8) & 255, v & 255)

    def score(self):
        return int(bytes(self.g.mem(S['score'], 3)).hex())

    def start(self, joy=False):
        if joy:
            self.g.button(1); self.g.step(24); self.g.button(0)
        else:
            self.g.tap('space', 24)
        self.g.step(10)

    def until(self, cond, frames, step=2):
        for _ in range(0, frames, step):
            self.g.step(step)
            if cond():
                return True
        return False

    def clear(self):
        """the player where nothing is between it and 0x1C00 north: (0, $500),
        facing north"""
        self.pokew('plx', 0)
        self.pokew('plz', 0x0500)
        self.pokew('plh', 0)
        self.g.step(2)

    def enemy(self, kind=1, ahead=0x1800, yaw=0x8000, y=0, rez=0):
        """the enemy put straight ahead of the player (the player faces north)"""
        px, pz = self.w('plx'), self.w('plz')
        self.poke('etype', kind)
        self.pokew('ex', px)
        self.pokew('ez', (pz + ahead) & 0xFFFF)
        self.pokew('eyaw', yaw)
        self.pokew('eturn', yaw)
        self.pokew('ey', y)
        self.pokew('emin', 0x7FFF)
        self.poke('emc', 200)
        self.poke('erez', rez)
        self.g.step(4)

    def close(self):
        self.g.close()


def t_tables():
    """the extended memory after power-up: every model turned to every angle
    exactly as the arithmetic says, every sound unpacked as packed"""
    with tempfile.TemporaryDirectory() as d:
        xm = os.path.join(d, 'x.bin')
        B = os.path.join(HERE, '..', '..', 'basic')
        subprocess.run([os.path.join(B, 'tools', 'cocomini'), '-t', '13', '-S', '-X', '-c',
                        os.path.join(B, 'build', 'disk11.rom'), '-D', os.path.join(HERE, 'build', 'tankzone.dsk'),
                        '-k', 'RUN"TANKZONE"\\r', '-Y', xm, os.path.join(B, 'build', 'ref16k.rom')],
                       check=True, timeout=600)
        x = open(xm, 'rb').read()
    sin9 = build.sin9()
    bad, xa = 0, build.XROT
    for name in models.ORDER:
        v, e = models.MODELS[name]
        am = build.AMASK.get(name, 255)
        for a in range(am + 1):
            q, a0 = divmod(a, 64) if am == 255 else (0, a)
            s, c = sin9[2 * a0], sin9[2 * a0 + 128]
            for i, (vx, vy, vz) in enumerate(v):
                x4, z4 = round(vx / 8), round(vz / 8)
                rx, rz = (x4 * c + z4 * s) >> 4, (z4 * c - x4 * s) >> 4
                rx, rz = [(rx, rz), (rz, -rx), (-rx, -rz), (-rz, rx)][q]
                o = xa + (a * len(v) + i) * 6
                if struct.unpack('>hhh', x[o:o + 6]) != (rx, vy, rz):
                    bad += 1
        xa += (am + 1) * len(v) * 6
    check(bad == 0, 'every model turned to each of its angles (%d points wrong)' % bad)
    a, badsnd = build.XSND, 0
    for name, ch, by, loops in sounds.encoded():
        packed, n = build.pack([v >> 2 for v in by])
        acc, out = packed[0], [packed[0]]
        for bb in packed[1:]:
            for nib in (bb >> 4, bb & 15):
                acc += nib - 16 if nib >= 8 else nib
                out.append(acc)
        if x[a:a + n] != bytes(v * 4 for v in out):
            badsnd += 1
        a += n
    check(badsnd == 0, 'every sound unpacked as it was packed')
    rc = build.recip()
    o = build.XRCP
    check(x[o:o + 8192] == b''.join(struct.pack('>H', v) for v in rc), 'the reciprocals as built')


def t_title():
    """the title takes turns over the battlefield driving itself; space starts
    a keyboard game, the fire button a joystick one"""
    t = T()
    try:
        check(t.b('gstate') == 0, 'the title first')
        z0 = t.w('plz')
        t.g.step(60)
        check(t.w('plz') != z0, 'the tank on the title drives itself')
        a = t.b('atim')
        check(a > 0, 'the title counts its turns')
        t.start()
        check(t.b('gstate') == 1 and t.b('joymode') == 0, 'space: a game on the keyboard')
        check(t.b('lives') == 3 and t.score() == 0, 'three tanks, no score')
    finally:
        t.close()
    t = T()
    try:
        t.start(joy=True)
        check(t.b('gstate') == 1 and t.b('joymode') == 1, 'the fire button: a game on the sticks')
    finally:
        t.close()


def t_treads():
    """the treads as the arcade's: both on goes forward two steps a frame,
    one on and one back turns on the spot 2/512 a frame"""
    t = T()
    try:
        t.start()
        h0, z0, n0 = t.w('plh'), t.w('plz'), t.w('nframe')
        t.g.key('left', 1); t.g.step(30); t.g.key('left', 0); t.g.step(4)
        n = t.w('nframe') - n0
        dh = (h0 - t.w('plh')) & 0xFFFF
        check(t.w('plz') == z0, 'turning on the spot: no way made')
        check(abs(dh - 256 * n) <= 256 * 3, 'left: 256 a frame to the left (%d in %d frames)' % (dh, n))
        t.pokew('plh', 0)
        t.g.step(2)
        z0, n0 = t.w('plz'), t.w('nframe')
        t.g.key('e', 1); t.g.key('i', 1); t.g.step(20); t.g.key('e', 0); t.g.key('i', 0); t.g.step(4)
        n = t.w('nframe') - n0
        dz = (t.w('plz') - z0) & 0xFFFF
        check(abs(dz - 190 * n) <= 190 * 3, 'E and I, both treads on: forward 190 a frame (%d in %d)' % (dz, n))
        h0 = t.w('plh')
        t.g.key('e', 1); t.g.step(20); t.g.key('e', 0); t.g.step(4)
        check(((t.w('plh') - h0) & 0xFFFF) < 0x8000 and t.w('plh') != h0, 'E alone: a turn to the right')
    finally:
        t.close()


def t_shoot():
    """a shell into a tank ahead: 1000 points, and the pieces fly"""
    t = T()
    try:
        t.start()
        t.clear()
        t.enemy(1, 0x1800)
        t.g.tap('space', 4)
        hit = t.until(lambda: t.b('etype') == 0, 80)
        check(hit and t.score() == 1000, 'the tank hit: 1000 (score %d)' % t.score())
        lives = sum(1 for k in range(6) if t.g.mem(S['CHUNK'] + 19 * k, 1)[0])
        check(lives == 6, 'six pieces flying')
        check(t.b('espt') > 0, 'the next enemy on its way')
    finally:
        t.close()


def t_killed():
    """a tank facing the player fires: the windscreen breaks, a tank is lost,
    and after three seconds the player is back somewhere else"""
    t = T()
    try:
        t.start()
        t.clear()
        t.enemy(1, 0x1800, rez=100)
        died = t.until(lambda: t.b('gstate') == 2, 200)
        check(died, 'the enemy shot the player')
        check(t.b('crack') == 1 and t.b('lives') == 2, 'the windscreen broken, a tank lost')
        back = t.until(lambda: t.b('gstate') == 1, 200)
        check(back and t.b('crack') == 0, 'back in play after')
    finally:
        t.close()


def t_blocked():
    """into an obstacle: MOTION BLOCKED BY OBJECT, the tank stops, the knock
    sounds once"""
    t = T()
    try:
        t.start()
        t.pokew('plh', 0); t.pokew('plx', 0); t.pokew('plz', 0x1F00)   # the pyramid at $2800
        t.g.step(2)
        t.g.key('up', 1)
        t.until(lambda: t.b('btime') > 0, 200)
        z = t.w('plz')
        t.g.step(40)
        check(t.w('plz') == z and t.b('btime') > 0, 'stopped short of it, and blocked')
        check(t.b('msgs') & 2, 'MOTION BLOCKED BY OBJECT on')
        t.g.key('up', 0)
        check(0x2800 - z >= 0x300, 'no nearer than the arcade allows ($%X off)' % (0x2800 - z))
    finally:
        t.close()


def t_missile():
    """a missile out of the sky: it comes down, hops over what is in its way,
    and is worth 2000 shot down low"""
    t = T()
    try:
        t.start()
        t.clear()
        t.enemy(3, 0x4000, yaw=0x8000, y=0x1800)
        t.poke('nmiss', 1)
        low = t.until(lambda: t.sw('ey') < 400, 120)
        check(low, 'down out of the sky')
        t.g.tap('space', 4)
        t.until(lambda: t.b('etype') == 0 or t.b('gstate') != 1, 120)
        check(t.score() == 2000 or t.b('gstate') == 2, 'shot down (2000) or it got through (score %d)' % t.score())
    finally:
        t.close()


def t_saucer():
    """the saucer: worth 5000, gone in a flicker"""
    t = T()
    try:
        t.start()
        t.clear()
        px, pz = t.w('plx'), t.w('plz')
        t.poke('sstate', 1)
        t.pokew('sx', px); t.pokew('sz', (pz + 0x1400) & 0xFFFF)
        t.poke('schg', 120); t.poke('shead', 0)
        t.g.step(2)
        t.g.tap('space', 4)
        t.until(lambda: t.b('sstate') != 1, 80)
        check(t.score() == 5000 and t.b('sstate') == 2, 'the saucer hit: 5000 (score %d)' % t.score())
    finally:
        t.close()


def t_bonus():
    """a bonus tank at 15,000"""
    t = T()
    try:
        t.start()
        t.clear()
        t.poke('score', 0x01, 0x40, 0x00)
        t.enemy(1, 0x1800)
        t.g.tap('space', 4)
        t.until(lambda: t.b('etype') == 0, 80)
        check(t.score() == 15000 and t.b('lives') == 4, 'at 15,000: four tanks (lives %d)' % t.b('lives'))
    finally:
        t.close()


def t_initials():
    """game over with one of the ten best: GREAT SCORE, three letters set
    with the right tread and fire, into the table"""
    t = T()
    try:
        t.start()
        t.clear()
        t.poke('score', 0x02, 0x24, 0x00)
        t.poke('lives', 1)
        t.enemy(1, 0x1800, rez=100)
        check(t.until(lambda: t.b('gstate') == 4, 500), 'GREAT SCORE: the initials asked for')
        t.g.step(6)
        for n in (19, 25):          # T, then Z
            for _ in range(n):
                t.g.tap('up', 3); t.g.step(5)
            t.g.step(6)
            t.g.tap('space', 4); t.g.step(8)
        t.g.tap('down', 3); t.g.step(6)   # A down to a space
        t.g.tap('space', 4)
        t.until(lambda: t.b('gstate') == 0, 60)
        tab = bytes(t.g.mem(S['HSTAB'], 60))
        row = tab[12:18]
        check(row == bytes([0x02, 0x24, 0x00, 20, 26, 0]), 'third in the table as "TZ " (%s)' % row.hex())
    finally:
        t.close()


def t_pace():
    """no field sync missed, and pictures at a fair rate driving about"""
    t = T()
    try:
        t.start()
        f0, r0, n0 = t.w('nfield'), t.w('nrend'), t.g.n
        t.g.key('up', 1)
        for i in range(10):
            t.g.key('left', i % 2)
            t.g.step(30)
        t.g.key('up', 0); t.g.key('left', 0)
        f, r, n = t.w('nfield') - f0, t.w('nrend') - r0, t.g.n - n0
        check(f >= n - 6, 'every field sync counted (%d of %d)' % (f, n))
        check(r * 60 / n >= 6, 'at least six pictures a second (%.1f)' % (r * 60 / n))
    finally:
        t.close()


def t_sticks():
    """in joystick play the two sticks' up and down are the treads"""
    t = T()
    try:
        t.start(joy=True)
        t.clear()
        z0, h0 = t.w('plz'), t.w('plh')
        t.g.send('j 1 0'); t.g.send('j 3 0')       # both pushed up
        t.g.step(20)
        dz = (t.w('plz') - z0) & 0xFFFF
        check(dz > 500 and dz < 0x8000, 'both sticks up: forward (%d)' % dz)
        t.g.send('j 1 63'); t.g.send('j 3 0')      # right back, left on
        h0 = t.w('plh'); t.g.step(20)
        check(((t.w('plh') - h0) & 0xFFFF) not in (0,) and ((t.w('plh') - h0) & 0xFFFF) < 0x8000,
              'left on, right back: round to the right')
        t.g.send('j 1 32'); t.g.send('j 3 32')
    finally:
        t.close()


def t_drawn():
    """an enemy tank (22 points: past the eight at which the sound is seen to
    while its points are read) is drawn, and its model left as it was"""
    t = T()
    try:
        t.start()
        t.clear()
        md0 = bytes(t.g.mem(S['MD_tank'], 11 + 2 * 28))
        t.enemy(1, 0x0C00, yaw=0x4000)
        t.poke('emc', 250)
        t.g.step(20)
        base = [0x1200, 0x8000, 0xD000][t.b('pshow')]
        page = bytes(t.g.mem(base + 48 * 32, 144 * 32))
        lit = sum(bin(v).count('1') for k, v in enumerate(page) if 8 <= (k % 32) <= 23)
        check(lit > 150, 'a tank ahead: drawn (%d points lit in the middle of the view)' % lit)
        check(bytes(t.g.mem(S['MD_tank'], 11 + 2 * 28)) == md0, 'its model untouched')
    finally:
        t.close()


def t_hunt():
    """a tank that comes of itself comes at the player"""
    t = T()
    try:
        t.start()
        t.clear()
        ok = t.until(lambda: t.b('etype') != 0, 400, 10)
        check(ok, 'an enemy comes')
        def dist():
            m = t.g.mem(S['ex'], 4)
            dx = (((m[0] << 8) | m[1]) - t.w('plx') + 0x8000) % 65536 - 0x8000
            dz = (((m[2] << 8) | m[3]) - t.w('plz') + 0x8000) % 65536 - 0x8000
            return math.hypot(dx, dz)
        d0 = dist()
        t.g.step(150)
        d1 = dist()
        check(t.b('gstate') == 2 or d1 < d0 - 1500, 'it closes in (%.0f to %.0f), or has the player' % (d0, d1))
    finally:
        t.close()


def t_junk():
    """started over memory that is not all zero, as on the board: the game
    plays exactly as it does on a cleared machine, every variable the same
    on the title and after a while of play"""
    def run(junk):
        t = T(junk=junk)
        try:
            t.g.step(40)
            title = bytes(t.g.mem(0x0E00, S['dpend'] - 0x0E00)) + bytes(t.g.mem(0x9B00, S['gvend'] - 0x9B00))
            t.start()
            t.g.key('up', 1)
            t.g.step(300)
            t.g.key('up', 0)
            t.g.step(100)
            play = bytes(t.g.mem(0x0E00, S['dpend'] - 0x0E00)) + bytes(t.g.mem(0x9B00, S['gvend'] - 0x9B00))
            return title, play, t.b('gstate'), t.b('etype')
        finally:
            t.close()
    clean, junk = run("zero"), run(True)
    for k, when in ((0, 'on the title'), (1, 'after 400 frames of a game')):
        n = sum(1 for x, y in zip(clean[k], junk[k]) if x != y)
        check(n == 0, 'the same as on a cleared machine %s (%d bytes differ)' % (when, n))
    check(junk[2] == 1 and junk[3] != 0, 'and it is a game, with an enemy out there')


TESTS = [t_junk, t_tables, t_drawn, t_hunt, t_title, t_treads, t_shoot, t_killed, t_blocked, t_missile, t_saucer,
         t_bonus, t_initials, t_pace, t_sticks]

if __name__ == '__main__':
    want = sys.argv[1:]
    for f in TESTS:
        if want and f.__name__ not in want and f.__name__[2:] not in want:
            continue
        print(f.__name__ + ': ' + f.__doc__.split('\n')[0])
        try:
            f()
        except Exception as e:
            check(False, '%s: %r' % (f.__name__, e))
    print('\n' + ('ALL PASSED' if not FAILS else '%d FAILED' % len(FAILS)))
    sys.exit(1 if FAILS else 0)
