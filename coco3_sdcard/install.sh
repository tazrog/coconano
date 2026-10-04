#!/usr/bin/env bash
# Add "CoCo 3 SD Card" to the desktop's application menu, for this user only.
#
#   ./install.sh            install (or update after moving this folder)
#   ./install.sh --remove   take it out again
#
# Nothing is copied: the menu entry points at this folder, so the program can
# be updated in place.  Run it again if the folder moves.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP="$APPS/coco3-sdcard.desktop"

if [[ "${1:-}" == "--remove" ]]; then
    rm -f "$DESKTOP"
    command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
    echo "removed $DESKTOP"
    exit 0
fi

missing=()
python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' \
    2>/dev/null || missing+=("python3-gi gir1.2-gtk-3.0")
python3 -c 'import numpy' 2>/dev/null || missing+=("python3-numpy (only for converting WAV files)")
command -v udisksctl >/dev/null || missing+=("udisks2")
command -v mkfs.vfat >/dev/null || missing+=("dosfstools (only for Format FAT32)")
if ((${#missing[@]})); then
    echo "Some packages are missing:"
    printf '  %s\n' "${missing[@]}"
    echo "On Ubuntu / Pop!_OS:  sudo apt install python3-gi gir1.2-gtk-3.0 python3-numpy udisks2 dosfstools"
fi

chmod +x "$HERE/coco3_sdcard.py" "$HERE/fatscan.py"
mkdir -p "$APPS"
cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=CoCo 3 SD Card
GenericName=SD card builder
Comment=Put cartridges, disks, tapes and ROMs on an SD card for the Tang Nano 20K CoCo 3
Exec="$HERE/coco3_sdcard.py"
Path=$HERE
Icon=$HERE/icon.png
Terminal=false
Categories=Utility;
Keywords=CoCo;Tandy;FPGA;SD;cartridge;
StartupWMClass=coco3-sdcard
EOF
chmod +x "$DESKTOP"
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
echo "installed $DESKTOP"
echo "Find \"CoCo 3 SD Card\" in the application menu, or run $HERE/coco3_sdcard.py"
