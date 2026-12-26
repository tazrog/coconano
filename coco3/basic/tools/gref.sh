#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# gref.sh "PROGRAM LINES" SECS DUMP: run on the reference CoCo 3 (Disk BASIC, so
# the graphics pages are at $0E00 as ours) and print the screen and a dump
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf $t' EXIT; : > $t/a.dsk
$here/cocomini3 -K 3 -t ${2:-20} -c $here/../../roms/Disk21.bin -D $t/a.dsk -k "$1" ${3:+-d $3} $here/../../roms/coco3.rom
