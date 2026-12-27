.DELETE_ON_ERROR:
# COCO NANO BASIC -- SUPER COCO NANO BASIC for the CoCo 2 Nano
#   make         build/COCOBAS.ROM (16K, $8000-$BFFF) and build/DNANO.ROM
#                ($C000-$FEFF), a matched pair: put both in /ROMS/COCO2
#   make test    the tests: BASIC, graphics, disks, cartridges
# Its sources are the CoCo 3's, ../../coco3/basic/src, without the GIME's
# part, and src/ here (tools/merge.py).  Needs lwasm (lwtools), python3 and,
# for the tests, XRoar's source (below) and your own Tandy ROMs.
CC3   := ../../coco3/basic
SRC   := $(wildcard $(CC3)/src/*.asm) $(wildcard src/*.asm)
MINI  := tools/cocomini

all: build/COCOBAS.ROM $(MINI)

build/COCOBAS.ROM: build/coconano.rom tools/split.py
	python3 tools/split.py $< build/coconano.lst $@ build/DNANO.ROM

build/coconano.rom: $(SRC) tools/merge.py $(CC3)/tools/relax.py $(CC3)/tools/dpcheck.py
	@mkdir -p build
	python3 tools/merge.py $(CC3)/src src build/src
	python3 $(CC3)/tools/relax.py build/src build/relax coconano.asm ../coconano.rom
	@grep -E "(LOWEND|HIGH|DOSEND|SUPEND) +equ" build/coconano.lst
	@python3 $(CC3)/tools/dpcheck.py build/coconano.lst

# XRoar's 6809, from the tree ../emu/build.sh fetches, or $(XROAR_SRC)
XROAR_SRC ?= $(firstword $(wildcard $(HOME)/Downloads/xroar-1.12.1 ../emu/build/xroar-1.12.1))
$(MINI): $(MINI).c
	gcc -O2 -w -I$(XROAR_SRC) -I$(XROAR_SRC)/src -I$(XROAR_SRC)/portalib -o $@ \
	    $< ../sim/cpu/ref_stubs.c \
	    $(XROAR_SRC)/src/mc6809/mc6809.c $(XROAR_SRC)/portalib/delegate.c

test: all
	tools/runtests.sh
	tools/gfxtests.sh
	tools/disktests.sh
	tools/carttests.sh

clean:
	rm -rf build/src build/relax build/coconano.* build/*.ROM
.PHONY: all clean test
