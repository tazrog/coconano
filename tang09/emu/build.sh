#!/usr/bin/env bash
# build.sh -- builds emu/tang09emu (headless) and, with SDL2, a window version.
#
# Needs gcc and XRoar's source tree for its 6809 core (GPL v3+).  It looks in
# $XROAR_SRC, then the CoCo 2 Nano project's copy, then ~/Downloads, and
# fetches XRoar 1.12.1 into emu/build/ if none is found.
set -euo pipefail
cd "$(dirname "$0")"
XV=1.12.1
mkdir -p build
X=${XROAR_SRC:-}
if [ -z "$X" ]; then
    for d in "$HOME/coco2/emu/build/xroar-$XV" "$HOME/Downloads/xroar-$XV" "$PWD/build/xroar-$XV"; do
        if [ -f "$d/src/mc6809/mc6809.c" ]; then X=$d; break; fi
    done
fi
if [ -z "$X" ]; then
    echo "fetching XRoar $XV's source, for its 6809 ..."
    curl -fsSL -o "build/xroar-$XV.tar.gz" "https://www.6809.org.uk/xroar/dl/xroar-$XV.tar.gz"
    tar xzf "build/xroar-$XV.tar.gz" -C build
    X=$PWD/build/xroar-$XV
fi
if [ ! -f "$X/config.h" ]; then
    (cd "$X" && ./configure > /dev/null 2>&1)
fi
CF="-O2 -I$X -I$X/src -I$X/portalib"
gcc $CF -w -c "$X/src/mc6809/mc6809.c" -o build/mc6809.o
gcc $CF -w -c "$X/portalib/delegate.c" -o build/delegate.o
cat > build/stubs.c <<'C'
#include "top-config.h"
#include <stdlib.h>
#include "part.h"
#include "debug.h"
void *part_new(size_t psize) { void *p = calloc(1, psize); if (!p) abort(); return p; }
const struct debug_feature_type debug_feature_type_uint8, debug_feature_type_uint16,
                                debug_feature_type_code_ptr16;
C
gcc $CF -w -c build/stubs.c -o build/stubs.o
W="-Wall -Wextra -Wno-unused-parameter -Wno-format-truncation"
gcc $CF $W tang09emu.c fat32.c build/mc6809.o build/delegate.o build/stubs.o -o build/tang09emu
echo "built emu/build/tang09emu"
if command -v sdl2-config > /dev/null; then
    gcc $CF $W -DUSE_SDL $(sdl2-config --cflags) tang09emu.c fat32.c \
        build/mc6809.o build/delegate.o build/stubs.o $(sdl2-config --libs) -o build/tang09emu-sdl
    echo "built emu/build/tang09emu-sdl (use --window)"
fi
