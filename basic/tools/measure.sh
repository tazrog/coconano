#!/bin/bash
# measure.sh: every source file's size once branches are relaxed, built with
# the halves apart (NOCHK) so that a half that is too full still measures
cd "$(dirname "$0")/.."
python3 tools/relax.py src build/measure nanobasic.asm ../measure.bin -DNOCHK >/dev/null || exit 1
python3 tools/sizes.py build/measure.lst | head -1 | tr '(' '\n' | grep asm | tr -d "),'[]" | sort -k2 -n -r
