#!/usr/bin/env python3
"""shot.py ROM KEYS SECONDS OUT.png [mode] -- run cocomini, then draw the
graphics surface the SAM is showing (its F bits, as the hardware does --
not VIEW, $CB, which is only where BASIC believes it is) as the VDG would
for SCREEN mode (1-5, read from $C2 if not given), CSS from $C1, scaled 2x."""
import os, subprocess, sys, zlib, struct
rom, keys, secs, out = sys.argv[1:5]
fast = ['-F'] if os.environ.get('FAST') else []             # FAST=1: type at full speed
fast += ['-X'] if os.environ.get('XMEM') else []            # XMEM=1: the Nano's extended memory
p = subprocess.run(['timeout', '120', 'tools/cocomini', '-S', '-V'] + fast + ['-t', secs, '-k', keys,
                    '-d', '00C1:0E', '-d', '0600:1800', '-d', '1E00:1800', rom],
                   capture_output=True, text=True)
r = p.stdout.split('\n')
sam = [l for l in p.stderr.split('\n') if l.startswith('sam ')]
dp = [int(x, 16) for x in r[0].split()[1:]]
mem = {}
for l in r[1:3]:
    p = l.split(); a = int(p[0][:-1], 16)
    for i, v in enumerate(p[1:]): mem[a + i] = int(v, 16)
css, smode = dp[0] & 8, (int(sys.argv[5]) if len(sys.argv) > 5 else dp[1])
view = int(sam[-1].split('F=$')[1], 16) if sam else (dp[10] << 8) | dp[11]
if view != (dp[10] << 8) | dp[11]:
    print('the SAM shows $%04X but BASIC drew at $%04X' % (view, (dp[10] << 8) | dp[11]), file=sys.stderr)
W, H, BPR, four = {1: (256, 192, 32, 0), 2: (128, 192, 32, 1), 3: (128, 192, 16, 0),
                   4: (128, 96, 32, 1), 5: (128, 96, 16, 0)}[smode]
pal4 = [[(0, 255, 0), (255, 255, 0), (0, 0, 255), (255, 0, 0)],
        [(255, 255, 255), (0, 255, 255), (255, 0, 255), (255, 128, 0)]][css > 0]
pal2 = [[(0, 32, 0), (0, 255, 0)], [(0, 0, 0), (255, 255, 255)]][css > 0]
img = []
for y in range(H):
    row = []
    for x in range(W):
        if four:
            b = mem.get(view + y * BPR + x // 4, 0); c = (b >> (6 - 2 * (x % 4))) & 3; rgb = pal4[c]
        else:
            b = mem.get(view + y * BPR + x // 8, 0); c = (b >> (7 - x % 8)) & 1; rgb = pal2[c]
        row.append(rgb)
    img.append(row)
sx, sy = 512 // W, 384 // H
raw = b''
for row in img:
    line = b'\0' + b''.join(bytes(p) * sx for p in row)
    raw += line * sy
def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W * sx, H * sy, 8, 2, 0, 0, 0)) \
      + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
open(out, 'wb').write(png)
print('mode', smode, 'view $%04X' % view, 'css', css)
