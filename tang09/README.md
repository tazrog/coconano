# Tang09 — a modern 6809 computer for the Tang Nano 20K

The Tang09 is a new 6809 machine built on the CoCo 2 Nano's hardware: the same Tang Nano
20K, HDMI, Pico USB keyboard bridge, DIN joystick sockets and SD sockets, with no board
changes. It is not a CoCo. It has no BASIC and no menu screen. It boots to a terminal, and
programs are written in 6809 assembly and loaded from `.BIN` files on the SD card.

| | |
|---|---|
| CPU | MC6809 (cycle-exact core), 1.8 / 4.05 / 5.4 / 8.1 MHz |
| Memory | **8 MB**: 48 KB user space, all 8 MB through an MMU of 8 KB slots |
| Video | **1280 x 720 @ 60 Hz** HDMI with audio. 256 colours from 16.7 million. Bitmap at 8/4/2/1 bpp in 1280x720, 640x360, 320x180 or 160x90. 160 x 45 text. 32 sprites. Blitter. Hardware text scroll. |
| Sound | 4 voices + DAC, over HDMI and the audio pin |
| Input | USB keyboard and gamepad through the Pico (same firmware as the CoCo Nano), real Tandy joysticks through the MCP3008 |
| Storage | microSD (either socket), FAT32 with folders |
| OS | **TangOS** in 12 KB of ROM: a command line with folders, history, Tab completion, file commands (SAVE, COPY, DEL, REN, MKDIR), a loader, a memory monitor and a breakpoint debugger. **EDIT**, a full-screen text editor, is in `/BIN`. |

**The memory map and every register: [docs/memory_map.md](../docs/tang09/memory_map.md).**

```
Tang09  6809 Computer   TangOS 1.0
MC6809 at 4.0 MHz    RAM 8 MB    Display 1280x720
SD card in slot 1: SDHC, FAT32, clusters of 8 sectors
/> DIR
BIN                <DIR>
GAMES              <DIR>
HELLO.BIN             80
2 files, 1 folders
/> CD GAMES
/GAMES> SPRITES
```

## Layout

```
rtl/            the gateware (Verilog)
  tang09_top.v    clocks, reset, the CPU bus, MMU, I/O registers, interrupts
  cpu6809e.v      the 6809 (from the CoCo 2 Nano)
  sdram_ctrl.v    SDRAM: video bursts, CPU, blitter, refresh
  video.v         720p timing, bitmap / text / sprites / palette, VRAM port
  hdmi_tx.v       HDMI with audio (the CoCo 2 Nano's, widened for 720p)
  kbd_hid.v       the Pico link: key queue with repeat, gamepad
  joystick_adc.v  the MCP3008 joysticks (the CoCo 2 Nano's, 8-bit)
  sd_spi.v        SD card SPI
  sound.v         4 voices + DAC
  blitter.v       fill / copy / keyed copy
constraints/    pins (identical to the CoCo 2 Nano's) and timing
os/tangos.asm   TangOS
include/        tang09.inc: register and OS-call names for your programs
examples/       hello, gfxdemo (1280x720), sprites (joystick), beep, edit (the text editor)
apps/finance/   NANO LEDGER: income, spending, budgets and colour charts (LEDGER.BIN)
apps/diag/      DIAG: joystick, video and RAM tests (DIAG.BIN)
tools/          as09.py (6809 assembler), font and palette generators, flash.sh
emu/            tang09emu: an emulator for writing and testing programs
docs/           memory_map.md, licences
```

## Building

```
make rom          TangOS -> build/rom.hex (for the FPGA) and build/rom.bin
make examples     build/*.BIN
make card         build/card/: a folder to copy onto a FAT32 SD card
make emu          the emulator (SDL2 window version too, if SDL2 is installed)
make run          TangOS in the emulator, with build/card as its SD card
make test         the file-writing tests (SAVE, COPY, DEL, REN, MKDIR, EDIT) in the emulator
make ledger       NANO LEDGER (apps/finance) -> build/LEDGER.BIN;  make ledger-test: its tests
make diag         DIAG (apps/diag) -> build/DIAG.BIN
make bitstream    impl/pnr/tang09.fs, with Gowin EDA (GOWIN=<install dir>)
make flash        write it to the board (openFPGALoader or Gowin programmer_cli)
```

