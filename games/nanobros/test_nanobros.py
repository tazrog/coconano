#!/usr/bin/env python3
"""test_nanobros.py -- NANO BROS.'s rules, checked in cocomini.

Each test starts the game off its disk, sets up a moment by writing memory
(the hero under a block, an enemy beside him, ...), runs it, and reads back
what happened.  Every run is bounded.

    python3 test_nanobros.py [name ...]
"""
import os
import sys

import harness as H

S = H.syms()
HERE = os.path.dirname(os.path.abspath(__file__))
PASS, FAIL = [], []
K = {'walk': 1, 'koopa': 2, 'shell': 3, 'mush': 4, 'coin': 5, 'piece': 6, 'bump': 7, 'flat': 8, 'flip': 9}


def check(name, ok, detail=''):
    (PASS if ok else FAIL).append(name)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else '  -- ' + str(detail)))


class T:
    def __init__(self):
        self.g = H.Game()

    def v(self, name, n=1):
        return int.from_bytes(self.g.mem(S[name], n), 'big')

    def sv(self, name, n=2):
        x = self.v(name, n)
        return x - (1 << (8 * n)) if x >> (8 * n - 1) else x

    def poke(self, addr, *vals):
        self.g.send('w %x %s' % (addr, ' '.join('%x' % (v & 255) for v in vals)))

    def start(self, title=False):
        """off the disk to the title, and (unless title) past it into play"""
        for _ in range(80):
            self.g.step(30)
            if self.v('nfield', 2):
                self.g.step(10)
                if title:
                    return
                self.hold('space', 3)
                self.g.step(4)
                if self.v('gstate') == 0:
                    return
        raise RuntimeError('the game never started')

    def noenemies(self):
        """the level's own enemies gone, so a test has only its own"""
        self.poke(S['ENLIST'], 0xFF)
        self.poke(S['enext'], S['ENLIST'] >> 8, S['ENLIST'] & 255)
        for i in range(10):
            self.poke(S['ACTS'] + 16 * i, 0)

    def kind(self, i):
        return self.g.mem(S['ACTS'] + 16 * i, 1)[0]

    def place(self, px, feet):
        """the hero standing with his left at pixel px, feet on line feet"""
        x, y = px << 12, feet << 12
        self.poke(S['hx'], x >> 16, x >> 8, x)
        self.poke(S['hy'], y >> 16, y >> 8, y)
        self.poke(S['hspd'], 0, 0)
        self.poke(S['hvy'], 0, 0)

    def acts(self):
        m = self.g.mem(S['ACTS'], 160)
        out = []
        for i in range(10):
            a = m[16 * i:16 * i + 16]
            if a[0]:
                out.append((a[0], int.from_bytes(a[1:3], 'big'), int.from_bytes(a[4:6], 'big', signed=True)))
        return out

    def actor(self, i, kind, x, feet, vx=-0x80):
        a = S['ACTS'] + 16 * i
        self.poke(a, kind, x >> 8, x, 0, feet >> 8, feet, 0, vx >> 8, vx, 0, 0, 0, 0, 0, 0, 0)

    def goto(self, lev):
        """level lev off the disk, as if the one before had just been done:
        the time tallied, then nextlev"""
        self.poke(S['lev'], lev - 1)
        self.poke(S['htime'], 0, 0)
        self.poke(S['gtim'], 0, 0)
        self.poke(S['gstate'], 4)               # GS_TALLY
        for _ in range(400):
            self.g.step(5)
            if (self.v('lev') == lev and self.v('loaded') == lev and self.v('gstate') == 0
                    and self.v('nfield', 2)):
                return
        raise RuntimeError('level %d never came' % lev)

    def hold(self, key, frames):
        self.g.key(key, 1)
        self.g.step(frames)
        self.g.key(key, 0)

    def cell(self, c, r):
        return self.g.mem(S['MAP'] + c * 16 + r, 1)[0]

    def close(self):
        self.g.close()


def t_qblock():
    """a question block hit from below: a coin, 200 points, the block used"""
    t = T(); t.start()
    before = t.cell(15, 5)
    t.place(15 * 16, 144)              # under the first ? block (column 15, row 5)
    t.g.step(2)
    t.hold('space', 20)
    t.g.step(30)
    score, coins = t.g.mem(S['score'], 3).hex(), t.v('coins')
    after = t.cell(15, 5)
    check('a ? block gives a coin and 200 points, and is used (score %s, coins %d, block %d -> %d)'
          % (score, coins, before, after), score == '000200' and coins == 1 and after == 1,
          (score, coins, before, after))
    t.close()


