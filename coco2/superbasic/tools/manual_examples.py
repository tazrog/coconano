#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""manual_examples.py -- the SUPER COCO2 NANO BASIC manual's programs, run.

    python3 tools/manual_examples.py [NAME ...] [--write] [-v]

The language, disk and FujiNet programs are the CoCo 3 manual's own
(../../coco3/basic/tools/manual_examples.py), run here on the CoCo 2's ROMs;
the graphics ones are this machine's.  All as there: what the manual prints
is what ran.  --write writes examples/ and the pictures if all pass.
"""
import importlib.util, json, os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
BASIC = os.path.dirname(HERE)
ROOT = os.path.dirname(os.path.dirname(BASIC))
_p = os.path.join(ROOT, "coco3", "basic", "tools", "manual_examples.py")
_s = importlib.util.spec_from_file_location("mex3", _p)
m = importlib.util.module_from_spec(_s); _s.loader.exec_module(m)

OLD = dict(m.LISTINGS)
LISTINGS = m.LISTINGS = m.L = {}
ex, SETADDR = m.ex, m.SETADDR
ERRORS = [e for e in m.ERRORS if e[0] not in ("HR", "HP")]
EX = os.path.join(BASIC, "examples")
def same(*names):
    for n in names:
        LISTINGS[n] = OLD[n]

same("hello", "blockif", "guess", "words", "bill", "fndemo", "menu", "sort", "onerr", "onbrk")

# ---- the screen ------------------------------------------------------------
ex("blocks", '''
10 CLS 0
20 FOR X=0 TO 63
30 C=1+INT(X/8)
40 FOR W=0 TO 2
50 Y=15+W*4+INT(9*SIN(X/8))
60 SET (X,Y,C)
70 NEXT W,X
80 IF INKEY$="" THEN 80
''', pic=True)

ex("clock", '''
10 CLS
20 INPUT "HOUR, MINUTE";H,M
30 S=0:TIMER=0:CLS
40 PRINT @236,USING "##:##:##";H;M;S;
50 IF TIMER<60 THEN 50
60 TIMER=TIMER-60:S=S+1
70 IF S=60 THEN S=0:M=M+1
80 IF M=60 THEN M=0:H=H+1
90 IF H=24 THEN H=0
100 GOTO 40
''', ["12:34:"], keys="12,34\\r", secs=18)

# ---- graphics --------------------------------------------------------------
same("rings", "house")
ex("sky", '''
10 POKE 65497,0:PMODE 4,1:PCLS:SCREEN 1,1
20 FOR I=1 TO 120
30 PSET (RND(256)-1,RND(150)-1,1)
40 NEXT I
50 CIRCLE (205,40),22:PAINT (205,40),1,1
60 CIRCLE (85,90),38:PAINT (85,90),1,1
70 FOR R=56 TO 66 STEP 2
80 CIRCLE (85,90),R,1,.25:NEXT R
90 LINE (0,165)-(255,191),PSET,BF
100 GOTO 100
''', pic=True, secs=40)

ex("chart", '''
10 PMODE 3,1:PCLS:SCREEN 1,0
20 COLOR 3:LINE (24,16)-(24,176),PSET
30 LINE -(240,176),PSET
40 FOR I=0 TO 4
50 READ V
60 X=40+I*40:Y=175-V
70 COLOR 2+I-3*INT(I/3)
80 LINE (X,Y)-(X+24,175),PSET,BF
90 COLOR 3:LINE (X,Y)-(X+24,175),PSET,B
100 NEXT I
110 GOTO 110
120 DATA 45,80,62,110,125
''', pic=True, secs=16)

ex("hat", '''
10 POKE 65497,0:PMODE 4,1:PCLS:SCREEN 1,1
20 FOR Z=60 TO -60 STEP -6
30 F=0
40 FOR X=-96 TO 96 STEP 3
50 R=SQR(X*X+Z*Z*2.6)/13
60 IF R=0 THEN H=1 ELSE H=SIN(R)/R
70 A=128+X*1.04+Z*.4:B=112-Z*.7-H*78
80 IF F=0 THEN PSET (A,B,1):LINE (A,B)-(A,B),PSET ELSE LINE -(A,B),PSET
90 F=1:NEXT X,Z
100 GOTO 100
''', pic=True, secs=110)

ex("ship", '''
10 PMODE 3,1:PCLS:SCREEN 1,0
20 S$="U20E8F8D20L16BR3BU4U8R10D8L10"
30 DRAW "BM20,180;S4;C2;XS$;"
40 DRAW "BM70,180;S8;C3;XS$;"
50 DRAW "BM140,180;S16;C4;XS$;"
60 DRAW "BM200,30;A1;S4;C4;XS$;"
70 GOTO 70
''', pic=True, secs=14)

same("ball")
LISTINGS["ball"] = dict(OLD["ball"], secs=8)
ex("sprite", '''
10 POKE 65497,0:PMODE 4,1:PCLS:SCREEN 1,1
20 DIM A(20)
30 REM DRAW THE SAUCER ONCE, AND KEEP IT
40 CIRCLE (20,11),16,1,.35:PAINT (20,11),1,1
50 CIRCLE (20,7),6,1,.8
60 GET (0,0)-(39,18),A,G
70 PCLS:LINE (0,150)-(255,150),PSET
80 FOR X=0 TO 214 STEP 2
90 Y=70+INT(20*SIN(X/40))
100 PUT (X,Y)-(X+39,Y+18),A,PSET
110 NEXT X
120 LINE (X-2,Y)-(X+37,Y+18),PRESET,BF
130 GOTO 80
''', pic=True, secs=12)

# ---- sound and sticks ------------------------------------------------------
same("tune", "siren")
ex("paint", '''
10 PMODE 3,1:PCLS:SCREEN 1,0:C=2
20 X=JOYSTK(0)*4:Y=JOYSTK(1)*3
30 IF BUTTON(0)=1 THEN PSET (X,Y,C)
40 IF INKEY$<>"" THEN C=C+1:IF C=5 THEN C=1
50 COLOR C:LINE (0,0)-(15,7),PSET,BF
60 GOTO 20
''', secs=12)

same("phone", "stock", "bigarray", "primes")
ex("lpeek", '''
10 CLS:REM EXTENDED MEMORY BY ITS ADDRESS
20 A=8000000
30 FOR I=0 TO 9:LPOKE A+I,I*I:NEXT I
40 FOR I=0 TO 9:PRINT LPEEK(A+I);:NEXT I
''', ["0  1  4  9  16  25  36  49  64"])
same("xfind", "xbyte", "xrow", "xaddr")
LISTINGS["xfind"] = dict(OLD["xfind"], want=["EXTENDED MEMORY: 8192 K"])
same("xnotes", "xtable")

ex("slides", '''
10 CLEAR 200,&H7EFF:POKE 65497,0
20 FOR I=&H7F00 TO &H7F1B
30 READ H$:POKE I,VAL("&H"+H$):NEXT I
40 PMODE 4,1:SCREEN 1,1
50 REM DRAW EIGHT PICTURES, KEEP EACH ONE
60 FOR N=0 TO 7:PCLS
70 FOR R=20 TO 90 STEP 14
80 CIRCLE (128,96),R,1,.15+N*.13:NEXT R
90 GOSUB 200:EXEC &H7F00
100 NEXT N
110 REM SHOW THEM, THERE AND BACK
120 FOR N=0 TO 7:GOSUB 200:EXEC &H7F0E:NEXT N
130 FOR N=6 TO 1 STEP -1:GOSUB 200:EXEC &H7F0E:NEXT N
140 GOTO 120
200 REM PICTURE N IS AT N*8192
210 POKE 65360,INT(N/8)
220 POKE 65361,(N AND 7)*32:POKE 65362,0
230 RETURN
300 DATA 8E,0E,00,A6,80,B7,FF,53,8C,26
310 DATA 00,26,F6,39,8E,0E,00,B6,FF,53
320 DATA A7,80,8C,26,00,26,F6,39
''', pic=True, secs=70)

same("usr", "fuji", "score")

# ---- on this machine -------------------------------------------------------
MINI = os.path.join(ROOT, "coco2", "basic", "tools", "cocomini")
CART = os.path.join(BASIC, "build", "DSUPER.ROM")
_real = subprocess.run
def _run(a, **k):
    """the CoCo 3's command line, as this machine's emulator has it"""
    if a[0] == m.MINI:
        b, i = [MINI, "-c", CART], 1
        while i < len(a):
            if a[i] in ("-M", "-g"):
                i += 2
                continue
            b.append(a[i]); i += 1
        a = b
    return _real(a, **k)
class _Sub:                                    # (the CoCo 3 module's subprocess)
    run = staticmethod(_run)
    CalledProcessError = subprocess.CalledProcessError
m.subprocess = _Sub
m.EX = EX
m.IMG = os.path.join(ROOT, "docs", "img", "superb2")
m.ROM = os.path.join(BASIC, "build", "COCOBAS.ROM")
m.DISK = "SUPERB2.DSK"

if __name__ == "__main__":
    sys.exit(1 if m.main(sys.argv[1:]) else 0)
