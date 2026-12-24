# AICHAT - FujiNet AI chat for the CoCo 2 (CMOC + hirestxt)
#
#   make                 build aichat.dsk (free anonymous tier, no key)
#   make KEY=sk_xxxx     build with a free Pollinations key (no waits)
#                        (or put the key in key.txt and just run make)
#   make clean

CMOC    ?= cmoc
DECB    ?= decb
LWAR    ?= lwar

HIRES   := hirestxt
FNLIB   := lib/libfujinet-coco.a
BUILD   := build

KEY     ?= $(strip $(shell cat key.txt 2>/dev/null))
# Ollama bridge (bridge/aichat_bridge.py) as ip:port; empty = Pollinations.
# Default: this PC's LAN address. Override: make BRIDGE=192.168.1.50:8642
BRIDGE  ?= $(strip $(shell cat bridge.txt 2>/dev/null || \
             (ip -4 -o route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1:8642/p')))

CFLAGS  := --coco -O2 -I src -I $(HIRES) -I $(BUILD)
LDFLAGS := --org=2800 --limit=7A00
LIBS    := -L $(HIRES) -lhirestxt -L lib -lfujinet-coco

all: aichat.dsk

$(BUILD):
	mkdir -p $(BUILD)

# Regenerate the config header only when the key or bridge changes.
$(BUILD)/config.h: FORCE | $(BUILD)
	@printf '#define AI_KEY "%s"\n#define BRIDGE_HOST "%s"\n' '$(KEY)' '$(BRIDGE)' > $@.tmp
	@cmp -s $@.tmp $@ && rm -f $@.tmp || mv $@.tmp $@

$(HIRES)/libhirestxt.a:
	$(MAKE) -C $(HIRES) libhirestxt.a

aichat.bin: Makefile src/aichat.c src/fujinet.h $(BUILD)/config.h $(HIRES)/libhirestxt.a $(FNLIB)
	$(CMOC) $(CFLAGS) $(LDFLAGS) -o $@ src/aichat.c $(LIBS)

aichat.dsk: aichat.bin
	@echo "Bridge: $(if $(BRIDGE),$(BRIDGE),none - Pollinations)"
	rm -f $@
	$(DECB) dskini $@
	$(DECB) copy -2 -b aichat.bin $@,AICHAT.BIN
	$(DECB) copy -0 -a -t autoexec.bas $@,AUTOEXEC.BAS

clean:
	rm -rf $(BUILD) aichat.bin aichat.dsk aichat.lst aichat.map aichat.link *.o *.s

FORCE:
.PHONY: all clean FORCE
