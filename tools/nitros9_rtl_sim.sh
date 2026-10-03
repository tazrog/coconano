#!/bin/sh
# NitrOS-9 floppy boot on the real RTL: sim/rtl/tb_nitros9.v.
#
#   tools/nitros9_rtl_sim.sh <disk.dsk> [+halt=0]
#
# Runs in build/simdir (where ram_decb_ok.bin, the RAM at Disk BASIC's OK
# prompt, and disk11.rom live).  SD_LATENCY 27000 clocks is 1 ms a sector, a
# card's real figure.  About 0.6 s of wall clock per millisecond simulated,
# so a boot to the shell is the better part of an hour: run it in the
# background.
set -e
D=$(readlink -f "$1"); shift
[ -f "$D" ] || { echo "no disk image: $D"; exit 1; }
cd "$(dirname "$0")/../build/simdir"
S=../../src
iverilog -g2012 -s tb_nitros9 -DSD_LATENCY=27000 -DWARM_MS=200 -DKEY_MS=60 -DLIMIT_MS=12000 \
  -o tb_nitros9.vvp ../../sim/rtl/tb_nitros9.v ../../sim/rtl/gowin_prims.v \
  $S/cpu/cpu6809e.v $S/io/sam.v $S/mem/coco_memory.v $S/io/pia6821.v $S/io/fdc1793.v \
  $S/video/video_timing.v $S/video/mc6847.v
exec vvp -n tb_nitros9.vvp +dsk="$D" +skipmotor=1 "$@"
