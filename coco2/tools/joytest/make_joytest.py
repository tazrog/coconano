#!/usr/bin/env python3
"""make_joytest.py -- the joystick test disk: JOYTEST.DSK, one BASIC program
that shows both joystick ports live.

    python3 tools/joytest/make_joytest.py        # writes tools/joytest/JOYTEST.DSK

On the CoCo: mount it in drive 0 and RUN"JOYTEST".

What it shows, for the right port (JK1) and the left (JK2):

  * a box with a dot that follows the stick, red, and white while the
    port's fire button is held;
  * each axis as JOYSTK reads it, 0 to 63, centre 32;
  * the lowest and highest each axis has reached, so a stick that does not
    reach an end shows it (CLEAR starts them again);
  * the fire button, UP or DOWN, and how many times it has gone down -- a
    button that bounces or flickers counts more than once a press;
  * the second fire button (a two-button stick's black button, DIN pin 6),
    the same way.  On REV 6 boards it is $FF00 bit 2 for the right port and
    bit 3 for the left, and a USB gamepad's B button presses it too; a
    one-button stick, or a real CoCo 1 or 2, shows it UP.

Each port is redrawn only when its stick or its button has changed, so the
screen keeps up with the stick.  It is plain Color BASIC (nothing of
Extended BASIC's), saved as an ASCII program, so it runs on any CoCo 1 or 2
with Disk BASIC, and on the CoCo2 Nano with Microsoft's ROMs.  The fire buttons are read the way games read
them: every keyboard column driven high ($FF02 = 255), then PIA0 port A
($FF00) bit 0 for the right port and bit 1 for the left, low while held.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import dsk as disk  # noqa: E402

FIELD = 175          # a blue block: the stick's box
DOT, HELD = 191, 207  # red: the stick; buff (white): its button held

PROGRAM = r'''
10 REM COCO2 NANO JOYSTICK TEST
20 CLEAR 300:DIM J(3),L(3),H(3),O(1),N(1),W(1),U(1),V(1),E(1),M(1)
30 F$="":FOR I=1 TO 14:F$=F$+CHR$(%(FIELD)d):NEXT
40 CLS 0
50 PRINT@2,"COCO2 NANO JOYSTICK TEST";
60 PRINT@33,"RIGHT  (JK1)";:PRINT@49,"LEFT   (JK2)";
70 FOR R=0 TO 7:PRINT@(3+R)*32+1,F$;:PRINT@(3+R)*32+17,F$;:NEXT
80 PRINT@481,"CLEAR=RESET MIN/MAX  BREAK=END";
90 O(0)=97:O(1)=113:GOSUB 500
100 J(0)=JOYSTK(0):J(1)=JOYSTK(1):J(2)=JOYSTK(2):J(3)=JOYSTK(3)
110 POKE 65282,255:K=PEEK(65280)
120 FOR S=0 TO 1:X=J(2*S):Y=J(2*S+1):B=(K AND (1+S))=0:D=(K AND (4+4*S))=0
125 IF X<>U(S) OR Y<>V(S) OR B<>W(S) OR D<>E(S) THEN GOSUB 200
128 NEXT
130 I$=INKEY$:IF I$=CHR$(12) THEN GOSUB 500
140 GOTO 100
200 C=1+16*S:P=(3+INT(Y/8))*32+C+INT(X*14/64)
210 IF P<>O(S) THEN PRINT@O(S),CHR$(%(FIELD)d);
220 IF B THEN PRINT@P,CHR$(%(HELD)d); ELSE PRINT@P,CHR$(%(DOT)d);
230 O(S)=P:A=2*S:Z=A+1
240 IF X<L(A) THEN L(A)=X
250 IF X>H(A) THEN H(A)=X
260 IF Y<L(Z) THEN L(Z)=Y
270 IF Y>H(Z) THEN H(Z)=Y
280 IF B AND NOT W(S) THEN N(S)=N(S)+1
290 W(S)=B:U(S)=X:V(S)=Y:R=384+C
300 PRINT@R,"X"+RIGHT$("  "+STR$(X),3)+"  Y"+RIGHT$("  "+STR$(Y),3);
310 T$="X"+MID$(STR$(L(A)),2)+"-"+MID$(STR$(H(A)),2)+" Y"+MID$(STR$(L(Z)),2)+"-"+MID$(STR$(H(Z)),2)
315 PRINT@R+32,LEFT$(T$+"   ",14);
320 PRINT@R+64,"FIRE "+MID$("UP  DOWN",1-4*B,4)+RIGHT$("   "+STR$(N(S)),4);
325 IF D AND NOT E(S) THEN M(S)=M(S)+1
326 E(S)=D:PRINT@R-32,"FIRE2 "+MID$("UP  DOWN",1-4*D,4)+RIGHT$("  "+STR$(M(S)),3);
330 RETURN
500 FOR I=0 TO 3:L(I)=63:H(I)=0:NEXT:N(0)=0:N(1)=0:M(0)=0:M(1)=0:U(0)=-1:U(1)=-1:RETURN
''' % {"FIELD": FIELD, "DOT": DOT, "HELD": HELD}


def program(menu=False):
    """The program as an ASCII listing.  menu=True: for the Nano diagnostics
    disk, where X goes back to its menu (RUN"DIAG")."""
    lines = PROGRAM.strip().splitlines()
    if menu:
        lines = [('80 PRINT@481,"CLEAR=RESET  X=MENU  BREAK=END";' if ln.startswith("80 ") else ln)
                 for ln in lines]
        lines.insert(next(i for i, ln in enumerate(lines) if ln.startswith("140 ")),
                     '135 IF I$="X" THEN RUN"DIAG"')
    return "\r".join(lines) + "\r"


def build(path=os.path.join(HERE, "JOYTEST.DSK")):
    text = program()
    d = disk.blank()
    disk.put(d, "JOYTEST", "BAS", text.encode("ascii"), 0, True)
    with open(path, "wb") as f:
        f.write(d)
    return path, text


if __name__ == "__main__":
    p, text = build()
    print("wrote %s (JOYTEST.BAS, %d bytes, %d lines)" % (p, len(text), text.count("\r")))
