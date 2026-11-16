"""drive.py -- helpers for driving THE SUNCROWN in cocomini (tests and
looking): start a game, walk the hero to a place, read his state."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from harness import Game, syms

S = syms()


class SC(Game):
    def b(self, name, n=1):
        v = self.mem(S[name], n)
        return v[0] if n == 1 else v

    def to_title(self, limit=6000):
        while self.n < limit:
            self.step(100)
            if self.mem(S['nrend'], 2) != b'\0\0':
                return True
        return False

    def start(self):
        assert self.to_title()
        self.step(20)
        self.tap('space', 4)
        self.step(40)

    def hero(self):
        v = self.mem(S['lx'], 4)
        return v[0], v[2]

    def walk(self, key, frames):
        self.key(key, 1)
        self.step(frames)
        self.key(key, 0)
        self.step(1)

    def walk_to(self, x=None, y=None, limit=600):
        """across first, then down: to x (pixels) and y (lines)"""
        for axis, want, lo, hi in (('x', x, 'left', 'right'), ('y', y, 'up', 'down')):
            if want is None:
                continue
            n = 0
            while n < limit:
                hx, hy = self.hero()
                have = hx if axis == 'x' else hy
                if abs(have - want) <= 1:
                    break
                k = lo if have > want else hi
                self.key(k, 1)
                self.step(2 if abs(have - want) > 6 else 1)
                self.key(k, 0)
                n += 1


def start_at(g, scrn, x, y, items=1, hpmax=6, keys=0, bombs=0, rupees=0, shards=0):
    """a game started at land screen scrn, the hero at (x, y), as a saved one"""
    assert g.to_title()
    g.step(10)
    sv = S['SAVE']
    g.poke(sv, [0x53, 0x43, hpmax, hpmax, rupees, keys, bombs, items, 0, shards, scrn, x, y])
    g.poke(S['svok'], [1])
    g.tap('enter', 4)
    g.step(40)


def actors(g):
    a = g.mem(S['ACTS'], 20 * 16)
    return [a[i * 16:i * 16 + 16] for i in range(20) if a[i * 16]]
