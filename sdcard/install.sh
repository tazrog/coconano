#!/usr/bin/env bash
# Add "CoCo Nano" to the desktop's application menu, for this user only, and
# the "coco" command to ~/.local/bin (coco help).
#
#   ./install.sh            install (or update after moving this folder)
#   ./install.sh --remove   take it out again
#   ./install.sh --no-udev  without the board's udev rule
#   ./install.sh --no-cmoc  without building the AICHAT disk's tools
#   ./install.sh --no-packages   without offering to install missing packages
#   ./install.sh --no-firewall   without opening the firewall for the servers
#   ./install.sh --yes      answer yes to every question (for a fresh system)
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
# On a fresh system (a CoCo Linux just installed from its ISO, or any
# Arch, Debian/Ubuntu or Fedora) it offers to install, with sudo, the
# packages the program and the Servers tab's installs need: GTK for Python,
# udisks2, dosfstools, alsa-utils, numpy, and git, make, gcc/g++, bison,
# flex and which to build tnfsd, lwtools, CMOC and ToolShed's decb, zstd to
# unpack Ollama, and openFPGALoader to flash the board (not if Gowin's own
# programmer_cli is here: flash.sh uses either).
#
# Last, it looks for the board on USB and asks its FPGA to answer, and says
# what is wrong if it does not.  That only reads: nothing is written to it.
#
# Then it builds the AICHAT disk's tools into ~/.local/bin, each only if it
# is missing (coco install aichat-tools): lwtools, CMOC and decb.
#
# And if a firewall (ufw or firewalld) is on, it lets the local network in
# to the TNFS server (16384) and the CoCoAI server (8642), so a FujiNet can
# reach them (coco install firewall).  Done here, at a terminal, sudo asks:
# the window can only ask through a desktop's polkit agent, and not every
# desktop has one.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP="$APPS/coconano.desktop"
BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"
COCO="$BIN/coco"                               # the terminal command
OLD_DESKTOP="$APPS/coco2-sdcard.desktop"     # the entry from before the rename (Nano SD Card)

NOUDEV=0
NOCMOC=0
NOPKG=0
NOFW=0
YES=0
for arg in "$@"; do
    case "$arg" in
    --no-udev) NOUDEV=1 ;;
    --no-cmoc|--no-aichat-tools) NOCMOC=1 ;;
    --no-packages) NOPKG=1 ;;
    --no-firewall) NOFW=1 ;;
    --yes|-y) YES=1 ;;
    esac
done

ask() {    # ask "question": yes with --yes, no when nobody is at a terminal
    (( YES )) && return 0
    [[ -t 0 ]] || return 1
    local a
    read -r -p "$1 [Y/n] " a || return 1
    [[ -z "$a" || "$a" == [Yy]* ]]
}

if [[ "${1:-}" == "--remove" ]]; then
    rm -f "$DESKTOP" "$OLD_DESKTOP"
    # the coco command, if it is this folder's
    [[ -L "$COCO" && "$(readlink -f "$COCO")" == "$HERE/coco" ]] && rm -f "$COCO" && echo "removed $COCO"
    command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true
    echo "removed $DESKTOP"
    exit 0
fi

