#!/usr/bin/env python3
"""test_emu.py -- the CoCo Nano emulator, driven headless by --script.

Each test lays out a card in a scratch folder from your own ROM images
($COCO_ROMS, or ../../coco2nano/roms: bas13.rom, extbas11.rom and a disk ROM
named D*.ROM -- none of them is in this repository), runs build/coconano-emu
with SDL's dummy video and sound, and checks what comes back: the CoCo's text
screen, the files on the card, the settings file, the sound.

    python3 test_emu.py        (build.sh first)
"""
import array
import cmath
import glob
import math
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
EMU = os.path.join(HERE, 'build', 'coconano-emu')
FAILS = []


def check(ok, what):
    print(('  ok   ' if ok else '  FAIL ') + what)
    if not ok:
        FAILS.append(what)


def roms_dir():
    for d in (os.environ.get('COCO_ROMS', ''), os.path.join(HERE, '..', '..', 'coco2nano', 'roms'),
              os.path.join(HERE, '..', '..', 'roms')):
        if d and os.path.exists(os.path.join(d, 'bas13.rom')):
            return d
    sys.exit('no ROMs: set COCO_ROMS to a folder with bas13.rom, extbas11.rom and a disk ROM')


def make_card(root, roms=True):
    for d in ('CARTS', 'DISKS', 'TAPES/BLANK', 'ROMS', 'CUSTOM', 'PRINTS'):
        os.makedirs(os.path.join(root, d), exist_ok=True)
    if roms:
        src = roms_dir()
        for f in os.listdir(src):
            if f.lower().endswith('.rom'):
                shutil.copy(os.path.join(src, f), os.path.join(root, 'ROMS', f))
    with open(os.path.join(root, 'TAPES', 'BLANK', 'BLANK0.CAS'), 'wb') as f:
        f.write(bytes(262144))


def run(card, lines, cfg):
    script = os.path.join(cfg, 'script.txt')
    with open(script, 'w') as f:
        f.write('\n'.join(lines) + '\n')
    env = dict(os.environ, SDL_VIDEODRIVER='dummy', SDL_AUDIODRIVER='dummy', XDG_CONFIG_HOME=cfg)
    r = subprocess.run([EMU, card, '--script', script], env=env, capture_output=True, text=True, timeout=120)
    return r.stdout


def screen_has(out, s):
    return s in out


