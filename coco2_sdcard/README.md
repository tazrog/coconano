# Nano SD Card

A desktop program that sets up one microSD card, and the board, for any of the
three machines the Tang Nano 20K runs: the **CoCo 2**, the **CoCo 3** and
**Nano09**. Each is a **profile** with its own folders, settings and firmware.
For a CoCo it puts your cartridges, disks, tapes and ROMs on the card in the
folders and file names its FPGA reads — **including the subfolders you keep
them in**, which the CoCo's menu opens — writes its settings file, and adds
ten blank tapes, `BLANK0`–`BLANK9`, for `CSAVE` in `/TAPES/BLANK`. For Nano09
it copies one folder of programs and files onto the card's root. And it
**programs the profile's firmware zip onto the board**, and the keyboard
Pico's firmware (one for all three machines) onto the Pico, the card and the
board being two halves of the same job.

**What the machine saved comes back first.** Before anything is written to a
card, its disks and tapes are **synced** into the profile of the machine the
card is set up for: a game saved to a disk, a disk made with NEW BLANK DISK, a
tape recorded with `CSAVE`. So one card can go from the CoCo 2 to Nano09 and
back without losing anything (see [Sync](#sync) and
[Switching machines](#switching-machines)).

| Profile | On the card | Its settings file | Firmware zips |
|---|---|---|---|
| CoCo 2 | `/CARTS` `/DISKS` `/TAPES` `/ROMS` `/CUSTOM` | `COCO2.CFG` | `coco2/release/coco2nano-firmware-*.zip` |
| CoCo 3 | the same folders; 32 KB cartridges; the 32 KB `coco3.rom` as `/ROMS/COCO3.ROM` | `COCO3.CFG` | `coco3/release/coco3nano-firmware-*.zip` |
| Nano09 | one folder of yours, copied onto the root, folders and all, under 8.3 names | `NANO09.CFG` | `nano09/release/nano09-*.zip` |

**The settings file says which machine a card is for.** The program reads it
whenever a card is chosen and shows "The card is set up for the CoCo 2 (its
COCO2.CFG says so)". A card with none yet is judged by its files, and every
transfer writes one if the card has none: the profile's last one synced off
a card, or the machine's own defaults.

**The card carries the machine's operating system.** The bitstream has no
BASIC in it — Color BASIC and Extended Color BASIC are Microsoft's and
Tandy's — so a card needs a BASIC in `/ROMS` or the CoCo will not start at
all. The least it takes is **Color BASIC, 8 KB**: give
this program your own `bas13.rom` and it writes `/ROMS/COCOBAS.ROM`. Add
`extbas11.rom` beside it and the two are joined into the full 16 KB image, with
Extended BASIC as well. It warns you before the transfer if a card would end up
with nothing that can start, and it tells the two apart by reading them, not by
their names.

Add your `disk11.rom` and it is written as `/ROMS/DECB11.ROM`, which **the CoCo
loads on top of BASIC at every power-up without being asked** — so a card with
those three files comes up as a CoCo with drives, the first time, with nothing
chosen and no `COCO2.CFG` on it. Nothing is remembered: the CoCo reads `/ROMS`
every time it is switched on.

**`/ROMS` is the machine; `/CUSTOM` is everything else.** The two are separate
folders, and only `/CUSTOM` is listed by the
CoCo's `ROM SETS / CUSTOM ROMS` row. This program sorts them for you — a Color BASIC,
the Extended half and an 8 KB disk ROM named `DECB11`/`DISK11` go to `/ROMS`;
an HDB-DOS, an EDTASM, anything else goes to `/CUSTOM`, whichever source
folder you kept it in. The preview shows where each file is going before
anything is written. Keeping them apart is what stops an HDB-DOS being taken
for part of the machine.

It lives in the `coco2` project, as `coco2/coco2_sdcard`. It does not need
the rest of the project to run — not even **Flash Nano…**, which programs a
firmware zip from anywhere — except for `test_rtl.py`, which runs its
`sd_store.v`. Your own
cartridge, disk, tape and ROM folders are found beside the project
(`cart`, `disks`, `tape`, `roms`, `custom`) until you choose others.

## Install

```bash
./install.sh
```

That adds **Nano SD Card** to your application menu (for your user only;
`./install.sh --remove` takes it out). You can also just run
`./coco2_sdcard.py`.

It needs Python 3 with GTK 3 (`python3-gi`, `gir1.2-gtk-3.0`) and `udisks2`,
which Ubuntu and Pop!_OS already have. `python3-numpy` is only needed to
convert WAV files, and `dosfstools` only for **Format FAT32**.

## Using it

The window has the machine and the card at the top, always in view, and the
rest in tabs: **On the card** (what the transfer will do), **Folders**,
**Options** (with the machine's settings and the printouts), **Auto start**
(CoCo 2 and Nano09), **Sync**, and **Board** (flashing, and formatting a card). The log is under the tabs: drag
the line between them to give either more room. The window remembers its
size, the log's height and the tab it was on.

1. **Machine** — the profile: CoCo 2, CoCo 3 or Nano09. Everything below
   is that profile's and is remembered with it. The line beside it says which
   machine the card is set up for now; if that is another one, the transfer
   **switches** the card (the button says so).
2. **SD card** — insert the card; it appears in the list (press refresh if
   not). It must be **FAT32**. Cards of 64 GB and more usually come as exFAT:
   **Format FAT32…** (the **Board** tab) erases the card and formats it,
   after asking for your password. **Folder…** writes to any folder instead,
   for staging.
3. **Folders** — the five folders to copy (Nano09: one). The CoCo 2's start
   out as `cart`, `disks`, `tape`, `roms` and `custom` next to the project or
   in `coco2nano/`; the CoCo 3 starts out sharing the CoCo 2's cartridges,
   disks and tapes, with its ROM from `coco3/roms`. Untick a row to leave that
   folder on the card alone. You can leave `custom` unset: a ROM that is not
   part of the machine goes to `/CUSTOM` wherever you kept it. A sync needs
   somewhere to put disks and tapes, so if those are unset it makes
   `~/CoCo Nano profiles/<machine>/Disks` and `Tapes` and uses them.
4. **Options** — see below.
5. **On the card** — every file, what will happen to it, and how
   many menu entries the card will have, in tabs of their own: **Disks**,
   **Tapes**, **ROMs** (`/ROMS` and `/CUSTOM`, ROM sets too), **Carts**, and
   **All**, each with how many files it holds. **A tick means "on the card after
   the transfer"**, and every row can be unticked:
   - a file from your folders is not copied — and if the card already has it,
     the card's copy is deleted;
   - a file that is only on the card (shown as *(on card)*) is deleted;
   - a file **Remove card files…** would delete can be ticked back to keep it.

   Blank tapes and disks the CoCo made may hold something recorded, so
   unticking their source row never deletes the card's copy — untick their
   *(on card)* row for that. Nothing is deleted until **Transfer**, which lists
   every deletion and asks first.
6. **Transfer to card** (it syncs first), then **Eject** before removing the
   card.

### Sync

**Sync** — and the start of every transfer — brings what the machine wrote on
the card back into the profile of the machine the card is set up for, **into
your own folders**. Every disk and tape on the card is compared with the one
it came from:

| On the card | What happens |
|---|---|
| the same as yours | nothing |
| changed by the machine (a saved game) | copied over yours; yours is kept beside it as `NAME~`, which no transfer copies |
| changed only here (a newer build of a game) | left: the transfer puts yours on |
| **changed on both sides** (a newer build here, its high scores saved on the card) | **merged, file by file**: see below |
| on the card only (`NEW01.DSK`, a disk copied there by hand) | copied into your folder, in the folder it is in on the card |
| on the card only, but deleted here since the last transfer | left, and **Remove card files…** takes it off |
| a tape the CoCo recorded into in `/TAPES/BLANK` (it renames the blank `TAPEnn`) | **moved**: into `SAVES` in your tape folder, and into `/TAPES/SAVES` on the card; the next transfer puts a fresh blank back in `/TAPES/BLANK` |
| a blank tape, `COCOBAS.ROM`, a converted WAV | nothing: they are made here |

**A disk changed on both sides is merged.** Yours is the base, so a newer
game here stays the newer game, and what the machine saved goes into it:

| A file in the disk | In the merged disk |
|---|---|
| changed only by the machine (`PGSCORES.DAT`, a saved game) | the card's |
| changed only here | yours |
| new on the card (a program you `SAVE`d) | added |
| deleted on the machine (`KILL`), unchanged here | deleted |
| changed on both sides, a data or text file | the card's: it is what you saved |
| changed on both sides, a program (BASIC or machine code) | yours, the newer program |

A file taken from the card goes back into the sectors yours had, so a game
that reads its data file where it was put still finds it. Your disk from
before is kept as `NAME~`, and, if anything of the card's is left out (a
program changed on both sides), the card's whole disk as `NAME.card~`.
Nothing is lost either way, and the **Sync** tab lists what happened to
each file. To know what was in each disk when the two sides last agreed, the
record (below) keeps each disk's file list too; with no record yet, a file
that differs is treated as changed on both sides and none is deleted.

Only clean Disk BASIC (RS-DOS) disks are merged: 35 or 40 tracks, every
granule in use belonging to a file. An OS-9 disk, a copy-protected one, or
one with lost granules is not, and goes by the old rule: the card's whole
disk comes back and yours becomes `NAME~`. Untick **Merge a disk changed on
both sides** on the Sync tab (it is remembered for each profile) for the old
rule everywhere; `--no-merge` from a terminal.

**The Sync button brings back the disks the machine changed** and leaves the
rest, as the table says. Tick **all disks that differ** beside it to bring
back every disk on the card that is not the same as yours instead, whatever
the record and the dates say, including ones deleted here (yours kept as
`NAME~`); the choice is remembered. The sync at the start of a transfer always
goes by the table, so that a disk rebuilt here (a newer build of a game) is
put on the card rather than overwritten. From a terminal: `--sync`, and
`--sync --all-disks`.

To tell "changed by the machine" from "changed here", the program keeps a
record of every file it left on each card — size and SHA-1 — in
`~/.config/coco2-sdcard/cards/`, named by the card's FAT serial number. A file
still matching it has not been touched on the card. A card with no record yet
(the first sync, or a card set up by an older version) goes by the files'
dates: the FPGA writes disk sectors in place and never dates a file, so a
card's file keeps the date it was copied on, and a newer file here wins
(a Disk BASIC disk is merged instead, as above). If a file that cannot be
merged changed on both sides, the card's is kept and yours becomes `NAME~`;
the log says so.

Each copy is read back and compared before it replaces anything. Nothing on
the card is deleted by a sync; the one thing it changes there is moving a
recorded tape to `/TAPES/SAVES`. Cartridges and ROMs never come back: the
machine cannot write them. ROM set folders in `/CUSTOM` do, into folders of
your custom folder, and the printouts in `/PRINTS` are saved too (below). The
card's settings file is kept in the profile, so switching back to that machine
later puts the same settings back.

Nano09's sync is the same for every file of its own on the card: a program it
`SAVE`d comes back into the profile's folder.

### Switching machines

**Choose another machine at the top and the program offers to switch the card
there and then** ("Sync and switch the card", or "Not now"; a card with
nothing on it is offered "Copy everything to the card"). Not now leaves the
card alone, and **Transfer**, which now says **Switch card to …**, does it
later. Either way:

1. **syncs** the card into the profile of the machine it is set up for now;
2. if anything on the card is neither brought back by the sync nor in that
   profile's folders (a cartridge put on the card by hand), lists it and asks
   whether to delete it or leave it on the card;
3. takes that machine's files and settings file off the card: for a CoCo
   its five folders and the cartridges in the root, for Nano09 everything
   else. `/PRINTS` and the card reader's own folders stay;
4. copies every file of the new machine's profile on, and its settings file —
   its last one synced off a card (with the clusters in it cleared, since the
   folders are new), or its defaults.

The preview shows what goes on once the card is cleared. Afterwards it reminds
you to **Flash Nano…** with the new machine's firmware. The keyboard Pico
needs nothing: its firmware is the same for every machine.
If the sync has any problem, nothing is deleted or written.

### The CoCo's printouts

The FPGA has a virtual printer. Whatever the CoCo
prints — `LLIST`, `PRINT #-2` — it files on the card as one text file a print
job: `/PRINTS/PRINT01.TXT`, `PRINT02.TXT`, ... It only does so if the card has
a `/PRINTS` folder, so **every transfer makes one**.

**Save the CoCo's printouts, as text and PDF, to** (on by default) copies the
card's print jobs to a folder on this computer at each sync —
`CoCo2 prints` (or `CoCo3 prints`) in your home folder unless you pick another — and **Save now**
does it without a transfer. Each job comes as:

- `PRINTnn.TXT`, exactly what the CoCo sent, with CR LF line ends;
- `PRINTnn.pdf`, the same on 9½ × 11 inch continuous green-bar paper with
  tractor holes, printed in the CoCo's own dot-matrix lettering: the MC6847's
  capitals and the MC6847T1's lowercase with real descenders, each dot a dot.
  80 columns, or 132 in condensed print if any line is wider; 60 lines a sheet;
  a form feed starts a new sheet. The text in it can be searched and copied.

A job already saved is skipped. A different job under a number already saved
— the card was cleared and the CoCo started counting again — comes as
`PRINT01-2` and so on, so nothing here is ever overwritten. The card's own
copies are left where they are; delete them on the card when you are done.

`printout.py` also works on its own: `python3 printout.py PRINT01.TXT` writes
`PRINT01.pdf`.

### Options

| Option | What it does |
|---|---|
| Keep my subfolders as folders on the card | `disks/Games/zork.dsk` goes to `/DISKS/GAMES/ZORK.DSK`, and the CoCo's menu shows `GAMES` as a row that opens. Two levels deep, and not for either ROM folder — that is all the FPGA lists. Off, every file goes straight into `/CARTS`, `/DISKS`, `/TAPES`, `/ROMS` and `/CUSTOM`. |
| Add blank tapes BLANK0–BLANK9 | Ten empty 256 KB tapes in `/TAPES/BLANK`, a folder of their own so they cost the menu **one** entry instead of ten. Mount one on the CoCo and `CSAVE` records into it; after the save the CoCo renames it `TAPEnn`, in the same folder. A blank tape already on the card is **never** overwritten, because it may hold a recording. One thing a tape in a folder does not do: the CoCo puts the tape it remembers back on the deck at power-up only from the top of `/TAPES`. |
| Replace card files that differ | A card file with the same name but different contents is replaced. Off: the card's copy stays. Identical files are always skipped. |
| Tidy every folder | **The menus are A–Z after every transfer anyway** (see below). Tidy also rewrites the categories that did not change, renames long file names to proper 8.3 names, and merges a hand-made `/cart` into `/CARTS`. **Every file is kept**; only byte-for-byte duplicates are dropped. |
| Remove card files that are not in my folders | Deletes cartridges, disks, tapes and ROMs on the card that are not in your folders, **inside the card's folders as well as at the top**. You are shown the list, with the folder each file is in, and asked first. A folder left empty by this is removed too, so the menu has no empty page. Disks the CoCo made (`NEWnn.DSK`) and tapes it records into (`CSAVE.CAS`, `BLANK0-9.CAS`, and `TAPEnn.CAS` -- a blank the CoCo renamed after a save), and the blank disks `BLANK0-9.DSK`, are always kept. |
| Save the CoCo's printouts | See above. On by default; it only ever reads the card and writes to the folder you choose. |
| Write COCO2.CFG | Writes the settings chosen in **Settings…** — the same eight settings, with the same names, as the CoCo's SETTINGS menu: artifact color, aspect ratio, VDG chip (on the CoCo 3, monitor: RGB or composite), video standard, keyboard layout, display (HDMI TV or PC monitor), HDMI audio and speed poke. **Read from card** loads the card's current ones. Unticked, a card with no settings file still gets one, so it says which machine it is for. Nano09 keeps its settings in its own F12 menu, so its profile has no such option. |

**The ROMs are not a setting.** The CoCo builds its machine out of `/ROMS` at
every power-up — the BASIC, plus the Extended half if the card has it, plus a
disk ROM named `DECB11.ROM` or `DISK11.ROM` on top. Anything else — an
HDB-DOS, a second BASIC — is loaded from **ROM SETS / CUSTOM ROMS** on the
CoCo's own menu, for that session. A **folder** in `/CUSTOM` is a ROM set, a
second machine. Picking one there is remembered in `COCO2.CFG` bytes 10-13,
which this program keeps as they are whenever it writes the file. **A folder
in your custom folder is a ROM set** (CoCo 2): `custom/My Set/bas13.rom` goes
to `/CUSTOM/MYSET/BAS13.ROM`. A set's folder is only ever added to, never
removed and made again, because the CoCo remembers the set by where its
folder is on the card; nothing in one is ever deleted. A set made on the card
by hand comes back into your custom folder at the next sync. Writing
`COCO2.CFG` never asks for your password.

### Auto start

The **Auto start** tab (CoCo 2 and Nano09) chooses one program the CoCo starts by itself
each time the board is switched on: a disk, a tape or a cartridge from
anywhere on this computer. **Holding SHIFT while the board starts skips it**,
and the CoCo stays at `OK` with nothing loaded. It needs CoCo 2 firmware
20261027.01b or later.

The program goes on the card in a folder of its own, `/AUTO`, which no menu
lists, and is the only file in it. Its name there tells the CoCo what to do:

| Chosen here | On the card | At power-up the CoCo |
|---|---|---|
| a disk, a BASIC program on it (`APEX.BAS`) | `/AUTO/APEX.DSK` | puts it in drive 0 and types `RUN"APEX"` |
| a disk, machine code on it (`APEXGAME.BIN`) | `/AUTO/APEXGAME.DSM` | puts it in drive 0 and types `LOADM"APEXGAME":EXEC` |
| a BASIC tape | `/AUTO/NAME.CAS` | puts it on the deck, types `CLOAD`, and `RUN` once it has loaded |
| a machine-code tape | `/AUTO/NAME.CAM` | puts it on the deck and types `CLOADM:EXEC` |
| a cartridge (`.ccc`, `.rom`, `.bin`) | `/AUTO/NAME.CCC` | loads it, and it starts itself |

**by typing** lists what the file can be started with: a disk's BASIC
programs (`.BAS`) and machine code (`.BIN`), its BASIC ones first; a tape's
kind is read from its name block (a WAV's cannot be, so both are offered). A
program whose name has anything but letters, digits and `-` cannot be typed
and is not offered. The line under it says what the transfer will put on
the card and what the CoCo will type.

**The sync brings the auto-start program back to the file chosen here**, not
to a copy in a disk folder: a high score the game saved on the card comes back
into that file like any disk's, merged file by file if the file here changed
too (see Sync). The menus' own copy of the same disk in `/DISKS` is a separate
file on the card; the transfer after the sync gives it the saved files too.
If the file chosen here is gone, a disk the CoCo changed comes into your disks
folder instead, so nothing it saved is lost.

**On Nano09** the program is a `.BIN`, a `.BAT` script or a `.BAS` BASIC
program, and goes on as `/AUTO/AUTO.BIN` (`.BAT`, `.BAS`) whatever it is
called here; Nano09's OS runs it at power-up before any `AUTOEXEC` in the
root, after a second in which SHIFT skips it. `/AUTO` is not one of the files
copied from your folder, so removing card files that are not in it never
touches it. A BASIC program saved over on the card comes back to the file
chosen here. It needs Nano09 firmware newer than 20261027.02.

Unticking **Start** takes `/AUTO` off the card at the next transfer (after the
sync has brought back what was saved). The CoCo needs one of its 128
catalogue entries free to find the program; the preview warns if the menus
take them all. Switching the card to another machine takes `/AUTO` off with
the CoCo 2's other files.

### Flash Nano… and Flash keyboard Pico…

**Flash Nano…** programs the profile's **firmware zip** onto the Tang Nano 20K
over USB. Each machine's project writes one for every build in its
`release/` folder (the table at the top); a zip holds the bitstream, a
`manifest.json` with its SHA-256 and the project's own `flash.sh`, so it
flashes on any PC, with or without the project. Released CoCo 2 builds can be
downloaded from [GitHub releases](https://github.com/tazrog/coco2nano/releases).
The line beside the button names the newest release found for the profile.

The file chooser opens on the profile's newest zip, in the folder you last
used for it, else its project's `release/`. Choose the zip as it is — no
unzipping. The program checks the manifest (a Tang Nano 20K's GW2AR-18C, a
format it knows, and a bitstream whose SHA-256 and size match; Nano09's
simpler manifest is read too) and refuses anything else, **including another
machine's firmware**, then shows the version and build date and asks. It goes to the board's **SPI flash**, so
it survives a power cycle and replaces what is on the board now. Power-cycle
the board afterwards to start on it.

It does not drive the programmer itself: it unpacks the bitstream and
`flash.sh` into a scratch folder and runs that script, so there is one place
that knows the device, both programmers (Gowin's `programmer_cli`, else
`openFPGALoader`) and what the failure modes mean. The programmer's own output
goes to the log. Three things go wrong in practice, and all are in that log:
the board not being plugged in, no programmer installed
(`sudo apt install openfpgaloader`), and the `ftdi_sio` kernel driver holding
the JTAG interface — for which unplugging the board and plugging it back in is
the fix. There is no cancel once the programmer is writing, because a
half-written SPI flash leaves the board unbootable.

**The keyboard's Pico runs one firmware for every machine**, `coco_kbd.uf2`
([tools/pico/README.md](../tools/pico/README.md) says how each machine's keys
travel where only that machine reads them), so switching the
board's machine never touches the Pico. **Flash keyboard Pico…** is for when
that firmware itself is updated. Take the keyboard off the Pico, hold the Pico's BOOTSEL
button while plugging it into the PC, and it appears as a drive, `RPI-RP2`;
the program waits up to two minutes for it and copies the `.uf2` on, and the
Pico restarts on it. The `.uf2` is the one this project builds
(`tools/pico/build/coco_kbd.uf2`), else the one in a CoCo 2 firmware zip.
Unplug the board's own power first: the PC powers the board through the Pico
while it is plugged in.

From a terminal: `./coco2_sdcard.py --cli --flash ZIP` with no card, or
`--flash` alone for the profile's newest zip, and `--flash-sram` the same way
to load it into the FPGA until the next power off; `--pico` copies the
keyboard firmware onto a Pico in BOOTSEL. `--profile` picks the machine.

## What it does to your files

| Folder on the card | Files | Rules |
|---|---|---|
| `/CARTS` | `.ccc` `.rom` `.bin` → `.CCC` | at most 16 KB |
| `/DISKS` | `.dsk` `.jvc` `.vdk` → `.DSK` | at most 256 KB (35/40-track single-sided); bigger disks are refused because the FPGA cannot mount them |
| `/TAPES` | `.cas` `.wav` | WAV must be 8-bit mono PCM at 8000/11025/22050/44100/48000 Hz — anything else is **converted** on the way |
| `/ROMS` | `.rom` `.ccc` | **The machine itself**, and nothing else. The FPGA has no BASIC of its own and builds one from here at every power-up: 16 KB is Extended + Color BASIC; an 8 KB file is read to see what it is and goes to `$A000` (Color BASIC), `$8000` (Extended) or on top as the disk ROM (an 8 KB `DECB11`/`DISK11`). `bas13.rom` and `extbas11.rom` are not copied under their own names: they become `COCOBAS.ROM`, 16 KB with both or 8 KB with just Color BASIC. `disk11.rom` becomes `DECB11.ROM`, and also goes to `/CARTS` as `DISKBAS.CCC`. |
| `/CUSTOM` | `.rom` `.ccc` | **Every other ROM** — HDB-DOS, EDTASM, a replacement BASIC. This is the folder the CoCo's `ROM SETS / CUSTOM ROMS` row lists, and nothing in it is ever taken for part of the machine. A ROM goes here whichever source folder you kept it in, decided by reading the image, so you do not have to sort them yourself. |

- **Subfolders are searched too**, however deep, and **each folder supplies
  only its own kind**: the Cartridges folder `.ccc` `.bin` `.rom`, the Disks
  folder `.dsk` `.jvc` `.vdk`, the Tapes folder `.cas` `.wav`, and the two ROM
  folders `.rom` `.ccc`. Anything else found in a folder is **left out**, and
  the preview says so in one line -- for example "22 cartridges in the Disks
  folder (MYCARTS)" -- so move such files to the right folder to copy them.
  A `.rom` under the cartridge folder is a cartridge and a
  `.ccc` under a ROM folder stays a ROM; anything from the **custom** folder
  stays custom. Hidden folders are skipped, a file reached through two chosen
  folders is copied once, and an unticked folder is not searched at all.
- **Your subfolders become folders on the card**, which the CoCo's menu opens:
  `disks/Games/zork.dsk` becomes `/DISKS/GAMES/ZORK.DSK`. Folder names are
  shortened the same way file names are — eight upper-case letters and digits,
  so `disks/Games/Adventure` is `/DISKS/GAMES/ADVENTUR`. Two things the FPGA
  decides, not this program:
  - **Two levels**, because that is as deep as the menu can open. Anything
    deeper is put in the second-level folder, and the preview's Note column
    says where it came from.
  - **No folders for ROMs.** The menu lists none in `/ROMS`, so ROMs are
    always copied flat, whatever folder they were in.

  Untick **Keep my subfolders** for five flat folders.
- **Names** become eight upper-case letters and digits, because that is all
  the CoCo menu can show: `dungeonsofdaggorath.ccc` becomes `DUNGEONS.CCC`.
  Clashes get a number (`EDTASM1.CCC`). Files that are exact copies of one
  another are copied once.
- **Folders you made on the card yourself** are read the same way. What is in
  them is listed in the preview, with the folder in the Folder column, and can
  be unticked like anything else. A transfer keeps them, sorted A–Z with
  everything else when their category is rewritten in order, and **Remove card
  files that are not in my folders** does reach inside them — so if you have
  curated folders on the card that are not on this computer, leave that option
  off. Nothing is deleted without the list and the question first.
- **The 128-entry limit, and one menu per folder.** The FPGA keeps one list of
  128 entries, filled in the order: cartridges loose in the root, `/CARTS`,
  `/DISKS`, `/TAPES`, `/ROMS`. **A folder is one entry**, however much is in
  it, which is what makes folders worth using on a full card. Opening a folder
  puts its contents in place of that whole card folder's own list, so each
  folder is really a menu of its own with its own 128 — the preview counts the
  home menu, and warns separately about a folder too full to open. Anything
  past 128 does not appear. The preview shows the count in red when
  you are over, and marks the entries that would be cut off.
- **Two folders with one meaning** (`/cart` and `/CARTS`): the FPGA reads only
  the one that comes later on the card, so new files go into that one. Tidy
  merges them.

## From a terminal

```bash
./coco2_sdcard.py --cli /media/you/COCO2 --dry-run      # show the plan only
./coco2_sdcard.py --cli /media/you/COCO2 --tidy --cfg --settings 0x0001
./coco2_sdcard.py --cli /media/you/COCO2 --no-folders   # five flat folders
./coco2_sdcard.py --cli /media/you/COCO2 --no-blank-tapes
./coco2_sdcard.py --cli /media/you/COCO2 --sync      # bring the card's disks and tapes back
./coco2_sdcard.py --cli /media/you/COCO2 --sync --no-merge   # a disk changed on both sides: the card's
./coco2_sdcard.py --cli /media/you/COCO2 --profile nano09 --switch   # make it a Nano09 card
./coco2_sdcard.py --cli /media/you/COCO2 --prints ~/prints    # the CoCo's printouts, .TXT + .pdf
./coco2_sdcard.py --cli /media/you/COCO2 --auto ~/disks/apex1.dsk   # start APEX at power-up
./coco2_sdcard.py --cli /media/you/COCO2 --auto ~/disks/apex1.dsk --auto-program APEXGAME
./coco2_sdcard.py --cli /media/you/COCO2 --auto ''     # no auto start
./coco2_sdcard.py --cli --flash                        # program the profile's newest firmware zip
./coco2_sdcard.py --cli --profile coco3 --flash        # the CoCo 3's
./coco2_sdcard.py --cli --pico                         # its keyboard firmware, onto a Pico in BOOTSEL
./coco2_sdcard.py --cli --flash coco2nano-firmware-20261002.02b.zip
./coco2_sdcard.py --cli --help
```

`--dry-run` prints the plan, the home menu's entry count, and what opening
each folder would come to, without syncing. A real transfer syncs first; a
card set up for another machine is refused unless `--switch` is given, and
`--drop-leftovers` lets the switch delete what the sync does not bring back.
`--auto FILE` sets the CoCo 2's or Nano09's auto-start program in the profile (and `--auto ''`
clears it); `--auto-program` picks the program on a disk, `--auto-how run` or
`exec` the kind of a WAV tape.

## Tests

```bash
python3 tests/test_units.py     # settings word, names, folders, WAV conversion, printouts
python3 tests/test_profiles.py  # the three machines, sync, switching, their firmware zips
python3 tests/test_merge.py     # Disk BASIC disks read and merged, and the sync that merges
python3 tests/test_autostart.py # the auto-start program: its name in /AUTO, and its sync
python3 tests/test_card.py      # a real FAT32 image, loop-mounted with udisks
python3 tests/test_rtl.py       # and the FPGA's own code reading that card
```

`test_card.py` formats a disk image as FAT32 and loop-mounts it (no root
needed), runs real transfers into it, then reads the image back the way the
FPGA's directory scan does. It checks that every name is a plain 8.3 entry
with no long names, that the menu order is what the tool predicted, that the
blank tapes are the right size and in their own folder, and that
`COCO2.CFG` is what `sd_store.v` reads. It also
copies a source tree with subfolders and reads the folders back off the image
— every directory's folders first in A–Z order, then its files — checks that
tidying keeps every file and a recording, that removing deletes only what it
should, and that a sync on FAT32 brings a saved game back and moves a
recorded tape from `/TAPES/BLANK` to `/TAPES/SAVES`.

`test_profiles.py` takes a card through what a user does: a CoCo 2 transfer,
the machine saving to a disk, making one and recording a tape, a game rebuilt
and one deleted here, then a sync and a transfer (each must go the right way);
a switch to Nano09, Nano09 saving a program, and a switch back with
everything restored; ROM sets; the dates deciding when there is no record;
and each machine's firmware zip, and that every machine gets the one Pico
firmware.

**Every transfer leaves the CoCo's menus in A–Z order**:
in each folder, its folders first and then its files, with the blank tapes
last. FAT puts a new file in the first free directory slot, which may be a hole
left by a file deleted earlier, so a file can only be put in its place by
rewriting its folder. So each category -- `/CARTS`, `/DISKS`, `/TAPES`,
`/ROMS`, `/CUSTOM` -- is planned plainly first, and rewritten in order if the
transfer adds or removes anything in it, or if it is out of order on the card
already. Every file is kept; the preview says which categories are rewritten,
because those transfers take longer. A category with nothing to change is not
touched at all, and replacing a file keeps its place. `test_card.py` checks
both: a plain transfer onto a card with disks added out of order comes out
sorted, and a second one rewrites nothing.

`test_merge.py` builds Disk BASIC disks and merges them: a game rebuilt here
and its high score saved on the card, a program saved and one killed on the
machine, files changed on both sides, no record at all, a merge too big for a
disk, and disks that must be refused. Then a sync on a folder card merges
one, keeps `NAME~`, and the transfer after puts the merged disk on.

`test_autostart.py` offers a disk's programs and a tape's kind, names each
kind of program in `/AUTO`, refuses what cannot go on, writes, replaces and
removes it on a folder card, and syncs: a high score saved on the card's copy
comes back to the file chosen here, a disk changed on both sides is merged,
and with that file gone the disk still comes back.

`test_rtl.py` settles that last question -- whether the FPGA agrees. It writes
a card with subfolders and blank tapes, then runs **the FPGA's own
`sd_store.v`** over the image (Icarus Verilog, with the SD card model from the
`coco2` project) and has it build its menu: the home page, and every folder it
can open. Every entry, its order and where each category ends must match
what this program predicted, and fsck.vfat must find nothing wrong with the
card afterwards. The card carries an auto-start disk too: the FPGA must find
it in `/AUTO` past every list, as a disk to `RUN` under its own name, and put
it in drive 0 when asked. It needs `iverilog`
and the `coco2` project around it, and says so and stops if either is
missing; nothing else here depends on them.

## Files

| | |
|---|---|
| `coco2_sdcard.py` | the window, and the `--cli` front end |
| `sdcore.py` | everything else: the machines' rules, scanning, naming, the plan, the transfer, the settings files, sync and switching, firmware |
| `rsdos.py` | Disk BASIC disk images file by file: reading one, and merging two |
| `printout.py` | a print job as a PDF on green-bar paper, in the CoCo's dot-matrix face; no packages needed |
| `fatscan.py` | reads a FAT32 directory from the raw card, folders included; read-only, and used by the RTL tests — nothing in a transfer needs your password |
| `install.sh` | menu entry |
| `icon.png` | its icon: the tall printed case, rendered by `coco2/hardware/case/render_3d.sh icon` |
