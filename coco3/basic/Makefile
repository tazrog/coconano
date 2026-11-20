.DELETE_ON_ERROR:
# SUPER COCO NANO BASIC -- one 32K ROM for the CoCo 3 Nano (or any CoCo 3)
#   make         build/scnbasic.rom, and the same as build/COCO3.ROM: put that
#                in /ROM3 on the card
#   make test    the tests: BASIC (tests/), graphics, disks, cartridges
# The sources use long branches throughout; tools/relax.py shortens every
# one that fits before the final assembly.  Needs lwasm (lwtools) and, for
# the tests, gcc and an XRoar source tree for its 6809 (see tools/).
SRC   := $(wildcard src/*.asm)

all: build/COCO3.ROM tools/cocomini3

# the name the CoCo 3 Nano takes first for its 32K ROM
build/COCO3.ROM: build/scnbasic.rom
	cp $< $@

build/scnbasic.rom: $(SRC) tools/relax.py
	@mkdir -p build
	python3 tools/relax.py src build/relax scnbasic.asm ../scnbasic.rom || { rm -f $@; exit 1; }
	@test `stat -c %s $@` -eq 32768 || (echo "not 32K"; rm -f $@; exit 1)
	@grep -E "(LOWEND|HIGH|DOSEND|SUPEND) +equ" build/scnbasic.lst
	@python3 tools/dpcheck.py || { rm -f $@; exit 1; }

# XRoar's 6809, from the tree coco2/emu/build.sh fetches, or $(XROAR_SRC)
XROAR_SRC ?= $(firstword $(wildcard $(HOME)/Downloads/xroar-1.12.1 ../../coco2/emu/build/xroar-1.12.1))
tools/cocomini3: tools/cocomini3.c
	gcc -O2 -w -I$(XROAR_SRC) -I$(XROAR_SRC)/src -I$(XROAR_SRC)/portalib -o $@ \
	    tools/cocomini3.c ../../coco2/sim/cpu/ref_stubs.c \
	    $(XROAR_SRC)/src/mc6809/mc6809.c $(XROAR_SRC)/portalib/delegate.c

# the suites compare this BASIC with your own Tandy ROMs in ../roms
# (coco3.rom, Disk21.bin; not in the repository) on tools/cocomini3
test: all
	tools/runtests.sh
	tools/gfxtests.sh
	tools/disktests.sh
	tools/carttests.sh

clean:
	rm -rf build/relax build/scnbasic.* build/COCO3.ROM
.PHONY: all clean test
