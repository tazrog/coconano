# CoCo 3 Nano

A Tandy Color Computer 3 rebuilt in Verilog for the Sipeed Tang Nano 20K
(Gowin GW2AR-18C), with HDMI video and sound, a USB keyboard, real or USB
joysticks with two buttons, and a microSD card for cartridges, disks, tapes
and ROMs. It runs on the same board as the
[CoCo 2 Nano](../coco2/README.md) (the CoCo 2 core) and keeps
that machine's menu, card layout and keys; only the bitstream differs.

**You supply the ROMs.** Nothing here contains the CoCo 3's ROM or Disk
BASIC -- they are Microsoft's and Tandy's -- and the bitstream does not carry
them either. The machine reads them from `/ROMS` on the card at power-up: the
32 KB CoCo 3 ROM is the least it needs, and a disk ROM beside it gives drives.
Nothing has to be chosen. See [ROMs](#roms).

This file is the reference: what is in the machine, how to build and program
it, how to use it, and how it is put together.

---

## Contents

- [What it does](#what-it-does)
- [Building](#building) and [programming](#programming)
- [Hardware](#hardware)
- [The SD card](#the-sd-card) and [ROMs](#roms)
- [Using it](#using-it): power-up, keys, the menu, cartridges,
  disks, tape, memory, joysticks, settings, if a display shows nothing
- [How it is put together](#how-it-is-put-together)
- [Testing](#testing)
- [Repository layout](#repository-layout)
- [Licence and third-party code](#licence)

---

## What it does

| Block | |
|---|---|
| MC6809E CPU | the project's own core, `src/cpu/cpu6809e.v`: the data sheet's bus cycles, checked cycle for cycle against `mc6809i` and XRoar -- see [`sim/cpu/README.md`](sim/cpu/README.md) |
| GIME (TCC1014) | the MMU and both task registers, the ROM map modes, the constant-RAM page, the interrupt registers and timer, the palette, and the SAM-compatibility bits -- `src/gime/` |
| Video | the GIME's own text and graphics modes, and its COCO mode: every VDG mode, with the lower case of a real GIME, artifact colour and RGB or composite colours. **There is no MC6847** and no VDG setting: the GIME draws everything |
| MC6821 PIA x2 | full register model, including the port A / port B read-back asymmetry |
| RAM | **512K, or 2 MB** (SETTINGS > MEMORY), in the board's SDRAM |
| Extended memory | **4 MB through a port at `$FF50-$FF53`**, as on the CoCo 2 Nano, so the Nano programs run here too |
| ROM | **not in the bitstream**: the 32 KB ROM is loaded from `/ROMS` at every power-up |
| HDMI | 720x480p59.94 or 720x576p50 with 48 kHz audio; or plain DVI 640x480 for a computer monitor |
| Analogue audio | a 1-bit sigma-delta output on pin 86 for a headphone jack |
| Keyboard | a USB keyboard through a Raspberry Pi Pico, PC layout (the symbol printed on the key); ALT and CTRL are the CoCo 3's own, and F7/F6 its F1/F2 |
| Joysticks | real 6-pin DIN sticks through an MCP3008, or USB gamepads through the Pico; **two buttons each**, as a CoCo 3 reads them |
| Cartridges | 8, 16 or 32 KB images, autostarting as on the real machine |
| Disks | WD1793 and `.DSK` images on drives 0-3, read and written; `DSKINI` works |
| Tape | `.CAS` and `.WAV` playback, `CSAVE` recording onto the card |
| Menu | drawn into the HDMI picture: folders for carts, disks, tapes and settings, and the printouts on F4 |
| Settings | saved to `/COCO3.CFG` on the card, with the disks in the drives and the tape on the deck |

The **virtual printer** is the CoCo 2 Nano's: `LLIST` and `PRINT #-2` (and
any program that drives the serial printer, EDTASM+'s included) are filed on
the card as `/PRINTS3/PRINTnn.TXT`: the CoCo 3's own folder, apart from the
CoCo 2's `/PRINTS` on a card the two share, so the SD card program saves each
machine's printouts to a folder of its own. The SD card program makes it. It
is in the standard (6809) edition only. **F4** opens **PRINTS** in the menu,
the jobs on the card in the order they were made; **Enter** shows one, a page of
text at a time (**Down** for more, **Up** back, **Escape** to the list), as on
the CoCo 2 Nano. The 6309 edition is full without it
(`NO_PRINTER` in `src/edition_6309.v`), so there PB0, the printer's BUSY line,
reads ready, and `LLIST` and `PRINT #-2` run through into nothing.

Resource use: the figures for the current build are not recorded here yet; a
build writes them to `impl/pnr/coco3.rpt.txt`. Before the printer came back,
at build 20261116.10b, the standard edition was 10034/10368 CLS; with it, an
earlier build came to 10324/10368 CLS. `pclk` has to reach 27 MHz.

---

## Building

```bash
make
```

That generates the character-generator and palette hex files and runs Gowin
synthesis and place-and-route headlessly. The bitstream lands at
`impl/pnr/coco3.fs`. The build must run from the project root: the Gowin Tcl
shell resolves every path relative to its working directory.

`GOWIN` in the `Makefile` is where the Gowin IDE is unpacked
(`~/Gowin_V1.9.11.03_Education_Linux`). If `gw_sh` stops at once with
`libfontconfig.so.1: undefined symbol: FT_Done_MM_Var`, the freetype Gowin
ships is older than the system's fontconfig wants; the `Makefile` preloads the
system's (`GW_PRELOAD`), and without `make` the same build is

```bash
python3 tools/check_states.py && python3 tools/version.py next
LD_PRELOAD=/usr/lib/libfreetype.so.6 QT_QPA_PLATFORM=offscreen \
    ~/Gowin_V1.9.11.03_Education_Linux/IDE/bin/gw_sh build.tcl
python3 tools/version.py built && python3 tools/make_firmware.py
```

### The 6309 edition

```bash
make 6309          # impl/pnr/coco3_6309.fs, release/coco3nano-6309-firmware-<version>.zip
make flash-6309    # or sram-6309, firmware-6309, report-6309
```

The same machine with a **Hitachi HD6309** (`src/cpu/cpu6309e.v`) in place of
the 6809. It starts in emulation mode, where it runs every 6809 instruction in
the same cycles as `cpu6809e`, so BASIC, cartridges and disks behave as on the
standard build; a program that switches on native mode (`LDMD #1`) -- NitrOS-9
for the 6309 -- gets the whole 6309: E, F, W, Q, V and MD, every new
instruction (TFM, DIVD/DIVQ/MULD, the register-to-register ops, the bit
ops ...), native mode's shorter cycles with E and F stacked, the indexed
modes on W, and the traps through $FFF0. How it is checked is in
`sim/cpu/README.md`. The menu's title bar reads **COCO 3 6309**.

The core is twice the 6809's size, and the part was full, so this edition
leaves out, to make room (`src/edition_6309.v` defines what goes), as well as
the menu's rename that neither edition has now (`src/edition.v`; the ROM SETS
/ CUSTOM ROMS page went from both on 2026-11-30):

| Left out | Define |
|---|---|
| the cassette: playing tapes and `CSAVE` (tapes are still listed) | `NO_TAPE` |
| the CoCo 2 Nano's extended memory port at $FF50 | `NO_XMEM` |

`build_6309.tcl` is made from `build.tcl` by the `Makefile` every time, so the
two editions are always the same sources but for those. Build 20261116.04b:
19707/20736 logic (96%), 10262/10368 CLS (99%), `pclk` 27.8 MHz against 27.
`python3 tools/coco3_sim.py --tcl build_6309.tcl` boots it in simulation.

**Version number.** Every build is stamped `yyyymmdd.NNb` -- the date, that
day's build count from `01`, and `b` for beta -- and the menu shows it at the
right of its title bar. `tools/version.py` picks the number before synthesis
(into `VERSION` and `src/video/version.vh`) and records it in
`build/version_built` once a bitstream comes out, so a build that fails to
route keeps its number for the retry.

The build uses the **Gowin EDA Education** edition, which needs no licence file
and "can only be used for education, research and other noncommercial
purposes". Giving the firmware away is fine; selling boards or kits with it is
not, unless it is rebuilt with Gowin's licensed edition.

### The FujiNet edition

```bash
make fujinet          # impl/pnr/coco3_fujinet.fs
make flash-fujinet    # or sram-fujinet, report-fujinet
```

The same machine with the CoCo's serial port, the bit-banger, brought out to
two header pins for an ESP32-DevKitC running FujiNet: PIA1 PA1 on FPGA pin 71
(header pad 38) and PIA1 PB0 on pin 72 (pad 37). The virtual printer is left
out (`NO_PRINTER`), because PA1 carries DriveWire here. As in the 6309 edition, the menu has no PRINTS page. The wiring, the
ESP32's speed resistors and its firmware are in
[`docs/fujinet.md`](../docs/fujinet.md). Built and released; not tried on a board at the CoCo 3's 115,200 baud. FujiNet Fast is the edition proved on the REV 7 board. The emulator has the same line, for trying FujiNet software
against FujiNet-PC ([`emu/`](../coco2/emu/README.md#fujinet)).

## Programming

```bash
make sram     # load the FPGA; gone at power off -- use this while iterating
make flash    # write the board's SPI flash; survives power cycling
make firmware # remake the firmware zip for the build that is there
```

Every build also writes **`release/coco3nano-firmware-<version>.zip`**
(`tools/make_firmware.py`): the bitstream, a `manifest.json` with its version
and SHA-256, `flash.sh`, the `ftdi_sio` fixes, a README and, when it has been
built, the keyboard Pico's `coco_kbd.uf2`. Flash it from the CoCo Nano's SD
card program (choose the **CoCo 3** profile, then **Flash Nano…**), or unzip
it on any Linux PC and run `bash flash.sh flash`. `flash.sh` uses Gowin's
`programmer_cli` if it finds one and otherwise `openFPGALoader`;
`PROGRAMMER=gowin` or `PROGRAMMER=openfpgaloader` picks one.

Once flashed, the board runs on its own from power-on. Going back to the
CoCo 2 is flashing that core's zip: the card, the Pico and the board stay as
they are.

**If programming fails with `Cable failed to open via the channel`**:
`ftdi_sio` has claimed the FT2232's JTAG interface, and the raw USB node is
not writable by your user. For this session, `sudo ./tools/unbind-ftdi.sh`;
for good, install `tools/99-gowin-fpga.rules` into `/etc/udev/rules.d/`,
reload the rules, and replug the board.

---

## Hardware

The board is the CoCo Nano's -- [`../hardware/coconano_pcb/`](../hardware/coconano_pcb/)
in this repository, shared with the CoCo 2 core, whose build manual covers
it, the case and the wiring. This core drives the same pins:

| Signal | FPGA pin |
|---|---|
| 27 MHz clock | 4 (LVCMOS33: the embedded SDRAM holds bank 7 at 3.3 V) |
| S1 / S2 buttons (on the Nano) | 88 / 87 |
| DISPLAY button (REV 6 board) | 29 |
| HDMI clock ± / D0 / D1 / D2 ± | 33,34 / 35,36 / 37,38 / 39,40 |
| microSD CS / MOSI / CLK / MISO (the Nano's own slot) | 81 / 82 / 83 / 84 |
| second microSD socket CS / MOSI / CLK / MISO (REV 6 J5) | 27 / 28 / 25 / 26 |
| Keyboard bridge serial in | 31 (from Pico GP0) |
| Joystick ADC CS / CLK / DIN / DOUT | 73 / 74 / 75 / 77 |
| Joystick fire right / left | 51 / 48 |
| Joystick fire 2 right / left (DIN pin 6, REV 6 board) | 30 / 41 |
| 1-bit audio | 86 |
| LEDs | 15-20 |

The build is for the **QN88** package (`build.tcl`): only there do the tools
bind the in-package SDRAM to the top level's `O_sdram_*` ports.

**Two card sockets.** At power-up the Nano's own slot is tried first; if no
card comes up there, the board's socket is tried once, and the machine stays
on whichever answered. The socket not in use gets no clock.

**Reset** is on the keyboard: **Pause** is a warm reset, as a real CoCo's
button is, and **Pause tapped twice** within half a second a cold start (the
menu's HARD RESET). **End** tapped twice is the cold start too; a single tap
of End does nothing. **Delete** empties a drive -- with the menu open, the one
the DISKS page's DRIVE row points at; with it closed, the drive the CoCo is
using (the one Disk BASIC last read or wrote) -- and tapped twice within half
a second, all four drives. The bridge forwards all three keys in the
keyboard's own report (frame 0xA9), so the Pico firmware needed no change.  Pin 49 was a
panel reset switch until 2026-11-25; the board no longer has one.

**LEDs**, active low, pin 20 down to pin 15: PLL lock, CoCo running, menu
open, keyboard bridge alive, S2 seen, S1 seen.

**The keyboard bridge** is a Raspberry Pi Pico running
[`tools/pico/`](tools/pico/README.md), the same `coco_kbd.uf2` the CoCo 2
core uses: changing the board's machine never means reflashing the Pico.

---

## The SD card

**One card serves both machines.** This machine's ROMs go in
**`/ROMS/COCO3`**, the other CoCo's in `/ROMS/COCO2` beside it; `/CARTS`, `/DISKS` and
`/TAPES` are shared with the other CoCo. A card from before 2026-12-11 still
works: with no `/ROMS/COCO3`, this machine reads `/ROM3`, and failing that
ROMs loose in `/ROMS`. Below, `/ROMS` means whichever of these the card has. The SD card program (`sdcard/`) writes this
layout.

Format a microSD card as **FAT32** and run

```bash
./tools/mkcartsd.sh /path/to/mounted/card
```

which copies `roms/coco3.rom`, a disk ROM, and the cartridges and disks in
`COCO3Only/` and `Coco2&3/` into this layout (or use the CoCo Nano's SD card
program with its CoCo 3 profile):

```
/CARTS/*.CCC          cartridge images, up to 32 KB
/DISKS/*.DSK          RS-DOS disk images
/TAPES/*.CAS *.WAV    tapes; CSAVE records into CSAVE.CAS, BLANK0-9 and TAPEnn
/ROMS/COCO3/*.ROM *.BIN  the machine: the 32 KB CoCo 3 ROM and a disk ROM
/FUJI/FUJI3.CCC       the FujiNet cartridge F5 loads; not listed in the menus
/COCO3.CFG            the settings and what is in the drives, 512 bytes
```

- The FPGA reads FAT32 **short names**: eight characters and an extension.
- **Folders** inside `/CARTS`, `/DISKS` and `/TAPES` open in the menu, two
  levels deep. Folders are made on a PC.
- **127 entries** a list. A folder is one entry, and has 127 of its own.
- Cartridges left loose in the root are listed with `/CARTS`.
- **One card serves both machines.** A CoCo 2 keeps its 16 KB BASIC and
  `COCO2.CFG` beside these; this core never takes a file under 32 KB for its
  ROM, and each machine reads only its own settings file.

---

## ROMs

| File in `/ROMS` | Recognised by | Goes to |
|---|---|---|
| the CoCo 3 ROM, 32 KB | its size; `COCO3.ROM` wins over any other 32 KB file | the internal ROM, `$8000-$FFFF` |
| a disk ROM | 8 KB or more and under 16 KB, and a name beginning `D` (`DISK11.ROM`, `DECB11.ROM`, `DISK21.BIN`) | the cartridge slot, on top |

`.ROM` and `.BIN` are both read. The 32 KB file must be a ROM the 6809 can
start on -- its RESET vector, the last word but one, points into `$8000-$FFFF`
(`$8C1B` in Tandy's) -- or the CPU is not released.

**Disk BASIC.** A CoCo 3 uses the CoCo 2's 8 KB `disk11.rom` and patches it
into Disk BASIC 2.1 itself; a 16128-byte dump of the patched `$C000-$FEFF`
(often passed round as `Disk21.bin`) works the same way, since its first 8 KB
is that ROM.

**No ROM is remembered.** Every power-up rebuilds the machine from `/ROMS/COCO3`
(or a card's old `/ROM3` or `/ROMS`). Another ROM -- an HDB-DOS, EDTASM -- is run as a cartridge:
put it in `/CARTS` as a `.CCC` and pick it from CARTS, for that session.

### SUPER COCO NANO BASIC

[`basic/`](basic/README.md) is this project's own BASIC for the CoCo 3: one
32 KB ROM with Color, Extended, Disk and Super Extended BASIC's language and
a disk system built in. Put `basic/build/COCO3.ROM` in `/ROMS/COCO3` and no
Microsoft or Tandy ROM is needed at all. Cartridges, disks and tapes work as
they do with Tandy's: CoCo 2 and CoCo 3 cartridges start (Downland's `DK`
start too), and the places in Tandy's ROM that cartridges and machine-code
programs call directly (`$A928`, `$B99C`, `[$C004]` ...) are kept, as is
the reset vector `$8C1B` that programs test for a CoCo 3. A Tandy disk ROM
left beside it is left alone.
Its manual is [`docs/SUPER_COCO_NANO_BASIC_Manual.pdf`](../docs/SUPER_COCO_NANO_BASIC_Manual.pdf).
The CoCo 2 has its own version, [`coco2/superbasic/`](../coco2/superbasic/README.md).

### ROM sets

**Not in this firmware any more.** A folder in `/CUSTOM` used to be a whole
machine of its own, picked from the menu and remembered in `COCO3.CFG`. That
was taken out to make room for the print viewer on F4, and on 2026-11-30 the
rest of the page -- ROM SETS / CUSTOM ROMS, which still loaded a loose ROM
from `/CUSTOM` for one session -- went too, on both editions, with the
`/CUSTOM` catalogue. The card's `/ROMS/COCO3` (or its old `/ROM3` or `/ROMS`) is always the machine,
`/CUSTOM` is not read, and a `COCO3.CFG` that names a set is read as the
standard machine.

### With no ROM at all

The CPU is held in reset, and the menu opens itself on the home page with
`NO BASIC ROM - PUT IN /ROMS/COCO3, RESET` on its message row. The menu is drawn
by the FPGA and needs no CPU: put a ROM on the card and choose HARD RESET (or
switch off and on), and the menu takes itself away. A machine that finds its ROM boots
straight into it and never shows the menu.

---

## Using it

### Power-up

The board configures from its SPI flash in about 0.3 s, the card is read in a
few hundred milliseconds, and the ROM and disk ROM are copied into the SDRAM.
A CoCo 3 cold start then copies its ROMs into RAM and tests the memory before
it prints anything; the machine runs that at **double speed** -- from reset
until BASIC first reads the keyboard, or three seconds -- and at the normal
rate for everything a program could time. In simulation the banner is up
0.4 s after reset.

The display is kept dark until the settings are read, so it sees exactly one
video mode. Nothing opens the menu in the first two seconds, so keys meant for
BASIC never land in it.

### Keys

| Key | |
|---|---|
| **F12** | open the menu at the home page; inside it, from any page, close it |
| **F1** | CARTS |
| **F2** or **Super** | DISKS |
| **F3** | TAPES |
| **F5** | FujiNet: load `/FUJI/FUJI3.CCC` and cold start on it, at any time; with none on the card, CARTS |
| **F7, F6, Ctrl, Alt** | the CoCo 3's own F1, F2, CTRL and ALT -- F6 in the TAPES list rewinds the tape on the deck |
| **F4** | PRINTS: the print jobs, and a viewer for them (the 6309 edition, which has no printer: SETTINGS) |
| **F8** | fast forward the tape past its last recording, at any time |
| **Page Up / Page Down** (menu) | 16 rows at a time |
| **F9 / F10 / F11** | mute / volume down / volume up |
| **Home** | CLEAR |
| **Escape** | BREAK; in the menu, back one level |
| **Pause** | warm reset; twice within half a second, a cold start (HARD RESET) |
| **End**, twice | a cold start too; one tap does nothing |
| **Delete** | empty a drive: the one in use with the menu closed, the DRIVE row's with it open; twice within half a second, all four |

F1, F2 and F3 are the folder shortcuts, as on the CoCo 2 Nano, so the CoCo
3's own F1 and F2 keys are on F7 and F6 (F1 was on F5 until 20261225). Tab is the right arrow, and `[` and `]` type as
printed. (The COCO NATURAL layout, each key the CoCo key in its place, was
dropped with the CoCo 2 Nano's on 2026-11-15; the keyboard is PC layout only.)

**Volume** has ten steps of 3 dB and starts at full at every power-up. It
applies to HDMI and the headphone jack together, and shows as a bar on screen.

The **S1 and S2** buttons on the Nano: S2 opens the menu and activates, S1
moves, each as the button is let go. Held for 1.5 s, **S2** steps to the next
display mode -- HDMI 480p, HDMI 576p, PC MONITOR (DVI) 480p, PC MONITOR 576p,
and round again -- and **S1** switches 480p NTSC / 576p PAL alone, each saved
and named on screen: the way back from a display that shows nothing. On the
REV 6 board the **DISPLAY** button does what the S2 hold does with one press.

### The menu

```
ROM               drop the cartridge, back to the card's own machine
CARTS      >      /CARTS
DISKS      >      /DISKS
TAPES      >      /TAPES
SETTINGS   >
RESET             reset, keeping whatever is loaded
HARD RESET        reboot: no cartridge; the disks and the tape stay
EXIT
```

Arrows move, **Enter** activates, **Escape** goes back. File lists are drawn
as a tree, folders marked `>`; inside a folder the top row reads `< UP`.
**Picking a tape or a cartridge closes the menu. Picking a disk leaves it
open**: the drive's star moves to the disk and the bottom line says
`DISK MOUNTED ON DRIVE n`, so another disk can go into another drive; Escape
leaves. A mount does not reset the CoCo, so a program that is running can be
given a disk while it runs.

**DISKS** has two rows above its files:

```
DRIVE             0   GAMES          the drive a disk goes into, and its disk;
                                     Enter steps it, Left empties it
NEW BLANK DISK    NEW03 (ENTER)      makes NEWnn.DSK in the folder shown
```

In DISKS the arrows work the drives too: **Right** on a disk puts it in the
first empty drive (drive 0 if all four are full), and on a disk that is
already in drive *n* moves it to drive *n*+1, drive 3 going round to 0.
**Left** takes it out of its drive, and **Left on the DRIVE row** empties the
drive that row shows. (The EJECT DISK row went on 2026-11-30.)

**No renaming from the menu.** The CoCo 3's menu has no rename (`NO_RENAME`
in `src/edition.v`): it was taken out of the standard edition on
2026-11-27 for the room that keeping the disks across HARD RESET and a power
cycle needed, and the 6309 edition never had it. The CoCo 2 has none either
now. Rename files on a PC, or on a disk with BASIC's `RENAME`.

**HARD RESET** clears the warm-start flag, forgets the cartridge and reloads
the card's disk ROM, as a power cycle would. The disks stay in their drives
and the tape stays on the deck, rewound to its beginning -- as they do across
a power cycle (see [Disks](#disks)).

### Cartridges

Loading a cartridge resets the CoCo as the image lands. A CoCo 3 copies its
ROM into RAM and only then arms PIA1's CB1, so the slot's CART line is held
low until the ROM is listening and raised once: BASIC takes the FIRQ and
starts the cartridge, as the real machine does.

- **8, 16 and 32 KB.** A cartridge sees its address with A14 inverted, as on
  the real slot: `$C000` shows the image's first 16 KB, and a program that
  switches the GIME to its 32 KB-external map (`$FF90` bits 1,0 = 11) finds
  the second 16 KB at `$8000`. RAMPAGE, RAD Warrior and GFL Championship
  Football II are 32 KB. Smaller images are mirrored, as an EPROM's unwired
  address lines mirror it.
- **Cartridges that run on both machines** decide for themselves, and what
  they test is the GIME: its registers at `$FF90-$FFBF`, the ROM map, the
  MMU. On this core those are a CoCo 3's, so such a cartridge takes its
  CoCo 3 side. See [Testing](#testing) for what Silpheed does.
- **CoCo 2 cartridges** run in the GIME's COCO mode, which is what a CoCo 3
  powers up in.
- **Bank-switched 32 KB cartridges** -- two 16 KB banks, switched by writing
  the bank number to `$FF40` -- work: Mind Roll is one. A 32 KB image counts
  as one flat ROM until it writes a bank number there, so RAD Warrior,
  Rampage, GFL Football II and Silpheed, which never do, run as before.
- Bank-switched cartridges larger than 32 KB are not supported.

### Disks

The DISKS list mounts a `.DSK` on whichever of the **four drives** the DRIVE
row points at. Reading it takes a disk operating system in the cartridge
slot: Disk BASIC from `/ROMS`, or a disk ROM from CARTS. Then, in BASIC:

```
DIR
RUN"PROGRAM"
LOADM"MALCOM":EXEC
```

- **Images are written back**: `SAVE`, `KILL`, `RENAME` and data files work as
  on a real drive. Write protect is never raised.
- **Images** up to 256 KB, headerless or with a JVC header: every single-sided
  35- and 40-track RS-DOS disk.
- **Disks stay in across a power cycle and HARD RESET.** Each drive's disk
  is saved in `COCO3.CFG` when it is mounted or ejected, and put back at
  power-up, a moment after BASIC is up, whichever folder it came from. A disk
  that is no longer in its folder -- deleted or moved on a PC -- is not put
  back, and that drive comes up empty: the machine never writes to a file it
  has not found again. Only **Left** (on the disk, or on the DRIVE row) forgets a disk; a
  cartridge or a ROM that empties the drives leaves them to come back at the
  next power-up. The SD card program forgets them all whenever it writes the
  settings, since a transfer can move files. The 6309 edition keeps its disks
  the same way (it has no tape).
- **A disk and the tape share one sector buffer.** Using a drive takes the
  tape off the deck, as mounting a disk always has; pick the tape again to
  play it.
- **NEW BLANK DISK** makes a 161280-byte disk of `$FF` -- a blank RS-DOS disk
  that needs no format -- in the folder shown.
- **`DSKINI`** formats: the track data is accepted and discarded, and the
  directory and FAT are written fresh.
- While a sector is fetched the controller holds the CPU on HALT, as a real
  Tandy controller does between bytes; OS-9 and NitrOS-9 depend on it.
- **NitrOS-9 Ease of Use**: `tools/eou_floppy.py` turns EOU's emulator boot
  floppy and its hard-drive image (`68EMU.dsk` + `68SDC.VHD`, or the 6309
  pair for the 6309 edition) into a 40-track single-sided boot floppy with
  `/DD` on drive 0: shell, windows, the everyday commands and BASIC09.
  Mount it in drive 0 and type `DOS`. GShell and the rest of EOU need the
  128 MB hard drive and do not fit.

### Tape

The TAPES list loads `.CAS` and `.WAV` images (told apart by content). Picking
one puts it on the deck at its beginning; then type `CLOAD`, `CLOADM` or
whatever the program uses. The motor line starts and stops the tape. **While
the motor runs the power-up double speed drops to normal**: BASIC times tape
bits with CPU loops. (A speed poke a program sets itself is left alone; the
menu's SPEED POKE setting went on 2026-11-30.)

**A tape behaves like a cassette: it stays where it stopped.** A second
`CLOAD` carries on from there, and a `CSAVE` records at that point, so one
tape holds several programs. It goes back to its beginning when you press
**F6** in the TAPES list, pick it again, power up, or reset. **F8**, at any
time, fast-forwards it to just past its last recording. TAPES shows `*` for a
tape at its start, `<<<` along it and `>>>` at the end of the last recording.

**Recording** goes only onto tapes meant for it: `CSAVE.CAS`, `BLANK0`-`9`
and `TAPEnn`. A game's tape is never written to. The tape last
picked, from `/TAPES` or any folder in it, is remembered in `COCO3.CFG` and
put back on the deck, rewound, at power-up; HARD RESET leaves it on the deck.
A tape that is no longer in its folder is not put back.

### Memory

**512K** is what the machine has as Tandy's upgrade left it: sixty-four 8 KB
blocks, `$00-$3F`, through the MMU registers at `$FFA0-$FFAF`. BASIC is the
128K BASIC it always was; OS-9 Level II and programs that drive the MMU
themselves use the rest.

**SETTINGS > MEMORY: 2 MB** makes the bank registers eight bits wide, the way
every memory board that took a CoCo 3 past 512K did: the top two bits of what
is written to `$FFA0-$FFAF` choose one of four 512K banks, and the registers
read back all eight bits. Blocks `$00-$FF` are then all different memory.

- The GIME itself still sees six bits. Its video, its MMU-off map
  (`$38-$3F`) and its ROM decode stay in the first 512K (blocks `$00-$3F`),
  so everything written for a stock machine runs as before.
- A program that writes block numbers with **stray top bits** (and relied on
  a 512K machine ignoring them) lands in other memory at 2 MB. That is the
  only incompatibility, and the reason 512K is the default.

### Extended memory

Beside the CoCo 3's own memory there is the CoCo 2 Nano's **extended
memory**: 4 MB more of the SDRAM, its upper half, reached through a port at `$FF50-$FF53`
rather than through the MMU, exactly as on the CoCo 2 Nano:

| Address | |
|---|---|
| `$FF50` | address bits 21-16 (bits 7-6 read 0) |
| `$FF51` | address bits 15-8 |
| `$FF52` | address bits 7-0; writing it fetches the byte there |
| `$FF53` | the byte at the address: a read gives it, a write stores one; either way the address then steps on by one |

So the programs written for the CoCo 2 Nano's extended memory -- the Nano
games (CHOMP, PLANET GUARD, TANK ZONE, SWARM, APEX, HOLLOW, SUNCROWN, NANO
BROS.) and the diagnostics disk -- run here unchanged. The CoCo 3's BASIC is
Color and Extended BASIC underneath, and with Disk BASIC from `/ROMS` their
`.DSK` images go in `/DISKS` and start as usual (`LOADM`...).

NANO LEDGER is the exception: its disk holds a CoCo 3 edition as well
(`apps/finance`), and on a CoCo 3 `RUN"LEDGER"` starts that one -- the
same program in the GIME's 16 colours, with its transactions in the CoCo 3's
own 512K through the MMU rather than here, so it runs on a real CoCo 3 too.
Both editions read and write the same ledger files, so the one disk goes
between the CoCo 2 and the CoCo 3 Nano.
Each one finds the port the way it does on a CoCo 2 Nano -- the address steps
on when `$FF53` is read, which nothing on a real CoCo does -- so a program
that says it needs a CoCo Nano finds one here.

- The 4 MB is apart from the 512K or 2 MB of RAM: the MMU, the GIME's video and
  OS-9 never see it, and the MEMORY setting does not change it.
- It is not cleared at reset or power-up, as RAM is not.
- `$FF50-$FF5F` is cartridge I/O, so a hardware cartridge decoding `$FF50`
  would clash with it; the disk controller's `$FF40-$FF4B` does not.
- The CPU never waits on it: a byte is fetched ahead, between the CPU's own
  memory cycles.
- The setting takes effect at once. Change it with nothing running: a
  program that has already mapped blocks keeps the bits it wrote.

### Joysticks

Real Tandy sticks go into the DIN sockets and are read through the MCP3008;
with no ADC fitted, a USB gamepad on the Pico drives the ports instead. See
[`docs/joysticks.md`](../docs/joysticks.md).

A CoCo 3 stick has **two buttons**, read on PIA0 port A in parallel with the
keyboard rows:

| | button 1 | button 2 |
|---|---|---|
| right stick | PA0 | PA2 |
| left stick | PA1 | PA3 |

Button 2 comes from the socket's centre contact (DIN pin 6) on a REV 6 board,
or from a gamepad's second button (B on most pads; every other pad button is
button 1). Either one presses it. On a one-button stick, and on a board that
leaves pin 6 unwired, it reads released. RAMPAGE jumps on button 2.

### Settings

A setting takes effect the moment it changes, and is saved to `/COCO3.CFG`
once, when you leave SETTINGS, and only if something changed. The S1/S2 holds
and the DISPLAY button save at once. A card with no `COCO3.CFG` gets one at
the first save.

| Setting | Values | |
|---|---|---|
| Artifact color | OFF / PHASE A / PHASE B | the false colour a TV makes of PMODE 4; the phase decides which pair is which colour |
| Aspect ratio | 4:3 / 16:9 | on HDMI, sent in the AVI InfoFrame; on a PC monitor, 4:3 draws the picture pillarboxed |
| Monitor | RGB / COMPOSITE / TV | which of the GIME's two palettes a colour number means, both from voltages measured on a real GIME |
| Video standard | 480P NTSC 60HZ / 576P PAL 50HZ | PAL gives a 50 Hz field interrupt, as a PAL machine does |
| Display | HDMI TV / PC MONITOR (DVI) | PC MONITOR sends plain DVI at 640x480; no HDMI sound there, use the jack |
| HDMI audio | ON / OFF | OFF sends silence to the display and leaves the jack playing |
| Memory | 512K / 2 MB | see [Memory](#memory) |

### If a display shows nothing

The Tang Nano 20K drives its HDMI socket from LVDS buffers, which swing about
350 mV where HDMI expects about 1 V. Many displays lock to it and some do not.

1. **Hold S2** for 1.5 s, or press **DISPLAY** on a REV 6 board: each is the
   next of the four modes, saved. Wait a few seconds after each.
2. **A powered HDMI splitter or repeater** re-drives the signal to proper
   levels; after it, any display locks.
3. **A short, good cable straight into the display.**
4. **PC MONITOR** for computer monitors, which often refuse 720x480 and
   720x576.

---

## How it is put together

### One clock, and the SDRAM's

The 27 MHz crystal feeds a PLL that makes the 135 MHz TMDS serial clock, and
`CLKDIV` divides that back to the 27 MHz pixel clock. **The whole machine --
CPU, GIME, PIAs, video -- runs on the pixel clock.** The 6809's E is
27 MHz / 30, stretched to exactly 57 cycles a video line (0.897 MHz), or twice
that at the GIME's double speed, so the picture is locked to the HDMI raster
and a program that splits a scanline comes out right.

The only other clock is the SDRAM's: 54 MHz from the part's second PLL
(`src/mem/sdram_clk.v`), crossed with toggle handshakes in
`src/mem/coco3_ram.v`. One request port serves the CPU and the card loader,
and the video has its own; if a CPU access is not back by the end of its
cycle, `gime_sam` holds E until it is.

### Memory map

Everything the CPU reads lives in the 8 MB SDRAM:

```
$000000-$07FFFF   the 512K, through the MMU (gime_mmu.v); the GIME's video
$080000-$1FFFFF   the rest of 2 MB, with SETTINGS > MEMORY at 2 MB
$200000-$207FFF   the 32 KB internal ROM, loaded off the card
$208000-$20FFFF   the cartridge, up to 32 KB, loaded off the card
```

`gime_mmu.v` is transcribed from XRoar's `tcc1014.c` and keeps its four
corners: with the MMU off the map is blocks `$38-$3F`; the `$FE00` page
bypasses the MMU when MC3 is set; RAM wins over ROM where both decode; and
`$FFE0-$FFFF` always reads the internal ROM. The two extra bank bits for 2 MB
are sixteen two-bit registers beside it in `coco3_top.v`, written from D7 and
D6 of the same `$FFA0-$FFAF` writes -- outside the GIME, as they were on a
real memory board.

### The GIME's interrupts

`gime_regs.v` holds `$FF90-$FFBF`: the enable registers `$FF92/$FF93` with the
rule that writing one drops pending bits whose enable is clear and that a
source already asserted when its enable is set interrupts at once; the 12-bit
timer on the line rate or 3.58 MHz; the border interrupts; EI0 (cartridge),
EI1 (keyboard: any PIA0 port A row low, a key or a joystick button) and EI2.
The PIAs' own interrupts reach the CPU beside them, as on a CoCo 2.

### Video and sound

`gime_video.v` draws the GIME's modes and COCO mode from the SDRAM into a line
buffer, through a palette table in block RAM with both the RGB and the
composite colours. COCO mode goes through the palette registers as on a real
GIME (slots 0-7 the VDG colours, 8-11 the two-colour graphics, 12-15 text), so a
CoCo 3 program that reprograms the palette in a CoCo-style mode gets its own
colours (a slot still holding the boot ROM's value is drawn in the 6847's own,
brighter colour, so CoCo 2 software looks as it always did), and its screen can sit anywhere in the 512K: the SAM's F0-F6 give
address bits 15-9 and `$FF9D/$FF9E` the rest. Only PMODE 4's artifact colour
is decoded from the pixels rather than looked up. The HDMI transmitter, the menu overlay, the volume bar,
the PC MONITOR pillarbox and the sound path (`src/sound/coco_audio.v`) are the
CoCo 2 core's, unchanged.

### The SD card side

`src/sd/sd_store.v` does everything on the card: SPI start-up on either
socket, FAT32, the catalogue and its folders, image loading, the disk sector
server, tape playback and recording, the settings file, the auto
start's file, renames and file creation. It is the CoCo 2 core's with the ROM
rules above in place of that machine's 8/16/24 KB ones, and without the
CoCo 2's print viewer (the printer itself is compiled out of the 6309
edition only).

**What is in the drives** is kept in `COCO3.CFG` bytes 64-127: a record for
each drive and one for the tape, eight bytes each -- the file's first cluster
and its folder's. They live in a 64-byte distributed RAM that the settings
writer sends straight out and the reader puts straight back, the cheapest way
to add 40 bytes on a part with no logic to spare. At power-up each record's
folder is listed as if opened in the menu, the file is found there again by
its cluster, and only then mounted the ordinary way. `tools/mountsave_sim.py`
checks it on the real RTL.

### Implementation notes

- **Declare before use.** iverilog 13 and later refuse a name used above its
  declaration; the sources are ordered for it.
- **No clocks made from register outputs**; everything runs on `pclk` or the
  SDRAM clock.
- **Never let a signal that crosses clock domains reach a block RAM's ports
  directly**: see `gime_video.v`'s staged write.
- **Wide multiplexers and barrel shifters are expensive on a part this full.**
  Check the CLS after every change.

---

## Testing

Simulation needs `iverilog` (the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build)
has it) and, for card images, `mkfs.vfat` and `udisksctl`. The simulators
read your own ROMs from `roms/`; none is in this repository.

- **`tools/coco3_sim.py`** boots the whole machine -- `coco3_top`, the real
  SDRAM controller and the real card loader against a FAT32 image -- and
  prints the text screen every `--step` ms. It can load a cartridge, mount a
  disk or a tape, type keys, press either joystick button, write a settings
  file (`--cfg 0089` is 2 MB) and save the HDMI picture as PPM frames.
  iverilog takes about 3 s a simulated millisecond; `--fast` leaves out the
  blocks no program can see and is a quarter quicker. `--verilator` (it needs
  `g++`) takes 0.12 s, and 0.08 s with `--fast`.
- **`tools/basic_rom_sim.py`** -- the ROM rules (and that `/CUSTOM` is ignored) on the real
  `sd_store`, with synthetic ROMs and your own.
- **`tools/sdslot_sim.py`, `tape_multi_sim.py`, `subfolder_sim.py`,
  `secfail_sim.py`, `rename_sim.py`** -- the two card sockets, tapes as
  cassettes, folders, a card that stops answering, renames.
- **`sim/rtl/tb_menu_*.v`, `tb_buttons_hold.v`, `tb_settings_save.v`,
  `tb_tape_keys.v`, `tb_tape_replay.v`, `tb_kbd_frames.v`** -- the menu, the
  buttons, the tape keys and the Pico's frames, module by module.
- **`sim/carts/mem2m.ccc`** -- a 60-byte cartridge that writes a letter to
  blocks `$00`, `$40`, `$80`, `$C0` and `$01` and reads them back onto the
  screen: `ABCDE` at 2 MB, `DDDDE` at 512K.
- **[`sim/cpu/`](sim/cpu/README.md)** -- the 6809 core in lockstep with
  `mc6809i`, and its undefined opcodes against XRoar.
- **`tools/pico/run_tests.sh`** -- the keyboard bridge's tables and parsers on
  the host.

What the cartridges do there, loaded at 420 ms as the menu loads one
(`--verilator --fast --cart FILE --cart-at 420 --frame 3000 --frames 500`).
BASIC takes the FIRQ and enters each of them at about 1.3 s:

| Cartridge | | On screen |
|---|---|---|
| RAMPAGE | 32 KB | "Welcome to Rampage! ... Do you have an RGB monitor?" by 4.0 s |
| RAD Warrior | 32 KB | 320x200 in 16 colours at once, the palette still BASIC's green for the 3.5 s it unpacks itself; "SELECT MONITOR TYPE" by 5.0 s |
| GFL Championship Football II | 32 KB | the title screen by 4.7 s |
| Silpheed | 16 KB, both machines | finds a GIME, clears `$FF90` bit 7 and draws its title in a GIME mode by 2.7 s |

None of them has been taken past its first screen in simulation.

---

## Repository layout

```
src/coco3_top.v          top level, clocking, bus, the 2 MB bank bits
src/cpu/cpu6809e.v       the 6809 (mc6809i.v beside it is the tests' reference only)
src/gime/gime_mmu.v      address decode and the MMU
src/gime/gime_regs.v     $FF90-$FFBF: control, interrupts, timer, banks, palette
src/gime/gime_sam.v      the E/Q clock and the SAM-compatibility bits
src/gime/gime_video.v    the GIME's video, and COCO mode
src/mem/coco3_ram.v      the SDRAM arbiter: CPU, loader and video
src/sdram/sdram.v        the SDRAM controller
src/io/pia6821.v         MC6821 PIA
src/io/fdc1793.v         WD1793 disk controller
src/io/menu.v            the menu: folders, settings, actions
src/io/kbd_bridge.v      the keyboard bridge's serial link
src/io/coco_joystick.v   DAC and comparator joystick model
src/io/joystick_adc.v    the MCP3008
src/io/tape_player.v     cassette playback; tape_record.v, CSAVE
src/io/printer_rx.v      the virtual printer (the standard edition only)
src/sd/sd_spi.v          SPI for the card
src/sd/sd_store.v        FAT32, catalogue, loader, disk server, tape, settings, files
src/sound/coco_audio.v   the analogue sound path
src/video/               menu overlay, volume bar, raster, pillarbox, HDMI
../sdcard/               the SD card program, shared: its CoCo 3 profile
docs/                    joysticks, headphones, the CoCo 2 Nano's manual
../hardware/             the board and cases, shared with coco2/
sim/                     RTL testbenches, the 6809 tests, test cartridge and tape
tools/                   build, card, firmware and test tools
tools/pico/              the keyboard bridge firmware
roms/                    your ROMs (not in git)
```

---

## Licence

The project's own work is under the **MIT License** -- see `LICENSE`. The
third-party parts below keep their own licences. Because some of them are GPL,
**a built firmware (`.fs`, or its zip) is under the GPL v3 as a whole**
([`LICENSES/GPL-3.0.txt`](../LICENSES/GPL-3.0.txt)). The full list, file by
file, is in [`THIRD_PARTY.md`](../THIRD_PARTY.md).

### Third-party code

| Component | Author | Licence |
|---|---|---|
| `src/cpu/mc6809i.v` (modified) -- the reference the project's own core is checked against; not in the firmware | Greg Miller | BSD 3-clause ([`docs/LICENSE.mc6809.md`](../docs/LICENSE.mc6809.md)) |
| `src/gime/gime_mmu.v`'s decode, transcribed from `tcc1014.c`; the GIME palette voltages; the MC6847T1 lower-case glyphs in `tools/gen_charrom.py`; the audio gain and offset tables in `src/sound/coco_audio.v` | XRoar, Ciaran Anscomb | GPL v3 or later |
| `src/sdram/sdram.v`, the SDRAM controller | nand2mario | Apache 2.0 ([`docs/LICENSE.sdram.md`](../docs/LICENSE.sdram.md)) |
| `tools/pico/pico_sdk_import.cmake` | Raspberry Pi (Trading) Ltd. | BSD 3-clause |

The CoCo ROM images and the cartridges and disks in `COCO3Only/` and
`Coco2&3/` are their owners' and are not redistributable. None is in this
repository, its history or the bitstream.

Tandy, TRS-80 and Color Computer are trademarks of their owners. This project
is not affiliated with or endorsed by them, and uses the names only to say
what it is compatible with.