def t_stomp():
    """landing on the walker flattens it: 100 points, and he bounces"""
    t = T(); t.start()
    t.place(60, 100)                    # falling from above it
    t.actor(0, K['walk'], 60, 144, 0)
    t.g.step(16)
    a = t.acts()
    score = t.g.mem(S['score'], 3).hex()
    flat = any(k == K['flat'] for k, x, y in a)
    check('a stomped walker goes flat, 100 points (%s, %s), he lives' % (a, score),
          flat and score == '000100' and t.v('hdead') == 0, (a, score, t.v('hvy', 2)))
    t.close()


def t_bricks():
    """small, a brick bounces and stays; big, it breaks into four pieces, 50 points"""
    t = T(); t.start()
    t.place(19 * 16, 144)               # under the brick at column 19, row 5
    t.g.step(2)
    t.hold('space', 20)
    t.g.step(30)
    small = t.cell(19, 5)
    t.poke(S['hbig'], 1); t.poke(S['hh'], 32)
    t.place(19 * 16, 144)
    t.g.step(2)
    t.hold('space', 12)
    t.g.step(3)
    pieces = sum(1 for k, x, y in t.acts() if k == K['piece'])
    t.g.step(30)
    big = t.cell(19, 5)
    score = t.g.mem(S['score'], 3).hex()
    check('small bumps a brick (still %d); big breaks it (now %d, %d pieces, %s)' % (small, big, pieces, score),
          small != 0 and big == 0 and pieces == 4 and score == '000050', (small, big, pieces, score))
    t.close()


def t_mushroom():
    """the M block's mushroom comes up, goes right, and makes him big"""
    t = T(); t.start(); t.noenemies()
    t.place(22 * 16, 144)               # under the M at column 22
    t.g.step(2)
    t.hold('space', 20)
    t.g.step(10)
    mush = [a for a in t.acts() if a[0] == K['mush']]
    t.g.step(40)
    t.place(22 * 16 + 40, 144)          # in its way
    for _ in range(40):
        t.g.step(2)
        if t.v('hbig'):
            break
    check('a mushroom comes out (%s) and makes him big (%d, %s)' % (mush, t.v('hbig'), t.g.mem(S['score'], 3).hex()),
          mush and t.v('hbig') == 1 and t.v('hh') == 32, (mush, t.acts()))
    t.close()


def t_hurt():
    """touched big: small and safe a moment; touched small: lost"""
    t = T(); t.start()
    t.poke(S['hbig'], 1); t.poke(S['hh'], 32)
    t.place(60, 144)
    t.actor(0, K['walk'], 74, 144, -0x80)
    t.g.step(10)
    small, inv = t.v('hbig'), t.v('hinv')
    t.g.step(130)                       # safe time over
    t.actor(1, K['walk'], t.v('hpx', 2) + 12, 144, -0x80)
    t.g.step(10)
    check('big touched goes small (big %d, safe %d); small touched is lost (dead %d)'
          % (small, inv, t.v('hdead')), small == 0 and inv > 0 and t.v('hdead') == 1, (small, inv))
    t.close()


def t_pit():
    """into a pit: lost, then the level again with a life fewer"""
    t = T(); t.start()
    lives = t.v('lives')
    t.place(66 * 16 + 8, 100)           # over the pit at columns 66-67
    t.poke(S['camx'], (66 * 16 - 100) >> 8, (66 * 16 - 100) & 255)
    t.g.step(60)
    died = t.v('hdead')
    for _ in range(60):
        t.g.step(30)
        if t.v('lives') < lives and t.v('nfield', 2) and t.v('hdead') == 0:
            break
    check('a pit loses him (%d), and he starts again with %d lives (was %d)' % (died, t.v('lives'), lives),
          died == 1 and t.v('lives') == lives - 1 and t.v('hpx', 2) == 32, (died, t.v('hpx', 2)))
    t.close()


def t_shell():
    """the shelled one stomped is a shell; touched, it is kicked; it knocks out a walker"""
    t = T(); t.start(); t.noenemies()
    t.place(60, 100)
    t.actor(0, K['koopa'], 60, 144, 0)
    t.actor(1, K['walk'], 200, 144, 0)
    t.g.step(16)
    k1 = t.kind(0)
    t.place(30, 144)                    # walk into it from the left
    t.g.key('right', 1)
    for _ in range(30):
        t.g.step(2)
        vx = int.from_bytes(t.g.mem(S['ACTS'] + 7, 2), 'big', signed=True)
        if vx:
            break
    t.g.key('right', 0)
    for _ in range(40):
        t.g.step(2)
        k2 = t.kind(1)
        if k2 != K['walk']:
            break
    check('stomped: a shell (%d); kicked right at %d/256 a frame, it knocks out the walker (kind %d)'
          % (k1, vx, k2), k1 == K['shell'] and vx == 0x300 and k2 in (K['flip'], 0), (k1, vx, k2))
    t.close()


