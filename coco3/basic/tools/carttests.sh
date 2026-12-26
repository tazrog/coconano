#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# carttests.sh -- every cartridge image to hand (../cart, ../COCO3Only/Carts,
# ../Coco2&3/cart; none is in the repository) started on this BASIC and on
# your own Tandy coco3.rom in ../roms, on tools/cocomini3.  SAME: the picture
# after 8 s is the same, byte for byte.  RUNS: the cartridge started (this
# BASIC's banner is not on the screen) but the picture differs -- a game's
# own timing, or Tandy's ROM not starting it at all (a "DK" cartridge such
# as Downland, in this emulator).  FAIL: it did not start.
# Handyman is left out: it is an extension of Microsoft's BASIC itself,
# calling dozens of places inside it, and cannot run on another BASIC.
here=$(cd "$(dirname "$0")" && pwd); cd "$here/.."
ref=../roms/coco3.rom
[ -f $ref ] || { echo "carttests: no $ref -- skipped"; exit 0; }
t=$(mktemp -d); trap 'rm -rf $t' EXIT
same=0; runs=0; fail=0; n=0
for c in ../cart/*.ccc ../COCO3Only/Carts/*.ccc "../Coco2&3/cart/"*.ccc; do
  [ -f "$c" ] || continue
  b=$(basename "$c")
  case "$b" in handyman.ccc) continue;; esac
  n=$((n+1))
  ours=$(tools/cocomini3 -t 8 -s -g ../charrom.hex -o $t/o.ppm -c "$c" build/scnbasic.rom 2>/dev/null)
  tools/cocomini3 -t 8 -S -g ../charrom.hex -o $t/r.ppm -c "$c" $ref >/dev/null 2>&1
  if grep -q 'SUPER COCO NANO' <<<"$ours"; then
    fail=$((fail+1)); echo "FAIL $c: BASIC, not the cartridge"
  elif cmp -s $t/o.ppm $t/r.ppm; then
    same=$((same+1)); echo "SAME $c"
  else
    runs=$((runs+1)); echo "RUNS $c"
  fi
done
[ $n -eq 0 ] && { echo "carttests: no cartridges to hand -- skipped"; exit 0; }
echo "$((same+runs)) passed ($same the same picture as Tandy's ROM), $fail failed"
[ $fail -eq 0 ]
