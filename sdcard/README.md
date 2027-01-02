# CoCo Nano

**CoCo Nano** (until 2026-12-08 *Nano SD Card*) is the desktop program for the
CoCo Nano. Besides the SD card and the board, below, it has these tabs of
its own:

- **Emulator** — the [CoCo Nano emulator](../coco2/emu/README.md) on a
  **simulated SD card** made from the same folders a transfer copies, synced
  back when its window closes ([The emulator](#the-emulator)).
- **Capture** — cartridges and tapes from a **real CoCo**, through a USB sound
  adapter: record, decode, and save as a `.CCC`, a `.CAS`, or a file added to
  a disk, each into the folder the card wants it in
  ([Capture](#capture-cartridges-and-tapes-from-a-real-coco)).
- **TNFS** — the disks a **FujiNet** sees: your DISKS folder beside a TNFS
  server's folders, to send disks there, make and tidy its folders, and sync
  both ways ([The TNFS tab](#the-tnfs-tab-a-servers-disks-for-the-fujinet))
- **Servers** — this computer's **TNFS server** (tnfsd) and its **CoCoAI
  server** (AICHAT's bridge and Ollama): whether each runs, and Start and
  Stop ([The Servers tab](#the-servers-tab-tnfs-and-cocoai))
- **Help** — the program's own pages (`help.html`), then the whole
  Operator's Manual, read from `docs/operator_manual.html`, with search.

It is a desktop program that sets up one microSD card, and the board, for the two
machines the Tang Nano 20K runs: the **CoCo 2** and the **CoCo 3**. Each is a
**profile** with its own ROMs, settings and firmware. It puts your cartridges, disks, tapes and ROMs on the card in the
folders and file names its FPGA reads — **including the subfolders you keep
them in**, which the CoCo's menu opens — writes its settings file, and adds
ten blank tapes, `BLANK0`–`BLANK9`, for `CSAVE` in `/TAPES/BLANK`.
**One card holds both machines at once**, each in its own part. And it
**programs the profile's firmware zip onto the board**, and the keyboard
Pico's firmware (one for both machines) onto the Pico, the card and the
board being two halves of the same job.

**What the machine saved comes back first.** Before anything is written to a
card, its disks and tapes are **synced** into the profile of the machine
being transferred: a game saved to a disk, a disk made with NEW BLANK DISK, a
tape recorded with `CSAVE` (see [Sync](#sync) and
[One card, two machines](#one-card-two-machines)).

| Profile | On the card | Its settings file | Firmware zips |
|---|---|---|---|
| CoCo 2 | `/CARTS` `/DISKS` `/TAPES` (shared with the CoCo 3); its own `/ROMS/COCO2` | `COCO2.CFG` | `coco2/release/coco2nano-firmware-*.zip` |
| CoCo 3 | the same shared folders; 32 KB cartridges; its own `/ROMS/COCO3`, the 32 KB `coco3.rom` in it as `COCO3.ROM` | `COCO3.CFG` | `coco3/release/coco3nano-firmware-*.zip`, or the 6309 edition's `coco3nano-6309-firmware-*.zip` (same card; the program remembers which edition was flashed last and offers it first) |

**The card says which machines it holds**: each CoCo by its settings file or its
ROM folder. The program shows "The card holds: CoCo 2, CoCo 3" whenever a card is chosen, and every transfer
writes the machine's settings file if the card has none: the profile's last
one synced off a card, or the machine's own defaults.

**The card carries the machine's operating system.** The bitstream has no
BASIC in it — Color BASIC and Extended Color BASIC are Microsoft's and
Tandy's — so a card needs a BASIC in `/ROMS/COCO2` or the CoCo will not start at
all. The least it takes is **Color BASIC, 8 KB**: give
this program your own `bas13.rom` and it writes `/ROMS/COCO2/COCOBAS.ROM`. Add
`extbas11.rom` beside it and the two are joined into the full 16 KB image, with
Extended BASIC as well. It warns you before the transfer if a card would end up
with nothing that can start, and it tells the two apart by reading them, not by
their names.

Add your `disk11.rom` and it is written as `/ROMS/COCO2/DECB11.ROM`, which **the CoCo
loads on top of BASIC at every power-up without being asked** — so a card with
those three files comes up as a CoCo with drives, the first time, with nothing
chosen and no `COCO2.CFG` on it. Nothing is remembered: the CoCo reads `/ROMS/COCO2`
every time it is switched on.

**`/ROMS/COCO2` is the machine; every other ROM is a cartridge.** This program sorts
them for you — a Color BASIC, the Extended half and an 8 KB disk ROM named
`DECB11`/`DISK11` go to `/ROMS/COCO2`; an HDB-DOS, an EDTASM, anything else goes to
`/CARTS` as a `.CCC`, whichever source folder (the ROM folder or the Custom
ROMs folder) you kept it in, and the CoCo loads it from CARTS. A ROM already in
your Cartridges folder byte for byte is copied once. A BASIC in the Custom ROMs
folder is not a cartridge and is left out. (Until firmware 20261130 these ROMs
went to `/CUSTOM`, listed by the CoCo's `ROM SETS / CUSTOM ROMS` page; that page
went to make room in the chip, the FPGA no longer reads `/CUSTOM`, and this
program leaves a card's `/CUSTOM` exactly as it is — nothing is written,
listed, synced back or removed there.) The preview shows where each file is going before
anything is written. Keeping them apart is what stops an HDB-DOS being taken
for part of the machine.

It lives at the top of the CoCo Nano repository, as `sdcard/`, beside the
two machines' folders (`coco2/`, `coco3/`). It does not need
them to run — not even **Flash Nano…**, which programs a
firmware zip from anywhere — except for `test_rtl.py`, which runs its
`sd_store.v`. Your own
cartridge, disk, tape and ROM folders are found at the top of the repository
(`cart`, `disks`, `tape`, `roms`, `custom`) until you choose others.

## Install

```bash
./install.sh
```

That adds **CoCo Nano** to your application menu, and the **`coco`** command
to `~/.local/bin`:

```bash
coco                        # the window (the terminal is left free)
coco emu coco3              # the emulator on the simulated card (coco2 by default)
coco emu --fujinet          # ... with FujiNet, FujiNet-PC started alongside
coco card /media/$USER/COCONANO --dry-run    # a card, without the window
coco flash --latest         # the latest firmware from GitHub onto the board
coco install tnfs           # build and start the TNFS server (tnfsd) for FujiNet
coco install cocoai DIR     # the local AI for AICHAT: cocoai from DIR, Ollama, a model
coco help                   # the rest; coco card --help for every option
```

The menu entry (for your user only;
`./install.sh --remove` takes it out). You can also just run
`./nano_sdcard.py`. It also makes the default folders, `~/CoCo Nano profiles`.
If you kept a backup of that folder, paste it back into your home folder
first, and your folders and settings come back (see
[The default folders](#the-default-folders-and-keeping-a-backup)).

It also installs the udev rule for flashing the board,
`/etc/udev/rules.d/99-gowin-fpga.rules` (the copy in this folder). With it
the Gowin programmer reaches the board without `sudo`, and the JTAG
interface is freed from the `ftdi_sio` driver by itself, so flashing never
needs `unbind-ftdi.sh`. `sudo` asks for your password for it; it reloads udev
and applies the rule to a board already plugged in, and is skipped when the
same rule is already there. `./install.sh --no-udev` leaves it out.

On a fresh system -- a CoCo Linux just installed from its ISO, or any Arch,
Debian/Ubuntu or Fedora -- it first lists the packages that are missing and
offers to install them with the system's package manager (`pacman`,
`apt-get` or `dnf`; sudo asks for your password): GTK 3 for Python,
`udisks2`, `dosfstools`, `alsa-utils` and numpy for the program, and `git`,
`make`, `gcc`/`g++`, `bison`, `flex`, `which`, `tar` and `zstd`, which the
Servers tab's installs build and unpack with, and `openfpgaloader`, which
flashes the board (not if Gowin's `programmer_cli` is found). `--no-packages` only lists them; `--yes` answers
yes to every question.

Then it builds the AICHAT disk's tools into `~/.local/bin`, each only if it
is missing: lwtools, CMOC and ToolShed's `decb` (`coco install
aichat-tools`; see [The Servers tab](#the-servers-tab-tnfs-and-cocoai)).
`./install.sh --no-cmoc` leaves them out.

Last, if a firewall is on (ufw or firewalld), it offers to let the local
network in to the TNFS server's port 16384 and the CoCoAI server's 8642, so a
FujiNet can reach them (`coco install firewall`; `--no-firewall` leaves it
out). Here, at a terminal, sudo asks for the password; the window can ask only
through a desktop's polkit agent, which not every desktop has.

So after `./install.sh`, the Servers tab's **Install…** needs no more
packages or passwords: the TNFS server and the CoCoAI server install from
there.

At the very end it looks for the board on USB and asks its FPGA for its ID,
and says whether it is ready to flash or what is in the way: not plugged in,
no programmer, no permission, or no answer. It writes nothing to the board.
Plug the board in and run `./install.sh` again to repeat the check.

## Using it

**A folder that is far too big is left out.** A profile folder that is your
home folder, or holds more than 4000 files, is almost certainly a wrong pick
in the folder chooser: it is not scanned or copied, and the preview says so
first, until another folder is chosen on the **Folders** tab
(`sdcore.folder_problem`).

The window has the machines and the card at the top, always in view, and the
rest in a list of tabs down the left, each with its icon: **On the card**
(what the transfer will do), **Folders**, **Options** (with the machines'
settings and the printouts), **Sync**, **TNFS**, **Servers**, **Emulator**,
**Capture**, **Board** (flashing, and formatting a card) and **Help**. It
follows the desktop's light or dark theme. The log is under the tabs: drag
the line between them to give either more room. The window remembers its
size, the log's height and the tab it was on.

1. **Machines** — one screen for both; nothing to choose. The line
   says which machines the card holds, and **Transfer all to card** copies
   both machines' files: the CoCos' shared folders, **CoCo 2 ROMs → /ROMS/COCO2** and
   **CoCo 3 ROMs → /ROMS/COCO3**, and both settings files (**Write COCO2.CFG**,
   **Write COCO3.CFG**). **Sync now** syncs every machine the card holds.
   Underneath they are still two profiles: the shared folders and options
   are copied from the CoCo 2's to the CoCo 3's (`mirror_coco`), and the
   CoCo 3's part is `coco3_rom_plan`.
2. **SD card** — insert the card; it appears in the list (press refresh if
   not). It must be **FAT32**. Cards of 64 GB and more usually come as exFAT:
   **Format FAT32…** (the **Board** tab) erases the card and formats it
   FAT32, labelled `COCONANO`, through UDisks (no password for a removable
   card at the desk), falling back to `pkexec mkfs.vfat`, which asks. **Folder…** writes to any folder instead,
   for staging.
3. **Folders** — the folders to copy: on the CoCo screen the four shared ones
   and a ROM folder for each CoCo. A new install starts out
   with the **default folders** (below). Where a default folder is still
   empty and the project has a folder for it (`coco3/cart`, `coco3/roms` …), it
   starts out with that one instead. The CoCo 3 shares the CoCo 2's
   cartridges, disks, tapes and custom ROMs, with a ROM folder of its own.
   Any row can be changed; **Use the default folders** puts every row back,
   and **Open** shows the folder. Untick a row to leave that folder on the card
   alone. A sync needs somewhere to put disks and tapes, so if those are unset
   it uses their default folders.
4. **Options** — see below.
5. **On the card** — every file, what will happen to it, and how
   many menu entries the card will have, in tabs of their own: **Disks**,
   **Tapes**, **ROMs** (`/ROMS/COCO2`/`/ROMS/COCO3`), **Carts**, and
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
machine cannot write them. The machine's printouts (`/PRINTS`, the CoCo 3's
`/PRINTS3`) are saved too (below). The
card's settings file is kept in the profile, so a card that has lost it gets
the same settings back.

### The TNFS tab: a server's disks, for the FujiNet

TNFS is the file server FujiNet reads its disks from. The **TNFS** tab puts the
profile's DISKS folder beside a TNFS server, so you choose what the FujiNet
sees and move disks between the two:

- **Server** and **Port** (UDP, 16384 unless the server says otherwise), then
  **Connect**. IPv4 is tried first: many `tnfsd` builds listen on IPv4 only.
- **On this computer** (left): every file in DISKS, its folders too
  (`DISKS/TNFS` among them). **Send to server →** copies the chosen files
  into the server folder shown on the right; a chosen folder goes as a
  folder, all of it.
- **On the server** (right): one folder at a time; double-click a folder to
  open it, **Up** to go back. The folder shown is where a send goes ("Sends
  go to"), and it is remembered. **← Get** copies the chosen server files (or
  folders) into the DISKS folder chosen on the left ("Gets go to"). **New
  folder…**, **Rename…** and **Delete…** work on the server; delete asks
  first, and takes files and *empty* folders only.

Before anything is copied, the file at the other end is looked at:

| Already there | What happens |
|---|---|
| nothing | copied |
| the same bytes | skipped |
| a different file of that name | asked: one list, each ticked to replace or not. On the server it is replaced; here, yours is kept as `NAME~` |
| a folder of that name | skipped, and said so |

A file is written on the server as a hidden `.NAME.part` and renamed when it
is whole, so a send cut short never leaves half a disk under the real name.

**Sync** at the bottom does whole folders, both ways, with the server folder
(**This folder** takes the one shown above) and the folder in DISKS they go
into (`TNFS`):

**Sync from TNFS** brings the server's disks into the profile's DISKS folder,
and the next transfer puts them on the card as `/DISKS/TNFS`:

| On the server | What happens |
|---|---|
| a `.DSK` the folder does not have | fetched |
| one fetched before, changed on the server, not changed here | fetched again |
| one fetched before and **changed here** (the CoCo saved to it, synced back) | kept: the server's is not fetched |
| one fetched before and deleted here | left deleted |
| a disk here of the same name that did not come from the server | kept: never overwritten |
| a disk over 256 KB, or empty | left on the server: the FPGA cannot mount it |

**Sync to TNFS** is the way back: each disk in `DISKS/TNFS` that the CoCo
saved to since it was fetched goes back to the server path it came from, so
the FujiNet sees the saves -- but only if the server's copy is still the one
fetched. Changed on both sides, or gone from the server: not sent, and the log
says so. A disk that never came from the server is not sent by the sync (send
it with **Send**).

**Neither sync ever deletes anything**, here or on the server. What was
fetched, with the server's size and time for each, is kept in
`DISKS/TNFS/.tnfs-sync.json`. The server's folders are kept one level deep
(`/DISKS/TNFS/GAMES`), as far as the menu opens; a disk deeper on the server
goes into its top folder. It stops at 1000 disks, so point it at the CoCo
folder of a big public server (most public servers are read only: sending,
folders and deletes need your own). The client is `tnfs.py`, the standard
library only, over UDP. The server is kept in the settings (`"tnfs"`), the
password too if the server needs one -- in plain text, and in the
`settings.json` backup.

```bash
coco tnfs --tnfs-host tnfs.example.org --tnfs-path /coco   # sync from; remembered after
coco tnfs                                                  # the same server again
coco tnfs --tnfs-push                                      # sync to: the CoCo's saves back
coco tnfs --tnfs-ls /coco                                  # list a server folder
coco tnfs --tnfs-mkdir /coco/mine                          # make a folder (and those above it)
coco tnfs --tnfs-send ~/disks/game.dsk ~/disks/GAMES --tnfs-to /coco/mine
                                                           # differing ones skipped unless --tnfs-replace
```

### The Servers tab: TNFS and CoCoAI

Servers that run on **this computer**, each on a card of its own: what it is
doing (a green **Running**, a grey **Stopped**, a red **Not installed**),
what it serves, and **Start** and **Stop** (`servers.py`,
`servers_page.py`). The state is read again every few seconds. Closing the
program leaves both as they are.

- **TNFS server**: tnfsd, which FujiNet reads disks from. When it is the
  systemd user unit `tnfsd.service` (as set up for `~/FUJISD`), Start and
  Stop are `systemctl --user start`/`stop`, and **Start when I log in** is
  `enable`/`disable`; the folder is read from the unit. With no unit,
  Start runs `tnfsd FOLDER` itself (the folder is `"servers"` →
  `"tnfs_folder"` in the settings, `~/FUJISD` unless set) and Stop ends that
  process. Stop asks first: a FujiNet loses a disk it has mounted. The card
  shows this computer's address, for a host slot in FujiNet's CONFIG, and
  **Open the folder**. On the TNFS tab, **This computer** lists it
  (`127.0.0.1`: tnfsd listens on IPv4 only).
- **CoCoAI server**: the PC end of AICHAT, the CoCo's AI chat over FujiNet
  (`~/cocoai`, `"servers"` → `"cocoai_dir"`): its bridge,
  `bridge/aichat_bridge.py`, up when port 8642 answers `AICHAT bridge OK`,
  and Ollama (`~/.local/ollama/bin/ollama`, or on PATH), up when
  `http://127.0.0.1:11434/api/version` answers. Start starts Ollama if it is
  not answering (its systemd unit if it has one, else `ollama serve` here),
  then the bridge with the chosen **Model** (`"ai_model"`; `llama3.1:8b`
  unless set); Stop ends the bridge, and Ollama if this program started it.
  The Model dropdown lists Ollama's models, read again with the state;
  chosen while running, the bridge restarts on it at once. Its last entry,
  **Download another model…**, runs `ollama pull NAME` (a list of small and
  large ones with their sizes, `servers.SUGGESTED_MODELS`, or any name),
  its progress in the log. A bridge started from a terminal
  (`bridge/start.sh`) shows as running and is stopped there. The card gives
  the address for AICHAT, this computer's on port 8642.

  **The AICHAT disk**, under it, builds the CoCo's side: `make
  BRIDGE=host:port aichat.dsk` in the cocoai project (`~/.local/bin` on the
  PATH for cmoc and decb), with this computer's address on the bridge's
  port, any typed in, or none (Pollinations). It checks the address is in
  `aichat.bin`, then copies the disk as `AICHAT.DSK` into the DISKS folder
  (the next transfer puts it on the card) and the TNFS server's folder,
  each one a tick (`"aichat_bridge"`, `"aichat_to_disks"`,
  `"aichat_to_tnfs"` in the settings); a copy there that differs is kept as
  `AICHAT.DSK~` (`CoCoAIServer.build_disk`).

**Install…** (a card that says Not installed; **Update…** once it is
there) sets the server up, all in your own folders, with no sudo, its
progress in the log (`TNFSServer.install`, `CoCoAIServer.install`):

- **TNFS server**: `git clone` of FujiNet's
  [spectranet](https://github.com/FujiNetWIFI/spectranet) into
  `~/.local/share/coconano/src` (a `git pull` the next time), `make OS=LINUX`
  in `tnfs/tnfsd`, `tnfsd` installed in `~/.local/bin`, the folder it serves
  made (`~/FUJISD`, or the one chosen), the user unit
  `~/.config/systemd/user/tnfsd.service` written for it unless there is one
  already, and started. It needs `git`, `make` and `gcc`.
- **CoCoAI server**, the whole local AI: the cocoai project cloned from its own
  repository, [tazrog/cocoai](https://github.com/tazrog/cocoai) (or copied from a
  folder you choose), into `~/cocoai` (one there already is moved to
  `~/cocoai.old-DATE`, never deleted; the source is remembered as
  `"cocoai_src"`), the bridge's `requirements.txt`, if it has one, installed
  into `~/cocoai/.venv` (which the bridge then runs with), Ollama for Linux
  downloaded from ollama.com into `~/.local/ollama` if there is none
  (`.tar.zst`, else `.tgz`), the chosen model pulled, and the server
  started. With no `cmoc`, it builds CMOC (below) for AICHAT.DSK, and it
  says if `decb` (ToolShed) is still missing.

Both installs end by letting the server's port in through the firewall
when one is on (ufw, from `/etc/ufw/ufw.conf` and `user.rules`, or
firewalld): `ufw allow from <this network> to any port N proto P`, or
`firewall-cmd --permanent --add-port`, run through `pkexec` in the window
or `sudo` at a terminal, so the password is asked once
(`servers.open_firewall`). While a port is shut, the card shows a
**Firewall** row. The TNFS server is also enabled to start at login.

**AICHAT.DSK's tools**, each built into `~/.local` only if it is missing
(`servers.install_aichat_tools`), by the CoCoAI Install…/Update… and by
**Build AICHAT.DSK** itself: **lwtools** 4.26 from lwtools.ca (SHA-256
checked; a copy on PATH without its execute bits is passed over), **CMOC**
(below), and ToolShed's **decb**, `git clone --branch v2_5` of
nitros9project/toolshed with only its libraries and `decb` built (no FUSE).
They need `git`, `make`, `gcc`/`g++`, and for CMOC `bison`, `flex` and
`which`; a missing one is named with the command that installs it.

From a terminal, the same:

```bash
coco install tnfs [--serve DIR]
coco install cocoai [~/src/cocoai] [--model llama3.2:3b]
coco install cmoc [--force]
coco install lwtools [--force]
coco install toolshed [--force]
coco install aichat-tools      # lwtools, CMOC and decb, the missing ones
coco install firewall          # let the FujiNet reach both servers
```

**CMOC**, the 6809 C compiler AICHAT is built with (`servers.install_cmoc`),
is built from its source release, `cmoc-0.1.102.tar.gz` from sarrazip.com:
the site is http only, so the download must match the SHA-256 in
`servers.CMOC_SHA256` or nothing is built. Then `./configure
--prefix=~/.local`, `make` and `make install` put `cmoc` in `~/.local/bin`.
It needs lwtools (`lwasm`, `lwlink`), `make` and `g++`. `./install.sh` does
this too when there is no `cmoc` (`--no-cmoc` leaves it out), as does the
CoCoAI server's Install….

A server this program starts without systemd writes its log and process id
to `~/.local/state/coconano/`, so a later run can still stop it.

### One card, two machines

One card holds the CoCo 2 and the CoCo 3 together, and the board
changes machine by **Flash Nano…** alone, the card staying in:

| On the card | Whose |
|---|---|
| `/CARTS` `/DISKS` `/TAPES` | both CoCos': a disk saved on one is there on the other |
| `/FUJI` | F5's FujiNet cartridge, one each: `FUJI2.CCC`, and `FUJI3.CCC` for the CoCo 3 |
| `/ROMS/COCO2`, `COCO2.CFG`, `/PRINTS` | the CoCo 2's |
| `/ROMS/COCO3`, `COCO3.CFG`, `/PRINTS3` | the CoCo 3's |

**Transfer all to card** copies everything -- the shared folders, `/ROMS/COCO2`,
`/ROMS/COCO3` and both settings files -- each machine synced first, with the usual
question before anything is removed. A machine with nothing to put on and
nothing on the card yet is left off. It never takes another machine's files
off.
**Remove files not in your folders** keeps whatever the other CoCo's profile
puts in the shared folders (`coco_shared_names`).

**There is no auto start any more** (taken out of the CoCos and of this
program on 2026-11-16): a card's `/AUTO` from before is read by no machine,
and nothing here touches it. Nor is a `/TANG09` folder or `TANG09.CFG`, from
the Tang09 machine this board used to run: no machine reads them, and a
transfer leaves them as they are.

**A card from before** still works. Until 2026-12-11 the ROMs were in
`/ROM2` and `/ROM3` at the top of the card (and before that, loose in `/ROMS`). Each
CoCo's FPGA from 2026-12-11 on reads `/ROMS/COCO2` (`/ROMS/COCO3`) first, then
its old `/ROM2` (`/ROM3`), then ROMs loose in `/ROMS`. The next transfer writes the
new folders, and the old ones are left alone, unused once the new folder is
there. **Flash the new firmware too:** firmware from before 2026-12-11 reads
only `/ROM2` and `/ROM3`, so on a card this program has just made it finds no BASIC.

### The CoCo's printouts

The FPGA has a virtual printer. Whatever the CoCo
prints — `LLIST`, `PRINT #-2` — it files on the card as one text file a print
job: `/PRINTS/PRINT01.TXT`, `PRINT02.TXT`, ... Each CoCo has its own folder:
the CoCo 2 prints into `/PRINTS` and the CoCo 3 into `/PRINTS3`, so on a card
the two share their printouts never mix. A CoCo only prints if its folder is
there, so **every transfer makes both**.

**Save the CoCo 2's printouts** and **Save the CoCo 3's printouts, as text and
PDF, to** (both on by default), one row for each CoCo on the Options tab, copy the
machine's own print jobs to its own folder on this computer at each sync:
the CoCo 2 profile the card's `/PRINTS` into `PRINTS/COCO2`, the CoCo 3
profile `/PRINTS3` into `PRINTS/COCO3`, in the default folders, unless you pick
others. If you already have the older `~/CoCo2 prints` or `~/CoCo3 prints`,
that one is kept. Each row's **Save now** does it without a transfer, for that CoCo. From
the command line, `--prints DIR` saves the CoCo 2's, and with `--profile coco3`
the CoCo 3's. Each job comes as:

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
| Keep my subfolders as folders on the card | `disks/Games/zork.dsk` goes to `/DISKS/GAMES/ZORK.DSK`, and the CoCo's menu shows `GAMES` as a row that opens. Two levels deep, and not for either ROM folder — that is all the FPGA lists. Off, every file goes straight into `/CARTS`, `/DISKS`, `/TAPES`, `/ROMS/COCO2` (`/ROMS/COCO3` on the CoCo 3) and `/CUSTOM`. |
| Add blank tapes BLANK0–BLANK9 | Ten empty 256 KB tapes in `/TAPES/BLANK`, a folder of their own so they cost the menu **one** entry instead of ten. Mount one on the CoCo and `CSAVE` records into it; after the save the CoCo renames it `TAPEnn`, in the same folder. A blank tape already on the card is **never** overwritten, because it may hold a recording. One thing a tape in a folder does not do: the CoCo puts the tape it remembers back on the deck at power-up only from the top of `/TAPES`. |
| Replace card files that differ | A card file with the same name but different contents is replaced. Off: the card's copy stays. Identical files are always skipped. |
| Tidy every folder | **The menus are A–Z after every transfer anyway** (see below). Tidy also rewrites the categories that did not change, renames long file names to proper 8.3 names, and merges a hand-made `/cart` into `/CARTS`. **Every file is kept**; only byte-for-byte duplicates are dropped. |
| Remove card files that are not in my folders | Deletes cartridges, disks, tapes and ROMs on the card that are not in your folders, **inside the card's folders as well as at the top**. You are shown the list, with the folder each file is in, and asked first. A folder left empty by this is removed too, so the menu has no empty page. Disks the CoCo made (`NEWnn.DSK`) and tapes it records into (`CSAVE.CAS`, `BLANK0-9.CAS`, and `TAPEnn.CAS` -- a blank the CoCo renamed after a save), and the blank disks `BLANK0-9.DSK`, are always kept. |
| Save the CoCo's printouts | See above. On by default; it only ever reads the card and writes to the folder you choose. |
| Write COCO2.CFG | Writes the settings chosen in **Settings…** — the same eight settings, with the same names, as the CoCo's SETTINGS menu: artifact color, aspect ratio, VDG chip (on the CoCo 3, monitor: RGB or composite), video standard, keyboard layout, display (HDMI TV or PC monitor) and HDMI audio. (Speed poke went from the CoCo's menu, and from here, on 2026-11-30; its bits are written as zero.) **Read from card** loads the card's current ones. Unticked, a card with no settings file still gets one, so it says which machine it is for. |

**The ROMs are not a setting.** The CoCo builds its machine out of `/ROMS/COCO2` (`/ROMS/COCO3` on the CoCo 3) at
every power-up — the BASIC, plus the Extended half if the card has it, plus a
disk ROM named `DECB11.ROM` or `DISK11.ROM` on top. Anything else — an
HDB-DOS, an EDTASM — goes to `/CARTS` and is loaded from CARTS. **There are no ROM sets
any more**: firmware since 20261130 has no ROM SETS / CUSTOM ROMS page and
ignores `COCO2.CFG` bytes 10-13, which once named one; this program writes
them as zero. A folder in your Custom ROMs folder is simply searched, its ROMs
sorted like the rest. Writing `COCO2.CFG` never asks for your password.

### Flash Nano… and Flash keyboard Pico…

**Flash Nano…** programs the profile's **firmware zip** onto the Tang Nano 20K
over USB. Each machine's project writes one for every build in its
`release/` folder (the table at the top); a zip holds the bitstream, a
`manifest.json` with its SHA-256 and the project's own `flash.sh`, so it
flashes on any PC, with or without the project. The line beside the button names the newest zip found here for each machine.

**It asks where the firmware comes from, and the latest GitHub release is the
default**: choose the machine (CoCo 2, CoCo 3, or the CoCo 3's 6309 edition)
and it looks up the newest release of
[tazrog/coconano](https://github.com/tazrog/coconano/releases), downloads that
machine's zip into `~/CoCo Nano profiles/Firmware/<tag>/` (once: a zip already
there is used again), and goes on as for any zip (`github_fw.py`). The
repository is private, so the download goes through the GitHub CLI when it is
logged in (`gh auth login`), else the GitHub API with `$GITHUB_TOKEN`; once
the repository is public it needs neither. From a terminal:
`./nano_sdcard.py --cli --profile coco3 --flash --latest` (`--edition 6309`
for the 6309 edition). The dialog remembers the last choice.

**Or choose "A firmware zip on this computer…"**: the file chooser opens on the profile's newest zip, in the folder you last
used for it, else its project's `release/`. Choose the zip as it is — no
unzipping. The program checks the manifest (a Tang Nano 20K's GW2AR-18C, a
format it knows, and a bitstream whose SHA-256 and size match; an older,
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
([tools/pico/README.md](../coco2/tools/pico/README.md) says how each machine's keys
travel where only that machine reads them), so switching the
board's machine never touches the Pico. **Flash keyboard Pico…** is for when
that firmware itself is updated. Take the keyboard off the Pico, hold the Pico's BOOTSEL
button while plugging it into the PC, and it appears as a drive, `RPI-RP2`;
the program waits up to two minutes for it and copies the `.uf2` on, and the
Pico restarts on it. The `.uf2` is the one this project builds
(`tools/pico/build/coco_kbd.uf2`), else the one in a CoCo 2 firmware zip.
Unplug the board's own power first: the PC powers the board through the Pico
while it is plugged in.

From a terminal: `./nano_sdcard.py --cli --flash ZIP` with no card, or
`--flash` alone for the profile's newest zip, and `--flash-sram` the same way
to load it into the FPGA until the next power off; `--pico` copies the
keyboard firmware onto a Pico in BOOTSEL. `--profile` picks the machine.


## The default folders, and keeping a backup

`./install.sh` (and the program, the first time it starts) makes one folder
in your home folder holding everything the program copies from:

```
~/CoCo Nano profiles/
  DISKS          → /DISKS          (both CoCos)
  DISKS/TNFS     → /DISKS/TNFS     disks synced from a TNFS server (the TNFS tab, above)
  TAPES          → /TAPES          (both CoCos)
  CARTS          → /CARTS          (both CoCos)
  ROMS/COCO2     → /ROMS/COCO2     the CoCo 2's BASIC and disk ROM
  ROMS/COCO3     → /ROMS/COCO3     the CoCo 3's 32 KB ROM and disk ROM
  FUJI           → /FUJI           FUJI2.CCC and FUJI3.CCC, the FujiNet cartridge F5 loads
  PRINTS/COCO2, PRINTS/COCO3       each CoCo's printouts
  settings.json  a copy of the program's settings
  README.txt
```

It is laid out like the card. **Until 2026-12-11 it was one folder a machine**
(`CoCo 2/Disks`, `CoCo 2/System ROMs`, `CoCo 3/System ROMs` ...). The first
time the program (or `./install.sh`) runs, each old folder is **moved** to its
new place, and the settings that pointed at it follow. A folder whose new place
already has files in it is left where it was, and still used. There is no
default Custom ROMs folder any more: a ROM that is not part of the machine can
go in the machine's ROM folder, and still goes to `/CARTS` as a cartridge. An
old `CoCo 2/Custom ROMs` is left where it is and stays chosen.

Every time the settings are saved, a copy goes into `settings.json` there.
Folders in your home folder are written as `~/…`, so the copy works under
another user name too. **To keep a backup, copy the whole `CoCo Nano profiles`
folder.** After installing again, or on another computer, paste it back into
your home folder *before* starting the program. With no settings of its own
yet (`~/.config/coco2-sdcard/config.json`), the program starts with the ones
in `settings.json`: the same folders, options and machine settings. A folder
in that backup that isn't on this computer becomes its default folder. Once
the program has settings of its own, those are used and `settings.json` is
only written, never read. To restore a backup over them, delete `config.json`
first. `./install.sh --remove` leaves the folder alone.

## What it does to your files

| Folder on the card | Files | Rules |
|---|---|---|
| `/CARTS` | `.ccc` `.rom` `.bin` → `.CCC` | at most 16 KB |
| `/DISKS` | `.dsk` `.jvc` `.vdk` → `.DSK` | at most 256 KB (35/40-track single-sided); bigger disks are refused because the FPGA cannot mount them |
| `/TAPES` | `.cas` `.wav` | WAV must be 8-bit mono PCM at 8000/11025/22050/44100/48000 Hz — anything else is **converted** on the way |
| `/ROMS/COCO2` (`/ROMS/COCO3` on the CoCo 3) | `.rom` `.ccc` | **The machine itself**, and nothing else. The FPGA has no BASIC of its own and builds one from here at every power-up: 16 KB is Extended + Color BASIC; an 8 KB file is read to see what it is and goes to `$A000` (Color BASIC), `$8000` (Extended) or on top as the disk ROM (an 8 KB `DECB11`/`DISK11`). `bas13.rom` and `extbas11.rom` are not copied under their own names: they become `COCOBAS.ROM`, 16 KB with both or 8 KB with just Color BASIC. `disk11.rom` becomes `DECB11.ROM`, and also goes to `/CARTS` as `DISKBAS.CCC`. |
| `/FUJI` | `FUJI2` and `FUJI3`, `.ccc` `.rom` `.bin` → `.CCC` | The FujiNet cartridge F5 loads: `FUJI2.CCC` on the CoCo 2 (at most 16 KB), `FUJI3.CCC` on the CoCo 3 (32 KB). Any other name is not copied. Not in the CoCo's menus |
| `/CUSTOM` | — | **Not written** since firmware 20261130, which does not read it. Every ROM that is not part of the machine goes to `/CARTS` as a `.CCC` instead. A card's existing `/CUSTOM` is left exactly as it is |

- **Subfolders are searched too**, however deep, and **each folder supplies
  only its own kind**: the Cartridges folder `.ccc` `.bin` `.rom`, the Disks
  folder `.dsk` `.jvc` `.vdk`, the Tapes folder `.cas` `.wav`, and the two ROM
  folders `.rom` `.ccc`. Anything else found in a folder is **left out**, and
  the preview says so in one line -- for example "22 cartridges in the Disks
  folder (MYCARTS)" -- so move such files to the right folder to copy them.
  A `.rom` under the cartridge folder is a cartridge and a
  `.ccc` under a ROM folder stays a ROM; anything from the **custom** folder
  is never part of the machine, and goes to `/CARTS`. Hidden folders are skipped, a file reached through two chosen
  folders is copied once, and an unticked folder is not searched at all.
- **Your subfolders become folders on the card**, which the CoCo's menu opens:
  `disks/Games/zork.dsk` becomes `/DISKS/GAMES/ZORK.DSK`. Folder names are
  shortened the same way file names are — eight upper-case letters and digits,
  so `disks/Games/Adventure` is `/DISKS/GAMES/ADVENTUR`. Two things the FPGA
  decides, not this program:
  - **Two levels**, because that is as deep as the menu can open. Anything
    deeper is put in the second-level folder, and the preview's Note column
    says where it came from.
  - **No folders for ROMs.** The menu lists none in `/ROMS/COCO2` (`/ROMS/COCO3` on the CoCo 3), so ROMs are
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
- **The 127-entry limit, and one menu per folder.** The FPGA keeps one list of
  127 entries (a 128th is kept for F5's cartridge), filled in the order: cartridges loose in the root, `/CARTS`,
  `/DISKS`, `/TAPES`, `/ROMS/COCO2` (`/ROMS/COCO3` on the CoCo 3). **A folder is one entry**, however much is in
  it, which is what makes folders worth using on a full card. Opening a folder
  puts its contents in place of that whole card folder's own list, so each
  folder is really a menu of its own with its own 127 — the preview counts the
  home menu, and warns separately about a folder too full to open. Anything
  past 127 does not appear. The preview shows the count in red when
  you are over, and marks the entries that would be cut off.
- **Two folders with one meaning** (`/cart` and `/CARTS`): the FPGA reads only
  the one that comes later on the card, so new files go into that one. Tidy
  merges them.

## From a terminal

```bash
./nano_sdcard.py --cli /media/you/COCO2 --dry-run      # show the plan only
./nano_sdcard.py --cli /media/you/COCO2 --tidy --cfg --settings 0x0001
./nano_sdcard.py --cli /media/you/COCO2 --no-folders   # five flat folders
./nano_sdcard.py --cli /media/you/COCO2 --no-blank-tapes
./nano_sdcard.py --cli /media/you/COCO2 --sync      # bring the card's disks and tapes back
./nano_sdcard.py --cli /media/you/COCO2 --sync --no-merge   # a disk changed on both sides: the card's
./nano_sdcard.py --cli /media/you/COCO2 --prints ~/prints    # the CoCo's printouts, .TXT + .pdf
./nano_sdcard.py --cli --flash                        # program the profile's newest firmware zip
./nano_sdcard.py --cli --profile coco3 --flash        # the CoCo 3's
./nano_sdcard.py --cli --pico                         # its keyboard firmware, onto a Pico in BOOTSEL
./nano_sdcard.py --cli --tnfs --tnfs-host HOST        # a TNFS server's disks into DISKS/TNFS
./nano_sdcard.py --cli --tnfs --tnfs-push             # ... and the CoCo's saves back to it
./nano_sdcard.py --cli --flash coco2nano-firmware-20261002.02b.zip
./nano_sdcard.py --cli --help
```

`--dry-run` prints the plan, the home menu's entry count, and what opening
each folder would come to, without syncing. A real transfer syncs first; a
transfer only ever writes its own machine's part of the card (`--switch` and
`--drop-leftovers`, from when a card held one machine, are still taken and do
nothing).
## F5's FujiNet cartridge: Update a FujiNet ROM…

**F5** on the CoCo Nano loads `/FUJI/FUJI2.CCC` (CoCo 2) or `/FUJI/FUJI3.CCC`
(CoCo 3) and cold starts on it. **Update a FujiNet ROM…** on the Folders tab,
or `coco fuji FILE...`, makes that file from a FujiNet ROM, `.rom` or `.ccc`
(`fujirom.py`). ROMs are known by their SHA-1:

| ROM, as released | For the FujiNet edition | For FujiNet Fast |
|---|---|---|
| `hdbdw3cc2.rom`, HDB-DOS 1.5: the regular FujiNet's | `FUJI2.CCC`, with the CoCo Nano fix | `FUJI2.CCC`, on the Becker port |
| `hdbdw3cc3.rom` | `FUJI3.CCC`, as it is | `FUJI3.CCC`, on the Becker port |
| `fujidos-bitbanger-coco2`, FujiDOS 1.2 | `FUJI2.CCC`, with the fix | `FUJI2.CCC`, on the Becker port |
| `fujidos-bitbanger-coco3` | `FUJI3.CCC`, as it is | `FUJI3.CCC`, on the Becker port |

A ROM already made for the chosen edition is only named. The edition is the
one in **for the board's firmware** (`coco fuji --regular` or `--fast`); until
one is chosen, it is the one the `FUJI2.CCC` in the FUJI folder or on the card
is for. A serial ROM on FujiNet Fast gives only `?IO ERROR`. The changes are in
`fujirom_deltas.json`, which `apps/hdbdos/make_deltas.py` writes.

Anything else is refused, with the reason, rather than patched by guesswork.
The result is checked by its own SHA-1. The file chosen is never changed, and a
different `FUJI2.CCC` already there is kept as `FUJI2.CCC~`.

## The emulator

The **Emulator** tab starts the emulator (`coco2/emu/build/coconano-emu`,
or `coconano-emu` on the `PATH`) as the CoCo 2 or the CoCo 3, on
`~/CoCo Nano profiles/Emulator SD card`: a folder laid out as a real card,
`/ROMS/COCO2` and `/ROMS/COCO3` included (the emulator reads each machine's own ROM
folder, then `/ROMS`). Before it starts, the card is synced back and brought
up to date from the folders, as a transfer does (`emulator.stage`: the same
`profile_plan` and `coco3_rom_plan` as a real card); when the emulator's
window closes, what it saved comes back into the profiles (`sync_back`), and
the Sync tab lists it. **Rebuild…** syncs, empties the card and makes it
again; **Build emulator** runs `coco2/emu/build.sh`. **Save recordings in** is
where the emulator's Ctrl-R screen recordings go (`~/Videos/CoCo Nano` at
first; `coco emu --videos DIR` sets it too), passed to it as `--videos`. The emulator is started
with `--coco2` or `--coco3`, which it takes on its command line.

The tab's **FujiNet** section drives the emulator's FujiNet (the REV 7
board's, on the CoCo's serial port; see the emulator's README). **FujiNet on**
passes `--fujinet=HOST:PORT` (**FujiNet-PC at**, `localhost:65504` at first),
and off `--no-fujinet`: always one or the other, so the tab's choice wins over
what the emulator remembers. With **Start FujiNet-PC with the emulator**, a
server on this computer is started first from its folder (`fujinet -c
fnconfig.ini`, its output in `~/.cache/coconano/fujinet-pc.log`), unless its
port is already taken, and stopped when the emulator closes (or with the
window, if the emulator is not running). **Build FujiNet-PC** runs
`coco2/emu/build_fujinet.sh`; the folder chooser is for a FujiNet-PC built
elsewhere. **Get FujiDOS** downloads the bit-banger ROMs of the newest
`RichStephens/fujidos-coco` release into the profile's CARTS folder as
`FUJIDOS2.CCC` and `FUJIDOS3.CCC`, and into the FUJI folder, updated, as the
`FUJI2.CCC` and `FUJI3.CCC` the board's F5 loads, if they are not there yet. (In
the emulator itself F5 is the reset button.) The choices are kept in `config.json` under
`emulator.fujinet`; `coco emu --fujinet[=HOST:PORT]` / `--no-fujinet` set
them too.

## Capture: cartridges and tapes from a real CoCo

The **Capture** tab is `~/coco-rec` (`record.sh`, `autostop.py`,
`cocotape.py`) in the window: `capture.Recorder` records from the USB
adapter with `arecord` (automatic gain off, the gain set with `amixer`),
waits for the CoCo's tones and stops a second after they end; `cocotape.decode`
finds the files on the recording, and for a dump of `$C000` the cartridge,
its true size found from its mirrors or the empty space after it, lost blocks
filled from a mirror copy. A cartridge is dumped on the CoCo, with its pin 8
taped over so it does not start, with

```
CSAVEM "CART",&HC000,&HFEFF,&HC000
```

Each file found can be saved as

| Save as | Into | |
|---|---|---|
| Cartridge (`.CCC`) | the Cartridges folder | only for a cartridge dump |
| Tape (`.CAS`) | the Tapes folder | one file, or the whole tape |
| On a disk | the Disks folder | added to a disk image (a new one, or one picked): machine code as `NAME.BIN` in `LOADM` format, a program as `NAME.BAS`, data as `NAME.DAT` (`capture.add_to_disk`, through `rsdos.Image`) |

— each folder the Folders tab's, or its default folder; **Change…** picks
another for one save. Recordings are kept in `~/CoCo Nano profiles/Recordings`,
and **Open recording…** decodes one (WAV; FLAC or MP3 with `ffmpeg`).
`cocotape.py` still works from a terminal as it did in `~/coco-rec`.

## Tests

```bash
python3 tests/test_units.py     # settings word, names, folders, WAV conversion, printouts
python3 tests/test_profiles.py  # both machines on one card, sync, their firmware zips
python3 tests/test_merge.py     # Disk BASIC disks read and merged, and the sync that merges
python3 tests/test_capture.py   # a cartridge as tape audio decoded and saved, disks, help, the emulator's card
python3 tests/test_card.py      # a real FAT32 image, loop-mounted with udisks
python3 tests/test_rtl.py       # and the FPGA's own code reading that card
python3 tests/test_servers.py   # the Servers tab's tnfsd and CoCoAI server, and Install…, against a fake systemctl, git and stand-ins
python3 test_tnfs.py            # the TNFS client against a small server of its own (reads and writes), the syncs' rules, send and get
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
a card's `/TANG09` left alone, the CoCo 3 added to the same card, leaving
the CoCo 2's part alone, a pruning CoCo 2 transfer keeping the CoCo 3's
cartridge; ROM sets; the dates deciding when there is no record;
and each machine's firmware zip, and that every machine gets the one Pico
firmware.

**Every transfer leaves the CoCo's menus in A–Z order**:
in each folder, its folders first and then its files, with the blank tapes
last. FAT puts a new file in the first free directory slot, which may be a hole
left by a file deleted earlier, so a file can only be put in its place by
rewriting its folder. So each category -- `/CARTS`, `/DISKS`, `/TAPES`,
`/ROMS/COCO2` (`/ROMS/COCO3` on the CoCo 3) -- is planned plainly first, and rewritten in order if the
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

`test_rtl.py` settles that last question -- whether the FPGA agrees. It writes
a card with subfolders and blank tapes, then runs **the FPGA's own
`sd_store.v`** over the image (Icarus Verilog, with the SD card model from the
`coco2` project) and has it build its menu: the home page, and every folder it
can open. Every entry, its order and where each category ends must match
what this program predicted, and fsck.vfat must find nothing wrong with the
card afterwards. A disk left in `/AUTO` must be ignored: there is no auto
start. It needs `iverilog`
and the `coco2` project around it, and says so and stops if either is
missing; nothing else here depends on them.

## Files

| | |
|---|---|
| `nano_sdcard.py` | the window, and the `--cli` front end |
| `ui_pages.py` | the window's Emulator, Capture and Help tabs |
| `emulator.py` | the simulated SD card, starting the emulator on it, FujiNet-PC and FujiDOS for its FujiNet |
| `capture.py` | recording from a USB sound adapter; saving as .CCC, .CAS, or onto a disk |
| `cocotape.py` | CoCo cassette audio to files and back (from `~/coco-rec`) |
| `helpdoc.py`, `help.html` | the Help tab: its own pages, and the Operator's Manual read from its HTML |
| `sdcore.py` | everything else: the machines' rules, scanning, naming, the plan, the transfer, the settings files, sync, one card for both machines, firmware |
| `tnfs.py`, `test_tnfs.py` | a TNFS client (UDP, standard library only; reads, writes, folders), the syncs with DISKS/TNFS both ways, and send/get with their checks |
| `tnfs_page.py` | the window's TNFS tab: DISKS beside the server's folders |
| `servers.py`, `servers_page.py` | the Servers tab: tnfsd and the CoCoAI server (AICHAT's bridge and Ollama), their state, Start and Stop (systemd units, or processes of its own), Install… (tnfsd built from source; cocoai, Ollama and a model), `coco install` |
| `rsdos.py` | Disk BASIC disk images file by file: reading one, and merging two |
| `printout.py` | a print job as a PDF on green-bar paper, in the CoCo's dot-matrix face; no packages needed |
| `fatscan.py` | reads a FAT32 directory from the raw card, folders included; read-only, and used by the RTL tests — nothing in a transfer needs your password |
| `install.sh` | menu entry |
| `icon.png` | its icon: the REV 6 case, closed, rendered by `hardware/coconano_pcb/render.py icon` |
