#!/usr/bin/env bash
# Build apps/finance/NANO_LEDGER_Manual.pdf from manual/ledger_manual.html.
#
#   1. build.py --demo builds the program and the demonstration ledger.
#   2. manual/shots.py runs the program on that ledger in cocomini and takes
#      every picture in the manual (manual/img/).  Skip it with NO_SCREENS=1
#      when the program has not changed -- it takes a few minutes.
#   3. Headless Chromium prints the page.  It honours @page and its margin
#      boxes, which is where the page numbers come from.  The look is the
#      CoCo Nano manuals' own, docs/manual.css.
set -e
cd "$(dirname "$0")/.."
APP="$PWD"
OUT="$APP/NANO_LEDGER_Manual.pdf"

python3 build.py --demo
[ -n "$NO_SCREENS" ] || { python3 manual/shots.py && python3 manual/shots.py --coco3; }

args=(--headless --no-sandbox --disable-gpu --no-pdf-header-footer
      --print-to-pdf="$OUT" "file://$APP/manual/ledger_manual.html")
if command -v chromium >/dev/null; then
    chromium "${args[@]}" 2>/dev/null
elif command -v google-chrome-stable >/dev/null; then
    google-chrome-stable "${args[@]}" 2>/dev/null
else
    flatpak run --filesystem="$(dirname "$(cd "$APP/../.." && pwd)")" com.google.Chrome "${args[@]}" 2>/dev/null
fi
echo "built $OUT -- $(pdfinfo "$OUT" | awk '/^Pages/{print $2}') pages"
