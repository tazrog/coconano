#!/usr/bin/env bash
# Add "Nano SD Card" to the desktop's application menu, for this user only.
#
#   ./install.sh            install (or update after moving this folder)
#   ./install.sh --remove   take it out again
#   ./install.sh --no-udev  without the board's udev rule
#
# Nothing is copied: the menu entry points at this folder, so the program can
# be updated in place.  Run it again if the folder moves.
#
# It also makes the default folders, ~/CoCo Nano profiles (a folder for each
# machine's cartridges, disks, tapes, ROMs and printouts, and a copy of the
# settings).  If you kept a backup of that folder, paste it back into your home
# folder before starting the program and your folders and settings come back.
# --remove leaves that folder alone.
#
# It also installs the udev rule for the Tang Nano's programmer
# (99-gowin-fpga.rules, kept in this folder): it lets the Gowin programmer
# reach the board without sudo and frees the JTAG interface from the
# ftdi_sio driver, so flashing never needs unbind-ftdi.sh.  It needs sudo
# (your password); it is skipped if the same rule is already there.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP="$APPS/coco2-sdcard.desktop"

NOUDEV=0
[[ "${1:-}" == "--no-udev" ]] && NOUDEV=1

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

chmod +x "$HERE/nano_sdcard.py" "$HERE/fatscan.py"
mkdir -p "$APPS"
cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Nano SD Card
GenericName=SD card builder
Comment=Set up an SD card and the board for the Tang Nano 20K CoCo 2, CoCo 3 or Tang09
Exec="$HERE/nano_sdcard.py"
Path=$HERE
Icon=$HERE/icon.png
Terminal=false
Categories=Utility;
Keywords=CoCo;Tandy;FPGA;SD;cartridge;
StartupWMClass=coco2-sdcard
EOF
chmod +x "$DESKTOP"
LIB="$(cd "$HERE" && python3 -c 'import sdcore; sdcore.make_library(); print(sdcore.PROFILE_HOME)')" || LIB=""
if [[ -n "$LIB" ]]; then
    if [[ -f "$LIB/settings.json" && ! -f "$HOME/.config/coco2-sdcard/config.json" ]]; then
        echo "found your settings in $LIB/settings.json: the program starts with them"
    fi
    echo "default folders: $LIB (copy it to keep a backup of your files and settings)"
fi
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
echo "installed $DESKTOP"
echo "Find \"Nano SD Card\" in the application menu, or run $HERE/nano_sdcard.py"

# --- the board's udev rule ---------------------------------------------------
# this folder's copy first, then the project's
RULE_SRC=""
for f in "$HERE/99-gowin-fpga.rules" "$HERE/../tools/99-gowin-fpga.rules" \
         "$HERE/../coco2/tools/99-gowin-fpga.rules"; do
    [[ -f "$f" ]] && { RULE_SRC="$(cd "$(dirname "$f")" && pwd)/$(basename "$f")"; break; }
done
RULE_DST=/etc/udev/rules.d/99-gowin-fpga.rules
if (( NOUDEV )); then
    exit 0
fi
if [[ -z "$RULE_SRC" ]] || ! command -v udevadm >/dev/null; then
    echo "(the board's udev rule was not installed: no 99-gowin-fpga.rules or no udevadm here)"
    exit 0
fi
if [[ -r "$RULE_DST" ]] && cmp -s "$RULE_SRC" "$RULE_DST"; then
    echo "the board's udev rule is already installed ($RULE_DST)"
    exit 0
fi
echo
echo "Installing the udev rule for flashing the board, $RULE_DST"
echo "(so the programmer reaches it without sudo or unbind-ftdi.sh): sudo may ask for your password."
if sudo install -m 0644 -o root -g root "$RULE_SRC" "$RULE_DST" \
   && sudo udevadm control --reload-rules; then
    # a board plugged in now: the rule applied to it, without replugging
    sudo udevadm trigger --action=change --subsystem-match=usb --attr-match=idVendor=0403 2>/dev/null || true
    sudo udevadm trigger --action=change --subsystem-match=usb --attr-match=idVendor=33aa 2>/dev/null || true
    echo "installed $RULE_DST"
else
    echo "the udev rule was not installed. Later:"
    echo "    sudo install -m 0644 \"$RULE_SRC\" $RULE_DST"
    echo "    sudo udevadm control --reload-rules        (then replug the board)"
fi
