"""harness.py -- drive NANO LEDGER in cocomini (unpaced, with the Nano's
extended memory and a disk drive) from a script, and read its screen.

    h = Ledger(dsk); h.wait_for('SUMMARY'); h.type('A'); print(h.text())

The screen is read from SHADOW ($0400): the 51x24 characters as drawn.
Keys go in through the CoCo's matrix, each held a few fields.  shot()
saves the picture itself as a PNG.

With coco3 (or LEDGER_COCO3=1 in the environment, for the whole of
test_ledger.py) it is the CoCo 3 edition instead, RUN"LEDGER3" in cocomini
-3 (the GIME's 512K and MMU, the 16-colour screen); -Y then gives the
extended memory as the program sees it, put together from the 512K by the
program's own XMAP, so the tests read it the same.
"""
import os
import struct
import subprocess
import sys
import threading
import time
import zlib

COLS = 51                     # the text columns (defs.asm)
COCO3 = os.environ.get('LEDGER_COCO3') == '1'
# LEDGER_PORT=1: the CoCo 3 edition on a CoCo 3 Nano, with the Nano's port
# (4 MB) beside the 512K; LEDGER_XMEM1=1: the port's 1 MB of firmware from
# before 13 December 2026; LEDGER_NANODOS=1: COCO2 NANO BASIC and NANO DOS
# for every test (no Microsoft ROMs needed)
PORT = os.environ.get('LEDGER_PORT') == '1'
XMEM1 = os.environ.get('LEDGER_XMEM1') == '1'
NANODOS = os.environ.get('LEDGER_NANODOS') == '1'
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..', 'coco2')
B = os.path.join(ROOT, 'basic')
FW, FH = 320, 240
FRAME = FW * FH * 3

KEYS = {'\r': 48, '\f': 49, '\x03': 50, ' ': 31, '^': 27, '\n': 28, '\b': 29, '\t': 30, '@': 0}


def key_pos(ch):
    """(column, row, shift) of a character on the CoCo's keyboard (SHIFT-0,
    the program's capitals lock, is CAPS)"""
    if ch == CAPS:
        return 0, 4, 1
    if ch in KEYS:
        p = KEYS[ch]
        return p % 8, p // 8, 0
    # letters as the Nano's PC keyboard sends them: a key alone is the
    # CoCo's letter unshifted, SHIFT the same key shifted; the program then
    # gives the small letter for the first and the capital for the second
    if 'a' <= ch <= 'z':
        p = ord(ch) - ord('a') + 1
        return p % 8, p // 8, 0
    if 'A' <= ch <= 'Z':
        p = ord(ch) - ord('A') + 1
        return p % 8, p // 8, 1
    if '0' <= ch <= '9':
        p = 32 + ord(ch) - ord('0')
        return p % 8, p // 8, 0
    pun = ':;,-./'
    if ch in pun:
        p = 42 + pun.index(ch)
        return p % 8, p // 8, 0
    sh = '!"#$%&\'()'
    if ch in sh:
        p = 33 + sh.index(ch)
        return p % 8, p // 8, 1
    sh2 = '*+<=>?'
    if ch in sh2:
        p = 42 + sh2.index(ch)
        return p % 8, p // 8, 1
    raise ValueError(repr(ch))


UP, DOWN, LEFT, RIGHT, ENTER, CLEAR, BREAK = '^', '\n', '\b', '\t', '\r', '\f', '\x03'
CAPS = '\x0e'


