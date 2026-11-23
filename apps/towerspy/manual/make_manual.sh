#!/usr/bin/env bash
# Build apps/towerspy/TOWERSPY_Manual.pdf from manual/towerspy_manual.html.
#
#   1. build.py builds the game.
#   2. manual/shots.py plays it in cocomini3 and takes every picture in the
#      manual (manual/img/).  Skip it with NO_SCREENS=1 when the game has not
#      changed -- it takes a few minutes.
#   3. Headless Chromium prints the page.  It honours @page and its margin
#      boxes, which is where the page numbers come from.  The look is the
#      CoCo Nano manuals' own, docs/manual.css.
set -e
cd "$(dirname "$0")/.."
APP="$PWD"
OUT="$APP/TOWERSPY_Manual.pdf"

python3 build.py
[ -n "$NO_SCREENS" ] || python3 manual/shots.py

args=(--headless --no-sandbox --disable-gpu --no-pdf-header-footer
      --print-to-pdf="$OUT" "file://$APP/manual/towerspy_manual.html")
if command -v chromium >/dev/null; then
    chromium "${args[@]}" 2>/dev/null
elif command -v google-chrome-stable >/dev/null; then
    google-chrome-stable "${args[@]}" 2>/dev/null
elif command -v flatpak >/dev/null; then
    flatpak run --filesystem="$APP/../.." com.google.Chrome "${args[@]}" 2>/dev/null
else
    echo "no Chromium or Chrome here: open manual/towerspy_manual.html in a browser" >&2
    echo "and print it to PDF (File > Print > Save to PDF)" >&2
    exit 1
fi
echo "built $OUT"
