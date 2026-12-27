#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# carttests.sh -- every cartridge image to hand (../cart, or the folder in
# $CARTS; none is in the repository) started on this BASIC's first ROM, the
# cartridge in the second's place, and on Tandy's (../roms or $REFROMS).
# SAME: the picture after 8 s is the same, byte for byte.  RUNS: it started
# but the picture differs (a game's own timing).  FAIL: it did not start.
# Left out: Handyman, an extension of Microsoft's BASIC itself, and the
# Disk BASICs (HDB-DOS, FujiDOS), which are too.
here=$(cd "$(dirname "$0")" && pwd); export here
export REFROMS=${REFROMS:-$here/../../roms}; CARTS=${CARTS:-$here/../../cart}
[ -f $REFROMS/bas13.rom ] || { echo "carttests: no ROMs in $REFROMS -- skipped"; exit 0; }
t0=$(mktemp -d); export t0; trap 'rm -rf $t0' EXIT
cat $REFROMS/extbas11.rom $REFROMS/bas13.rom > $t0/ref.rom
one() {
  c=$1; w=$(mktemp -d -p $t0); M=$here/../../basic/tools/cocomini
  ours=$($M -t 8 -o $w/o.ppm -c "$c" $here/../build/COCOBAS.ROM 2>/dev/null)
  ref=$($M -t 8 -o $w/r.ppm -c "$c" $t0/ref.rom 2>/dev/null)
  if grep -q 'ITS SECOND ROM' <<<"$ours"; then
    grep -q 'EXTENDED COLOR BASIC' <<<"$ref" && echo "NONE $c: starts on neither" || echo "FAIL $c: BASIC, not the cartridge"
  elif cmp -s $w/o.ppm $w/r.ppm; then echo "SAME $c"
  else echo "RUNS $c"; fi
}
export -f one
find "$CARTS" -iname '*.ccc' ! -iname 'handyman*' ! -iname 'fujidos*' ! -iname 'hdbdos*' -print0 2>/dev/null | sort -z |
  xargs -0 -P $(nproc) -I{} bash -c 'o=$(one "{}"); echo "$o"' > $t0/log
[ -s $t0/log ] || { echo "carttests: no cartridges in $CARTS -- skipped"; exit 0; }
cat $t0/log
echo "$(grep -c '^SAME\|^RUNS' $t0/log) passed ($(grep -c ^SAME $t0/log) the same picture as Tandy's), $(grep -c ^FAIL $t0/log) failed"
! grep -q ^FAIL $t0/log
