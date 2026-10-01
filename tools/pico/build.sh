#!/usr/bin/env bash
# Build the Pico keyboard bridge.  See README.md for the two one-off downloads.
set -e
cd "$(dirname "$0")"

: "${PICO_SDK_PATH:=$HOME/pico-sdk}"
export PICO_SDK_PATH

# Prefer a toolchain unpacked in $HOME, fall back to one on PATH
[ -d "$HOME/arm-none-eabi/bin" ] && export PATH="$HOME/arm-none-eabi/bin:$PATH"

if [ ! -f "$PICO_SDK_PATH/external/pico_sdk_import.cmake" ]; then
    echo "No Pico SDK at $PICO_SDK_PATH -- see README.md" >&2; exit 1
fi
if [ ! -d "$PICO_SDK_PATH/lib/tinyusb/src/host" ]; then
    echo "SDK has no TinyUSB host: git submodule update --init lib/tinyusb" >&2; exit 1
fi
if ! command -v arm-none-eabi-gcc >/dev/null; then
    echo "No arm-none-eabi-gcc on PATH -- see README.md" >&2; exit 1
fi

cmake -B build -S . -DPICO_BOARD=pico
cmake --build build -j"$(nproc)"
echo
echo "built: $(pwd)/build/coco_kbd.uf2"
