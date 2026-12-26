#!/usr/bin/env bash
# build.sh -- HDB-DOS 1.5 for the CoCo Nano's FujiNet, from ToolShed's source.
#
#   ./build.sh   -> build/hdbdw3cc2.rom  as released: the regular FujiNet's ROM
#                   build/HDB2N.CCC      with the CoCo Nano fix (FujiNet edition)
#                   build/HDB2B.CCC      on the Becker port (FujiNet Fast edition)
#                   build/hdbdw3cc3.rom, hdbdw3bc3.rom  the CoCo 3's, as released
#
# The ROMs hold Tandy's and Microsoft's Disk Extended BASIC, so none is kept in
# this repository.  Needs git and lwasm (lwtools), and apps/fujidos/build.sh run
# once, for its ecb_equates.asm.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
COMMIT=645a7f9
B="$HERE/build"
EQ="$HERE/../fujidos/build/fujidos-coco/ecb_equates.asm"
command -v lwasm >/dev/null || { echo "lwasm is needed: lwtools, from www.lwtools.ca" >&2; exit 1; }
[ -f "$EQ" ] || { echo "run apps/fujidos/build.sh first (its ecb_equates.asm is used)" >&2; exit 1; }
mkdir -p "$B"
[ -d "$B/toolshed/.git" ] || git clone -q --filter=blob:none https://github.com/nitros9project/toolshed.git "$B/toolshed"
cd "$B/toolshed"
git checkout -q -f "$COMMIT"
cd hdbdos
as() { lwasm -r --pragma=condundefzero,nodollarlocal,noindex0tonone "$EQ" hdbdos.asm -o"$B/$1" "${@:2}"; }
as hdbdw3cc2.rom -DDW -DLevel=1
as hdbdw3bck.rom -DDW -DLevel=1 -DBECKER
as hdbdw3cc3.rom -DDW -DLevel=2
as hdbdw3bc3.rom -DDW -DLevel=2 -DBECKER
git apply --directory=hdbdos "$HERE/coco2-nano.patch"
as HDB2N.CCC -DDW -DLevel=1
as HDB2B.CCC -DDW -DLevel=1 -DBECKER
git checkout -q -f "$COMMIT"
(cd "$B" && sha1sum *.rom *.CCC)
