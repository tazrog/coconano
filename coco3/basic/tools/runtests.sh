#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# runtests.sh [--bless] [NAME...]: each tests/NAME.bas is typed (CLS first)
# into the reference CoCo 3 ROM (your own Tandy coco3.rom in ../roms; it is
# not in the repository) and into ours, on tools/cocomini3; the screens must
# match.  A line "#T n" gives the seconds to emulate (default 12).  A test of
# this BASIC's own features ("#GOLD") is compared with its tests/NAME.out
# instead; --bless writes that from what ours shows.  "#TAPE file.cas" puts
# a tape in the deck; "#DISK" gives both machines a blank disk (the
# reference one with Disk BASIC: ../roms/Disk21.bin or disk11.rom).
bless=0; [ "$1" = "--bless" ] && { bless=1; shift; }
here=$(cd "$(dirname "$0")" && pwd)
ref=$here/../../roms/coco3.rom
cd "$here/../tests" || exit 1
names=("$@"); [ ${#names[@]} -eq 0 ] && names=($(ls *.bas | sed 's/\.bas$//'))
pass=0; fail=0; t0=$(mktemp -d); trap 'rm -rf $t0' EXIT
for n in "${names[@]}"; do
  t=$(sed -n 's/^#T //p' "$n.bas"); t=${t:-12}; t=$((t*3))
  tp=$(sed -n 's/^#TAPE //p' "$n.bas"); topt=(); [ -n "$tp" ] && topt=(-T "$tp")
  keys=$(grep -v '^#' "$n.bas" | sed 's/$/\\r/' | tr -d '\n')
  dref=(); dours=()
  if grep -q '^#DISK' "$n.bas"; then
    : > $t0/r.dsk; : > $t0/o.dsk
    dref=(-c "$here/../../roms/Disk21.bin" -D $t0/r.dsk); dours=(-D $t0/o.dsk)
  fi
  if grep -q '^#GOLD' "$n.bas"; then a=$(cat "$n.out" 2>/dev/null); else
  a=$(timeout 300 "$here/cocomini3" -K 3 -t "$t" "${topt[@]}" "${dref[@]}" -k "CLS\r$keys" "$ref" 2>/dev/null); fi
  b=$(timeout 300 "$here/cocomini3" -K 3 -t "$t" "${topt[@]}" "${dours[@]}" -k "CLS\r$keys" "$here/../build/scnbasic.rom" 2>/dev/null)
  if [ $bless = 1 ] && grep -q '^#GOLD' "$n.bas"; then echo "$b" > "$n.out"; a=$b; fi
  # the cursor blinks: a lone one at the end of the screen does not count
  a=$(echo "$a" | sed 's/^|#\(  *|\)$/| \1/'); b=$(echo "$b" | sed 's/^|#\(  *|\)$/| \1/')
  if [ "$a" = "$b" ]; then pass=$((pass+1)); echo "PASS $n"
  else fail=$((fail+1)); echo "FAIL $n"; paste -d' ' <(echo "$a") <(echo "$b") | sed 's/^/    /'; fi
done
echo "$pass passed, $fail failed"
