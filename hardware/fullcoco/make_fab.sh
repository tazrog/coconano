#!/usr/bin/env bash
# Rebuild the Full CoCo board and everything made from it, and check it.
#   1. footprints.py, build_pcb.py: footprints, placement, routing, pour
#   2. DRC, errors AND warnings, must be zero
#   3. check_pcb.py: every pad's net against netlist.json, the key matrix
#      against layout.py, and no SMD pads
#   4. Gerbers + drill -> fab/ and fullcoco-fab.zip
#   5. every copper pad's net read back out of the Gerbers' own attributes
#   6. layout PNGs, board_geometry.json (the case is drawn from it) and the
#      Pico's keymatrix.h
# Any step failing stops the script.  Uses the system KiCad (10.x).
set -euo pipefail
cd "$(dirname "$0")"
python3 footprints.py
python3 build_pcb.py > build.log 2>&1 || { tail -20 build.log; exit 1; }
tail -2 build.log
grep -q "UNROUTED: NONE" build.log || { echo "routing incomplete"; exit 1; }
kicad-cli pcb drc --severity-error --severity-warning --exit-code-violations \
   -o fullcoco-drc.rpt fullcoco.kicad_pcb 2>/dev/null | grep -E 'Found'
python3 check_pcb.py | tail -2
rm -rf fab; mkdir fab
kicad-cli pcb export gerbers --output fab/ \
   --layers F.Cu,B.Cu,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts \
   fullcoco.kicad_pcb > /dev/null 2>&1
kicad-cli pcb export drill --output fab/ --excellon-separate-th --format excellon \
   fullcoco.kicad_pcb > /dev/null 2>&1
rm -f fullcoco-fab.zip; (cd fab && zip -q ../fullcoco-fab.zip ./*)
python3 - <<'PY'
import json, re, sys
want = {(r, str(n)): net for net, mem in json.load(open("netlist.json")).items() for r, n in mem}
bad = 0
for layer in ("F_Cu.gtl", "B_Cu.gbl"):
    got, P, N = {}, None, None
    for line in open("fab/fullcoco-" + layer):
        m = re.match(r"%TO\.P,([^,*]+),([^,*]+)", line)
        if m: P = (m.group(1), m.group(2))
        m = re.match(r"%TO\.N,([^*]*)\*%", line)
        if m: N = m.group(1)
        if line.startswith("%TD*%"): P = None
        if P and line.rstrip().endswith("D03*"): got.setdefault(P, set()).add(N)
    for k, net in want.items():
        if got.get(k) != {net}:
            print("GERBER MISMATCH", layer, k, "want", net, "got", got.get(k)); bad += 1
print("gerbers: %d pads checked per layer, %d problems" % (len(want), bad))
sys.exit(1 if bad else 0)
PY
for side in top bottom; do
  if [ $side = top ]; then L=F.Cu,F.Silkscreen,Edge.Cuts; else L=B.Cu,B.Silkscreen,Edge.Cuts; fi
  kicad-cli pcb export svg --mode-single --page-size-mode 2 --exclude-drawing-sheet \
     -l $L -o /tmp/fullcoco_$side.svg fullcoco.kicad_pcb > /dev/null 2>&1
  rsvg-convert -w 2400 -b white /tmp/fullcoco_$side.svg -o board_${side}_layout.png
done
python3 export_geometry.py | grep wrote
python3 layout.py | tail -1
