#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# xsnap.sh ROM [N] [xroar options...]: boot ROM on XRoar's CoCo 3, headless,
# and print the 32-column text screen as it is the Nth time BASIC waits for
# a key (KEYIN), from XRoar's snapshot of the RAM.
here=$(cd "$(dirname "$0")" && pwd)
rom=$1; n=${2:-1}; shift 2
k=$(grep -E "^[0-9A-F]{4} .*KEYIN +pshs" $here/../build/scnbasic.lst | cut -c1-4)
t=$(mktemp -d); trap 'rm -rf $t' EXIT
timeout 60 xroar -default-machine coco3 -machine-cart none -extbas "$rom" -ui null -ao null \
    -no-ratelimit -trap pc=0x$k -trap-range $n -trap-snap $t/s.sna -trap-timeout 0 "$@" >/dev/null 2>&1
python3 - $t/s.sna <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
# the RAM's place in the snapshot: where the banner's first row is, as the
# VDG has it, at physical $70400 -- or (scrolled) the RAM chunk found by
# that offset in an earlier boot is the same for this XRoar
pat = bytes([0x53,0x55,0x50,0x45,0x52,0x60,0x43,0x4F,0x43,0x4F,0x60,0x4E,0x41,0x4E,0x4F])
j = d.find(pat)
base = int(open('/tmp/.xsnap_base').read()) if j < 0 else j - 0x70400
if j >= 0: open('/tmp/.xsnap_base', 'w').write(str(base))
ram = d[base:base + 0x80000]
scr = ram[0x70400:0x70600]
for r in range(16):
    print('|' + ''.join(chr((c & 0x3f) + (0x40 if (c & 0x3f) < 0x20 else 0)) if c < 0x80 else '#' for c in scr[r*32:r*32+32]) + '|')
PY
