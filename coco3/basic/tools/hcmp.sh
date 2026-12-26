#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# hcmp.sh "KEYS" [SECS]: on the reference CoCo 3 ROM and ours; the HSCREEN's
# 32K at physical $60000 must be the same bytes.  Prints SAME or a count.
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf $t' EXIT
: > $t/b.dsk
$here/cocomini3 -K 3 -t ${2:-30} -S -k "$1" -y 60000:7800 $here/../../roms/coco3.rom > $t/a
$here/cocomini3 -K 3 -t ${2:-30} -S -D $t/b.dsk -k "$1" -y 60000:7800 $here/../build/scnbasic.rom > $t/b
python3 - $t/a $t/b <<'PY'
import sys
def dump(f):
    l=[x for x in open(f).read().split('\n') if x.startswith('60000:')][0]
    return bytes(int(v,16) for v in l.split(':')[1].split())
a,b=dump(sys.argv[1]),dump(sys.argv[2])
d=[i for i in range(len(a)) if a[i]!=b[i]]
print('SAME' if not d else '%d bytes differ, first at offset %d (row %d of 160)' % (len(d), d[0], d[0]//160))
PY
