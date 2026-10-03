# CoCo 2 SD Card

A desktop program that puts your cartridges, disks, tapes and ROMs on a microSD
card for the Tang Nano 20K CoCo 2, in the folders and file names the FPGA
reads — **including the subfolders you keep them in**, which the CoCo's menu
opens. It can also write the settings file, `COCO2.CFG`, adds ten blank
tapes, `BLANK0`–`BLANK9`, for `CSAVE` in `/TAPES/BLANK`,
and will **program the FPGA build sitting next to it onto the board** — the
card and the board being two halves of the same job.

**The card carries the machine's operating system.** From FPGA build
260920.02a the bitstream has no BASIC in it — Color BASIC and Extended Color
BASIC are Microsoft's and Tandy's — so a card needs a BASIC in `/ROMS` or the
CoCo will not start at all. The least it takes is **Color BASIC, 8 KB**: give
this program your own `bas13.rom` and it writes `/ROMS/COCOBAS.ROM`. Add
`extbas11.rom` beside it and the two are joined into the full 16 KB image, with
Extended BASIC as well. It warns you before the transfer if a card would end up
with nothing that can start, and it tells the two apart by reading them, not by
their names.

Add your `disk11.rom` and it is written as `/ROMS/DECB11.ROM`, which from build
260920.08a **the CoCo loads on top of BASIC at every power-up without being
asked** — so a card with those three files comes up as a CoCo with drives, the
first time, with nothing chosen and no `COCO2.CFG` on it. There is no boot ROM
and nothing is remembered: the CoCo reads `/ROMS` every time it is switched on.

**`/ROMS` is the machine; `/CUSTOM` is everything else.** From build
260921.04a the two are separate folders, and only `/CUSTOM` is listed by the
CoCo's `LOAD CUSTOM ROM` row. This program sorts them for you — a Color BASIC,
the Extended half and an 8 KB disk ROM named `DECB11`/`DISK11` go to `/ROMS`;
an HDB-DOS, an EDTASM, anything else goes to `/CUSTOM`, whichever source
folder you kept it in. The preview shows where each file is going before
anything is written. Keeping them apart is what stops an HDB-DOS being taken
for part of the machine.

It lives in the `coco2` project, as `coco2/coco2_sdcard` (it sat beside the
project until 2026-10-02, and still works there). It does not need the rest
of the project to run — not even **Flash FPGA…**, which programs a
firmware zip from anywhere — except for `test_rtl.py`, which runs its
`sd_store.v`. Your own
cartridge, disk, tape and ROM folders are found beside the project
(`cart`, `disks`, `tape`, `roms`, `custom`) until you choose others.

## Install

```bash
./install.sh
```

That adds **CoCo 2 SD Card** to your application menu (for your user only;
`./install.sh --remove` takes it out). You can also just run
`./coco2_sdcard.py`.

It needs Python 3 with GTK 3 (`python3-gi`, `gir1.2-gtk-3.0`) and `udisks2`,
which Ubuntu and Pop!_OS already have. `python3-numpy` is only needed to
convert WAV files, and `dosfstools` only for **Format FAT32**.

## Using it

1. **SD card** — insert the card; it appears in the list (press refresh if
   not). It must be **FAT32**. Cards of 64 GB and more usually come as exFAT:
   **Format FAT32…** erases the card and formats it, after asking for your
   password. **Folder…** writes to any folder instead, for staging.
2. **Copy from** — the five folders to copy. They start out as `cart`,
   `disks`, `tape`, `roms` and `custom` next to this program's folder, and are
   remembered. Untick a row to leave that folder on the card alone. You can
   leave `custom` unset: a ROM that is not part of the machine goes to
   `/CUSTOM` wherever you kept it.
3. **Options** — see below.
4. **What goes on the card** — every file, what will happen to it, and how
   many menu entries the card will have. **A tick means "on the card after
   the transfer"**, and every row can be unticked:
   - a file from your folders is not copied — and if the card already has it,
     the card's copy is deleted;
   - a file that is only on the card (shown as *(on card)*) is deleted;
   - a file **Remove card files…** would delete can be ticked back to keep it.

   Blank tapes and disks the CoCo made may hold something recorded, so
   unticking their source row never deletes the card's copy — untick their
   *(on card)* row for that. Nothing is deleted until **Transfer**, which lists
   every deletion and asks first.
5. **Transfer to card**, then **Eject** before removing the card.

### Backing up a card

**Back up…** saves every file on the card — cartridges, disks, tapes you have
recorded, disks the CoCo made, `COCO2.CFG`, and any other folders — into one
zip on this computer, named after the card and the time, for example
`COCO2-MYDRIVE-backup-20260918-213000.zip`. It goes in `CoCo2 SD backups` in
your home folder unless you pick somewhere else, and the choice is remembered.

The card is only read, never changed. The zip is written under a temporary
name, read back and compared byte for byte with the card, and only then given
its real name — so a backup zip you can see is a complete one. Cancelling, or
any error, leaves nothing behind.

