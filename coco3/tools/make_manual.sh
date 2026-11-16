#!/usr/bin/env bash
# Build docs/CoCo2_Nano_Manual.pdf from docs/coco2_nano_manual.html.
#
#   1. tools/build_manual.py redraws every picture -- the breadboard stages
#      from gen_breadboard.py, the assembly steps from gen_assembly.py -- then
#      numbers the sections and figures, fills in every cross-reference, writes
#      the contents and splices in the breadboard step lists.  The source is
#      written with IDs, never numbers, so nothing here can go stale.
#   2. headless Chrome prints it.  It is the only engine here that honours
#      @page and @page margin boxes, which is where the page numbers come
#      from.  Every page is portrait: the breadboard pictures used to print
#      on landscape pages of their own, and now run the full text width, with
#      close-ups for the busy parts.
#
# Page numbers used to be stamped on afterwards with ghostscript, because the
# Chrome of the day had no margin boxes.  Chrome 131 and later does, so that
# step is gone.
#
# Chrome is the flatpak, so it needs --filesystem to see the project: its
# sandbox carries xdg-documents and xdg-download only.  The whole coco2 tree,
# not just docs/, because the design section shows the copper plots straight
# out of hardware/joystick_board/.
#
# If the board changes, re-export its geometry first so the assembly pictures
# follow it:
#     cd ../hardware/coconanopcb
#     flatpak run --command=python3 org.kicad.KiCad export_geometry.py
set -e
cd "$(dirname "$0")/.."
ROOT="$PWD"
D="$ROOT/docs"
OUT="$D/CoCo2_Nano_Manual.pdf"

python3 tools/build_manual.py

flatpak run --filesystem="$(dirname "$ROOT")" com.google.Chrome \
    --headless --no-sandbox --disable-gpu --no-pdf-header-footer \
    --print-to-pdf="$OUT" "file://$D/.manual_built.html" 2>/dev/null

rm -f "$D/.manual_built.html"
echo "built $OUT -- $(pdfinfo "$OUT" | awk '/^Pages/{print $2}') pages"
