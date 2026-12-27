#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# gfxtests.sh: graphics drawn by Tandy's CoCo 2 ROMs with Disk BASIC (your
# own, in ../roms or $REFROMS) and by ours must be the same bytes in the
# PMODE pages.  The programs are the CoCo 3 suite's
# (../../coco3/basic/tools/gfxtests.sh) but for the HSCREEN's.  CIRCLE is
# left out: Extended BASIC draws a coarser polygon than this BASIC does.
here=$(cd "$(dirname "$0")" && pwd); export here
export REFROMS=${REFROMS:-$here/../../roms}
[ -f $REFROMS/disk11.rom ] || { echo "gfxtests: no ROMs in $REFROMS -- skipped"; exit 0; }
t0=$(mktemp -d); export t0; trap 'rm -rf $t0' EXIT
cat $REFROMS/extbas11.rom $REFROMS/bas13.rom > $t0/ref.rom
S=$here/../../../coco3/basic/tools/gfxtests.sh
P=$(sed -n "s/^P='\(.*\)'$/\1/p" $S)
# the first two lists in it: from "PMODE4,1:PCLS:", and from P
awk -v P="$P" '/<<.L.$/{n++; next} /^L$/{next} n==1{print "PMODE4,1:PCLS:" $0} n==2{print P $0} n>2{exit}' $S | grep -v '^while' > $t0/list
cat $here/gfxmore.txt >> $t0/list      # PAINT to the edges, and PUT every way
[ -n "$P" ] && [ $(wc -l < $t0/list) -ge 19 ] || { echo "gfxtests: the CoCo 3 suite has changed"; exit 1; }
one() {
  w=$(mktemp -d -p $t0); : > $w/a.dsk; : > $w/b.dsk; k=$(cat; echo x); k=${k%x}; k=${k%$'\n'}
  M="$here/../../basic/tools/cocomini -K 3 -t 25 -d 0E00:1800"
  $M -c $REFROMS/disk11.rom -D $w/a.dsk -k "$k\r" $t0/ref.rom 2>/dev/null | grep '^0e00:' > $w/a
  $M -c $here/../build/DSUPER.ROM -D $w/b.dsk -k "$k\r" $here/../build/COCOBAS.ROM 2>/dev/null | grep '^0e00:' > $w/b
  if [ -s $w/a ] && cmp -s $w/a $w/b; then
    # (a blank screen would match too: there must be something on it)
    if tr ' ' '\n' < $w/a | grep -qv '^00$\|^0e00:$'; then echo "PASS $k"; else echo "FAIL (nothing drawn) $k"; fi
  else echo "FAIL $k"; fi
}
export -f one
n=$(wc -l < $t0/list)
seq $n | xargs -P $(nproc) -I{} bash -c 'o=$(sed -n {}p $t0/list | one); echo "$o"' > $t0/log
grep ^FAIL $t0/log
echo "$(grep -c ^PASS $t0/log) passed, $(grep -c ^FAIL $t0/log) failed"
! grep -q ^FAIL $t0/log
