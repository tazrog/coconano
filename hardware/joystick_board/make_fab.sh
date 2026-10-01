#!/usr/bin/env bash
# Rebuild the board and everything made from it, then check it three ways.
#
#   1. build_pcb.py places, routes and pours          (KiCad's python)
#   2. DRC, errors AND warnings, must be zero
#   3. check_pcb.py: net list, connectivity, zones
#   4. Gerbers + drill -> fab/ and coco2_joystick-fab.zip
#   5. every copper pad's net read back out of the Gerbers' own %TO attributes
#      and compared with netlist.json -- independent of KiCad's database
#   6. check_pins.py: the net table itself against Sipeed's pin labels,
#      coco2.cst, the Pico and MCP3008 datasheets, and the drilled row spacing
#   7. top/bottom layout PNGs and board_geometry.json (the case and the manual
#      pictures are drawn from it)
#
# Any step failing stops the script.
set -euo pipefail
cd "$(dirname "$0")"
PY="flatpak run --command=python3 --filesystem=home org.kicad.KiCad"
K="flatpak run --command=kicad-cli --filesystem=home org.kicad.KiCad"

$PY build_pcb.py > build.log 2>&1 || { tail -20 build.log; exit 1; }
tail -2 build.log
grep -q "UNROUTED: NONE" build.log || { echo "routing incomplete"; exit 1; }

$K pcb drc --severity-error --severity-warning --exit-code-violations \
   -o coco2_joystick-drc.rpt coco2_joystick.kicad_pcb | tail -2

$PY check_pcb.py 2>&1 | tail -1

rm -f fab/*
$K pcb export gerbers --output fab/ \
   --layers F.Cu,B.Cu,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts \
   coco2_joystick.kicad_pcb > /dev/null
$K pcb export drill --output fab/ --excellon-separate-th --format excellon \
   coco2_joystick.kicad_pcb > /dev/null
rm -f coco2_joystick-fab.zip
(cd fab && zip -q ../coco2_joystick-fab.zip ./*)

python3 - <<'EOF'
import json, re, sys
want = {(r, str(n)): net for net, mem in json.load(open("netlist.json")).items() for r, n in mem}
bad = 0
for layer in ("F_Cu.gtl", "B_Cu.gbl"):
    got, P = {}, None
    for line in open("fab/coco2_joystick-" + layer):
        m = re.match(r"%TO\.P,([^,*]+),([^,*]+)", line)
        if m: P = (m.group(1), m.group(2))
        m = re.match(r"%TO\.N,([^*]*)\*%", line)
        if m: N = m.group(1)
        if line.startswith("%TD*%"): P = None
        if P and line.rstrip().endswith("D03*"): got.setdefault(P, set()).add(N)
    for k, net in want.items():
        if got.get(k) != {net}:
            print("GERBER MISMATCH", layer, k, "want", net, "got", got.get(k)); bad += 1
    for k, v in got.items():
        if k not in want and v - {"N/C", ""}:
            print("GERBER EXTRA NET", layer, k, v); bad += 1
print("gerbers: %d pads checked per layer, %d problems" % (len(want), bad))
sys.exit(1 if bad else 0)
EOF

python3 check_pins.py

mkdir -p .pngtmp
$K pcb export svg --mode-single --page-size-mode 2 --exclude-drawing-sheet \
   -l F.Cu,F.Silkscreen,Edge.Cuts -o .pngtmp/top.svg coco2_joystick.kicad_pcb > /dev/null
$K pcb export svg --mode-single --page-size-mode 2 --exclude-drawing-sheet \
   -l B.Cu,B.Silkscreen,Edge.Cuts -o .pngtmp/bot.svg coco2_joystick.kicad_pcb > /dev/null
( cd .pngtmp
  for n in top bot; do
    echo "<html><body style=\"margin:0;background:#fff\"><img src=\"$n.svg\" style=\"display:block;width:1800px;height:990px\"></body></html>" > $n.html
    flatpak run --filesystem="$PWD" com.google.Chrome --headless --no-sandbox --disable-gpu \
      --hide-scrollbars --window-size=1800,990 --screenshot="$PWD/$n.png" "file://$PWD/$n.html" 2>/dev/null
  done )
cp .pngtmp/top.png board_top_layout.png
cp .pngtmp/bot.png board_bottom_layout.png
rm -rf .pngtmp
$PY export_geometry.py 2>&1 | grep wrote
