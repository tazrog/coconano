#!/usr/bin/env bash
# build.sh -- builds the CoCo Nano emulator, build/coconano-emu.
#
# Needs gcc, SDL2 (libsdl2-dev), python3, and XRoar's source for its 6809
# (GPL v3+, like this project; it is not copied into this repository).  The
# XRoar tree is taken from $XROAR_SRC, ~/Downloads/xroar-1.12.1 or
# build/xroar-1.12.1, and downloaded into build/ if none is there.
set -euo pipefail
cd "$(dirname "$0")"
HERE=$PWD
XV=1.12.1
mkdir -p build

X=${XROAR_SRC:-}
if [ -z "$X" ]; then
	for d in "$HOME/Downloads/xroar-$XV" "$HERE/build/xroar-$XV"; do
		if [ -f "$d/src/mc6809/mc6809.c" ]; then X=$d; break; fi
	done
fi
if [ -z "$X" ]; then
	echo "fetching XRoar $XV's source, for its 6809 ..."
	curl -fsSL -o "build/xroar-$XV.tar.gz" "https://www.6809.org.uk/xroar/dl/xroar-$XV.tar.gz"
	tar xzf "build/xroar-$XV.tar.gz" -C build
	X=$HERE/build/xroar-$XV
fi
if [ ! -f "$X/config.h" ]; then
	echo "configuring XRoar (only its headers are used) ..."
	(cd "$X" && ./configure > "$HERE/build/xroar-configure.log" 2>&1) \
		|| { echo "XRoar's configure failed: see build/xroar-configure.log"; exit 1; }
fi

# the character generator, as the bitstream has it: the MC6847, and the T1's lower case
python3 ../tools/gen_charrom.py build/charrom.hex > /dev/null
python3 - <<'EOF'
rows = [l.strip() for l in open('build/charrom.hex') if l.strip() and not l.startswith('/')]
b = [int(r, 16) for r in rows][:2048]
with open('build/charrom.inc', 'w') as f:
    f.write('/* made by build.sh from tools/gen_charrom.py */\n')
    f.write('static const uint8_t CHARROM[2048] = {\n')
    for i in range(0, 2048, 16):
        f.write('\t' + ', '.join('0x%02x' % v for v in b[i:i + 16]) + ',\n')
    f.write('};\n')
EOF

CFLAGS="-O2 -I$X -I$X/src -I$X/portalib -Ibuild"
# XRoar's files: its own warnings are not ours
for f in "$X/src/mc6809/mc6809.c" "$X/portalib/delegate.c" "$HERE/../sim/cpu/ref_stubs.c"; do
	o=build/$(basename "${f%.c}").o
	gcc $CFLAGS -w -c "$f" -o "$o"
done
gcc $CFLAGS -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation $(sdl2-config --cflags) \
	src/machine.c src/card.c src/menu.c src/keys.c src/record.c src/fujinet.c src/nanolink.c src/main.c \
	build/mc6809.o build/delegate.o build/ref_stubs.o \
	$(sdl2-config --libs) -lm -o build/coconano-emu
echo "built build/coconano-emu"
