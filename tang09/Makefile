# Tang09 -- a modern 6809 computer on the Tang Nano 20K
#
#   make            ROM, fonts, examples, emulator and the FPGA bitstream
#   make rom        just TangOS (build/rom.hex, build/rom.bin)
#   make examples   the example programs (build/*.BIN)
#   make card       a folder laid out like an SD card (build/card)
#   make emu        the emulator (emu/build/tang09emu, tang09emu-sdl)
#   make run        TangOS in the emulator's window, with build/card as the SD card
#   make test       the file-writing tests, in the emulator (tools/test_fs.sh)
#   make ledger     NANO LEDGER (apps/finance): build/LEDGER.BIN; ledger-test its tests
#   make diag       DIAG (apps/diag): joystick, video and RAM tests, build/DIAG.BIN
#   make bitstream  impl/pnr/tang09.fs (Gowin EDA, headless)
#   make flash      write the bitstream to the board's SPI flash
#   make sram       load it into the FPGA only (lost at power off)
#   make firmware   the firmware zip for the SD card program (release/)

# The Gowin install: a Gowin* folder in the home directory, or the archive
# unpacked straight into it (~/IDE, ~/Programmer), as coco2/ and coco3/ find it.
GOWIN ?= $(patsubst %/IDE/bin/gw_sh,%,$(firstword $(wildcard $(HOME)/Gowin*/IDE/bin/gw_sh $(HOME)/IDE/bin/gw_sh /opt/[Gg]owin*/IDE/bin/gw_sh)))
GW_SH  = $(GOWIN)/IDE/bin/gw_sh
# Gowin bundles an old libfreetype that a current system libfontconfig cannot
# use ("undefined symbol: FT_Done_MM_Var"); the system's own is preloaded.
GW_ENV = QT_QPA_PLATFORM=offscreen $(if $(wildcard /usr/lib/libfreetype.so.6),LD_PRELOAD=/usr/lib/libfreetype.so.6)
AS     = python3 tools/as09.py

EXAMPLES = HELLO GFXDEMO SPRITES BEEP EDIT
RTL := $(shell sed -n 's|^add_file -type verilog \./||p' build.tcl)

.PHONY: all rom examples card emu run test ledger ledger-test diag bitstream firmware flash sram clean report

all: rom examples emu bitstream

rom: build/rom.hex build/rom.bin

build/rom.hex: os/tangos.asm include/tang09.inc tools/as09.py
	@mkdir -p build
	$(AS) os/tangos.asm -f hex --base 0xC000 --size 0x3000 -o $@ -l build/tangos.lst -s build/tangos.sym

build/rom.bin: os/tangos.asm include/tang09.inc tools/as09.py
	@mkdir -p build
	$(AS) os/tangos.asm -f raw --base 0xC000 --size 0x3000 -o $@

rtl/font.hex: tools/gen_font.py
	python3 tools/gen_font.py $@

rtl/palette_r.hex: tools/gen_palette.py
	python3 tools/gen_palette.py rtl

examples: $(EXAMPLES:%=build/%.BIN)

# example sources are lower case, the .BIN files upper (8.3 names on the card)
build/HELLO.BIN: examples/hello.asm include/tang09.inc tools/as09.py
	@mkdir -p build
	$(AS) $< -o $@
build/GFXDEMO.BIN: examples/gfxdemo.asm include/tang09.inc tools/as09.py
	$(AS) $< -o $@
build/SPRITES.BIN: examples/sprites.asm include/tang09.inc tools/as09.py
	$(AS) $< -o $@
build/BEEP.BIN: examples/beep.asm include/tang09.inc tools/as09.py
	$(AS) $< -o $@
build/EDIT.BIN: examples/edit.asm include/tang09.inc tools/as09.py
	$(AS) $< -o $@

LEDGER_SRC = $(wildcard apps/finance/*.asm) apps/finance/build.py

ledger: build/LEDGER.BIN

build/LEDGER.BIN: $(LEDGER_SRC) include/tang09.inc tools/as09.py
	@mkdir -p build
	python3 apps/finance/build.py
	cp apps/finance/build/LEDGER.BIN $@

ledger-test: rom emu
	python3 apps/finance/test_ledger.py

diag: build/DIAG.BIN

build/DIAG.BIN: apps/diag/diag.asm include/tang09.inc tools/as09.py
	@mkdir -p build
	$(AS) $< -o $@

card: examples ledger diag
	mkdir -p build/card/BIN build/card/DEMOS build/card/GAMES
	cp build/HELLO.BIN build/card/
	cp build/BEEP.BIN build/EDIT.BIN build/LEDGER.BIN build/DIAG.BIN build/card/BIN/
	cp build/GFXDEMO.BIN build/card/DEMOS/
	cp build/SPRITES.BIN build/card/GAMES/

emu: emu/build/tang09emu

emu/build/tang09emu: emu/tang09emu.c emu/fat32.c emu/fat32.h emu/build.sh
	emu/build.sh

run: rom card emu
	emu/build/tang09emu-sdl --window --card build/card

test: rom card emu
	tools/test_fs.sh

# Gowin reads $readmemh files from the project root, so copies go there.
bitstream: impl/pnr/tang09.fs

impl/pnr/tang09.fs: $(RTL) constraints/tang09.cst constraints/tang09.sdc \
                    build/rom.hex rtl/font.hex rtl/palette_r.hex
	cp build/rom.hex rom.hex
	cp rtl/font.hex rtl/palette_r.hex rtl/palette_g.hex rtl/palette_b.hex .
	$(GW_ENV) $(GW_SH) build.tcl
	python3 tools/make_firmware.py

# The portable firmware zip of the bitstream there now: release/
# tang09-firmware-<version>.zip, what the SD card program's Flash Nano... takes.
# Every bitstream build makes one; this makes one without building.
firmware: impl/pnr/tang09.fs
	python3 tools/make_firmware.py

flash: impl/pnr/tang09.fs
	tools/flash.sh flash

sram: impl/pnr/tang09.fs
	tools/flash.sh sram

report:
	@python3 -c "s=open('impl/pnr/tang09.rpt.txt').read();\
	print(s[s.find('Resource Usage Summary'):][:1500])"

clean:
	rm -rf build impl emu/build rom.hex font.hex palette_?.hex