def t_flag():
    """the flagpole: down it, into the castle, the time into the score, and
    level 2 read off the disk only then, over level 1"""
    t = T(); t.start(); t.noenemies()
    t.poke(S['camx'], 2560 >> 8, 2560 & 255)
    t.place(2712, 90)
    states = set()
    for _ in range(400):
        t.g.step(5)
        states.add(t.v('gstate'))
        if t.v('lev') == 2:
            break
    lev2_at = t.g.n
    for _ in range(80):                 # level 2 built and under way
        t.g.step(10)
        if t.v('nfield', 2) and t.v('lmode') == 0xF8 and t.v('gstate') == 0:
            break
    t.g.step(30)
    t.g.shot(os.path.join(HERE, 'build', 't_level2.png'))
    score = t.g.mem(S['score'], 3).hex()
    check('the flag, the castle, the tally (states %s, score %s), then level 2 off the disk (mode %02X, file %d)'
          % (sorted(states), score, t.v('lmode'), t.v('loaded')),
          {2, 3, 4} <= states and t.v('lev') == 2 and t.v('loaded') == 2 and t.v('lmode') == 0xF8
          and t.v('lmain') == 160 and t.v('lw') == 176 and int(score) > 5000,
          (states, score, t.v('lmode'), t.v('lmain'), t.v('lw')))
    t.close()


def t_prep():
    """the sprites shifted and the music made from its notes by the 6809, byte
    for byte what build.py and music.py make of them"""
    import build, music
    yfile = os.path.join(HERE, 'build', 'xmem_dump.bin')
    if os.path.exists(yfile):
        os.remove(yfile)
    t = T.__new__(T)
    t.g = H.Game(extra=['-Y', yfile])
    t.start()
    t.close()
    xm = open(yfile, 'rb').read()
    _, sblob = build.sprite_data(1)
    sp_ok = xm[build.XSPR:build.XSPR + len(sblob)] == sblob
    pats, tune = music.patterns(1)
    at, mus_ok, n = music.XTHEME[music.THEME[1]], True, 0
    for i, (l, h, b, step) in enumerate(pats):
        if i == len(pats) - 2:
            at = music.XJING            # the jingles, in their own place
        smp = bytes(music.render([music.voice(l, step), music.voice(h, step), music.voice(b, step)], step))
        mus_ok &= xm[at:at + len(smp)] == smp
        at += len(smp)
        n += len(smp)
    check('the sprites (%d bytes) and the music (%d samples) as built' % (len(sblob), n),
          sp_ok and mus_ok, (sp_ok, mus_ok))
    os.remove(yfile)


def t_title():
    """the title waits over the first screen; the button starts the game"""
    t = T(); t.start(title=True)
    t.g.step(60)
    waiting = t.v('gstate')
    t.g.shot(os.path.join(HERE, 'build', 't_title.png'))
    t.hold('space', 3)
    t.g.step(10)
    check('the title waits (state %d) and the space bar starts play (state %d)' % (waiting, t.v('gstate')),
          waiting == 6 and t.v('gstate') == 0, (waiting, t.v('gstate')))
    t.close()


def t_exit():
    """level 2's exit pipe ends it: then 1-3 off the disk"""
    t = T(); t.start(); t.noenemies()
    t.goto(2)
    t.noenemies()
    cam = 160 * 16 - 256
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.place(150 * 16 - 20, 144)         # before the pipe's mouth at column 150
    t.g.key('right', 1)
    states = set()
    for _ in range(100):
        t.g.step(4)
        st = t.v('gstate')              # (read once: it can change between reads)
        states.add(st)
        if st == 5:
            break
    t.g.key('right', 0)
    for _ in range(600):
        t.g.step(5)
        if t.v('lev') == 3 and t.v('loaded') == 3 and t.v('gstate') == 0 and t.v('nfield', 2):
            break
    check('into the exit pipe (states %s), then 1-3 off the disk (level %d, file %d, mode %02X)'
          % (sorted(states), t.v('lev'), t.v('loaded'), t.v('lmode')),
          5 in states and t.v('lev') == 3 and t.v('loaded') == 3 and t.v('lmode') == 0xE0, (states,))
    t.close()



