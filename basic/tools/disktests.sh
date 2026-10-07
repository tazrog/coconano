#!/bin/bash
# disktests.sh -- NANO DOS on cocomini's WD1793 (-D), each check a run whose
# screen must show what it says.  Then, if you have them (they are not in the
# repository): Tandy's Disk Extended Color BASIC 1.1 as build/disk11.rom, with
# Microsoft's ROMs as build/ref16k.rom, reads the disk NANO DOS wrote, and
# NANO DOS reads one it wrote -- the two must agree on every file.
here=$(cd "$(dirname "$0")" && pwd); cd "$here/.."
t=$(mktemp -d); trap 'rm -rf $t' EXIT
pass=0; fail=0
run() {        # run NAME ROM CART DISK[,DISK1] SECS KEYS EXPECTED...
  local n=$1 rom=$2 cart=$3 dsk=$4 secs=$5 keys=$6; shift 6
  local d ds=(); for d in ${dsk//,/ }; do ds+=(-D "$d"); done
  local out; out=$(timeout 300 tools/cocomini -X -c "$cart" "${ds[@]}" -t "$secs" -k "$keys" "$rom" 2>/dev/null)
  for e in "$@"; do
    if ! grep -qF -- "$e" <<<"$out"; then
      fail=$((fail+1)); echo "FAIL $n: no \"$e\""; echo "$out" | grep -v '^|  *|$' | sed 's/^/    /'; return
    fi
  done
  pass=$((pass+1)); echo "PASS $n"
}
NB=build/nanobasic.rom; ND=build/disknano.rom; D=$t/a.dsk
W='\w\w\w'
run start $NB $ND $D 5 '' 'NANO DOS 1.0'
run dskini $NB $ND $D 40 "DSKINI 0\r$W"'PRINT FREE(0)\r' '| 68 '
run save $NB $ND $D 60 '10 PRINT "HI THERE"\r20 FOR I=1 TO 3:PRINT I:NEXT\rSAVE "PROG"\r'"$W"'SAVE "PROGA",A\r'"$W"'DIR\r' \
    'PROG     BAS  0 B 1' 'PROGA    BAS  0 A 1'
run load $NB $ND $D 60 'LOAD "PROG"\r'"$W"'LIST\r' '20 FOR I=1 TO 3:PRINT I:NEXT'
run loadr $NB $ND $D 60 'LOAD "PROGA",R\r'"$W" '| 3 '
run runname $NB $ND $D 60 'RUN "PROG"\r'"$W" 'HI THERE'
run files $NB $ND $D 300 'NEW\r10 OPEN "O",#1,"NAMES"\r20 FOR I=1 TO 300:WRITE #1,"PERSON"+STR$(I),I*I:NEXT\r30 PRINT #1,"THE END":CLOSE #1\r40 OPEN "I",#1,"NAMES":OPEN "O",#2,"COPY"\r50 FOR N=1 TO 300:INPUT #1,A$,B:PRINT #2,A$:NEXT:PRINT A$;B\r60 LINE INPUT #1,L$:PRINT L$;EOF(1):CLOSE\r70 OPEN "I",#2,"COPY":C=0\r80 WHILE NOT EOF(2):LINE INPUT #2,L$:C=C+1:LOOP:CLOSE #2:PRINT C;L$\rRUN\r' \
    'PERSON 300 90000' 'THE END-1' '300 PERSON 300'
run savem $NB $ND $D 120 'CLEAR 200,&H3FFF\r10 FOR I=0 TO 6:READ B:POKE &H4000+I,B:NEXT:DATA 134,42,183,4,0,57,0\rRUN\rSAVEM "STAR",&H4000,&H4006,&H4000\r'"$W"'FOR I=0 TO 6:POKE &H4000+I,0:NEXT:LOADM "STAR"\r'"$W"'CLS:PRINT PEEK(&H4001):EXEC\r' '*42'
run rename $NB $ND $D 60 'RENAME "PROGA" TO "TEXT"\r'"$W"'KILL "PROG"\r'"$W"'DIR\r' 'TEXT     BAS  0 A 1' 'NAMES    DAT  1 A 3'
run errors $NB $ND $D 60 'LOAD "NOSUCH"\r\w\wOPEN "I",#3,"X"\r\w\wKILL ""\r' '?NE ERROR' '?FN ERROR'
# DIR's sizes and patterns, COPY, and patterns in KILL: on a disk of their
# own, C, with E as drive 1
C=$t/c.dsk; E=$t/e.dsk
run dirsize $NB $ND $C,$E 90 "DSKINI0\r$W"'DSKINI1\r'"$W"'10 PRINT "HI THERE"\rSAVE "PROG"\r'"$W"'SAVE "PART",A\r'"$W"'OPEN "O",#1,"T":PRINT #1,"ABC":CLOSE\r'"$W"'CLS:DIR\r' \
    'PROG     BAS  0 B 1       22' 'PART     BAS  0 A 1       20' 'T        DAT  1 A 1        4' '65 GRANULES FREE (149760 BYTES)'
run dirpat $NB $ND $C,$E 60 'DIR "P*"\r'"$W"'DIR "*.DAT"\r' 'PROG     BAS' 'PART     BAS' 'T        DAT'
run dirnone $NB $ND $C,$E 60 'DIR "Q*"\r' '65 GRANULES FREE'
run copy $NB $ND $C,$E 60 'COPY "PROG" TO "PROG2"\r'"$W"'RUN "PROG2"\r' 'HI THERE'
run copyself $NB $ND $C,$E 60 'COPY "PROG" TO "PROG.BAS"\r' '?AE ERROR'
run copywild $NB $ND $C,$E 90 'COPY "P*.BAS" TO "*.BAK"\r'"$W"'DIR "*.BAK"\r' 'PROG.BAS' 'PART.BAS' 'PROG2.BAS' \
    'PROG     BAK  0 B 1       22' 'PART     BAK  0 A 1       20' 'PROG2    BAK  0 B 1       22'
run killwild $NB $ND $C,$E 90 'KILL "*.BAK"\r'"$W"'KILL "*.BAK"\r'"$W"'DIR "*.BAK"\r' 'PART.BAK' 'PROG2.BAK' '?NE ERROR' '64 GRANULES FREE'
run copydrive $NB $ND $C,$E 90 'COPY "*.*" TO ":1"\r'"$W"'DRIVE 1\rCOPY "T.DAT" TO "U"\r'"$W"'10 OPEN "I",#1,"U":INPUT #1,A$:PRINT A$;EOF(1):CLOSE\rRUN\rDIR\r' \
    'ABC-1' 'PROG2    BAS  0 B 1       22' 'U        DAT  1 A 1        4' '63 GRANULES FREE'
run copynone $NB $ND $C,$E 60 'COPY "Q*" TO ":1"\r' '?NE ERROR'
run more $NB $ND $C,$E 120 'FOR I=1 TO 20:OPEN "O",#1,"F"+MID$(STR$(I),2):CLOSE:NEXT\r'"$W"'CLS:DIR\r' 'MORE...'
run morekey $NB $ND $C,$E 120 'CLS:DIR\r'"$W"'\w\w\w\w \w\w\w' 'F20      DAT' '44 GRANULES FREE'
run morebrk $NB $ND $C,$E 120 'CLS:DIR\r'"$W"'\w\w\w\w\x03\w\w\w' 'BREAK'
# a cold start on RAM that still holds the last program's leftovers: TRON's
# flag was never cleared, and every program after it was traced ([10]HI)
run coldstart $NB $ND $D 30 'POKE &HAF,255:POKE 113,0:EXEC PEEK(&HBFFE)*256+PEEK(&HBFFF)\r\w\w\w10 PRINT "HI"\rRUN\r' '|HI '
# graphics under NANO DOS: the SAM shows a screen only from a multiple of
# 512 bytes, so the page it is told to show must be the page BASIC drew on
# (with the pages at $0D00 it showed from $0C00: the bottom half on top)
gv=$(timeout 120 tools/cocomini -X -V -S -c $ND -D $D -t 12 -d 00CB:2 \
     -k '10 SCREEN 4,0,2:FOR I=1 TO 3:FLIP:NEXT\r20 GOTO 20\rRUN\r' $NB 2>&1)
sam=$(grep '^sam V=4' <<<"$gv" | tail -1 | sed 's/.*F=\$//')
view=$(grep '^00cb:' <<<"$gv" | awk '{print $2 $3}')
if [ -n "$sam" ] && [ "$sam" = "$view" ]; then pass=$((pass+1)); echo "PASS graphics (SAM and BASIC both at \$$sam)"
else fail=$((fail+1)); echo "FAIL graphics: the SAM shows \$$sam, BASIC drew at \$$view"; fi
if [ -f build/disk11.rom ] && [ -f build/ref16k.rom ]; then
  run decb-dir build/ref16k.rom build/disk11.rom $D 60 'DIR\r' 'TEXT     BAS  0 A 1' 'NAMES    DAT  1 A 3' 'STAR     BIN  2 B 1'
  run decb-load build/ref16k.rom build/disk11.rom $D 120 'LOAD "TEXT"\r'"$W"'LIST\r' '20 FOR I=1 TO 3:PRINT I:NEXT'
  run decb-loadm build/ref16k.rom build/disk11.rom $D 120 'CLEAR 200,&H3FFF\rLOADM "STAR"\r'"$W"'CLS:PRINT PEEK(&H4001):EXEC\r' '*42'
  run decb-data build/ref16k.rom build/disk11.rom $D 120 'NEW\r10 OPEN "I",#1,"NAMES":FOR I=1 TO 300:INPUT #1,A$,B:NEXT:PRINT A$;B:CLOSE\rRUN\r' 'PERSON 300 90000'
  D2=$t/b.dsk
  run decb-writes build/ref16k.rom build/disk11.rom $D2 160 'DSKINI0\r'"$(printf '\\w%.0s' $(seq 1 40))"'10 PRINT "FROM DECB"\rSAVE "D1"\r'"$W"'SAVE "D2",A\r'"$W"'OPEN "O",#1,"DD":PRINT #1,"HELLO",42:CLOSE\r'"$W" 'OK'
  run decb-copied build/ref16k.rom build/disk11.rom $E 120 'DIR\r'"$W"'LOAD "PROG2"\r'"$W"'RUN\r' 'PROG2    BAS  0 B' 'HI THERE'
  run nanodos-reads $NB $ND $D2 120 'LOAD "D1"\r'"$W"'RUN\rLOAD "D2"\r'"$W"'RUN\r10 OPEN "I",#1,"DD":LINE INPUT #1,L$:PRINT L$:CLOSE\rRUN\rDIR\r' \
      'D1       BAS  0 B 1' 'FROM DECB' 'HELLO            42'
else
  echo "(no build/disk11.rom and build/ref16k.rom: the checks against Disk BASIC are skipped)"
fi
echo "$pass passed, $fail failed"
[ $fail = 0 ]
