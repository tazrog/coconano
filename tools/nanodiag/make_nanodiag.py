#!/usr/bin/env python3
"""make_nanodiag.py -- the Nano diagnostics disk, NANODIAG.DSK.

    python3 tools/nanodiag/make_nanodiag.py      # writes tools/nanodiag/NANODIAG.DSK

On the CoCo: mount it in drive 0 and RUN"DIAG".  A menu, and four tests, each
a BASIC program of its own that goes back to the menu with X:

  1 JOYSTICKS        JOYTEST.BAS (tools/joytest): both ports live, each
                     axis and its range, each button and its presses
  2 EXTENDED MEMORY  XMEM.BAS + DIAGML.BIN: all 1 MB at $FF50-$FF53 written
                     and read back twice (each byte its address's three bytes
                     XORed, then flipped), then 4096 addresses at random;
                     S runs it with one wrong byte put in on purpose, to show
                     that the test finds one
  3 GRAPHICS         GRAPHICS.BAS: the character set, the 8 colours and 16
                     shapes of SG4, PMODE 0 to 4 in both colour sets, fine
                     lines and the artifact colours
  4 SOUND            SOUND.BAS + DIAGML.BIN: a scale on PLAY, SOUND low to
                     high, the 6-bit DAC at four levels, the single-bit sound

The BASIC is Color BASIC and Extended Color BASIC (PMODE, PLAY, HEX$), saved
as ASCII programs, so the disk wants Microsoft's Disk Extended Color BASIC --
the Nano with its ROMs, or a real CoCo 1 or 2, where everything but the
extended memory test runs too (that one says there is none).  The machine
code (diagml.asm) is assembled with lwasm.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "gameengine"))
sys.path.insert(0, os.path.join(HERE, "..", "joytest"))
from cge import disk  # noqa: E402
import make_joytest  # noqa: E402

RES = 0x7F00                  # diagml.asm's block

DIAG = r'''
10 REM NANO DIAGNOSTICS: THE MENU
20 CLS
30 PRINT@3,"NANO DIAGNOSTICS DISK";
40 PRINT@96,"  1  JOYSTICKS"
50 PRINT"  2  EXTENDED MEMORY"
60 PRINT"  3  GRAPHICS"
70 PRINT"  4  SOUND"
80 PRINT@320,"PRESS A NUMBER. EACH TEST COMES"
90 PRINT"BACK HERE WITH X."
100 PRINT@448,"FOR THE COCO2 NANO. ALL BUT THE";
110 PRINT@480,"MEMORY TEST RUN ON A REAL COCO.";
120 K$=INKEY$:IF K$<"1" OR K$>"4" THEN 120
130 ON VAL(K$) GOTO 140,150,160,170
140 RUN"JOYTEST"
150 RUN"XMEM"
160 RUN"GRAPHICS"
170 RUN"SOUND"
'''

XMEM = r'''
10 REM NANO DIAGNOSTICS: EXTENDED MEMORY
20 CLEAR 200,&H6FFF:LOADM"DIAGML"
30 CLS:PRINT@0,"   NANO EXTENDED MEMORY TEST";
40 PRINT@64,"ALL 1 MB AT $FF50-$FF53, WRITTEN"
50 PRINT"AND READ BACK TWICE, THEN 4096"
60 PRINT"ADDRESSES PICKED AT RANDOM."
70 PRINT@192,"PASS 1":PRINT"PASS 2":PRINT"RANDOM"
80 GOSUB 500
90 PRINT@448,"ENTER=TEST   S=SELF-CHECK";
100 PRINT@480,"X=MENU";
110 K$=INKEY$:IF K$=CHR$(13) THEN F=0:GOTO 150
120 IF K$="S" THEN F=1:GOTO 150
130 IF K$="X" THEN RUN"DIAG"
140 GOTO 110
150 GOSUB 500:PRINT@320,"TESTING... (ABOUT A MINUTE)";
160 POKE &H7F09,F:EXEC &H7000
170 GOSUB 600:GOTO 90
500 FOR R=6 TO 8:PRINT@R*32+8,"................";:NEXT
510 FOR R=10 TO 13:PRINT@R*32,STRING$(31," ");:NEXT
520 RETURN
600 S=PEEK(&H7F00):FOR R=10 TO 13:PRINT@R*32,STRING$(31," ");:NEXT
610 IF S=1 THEN PRINT@320,"NO EXTENDED MEMORY FOUND: IT IS";:PRINT@352,"ON THE NANO, FIRMWARE 20261006";:PRINT@384,"OR LATER.";:RETURN
620 N=PEEK(&H7F01)*256+PEEK(&H7F02)
630 A$=HEX$(PEEK(&H7F03))+RIGHT$("0"+HEX$(PEEK(&H7F04)),2)+RIGHT$("0"+HEX$(PEEK(&H7F05)),2)
640 IF F=1 THEN 700
650 IF S=0 THEN PRINT@320,"PASSED: ALL 1048576 BYTES RIGHT";:PRINT@352,"BOTH WAYS, AND THE 4096 RANDOM.";:RETURN
660 PRINT@320,"FAILED:"+STR$(N)+" WRONG BYTES";
670 PRINT@352,"THE FIRST AT $"+A$+" IN PASS"+STR$(PEEK(&H7F08));
680 PRINT@384,"IT HELD $"+HEX$(PEEK(&H7F07))+", NOT $"+HEX$(PEEK(&H7F06));
690 RETURN
700 PRINT@320,"SELF-CHECK: $FA PUT AT $5A5A5";
710 IF S=2 AND N=1 AND A$="5A5A5" THEN PRINT@352,"ON PURPOSE, AND THE TEST FOUND";:PRINT@384,"IT: THE TEST WORKS.";:RETURN
720 PRINT@352,"ON PURPOSE, BUT THE TEST SAW";:PRINT@384,STR$(N)+" WRONG, FIRST AT $"+A$;:RETURN
'''

GRAPHICS = r'''
10 REM NANO DIAGNOSTICS: GRAPHICS
20 CLEAR 200:PCLEAR 4:G=1
30 ON G GOSUB 100,200,300,400,500,600,700,800
40 IF X=1 THEN RUN"DIAG"
50 G=G+1:IF G>8 THEN G=1
60 GOTO 30
90 REM CAPTION: SCREEN G, NAME N$, WHAT TO SEE W$ AND V$
91 SCREEN 0,0:CLS:PRINT@0,"GRAPHICS"+STR$(G)+" OF 8: "+N$;:PRINT@64,W$:PRINT V$
92 PRINT@448,"ENTER=SHOW IT  X=MENU";
93 K$=INKEY$:IF K$="" THEN 93
94 X=-(K$="X"):RETURN
95 REM WAIT ON A GRAPHICS SCREEN: SPACE THE OTHER COLOUR SET
96 CS=0
97 K$=INKEY$:IF K$=" " THEN CS=1-CS:SCREEN 1,CS
98 IF K$="X" THEN X=1:RETURN
99 IF K$=CHR$(13) THEN RETURN ELSE 97
100 N$="TEXT":W$="THE CHARACTER SET, NORMAL AND":V$="INVERSE, 64 OF EACH.":GOSUB 91:IF X THEN RETURN
110 CLS:PRINT@0,"NORMAL";:FOR I=0 TO 63:POKE 1024+32+I,64+I:NEXT
120 PRINT@128,"INVERSE";:FOR I=0 TO 63:POKE 1024+160+I,I:NEXT
130 PRINT@256,"LOWER CASE: ";:PRINT "abcdefghijklm";
140 PRINT@320,"(ON THE NANO SET TO MC6847T1,":PRINT"AFTER POKE 65314,16.)"
150 PRINT@480,"ENTER=NEXT  X=MENU";
160 K$=INKEY$:IF K$="" THEN 160
170 X=-(K$="X"):RETURN
200 N$="SG4 COLOURS":W$="SEMIGRAPHICS 4: THE EIGHT":V$="COLOURS IN BARS, NAMED.":GOSUB 91:IF X THEN RETURN
210 CLS 0:FOR C=0 TO 7:READ C$:PRINT@(C+3)*32+1,C$;:PRINT@(C+3)*32+10,STRING$(20,CHR$(143+16*C));:NEXT:RESTORE
220 DATA GREEN,YELLOW,BLUE,RED,BUFF,CYAN,MAGENTA,ORANGE
230 GOTO 150
300 N$="SG4 SHAPES":W$="SEMIGRAPHICS 4: ALL 16 BLOCK":V$="SHAPES IN EACH OF THE 8 COLOURS.":GOSUB 91:IF X THEN RETURN
310 CLS 0:FOR C=0 TO 7:FOR S=0 TO 15:PRINT@C*64+S*2,CHR$(128+16*C+S);:NEXT:NEXT
320 GOTO 150
400 N$="PMODE 0":W$="128 X 96, 2 COLOURS: A GRID,":V$="A CIRCLE. SPACE: OTHER COLOURS.":GOSUB 91:IF X THEN RETURN
410 PMODE 0,1:PCLS:SCREEN 1,0
420 FOR I=0 TO 255 STEP 32:LINE(I,0)-(I,191),PSET:NEXT:FOR I=0 TO 191 STEP 32:LINE(0,I)-(255,I),PSET:NEXT
430 LINE(0,0)-(255,191),PSET,B:CIRCLE(128,96),80
440 GOSUB 96:RETURN
500 N$="PMODE 1":W$="128 X 96, 4 COLOURS: FOUR BARS,":V$="A CIRCLE IN EACH. SPACE: COLOURS.":GOSUB 91:IF X THEN RETURN
510 PMODE 1,1:PCLS:SCREEN 1,0
520 FOR C=1 TO 4:COLOR C:LINE((C-1)*64,0)-(C*64-1,191),PSET,BF:NEXT
530 FOR C=1 TO 4:CIRCLE(C*64-32,150),20,1+(C AND 3):NEXT
540 GOSUB 96:RETURN
600 N$="PMODE 2":W$="128 X 192, 2 COLOURS: LINES":V$="AND CIRCLES. SPACE: COLOURS.":GOSUB 91:IF X THEN RETURN
610 PMODE 2,1:PCLS:SCREEN 1,0
620 FOR I=0 TO 191 STEP 12:LINE(0,I)-(255,191-I),PSET:NEXT
630 FOR R=10 TO 90 STEP 20:CIRCLE(128,96),R:NEXT
640 GOSUB 96:RETURN
700 N$="PMODE 3":W$="128 X 192, 4 COLOURS: BARS AND":V$="CIRCLES. SPACE: COLOUR SET.":GOSUB 91:IF X THEN RETURN
710 PMODE 3,1:PCLS:SCREEN 1,0
720 FOR C=1 TO 4:COLOR C:LINE(0,(C-1)*48)-(255,C*48-1),PSET,BF:NEXT
730 FOR C=1 TO 4:CIRCLE(C*56-12,(C-1)*48+24),18,1+(C AND 3):NEXT
740 GOSUB 96:RETURN
800 N$="PMODE 4":W$="256 X 192, THE WHITE SET: LINES,":V$="A CHECK, TWO ARTIFACT COLOURS.":GOSUB 91:IF X THEN RETURN
810 PMODE 4,1:PCLS:SCREEN 1,1
820 FOR I=0 TO 255 STEP 8:LINE(I,0)-(I,63),PSET:NEXT:FOR I=0 TO 63 STEP 8:LINE(0,I)-(255,I),PSET:NEXT
830 FOR Y=72 TO 119:FOR X1=0 TO 62 STEP 2:PSET(X1+(Y AND 1),Y):NEXT:NEXT
840 FOR X1=80 TO 158 STEP 2:LINE(X1,72)-(X1,119),PSET:NEXT
850 FOR X1=177 TO 255 STEP 2:LINE(X1,72)-(X1,119),PSET:NEXT
860 FOR R=8 TO 64 STEP 14:CIRCLE(128,160),R:NEXT
870 CS=1:GOSUB 97:RETURN
'''

SOUND = r'''
10 REM NANO DIAGNOSTICS: SOUND
20 CLEAR 200,&H6FFF:LOADM"DIAGML"
30 CLS:PRINT@0,"        NANO SOUND TEST";
40 PRINT@64,"1  PLAY: A SCALE, 3 OCTAVES"
50 PRINT"2  SOUND: TONES LOW TO HIGH"
60 PRINT"3  THE DAC: 440 HZ, 4 LEVELS"
70 PRINT"4  THE SINGLE-BIT SOUND, 440 HZ"
80 PRINT@448,"ENTER=PLAY ALL  1-4=ONE";
90 PRINT@480,"X=MENU";
100 K$=INKEY$:IF K$="" THEN 100
110 IF K$="X" THEN RUN"DIAG"
120 IF K$=CHR$(13) THEN FOR T=1 TO 4:GOSUB 200:NEXT:GOTO 80
130 IF K$>="1" AND K$<="4" THEN T=VAL(K$):GOSUB 200
140 GOTO 80
200 PRINT@320,STRING$(31," ");:PRINT@352,STRING$(31," ");:PRINT@320,"NOW:"+STR$(T);
210 ON T GOSUB 300,400,500,600
220 PRINT@320,STRING$(31," ");:PRINT@352,STRING$(31," ");:RETURN
300 PRINT@326,"PLAY, O2 TO O4";:PLAY "T8;O2;CDEFGAB;O3;CDEFGAB;O4;C":RETURN
400 PRINT@326,"SOUND 1 TO 241";:FOR S=1 TO 241 STEP 16:SOUND S,2:NEXT:RETURN
500 FOR A=1 TO 4:L=VAL(MID$("04081631",A*2-1,2))
510 PRINT@326,"THE DAC, LEVEL"+STR$(L)+" OF 31 ";
520 M=0:F=440:D=0.7:GOSUB 700:NEXT:RETURN
600 PRINT@326,"THE SINGLE-BIT SOUND";:M=1:L=0:F=440:D=0.7:GOSUB 700:RETURN
700 Q=INT((894886/(2*F)-26+M)/8+.5):N=INT(2*F*D)
710 POKE &H7F10,M:POKE &H7F11,L:POKE &H7F12,INT(Q/256):POKE &H7F13,Q AND 255
720 POKE &H7F14,INT(N/256):POKE &H7F15,N AND 255:EXEC &H7003:RETURN
'''


def listing(text):
    return "\r".join(text.strip().splitlines()) + "\r"


def assemble():
    """diagml.asm as a LOADM file."""
    with tempfile.TemporaryDirectory() as t:
        out = os.path.join(t, "diagml.bin")
        subprocess.run(["lwasm", "-9", "-f", "decb", "-o", out, os.path.join(HERE, "diagml.asm")],
                       check=True)
        return open(out, "rb").read()


def build(path=os.path.join(HERE, "NANODIAG.DSK")):
    d = disk.blank()
    files = [("DIAG", DIAG), ("JOYTEST", None), ("XMEM", XMEM), ("GRAPHICS", GRAPHICS), ("SOUND", SOUND)]
    sizes = {}
    for name, text in files:
        data = (make_joytest.program(menu=True) if text is None else listing(text)).encode("ascii")
        for ln in data.decode().split("\r"):
            assert len(ln) <= 249, "%s: a line too long for BASIC: %s" % (name, ln[:40])
        disk.put(d, name, "BAS", data, 0, True)
        sizes[name + ".BAS"] = len(data)
    ml = assemble()
    disk.put(d, "DIAGML", "BIN", ml, 2, False)
    sizes["DIAGML.BIN"] = len(ml)
    with open(path, "wb") as f:
        f.write(d)
    return path, sizes


if __name__ == "__main__":
    p, sizes = build()
    print("wrote %s: %s" % (p, ", ".join("%s %d" % kv for kv in sizes.items())))
