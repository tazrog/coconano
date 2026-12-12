#!/usr/bin/env bash
# Rebuild the board and everything made from it, then check it three ways.
#
#   1. build_pcb.py places, routes and pours          (KiCad's python)
#   2. DRC, errors AND warnings, must be zero
#   3. check_pcb.py: net list, connectivity, zones
#   4. Gerbers + drill -> fab/ and coconano_pcb-fab.zip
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
# the system KiCad (10.x): its pcbnew Python and kicad-cli
PY=python3
K=kicad-cli

$PY build_pcb.py > build.log 2>&1 || { tail -20 build.log; exit 1; }
tail -2 build.log
grep -q "UNROUTED: NONE" build.log || { echo "routing incomplete"; exit 1; }

$K pcb drc --severity-error --severity-warning --exit-code-violations \
   -o coconano_pcb-drc.rpt coconano_pcb.kicad_pcb 2>/dev/null | grep -E 'Found' 

$PY check_pcb.py 2>&1 | tail -1

rm -f fab/*
$K pcb export gerbers --output fab/ \
   --layers F.Cu,B.Cu,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts \
   coconano_pcb.kicad_pcb > /dev/null 2>&1
$K pcb export drill --output fab/ --excellon-separate-th --format excellon \
   coconano_pcb.kicad_pcb > /dev/null 2>&1
rm -f coconano_pcb-fab.zip
(cd fab && zip -q ../coconano_pcb-fab.zip ./*)

python3 - <<'EOF'
import json, re, sys
want = {(r, str(n)): net for net, mem in json.load(open("netlist.json")).items() for r, n in mem}
bad = 0
for layer in ("F_Cu.gtl", "B_Cu.gbl"):
    got, P = {}, None
    for line in open("fab/coconano_pcb-" + layer):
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

# check_pins.py reads board_geometry.json, so write it first
$PY export_geometry.py 2>&1 | grep wrote
python3 check_pins.py

for side in top bottom; do
  if [ $side = top ]; then L=F.Cu,F.Silkscreen,Edge.Cuts; else L=B.Cu,B.Silkscreen,Edge.Cuts; fi
  $K pcb export svg --mode-single --page-size-mode 2 --exclude-drawing-sheet \
     -l $L -o /tmp/coconano_pcb_$side.svg coconano_pcb.kicad_pcb > /dev/null 2>&1
  if command -v rsvg-convert > /dev/null; then
    rsvg-convert -w 1600 -b white /tmp/coconano_pcb_$side.svg -o board_${side}_layout.png
  else
    # no librsvg: plot a PDF instead and cut the board's 100 mm square out of
    # its page (the board sits at the page's top-left corner) at 1626 px
    $K pcb export pdf --mode-single -l $L -o /tmp/coconano_pcb_$side.pdf \
       coconano_pcb.kicad_pcb > /dev/null 2>&1
    pdftoppm -png -r 406.4 -x 0 -y 0 -W 1626 -H 1626 -singlefile \
       /tmp/coconano_pcb_$side.pdf board_${side}_layout
  fi
done
