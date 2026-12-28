# CoCo Nano Emulator

The CoCo Nano on a Linux PC: a Color Computer 2 in a window, running from an
SD card folder laid out exactly as the Nano's card is, with the Nano's own F12
menu, settings and keys. A card set up for the board works here, and what the
emulator saves onto it -- disks, recorded tapes, print jobs, settings -- goes
back to the board.

![the menu](../sim/menu_scene0.png)

## Install

```bash
./install.sh
```

That builds it if needed and adds **CoCo Nano Emulator** to the application
menu (`./install.sh --remove` takes it out). It needs `build-essential`,
`libsdl2-dev` and `python3`, and `zenity` to choose the card folder from a
window:

```bash
sudo apt install build-essential libsdl2-dev python3 zenity
```

`./build.sh` alone builds `build/coconano-emu`. Its 6809 is XRoar's (GPL v3
or later), compiled from XRoar 1.12.1's source, which is
not in this repository: the script uses `$XROAR_SRC`,
`~/Downloads/xroar-1.12.1` or `build/xroar-1.12.1`, and downloads it into
`build/` if none is there.

## The card

The first time, it asks where the SD card is; after that it opens the same
folder each time. To change it:

- **SETTINGS > SD CARD FOLDER** in the F12 menu. Selected, it shows the whole
  path under the list; **Enter** opens a folder window, starting at the card
  in use, while the CoCo keeps running. The machine is rebuilt from the new
  card at once (the cartridge, disks and tape are let go), and the choice is
  remembered. A folder that cannot be opened, or a cancelled window, leaves
  the card as it was.
- From a terminal:

  ```bash
  build/coconano-emu /path/to/card     # this card, remembered from now on
  build/coconano-emu --choose-card     # the folder window first
  build/coconano-emu CARD --coco3      # start as the CoCo 3 (--coco2), whatever it was last
  build/coconano-emu CARD --videos DIR # Ctrl-R's recordings into DIR
  build/coconano-emu CARD --fujinet    # FujiNet on: DriveWire to FujiNet-PC (below)
  ```

If the remembered folder is not there when it starts (a microSD card not
plugged in, say), the menu opens on SD CARD FOLDER and says so.

The folder is the Nano's card layout:

```
CARTS/  DISKS/  TAPES/    cartridges, disks and tapes; folders two levels deep
ROMS/COCO2/ ROMS/COCO3/   the machine: Color BASIC, the Extended half, a disk ROM
                          (COCO3: the CoCo 3's 32 KB ROM); a card's old ROM2/,
                          ROM3/, or ROMs loose in ROMS/, are read too
CUSTOM/                   not read (ROM sets went on 2026-11-30, as on the Nano)
PRINTS/                   print jobs land here
COCO2.CFG                 the settings, shared with a real card
```

- **Your ROMs.** None comes with it. Each machine's ROM folder -- `ROMS/COCO2/`
  for the CoCo 2, `ROMS/COCO3/` for the CoCo 3, as the SD card program writes
  them, else a card's old `ROM2/` or `ROM3/`, else `ROMS/` -- is read by the Nano's rules: a
  16 KB `COCOBAS.ROM`, or `bas13.rom` and `extbas11.rom` as two files, and a
  disk ROM whose name begins `D` (`DECB11.ROM`, `DISK11.ROM`) for drives.
  With no BASIC the menu opens on its home page and says so: put one in its ROM folder (`ROMS/COCO2/`)
  and press **F5**.
- **The CoCo Nano program's Emulator tab** starts it on a simulated card made
  from your folders, and syncs back what it saved when it closes.
- **Any card works**: a mounted microSD card, a folder the
  [SD card program](../../sdcard/README.md) staged with **Folder…**, or a
  folder of your own. Folder names are matched in any case, and the SD card
  program's source folders (`cart`, `disks`, `tape`, `roms`, `custom`) are
  taken as well, so a folder of sources works as a card.
- **Files of any name.** The menu shows each as an 8.3 name, as the Nano does.

## Using it

