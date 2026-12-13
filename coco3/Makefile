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
GW_ENV  = env -u DISPLAY -u WAYLAND_DISPLAY QT_QPA_PLATFORM=offscreen $(if $(GW_PRELOAD),LD_PRELOAD=$(firstword $(GW_PRELOAD)))

.PHONY: all roms clean flash sram firmware report sim check fit fit-6309 \
        6309 flash-6309 sram-6309 firmware-6309 report-6309
.PHONY: fujinet sram-fujinet flash-fujinet report-fujinet firmware-fujinet
.PHONY: nanolink sram-nanolink flash-nanolink report-nanolink firmware-nanolink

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

# The 6309 edition: the same machine with an HD6309 (src/cpu/cpu6309e.v) in
# place of the 6809, and no cassette -- that is where the room came from.
# impl/pnr/coco3_6309.fs and release/coco3nano-6309-firmware-<version>.zip.
# build_6309.tcl is made from build.tcl every time, so the two editions are
# always the same sources but for these: src/edition_6309.v first (it
# defines CPU6309 and NO_TAPE for every file after it), cpu6309e.v for
# cpu6809e.v, and no tape_player.v or tape_record.v.  Each build takes the
# next version number, like the standard one.
6309: impl/pnr/coco3_6309.fs

# The 6309 edition fills 99% of the CLS, where routing is a matter of where
# the placer put things: PLACE_OPT picks Gowin's placement algorithm (0 is
# its default; 1 and 2 the others).
PLACE_OPT ?= 1
# build_6309.tcl is remade whenever PLACE_OPT changes (build/place_opt)
build/place_opt: FORCE
	@mkdir -p build; echo $(PLACE_OPT) | cmp -s - $@ || echo $(PLACE_OPT) > $@
FORCE:
.PHONY: FORCE
build_6309.tcl: build.tcl Makefile build/place_opt
	sed -e 's|^add_file -type verilog \./src/cpu/cpu6809e\.v$$|add_file -type verilog ./src/edition_6309.v\nadd_file -type verilog ./src/cpu/cpu6309e.v|' \
	    -e '/tape_record\.v$$/d' -e '/tape_player\.v$$/d' -e '/xmem_port\.v$$/d' -e '/printer_rx\.v$$/d' \
	    -e 's|^set_option -output_base_name coco3$$|set_option -output_base_name coco3_6309|' \
	    -e '1s|$$| -- 6309 EDITION (made from build.tcl by the Makefile: do not edit)|' \
	    -e 's|^run all$$|# 99% of the CLS: the placer\x27s other algorithm (PLACE_OPT) routes it\nset_option -place_option $(PLACE_OPT)\nrun all|' \
	    build.tcl > $@
	grep -q cpu6309e $@ && grep -q edition_6309 $@ && grep -q coco3_6309 $@

RTL_6309 = $(filter-out src/cpu/cpu6809e.v src/io/tape_record.v src/io/tape_player.v src/mem/xmem_port.v src/io/printer_rx.v,$(RTL)) \
           src/edition_6309.v src/cpu/cpu6309e.v

impl/pnr/coco3_6309.fs: $(RTL_6309) build_6309.tcl \
                   constraints/coco3.cst constraints/coco3.sdc \
                   charrom.hex palette.hex
	python3 tools/check_states.py
	python3 tools/version.py next
	$(GW_ENV) $(GW_SH) build_6309.tcl
	test impl/pnr/coco3_6309.fs -nt VERSION
	python3 tools/version.py built
	python3 tools/make_firmware.py --edition 6309

firmware-6309: 6309
	python3 tools/make_firmware.py --edition 6309

sram-6309: 6309
	FS=impl/pnr/coco3_6309.fs ./tools/flash.sh sram

flash-6309: 6309
	FS=impl/pnr/coco3_6309.fs ./tools/flash.sh flash

report-6309:
	@python3 -c "s=open('impl/pnr/coco3_6309.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

# The FujiNet edition: the same machine with the bit-banger serial port on
# header pads 38 and 37 (FPGA pins 71 and 72), for an ESP32-DevKitC running
# FujiNet, and no virtual printer.  impl/pnr/coco3_fujinet.fs.  See
# ../docs/fujinet.md.  build_fujinet.tcl and build/coco3_fujinet.cst are made
# from build.tcl and coco3.cst every time, so the two editions are always the
# same sources but for src/edition_fujinet.v (FUJINET and NO_PRINTER for
# every file after it) and constraints/fujinet.cst (the two pins).
fujinet: impl/pnr/coco3_fujinet.fs