def t_flag3():
    """1-3's flagpole: the castle, the tally, then 1-4 off the disk"""
    t = T(); t.start()
    t.goto(3)
    t.noenemies()
    cam = 160 * 16 - 200
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.place(163 * 16 - 8, 90)
    states = set()
    for _ in range(500):
        t.g.step(5)
        states.add(t.v('gstate'))
        if t.v('lev') == 4 and t.v('loaded') == 4 and t.v('gstate') == 0 and t.v('nfield', 2):
            break
    check('1-3: the flag, the castle, the tally (states %s), then 1-4 off the disk (level %d, mode %02X)'
          % (sorted(states), t.v('lev'), t.v('lmode')),
          {2, 3, 4} <= states and t.v('lev') == 4 and t.v('lmode') == 0xF8, (states,))
    t.close()


def t_lift():
    """1-3: dropped on to a lift, he stands on it and goes where it goes"""
    t = T(); t.start()
    t.goto(3)
    t.noenemies()
    t.actor(0, 11, 47 * 16, 5 * 16, vx=0)       # a sideways lift, its top at line 72
    cam = 40 * 16
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.place(47 * 16 + 16, 60)                   # over it, falling
    t.g.step(12)
    on = (t.v('hgnd'), t.v('hlift', 2) == S['ACTS'], t.v('hfeet', 2))
    gaps, lx = [], []
    for _ in range(12):
        t.g.step(2)
        lx.append(t.acts()[0][1])
        gaps.append(t.v('hpx', 2) - lx[-1])      # (read a frame later: a frame's step)
    still = (t.v('hgnd'), t.v('hlift', 2) == S['ACTS'])
    check('on the lift (standing %d, on it %s, feet at %d); it went %d..%d, he kept %d..%d px from it, still on it %s'
          % (on[0], on[1], on[2], min(lx), max(lx), min(gaps), max(gaps), still),
          on[0] == 1 and on[1] and on[2] == 72 and max(lx) - min(lx) >= 20
          and max(gaps) - min(gaps) <= 8 and still == (1, True), (on, lx, gaps, still))
    t.close()


def t_fbar():
    """1-4: a firebar's fireballs hurt him"""
    t = T(); t.start()
    t.goto(4)
    t.noenemies()
    t.poke(S['hbig'], 1)
    t.actor(0, 12, 23 * 16, 4 * 16, vx=0)       # a firebar round the block at (23, 4)
    cam = 14 * 16
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.place(23 * 16 - 8, 128)                   # under it, in reach of its balls
    hurt = False
    for _ in range(120):
        t.g.step(2)
        if t.v('hbig') == 0:
            hurt = True
            break
    check('a firebar turning over him: it hurts (big %d)' % t.v('hbig'), hurt)
    t.close()



def t_king():
    """1-4: the Lava King breathes fire now and then, and touching him hurts"""
    t = T(); t.start()
    t.goto(4)
    t.noenemies()
    t.poke(S['hinv'], 250)
    cam = 126 * 16
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.actor(0, 13, 137 * 16, 128, vx=0)
    t.place(127 * 16, 128)
    flames = False
    for _ in range(150):                        # a flame within 256 frames
        t.g.step(2)
        if any(k == 14 for k, x, y in t.acts()):
            flames = True
            break
    t.poke(S['hinv'], 0)
    t.poke(S['hbig'], 1)
    kx = t.acts()[0][1]
    t.place(kx + 8, 128)                        # into him
    t.g.step(4)
    check('the Lava King: his flames come (%s), and touching him hurts (big %d)' % (flames, t.v('hbig')),
          flames and t.v('hbig') == 0)
    t.close()


def t_axe():
    """1-4: the axe: the bridge goes, the Lava King falls with it, the
    fanfare, the world's end, and the title again"""
    t = T(); t.start()
    t.goto(4)
    t.noenemies()
    t.poke(S['hinv'], 250)
    cam = 130 * 16
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.actor(0, 13, 137 * 16, 128, vx=0)         # the King on his bridge
    t.place(142 * 16 - 20, 128)                 # on the floor before the axe
    t.g.key('right', 1)
    states = set()
    for _ in range(80):
        t.g.step(2)
        states.add(t.v('gstate'))
        if 10 in states:
            break
    t.g.key('right', 0)
    for _ in range(200):
        t.g.step(3)
        if t.cell(128, 8) == 0:
            break
    gone = all(t.cell(c, 8) == 0 for c in range(128, 142))
    t.g.step(60)
    king = t.kind(0)
    for _ in range(600):
        t.g.step(5)
        if t.v('lev') == 1 and t.v('loaded') == 1 and t.v('gstate') == 6:
            break
    check('the axe (states %s): the bridge gone %s, the King gone (%d), then 1-1 and the title (%d, %d)'
          % (sorted(states), gone, king, t.v('lev'), t.v('gstate')),
          10 in states and gone and king == 0 and t.v('lev') == 1 and t.v('gstate') == 6,
          (states, gone, king))
    t.close()


