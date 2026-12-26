#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# tokcheck.sh: lines typed into the reference CoCo 3 (with Disk BASIC) and
# into ours; the tokenized programs must be the same bytes.
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf $t' EXIT
: > $t/a.dsk; : > $t/b.dsk
keys=$(sed 's/$/\\r/' "$1" | tr -d '\n')
a=$(timeout 300 $here/cocomini3 -K 3 -t ${2:-60} -S -c $here/../../roms/Disk21.bin -D $t/a.dsk -k "$keys" -d 2601:800 $here/../../roms/coco3.rom | python3 $here/tokdump.py)
b=$(timeout 300 $here/cocomini3 -K 3 -t ${2:-60} -S -D $t/b.dsk -k "$keys" -d 2601:800 $here/../build/scnbasic.rom | python3 $here/tokdump.py)
if [ "$a" = "$b" ]; then echo "SAME"; else echo "DIFFERENT"; diff <(echo "$a") <(echo "$b") | head -20; fi
