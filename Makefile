# CoCo 3 on Tang Nano 20K
GOWIN ?= /home/tazrog/Gowin_V1.9.11.03_Education_Linux
GW_SH  = $(GOWIN)/IDE/bin/gw_sh

.PHONY: all roms clean flash sram firmware report sim check

all: impl/pnr/coco3.fs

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
# force a rebuild.
RTL := $(shell sed -n 's|^add_file -type verilog \./||p' build.tcl)

impl/pnr/coco3.fs: $(RTL) \
                   constraints/coco3.cst constraints/coco3.sdc \
                   charrom.hex palette.hex
	python3 tools/check_states.py
	python3 tools/version.py next
	$(GW_SH) build.tcl
	test impl/pnr/coco3.fs -nt VERSION
	python3 tools/version.py built
	python3 tools/make_firmware.py

# There is no ROM in the bitstream.  The CoCo 3's BASIC is Microsoft's and
# Tandy's, so the machine loads the 32 KB image off the SD card at power-up,
# out of /ROMS, into the SDRAM; without one it is held in reset with the menu
# saying so.  The character generator is the only memory image built in.
roms: charrom.hex palette.hex

# Both are made in the project root because that is where GowinSynthesis
# looks for a $readmemh file, and it says nothing at all if it is missing:
# the memory is simply built empty.
charrom.hex: tools/gen_charrom.py
	python3 tools/gen_charrom.py $@

palette.hex: tools/gen_palette.py
	python3 tools/gen_palette.py $@

# The portable firmware zip for the build that is there now: release/
# coco3nano-firmware-<version>.zip.  Every build makes one already; this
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
	@python3 -c "import re,html;s=open('impl/pnr/coco3.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

clean:
	rm -rf impl build
