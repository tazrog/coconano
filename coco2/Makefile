# CoCo 2 on Tang Nano 20K
# The Gowin install: a Gowin* folder in the home directory, or the archive
# unpacked straight into it (~/IDE, ~/Programmer).  GOWIN=<folder> overrides.
GOWIN ?= $(patsubst %/IDE/bin/gw_sh,%,$(firstword $(wildcard $(HOME)/Gowin*/IDE/bin/gw_sh $(HOME)/IDE/bin/gw_sh /opt/[Gg]owin*/IDE/bin/gw_sh)))
GW_SH  = $(GOWIN)/IDE/bin/gw_sh
# gw_sh still starts Qt; headless, it must not look for a display (and with
# DISPLAY set by a desktop session it aborts in GLX even offscreen, so it is
# unset).  And on a
# system whose fontconfig is newer than the FreeType bundled with Gowin,
# gw_sh dies at once with "undefined symbol: FT_Done_MM_Var" -- so the
# system's own FreeType is loaded first when there is one.
SYS_FT := $(firstword $(wildcard /usr/lib/libfreetype.so.6 /usr/lib64/libfreetype.so.6 /usr/lib/x86_64-linux-gnu/libfreetype.so.6))
GW_ENV  = env -u DISPLAY -u WAYLAND_DISPLAY QT_QPA_PLATFORM=offscreen $(if $(SYS_FT),LD_PRELOAD=$(SYS_FT))

.PHONY: all roms clean flash sram firmware report sim check monitor flash-monitor sram-monitor
.PHONY: fujinet sram-fujinet flash-fujinet report-fujinet firmware-fujinet
.PHONY: nanolink sram-nanolink flash-nanolink report-nanolink firmware-nanolink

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
                   src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex \
                   src/video/charrom_init.vh
	# coco_memory.v reads both ROMs by bare name, and sd_store.v the menu's
	# labels, which Gowin resolves against the project root: real copies
	# there, not symlinks, so the folder backs up
	cp src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex .
	python3 tools/check_states.py
	python3 tools/version.py next
	$(GW_ENV) $(GW_SH) build.tcl
	test impl/pnr/coco2.fs -nt VERSION
	python3 tools/version.py built
	python3 tools/make_firmware.py

# The Monitor edition: the same machine with 1280x720 DVI out, for computer
# monitors that show nothing on 480p/576p (src/video/dvi720.v).  No HDMI
# audio; the sound is on the headphone jack.  impl/pnr/coco2_monitor.fs.
MON_RTL := $(shell sed -n 's|^add_file -type verilog \./||p' build_monitor.tcl)

monitor: impl/pnr/coco2_monitor.fs

sram-monitor: monitor
	FS=impl/pnr/coco2_monitor.fs ./tools/flash.sh sram

flash-monitor: monitor
	FS=impl/pnr/coco2_monitor.fs ./tools/flash.sh flash

impl/pnr/coco2_monitor.fs: $(MON_RTL) \
                   constraints/coco2.cst constraints/coco2_monitor.sdc \
                   src/mem/rom_basic.hex src/video/charrom.hex src/video/charrom_init.vh \
                   src/sd/menu_text.hex
	cp src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex .
	python3 tools/check_states.py
	$(GW_ENV) $(GW_SH) build_monitor.tcl
	test impl/pnr/coco2_monitor.fs -nt build_monitor.tcl

# The FujiNet edition: the same machine with the bit-banger serial port on
# header pads 38 and 37 (FPGA pins 71 and 72), for an ESP32-DevKitC running
# FujiNet, and no virtual printer.  impl/pnr/coco2_fujinet.fs.  See
# ../docs/fujinet.md.  build_fujinet.tcl and build/coco2_fujinet.cst are made
# from build.tcl and coco2.cst every time, so the two editions are always the
# same sources but for src/edition_fujinet.v (FUJINET and NO_PRINTER for
# every file after it) and constraints/fujinet.cst (the two pins).
fujinet: impl/pnr/coco2_fujinet.fs

sram-fujinet: fujinet
	FS=impl/pnr/coco2_fujinet.fs ./tools/flash.sh sram

flash-fujinet: fujinet
	FS=impl/pnr/coco2_fujinet.fs ./tools/flash.sh flash

build/coco2_fujinet.cst: constraints/coco2.cst constraints/fujinet.cst
	@mkdir -p build
	cat constraints/coco2.cst constraints/fujinet.cst > $@

