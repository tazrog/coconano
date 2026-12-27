#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# disktests.sh -- the disk system on cocomini3's WD1793 (-D), each check a
# run whose screen must show what it says.  Then, if you have them (they
# are not in the repository): Tandy's CoCo 3 ROM and Disk BASIC 2.1 in
# ../roms read the disk this BASIC wrote, and this BASIC reads one Disk
# BASIC wrote -- the two must agree on every file.
here=$(cd "$(dirname "$0")" && pwd); cd "$here/.."
t=$(mktemp -d); trap 'rm -rf $t' EXIT
pass=0; fail=0
run() {        # run NAME ROM CART DISK[,DISK1] SECS KEYS EXPECTED...
  local n=$1 rom=$2 cart=$3 dsk=$4 secs=$5 keys=$6; shift 6
  local d ds=(); for d in ${dsk//,/ }; do ds+=(-D "$d"); done
  local copt=(); [ -n "$cart" ] && copt=(-c "$cart")
  local out; out=$(timeout 300 tools/cocomini3 -K 3 "${copt[@]}" "${ds[@]}" "${XOPT[@]}" -t "$secs" -k "$keys" "$rom" 2>/dev/null)
  for e in "$@"; do
    if ! grep -qF -- "$e" <<<"$out"; then
      fail=$((fail+1)); echo "FAIL $n: no \"$e\""; echo "$out" | grep -v '^|  *|$' | sed 's/^/    /'; return
    fi
  done
  pass=$((pass+1)); echo "PASS $n"
}
NB=build/scnbasic.rom; ND=""; D=$t/a.dsk; XOPT=()
REF=../roms/coco3.rom; DECB=../roms/Disk21.bin
W='\w\w\w'
WI=$(printf '\\w%.0s' $(seq 1 25))     # after DSKINI: a real format takes a while
run start $NB "$ND" $D 5 '' 'SUPER COCO NANO BASIC'
# a big array before any RUN, NEW or CLEAR; the last two errors in the table
run dimfirst $NB "$ND" $D 30 'DIM A(12000)\r\w\w\wA(12000)=7:PRINT A(12000);"FAR"\r' '| 7 FAR'
run errhrhp $NB "$ND" $D 10 'HSET(1,1)\rLOCATE 1,1\r' '?HR ERROR' '?HP ERROR'
run dskini $NB "$ND" $D 40 "DSKINI 0\r$WI"'PRINT FREE(0)\r' '| 68 '
run save $NB "$ND" $D 60 '10 PRINT "HI THERE"\r20 FOR I=1 TO 3:PRINT I:NEXT\rSAVE "PROG"\r'"$W"'SAVE "PROGA",A\r'"$W"'DIR\r' \
    'PROG     BAS  0 B 1' 'PROGA    BAS  0 A 1'
run load $NB "$ND" $D 60 'LOAD "PROG"\r'"$W"'LIST\r' '20 FOR I=1 TO 3:PRINT I:NEXT'
run loadr $NB "$ND" $D 60 'LOAD "PROGA",R\r'"$W" '| 3 '
run runname $NB "$ND" $D 60 'RUN "PROG"\r'"$W" 'HI THERE'
run files $NB "$ND" $D 300 'NEW\r10 OPEN "O",#1,"NAMES"\r20 FOR I=1 TO 300:WRITE #1,"PERSON"+STR$(I),I*I:NEXT\r30 PRINT #1,"THE END":CLOSE #1\r40 OPEN "I",#1,"NAMES":OPEN "O",#2,"COPY"\r50 FOR N=1 TO 300:INPUT #1,A$,B:PRINT #2,A$:NEXT:PRINT A$;B\r60 LINE INPUT #1,L$:PRINT L$;EOF(1):CLOSE\r70 OPEN "I",#2,"COPY":C=0\r80 IF EOF(2) THEN 90 ELSE LINE INPUT #2,L$:C=C+1:GOTO 80\r90 CLOSE #2:PRINT C;L$\rRUN\r' \
    'PERSON 300 90000' 'THE END-1' '300 PERSON 300'
run savem $NB "$ND" $D 120 'CLEAR 200,&H3FFF\r10 FOR I=0 TO 6:READ B:POKE &H4000+I,B:NEXT:DATA 134,42,183,4,0,57,0\rRUN\rSAVEM "STAR",&H4000,&H4006,&H4000\r'"$W"'FOR I=0 TO 6:POKE &H4000+I,0:NEXT:LOADM "STAR"\r'"$W"'CLS:PRINT PEEK(&H4001):EXEC\r' '*42'
run rename $NB "$ND" $D 60 'RENAME "PROGA" TO "TEXT"\r'"$W"'KILL "PROG"\r'"$W"'DIR\r' 'TEXT     BAS  0 A 1' 'NAMES    DAT  1 A 3'
run errors $NB "$ND" $D 60 'LOAD "NOSUCH"\r\w\wOPEN "I",#3,"X"\r\w\wKILL ""\r' '?NE ERROR' '?FN ERROR'
# DIR's sizes and patterns, COPY, and patterns in KILL: on a disk of their
# own, C, with E as drive 1
C=$t/c.dsk; E=$t/e.dsk
run dirsize $NB "$ND" $C,$E 90 "DSKINI0\r$WI"'DSKINI1\r'"$WI"'10 PRINT "HI THERE"\rSAVE "PROG"\r'"$W"'SAVE "PART",A\r'"$W"'OPEN "O",#1,"T":PRINT #1,"ABC":CLOSE\r'"$W"'CLS:DIR\r' \
    'PROG     BAS  0 B 1       22' 'PART     BAS  0 A 1       20' 'T        DAT  1 A 1        4' '65 GRANULES FREE (149760 BYTES)'
run dirpat $NB "$ND" $C,$E 60 'DIR "P*"\r'"$W"'DIR "*.DAT"\r' 'PROG     BAS' 'PART     BAS' 'T        DAT'
run dirnone $NB "$ND" $C,$E 60 'DIR "Q*"\r' '65 GRANULES FREE'
run copy $NB "$ND" $C,$E 60 'COPY "PROG" TO "PROG2"\r'"$W"'RUN "PROG2"\r' 'HI THERE'
run copyself $NB "$ND" $C,$E 60 'COPY "PROG" TO "PROG.BAS"\r' '?AE ERROR'
run copywild $NB "$ND" $C,$E 90 'COPY "P*.BAS" TO "*.BAK"\r'"$W"'DIR "*.BAK"\r' 'PROG.BAS' 'PART.BAS' 'PROG2.BAS' \
    'PROG     BAK  0 B 1       22' 'PART     BAK  0 A 1       20' 'PROG2    BAK  0 B 1       22'
run killwild $NB "$ND" $C,$E 90 'KILL "*.BAK"\r'"$W"'KILL "*.BAK"\r'"$W"'DIR "*.BAK"\r' 'PART.BAK' 'PROG2.BAK' '?NE ERROR' '64 GRANULES FREE'
run copydrive $NB "$ND" $C,$E 90 'COPY "*.*" TO ":1"\r'"$W"'DRIVE 1\rCOPY "T.DAT" TO "U"\r'"$W"'10 OPEN "I",#1,"U":INPUT #1,A$:PRINT A$;EOF(1):CLOSE\rRUN\rDIR\r' \
    'ABC-1' 'PROG2    BAS  0 B 1       22' 'U        DAT  1 A 1        4' '63 GRANULES FREE'
# another disk in the drive since its FAT was last read (?FD if it is trusted)
X0=$t/x0.dsk; X1=$t/x1.dsk
L=$(printf '%d REM 0123456789012345678901234567890123456789012345678901234567890\\r' 10 20 30 40 50 60)
run diskswap $NB "$ND" $X0,$X1 160 "DSKINI0\r$WI"'DSKINI1\r'"$WI"'10 REM\rSAVE "A"\r'"$W""NEW\r$L"'70 PRINT "ALL"+" HERE"\rSAVE "LONG:1"\r'"$W"'LOAD "A"\r'"$W"'BACKUP 1 TO 0\r'"$WI$WI"'CLS:RUN "LONG"\r' 'ALL HERE'
run copynone $NB "$ND" $C,$E 60 'COPY "Q*" TO ":1"\r' '?NE ERROR'
run more $NB "$ND" $C,$E 120 'FOR I=1 TO 20:OPEN "O",#1,"F"+MID$(STR$(I),2):CLOSE:NEXT\r'"$W"'CLS:DIR\r' 'MORE...'
run morekey $NB "$ND" $C,$E 120 'CLS:DIR\r'"$W"'\w\w\w\w \w\w\w' 'F20      DAT' '44 GRANULES FREE'
run morebrk $NB "$ND" $C,$E 120 'CLS:DIR\r'"$W"'\w\w\w\w\x03\w\w\w' 'BREAK'
# random files: OPEN "R", FIELD, LSET/RSET, PUT/GET, CVN/MKN$, LOC/LOF, as
# Disk BASIC has them (LOC the next record, a GET past LOF ?IE)
R=$t/r.dsk
run random $NB "$ND" $R 150 "DSKINI0\r$WI"'10 OPEN "R",#1,"RND",20:FIELD #1,10 AS A$,5 AS B$\r20 PRINT LOF(1);LOC(1)\r30 LSET A$="HELLO":LSET B$=MKN$(3.5):PUT #1,3\r40 PRINT LOF(1);LOC(1)\r50 RSET A$="X":PUT #1\r60 GET #1,3:PRINT A$;CVN(B$);LOC(1)\r70 GET #1,4:PRINT "<";A$;">":GET #1,9\rCLS:RUN\r' \
    '| 0  1 ' '| 3  4 ' 'HELLO      3.5  4' '<         X>' '?IE ERROR IN 70'
run disk-io $NB "$ND" $R 90 '5 CLEAR 1000\r10 DSKI$ 0,17,3,A$,B$:PRINT LEFT$(A$,3);LEN(A$);LEN(B$)\r20 DSKO$ 0,1,1,"ABC","D":DSKI$ 0,1,1,C$,D$:PRINT LEFT$(C$,4)="ABC"+CHR$(0);ASC(D$)\rCLS:RUN\r' \
    'RND 128  128' '-1  68'
# Drives 4-7: a FujiNet's slots over DriveWire on the FujiNet Fast edition's
# Becker port (-B, cocomini3's DriveWire server; F is its slot 0).  The SD
# card's drive 0 is S.
F=$t/f.dsk; S=$t/s.dsk
XOPT=(-B $F)
run fn-dskini $NB "$ND" $S 40 "DSKINI0\r$WI"'DSKINI 4\r'"$W"'PRINT FREE(4)\r' '| 68 '
run fn-save $NB "$ND" $S 60 '10 PRINT "FROM FUJINET"\rSAVE "PROG:4"\r'"$W"'DIR 4\r' 'PROG     BAS  0 B 1' '67 GRANULES FREE'
run fn-load $NB "$ND" $S 60 'LOAD "PROG:4"\r'"$W"'LIST\r' '10 PRINT "FROM FUJINET"'
run fn-copy $NB "$ND" $S 90 'COPY "PROG:4" TO "PROG:0"\r'"$W"'RUN "PROG:0"\r'"$W"'DIR 0\r' 'FROM FUJINET' 'PROG     BAS  0 B 1'
run fn-drive $NB "$ND" $S 60 'DRIVE 4\rRUN "PROG"\r'"$W" 'FROM FUJINET'
run fn-dski $NB "$ND" $S 90 '5 CLEAR 1000\r10 DSKO$ 4,1,1,"ABC","D":DSKI$ 4,1,1,C$,D$:PRINT LEFT$(C$,3);ASC(D$)\rCLS:RUN\r' 'ABC 68'
# a boot track whose program puts a "*" at the top left of the screen
run fn-dos $NB "$ND" $S 90 '5 CLEAR 1000\r10 A$="OS"+CHR$(134)+CHR$(42)+CHR$(183)+CHR$(4)+CHR$(0)+CHR$(32)+CHR$(254)\r20 DSKO$ 4,34,1,A$,""\rCLS:RUN\r'"$W"'CLS:DOS 4\r'"$W" '|*'
# RUNM; and DOS n on a disk with no boot track: its AUTOEXEC.BAS, with DRIVE n.
# Then a program that works the link itself through HDB-DOS's vectors at
# $D93F and $D941, as FujiNet's own do: READEX of sector 0 of the first slot,
# the DWRead's flags (Z: 4 of 5) and the checksum it returns.
G=$t/g.dsk; XOPT=(-B $G)
run fn-runm $NB "$ND" $S 90 'DSKINI 4\r'"$W"'10 FOR I=0 TO 5:READ B:POKE &H4000+I,B:NEXT:DATA 134,42,183,4,0,57\rCLEAR 200,&H3FFF\rRUN\rSAVEM "STAR:4",&H4000,&H4005,&H4000\r'"$W"'POKE &H4000,57:CLS:PRINT " ":RUNM "STAR:4"\r'"$W" '|*'
run fn-noauto $NB "$ND" $S 60 'DOS 4\r'"$W"'PRINT PEEK(&HF1);"SAME"\r' '| 0 SAME'
run fn-auto $NB "$ND" $S 90 'NEW\r10 PRINT "AUTO";PEEK(&HF1)\rSAVE "AUTOEXEC:4"\r'"$W"'CLS:DOS 4\r'"$W" 'AUTO 0'
run fn-vectors $NB "$ND" $S 120 '5 CLEAR 200,&H3FFF\r10 FOR I=0 TO 32:READ A$:POKE &H4000+I,VAL("&H"+A$):NEXT\r20 DATA 8E,40,21,10,8E,0,5,AD,9F,D9,41,8E,41,0,10,8E,1,0,AD,9F,D9,3F,1F,A8,B7,40,30,10,BF,40,31,39,0\r30 DATA D2,0,0,0,0\r40 FOR I=0 TO 4:READ A$:POKE &H4021+I,VAL("&H"+A$):NEXT\r50 A$=STRING$(128,1):DSKO$ 4,0,1,A$,A$\r60 EXEC &H4000:PRINT PEEK(&H4030) AND 5;PEEK(&H4031)*256+PEEK(&H4032);PEEK(&H41FF)\rCLS:RUN\r'"$W" '| 4  256  1'
# (both in $D800-$DFFF, as HDB-DOS's are: programs look)
run fn-vecrange $NB "$ND" $S 30 'PRINT PEEK(&HD93F);PEEK(&HD941)\r' '| 217  217'
# DRIVE ON: 0-3 the FujiNet's slots (H is slot 1) and 4-7 the same; DRIVE OFF,
# the SD card's again; DRIVE #n; and after DOS 4 it outlives a cold start.
# Then DSKCON as an HDB-DOS program asks: the slot at $0151, drive 0.
H=$t/h.dsk; cp $G $H; XOPT=(-B $G -B $H)
run fn-on $NB "$ND" $S 120 'NEW\r10 PRINT "SLOT ONE"\rSAVE "ONE:5"\r'"$W"'DRIVE ON\rRUN "ONE:1"\r'"$W"'DRIVE OFF\rDIR 1\r'"$W" 'SLOT ONE' '?IO ERROR'
run fn-number $NB "$ND" $S 60 'DRIVE #1\rRUN "ONE"\r'"$W"'PRINT PEEK(&HF1)\r' 'SLOT ONE' '| 5 '
run fn-keep $NB "$ND" $S 120 'DOS 4\r'"$W"'POKE &H71,0:EXEC &H8C1B\r\w\w\w\w\w\wRUN "ONE:1"\r'"$W" 'SLOT ONE'
run fn-unit $NB "$ND" $S 120 'DRIVE ON\r5 CLEAR 200,&H3FFF\r10 A$=STRING$(128,7):DSKO$ 1,0,1,A$,A$\r20 POKE &H4000,&HAD:POKE &H4001,&H9F:POKE &H4002,&HC0:POKE &H4003,4:POKE &H4004,57\r30 POKE &HEA,2:POKE &HEB,0:POKE &HEC,0:POKE &HED,1:POKE &HEE,&H41:POKE &HEF,0:POKE &H151,1\r40 EXEC &H4000:PRINT PEEK(&HF0);PEEK(&H4100);PEEK(&HEB)\rCLS:RUN\r'"$W" '| 0  7  0'
# the same from a program LOADMed from the FujiNet, with 0-3 the SD card's; and
# one LOADMed from the SD card has the SD card
M='5 CLEAR 200,&H3FFF\r20 POKE &H4000,&HAD:POKE &H4001,&H9F:POKE &H4002,&HC0:POKE &H4003,4:POKE &H4004,57\r30 SAVEM "RD:4",&H4000,&H4004,&H4000:SAVEM "RD:0",&H4000,&H4004,&H4000\r'
L='POKE &HEA,2:POKE &HEB,0:POKE &HEC,0:POKE &HED,1:POKE &HEE,&H41:POKE &HEF,0:POKE &H151,1:EXEC &H4000'
run fn-loadm $NB "$ND" $S 200 'DSKO$ 0,0,1,"SD",""\r'"${M}RUN\r$W"'NEW\r10 LOADM "RD:4"\r20 '"$L"'\r30 PRINT PEEK(&H4100)\r40 LOADM "RD:0"\r50 '"$L"'\r60 PRINT CHR$(PEEK(&H4100))\rCLS:RUN\r'"$W" '| 7 ' '|S '
# DRIVE OFF ends that: the SD card's again
run fn-loadmoff $NB "$ND" $S 200 'DSKO$ 0,0,1,"SD",""\r'"${M}RUN\r$W"'NEW\r10 LOADM "RD:4"\r20 DRIVE OFF\r30 '"$L"'\r60 PRINT CHR$(PEEK(&H4100))\rCLS:RUN\r'"$W" '|S '
XOPT=()
run fn-onnone $NB "$ND" $S 30 'DRIVE ON\r' '?IO ERROR'
XOPT=(-B $F)
COCOMINI_DWFAIL=2 run fn-retry $NB "$ND" $S 60 'RUN "PROG:4"\r'"$W" 'FROM FUJINET'
run fn-empty $NB "$ND" $S 60 'DIR 5\r'"$W" '?IO ERROR'
run fn-range $NB "$ND" $S 30 'DIR 8\r' '?FC ERROR'
XOPT=()
run fn-none $NB "$ND" $S 30 'DIR 4\r' '?IO ERROR'

if [ -f $REF ] && [ -f $DECB ]; then
  run decb-dir $REF $DECB $D 60 'DIR\r' 'TEXT     BAS  0 A 1' 'NAMES    DAT  1 A 3' 'STAR     BIN  2 B 1'
  run decb-load $REF $DECB $D 120 'LOAD "TEXT"\r'"$W"'LIST\r' '20 FOR I=1 TO 3:PRINT I:NEXT'
  run decb-loadm $REF $DECB $D 120 'CLEAR 200,&H3FFF\rLOADM "STAR"\r'"$W"'CLS:PRINT PEEK(&H4001):EXEC\r' '*42'
  run decb-data $REF $DECB $D 120 'NEW\r10 OPEN "I",#1,"NAMES":FOR I=1 TO 300:INPUT #1,A$,B:NEXT:PRINT A$;B:CLOSE\rRUN\r' 'PERSON 300 90000'
  D2=$t/b.dsk
  run decb-writes $REF $DECB $D2 160 'DSKINI0\r'"$WI"'10 PRINT "FROM DECB"\rSAVE "D1"\r'"$W"'SAVE "D2",A\r'"$W"'OPEN "O",#1,"DD":PRINT #1,"HELLO",42:CLOSE\r'"$W" 'OK'
  run decb-copied $REF $DECB $E 120 'DIR\r'"$W"'LOAD "PROG2"\r'"$W"'RUN\r' 'PROG2    BAS  0 B' 'HI THERE'
  run nanodos-reads $NB "$ND" $D2 120 'LOAD "D1"\r'"$W"'RUN\rLOAD "D2"\r'"$W"'RUN\r10 OPEN "I",#1,"DD":LINE INPUT #1,L$:PRINT L$:CLOSE\rRUN\rDIR\r' \
      'D1       BAS  0 B 1' 'FROM DECB' 'HELLO            42'
else
  echo "(no ../roms/coco3.rom and Disk21.bin: the checks against Disk BASIC are skipped)"
fi
echo "$pass passed, $fail failed"
[ $fail = 0 ]