The Pico needs nothing new: the CoCo Nano's `coco_kbd.uf2` already sends the `0xA9` frame
(the USB keyboard's HID report) that Tang09 reads.

## Writing programs

```asm
        INCLUDE "include/tang09.inc"
        ORG     $1000
start   LDX     #msg
        JSR     OS_PUTS
        RTS                     ; back to the prompt
msg     FCN     "Hello, Tang09\r"
        END     start
```

```
python3 tools/as09.py hello.asm -o HELLO.BIN      (or: lwasm --format=decb)
```

Copy `HELLO.BIN` to the card and type `HELLO`. TangOS looks in the current folder and then
in `/BIN`. Programs get X pointing at their arguments and return with `RTS`. To try a
program in the emulator first:

```
emu/build/tang09emu-sdl --window --card build/card
emu/build/tang09emu --card build/card --type 'HELLO\n' --frames 200 --text
```

In the emulator window, Ctrl+F11 is the BREAK button and Ctrl+F12 is reset. Whatever
TangOS writes to the card (SAVE, COPY, EDIT ...) goes back into the `--card` folder.

## Files

```
/> MKDIR WORK                    make a folder (MD)
/> COPY HELLO.BIN WORK           copy into a folder, or  COPY A.TXT B.TXT
/> REN WORK/HELLO.BIN HI.BIN     rename (in the same folder)
/> DEL WORK/HI.BIN               delete a file, or an empty folder (RM)
/> LOAD GAME                     ... change it with POKE ...
/> SAVE GAME2                    save what LOAD loaded, as a program
/> SAVE PIC.DAT 2000 5FFF        or any memory: .BIN files get the program format,
                                 anything else is saved byte for byte
/> EDIT NOTES.TXT                edit a text file (a new one if it is not there)
```

EDIT keys: arrows, Home/End, PgUp/PgDn move; Enter, Backspace, Delete and Tab edit;
**Ctrl-S** saves, **Ctrl-Q** (or Esc) quits and asks first if there are unsaved changes,
Ctrl-Y deletes the line. It edits files of up to 42 KB, reads any line ending, turns tabs
into spaces (stops every 8 columns) and saves with LF line endings. Long lines scroll
sideways. Programs can write files too: `OS_FCREATE`, `OS_FWRITE`, `OS_FCLOSE`,
`OS_FDELETE`, `OS_MKDIR`, `OS_RENAME` (see the memory map).

## NANO LEDGER

`LEDGER` (in `/BIN` on the card) is the CoCo Nano's personal-finance program,
moved to the Tang09: transactions, payees, budgets, recurring payments, a
register with search and sorting, reports and a forecast, with colour charts
on a 256-colour bitmap, the ledger saved to `/LEDGER` on the card, backup,
and export to CSV. See [apps/finance/README.md](apps/finance/README.md).

## DIAG

`DIAG` (in `/BIN` on the card) tests the hardware. Esc goes back a step.

1. **Joysticks**: both DIN sockets, or a USB gamepad. For each: X and Y
   live (decimal and hex), a cursor in a box, bars, and the lowest and
   highest value each axis has reached. FIRE 1 and FIRE 2 light up while
   held, each with its own tone, and each press is counted (a switch that
   bounces counts more than once). R clears the ranges and counts; S turns
   the tones off.
2. **Video**: seven screens, any key for the next one (H hides the label):
   colour bars with a grey scale and black-level squares, 60-step red, green,
   blue and grey ramps, an 80-pixel geometry grid with the edge lines,
   one-pixel detail at 1 bpp, solid fields (white, red, green, blue, black),
   the 640x360, 320x180 and 160x90 pixel sizes, and the 160-column text
   font with all 256 colour pairs.
3. **RAM**: all 8 MB of SDRAM, 1024 pages through MMU slot 5. Each word gets
   a value unique to its address and the pass, written to every page before
   any is read back, then the complement is written downwards and read back.
   About 45 seconds a pass at 8.1 MHz, pass after pass until Esc. DIAG moves
   itself to pages 1023 and 1022 so its own pages get tested too, then
   moves back and tests those two. Errors show the physical address, what
   was written and what came back, and which data bits failed. **Everything
   in SDRAM is overwritten**; the SD card is not touched.

## Controls on the board

| | |
|---|---|
| S1 (pin 88) | reset (SDRAM survives) |
| S2 (pin 87), or Pause | BREAK: stop the running program, back to the prompt |
| Shift+End, or Ctrl+Alt+Delete | reset (plain End stays TangOS's K_END) |
| SD sockets | the Nano's own slot first, then the board's header socket (REV 6 J5); four tries in all, alternating, since J5's card can miss the first reset |

## Status

What has been checked, and how:

* **TangOS** runs in the emulator and passes these tests: boot, mounting both a bare
  FAT32 volume and an MBR-partitioned card, 1- and 8-sector clusters, `DIR`/`LS` with
  paging, `CD` into and out of nested folders, `TYPE`, running programs from the current
  folder and `/BIN` with arguments, `LOAD`/`GO`, `MEM`/`POKE`, line editing, history,
  Tab completion, `MODE 80`, and the examples (including the 1280x720 graphics demo and
  the sprites).
* **The gateware** builds with Gowin EDA 1.9.11 into `impl/pnr/tang09.fs`. It uses 40% of
  the logic, 20% of the registers and 36 of 46 block RAMs, and **meets timing**: the
  74.25 MHz pixel clock closes at 74.3 MHz (a thin margin) and the 64.8 MHz system clock
  at 77.1 MHz.
* **Works on the board**: TangOS boots, and the keyboard, SD card (`DIR`), sound (`BEEP`)
  and sprites (`SPRITES`) are confirmed. Still to confirm: `GFXDEMO` (the 1280x720 bitmap
  from SDRAM), real joysticks / a gamepad, and the BREAK button. Until a program writes `LEDS`, the six LEDs show
  boot progress: 0 PLL locked, 1 SDRAM ready, 2 CPU out of reset, 3 heartbeat, 4 an I/O
  write seen, 5 a VRAM write seen. The RTL has not been simulated. Things to watch:
  * The SDRAM read timing. It copies the CoCo 2 Nano's phase (`PSDA_SEL "1001"`) at a
    slightly higher clock (64.8 MHz rather than 54 MHz). If reads come back wrong, move
    `PSDA_SEL` in `tang09_top.v` one step at a time.
  * 720p on the HDMI pins. 371.25 MHz serialisers are what other Tang Nano 20K 720p
    designs use.
* **Writing files** (SAVE, COPY, DEL, REN, MKDIR, EDIT) is tested in the emulator only, not
  yet on the board. The tests: bare, MBR-partitioned and `mkfs.fat`-made FAT32 volumes,
  1- and 8-sector clusters, files of many clusters, folders that grow past one cluster,
  overwriting, and nested folders. After each test `fsck.fat` finds the volume clean.
  **Try it on a card you have a copy of first.** FAT16/exFAT cards are not supported.
  **A card shared with the CoCos** keeps the Tang09's files in `/TANG09`: MOUNT
  takes it as the root if it is there ("Root is the card's /TANG09"), so `/` is
  `/TANG09`, `CD ..` stops there and nothing outside it is seen or written
  (`tools/test_fs.sh` checks it, `fsck.fat` included). Without one, the card's
  own root, as before.
  Format the card FAT32; cards up to 32 GB come FAT32. Copying runs at about 14 KB/s at
  4 MHz.

## Licences

`cpu6809e.v`, `hdmi_tx.v`, `joystick_adc.v` and `sd_spi.v` come from the CoCo 2 Nano
project (GPL v3). The font is Terminus (SIL Open Font License,
`docs/licenses/Terminus-OFL.txt`). The emulator uses XRoar's 6809 (GPL v3+), and its
SD-card folder image is the CoCo Nano emulator's `fat32.c`.