build_fujinet.tcl: build.tcl Makefile
	sed -e 's|^add_file -type verilog \./src/edition\.v$$|add_file -type verilog ./src/edition.v\nadd_file -type verilog ./src/edition_fujinet.v|' \
	    -e 's|^add_file -type cst \./constraints/coco2\.cst$$|add_file -type cst ./build/coco2_fujinet.cst|' \
	    -e 's|^set_option -output_base_name coco2$$|set_option -output_base_name coco2_fujinet|' \
	    -e '1s|$$| -- FUJINET EDITION (made from build.tcl by the Makefile: do not edit)|' \
	    build.tcl > $@
	grep -q edition_fujinet $@ && grep -q coco2_fujinet.cst $@ && grep -q 'base_name coco2_fujinet$$' $@

impl/pnr/coco2_fujinet.fs: $(RTL) src/edition_fujinet.v build_fujinet.tcl \
                   build/coco2_fujinet.cst constraints/coco2.sdc \
                   src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex \
                   src/video/charrom_init.vh
	cp src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex .
	python3 tools/check_states.py
	$(GW_ENV) $(GW_SH) build_fujinet.tcl
	test impl/pnr/coco2_fujinet.fs -nt build_fujinet.tcl
	python3 tools/make_firmware.py --edition fujinet

firmware-fujinet: fujinet
	python3 tools/make_firmware.py --edition fujinet

report-fujinet:
	@python3 -c "s=open('impl/pnr/coco2_fujinet.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

# The NanoLink edition: the same machine with a Becker port at $FF41-$FF42
# on a 1,000,000-baud UART on the same two pins (FPGA 71 and 72), for an
# ESP32-DevKitC running the NanoLink bridge to a DriveWire server on a PC.
# impl/pnr/coco2_nanolink.fs.  See ../docs/nanolink.md.  Made the way the
# FujiNet edition is, from build.tcl and coco2.cst, with
# src/edition_nanolink.v (NANOLINK and FUJI_PINS) and the FujiNet edition's
# two pins (constraints/fujinet.cst).  The virtual printer stays.
nanolink: impl/pnr/coco2_nanolink.fs

sram-nanolink: nanolink
	FS=impl/pnr/coco2_nanolink.fs ./tools/flash.sh sram

flash-nanolink: nanolink
	FS=impl/pnr/coco2_nanolink.fs ./tools/flash.sh flash

build/coco2_nanolink.cst: constraints/coco2.cst constraints/fujinet.cst
	@mkdir -p build
	cat constraints/coco2.cst constraints/fujinet.cst > $@

build_nanolink.tcl: build.tcl Makefile
	sed -e 's|^add_file -type verilog \./src/edition\.v$$|add_file -type verilog ./src/edition.v\nadd_file -type verilog ./src/edition_nanolink.v|' \
	    -e 's|^add_file -type cst \./constraints/coco2\.cst$$|add_file -type cst ./build/coco2_nanolink.cst|' \
	    -e 's|^set_option -output_base_name coco2$$|set_option -output_base_name coco2_nanolink|' \
	    -e '1s|$$| -- NANOLINK EDITION (made from build.tcl by the Makefile: do not edit)|' \
	    build.tcl > $@
	grep -q edition_nanolink $@ && grep -q coco2_nanolink.cst $@ && grep -q 'base_name coco2_nanolink$$' $@

impl/pnr/coco2_nanolink.fs: $(RTL) src/edition_nanolink.v build_nanolink.tcl \
                   build/coco2_nanolink.cst constraints/coco2.sdc \
                   src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex \
                   src/video/charrom_init.vh
	cp src/mem/rom_basic.hex src/video/charrom.hex src/sd/menu_text.hex .
	python3 tools/check_states.py
	$(GW_ENV) $(GW_SH) build_nanolink.tcl
	test impl/pnr/coco2_nanolink.fs -nt build_nanolink.tcl
	python3 tools/make_firmware.py --edition nanolink

firmware-nanolink: nanolink
	python3 tools/make_firmware.py --edition nanolink

report-nanolink:
	@python3 -c "s=open('impl/pnr/coco2_nanolink.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1200])"

src/video/charrom_init.vh: src/video/charrom.hex tools/gen_charrom_init.py
	python3 tools/gen_charrom_init.py $< $@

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

# The menu's labels, the name RAM's starting contents (see the script)
src/sd/menu_text.hex: tools/gen_menu_text.py
	python3 tools/gen_menu_text.py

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
