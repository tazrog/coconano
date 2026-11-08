#!/usr/bin/env bash
# Add "CoCo Nano Emulator" to the desktop's application menu, for this user only.
#
#   ./install.sh            build it if needed, and install (or update after moving this folder)
#   ./install.sh --remove   take it out again
#
# Nothing is copied: the menu entry points at this folder's build/coconano-emu,
# so a rebuild is picked up at once.  Run it again if the folder moves.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP="$APPS/coconano-emu.desktop"

if [[ "${1:-}" == "--remove" ]]; then
    rm -f "$DESKTOP"
    command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
    echo "removed $DESKTOP"
    exit 0
fi

missing=()
command -v gcc >/dev/null || missing+=("build-essential")
command -v sdl2-config >/dev/null || missing+=("libsdl2-dev")
command -v python3 >/dev/null || missing+=("python3")
command -v zenity >/dev/null || missing+=("zenity (to choose the card folder from a window)")
if ((${#missing[@]})); then
    echo "Some packages are missing:"
    printf '  %s\n' "${missing[@]}"
    echo "On Ubuntu / Pop!_OS:  sudo apt install build-essential libsdl2-dev python3 zenity"
    command -v sdl2-config >/dev/null || exit 1
fi

[[ -x "$HERE/build/coconano-emu" ]] || "$HERE/build.sh"
mkdir -p "$APPS"
cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=CoCo Nano Emulator
GenericName=CoCo 2 emulator
Comment=The CoCo Nano on this computer: a Color Computer 2 running from an SD card folder
Exec="$HERE/build/coconano-emu"
Path=$HERE
Icon=$HERE/icon.png
Terminal=false
Categories=Game;Emulator;
Keywords=CoCo;Tandy;Color Computer;emulator;FPGA;
StartupWMClass=coconano-emu
EOF
chmod +x "$DESKTOP"
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
echo "installed $DESKTOP"
echo "Find \"CoCo Nano Emulator\" in the application menu, or run $HERE/build/coconano-emu"
