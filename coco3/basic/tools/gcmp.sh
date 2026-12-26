#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# gcmp.sh "PROGRAM" [SECS]: the program on the reference CoCo 3 (Disk BASIC)
# and on ours; the four graphics pages ($0E00-$25FF) must be the same bytes.
# Prints SAME, or how many bytes differ and a picture of the first rows that do.
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf $t' EXIT
: > $t/a.dsk; : > $t/b.dsk
$here/cocomini3 -K 3 -t ${2:-30} -c $here/../../roms/Disk21.bin -D $t/a.dsk -k "$1" -d 0E00:1800 $here/../../roms/coco3.rom > $t/a
$here/cocomini3 -K 3 -t ${2:-30} -D $t/b.dsk -k "$1" -d 0E00:1800 $here/../build/scnbasic.rom > $t/b
python3 - $t/a $t/b "${3:-32}" <<'PY'
import sys
def dump(f):
    l=[x for x in open(f).read().split('\n') if x.startswith('0e00:')][0]
    return bytes(int(v,16) for v in l.split(':')[1].split())
a,b=dump(sys.argv[1]),dump(sys.argv[2]); bpr=int(sys.argv[3])
diff=[i for i in range(len(a)) if a[i]!=b[i]]
if not diff: print('SAME'); sys.exit(0)
print('%d bytes differ, first at row %d' % (len(diff), diff[0]//bpr))
rows=sorted({i//bpr for i in diff})[:6]
for r in rows:
    for img in (a,b):
        print(''.join(('#' if (img[r*bpr+i//8]>>(7-i%8))&1 else '.') for i in range(bpr*8)))
    print()
PY
