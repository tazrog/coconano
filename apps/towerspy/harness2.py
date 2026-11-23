"""harness2.py -- drive TOWER SPY's CoCo 2 edition in cocomini (the test CoCo 2,
live and unpaced: a 64K CoCo 2 with Extended and Disk BASIC, no extended
memory) from a script: hold keys, step fields, read memory, take pictures.

    g = Game(); g.wait_title(); g.press(SPACE); g.hold(RIGHT, 30); g.shot('a.png')
"""
import os
import subprocess
import threading
import time

import harness as H                     # the keys, the pictures
from harness import UP, DOWN, LEFT, RIGHT, SPACE, KEY_X, KEY_Z, ENTER, KEY_P, KEY_C  # noqa: F401

HERE = os.path.dirname(os.path.abspath(__file__))
C2 = os.path.join(HERE, '..', '..', 'coco2')
EMU = os.path.join(C2, 'basic', 'tools', 'cocomini')
ROM = os.path.join(C2, 'basic', 'build', 'ref16k.rom')
DISKROM = os.path.join(C2, 'basic', 'build', 'disk11.rom')
CHARROM = os.path.join(C2, 'src', 'video', 'charrom.hex')
FW, FH, FRAME = H.FW, H.FH, H.FRAME


def syms():
    out = {}
    for l in open(os.path.join(HERE, 'build', 'tspy2.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


S = syms()


class Game(H.Game):
    def __init__(self, dsk=None, extra=(), phase=1):
        dsk = dsk or os.path.join(HERE, 'build', 'towerspy.dsk')
        args = [EMU, '-G', CHARROM, '-u', '-c', DISKROM, '-D', dsk, '-k', 'RUN"TOWERSPY"\\r'] + \
            list(extra) + [ROM]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, bufsize=0)
        self.dumps = []
        self.watch = []
        self.last = None
        self.n = 0
        threading.Thread(target=self._err, daemon=True).start()
        if phase != 1:
            self.send('a %d' % phase)

    def wait_title(self, limit=60 * 60):
        """until the title's tune is playing (its loop's tune pointer set)"""
        for _ in range(limit // 30):
            self.step(30)
            if self.w16(S['mloop']) == S['t_title']:
                return True
        return False

    def settle(self, limit=8):
        """a field on until the frame's drawing is done (its rules ran after
        it): the emulator's picture is the memory at the end of the field,
        and on a frame drawn while the beam is elsewhere (as the game does)
        that may fall between a sprite taken off and drawn again"""
        for _ in range(limit):
            self.step(1)
            if self.m('dbg') == 2:
                return True
        return False

    def m(self, name):
        return self.mem(S[name], 1)[0]

    def poke(self, name, *vals):
        self.send('w %x %s' % (S[name], ' '.join('%x' % v for v in vals)))

    def poke16(self, name, v):
        self.poke(name, v >> 8, v & 255)
