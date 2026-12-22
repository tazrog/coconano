#!/usr/bin/env bash
# Add "CoCo Nano" to the desktop's application menu, for this user only, and
# the "coco" command to ~/.local/bin (coco help).
#
#   ./install.sh            install (or update after moving this folder)
#   ./install.sh --remove   take it out again
#   ./install.sh --no-udev  without the board's udev rule
#   ./install.sh --no-cmoc  without building CMOC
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
#
# And it builds CMOC, the 6809 C compiler the CoCo's AICHAT disk is built
# with, into ~/.local/bin (coco install cmoc), when there is no cmoc yet:
# downloaded from sarrazip.com, its SHA-256 checked, configure, make, make
# install.  It needs lwtools (lwasm, lwlink), make and g++.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP="$APPS/coconano.desktop"
BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"
COCO="$BIN/coco"                               # the terminal command
OLD_DESKTOP="$APPS/coco2-sdcard.desktop"     # the entry from before the rename (Nano SD Card)

NOUDEV=0
NOCMOC=0
for arg in "$@"; do
    case "$arg" in
    --no-udev) NOUDEV=1 ;;
    --no-cmoc) NOCMOC=1 ;;
    esac
done

if [[ "${1:-}" == "--remove" ]]; then
    rm -f "$DESKTOP" "$OLD_DESKTOP"
    # the coco command, if it is this folder's
    [[ -L "$COCO" && "$(readlink -f "$COCO")" == "$HERE/coco" ]] && rm -f "$COCO" && echo "removed $COCO"
    command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
    echo "removed $DESKTOP"
    exit 0
fi

missing=()
python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' \
    2>/dev/null || missing+=("python3-gi gir1.2-gtk-3.0")
python3 -c 'import numpy' 2>/dev/null || missing+=("python3-numpy (for WAV tapes and the Capture tab)")
command -v arecord >/dev/null || missing+=("alsa-utils (only for recording on the Capture tab)")
command -v udisksctl >/dev/null || missing+=("udisks2")
command -v mkfs.vfat >/dev/null || missing+=("dosfstools (only for Format FAT32)")
if ((${#missing[@]})); then
    echo "Some packages are missing:"
    printf '  %s\n' "${missing[@]}"
    echo "On Ubuntu / Pop!_OS:  sudo apt install python3-gi gir1.2-gtk-3.0 python3-numpy udisks2 dosfstools alsa-utils"
fi

chmod +x "$HERE/nano_sdcard.py" "$HERE/fatscan.py" "$HERE/coco"
mkdir -p "$APPS"
rm -f "$OLD_DESKTOP"
cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=CoCo Nano
GenericName=CoCo Nano SD card, emulator and capture
Comment=Set up the SD card and the board for the CoCo Nano, run the emulator, capture cartridges and tapes from a real CoCo
Exec="$HERE/nano_sdcard.py"
Path=$HERE
Icon=$HERE/icon.png
Terminal=false
Categories=Utility;
Keywords=CoCo;Tandy;FPGA;SD;cartridge;emulator;cassette;
StartupWMClass=coconano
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

# --- the coco command --------------------------------------------------------
mkdir -p "$BIN"
if [[ -e "$COCO" && ! -L "$COCO" ]]; then
    echo "$COCO is already there and is not this program's: the coco command was not installed"
else
    ln -sfn "$HERE/coco" "$COCO"
    echo "installed the coco command: $COCO (coco help)"
    case ":$PATH:" in
    *":$BIN:"*) ;;
    *) echo "  $BIN is not on your PATH: add  export PATH=\"$BIN:\$PATH\"  to ~/.bashrc" ;;
    esac
fi
echo "Find \"CoCo Nano\" in the application menu, or type: coco"

# --- CMOC, for building the AICHAT disk --------------------------------------
if (( ! NOCMOC )); then
    if command -v cmoc >/dev/null || [[ -x "$BIN/cmoc" ]]; then
        echo "cmoc is already installed"
    else
        echo
        echo "Building CMOC (the 6809 C compiler for the AICHAT disk) into $BIN: a few minutes"
        (cd "$HERE" && python3 servers.py cmoc) \
            || echo "CMOC was not installed (see above). Later: coco install cmoc   (or ./install.sh again)"
    fi
fi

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