**To restore**, format a card FAT32 and unzip the backup onto it. The zip keeps
the card's own file order, and the CoCo menu lists each folder in that order, so
the menu comes back the same. Nothing has to be set up again afterwards: the
CoCo works out its ROMs from `/ROMS` every time it is switched on, so a
restored card behaves like the one it was copied from.

### The CoCo's printouts

The FPGA has a virtual printer (build 20261002.02b on). Whatever the CoCo
prints — `LLIST`, `PRINT #-2` — it files on the card as one text file a print
job: `/PRINTS/PRINT01.TXT`, `PRINT02.TXT`, ... It only does so if the card has
a `/PRINTS` folder, so **every transfer makes one**.

**Save the CoCo's printouts, as text and PDF, to** (on by default) copies the
card's print jobs to a folder on this computer at the start of each transfer —
`CoCo2 prints` in your home folder unless you pick another — and **Save now**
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
| Keep my subfolders as folders on the card | `disks/Games/zork.dsk` goes to `/DISKS/GAMES/ZORK.DSK`, and the CoCo's menu shows `GAMES` as a row that opens. Two levels deep, and not for either ROM folder — that is all the FPGA lists. Off, every file goes straight into `/CARTS`, `/DISKS`, `/TAPES`, `/ROMS` and `/CUSTOM`, which is what FPGA builds before 260919.01a need. |
| Add blank tapes BLANK0–BLANK9 | Ten empty 256 KB tapes in `/TAPES/BLANK`, a folder of their own so they cost the menu **one** entry instead of ten. Mount one on the CoCo and `CSAVE` records into it; after the save the CoCo renames it `TAPEnn`, in the same folder. A blank tape already on the card is **never** overwritten, because it may hold a recording. One thing a tape in a folder does not do: the CoCo puts the tape it remembers back on the deck at power-up only from the top of `/TAPES`. |
| Replace card files that differ | A card file with the same name but different contents is replaced. Off: the card's copy stays. Identical files are always skipped. |
| Tidy every folder | **The menus are A–Z after every transfer anyway** (see below). Tidy also rewrites the categories that did not change, renames long file names to proper 8.3 names, and merges a hand-made `/cart` into `/CARTS`. **Every file is kept**; only byte-for-byte duplicates are dropped. |
| Remove card files that are not in my folders | Deletes cartridges, disks, tapes and ROMs on the card that are not in your folders, **inside the card's folders as well as at the top**. You are shown the list, with the folder each file is in, and asked first. A folder left empty by this is removed too, so the menu has no empty page. Disks the CoCo made (`NEWnn.DSK`) and tapes it records into (`CSAVE.CAS`, `BLANK0-9.CAS`, and `TAPEnn.CAS` -- a blank the CoCo renamed after a save), and the blank disks `BLANK0-9.DSK`, are always kept. |
| Save the CoCo's printouts | See above. On by default; it only ever reads the card and writes to the folder you choose. |
| Write COCO2.CFG | Writes the settings chosen in **Settings…** — the same eight settings, with the same names, as the CoCo's SETTINGS menu: artifact color, aspect ratio, VDG chip, video standard, keyboard layout, display (HDMI TV or PC monitor), HDMI audio and speed poke. **Read from card** loads the card's current ones. The tape monitor and the three sound-troubleshooting choices are gone from both, and their bits are written as zero, which is what the FPGA now reads them as. |

**There is no boot ROM to set.** From FPGA build 260921.03a the CoCo builds
its machine out of `/ROMS` at every power-up — the BASIC, plus the Extended
half if the card has it, plus a disk ROM named `DECB11.ROM` or `DISK11.ROM` on
top — and remembers nothing. Bytes 10-13 of `COCO2.CFG`, which used to hold a
chosen ROM's first cluster, are written as zero; a card that still has a value
there is ignored, and writing `COCO2.CFG` clears it. Anything else — an
HDB-DOS, a second BASIC — is loaded from **LOAD CUSTOM ROM** on the CoCo's own
menu, for that session.

That also means **Settings…** no longer needs to read the card's directory, so
writing `COCO2.CFG` never asks for your password.

### Flash FPGA…

