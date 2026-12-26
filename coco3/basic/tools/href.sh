#!/bin/bash
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
# href.sh "KEYS" SECS [PHYS:LEN]: the reference CoCo 3 ROM; screen and a physical dump
here=$(cd "$(dirname "$0")" && pwd)
$here/cocomini3 -K 3 -t ${2:-20} -k "$1" ${3:+-y $3} $here/../../roms/coco3.rom
