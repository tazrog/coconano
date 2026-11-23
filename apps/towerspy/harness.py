"""harness.py -- drive TOWER SPY in cocomini3 (the test CoCo 3, live and
unpaced, under SUPER COCO NANO BASIC) from a script: hold keys, step
frames, read memory, save pictures.

    g = Game(); g.wait_title(); g.press(' '); g.hold(RIGHT, 30); g.shot('a.png')
"""
import os
import struct
import subprocess
import threading
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
C3 = os.path.join(HERE, '..', '..', 'coco3')
EMU = os.path.join(C3, 'basic', 'tools', 'cocomini3')
ROM = os.path.join(C3, 'basic', 'build', 'COCO3.ROM')
CHARROM = os.path.join(C3, 'charrom.hex')
FW, FH = 320, 240
FRAME = FW * FH * 3

# (column, row) on the CoCo's keyboard
UP, DOWN, LEFT, RIGHT, SPACE = (3, 3), (4, 3), (5, 3), (6, 3), (7, 3)
KEY_X, KEY_Z, ENTER, KEY_P, KEY_C = (0, 3), (2, 3), (0, 6), (0, 2), (3, 0)


def syms():
    out = {}
    for l in open(os.path.join(HERE, 'build', 'tspy.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


S = syms()


class Game:
    def __init__(self, dsk=None, extra=(), tandy=False):
        """tandy: Tandy's CoCo 3 ROM and Disk BASIC 2.1 (coco3/roms, not in
        the repository) instead of SUPER COCO NANO BASIC"""
        dsk = dsk or os.path.join(HERE, 'build', 'towerspy.dsk')
        rom = ROM
        if tandy:
            extra = ['-c', os.path.join(C3, 'roms', 'Disk21.bin')] + list(extra)
            rom = os.path.join(C3, 'roms', 'coco3.rom')
        args = [EMU, '-G', CHARROM, '-u', '-D', dsk, '-k', 'RUN"TOWERSPY"\\r'] + list(extra) + [rom]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, bufsize=0)
        self.dumps = []
        self.watch = []
        self.last = None
        self.n = 0
        threading.Thread(target=self._err, daemon=True).start()

    def _err(self):
        for l in self.p.stderr:
            l = l.decode(errors='replace').strip()
            if l.startswith('d '):
                self.dumps.append(l)
            elif l.startswith('w '):
                self.watch.append(l)

    def send(self, s):
        self.p.stdin.write((s + '\n').encode())

    def step(self, k=1):
        for _ in range(k):
            buf = b''
            while len(buf) < FRAME:
                c = self.p.stdout.read(FRAME - len(buf))
                if not c:
                    raise EOFError('cocomini3 stopped')
                buf += c
            self.last = buf
            self.n += 1

    def mem(self, addr, n):
        before = len(self.dumps)
        self.send('d %x %x' % (addr, n))
        self.step(1)
        for _ in range(300):
            if len(self.dumps) > before:
                break
            time.sleep(0.01)
        return bytes(int(v, 16) for v in self.dumps[-1].split(':')[1].split())

    def w16(self, addr):
        b = self.mem(addr, 2)
        return (b[0] << 8) | b[1]

    def down(self, k):
        self.send('k %d %d 1' % k)

    def up(self, k):
        self.send('k %d %d 0' % k)

    def press(self, k, frames=4):
        self.down(k)
        self.step(frames)
        self.up(k)
        self.step(frames)

    def hold(self, k, frames):
        self.down(k)
        self.step(frames)
        self.up(k)

    def wait_title(self, limit=60 * 40):
        """until the title waits for a key (gst 0, the title tune on)"""
        for _ in range(limit // 30):
            self.step(30)
            if self.pc_in_game():
                return True
        return False

    def pc_in_game(self):
        # the title has played its tune: the game's own tables are set
        return self.mem(S['mon'], 1)[0] == 1 and self.mem(S['gst'], 1)[0] == 0

    def shot(self, path, scale=2):
        px = self.last
        rows = []
        for y in range(FH):
            r = px[y * FW * 3:(y + 1) * FW * 3]
            r = b''.join(r[x * 3:x * 3 + 3] * scale for x in range(FW))
            rows += [r] * scale
        raw = b''.join(b'\0' + r for r in rows)

        def ch(t, x):
            return struct.pack('>I', len(x)) + t + x + struct.pack('>I', zlib.crc32(t + x) & 0xffffffff)
        open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', FW * scale, FH * scale, 8, 2, 0, 0, 0))
                               + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))

    def close(self):
        try:
            self.send('q')
            self.p.stdin.close()
        except OSError:
            pass
        try:
            self.p.stdout.read()
            self.p.wait(timeout=20)
        except Exception:
            self.p.kill()