Programs a **CoCo 2 Nano firmware zip** onto the Tang Nano 20K over USB.
The FPGA project's `make` writes one for every build, as
`release/coco2nano-firmware-<version>.zip`; it holds the bitstream, a
`manifest.json` (version, device, size, SHA-256) and the project's own
`flash.sh`, so a zip flashes on any PC, with or without the project.
Released builds can be downloaded from
[GitHub releases](https://github.com/tazrog/coco2nano/releases).

The file chooser opens on the newest zip in the folder you last used, else the
project's `release/`. Choose the zip as it is — no unzipping. The program
checks the manifest (a Tang Nano 20K's GW2AR-18C, a format it knows, and a
bitstream whose SHA-256 and size match) and refuses anything else, then shows
the version and build date and asks. It goes to the board's **SPI flash**, so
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

From a terminal: `./coco2_sdcard.py --cli --flash ZIP` with no card, or
`--flash` alone for the newest zip in the project's `release/`, and
`--flash-sram` the same way to load it into the FPGA until the next power off.

## What it does to your files

| Folder on the card | Files | Rules |
|---|---|---|
| `/CARTS` | `.ccc` `.rom` `.bin` → `.CCC` | at most 16 KB |
| `/DISKS` | `.dsk` `.jvc` `.vdk` → `.DSK` | at most 256 KB (35/40-track single-sided); bigger disks are refused because the FPGA cannot mount them |
| `/TAPES` | `.cas` `.wav` | WAV must be 8-bit mono PCM at 8000/11025/22050/44100/48000 Hz — anything else is **converted** on the way |
| `/ROMS` | `.rom` `.ccc` | **The machine itself**, and nothing else. The FPGA has no BASIC of its own and builds one from here at every power-up: 16 KB is Extended + Color BASIC; an 8 KB file is read to see what it is and goes to `$A000` (Color BASIC), `$8000` (Extended) or on top as the disk ROM (an 8 KB `DECB11`/`DISK11`). `bas13.rom` and `extbas11.rom` are not copied under their own names: they become `COCOBAS.ROM`, 16 KB with both or 8 KB with just Color BASIC. `disk11.rom` becomes `DECB11.ROM`, and also goes to `/CARTS` as `DISKBAS.CCC`. |
| `/CUSTOM` | `.rom` `.ccc` | **Every other ROM** — HDB-DOS, EDTASM, a replacement BASIC. This is the folder the CoCo's `LOAD CUSTOM ROM` row lists, and nothing in it is ever taken for part of the machine. A ROM goes here whichever source folder you kept it in, decided by reading the image, so you do not have to sort them yourself. |

- **Subfolders are searched too**, however deep, and **each folder supplies
  only its own kind**: the Cartridges folder `.ccc` `.bin` `.rom`, the Disks
  folder `.dsk` `.jvc` `.vdk`, the Tapes folder `.cas` `.wav`, and the two ROM
  folders `.rom` `.ccc`. Anything else found in a folder is **left out**, and
  the preview says so in one line -- for example "22 cartridges in the Disks
  folder (MYCARTS)" -- so move such files to the right folder to copy them.
  (Until 2026-10-01 they were filed by type wherever they were found, which put
  a folder of cartridges kept among the disks on the card as a second copy of
  every cartridge.) A `.rom` under the cartridge folder is a cartridge and a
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

  Untick **Keep my subfolders** to go back to five flat folders, which is what
  FPGA builds before 260919.01a read.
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
  past 128 does not appear. (FPGA builds before 260918.04a list only 64; this
  program assumes the newer build.) The preview shows the count in red when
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
./coco2_sdcard.py --cli /media/you/COCO2 --backup ~/backups   # zip the whole card
./coco2_sdcard.py --cli /media/you/COCO2 --prints ~/prints    # the CoCo's printouts, .TXT + .pdf
./coco2_sdcard.py --cli --flash                        # program the newest firmware zip
./coco2_sdcard.py --cli --flash coco2nano-firmware-20261002.02b.zip
./coco2_sdcard.py --cli --help
```

`--dry-run` prints the plan, the home menu's entry count, and what opening
each folder would come to.

## Tests

```bash
python3 tests/test_units.py     # settings word, names, folders, WAV conversion, printouts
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
should, and that a backup holds every file byte for byte, in card order,
without changing the card.

**Every transfer leaves the CoCo's menus in A–Z order** (from 2026-10-01):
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

`test_rtl.py` settles that last question -- whether the FPGA agrees. It writes
a card with subfolders and blank tapes, then runs **the FPGA's own
`sd_store.v`** over the image (Icarus Verilog, with the SD card model from the
`coco2` project) and has it build its menu: the home page, and every folder it
can open. Every entry, its order and where each category ends must match
what this program predicted, and fsck.vfat must find nothing wrong with the
card afterwards. It needs `iverilog`
and the `coco2` project around it, and says so and stops if either is
missing; nothing else here depends on them.

## Files

| | |
|---|---|
| `coco2_sdcard.py` | the window, and the `--cli` front end |
| `sdcore.py` | everything else: scanning, naming, the plan, the transfer, COCO2.CFG |
| `printout.py` | a print job as a PDF on green-bar paper, in the CoCo's dot-matrix face; no packages needed |
| `fatscan.py` | reads a FAT32 directory from the raw card, folders included; read-only, and used by the RTL tests — nothing in a transfer needs your password now |
| `install.sh` | menu entry |
| `icon.png` | its icon: the printed case, rendered by `coco2/hardware/case/render_3d.sh` |

**There are no blank disks any more** (from 2026-10-01). Earlier versions put
ten in `/DISKS/BLANK`; the CoCo makes one itself now with **NEW BLANK DISK** in
its DISKS menu, so the option is gone. A card that already has them keeps them:
`BLANK0-9.DSK` are never overwritten or removed; untick their *(on
card)* rows to delete them. Blank tapes an older version left at the
top of `/TAPES` are kept the same way, beside the new folder.
