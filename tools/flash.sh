#!/usr/bin/env bash
# Program the CoCo 2 bitstream onto a Tang Nano 20K.
#
#   flash.sh sram    load into SRAM  -- volatile, gone at power off (default)
#   flash.sh flash   write to the on-board SPI flash -- survives power cycling
#   FS=other.fs flash.sh sram    the same, with another bitstream
#
# If this fails with "Cable failed to open via the channel", the ftdi_sio
# kernel driver has claimed the FTDI's interface 0 (the JTAG side).  The udev
# rule in /etc/udev/rules.d/70-gowin-fpga.rules unbinds it, but only fires when
# the board is plugged in -- so simply unplug and replug the board.

set -euo pipefail

GOWIN="${GOWIN:-/home/tazrog/Gowin_V1.9.11.03_Education_Linux}"
CLI="$GOWIN/Programmer/bin/programmer_cli"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# FS=<file> programs another bitstream (an A/B test, an archived build)
FS="${FS:-$HERE/impl/pnr/coco2.fs}"

# programmer_cli operation codes:
#   2  SRAM Program                   -- volatile, lost at power off
#   9  exFlash Erase,Program,Verify   -- the Tang Nano 20K's external SPI flash
# The GW2AR-18 has no embedded bitstream flash, so persistent programming goes
# to the external device.
MODE="${1:-sram}"
case "$MODE" in
    sram)  OP=2 ; WHAT="SRAM (volatile)" ;;
    flash) OP=9 ; WHAT="SPI flash (persistent)" ;;
    *) echo "usage: $0 [sram|flash]" >&2; exit 2 ;;
esac

if [[ ! -f "$FS" ]]; then
    echo "no bitstream at $FS -- run 'make' first" >&2
    exit 1
fi

echo "Programming $WHAT from $(basename "$FS") ($(stat -c%s "$FS") bytes)"

if ! "$CLI" --scan-cables 2>&1 | grep -q "Cable found"; then
    echo "No programming cable found. Is the board plugged in?" >&2
    exit 1
fi

if ! "$CLI" --scan 2>&1 | grep -qE "device\(s\) found"; then
    cat >&2 <<'MSG'
The cable is visible but the FPGA is not answering. Almost always this is the
ftdi_sio kernel driver holding the JTAG interface. Fix it with:

    sudo ./tools/unbind-ftdi.sh

MSG
    exit 1
fi

"$CLI" --device GW2AR-18C --run "$OP" --fsFile "$FS" "${@:2}"
