# CoCo Nano

A Tandy Color Computer 2 rebuilt in Verilog for the Sipeed Tang Nano 20K
(Gowin GW2AR-18C), with HDMI video and sound, a USB keyboard, real or USB
joysticks, and a microSD card for cartridges, disks, tapes and ROMs.

**You supply the ROMs.** Nothing here contains Color BASIC, Extended Color
BASIC or Disk BASIC -- they are Microsoft's and Tandy's -- and the bitstream
does not carry them either. The machine reads them from `/ROMS` on the card at
power-up: Color BASIC (8 KB) is the least it needs, Extended BASIC beside it
gives the full machine, and a disk ROM beside those gives drives. Nothing has
to be chosen. See [ROMs](#roms).

**Building or using one?** Two printable, illustrated manuals:

- **[`docs/CoCo_Nano_Build_Manual.pdf`](../docs/CoCo_Nano_Build_Manual.pdf)** --
  building it: parts list, the board, fabrication, assembly step by step,
  programming both modules, and a breadboard build in three stages.
- **[`docs/CoCo_Nano_Operators_Manual.pdf`](../docs/CoCo_Nano_Operators_Manual.pdf)**
  -- using it: the SD card, the on-screen menu page by page (every screen as
  the machine draws it), cartridges, disks, tapes, the printer, joysticks,
  displays, and programming in Color BASIC.

Rebuild both with `tools/make_manual.sh` after editing
`docs/build_manual.html`, `docs/operator_manual.html` or `docs/manual.css`.
Also:

- **[`docs/build_guide.md`](../docs/build_guide.md)** -- the same build in the
  source tree's own terms, cross-linked into the files.

This file is the reference: what is in the machine, how to build and program
it, how to use it, and how it is put together.

---

## Contents

- [What it does](#what-it-does)
- [Building](#building) and [programming](#programming)
- [Hardware](#hardware): the PCB, the case, wiring, the keyboard bridge,
  joysticks, headphones
- [The SD card](#the-sd-card) and [ROMs](#roms)
- [Using it](#using-it): power-up, keys, the menu, cartridges, disks, tape,
  the printer, settings, if a display shows nothing
- [The emulator](#the-emulator)
- [How it is put together](#how-it-is-put-together)
- [Testing](#testing)
- [Repository layout](#repository-layout)
- [Licence and third-party code](#licence)

---

## What it does

| Block | |
|---|---|
| MC6809E CPU | the project's own core, `src/cpu/cpu6809e.v`: the data sheet's bus cycles, checked cycle for cycle against `mc6809i` and XRoar -- see [`sim/cpu/README.md`](sim/cpu/README.md) |
| MC6883 SAM | address decode, display offset, map types 0 and 1, P1 page select, R0/R1 rate bits, E/Q generation |
| MC6821 PIA x2 | full register model, including the port A / port B read-back asymmetry |
| MC6847 VDG | alphanumerics, semigraphics 4 and all eight graphics modes; optionally the MC6847T1 with true lower case |
| 64 KB RAM | 32 hand-instantiated block RAMs; all-RAM mode works |
| BASIC ROM | **not in the bitstream**: built from `/ROMS` at every power-up |
| HDMI | 720x480p59.94 or 720x576p50 with 48 kHz audio; or plain DVI 640x480 for a computer monitor |
| Analogue audio | a 1-bit sigma-delta output on pin 86 for a headphone jack |
| Keyboard | a USB keyboard through a Raspberry Pi Pico, in the PC layout: keys type what is printed on them |
| Joysticks | real 6-pin DIN sticks through an MCP3008, or USB gamepads through the Pico |
| Cartridges | 8 or 16 KB images, autostarting as on the real machine |
| Disks | WD1793 and `.DSK` images on drives 0-3, read and written; `DSKINI` works |
| Tape | `.CAS` and `.WAV` playback, `CSAVE` recording onto the card |
| Printer | virtual: `LLIST` and `PRINT #-2` are filed on the card as text |
| Extended memory | 8 MB, all of the board's SDRAM, through a port at `$FF50-$FF53` |
| Menu | drawn into the HDMI picture: folders for carts, disks, tapes, settings and printouts |
| Settings | saved to `/COCO2.CFG` on the card, with the disks in the drives and the tape on the deck |

Resource use (build 20261012.05b): **99% logic, 39% registers, 10302/10368
CLS, 46/46 block RAM**. `pclk` reaches 34.2 MHz against its 27 MHz
requirement. The part is full: anything added has to free room first.

---

## Building

```bash
make
```

That generates the ROM and character-generator hex files the build needs and
runs Gowin synthesis and place-and-route headlessly. The bitstream lands at
`impl/pnr/coco2.fs`. The build must run from the project root: the Gowin Tcl
shell resolves every path relative to its working directory.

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

## Programming

```bash
make sram     # load the FPGA; gone at power off -- use this while iterating
make flash    # write the board's SPI flash; survives power cycling
make firmware # remake the firmware zip for the build that is there
```

Every build also writes **`release/coco2nano-firmware-<version>.zip`**
(`tools/make_firmware.py`): the bitstream, a `manifest.json` with its version
and SHA-256, `flash.sh`, the `ftdi_sio` fixes, a README and, when it has been
built, the keyboard Pico's `coco_kbd.uf2`. Flash it from the
[SD card program](../sdcard/README.md) (**Flash Nano…**), or unzip it on
any Linux PC and run `bash flash.sh flash`. `flash.sh` uses Gowin's
`programmer_cli` if it finds one and otherwise `openFPGALoader`
(`sudo apt install openfpgaloader`); `PROGRAMMER=gowin` or
`PROGRAMMER=openfpgaloader` picks one. Released builds are attached to
[GitHub releases](https://github.com/tazrog/coconano/releases).

Once flashed, the board runs on its own from power-on.

**If programming fails with `Cable failed to open via the channel`**, two
things have to be fixed: `ftdi_sio` has claimed interface 0 of the FT2232 (the
JTAG side), and the raw USB node is not writable by your user. For this
session:

```bash
sudo ./tools/unbind-ftdi.sh
```

For good, install the udev rule, then unplug and replug the board:

```bash
sudo install -m 644 tools/99-gowin-fpga.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules && sudo udevadm trigger
```

The rule uses `ENV{DEVTYPE}` (udev rejects a bare `DEVTYPE` key, and one bad
key disables the whole file) and a `99-` prefix so it sorts after
`70-uaccess.rules`. Check an edit with `udevadm verify <file>`.

---

## Hardware

### The PCB

`hardware/coconano_pcb/` holds the board: 100 x 55 mm, two layers, **REV 5**.
It carries the Tang Nano 20K and the Raspberry Pi Pico on sockets, the
MCP3008 joystick ADC, the two DIN joystick sockets (J1 right, J2 left), the
headphone jack and its filter (J3) and one M3 mounting hole (H1).  (REV 6
dropped the reset switch, SW1 and J4: Pause and End on the keyboard reset.)

| File | |
|---|---|
| `build_pcb.py` | places, routes and pours the board (KiCad's Python) and writes `netlist.json` |
| `coconano_pcb.kicad_pcb` | the board; `.kicad_pro` / `.kicad_prl` beside it |
| `coconano_pcb-fab.zip` | Gerbers and drill files to upload to a fab; `fab/` is the same unzipped |
| `make_fab.sh` | rebuilds the board and everything made from it, and checks it |
| `check_pcb.py` | the finished board read back against `netlist.json` |
| `check_pins.py` | the net table against Sipeed's pin labels, `coco2.cst`, the Pico and MCP3008 data sheets and the drilled row spacing |
| `NETLIST.md` | every net, and the reasoning behind it |
| `board_geometry.json` | footprint positions; the case and the manual's pictures are drawn from it |

`make_fab.sh` stops at the first failure: routing complete, DRC with zero
errors and warnings, `check_pcb.py`, Gerbers and drill, every copper pad's net
read back out of the Gerbers' own attributes and compared with `netlist.json`,
`check_pins.py`, then the layout pictures and `board_geometry.json`. DRC is
the authority on clearances and connectivity; the checks are there for what
DRC cannot know -- whether each track goes to the pin it was meant to.

**Power.** The Pico is powered from the Nano: the `PICO_5V` track joins the
Nano's 5 V pad to the Pico's VBUS (pin 40). VBUS, not VSYS, because the
keyboard plugs into the Pico's micro-USB through an OTG cable and a stock Pico
wires pin 40 straight to that socket's VBUS. One supply for the whole board
also keeps the headphone output free of ground-loop hum. Leave the Pico's
micro-USB plugged in: that socket is the keyboard.

**Updating the Pico** puts a PC on that same socket, so unplug the board's
power first: a PC plugged into the Pico while the board is powered puts the
PC's VBUS straight onto the Nano's 5 V rail. Neither module is soldered, so
the Pico can also be lifted out.

**The headphone jack** is a PJ-307 with its own footprint
(`footprints.pretty/PJ-307_Horizontal`), drawn from the manufacturer's
drilling plan: five 1.5 x 0.8 mm blade slots and five locating holes. C12
(220 µF) is the only polarised part on the board: its pad 1 is + and faces
R11/C11.

The silkscreen reads `CoCo2 Nano by tazrog` and the revision.

### The case

`hardware/coconano_case/` generates the printable two-part case from the
board's `board_geometry.json`, so its windows follow the parts. See
[`hardware/coconano_case/README.md`](../hardware/coconano_case/README.md).

### Wiring

| Signal | FPGA pin |
|---|---|
| 27 MHz clock | 4 (LVCMOS18: bank 7 is held at 1.8 V by the embedded SDRAM) |
| S1 / S2 buttons (on the Nano) | 88 / 87 |
| HDMI clock ± | 33, 34 |
| HDMI D0 / D1 / D2 ± | 35,36 / 37,38 / 39,40 |
| microSD CS / MOSI / CLK / MISO | 81 / 82 / 83 / 84 |
| Keyboard bridge serial in | 31 (from Pico GP0, pin 1) |
| Joystick ADC CS / CLK / DIN / DOUT | 73 / 74 / 75 / 77 |
| Joystick fire right / left | 51 / 48 |
| Joystick fire 2 right / left (DIN pin 6, REV 6 board) | 30 / 41 |
| 1-bit audio | 86 |
| LEDs | 15-20 |

The Tang Nano 20K's two 20-pin headers, read from the USB-C end:

- **Left:** 73, 74, 75, 85, 77, 15, 16, 27, 28, 25, 26, 29, 30, **31**, 17,
  20, 19, 18, 3V3, GND
- **Right:** 5V, GND, 76, 80, 42, 41, 56, 54, 51, 48, 55, **49**, **86**, 79,
  GND, 3V3, 72, 71, 53, 52

Pins 80 and 85 are on the headers but wired to the microSD slot: leave them
alone. Pin 55 is a configuration pin that stays in its configuration function,
so it reads as a dead input. Pins 52, 54 and 56 need
`set_option -use_sspi_as_gpio 1`, which `build.tcl` sets. Check a pin's dual
function in `impl/pnr/coco2.pin.html` before choosing it.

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

### The keyboard bridge

The keyboard is a modern USB keyboard on a **Raspberry Pi Pico** running
[`tools/pico/`](tools/pico/README.md). The Pico sends the CoCo's key matrix
to the FPGA over one wire, at every change and every 10 ms. The FPGA holds the
matrix and answers the PIA at once, so the Pico has no real-time deadline. It
relays USB gamepads the same way, and the same `coco_kbd.uf2` serves the
CoCo 2 and CoCo 3 cores.

### Joysticks

Real Tandy sticks (the 26-3008 and both Deluxe Joysticks) go into the DIN
sockets and are read through the MCP3008. With no ADC fitted, a USB gamepad on
the Pico drives the joystick ports instead. With both, a port follows the
gamepad once you move the gamepad's stick for it, and the DIN socket again
when the gamepad is unplugged.
Trim a real stick to centre with `PRINT JOYSTK(0);JOYSTK(1)`. See
[`docs/joysticks.md`](../docs/joysticks.md).

### Headphones

Pin 86 carries the same 48 kHz stream as HDMI, as a sigma-delta pulse train,
and plays even on a PC monitor with no HDMI audio. The filter is two 220 Ω
resistors, 47 nF and 220 nF to ground, 220 µF into the jack and a 1 kΩ bleed:
seven parts, no transistor, no supply. Never wire a headphone straight to the
pin. See [`docs/headphones.md`](../docs/headphones.md).

---

## The SD card

**One card serves both machines.** This machine's ROMs go in
**`/ROMS/COCO2`**, the other CoCo's in `/ROMS/COCO3` beside it; `/CARTS`, `/DISKS` and
`/TAPES` are shared with the other CoCo. A card from before 2026-12-11 still
works: with no `/ROMS/COCO2`, this machine reads `/ROM2`, and failing that
ROMs loose in `/ROMS`. Below, `/ROMS` means whichever of these the card has. The SD card program (`sdcard/`) writes this
layout.

The easy way is the desktop program in
[`../sdcard/`](../sdcard/README.md). It puts your cartridges, disks,
tapes and ROMs on the card in the names and folders the FPGA reads, sorts the
ROMs into `/ROMS` (and anything else into `/CUSTOM`, which the FPGA no longer
reads) by reading them, writes `COCO2.CFG`, adds
blank tapes, brings back what the CoCo saved before writing anything, saves
the printouts, and flashes firmware zips onto the board.

Or format a microSD card as **FAT32** and run

```bash
./tools/mkcartsd.sh /path/to/mounted/card
```

which builds this layout:

```
/CARTS/*.CCC          cartridge images (16 KB at most)
/DISKS/*.DSK          RS-DOS disk images
/TAPES/*.CAS *.WAV    tapes; CSAVE records into CSAVE.CAS, BLANK0-9 and TAPEnn
/ROMS/COCO2/*.ROM     the machine: Color BASIC, the Extended half, the disk ROM
/PRINTS/              print jobs, one PRINTnn.TXT each
/FUJI/FUJI2.CCC       the FujiNet cartridge F5 loads; not listed in the menus
/COCO2.CFG            the settings and what is in the drives, 512 bytes
```

- The FPGA reads FAT32 **short names**: eight characters and an extension.
- **Folders** inside `/CARTS`, `/DISKS` and `/TAPES` open in the menu, two
  levels deep. Folders are made on a PC.
- **127 entries** a list. A folder is one entry, and has 127 of its own.
- Cartridges left loose in the root are listed with `/CARTS`.

---

## ROMs

### What the machine is made of

Only `/ROMS` is read for the machine. `/CUSTOM` is not read at all (since
2026-11-30, when the menu's ROM SETS / CUSTOM ROMS page was removed to make
room on the part).

| File in `/ROMS` | Recognised by | Goes to |
|---|---|---|
| Color BASIC, 8 KB | its last two bytes are a reset vector into `$A000-$BFFF` | `$A000` |
| Extended BASIC, 8 KB | it begins `EX`; on its own, a name beginning `EXT` | `$8000` |
| a disk ROM, 8 KB | a name beginning `D` (`DECB11.ROM`, `DISK11.ROM`) | the cartridge window, on top |
| 16 KB | its size: both BASIC halves | `$8000-$BFFF` |
| 24 KB | its size: both halves, then its own disk ROM | `$8000-$BFFF`, and the last 8 KB in the cartridge window |

At power-up the best BASIC goes in first -- a file named `COCOBAS` (what the
SD card tool writes), then 16 KB or more, then an 8 KB file not already
identified as something else -- then the card's disk ROM on top, and an
Extended half and a Color BASIC find each other if they came separately. So,
in any directory order:

| On the card | What comes up |
|---|---|
| `BAS13` + `EXTBAS11` + `DECB11` | Extended Color BASIC with drives |
| `BAS13` + `EXTBAS11` | Extended Color BASIC |
| `BAS13` | Color BASIC |

**Nothing is remembered.** Every power-up rebuilds the machine from `/ROMS`.
Another ROM -- an HDB-DOS, EDTASM -- is run as a cartridge: put it in
`/CARTS` as a `.CCC` and pick it from CARTS, for that session.

### ROM sets (removed)

Until 2026-11-30 a folder of `/CUSTOM` could be a whole machine of its own,
picked from a **ROM SETS / CUSTOM ROMS** page of the menu and remembered in
`COCO2.CFG` bytes 10-13. The page, the rebuild and the `/CUSTOM` catalogue
were taken out to free logic on a part that was full (see
[What it does](#what-it-does)). Bytes 10-13 are now written as zero, and a set
saved by an older build is ignored: the machine comes up on `/ROMS`.

### With no BASIC at all

The CPU is held in reset, and the menu opens itself on the home page with
`NO BASIC ROM - PUT IN /ROMS/COCO2, RESET` on its message row. The menu is drawn
by the FPGA and needs no CPU: put a ROM on the card and choose HARD RESET (or
switch off and on), and the menu takes itself away. A machine that finds its
ROM boots straight into it and never shows the menu.

[`basic/`](basic/README.md) is COCO2 NANO BASIC, an original BASIC written for
this project, with its own disk ROM, NANO DOS: a machine that needs no
Microsoft or Tandy ROM at all.

[`superbasic/`](superbasic/README.md) is SUPER COCO2 NANO BASIC, the CoCo 3's
SUPER COCO NANO BASIC without the GIME's part: Extended and Disk BASIC,
FujiNet's slots as drives 4 to 7, and the 8 MB of extended memory for arrays.
Its two files, `COCOBAS.ROM` and `DSUPER.ROM`, go in `/ROMS/COCO2` on their
own. Its manual is
[`docs/SUPER_COCO2_NANO_BASIC_Manual.pdf`](../docs/SUPER_COCO2_NANO_BASIC_Manual.pdf).

The character generator does stay in the bitstream: `tools/gen_charrom.py`
draws the MC6847's upper case, and the MC6847T1's lower case comes from
XRoar's dump of the real part.

---

## Using it

### Power-up

The board configures from its SPI flash in about 0.3 s (`build.tcl` sets a
25 MHz loading rate), the card is read in a few hundred milliseconds, and
Color BASIC reaches `OK` about 0.7 s after that. The machine runs at double
speed through Color BASIC's memory test -- the SAM's R1 rate, from reset until
the first instruction outside Color BASIC, the first keyboard read, or three
seconds -- and at the normal rate for everything a program could time.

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
| **F4** | PRINTS: the print jobs, and a viewer for them |
| **F5** | FujiNet: load `/FUJI/FUJI2.CCC` and cold start on it, at any time; with none on the card, CARTS |
| **F6** | rewind the tape on the deck, at any time |
| **Delete** | empty a drive: the DRIVE row's with the menu open, the one in use with it closed; twice within half a second, all four |
| **Pause** | warm reset; twice within half a second, a cold start (HARD RESET) |
| **End**, twice | a cold start too; one tap does nothing |
| **F8** | fast forward the tape past its last recording, at any time |
| **Page Up / Page Down** (menu) | 16 rows at a time |
| **F9 / F10 / F11** | mute / volume down / volume up |
| **Home** | CLEAR |
| **Escape** | BREAK; in the menu, back one level |

Super is not a CoCo key, so the shortcuts take nothing from the machine.
SETTINGS has no key of its own: it is a row on the home page. Keys type what
is printed on them (the COCO NATURAL layout was removed on 2026-11-15): Tab is
the right arrow, and `[` and `]` type as printed (the CoCo's SHIFT-DOWN and
SHIFT-RIGHT). SHIFT-0 (lower case on and off) and SHIFT-@ (pause a listing)
have no PC key yet.

**Volume** has ten steps of 3 dB; full volume is exactly the unscaled signal,
and it starts at full at every power-up. It applies to HDMI and the headphone
jack together, and shows as a bar on screen.

The **S1 and S2** buttons on the Nano: S2 opens the menu and activates, S1
moves. Held for 1.5 s, **S2** steps to the next display mode -- HDMI 480p,
HDMI 576p, PC MONITOR (DVI) 480p, PC MONITOR 576p, and round again -- and
**S1** switches 480p NTSC / 576p PAL alone, each saved and named on screen:
the way back from a display that shows nothing. On the CoCo Nano board the
**DISPLAY** button at the rear, under the HDMI socket, does what the S2 hold
does with a single press.

### The menu

```
ROM               drop the cartridge, back to the card's own machine
CARTS      >      /CARTS
DISKS      >      /DISKS
TAPES      >      /TAPES
SETTINGS   >
PRINTS     >      /PRINTS: the print jobs, and a viewer
RESET             reset, keeping whatever is loaded
HARD RESET        reboot: no cartridge; the disks and the tape stay
EXIT
```

Arrows move, **Enter** activates, **Escape** goes back. File lists are drawn
as a tree, folders marked `>`; inside a folder the top row reads `< UP`.
**Picking a tape closes the menu**, and the next S2 tap opens it on TAPES again,
on the same tape (F12 always opens the home page; F3 goes to TAPES).

**DISKS** has two rows above its files:

```
DRIVE             0   GAMES          the drive a disk goes into, and its disk;
                                     Enter steps it, Left empties it
NEW BLANK DISK    NEW03 (ENTER)      makes NEWnn.DSK in the folder shown
```

On a disk, **Right** puts it in the first empty drive; pressed again it moves
the disk to the next drive (0, 1, 2, 3, then round to 0). **Left** ejects it.
**Left on the DRIVE row** empties the drive that row shows. (The EJECT DISK
row went on 2026-11-30; the help line reads `RIGHT MOUNT/NEXT DRIVE  LEFT
EJECT`.)

**No renaming from the menu.** The menu has no rename (`NO_RENAME` in
`src/edition.v`), as on the CoCo 3: it was taken out on 2026-11-27 for the
room that keeping the disks and the tape across a power cycle needed. Rename
files on a PC, or on a disk with BASIC's `RENAME`. (A used `BLANKn` still
becomes `TAPEnn` by itself: that is not the menu's rename.)

**HARD RESET** clears the warm-start flag, forgets the cartridge and reloads
the card's disk ROM, as a power cycle would. The disks stay in their drives
and the tape stays on the deck, rewound to its beginning -- as they do across
a power cycle (see [Disks](#disks)).

### Cartridges

Loading a cartridge resets the CoCo as the image lands, so one with the `DK`
signature autostarts exactly as on the real machine. An 8 KB image -- every
disk ROM -- is mirrored into the upper 8 KB of the window as a real cartridge
is. The cartridge is kept separately from main RAM (see
[RAM and the cartridge store](#ram-and-the-cartridge-store)), so a 64K program can use all-RAM mode and still call the
disk ROM.

### Disks

The DISKS list mounts a `.DSK` on whichever of the **four drives** the DRIVE
row points at. Reading it takes a disk operating system in the cartridge
window: Disk BASIC from `/ROMS`, or a disk ROM from CARTS. Then, in BASIC:

```
DIR
RUN"PROGRAM"
```

- **Images are written back**: `SAVE`, `KILL`, `RENAME` and data files work as
  on a real drive. Write protect is never raised.
- **Images** up to 256 KB, headerless or with a JVC header: every single-sided
  35- and 40-track RS-DOS disk.
- **A drive keeps its disk** when you move between folders: each drive holds
  its disk by its place on the card, not by its row in the list.
- **Disks stay in across a power cycle and HARD RESET.** Each drive's disk
  is saved in `COCO2.CFG` when it is mounted or ejected, and put back at
  power-up, a moment after BASIC is up, whichever folder it came from. A disk
  that is no longer in its folder -- deleted or moved on a PC -- is not put
  back, and that drive comes up empty: the machine never writes to a file it
  has not found again. Only **Left** (on the disk, or on the DRIVE row)
  forgets a disk; a cartridge that empties the drives leaves them to come back
  at the next power-up. The SD card program forgets them all whenever it writes
  the settings, since a transfer can move files.
- **A disk and the tape share one sector buffer.** Using a drive takes the
  tape off the deck, as mounting a disk always has; pick the tape again to
  play it. (Before build 20261126.01b a drive whose map had been dropped for
  a tape answered every read with an I/O error.)
- **NEW BLANK DISK** makes a 161280-byte disk of `$FF` -- a blank RS-DOS disk
  that needs no format -- in the folder shown. `blank_disks/BLANK0-3.DSK` are
  the same, ready to copy.
- **`DSKINI`** formats: the track data is accepted and discarded (a `.DSK`
  holds sectors only), and the directory and FAT are written fresh. It does not
  erase the sectors.
- **NitrOS-9**: `tools/nitros9_floppy.py` turns the CoCo SDC build
  (`NOSSDC.dsk`) into a 35-track floppy, `NOS9FLP.DSK`, which boots here.

### Tape

The TAPES list loads `.CAS` and `.WAV` images (the format is told from the
file, not its extension). Picking one puts it on the deck at its beginning;
then type `CLOAD`, `CLOADM` or whatever the program uses, as on the real
machine. `.CAS` is played with exact synthesised tones; `.WAV` must be 8-bit
mono PCM and plays as recorded. The motor line starts and stops the tape, and
playback waits on the leader until the CoCo is actually reading.

**A tape behaves like a cassette: it stays where it stopped.** A second
`CLOAD` carries on from there, and a `CSAVE` records at that point, so one
tape holds several programs one after another. It goes back to its beginning
when you press **F6** (at any time, menu open or not), pick it (or another tape) again, power up, or
reset. **F8**, also at any time, fast-forwards it to just past its last recording, ready for a
`CSAVE` after everything already on it. The bottom line of TAPES shows both
keys.

```
  TAPES
  > * TAPE01           at its beginning
  >   TAPE01   <<<     somewhere along it, more recorded after
  >   TAPE01   >>>     at the end of the last recording
```

**Recording** goes only onto tapes meant for it: `CSAVE.CAS`, `BLANK0`-`9`
and `TAPEnn`. A game's tape is never written to. Half a second after a save
onto a `BLANKn`, the file is renamed `TAPEnn` (the next number free), and can
still be recorded on; rename it to anything else (on a PC) to protect it. The tape last
picked, from `/TAPES` or any folder in it, is remembered in `COCO2.CFG` and
put back on the deck, rewound, at power-up; HARD RESET leaves it on the deck.
A tape that is no longer in its folder is not put back.

A CoCo only sends the cassette to the speaker when a program selects it, so a
`CLOAD` is silent, as on the real machine.

### The printer

A CoCo prints by toggling PIA1 PA1 a bit at a time from software, with PB0 as
the printer's BUSY. `src/io/printer_rx.v` decodes that by counting writes to
`$FF20`, so it works at any baud rate BASIC is set to and at either CPU speed,
and it only accepts a start bit that follows a BUSY poll, so sound written to
the same register never prints. Each job is filed as `/PRINTS/PRINTnn.TXT` --
a job ends after 2.5 s with nothing sent; past 128 KB it carries on in the next
number. With no `/PRINTS` folder there is no printer. The SD card program
copies the jobs off as text and as a PDF on green-bar paper.

**PRINTS** in the menu (**F4**) lists the jobs, and **Enter** shows one on
screen, 56 columns, a line to a row. **Down** carries on where the screen
stopped and on into the next 512-byte page; **Up** goes back to the top of
the page, then to the page before; **Escape** goes back to the list. The page
is read into the printer's own 512-byte buffer, which is free whenever no job
is open, so the viewer costs no memory of its own. It assumes the file is in
one contiguous run, as every job the printer writes is.

Nothing on the card changes until a job closes: its clusters are found free
when it opens, filled as it goes, and the FAT chain and directory entry are
written at the end, so a power cut mid-job leaves no trace.

### Memory

PIA1 PB2 is tied high, the strap that tells Color BASIC it has 64K. As on a
real 64K CoCo 2, BASIC's own `MEM` is unchanged; programs reach the upper 32K
through the SAM: **TY** (`$FFDF`/`$FFDE`) for all-RAM mode and **P1**
(`$FFD5`/`$FFD4`) to choose which half the `$0000-$7FFF` window shows in map
type 0. The interrupt vectors at `$FFF0-$FFFF` always come from the ROM, in
both map types, as on the real part. P1 applies to the CPU only; the VDG's
fetch is the flat 16-bit address.

The **SAM rate bits** work: R1 doubles every cycle, R0 doubles all but RAM
cycles. The boot turbo forces R1 from power-up until BASIC is up. (SETTINGS >
SPEED POKE, which forced them from the menu, was removed on 2026-11-30; a
program can still poke them.)

**Extended memory**: all 8 MB of the Nano's SDRAM is reached through a port at
`$FF50-$FF53` -- three address bytes, high first (`$FF50` holds bits 22-16),
then a data byte, the address stepping on after each data access. NANO BASIC keeps its number arrays
there, and the games use it for pictures, sound and levels.

### Settings

A setting takes effect the moment it changes, and is saved to `/COCO2.CFG`
once, when you leave SETTINGS (`< BACK`, Esc, a shortcut key, or closing
the menu, F12 included), and only if something changed. The message line then says
**SETTINGS SAVED**. So a display mode picked by mistake is gone at the next
power-up unless you left the page in it. The S1/S2 holds still save at once.
The settings are read at power-up. A card with no `COCO2.CFG` gets one at the
first save.

| Setting | Values | |
|---|---|---|
| Artifact color | OFF / PHASE A / PHASE B | the false colour a TV makes of PMODE 4 in the white set; the phase decides which pair is which colour |
| Aspect ratio | 4:3 / 16:9 | on HDMI, sent in the AVI InfoFrame for the TV to scale; on a PC monitor, 4:3 draws the picture pillarboxed |
| VDG chip | MC6847 / MC6847T1 | the T1 shows true lower case once a program sets GM0 (`POKE 65314,16`), as in a CoCo 2B |
| Video standard | 480P NTSC 60HZ / 576P PAL 50HZ | 720x480p59.94 or 720x576p50; PAL gives a 50 Hz field interrupt, as a PAL machine does |
| Display | HDMI TV / PC MONITOR (DVI) | PC MONITOR sends plain DVI at 640x480 60 Hz, the one mode every display must accept; no HDMI sound there, use the jack |
| HDMI audio | ON / OFF | OFF sends silence to the display and leaves the jack playing |

### If a display shows nothing

The Tang Nano 20K drives its HDMI socket from LVDS buffers, which swing about
350 mV where HDMI expects about 1 V. Many displays lock to it and some do not,
and no RTL can change that. In order of how likely each is to help:

1. **Hold S2** for 1.5 s, or on the CoCo Nano board **press DISPLAY** at the
   rear: each is the next of the four modes (HDMI 480p, HDMI 576p, PC MONITOR
   480p, PC MONITOR 576p), saved. Wait a few seconds after each for the display
   to lock; four tries cover every mode.
2. **A powered HDMI splitter or repeater** between the Nano and the display
   re-drives the signal to proper levels; after it, any display locks.
3. **A short, good cable straight into the display**, with no adapters,
   switches, soundbars or receivers in between, and try another input.
4. **PC MONITOR** for computer monitors, which often refuse the television
   modes 720x480 and 720x576.
5. **The Monitor edition** (below) if a computer monitor still shows nothing:
   it sends 1280x720, which every monitor takes. 1080p is beyond this part's
   serialisers.

### The Monitor edition (720p)

```bash
make monitor
FS=impl/pnr/coco2_monitor.fs tools/flash.sh flash
```

A second bitstream, `impl/pnr/coco2_monitor.fs`, with the same machine and a
different video output: **1280x720 DVI**, for computer
monitors that will not show the 480p/576p television modes. 720p59.94 when
the CoCo is NTSC, 720p50 when it is PAL. ASPECT 4:3 draws the picture 960
wide with black either side; 16:9 fills the screen. There is no HDMI sound
(DVI has none), so use the headphone jack; the DISPLAY setting's HDMI TV /
PC MONITOR choice does nothing here, and the DISPLAY button only switches
between 60 Hz and 50 Hz every second press.

The chip is full, so this edition makes room by building the character ROM
as one dual-port block instead of two (`tools/gen_charrom_init.py`) and by
leaving out the HDMI audio packets. The CoCo runs off the 27 MHz crystal
directly, and `src/video/dvi720.v` scales its raster to 720p through a
two-line buffer, locked to it line for line (see that file's header).
`sim/rtl/tb_dvi720.v` checks the lock and the scaling. To go back, flash
the normal `impl/pnr/coco2.fs`.

### The FujiNet edition

```bash
make fujinet          # impl/pnr/coco2_fujinet.fs
make flash-fujinet    # or sram-fujinet, report-fujinet
```

The same machine with the CoCo's serial port, the bit-banger, brought out to
two header pins for an ESP32-DevKitC running FujiNet: PIA1 PA1 on FPGA pin 71
(header pad 38) and PIA1 PB0 on pin 72 (pad 37). The virtual printer is left
out (`NO_PRINTER`), because PA1 carries DriveWire here. The wiring, the
ESP32's speed resistors and its firmware are in
[`docs/fujinet.md`](../docs/fujinet.md). Built and released; proved on a board at 57,600 baud (2026-12-10). The emulator has the same line, for trying FujiNet software
against FujiNet-PC ([`emu/`](emu/README.md#fujinet)).

---

## The emulator

[`emu/`](emu/README.md) is the CoCo Nano on a Linux PC: a CoCo 2 in a window,
running from an SD card folder in the Nano's layout, with the Nano's F12
menu, ROM rules, settings and keys. A card made for the board works in it, and
what it saves goes back to the board. `emu/install.sh` builds it and adds
**CoCo Nano Emulator** to the application menu. With SETTINGS > FUJINET on
it is the FujiNet edition: the bit-banger talks DriveWire to FujiNet-PC
(see [its README](emu/README.md#fujinet)).

---

## How it is put together

### One clock

The 27 MHz crystal feeds a PLL that makes the 135 MHz TMDS serial clock, and
`CLKDIV` divides that back to the 27 MHz pixel clock, so the two are aligned
by construction. **The whole machine runs on the pixel clock.** The 6809's E
clock is 27 MHz / 30, with 6 of every 57 cycles stretched by one clock so that
57 cycles are exactly one VDG scanline: 0.8969 MHz against a real CoCo 2's
0.8949. In exchange the VDG is locked to the HDMI raster, with no tearing and
no clock-domain crossing between the CPU, SAM, PIAs and video. The only
crossings are the keyboard link and the extended memory, whose SDRAM runs on
a clock of its own.

720 HDMI pixels are 360 VDG pixels and 480 lines are 240, so the VDG's 256x192
picture is drawn at exactly 2x, centred in its border. Two HDMI lines a VDG
scanline also give the 15.734 kHz horizontal sync PIA0 expects.

**Programs that split a scanline** (Dragonfire changes colour set at the same
place on every line) come out right because the CPU is locked to the raster
and the VDG samples CSS on each E cycle of a line and draws the next line pair
from those samples. `CSS_CYC0` in `mc6847.v` places the samples, calibrated
against a photograph of a real CoCo.

### Video

The VDG fetch is a two-stage pipeline -- RAM byte, then character-generator
byte -- with the pixel index delayed to match.

**Artifact colour** is decoded from a five-pixel window: luma from the three
centre pixels (1-2-1), chroma from all five (1-2-2-2-1, alternating signs keyed
to the pixel's own position, since the subcarrier phase is fixed by burst).
That gives the soft edges a television shows, and a fully alternating pattern
lands on the azure `#0080FF` and orange `#FF8000` a CoCo makes. One byte of
lookahead comes from a spare RAM read in each eight-pixel span. In graphics
modes each HDMI pixel is also averaged with the one before it, as a
television's limited bandwidth blends neighbouring pixels.

**PC MONITOR** sends the same 27 MHz raster with the outer 40 pixels of
border left out of the active line: 640x480 at VGA's own 31.47 kHz and
59.94 Hz. Its 4:3 pillarbox draws each VDG pixel one and a half HDMI pixels
wide, blending the shared half.

### Sound

There is no sound chip on a CoCo: one analogue IC holds a 6-bit DAC, a
three-way source multiplexer and an enable, and a single-bit line from PIA1
PB1 joins the output. The multiplexer's select lines also pick which joystick
axis the comparator reads.

`src/sound/coco_audio.v` models the analogue bus with XRoar's measured gain and
offset tables, per source and per single-bit state, and the parts that matter
for clean sound:

- **The single-bit line is not a multiplexer source**; it loads the bus, so it
  changes the DAC's gain as well as its offset.
- **An undriven bus holds its voltage**, and unused inputs idle at mid-scale,
  so joystick scans sweeping the multiplexer do not crack the audio.
- **A DC blocker** at about 3.7 Hz stands in for the coupling capacitor. It is
  preloaded with the new operating point on an isolated sound-enable edge
  (none other within 25 ms), which removes the pop at each end of a note while
  leaving joystick reads alone.
- **Three one-pole low-pass sections** at 16.8 kHz, before the rate change,
  keep a square wave's harmonics from folding back as inharmonic tones; a
  boxcar decimates to 48 kHz and a small compensator follows.
- **Gain x7**, then the volume, then both outputs: HDMI data islands and the
  sigma-delta pin. The modulator is first order; its noise sits 50 dB under the
  6-bit DAC's own.
- **The audio stream free-runs** from the board reset, not the CoCo's, so a
  CoCo reset or a card load never leaves a hole in the HDMI stream.

HDMI audio travels in data islands with ACR, AVI and Audio InfoFrames and GCP.
`tools/hdmi_audio_check.py` is a software HDMI sink that decodes the TMDS
stream from simulation (TERC4, BCH, parity, the channel-status block); run it
after any change to the data islands.

### The SD card side

`src/sd/sd_store.v` does everything on the card: SPI start-up, FAT32, the
catalogue and its folders, image loading, the disk sector server, tape
playback and recording, the settings file, renames, file creation and the
printer.

- **Disks.** A mount walks the image's cluster chain once into a table of
  sector addresses, so each sector afterwards costs one card read. There is one
  such table, and the four drives share it: a request for another drive
  rebuilds it, which costs a handful of card reads. While a read is in flight
  the controller holds the CPU on HALT, as a real Tandy controller does between
  bytes; NitrOS-9 depends on it.
- **What is in the drives** is kept in `COCO2.CFG` bytes 64-127: a record
  for each drive and one for the tape, eight bytes each -- the file's first
  cluster and its folder's. They live in a 64-byte distributed RAM that the
  settings writer sends straight out and the reader puts straight back, the
  cheapest way to add 40 bytes on a part with no logic to spare. At power-up
  each record's folder is listed as if opened in the menu, the file is found
  there again by its cluster, and only then mounted the ordinary way.
- **The WD1793** implements the seven status bits Disk BASIC tests, and
  generates the index pulse at 300 RPM; seeks and spin-up are instant.
- **Creating files** (NEW BLANK DISK, `COCO2.CFG`, print jobs) uses contiguous
  free clusters only, so a chain is computed rather than stored. The FAT is
  written before the directory entry, so an interrupted creation leaves lost
  clusters, never an entry pointing at free ones. FSInfo's counts are written
  as unknown, which the FAT32 specification allows and `fsck.vfat` accepts.
- **Card waits** allow about 1.4 s for a write to finish programming, well
  past the specification's 250-500 ms.

### RAM and the cartridge store

The main RAM is 32 Gowin `DPX9B` block RAMs in `src/mem/coco_memory.v`,
instantiated by hand because Gowin's synthesis will not infer a 64 KB
dual-port array. Each block is 2048 x 9, and **the cartridge is kept in the
ninth bits**: bit *k* of cartridge byte *C* is the ninth bit of block
`{C[12:11], k}` at word `C[10:0]`. That is exactly 8 KB, costs no block RAM,
and reads with no extra access. A 16 KB image keeps its top half in RAM at
`$E000-$FEFF`. Every block RAM on the part is in use: 32 main RAM, 8 BASIC
ROM, 2 character set, 4 card.

### Implementation notes

- **Use `DPX9B`, not `DPB`, for 9-bit block RAM.** `DPB` silently turns a
  width of 9 into 16, with only an EX0205 warning.
- **`initial` loops unroll to 2000 iterations**, so a large RAM cannot be
  cleared that way; block RAM comes up zeroed.
- **A Verilog task is built once per call site.** State machines here set a
  flag in each state and run each task once, at the end of the cycle.
- **No clocks made from register outputs.** A flop clocked that way dropped its
  first edge after power-up, which no simulator shows. Everything runs on
  `pclk`.
- **Anything that gates a whole feature needs a real reset**, not just a
  declaration initialiser.
- **HDMI control periods** must be at least 12 pixels, and the sync signals
  must reach `hdmi_tx` with the same pipeline lag as `de`; both were sources
  of lost audio packets.
- **Audio subpacket status bits go in byte 6** (HDMI 1.4 Table 5-13), not
  between the two samples.
- **Wide multiplexers and barrel shifters are expensive on a part this full.**
  Prefer lookups and counters, and check the CLS after every change.

---

## Testing

- **[`sim/cpu/`](sim/cpu/README.md)** -- the 6809 core in lockstep with
  `mc6809i` on random programs, and its undefined opcodes against XRoar.
- **[`sim/`](sim/README.md)** -- `sim/coco_tb.py` boots the real ROMs on a
  Python machine model with the disk controller ported line by line;
  `sim/rtl/` runs the synthesised modules under `iverilog`, including the real
  `sd_store.v` against an SD card model and real FAT32 images.
- **`tools/*_sim.py` and `tools/*_test.py`** -- each subsystem against the real
  RTL or a bit-accurate port: subfolders, renames, the ROM rules, tape recording,
  the printer, file creation, the cartridge store, the VDG, the menu, HDMI
  audio. `tools/menu_render.py` and `tools/vdg_render.py` draw the menu and a
  cartridge's frame without a build.
- **`../sdcard/tests/`** -- the SD card program, including a card it writes
  read back by the FPGA's own `sd_store.v`.
- **`tools/pico/run_tests.sh`** -- the keyboard bridge's tables and parsers on
  the host.

The simulators read your own ROM images from a `roms/` folder beside the
project; none is in this repository.

---

## Repository layout

```
src/coco2_top.v          top level, clocking, bus
src/cpu/cpu6809e.v       the 6809 (mc6809i.v beside it is the tests' reference only)
src/io/sam.v             MC6883 SAM
src/io/pia6821.v         MC6821 PIA
src/io/fdc1793.v         WD1793 disk controller
src/io/menu.v            the menu: folders, settings, actions
src/io/kbd_bridge.v      the keyboard bridge's serial link
src/io/coco_joystick.v   DAC and comparator joystick model
src/io/joystick_adc.v    the MCP3008
src/io/printer_rx.v      the virtual printer
src/sd/sd_spi.v          SPI for the card
src/sd/sd_store.v        FAT32, catalogue, loader, disk server, tape, settings, files
src/sound/coco_audio.v   the analogue sound path
src/video/mc6847.v       VDG
src/video/menu_overlay.v the menu, drawn into the picture
src/video/vol_osd.v      the volume bar
src/video/video_timing.v NTSC/PAL raster
src/video/hdmi_tx.v      TMDS, data islands, audio
src/mem/coco_memory.v    64 KB RAM, BASIC ROM, character generator, cartridge store
src/mem/xmem.v           the extended-memory port
basic/                   COCO2 NANO BASIC and NANO DOS
superbasic/              SUPER COCO2 NANO BASIC
../sdcard/               the SD card program (shared)
emu/                     the CoCo Nano emulator for Linux
hardware/coconano_pcb/    the PCB
hardware/coconano_case/  the printable case
docs/                    manual, build guide, joysticks, headphones
sim/                     machine model and RTL testbenches
tools/                   build, card, firmware and test tools
tools/pico/              the keyboard bridge firmware
tools/joytest/           a joystick test disk
tools/nanodiag/          a diagnostics disk
blank_disks/             blank RS-DOS disks (not in git)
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
| MC6847T1 lower-case glyphs in `tools/gen_charrom.py`, and so in the character generator and `../sdcard/printout.py` | XRoar, Ciaran Anscomb | GPL v3 or later |
| Audio gain and offset tables in `src/sound/coco_audio.v`, measured on real hardware | XRoar, Ciaran Anscomb | GPL v3 or later |
| `src/mem/sdram.v`, the SDRAM controller behind the extended memory | nand2mario | Apache 2.0 ([`docs/LICENSE.sdram.md`](../docs/LICENSE.sdram.md)) |
| `tools/pico/pico_sdk_import.cmake` | Raspberry Pi (Trading) Ltd. | BSD 3-clause |

Not stored here: XRoar's `mc6809.c`, built into `sim/cpu/ref6809` from an
XRoar source tree as a second reference for the 6809 (GPL v3 or later); the
MC6809 Python package `sim/coco_tb.py` downloads into `sim/.deps/` (GPL v3);
the Pico SDK and TinyUSB (BSD 3-clause and MIT); and Gowin's simulation
library, read from the Gowin install.

The CoCo ROM images are Tandy's and are not redistributable. None is in this
repository, its history or the bitstream.

Tandy, TRS-80 and Color Computer are trademarks of their owners. This project
is not affiliated with or endorsed by them, and uses the names only to say
what it is compatible with.
