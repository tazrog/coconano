#!/usr/bin/env bash
# build.sh -- FujiDOS with the CoCo 2 speed fix, for the CoCo Nano's FujiNet.
#
#   ./build.sh            -> build/FUJIDOS2.CCC (CoCo 2) and build/FUJIDOS1.CCC (CoCo 1)
#   ./build.sh CARTS_DIR  -> the same, copied into that CARTS folder too
#
# FujiDOS (github.com/RichStephens/fujidos-coco) is HDB-DOS with FujiNet's
# commands. Its CoCo 1 and 2 serial ROMs time the bit-banger's bits with CPU
# loops and leave the CPU's speed alone, so after POKE 65497,0 (double speed)
# every DriveWire transfer fails: ?IO ERROR. coco2-speed.patch times a scan
# line before each transfer, as FujiDOS already does on a CoCo 3, runs the
# transfer at normal speed and puts the speed back.
#
# The ROM holds Tandy's and Microsoft's Disk Extended BASIC, so it is never
# kept in this repository: it is built here, from FujiDOS's source at the
# commit the patch was made against. Needs git, make and lwasm (lwtools,
# www.lwtools.ca), as apps/finance does.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO=https://github.com/RichStephens/fujidos-coco.git
COMMIT=d45e4f9                      # FujiDOS 1.2
B="$HERE/build"
command -v lwasm >/dev/null || { echo "lwasm is needed: lwtools, from www.lwtools.ca" >&2; exit 1; }
mkdir -p "$B"
if [ ! -d "$B/fujidos-coco/.git" ]; then
	git clone -q "$REPO" "$B/fujidos-coco"
fi
cd "$B/fujidos-coco"
git fetch -q origin 2>/dev/null || true
git checkout -q -f "$COMMIT"
git apply "$HERE/coco2-speed.patch"
make -s fujidos-bitbanger-coco2.rom fujidos-bitbanger-coco1.rom
cp fujidos-bitbanger-coco2.rom "$B/FUJIDOS2.CCC"
cp fujidos-bitbanger-coco1.rom "$B/FUJIDOS1.CCC"
git checkout -q -f "$COMMIT"        # the clone back as it was
echo "built $B/FUJIDOS2.CCC (CoCo 2, 57,600) and $B/FUJIDOS1.CCC (CoCo 1, 38,400)"
if [ $# -ge 1 ]; then
	cp "$B/FUJIDOS2.CCC" "$1/FUJIDOS2.CCC"
	echo "copied FUJIDOS2.CCC into $1"
fi