It is the Nano: see the [main README](../README.md#using-it) and the manual
for the menu, ROM sets, disks, tapes and settings. In short:

| Key | |
|---|---|
| **F12** | the menu, at the home page; in it, from any page, close it |
| **F1 F2 F3 F4** (or **Super** for DISKS, **Tab** in COCO NATURAL for SETTINGS) | CARTS, DISKS, TAPES, SETTINGS |
| **F6 / F8** in TAPES | rewind / wind past the last recording |
| **Page Up / Down** | a page of the menu |
| **F9 / F10 / F11** | mute / volume down / up |
| **Home** | CLEAR; **Escape** is BREAK |
| **F5** | the reset button: tap for a warm reset, hold a second for a cold start |
| **F7** | full screen |
| **Ctrl-R** | record the screen and sound to an MP4, and stop (needs `ffmpeg`) |

**Recording.** Ctrl-R starts recording what the window shows, with its
sound; Ctrl-R again stops, and the video is saved as
`~/Videos/CoCo Nano/coconano-YYYYMMDD-HHMMSS.mp4`, or in the folder given with
`--videos DIR` (`$COCONANO_VIDEOS` also works). The CoCo Nano program's Emulator tab
has a **Save recordings in** folder for it, which `coco emu --videos DIR` sets
too, and passes it on. A red dot blinks in the corner and the title says REC while it
records; neither is in the video. One picture is kept for every field the CoCo
draws, with that field's sound, so the two stay together even if the PC falls
behind. It needs `ffmpeg`. On the CoCo 3, CTRL-R does not reach the CoCo.

## FujiNet

The REV 7 board's FujiNet, an ESP32-DevKitC on the CoCo's serial port, is
in the emulator too, as the FujiNet edition of the firmware has it
(`docs/fujinet.md`):

- **The line.** PIA1 PA1 out and PB0 in are a serial line timed in the
  CoCo's own cycles, at 57,600 baud on the CoCo 2 and 115,200 on the CoCo 3
  (JP1's two settings). A byte is whatever the CPU's bit timing makes it, so
  **FujiDOS's serial ROM runs unchanged** (`fujidos-bitbanger-coco2` or
  `-coco3`, from the fujidos-coco project; 16 KB, so it goes in CARTS, and a
  cold start, F5 held, lets Disk BASIC find it).
- **The other end.** The bytes go over TCP to **FujiNet-PC**, FujiNet's own
  firmware built for a PC, whose CoCo build waits for DriveWire on port 65504
  (the Becker port XRoar and VCC use). FujiNet-PC is then the DevKitC:
  CONFIG, TNFS hosts, its storage (its `SD` folder), the clock, network files
  and its web page (`http://localhost:8000`). A DriveWire 4 server or
  pyDriveWire on the same port serves plain DriveWire disks instead.
- **No printer** while it is on, as in the FujiNet edition: PA1 is the
  line.
- **Turning it on.** SETTINGS > **FUJINET** (Enter toggles it; the row says
  `CONNECTED`, `NO SERVER` -- tried again every two seconds -- or `OFF`,
  and the line under it where it connects), or `--fujinet`,
  `--fujinet=HOST:PORT` (`localhost:65504` unless given), `--no-fujinet`.
  The choice and the host are remembered. `--fujinet-baud=N` overrides the
  speed.
- **Waiting.** While FujiNet has a reply to send, the CoCo's time is held to
  the PC's clock, so a slow server (a TNFS mount) looks the same to FujiDOS
  in the window as on the board, and in `--script` too.
- **Timing in.** A byte from FujiNet reaches PB0 when it arrives, and the
  next follows straight after it, whether or not the CoCo is watching. A
  CoCo that is busy misses it, as on the board, where the bit-banger has no
  buffer. FujiNet's reply starts at least 500 µs after the CoCo's last stop
  bit, about the ESP32's turnaround (`COCONANO_FUJI_LATENCY_US` changes it).
  While a reply is due, the CoCo's time is held to the PC's on every scan
  line.
- **The board's line timing.** The CoCo 2 core keeps two of the board's
  quirks. At normal speed the SAM locks E to the scan line, so the first
  cycle after leaving double speed can wait for most of a line. And each
  field ends with half a line, because HSYNC comes at every other HDMI line
  and a field has 525 of them. A speed test that times one line can be
  fooled by that half line, as FujiDOS's first CoCo 2 patch was.
- `COCONANO_FUJI_TRACE=1` prints each byte, each way, on stderr.

The CoCo Nano program's **Emulator** tab does all of it: **Build
FujiNet-PC**, **Get FujiDOS** (into CARTS), **FujiNet on**, and FujiNet-PC
started with the emulator and stopped after it (`coco emu --fujinet` from a
terminal). By hand, FujiNet-PC is built once from FujiNet's source by
`build_fujinet.sh` (git, a C++20 compiler and python3; CMake and Ninja come
in a venv, and MbedTLS, zlib and expat are built under `build/fujinet/deps`
if their development packages are missing, so no root is needed):

```bash
./build_fujinet.sh                 # into build/fujinet/fujinet-firmware/build/dist
cd build/fujinet/fujinet-firmware/build/dist && ./run-fujinet   # leave it running
build/coconano-emu CARD --fujinet  # (from coco2/emu)
```

For a TNFS server on the same PC, put `127.0.0.1` in a CONFIG host slot:
many `tnfsd` builds listen only on IPv4. The Operator's Manual's FujiNet
part covers CONFIG and mounting disks.

**Gamepads** drive the joysticks: the first is the right joystick (its second
stick, if it has one, the left), the second the left. Any button is fire.

**Settings** are the Nano's eight and are saved to `COCO2.CFG`. On a PC,
DISPLAY picks the picture's width (HDMI TV 720, PC MONITOR 640), ASPECT RATIO
the window's shape, and HDMI AUDIO OFF mutes the sound.

What it remembers between runs -- the card, the last tape -- is
in `~/.config/coconano-emu/state`. The Nano keeps the last two in `COCO2.CFG`
by cluster number; the emulator leaves those bytes as they are.

## The Becker port (FujiNet Fast)

`--nanolink` (or `--nanolink=HOST:PORT`, `localhost:65504` unless given)
gives the machine the FujiNet Fast edition's Becker port, `$FF41`-`$FF42`
(`src/nanolink.c`; the option keeps the name of the NanoLink work it came
from, archived in [`archive/nanolink`](../../archive/nanolink)), straight
onto TCP to FujiNet-PC, or any DriveWire server on that port. As on the
board, a byte from the server is the CoCo's only after its 10 us on the
1,000,000-baud line, into a 256-byte FIFO; a byte with no room is lost and
counted (`COCONANO_NANOLINK_TRACE=1` prints every byte). While a reply is
awaited the CoCo's time is held to the wall clock. `FUJIDOSB2.CCC`
(FujiDOS's Becker build for the CoCo 2, `apps/fujidos`) in CARTS,
cold-started, then reads FujiNet-PC's disks. The CoCo 3 has the same port:
HDB-DOS's or FujiDOS's Becker ROM with Tandy's BASIC, or SUPER COCO NANO
BASIC alone (`DOS 4`). It is not remembered and has no menu row.

## How close it is

It runs the Nano's machine, from `../tools/cocomini/cocomini.c` and the Nano's RTL:

- the SAM's map types, P1 (only with the 64K memory size set, as the Nano
  gates it) and both rate bits, and the boot turbo;
- the VDG drawn into the Nano's 720-wide raster, each line in its own mode,
  with the MC6847T1's lower case, artifact colour from a five-pixel window,
  and the graphics modes' blend;
- the WD1793 on four drives, 35 or 40 tracks, JVC headers, each sector written
  back to its file at once, and `DSKINI` keeping the sectors as the Nano does;
- tapes that stay where they stopped, leader until the CoCo is listening,
  `CSAVE` onto `CSAVE`, `BLANKn` and `TAPEnn`, a `BLANKn` renamed `TAPEnn`
  once recorded on, and the `*`, `<<<` and `>>>` marks;
- the virtual printer, decoded as `printer_rx.v` decodes it;
- FujiNet on the bit-banger, as the FujiNet edition has it, bit-timed in the
  CoCo's cycles (above);
- the 8 MB extended memory at `$FF50-$FF53`;
- the keyboard as the Pico bridge makes it, from `tools/pico/coco_kbd.c`'s own
  tables, with its strokes timed in the CoCo's own time.

It is an emulator, not the gates: the CPU is XRoar's rather than
`cpu6809e.v`, sound is a simpler model of the analogue bus, a mid-line
colour-set split (Dragonfire's) is drawn a line at a time, and the CPU runs
at the Nano's 0.8969 MHz.

## Files

| | |
|---|---|
| `src/machine.c` | the CoCo 2: CPU glue, SAM, PIAs, VDG, sound, WD1793, tape, printer, extended memory |
| `src/card.c` | the card folder: catalogue, ROM rules, COCO2.CFG, new disks, renames, the emulator's state |
| `src/menu.c` | the F12 menu, as `menu_overlay.v` draws it |
| `src/keys.c` | the keyboard, as the Pico bridge makes it |
| `src/fujinet.c` | FujiNet: the bit-banger as a serial line, DriveWire to FujiNet-PC over TCP |
| `src/main.c` | the window, sound, keys, gamepads, and the test script |
| `build.sh`, `install.sh` | build; menu entry |
| `build_fujinet.sh` | FujiNet-PC for the CoCo, from FujiNet's source |
| `make_icon.py` | `icon.png`, in the VDG's own letters |
| `test_emu.py`, `test_fujinet.py` | the tests |

## Tests

```bash
python3 test_emu.py
```

runs the emulator headless (`--script`) against cards it lays out from your
own ROMs (`$COCO_ROMS`, or `../../coco2nano/roms`): BASIC from three ROM files,
typing, NEW BLANK DISK and a program saved and read back in a new session,
`CSAVE` onto a blank tape and `CLOAD` back after F6, the printer, no rename from the menu,
the T1 setting in `COCO2.CFG`, the pitch of `SOUND`, a card with no BASIC,
and a ROM set in `CUSTOM/` being ignored.

```bash
FUJIDOS_ROMS=DIR python3 test_fujinet.py
```

runs FujiDOS's serial ROM over the emulated bit-banger: against a small
DriveWire server in the script (DIR, RUN, and SAVE written back, on the
CoCo 2, and on the CoCo 3 if `$COCO3_ROM` names Tandy's ROM), then against
FujiNet-PC, if `$FUJINET_PC` names its `dist` folder (or it is built under
`build/fujinet/`): CONFIG boots, mounts a disk from FujiNet-PC's SD folder,
and from the TNFS server `$TNFS_HOST` if that is set, and DIR reads it.

```bash
COCO_ROMS=DIR TNFS_HOST=127.0.0.1 python3 test_fujifast.py
```

runs FujiNet Fast against the bit-banger, the same FujiNet-PC both times:
FujiDOS's Becker build for the CoCo 2 over `--nanolink`, its serial build
over `--fujinet`. Each boots CONFIG, with drive slot 0 a disk on the TNFS
server (`$TNFS_DISK`, `/Games/C/chomp.dsk` unless given, mounted read
only); then DIR, RUN"CHOMP" and `DSKI$` of all 630 sectors at normal and
double speed, each timed, and the two paths side by side. The Becker port's
test against pyDriveWire went to [`archive/nanolink/emu`](../../archive/nanolink/emu)
with the NanoLink bridge.

A script is lines of `FIELD COMMAND ...`: `key NAME`, `keydown NAME`,
`keyup NAME`, `text "..."` (`\r` for ENTER), `shot FILE.ppm`, `screen`,
`dump ADDR LEN` (hex), `wav FILE` (raw 16-bit 48 kHz from then on),
`coldreset` (F5 held) and `quit`. Key names are SDL's (`F12`, `Down`, `Return`, `Escape`).
