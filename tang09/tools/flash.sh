#!/usr/bin/env bash
# flash.sh -- put the Tang09 bitstream on a Tang Nano 20K
#
#   tools/flash.sh sram    load the FPGA only (gone at power off)
#   tools/flash.sh flash   write the board's SPI flash (stays)
#
# Uses openFPGALoader if it is installed, otherwise Gowin's programmer_cli
# (set GOWIN=<install folder> if it is not in ~/Gowin*).  FS=<file> overrides
# the bitstream (default impl/pnr/tang09.fs).
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FS="${FS:-$DIR/../impl/pnr/tang09.fs}"
MODE="${1:-sram}"
[[ -f "$FS" ]] || { echo "no bitstream at $FS -- run 'make bitstream' first" >&2; exit 1; }
if OFL="$(command -v openFPGALoader)"; then
    case "$MODE" in
        flash) exec "$OFL" -b tangnano20k -f --verify "$FS" ;;
        sram)  exec "$OFL" -b tangnano20k -m "$FS" ;;
    esac
fi
CLI=""
for c in ${GOWIN:+"$GOWIN/Programmer/bin/programmer_cli"} "$HOME"/Gowin*/Programmer/bin/programmer_cli "$HOME"/Programmer/bin/programmer_cli; do
    [[ -x "$c" ]] && { CLI="$c"; break; }
done
[[ -n "$CLI" ]] || { echo "need openFPGALoader or Gowin's programmer_cli" >&2; exit 1; }
case "$MODE" in
    flash) OP=9 ;;       # SPI flash (as the CoCo 2 Nano's flash.sh)
    sram)  OP=2 ;;       # SRAM program
    *) echo "usage: $0 [sram|flash]" >&2; exit 2 ;;
esac
exec "$CLI" --device GW2AR-18C --run "$OP" --fsFile "$FS"