class Ledger:
    def __init__(self, dsk, drives=(), nanodos=False, extra=(), coco3=None, dw=()):
        """dsk: the disk in drive 0 (written back when it closes); drives:
        more disks for 1, 2 ...; dw: disks behind a Becker port, DriveWire's
        #0, #1 ... (the FujiNet Fast edition); nanodos: COCO2 NANO BASIC and NANO DOS
        instead of Microsoft's; coco3: the CoCo 3 edition"""
        self.coco3 = COCO3 if coco3 is None else coco3
        nanodos = nanodos or NANODOS
        extra = list(extra)
        self.yfile = None
        if self.coco3 and not PORT and '-Y' in extra:
            self.yfile = extra[extra.index('-Y') + 1]
        args = [os.path.join(B, 'tools', 'cocomini'), '-G', os.path.join(ROOT, 'src', 'video', 'charrom.hex'),
                '-u'] + (['-3'] if self.coco3 else []) + (['-X'] if PORT or not self.coco3 else []) + (['-1'] if XMEM1 else [])
        if nanodos:
            args += ['-c', os.path.join(B, 'build', 'disknano.rom')]
        else:
            args += ['-c', os.path.join(B, 'build', 'disk11.rom')]
        for d in (dsk,) + tuple(drives):
            args += ['-D', d]
        for d in dw:
            args += ['-B', d]
        args += ['-k', 'RUN"LEDGER3"\\r' if self.coco3 else 'RUN"LEDGER"\\r'] + extra
        args.append(os.path.join(B, 'build', 'nanobasic.rom' if nanodos else 'ref16k.rom'))
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                  bufsize=0)
        self.dumps = []
        self.n = 0
        self.last = None
        threading.Thread(target=self._err, daemon=True).start()

    def _err(self):
        for l in self.p.stderr:
            l = l.decode(errors='replace').strip()
            if l.startswith('d '):
                self.dumps.append(l)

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
            self.n += 1
            self.last = buf

    def mem(self, addr, n):
        if n > 1024:
            return b''.join(self.mem(addr + k, min(1024, n - k)) for k in range(0, n, 1024))
        before = len(self.dumps)
        self.send('d %x %x' % (addr, n))
        self.step(1)
        for _ in range(300):
            if len(self.dumps) > before:
                break
            time.sleep(0.01)
        l = self.dumps[-1]
        return bytes(int(v, 16) for v in l.split(':')[1].split())

    def key(self, ch, frames=6):
        c, r, sh = key_pos(ch)
        if sh:
            self.send('k 7 6 1')
        self.send('k %d %d 1' % (c, r))
        self.step(frames)
        self.send('k %d %d 0' % (c, r))
        if sh:
            self.send('k 7 6 0')
        self.step(frames)

    def type(self, s, settle=10):
        for ch in s:
            self.key(ch)
        self.step(settle)

    def screen(self):
        m = self.mem(0x400, COLS * 24)
        return '\n'.join(m[r * COLS:(r + 1) * COLS].decode('latin-1') for r in range(24))

    def text(self):
        return '\n'.join(l.rstrip() for l in self.screen().split('\n'))

    def row(self, r):
        return self.screen().split('\n')[r].rstrip()

    def wait_for(self, s, frames=1200, step=20):
        for _ in range(frames // step):
            if s in self.text():
                return True
            self.step(step)
        return False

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
        if self.yfile and os.path.exists(self.yfile):
            phys = open(self.yfile, 'rb').read()
            xmap = xmap3()
            virt = b''.join(phys[xmap[v] * 8192:(xmap[v] + 1) * 8192] for v in range(128))
            open(self.yfile, 'wb').write(virt)


def xmap3():
    """the CoCo 3 edition's XMAP (xmem3.asm): each virtual block's physical one"""
    import build
    segs, start = build.decb_segments(open(os.path.join(HERE, 'build', 'ledger3.bin'), 'rb').read())
    a = syms('ledger3.sym')['XMAP']
    for s, d in segs:
        if s <= a and a + 128 <= s + len(d):
            return d[a - s:a - s + 128]
    raise ValueError('XMAP not found')


def syms(name=None):
    out = {}
    for l in open(os.path.join(HERE, 'build', name or ('ledger3.sym' if COCO3 else 'ledger.sym'))):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


def png_mono(vram, path, scale=3, fg=(255, 220, 140), bg=(0, 0, 0)):
    """the 256x192 PMODE 4 picture in vram as a PNG, each dot scale x scale"""
    rows = []
    for y in range(192):
        line = bytearray()
        for x in range(256):
            on = vram[y * 32 + x // 8] & (0x80 >> (x & 7))
            line += bytes(fg if on else bg) * scale
        rows += [bytes(line)] * scale
    raw = b''.join(b'\0' + r for r in rows)

    def ch(t, x):
        return struct.pack('>I', len(x)) + t + x + struct.pack('>I', zlib.crc32(t + x) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', 256 * scale, 192 * scale, 8, 2, 0, 0, 0))
                           + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))


def mono(h, path, scale=3):
    png_mono(h.mem(0x0E00, 6144), path, scale)
