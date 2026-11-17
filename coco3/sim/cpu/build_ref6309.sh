#!/usr/bin/env bash
# Build sim/cpu/ref6309, XRoar's HD6309 core as a bus-cycle oracle.
#
#   sim/cpu/build_ref6309.sh [XROAR_TREE]
#
# XROAR_TREE is a configured XRoar source tree (1.12.1 was used; default the
# one coco2/emu builds in).  XRoar is GPL v3 or later, like this project; its
# source is not copied here.
#
# One line of hd6309.c is changed on the way: after MULD it sets N where Z
# is plainly meant ("if (REG_D == 0) REG_CC |= CC_N"), and cpu6309e sets Z.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
X="${1:-$HERE/../../../coco2/emu/build/xroar-1.12.1}"
[[ -f "$X/top-config.h" ]] || { echo "no configured XRoar tree at $X" >&2; exit 1; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
python3 - "$X/src/mc6809/hd6309.c" "$T/hd6309.c" <<'PY'
import sys
s = open(sys.argv[1]).read()
a = "if (REG_D == 0)\n\t\t\t\t\tREG_CC |= CC_N;"
assert s.count(a) == 1, "the MULD line is not where it was"
open(sys.argv[2], "w").write(s.replace(a, a.replace("CC_N", "CC_Z")))
PY
gcc -O2 -w -I"$X" -I"$X/src" -I"$X/src/mc6809" -I"$X/portalib" -o "$HERE/ref6309" \
    "$HERE/ref6309.c" "$HERE/ref_stubs.c" "$T/hd6309.c" "$X/src/mc6809/mc6809.c" "$X/portalib/delegate.c"
echo "built $HERE/ref6309"
