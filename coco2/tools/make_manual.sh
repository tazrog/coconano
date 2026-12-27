#!/usr/bin/env bash
# Build the four manuals:
#     ../docs/CoCo_Nano_Build_Manual.pdf       from ../docs/build_manual.html
#     ../docs/CoCo_Nano_Operators_Manual.pdf   from ../docs/operator_manual.html
#     ../docs/SUPER_COCO_NANO_BASIC_Manual.pdf from ../docs/scnbasic_manual.html
#     ../docs/SUPER_COCO2_NANO_BASIC_Manual.pdf from ../docs/superb2_manual.html
# All use docs/manual.css.  The two BASIC manuals' programs, screens and
# pictures come from coco3/basic/tools/manual_examples.py --write and
# coco2/superbasic/tools/manual_examples.py --write, run when one changes.
#
#   1. tools/manual_screens.py redraws the menu pictures in the Operator's
#      Manual from the real menu RTL (docs/img/menu/).  Skip it with
#      NO_SCREENS=1 when the menu has not changed -- it takes a few minutes.
#      The SD card program's tabs (docs/img/sdtool/) are drawn by
#      tools/sdtool_screens.py ROMDIR, run by hand when the program changes:
#      it needs your own ROM files, so it is not part of this build.
#   2. tools/build_manual.py redraws every other picture -- the breadboard
#      stages from gen_breadboard.py, the assembly steps from gen_assembly.py
#      -- then numbers the sections and figures of all the books together, fills
#      in every cross-reference (one into the other book reads "the Build
#      Manual, section N"), writes the contents and splices in the breadboard
#      step lists.  The sources are written with IDs, never numbers, so
#      nothing here can go stale.
#   3. Chromium prints each one, headless.  It is the engine here that
#      honours @page and @page margin boxes, which is where the page numbers
#      come from.  Every page is portrait.
#
# Chromium: the system one (Arch: pacman -S chromium) if there is one,
# otherwise Google Chrome's flatpak, which needs --filesystem to see the
# project -- the whole coco2 tree, not just docs/, because the design section
# shows the copper plots straight out of hardware/coconano_pcb/.
#
# If the board changes, re-export its geometry first so the assembly pictures
# follow it:
#     cd ../hardware/coconano_pcb
#     flatpak run --command=python3 org.kicad.KiCad export_geometry.py
set -e
cd "$(dirname "$0")/.."
ROOT="$PWD"
D="$(dirname "$ROOT")/docs"

[ -n "$NO_SCREENS" ] || python3 tools/manual_screens.py
python3 tools/build_manual.py

print_pdf() {    # print_pdf <built html> <pdf>
    local args=(--headless --no-sandbox --disable-gpu --no-pdf-header-footer
                --print-to-pdf="$2" "file://$1")
    if command -v chromium >/dev/null; then
        chromium "${args[@]}" 2>/dev/null
    elif command -v google-chrome-stable >/dev/null; then
        google-chrome-stable "${args[@]}" 2>/dev/null
    else
        flatpak run --filesystem="$(dirname "$ROOT")" com.google.Chrome "${args[@]}" 2>/dev/null
    fi
}

for book in build:CoCo_Nano_Build_Manual operator:CoCo_Nano_Operators_Manual \
            scnbasic:SUPER_COCO_NANO_BASIC_Manual \
            superb2:SUPER_COCO2_NANO_BASIC_Manual; do
    src="$D/.${book%%:*}_built.html"
    out="$D/${book#*:}.pdf"
    print_pdf "$src" "$out"
    rm -f "$src"
    echo "built $out -- $(pdfinfo "$out" | awk '/^Pages/{print $2}') pages"
done
