.DELETE_ON_ERROR:
# COCO2 NANO BASIC
#   make         assemble build/nanobasic.rom (16K, $8000-$BFFF)
#   make test    compare it with the reference ROM on the tests in tests/
# The sources use long branches throughout; tools/relax.py shortens every
# one that fits before the final assembly.
SRC   := $(wildcard src/*.asm)

build/nanobasic.rom: $(SRC) tools/relax.py
	@mkdir -p build
	python3 tools/relax.py src build/relax nanobasic.asm ../nanobasic.rom || { rm -f $@; exit 1; }
	@test `stat -c %s $@` -eq 16384 || (echo "not 16K"; rm -f $@; exit 1)
	@grep -E "(LOWEND|HIGH) +equ" build/nanobasic.lst
	@python3 tools/dpcheck.py || { rm -f $@; exit 1; }

test: build/nanobasic.rom
	tools/runtests.sh; tools/tapeprint.sh

clean:
	rm -rf build/relax build/nanobasic.*
.PHONY: clean test
