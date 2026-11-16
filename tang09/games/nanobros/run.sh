#!/bin/bash
# run.sh SECONDS OUT.png [extra keys] [extra cocomini args]: the game, headless, its picture then
D=$(cd "$(dirname "$0")" && pwd)
B=$D/../../basic
secs=$1; out=$2; keys=${3:-}
shift $(( $# < 3 ? $# : 3 ))
tmp=$(mktemp --suffix=.ppm)
timeout 300 $B/tools/cocomini -t "$secs" -S -X -c $B/build/disk11.rom \
   -D $D/build/nanobros.dsk -k 'RUN"NANOBROS"\r'"$keys" -o $tmp "$@" $B/build/ref16k.rom
python3 -c "import sys; sys.path.insert(0,'$D'); from ppm2png import conv; conv('$tmp','$out')"
rm -f $tmp