def main():
    if not os.path.exists(EMU):
        sys.exit('build it first: ./build.sh')
    tmp = tempfile.mkdtemp(prefix='coconano-emu-test-')
    try:
        card, cfg = os.path.join(tmp, 'card'), os.path.join(tmp, 'cfg')
        os.makedirs(cfg)
        make_card(card)

        print('BASIC from the card')
        out = run(card, ['150 text "PRINT 2+2:A$=\\"HI\\":PRINT A$\\r"', '450 screen', '451 quit'], cfg)
        check(screen_has(out, 'DISK EXTENDED COLOR BASIC'), 'Color BASIC, the Extended half and the disk ROM, as three files, make one machine')
        check(screen_has(out, '| 4 ') and screen_has(out, '|HI '), 'typing in COCO NATURAL: PRINT 2+2 and a string')

        print('Disks')
        out = run(card, ['100 key F2', '110 key Up', '120 key Return',            # NEW BLANK DISK
                         '130 key Down', '140 key Return',                         # mount NEW01 in drive 0
                         '150 key Escape', '155 key Escape',
                         '170 text "10 PRINT \\"FROM DISK\\"\\r"', '400 text "SAVE\\"PROG\\"\\r"',
                         '700 text "DIR\\r"', '800 screen', '801 quit'], cfg)
        check(os.path.exists(os.path.join(card, 'DISKS', 'NEW01.DSK')), 'NEW BLANK DISK makes NEW01.DSK')
        check(screen_has(out, 'PROG     BAS'), 'SAVE onto it, and DIR lists it')
        out = run(card, ['100 key F2', '110 key Return', '115 key Escape', '120 key Escape',
                         '150 text "RUN\\"PROG\\"\\r"', '450 screen', '451 quit'], cfg)
        check(screen_has(out, '|FROM DISK'), 'written back to the file: a new session runs it')

        print('Tape')
        out = run(card, ['100 key F3', '110 key Return', '120 key Return',
                         '140 text "10 PRINT \\"FROM TAPE\\"\\r"', '400 text "CSAVE\\"T\\"\\r"',
                         '1100 key F12', '1110 key F6', '1120 key Escape', '1125 key Escape', '1130 key Escape',
                         '1140 text "NEW\\r"', '1250 text "CLOAD\\r"', '2200 text "RUN\\r"',
                         '2300 screen', '2301 quit'], cfg)
        check(os.path.exists(os.path.join(card, 'TAPES', 'BLANK', 'TAPE01.CAS')), 'CSAVE onto BLANK0: it becomes TAPE01')
        check(screen_has(out, '|FROM TAPE'), 'F6 rewinds it, and CLOAD reads the recording back')

        print('Printer')
        run(card, ['150 text "10 PRINT \\"PRINTED\\"\\r"', '400 text "LLIST\\r"', '1100 quit'], cfg)
        p = os.path.join(card, 'PRINTS', 'PRINT01.TXT')
        check(os.path.exists(p) and b'10 PRINT "PRINTED"\r\n' in open(p, 'rb').read(), 'LLIST is filed as PRINTS/PRINT01.TXT')

        print('Menu')
        run(card, ['100 key F2', '120 key M', '122 key Y', '124 key D',          # (on NEW01, the first file)
                   '126 key K', '130 key Return', '140 quit'], cfg)
        names = sorted(os.listdir(os.path.join(card, 'DISKS')))
        check('MYDK.DSK' in names, 'a disk renamed from the menu (%s)' % ' '.join(names))
        run(card, ['100 key F4', '110 key Down', '112 key Down', '114 key Down', '116 key Return', '130 quit'], cfg)
        cfgb = open(os.path.join(card, 'COCO2.CFG'), 'rb').read()
        check(cfgb[:8] == b'CC2CFG01' and cfgb[8] & 8, 'VDG CHIP set to the T1, saved in COCO2.CFG as the Nano saves it')

        print('Sound')
        raw = os.path.join(tmp, 'snd.raw')
        run(card, ['150 wav ' + raw, '150 text "SOUND 89,30\\r"', '400 quit'], cfg)
        a = array.array('h', open(raw, 'rb').read())
        blk = max(range(len(a) // 2048), key=lambda i: sum(abs(v) for v in a[i * 2048:(i + 1) * 2048]))
        s = a[blk * 2048:(blk + 1) * 2048]
        f = max(range(150, 400, 2), key=lambda f: abs(sum(v * cmath.exp(-2j * math.pi * f * n / 48000) for n, v in enumerate(s))))
        check(abs(f - 261.6) < 6, 'SOUND 89 is middle C: %d Hz' % f)

        print('No BASIC')
        card2 = os.path.join(tmp, 'empty')
        make_card(card2, roms=False)
        os.makedirs(os.path.join(tmp, 'cfg2'))
        out = run(card2, ['60 screen', '61 quit'], os.path.join(tmp, 'cfg2'))
        check('OK' not in out, 'a card with no BASIC: the CPU is held (the menu says so)')

        nb = os.path.join(HERE, '..', 'basic', 'build', 'nanobdos.rom')
        if os.path.exists(nb):
            print('ROM sets')
            os.makedirs(os.path.join(card, 'CUSTOM', 'NANO'), exist_ok=True)
            shutil.copy(nb, os.path.join(card, 'CUSTOM', 'NANO', 'NANOBDOS.ROM'))
            out = run(card, ['100 key F12'] + ['%d key Down' % (110 + 2 * i) for i in range(4)]
                      + ['120 key Return', '130 key Return', '400 screen', '401 quit'], cfg)
            check(screen_has(out, 'COCO2 NANO BASIC') and screen_has(out, 'NANO DOS'), 'the NANO set: NANO BASIC and NANO DOS from one 24 KB file')
        print('Machines')
        cfgm = os.path.join(tmp, 'cfgm'); os.makedirs(cfgm)
        run(card, ['100 key F4', '110 key Up', '112 key Up', '114 key Up', '120 key Return', '140 quit'], cfgm)
        st = open(os.path.join(cfgm, 'coconano-emu', 'state')).read()
        check('machine=1' in st, 'SETTINGS > MACHINE switches the CoCo 2 to a CoCo 3, remembered')

        c3rom = None
        for d in (os.environ.get('COCO3_ROMS', ''), os.path.join(HERE, '..', '..', 'coco3', 'roms')):
            if d and os.path.exists(os.path.join(d, 'coco3.rom')):
                c3rom = os.path.join(d, 'coco3.rom')
        if c3rom:
            print('CoCo 3')
            card3 = os.path.join(tmp, 'card3'); cfg3 = os.path.join(tmp, 'cfg3'); os.makedirs(cfg3)
            make_card(card3, roms=False)
            shutil.copy(c3rom, os.path.join(card3, 'ROMS', 'COCO3.ROM'))
            out = run(card3, ['300 screen', '310 text "PRINT 6*7\\r"', '500 screen', '501 quit'], cfg3)
            check('DISK EXTENDED COLOR BASIC 2.1' in out or 'EXTENDED COLOR BASIC 2.0' in out, 'the CoCo 3 boots its 32 KB ROM from /ROMS')
            check('| 42 ' in out, 'and runs BASIC')
            check('machine=1' in open(os.path.join(cfg3, 'coconano-emu', 'state')).read(), 'a card with only a 32 KB ROM is taken for a CoCo 3')
            shot = os.path.join(tmp, 'hs.ppm')
            run(card3, ['300 text "10 HSCREEN 2:HCOLOR 4:HLINE(0,0)-(319,191),PSET,BF\\r"', '300 text "20 GOTO 20\\r"',
                        '300 text "RUN\\r"', '1500 shot ' + shot, '1501 quit'], cfg3)
            px = open(shot, 'rb').read().split(b'\n', 3)[3]
            white = sum(1 for i in range(0, len(px), 3) if px[i:i + 3] == b'\xff\xff\xff')
            check(white > 100000, 'HSCREEN 2: the GIME 320 x 192 screen filled in colour 4 (%d pixels)' % white)

        n9 = os.environ.get('NANO09_DIR', os.path.join(HERE, '..', '..', 'nano09'))
        if os.path.exists(os.path.join(n9, 'sdcard_demo')):
            print('Nano09')
            card9 = os.path.join(tmp, 'card9'); cfg9 = os.path.join(tmp, 'cfg9'); os.makedirs(cfg9)
            shutil.copytree(os.path.join(n9, 'sdcard_demo'), card9)
            out = run(card9, ['200 screen', '210 text "copy hello.bin hi2.bin\\r"', '210 text "del star.bas\\r"',
                              '210 text "mkdir mine\\r"', '210 text "copy readme.txt mine/notes.txt\\r"', '900 quit'], cfg9)
            check('NANO09 OS' in out and 'SD READY' in out, 'Nano09 boots its OS and mounts the folder as a FAT32 card')
            check('machine=2' in open(os.path.join(cfg9, 'coconano-emu', 'state')).read(), 'a folder of .BIN programs is taken for a Nano09 card')
            h2 = os.path.join(card9, 'HI2.BIN')
            check(os.path.exists(h2) and open(h2, 'rb').read() == open(os.path.join(card9, 'HELLO.BIN'), 'rb').read(),
                  'a file the OS copied appears in the folder')
            check(not os.path.exists(os.path.join(card9, 'STAR.BAS')), 'a file the OS deleted goes from the folder')
            check(os.path.exists(os.path.join(card9, 'MINE', 'NOTES.TXT')), 'a folder the OS made, and a file in it')
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print('FAILS', len(FAILS))
    return 1 if FAILS else 0


if __name__ == '__main__':
    sys.exit(main())
