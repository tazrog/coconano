#!/bin/bash
# tapeprint.sh -- PRINT #-1 must write the same bytes as Microsoft's ROM
# (each item and its CR, so INPUT #-1 reads it back).  Writes one data file
# with each ROM and compares the data blocks.
here=$(dirname "$0"); t=$(mktemp -d); trap 'rm -rf $t' EXIT
prog='CLS\r10 OPEN "O",#-1,"X"\r20 PRINT #-1,1;2;"A";"B",3\r30 PRINT #-1,"C";\r40 PRINT #-1,-5,"D"\r50 PRINT #-1,TAB(5);"E"\r60 PRINT #-1\r70 PRINT #-1,"L";CHR$(13);"M",\r80 PRINT #-1,1.5;-2,"G"+"H";\r90 CLOSE #-1\rRUN\r'
dec='import sys
d=open(sys.argv[1],"rb").read(); i=0
while i<len(d):
    if d[i]==0x3C and i+2<len(d):
        t,l=d[i+1],d[i+2]
        if t==1: print(repr(d[i+3:i+3+l]))
        i+=3+l+2
    else: i+=1'
for r in ref16k nanobasic; do
  timeout 200 "$here/cocomini" -t 70 -W $t/$r.cas -k "$prog" "$here/../build/$r.rom" >/dev/null 2>&1
  python3 -c "$dec" $t/$r.cas > $t/$r.txt
done
if [ -s $t/ref16k.txt ] && cmp -s $t/ref16k.txt $t/nanobasic.txt; then echo "PASS tapeprint"
else echo "FAIL tapeprint"; diff $t/ref16k.txt $t/nanobasic.txt; exit 1; fi