# --- packages ------------------------------------------------------------------
# name to test : Arch package : Debian/Ubuntu package : Fedora package : why
NEEDS=(
  "gi:python-gobject gtk3:python3-gi gir1.2-gtk-3.0:python3-gobject gtk3:the window"
  "numpy:python-numpy:python3-numpy:python3-numpy:WAV tapes and the Capture tab"
  "udisksctl:udisks2:udisks2:udisks2:writing the card"
  "mkfs.vfat:dosfstools:dosfstools:dosfstools:Format FAT32"
  "arecord:alsa-utils:alsa-utils:alsa-utils:recording on the Capture tab"
  "git:git:git:git:the TNFS server and ToolShed's sources"
  "make:make:make:make:building tnfsd, lwtools, CMOC and decb"
  "gcc:gcc:gcc:gcc:building tnfsd, lwtools and decb"
  "g++:gcc:g++:gcc-c++:building CMOC"
  "bison:bison:bison:bison:building CMOC"
  "flex:flex:flex:flex:building CMOC"
  "which:which:debianutils:which:building CMOC"
  "tar:tar:tar:tar:unpacking lwtools and CMOC"
  "zstd:zstd:zstd:zstd:unpacking Ollama for the CoCoAI server"
  "programmer:openfpgaloader:openfpgaloader:openfpgaloader:flashing the board"
)
find_gowin() {    # Gowin's programmer_cli, looked for where flash.sh looks
    local c
    for c in ${GOWIN:+"$GOWIN/Programmer/bin/programmer_cli"} \
             "$(command -v programmer_cli || true)" \
             "$HOME"/Gowin*/Programmer/bin/programmer_cli \
             "$HOME"/Programmer/bin/programmer_cli \
             /opt/[Gg]owin*/Programmer/bin/programmer_cli; do
        [[ -n "$c" && -x "$c" ]] && { echo "$c"; return 0; }
    done
    return 1
}
have() {
    case "$1" in
    gi) python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' 2>/dev/null ;;
    numpy) python3 -c 'import numpy' 2>/dev/null ;;
    zstd) zstd --version >/dev/null 2>&1 ;;     # there, and able to run
    programmer) command -v openFPGALoader >/dev/null || find_gowin >/dev/null ;;
    *) command -v "$1" >/dev/null ;;
    esac
}
if command -v pacman >/dev/null; then PM=arch; col=2
elif command -v apt-get >/dev/null; then PM=debian; col=3
elif command -v dnf >/dev/null; then PM=fedora; col=4
else PM=""; col=3
fi
pkgs=()
for n in "${NEEDS[@]}"; do
    IFS=: read -r test arch deb fed why <<<"$n"
    have "$test" && continue
    case $col in 2) p=$arch ;; 3) p=$deb ;; 4) p=$fed ;; esac
    echo "missing: $p  ($why)"
    for w in $p; do [[ " ${pkgs[*]} " == *" $w "* ]] || pkgs+=("$w"); done
