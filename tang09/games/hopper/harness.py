"""harness.py -- drive HOPPER in cocomini, live and unpaced, from a script.

    h = Game(); h.until(frame); h.key('space', 1); h.shot('name') ...

Frames are fields of the emulator's 0.89 MHz clock (the game runs at double
speed, so two of the game's fields go by in each).  The game loads from the
disk as on the board: RUN"HOPPER"."""
import os, subprocess, threading, sys
HERE = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(HERE, '..', '..', 'basic')
FW, FH = 320, 240
FRAME = FW * FH * 3
KEYS = {'up': (3, 3), 'down': (4, 3), 'left': (5, 3), 'right': (6, 3), 'space': (7, 3),
        's': (3, 2), 'h': (0, 1), 'c': (3, 0), 'b': (2, 0), 'enter': (0, 6), 'break': (2, 6)}

class Game:
    def __init__(self, dsk=None, extra=()):
        args = [os.path.join(B, 'tools', 'cocomini'), '-G', os.path.join(HERE, '..', '..', 'src', 'video', 'charrom.hex'),
                '-u', '-X', '-c', os.path.join(B, 'build', 'disk11.rom'),
                '-D', dsk or os.path.join(HERE, 'build', 'hopper.dsk'), '-k', 'RUN"HOPPER"\\r'] + list(extra) + \
               [os.path.join(B, 'build', 'ref16k.rom')]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
        self.n = 0
        self.last = None
        self.dumps = []
        self.gaps = []
        threading.Thread(target=self._err, daemon=True).start()
    def _err(self):
        for l in self.p.stderr:
            l = l.decode(errors='replace').strip()
            if l.startswith('d '):
                self.dumps.append(l)
            elif l.startswith('gap '):
                self.gaps.append(l)
    def send(self, line):
        self.p.stdin.write((line + '\n').encode())
    def step(self, k=1):
        for _ in range(k):
            buf = b''
            while len(buf) < FRAME:
                c = self.p.stdout.read(FRAME - len(buf))
                if not c:
                    raise EOFError('cocomini stopped')
                buf += c
            self.last = buf
            self.n += 1
    def until(self, n):
        if n > self.n:
            self.step(n - self.n)
    def key(self, name, down):
        c, r = KEYS[name]
        self.send('k %d %d %d' % (c, r, int(down)))
    def tap(self, name, frames=3):
        self.key(name, 1); self.step(frames); self.key(name, 0)
    def stick(self, x, y):
        self.send('j 0 %d' % x); self.send('j 1 %d' % y)
    def button(self, down, n=0):
        self.send('b %d %d' % (n, int(down)))
    def mem(self, addr, n):
        """Memory now (as of the frame just read), 1 KB a time."""
        if n > 1024:
            return b''.join(self.mem(addr + k, min(1024, n - k)) for k in range(0, n, 1024))
        before = len(self.dumps)
        self.send('d %x %x' % (addr, n))
        self.step(1)
        import time
        for _ in range(200):
            if len(self.dumps) > before:
                break
            time.sleep(0.01)
        l = self.dumps[-1]
        return bytes(int(v, 16) for v in l.split(':')[1].split())
    def poke(self, addr, data):
        """Bytes into memory, now (in pieces the command line takes)."""
        data = bytes(data)
        for k in range(0, len(data), 16):
            self.send('w %x %s' % (addr + k, ' '.join('%x' % b for b in data[k:k + 16])))
        self.step(1)
    def shot(self, path):
        sys.path.insert(0, HERE)
        from ppm2png import conv
        ppm = path + '.ppm'
        open(ppm, 'wb').write(b'P6\n320 240\n255\n' + self.last)
        conv(ppm, path)
        os.remove(ppm)
    def close(self):
        try:
            self.send('q'); self.p.stdin.close()
        except OSError:
            pass
        try:
            self.p.stdout.read(); self.p.wait(timeout=10)
        except Exception:
            self.p.kill()

def syms():
    out = {}
    for l in open(os.path.join(HERE, 'build', 'hopper.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out
