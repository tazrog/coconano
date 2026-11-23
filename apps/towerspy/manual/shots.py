#!/usr/bin/env python3
"""shots.py -- the pictures in the TOWER SPY manual, taken from the game itself
running in cocomini3 (harness.py), under SUPER COCO NANO BASIC.

    python3 build.py && python3 manual/shots.py

Writes manual/img/*.png: the screen and a thin border round it, each dot
2 x 2.  Each picture is the screen exactly as the game draws it at that
moment; to set a scene up quickly it moves the spy about by writing his
position into memory, as the test scripts do.
"""
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import harness as H                                         # noqa: E402
from harness import S, SPACE, RIGHT, DOWN, UP, KEY_Z         # noqa: E402

IMG = os.path.join(HERE, 'img')
BORDER, SCALE = 6, 2


def png(g, name):
    px = g.last
    x0, y0 = 32 - BORDER, 24 - BORDER
    w, ht = 256 + 2 * BORDER, 192 + 2 * BORDER
    rows = []
    for y in range(y0, y0 + ht):
        r = px[(y * H.FW + x0) * 3:(y * H.FW + x0 + w) * 3]
        r = b''.join(r[x * 3:x * 3 + 3] * SCALE for x in range(w))
        rows += [r] * SCALE
    raw = b''.join(b'\0' + r for r in rows)

    def ch(t, x):
        return struct.pack('>I', len(x)) + t + x + struct.pack('>I', zlib.crc32(t + x) & 0xffffffff)
    with open(os.path.join(IMG, name + '.png'), 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w * SCALE, ht * SCALE, 8, 2, 0, 0, 0))
                + ch(b'IDAT', zlib.compress(raw, 9)) + ch(b'IEND', b''))
    print('  ' + name)


class Play:
    def __init__(self):
        self.g = H.Game()
        if not self.g.wait_title():
            raise SystemExit('the title never came up')

    def m(self, n):
        return self.g.mem(S[n], 1)[0]

    def poke(self, name, *vals):
        self.g.send('w %x %s' % (S[name], ' '.join('%x' % v for v in vals)))

    def poke16(self, name, v):
        self.poke(name, v >> 8, v & 255)

    def start(self):
        """from the title into the first building, past GET READY"""
        g = self.g
        g.press(SPACE)
        for _ in range(80):
            g.step(10)
            if self.m('pls') == 0:
                return
        raise SystemExit('the game never started')

    def put(self, storey, x, face=0):
        """the spy on a storey's floor at x (no agents about for a while)"""
        self.poke16('plf', storey * 32 + 27)
        self.poke('plx', x)
        self.poke('pld', face)
        self.poke('plinv', 0)
        self.poke16('camy', max(0, storey * 32 + 27 - 110))   # (no long scroll to him)


def main():
    os.makedirs(IMG, exist_ok=True)
    p = Play()
    g = p.g
    g.step(120)
    png(g, 'title')

    # the first building: GET READY on the roof, then the roof
    g.press(SPACE)
    for _ in range(200):
        g.step(4)
        # PS_INTRO, its time running: the building drawn and faded in
        if p.m('pls') == 4 and p.m('plt') < 110:
            break
    png(g, 'ready')
    for _ in range(80):
        g.step(10)
        if p.m('pls') == 0:
            break
    p.poke('spawnt', 255)
    g.hold(RIGHT, 12)
    g.step(6)
    png(g, 'roof')

    # into the lift beside the roof and down in it
    g.hold(RIGHT, 16)
    g.step(4)
    p.poke('spawnt', 255)
    g.hold(DOWN, 90)
    png(g, 'lift')
    g.step(10)

    # a red door: in front of it, UP, the spy goes in
    p.put(4, 120)
    p.poke('spawnt', 255)
    g.step(30)
    png(g, 'reddoor')
    g.press(UP)
    g.step(8)
    png(g, 'indoor')
    g.step(110)

    # a lamp: jump, shoot it at the top, it comes down and the lights go
    p.put(3, 120)
    p.poke('plinv', 250)
    p.poke('spawnt', 255)
    g.step(20)
    g.down(KEY_Z); g.step(4); g.up(KEY_Z); g.step(6)
    g.press(SPACE, 2)
    for _ in range(12):
        g.step(2)
        if p.m('fll'):
            break
    g.step(4)
    png(g, 'lamp')
    g.step(70)

    # agents: let them come, and catch one shooting
    p.put(6, 60)
    p.poke('plinv', 250)
    p.poke('spawnt', 2)
    best = None
    for _ in range(90):
        g.step(4)
        e = g.mem(S['ENEMY'], 64)
        sh = g.mem(S['SHOTS'], 64)
        live = sum(1 for i in range(4) if e[i * 16] == 2)
        shots = sum(1 for i in range(8) if sh[i * 8] == 2)
        if live and shots:
            best = True
            break
    png(g, 'agents')
    g.step(30)

    # the garage with a file still to find: the car will not go
    p.put(30, 140)
    p.poke('plinv', 250)
    p.poke('spawnt', 255)
    g.step(30)
    g.hold(RIGHT, 50)
    g.step(4)
    png(g, 'locked')
    g.step(70)

    # every file: away in the car
    p.poke('files', 0)
    p.poke('plx', 150)
    g.step(10)
    g.hold(RIGHT, 50)
    for _ in range(40):
        g.step(4)
        if p.m('pls') == 6:               # (PS_CLEAR)
            break
    g.step(20)
    png(g, 'clear')

    # the next building, and a game over in it
    for _ in range(80):
        g.step(10)
        if p.m('level') == 1 and p.m('pls') == 0:
            break
    p.poke('lives', 1)
    p.poke('plt', 1)
    p.poke('pls', 2)                      # (PS_DEAD: the last life)
    g.step(40)
    png(g, 'over')
    g.close()
    print('agents with a shot in the air:', bool(best))


def main2():
    """the CoCo 2 edition: its title, and a building in play"""
    import harness2 as H2
    g = H2.Game()
    if not g.wait_title():
        raise SystemExit('the CoCo 2 title never came up')
    g.step(30)
    png(g, 'c2_title')
    g.press(H2.SPACE)
    for _ in range(80):
        g.step(10)
        if g.m('pls') == 0:
            break
    g.poke('spawnt', 255)
    g.poke16('plf', 4 * 32 + 27)
    g.poke('plx', 150)
    g.poke('pld', 1)
    g.step(90)                            # (the camera there)
    g.poke('spawnt', 2)
    for _ in range(60):
        g.step(4)
        if any(g.mem(H2.S['ENEMY'] + k * 16, 1)[0] == 2 for k in range(4)):
            break
    g.step(20)
    g.settle()
    png(g, 'c2_play')
    g.close()


if __name__ == '__main__':
    main()
    main2()