def t_stop():
    """let go, he stops nearly where he is: under a third of a block from a
    walk, under a block from a run"""
    t = T(); t.start(); t.noenemies()
    out = []
    for steps in (15, 70):                  # a walk; past RUNDLY, a run
        t.place(40, 144); t.g.step(10)
        t.g.key('right', 1); t.g.step(steps)
        x0, v0 = t.v('hpx', 2), t.v('hspd', 2)
        t.g.key('right', 0)
        for _ in range(60):
            t.g.step(1)
            if t.v('hspd', 2) == 0:
                break
        out.append((v0, t.v('hpx', 2) - x0))
    (vw, dw), (vr, dr) = out
    check('let go: %d px from a walk (%.2f px a frame), %d px from a run (%.2f)'
          % (dw, vw / 4096, dr, vr / 4096),
          dw <= 8 and dr <= 18 and vr > vw and t.v('hspd', 2) == 0, out)
    t.close()


def t_duck():
    """big, Down crouches him: no taller than small, the crouch picture, and
    he does not walk; let go, he stands"""
    t = T(); t.start(); t.noenemies()
    t.poke(S['hbig'], 1)
    t.place(60, 144); t.g.step(10)
    t.g.key('right', 1); t.g.key('down', 1); t.g.step(10)
    x0 = t.v('hpx', 2); t.g.step(10)
    d = (t.v('hduck'), t.v('hh'), t.v('hpic'), t.v('hpx', 2) - x0)
    t.g.key('right', 0); t.g.key('down', 0); t.g.step(6)
    up = (t.v('hduck'), t.v('hh'))
    check('crouched (duck, height, picture, moved) %s; up again %s' % (d, up),
          d[:3] == (1, 16, 6) and d[3] <= 1 and up == (0, 32), (d, up))
    t.close()


def warp_trip(t, lev):
    """down the level's pipe, the room, out of its side pipe, up the other"""
    main, ic, ir, oc, orow = t.g.mem(S['lmain'], 5)
    cam = ic * 16 - 100
    t.poke(S['camx'], cam >> 8, cam & 255)
    t.place(ic * 16 + 6, ir * 16)
    t.g.step(16)
    t.g.key('down', 1); t.g.step(4); t.g.key('down', 0)
    down = t.v('gstate')
    for _ in range(40):
        t.g.step(2)
        if t.v('inroom'):
            break
    room = (t.v('inroom'), t.v('camx', 2) == main * 16, t.v('enext', 2))
    t.g.step(20)
    t.place((main + 12) * 16 - 20, 144)
    t.g.key('right', 1)
    seen = set()
    for _ in range(80):
        t.g.step(3)
        seen.add(t.v('gstate'))
        if 9 in seen:
            break
    t.g.key('right', 0)
    for _ in range(60):
        t.g.step(2)
        if t.v('gstate') == 0:
            break
    back = (t.v('inroom'), t.v('hpx', 2) == oc * 16 + 8, t.v('hfeet', 2) == orow * 16, t.v('hgnd'))
    check('level %d: down the pipe at %d (state %d), in the room %s, out by its side pipe %s, '
          'up out of the pipe at %d %s' % (lev, ic, down, room[:2], sorted(seen), oc, back),
          down == 7 and room[:2] == (1, True) and 8 in seen and 9 in seen and back == (0, True, True, 1),
          (down, room, seen, back))


def t_warp():
    """level 1's bonus room and back"""
    t = T(); t.start(); t.noenemies()
    warp_trip(t, 1)
    t.close()


def t_warp2():
    """level 2's bonus room and back (level 2 reached by the flagpole)"""
    t = T(); t.start(); t.noenemies()
    t.poke(S['camx'], 2560 >> 8, 2560 & 255)
    t.place(2712, 90)
    for _ in range(600):
        t.g.step(5)
        if t.v('lev') == 2 and t.v('lmode') == 0xF8 and t.v('gstate') == 0 and t.v('nfield', 2):
            break
    t.noenemies()
    warp_trip(t, 2)
    t.close()

TESTS = {k[2:]: v for k, v in sorted(globals().items()) if k.startswith('t_')}

if __name__ == '__main__':
    for n in (sys.argv[1:] or TESTS):
        try:
            TESTS[n]()
        except Exception as e:
            check(n, False, 'raised %r' % e)
    print('%d passed, %d failed' % (len(PASS), len(FAIL)))
    sys.exit(1 if FAIL else 0)
