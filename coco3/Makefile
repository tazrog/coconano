# CoCo 3 on Tang Nano 20K
# The Gowin install: a Gowin* folder in the home directory, or the archive
# unpacked straight into it (~/IDE, ~/Programmer).  GOWIN=<folder> overrides.
GOWIN ?= $(patsubst %/IDE/bin/gw_sh,%,$(firstword $(wildcard $(HOME)/Gowin*/IDE/bin/gw_sh $(HOME)/IDE/bin/gw_sh /opt/[Gg]owin*/IDE/bin/gw_sh)))
GW_SH  = $(GOWIN)/IDE/bin/gw_sh
# The freetype Gowin ships is older than a current fontconfig wants, and gw_sh
# then stops at once with "undefined symbol: FT_Done_MM_Var".  Preloading the
# system's freetype cures it; where there is none at this path, nothing is
# preloaded.  gw_sh still starts Qt, so headless it must not look for a display.
GW_PRELOAD ?= $(wildcard /usr/lib/libfreetype.so.6 /usr/lib/x86_64-linux-gnu/libfreetype.so.6)
GW_ENV  = QT_QPA_PLATFORM=offscreen $(if $(GW_PRELOAD),LD_PRELOAD=$(firstword $(GW_PRELOAD)))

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
	$(GW_ENV) $(GW_SH) build.tcl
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

# `make check`: the state numbering and string widths.  `make sim`: boot the
# whole machine off a card image with your ROMs (tools/coco3_sim.py; needs
# iverilog).  The other testbenches are listed in README.md, Testing.
check:
	python3 tools/check_states.py

sim:
	python3 tools/coco3_sim.py --ms 600 --disk $(firstword $(wildcard roms/[Dd]*.rom roms/[Dd]*.bin))

report:
	@python3 -c "import re,html;s=open('impl/pnr/coco3.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

clean:
	rm -rf impl build