sram-fujinet: fujinet
	FS=impl/pnr/coco3_fujinet.fs ./tools/flash.sh sram

flash-fujinet: fujinet
	FS=impl/pnr/coco3_fujinet.fs ./tools/flash.sh flash

build/coco3_fujinet.cst: constraints/coco3.cst constraints/fujinet.cst
	@mkdir -p build
	cat constraints/coco3.cst constraints/fujinet.cst > $@

build_fujinet.tcl: build.tcl Makefile
	sed -e 's|^add_file -type verilog \./src/edition\.v$$|add_file -type verilog ./src/edition.v\nadd_file -type verilog ./src/edition_fujinet.v|' \
	    -e 's|^add_file -type cst \./constraints/coco3\.cst$$|add_file -type cst ./build/coco3_fujinet.cst|' \
	    -e 's|^set_option -output_base_name coco3$$|set_option -output_base_name coco3_fujinet|' \
	    -e '1s|$$| -- FUJINET EDITION (made from build.tcl by the Makefile: do not edit)|' \
	    build.tcl > $@
	grep -q edition_fujinet $@ && grep -q coco3_fujinet.cst $@ && grep -q 'base_name coco3_fujinet$$' $@

impl/pnr/coco3_fujinet.fs: $(RTL) src/edition_fujinet.v build_fujinet.tcl \
                   build/coco3_fujinet.cst constraints/coco3.sdc \
                   charrom.hex palette.hex
	python3 tools/check_states.py
	$(GW_ENV) $(GW_SH) build_fujinet.tcl
	test impl/pnr/coco3_fujinet.fs -nt build_fujinet.tcl
	python3 tools/make_firmware.py --edition fujinet

firmware-fujinet: fujinet
	python3 tools/make_firmware.py --edition fujinet

report-fujinet:
	@python3 -c "s=open('impl/pnr/coco3_fujinet.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

# The NanoLink edition: a Becker port at $FF41-$FF42 on a 1,000,000-baud
# UART on the same two pins, for an ESP32-DevKitC running the NanoLink bridge
# (DriveWire over WiFi to a PC).  The bit-banger and the printer stay.
# impl/pnr/coco3_nanolink.fs.  See ../docs/nanolink.md.  Made as the FujiNet
# edition is, from build.tcl and coco3.cst + fujinet.cst (the same pins).
nanolink: impl/pnr/coco3_nanolink.fs

sram-nanolink: nanolink
	FS=impl/pnr/coco3_nanolink.fs ./tools/flash.sh sram

flash-nanolink: nanolink
	FS=impl/pnr/coco3_nanolink.fs ./tools/flash.sh flash

build/coco3_nanolink.cst: constraints/coco3.cst constraints/fujinet.cst
	@mkdir -p build
	cat constraints/coco3.cst constraints/fujinet.cst > $@

build_nanolink.tcl: build.tcl Makefile
	sed -e 's|^add_file -type verilog \./src/edition\.v$$|add_file -type verilog ./src/edition.v\nadd_file -type verilog ./src/edition_nanolink.v|' \
	    -e 's|^add_file -type cst \./constraints/coco3\.cst$$|add_file -type cst ./build/coco3_nanolink.cst|' \
	    -e 's|^set_option -output_base_name coco3$$|set_option -output_base_name coco3_nanolink|' \
	    -e '1s|$$| -- NANOLINK EDITION (made from build.tcl by the Makefile: do not edit)|' \
	    build.tcl > $@
	grep -q edition_nanolink $@ && grep -q coco3_nanolink.cst $@ && grep -q 'base_name coco3_nanolink$$' $@

impl/pnr/coco3_nanolink.fs: $(RTL) src/edition_nanolink.v build_nanolink.tcl \
                   build/coco3_nanolink.cst constraints/coco3.sdc \
                   charrom.hex palette.hex
	python3 tools/check_states.py
	$(GW_ENV) $(GW_SH) build_nanolink.tcl
	test impl/pnr/coco3_nanolink.fs -nt build_nanolink.tcl
	python3 tools/make_firmware.py --edition nanolink

firmware-nanolink: nanolink
	python3 tools/make_firmware.py --edition nanolink

report-nanolink:
	@python3 -c "s=open('impl/pnr/coco3_nanolink.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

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

# How full the last build is (CLS, logic) and pclk's Fmax: make fit / fit-6309
fit:
	@python3 tools/fit.py coco3
fit-6309:
	@python3 tools/fit.py coco3_6309

clean:
	rm -rf impl build
