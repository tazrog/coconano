#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# runtests.sh [NAME...]: the CoCo 3 BASIC's tests (../../coco3/basic/tests)
# typed into Tandy's CoCo 2 ROMs (your own bas13.rom, extbas11.rom and
# disk11.rom in ../roms, or $REFROMS; they are not in the repository) and
# into ours, on ../basic/tools/cocomini: the screens must match.  What only
# this BASIC has (a "#GOLD" test, ON ERR, ON BRK) is matched against its
# CoCo 3 build instead, on cocomini3.  All of them once more with the
# extended memory there, which must change nothing.
here=$(cd "$(dirname "$0")" && pwd); export here
export REFROMS=${REFROMS:-$here/../../roms} CC3=$here/../../../coco3/basic
MINI=$here/../../basic/tools/cocomini; export MINI
[ -f $REFROMS/bas13.rom ] && [ -f $REFROMS/extbas11.rom ] && [ -f $REFROMS/disk11.rom ] || { echo "runtests: no bas13.rom, extbas11.rom, disk11.rom in $REFROMS -- skipped"; exit 0; }
t0=$(mktemp -d); export t0; trap 'rm -rf $t0' EXIT
cat $REFROMS/extbas11.rom $REFROMS/bas13.rom > $t0/ref.rom
cd $CC3/tests || exit 1
one() {
  n=$1; w=$t0/$n; mkdir -p $w
  t=$(sed -n 's/^#T //p' "$n.bas"); t=$((${t:-12}*3))
  tp=$(sed -n 's/^#TAPE //p' "$n.bas"); topt=(); [ -n "$tp" ] && topt=(-T "$tp")
  keys=$(grep -v '^#' "$n.bas" | sed 's/$/\\r/' | tr -d '\n')
  dref=(); dours=(); d3=()
  if grep -q '^#DISK' "$n.bas"; then
    : > $w/r.dsk; : > $w/o.dsk; : > $w/x.dsk
    dref=(-c $REFROMS/disk11.rom -D $w/r.dsk); dours=(-D $w/o.dsk); d3=(-D $w/r.dsk)
  fi
  # the cursor blinks: a lone one at the end of the screen does not count
  fix() { sed 's/^|#\(  *|\)$/| \1/'; }
  if grep -q '^#GOLD' "$n.bas" || [ $n = onerr ] || [ $n = onbrk ]; then
    timeout 300 $CC3/tools/cocomini3 -K 3 -t $t "${topt[@]}" "${d3[@]}" -k "CLS\r$keys" $CC3/build/scnbasic.rom 2>/dev/null | fix > $w/a
  else
    timeout 300 $MINI -K 3 -t $t "${topt[@]}" "${dref[@]}" -k "CLS\r$keys" $t0/ref.rom 2>/dev/null | fix > $w/a
  fi
  for x in "" -X; do
    timeout 300 $MINI -K 3 -t $t $x "${topt[@]}" "${dours[@]}" -c $here/../build/DSUPER.ROM -k "CLS\r$keys" $here/../build/COCOBAS.ROM 2>/dev/null | fix > $w/b
    if [ -s $w/a ] && cmp -s $w/a $w/b; then echo "PASS $n $x"
    else echo "FAIL $n $x"; paste -d' ' $w/a $w/b | sed 's/^/    /'; fi
  done
}
export -f one
names=("$@"); [ ${#names[@]} -eq 0 ] && names=($(ls *.bas | sed 's/\.bas$//'))
printf '%s\n' "${names[@]}" | xargs -P $(nproc) -I{} bash -c 'o=$(one {}); echo "$o"' > $t0/log
cat $t0/log
echo "$(grep -c ^PASS $t0/log) passed, $(grep -c ^FAIL $t0/log) failed"
! grep -q ^FAIL $t0/log
