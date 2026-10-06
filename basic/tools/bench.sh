#!/bin/bash
# bench.sh: tools/bench.bas on the reference ROM and on ours, in TIMER ticks
# (1/60 s): A=A+1 x1000, IF/ELSE x300, C(I/3)=C(I/3)+1 x300, STR$ and +
# x300, GOSUB/RETURN x300, a long-named sum x300.  Lower is faster.
here=$(cd "$(dirname "$0")" && pwd)
k='NEW\r'$(sed 's/$/\\r/' "$here/bench.bas" | tr -d '\n')'RUN\r'
for r in ref16k nanobasic; do
  [ -f "$here/../build/$r.rom" ] || continue
  printf '%-10s' "$r"
  timeout 300 "$here/cocomini" -t 300 -k "$k" "$here/../build/$r.rom" | grep -v '^|  *|$' | grep -B1 '^|OK' | tail -2 | head -1
done
