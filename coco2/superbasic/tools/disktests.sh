#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# disktests.sh -- the CoCo 3 suite (../../coco3/basic/tools/disktests.sh: the
# disk system, the FujiNet's drives, and disks exchanged with Tandy's Disk
# BASIC) run on this BASIC and ../basic/tools/cocomini.  What is changed in
# it below is what differs: the ROMs, the banner, the reset address, the
# errors of statements a CoCo 2 has not got.
here=$(cd "$(dirname "$0")" && pwd); cc3=$here/../../../coco3/basic
export REFROMS=${REFROMS:-$here/../../roms}
t1=$(mktemp -d); trap 'rm -rf $t1' EXIT
have=/none; [ -f $REFROMS/disk11.rom ] && { have=$t1/ref.rom; cat $REFROMS/extbas11.rom $REFROMS/bas13.rom > $have; }
python3 - $cc3/tools/disktests.sh $t1/t.sh "$here" $have $REFROMS/disk11.rom <<'P' || exit 1
import sys
s = open(sys.argv[1]).read(); here, ref, decb = sys.argv[3:6]
def sub(a, b, n=1):
    global s
    if s.count(a) != n:
        sys.exit('disktests: %r is there %d times, not %d: the CoCo 3 suite has changed' % (a, s.count(a), n))
    s = s.replace(a, b)
sub('here=$(cd "$(dirname "$0")" && pwd); cd "$here/.."', 'cd "%s/.."' % here)
sub('tools/cocomini3 -K 3 ', '../basic/tools/cocomini -K 3 $X ')
sub('NB=build/scnbasic.rom; ND=""', 'X=-X; NB=build/COCOBAS.ROM; ND=build/DSUPER.ROM')
sub('REF=../roms/coco3.rom; DECB=../roms/Disk21.bin', 'REF=%s; DECB=%s' % (ref, decb))
sub("'SUPER COCO NANO BASIC'", "'SUPER COCO2 NANO BASIC'")
sub("run errhrhp $NB \"$ND\" $D 10 'HSET(1,1)\\rLOCATE 1,1\\r' '?HR ERROR' '?HP ERROR'",
    "run gimesn $NB \"$ND\" $D 10 'HSET(1,1)\\r' '?SN ERROR'")
sub('EXEC &H8C1B', 'EXEC &HA027')
open(sys.argv[2], 'w').write(s)
P
bash $t1/t.sh
