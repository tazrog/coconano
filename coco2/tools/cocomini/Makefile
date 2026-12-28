.DELETE_ON_ERROR:
# cocomini -- the headless CoCo 2 the tests run programs in: NANO LEDGER's,
# tools/joytest, tools/nanodiag, tools/xmem_basic_check.py and
# tools/xmem_examples_check.py.  They need your own Tandy ROMs in roms/ here:
#   ref16k.rom   Color BASIC and Extended Color BASIC, 16 KB ($8000-$BFFF)
#   disk11.rom   Disk Extended Color BASIC 1.1, 8 KB
# XRoar's 6809 comes from the tree ../../emu/build.sh fetches, or $(XROAR_SRC)
XROAR_SRC ?= $(firstword $(wildcard $(HOME)/Downloads/xroar-1.12.1 ../../emu/build/xroar-1.12.1))

cocomini: cocomini.c
	gcc -O2 -w -I$(XROAR_SRC) -I$(XROAR_SRC)/src -I$(XROAR_SRC)/portalib -o $@ \
	    $< ../../sim/cpu/ref_stubs.c \
	    $(XROAR_SRC)/src/mc6809/mc6809.c $(XROAR_SRC)/portalib/delegate.c

clean:
	rm -f cocomini
.PHONY: clean
