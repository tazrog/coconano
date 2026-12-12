#!/usr/bin/env bash
# build_fujinet.sh -- builds FujiNet-PC for the CoCo, for the emulator's FujiNet.
#
# FujiNet-PC is FujiNet's own firmware built to run on a PC.  Its CoCo build
# waits for DriveWire on TCP port 65504, which is where the emulator's
# FujiNet (src/fujinet.c, SETTINGS > FUJINET) sends the CoCo's serial port.
#
#   ./build_fujinet.sh          clone (or update) and build it
#   ./build_fujinet.sh --clean  the same, from a clean build folder
#
# It ends up in build/fujinet/fujinet-firmware/build/dist (the program is
# `fujinet` there, its storage the SD folder beside it), which is where the
# CoCo Nano program's Emulator tab looks for it.
#
# It needs git, a C++20 compiler and python3.  CMake and Ninja come from a
# Python venv here, so they need not be installed.  MbedTLS 3, zlib and expat
# are used from the system if their development files are there
# (libmbedtls-dev, zlib1g-dev, libexpat1-dev); otherwise they are built here,
# under build/fujinet/deps, so no root is needed.  FujiNet's own unit tests
# are not built: only the program.
set -euo pipefail
cd "$(dirname "$0")"
B=$PWD/build/fujinet
D=$B/deps
mkdir -p "$B"
cd "$B"

[ -x venv/bin/cmake ] || { python3 -m venv venv && venv/bin/pip install -q cmake ninja jinja2 pyyaml; }
export PATH=$B/venv/bin:$PATH

have_h() {    # have_h HEADER: the system has it
	echo "#include <$1>" | cc -E -x c - >/dev/null 2>&1
}
dep() {       # dep NAME URL TAG [SUBDIR] [CMAKE ARGS...]: build it into $D
	local name=$1 url=$2 tag=$3 sub=$4; shift 4
	[ -d "src-$name" ] || git clone -q --depth 1 -b "$tag" "$url" "src-$name"
	cmake -S "src-$name/$sub" -B "build-$name" -G Ninja -DCMAKE_INSTALL_PREFIX="$D" \
		-DCMAKE_POSITION_INDEPENDENT_CODE=ON "$@" > "build-$name.log"
	cmake --build "build-$name" >> "build-$name.log"
	cmake --install "build-$name" >> "build-$name.log"
}

if [ ! -f "$D/include/mbedtls/build_info.h" ] && ! have_h mbedtls/build_info.h; then
	echo "building MbedTLS ..."
	[ -d src-mbedtls ] || git clone -q --depth 1 -b v3.6.2 --recurse-submodules \
		https://github.com/Mbed-TLS/mbedtls.git src-mbedtls
	dep mbedtls - v3.6.2 . -DENABLE_TESTING=OFF -DENABLE_PROGRAMS=OFF -DMBEDTLS_FATAL_WARNINGS=OFF
fi
if [ ! -f "$D/include/zlib.h" ] && ! have_h zlib.h; then
	echo "building zlib ..."
	dep zlib https://github.com/madler/zlib.git v1.3.1 .
fi
if [ ! -f "$D/include/expat.h" ] && ! have_h expat.h; then
	echo "building expat ..."
	dep expat https://github.com/libexpat/libexpat.git R_2_6_4 expat -DEXPAT_BUILD_TESTS=OFF \
		-DEXPAT_BUILD_TOOLS=OFF -DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_DOCS=OFF -DEXPAT_SHARED_LIBS=OFF
fi

if [ -d fujinet-firmware/.git ]; then
	echo "updating fujinet-firmware ..."
	git -C fujinet-firmware pull -q --ff-only || echo "(could not update it: building what is there)"
else
	echo "fetching fujinet-firmware ..."
	git clone -q --depth 1 https://github.com/FujiNetWIFI/fujinet-firmware.git
fi
cd fujinet-firmware
echo "FujiNet $(git log -1 --format='%h %cs')"
[ "${1:-}" = "--clean" ] && rm -rf build

# FujiNet's build.sh does the configuring (it writes the generated files);
# with FUJINET_SKIP_TESTS it still builds the tests, which newer compilers
# refuse, so only its configure step is wanted from it, and then the program.
EXTRA=()
if [ -d "$D/include" ]; then
	EXTRA=(-DCMAKE_PREFIX_PATH="$D" -DOPENSSL_INCLUDE_DIR="$D/include" -DCMAKE_EXE_LINKER_FLAGS="-L$D/lib")
fi
# libssh wants OpenSSL unless told to use MbedTLS; libsmb2 only wants its
# include folder named
have_h openssl/ssl.h || EXTRA+=(-DWITH_MBEDTLS=ON -DOPENSSL_INCLUDE_DIR="$D/include")
echo "configuring and building FujiNet-PC (COCO) -- a few minutes the first time ..."
FUJINET_SKIP_TESTS=1 FUJINET_SKIP_PICO=1 ./build.sh -y -p COCO -G Ninja -- "${EXTRA[@]}" \
	> "$B/build-fujinet.log" 2>&1 || true
[ -f build/build.ninja ] || { echo "configuring failed: see $B/build-fujinet.log"; exit 1; }
ninja -C build dist >> "$B/build-fujinet.log" 2>&1 \
	|| { tail -20 "$B/build-fujinet.log"; echo "the build failed: see $B/build-fujinet.log"; exit 1; }
echo "built $B/fujinet-firmware/build/dist/fujinet"
