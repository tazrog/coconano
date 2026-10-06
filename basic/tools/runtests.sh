#!/bin/bash
# runtests.sh [--bless] [NAME...]: each tests/NAME.bas is typed (CLS
# first) into the reference ROM and into ours; the screens must match.  A
# line "#T n" gives the seconds to emulate (default 8).  Every run is
# bounded.  A test of this BASIC's own features ("#GOLD") is compared with
# its tests/NAME.out instead; --bless writes that from what ours shows.
# "#XMEM" gives ours the Nano's extended memory (cocomini -X); XMEM=1 in
# the environment gives it to every test, so the comparisons with the
# reference ROM check arrays kept out there too.
bless=0; [ "$1" = "--bless" ] && { bless=1; shift; }
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../tests" || exit 1
names=("$@"); [ ${#names[@]} -eq 0 ] && names=($(ls *.bas | sed 's/\.bas$//'))
pass=0; fail=0
for n in "${names[@]}"; do
  t=$(sed -n 's/^#T //p' "$n.bas"); t=${t:-8}
  # "#TAPE file.cas": a tape in the deck (from tests/)
  tp=$(sed -n 's/^#TAPE //p' "$n.bas"); topt=(); [ -n "$tp" ] && topt=(-T "$tp")
  xopt=(); { grep -q '^#XMEM' "$n.bas" || [ -n "$XMEM" ]; } && xopt=(-X)
  keys=$(grep -v '^#' "$n.bas" | sed 's/$/\\r/' | tr -d '\n')
  if grep -q '^#GOLD' "$n.bas"; then a=$(cat "$n.out" 2>/dev/null); else
  a=$(timeout 300 "$here/cocomini" -t "$t" "${topt[@]}" -k "CLS\r$keys" "$here/../build/ref16k.rom" 2>/dev/null); fi
  b=$(timeout 300 "$here/cocomini" -t "$t" "${topt[@]}" "${xopt[@]}" -k "CLS\r$keys" "$here/../build/nanobasic.rom" 2>/dev/null)
  if [ $bless = 1 ] && grep -q '^#GOLD' "$n.bas"; then echo "$b" > "$n.out"; a=$b; fi
  # the cursor blinks: a lone one at the end of the screen does not count
  a=$(echo "$a" | sed 's/^|#\(  *|\)$/| \1/'); b=$(echo "$b" | sed 's/^|#\(  *|\)$/| \1/')
  if [ "$a" = "$b" ]; then pass=$((pass+1)); echo "PASS $n"
  else fail=$((fail+1)); echo "FAIL $n"; paste -d' ' <(echo "$a") <(echo "$b") | sed 's/^/    /'; fi
done
echo "$pass passed, $fail failed"
