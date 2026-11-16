#!/usr/bin/env python3
"""gen_font.py -- the Tang09 8x16 character set, as Verilog $readmemh hex.

Takes Terminus 16 in its IBM code page 437 encoding (ter-i16n, SIL Open Font
License -- docs/licenses/Terminus-OFL.txt) so codes $20-$7E are ASCII and
$80-$FF carry the PC's box drawing, block and accented characters.

    gen_font.py OUT.hex [--bin OUT.bin] [--psf PATH]
"""
import gzip, sys, argparse
ap = argparse.ArgumentParser()
ap.add_argument('out')
ap.add_argument('--bin')
ap.add_argument('--psf', default='/usr/share/kbd/consolefonts/ter-i16n.psf.gz')
a = ap.parse_args()
d = gzip.open(a.psf).read() if a.psf.endswith('.gz') else open(a.psf, 'rb').read()
if d[:2] == b'\x36\x04':                      # PSF1
    h = d[3]; glyphs = d[4:4 + 256 * h]
elif d[:4] == b'\x72\xb5\x4a\x86':            # PSF2
    import struct
    _, hs, _, n, bpg, h, w = struct.unpack('<7I', d[4:32])
    glyphs = d[hs:hs + 256 * bpg]
else:
    sys.exit('not a PSF font')
if h != 16:
    sys.exit('need a 16-line font')
font = bytearray(glyphs[:4096])
font[0:16] = bytes(16)                        # code 0 is blank
with open(a.out, 'w') as f:
    f.write(''.join('%02X\n' % b for b in font))
if a.bin:
    open(a.bin, 'wb').write(font)
print('gen_font: %s, 256 characters of 8x16' % a.out)
