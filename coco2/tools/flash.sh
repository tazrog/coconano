#!/usr/bin/env bash
# Program the CoCo 2 bitstream onto a Tang Nano 20K.
#
#   flash.sh sram    load into SRAM  -- volatile, gone at power off (default)
#   flash.sh flash   write to the on-board SPI flash -- survives power cycling
#   FS=other.fs flash.sh sram    the same, with another bitstream
#
# The same script runs in two places: tools/ in the project, where it programs
# impl/pnr/coco2.fs, and the top of a firmware zip (tools/make_firmware.py),
# where it programs the coco2.fs beside it.  So it must not assume the
# project, nor where Gowin is installed.
#
# Either programmer will do, tried in this order:
#   programmer_cli   Gowin's own: $GOWIN/Programmer/bin, the PATH, or a Gowin
#                    folder in the home directory or /opt
#   openFPGALoader   open source, packaged by most distributions
#                    (sudo apt install openfpgaloader)
# PROGRAMMER=gowin or PROGRAMMER=openfpgaloader picks one.
#
# If programmer_cli fails with "Cable failed to open via the channel", the
# ftdi_sio kernel driver has claimed the FTDI's interface 0 (the JTAG side).
# The udev rule 99-gowin-fpga.rules unbinds it, but only fires when the board
# is plugged in -- so simply unplug and replug the board.

set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# FS=<file> programs another bitstream (an A/B test, an archived build)
if [[ -z "${FS:-}" ]]; then
    if [[ -f "$DIR/coco2.fs" ]]; then
        FS="$DIR/coco2.fs"                     # unpacked firmware zip
    else
        FS="$DIR/../impl/pnr/coco2.fs"         # the project's tools/
    fi
fi

MODE="${1:-sram}"
case "$MODE" in
    sram)  WHAT="SRAM (volatile)" ;;
    flash) WHAT="SPI flash (persistent)" ;;
    *) echo "usage: $0 [sram|flash]" >&2; exit 2 ;;
esac

if [[ ! -f "$FS" ]]; then
    echo "no bitstream at $FS -- run 'make' first" >&2
    exit 1
fi
# programmer_cli does not resolve a relative --fsFile against our working
# directory ("Not found any data File"), so always hand it an absolute path.
FS="$(realpath "$FS")"

find_gowin() {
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

CLI="" OFL=""
case "${PROGRAMMER:-auto}" in
    gowin)          CLI="$(find_gowin)" || { echo "Gowin programmer_cli not found (set GOWIN=<install folder>)" >&2; exit 1; } ;;
    openfpgaloader) OFL="$(command -v openFPGALoader)" || { echo "openFPGALoader is not installed" >&2; exit 1; } ;;
    auto)           CLI="$(find_gowin)" || OFL="$(command -v openFPGALoader)" || true ;;
    *) echo "PROGRAMMER must be gowin or openfpgaloader" >&2; exit 2 ;;
esac
if [[ -z "$CLI" && -z "$OFL" ]]; then
    cat >&2 <<'MSG'
No FPGA programmer found. Install either of:

    openFPGALoader   sudo apt install openfpgaloader
    Gowin EDA        its Programmer/bin/programmer_cli (set GOWIN=<folder>)

MSG
    exit 1
fi

echo "Programming $WHAT from $(basename "$FS") ($(stat -c%s "$FS") bytes)"

if [[ -n "$OFL" ]]; then
    # openFPGALoader detaches ftdi_sio from the JTAG interface itself; it only
    # needs the USB node writable (99-gowin-fpga.rules, or its own udev rule).
    echo "using $OFL"
    if [[ "$MODE" == flash ]]; then
        exec "$OFL" -b tangnano20k -f --verify "$FS" "${@:2}"
    else
        exec "$OFL" -b tangnano20k -m "$FS" "${@:2}"
    fi
fi

# programmer_cli operation codes:
#   2  SRAM Program                   -- volatile, lost at power off
#   9  exFlash Erase,Program,Verify   -- the Tang Nano 20K's external SPI flash
# The GW2AR-18 has no embedded bitstream flash, so persistent programming goes
# to the external device.
OP=2; [[ "$MODE" == flash ]] && OP=9
echo "using $CLI"

if ! "$CLI" --scan-cables 2>&1 | grep -q "Cable found"; then
    echo "No programming cable found. Is the board plugged in?" >&2
    exit 1
fi

# a path to one of these files to type from here: "./unbind-ftdi.sh" when it
# is in this folder (sudo would look for a bare name on the PATH)
here() { local r; r=$(realpath --relative-to="$PWD" "$DIR/$1"); [[ "$r" == */* ]] || r="./$r"; echo "$r"; }

if ! "$CLI" --scan 2>&1 | grep -qE "device\(s\) found"; then
    cat >&2 <<MSG
The cable is visible but the FPGA is not answering. Almost always this is the
ftdi_sio kernel driver holding the JTAG interface. Fix it with:

    sudo $(here unbind-ftdi.sh)

or, once and for all, install the udev rule and replug the board:

    sudo cp $(here 99-gowin-fpga.rules) /etc/udev/rules.d/
    sudo udevadm control --reload-rules

MSG
    exit 1
fi

"$CLI" --device GW2AR-18C --run "$OP" --fsFile "$FS" "${@:2}"
