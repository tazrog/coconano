#!/bin/bash
# cmp.sh KEYS [SECONDS]: type CLS then KEYS into the reference ROM and into
# ours, and show the two screens side by side (or SAME).  The reference ROM
# ($REFROM, Extended + Color BASIC, 16K) is for testing only, never shipped.
here=$(dirname "$0")
ref=${REFROM:-$here/../build/ref16k.rom}
t=${2:-6}
a=$(timeout 120 "$here/cocomini" -t "$t" -k "CLS\r$1" "$ref")
b=$(timeout 120 "$here/cocomini" -t "$t" -k "CLS\r$1" "$here/../build/nanobasic.rom")
if [ "$a" = "$b" ]; then echo "SAME"; echo "$b" | grep -v '^|  *|$'
else paste -d' ' <(echo "$a") <(echo "$b"); fi
