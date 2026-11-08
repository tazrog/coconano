# CoCo 2 on Tang Nano 20K
GOWIN ?= /home/tazrog/Gowin_V1.9.11.03_Education_Linux
GW_SH  = $(GOWIN)/IDE/bin/gw_sh

.PHONY: all roms clean flash sram firmware report sim check

all: impl/pnr/coco2.fs

# The Gowin Tcl shell resolves every path relative to its working directory,
# so the build must run from the project root.
#
# The prerequisites are the ROM HEX FILES, not the phony `roms` target that
# makes them.  Depending on a phony target made the bitstream unconditionally
# out of date, so `make all` -- and therefore every `make flash` -- rebuilt it
# from scratch whether or not a source had changed.
#
# That is not a tidiness point.  It meant a bitstream could be checked here and
# a DIFFERENT one programmed a minute later, and on a part where placement
# decides whether the design routes at all, those are not interchangeable: two
# builds of identical sources at 98% of the CLS came out one working and one
# dead with "DesRoute failed".  `make flash` now programs the artifact that was
# checked, or rebuilds it because something really did change.
# The file list is build.tcl's, not a glob, so nothing that is not compiled can
# force a rebuild.  (It used to guard src/superseded, RTL kept for reference;
# that moved to ../coco2-backup/ on 2026-09-20.)
RTL := $(shell sed -n 's|^add_file -type verilog \./||p' build.tcl)

impl/pnr/coco2.fs: $(RTL) \
                   constraints/coco2.cst constraints/coco2.sdc \
                   src/mem/rom_basic.hex src/video/charrom.hex
	# coco_memory.v reads both by bare name, which Gowin resolves against
	# the project root: real copies there, not symlinks, so the folder backs up
	cp src/mem/rom_basic.hex src/video/charrom.hex .
	python3 tools/check_states.py
	python3 tools/version.py next
	# gw_sh still starts Qt; headless, it must not look for a display
	QT_QPA_PLATFORM=offscreen $(GW_SH) build.tcl
	test impl/pnr/coco2.fs -nt VERSION
	python3 tools/version.py built
	python3 tools/make_firmware.py

# The BASIC window is built EMPTY and stays that way.  Color BASIC and
# Extended Color BASIC are Microsoft's and Tandy's, so no image of either goes
# into the bitstream: the machine loads one off the SD card at power-up, out of
# /ROMS, and without one it is held in reset with the menu saying so.  This
# rule takes no ROM file and needs none.
roms: src/mem/rom_basic.hex src/video/charrom.hex

src/mem/rom_basic.hex: tools/rom2hex.py
	python3 tools/rom2hex.py --blank --size 16384 --pad 0 $@

src/video/charrom.hex: tools/gen_charrom.py
	python3 tools/gen_charrom.py $@

# The portable firmware zip for the build that is there now: release/
# coco2nano-firmware-<version>.zip.  Every build makes one already; this
# remakes it without building, e.g. after tools/flash.sh changes.
firmware: all
	python3 tools/make_firmware.py

sram: all
	./tools/flash.sh sram

flash: all
	./tools/flash.sh flash

# Boot the real ROMs against a Python port of the disk controller and type DIR.
# The real-RTL testbenches are in sim/rtl (see sim/README.md).
check:
	python3 tools/check_states.py

sim:
	python3 sim/coco_tb.py ../disks/frogger.dsk

report:
	@python3 -c "import re,html;s=open('impl/pnr/coco2.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

clean:
	rm -rf impl build
