# CoCo 2 on a Tang Nano 20K

A Tandy Color Computer 2 rebuilt in Verilog for the Sipeed Tang Nano 20K
(Gowin GW2AR-18C), with HDMI video and a USB keyboard.

**You supply the ROMs.** Nothing here contains Color BASIC, Extended Color
BASIC or Disk BASIC — those are Microsoft's and Tandy's, not this project's —
and from build 260920.02a the bitstream does not carry them either. The BASIC
window is built empty. **The least the card needs is Color BASIC, 8 KB**, in
`/ROMS`; with Extended Color BASIC beside it you get the full machine, and
with a disk ROM (`DECB11.ROM` or `DISK11.ROM`) beside those you get one with
drives — **none of which has to be chosen**, the machine just reads `/ROMS`
and becomes what the card can make. With no BASIC at all, the CPU is held in
reset and the menu says so. See [The BASIC ROM comes off the
card](#the-basic-rom-comes-off-the-card).

Everything below that is marked working **builds, closes timing, and loads
onto the board** (`Status Code 0x6020` — Done Final set, no CRC or ID errors).
What is not built yet is called out honestly in [Status](#status).

The assembled machine is the **CoCo2 Nano**.

**Building one?** Two documents, same material at different lengths:

- **[`docs/CoCo2_Nano_Manual.pdf`](docs/CoCo2_Nano_Manual.pdf)** — 59 pages,
  printable and illustrated: parts list, the board in pictures, fabrication,
  assembly with a picture per step, programming both modules, the card, a
  **breadboard build in three stages** — FPGA, Pico and reset first, then the
  joysticks, then audio — **and how to operate the finished machine**. This is
  the one to hand to somebody building or using one. Rebuild it with
  `tools/make_manual.sh` after editing `docs/coco2_nano_manual.html`; the
  breadboard pictures and step lists both come out of one table in
  `tools/gen_breadboard.py`, and the assembly pictures are traced from the
  board by `tools/gen_assembly.py`.
- **[`docs/build_guide.md`](docs/build_guide.md)** — the same build in the
  source tree's own idiom, cross-linked into the files below.

The rest of this file is how it works and why.

---

## Status

### Working in the build

| Block | Notes |
|---|---|
| MC6809E CPU | Greg Miller's cycle-accurate core, BSD licensed |
| MC6883 SAM | address decode, display offset, map types 0 and 1, E/Q generation |
| MC6821 PIA x2 | full register model including the port A / port B readback asymmetry |
| MC6847 VDG | alphanumeric, semigraphics 4, and all eight graphics modes |
| 64 KB RAM | 32 explicitly instantiated BSRAM blocks |
| BASIC ROM | **not in the bitstream**: loaded off the card from `/ROMS`. 8 KB of Color BASIC at `$A000` is the minimum; 16 KB puts Extended BASIC at `$8000` as well. Your own `bas13.rom` (+ `extbas11.rom`) become `COCOBAS.ROM` |
| HDMI video | 720x480p59.94 or 720x576p50, switchable at runtime |
| Joysticks | comparator + DAC model, driven by a USB gamepad through the Pi or Pico bridge with no extra hardware, or by real 6-pin DIN sticks through an MCP3008 SPI ADC — 26-3008 and either Deluxe Joystick alike. The ADC wins when fitted; otherwise the pad does. Trim real sticks to centre with `PRINT JOYSTK(0);JOYSTK(1)` — see [docs/joysticks.md](docs/joysticks.md) |
| On-screen menu | folders for carts, disks, tapes, ROMs and settings; drawn straight into the HDMI pixel stream |
| SD storage | SPI init, FAT32, subdirectory scan, image streaming, in-place settings write, and **file creation** — blank disks and `COCO2.CFG` are made on the card |
| Disk drive | WD1793 subset + `.DSK` sector server on **drives 0-3**; formatting (`DSKINI`) accepted |
| Settings | artifact, aspect, VDG chip, PAL/NTSC, keyboard layout, speed poke and HDMI/DVI — saved to the card |
| Keyboard | real CoCo matrix wired direct, and/or a USB keyboard via a Pico or Pi bridge |
| HDMI audio | 48 kHz over data islands: ACR, AVI/Audio InfoFrames, GCP |
| Analogue audio | 1-bit sigma-delta on pin 86 |
| Disk drive | verified on hardware: `DIR` and `RUN` read a mounted `.DSK` |
| Printer | virtual: `LLIST` and `PRINT #-2` are decoded off the serial bit and each print job filed on the card as `/PRINTS/PRINTnn.TXT` -- see [The printer](#the-printer) |

Resource use (20261002.02b, with the printer): **96% logic, 36% registers,
99% CLS (10210/10368), 46/46 BSRAM**. Timing closes with **0 setup and 0 hold
violations** — `pclk` reaches 34.9 MHz against a 27 MHz requirement. The
printer cost 162 cells; it was 10048 before it.

**158 CLS left.** It routes, and the same sources will route again, but there
is no room for a feature of any size without taking something out first. The
peak was 99% (10182 cells, 260920.07a); what came back since is the 32-bit
register that used to hold the boot ROM candidate until the file said what it
was — `nb_clust` in `sd_store.v`, about 160 cells — retired on 2026-09-21 when
the boot ROM itself went. `mc_q` already held that cluster at `H_COLD2`, so
the stash was never load-bearing.

Being this full costs more than features: it is also why the bitstream will
not compress, and so why the boot takes the three seconds it does.

The tape player's 256-byte window buffer had been built as 2048 flip-flops and
a 256-way mux rather than as RAM, because the WAV header check read three of
its bytes directly and every extra read port stops RAM inference. Reading them
through the one read port instead gave back about 920 CLS and 2000 registers
(260916.06a).

Block RAM is completely full and CLS is the next thing to run out, so anything
added from here has to free something first; the obvious candidates are the
512-entry disk sector table and the 256-byte sector buffer in `sd_store.v`.
Menu subfolders were built twice (2026-09-15 and 2026-09-16) and taken back out
both times at the user's request; the third version, from 260919.01a, is in
(see [Folders on the card](#folders-on-the-card)). Renaming files from the menu
is in, from 260916.08a.

### Not built yet

| Missing | What it needs |
|---|---|
| **Naming a CSAVE after the program** | Not planned. `CSAVE` records into a pre-made scratch tape -- `CSAVE.CAS`, or any of `BLANK0.CAS`-`BLANK9.CAS` that the [SD card tool](coco2_sdcard/README.md) puts on a card -- and that is where it stays; rename it on a PC. The program's own name is inside the `.CAS` anyway -- a cassette file begins with a filename block -- so nothing is lost but the DOS filename. |
| **Erasing on format** | `DSKINI` runs and re-initialises a disk's directory, but the track image is discarded rather than written, so sectors keep their old contents. A blank file becomes a usable blank disk; a used one is not wiped. |
| **Diagnostic pages** | Removed from the source on 2026-09-29, with the counters that fed them (disk, tape, audio and HDMI FIFO pages, and the debug ports on `fdc1793`, `tape_player`, `tape_record`, `coco_audio`, `hdmi_tx` and `sd_store`). They had been compiled out with `DIAGS=0` since the design reached 98% CLS; the last source with them is `coco2-backup/rtl_20260929_pre_cartslice/`. The Nano's LEDs stay. The menu's status row of card readings (`SD: ER: CE: N: DOS: DK:`) followed on 2026-10-01, with the CRC failure counter behind `CE:`. |

### Cleaned up for beta

Things a tester could reach that did not work, removed or finished:

| was | now |
|---|---|
| `SETTINGS → JOYSTICK TEST` — switched on, drew nothing (its page was behind `DIAGS=0`), and blanked the status row's image name while it was on | row and page removed; `PRINT JOYSTK(0);JOYSTK(1)` does what a user needed it for |
| `SETTINGS → HDMI OUTPUT MODE` — showed the mode, but Enter on it did nothing; only S2 held for 1.5 s could change it | Enter toggles it and reports the mode it landed on, S2 still walks all four combinations |
| `ASPECT RATIO` — showed `4:3` or `16:9` in DVI, where neither is sent to the display at all | reads `4:3 NOT IN DVI` / `16:9 NOT IN DVI` |
| "SETTINGS SAVED" said `NO COCO2.CFG ON CARD - NOT SAVED` when the file was missing, which stopped being true once the FPGA could create it | `MAKING COCO2.CFG ON THE CARD` |
| `TAPE SUPPORT IS NOT BUILT YET` — unreachable, and untrue since tape was built | branch removed |
| status error 9, `no COCO2.CFG on the card` | unreachable for the same reason; retired |
| `dbg_raw` / `dbg_bad` in `joystick_adc` — a 24-bit window counter and a 12-bit bad-frame rate feeding a page that is compiled out | removed, with the sixteen diagnostic ports they fed |
| `coco_keyboard.v`, `usb_hid_host*` (USB decoded on the FPGA, superseded by the Pico bridge), `dvi_tx.v`, `tmds_encoder.v` | out of the tree entirely on 2026-09-20; they are in [`../coco2-backup/src/superseded/`](../coco2-backup/) with their README |
| `SETTINGS → BOOT ROM` — a remembered ROM choice, which stopped being meaningful once `/ROMS` alone decides what the machine is, and which could strand a card on a stale choice from an older build | row gone, and bytes 10-13 of `COCO2.CFG` are written as zero; **LOAD CUSTOM ROM** took its place in the menu |
| `nb_clust` in `sd_store.v` — 32 bits holding the boot ROM candidate | retired with it, giving back about 160 CLS |
| `tools/bootrom_check.py` | in [`../coco2-backup/tools/`](../coco2-backup/); it found the stale-choice fault first, which is what retired the field |
| `src/cpu/mc6809.v`, `mc6809e.v` — upstream wrappers, never in `build.tcl` | out of the tree on 2026-09-21 |
| 18 superseded bitstreams and the Pico's CMake build tree | out on 2026-09-22; the project is 58 MB, the five newest bitstreams stay, and `tools/pico/build/coco_kbd.uf2` stays at that path because both READMEs name it |

`make` does not glob `src/**/*.v` for its dependencies — it reads the file list
out of `build.tcl`, so nothing that is not compiled can trigger a rebuild.

`tools/check_states.py` grew with this: it checks that every fixed-width string
literal matches its register, and a field built as a **concatenation** of
narrower choices used to fail that check. It now sums the parts, and rejects a
concatenated field whose alternatives disagree in width. That check is what
caught the first attempt at the DVI notice.

### Verified against the service manual

The keyboard matrix and the joystick interface were checked page by page
against *Color Computer 2 NTSC Service Manual (26-3134 & 26-3136)*, which sits
in the parent directory:

- **§4.8, p.36** — the 7x8 matrix is reproduced exactly, including the four
  columns on row PA6 that a CoCo 2 leaves unconnected (they are the CoCo 3's
  ALT, CTRL, F1 and F2).
- **§4.9, p.37** — the DAC/mux/comparator behaviour and the `{SelB, SelA}` axis
  encoding.
- **§4.15, p.46** — the joystick pots are 100K, wired as dividers. The
  connector is a **6-pin DIN 45322**; this document said 5-pin until
  2026-09-09 and was wrong. Figure 4-16 draws a one-button stick, so only
  five conductors appear, but measuring the contact angles gives four gaps
  averaging 60.1° and one of 119.5° — six positions with one vacant, which
  is the 45322 arc and not DIN 41524's five at 45°.

  Confirmed since against a better source: the **Joystick Controller Jack
  Pinouts** figure on the specifications page of Tandy's own Deluxe Joystick
  manuals. The two-button one is drawn to scale, and measuring it gives 62.9°
  between contacts and a 108.2° vacant gap, against 60°/120° for DIN 45322 and
  45°/180° for DIN 41524 — a best-fit RMS angle error of 4.55° versus 23.7°. Its sixth
  contact sits dead on the centre of the circle. That page also gives the pin
  functions in Tandy's own words, including pin 5 as *"Vcc, current-limited
  +5VDC"* and pin 6 as Fire button 2. The board followed both literally at
  first and has since departed from each, deliberately: the 100 Ω in series
  with pin 5 came out at the owner's request, and pin 6 — which that manual
  says does nothing on a CoCo 1 or 2 — is now **paralleled with fire 1**
  rather than left unconnected, because a Deluxe Joystick whose button sits on
  pin 6 was otherwise a stick with no button at all. Both changes are argued
  in [`hardware/joystick_board/NETLIST.md`](hardware/joystick_board/NETLIST.md).

  Every Tandy stick — 26-3008, 26-3012, 26-3012A, 26-3012B — is the same
  five-wire arrangement of two 100K pots and a switch, so there is one circuit
  to support. The Deluxe's free-float switches and centre-trim levers are
  mechanical only, and [docs/joysticks.md](docs/joysticks.md) covers what they
  mean for bring-up.

---

## Building

```bash
make
```

That regenerates the ROM images if needed and runs Gowin synthesis and
place-and-route headlessly. The bitstream lands at `impl/pnr/coco2.fs`.

**Version number.** Every build is stamped `yyyymmdd.NNb` -- the date, then
that day's build count from `01`, then `b` for **beta**, which the project
entered on 2026-09-22 -- and the menu shows it at the right-hand end of its
title bar, so a glance says which bitstream is on the board. Builds before
that read `yymmdd.NNa`, with a two-digit year and an `a`; the suffix is where
the release stage lives, so it is the thing to change next, not the date.
`menu_overlay`'s `VERSION_TEXT` is sized for the twelve characters and the
field is right-aligned at column 57, so a longer stamp moves its left edge --
`tools/check_states.py` checks that width.
`tools/version.py` picks the number before synthesis (into `VERSION` and
`src/video/version.vh`) and records it in `build/version_built` once a bitstream
has come out; a build that fails to route keeps its number for the retry, so
each number is one bitstream. A new day starts again at `01`.

The Gowin Tcl shell resolves every path relative to its working directory, so
the build must run from the project root. Do **not** use the `gowin-sh`
launcher in `~/.local/bin` for this — it `cd`s into the Gowin install
directory first, which breaks every relative path in `build.tcl`.

## Programming

```bash
make sram     # volatile, gone at power off -- use this while iterating
make flash    # writes the external SPI flash; survives power cycling
make firmware # remake the firmware zip for the build that is there
```

Every build also writes **`release/coco2nano-firmware-<version>.zip`**
(`tools/make_firmware.py`): the bitstream, a `manifest.json` with its version
and SHA-256, `flash.sh`, the `ftdi_sio` fixes and a README. It is the portable
form of a build. Flash it from the SD card program (**Flash FPGA…**, or
`--cli --flash ZIP`), or unzip it on any Linux PC and run
`bash flash.sh flash`. `tools/flash.sh` uses Gowin's `programmer_cli` if it
finds one (`$GOWIN`, the `PATH`, `~/Gowin*`, `/opt`) and otherwise
`openFPGALoader` (`sudo apt install openfpgaloader`); `PROGRAMMER=gowin` or
`PROGRAMMER=openfpgaloader` picks one. The zip has no ROM image in it, because
there is none in the bitstream. `release/` is build output and is not in git;
released builds are attached to
[GitHub releases](https://github.com/tazrog/coco2nano/releases) instead.

Once flashed, the board runs standalone: unplug it from the PC and it comes up
on its own at power-on.

**If this fails with `Cable failed to open via the channel`**, there are two
independent causes and fixing only one is not enough:

1. `ftdi_sio` has claimed interface 0 of the FT2232 — the JTAG side.
2. The raw USB node under `/dev/bus/usb` is mode `0664 root:root`, so an
   ordinary user can read but not write it, and libusb needs write access.

Release both:

```bash
sudo ./tools/unbind-ftdi.sh
```

That lasts until the board is unplugged. For a permanent fix, install the
corrected udev rule:

```bash
sudo install -m 644 tools/99-gowin-fpga.rules /etc/udev/rules.d/
sudo rm -f /etc/udev/rules.d/70-gowin-fpga.rules
sudo udevadm control --reload-rules && sudo udevadm trigger
```

then **unplug and replug the board**.

> The rule originally shipped as `70-gowin-fpga.rules` **never worked**. It used
> `DEVTYPE` as a match key, which udev 255 rejects — and a single invalid key
> disables *every rule in the file*, silently. The property form
> `ENV{DEVTYPE}` is required. The replacement also uses a `99-` prefix so it
> sorts after `70-uaccess.rules`, which otherwise reimposes mode 0664. Verify
> any edit with `udevadm verify <file>`.

Either way, confirm interface `1.0` has no driver while `1.1` keeps
`ftdi_sio`:

```bash
for i in /sys/bus/usb/devices/3-1:1.*; do echo "$(basename $i): $(basename $(readlink $i/driver 2>/dev/null))"; done
```

## Keyboard

One option: **a modern USB keyboard**. (A real CoCo keyboard on fifteen FPGA
pins, scanned straight by the PIA, was supported until 20260928.01b and taken
out at the owner's request -- the pins, the `kb_row`/`kb_col` ports, the
SETTINGS row and settings bit 8, which is now retired and masked to zero like
bits 9-12. The layout choice, COCO NATURAL or PC MODERN, stays.)

The USB keyboard goes through [tools/pico/](tools/pico/), a **Raspberry Pi
Pico** running the bridge: three wires, no SD card, no Linux, running within a
second of power. It relays a USB gamepad down the same wire. The FPGA holds the
matrix and answers the PIA instantly, so the bridge only has to refresh every
10 ms and has no real-time deadline at all.

A Raspberry Pi Zero bridge was the original one and `tools/pizero/` held its
card image and Python script. It was **removed on 2026-09-20** at the user's
request, having been superseded by the Pico. Nothing in the FPGA changed with
it: `kbd_bridge.v` reads a wire protocol, not a board, and would still accept
frames from a Pi.

## The SD card

The easy way is the desktop program in [`coco2_sdcard`](coco2_sdcard/README.md):
it copies the cartridge, disk, tape and ROM folders in the names and layout below,
sorts the ROMs into `/ROMS` (the machine) and `/CUSTOM` (everything else) by
reading them, keeps the subfolders they are in as folders the menu opens,
warns when a card is past the 128-entry catalogue, adds blank tapes
`BLANK0`-`BLANK9` for `CSAVE` in `/TAPES/BLANK`, makes `/PRINTS` for the
printer and saves what the CoCo printed as text and PDF, and can write
`COCO2.CFG`. It will also **program a firmware zip onto the board**
(`Flash FPGA…`, or `--cli --flash [ZIP]`) by running the `flash.sh` inside
it, so the card and the board can be set up from one window.

Or format a microSD card as **FAT32**, then:

```bash
./tools/mkcartsd.sh /path/to/mounted/card
```

That builds the layout the FPGA scans:

```
/CARTS/*.CCC          cartridge images
/DISKS/*.DSK          RS-DOS floppy images
/TAPES/*.CAS *.WAV    tapes; CSAVE records into CSAVE.CAS and BLANK0-9.CAS
/ROMS/*.ROM  *.CCC    the machine: Color BASIC, the Extended half, the disk ROM
/CUSTOM/*.ROM *.CCC   every other ROM: HDB-DOS, EDTASM, ... (LOAD CUSTOM ROM)
/PRINTS/              the printer files each print job here as PRINTnn.TXT
/COCO2.CFG            512 bytes of settings
```

Cartridges left loose in the root still work — they are catalogued alongside
`/CARTS` — so an existing card does not have to be rebuilt.

The FPGA reads FAT32 *short* names, so `dungeonsofdaggorath.ccc` would appear
as `DUNGEO~1`. The script truncates to eight uppercase characters up front so
the menu stays readable, de-duplicates collisions, and skips anything over the
16 KB cartridge window.

A file in `/ROMS` that is 16 KB or bigger fills the whole BASIC window at
`$8000`. An 8 KB one is read to find out what it is: Color BASIC goes to
`$A000`, Extended BASIC to `$8000`, and anything else stays in the cartridge
window, which is what an 8 KB DECB actually wants. **`/ROMS` is where the
machine's operating system comes from, not an extra**: the bitstream has no
BASIC of its own, and with nothing there that can start, the CPU stays in
reset. See [The BASIC ROM comes off the
card](#the-basic-rom-comes-off-the-card).

**Nothing has to be chosen.** The machine reads `/ROMS` and becomes whatever
the card can make: Color BASIC, plus Extended BASIC if the card has it, plus
the disk ROM on top if the card has one of those — an 8 KB file whose name
begins **`D`**, which is what `DECB11.ROM` and `DISK11.ROM` are. So a card
carrying `bas13.rom`, `extbas11.rom` and `disk11.rom` comes up as a CoCo with
drives, first time, with no `COCO2.CFG` on it at all.

**Nothing is remembered, either.** From 260921.03a there is no boot ROM:
`COCO2.CFG` holds the settings and the last tape, and bytes 10-13, which used
to hold a chosen ROM's first cluster, are written as zero and never read. The
machine is rebuilt from `/ROMS` at every power-up, so it comes up the same way
every time and there is no saved choice that can go stale, point at a moved
file, or quietly keep the disk ROM out.

**LOAD CUSTOM ROM** lists **`/CUSTOM`**, a folder of its own: an HDB-DOS, a
second BASIC, anything the rules above do not cover. It loads for **this
session**, and the next power cycle goes back to what the card describes.
Keeping it out of `/ROMS` is what stops it being taken for part of the
machine — nothing in `/CUSTOM` is ever a candidate for the BASIC, the Extended
half or the disk ROM, however it is named. (If the card gives the machine no
BASIC at all, this list shows **every** ROM on the card, `/ROMS` included, so
there is still a way back.) The **ROM**
entry at the top of the menu does the same thing on purpose — it drops the
cartridge and puts the card's own machine back, cold, as a power cycle would.
(Until 260916.03a that entry was called BASIC.)

## The menu

**F12** or **S2** opens it. Arrows or **S1** move, **Enter** or **S2**
activates, **Escape** goes back one level and closes the menu at the top.
**F12** inside the menu goes straight back to the home page (the list below), and closes any
folder that was open, so CARTS, DISKS and TAPES start at their tops again.

**File lists are drawn as a tree** (20261001). In CARTS, DISKS, TAPES and
CUSTOM ROM a dotted line separates the files from the rows above them (in DISKS,
DRIVE / EJECT DISK / NEW BLANK DISK), each file hangs from a branch and the last
one closes it, and inside a subfolder the names indent two columns a level with
a guide line per folder above. The lines are pixels drawn by `menu_overlay`
(`tr_*`), not characters: the MC6847 font has no box-drawing glyphs. The dotted
line sits on the first file row's top scanline, so it costs no list row.
`tools/menu_render.py` scene 4 shows a list two folders deep.

**Renaming a file.** On a file in CARTS, DISKS, TAPES or CUSTOM ROM, press
**Right** -- or just start typing the new name. The message row turns into
`RENAME GALAGA   TO MYGAME..` with a cursor, and the help line says what the
keys do: letters and digits type (eight at most), **Backspace** or **Left**
deletes, **Enter** saves, **Escape** cancels. Only the eight-character name
changes; the extension, the file's data and everything pointing at it stay the
same, so a mounted disk and the tape on the deck both carry on. The result shows for three seconds: `RENAMED`, or `RENAME FAILED: NAME
USED` if another file in the same folder already has that name (nothing is
written then). A renamed BLANKn or CSAVE tape becomes an ordinary tape, not a
spare to record over.

The rename waits for half a second of quiet from the disk drive first, because
the CoCo keeps running under the menu and a rename borrows the drive's sector
buffer. Folders are never renamed. A file that also has a long (PC) name keeps
its old long name on the card, which a PC then ignores because it no longer
matches; the SD card tool only ever writes 8.3 names.

`tools/rename_sim.py` runs the rename against a real FAT32 image: the right
entry, only the name bytes, duplicate refusal, the root's loose cartridges, and
fsck.vfat clean afterwards.

**Why a rename sometimes needed a power cycle to show (fixed in 260916.09a).**
The card waits were counted in SPI polling bytes, and at 6.75 MHz the 16-bit
counters gave up after about 85 ms. The SD specification allows a card 250 ms
(500 ms for SDXC) to finish programming a block. A card that took longer was
reported as a failed write even though the block was written, so the menu kept
the old name while the card had the new one. The same limit could have turned
a slow DECB write into ?IO ERROR. Both waits are now about 1.4 s, and the write
also tolerates a few idle bytes before the card's data response.


```
ROM               drop the cartridge, back to the ROM the card boots on
CARTS      >      /CARTS                    F1   or left Ctrl
DISKS      >      /DISKS                    F2   or the Super key
TAPES      >      /TAPES                    F3   or left Alt
LOAD CUSTOM ROM > /CUSTOM  (for this session only)
SETTINGS   >                                F4   or Tab (COCO NATURAL)
RESET             reset, keeping whatever is loaded
HARD RESET        reboot: nothing loaded, every drive empty
EXIT
```

The DISKS folder has three rows of its own before the file list:

```
< BACK
DRIVE             0   GAMES          which drive the two rows below act on,
                                     and the disk in it (or (EMPTY))
EJECT DISK        IN 0123 *...       empties that drive
NEW BLANK DISK    NEW03 (ENTER)      makes that NEWnn.DSK in the folder shown
```

Escape used to mean "return to BASIC"; with folders it has to mean "back", so
returning to the ROM is the entry at the top of the list. Inside a folder of
CARTS, DISKS or TAPES, `< BACK` reads `< UP`.

Loading a cartridge resets the CoCo as the image lands, so one with the `DK`
signature at `$C000` autostarts exactly as it would on real hardware.

### Folders on the card

A folder inside `/CARTS`, `/DISKS` or `/TAPES` shows in that list with a `>`
at the end of its row, like the categories on the home page. **Enter** opens
it. Inside, the title bar names it -- `COCO 2  >  CARTS > ARCADE` -- and the top
row reads `< UP`; **Enter** on that, or **Escape**, goes back up one level.
Folders go two deep: `CARTS > ARCADE > SHOOTERS`. A folder inside a
second-level folder is not listed, because it could not be opened. `/ROMS`
has no folders in the menu, so the power-up scan always finds its ROMs where
it looks for them. The folders themselves are made on a PC; the menu opens
them but does not create them.

Everything works from inside a folder the same as at the top:

- **Loading** a cartridge or ROM, **mounting** a disk and **putting a tape on
  the deck** use the file in the folder shown.
- **The DRIVE row names the disk** in the drive it points at, even when that
  disk was mounted from a different folder and is not in the list on screen.
  A rename of a mounted disk updates it too.
- **Disks keep working when you move.** Each drive holds its disk by where it is
  on the card, not by its row in the list, so a disk mounted from one folder
  keeps reading and writing that same disk after you open another folder. The
  `*` stars after a disk's name, and the tape's star, appear whenever that
  file is in the list on screen, and not when it is somewhere else.
- **NEW BLANK DISK** makes its `NEWnn.DSK` in the folder you are in, numbered
  after the NEWnn disks already in that folder.
- **Renaming** renames the file in the folder you are in. Folders themselves
  cannot be renamed from the menu.
- **CSAVE** into a `BLANKn.CAS` in a folder records into that file, and it is
  then renamed `TAPEnn.CAS` in that same folder, numbered after the TAPEnn
  tapes there. If you have moved to a different tape folder before the save
  finishes, the recording is kept but the file stays `BLANKn`.
- The tape remembered for the next power-up is only put back on the deck if it
  is loose in `/TAPES`: the power-up scan does not look inside folders.

Each folder takes one of the 128 entries in its list, and the files inside it
do not; every folder has its own 128. The root's loose cartridges are listed
with `/CARTS` at the top, but not inside a folder of it.

`tools/subfolder_sim.py` checks all of this on the real `sd_store.v` against a
real FAT32 card image (`sim/rtl/tb_sdfold.v` and an SD card model,
`sim/rtl/sd_card_model.v`): opening two levels, up and home, a load from the
second level, a disk in each of two drives mounted from different folders,
read and written across folder changes, NEW BLANK DISK and a rename inside a
folder, and a CSAVE into a blank tape in a folder with its TAPEnn rename. It
then checks the card from outside, with fsck.vfat.

The other direction -- a card written by the SD card tool, read by this code
-- is `coco2_sdcard/tests/test_rtl.py` with `sim/rtl/tb_sdtool.v`: the tool
lays out a card with folders and blank disks, `sd_store.v` builds its menu
from it, home page and every folder it can open, and the two must agree entry
for entry.

### Where the cartridge lives

In the **ninth bit of the 32 main-RAM blocks** (`coco_ram64k`, since
20260929.02b; they are `DPX9B` primitives now, because `DPB` takes widths up
to 16 only and turns a 9 into 16 with nothing but a synthesis warning, EX0205
-- which is exactly what 20260929.01b did, and why it was never flashed).
Each Gowin block is 2048 x 9 whether the ninth bit is used or
not, so 32 x 2048 bits is exactly 8 KB that costs no block RAM -- the only
storage left on a part whose 46 blocks are all spoken for (32 main RAM, 8
BASIC ROM, 2 character set, 4 card).

Cartridge byte `C` is bit-sliced: bit `k` of it is the ninth bit of block
`{C[12:11], k}` at word `C[10:0]`. Every block already sees the same word
address on port A, so a cartridge read is an ordinary port A read and a pick of
eight ninth bits, with no extra access or latency. Two rules keep the stores
apart. A RAM write gives each block back the ninth bit it is outputting, which
is the right one only once the address has been presented for a clock -- the
CPU's is stable for most of an E cycle, and the loader's write is delayed one
clock after its address for that reason (`ldr_we_d` in `coco2_top`). A
cartridge write stores eight blocks at once and loses the RAM bytes at that
word, which is harmless: every cartridge load holds the CoCo in reset and ends
in a cold start.

**Why it moved.** Until 20260928 the image was kept in main RAM itself at
`$C000-$FEFF`, which the CPU cannot see in map type 0. But a 64K disk game can
switch to all-RAM mode, put its own data above `$C000`, then switch the ROM
back in to read the disk -- and it had just written over the disk ROM. Found
2026-09-27 on **Caladuril** (`CALADURI.DSK`, `CAL.BIN`): it draws its title
into `$C000-$D7FF` with `$FFDF` set, then calls `JSR [$C004]` for its next
sector with `$FFDE` set, which on the old build jumped into picture data and
garbled the screen. On a real CoCo, and in `tools/dsk_game_sim.py` (which keeps
the cartridge separate, as this build now does), it reaches its title screen
after 45 sector reads. A scan of every all-RAM program on the owner's disks
(a `STA $FFDF` in the binary, then a run in the machine model counting writes
that change a disk-ROM byte followed by disk-ROM code running) found two more:
**F-16** (`F16.DSK`) and **Mythology** (`MYTHOLOGY.DSK`), which load their
second parts through the disk ROM they have just written over.

`tools/cartstore_sim.py` proves the store on the real `coco2_top`: it loads a
pseudo-random 8 KB (or `--big` 16 KB) image through the loader port, runs a
6809 program that fills `$0400-$FEFF` in all-RAM mode and then reads the
cartridge back through its own bus, and checks every cartridge bit and every
byte of the fill in the block RAM. It runs against Gowin's own `DPX9B`
simulation model (`IDE/simlib/gw2a/prim_sim.v`) when the IDE is installed.

**What is left.** Only 8 KB fits. A **16 KB** image keeps its top half in RAM
at `$E000-$FEFF` as before, so a 64K program writing there changes it; an 8 KB
image -- every disk ROM -- is mirrored there out of the store, as a 2764 on a
real cartridge is by the undecoded A13.

## Disks

The DISKS folder mounts a `.DSK` on **whichever of the four drives the DRIVE
row is pointing at**. It only works with a disk
operating system in the cartridge window, because without one there is nothing
on the CoCo side that could read the image — so load `DISKBAS` from CARTS (or
`DECB11` from LOAD CUSTOM ROM) first. Until one is loaded the menu refuses the
mount and says `LOAD A DISK ROM FIRST`.

Detection is not a guess about the filename: the loader watches the bytes going
into the cartridge window and looks for the string `DISK EXTENDED`, which
Disk Extended Color BASIC 1.1 and both HDB-DOS builds all carry in their banner.

Then, in BASIC:

```
DIR
RUN"PROGRAM"
```

Images are writable. `fdc1793.v` accepts write-sector and hands each sector to
`sd_store` (`secw_req` / `secw_ack`), which writes it back into the `.DSK` on
the card, so `SAVE`, `KILL`, `RENAME` and data files work as on a real drive.
Write protect is never raised. (It used to be, on write commands only, so that
`SAVE` gave a clean `?WP ERROR` — tying bit 6 high outright had made `DIR`
fail too, because on a real 1793 it reads back as 0 on a read.)

### The first disk operation after power-up (fixed 20260930.05b)

From 2026-09-17 the first disk operation after a power-up froze the machine,
sometimes leaving a screen of inverted `@`, and any reset cured it for the rest
of the session. For two weeks the shipped answer was a workaround: on the first
mount after a ROM load the machine typed `DIR` under the menu overlay and
warm-reset itself. It is gone.

**The cause was the 6809 core missing the first NMI after power-up.** RS-DOS's
sector transfer loop

    LDB $FF4B / STB ,X+ / STA $FF40 / BRA

has no exit but the NMI the controller raises on the sector's last byte. A
temporary trace on the menu's message row, frozen when the menu opened, caught
it on the board. The controller raised that NMI as the 256th byte was read.
The CPU fetched no `$FFFC` vector, and the following fetches were the loop
again. `STB ,X+` then walked X from `$06FF` through all of memory to `$FF40`,
where the store dropped `$FF40` bit 7. The loop's next `STA $FF40` raised it
again, which raised a second NMI, and that one *was* taken, into a handler whose
`$0982` and `$0983` had been swept over. That sweep is the freeze, and it was
also behind the "two NMIs for one transfer" (`NM:2`) the older diagnostics
showed.

`mc6809i` caught NMI with `always @(negedge NMISample2 or posedge wNMIClear)`.
That made a register output the clock of the latch, with an asynchronous
preset; the SDC even had to declare `NMISample2` as a clock. On the Tang Nano
the latch built from it dropped the first edge and caught every one after.
iverilog treats such a clock as ideal, which is why no testbench ever
reproduced the fault. The latch is now updated in the core's own falling-E
block, taking the same edge at the same moment, and a reset clears a pending
NMI as on the real part. Disk Extended BASIC and the WD1793 model were innocent
all along.

The fixes made along the way are real and stay: the CART/FIRQ guard on the
`DK` signature, INTRQ cleared before it is set, answers to abandoned reads
dropped (`rout`), a failed sector read answered instead of parked, the
one-sector cache, and the mount no longer warm-resetting. The workaround and
the long history of the hunt are in `coco2-backup/` (`coco2_top_20260930_pre_autodir_removal.v`,
`README_20260930_pre_nmifix.md`).

### What the drive model does and does not do

Disk Extended Color BASIC reads the WD1793 status register in nine places, and
between them tests seven bits: BUSY, DRQ, LOST DATA, CRC, RECORD NOT FOUND,
RECORD TYPE and WRITE PROTECT. All seven are implemented. It never reads
NOT READY, and it never reads the index hole.

Not modelled, because nothing in the `DIR` or `RUN` path looks at it: motor
spin-up, seek and head-settle time (Type I commands complete immediately, and
DECB only polls BUSY), seek verification, and writing. The **index hole** is
generated — 300 RPM, so once every 200 ms — even though DECB ignores it, because
a drive that never shows one looks to other software like a drive that is not
turning.

Sector fetching is on demand: a 161 KB image does not fit in block RAM, so the
cluster chain is walked once at mount time into a table of 512-byte sector
LBAs, and a sector request afterwards costs exactly one SD read. While that
read is in flight, and `$FF40` bit 7 asks for it, the controller asserts
HALT, which is what a real Tandy controller does between bytes. RS-DOS never
needed it -- it polls DRQ before its transfer loop -- and HALT was not driven
for a long time. **NitrOS-9 does need it** (20260929.03b): `boot_1773` and
`rb1773` go straight into `LDA $FF4B / STA ,X+` with halt enabled and no
poll, so without HALT they stored 35 bytes of nothing ahead of the sector,
read a boot-file size of zero and hung at the NitrOS-9 title. HALT is held for
that one wait only; once DRQ is up the whole sector is in the buffer.

**NitrOS-9.** The CoCo SDC build (`NOSSDC.dsk`) cannot boot here -- its
`boot_sdc` drives SDC hardware -- but `tools/nitros9_floppy.py` turns it into
a 35-track single-sided floppy (`NOS9FLP.DSK`) from the modules already on
it: `boot_1773` on track 34, and an OS9Boot with `rb1773` and the `_35s`
descriptors in place of the SDC ones. `tools/nitros9_boot_sim.py` boots it
in the machine model to the `OS9:` prompt, and `tools/nitros9_rtl_sim.sh`
does the same on the real RTL (`sim/rtl/tb_nitros9.v`).

JVC/DSK images up to 256 KB are supported, headerless or with the short header
whose length is the file size modulo 256. That covers every single-sided
35- and 40-track RS-DOS disk.

## Tape

### Hearing the tape

A CoCo only puts the cassette through the speaker when a program selects that
multiplexer position, and Colour BASIC never does while loading — so a `CLOAD`
is silent, on the real machine and on this one. There was a **tape monitor**
setting that mixed the cassette in regardless of the multiplexer, as both
MiSTer CoCo cores do; it has been taken out again along with the test tone.

What is always on is the cassette multiplexer position itself, which carries
the tape signal rather than silence — so a program that deliberately selects
it to listen through the speaker gets what the hardware would give it.


The TAPES folder loads `.CAS` and `.WAV` images. Selecting one mounts and
rewinds it; nothing plays until the CoCo starts the motor, so you then type
`CLOAD` (or `CLOADM`, or whatever the program uses) exactly as on the real
machine.

A CoCo does not read audio from tape. A comparator squares the signal into a
single bit on PIA1 PA0 and Colour BASIC times the transitions:

| bit | tone | duration |
|---|---|---|
| 1 | one cycle of 2400 Hz | 417 us |
| 0 | one cycle of 1200 Hz | 833 us |

So what matters is the transition timing, not the waveform, and the two formats
are handled differently:

- **`.CAS`** is the raw byte stream. The tones are synthesised here, so the
  timing is exact rather than as-digitised, and a whole program is a few tens
  of kilobytes. Most CoCo tape software is distributed this way, EDTASM and
  Personal Finance included.
- **`.WAV`** is 8-bit mono PCM, streamed and thresholded at mid scale. About a
  hundred times the data for the same program and only as good as whoever
  recorded it, but it is what a real tape digitises to.

The format is detected from the file itself — a `RIFF` header means WAV — so
the extension does not have to be right.

The motor line gates everything, which is what lets Colour BASIC hunt for a
named file: it starts and stops the tape between blocks, and the tape stops
where it is rather than running on.

**A tape rewinds itself** after the motor has been off for three seconds, so
every CLOAD and CSAVE starts at the top of the tape. The tape you last loaded is
remembered in `COCO2.CFG`, loaded again at power-up, and marked `*` in the
TAPES list.

**Programs that pause between blocks save correctly.** Personal Finance
writes its data file with BASIC's own leader and block routines, but between
blocks it scans the keyboard so BREAK can stop the save -- a pause of a few
milliseconds with the output still. The recorder used to treat anything longer
than a bit as silence and simply drop that edge, which put every later byte one
bit out; it only hunted for the `$3C` sync byte once per motor-on, so it never
lined up again. The file on the card held one good block per copy, and the
load failed with the program's ERROR 2 (a checksum error, `CSRERR=1`). A pause
now drops the framing, so each block lines itself up on its own `$3C` -- which
is what BASIC's `BLKIN` does on a real cassette, hunting bit by bit for every
block. `CSAVE` writes its blocks back to back and never hit this.

`tools/tape_gap_test.py` runs the cartridge's save routine in the 6809 model
and decodes it both ways: 5 of 39 blocks before, 39 of 39 after.
`tools/pf_load_test.py` runs its load routine against a `.CAS`. A save made
before the fix is not lost -- every bit is on the card, only misframed -- and
re-framing one per block gives a tape that loads.

The same fix closed two ways a save could share the tape's 256-byte buffer
with the player: a window fetch already under way when a save began could land
on the save's first bytes, and a request from the player could move the card
position a save window was on its way to.

**The tape waits at the leader until the CoCo is listening.** A real deck
does not move until PLAY is pressed, and Personal Finance depends on that: its
LOAD turns the motor on, shows a prompt and waits for ENTER with the motor
running. A tape that ran from motor-on played the start of the file into that
wait. Depending on how long ENTER took, the read then failed with ERROR 2, or
-- worse -- picked up at a later block with no error at all and left the wrong
data in memory. The player now keeps playing leader after every motor-on until
the CPU has read `$FF20` 32 times with no write in between (a cassette read
loop; the prompt's beep reads it too but writes it back every time), then plays
128 more bytes of leader and the file. BASIC's CLOAD waits half a second after
motor-on anyway, so it only loads slightly later than before.

**A beep is not a save.** The same prompt beeps through the DAC with the motor
on. On a recordable tape the recorder took that for a save: 8 bytes of beep
went to the card over the start of the file, and the tape's reads were blocked
for the "recording", so the load that followed failed too. The recorder now
writes nothing until it hears a real `$3C` sync byte, and writes the leader in
front of it itself (96 bytes at the start of a save, one after a pause between
blocks). A steady tone can never shift in a `$3C`.

In the model (`tools/tape_gap_test.py`, `tools/pf_prompt_test.py`): the old
recorder writes 8 bytes for 3 s of prompt, the new one none; a correct tape
loaded with ENTER 4 s after the prompt gives ERROR 2 on the old player and the
right data on the new one; BASIC `CLOADM` of SHORT and the 22 KB Pooyan still
load.

**A blank tape is renamed once something is saved on it.** `CSAVE` into
`BLANK3.CAS` and, half a second after the save finishes, the file becomes
`TAPE01.CAS` (the next number not already on the card) -- only its directory
entry changes. A renamed tape is no longer recordable from the next power-up,
so a saved program is not saved over by accident; use another BLANK for the
next program. The SD card tool puts back any missing BLANK tapes.

### Why CSAVE is not built yet

Writing a tape means creating a file, which means allocating clusters, writing
FAT entries and building a directory entry. The SD layer is read-only apart
from rewriting one pre-allocated sector, and a fault in a FAT32 writer corrupts
the card rather than just failing.

The plan avoids needing one: `mkcartsd.sh` will pre-allocate a few empty
contiguous `.WAV` files, `CSAVE` writes its audio into one in place, and then
only that file's **directory entry** is rewritten to set the name and real
length. One sector write, no FAT modification, and it cannot corrupt the
filesystem. The name comes from the tape stream itself — the CoCo writes a
namefile block containing it before the data.

## 64K, and what a 64K CoCo 2 actually gives you

The RAM array is 64 KB -- 32 explicitly instantiated Gowin DPB blocks, see
`src/mem/coco_memory.v` -- and PIA1 PB2 is tied high, which is the RAM-size
strap Colour BASIC reads to decide it is on a 64K machine.

What that does *not* do is give BASIC more room. On a real 64K CoCo 2 the ROMs
still occupy $8000-$FFFF in the default map, so `PRINT MEM` reports the same
figure a 32K machine does. The upper half is reached two ways, and both are in
the SAM's control register at $FFC0-$FFDF:

| | | |
|---|---|---|
| **TY** (bit 15) | `$FFDF` set, `$FFDE` clear | all-RAM mode: $0000-$FEFF becomes RAM, ROM and cartridge windows vanish |
| **P1** (bit 10) | `$FFD5` set, `$FFD4` clear | in map type 0, chooses which 32K half of the array the $0000-$7FFF window lands on |

Both are implemented. Two details that are easy to get wrong:

**The interrupt vectors stay in ROM in both map types.** $FFF0-$FFFF is read
from the top sixteen bytes of Colour BASIC -- `$3FF0` in the combined image,
which is $BFF0, exactly where the real ROM chip's own address lines land it.
That is why the CoCo's vectors point at the RAM jump table at $0100 and why
all-RAM software can take interrupts at all: it replaces the jumps, not the
vectors. Mapping RAM over $FFF0 would break every 64K program.

**P1 applies to the CPU only, and only in map type 0.** The VDG's display
fetch is the full 16 bits with no page bit in either map type. Checked against
the MC6883 in the MiSTer CoCo core:

```vhdl
if ty_memory_map_type = '0' then
    mpu_cas_addr <= p_32k_page_switch & addr(14 downto 8);
else
    mpu_cas_addr <= addr(15 downto 8);
end if;
```

Its `video_cas_addr` has no page bit on either branch, which is why the RAM's
second port is left addressing flat.

One deliberate difference: that reference also requires the SAM's memory-size
bit M1 to be set before TY=1 gives all RAM. The M bits are ignored here, so
TY=1 is enough. That is more permissive than the real part, never less, so
software that sets up properly is unaffected and software that is sloppy about
the size bits works anyway.

### The MPU rate bits are NOT implemented

`ctrl[12:11]`, R0 and R1 -- the SAM's CPU speed control, `POKE 65495,0` and
`POKE 65497,0`. They are stored and ignored: `E_DIV` is a fixed 30, so the CPU
is always 0.9 MHz. The correct rule, from the same reference, is one line:

```vhdl
turbo <= '1' when r_mpu_rate(1) = '1'
              or (r_mpu_rate(0) = '1' and sel_ram = '0') else '0';
```

Note which way round that is. R0's "address-dependent" mode runs fast on
**non-RAM** cycles, because RAM is the one thing that cannot be hurried -- on
real hardware the DRAM is shared with the VDG's display fetch. That is also
why R1's unconditional double speed corrupts the picture on a real CoCo 1/2
and R0's does not.

**In this design it would not corrupt anything**, because the VDG reads through
a dedicated second BSRAM port and never contends with the CPU. So the faithful
behaviour is also the safe one here.

Two carts in the collection use it, found by scanning for the instruction
rather than by guessing:

| cart | | |
|---|---|---|
| `slaythenereis.ccc` | `STA $FFD7` at $C0A5, `STA $FFD6` at $C0AE | R0 on and off around something |
| `silpheed.ccc` | `STA $FFDF` then `STA $FFD9` at $C0F4 | all-RAM **and** full double speed |

Both therefore run at half their intended speed, which for anything generating
sound from a timed loop means half the pitch and half the tempo.

## Sound

There is no sound chip. Everything audible comes out of one analogue IC (IC3,
service manual 4.9) holding a 6-bit DAC, a three-way source multiplexer and an
enable, plus a single-bit line straight off PIA1 PB1. The select lines are
shared with the joystick comparator, so the same two bits pick which stick is
being read *and* which source reaches the speaker:

| SelB | SelA | joystick | sound source |
|---|---|---|---|
| 0 | 0 | Joy 0 | DAC |
| 0 | 1 | Joy 1 | cassette |
| 1 | 0 | Joy 2 | cartridge |
| 1 | 1 | Joy 3 | none |

SelA is PIA0 CA2, SelB is PIA0 CB2, and SNDEN is PIA1 CB2.

Three things about this are easy to get wrong, and getting them wrong is what
made the sound weak, scratchy and full of pops:

**The single-bit line is not a mux source.** The manual is explicit that with
SNDEN low "all sound *except* single bit sound is disabled" — PB1 is wired onto
the output bus, not into the multiplexer, and it loads that bus, so enabling it
changes the DAC's **gain** as well as the offset. XRoar's measured voltages
(`src/sound.c`, taken off real hardware) say the DAC spans 0.20–4.70 V with the
pin an input, 0.18–3.02 V driven low, and 1.30–4.70 V driven high. A program
that drives PB1 low is 4 dB quieter than one that leaves it alone. Modelling
this as "add a square wave" gets every level wrong and clicks whenever anything
writes PIA1 port B for an unrelated reason — PB1 sits in the middle of the VDG
mode bits. Colour BASIC sets DDRB to `$F8`, leaving PB1 an **input**, so on a
stock machine single-bit sound is off entirely.

**Switching the mux off does not silence the bus.** It holds its last voltage
and the amplifier's coupling capacitor drains it over tens of milliseconds, so
forcing the output to silence puts a full-amplitude step into the audio
instead. Modelled bit-accurately against the ROM's own waveform, the largest
sample-to-sample step after SNDEN drops went from **5840 to 7**.

This was for a long time described here as *the whole* of the "pop at each end
of every sound" problem. It was not, and the part that was missing turned out
to be the larger half — see *The pop at each end of a note* below.

**The bus is an absolute voltage.** Everything is carried as a fraction of the
4.70 V full scale in Q12 and the DC is removed at the end, with a 3.7 Hz corner
standing in for the coupling capacitor. Slower is better here on both counts:
faster corners leave more of the held voltage in the audible band *and* peak
lower, because a step has to be chased before the output stops clipping.

`sim/coco_tb.py` can be driven to log every write to the sound path, which is
how the waveform above was obtained rather than guessed: Colour BASIC's `SOUND`
turns out to write a four-step staircase — `31, 63, 31, 0` every 663 E cycles —
not the square wave it is usually described as.

**The audio sample stream must free-run.** `coco_audio` was reset from
`coco_rst_n`, so while the CoCo was held in reset it stopped generating 48 kHz
samples altogether: the transmitter went on sending packets carrying zero
frames and the sink was left with a hole in the stream, which it answers with a
click. This happened with **no sound playing at all** — a menu RESET is 2.4 ms
and 117 lost samples, and `cart_busy` holds the CoCo in reset for as long as a
cartridge or disk takes to come off the card, which is hundreds of milliseconds
and thousands of samples. It now resets from `rst_n` and never stops. With the
CoCo in reset its PIAs read back zero, which puts the mux at position 3 — no
source — so the bus holds and the DC blocker takes the output to silence,
rather than the stream simply stopping.

Anything feeding a continuous output stream must not be tied to the emulated
machine's reset.

**A cautionary tale about the metric.** For a while the undriven bus decayed
toward its bias rather than holding, on the reasoning that a real analogue node
does not hold, and it was "measured" as taking 4.7 dB out of a 20–200 Hz thump
band. That metric was worthless: **a pop and a bass note live in the same
band**, so energy there cannot tell them apart, and what the decay actually did
was remove the bass. Separating them by peak-to-rms instead — a pop is a
transient, a bass note is sustained — the decay turned out to cost 4.7 dB of
bass to buy 1.2 dB off the transient peak, and left the low band *more* peaky
than holding did. Measured on the Clowns trace: bass rms 1615 holding against
874 decaying. It holds.

The same measurement settles the DC blocker's corner at about 3.7 Hz. MiSTer
uses 15 Hz and this followed it briefly, but here 3.7 Hz gives both more bass
(rms 1615 against 1505) and a slightly lower transient peak; MiSTer filters and
resamples differently enough either side of its blocker that its choice does
not transfer.

### The pop at each end of a note

`SOUND 128,50` in BASIC still gave a static pop at the start and at the end of
every note, with the bus holding and everything above in place. The reason the
step-size measurement above missed it is that the pop is not a step in the
*waveform* at all — it is a step in the waveform's **mean**, and the DC blocker
was taking 43 ms to integrate that away.

`tools/sound_trace.py` settles it by measurement rather than argument. It boots
the real ROMs on the 6809 core in `sim/coco_tb.py`, types a `SOUND` command, and
logs every change of the five signals `coco_audio.v` reads, timestamped in E
cycles. Replaying that trace through a bit-accurate C port of the whole audio
path gives a WAV file, which is what the numbers below come from.

What the ROM does:

| | |
|---|---|
| Waveform | DAC written `0, 31, 63, 31` — a three-level triangle |
| Step length | 663 E cycles, so the note is about 338 Hz |
| SNDEN rises | with the DAC **still parked at 0**, 19 E cycles before the tone starts |
| SNDEN falls | with the DAC at 0 again |
| PIA1 DDRB bit 1 | **0** — PB1 is an input, so single-bit sound is off and the DAC gets its full 0.20–4.70 V span |

So the bus is unipolar: 174 counts at rest, 174–4095 with a **mean of 2103**
while the note plays. Every SNDEN edge moves the bus DC by 1929 counts, which
is 40% of full scale, and the 3.7 Hz blocker needs 43 ms to chase it. At the
output that reads:

| | note pk | note rms | onset pk | 60 ms after SNDEN low |
|---|---|---|---|---|
| Bus holds, 3.7 Hz blocker | 15 533 | 10 569 | **31 171** | **13 930** pk, 2989 rms |

The onset is **4.1 dB louder than the note it belongs to** and takes 40 ms to
settle. The tail sits at −14 791 and decays for as long again. Below 60 Hz the
transient carries 11 535 against the note's own 4845 — and that is the part a
headphone or a TV with real bass reproduces and a CoCo's own speaker never did.

**A faster corner cannot fix it.** Every linear high-pass has *H*(∞) = 1, so a
step arrives at full height whatever the corner is. Sweeping it proves it:

| DC blocker corner | onset pk | <60 Hz at onset | note rms |
|---|---|---|---|
| 3.7 Hz (`DC_K` 11) | 31 171 | 15 885 | 10 569 |
| 30 Hz (`DC_K` 8) | 29 050 | 10 350 | 10 536 |
| 119 Hz (`DC_K` 6) | 23 632 | 6781 | 10 108 |

119 Hz is a quarter of the bass gone and still leaves 23 632.

#### What does fix it: tell the blocker where the operating point moved to

The blocker is a leaky integrator chasing the bus's DC. It does not have to
*integrate* its way to a new operating point if the new operating point is
known — which, at an SNDEN edge, it is. So on that edge the accumulator is
loaded directly: the coupling capacitor arrives pre-charged.

| SNDEN edge | loaded with |
|---|---|
| Rising | the selected row's centre, `offs + gain/2` — exactly the mean of a source using its full span |
| Falling | whatever the bus is about to hold, which is the same expression the bus itself uses |

Measured on a trace of three consecutive notes:

| | onset pk | settled pk | note rms | tail pk | tail rms |
|---|---|---|---|---|---|
| Before | 30 177 | 19 180 | 10 324 | 13 930 | 2989 |
| After | 16 730 | 15 911 | 10 299 | **119** | **26** |

The tail is gone — 41 dB down, silence inside five samples instead of 40 ms.
The onset overshoot drops from +4.1 dB to +0.4 dB over the note's own settled
peak. The note's rms is unchanged in the third digit, so this is not a volume
change wearing a disguise.

It costs one register and one mux, and **it fires only on an SNDEN edge**. A
game that leaves SNDEN on and works the DAC — which is most of them — never
reaches it. Neither does a joystick scan: that changes `src`, not `mux_en`. The
bus still holds when nothing drives it; this does not touch the bus at all.

`sample_audio/pop_before_hdmi.wav` and `pop_after_hdmi.wav` are the two
renderings of the same three-note trace, if you would rather hear it than read
the table. The `_headphone` pair is the same thing through a model of the 1-bit
pin and the RC network in `docs/headphones.md`.

### Volume: F9, F10, F11

A real CoCo has no volume control -- the level is whatever the television's
knob is set to -- so this is an addition rather than a model of anything.
`src/video/vol_osd.v` holds the level and draws the indicator; `coco_audio.v`
applies it as the last thing before both outputs, so HDMI and the 1-bit
headphone pin move together.

| Key | |
|---|---|
| **F11** | volume up, and un-mute |
| **F10** | volume down, and un-mute |
| **F9** | mute / un-mute, remembering the level |

Ten steps of about 3 dB, and the top step is a multiplier of exactly 64/64:

| level | 10 | 9 | 8 | 7 | 6 | 5 | 4 | 3 | 2 | 1 | 0 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| x/64 | 64 | 45 | 32 | 23 | 16 | 11 | 8 | 6 | 4 | 3 | 0 |
| dB | 0 | -3 | -6 | -9 | -12 | -15 | -18 | -21 | -24 | -27 | mute |

That 64/64 matters: **at full volume the arithmetic is bit-for-bit what it was
before the control existed**, so every level measured elsewhere in this README
is still the default. There is no gain above unity, because x7 already reaches
the clamp on a synthetic full-scale square.

The indicator is rectangles, not characters -- `menu_overlay` owns the shared
character generator and arbitrating for it would cost more than the picture is
worth. `docs/volume_osd.svg` is what it looks like, rendered from the module's
own pixel expressions rather than drawn by hand:

![Volume indicator](docs/volume_osd.svg)

Two things worth knowing:

- **The level is not saved.** It starts at full on every power-up. Persisting
  it would mean an SD write per keypress, and the settings file is not the
  place for something you tap ten times in a row.
- **The audio diagnostics read the stream *after* the volume.** So put it back
  to full before believing `aud_zc` or `aud_peak`.

F9-F11 are not CoCo keys and the bridge's menu byte had one spare bit for three
keys, so they travel in their own frame type -- `0xA8`, the same ten-byte shape
as the others, with the key bits in payload byte 0.

**The keyboard bridge firmware has to be reflashed for them to do anything.**
The live bridge is the **Pico** (`tools/pico/coco_kbd.c`); `tools/pico/build/
coco_kbd.uf2` is rebuilt and ready:

```bash
cp tools/pico/build/coco_kbd.uf2 /media/$USER/RPI-RP2/
```

Hold BOOTSEL while plugging the Pico into a PC to get the drive to appear.

Bridge firmware older than this simply never sends `0xA8` and the volume stays
where it is -- the same backward-compatibility trick the gamepad frame uses, and
the reason a new frame type was worth more than the one spare bit.

### A headphone jack

FPGA **pin 86** carries the same 48 kHz stream HDMI does, as a sigma-delta
pulse train, and it plays even with `DISPLAY` set to `PC MONITOR (DVI)`
for a monitor that will not accept audio islands. `docs/headphones.md` has the
full build: two 220 Ω resistors, 47 nF and 220 nF to ground, 220 µF into the
jack, a 1 kΩ bleed, and a continuity procedure for working out which PJ-307 pin
is which. Seven parts, no transistor, no supply.

`docs/headphone_breadboard.svg` is the same circuit drawn on a breadboard, with the header positions counted off so they cannot be miscounted; `tools/gen_headphone_diagram.py` redraws it.

The one thing not to do is wire a 32 Ω headphone straight to the pin. That asks
for 100 mA from a pin configured to source 8, and puts its switching noise onto
the ground HDMI shares.

**Why the modulator stays first-order.** Modelled at 27 MHz through that RC
network, first order measures −87 dBFS in band (−83.6 dBFS at low level, where
its idle patterns show) against −100 dBFS flat for second order. Second order
is really 13 dB better and really not worth having: the CoCo's source is a
**6-bit** DAC whose own quantisation floor is about −36 dBFS, so the first-order
modulator already sits 50 dB under the noise the machine itself makes. The part
is at 93% of its CLS budget; this is a choice with a number behind it.

### How other CoCo FPGA cores do it

Worth knowing what the established implementations do, and where this design
deliberately differs. Both MiSTer cores put the whole audio pipeline in the
MiSTer framework, structurally independent of the emulated machine — which is
the arrangement the reset bug above should have had from the start.

| | CoCo2/Dragon (MiSTer) | CoCo3 (MiSTer) | here |
|---|---|---|---|
| mux level model | none | none | measured voltages, per source and single-bit state |
| mux off / cartridge / none | hard zero | holds last value | holds last value |
| single-bit sound | MSB of 16 — half of full scale | same | 0.24 of full scale, as measured |
| anti-aliasing | none in core; framework biquad IIR | same | 1-3 one-pole sections at 16.8 kHz before the boxcar, in core, selectable |
| DC blocker | framework, ~15 Hz | framework, ~15 Hz | in core, ~3.7 Hz |
| cassette monitoring | mixed in, menu option | — | not routed |

Their DC blocker corner is 15 Hz; this design measured better at 3.7 Hz and
kept it. Both make the single-bit line the *loudest* source, at
half of full scale, where the measured hardware voltages put it at a quarter of
that — so a game leaning on single-bit sound will be quieter here than on
MiSTer. The measurement is the better authority, but it is a real difference
and worth remembering if one sounds thin.

Neither core models the multiplexer's levels at all, and the CoCo2 one drops
the single-bit line entirely despite wiring it in.


Decimation from 27 MHz to 48 kHz is a boxcar over the whole sample interval,
and the accumulator **resets** each period. That reset matters more than it
looks: 27 MHz / 48 kHz is 562.5, so the strobe alternates between 562 and 563
clocks, and a window that restarts each time simply averages whatever it is
given. A third-order CIC was tried and **diverges** — its running integrators
grow without bound and a comb delay that jitters by one sample never cancels
them, so the output saturates inside 40 samples.

### What makes it smooth, and a wrong turn on the way

The filter that decides whether the sound is smooth is the one *before* the
rate change, and the reason is what CoCo music actually is. Measured off the
real Clowns and Balloons cartridge, the DAC is driven as a **square wave**:
only 3.3% of output samples change at all, the mean step is 9807 of 32767, and
the plateaus are 27 to 39 samples long — the 661 and 786 Hz notes. A square
wave has odd harmonics forever, so there is a lot of energy above 24 kHz and
every bit of it folds back into the audio band on decimation as **inharmonic**
partials. That is what "not smooth" is: not a frequency response, but a spray
of tones that do not belong to the note.

A 1-2-1 average of the *decimated* stream used to follow the boxcar, documented
as dropping sidelobes from -13 dB to -39 dB. **That claim is false** — a filter
at the output rate has almost the same response at `f` as at `k·Fs ± f`, so it
attenuates an image and the signal that image lands on by the same amount, and
the ratio between them is the whole meaning of alias rejection. Swept
numerically, worst case stayed exactly where the boxcar left it, -13.9 dB.

So it was removed, on that argument alone, and **the music got rougher** — as
reported. The argument was right and the conclusion was wrong, because the
1-2-1 was never really buying alias rejection: the aliased junk lands mostly
high in the band while a square wave's energy is mostly low, so rolling off the
top removes far more junk than signal. It was buying 10 dB of
junk-to-harmonic ratio, and paying 11.7 dB of treble at 15 kHz for it.

**The fix is to attenuate before the rate change**, so the junk is gone at
source and the treble does not have to be spent on it: three one-pole sections
at 16.8 kHz, `y += (x - y) >> 8`, on the 27 MHz bus. Ten fractional bits are
not optional — on plain integers that recursion cannot move at all while
`|x - y| < 256`, which on a 0..4095 bus is a sixteenth of full scale of dead
zone; in Q10 the stall band is a quarter of one bus LSB. A `[-1, 18, -1]/16`
droop compensator follows at the output rate.

Measured bit-accurately, on a square wave with its transitions snapped to the
E clock exactly as a CPU write would be:

| | inharmonic junk | 3 kHz | 8 kHz | 15 kHz |
|---|---|---|---|---|
| old, boxcar + 1-2-1 | -41.7 dB | -0.39 | -2.90 | -11.65 |
| boxcar + compensator only | -31.2 dB | +0.03 | +0.13 | -0.06 |
| **3 poles + compensator** | **-49.1 dB** | **-0.38** | **-2.53** | **-7.68** |

Better than the original on every axis at once: 7.4 dB less junk, and still
4 dB more treble at 15 kHz. The lesson is that the metric has to match the
complaint — "alias rejection at a single frequency" and "how much of what comes
out does not belong to the note" are different numbers, and only the second one
is what smoothness means.

### The bus: a measured table, twice rebuilt and twice put back

The bus is the gain/offset table below, and it has now survived two attempts to
replace it. Both attempts made the sound worse, and the record of them is
worth more than the code.

It comes straight out of XRoar, whose `src/sound.c` carries
`source_gain_v[NUM_SOURCES][3]` and `source_offset_v[NUM_SOURCES][3]` -- three
gain/offset pairs per source, indexed by the single-bit line's state. Its
mixer is `mux_output * gain[source][sindex] + offset[source][sindex]`, and
`source = (PIA_VALUE_CB2(PIA0) << 1) | PIA_VALUE_CA2(PIA0)` indexes
`SOURCE_DAC` at 0 -- which is how **the DAC being multiplexer position 0** went
from an assumption this core had always made to something checked. The
register mapping was confirmed against Lomont's hardware reference on every
bit: `$FF01`/`$FF03` bit 3 as MUX select LSB/MSB, `$FF23` bit 3 as SOUND
ENABLE, `$FF22` bit 1 as single-bit sound.

#### Attempt one: replace the table with a plain sum

The service manual describes resistors summing at the amplifier input, so the
table was replaced by a sum of amplitudes -- no floors, no per-source gains.
That reasoning was wrong: the per-source gain changes are *real and measured*,
and dropping them moved the model further from the reference rather than closer
to it. The symptom it was meant to fix -- single-bit tones going silent, *"no
musical tones, some games are just pops"* -- was never caused by the table. It
was caused by two switches bolted on to disable parts of it, which silenced the
single-bit line as a side effect because the sound lived inside the table.

The table went back. The real fix was `sbs_add`, an additive single-bit term
used **exactly when the table is not carrying it** -- so a switch can bypass
the table's loading model without taking the sound with it.

#### Attempt two: zero the bus when nothing drives it

XRoar uses 0 for an undriven bus, and this followed it. That was also
reverted, and it is the change that prompted *"sounds is worse."*

Holding is right here, and the reason is timing. `SelA`/`SelB` also select the
joystick axis, so **every `JOYSTK` call sweeps all four multiplexer positions**
-- several times a frame in any game that reads a stick. Zeroing puts a hard
edge into the audio on every pass. An earlier attempt to decay toward bias
instead was rejected on measurement: it cost 4.7 dB of bass to buy 1.2 dB off
the transient peak, and left the low band *more* peaky than holding did -- bass
rms 1615 holding against 874 decaying. XRoar's mixer runs at a different rate
with different filtering either side of it, so its choice does not transfer.

**Two attempts, both reported as worse sound.** A third needs a measurement
that separates a transient from a note; energy in the 20-200 Hz band cannot,
because a pop and a bass note both live there.

#### The output gain, and a claim that was not true

`x7`, restored. It had long been documented as *"the largest factor that clips
no sample at all"*, and that is false: a synthetic full-scale square on the DAC
with tape monitoring on reaches about 5276 on the bus, asking for 36 900 of a
possible 32 767, and bit-accurate modelling clips 83 samples in a third of a
second. `x6` was adopted for that reason and was part of what got reported as
worse. The original figure was measured against a real DAC trace, which never
asks for full scale and never has the tape monitor on at the same time -- so x7
stands, the clamp catches the synthetic case, and the false claim is retired
rather than reinstated.

Modelled bit-accurately on the reverted path:

| | |
|---|---|
| test tone, 6-bit sine | fundamental 45.5% FS, harmonics **-32.3 dB** (quantisation) |
| single-bit 440 Hz, SNDEN on | 18.2% FS, via the table |
| single-bit 440 Hz, SNDEN off | 50.4% FS, via the 3.90 V row |
| joystick scan under a 220 Hz note | peak 94% FS, **0 clipped** |
| synthetic worst case | 106%, 83 clamped |

At `x6` the distortion figure is identical and the level 1.2 dB lower, which is
the whole of what that change bought.

#### A dead menu row, found on the way back

Slicing the two switches out also deleted the **SOUND SMOOTHING** handler --
its case branch sat between them in `menu.v`, and the removal took it with it
while leaving its comment and its menu row behind. So that row has been inert
in every build since, which is why A/B-ing it through its four positions
changed nothing. Restored along with the rest.

**The lesson is about the abstraction.** Modelling two physical effects -- the
line's own sound, and its loading of the DAC -- through one coefficient worked
right up until something needed to disable one of them, and then there was no
seam to cut along. `sbs_add` is that seam.

### How many poles: measured, then settled

Sweeping the depth on a 661 Hz square deliberately *not* a submultiple of
48 kHz — so that aliases land between harmonics rather than on top of them,
which is the mistake that makes this measurement read zero for every variant:

| poles | inharmonic junk | 3 kHz | 8 kHz | 15 kHz |
|---|---|---|---|---|
| off | -23.6 dB | 0.00 | 0.00 | 0.00 |
| 1 | -28.6 | -0.17 | -1.01 | -2.59 |
| 2 | -32.3 | -0.33 | -2.02 | -5.19 |
| 3 | -34.5 | -0.49 | -3.02 | -7.79 |

No measurement picks a winner here — it depends on which artefact you mind
more — so it was a setting for a while. All three poles is what it defaulted
to and what these numbers argue for, and that is now simply what it does.

Every pole is about **3.5 dB less junk for 2.6 dB less treble at 15 kHz**, all
the way down. There is no knee and therefore no measurement that picks a
winner: it depends entirely on which artefact the listener minds more, and
this was changed twice in opposite directions on opposite impressions — "not
smooth" bought the third pole, "not clear" would sell it again.

So it is **SETTINGS → SOUND SMOOTHING**, `3 POLES` through `OFF`. The three
sections run regardless, being three adders; the setting only chooses where to
tap, which costs one 13-bit mux instead of three variable shifters. Zero means
all three, so a settings word saved before the option existed is unchanged.

For calibration, XRoar — the reference — is the `OFF` row: it band-limits
nothing whatsoever, and its own 48 kHz output measures **15.6 dB more energy
in 20-24 kHz than its 192 kHz rendering of the same music**, which is that
aliasing arriving. Captured digitally through a PipeWire null sink rather than
guessed at.

A one-pole IIR was tried here long before, at 8.4 kHz and *instead of* the
boxcar, and was the wrong instrument twice over: at 6 dB/octave it is barely
9 dB down by Nyquist, so it hardly touched the aliasing while taking the top
off everything audible.

### The crackle was not in the audio path at all

Clowns and Balloons crackled through two rounds of filter work, and the filter
was never the problem. What settled it was instrumenting the HDMI sample FIFO
and reading the number off the board: `F400` — high-water mark 4 of 8, zero
samples dropped, exactly what the packet schedule predicts. Nothing was being
lost. Running the real DAC trace (recovered exactly from XRoar's output, whose
four levels invert cleanly to DAC codes 0/16/32/48) through a bit-accurate
model of the whole pipeline found no clamping anywhere and a smaller maximum
step than XRoar's own output. The DSP was clean.

The fault was in the **data island timing**, at the very top of `hdmi_tx.v`:

    cx 720..723   control period (4 minimum)      <-- wrong

HDMI requires every Control Period to run for **at least 12 pixel clocks**.
There were four between the end of the Video Data Period and the data island
preamble, and a sink that enforces the minimum cannot reliably find that
preamble, so audio packets are intermittently missed.

The reason this is such a good fit for the symptom is that the *video*
preamble had 80 pixels of control period ahead of it and was never affected —
so the picture stayed perfect while only the audio suffered. The data island
now starts at cx 736, giving 16 pixels of control period ahead of it and 68
after; there are 138 blanking pixels and the layout needs 78, so the room was
always there.

**Instrumenting beat reasoning here.** Three separate analyses said the audio
path was fine, and they were right; the useful move was putting a counter on
the hardware and reading it, which took the FIFO off the list in one glance
and sent me back to the timing.

### ...and it came back, one pixel out

The crackle returned, and the move that found it was listening to the **PWM
output on pin 86** instead of HDMI. That pin is a 1-bit sigma-delta of the same
`sample` stream and bypasses the transport entirely: clean there and crackly
over HDMI put the fault in `hdmi_tx.v` with one listen, after two rounds of
filter measurement had established only that the DSP was innocent.

The bug was an alignment the code claimed to have and did not.
`video_timing.v` produced `de` **combinationally** from `hcount` but
`hsync_n`/`vsync_n` through a **register**. `coco2_top` then delays `de`,
`hsync`, `vsync` *and* `cx` down pipelines of the same depth to match the VDG's
three-clock pixel path -- which preserves a relative lag rather than removing
it:

| signal reaching `hdmi_tx` | lag behind `hcount` |
|---|---|
| `cx` | 3 |
| `de` | 3 |
| `hsync_n`, `vsync_n` | **4** |

On NTSC `h_sync_beg` is 736, which is *exactly* `DI_PRE`. One pixel late put
the hsync edge at **cx 737 -- inside the data island preamble at 736..743** --
so channel 0's control token changed in the middle of the eight characters a
sink uses to find the packet.

Video could not show it. `de` was already aligned, so the video data period and
its guard band were correctly placed, and the video preamble at 848..855 has
hsync stable either way. Only the audio preamble sat on the edge, and the
perceptual asymmetry finishes the story: a corrupted pixel is invisible, a
rejected audio packet loses four samples and clicks.

It also explains why the data-island move above helped without curing it --
pushing `DI_PRE` from 724 to 736 satisfied the 12-pixel minimum and landed the
preamble precisely on the hsync edge.

The fix is to make `hsync_n` and `vsync_n` combinational, like `de`, so all
four share one lag. Checked against the real constants, hsync is then stable
across the preamble, both guard bands and the whole data island in both modes
-- NTSC hsync spans cx 736..797 and PAL 732..795, against a preamble at
736..743 and guard-plus-data at 744..779. The entire island sits inside the
sync pulse. PAL's edge falls in the leading control period, which is legal and
always was, consistent with this being an NTSC-only fault.

Horizontal sync moves one pixel earlier -- 37 ns, invisible, and it puts the
edges at their nominal positions rather than one late.

**The lesson is about the comment.** "The sync and data-enable signals have to
be delayed by the same amount to stay aligned" was true as a statement of
intent and false as a description of the code. Equal pipeline depth is
necessary but not sufficient: it preserves whatever skew the signals arrive
with, and two of those three were generated differently with nothing checking.

The FIFO readout stays on the audio diagnostics page as `F` plus three hex
digits: high-water mark, then a count of dropped samples. It should read
`F400` and never move.

Both figures are now measured over **half a second and latched** rather than
accumulated for the session. The lifetime zero that cleared the FIFO above was
conclusive *because* it covered every second since power-up — but that
asymmetry is the point: a lifetime zero says a great deal and a lifetime
non-zero says almost nothing, since the second or two before the PLL and the
sink settle accounts for a handful on its own and then sits there for ever
looking like evidence. `joystick_adc.v` had already been fixed for the same
trap. Windowed, any non-zero number is a fault happening now.

Two further faults were found by measuring rather than listening, and both are
about the multiplexer rather than the DAC:

**Unused mux positions were idling at zero volts.** SelA and SelB pick the
joystick axis *and* the sound source with the same two bits, so every joystick
read drags the audio bus through all four positions — eight steps per axis,
four axes, sixty times a second. The cassette and cartridge inputs are AC
coupled and the manual says the SND input "biases the input at the midpoint of
the allowable voltage swing", so an unused input idles at half scale, close to
where a DAC playing music sits; switching to it is a small step. Idling them at
zero made every one of those thousands of switches a half-scale slam. Modelled
against a note with a 60 Hz joystick scan over it, inharmonic junk relative to
the note went from **-9.2 dB to -17.6 dB** and the largest sample-to-sample
step from 11067 to 3913.

**Position 3 was being forced to silence.** The manual calls it "(no sound)",
but an analogue switch with no input selected outputs nothing — the bus keeps
its charge. It now behaves exactly as SNDEN low does: driven by the single-bit
line if that pin is an output, held otherwise.

The test tone is a **sine**, not the square wave it started as, and the
difference is the point. A square wave survives almost any damage to the sample
stream — drop a sample, repeat one, corrupt a low bit, and it still sounds like
a square wave — which makes it useless for asking whether the 48 kHz stream
reaches the sink intact. A sine has no harmonics of its own, so anything that
mangles a sample buzzes audibly against a tone that is otherwise clean. If the
sine is clean and the CoCo is not, the fault is in the model; if the sine is
dirty, it is in the transmitter.

It has since been **removed**, along with its settings row: it answered its
question, and a waveform generator wired into the DAC is logic this part does
not have spare. The measurements above stand; reinstating the tone is a dozen
lines of `coco_audio.v` in the history if it is ever needed again.

## If a display shows nothing

The Tang Nano 20K does not have an HDMI transmitter. It drives the HDMI
connector from **LVDS output buffers used as pseudo-TMDS**, and the two
standards do not have the same signal levels: LVDS swings about **350 mV**
differential where HDMI TMDS expects about **1 V**. Strictly, translation
hardware is required; in practice the deficit is inside the capture range of
many receivers and outside others.

So "works on this TV, not that one" is the expected behaviour of this board,
not a fault in the core, and **no amount of RTL will fix it.** What follows is
ordered by how likely it is to help.

**Hold S2 for a second and a half.** That steps the output through all four
combinations of {480p, 576p} x {HDMI, DVI} and saves each one, so a blank
display can be recovered without seeing anything. It also closes the menu,
since the press that began the hold will have opened it — and a menu nobody can
see, taking keystrokes, is its own problem.

Four presses covers every mode this core can emit. If none of them shows a
picture, the list below is what is left.

1. **A powered HDMI splitter or repeater**, the £10 kind, between the Nano and
   the display. It re-clocks the signal to compliant levels, and after it any
   sink will lock. This is the only item on the list that actually delivers
   "works with anything".
2. **A short, good cable, straight into the TV.** Every metre, adapter, switch,
   soundbar and AV receiver eats margin the board does not have.
3. **A different HDMI input on the same TV.** Inputs are not identical —
   equalisers differ, and ARC/eARC inputs often behave differently.
4. **SETTINGS → DISPLAY → `PC MONITOR (DVI)`.** This drops the data
   islands and info frames, so the sink sees a plain 640x480 video stream with
   nothing to reject. It costs the HDMI sound and nothing else (the headphone
   jack still plays) — the picture has never depended on data islands. Some
   sinks that will not lock to HDMI will lock to DVI.
5. **Select the input manually** rather than relying on auto-detect, and leave
   it selected while the board powers up.

Worth knowing separately: on an HDMI TV the modes this core emits are
**720x480p and 720x576p**, which are *television* modes. Plenty of computer
monitors refuse them outright regardless of signal quality, because they are
not in the monitor's EDID. That is what **PC MONITOR** is for: it sends
**640x480 at 60 Hz** (with NTSC selected), the one mode HDMI obliges every
display to take. It is the same 27 MHz raster with the outer 40 pixels of
border left out of the active line, so its line and frame rates are VGA's own,
31.47 kHz and 59.94 Hz. Choose NTSC with it: 576p has no 640-wide equivalent
a monitor is obliged to take.

What it cannot do is send 720p or 1080p. A 1920x1080 monitor shows 640x480
full screen by scaling it, which is how every monitor shows every lower mode.
Sending 1080p itself would mean 148.5 MHz pixels and 1.485 Gbit/s on each TMDS
lane, which is past what this part's serialisers are made for; 720p, which the
Tang Nano 20K can drive, would need a second 74.25 MHz clock domain and a line
buffer to re-time the CoCo's picture into it -- and the whole design runs off
the one 27 MHz clock that also sets the CPU's E clock and the 48 kHz audio
rate, with every block RAM in use and the CLS at 98%.

## Artifact colour

PMODE 4 is 256x192 and the manual calls it a black-and-white mode, but the
CoCo 2 forces the modulator to emit colour burst anyway, so a television
decodes adjacent pixel pairs as colour. The pixel rate is exactly twice the
3.58 MHz colour subcarrier, which is why it works at all, and which hue lands
on which pair depends on burst phase — hence games that ask you to reset until
the colours look right, and the two selectable phases in Settings.

The hues are **not** the VDG's own blue and red. Those are colours the chip
generates deliberately, a violet and a crimson; what a TV makes of a black and
white dot pattern is an **azure `#0080FF` and an orange `#FF8000`**. Using the
palette entries here, which is what this did, gets both noticeably wrong.

Artifacting also only arises from a black-or-white signal. With CSS=0 the mode
is green on black, the green already carries chroma of its own, and the picture
stays green on black; artifacts appear only in the white set. Emulators that
model the NTSC decode properly artifact only the explicitly black-or-white
runs, and this now does the same.

### The five-pixel window

This was a two-bit lookup on the pixel **pair**, which is four colours: black,
white and the two saturated hues. Real cross-colour depends on a pixel's whole
neighbourhood, so edges pick up intermediate shades a pair cannot produce, and
the picture came out coarse next to an emulator that models the decode. It is
now a five-pixel window, derived from the decode rather than tabulated:

- **luma** — the three centre pixels, 1-2-1. A television's luma bandwidth is
  around 3.5 MHz against a 7.16 MHz pixel rate, which is about three taps.
  Five would throw away detail a real set resolves.
- **chroma** — all five, 1-2-2-2-1 with alternating signs, because the pixel
  rate is exactly twice the 3.58 MHz subcarrier.

Then `R = Y - 32A`, `G = Y`, `B = Y + 32A`, calibrated so a fully alternating
field lands on the same azure and orange as before. No table is needed at all:
luma is a five-entry case on `b1 + 2·b2 + b3` and chroma is one signed add.

**The one thing that must not be got wrong is the parity.** The subcarrier
reference is *absolute*, fixed by burst, and does not move with the window, so
the signs are keyed to the pixel's own position — `cx_d2[0]`. Key them to the
centre of the window instead and a solid artifact area comes out as
*alternating* blue and orange pixels, which averages to grey: the exact
opposite of a CoCo, where an alternating bit pattern is how you **ask** for a
solid colour. With parity, the white pixels and the black ones between them
decode to the same hue, as they must.

Getting the two pixels to the **right** of the one being drawn needs one byte
of lookahead, and for the last two pixels of every byte they live in the next
byte. The display RAM is presented the same address for all sixteen clocks of
an eight-pixel span, so one of those clocks is spare: it asks for `byte+1` and
latches the answer separately, while `data_q` simply does not latch that clock
— which costs nothing, because its input was constant anyway. Gated on the
artifact mode, so the fetch in every other mode, and the character generator
that hangs off `vram_data`, is bit-for-bit unchanged.

Checked two ways, since there is no Verilog simulator here: the RTL
expressions were ported to Python and agree with the reference model over all
32 windows × 2 parities × 2 phases, and the byte-level indexing was checked to
give pixels +1 and +2 at every position. Against XRoar's independently
*measured* 5-bit table it agrees exactly at the four unambiguous points — all
black, all white, and both fully alternating fields — and over a real Downland
title screen the mean colour error against XRoar falls from **16.6/255 to
11.8/255, i.e. 29% closer**.

Still simplified in one way: it cannot produce XRoar's greens and magentas.
Those need a second chroma axis, and a pixel rate of exactly 2× subcarrier does
not give you one — both the in-phase and quadrature references sample a
full-width pixel identically, so the chroma is one-dimensional. That is most of
the 11.8 that is left.

### Blockiness

Each VDG pixel is two HDMI pixels, and emitting both identically is plain
nearest-neighbour scaling — a hard edge every second pixel, which is the
"blocky" half of the difference against an emulator drawing through a filtered
texture. It is not authentic either: at 3.5 MHz of luma bandwidth against a
7.16 MHz pixel rate, adjacent pixels genuinely blend on real hardware.

Each HDMI pixel is now averaged with the one before it, so the doubled
sequence `A A B B C C` becomes `A, A, (A+B)/2, B, (B+C)/2, C` — a linear ramp
across each VDG pixel boundary, for one register and three adders. **Graphics
modes only**: composite blurs text as well, but 8x12 glyphs on a 256-pixel
line need every edge they have.

### Alternating colour sets

Not every wrong-looking screen is artifacting, and the one that prompted this
was not. A CoCo has four colours in a graphics mode, but the colour-set bit
picks *which* four, and flipping it every scanline gets you eight: a television
has nowhere near the vertical resolution to keep adjacent lines apart, so the
two sets average and the viewer sees the blend.

Dragonfire does exactly this. Traced in an emulator it sits in CG6 — a plain
four-colour mode, no artifacting involved — and changes the colour set **14849
times a second, which is 0.95 per scanline**. HDMI has no such blur: every line
is reproduced exactly, so the trick that made extra colours on a TV comes out
as hard horizontal banding in the two source palettes. That was the green and
magenta striping over the whole picture.

So when the colour set really is alternating at line rate, both palette entries
are fetched and averaged. The detector needs a change within the last four data
rows, which leaves alone a program that merely flashes the screen a few times a
second — hundreds of lines between changes.

## Settings

The SETTINGS folder holds machine configuration, saved to `/COCO2.CFG` the
moment you change it and restored at power-up.

| Setting | Values | What it does |
|---|---|---|
| Artifact colour | OFF / PHASE A / PHASE B | The false colour a TV makes of RG6's 256x192 mode. Which hue lands on which pixel pair depends on burst phase, which is why real CoCo games ask you to reset until the colours look right. |
| Aspect ratio | 4:3 / 16:9 | On an HDMI TV it is sent to the display in the AVI InfoFrame, the same mechanism a DVD player uses for anamorphic video: the pixels are unchanged and the television does the scaling. **On a PC MONITOR** nothing can be sent -- InfoFrames travel in data islands and DVI has none -- so the setting shapes the picture instead and the row adds `ON MONITOR`: 4:3 draws the picture pillarboxed, 3/4 of its width in a black-edged 4:3 frame, so a monitor that stretches everything to fill its 16:9 panel shows it the right shape (each VDG pixel is one and a half HDMI pixels there, the shared half blended, so glyph columns stay even rather than alternately fat and thin); 16:9 sends it full width, for a monitor that keeps the shape itself or a wide picture. |
| VDG chip | MC6847 / MC6847T1 | A T1 behaves like the real part in a CoCo 2B: it looks exactly like a 6847 until a program switches lowercase on with `POKE 65314,16` (PIA1 PB4, the T1's GM0). Then Color BASIC's SHIFT-0 lowercase shows as true lowercase, from the T1's own character ROM, descenders included. GM1 inverts all text and GM2 gives a coloured text border, as on the part. |
| Speed poke | OFF / POKE 65495,0 / POKE 65497,0 | Runs the machine as if the speed poke had been typed: 65495 doubles the CPU except on RAM, 65497 doubles it everywhere. The picture is unaffected here, unlike a real CoCo 2 on 65497. It drops back to normal speed by itself while the cassette motor runs, because tape loading and saving are timed by the CPU. Software can still set or clear the rate bits itself. |
| Video standard | NTSC 60HZ / PAL 50HZ | 720x480p59.94 or 720x576p50. Both have a 27 MHz pixel clock, so this is a raster change with no PLL involved. PAL gives a 312-line field and a 50 Hz `FS` interrupt, so BASIC's `TIMER` runs at PAL speed, exactly as on a real PAL machine. |
| Keyboard layout | COCO NATURAL / PC MODERN | Natural is positional: each key does what the CoCo key in that place does, so SHIFT-2 is a quote mark. Modern is by character: you get the symbol printed on the key. |
| Display | HDMI TV / PC MONITOR (DVI) | PC MONITOR is for a computer monitor, 1920x1080 or anything else, with the sound on the headphone jack. It sends plain DVI -- no data islands, so no HDMI sound and no InfoFrame -- and **640x480** at 60 Hz instead of 720x480, because 640x480 is the one mode HDMI obliges every display to accept and plenty of monitors turn 720x480 away as a television mode. The 40 pixels taken off each side are border; the monitor scales the rest to its panel. See ASPECT for the shape. It is also the setting for a TV that will not take the data islands. S2 held for 1.5 s steps this and the video standard together, for recovering a display showing nothing. Settings bit 13. |
| HDMI audio | ON / OFF | OFF silences the sound sent to the display and nothing else: the output stays HDMI, so the aspect ratio still reaches the television, and the headphone jack keeps playing. The audio packets keep flowing with zero in them rather than stopping, so the display sees a quiet stream, not a format change. On a PC MONITOR there is no HDMI audio to mute and the row says `(USE JACK)`. Settings bit 6. |

Five rows have been taken out: **test tone**, **tape monitor**, **sound
smoothing**, **1-bit sound loads DAC** and **sound model**. The first two were
features; the last three were there to tell a modelling artefact from a bug
while the sound was still wrong, and the sound is right. The audio path now
simply does what they defaulted to: the measured analogue model, the single-bit
line's real loading, and all three poles of the pre-decimation filter. Their
bits in the settings word are held at zero rather than reused, so an existing
`COCO2.CFG` keeps its meaning and the file's magic does not change -- with one
exception: bit 6, the tape monitor's, is now HDMI AUDIO. It was chosen because
the card in use had it clear while bit 12 was set, so the upgrade did not come
up with the sound muted.

Persistence works by rewriting `COCO2.CFG`'s first sector where it already
lies, so neither the FAT nor the directory entry changes. That was once the
whole story, and the file had to exist first or every save was silently dropped.
It no longer does: if `COCO2.CFG` is missing, the first save **creates** it —
one cluster, a FAT chain, a directory entry in the end-of-directory slot found
during the power-up scan — and then saves into it. `mkcartsd.sh` still makes
one, and a card that has never seen this machine now works the same way.

The keyboard layout is applied on the bridge, not in the FPGA: it sends
both matrices every refresh and the FPGA picks. A bridge running the older
firmware only sends the natural one, and the setting quietly has no effect
rather than breaking the keyboard — but update the bridge to get the choice.

### The card's state

The menu used to carry a status row of card and disk readings --
`SD:x ER:x CE:xx N:xx DOS:y`, the mounted image's name and `DK:` mapped sectors.
They were troubleshooting aids, and the row was removed on 2026-10-01 along
with the block-CRC failure counter that fed `CE:`. `sd_store` still keeps its
stage and error code (`status`, `err`) -- the stage decides when settings are
applied at power-up. What a user needs still shows: a refused mount says
`LOAD A DISK ROM FIRST`, a settings file that cannot be read says
`COCO2.CFG UNREADABLE - CHECK THE CARD`, and a card that cannot be read leaves
the lists `(EMPTY)`. There is no other card-failure message, so a card problem
beyond that is diagnosed on the PC side. The stage and error codes, if they are
ever needed again, are
listed in `src/sd/sd_store.v` (`ST_*`, `E_*`); the last source with the row is
`coco2-backup/menu_overlay_20261001_pre_statrow_removal.v`.

## Wiring

| Signal | Pin |
|---|---|
| 27 MHz clock | 4 (**LVCMOS18** — bank 7 is locked to 1.8 V by the embedded SDRAM) |
| S1 / S2 buttons (on-board) | 88 / 87 |
| Panel RESET switch (SW1, J4 in parallel) | 49 (right header, 12th) |
| HDMI clock ± | 33, 34 |
| HDMI D0/D1/D2 ± | 35,36 / 37,38 / 39,40 |
| microSD CS/MOSI/CLK/MISO | 81 / 82 / 83 / 84 |
| Keyboard bridge serial in | 31 (Pico GP0 pin 1, or Pi GPIO14 / header pin 8) |
| Joystick ADC CS/CLK/DIN/DOUT | 73 / 74 / 75 / 77 |
| Joystick fire right / left | 51 / 48 |
| 1-bit audio | 86 |
| LEDs | 15–20 |

**Pins 80 and 85 appear on the headers but are shared with the microSD slot** —
leave both alone. Pin 69 is not on a header at all; it goes to the on-board
debugger.

### Finding a pin on the board

The Tang Nano 20K has two 20-pin headers. Reading each from the top (the USB-C
end):

**Left header:** 73, 74, 75, 85, 77, 15, 16, 27, 28, 25, 26, 29, 30, **31**,
17, 20, 19, 18, 3V3, GND

**Right header:** 5V, GND, 76, 80, 42, 41, 56, 54, 51, 48, 55, **49**, **86**,
79, GND, 3V3, 72, 71, 53, 52

So the bridge's serial input is **pin 31, fourteenth down the left header**,
with a ground at the bottom of that same header, and the panel switch is on
**pin 49** with the nearest ground three positions further down the right.

Two pins were tried for a second switch and neither responded. **55** is
`SSPI_CS_N/D0`, a dual-purpose configuration pin that Gowin leaves in its
configuration function unless the bitstream explicitly releases it, so it reads
as a dead input; **79** is an ordinary I/O and did not work either. Check a
pin's dual function in `impl/pnr/coco2.pin.html` before choosing it.

### Panel switch

One tactile switch, wired between **pin 49** and any ground pin — nothing else
is needed, because the pin uses the FPGA's internal pull-up. Pin 49 is the
right header's 12th position from the USB-C end, and the nearest ground is the
15th.

| Action | |
|---|---|
| tap | warm reset |
| **hold one second** | cold start |

That is what a real CoCo's single reset button does: it is a warm start, and
the machine only cold-starts when the warm-start flag at `$0071` fails its
check — which is why the folk remedy for a wedged machine was pressing reset
twice. Holding fires the cold start the moment the second elapses rather than
on release, so the machine going dead under your thumb is the feedback that it
worked.

There is no second switch and no soft power; see the pin note above for why.

The audio page carries a `B` field showing this switch as the FPGA sees it,
debounced — hold it and the character changes. If it does not, the switch is
not reaching the pin and no amount of logic will help.

LEDs, active low, most significant first: PLL lock, CoCo running, menu open,
keyboard bridge alive, S2 seen, S1 seen.

---

## How it is put together

### One clock domain

The 27 MHz crystal feeds an rPLL that makes the 135 MHz TMDS serial clock;
`CLKDIV` divides that back down to the 27 MHz pixel clock, so the pixel clock
and the serialiser are phase-aligned by construction.

**The whole machine runs on that pixel clock.** The 6809's E clock is
27 MHz / 30 = 0.900 MHz against a real NTSC CoCo 2's 0.894886 MHz — 0.57% fast,
which is less than the spread between real machines and about 10 cents of
pitch error in generated sound. In exchange, the VDG is genlocked to the HDMI
raster: there is no tearing and not a single clock-domain crossing between the
CPU, the SAM, the PIAs and the video output. The only crossings in the design
are the USB keyboard's, which is a two-flop synchroniser on a signal that
changes at human speed.

720x480p was chosen because its pixel clock *is* the crystal frequency — no PLL
error at all — and because 480p is universally accepted by HDMI sinks.

### Video geometry

720 HDMI pixels = 360 VDG pixels and 480 HDMI lines = 240 VDG lines, so the
VDG's 256x192 active area is drawn at exactly 2x into 512x384, centred, with
the rest painted as border. Two HDMI lines per VDG scanline also gives the
15.734 kHz horizontal sync that PIA0 CA1 expects, for free.

The VDG fetch is a two-stage pipeline — RAM byte at +1 clock, character
generator byte at +2 — with the pixel-select index delayed by the same amount,
so alpha and graphics stay aligned without special-casing byte boundaries.

### Things that bit, so they are written down

- **GowinSynthesis will not infer a 64 KB dual-port array.** It falls back to
  flip-flops and dies with `The number(524288) of DFF used to infer "mem"
  exceeds the resource limit`. `syn_ramstyle = "block_ram"` does not help. The
  32 BSRAM blocks are instantiated by hand in `src/mem/coco_memory.v`, which
  also pins the read latency the VDG pipeline depends on.
- **`initial` loops are unrolled with a 2000-iteration limit**, so a 65536-entry
  RAM clear will not compile. BSRAM comes up zeroed anyway.
- **E and Q must be constrained.** The 6809 core uses them as edge clocks. Left
  unconstrained they default to 100 MHz and produce over a thousand phantom
  setup violations. They also need `syn_keep`, or synthesis flattens the names
  away and the SDC cannot attach to them.
- **`usb_hid_host` needed two SystemVerilog array declarations converted** to
  Verilog-2001 ranges, because the 6809 core requires Verilog-2001 mode.
- **Pins 52, 54 and 56 need `set_option -use_sspi_as_gpio 1`.** They are on the
  headers but Gowin reserves them as configuration pins and refuses to place
  anything there until that option is set.
- **Registers that rely only on a declaration initialiser can come up wrong.**
  An `audio_en` latch built that way came up disabled and silently suppressed
  every HDMI data island -- audio samples were being generated correctly and
  thrown away. Anything that gates a whole feature needs a real reset.
- **The audio subpacket's status bits go in byte 6, not mixed into the
  samples.** HDMI 1.4 Table 5-13 packs a subpacket as SB0-2 = left, SB3-5 =
  right, SB6 = `PR CR UR VR PL CL UL VL`. Until 20260929.04b `hdmi_tx` put the
  left channel's P/C/U/V bits between the two samples, which shifted the right
  sample by four bits and broke the IEC 60958 parity on every other subframe.
  The headphone jack never saw it; HDMI sound was "poppy" whenever sound
  played. `tools/hdmi_audio_check.py` is a software HDMI sink that decodes the
  TMDS stream from simulation (TERC4, BCH ECC, parity, the 192-frame channel
  status block) and is how it was found; run it after any change to the
  data islands. Board-confirmed 2026-09-30.
- **Pins 80 and 85 appear on the headers but are wired to the microSD slot**,
  and pin 69 is not on a header at all -- it goes to the on-board debugger.

---

## Layout

```
src/coco2_top.v          top level, clocking, bus mux
src/cpu/                 mc6809i.v and friends (Greg Miller)
src/io/sam.v             MC6883 SAM
src/io/pia6821.v         MC6821 PIA
src/io/fdc1793.v         WD1793 floppy controller, read side
src/io/menu.v            menu controller: folders, settings, actions
src/io/kbd_bridge.v      serial keyboard link, both layouts
src/io/coco_joystick.v   DAC/comparator joystick model
src/sd/sd_spi.v          byte-level SPI for the card
src/sd/sd_store.v        FAT32 catalogue, image loader, disk server, settings
src/video/mc6847.v       VDG
src/video/menu_overlay.v menu, composited into the pixel stream
src/video/video_timing.v NTSC/PAL raster
src/video/hdmi_tx.v      TMDS + audio data islands
src/mem/coco_memory.v    64 KB RAM, BASIC ROM, character generator
tools/mkcartsd.sh        lay out an SD card
tools/rom2hex.py         ROM image -> $readmemh
tools/gen_charrom.py     MC6847/T1 character generator (--preview to eyeball it)
tools/flash.sh           programming helper
tools/make_firmware.py   packs the build into release/coco2nano-firmware-<version>.zip
tools/pico/              USB keyboard bridge, Raspberry Pi Pico
```

## Licence

This project is released under the **GNU General Public License v3.0** -- see
`LICENSE`. The third-party parts below keep their own licences, all of which
are compatible with GPLv3.

## Third-party code

| Component | Author | Licence |
|---|---|---|
| `src/cpu/mc6809*.v` | Greg Miller | BSD 3-clause (see `docs/LICENSE.mc6809.md`) |
| `src/io/usb_hid_host*` | nand2mario | Apache-2.0 (see `docs/LICENSE.usb_hid_host`) |

The audio gain and offset tables in `src/sound/coco_audio.v` are voltages
measured on real hardware by Ciaran Anscomb for XRoar (`src/sound.c`). They are
measurements rather than code, used here as reference data.

The CoCo ROM images are Tandy's and are not redistributable. None is in this
repository or in the bitstream: the machine reads them from `/ROMS` on the SD
card at run time.

## Four disk drives

RS-DOS addresses four drives and the WD1793 has always decoded all four out of
DSKREG -- only the card side stopped at drive 0. The DISKS folder now carries a
**DRIVE** row: step it to 0-3, then choose an image, and it mounts there. The
row shows whether that drive already holds something, and EJECT acts on the
drive the row is pointing at, with `IN 0123 ****` underneath saying which are
occupied.

**One sector map, rebuilt on demand.** `dsk_lba` is 512 x 32 bits of block RAM
and the device has 46 blocks with all 46 in use, so a second map does not exist
to be had, let alone three. A drive is therefore a catalogue index and a
"holds something" bit, and a request for a drive whose map is not resident
rebuilds it by walking the cluster chain again.

That is cheaper than it sounds. A 161 KB image on a card with 4 KB clusters is
40 clusters, and all 40 FAT entries sit in one 512-byte FAT sector, so a switch
costs a handful of card reads. The worst case is BACKUP, which alternates
drives every sector and pays it 630 times -- a sector read RS-DOS already waits
milliseconds for is not made qualitatively slower by two more.

The ordering detail that matters: the remap is tested **before** the branch
that serves a waiting sector. H_IDLE answers a pending sector first, because
RS-DOS sits in a BUSY poll while it waits -- so a remap checked after that
branch would never run, and every access to drives 1-3 would come back as an
error read off drive 0's map.

## Blank disks, and DSKINI

`blank_disks/BLANK0.DSK` to `BLANK3.DSK` are ready to use: copy them into
`/DISKS` on the card and mount one. They are 161280 bytes of `$FF`, which is
35 tracks x 18 sectors x 256 bytes with every granule free and every directory
entry marked never-used -- a blank RS-DOS disk needs nothing else. Verified in
`sim/coco_tb.py`: `DIR` returns OK on an empty listing, `SAVE"HI"` writes
(17,3), (17,2), (16,1) and `DIR` then lists `HI BAS`.

**DSKINI works now too.** It could not before: the controller answered the
WD1793's write-track command with WRITE PROTECT, so the format never started.
A `.DSK` holds sector data and nothing else -- no gaps, no address marks, no
CRCs -- so a track image has nothing in it worth storing, and the right answer
is to take the stream and discard it.

What the byte count had to be was measured, not guessed. `tools/dskini_trace.py`
runs the real DECB against the real 6809 and shows the format loop is
unconditional and leaves only by NMI: with INTRQ withheld it issues **one**
write-track on track 0 and stalls there for ever. So the controller chooses
when a track ends, and any count does -- 1 and 256 both format all 35 tracks
and come back OK, verify pass included. 256 is the one used, because it makes
`wr_idx` wrap exactly as it does for a sector write and shares that path.

**DSKINI does not erase anything.** The sectors keep whatever the image already
held, so it turns a blank file into a usable blank disk and re-initialises the
directory, but it will not blank a used one. Erasing would mean writing $FF
over all 630 sectors from the controller, which is a separate job.

## The BASIC ROM comes off the card

The CoCo's operating system is Color BASIC and Extended Color BASIC, and they
belong to Microsoft and Tandy. So **this project ships neither**, and from
build 260920.02a the bitstream does not carry them either: `src/mem/rom_basic.hex`
is 16 KB of zeros, generated by `tools/rom2hex.py --blank`, and the `make roms`
rule takes no ROM file and needs none.

### What it needs

The least is **Color BASIC, 8 KB**. With Extended Color BASIC beside it you get
the full machine. Both are ordinary files in `/ROMS`.

The catch is that **an 8 KB file in `/ROMS` can be three different things** —
Color BASIC, the Extended half, or a cartridge ROM like an 8 KB DECB — and
they belong at `$A000`, `$8000` and `$C000`. Nothing about the name or the
size tells them apart, so the machine reads them, using the same two marks the
CoCo itself uses:

| | what says so | where it goes |
|---|---|---|
| **Color BASIC** | its last two bytes are the 6809 RESET vector, pointing into `$A000-$BFFF` — `$A027` in `bas13.rom` | `$A000` |
| **Extended BASIC** | it begins `EX`, which is how Color BASIC recognises it | `$8000` |
| **a lone Extended half, by name** | `EXT…` in `/ROMS`, when the machine has ended up with a Color BASIC and an empty `$8000` | fetched in at `$8000` |
| **a cartridge ROM** | neither — an 8 KB DECB begins `DK` and ends in ordinary code | `$C000`, as it always has |
| **16 KB or bigger** | by size: it is both halves | `$8000-$BFFF` |

Those marks are read as the file streams off the card, which is after it has
been written somewhere. So an 8 KB file goes into the cartridge window first,
exactly as it always did, and **if it turns out to be part of a BASIC it is
loaded a second time into the half it belongs in**. That second pass is what
makes picking any of them off the CUSTOM ROM list do the right thing, and it is
why a DECB is still a cartridge no matter how it is reached.

### Which one it starts on

Only `/ROMS` is read for any of this. `/CUSTOM` is scanned after it and
catalogued, but nothing in it is a candidate.

1. **The BASIC goes in first**: the best candidate in `/ROMS`, ranked — a file
   named **COCOBAS** first (that is what the SD card tool writes stock BASIC
   as), then anything **16 KB or bigger**, then anything **8 KB or bigger**
   *that the scan has not already identified as something else*.

   That last clause is the whole of it on a hand-copied card. `bas13.rom`,
   `disk11.rom` and `extbas11.rom` are all 8 KB and all rank the same, so the
   **first one in the directory** used to win — and on a card that listed
   `disk11.rom` first the machine loaded a cartridge as its operating system,
   got no BASIC and came up on the menu. The Extended half announces itself by
   its `EXT…` name and the disk ROM by its `D…` name, so eliminating those two
   leaves exactly one candidate whatever order the card lists them in.
2. **Then the card's own disk ROM on top of it**, if there is one: an 8 KB file
   in `/ROMS` whose name begins `D`, which covers `DECB11.ROM` and
   `DISK11.ROM` and excludes the two BASIC halves. Nothing has to be chosen;
   a card with a disk ROM on it is a machine with drives.

   This is deliberately second: what goes on top is an 8 KB DECB, which is a
   cartridge and not an operating system, and a machine with a disk ROM and no
   BASIC under it is no machine at all.
3. **The two halves find each other.** If what loads is **Extended BASIC** —
   it said `EX` and had no reset vector — the card is asked for a Color BASIC
   to go under it at `$A000`. And the other way round: if a **Color BASIC**
   lands at `$A000` with `$8000` still empty, the card is asked for a file in
   `/ROMS` whose name begins **`EXT`**, and that one has to say `EX` before it
   is believed.

   That second direction matters more than it sounds. A card holding
   `bas13.rom`, `extbas11.rom` and `disk11.rom` as three separate files would
   otherwise come up on Color BASIC alone — and **Disk BASIC is an extension
   *of* Extended BASIC**, so loading `disk11.rom` on top of that does nothing
   visible and the machine drops back to plain Color BASIC. Joining the halves
   into one 16 KB `COCOBAS.ROM`, which the SD card tool does, avoids the
   question entirely; the `EXT` rule is what makes a hand-copied card work
   too.

So, in full, what three files in `/ROMS` get you:

| on the card | what comes up |
|---|---|
| `BAS13` + `EXTBAS11` + `DECB11` | Extended Color BASIC with drives |
| `BAS13` + `EXTBAS11` | Extended Color BASIC |
| `BAS13` | Color BASIC |

with nothing chosen on any of them, and in any directory order. Cartridges out
of `/CARTS` load over the top and play as they always did; the ROM row, a
reset or a power cycle puts the disk ROM back.

**Nothing is remembered.** There is no boot ROM. Bytes 10-13 of `COCO2.CFG`,
which used to hold a chosen ROM's first cluster, are written as zero and never
read, and a card that still has a value there from an older build is ignored.
Every power-up rebuilds the machine from `/ROMS`, so it comes back identical
every time.

That is a deliberate trade, and the thing it gives up is worth naming: **a
custom ROM does not survive a power cycle.** Pick an HDB-DOS off **LOAD CUSTOM
ROM** and it runs until the machine is switched off, then the card's own
machine comes back. What it buys is that no saved choice can be wrong — three
separate faults in a row came from one being stale, pointing at a moved file,
or being half of the BASIC and quietly keeping the disk ROM out.

### With no BASIC at all

**The machine does not start.** The CPU is held in reset — not let loose on an
empty window, where it would take `$0000` as its reset vector and run whatever
the RAM powered up holding — and the menu opens itself on the **CUSTOM ROM**
list with `THERE IS NO BASIC ROM -- CUSTOM ROM` on the message row. The menu is
drawn by the FPGA and does not need the CPU, so it works with no operating
system at all: put a ROM on the card, and either reset or pick it from that
list. **The moment a ROM is loaded the menu takes itself away again** and the
machine runs.

That is the only time it appears by itself. **A machine that finds its ROM
boots straight into it and never shows the menu at all** — the two-second
guard that stops a keystroke landing in a menu nobody asked for also outlasts
any card's attempt to produce a ROM, so there is no flash of it on the way
past. `sim/rtl/tb_menu_open.v` checks exactly that, both ways round.

The one-line version: **drop a Color BASIC into `/ROMS` and it works.** The
[SD card tool](coco2_sdcard/README.md) does it for you — give it your
`bas13.rom`, with or without `extbas11.rom`, and it writes `/ROMS/COCOBAS.ROM`
— and it warns you in red if a card would end up with nothing that can start.

`tools/basic_rom_sim.py` proves all of this on the real `sd_store.v` against
real FAT32 cards (`sim/rtl/tb_basic.v`) — twenty-odd arrangements, including
**a card with `BAS13.ROM`, `DISK11.ROM` and `EXTBAS11.ROM` side by side** in
all three directory orders, each of the three picked off the CUSTOM ROM list
in turn, an old `COCO2.CFG` naming each of them in turn to prove it is
ignored, and four choices with two power cycles each to show the machine comes
back identical. What the 6809 would read out of both halves of the window and
out of `$C000` is checked every time, along with `COCO2.CFG`'s bytes as the
machine left them.

**It uses your own ROM images when it can find them** — `roms/bas13.rom`,
`disk11.rom` and `extbas11.rom`, or the same three in `roms/Backup/` — and
falls back to stand-ins otherwise. That matters: only a real `disk11.rom`
carries the `DISK EXTENDED` banner that decides whether the cartridge is kept,
and a stand-in without it passes every byte check while the machine quietly
drops the disk ROM.

The character generator is a different matter and stays in the bitstream: its
glyphs are drawn by `tools/gen_charrom.py`, not copied out of a ROM image.

## What happens at power-up

Nothing opens the menu for the first two seconds after reset. The machine is
supposed to come up on BASIC, and a menu nobody asked for is worse than a
missing one: every keystroke meant for BASIC goes into it instead. Press F12
when you want it.

Two seconds rather than one, because S2's long-hold is 1.5 s. A guard shorter
than that would swallow the press that opens the menu and still let the hold
through -- which steps the video standard at every power-up, and is the one
failure mode here that loses a setting rather than just showing a panel.

### Where the boot time goes

Measured 2026-09-20, and shortened 2026-09-26 (build 20260926.01b on):

| | before | now |
|---|---|---|
| Loading the bitstream out of the board's SPI flash | about 2.9 s | **about 0.3 s** |
| Starting the card, reading `COCO2.CFG`, loading the ROMs | a few hundred ms | the same |
| Color BASIC starting, to the `OK` prompt (from 20261001.06b) | 1.32 s | **about 0.69 s** |
| The display deciding it has a signal | its own, usually about a second | the same |

The first line was nearly all of it, and none of it is this design running:
the GW2AR-18 has no internal configuration flash, so at every power-up the
part reads **7,259,344 bits** out of the board's SPI flash, at the rate
written into the bitstream header, and only then does any of this RTL exist.
At the default 2.5 MHz that is 2.9 s. `build.tcl` now asks for **25 MHz**
(`set_option -loading_rate 25.000`), and the header of `impl/pnr/coco2.fs`
says `//LoadingRate: 25.000MHz`: 0.29 s.

This README used to say the rate could not be set. It can; the probe that
said otherwise tried `set_option -loading_rate 1`, which is refused for its
VALUE, and took that for the option not existing. The values Gowin accepts
are listed in the IDE's `data/device/LoadingRate.csv` -- for GW2AR-18C, 250
MHz divided by 4 to 100, i.e. 62.500, 41.667, 31.250, **25.000** ... 2.500 --
and a probe with a real one is accepted at once.

25 rather than 62.5 because this is the one clock on the board that nothing
else exercises: a flash that cannot keep up does not give a slow boot, it
gives none. If a board ever fails to start from power-up after this, JTAG
still works -- `make flash` writes the flash through the FPGA -- so put the
old rate back in `build.tcl` and flash again.

Compression, the other lever, still does nothing: `set_option -bit_compress 1`
is in `build.tcl` and recorded (`impl/pnr/device.cfg` says `set compress =
true`), but the stream comes out the same size with `Compress: OFF` in its
header. That is not the option failing -- the same option on a one-counter
design for this device gives `Compress: ON` and 3,121,976 bits, 57% smaller.
Gowin's compression drops repeated frames, and at 98% of the CLS with all 46
BSRAM blocks carrying ROM there are none to drop. Emptying the BASIC window
(260920.02a) did not change that either.

The card side is not worth optimising by comparison. Against a simulated card
`sd_store` reads the settings 3.9 ms after reset, finishes the catalogue at
8.0 ms and has a 16 KB ROM in memory by 19.6 ms, 27 sectors in all. On
the board the card's own power-up (CMD0, then ACMD41 until it answers) is
longer than everything the FPGA does with it.

**The boot turbo (20261001.06b).** The table used to leave out the CoCo's own
start-up, and it was the largest line left: `sim/coco_tb.py`, running the real
ROMs, takes **1.32 s** from reset to `OK`, and **92% of it is one loop** --
Color BASIC's memory-size test at `$A084-$A091`, which writes, complements and
compares every byte of RAM at 0.89 MHz. A real CoCo 2 spends the same second
there. So `coco2_top` forces the SAM's R1 rate, the double speed SETTINGS >
SPEED POKE already uses, from the moment the CPU leaves reset until Color
BASIC's own start-up is over: the first opcode fetched outside `$A000-$BFFF`
(Extended BASIC's set-up at `$8002`, a disk ROM's warm start, a cartridge), the
first read of PIA0 port A (`$FF00`, the keyboard -- on a Color-BASIC-only
machine that is the prompt), or three seconds. 1,119,607 of the boot's
1,180,000 cycles fall inside it, so `OK` arrives about 0.63 s sooner.
Everything a program could time -- tape, sound, a cartridge, Extended and Disk
BASIC's set-up -- still runs at the normal rate, and the tape motor drops it
like the speed poke. The reset sequence's own vector fetch from `$FFFE` looks
like an outside fetch, so outside fetches only count once an instruction has
been fetched inside Color BASIC, and `$FF00-$FFFF` never does; without that the
turbo ended at the first instruction, which the RTL probe showed.

### F1, F2, F3, F4, Tab -- and the modifier keys

Straight to CARTS, DISKS, TAPES and SETTINGS, from anywhere -- closed, or
already somewhere else in the menu. Pressing F2 three rows into CARTS goes to
DISKS rather than being swallowed as a navigation key.

| | | |
|---|---|---|
| CARTS | `F1` | left `Ctrl` |
| DISKS | `F2` | the `Super` key (either) |
| TAPES | `F3` | left `Alt` |
| SETTINGS | `F4` | `Tab`, COCO NATURAL layout only |

The second column was added on 2026-09-20 because a modifier key is easier to
find by touch than a function key. **Ctrl, Alt, Super and Tab are not CoCo
keys**: the matrix has no such thing, the bridge has never read them, and the
only modifier it does read is Shift. So nothing is taken away from the machine
underneath. Right `Alt` is the one left out on purpose -- on a European layout
AltGr types symbols, and those keystrokes belong to the machine. Right `Ctrl`
is free too, if you ever want a fourth.

They travel in the same `0xA8` frame as the volume keys, on bits 3 to 6, so
**the Pico needs its `.uf2` reflashing** for them to do anything.

**Tab in the PC MODERN layout is the right arrow** (2026-09-26, at the user's
request) -- the CoCo's own tab, which moves the line editor's cursor on a
space. The Pico cannot know the layout, since both matrices go out and the
FPGA picks, so Tab has its own bit, 7, and `coco2_top` passes it to the menu
only when `settings[5]` is the natural layout. F4 was added on bit 6 so
SETTINGS keeps a key in both.
`tools/pico/run_tests.sh` checks the tables on the host, including that a
shifted letter still sends no shortcut.

### HARD RESET is a reboot now

It used to clear the cold-start flag at $0071 and nothing else -- which is
exactly the condition under which the ROM looks at $C000 for "DK", so a
cartridge that was loaded autostarted again and there was no way back except
the BASIC row. It now also forgets the cartridge, ejects every drive and takes
the tape off, so the cold start finds an empty machine.

It then reloads the card's disk ROM, because a power cycle would: without
that, HARD RESET on a DECB machine dropped you into bare BASIC with no drive.

### Settings that did not stick

**Fixed, and left here because the symptom was so misleading.** `sd_store`
saves by rewriting `COCO2.CFG`'s first sector where it already lies, and it
could not **create** the file -- so a card without one silently dropped every
save, the video standard included, while the menu said "SETTINGS SAVED TO
COCO2.CFG" either way. That is the one message that could send you looking for
a bug in the setting instead of at the card.

The FPGA has had a FAT32 writer since (see [Creating a file on the
card](#creating-a-file-on-the-card)), so the first save now **makes** the file
-- one cluster, a FAT chain and a directory entry -- and the menu says
`MAKING COCO2.CFG ON THE CARD` while it does. A card that has never seen this
machine keeps its settings like any other.

## Dragonfire's colours

Dragonfire came up in the wrong colour mode and flicked to the right one for an
instant whenever BREAK was held. Both halves were the same cause, and it was a
fix of mine that did it.

A CoCo has four colours in a graphics mode and the colour-set bit picks WHICH
four. There are two quite different tricks played with that:

- **Line rate.** Flip CSS once per scanline and a television averages adjacent
  lines: eight colours instead of four. HDMI reproduces each line exactly, so
  that comes out as hard horizontal stripes -- which is why `mc6847.v` detects
  it and averages the two palettes.
- **Mid line.** Flip CSS several times *within* a scanline and the line is split
  into horizontal runs, each in its own palette. That is exact, a television
  shows it as written, and the right thing to do is nothing.

Dragonfire does the second, and the detector was blending it. The measurement
that chose blending was real and still pointed the wrong way: averaged over a
frame the game changes CSS 18282 times a second, or 1.16 per scanline, which
reads exactly like line-rate alternation. `tools/video_trace.py` puts **19865 of
19999 consecutive changes less than one scanline apart** -- bursts of three or
four flips inside a single line, separated by idle gaps of 22 and 153 lines. The
gaps are what drag the average down to 1.16.

Blended, the split collapsed to one averaged palette over the whole picture.
It came right for an instant on BREAK because the game stops writing CSS while
the key is down, the detector went quiet, and the real palette came back.

The detector now needs both halves: alternation at line rate, **and** no second
CSS change inside a scanline in the last few lines. Once per line is once per
line however it is phased, so a second change within one line cannot be
produced by the trick that wants blending.

`tools/video_trace.py` also turned up two things worth knowing on their own:
Dragonfire uses `SYNC` -- which `mc6809i.v` does implement, and the MC6809
Python package does not -- and it runs in CG6 with the SAM at V=6 and base
$1000 throughout.

## A headphone jack on the PCB

`hardware/joystick_board` now carries the filter and the socket on its east
edge: R10/R11 220 Ω, C10 47 nF, C11 220 nF, C12 220 µF, R12 1 kΩ, J3. The refs
differ from `docs/headphones.md` because C1-C6 on that board are the ADC's
caps; the mapping is in `NETLIST.md`. Board is DRC-clean: 194 tracks, 13 vias,
0 violations, 0 unconnected.

**J3 is a real PJ-307 footprint** now — `footprints.pretty/PJ-307_Horizontal`,
drawn from the manufacturer's drilling plan in `parts/headphone_jack.png`. It
briefly carried a CUI SJ1-3533NG pattern because the KiCad library has no
PJ-307, which is a **3**-pin footprint under a **5**-pin part and would have
been a scrap board. Five 1.5 × 0.8 mm blade slots, five unnetted ⌀1.2 locating
holes, and three views of the drawing agreeing on the geometry independently.

Pin 1 is the sleeve and pins 2–5 all go to `PHONES`: the part bridges 2+3 and
4+5 internally, and this circuit ties tip to ring anyway because the source is
mono — so which pair is tip and which is ring stops mattering, which is the one
thing the drawing could not settle.

Still worth two minutes with calipers before ordering: the 10 mm pin span and
the 5 mm between the two terminal columns. And **C12 pad 1 is + and faces
R11/C11** — the only polarised part on the board.

The hum is a ground loop, not a layout fault: the Nano and the Pico each have
their own USB supply and their grounds are joined by the serial link. Plug both
into the same hub or charger and it goes. See `docs/headphones.md`.

## The printer

A CoCo has no printer port. The printer goes on the serial socket and Color
BASIC drives it a bit at a time from software: PIA1 PA1 (`$FF20` bit 1) is the
data line and PIA1 PB0 (`$FF22` bit 0) the printer's BUSY. `$A2BF`, which
`LLIST` and `PRINT #-2` both end up in, waits while BUSY, sends a mark, a start
bit, eight data bits LSB first and a stop bit -- **one `STB $FF20` per bit**,
with a delay loop between -- and waits while BUSY again.

So the machine has a printer of its own, and it costs no pins.

- **`src/io/printer_rx.v` counts writes, not time.** Each bit is exactly one
  write to `$FF20`, so it decodes at every baud rate BASIC can be POKEd to
  (`POKE 150`) and at either CPU speed, with no baud setting anywhere.
- **A start bit only counts after a BUSY poll.** `$FF20` is also the sound DAC.
  BASIC keeps bit 1 high in everything else it writes there (SOUND, PLAY, the
  cassette sine table, the joystick comparator all OR in 2), but a game playing
  samples need not, and random writes frame as characters: 12 out of 256 random
  bytes do in `tools/printer_basic_test.py`. What tells a real character
  apart is the read of `$FF22` one bit time before it, so the start bit has to
  come within 19 ms of one. With the gate, none of those 256 decode.
- **`sd_store.v` files each job as `/PRINTS/PRINTnn.TXT`.** A job is
  everything up to 2.5 s with nothing sent while BASIC was free to send. Time
  spent held on BUSY does not count, because opening a job on a full card can
  take longer than that. A job past 128 KB carries on in the next number. An LF
  goes in after every CR, because BASIC sends CR alone and its printers fed
  the paper themselves. An LF the program sent itself straight after one is
  dropped.
- **No `/PRINTS` folder, no printer.** Bytes are dropped and BUSY never rises,
  which is what an unplugged printer looks like. The SD card program makes the
  folder on every transfer, and copies the jobs off as text and as a PDF on
  green-bar paper in the VDG's own dot-matrix face (`coco2_sdcard/printout.py`).

### How a job reaches the card

It is NEW BLANK DISK's file-creation machinery ([Creating a file on the
card](#creating-a-file-on-the-card)), reordered so that **nothing on the card
changes until the job is over**:

1. The first byte opens the job: the FAT is *hunted* for 128 KB of contiguous
   free clusters, and the run is kept (`mk_first`, `mk_lba`). Nothing is
   written.
2. Bytes collect in `names[1536-2047]`, the half of the catalogue's block RAM
   that nothing used, and each full sector goes straight into the run. Block
   RAM is 46/46, and the shared sector buffer could not hold them: a program
   that reads a disk while it prints would have them overwritten by the next
   sector.
3. When the job goes quiet, a part-filled sector is written **where it is, not
   moved past**. If printing resumes before the job closes, the rest of that
   sector fills and it is written again.
4. Closing writes the chain for exactly the clusters used into every FAT copy,
   then the directory entry with the real size, then FSInfo, then re-scans.
   This is the creation tail, unchanged.

A power cut part way through a job leaves no trace: its sectors are in clusters
the FAT still calls free. Nothing else can allocate in the meantime, because NEW
BLANK DISK, the settings file and both renames (which share `mk_*`) wait for
the job to close. The CoCo is never held in reset for it, as it is for NEW
BLANK DISK. BASIC is held on BUSY instead, which it polls before and after
every character: up to about 25 ms for a sector, longer to open or close a job.

`/PRINTS` takes a new directory entry per job, so its slot does not stop at the
last entry of a sector as the other folders' do. It moves on to the first entry
of the next sector, when that is in the same (allocated, zeroed) cluster. The
directory is never extended, so it holds as many jobs as its clusters have
entries: over a thousand on a card formatted with 32 KB clusters.

### Tested

- `tools/printer_basic_test.py` runs the real Color BASIC in `sim/coco_tb.py`
  through a port of `printer_rx.v`:
  - `LLIST`, and `PRINT #-2` at 2400 baud at double speed and at `POKE 150,1`;
  - SOUND and random DAC writes, which decode as nothing;
  - EDTASM+ if `../cart/edtasm.ccc` is there. Its `H` (hardcopy) and the
    assembler's `/LP` listing both set DEVNUM to -2 and call BASIC's CHROUT
    through `[$A002]`, so they reach `$A2BF` like `LLIST`, and both decode
    exactly.
- `tools/printer_sim.py` runs `tb_printer.v`, the real `sd_store` against a
  FAT32 image made by `mkfs.vfat`, with free space cut into holes too small for
  a job:
  - a job with disk reads and a pause in the middle, byte for byte;
  - a 140000-byte job split into a 128 KB `PRINT05` and the rest in `PRINT06`;
  - NEW BLANK DISK asked for during a job, and made after it;
  - a card with no `/PRINTS`, where BASIC is never held;
  - `fsck.vfat` clean on both cards.

  The first run caught a real bug. Opening a job took longer than the quiet
  time, so the job "ended" while BASIC was held waiting for it, and the rest of
  the job went into a fresh sector after a part-filled one. That is why BUSY
  time no longer counts as quiet, and why a part-sector is rewritten in place.

## Creating a file on the card

Until now the card was read-only in structure. Settings were saved by rewriting
`COCO2.CFG`'s first sector where it already lay — no FAT and no directory
update, which is exactly why the file had to exist already. Everything the
machine could not do for itself reduced to one missing operation, and this is
it: **allocate clusters, chain them in the FAT, and publish a directory entry.**

Two things use it:

- **NEW BLANK DISK**, a row in the DISKS folder. Makes `NEW`*nn*`.DSK` in
  `/DISKS` — 161280 bytes of `$FF`, which is a blank RS-DOS disk needing no
  format — picks the first *nn* the folder does not already have, and re-scans
  the card so it appears in the list without a power cycle.
- **`COCO2.CFG`, created on demand.** A settings save with no file on the card
  used to be dropped on the floor, which is why nothing persisted on a fresh
  card and the video standard came back as the default every time. Now the
  first save makes the file. The machine restarts while it does, the same way
  it does for a mount.

### Deliberately simple, in three ways

Each one removes a class of state this design has nowhere to keep. BSRAM is
46/46 and CLS was already at 93%.

- **Contiguous clusters only.** A run of free entries is found in one forward
  pass of the FAT, so the chain is an ascending sequence and can be generated
  arithmetically instead of stored. A fragmented card is refused — the row says
  `NO ROOM ON CARD` — rather than half-served.
- **The directory slot is the end-of-directory entry**, noted as the power-up
  scan runs past it. That scan already reads every entry, so finding a slot
  costs no walking logic at all. A slot that is the last entry of its sector is
  skipped: writing a name there would leave no `$00` terminator behind it, and
  the next entry is in a sector that may not be allocated.
- **Data is a fill byte, not a payload.** The only content anything here needs
  to write is `$FF` or `$00`.

The FAT is written before the data and the directory entry last. A failure part
way then leaves clusters marked used that nothing points at — lost clusters,
which any chkdsk recovers. The other order leaves a directory entry pointing at
clusters the FAT still calls free, which is the kind of damage the next thing
the card is plugged into writes over.

### What testing it found

`tools/mkfile_test.py` ports the algorithm out of the RTL byte for byte, runs it
against a filesystem made by `mkfs.vfat`, and lets **`fsck.vfat`** judge the
result. That last part is the point: a model checked only against itself proves
nothing, and every failure mode here produces an image that looks fine to the
code that wrote it.

It found a real bug on the first run. Every chain, entry and byte of content was
correct, and `fsck.vfat` failed the volume anyway:

```
Free cluster summary wrong (65403 vs. really 65322)
```

FAT32 keeps a free-cluster count and a next-free hint in its **FSInfo** sector.
The specification calls both advisory — and `fsck` fails the volume over them,
and a host that mounts the card will decide to "repair" it. `$FFFFFFFF` in
either field is the specification's own "unknown, recompute it" value, and that
is the honest answer here: nothing in this design keeps a running total, so
decrementing a number that may already have been wrong would only look correct.
`H_MKFSIR`/`H_MKFSIW` write that, and the volume comes back clean.

The suite now covers `spc=8` (a 40-cluster chain inside one FAT sector),
`spc=1` (the same file as 315 clusters, spanning three), no cluster handed out
twice across three creations, contents read back **through the chain** rather
than through the contiguous run it happens to be, and a deliberately fragmented
card being refused.

### It cost more than it looked like it would

The first working version took the design from 93% of the CLS to **98%**, and
at 98% the router gives up: `DesRoute failed`, `PR0004: there are total 0
unrouted nets`. Roughly 2600 logic cells for something that is mostly a few
counters.

Almost all of it was arithmetic that did not need to be there:

- `(nsecs + spc - 1) >> spc_l2` — a 16-bit barrel shifter to work out how many
  clusters a file needs. Both sizes are fixed by what they are, so it is now a
  lookup: 512 bytes is one cluster, and 161280 bytes is 315 sectors, which is
  315/158/79/40/20/10/5/3 clusters for the eight legal cluster sizes.
- `2 + (data_secs >> spc_l2)` — a 32-bit barrel shifter for the volume's
  cluster count, used to bound-check every FAT entry as it streamed past. The
  bound is now checked **once**, on the run that was found, by borrowing the
  `clust_lba` multiply that already exists. That is as strong: the FAT's slack
  entries can only be reached after every real cluster has been passed, so if a
  real run exists it is found first.
- `mk_need << spc_l2` for the fill length. Counted as clusters and
  sectors-within-a-cluster instead, which needs neither multiply nor shift.

The moral is the one this project keeps relearning: on a part this full, an
expression is not free because it is one line.

### The diagnostic pages are gone

They were compiled out with a `DIAGS` parameter from the day the design
reached 98% CLS, because two builds at that occupancy behaved differently --
one routed, one died with `DesRoute failed` -- and a bitstream that works by
luck is what once put a screen of inverted `@` on the machine. On 2026-09-29
they were taken out of the source altogether, with every counter and debug
port that fed them. The last source with them is
`coco2-backup/rtl_20260929_pre_cartslice/`.

### Two things review caught that the test could not

`tools/mkfile_test.py` tests the *algorithm*. It cannot see the RTL's
surroundings, and two bugs lived there:

- **A creation resets the CoCo, so DECB's transfer flag has to be cleared.**
  It holds `busy` for up to a second — the same mechanism a mount uses to own
  port A of the RAM — which means the machine comes out of reset afterwards.
  `$0982` has to be zero going into the first disk operation after that or the
  NMI handler never ends its transfer loop. That is exactly why mounting exits
  through `H_MNTRST`, so a creation now exits through it too.
- **The tape comes off the deck.** A creation borrows `dbuf`, which *is* the
  tape's playback window, and appending to `/DISKS` shifts every tape and ROM
  catalogue index by one. The ROM index is re-derived from its cluster by the
  re-scan; the tape index is not, so a tape left mounted would have named the
  wrong file even if its buffer had survived.

## The DC-blocker preload was firing 344 times a second

The pop fix from the 12th preloads the DC blocker on every SNDEN edge, and the
note that came with it said a joystick scan never reaches it "because that
changes `src`, not `mux_en`". **That was wrong, and measurement is what showed
it.**

Downland drops SNDEN while it sweeps the DAC to read the stick — which is the
polite thing to do and exactly what the hardware wants — three times a frame.
`tools/sound_trace.py` counts **3306 SNDEN edges in 9.6 seconds, 344 a
second.** So in any game that reads a joystick, the preload was slamming the DC
accumulator to a new value in the middle of whatever note was playing.

It is now gated on the edge being **isolated**: no other SNDEN edge within
25 ms. BASIC's SOUND puts its two edges 320 ms apart (measured on the same
trace); a joystick mute lasts a few hundred microseconds.

**The pop fix is provably untouched.** `sound_model.c` gained the same gate as
mode bit 2, and on a `SOUND 128,5` trace mode 5 (gated) is byte-identical to
mode 1 (always): tail peak 7, tail rms 7.0, note rms 6883.9 for both.

## Two ways cartridge measurements went wrong

Worth writing down, because both produced confident wrong answers.

**A byte scan of a cart image says nothing about what it executes.** Searching
the cart folder for `FF D7` reported nine cartridges setting the SAM's R0 rate
bit, Canyon Climber and Dragonfire among them. Traced, their SAM registers are
`$2046` and `$2416` — **R0 clear in both.** The bytes were data. This is the
same trap as the `FF FF DF` padding that faked a P1 write during the 64K work,
and the fix is the same: run the cart and read the register, which
`tools/video_trace.py` now prints.

**A cartridge whose first two bytes are `DK` is an autostart cart and starts at
`$C002`.** The ROM's CART handler tests that signature and steps over it.
Entering at `$C000` executes `44 4B` — `LSRA`, then not an instruction at all —
so the machine is wrecked before the game's first byte. Downland is one of
these, which is why tracing it produced nothing at all: it was never running.
With the entry fixed it produces 28102 audio events in 9.6 s. Both trace tools
check the signature now.

Two things that look like failures and are not: a cart reporting zero
interrupts may simply run with them off (Canyon Climber opens with
`ORCC #$50`), and `screen_text()` renders `$400` as text whatever the VDG mode,
so a graphics cart looks like garbage there while working perfectly.

## MPU rate bits R0 and R1

`sam.v` implements them now, per the MC6883 reference: `turbo = R1 or (R0 and
not sel_ram)`. R1 doubles every cycle; R0 doubles only non-RAM cycles, because
on real hardware the DRAM is shared with the display fetch. This core would
corrupt nothing either way — the VDG has its own port — but the
address-dependent rule is kept because a flat doubling would run those
cartridges *faster* than a real machine rather than slower.

Done as a variable **step** on the existing phase counter rather than a second
divisor, so the E/Q waveform shape and the relationship to the bus write strobe
hold at both speeds. `e_falling` had to become the counter's wrap rather than
`phase == 29`: at double speed it reaches 28 and wraps without ever being 29,
so the write strobe would never fire and not one write would land.

**It is inert unless a cartridge asks.** With both bits clear, `turbo` is 0,
`cyc_end` reduces to exactly `phase == 29`, and the whole thing is bit-identical
to before. Which is just as well, because **no cartridge I have traced actually
sets them** — the nine candidates came from the byte scan above. It closes a
real fidelity gap and is not the cause of any current sound complaint.

## The aspect ratio was not the same twice, and the setting was innocent

The video standard, the aspect ratio and the HDMI/DVI choice all come off the
card, and the scan that reads them takes a few hundred milliseconds. So the
output came up on the **defaults** — NTSC, HDMI, 4:3 — and the mode then
changed underneath the display once the card had been read.

A display that has already locked and settled on an aspect from the first mode
it saw does not necessarily decide again. And in **DVI there is nothing to tell
it otherwise**: the aspect ratio lives in the AVI InfoFrame's PB2 field, the
AVI InfoFrame lives in a data island, and DVI mode sends no data islands at all
(`audio_en` gates `di_pre`, `di_guard`, `di_period` and `pkt_start` alike).
That is a protocol fact, not a gap in this design — there is no way to signal
picture aspect over DVI.

So the setting was persisting the whole time; the race was in front of it.
`hdmi_tx` is now held in reset until the settings are known, which stops the
OSER10 serialisers and with them the TMDS clock — the display sees no signal,
then exactly one mode, once.

Three ways out of the hold, and the last two matter as much as the first:

- the settings arrived (`set_valid`),
- the card scan finished and there were none to arrive (`sd_status == ST_RDY`),
- two seconds passed, for a card that is missing or unreadable.

Waiting on `set_valid` alone would leave a machine with no card dark for ever.

In practice the hold ends when the scan does, a few hundred milliseconds in —
which is inside the time a display takes to lock anyway, so nothing got slower.

### ...and it came back, because the deadline was co-equal with the answer

The aspect changed between power cycles again after all that, and the hold was
still the reason. The three exits above were **alternatives**: whichever
happened first released the picture, and the two-second timer was as good a
winner as the settings actually arriving.

Two seconds is enough for the directory scan. It is not reliably enough for
what comes before it. Card initialisation is the slow part: `ACMD41` is a poll,
the SD specification allows a card a full second to come ready, and a card
initialises **more slowly from cold than warm**. So a cold start could run out
of time before the settings landed — come up on the defaults, then switch —
while restarting the same machine warm made the deadline comfortably.

That is the shape of the report exactly: not a setting failing to persist, a
deadline failing to be met, and only sometimes. A setting that fails to persist
is wrong every time, which is much easier to find.

The timer is now eight seconds and no longer co-equal — it is a backstop behind
a third real answer:

| exit | when | how long |
|---|---|---|
| `set_valid` | the settings were read | normal case |
| `sd_status == ST_RDY` | scan finished, no `COCO2.CFG` to read | normal case |
| `sd_status == ST_ERR` | the card cannot be read, so nothing will arrive | microseconds |
| 8 s | a card present but wedged mid-scan | never, in practice |

The `ST_ERR` exit is what makes the long timer safe. With no card in the slot,
MISO's pull-up answers `CMD0` with `0xFF`, `sd_store` goes to `ST_ERR` almost
immediately, and the display lights straight away — it never waits out the
eight seconds. The only case that does is a card that answers and then stops
part way through, and waiting that out beats a display that never lights.

**On the bench this looks like a slightly longer black screen at a cold start
than at a warm one, and then one aspect, every time.** The black screen getting
*longer* on a cold boot is the fix working: that is the extra card-init time
that used to be spent showing the wrong mode.

## The board is production-checked

`hardware/joystick_board/check_pcb.py` runs inside the KiCad flatpak and
deliberately does **not** duplicate DRC. DRC is the authority on clearance,
shorts, hole spacing and connectivity, and it is independent of the generator.
What DRC cannot know is what was *intended*: it will pass a board happily with
a track to the wrong pin. So the check reads the finished `.kicad_pcb` back and
compares it against the net list `build_pcb.py` wrote out as it built.

It scraped that net list out of the source with a regex first, which cannot
work — `GND` is assembled with list comprehensions, so the scrape saw a
fraction of it and reported two dozen failures on a board that was correct. A
check that cries wolf is worse than no check, so the generator now dumps
`netlist.json` and the checker reads data.

Current state, REV 2: the joystick sockets' pin swap (2026-09-26, confirmed on
a breadboard 2026-09-27) and one M3 mounting hole on the centre line, 100 x 55 mm:

```
19 nets, 219 tracks, 22 vias
net parity            OK          board matches netlist.json exactly
unconnected items     0           nothing broken
DRC                   0 violations, 0 unconnected
ignored checks        no clearance or connectivity rule among them
smallest drill        0.800 mm    (the jack's blade slots)
thinnest annular ring 0.300 mm    (U2.1)
narrowest track       0.300 mm
smallest via          0.400 mm drill / 0.800 mm pad
hole to board edge    0.45 mm     (J3's forward locating hole)
zones                 2, both filled
```

Cross-checked against the drill files independently: 140 round plated pads +
1 mounting hole + 22 vias = **163 coordinate hits** in the PTH file, and **5** in the NPTH file, which is
exactly the five PJ-307 locating holes. The five blade slots are `G85` routed
slots on a 0.800 mm tool with 0.70 mm of travel — 1.5 × 0.8 mm, as the drawing
specifies. A drill file that had turned those into round 0.8 mm holes would not
accept the pins, and nothing else in the flow would have said so.

Every one of those limits has better than twice the margin a typical fab asks
for, and the tightest number on the board is the 0.45 mm of material beside
J3's forward locating hole — a consequence of standing the jack on the edge,
and still above the 0.25–0.4 mm usually wanted.

## The Pico is powered from the Nano now

`PICO_5V`: Nano pad 21 (5 V) to Pico pad 40 (VBUS). 33 mm of 0.3 mm track,
mostly on the back layer along the south edge under both modules — about 55 mΩ,
so 27 mV at half an amp against a 1.7 A capability.

**VBUS, not VSYS**, and `tools/pico/README.md` says why: the keyboard plugs
into the Pico's micro-USB through an OTG adapter, and on a stock Pico pin 40 is
wired straight to that socket's VBUS. VSYS would run the Pico and feed the
keyboard nothing. No series diode either — nothing else drives VBUS, since the
OTG keyboard is a load and not a source.

That also settles the headphone hum without a layout change: one
mains-referenced supply on the board instead of two, so the ground loop the
audio return was sitting in is gone.

Two things I had written here before were wrong, and both would have left you
with no keyboard: that the feed should go to VSYS through a Schottky, and that
the Pico's micro-USB should be left unplugged. That socket is the keyboard.

**To reflash the Pico, lift it out of its socket.** Neither module is soldered.
Plugging the Pico's micro-USB into a PC while the board is powered would put
the PC's VBUS straight onto the Nano's 5 V rail.

Routing note: `PICO_5V` has to get round the Pico entirely, since Nano pad 21
is on the Nano's west row and Pico pad 40 is on the Pico's west row. Placed
second in the order it routed and took `ADC_CLK` and `ADC_DOUT` down with it;
after `KBD_TX` everything completes.

## Dragonfire, finally looked at instead of argued about

`tools/vdg_render.py` runs a cartridge, records every colour-set change with
its raster position, snapshots the display RAM at a field boundary, and paints
the frame the way `mc6847.v` would -- under several CSS policies, so they can
be compared. It should have been the first thing built rather than the fourth.

It settled three things at once.

**Our VDG is right about everything except the colour set.** The title screen
renders perfectly: the castle, the flames, "VERSION 1.00.00", the credits down
to "LICENSED TO TANDY CORPORATION". Addressing, mode decode, row walk and pixel
extraction are all correct, which had never actually been demonstrated.

**Dragonfire's colour-set map is a diagonal barber pole.** Not a split, not
line-rate alternation: the toggle period is not a multiple of the line period,
so the boundary walks about one byte further along on each successive line.
Measured over a field, CSS is high 56.8% of the time *inside the active
display*, and 85757 of 142605 changes land there -- so it is not doing its work
in the blanking intervals either.

**So the mid-line-split detector was wrong and is gone.** Its argument was
sound -- a second change inside one line cannot come from once-per-line
alternation, so it must be a deliberate horizontal split, and a split is exact
and must not be averaged. The picture says otherwise. A barber pole at that
pitch is the same averaging trick running slightly faster than line rate, and a
television cannot separate adjacent lines, so it shows the average. Rendered
three ways from the same frame, the blend is coherent and the unblended version
is the barber pole speckling through the artwork.

The two-byte CSS pipeline stays -- that one is straight out of XRoar and is
right regardless.

### Two bugs in the renderer itself, both worth the telling

- **CG6 is 128 pixels across**, 32 bytes of four, each two VDG pixels wide.
  Emitting one pixel per pair left the right half of every frame black, which
  is not even a CG6 colour.
- **The field base was `ecyc[0]`**, whatever E cycle the cartridge happened to
  be entered on, so every sample landed at an arbitrary raster position. A
  screen that is largely CSS=0 came back sampled as CSS=1 throughout.
  `coco_tb.py` keeps `raster` as E cycles into the field, so the field now
  running began `raster` cycles ago -- and the fix is `ecyc[0] - m.raster`.

The second one matters beyond this tool: it is the same class of mistake as
measuring a rate and inferring a structure. An analysis is only as good as its
alignment to the thing being analysed.

## The simulator could not run a cartridge that reads a joystick

`PA7`, the joystick comparator, was tied high. That is a stick jammed at one
end for ever, and any cartridge that reads one before it will start -- a title
screen waiting for a button is most of them -- sat there for ever. Every audio
trace of Canyon Climber, Downland, Silpheed and Slay the Nereis this project
has taken was of a game that had not started.

`coco_tb.py` now models it as `coco_joystick.v` does:

```
cmp_r <= (axis > dac)
```

with the axis chosen by `{PIA0 CB2, CA2}` -- the same two lines that select the
sound multiplexer, which is why reading a stick interrupts the audio -- four
axes at six bits with 32 as centre, and two fire buttons sitting in parallel
with keyboard rows 0 and 1 exactly as `coco2_top.v` composes them.

`tools/cart_audio.py` uses it: it can hold the fire button to get past a title
screen, and reports per-second windows rather than one aggregate over the run.
Aggregates are how three wrong conclusions got drawn -- a joystick poll
sweeping the DAC 21489 times swamps whatever note is underneath it.

Downland still makes no DAC music in twelve seconds, fire press included. The
one burst it does produce, right after the button, uses exactly seven levels --
0, 32, 48, 56, 60, 62, 63 -- which is a successive-approximation joystick read
with the output left enabled, not a note. So the intro music is still not in a
trace, and that is the next thing to chase rather than another hypothesis.

## Dragonfire: the loop does not run in blanking

Asked directly, and measured against the raster `coco_tb.py` keeps itself --
the same counter its FS and HS generation uses -- rather than against line
arithmetic of mine, which is what got the previous attempt wrong.

```
region                     lines    changes   share   lines share
top border (blanked)        0-23           0    0.0%          9.2%
ACTIVE DISPLAY             24-215    593551  100.0%         73.3%
bottom border (blanked)   216-239          0    0.0%          9.2%
field sync (FS asserted)  240-261          0    0.0%          8.4%
```

Not "mostly" in the visible lines -- **exclusively**, in a region that is only
73% of the field. The game is deliberately confining its colour-set writes to
the lines being painted, at roughly ten changes per line: a change every three
bytes, a twelve-pixel stripe pitch.

So that candidate is dead, and so is the other one. A once-per-line latch --
the MC6847 sampling its mode inputs once a character row, which would let a
game stripe CSS inside a line and still show one palette -- renders as
horizontal stripes, not as the vivid picture.

### Four explanations now excluded

1. **The loop runs in vertical blanking.** No: 100% of changes are in the
   visible lines.
2. **The VDG latches CSS once per line.** Rendered; horizontal stripes.
3. **Mid-line splits should be exact** (the detector I added and removed). A
   barber pole is not a split.
4. **XRoar does it differently.** It does not: `dragon_update_vdg_mode` runs
   from `pia1b_data_postwrite` on every port-B write, masks `& 0xf8` so PB3 is
   included, and applies CSS per byte with a two-byte delay -- so XRoar would
   show the striping too.

### Which leaves a reference, not another hypothesis

No physically-motivated policy produces the vivid CSS=0 picture; only forcing
CSS=0 does. Two possibilities remain and they need evidence from outside this
project to separate: either the vivid pick was aesthetic rather than a memory
of the hardware, or the value reaching the VDG's CSS pin on a real machine is
not PB3's register value.

**Running XRoar on the cartridge settles it in thirty seconds** -- vivid,
striped, or pastel. Everything else here is now guessing with extra steps, and
that has cost four rounds.

## Resolved: the reference is pastel, and the blend is right

XRoar shows **pastel**. So the blend matches the reference, and the earlier
"vivid" pick was aesthetic -- it is the image that looks like a proper title
screen, not a memory of the hardware. That is my fault for asking "which
matches what you expect" instead of "run the reference and say what it shows".

A real bug turned up on the way, and its size is worth stating honestly.

The blend detector sampled CSS **once per line** at `vdg_line_end` and compared
it with the previous line's sample. That aliases: one sample per line cannot
see an even number of changes inside the line. With Dragonfire changing CSS
about ten times per visible line, consecutive samples agreed on a coin flip,
and four agreements in a row pushed `css_quiet` to 4 and switched the blend off
for a line or two.

**It affects 4 lines out of 192.** I predicted about 6% from the 1-in-16
probability; rendering both detectors and diffing the images says 2% -- lines
85, 86, 106 and 116. Real, worth fixing, and *not* the reason a screen looks
wrong. The banding I first took for the bug on the castle towers is the brick
artwork.

The fix latches any CSS edge during the line rather than sampling it, which
cannot alias. The four-line hysteresis went with it: without it, a program that
merely flashes the screen gets one blended line per flash out of 192, which
nothing can see, and it cost a three-bit counter, an incrementer and two
comparators -- on a part where this change had just **failed to route twice
running at 93% CLS**. Three flops instead, and it builds at 92%.

So the model, the reference and the build now agree on pastel. If Dragonfire
still looks wrong after flashing this one, the FPGA is diverging from the model
and the next evidence is a photograph of the screen rather than another
hypothesis.
