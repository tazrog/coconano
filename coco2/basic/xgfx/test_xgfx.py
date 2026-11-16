#!/usr/bin/env python3
"""test_xgfx.py -- XGFX on tools/cocomini with the Nano's extra memory (-X)
and NANO DOS, loaded with LOADM as a user would.

  1. a picture saved to a slot, the screen cleared, and the slot put back,
     must be byte for byte the picture;
  2. USR2's window on a world of two screens, at offsets that split the
     rows every way (0, 1, 5, 17, 31, 32 bytes in), must be, row by row,
     the end of one screen's row and the start of the next's.
Every run is bounded."""
import os, subprocess, sys, tempfile, shutil
HERE = os.path.dirname(os.path.abspath(__file__))
BASIC = os.path.join(HERE, '..')
sys.path.insert(0, os.path.join(BASIC, 'docs', 'book'))
import make_disks as m

COCO = os.path.join(BASIC, 'tools', 'cocomini')
ROM = os.path.join(BASIC, 'build', 'nanobasic.rom')
DOS = os.path.join(BASIC, 'build', 'disknano.rom')
A = 'FOR I=1 TO 20:CIRCLE I*6,40,5,I AND 3,1:NEXT:RECT 0,80,128,10,2,1'
B = 'FOR I=0 TO 15:RECT I*8,I*5,6,30,(I AND 3),1:NEXT:LINE 0,95,127,0,3'

work = tempfile.mkdtemp(prefix='xgfx_')
disk = os.path.join(work, 'x.dsk')
d = m.blank()
m.put_file(d, 'XGFX', 'BIN', open(os.path.join(BASIC, 'build', 'xgfx.bin'), 'rb').read(), ftype=2, ascii_=False)
open(disk, 'wb').write(d)

def screen(line):
    """Run line 15 on SCREEN 4; the drawing surface ($0E00 with NANO DOS)."""
    t = os.path.join(work, 't.dsk')
    shutil.copy(disk, t)
    keys = ('CLEAR 200,&H7DFF:LOADM "XGFX"\\r\\w\\w\\wDEF USR0=&H7E00:DEF USR1=&H7E03:DEF USR2=&H7E06\\r'
            '10 SCREEN 4\\r15 %s\\r20 GOTO 20\\rRUN\\r' % line)
    r = subprocess.run([COCO, '-X', '-S', '-c', DOS, '-D', t, '-t', '50', '-k', keys,
                        '-d', '0E00:C00', ROM], capture_output=True, text=True, timeout=300)
    return r.stdout.split('\n')[0].split()[1:]

passed = failed = 0
def check(ok, what):
    global passed, failed
    print(('PASS ' if ok else 'FAIL ') + what)
    passed += ok
    failed += not ok

pa, pb = screen(A), screen(B)
check(sum(x != '00' for x in pa) > 500 and pa != pb, 'two different pictures to work with')
check(screen(A + ':X=USR0(3):CLS 1:Y=USR1(3)') == pa, 'save, clear and restore gives the picture back')
for x in (0, 1, 5, 17, 31, 32):
    got = screen(A + ':X=USR0(0):CLS:' + B + ':X=USR0(1):CLS 2:X=USR2(%d)' % x)
    s, c = divmod(x, 32)
    src = [pa, pb, ['00'] * 3072]
    want = []
    for r in range(96):
        want += src[s][r * 32 + c:r * 32 + 32] + src[s + 1][r * 32:r * 32 + c]
    check(got == want, 'the world seen from %d bytes in' % x)
shutil.rmtree(work, ignore_errors=True)
print('%d passed, %d failed' % (passed, failed))
sys.exit(failed > 0)
