#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""manual_examples.py -- the SUPER COCO NANO BASIC manual's programs, run.

    python3 tools/manual_examples.py            # run and check every one
    python3 tools/manual_examples.py guess sort # only these
    python3 tools/manual_examples.py --write    # ... and, if all pass, write
                                                # examples/*.BAS and .DSK, and
                                                # the manual's pictures

Every listing the manual prints is in LISTINGS below, and
coco2/tools/build_manual.py prints it from here (<!--SCN:name-->), with what
it showed on the screen (<!--SCNOUT:name-->), so what is printed is what ran.
Each is put on a blank disk as a text file and RUN on tools/cocomini3, a
2 MB CoCo 3 with the Nano's extended memory, from our own ROM.  FujiNet's
disks are cocomini3's DriveWire server (-B).  Nothing of Tandy's is needed.
"""
import concurrent.futures, json, os, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
BASIC = os.path.dirname(HERE)
ROOT = os.path.dirname(os.path.dirname(BASIC))
EX = os.path.join(BASIC, "examples")
IMG = os.path.join(ROOT, "docs", "img", "scnbasic")
sys.path.insert(0, os.path.join(ROOT, "coco2", "tools"))
import dsk as disk  # noqa: E402

ROM = os.path.join(BASIC, "build", "scnbasic.rom")
DISK = "SCNBASIC.DSK"
MINI = os.path.join(HERE, "cocomini3")

# point the port at address A: the subroutine the extended memory's use
SETADDR = """1000 REM POINT THE PORT AT ADDRESS A
1010 H=INT(A/65536)
1020 M=INT((A-H*65536)/256)
1030 L=A-H*65536-M*256
1040 POKE 65360,H:POKE 65361,M:POKE 65362,L
1050 RETURN"""

# ERNO's numbers, in order, for the manual's table
ERRORS = [
    ("NF", "NEXT without FOR"),
    ("SN", "Syntax: not understood"),
    ("RG", "RETURN without GOSUB"),
    ("OD", "Out of DATA"),
    ("FC", "A value out of range"),
    ("OV", "Number too large"),
    ("OM", "Out of memory"),
    ("UL", "No such line"),
    ("BS", "Outside an array"),
    ("DD", "Array already made"),
    ("/0", "Division by zero"),
    ("ID", "Not as a command: only in a program"),
    ("TM", "A string for a number, or the reverse"),
    ("OS", "Out of string space"),
    ("LS", "String over 255 characters"),
    ("ST", "String formula too complex"),
    ("CN", "Cannot CONT"),
    ("FD", "Wrong kind of data in a file"),
    ("AO", "File already open"),
    ("DN", "No such device or drive"),
    ("IO", "Input or output failed"),
    ("FM", "Wrong mode for that file"),
    ("NO", "File not open"),
    ("IE", "Read past the end"),
    ("DS", "A command line in a text program"),
    ("UF", "No such function: DEF FN first"),
    ("NE", "No such file"),
    ("BR", "No such record"),
    ("DF", "Disk full"),
    ("OB", "Out of buffer space"),
    ("WP", "Write protected"),
    ("FN", "Bad file name"),
    ("FS", "Disk&#8217;s file table is damaged"),
    ("AE", "File already exists"),
    ("FO", "Field past the record&#8217;s length"),
    ("SE", "LSET or RSET without FIELD"),
    ("VF", "Written, but not verified"),
    ("ER", "Past the end of a record"),
    ("HR", "No HSCREEN is on"),
    ("HP", "Needs the 40 or 80 columns"),
]

L = LISTINGS = {}


def ex(name, text, want=(), secs=20, keys="", pic=False, fuji=False, wait=4):
    """name: up to 8 letters, the file's name.  want: strings the screen must
    show.  keys: typed `wait` seconds after RUN.  pic: a picture is kept."""
    L[name] = dict(text=text.strip("\n").split("\n"), want=want, secs=secs,
                   keys=keys, pic=pic, fuji=fuji, wait=wait)


# ---- the language ----------------------------------------------------------
ex("hello", '''
10 REM MY FIRST PROGRAM
20 CLS
30 PRINT "HELLO FROM THE COCO NANO"
40 FOR I=1 TO 5
50 PRINT I;"SQUARED IS";I*I
60 NEXT I
''', ["HELLO FROM", "5 SQUARED IS 25"])

ex("blockif", '''
10 CLS
20 FOR T=5 TO 35 STEP 10
30 PRINT T;"DEGREES: ";
40 IF T<10 THEN
50   PRINT "COLD. ";
60   PRINT "WEAR A COAT"
70 ELSE
80   IF T<30 THEN
90     PRINT "NICE"
100  ELSE
110    PRINT "HOT. ";
120    PRINT "FIND SHADE"
130  END IF
140 END IF
150 NEXT T
''', ["COLD. WEAR", "NICE", "HOT. FIND"])

ex("guess", '''
10 CLS:N=RND(100):C=0
20 PRINT "I HAVE A NUMBER FROM 1 TO 100."
30 INPUT "YOUR GUESS";G
40 C=C+1
50 IF G=N THEN
60   PRINT "YES! IT TOOK YOU";C;"TRIES."
70   PLAY "T8O3CEGO4C"
80   END
90 END IF
100 IF G<N THEN PRINT "TOO LOW" ELSE PRINT "TOO HIGH"
110 GOTO 30
''', ["YOUR GUESS? 50", "TOO "], keys="50\\r")

ex("words", '''
10 CLS:CLEAR 500
20 S$="THE QUICK BROWN FOX"
30 PRINT S$;LEN(S$)
40 REM TAKE IT APART AT THE SPACES
50 P=1
60 Q=INSTR(P,S$," ")
70 IF Q=0 THEN W$=MID$(S$,P) ELSE W$=MID$(S$,P,Q-P)
80 PRINT W$;TAB(10);LEN(W$);"LETTERS"
90 P=Q+1:IF Q>0 THEN 60
100 REM AND BACKWARDS
110 FOR I=LEN(S$) TO 1 STEP -1
120 PRINT MID$(S$,I,1);
130 NEXT I
''', ["QUICK      5 LETTERS", "XOF NWORB"])

ex("bill", '''
10 CLS:F$="%        % ## $$##.## $$###.##"
20 PRINT "ITEM      QTY   EACH    TOTAL"
30 READ I$,Q,P
40 IF I$="END" THEN 80
50 PRINT USING F$;I$;Q;P;Q*P
60 S=S+Q*P
70 GOTO 30
80 PRINT USING "TO PAY            $$#,###.##";S
90 DATA CASSETTE,12,1.99,JOYSTICK,2,24.95
100 DATA GAME PAK,3,19.5,END,0,0
''', ["CASSETTE   12", "$23.88", "$132.28"])

ex("fndemo", '''
10 CLS
20 DEF FNR(X)=INT(X*100+.5)/100
30 DEF FNC(F)=(F-32)*5/9
40 PRINT "FAHRENHEIT","CELSIUS"
50 FOR F=32 TO 212 STEP 45
60 PRINT F,FNR(FNC(F))
70 NEXT F
''', ["212             100"])

ex("menu", '''
10 CLS:PRINT "1 ADD  2 MULTIPLY  3 STOP"
20 K$=INKEY$:IF K$="" THEN 20
30 K=VAL(K$):IF K<1 OR K>3 THEN 20
40 ON K GOSUB 100,200,300
50 GOTO 20
100 PRINT "6+7 =";6+7:RETURN
200 PRINT "6*7 =";6*7:RETURN
300 PRINT "GOODBYE":END
''', ["6+7 = 13", "6*7 = 42", "GOODBYE"], keys="1\\w2\\w3")

ex("sort", '''
10 CLS:POKE 65497,0:N=100:DIM A(N)
20 FOR I=1 TO N:A(I)=RND(1000):NEXT I
30 TIMER=0
40 G=INT(N/2)
50 IF G=0 THEN 130
60 FOR I=G+1 TO N
70 T=A(I):J=I
80 IF J<=G THEN 110
90 IF A(J-G)<=T THEN 110
100 A(J)=A(J-G):J=J-G:GOTO 80
110 A(J)=T:NEXT I
120 G=INT(G/2):GOTO 50
130 PRINT N;"SORTED IN";INT(TIMER/60);"SECONDS"
140 FOR I=1 TO N:IF A(I)<A(I-1) THEN PRINT "WRONG"
150 NEXT I
160 PRINT "LOWEST";A(1);"HIGHEST";A(N)
170 POKE 65496,0
''', ["100 SORTED IN", "LOWEST"], secs=60)

ex("onerr", '''
10 CLS:ON ERR GOTO 100
20 INPUT "A NUMBER TO DIVIDE 100 BY";N
30 A=100/N
40 PRINT "THE ANSWER IS";A:GOTO 20
100 REM EVERY ERROR COMES HERE
110 IF ERNO=10 THEN
120   PRINT "YOU CANNOT DIVIDE BY 0"
130   GOTO 20
140 END IF
150 PRINT "ERROR";ERNO;"IN LINE";ERLIN
160 END
''', ["IS 25", "YOU CANNOT"], keys="4\\r\\w0\\r")

ex("onbrk", '''
10 CLS:ON BRK GOTO 100
20 PRINT "COUNTING. PRESS BREAK TO STOP."
30 C=C+1:GOTO 30
100 PRINT "YOU STOPPED ME AT";C
110 PRINT "TIDYING UP..."
120 ON BRK GOTO 0
''', ["YOU STOPPED ME AT", "TIDYING"], keys="\\x03")

# ---- the screen ------------------------------------------------------------
ex("wide", '''
10 WIDTH 80:PALETTE RGB
12 PALETTE 0,0:PALETTE 2,9
14 FOR F=0 TO 7:READ C:PALETTE 8+F,C:NEXT F
16 DATA 63,36,18,27,54,45,38,7
18 ATTR 0,0:CLS
20 ATTR 0,2:LOCATE 0,0:PRINT STRING$(80," ");
30 LOCATE 28,0:PRINT "SUPER COCO NANO BASIC";
40 FOR F=0 TO 7
50 ATTR F,0:LOCATE 4,3+F*2
60 PRINT "ATTR";F;",0  THE QUICK BROWN FOX";
70 ATTR F,0,U:LOCATE 44,3+F*2
80 PRINT "ATTR";F;",0,U  UNDERLINED";
90 NEXT F
100 ATTR 0,0:LOCATE 0,20
110 IF INKEY$="" THEN 110
''', ["ATTR 7 ,0,U  UNDERLINED"], pic=True)

ex("clock", '''
10 WIDTH 40:CLS 1:ATTR 0,0
20 INPUT "HOUR, MINUTE";H,M
30 S=0:TIMER=0:CLS
40 LOCATE 15,10:PRINT USING "##:##:##";H;M;S
50 IF TIMER<60 THEN 50
60 TIMER=TIMER-60:S=S+1
70 IF S=60 THEN S=0:M=M+1
80 IF M=60 THEN M=0:H=H+1
90 IF H=24 THEN H=0
100 GOTO 40
''', ["12:34:"], keys="12,34\\r", secs=18)

ex("palette", '''
10 HSCREEN 2:PALETTE RGB
20 FOR I=0 TO 15
30 PALETTE I,I*4
40 HCOLOR I
50 HLINE (I*20,0)-(I*20+19,150),PSET,BF
60 NEXT I
70 HCOLOR 15
80 HPRINT (8,21),"16 COLORS OUT OF 64"
90 FOR S=0 TO 47
100 FOR I=0 TO 14:PALETTE I,(I*4+S) AND 63:NEXT I
110 FOR D=1 TO 100:NEXT D,S
120 GOTO 120
''', pic=True, secs=14)

# ---- graphics --------------------------------------------------------------
ex("rings", '''
10 PMODE 4,1:PCLS:SCREEN 1,1
20 FOR R=10 TO 90 STEP 10
30 CIRCLE (128,96),R,1,.6
40 CIRCLE (128,96),R*.6,1,1.66
50 NEXT R
60 GOTO 60
''', pic=True, secs=40)

ex("house", '''
10 PMODE 3,1:PCLS:SCREEN 1,0
20 COLOR 4,1
30 LINE (60,90)-(190,170),PSET,B
40 LINE (50,90)-(125,40),PSET
50 LINE -(200,90),PSET
60 LINE -(50,90),PSET
70 PAINT (125,60),4,4
80 LINE (110,120)-(140,170),PSET,B
90 PAINT (125,150),2,4
100 DRAW "BM70,110;C3;R24D20L24U20;BM82,110;D20"
110 DRAW "BM156,110;C3;R24D20L24U20;BM168,110;D20"
120 CIRCLE (225,30),16,2:PAINT (225,30),2,2
130 GOTO 130
''', pic=True, secs=40)

ex("ball", '''
10 POKE 65497,0:PMODE 4,1:PCLS:SCREEN 1,1
20 DIM A(6)
30 REM DRAW THE BALL ONCE, AND KEEP IT
40 CIRCLE (7,6),5:PAINT (7,6),1,1
50 GET (0,0)-(14,12),A,G
60 PCLS:LINE (0,150)-(255,150),PSET
70 X=5:Y=20:V=0
80 PUT (X,Y)-(X+14,Y+12),A,PSET
90 P=X:Q=Y:V=V+2:Y=Y+V:X=X+5
100 IF Y>137 THEN Y=137:V=-V*.8
110 IF X>235 THEN X=5
120 LINE (P,Q)-(P+14,Q+12),PRESET,BF
130 GOTO 80
''', pic=True, secs=5)

ex("sky", '''
10 POKE 65497,0
20 HSCREEN 2:PALETTE RGB
30 PALETTE 0,0:PALETTE 1,63:PALETTE 2,36
40 PALETTE 3,38:PALETTE 4,2:PALETTE 5,54
50 HCLS 0
60 FOR I=1 TO 120
70 HSET (RND(320)-1,RND(140)-1,1)
80 NEXT I
90 HCIRCLE (240,45),28,5:HPAINT (240,45),5,5
100 HCIRCLE (90,95),40,3:HPAINT (90,95),3,3
110 HCIRCLE (90,95),66,2,.25
120 HCOLOR 4:HLINE (0,160)-(319,191),PSET,BF
130 HCOLOR 1,4:HPRINT (11,22),"THE VIEW FROM HERE"
140 GOTO 140
''', pic=True, secs=40)

ex("chart", '''
10 HSCREEN 2:PALETTE RGB
20 PALETTE 0,63:PALETTE 1,0:PALETTE 2,36
30 PALETTE 3,18:PALETTE 4,9:PALETTE 5,38
40 HCLS 0:HCOLOR 1
50 HPRINT (12,1),"CARTS SOLD"
60 HLINE (40,20)-(40,160),PSET
70 HLINE -(300,160),PSET
80 FOR I=0 TO 4
90 READ M$,V
100 X=56+I*50:Y=160-V
110 HCOLOR 2+(I AND 3)
120 HLINE (X,Y)-(X+30,159),PSET,BF
130 HCOLOR 1
140 HPRINT (X/8,21),M$
150 HPRINT (X/8,INT(Y/8)-1),V
160 NEXT I
170 GOTO 170
180 DATA JAN,45,FEB,80,MAR,62,APR,110,MAY,125
''', pic=True, secs=16)

ex("hat", '''
10 POKE 65497,0
20 HSCREEN 4:PALETTE RGB:HCLS 0:HCOLOR 1
30 PALETTE 0,0:PALETTE 1,18
50 FOR Z=60 TO -60 STEP -6
60 F=0
70 FOR X=-96 TO 96 STEP 3
80 R=SQR(X*X+Z*Z*2.6)/13
90 IF R=0 THEN H=1 ELSE H=SIN(R)/R
100 A=320+X*2.6+Z*.9:B=112-Z*.7-H*78
110 IF F=1 THEN HLINE -(A,B),PSET ELSE HSET (A,B):HLINE (A,B)-(A,B),PSET
120 F=1:NEXT X,Z
130 GOTO 130
''', pic=True, secs=110)

ex("ship", '''
10 HSCREEN 2:PALETTE RGB:PALETTE 0,0
20 PALETTE 1,63:PALETTE 2,36:PALETTE 3,27
30 S$="U20E8F8D20L16BR3BU4U8R10D8L10"
40 HCOLOR 1
50 HDRAW "BM40,170;S4;XS$;"
60 HDRAW "BM110,170;S8;C2;XS$;"
70 HDRAW "BM200,170;S16;C3;XS$;"
80 HDRAW "BM250,40;A1;S4;C1;XS$;"
90 GOTO 90
''', pic=True, secs=14)

ex("sprite", '''
10 POKE 65497,0
20 HSCREEN 2:PALETTE RGB:PALETTE 0,1
30 PALETTE 1,54:PALETTE 2,63
40 HBUFF 0,0:HBUFF 1,300:HBUFF 2,300
50 REM DRAW THE SAUCER ONCE, AND KEEP IT
60 HCIRCLE (15,12),14,1,.45:HPAINT (15,12),1,1
70 HCIRCLE (15,7),6,2:HPAINT (15,5),2,2
80 HGET (0,0)-(31,17),1
90 HCLS 0:HGET (0,0)-(31,17),2
100 HCOLOR 2:HPRINT (8,22),"HBUFF, HGET AND HPUT"
110 FOR X=0 TO 280 STEP 4
120 Y=70+INT(50*SIN(X/30))
130 HPUT (X,Y)-(X+31,Y+17),1,PSET
140 FOR D=1 TO 30:NEXT D
150 IF X<280 THEN HPUT (X,Y)-(X+31,Y+17),2,PSET
160 NEXT X
170 GOTO 170
''', pic=True, secs=30)

# ---- sound and sticks ------------------------------------------------------
ex("tune", '''
10 CLS:PRINT "ODE TO JOY"
20 A$="T3O3L4EEFGGFEDCCDE"
30 PLAY A$+"L4.EL8DL2D"
40 PLAY A$+"L4.DL8CL2C"
50 PRINT "FINE"
''', ["FINE"], secs=40)

ex("siren", '''
10 CLS:FOR N=1 TO 3
20 FOR T=100 TO 200 STEP 10:SOUND T,1:NEXT T
30 FOR T=200 TO 100 STEP -10:SOUND T,1:NEXT T
40 NEXT N:PRINT "ALL CLEAR"
''', ["ALL CLEAR"], secs=30)

ex("paint", '''
10 POKE 65497,0
20 HSCREEN 2:PALETTE RGB:PALETTE 0,0
30 PALETTE 8,63:HCLS 0:C=1
40 HPRINT (3,0),"STICK DRAWS  BUTTON 1 PEN  2 COLOR"
50 X=JOYSTK(0)*5:Y=JOYSTK(1)*3
60 IF BUTTON(0)=1 THEN HSET (X,Y,C):HSET (X+1,Y,C)
70 IF BUTTON(2)=1 THEN C=C+1:IF C=16 THEN C=1
80 HCOLOR C:HLINE (0,0)-(15,7),PSET,BF
90 GOTO 50
''', pic=True, secs=12)

# ---- disks -----------------------------------------------------------------
ex("phone", '''
10 CLS:OPEN "O",#1,"PHONE"
20 INPUT "NAME (ENTER TO STOP)";N$
30 IF N$="" THEN 70
40 INPUT "NUMBER";T$
50 WRITE #1,N$,T$
60 GOTO 20
70 CLOSE #1
80 PRINT "THE FILE HOLDS:"
90 OPEN "I",#1,"PHONE"
100 IF EOF(1) THEN 140
110 INPUT #1,N$,T$
120 PRINT N$;TAB(16);T$
130 GOTO 100
140 CLOSE #1
''', ["THE FILE HOLDS", "ADA             555-1815"], secs=30,
   keys="ADA\\r555-1815\\rGRACE\\r555-1906\\r\\r")

ex("stock", '''
10 CLS:OPEN "R",#1,"STOCK",24
20 FIELD #1,14 AS N$,5 AS Q$,5 AS P$
30 FOR I=1 TO 3
40 READ A$,Q,P
50 LSET N$=A$:LSET Q$=MKN$(Q):LSET P$=MKN$(P)
60 PUT #1,I
70 NEXT I
80 PRINT "RECORDS:";LOF(1)
90 REM CHANGE ONE RECORD WHERE IT LIES
100 GET #1,2:Q=CVN(Q$)-1
110 LSET Q$=MKN$(Q):PUT #1,2
120 FOR I=3 TO 1 STEP -1
130 GET #1,I:PRINT I;N$;CVN(Q$);CVN(P$)
140 NEXT I
150 CLOSE #1
160 DATA KEYBOARD,4,15,JOYSTICK,9,24.95,CABLE,30,6
''', ["RECORDS: 3", "JOYSTICK       8  24.95"], secs=24)

# ---- the memory past 64K ---------------------------------------------------
ex("bigarray", '''
10 CLS:PRINT "BEFORE:";MEM
20 DIM A(12000),B(12000),C(12000)
30 PRINT "AFTER 36003 NUMBERS:";MEM
40 FOR I=0 TO 12000 STEP 1000
50 A(I)=I:B(I)=I*2:C(I)=A(I)+B(I)
60 NEXT I
70 PRINT "C(12000) IS";C(12000)
''', ["C(12000) IS 36000"])

ex("primes", '''
10 CLS:POKE 65497,0
20 N=12000:DIM F(N)
30 PRINT "THE SIEVE, UP TO";N
40 FOR I=2 TO SQR(N)
50 IF F(I)=1 THEN 70
60 FOR J=I*I TO N STEP I:F(J)=1:NEXT J
70 NEXT I
80 C=0:FOR I=2 TO N
90 IF F(I)=0 THEN C=C+1:P=I
100 NEXT I
110 PRINT C;"PRIMES. THE LAST IS";P
120 POKE 65496,0
''', ["1438 PRIMES. THE LAST IS 11987"], secs=230)

ex("lpeek", '''
10 CLS:REM RAM BY ITS PHYSICAL ADDRESS
20 A=2000000
30 FOR I=0 TO 4:LPOKE A+I,I*I:NEXT I
40 FOR I=0 TO 4:PRINT LPEEK(A+I);:NEXT I
50 PRINT
60 REM THE TEXT SCREEN IS RAM TOO
70 S=56*8192+1024
80 PRINT "SCREEN STARTS WITH";LPEEK(S)
90 LPOKE S,42
''', ["0  1  4  9  16", "SCREEN STARTS WITH 96"])

ex("xfind", '''
10 CLS:REM IS THE EXTENDED MEMORY THERE?
20 POKE 65361,32:POKE 65362,32
30 X=PEEK(65363)
40 IF PEEK(65362)<>33 THEN 100
50 REM AND HOW MUCH OF IT?
60 POKE 65360,255
70 K=(PEEK(65360)+1)*64
80 PRINT "EXTENDED MEMORY:";K;"K"
90 END
100 PRINT "NO EXTENDED MEMORY"
''', ["EXTENDED MEMORY:"])

ex("xbyte", '''
10 CLS:POKE 65360,0:POKE 65361,0:POKE 65362,0
20 POKE 65363,42
30 POKE 65360,0:POKE 65361,0:POKE 65362,0
40 PRINT PEEK(65363)
''', ["42"])

ex("xrow", '''
10 CLS:POKE 65360,0:POKE 65361,0:POKE 65362,0
20 FOR I=1 TO 10:POKE 65363,I*I:NEXT I
30 POKE 65360,0:POKE 65361,0:POKE 65362,0
40 FOR I=1 TO 10:PRINT PEEK(65363);:NEXT I
''', ["1  4  9  16  25  36  49  64"])

ex("xaddr", '''
10 CLS:A=1000000:GOSUB 1000
20 POKE 65363,77
30 A=1000000:GOSUB 1000
40 PRINT "AT";A;"IS";PEEK(65363)
50 END
''' + SETADDR, ["AT 1000000 IS 77"])

ex("xnotes", '''
10 CLS:CLEAR 1000
20 PRINT "4096 NOTES IN EXTENDED MEMORY"
30 INPUT "NOTE NUMBER (0-4095)";N
40 LINE INPUT "TEXT (ENTER TO READ): ";M$
50 A=N*256:GOSUB 1000
60 IF M$<>"" THEN
70   POKE 65363,LEN(M$)
80   FOR I=1 TO LEN(M$)
90   POKE 65363,ASC(MID$(M$,I,1)):NEXT I
100  PRINT "KEPT"
110 ELSE
120  R$="":C=PEEK(65363)
130  IF C>0 THEN FOR I=1 TO C:R$=R$+CHR$(PEEK(65363)):NEXT I
140  PRINT "NOTE";N;"SAYS: ";R$
150 END IF
160 GOTO 30
''' + SETADDR, ["NOTE 7 SAYS: BUY MILK, EGGS"], secs=34,
   keys="7\\rBUY MILK, EGGS\\r\\w\\w7\\r\\r")

ex("xtable", '''
10 CLS:POKE 65497,0
20 REM 500 NUMBERS, FIVE BYTES EACH, EXACT
30 V=0:P=VARPTR(V)
40 A=0:GOSUB 1000
50 FOR I=0 TO 499
60 V=SQR(I):GOSUB 2000
70 NEXT I
80 INPUT "SQUARE ROOT OF (0-499)";I
90 A=I*5:GOSUB 1000:GOSUB 3000
100 PRINT "KEPT AS";V
110 GOTO 80
''' + SETADDR + '''
2000 REM V OUT, WHERE THE PORT IS POINTING
2010 FOR B=0 TO 4:POKE 65363,PEEK(P+B):NEXT B
2020 RETURN
3000 REM V BACK
3010 FOR B=0 TO 4:POKE P+B,PEEK(65363):NEXT B
3020 RETURN''', ["KEPT AS 1.41421356"], secs=60, wait=45, keys="2\\r")

SLIDE = open(os.path.join(EX, "slides.asm")).read()
ex("slides", '''
10 CLEAR 200,&H7EFF:POKE 65497,0
20 FOR I=&H7F00 TO &H7F3E
30 READ H$:POKE I,VAL("&H"+H$):NEXT I
40 HSCREEN 2:PALETTE RGB
50 REM DRAW FOUR PICTURES, KEEP EACH ONE
60 FOR N=0 TO 3
70 HCLS N+1:HCOLOR 15-N,N+1
80 FOR R=10 TO 90 STEP 10+N*5
90 HCIRCLE (160,96),R,8+N,.4+N*.2:NEXT R
100 HPRINT (16,1),"PICTURE"+STR$(N+1)
110 GOSUB 200:EXEC &H7F00
120 NEXT N
130 REM SHOW THEM OVER AND OVER
140 FOR N=0 TO 3
150 GOSUB 200:EXEC &H7F1D
160 FOR D=1 TO 400:NEXT D,N
170 GOTO 140
200 REM PICTURE N IS AT N*32768
210 POKE 65360,INT(N/2)
220 POKE 65361,(N AND 1)*128:POKE 65362,0
230 RETURN
300 DATA 34,01,1A,50,C6,30,F7,FF,A2,8E,40,00
310 DATA A6,80,B7,FF,53,8C,60,00,26,F6,5C,C1
320 DATA 34,26,EB,20,1B,34,01,1A,50,C6,30,F7
330 DATA FF,A2,8E,40,00,B6,FF,53,A7,80,8C,60
340 DATA 00,26,F6,5C,C1,34,26,EB,86,3A,B7,FF
350 DATA A2,35,81
''', pic=True, secs=60)

# ---- machine code ----------------------------------------------------------
ex("usr", '''
10 CLEAR 200,&H7EFF
20 FOR I=&H7F00 TO &H7F07
30 READ H$:POKE I,VAL("&H"+H$):NEXT I
40 DEF USR0=&H7F00
50 CLS:PRINT USR0(21);USR0(-100)
60 DATA BD,B3,ED,58,49,7E,B4,F4
''', ["42 -200"])

# ---- FujiNet ---------------------------------------------------------------
ex("fuji", '''
10 CLS:ON ERR GOTO 100
20 REM IS THERE A FUJINET DISK IN DRIVE 4?
30 F=FREE(4)
40 PRINT "DRIVE 4 HAS";F;"GRANULES FREE"
50 END
100 PRINT "NO DISK IN DRIVE 4 (ERROR";ERNO;")"
''', ["DRIVE 4 HAS 68"], fuji=True)

ex("score", '''
10 CLS:REM A HIGH SCORE KEPT ON THE NETWORK
20 ON ERR GOTO 200
30 OPEN "I",#1,"HISCORE.DAT:4"
40 INPUT #1,N$,S:CLOSE #1
50 PRINT "THE RECORD IS";S;"BY ";N$
60 GOTO 90
70 REM NO FILE YET
80 S=0:PRINT "NO RECORD YET"
90 INPUT "YOUR SCORE";P
100 IF P<=S THEN PRINT "NOT THIS TIME":END
110 INPUT "A NEW RECORD! YOUR NAME";N$
120 OPEN "O",#1,"HISCORE.DAT:4"
130 WRITE #1,N$,P:CLOSE #1
140 PRINT "SAVED ON DRIVE 4":END
200 IF ERNO=26 AND ERLIN=30 THEN 80
210 PRINT "ERROR";ERNO;"IN LINE";ERLIN
''', ["NO RECORD YET", "SAVED ON DRIVE 4"], fuji=True, keys="500\\rADA\\r", secs=24)


def asm_check():
    """slides.asm assembles to the DATA lines of the listing."""
    with tempfile.TemporaryDirectory() as t:
        o = os.path.join(t, "o")
        try:
            subprocess.run(["lwasm", "--format=raw", "-o", o, os.path.join(EX, "slides.asm")], check=True)
        except FileNotFoundError:
            return "lwasm not here: slides.asm not checked"
        code = open(o, "rb").read()
    data = ",".join(s.split("DATA ")[1] for s in L["slides"]["text"] if " DATA " in s)
    return "" if bytes.fromhex(data.replace(",", "")) == code else "slides.asm: not the DATA lines"


def run(name):
    e = L[name]
    with tempfile.TemporaryDirectory() as t:
        d = disk.blank()
        disk.put(d, name.upper(), "BAS", ("\r".join(e["text"]) + "\r").encode("ascii"), 0, True)
        dsk, ppm, fj = (os.path.join(t, x) for x in ("a.dsk", "a.ppm", "f.dsk"))
        open(dsk, "wb").write(d)
        a = [MINI, "-M", "2048", "-X", "-D", dsk, "-t", str(e["secs"] + 6), "-K", "3"]
        if e["fuji"]:
            open(fj, "wb").write(disk.blank())
            a += ["-B", fj]
        if e["pic"]:
            a += ["-o", ppm, "-g", os.path.join(BASIC, "..", "charrom.hex")]
        k = 'RUN "%s"\\r' % name.upper() + ("\\w" * e["wait"] + e["keys"] if e["keys"] else "")
        r = subprocess.run(a + ["-k", k, ROM], capture_output=True, text=True, timeout=280)
        rows = [x[1:].rsplit("|", 1)[0].rstrip() for x in r.stdout.split("\n") if x.startswith("|")]
        out = "\n".join(rows).strip("\n")
        bad = [w for w in e["want"] if w not in out]
        if re.search(r"\?[A-Z/0][A-Z0-9] ERROR", out):
            bad.append("an error")
        return name, bad, out, open(ppm, "rb").read() if e["pic"] else None


def main(argv):
    write = "--write" in argv
    names = [a for a in argv if not a.startswith("-")] or list(L)
    msg = asm_check()
    if msg:
        print(msg)
    bad, res = 0, {}
    with concurrent.futures.ThreadPoolExecutor(max(2, (os.cpu_count() or 4) // 2)) as p:
        for name, b, out, ppm in p.map(run, names):
            res[name] = (out, ppm)
            print(("FAIL %s: %s\n%s" % (name, b, out)) if b else "PASS " + name)
            bad += bool(b)
    print("%d passed, %d failed" % (len(names) - bad, bad))
    if msg.startswith("slides"):
        bad += 1
    if "-v" in argv:
        for n in names:
            print("== %s\n%s" % (n, res[n][0]))
    if write and not bad:
        os.makedirs(IMG, exist_ok=True)
        d = disk.blank()
        for n in L:
            text = "\n".join(L[n]["text"]) + "\n"
            open(os.path.join(EX, n.upper() + ".BAS"), "w").write(text)
            disk.put(d, n.upper(), "BAS", text.replace("\n", "\r").encode("ascii"), 0, True)
        open(os.path.join(EX, DISK), "wb").write(d)
        old = {}
        js = os.path.join(EX, "screens.json")
        if os.path.exists(js):
            old = json.load(open(js))
        for n in names:
            old[n] = res[n][0]
            if res[n][1]:
                with tempfile.NamedTemporaryFile(suffix=".ppm") as f:
                    f.write(res[n][1]); f.flush()
                    subprocess.run([sys.executable, os.path.join(HERE, "ppm2png.py"), f.name,
                                    os.path.join(IMG, n + ".png"), "2"], check=True)
        json.dump({k: old[k] for k in L if k in old}, open(js, "w"), indent=1)
        print("wrote the examples, their disk and the pictures")
    return bad


if __name__ == "__main__":
    sys.exit(1 if main(sys.argv[1:]) else 0)