done
if ((${#pkgs[@]})); then
    case $PM in
    arch) PMCMD=(sudo pacman -S --needed --noconfirm) ;;
    debian) PMCMD=(sudo apt-get install -y) ;;
    fedora) PMCMD=(sudo dnf install -y) ;;
    *) PMCMD=() ;;
    esac
    CMD=()
    (( ${#PMCMD[@]} )) && CMD=("${PMCMD[@]}" "${pkgs[@]}")
    if (( ${#CMD[@]} )) && (( ! NOPKG )) && ask "Install them now (${CMD[*]})?"; then
        [[ $PM == debian ]] && sudo apt-get update -q || true
        if ! "${CMD[@]}"; then
            # an older release may not have openfpgaloader, and one unknown
            # name stops the whole command: the others without it
            rest=()
            for w in "${pkgs[@]}"; do [[ $w == openfpgaloader ]] || rest+=("$w"); done
            if (( ${#rest[@]} == 0 || ${#rest[@]} == ${#pkgs[@]} )) || ! "${PMCMD[@]}" "${rest[@]}"; then
                echo "the packages were not all installed: see above"
            fi
        fi
        # dnf can put a newer zstd beside the older libzstd, where it cannot run
        if [[ $PM == fedora ]] && ! have zstd; then
            sudo dnf upgrade -y libzstd || true
        fi
    elif (( ${#CMD[@]} )); then
        echo "To install them:  ${CMD[*]}"
    else
        echo "Install them with your system's package manager."
    fi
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

# --- the AICHAT disk's tools: lwtools, CMOC, decb ----------------------------
if (( ! NOCMOC )); then
    echo
    echo "The AICHAT disk's tools (lwtools, CMOC, decb), each built into $BIN if missing:"
    (cd "$HERE" && python3 servers.py aichat-tools) \
        || echo "Not all were built (see above). Later: coco install aichat-tools   (or ./install.sh again)"
fi

# --- the firewall, for the TNFS and CoCoAI servers ---------------------------
if (( ! NOFW )); then
    FW="$(cd "$HERE" && python3 -c 'import servers; print(servers.firewall())' 2>/dev/null || true)"
    if [[ -n "$FW" ]]; then
        SHUT="$(cd "$HERE" && python3 -c '
import servers, sdcore
s = servers.settings(sdcore.load_config())
ports = servers.TNFS_PORTS + servers.CoCoAIServer(s).ports()
print(" ".join(f"{p}/{q}" for p, q in ports if servers.port_allowed(p, q) is not True))' 2>/dev/null || true)"
        if [[ -z "$SHUT" ]]; then
            echo "the firewall ($FW) already lets a FujiNet reach the TNFS and CoCoAI servers"
        elif ask "The firewall ($FW) keeps $SHUT out, so a FujiNet cannot reach the TNFS and CoCoAI servers. Let the local network in (sudo)?"; then
            (cd "$HERE" && python3 servers.py firewall) || echo "Later: coco install firewall"
        else
            echo "the firewall still keeps $SHUT out. Later: coco install firewall"
        fi
    fi
fi

# --- the board's udev rule ---------------------------------------------------
udev_rule() {
    local f src="" dst=/etc/udev/rules.d/99-gowin-fpga.rules
    # this folder's copy first, then the project's
    for f in "$HERE/99-gowin-fpga.rules" "$HERE/../tools/99-gowin-fpga.rules" \
             "$HERE/../coco2/tools/99-gowin-fpga.rules"; do
        [[ -f "$f" ]] && { src="$(cd "$(dirname "$f")" && pwd)/$(basename "$f")"; break; }
    done
    if [[ -z "$src" ]] || ! command -v udevadm >/dev/null; then
        echo "(the board's udev rule was not installed: no 99-gowin-fpga.rules or no udevadm here)"
        return 0
    fi
    if [[ -r "$dst" ]] && cmp -s "$src" "$dst"; then
        echo "the board's udev rule is already installed ($dst)"
        return 0
    fi
    echo
    echo "Installing the udev rule for flashing the board, $dst"
    echo "(so the programmer reaches it without sudo or unbind-ftdi.sh): sudo may ask for your password."
    if sudo install -m 0644 -o root -g root "$src" "$dst" \
       && sudo udevadm control --reload-rules; then
        # a board plugged in now: the rule applied to it, without replugging
        sudo udevadm trigger --action=change --subsystem-match=usb --attr-match=idVendor=0403 2>/dev/null || true
        sudo udevadm trigger --action=change --subsystem-match=usb --attr-match=idVendor=33aa 2>/dev/null || true
        udevadm settle --timeout=5 2>/dev/null || true
        echo "installed $dst"
    else
        echo "the udev rule was not installed. Later:"
        echo "    sudo install -m 0644 \"$src\" $dst"
        echo "    sudo udevadm control --reload-rules        (then replug the board)"
    fi
}

# --- can this PC flash the board? ---------------------------------------------
check_board() {    # only reads: the USB device, then the FPGA's ID over JTAG
    local d dev="" node cli out
    echo
    if ! have programmer; then
        echo "FLASHING WILL NOT WORK YET: no FPGA programmer is installed."
        echo "    Install the package openfpgaloader, or run ./install.sh again and answer yes."
    fi
    for d in /sys/bus/usb/devices/*; do
        [[ -r "$d/idVendor" && -r "$d/idProduct" ]] || continue
        case "$(<"$d/idVendor"):$(<"$d/idProduct")" in
        0403:6010) dev=$d; break ;;
        esac
    done
    if [[ -z "$dev" ]]; then
        echo "The board is not plugged in (no Tang Nano 20K on USB), so it was not checked."
        echo "    If it is plugged in, try another cable: many USB-C cables only carry power."
        return 0
    fi
    node=$(printf '/dev/bus/usb/%03d/%03d' "$(<"$dev/busnum")" "$(<"$dev/devnum")")
    echo "The PC sees the board: $(cat "$dev/product" 2>/dev/null || echo "USB 0403:6010") ($node)"
    if [[ ! -w "$node" ]]; then
        echo "    but this user may not write to it: unplug the board and plug it back in."
        return 0
    fi
    have programmer || return 0
    # flash.sh's order: Gowin's programmer, else openFPGALoader
    if cli=$(find_gowin); then
        out=$(timeout 30 "$cli" --scan 2>&1 | tr -d '\0') || true
        [[ "$out" == *"device(s) found"* ]] && { echo "The FPGA answers: it is ready to flash."; return 0; }
    else
        out=$(timeout 30 openFPGALoader -b tangnano20k --detect 2>&1 | tr -d '\0') || true
        [[ "$out" == *GW2A* ]] && { echo "The FPGA answers: it is ready to flash."; return 0; }
    fi
    echo "    but its FPGA does not answer. Unplug the board, plug it back in, and run"
    echo "    ./install.sh again. The programmer said:"
    sed 's/^/      /' <<<"$out"
}

(( NOUDEV )) || udev_rule
check_board
