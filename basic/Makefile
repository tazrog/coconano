.DELETE_ON_ERROR:
# COCO2 NANO BASIC and NANO DOS
#   make         build/nanobasic.rom (16K, $8000-$BFFF) and build/disknano.rom
#                (8K, $C000-$DFFF), a matched pair, and build/nanobdos.rom:
#                the two in one 24K file, BASIC first
#   make test    compare the BASIC with the reference ROM on the tests in
#                tests/, and run the disk tests
# The BASIC's sources use long branches throughout; tools/relax.py shortens
# every one that fits before the final assembly.  NANO DOS is assembled
# against the BASIC's symbols (build/nbsyms.asm), so the two go together:
# put both in /ROMS, or just nanobdos.rom (FPGA 20261011 or later loads a
# BASIC file's 8K after the first 16K as its disk ROM).
SRC   := $(wildcard src/*.asm)
DOS   := $(wildcard dos/*.asm)

all: build/nanobasic.rom build/disknano.rom build/nanobdos.rom build/xgfx.bin

build/nanobasic.rom: $(SRC) tools/relax.py
	@mkdir -p build
	python3 tools/relax.py src build/relax nanobasic.asm ../nanobasic.rom || { rm -f $@; exit 1; }
	@test `stat -c %s $@` -eq 16384 || (echo "not 16K"; rm -f $@; exit 1)
	@grep -E "(LOWEND|HIGH) +equ" build/nanobasic.lst
	@python3 tools/dpcheck.py || { rm -f $@; exit 1; }

build/xgfx.bin: xgfx/xgfx.asm
	lwasm --format=decb -o $@ --list=build/xgfx.lst xgfx/xgfx.asm

build/nbsyms.asm: build/nanobasic.rom tools/nbsyms.py
	python3 tools/nbsyms.py build/nanobasic.lst build/nanobasic.rom $@

build/disknano.rom: $(DOS) build/nbsyms.asm
	lwasm --format=raw -I build -o $@ --list=build/nanodos.lst dos/nanodos.asm
	@python3 -c "import sys;d=open('$@','rb').read();print('NANO DOS: %d bytes of 8192' % len(d));open('$@','wb').write(d+b'\xff'*(8192-len(d)))"

build/nanobdos.rom: build/nanobasic.rom build/disknano.rom
	cat build/nanobasic.rom build/disknano.rom > $@
	@test `stat -c %s $@` -eq 24576 || (echo "not 24K"; rm -f $@; exit 1)

test: all
	tools/runtests.sh; tools/tapeprint.sh; tools/disktests.sh; python3 xgfx/test_xgfx.py

clean:
	rm -rf build/relax build/nanobasic.* build/nanodos.* build/disknano.rom build/nanobdos.rom build/xgfx.bin build/xgfx.lst build/nbsyms.asm
.PHONY: all clean test
