"""harness.py -- run a built game on Microsoft's Disk Extended Color BASIC in
coco2/basic/tools/cocomini, and see what it put on the screen.

Needs build/ref16k.rom (Color + Extended BASIC) and build/disk11.rom (Disk
BASIC 1.1) in coco2/basic, which are the user's own and not in the
repository.  The screen is read the way the hardware reads it: the mode from
the last $FF22 write and SAM V bits, the page from the SAM's F bits."""
import os, re, struct, subprocess, sys, zlib
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
from cge import modes

BASIC = os.path.abspath(os.path.join(ROOT, '..', 'basic'))
COCO = os.path.join(BASIC, 'tools', 'cocomini')
MSROM = os.path.join(BASIC, 'build', 'ref16k.rom')
DECB = os.path.join(BASIC, 'build', 'disk11.rom')


def have_roms():
    return os.path.exists(MSROM) and os.path.exists(DECB) and os.path.exists(COCO)


def run(dsk, name, secs=8, keys='', xmem=False, dumps=()):
    """Boot DECB, LOADM and EXEC the game, then type keys.  Returns
    (ff22, sam_v, sam_f address, memory {addr: byte}, screen text)."""
    k = 'LOADM"%s":EXEC\\r%s' % (name, keys)
    args = [COCO, '-V', '-t', str(secs), '-c', DECB, '-D', dsk, '-k', k]
    if xmem:
        args.append('-X')
    for a, n in dumps:
        args += ['-d', '%04X:%X' % (a, n)]
    args.append(MSROM)
    r = subprocess.run(args, capture_output=True, text=True, timeout=300)
    ff22 = samv = samf = None
    for l in r.stderr.split('\n'):
        m = re.match(r'ff22 ([0-9a-f]+)', l)
        if m:
            ff22 = int(m[1], 16)
        m = re.match(r'sam V=(\d) F=\$([0-9a-f]+)', l)
        if m:
            samv, samf = int(m[1]), int(m[2], 16)
    mem = {}
    screen = []
    for l in r.stdout.split('\n'):
        m = re.match(r'([0-9a-f]{4}): (.*)', l)
        if m:
            a = int(m[1], 16)
            for i, v in enumerate(m[2].split()):
                mem[a + i] = int(v, 16)
        elif l.startswith('|'):
            screen.append(l[1:33])
    return ff22, samv, samf, mem, screen


def page(mem, base, n):
    return bytearray(mem.get(base + i, 0) for i in range(n))


def png(path, rows, scale=2):
    h, w = len(rows), len(rows[0])
    raw = b''
    for r in rows:
        line = b'\0' + b''.join(bytes(p) * scale for p in r)
        raw += line * scale

    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w * scale, h * scale, 8, 2, 0, 0, 0)) +
                           chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
