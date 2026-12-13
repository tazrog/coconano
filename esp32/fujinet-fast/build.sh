#!/bin/bash
# build.sh -- FujiNet for the CoCo Nano's FujiNet Fast edition: FujiNet's own
# firmware, built for the REV 7 board's ESP32-DevKitC on the FPGA's Becker
# port at 1,000,000 baud instead of the bit-banger at 57,600 (README.md).
#
#   ./build.sh            fetch FujiNet (the commit below), patch it, build
#                         the firmware and its file system into build/out
#   ./build.sh --latest   the same from FujiNet's newest source instead
#
# FujiNet's source is fetched into build/ and never committed here: this
# folder holds only fujinet-fast.patch and this script.  Nothing is
# flashed: README.md says how.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO=https://github.com/FujiNetWIFI/fujinet-firmware.git
COMMIT=ac4c67662dea99575d94f516b60fa0bb54120547     # 12 December 2026, tested
ENV=fujinet-coco-nanofast
B="$HERE/build"
SRC="$B/fujinet-firmware"
OUT="$B/out"

[ "${1:-}" = "--latest" ] && COMMIT=origin/HEAD
PIO_BIN="$HOME/.platformio/penv/bin"
[ -x "$PIO_BIN/pio" ] && export PATH="$PIO_BIN:$PATH"
command -v pio >/dev/null || { echo "PlatformIO is needed (FujiNet's build.sh can install it)" >&2; exit 1; }

mkdir -p "$B"
if [ ! -d "$SRC/.git" ]; then
	git clone -q "$REPO" "$SRC"
fi
cd "$SRC"
git fetch -q origin
git checkout -q -f "$COMMIT"
rm -f build-platforms/platformio-fujinet-coco-nano*.ini   # made by the patch
git apply "$HERE/fujinet-fast.patch"
echo "FujiNet $(git rev-parse --short HEAD), patched for FujiNet Fast"

rm -f platformio.local.ini                         # made again just below
./build.sh -s "$ENV" </dev/null >/dev/null        # writes platformio.local.ini
./build.sh -b
pio run -c platformio-generated.ini -e "$ENV" -t buildfs >/dev/null

mkdir -p "$OUT"
P=.pio/build/$ENV
cp "$P/bootloader.bin" "$P/partitions.bin" "$P/firmware.bin" "$P/littlefs.bin" "$OUT/"
git rev-parse HEAD > "$OUT/FUJINET_COMMIT"
(cd "$OUT" && sha256sum bootloader.bin partitions.bin firmware.bin littlefs.bin > SHA256SUMS)
cat "$OUT/SHA256SUMS"
echo "built $OUT: flash it as README.md says (bootloader 0x1000, partitions 0x8000,"
echo "firmware 0x10000, littlefs 0x570000), with the board unpowered"
