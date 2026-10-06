#!/bin/bash
# ramdiff.sh [KEYS] [SECONDS]: RAM $0000-$03FF after boot (and KEYS) on the
# reference ROM and ours, address by address where they differ
here=$(dirname "$0")
for r in "$here/../build/ref16k.rom" "$here/../build/nanobasic.rom"; do
  timeout 60 "$here/cocomini" -t "${2:-3}" -S -k "${1:-}" -d 0000:400 "$r"
done | python3 -c '
import sys
a,b=[l.split()[1:] for l in sys.stdin.read().strip().split("\n")]
for i,(x,y) in enumerate(zip(a,b)):
    if x!=y: print("%04X  ref %s  ours %s"%(i,x,y))'
