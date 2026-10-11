#!/bin/bash
# run.sh SECONDS OUT.ppm [keys] [extra cocomini args]: the game, headless, its last picture
B=$(dirname "$0")/../../basic
secs=$1; out=$2; keys=${3:-}; shift 3 2>/dev/null
timeout 120 $B/tools/cocomini -t "$secs" -S -x build/xmem.bin -c $B/build/disk11.rom -D build/chomp.dsk \
   -k 'LOADM"CHOMPG":EXEC\r'"$keys" -o "$out" "$@" $B/build/ref16k.rom
