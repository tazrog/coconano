"""Card layout logic for the CoCo 2 FPGA SD card tool.

Everything here is independent of the window, so it can be driven from the
command line and tested against a disk image.

What the FPGA expects (from coco2/src/sd/sd_store.v):

  * FAT32.  It reads short 8.3 names only, so every file is given one: up to
    eight upper-case letters and digits, and an extension it recognises.
  * /CARTS  *.CCC   cartridges, at most 16 KB
    /DISKS  *.DSK   RS-DOS images, at most 512 sectors (256 KB)
    /TAPES  *.CAS *.WAV   WAV as 8-bit mono PCM with a plain 44-byte header
    /ROM2   *.ROM *.CCC   16 KB replaces BASIC, smaller loads as a cartridge
            (/ROMS on a card from before, read when there is no /ROM2)
    /COCO2.CFG      settings: "CC2CFG01", settings word, the ROM set (10-13)
    Singular folder names (CART, DISK, TAPE) also work,
    so a card that already uses them keeps them.
  * Folders inside /CARTS, /DISKS and /TAPES, two levels deep, which the menu
    lists with the files and opens (FPGA build 260919.01a on).  Not in /ROMS
    and not in the root, and a hidden or dotted folder is passed over.
  * ONE catalogue of 128 entries (64 before FPGA build 260918.04a), filled in
    the order root *.CCC, CARTS, DISKS, TAPES, ROMS, each folder in on-card
    directory order, a subfolder counting as one entry.  Anything past 128
    does not appear in the menu.  Opening a folder swaps its contents in for
    that category's own list, so each folder is really its own menu.
  * CSAVE records only into a tape named CSAVE.CAS or BLANK0.CAS-BLANK9.CAS,
    and only within the file's existing length: the FPGA cannot grow a file.
  * /PRINTS (the CoCo 2) and /PRINTS3 (the CoCo 3), where each machine's
    virtual printer files every print job as PRINTnn.TXT
    (FPGA build 20261002.02b on).  The CoCo only prints to the card if the
    folder is there, so every transfer makes it.
  * /AUTO, the one program the CoCo 2 starts by itself at power-up unless
    SHIFT is held -- until 2026-11-16, when auto start was taken out.

One card serves three machines on the same board, each a PROFILE here with
its own folders, settings and firmware (PLATFORMS below):

  * CoCo 2   the layout above, COCO2.CFG
  * CoCo 3   the same folders, SHARED with the CoCo 2 (coco3/src/sd/sd_store.v),
             32 KB cartridges, its own /ROM3 with the 32 KB CoCo 3 ROM, COCO3.CFG
  * Tang09   everything in /TANG09, which TangOS takes as its root: programs
             and files in folders under 8.3 names (tang09/os), TANG09.CFG in
             the card's root -- a mark this
             program writes; TangOS has no settings file and ignores it

The card says which machine it was last set up for by the .CFG file in its
root.  Before anything is written to it, its disks and tapes are SYNCED back
into that machine's profile (sync_card), so what the machine saved is never
lost; switching the card to another machine syncs, then clears the old
machine's files and writes the new one's (switch_clear).
"""

import dataclasses
import hashlib
import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import wave
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rsdos  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))

# --------------------------------------------------------------------------
# Card rules
# --------------------------------------------------------------------------
MAX_ENTRIES = 128                   # 64 on FPGA builds before 260918.04a
CART_MAX = 16384
DISK_MAX = 512 * 512 + 255          # 512-sector table, plus a JVC header
ROM_MAX = 24576                     # a 16 KB BASIC with its 8 KB disk ROM after it
BLANK_TAPE_SIZE = 262144            # same as the CSAVE.CAS scratch file
BLANK_TAPES = [f"BLANK{i}.CAS" for i in range(10)]
BLANK_DISK_SIZE = 161280            # 35 tracks x 18 sectors x 256, as the
BLANK_DISKS = [f"BLANK{i}.DSK" for i in range(10)]   # FPGA's own NEWnn.DSK
BLANK_FOLDER = "BLANK"              # the blank tapes live in /TAPES/BLANK
# (and the blank disks in /DISKS/BLANK, which this program made until
# 2026-10-01; the CoCo's own NEW BLANK DISK makes one now, so they are no longer
# added -- but a card's existing ones stay protected, see protected_name())
WAV_RATES = (8000, 11025, 22050, 44100, 48000)

# Folders on the card: /CARTS, /DISKS and /TAPES may hold them, two levels
# deep, and the menu opens them (sd_store.v accept_dir).  /ROMS may not, so
# ROMs are always written flat.
FOLDER_KINDS = ("cart", "disk", "tape")
MAX_DEPTH = 2

# folder kind -> (preferred card folder, accepted alternative names)
# /ROMS holds the machine itself -- Color BASIC, the Extended half, the disk
# ROM -- which the FPGA loads at power-up without being asked.  /CUSTOM holds
# everything else, and is the only one the CoCo's ROM SETS / CUSTOM ROMS row lists.
# Keeping them apart is what stops an HDB-DOS being mistaken for part of the
# machine (FPGA build 260921.04a on).
FOLDERS = {
    "cart": ("CARTS", ("CARTS", "CART")),
    "disk": ("DISKS", ("DISKS", "DISK")),
    "tape": ("TAPES", ("TAPES", "TAPE")),
    "rom":  ("ROM2",  ("ROM2",)),        # /ROM2 or /ROM3: see use_platform
    "custom": ("CUSTOM", ("CUSTOM", "CUSTOMS")),
}
ORDER = ("cart", "disk", "tape", "rom", "custom")   # catalogue order after root
ACCEPT = {                                   # extensions the FPGA lists
    "cart": ("CCC",),
    "disk": ("DSK",),
    "tape": ("CAS", "WAV"),
    "rom":  ("ROM", "CCC"),
    "custom": ("ROM", "CCC"),
}
KIND_LABEL = {"cart": "Cartridges", "disk": "Disks", "tape": "Tapes",
              "rom": "System ROMs", "custom": "Custom ROMs"}

# The two halves of stock BASIC.  They are not copied under their own names;
# they are joined into COCOBAS.ROM, the 16 KB image the FPGA loads into its
# BASIC window.  **The FPGA has no BASIC of its own** (build 260920.02a on):
# Color BASIC is Microsoft's and Tandy's and is not in the bitstream, so a
# card with no 16 KB ROM in /ROMS leaves the machine held in reset.
BUILTIN_ROMS = ("bas13.rom", "extbas11.rom")
BASIC_SIZE = 16384                  # Extended and Color BASIC together
BASIC_MIN = 8192                    # Color BASIC on its own: the minimum
ROM_NAMES = {"disk11.rom": "DECB11", "hdbdosdw3cc2.rom": "HDBDOS",
             "hdbdw3bck.rom": "HDBBACK"}

# --------------------------------------------------------------------------
# Platforms
# --------------------------------------------------------------------------
@dataclasses.dataclass(frozen=True)
class Platform:
    key: str              # "coco2"
    name: str             # "CoCo 2", as the window shows it
    cfg_name: str         # the settings file in the card's root, which also
    cfg_magic: bytes      # says which machine the card is set up for
    layout: str           # "coco": CARTS DISKS TAPES ROMS CUSTOM; "files": the root
    project: str          # its FPGA project's folder, beside coco2/
    zip_prefix: str       # its firmware zips are named <prefix><version>.zip
    bitstream: str        # the bitstream inside one
    fw_name: str          # the manifest's "name", if it has one
    default_word: int     # settings word the FPGA starts with (menu.v SET_DEFAULT)


PLATFORMS = {
    "coco2": Platform("coco2", "CoCo 2", "COCO2.CFG", b"CC2CFG01", "coco", "coco2",
                      "coco2nano-firmware-", "coco2.fs", "CoCo 2 Nano", 0x0001),
    "coco3": Platform("coco3", "CoCo 3", "COCO3.CFG", b"CC3CFG01", "coco", "coco3",
                      "coco3nano-firmware-", "coco3.fs", "CoCo 3 Nano", 0x0009),
    "tang09": Platform("tang09", "Tang09", "TANG09.CFG", b"T09CFG01", "files", "tang09",
                       "tang09-firmware-", "tang09.fs", "Tang09", 0),
}
PROFILE_ORDER = ("coco2", "coco3", "tang09")

# What differs between the two CoCos' cards.  The CoCo 3's ROM is one 32 KB
# image with its RESET vector anywhere in $8000-$FFFF, and its cartridge
# window is 32 KB (RAMPAGE); it has no Extended half and no ROM sets.
_COCO_RULES = {
    "coco2": dict(CART_MAX=16384, ROM_MAX=24576,
                  BUILTIN_ROMS=("bas13.rom", "extbas11.rom"),
                  BASIC_SIZE=16384, BASIC_MIN=8192,
                  ROM_NAMES={"disk11.rom": "DECB11", "hdbdosdw3cc2.rom": "HDBDOS",
                             "hdbdw3bck.rom": "HDBBACK"}),
    "coco3": dict(CART_MAX=32768, ROM_MAX=32768, BUILTIN_ROMS=("coco3.rom",),
                  BASIC_SIZE=32768, BASIC_MIN=32768,
                  ROM_NAMES={"coco3.rom": "COCO3", "coco3p.rom": "COCO3P",
                             "disk11.rom": "DECB11", "hdbdosdw3cc3.rom": "HDBDOS",
                             "hdbdw3bc3.rom": "HDBBACK"}),
}
# each CoCo's ROM folder on a shared card, and the names a card that was one
# machine's alone used for it
ROM_DIRS = {"coco2": "ROM2", "coco3": "ROM3"}
OLD_ROM_DIRS = ("ROMS", "ROM", "COCO")
# the Tang09's folder on a shared card: TangOS takes it as its root
TANG09_DIR = "TANG09"
DISK_ROM_MAX = 16384                # CoCo 3: a disk ROM is 8 KB, under 16 to the FPGA
PLATFORM = PLATFORMS["coco2"]


def use_platform(key):
    """Make every rule here the one machine's: its cartridge and ROM sizes,
    its BASIC, its settings file.  Returns the key it replaced.  The rest of
    this module reads these at call time, so one program serves all three."""
    global PLATFORM
    old = PLATFORM.key
    PLATFORM = PLATFORMS[key]
    globals().update(_COCO_RULES.get(key, _COCO_RULES["coco2"]))
    # One card holds all three machines: the CoCos share /CARTS /DISKS /TAPES
    # /CUSTOM and /AUTO, and each has its own ROM folder, /ROM2 or /ROM3,
    # which its FPGA prefers to /ROMS (the folder of a card that was one
    # machine's alone, still read by the FPGA when there is no /ROMn).
    rom = ROM_DIRS.get(key, "ROM2")
    FOLDERS["rom"] = (rom, (rom,))
    # ... and its own print folder, /PRINTS or /PRINTS3
    global PRINTS_FOLDER, PRINTS_ALIASES
    PRINTS_FOLDER, PRINTS_ALIASES = PRINT_DIRS.get(key, PRINT_DIRS["coco2"])
    return old


class platform:
    """`with platform("coco3"):` -- the rules of one machine for a while."""
    def __init__(self, key):
        self.key = key

    def __enter__(self):
        self.old = use_platform(self.key)
        return PLATFORM

    def __exit__(self, *exc):
        use_platform(self.old)
        return False


NEWDSK_RE = re.compile(r"^NEW[0-9][0-9]\.DSK$")
# The CoCo's printer: one file a print job, PRINT01.TXT up.  Each CoCo files
# its own: the CoCo 2 in /PRINTS (or /PRINT, as its sd_store.v accepts), the
# CoCo 3 in /PRINTS3, so one card keeps the two machines' printouts apart and
# each profile saves only its own machine's.  use_platform sets these two.
PRINT_DIRS = {"coco2": ("PRINTS", ("PRINTS", "PRINT")),
              "coco3": ("PRINTS3", ("PRINTS3",))}
PRINTS_FOLDER, PRINTS_ALIASES = PRINT_DIRS["coco2"]
PRINT_RE = re.compile(r"^PRINT[0-9][0-9]\.TXT$", re.IGNORECASE)
# /AUTO held the CoCo 2's auto-start program until 2026-11-16, when auto
# start was taken out of the CoCos and of this program.  A card's /AUTO is
# left where it is, and not the Tang09's.
AUTO_FOLDER = "AUTO"
TAPENN_RE = re.compile(r"^TAPE[0-9][0-9]\.CAS$")


def rom_role(path=None, data=None, size=None):
    """What an image in /ROMS is, read the way the FPGA reads it.

    "basic"    it carries a 6809 RESET vector into $A000-$BFFF in its last two
               bytes, so the machine can start on it.  Color BASIC 1.3 has
               $A027 there; a 16 KB image has the same bytes at its end.
    "extended" it begins "EX", which is how Color BASIC itself recognises
               Extended BASIC at $8000.  Half a machine: it needs a Color
               BASIC under it, which the FPGA fetches when this one is chosen.
    "cart"     anything else -- an 8 KB DECB or HDB-DOS is a cartridge ROM.

    A file longer than 16 KB is a BASIC with its disk ROM after it: the FPGA
    puts the first 16 KB at $8000 and the rest in the cartridge window, so
    the reset vector it checks is the 16 KB part's last two bytes.
    """
    try:
        if data is None:
            size = os.path.getsize(path)
            with open(path, "rb") as f:
                head = f.read(2)
                f.seek(BASIC_SIZE - 2 if size > BASIC_SIZE else -2,
                       os.SEEK_SET if size > BASIC_SIZE else os.SEEK_END)
                tail = f.read(2)
        else:
            size, head = len(data), data[:2]
            tail = data[BASIC_SIZE - 2:BASIC_SIZE] if size > BASIC_SIZE else data[-2:]
    except OSError:
        return "cart"
    if size < BASIC_MIN:
        return "cart"
    if PLATFORM.key == "coco3":
        # the CoCo 3 ROM: 32 KB, RESET into $8000-$FFFF ($8C1B in the real one)
        return "basic" if tail[0] >= 0x80 else "cart"
    if 0xA0 <= tail[0] <= 0xBF:
        return "basic"
    if head == b"EX":
        return "extended"
    return "cart"


def protected_name(kind, name, size=None):
    """Files the machine itself makes or records into: never deleted.

    A tape the size of a blank is protected whatever it is called: the CoCo's
    menu can rename files, so a recording may carry any name by now.  A blank
    disk cannot be told apart by size -- every 35-track disk is that size --
    so only its name protects it."""
    if kind == "disk":
        return bool(NEWDSK_RE.match(name)) or name in BLANK_DISKS
    if kind == "tape":
        # TAPEnn.CAS is a blank the CoCo renamed after saving on it
        return (name == "CSAVE.CAS" or name in BLANK_TAPES or bool(TAPENN_RE.match(name))
                or size == BLANK_TAPE_SIZE)
    return False


# --------------------------------------------------------------------------
# Settings (COCO2.CFG)
# --------------------------------------------------------------------------
@dataclasses.dataclass
class Settings:
    """The FPGA's settings word, bit for bit (coco2/src/io/menu.v)."""
    artifact: int = 1          # bits 1:0  0 off, 1 phase A, 2 phase B
    aspect_169: bool = False   # bit 2
    vdg_t1: bool = False       # bit 3     MC6847T1 lowercase; on a CoCo 3,
                               #           MONITOR composite (1) or RGB (0)
    pal: bool = False          # bit 4     720x576p50
    kbd_pc: bool = False       # bit 5     PC MODERN layout
    hdmi_mute: bool = False    # bit 6     HDMI AUDIO off (headphones still play)
    # Bits 10:9, 11 and 12 held three sound troubleshooting choices.  Their
    # rows were taken out of the CoCo's own SETTINGS menu once the sound was
    # right, and the FPGA masks them back to zero when it reads a card -- so
    # they are always written as zero.  Bit 6 was the tape monitor, retired the
    # same day, and reused on 2026-09-16 for HDMI AUDIO.
    # Bit 7 was "joystick ports wired", 1 or 2, until 2026-09-29: both ports
    # are always read now.  Bit 8 was "real CoCo keyboard wired" until
    # 2026-09-28, when the matrix pins came out of the FPGA.  Both are retired
    # like 9-12 and written as zero.
    dvi: bool = False          # bit 13    DVI, no audio
    speed: int = 0             # bits 15:14 0 off, 1 POKE 65495,0, 2 POKE 65497,0

    def word(self):
        return ((self.artifact & 3)
                | self.aspect_169 << 2 | self.vdg_t1 << 3 | self.pal << 4
                | self.kbd_pc << 5 | self.hdmi_mute << 6
                | self.dvi << 13
                | (min(self.speed, 2) & 3) << 14)

    @classmethod
    def from_dict(cls, d):
        """From a saved config, ignoring fields this version no longer has
        (real_kbd 2026-09-28, joy_two 2026-09-29) -- a plain Settings(**d)
        would refuse them."""
        names = {f.name for f in dataclasses.fields(cls)}
        return cls(**{k: v for k, v in d.items() if k in names})

    @classmethod
    def from_word(cls, w):
        return cls(artifact=min(w & 3, 2), aspect_169=bool(w >> 2 & 1),
                   vdg_t1=bool(w >> 3 & 1), pal=bool(w >> 4 & 1),
                   kbd_pc=bool(w >> 5 & 1), hdmi_mute=bool(w >> 6 & 1),
                   dvi=bool(w >> 13 & 1),
                   speed=min(w >> 14 & 3, 2))

    @classmethod
    def default(cls):
        """What the machine starts with when its card has no settings file."""
        return cls.from_word(PLATFORM.default_word)


def cfg_bytes(settings, boot_cluster=0):
    """The 512 bytes of COCO2.CFG, laid out as sd_store.v's cfg_ch().

    Bytes 10-13 are the ROM set: the first cluster of the folder of /CUSTOM
    the CoCo builds its machine from, picked in its menu, or 0 for /ROMS.
    (They held a boot ROM's cluster before FPGA build 260921.03a, and were
    zero from then until ROM sets.)  Bytes 14-17 are the first cluster of the
    last tape mounted.  Both are the FPGA's to write: this leaves them zero,
    and execute() keeps an existing card's."""
    return (PLATFORM.cfg_magic + struct.pack("<HI", settings.word(), boot_cluster)
            ).ljust(512, b"\0")


def parse_cfg(data):
    """(Settings, bytes 10-13) from COCO2.CFG, or None if not valid.  The
    second value is what an older card left in the retired boot-ROM field."""
    if len(data) < 14 or data[:8] != PLATFORM.cfg_magic:
        return None
    word, boot = struct.unpack_from("<HI", data, 8)
    return Settings.from_word(word), boot


# --------------------------------------------------------------------------
# Names
# --------------------------------------------------------------------------
def short_base(stem, fallback="FILE"):
    base = re.sub(r"[^A-Z0-9]", "", stem.upper())[:8]
    return base or fallback


def unique_name(base, ext, taken):
    """base.ext, or base with a numeric suffix squeezed into eight chars."""
    name = f"{base}.{ext}"
    n = 1
    while name in taken:
        suffix = str(n)
        name = f"{base[:8 - len(suffix)]}{suffix}.{ext}"
        n += 1
    taken.add(name)
    return name


def folder_name(part, taken):
    """One source folder's name as the card will hold it: eight upper-case
    letters or digits, so the directory entry is a plain 8.3 one and the CoCo
    menu can show the whole of it.  `taken` is the names already used beside
    it, which is what a FAT directory cares about."""
    base = short_base(part, "FOLDER")
    name, n = base, 1
    while name in taken:
        suffix = str(n)
        name = f"{base[:8 - len(suffix)]}{suffix}"
        n += 1
    taken.add(name)
    return name


def join_sub(sub, name):
    """A card path below the category folder: "GAMES/ZORK.DSK", or just the
    name at the top level.  Either half may be empty."""
    if not sub:
        return name
    if not name:
        return sub
    return f"{sub}/{name}"


def sub_parts(sub):
    return [p for p in sub.split("/") if p]


# --------------------------------------------------------------------------
# Source scan
# --------------------------------------------------------------------------
@dataclasses.dataclass
class Item:
    kind: str                 # cart / disk / tape / rom / custom; "romset", a
                              # file of a ROM set folder in /CUSTOM; "file", Tang09's
    card_name: str            # 8.3 name on the card
    size: int
    src: str = ""             # source path, "" for generated content
    note: str = ""            # shown in the preview
    ok: bool = True           # can go on the card at all
    include: bool = True      # the user's tick
    gen: str = ""             # "blank", "cocobas", "wavconv", "card"
    status: str = ""          # filled in by make_plan(): new / replace / same ...
    sub: str = ""             # folder below the card folder, "" at its top
    folder: str = ""          # the card folder, when it is not this machine's
                              # own (the CoCo 3's /ROM3 in the CoCo 2's list)

    @property
    def where(self):
        """CARTS/ARCADE -- the card folder this goes in.  A Tang09 file's is
        its folder from the card's root, "" in the root itself."""
        if self.folder:
            return join_sub(self.folder, self.sub)
        if self.kind == "file":
            return self.sub
        return join_sub(FOLDERS["custom" if self.kind == "romset" else self.kind][0],
                        self.sub)

    @property
    def full(self):
        """ARCADE/DIGDUG.CCC -- name and folder below the card folder."""
        return join_sub(self.sub, self.card_name)

    def content(self):
        """The bytes that go on the card."""
        if self.gen == "blank":
            return bytes(BLANK_TAPE_SIZE)
        if self.gen == "cocobas":
            # Extended BASIC at $8000 then Color BASIC at $A000.  With no
            # Extended half this is just Color BASIC, 8 KB, which the FPGA
            # loads at $A000 on its own -- a plain CoCo, and the least it
            # takes to start.
            ext, bas = self.src.split("|")
            return (read(ext) if ext else b"") + read(bas)
        if self.gen == "wavconv":
            return convert_wav(self.src)
        return read(self.src)             # a source file, or "card": the card's


def read(path):
    with open(path, "rb") as f:
        return f.read()


# Which card folder a file belongs in, from its extension.  .ccc and .rom are
# the two that depend on where the file was found: a .rom in the cartridge
# folder is a cartridge dump, and a .ccc among the ROMs stays a ROM, which is
# how those two folders have always been read.
EXT_KIND = {"dsk": "disk", "jvc": "disk", "vdk": "disk",
            "cas": "tape", "wav": "tape", "bin": "cart"}


def file_kind(ext, from_kind):
    ext = ext.lower()
    if ext in EXT_KIND:
        return EXT_KIND[ext]
    # .ccc and .rom are the ambiguous pair, so the folder a file was found in
    # decides: a .rom under the cartridge folder is a cartridge, a .ccc under
    # a ROM folder is a ROM.  Files from the custom folder stay custom -- they
    # are never part of the machine, whatever they are called.
    if ext == "ccc":
        return from_kind if from_kind in ("rom", "custom") else "cart"
    if ext == "rom":
        if from_kind == "cart":
            return "cart"
        return "custom" if from_kind == "custom" else "rom"
    return None


# What each source folder supplies.  A file of another kind found in it is
# LEFT OUT, not filed across: a folder of cartridges kept among the disks
# (the user's DISKS/MYCARTS, 2026-10-01) went to the card as /CARTS/MYCARTS
# beside the same games from the cartridge folder -- every cartridge twice.
# The ROM folder's images may still land in /CUSTOM, and the custom folder's
# in /ROMS never: that split is decided per file later, by reading them.
SUPPLIES = {"cart": {"cart"}, "disk": {"disk"}, "tape": {"tape"},
            "rom": {"rom"}, "custom": {"custom"}}


def gather_sources(sources, left_out=None):
    """Every usable file in the source folders AND their subfolders, each
    folder supplying its own kind only (SUPPLIES).  A .dsk found under the
    tape folder is left out, and if `left_out` is a list it gets
    (path, kind, from_kind, rel) for each such file -- unless another source
    folder takes the same file as its own kind.

    Returns kind -> [(path, where, rel, from_kind)], `where` being "" for a
    file loose in its own kind's folder and otherwise the folder it came
    from, for the preview; `rel` the folders below the source folder it was
    found in, which is what the card's own folders are made from; and
    `from_kind` the source folder it was found under.
    A file reachable through two source folders is taken once, and a source
    folder nested inside another is read as itself, not as part of its
    parent -- so roms/edtasm.ccc stays a ROM even when the disk folder is the
    parent of roms/.  Hidden folders are skipped.
    """
    out = {k: [] for k in FOLDERS}
    seen = set()
    strays = {}                     # realpath -> (path, kind, from_kind, rel)
    tops = {os.path.realpath(sources[k]) for k in ORDER
            if sources.get(k) and os.path.isdir(sources[k])}
    for from_kind in ORDER:
        top = sources.get(from_kind)
        if not top or not os.path.isdir(top):
            continue
        for root, dirs, files in os.walk(top):
            dirs[:] = sorted((d for d in dirs if not d.startswith(".")
                              and d.upper() not in SYSTEM_SKIP
                              and os.path.realpath(os.path.join(root, d)) not in tops),
                             key=str.lower)
            for f in sorted(files, key=str.lower):
                if f.startswith(".") or "." not in f:
                    continue
                kind = file_kind(f.rsplit(".", 1)[-1], from_kind)
                if kind is None:
                    continue
                path = os.path.join(root, f)
                real = os.path.realpath(path)
                if real in seen or not os.path.isfile(path):
                    continue
                sub = os.path.relpath(root, top)
                if kind not in SUPPLIES[from_kind]:
                    # Not this folder's kind.  Marked taken only if a folder
                    # it does belong to takes it, so two overlapping source
                    # folders still find it.
                    strays.setdefault(real, (path, kind, from_kind,
                                             "" if sub == "." else sub))
                    continue
                seen.add(real)
                where = "" if (sub == "." and kind == from_kind) else \
                    os.path.join(os.path.basename(os.path.normpath(top)),
                                 "" if sub == "." else sub)
                out[kind].append((path, where, "" if sub == "." else sub,
                                  from_kind))
    if left_out is not None:
        left_out.extend(v for r, v in strays.items() if r not in seen)
    return out


def kind_rank(kind):
    """Where a kind sorts in the preview: the card's folders in menu order,
    a ROM set's files after the custom ROMs, Tang09's files on their own."""
    return ORDER.index(kind) if kind in ORDER else {"romset": len(ORDER)}.get(kind, 0)


class Items(list):
    """scan_sources()'s result: the items, plus `left_out` -- the files found
    in a source folder that is not for their kind, which make_plan() names in
    a warning instead of copying -- and `problems`, the source folders left
    out whole (folder_problem), which it puts first among its warnings."""
    left_out = ()
    problems = ()


KIND_NAME = {"cart": "cartridge", "disk": "disk", "tape": "tape",
             "rom": "ROM", "custom": "ROM"}
SOURCE_NAME = {"cart": "Cartridges", "disk": "Disks", "tape": "Tapes",
               "rom": "System ROMs", "custom": "Custom ROMs"}


def left_out_warning(left_out):
    """One line for the preview: what was left out, from which folder, and
    the first two subfolders it was in."""
    if not left_out:
        return ""
    groups = {}
    for path, kind, from_kind, rel in left_out:
        g = groups.setdefault((kind, from_kind), [0, []])
        g[0] += 1
        top = rel.split(os.sep)[0] if rel else ""
        if top and top not in g[1]:
            g[1].append(top)
    parts = []
    for (kind, from_kind), (n, subs) in sorted(groups.items()):
        what = KIND_NAME[kind] + ("s" if n != 1 else "")
        inside = ""
        if subs:
            inside = f" ({', '.join(subs[:2])}{' and more' if len(subs) > 2 else ''})"
        parts.append(f"{n} {what} in the {SOURCE_NAME[from_kind]} folder{inside}")
    return ("Not copied, because each folder only supplies its own kind: "
            + "; ".join(parts) + ". Move them to the right folder to copy them.")


def card_sub(kind, rel, folders, memo, taken):
    """The card folder a source subfolder becomes, "" for the top level.

    Folders of the same name at the same level merge, whatever case they were
    written in and whichever source folder they were found under, because
    that is how the card reads them.  Below the second level the FPGA lists
    nothing, so anything deeper is put in the second-level folder."""
    if not folders or kind not in FOLDER_KINDS or not rel:
        return ""
    out = ""
    for part in [q for q in rel.split(os.sep) if q and q != "."][:MAX_DEPTH]:
        key = (kind, out, part.upper())
        if key not in memo:
            memo[key] = folder_name(part, taken.setdefault((kind, out), set()))
        out = join_sub(out, memo[key])
    return out


def wav_info(path):
    """(ok_for_fpga, description)."""
    try:
        with open(path, "rb") as f:
            hdr = f.read(44)
        if len(hdr) < 44 or hdr[:4] != b"RIFF" or hdr[8:12] != b"WAVE":
            return False, "not a RIFF WAVE file"
        with wave.open(path, "rb") as w:
            ch, width, rate = w.getnchannels(), w.getsampwidth(), w.getframerate()
        plain = (hdr[12:16] == b"fmt " and struct.unpack_from("<I", hdr, 16)[0] == 16
                 and struct.unpack_from("<H", hdr, 20)[0] == 1
                 and hdr[36:40] == b"data")
        desc = f"{rate} Hz, {width * 8}-bit, {'mono' if ch == 1 else f'{ch} ch'}"
        return (plain and ch == 1 and width == 1 and rate in WAV_RATES), desc
    except (wave.Error, EOFError, OSError) as e:
        return False, f"unreadable WAV ({e})"


def convert_wav(path):
    """Any PCM WAV -> 8-bit unsigned mono, a rate the FPGA knows, 44-byte header."""
    with wave.open(path, "rb") as w:
        ch, width, rate = w.getnchannels(), w.getsampwidth(), w.getframerate()
        raw = w.readframes(w.getnframes())
    try:
        import numpy as np
    except ImportError:
        np = None
    if np is None:
        raise RuntimeError("converting this WAV needs python3-numpy")
    if width == 1:
        x = np.frombuffer(raw, np.uint8).astype(np.float32) - 128.0
        x /= 128.0
    elif width == 2:
        x = np.frombuffer(raw, "<i2").astype(np.float32) / 32768.0
    elif width == 3:
        b = np.frombuffer(raw, np.uint8).reshape(-1, 3).astype(np.int32)
        v = b[:, 0] | (b[:, 1] << 8) | (b[:, 2] << 16)
        v = np.where(v & 0x800000, v - 0x1000000, v)
        x = v.astype(np.float32) / 8388608.0
    elif width == 4:
        x = np.frombuffer(raw, "<i4").astype(np.float32) / 2147483648.0
    else:
        raise RuntimeError(f"{width * 8}-bit WAV is not supported")
    x = x.reshape(-1, ch).mean(axis=1)
    out_rate = rate if rate in WAV_RATES else (44100 if rate > 44100 else 22050)
    if out_rate != rate and len(x) > 1:
        n = int(len(x) * out_rate / rate)
        x = np.interp(np.arange(n) * (rate / out_rate), np.arange(len(x)), x)
    pcm = np.clip(np.round(x * 127.0 + 128.0), 0, 255).astype(np.uint8).tobytes()
    hdr = (b"RIFF" + struct.pack("<I", 36 + len(pcm)) + b"WAVE"
           + b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, out_rate, out_rate, 1, 8)
           + b"data" + struct.pack("<I", len(pcm)))
    return hdr + pcm


def scan_sources(sources, blank_tapes=True, folders=True):
    """Items for every source folder.  `sources` maps kind -> folder or ''.

    folders      keep the source's own subfolders on the card, as folders the
                 CoCo menu opens: disks/Games/zork.dsk -> /DISKS/GAMES/ZORK.DSK.
                 Off, everything goes into the four card folders flat, which
                 is what FPGA builds before 260919.01a need.
    blank_tapes  ten empty tapes, BLANK0-9.CAS, in /TAPES/BLANK, so they cost
                 the menu one entry instead of ten -- as the blank disks did in
                 /DISKS/BLANK until 2026-10-01, when that option went.
    """
    items = []
    taken = {}                      # (kind, folder) -> names used in it
    memo = {}                       # (kind, parent, SOURCE NAME) -> card folder
    folders = bool(folders)
    sources = dict(sources)
    problems = []
    for kind, path in list(sources.items()):
        why = folder_problem(path)
        if why:
            problems.append(f"{SOURCE_NAME.get(kind, kind)}: {why}")
            sources[kind] = ""

    def names_in(kind, sub=""):
        return taken.setdefault((kind, sub), set())

    # the names the blanks will take
    if blank_tapes:
        names_in("tape", BLANK_FOLDER).update(BLANK_TAPES)
    # folder names already spoken for beside /TAPES' own files
    dirs_taken = {("tape", ""): {BLANK_FOLDER} if blank_tapes else set()}

    def sub_of(kind, rel):
        return card_sub(kind, rel, folders, memo, dirs_taken)

    stray = []
    found = gather_sources(sources, left_out=stray)
    where = {p: w for lst in found.values() for p, w, _, _ in lst if w}

    def note_for(path, rel, d, kind, from_kind):
        """"from disks/Games" -- unless the card's own folder already says it."""
        w = where.get(path)
        if not w:
            return ""
        deep = len([q for q in rel.split(os.sep) if q and q != "."])
        if from_kind == kind and d and len(sub_parts(d)) == deep:
            return ""                  # /DISKS/GAMES is where it came from
        return f"from {w}"

    notes = {}

    cart_dir = sources.get("cart")
    for p, _, rel, came in found["cart"]:
        size = os.path.getsize(p)
        stem = os.path.splitext(os.path.basename(p))[0]
        d = sub_of("cart", rel)
        notes[p] = note_for(p, rel, d, "cart", came)
        it = Item("cart", unique_name(short_base(stem, "CART"), "CCC",
                                      names_in("cart", d)), size, p, sub=d)
        if size == 0:
            it.ok, it.note = False, "empty file"
        elif size > CART_MAX:
            it.ok, it.note = False, (f"{size // 1024} KB, larger than the "
                                     f"{CART_MAX // 1024} KB cartridge window")
        items.append(it)

    for p, _, rel, came in found["disk"]:
        size = os.path.getsize(p)
        stem = os.path.splitext(os.path.basename(p))[0]
        d = sub_of("disk", rel)
        notes[p] = note_for(p, rel, d, "disk", came)
        it = Item("disk", unique_name(short_base(stem, "DISK"), "DSK",
                                      names_in("disk", d)), size, p, sub=d)
        if size == 0:
            it.ok, it.note = False, "empty file"
        elif size > DISK_MAX:
            it.ok, it.note = False, (f"{size // 1024} KB, more than the FPGA's "
                                     "512-sector disk table (256 KB)")
        items.append(it)

    for p, _, rel, came in found["tape"]:
        size = os.path.getsize(p)
        stem, ext = os.path.splitext(os.path.basename(p))
        ext = ext[1:].upper()
        d = sub_of("tape", rel)
        notes[p] = note_for(p, rel, d, "tape", came)
        it = Item("tape", unique_name(short_base(stem, "TAPE"), ext,
                                      names_in("tape", d)), size, p, sub=d)
        if size == 0:
            it.ok, it.note = False, "empty file"
        elif ext == "WAV":
            good, desc = wav_info(p)
            if not good:
                if desc.startswith(("not a", "unreadable")):
                    it.ok, it.note = False, desc
                else:
                    it.gen, it.note = "wavconv", f"{desc} -> converted to 8-bit mono"
        items.append(it)

    if blank_tapes:
        # In a folder of their own since 2026-10-01, at the user's request, so
        # the ten cost the menu one entry.  CSAVE into one and its rename to
        # TAPEnn both work inside a folder (coco2/sim/rtl/tb_sdfold.v).  The
        # one thing given up: the FPGA puts the tape it remembers back on the
        # deck at power-up only if it is at the top of /TAPES.
        for name in BLANK_TAPES:
            items.append(Item("tape", name, BLANK_TAPE_SIZE, gen="blank",
                              sub=BLANK_FOLDER, note="blank tape for CSAVE"))

    # A folder in the custom folder is a ROM SET (CoCo 2 only): a whole
    # machine the CoCo's ROM SETS row switches to, so it goes on the card as
    # a folder of /CUSTOM, not flattened in among the custom ROMs.
    sets = []
    if folders and PLATFORM.key == "coco2":
        set_names = {}
        for p, _, rel, came in found["custom"]:
            if not rel:
                continue
            top = rel.split(os.sep)[0]
            d = set_names.setdefault(top.upper(), folder_name(top, names_in("romset-dirs")))
            sets.append(p)
            stem, ext = os.path.splitext(os.path.basename(p))
            ext = "CCC" if ext.lower() == ".ccc" else "ROM"
            size = os.path.getsize(p)
            base = ROM_NAMES.get(os.path.basename(p).lower()) or short_base(stem, "ROM")
            it = Item("romset", unique_name(base, ext, names_in("romset", d)), size, p,
                      sub=d, note="part of a ROM set")
            if size == 0:
                it.ok, it.note = False, "empty file"
            elif size > ROM_MAX:
                it.ok, it.note = False, f"{size // 1024} KB, larger than {ROM_MAX // 1024} KB"
            items.append(it)

    # /ROMS and /CUSTOM are gathered together, because both hold ROM images
    # and which folder each one lands in is decided here: by the source folder
    # it came from first, then by what the image actually is.
    roms = [(p, "rom") for p, _, _, _ in found["rom"]] \
         + [(p, "custom") for p, _, _, _ in found["custom"] if p not in sets]
    # shallowest copy of each file name wins (roms/x.rom over roms/Backup/x.rom)
    roms.sort(key=lambda t: (t[0].count(os.sep), t[0].lower()))
    seen = {}
    for q, src in roms:
        seen.setdefault(os.path.basename(q).lower(), (q, src))
    # The machine's own ROMs only count as such from the ROM folder: a
    # bas13.rom put in the custom folder is a file the user wants listed.
    builtin = {b: (seen[b][0] if b in seen and seen[b][1] == "rom" else None)
               for b in BUILTIN_ROMS}
    coco3 = PLATFORM.key == "coco3"
    for low, (p, src) in sorted(seen.items()):
        if low in BUILTIN_ROMS and src == "rom":
            continue
        size = os.path.getsize(p)
        stem, ext = os.path.splitext(os.path.basename(p))
        ext = "CCC" if ext.lower() == ".ccc" else "ROM"
        base = ROM_NAMES.get(low) or short_base(stem, "ROM")
        # /ROMS or /CUSTOM?  /ROMS is the machine the FPGA builds for itself
        # at power-up: a BASIC, the Extended half, and the 8 KB disk ROM it
        # looks for under a D name.  Anything else is a custom ROM and goes
        # where the CoCo's ROM SETS / CUSTOM ROMS row can see it.  Read from the
        # file, the same way the FPGA reads it -- see rom_role().
        role = rom_role(p) if BASIC_MIN <= size <= ROM_MAX else "cart"
        if coco3:
            system = (src == "rom"
                      and (role == "basic"
                           or (role == "cart" and size < DISK_ROM_MAX
                               and base.startswith("D"))))
        else:
            system = (src == "rom"
                      and (role in ("basic", "extended")
                           or (role == "cart" and size < BASIC_SIZE
                               and base.startswith("D"))))
        kind = "rom" if system else "custom"
        it = Item(kind, unique_name(base, ext, names_in(kind)), size, p)
        if size == 0:
            it.ok, it.note = False, "empty file"
        elif size > ROM_MAX:
            it.ok, it.note = False, f"{size // 1024} KB, larger than {ROM_MAX // 1024} KB"
        elif coco3:
            if role == "basic":
                it.note = "a CoCo 3 ROM: the FPGA starts on this"
            elif size > CART_MAX:
                it.ok, it.note = False, (f"{size // 1024} KB, not a CoCo 3 ROM and "
                                         "too big for a cartridge")
            elif system:
                it.note = "a disk ROM: loaded on top of BASIC at every power-up"
            else:
                it.note = "a custom ROM: load it from the CoCo's menu"
        elif size > BASIC_SIZE and role != "basic":
            it.ok, it.note = False, (f"{size // 1024} KB, and its first 16 KB "
                                     "is not a BASIC")
        elif size >= BASIC_MIN:
            it.note = {"basic": ("a BASIC with its own disk ROM: the FPGA starts on this"
                                 if size > BASIC_SIZE else
                                 "Extended and Color BASIC: the FPGA starts on this"
                                 if size >= BASIC_SIZE
                                 else "Color BASIC: the FPGA starts on this"),
                       "extended": "Extended BASIC only -- needs a Color BASIC with it",
                       "cart": ("a disk ROM: loaded on top of BASIC at "
                                "every power-up"
                                if system else
                                "a custom ROM: load it from the CoCo's menu")
                       }[role]
        else:
            it.note = "a custom ROM: load it from the CoCo's menu"
        items.append(it)
        # Disk BASIC is also a cartridge, and bootable from CARTS like a game
        if low == "disk11.rom" and it.ok and cart_dir is not None:
            items.append(Item("cart", unique_name("DISKBAS", "CCC", names_in("cart")),
                              size, p, note="Disk Extended BASIC as a cartridge"))
    if coco3:
        if builtin["coco3.rom"]:
            p = builtin["coco3.rom"]
            size = os.path.getsize(p)
            it = Item("rom", unique_name("COCO3", "ROM", names_in("rom")), size, p,
                      note="the CoCo 3's ROM -- the FPGA starts on this")
            if size != BASIC_SIZE or rom_role(p) != "basic":
                it.ok, it.note = False, f"{size} bytes: not the 32 KB CoCo 3 ROM"
            items.append(it)
    elif builtin["bas13.rom"]:
        whole = bool(builtin["extbas11.rom"])
        items.append(Item("rom", unique_name("COCOBAS", "ROM", names_in("rom")),
                          BASIC_SIZE if whole else BASIC_MIN,
                          f"{builtin['extbas11.rom'] or ''}|{builtin['bas13.rom']}",
                          gen="cocobas",
                          note="stock BASIC -- the FPGA starts on this" if whole else
                               "Color BASIC without the Extended half -- "
                               "add extbas11.rom for the whole thing"))
    elif builtin["extbas11.rom"]:
        items.append(Item("rom", unique_name("EXTBAS", "ROM", names_in("rom")),
                          BASIC_MIN, builtin["extbas11.rom"],
                          note="Extended BASIC only -- needs a Color BASIC with it"))
    # A file that is byte-for-byte another one in the same folder (edtasm.rom
    # next to edtasm.ccc) would only take a second menu entry.
    digests = {}
    for it in items:
        if not it.ok or it.gen:
            continue
        try:
            # one copy of a file per card folder: a second in the same
            # folder would only cost another of the 128 menu entries, while
            # the same game in two folders is the user's own arrangement
            d = (it.kind, it.sub, it.size, _digest_file(it.src))
        except OSError:
            continue
        if d in digests:
            it.ok, it.note = False, f"same file as {digests[d]}"
        else:
            digests[d] = it.card_name
    for it in items:
        if not it.note and not it.gen and it.src in where:
            it.note = notes.get(it.src, f"from {where[it.src]}")
    items.sort(key=lambda it: (kind_rank(it.kind), it.sub,
                               it.gen == "blank", it.card_name))
    items = Items(items)
    items.left_out = stray
    items.problems = problems
    return items


# --------------------------------------------------------------------------
# The card as it is now
# --------------------------------------------------------------------------
SHORT_RE = re.compile(r"^[A-Z0-9_\-!#$%&'()@^`{}~]{1,8}(\.[A-Z0-9_\-!#$%&'()@^`{}~]{1,3})?$")


def is_short_name(name):
    """True if the name is stored as a plain 8.3 entry, which is what the
    FPGA shows.  Anything else gets a long name and a ~1-style short one."""
    return bool(SHORT_RE.match(name))


def find_ci(parent, names):
    """Existing children of `parent` matching `names`, in `names` order."""
    try:
        present = {}
        for n in os.listdir(parent):
            present.setdefault(n.upper(), n)
    except OSError:
        return []
    return [present[w] for w in names
            if w in present and os.path.isdir(os.path.join(parent, present[w]))]


def fpga_folder(card, kind):
    """The alias folder the FPGA actually reads, or None.

    sd_store.v notes each matching folder as the root directory scan passes it
    and keeps the last, so with both /cart and /CARTS on a card only whichever
    comes later in the directory is catalogued."""
    alts = FOLDERS[kind][1]
    last = None
    try:
        for n in os.listdir(card):             # vfat lists in directory order
            if n.upper() in alts and os.path.isdir(os.path.join(card, n)):
                last = n
    except OSError:
        pass
    return last


def card_folder(card, kind):
    """(folder name to write into on this card, exists)."""
    got = fpga_folder(card, kind)
    return (got, True) if got else (FOLDERS[kind][0], False)


@dataclasses.dataclass
class CardFile:
    kind: str
    folder: str       # on-card folder name, as it appears (CARTS, or cart)
    name: str         # as it appears
    path: str
    size: int
    sub: str = ""     # folder below it, as it appears on the card

    @property
    def upper(self):
        return self.name.upper()

    @property
    def full(self):
        """ARCADE/DIGDUG.CCC, upper case: the key an item is matched on."""
        return join_sub(self.sub.upper(), self.name.upper())


def card_subfolders(card, kind, folder=None, depth=MAX_DEPTH):
    """Folders inside the card's CARTS, DISKS or TAPES folder, in directory
    order, a parent before its children, as paths below the card folder
    ("ARCADE", "ARCADE/SHOOT").

    The FPGA menu (from build 260919.01a) lists each one as an entry that
    opens it, so a folder costs one of the MAX_ENTRIES in the menu it appears
    in.  /ROMS has none: sd_store.v's accept_dir passes that stage by, and a
    file inside a /ROMS folder is never listed."""
    if kind not in FOLDER_KINDS:
        return []
    folder = folder or fpga_folder(card, kind)
    if not folder:
        return []
    top = os.path.join(card, folder)
    out = []

    def walk(rel, level):
        try:
            names = os.listdir(os.path.join(top, rel) if rel else top)
        except OSError:
            return
        for n in names:                        # vfat lists in directory order
            if n.startswith(".") or not os.path.isdir(os.path.join(top, rel, n)):
                continue
            here = join_sub(rel, n)
            out.append(here)
            if level < depth:
                walk(here, level + 1)

    walk("", 1)
    return out


def card_files(card, kind, all_aliases=False, subs=True):
    """Files of a kind the FPGA would list, in directory order (os.listdir is
    the directory's own order on vfat), the card folder itself first and then
    each of its folders.  all_aliases takes every alias folder, which is what
    tidying merges; subs=False stays at the top level, as builds before
    260919.01a read the card."""
    out = []
    folders = find_ci(card, FOLDERS[kind][1]) if all_aliases else \
        [f for f in [fpga_folder(card, kind)] if f]
    for folder in folders:
        top = os.path.join(card, folder)
        rels = [""] + (card_subfolders(card, kind, folder) if subs else [])
        for rel in rels:
            d = os.path.join(top, rel) if rel else top
            try:
                names = os.listdir(d)
            except OSError:
                continue
            for n in names:
                p = os.path.join(d, n)
                if os.path.isfile(p) and "." in n and \
                        n.upper().rsplit(".", 1)[-1] in ACCEPT[kind]:
                    out.append(CardFile(kind, folder, n, p, os.path.getsize(p), rel))
    return out


def card_entries(card, kind, place="", folder=None):
    """One folder of the card as the FPGA lists it, in the card's own
    directory order: ("dir", NAME) for a folder it can open and ("file",
    NAME.EXT) for a file it can load."""
    folder = folder or fpga_folder(card, kind)
    if not folder:
        return []
    d = os.path.join(card, folder, place) if place else os.path.join(card, folder)
    deep = len(sub_parts(place)) >= MAX_DEPTH or kind not in FOLDER_KINDS
    out = []
    try:
        names = os.listdir(d)                  # vfat lists in directory order
    except OSError:
        return []
    for n in names:
        if os.path.isdir(os.path.join(d, n)):
            if not deep and not n.startswith("."):
                out.append(("dir", n.upper()))
        elif "." in n and n.upper().rsplit(".", 1)[-1] in ACCEPT[kind]:
            out.append(("file", n.upper()))
    return out


def menu_sorted(entries):
    """A folder's entries as the card's menus should list them: its folders
    A-Z, then its files A-Z with the blank tapes and disks last -- the order
    a tidy writes."""
    blanks = set(BLANK_TAPES) | set(BLANK_DISKS)
    d = sorted(n for what, n in entries if what == "dir")
    f = [n for what, n in entries if what == "file"]
    return ([("dir", n) for n in d]
            + [("file", n) for n in sorted(n for n in f if n not in blanks)]
            + [("file", n) for n in sorted(n for n in f if n in blanks)])


def card_sorted(card, kind):
    """Is this category already in menu order on the card, every folder?"""
    folder = fpga_folder(card, kind)
    if not folder:
        return True
    for place in [""] + card_subfolders(card, kind, folder):
        here = card_entries(card, kind, place, folder)
        if here != menu_sorted(here):
            return False
    return True


def root_carts(card):
    try:
        return [n for n in os.listdir(card) if n.upper().endswith(".CCC")
                and os.path.isfile(os.path.join(card, n))]
    except OSError:
        return []


def same_card_path(path, kind, sub, name):
    """Does a path on the card name this file, in this folder of this kind?
    Two folders can hold the same name, so the folder has to be part of it."""
    parts = path.upper().replace(os.sep, "/").split("/")
    want = [w.upper() for w in sub_parts(sub)] + [name.upper()]
    return (len(parts) > len(want) and parts[-len(want):] == want
            and parts[-len(want) - 1] in FOLDERS[kind][1])


def file_on_card(card, kind, name, sub=None):
    """The path of a file on the card, or None.  sub=None finds it in any
    folder; sub="" only at the top of the card folder."""
    for f in card_files(card, kind):
        if f.upper == name.upper() and (sub is None or f.sub.upper() == sub.upper()):
            return f.path
    return None


# --------------------------------------------------------------------------
# Plan
# --------------------------------------------------------------------------
@dataclasses.dataclass
class Plan:
    items: list
    tidy: bool
    prune: bool
    replace: bool
    write_cfg: bool
    settings: Settings
    catalogue: list            # [(kind, name)] in FPGA menu order, home page
    hidden: list               # the part of it past MAX_ENTRIES
    warnings: list
    order: dict                # (kind, folder) -> final names in write order
    dirs: dict = dataclasses.field(default_factory=dict)   # (kind, folder) -> folders in it
    views: dict = dataclasses.field(default_factory=dict)  # folder -> its menu
    # The categories this transfer rewrites in A-Z order: every one with
    # Tidy, otherwise only those that change or are out of order.
    tidy_kinds: set = dataclasses.field(default_factory=set)
    # The settings file to write when the card has none -- the profile's
    # remembered one, or the machine's defaults -- because the file is also
    # what tells this program, next time, which machine the card is for.
    cfg_fallback: bytes = b""
    auto: object = None        # (was the auto start's plan; always None now)


def item_size(item):
    if item.gen == "wavconv":
        return len(item.content())
    return item.size


def _digest_file(path):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.digest()


def _item_digest(item):
    if item.gen or not item.src:
        return hashlib.sha1(item.content()).digest()
    return _digest_file(item.src)


def child_dirs(subs, parent):
    """The folders of `subs` that sit directly in `parent`, in `subs` order."""
    depth = len(sub_parts(parent)) + 1
    return [d for d in subs
            if len(sub_parts(d)) == depth
            and (join_sub(parent, sub_parts(d)[-1]).upper() == d.upper())]


def make_plan(card, items, *, tidy=False, prune=False, replace=True,
              write_cfg=True, settings=None, enabled=None, drop=(), keep=(),
              auto=None, shared_keep=frozenset()):
    """Decide what happens to every source file and every file already on the
    card, and predict the menu the FPGA will build.

    tidy   rewrite each folder: every file kept, 8.3 names, A-Z, alias folders
           merged.  Folders come first, in A-Z order, then the files; the
           folders are rewritten the same way, deepest last.  Only exact
           duplicates are dropped.
    prune  remove card files that are not in the source folders, except the
           disks the CoCo made and the tapes it records into.

    drop   paths of card files the user unticked: removed from the card
    keep   paths of card files the user ticked back that prune would remove
    shared_keep  (kind, folder, NAME) of the files the OTHER CoCo's profile
           puts in the folders the two share (coco_shared_names): prune
           leaves them, so neither machine's transfer takes the other's off

    Card files not in the source folders are added to `items` with
    gen="card", so each can be unticked; "oncard" is one left as it is.
    """
    if PLATFORM.layout == "files":
        plan = files_plan(card, items, prune=prune, replace=replace,
                         enabled=enabled, drop=drop, keep=keep)
        return plan
    settings = settings or Settings()
    enabled = enabled or {k: True for k in FOLDERS}
    items[:] = [it for it in items if it.gen != "card"]
    for it in items:
        it._card = None
    have_card = bool(card) and os.path.isdir(card)
    warnings = []
    stray_note = left_out_warning(getattr(items, "left_out", ()))
    if stray_note:
        warnings.append(stray_note)
    order = {}                    # (kind, folder) -> file names in write order
    dirs = {}                     # (kind, folder) -> folders inside it
    root = [("root", n.upper()) for n in (root_carts(card) if have_card else [])]
    catalogue = list(root)
    tops = {}                     # kind -> its own top-level menu entries

    def plan_kind(kind, tidy_k):
        """One category's part of the plan, tidied (tidy_k) or not.  It adds
        the card's own files to `items` and may add warnings; the caller rolls
        both back to try the category again."""
        mine = [it for it in items if it.kind == kind]
        merging = tidy_k and enabled.get(kind)
        on_card = card_files(card, kind, all_aliases=merging) if have_card else []
        if have_card and len(find_ci(card, FOLDERS[kind][1])) > 1 and not merging:
            names = ", ".join("/" + n for n in find_ci(card, FOLDERS[kind][1]))
            warnings.append(f"The card has {names}: the FPGA reads only /"
                            f"{fpga_folder(card, kind)}, and files go there. "
                            "Tidy the card to merge them.")

        # --- which folders this kind will have ------------------------------
        here = {}                 # UPPER path -> the name the card has/gets
        if have_card:
            for d in card_subfolders(card, kind):
                here.setdefault(d.upper(), d)
            if merging:
                for alias in find_ci(card, FOLDERS[kind][1]):
                    for d in card_subfolders(card, kind, alias):
                        here.setdefault(d.upper(), d)
        if enabled.get(kind):
            for it in mine:
                if not (it.sub and it.ok and it.include):
                    continue
                acc = ""
                for part in sub_parts(it.sub):
                    acc = join_sub(acc, part)
                    here.setdefault(acc.upper(), acc)
        subs = list(here.values())
        subs.sort(key=lambda d: (len(sub_parts(d)), d.upper()))
        places = [""] + subs

        if not enabled.get(kind):
            for it in mine:
                it.status = "off"
            for place in places:
                order[(kind, place)] = [f.upper for f in on_card
                                        if f.sub.upper() == place.upper()]
                dirs[(kind, place)] = child_dirs(subs, place)
            tops[kind] = [(kind, n + "/" if what == "dir" else n)
                          for what, n in card_entries(card, kind)] if have_card else []
            return

        for place in places:
            in_here = [it for it in mine if it.sub.upper() == place.upper()]
            card_here = [f for f in on_card if f.sub.upper() == place.upper()]
            by_name = {}
            for f in card_here:
                by_name.setdefault(f.upper, f)

            # --- source files ---------------------------------------------
            used = set()
            for it in in_here:
                if not it.ok:
                    it.status = "skip"
                    continue
                if not it.include:
                    it.status = "off"
                    continue
                f = by_name.get(it.card_name)
                if f is None:
                    it.status = "new"
                    continue
                used.add(f.upper)
                if it.gen == "blank" or protected_name(kind, it.card_name):
                    it.status = "keep"        # may hold a recording: never touched
                elif f.size == item_size(it) and _digest_file(f.path) == _item_digest(it):
                    it.status = "same"
                else:
                    it.status = "replace" if replace else "keep"
                it._card = f

            # --- files only on the card ------------------------------------
            extra = [f for f in card_here if f.upper not in used]
            chosen = [it for it in in_here
                      if it.status in ("new", "replace", "same", "keep")]
            final = {it.card_name for it in chosen}
            digests = None
            for f in extra:
                if f.path in drop:
                    items.append(Item(kind, f.upper, f.size, f.path, gen="card",
                                      status="remove", sub=place,
                                      note="unticked: deleted from the card"))
                    continue
                if prune and f.path not in keep and not protected_name(kind, f.upper, f.size) \
                        and (kind, place.upper(), f.upper) not in shared_keep:
                    items.append(Item(kind, f.upper, f.size, f.path, gen="card",
                                      status="remove", sub=place,
                                      note="not in your folder"))
                    continue
                if not tidy_k:
                    items.append(Item(kind, f.upper, f.size, f.path, gen="card",
                                      status="oncard", sub=place, note="on the card"))
                    continue
                if digests is None:
                    digests = {}
                    for it in chosen:
                        digests.setdefault((item_size(it), _item_digest(it)), it.card_name)
                key = (f.size, _digest_file(f.path))
                if key in digests:
                    items.append(Item(kind, f.upper, f.size, f.path, gen="card",
                                      status="remove", sub=place,
                                      note=f"duplicate of {digests[key]}"))
                    continue
                stem, _, ext = f.upper.rpartition(".")
                name = f.upper if (is_short_name(f.upper) and f.upper not in final) \
                    else unique_name(short_base(stem, kind.upper()), ext, final)
                final.add(name)
                digests[key] = name
                note = "on the card" + ("" if name == f.upper else f", renamed from {f.name}")
                if kind == "disk" and f.size > DISK_MAX:
                    note += "; too big for the FPGA to mount"
                it = Item(kind, name, f.size, f.path, gen="card", status="tidy",
                          sub=place, note=note)
                it._card = f
                items.append(it)
                chosen.append(it)

            # --- the order the menu will show -------------------------------
            blanks = set(BLANK_TAPES) | set(BLANK_DISKS)
            if tidy_k:
                names = sorted(it.card_name for it in chosen
                               if not it.gen.startswith("blank")
                               and it.card_name not in blanks)
                names += sorted(it.card_name for it in chosen
                                if it.gen.startswith("blank") or it.card_name in blanks)
            else:
                removed = {it.full for it in items if it.kind == kind
                           and it.status == "remove"}
                names = [f.upper for f in card_here
                         if join_sub(place, f.upper) not in removed]
                names += [it.card_name for it in chosen if it.status == "new"]
                for f in card_here:
                    if not is_short_name(f.upper) and \
                            join_sub(place, f.upper) not in removed:
                        warnings.append(f"{f.folder}/{f.full} has a long name; the CoCo "
                                        "menu shows it shortened with ~1. Tidy the card "
                                        "to rename it.")
                        break
            order[(kind, place)] = names
            dirs[(kind, place)] = child_dirs(subs, place)

        if tidy_k:
            # A tidy rebuilds the folders it lists, so a folder left with
            # nothing in it -- its last file removed -- must not be listed, or
            # it comes back as an empty menu page.  A plain transfer removes
            # such a folder after its last file; this is the same rule.
            def full(place):
                return bool(order.get((kind, place))) or \
                    any(full(k) for k in dirs.get((kind, place), []))
            for place in places:
                dirs[(kind, place)] = [k for k in dirs[(kind, place)] if full(k)]

        if tidy_k or not have_card:
            # tidy rewrites the folder: its own folders first, A-Z, then files
            tops[kind] = [(kind, d.upper() + "/") for d in dirs[(kind, "")]] + \
                         [(kind, n) for n in order[(kind, "")]]
        else:
            # everything already there keeps its place in the directory, and
            # what is new is added after it
            want_d = [d.upper() + "/" for d in dirs[(kind, "")]]
            want_f = list(order[(kind, "")])
            seq = [n + "/" if what == "dir" else n
                   for what, n in card_entries(card, kind)
                   if (n + "/" if what == "dir" else n) in
                   (want_d if what == "dir" else want_f)]
            seq += [d for d in want_d if d not in seq]
            seq += [n for n in want_f if n not in seq]
            tops[kind] = [(kind, n) for n in seq]

    # The card's menus always come out A-Z, folders first and then files
    # (2026-10-01, at the user's request), whether or not Tidy is ticked.
    # FAT puts a new directory entry in the first free slot, which can be a
    # hole a deleted file left anywhere in the folder, so a plain transfer
    # that adds or removes anything cannot promise an order.  So each
    # category is planned plainly first, and tidied -- rewritten in order --
    # if it would add or remove anything, make a folder, or is already out
    # of order on the card.  A category with nothing to change is left
    # exactly as it is; replacing a file rewrites it in its own slot.
    tidy_kinds = set()
    for kind in ORDER:
        n_items, n_warn = len(items), len(warnings)
        plan_kind(kind, tidy)
        want = tidy or not have_card
        if not want and enabled.get(kind):
            mine = [it for it in items if it.kind == kind]
            changes = any(it.status in ("new", "remove") for it in mine)
            want = changes or not card_sorted(card, kind)
        if want and enabled.get(kind):
            if not tidy:
                del items[n_items:]
                del warnings[n_warn:]
                plan_kind(kind, True)
            tidy_kinds.add(kind)

    # --- ROM sets: folders of /CUSTOM, each a whole machine ---------------
    # Written into, never rewritten: the CoCo remembers the set it uses by
    # its folder's first cluster (COCO2.CFG 10-13), so a set's folder is never
    # removed and made again, and nothing in one is ever deleted.
    sets = [it for it in items if it.kind == "romset"]
    cust = fpga_folder(card, "custom") if have_card else None
    on_card_sets = {}
    if cust:
        top = os.path.join(card, cust)
        for n in os.listdir(top):
            if os.path.isdir(os.path.join(top, n)) and not n.startswith("."):
                on_card_sets.setdefault(n.upper(), n)
    for it in sets:
        it._card = None
        if not it.ok:
            it.status = "skip"
            continue
        if not it.include or not enabled.get("custom"):
            it.status = "off"
            continue
        d = on_card_sets.get(it.sub.upper())
        f = None
        if d:
            sd = os.path.join(card, cust, d)
            n = next((n for n in os.listdir(sd) if n.upper() == it.card_name), None)
            if n and os.path.isfile(os.path.join(sd, n)):
                q = os.path.join(sd, n)
                f = CardFile("custom", cust, n, q, os.path.getsize(q), d)
        if f is None:
            it.status = "new"
        elif f.size == it.size and _digest_file(f.path) == _item_digest(it):
            it.status = "same"
        else:
            it.status = "replace" if replace else "keep"
        it._card = f
    set_dirs = list(on_card_sets)
    set_dirs += sorted({it.sub.upper() for it in sets if it.status == "new"} - set(set_dirs))
    tops["custom"] = tops.get("custom", []) + [("custom", d + "/") for d in set_dirs]

    for kind in ORDER:
        catalogue += tops[kind]

    # Each folder is its own menu: opening one swaps its contents in for that
    # category's own list, and the rest of the card is still listed with it.
    views = {}
    for kind in ORDER:
        for (k, place), names in order.items():
            if k != kind or not place:
                continue
            other = sum(len(tops[o]) for o in ORDER if o != kind)
            # cartridges loose in the root are hidden inside a /CARTS folder
            n = other + len(dirs[(kind, place)]) + len(names) + \
                (0 if kind == "cart" else len(root))
            views[f"{FOLDERS[kind][0]}/{place}"] = n

    # The FPGA has no BASIC of its own from build 260920.02a: with nothing
    # 16 KB in /ROMS it holds the CPU in reset and shows its menu instead of
    # starting.  This is the one warning worth putting above the others.
    roms_on_card = [it for it in items if it.kind == "rom"
                    and it.status in ("new", "replace", "same", "keep", "tidy", "oncard")]

    def a_basic(it):
        if item_size(it) < BASIC_MIN:
            return False
        try:
            return rom_role(data=it.content()) == "basic" if it.gen \
                else rom_role(it.src) == "basic"
        except (OSError, RuntimeError):
            return False

    got_basic = any(a_basic(it) for it in roms_on_card)
    if have_card and not enabled.get("rom"):
        got_basic = got_basic or any(rom_role(f.path) == "basic"
                                     for f in card_files(card, "rom"))
    if not got_basic and PLATFORM.key == "coco3":
        warnings.insert(0,
            f"Nothing in /{FOLDERS['rom'][0]} is a CoCo 3 ROM, so this card carries no operating "
            "system and the CoCo 3 will not start from it: it holds in reset and "
            "shows its menu. Put coco3.rom, the 32 KB CoCo 3 ROM, in your ROMs "
            "folder and it becomes COCO3.ROM.")
    elif not got_basic:
        warnings.insert(0,
            f"Nothing in /{FOLDERS['rom'][0]} is a BASIC, so this card carries no operating "
            "system and the CoCo will not start from it: it holds in reset and "
            "shows its menu. The least it needs is Color BASIC, 8 KB -- put "
            "bas13.rom in your ROMs folder and it becomes COCOBAS.ROM. With "
            "extbas11.rom beside it you get Extended BASIC too.")

    hidden = catalogue[MAX_ENTRIES:]
    if hidden:
        warnings.insert(0,
            f"{len(catalogue)} menu entries: the FPGA lists only {MAX_ENTRIES}, "
            f"so the last {len(hidden)} will not appear (they would be "
            f"{KIND_LABEL.get(hidden[0][0], 'files').lower()} onwards). "
            "Untick some, or move some into a folder.")
    over = sorted(f"/{p} ({n})" for p, n in views.items() if n > MAX_ENTRIES)
    if over:
        warnings.append(f"Opening {over[0].split(' ')[0]} would make "
                        f"{over[0].split('(')[1].rstrip(')')} entries, more than the "
                        f"{MAX_ENTRIES} the FPGA lists"
                        + (f" (and {len(over) - 1} more folder(s) like it)"
                           if len(over) > 1 else "") + ".")
    if catalogue and catalogue[0][0] == "root":
        warnings.append(f"{sum(1 for k, _ in catalogue if k == 'root')} cartridge(s) "
                        "loose in the card's root also take menu entries.")
    resort = [FOLDERS[k][0] for k in ORDER if k in tidy_kinds] if not tidy and have_card else []
    if resort:
        warnings.append("To keep the menus in A-Z order, "
                        + ", ".join("/" + r for r in resort)
                        + (" is" if len(resort) == 1 else " are")
                        + " rewritten in order: files are kept, but the transfer takes longer.")
    warnings[:0] = list(getattr(items, "problems", ()))     # a folder left out whole
    return Plan(items, tidy, prune, replace, write_cfg, settings, catalogue,
                hidden, warnings, order, dirs, views, tidy_kinds)


# --------------------------------------------------------------------------
# Transfer
# --------------------------------------------------------------------------
class Cancelled(Exception):
    pass


def _write(path, data):
    with open(path, "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def execute(card, plan, log=print, progress=None, cancel=None):
    """Carry out a plan.  Returns a list of problems (empty on success)."""
    if PLATFORM.layout == "files":
        return files_execute(card, plan, log=log, progress=progress, cancel=cancel)
    problems = []
    progress = progress or (lambda frac, text: None)
    cancel = cancel or (lambda: False)
    items = plan.items
    total = max(1, sum(1 for it in items if it.status in
                       ("new", "replace", "remove", "tidy", "keep", "same"))
                + (1 if plan.write_cfg else 0))
    done = [0]

    def step(text):
        if cancel():
            raise Cancelled()
        progress(done[0] / total, text)
        done[0] += 1

    for kind in ORDER:
        mine = [it for it in items if it.kind == kind
                and it.status not in ("skip", "off", "")]
        if not mine:
            continue
        folder, exists = card_folder(card, kind)
        tidying = kind in plan.tidy_kinds
        if tidying:
            # merge into the proper name: /CARTS, not a hand-made /cart
            aliases = find_ci(card, FOLDERS[kind][1])
            exists = bool(aliases) and aliases[0].upper() == FOLDERS[kind][0] \
                and aliases[0] == aliases[0].upper()
            folder = aliases[0] if exists else FOLDERS[kind][0]
        d = os.path.join(card, folder)
        if not os.path.isdir(d):
            os.makedirs(d, exist_ok=True)
            log(f"made folder /{folder}")

        # Folder names the card already uses, so a card that says "Games"
        # keeps saying it instead of gaining a second GAMES beside it.
        real = {}
        for have in card_subfolders(card, kind, folder):
            real[have.upper()] = have

        def on_card(place):
            """Where a folder below /FOLDER is, under the name the card uses.

            `real` is keyed by UPPER-CASE PATH and holds a PATH, not a name --
            "GAMES/A" -> "Games/A" -- so each step replaces the path built so
            far rather than being appended to it.  Appending it instead wrote
            /DISKS/Games/Games/A for every second-level folder the card
            already had, leaving the files one level too deep for the menu to
            reach; see tests/test_units.py."""
            out = ""
            for part in sub_parts(place):
                want = join_sub(out, part)
                out = real.get(want.upper(), want)
            return os.path.join(d, out) if out else d

        def make(place):
            path = on_card(place)
            if not os.path.isdir(path):
                os.makedirs(path, exist_ok=True)
                log(f"made folder /{join_sub(folder, place)}")
            return path

        if not tidying:
            # folders first, A-Z: on a fresh card that is the order the FPGA
            # then reads them in, above the files
            for place in sorted((k[1] for k in plan.order if k[0] == kind and k[1]),
                                key=lambda q: (len(sub_parts(q)), q.upper())):
                if any(it.sub.upper() == place.upper() and it.status in ("new", "replace")
                       for it in mine):
                    make(place)
            emptied = set()
            for it in mine:
                if it.status == "remove":
                    step(f"removing {it.full}")
                    os.remove(it.src)
                    if it.sub:
                        emptied.add(it.sub)
                    log(f"remove {it.full:<12} ({it.note})")
                elif it.status in ("new", "replace"):
                    step(f"{folder}/{it.full}")
                    try:
                        target = getattr(it, "_card", None)
                        _write(target.path if target else
                               os.path.join(on_card(it.sub), it.card_name),
                               it.content())
                        if it.gen == "blank":
                            log(f"make  {it.full:<12} (blank tape, {BLANK_TAPE_SIZE // 1024} KB)")
                        else:
                            what = "replace" if it.status == "replace" else "copy "
                            log(f"{what} {it.full:<12} <- {os.path.basename(it.src.split('|')[0])}")
                    except (OSError, RuntimeError) as e:
                        problems.append(f"{it.full}: {e}")
                        log(f"FAILED {it.full}: {e}")
            # a folder this transfer emptied would only be an empty menu page
            for place in sorted(emptied, key=lambda q: -len(sub_parts(q))):
                path = on_card(place)
                try:
                    os.rmdir(path)
                    log(f"removed the empty folder /{join_sub(folder, place)}")
                except OSError:
                    pass
            continue

        # --- tidy: stage everything, clear the folder(s), write in order ----
        stage = tempfile.mkdtemp(prefix=f"coco2sd-{kind}-",
                                 dir=os.path.join(os.path.expanduser("~"), ".cache")
                                 if os.path.isdir(os.path.expanduser("~/.cache")) else None)
        staged = {}
        for it in mine:
            if it.status == "remove":
                continue
            step(f"reading {it.full}")
            f = getattr(it, "_card", None)
            if it.status in ("keep", "tidy") and f is not None:
                data = read(f.path)            # the card's own copy
            else:
                data = it.content()
            q = os.path.join(stage, it.sub) if it.sub else stage
            os.makedirs(q, exist_ok=True)
            p = os.path.join(q, it.card_name)
            _write(p, data)
            staged[(it.sub.upper(), it.card_name)] = (p, it)
        log(f"/{folder}: {len(staged)} files staged in {stage}")

        # Everything the FPGA lists comes out, folders included, so that the
        # directory can be written back in order; a folder holding anything
        # else stays where it is, with its own files still sorted.
        for alias in find_ci(card, FOLDERS[kind][1]):
            ad = os.path.join(card, alias)
            places = card_subfolders(card, kind, alias)
            for place in [""] + places:
                ap = os.path.join(ad, place) if place else ad
                for n in os.listdir(ap):
                    q = os.path.join(ap, n)
                    if os.path.isfile(q) and "." in n and \
                            n.upper().rsplit(".", 1)[-1] in ACCEPT[kind]:
                        os.remove(q)
            for place in sorted(places, key=lambda q: -len(sub_parts(q))):
                ap = os.path.join(ad, place)
                try:
                    os.rmdir(ap)
                except OSError:
                    log(f"/{join_sub(alias, place)} holds other files: "
                        "left where it is")
            if alias.upper() != folder.upper():     # vfat names are case-blind
                try:
                    os.rmdir(ad)
                    log(f"merged /{alias} into /{folder}")
                except OSError:
                    log(f"/{alias} emptied of {KIND_LABEL[kind].lower()}; "
                        "it still holds other files")
        for it in mine:
            if it.status == "remove":
                log(f"drop  {it.full:<12} ({it.note})")

        def emit(place):
            """One directory: its folders first, A-Z, then its files."""
            kids = sorted(plan.dirs.get((kind, place), []), key=str.upper)
            for kid in kids:
                make(kid)
            for name in plan.order.get((kind, place), []):
                p, it = staged[(place.upper(), name)]
                if cancel():
                    log(f"CANCELLED: the rest of /{folder} is still in {stage}")
                    raise Cancelled()
                progress(done[0] / total, join_sub(folder, it.full))
                _write(os.path.join(on_card(place), name), read(p))
                verb = {"new": "copy ", "replace": "replace", "same": "write",
                        "keep": "keep ", "tidy": "keep "}.get(it.status, "write")
                extra = "" if it.gen != "card" or it.card_name == it._card.upper \
                    else f" (was {it._card.name})"
                if it.gen == "blank" and it.status == "new":
                    log(f"make  {it.full:<12} (blank tape, {BLANK_TAPE_SIZE // 1024} KB)")
                else:
                    log(f"{verb} {it.full:<12}{extra}")
            for kid in kids:
                emit(kid)

        emit("")
        shutil.rmtree(stage, ignore_errors=True)

    # ROM sets: into their folders in /CUSTOM, which are only ever added to
    sets = [it for it in items if it.kind == "romset" and it.status in ("new", "replace")]
    if sets:
        folder, _ = card_folder(card, "custom")
        top = os.path.join(card, folder)
        os.makedirs(top, exist_ok=True)
        have = {n.upper(): n for n in os.listdir(top)
                if os.path.isdir(os.path.join(top, n))}
        for it in sets:
            step(f"{folder}/{it.full}")
            d = have.get(it.sub.upper())
            if d is None:
                d = have[it.sub.upper()] = it.sub
                os.makedirs(os.path.join(top, d), exist_ok=True)
                log(f"made folder /{folder}/{d} (a ROM set)")
            try:
                target = it._card.path if it._card else os.path.join(top, d, it.card_name)
                _write(target, it.content())
                what = "replace" if it.status == "replace" else "copy "
                log(f"{what} {folder}/{d}/{it.card_name} <- {os.path.basename(it.src)}")
            except OSError as e:
                problems.append(f"{folder}/{d}/{it.card_name}: {e}")
                log(f"FAILED {folder}/{d}/{it.card_name}: {e}")

    # A CoCo only prints to the card when its print folder is there: both
    # are made, /PRINTS for the CoCo 2 and /PRINTS3 for the CoCo 3, as the
    # card holds both machines
    for k, (folder, aliases) in PRINT_DIRS.items():
        if not find_ci(card, aliases):
            os.makedirs(os.path.join(card, folder), exist_ok=True)
            log(f"made folder /{folder} (where the {PLATFORMS[k].name}'s printer files its print jobs)")
    os.sync()

    cfg = card_cfg_path(card)
    if plan.write_cfg:
        progress(done[0] / total, PLATFORM.cfg_name)
        # No boot ROM: the CoCo works out what to load from /ROMS itself.
        data = cfg_bytes(plan.settings)
        if cfg and os.path.getsize(cfg) >= 512:
            # Rewrite in place: same clusters, as the FPGA itself does.  What
            # the machine keeps in it for itself stays: on a CoCo 2, bytes
            # 10-13 are the ROM set it was told to use and 14-17 the last tape
            # it mounted, both put back at power-up; a CoCo 3 has only the tape.
            keep_from = 10 if PLATFORM.key == "coco2" else 14
            with open(cfg, "r+b") as f:
                old = f.read(512)
                if old[:8] == PLATFORM.cfg_magic:
                    data = data[:keep_from] + old[keep_from:18] + data[18:]
                f.seek(0)
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
        else:
            _write(os.path.join(card, PLATFORM.cfg_name), data)
        log(f"write {PLATFORM.cfg_name} (settings ${plan.settings.word():04X})")
        os.sync()
    elif cfg is None and plan.cfg_fallback:
        _write(os.path.join(card, PLATFORM.cfg_name), plan.cfg_fallback)
        log(f"write {PLATFORM.cfg_name}, so the card says it is set up for the "
            f"{PLATFORM.name}")
        os.sync()
    progress(1.0, "done")
    return problems

# --------------------------------------------------------------------------
# The CoCo's printouts
# --------------------------------------------------------------------------
# Every print job the CoCo sends to its printer is a file in /PRINTS, exactly
# the bytes BASIC sent with an LF after each CR.  Saving them takes each to a
# folder on this computer as it is, and as a PDF that looks printed
# (printout.py).  The card's own copies are left where they are.
def card_prints(card):
    """[(name, path)] of the print jobs on the card, oldest number first: the
    machine's own (use_platform), from /PRINTS or /PRINTS3."""
    out = []
    for folder in find_ci(card, PRINTS_ALIASES):
        d = os.path.join(card, folder)
        for n in os.listdir(d):
            p = os.path.join(d, n)
            if PRINT_RE.match(n) and os.path.isfile(p):
                out.append((n.upper(), p))
    return sorted(out)


def save_prints(card, dest, pdf=True, log=print):
    """Copy the card's print jobs into `dest`, each as .TXT and .PDF.

    A job already saved is not saved again.  A different job under a name
    already taken -- the card was cleared and the numbers started again --
    is saved as PRINT01-2 and so on, so nothing on this computer is ever
    overwritten.  Returns the names written."""
    import printout
    os.makedirs(dest, exist_ok=True)
    written = []
    for name, path in card_prints(card):
        data = read(path)
        stem = name[:-4]
        k = 1
        while True:
            base = stem if k == 1 else f"{stem}-{k}"
            txt = os.path.join(dest, base + ".TXT")
            if not os.path.exists(txt):
                break
            if read(txt) == data:
                base = None
                break
            k += 1
        if base is None:
            continue
        _write(txt, data)
        if pdf:
            _write(os.path.join(dest, base + ".pdf"), printout.to_pdf(data, base))
        written.append(base)
        log(f"saved print {name} -> {base}.TXT" + (" and .pdf" if pdf else ""))
    return written


# --------------------------------------------------------------------------
# Reading a FAT32 directory, through fatscan.py
# --------------------------------------------------------------------------
# Nothing a transfer does needs this any more.  It went in to find a boot
# ROM's first cluster, which meant reading the raw card and so asking for a
# password; the boot ROM is gone (FPGA 260921.03a) and with it the last part
# of this program that ever needed one.  What is left is used by the tests,
# which read plain image files.
def fatscan(device):
    helper = os.path.join(HERE, "fatscan.py")
    if not os.access(device, os.R_OK):
        raise RuntimeError(f"no permission to read {device}")
    r = subprocess.run([sys.executable, helper, device],
                       capture_output=True, text=True, timeout=300)
    if r.returncode != 0:
        msg = (r.stderr or "").strip().splitlines()
        raise RuntimeError(msg[-1] if msg else f"could not read {device}")
    return json.loads(r.stdout)


# --------------------------------------------------------------------------
# Backup
# --------------------------------------------------------------------------
# Not the machine's: the card reader's own folders, never touched or synced.
SYSTEM_SKIP = ("SYSTEM VOLUME INFORMATION", "$RECYCLE.BIN", "LOST.DIR")


def _system(name):
    return name.upper() in SYSTEM_SKIP or name.startswith(".")


def card_cfg_path(card, key=None):
    """The card's settings file for a machine (the current one by default),
    whatever is in it, or None."""
    want = PLATFORMS[key or PLATFORM.key].cfg_name
    try:
        for n in os.listdir(card):
            if n.upper() == want and os.path.isfile(os.path.join(card, n)):
                return os.path.join(card, n)
    except OSError:
        pass
    return None


# --------------------------------------------------------------------------
# Tang09: files anywhere on the card
# --------------------------------------------------------------------------
# TangOS (tang09/os) is a command line over FAT32 with folders: programs are
# .BIN files run by name from the current folder or /BIN, and SAVE, COPY and
# EDIT write files of their own.  So its profile is ONE folder, copied onto
# the card's root as it is, folders and all, under 8.3 names.  The CoCos'
# folders and settings files are not the Tang09's.
COCO_DIRS = {a for _, alts in FOLDERS.values() for a in alts} \
    | {a for _, alts in PRINT_DIRS.values() for a in alts} \
    | {AUTO_FOLDER} | set(ROM_DIRS.values()) | set(OLD_ROM_DIRS) | {TANG09_DIR}
NOT_FILES = COCO_DIRS | {p.cfg_name for p in PLATFORMS.values()}
# TANG09.CFG: TangOS keeps no settings on the card, so this is only the mark
# that says the card is set up for the Tang09.  It costs a directory entry
# and DIR lists it; nothing reads it but this program.
FILES_DEFAULT_CFG = b"T09CFG01".ljust(16, b"\0")


def files_ext(ext):
    return re.sub(r"[^A-Z0-9]", "", ext.upper())[:3]


# A profile folder is meant to be a folder of cartridges, disks, programs:
# one that is the home folder, or holds more files than a card's machine could
# ever list, is almost certainly a wrong pick in the folder chooser -- and
# scanning it, listing it and planning it froze the window for seconds at every
# change of machine, and would have copied the whole of it onto the card.
TOO_MANY_FILES = 4000


def folder_problem(path):
    """Why a profile folder cannot be used, or None.  Counts no further than
    TOO_MANY_FILES, so it is quick even on a huge folder."""
    if not path:
        return None
    real = os.path.realpath(path)
    if not os.path.isdir(real):
        return None
    if real in ("/", os.path.realpath(os.path.expanduser("~"))):
        return (f"{path} is your {'whole home folder' if real != '/' else 'whole computer'}, "
                "not a folder of the machine's files: it is left out. Choose the "
                "folder that holds them on the Folders tab.")
    n = 0
    for _root, dirs, files in os.walk(real):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        n += len(files)
        if n > TOO_MANY_FILES:
            return (f"{path} holds more than {TOO_MANY_FILES} files -- far more than "
                    "the machine could use, so it is probably not the folder meant: "
                    "it is left out. Choose the right one on the Folders tab.")
    return None


def scan_files(source):
    """Items for a Tang09 profile's folder: every file in it and its folders,
    each with the 8.3 name and folder it gets on the card.  A file name and a
    folder name share one directory, as they do in FAT."""
    items = Items([])
    if not source or not os.path.isdir(source):
        return items
    why = folder_problem(source)
    if why:
        items.problems = [why]
        return items
    taken = {}                      # card folder -> names used in it
    card_dir = {"": ""}             # source rel dir -> card folder
    for root, dirs, files in os.walk(source):
        rel = os.path.relpath(root, source)
        rel = "" if rel == "." else rel
        here = card_dir.get(rel)
        if here is None:
            # a folder at the top named like one of the CoCos' (DISKS, ROMS):
            # it would be taken for theirs, so it is listed and left out
            top = rel.split(os.sep)[0]
            for f in sorted(files, key=str.lower):
                if not f.startswith("."):
                    p = os.path.join(root, f)
                    items.append(Item("file", f.upper()[:12], os.path.getsize(p), p,
                                      ok=False, sub=short_base(top, "FOLDER"),
                                      note=f"in {top}/, a folder name the card keeps "
                                           "for the machines' own use: rename the "
                                           "folder to copy it"))
            continue
        names = taken.setdefault(here.upper(), set())
        dirs[:] = sorted((d for d in dirs if not _system(d)), key=str.lower)
        for d in dirs:
            name = folder_name(d, names)
            if not here and name in NOT_FILES:
                card_dir[os.path.join(rel, d) if rel else d] = None
                continue
            card_dir[os.path.join(rel, d) if rel else d] = join_sub(here, name)
        for f in sorted(files, key=str.lower):
            if f.startswith(".") or f.endswith("~") or f.endswith(".partial"):
                continue
            p = os.path.join(root, f)
            if not os.path.isfile(p):
                continue
            stem, ext = os.path.splitext(f)
            base, ext = short_base(stem, "FILE"), files_ext(ext[1:])
            if ext:
                name = unique_name(base, ext, names)
            else:
                name = folder_name(base, names)
            it = Item("file", name, os.path.getsize(p), p, sub=here)
            if not here and name in NOT_FILES:
                it.ok, it.note = False, "a name the card keeps for a machine's own use"
            items.append(it)
    items.sort(key=lambda it: (it.sub, it.card_name))
    return items


def files_card_files(card):
    """Tang09's files on the card: [CardFile] with `sub` the folder they are
    in, as the card spells it."""
    out = []
    for rel, path in platform_files(card, "tang09", auto=False):
        parts = rel.split("/")
        out.append(CardFile("file", "", parts[-1], path, os.path.getsize(path),
                            "/".join(parts[:-1])))
    return out


def files_plan(card, items, *, prune=False, replace=True, enabled=None,
              drop=(), keep=()):
    """make_plan() for a Tang09 card: each file new, same, replaced or left,
    and the card's own files kept unless pruned or unticked."""
    items[:] = [it for it in items if it.gen != "card"]
    have_card = bool(card) and os.path.isdir(card)
    on = {}
    for f in (files_card_files(card) if have_card else []):
        on.setdefault((f.sub.upper(), f.upper), f)
    use = (enabled or {}).get("file", True)
    used = set()
    for it in items:
        it._card = None
        if not it.ok:
            it.status = "skip"
            continue
        if not it.include or not use:
            it.status = "off"
            continue
        f = on.get((it.sub.upper(), it.card_name))
        if f is None:
            it.status = "new"
            continue
        used.add((f.sub.upper(), f.upper))
        it._card = f
        if f.size == it.size and _digest_file(f.path) == _digest_file(it.src):
            it.status = "same"
        else:
            it.status = "replace" if replace else "keep"
    warnings = []
    for k, f in on.items():
        if k in used:
            continue
        if f.path in drop:
            st, note = "remove", "unticked: deleted from the card"
        elif prune and f.path not in keep:
            st, note = "remove", "not in your folder"
        else:
            st, note = "oncard", "on the card"
        items.append(Item("file", f.upper, f.size, f.path, gen="card", status=st,
                          sub=f.sub, note=note))
    if any(not is_short_name(f.name) for f in on.values()):
        warnings.append("Some files on the card have long names; Tang09 lists "
                        "them by their ~1-style short names.")
    warnings[:0] = list(getattr(items, "problems", ()))     # a folder left out whole
    return Plan(items, False, prune, replace, False, Settings(), [], [], warnings, {})


def files_execute(card, plan, log=print, progress=None, cancel=None):
    problems = []
    progress = progress or (lambda frac, text: None)
    cancel = cancel or (lambda: False)
    work = [it for it in plan.items if it.status in ("new", "replace", "remove")]
    # The Tang09's files go in /TANG09, the card's root being shared with the
    # CoCos.  A card that has them in its root, from before, has them moved
    # there first; the plan's paths are moved with them.
    old = files_base(card)
    if old == card and files_migrate(card, log=log):
        new = files_root(card)
        for it in plan.items:
            if it.src.startswith(card + os.sep) and it.gen == "card":
                it.src = os.path.join(new, os.path.relpath(it.src, card))
            f = getattr(it, "_card", None)
            if f is not None and f.path.startswith(card + os.sep):
                f.path = os.path.join(new, os.path.relpath(f.path, card))
    base = files_root(card) or os.path.join(card, TANG09_DIR)
    os.makedirs(base, exist_ok=True)
    real = {}                       # UPPER card folder -> as the card spells it
    for rel, _ in platform_files(card, "tang09", dirs=True, auto=False):
        real.setdefault(rel.upper(), rel)

    def folder(sub):
        out = ""
        for part in sub_parts(sub):
            want = join_sub(out, part)
            out = real.get(want.upper(), want)
            path = os.path.join(base, out)
            if not os.path.isdir(path):
                os.makedirs(path, exist_ok=True)
                real[want.upper()] = out
                log(f"made folder /{TANG09_DIR}/{out}")
        return os.path.join(base, out) if out else base

    emptied = set()
    for i, it in enumerate(work):
        if cancel():
            raise Cancelled()
        progress(i / max(1, len(work)), it.full)
        try:
            if it.status == "remove":
                os.remove(it.src)
                emptied.add(it.sub)
                log(f"remove {it.full}")
            else:
                target = it._card.path if it._card else \
                    os.path.join(folder(it.sub), it.card_name)
                _write(target, read(it.src))
                log(f"{'replace' if it.status == 'replace' else 'copy '} {it.full} <- "
                    f"{os.path.basename(it.src)}")
        except OSError as e:
            problems.append(f"{it.full}: {e}")
            log(f"FAILED {it.full}: {e}")
    for sub in sorted(emptied, key=lambda q: -len(sub_parts(q))):
        while sub:
            try:
                os.rmdir(os.path.join(base, real.get(sub.upper(), sub)))
                log(f"removed the empty folder /{TANG09_DIR}/{sub}")
            except OSError:
                break
            sub = "/".join(sub_parts(sub)[:-1])
    if card_cfg_path(card) is None and plan.cfg_fallback:
        _write(os.path.join(card, PLATFORM.cfg_name), plan.cfg_fallback)
        log(f"write {PLATFORM.cfg_name}, so the card says it is set up for {PLATFORM.name}")
    os.sync()
    progress(1.0, "done")
    return problems


# --------------------------------------------------------------------------
# Which machine a card is for, and what is the machine's on it
# --------------------------------------------------------------------------
def files_root(card):
    """The Tang09's folder on the card, /TANG09 (as the card spells it), or
    None if there is none yet.  TangOS takes it as its root when it is there
    (tangos.asm, mount); a card from before it has the Tang09's files in the
    card's own root -- see files_base."""
    try:
        for n in os.listdir(card):
            if n.upper() == TANG09_DIR and os.path.isdir(os.path.join(card, n)):
                return os.path.join(card, n)
    except OSError:
        pass
    return None


def files_legacy(card):
    """A card set up for the Tang09 before /TANG09: no such folder, its
    TANG09.CFG in the root, and so its files in the root too."""
    if files_root(card):
        return False
    p = card_cfg_path(card, "tang09")
    try:
        with open(p, "rb") as f:
            return f.read(8).startswith(PLATFORMS["tang09"].cfg_magic)
    except (OSError, TypeError):
        return False


def files_base(card):
    """Where the Tang09's files are on this card: /TANG09, or the card's root
    on a card from before it (files_legacy) -- None if neither, a card that
    has no Tang09 files yet (they go into /TANG09, files_execute)."""
    root = files_root(card)
    if root:
        return root
    return card if files_legacy(card) else None


def files_migrate(card, log=print):
    """Move a card's Tang09 files from its root into /TANG09 (files_legacy),
    each folder and file as it is: a rename, so nothing is copied or lost and
    the paths below the Tang09's root stay what the card's record has.
    Returns the number moved."""
    if not files_legacy(card):
        return 0
    dest = os.path.join(card, TANG09_DIR)
    os.makedirs(dest, exist_ok=True)
    n = 0
    for e in list(os.scandir(card)):
        up = e.name.upper()
        if _system(e.name) or up in COCO_DIRS or up in NOT_FILES:
            continue
        if e.is_dir(follow_symlinks=False) or e.is_file(follow_symlinks=False):
            os.rename(e.path, os.path.join(dest, e.name))
            n += 1
    os.sync()
    log(f"moved the Tang09's {n} file(s) and folder(s) from the card's root into "
        f"/{TANG09_DIR}, where TangOS now finds them")
    return n


def platform_files(card, key, dirs=False, auto=True):
    """[(path, absolute path)] of every file that belongs to a machine's
    layout, in directory order; dirs=True lists the folders instead.

    A CoCo: everything in its folders -- the ones the two CoCos share (any
    alias, any depth), its own ROM folder (/ROM2 or /ROM3, or a card's old
    /ROMS) -- and its cartridges loose in the root; paths below the card.
    Never the other CoCo's ROM folder, /PRINTS, /AUTO or /TANG09.

    The Tang09: everything in its folder (files_base), paths below THAT --
    so a file is the same path whether the card keeps it in /TANG09 or, from
    before, in its root.  The card reader's own folders and the settings
    files are never in either.  (`auto` is taken and does nothing: it was for
    /AUTO, the auto start that is no more.)"""
    out = []
    coco = PLATFORMS[key].layout == "coco"
    if coco:
        base = card
        mine = ({a for k, (_, alts) in FOLDERS.items() if k != "rom" for a in alts}
                | {ROM_DIRS[key]} | set(OLD_ROM_DIRS))
    else:
        base = files_base(card)
        if base is None:
            return out
        legacy = base == card

    def walk(rel):
        try:
            entries = list(os.scandir(os.path.join(base, rel)))
        except OSError:
            return
        for e in entries:
            if _system(e.name):
                continue
            r = f"{rel}/{e.name}"
            if e.is_dir(follow_symlinks=False):
                if dirs:
                    out.append((r, e.path))
                walk(r)
            elif e.is_file(follow_symlinks=False) and not dirs:
                out.append((r, e.path))

    try:
        top = list(os.scandir(base))
    except OSError:
        return out
    for e in top:
        up = e.name.upper()
        if _system(e.name):
            continue
        if e.is_dir(follow_symlinks=False):
            if coco:
                take = up in mine
            else:
                take = up not in COCO_DIRS if legacy else True
            if take:
                if dirs:
                    out.append((e.name, e.path))
                walk(e.name)
        elif e.is_file(follow_symlinks=False) and not dirs:
            if coco and up.endswith(".CCC"):
                out.append((e.name, e.path))
            elif not coco and not (legacy and up in NOT_FILES):
                out.append((e.name, e.path))
    return out


def card_holds(card):
    """The machines a card holds something of, in PROFILE_ORDER: a CoCo by
    its settings file or its ROM folder (/ROM2, /ROM3), the Tang09 by /TANG09
    or TANG09.CFG -- and, on a card from before cards were shared, the one
    machine card_platform takes it for."""
    held = set()
    for k in PROFILE_ORDER:
        p = card_cfg_path(card, k)
        if p:
            try:
                with open(p, "rb") as f:
                    if f.read(8).startswith(PLATFORMS[k].cfg_magic):
                        held.add(k)
            except OSError:
                pass
    held |= {k for k, d in ROM_DIRS.items() if find_ci(card, (d,))}
    if files_root(card):
        held.add("tang09")
    if not held:
        on, _ = card_platform(card)
        if on:
            held.add(on)
    return [k for k in PROFILE_ORDER if k in held]


# The two CoCos are one screen in the window: the folders they share -- and
# how they are written -- are set once, on the CoCo 2's profile, and copied to
# the CoCo 3's; each keeps its own ROM folder and its own settings file.
COCO_SHARED_KINDS = ("cart", "disk", "tape", "custom")
COCO_SHARED_OPTIONS = ("blank_tapes", "folders", "replace", "tidy", "prune", "merge_disks")


def mirror_coco(conf):
    """Copy the shared folders and options from the CoCo 2's profile to the
    CoCo 3's (COCO_SHARED_KINDS, COCO_SHARED_OPTIONS)."""
    pr = conf.get("profiles") or {}
    c2, c3 = pr.get("coco2"), pr.get("coco3")
    if not c2 or not c3:
        return
    for field in ("sources", "enabled"):
        mine = dict(c3.get(field) or {})
        for k in COCO_SHARED_KINDS:
            if k in (c2.get(field) or {}):
                mine[k] = c2[field][k]
        c3[field] = mine
    for o in COCO_SHARED_OPTIONS:
        if o in c2:
            c3[o] = c2[o]


def coco3_rom_plan(card, conf, include=None, prune=None):
    """The CoCo 3's part of a CoCo transfer from the shared screen: its ROM
    folder (/ROM3) and its settings file only -- the shared folders are the
    CoCo 2's part's, written first from the same folders.  `include` maps an
    item's source to its tick.  Each item says /ROM3 as its folder."""
    c3 = (conf.get("profiles") or {}).get("coco3") or default_profile("coco3")
    with platform("coco3"):
        rom = (c3.get("sources") or {}).get("rom") or ""
        if not (c3.get("enabled") or {}).get("rom", True):
            rom = ""
        items = scan_sources({"rom": rom}, blank_tapes=False, folders=False)
        for it in items:
            if include and it.src in include:
                it.include = include[it.src]
        plan = make_plan(card, items, replace=c3.get("replace", True),
                         prune=c3.get("prune", False) if prune is None else prune,
                         write_cfg=c3.get("write_cfg", False),
                         settings=Settings.from_dict(c3.get("settings") or {}),
                         enabled={k: k == "rom" for k in FOLDERS}, auto=None)
        plan.cfg_fallback = profile_cfg(c3, "coco3")
        for it in plan.items:
            if it.kind == "rom":
                it.folder = ROM_DIRS["coco3"]
    return plan


def profile_plan(card, conf, key, prune=None):
    """The plan for one profile, from its saved settings -- what the window
    shows for it, without the window: its folders (the ticked ones), how it
    writes, its settings file and auto start.  prune=False never removes
    anything from the card, whatever the profile says."""
    prof = (conf.get("profiles") or {}).get(key) or default_profile(key)
    with platform(key):
        en = prof.get("enabled") or {}
        if PLATFORMS[key].layout == "files":
            src = (prof.get("sources") or {}).get("file") or ""
            items = scan_files(src if en.get("file", True) else "")
            plan = make_plan(card, items, prune=prof.get("prune", False) if prune is None
                             else prune, replace=prof.get("replace", True))
        else:
            srcs = {k: v for k, v in (prof.get("sources") or {}).items()
                    if k in FOLDERS and v and en.get(k, True)}
            items = scan_sources(srcs, prof.get("blank_tapes", True), prof.get("folders", True))
            plan = make_plan(card, items, tidy=prof.get("tidy", False),
                             prune=prof.get("prune", False) if prune is None else prune,
                             replace=prof.get("replace", True),
                             write_cfg=prof.get("write_cfg", False),
                             settings=Settings.from_dict(prof.get("settings") or {}),
                             enabled={k: en.get(k, True) for k in FOLDERS},
                             shared_keep=coco_shared_names(conf, key)
                             if prof.get("prune") and prune is not False else frozenset())
        plan.cfg_fallback = profile_cfg(prof, key)
    return plan


def plan_has_work(plan):
    """Anything for a plan to copy, replace or remove."""
    return any(it.status in ("new", "replace", "remove") for it in plan.items)


def coco_shared_names(conf, key):
    """(kind, folder, NAME) of every file the OTHER CoCo's profile puts in the
    folders the two share on a card -- /CARTS /DISKS /TAPES /CUSTOM -- so a
    pruning transfer of this one's leaves them (make_plan shared_keep)."""
    other = {"coco2": "coco3", "coco3": "coco2"}.get(key)
    prof = (conf.get("profiles") or {}).get(other) if other else None
    if not prof:
        return frozenset()
    with platform(other):
        srcs = {k: v for k, v in (prof.get("sources") or {}).items()
                if v and (prof.get("enabled") or {}).get(k, True)}
        try:
            items = scan_sources(srcs, prof.get("blank_tapes", True),
                                 prof.get("folders", True))
        except OSError:
            return frozenset()
    return frozenset((it.kind, it.sub.upper(), it.card_name.upper()) for it in items
                     if it.kind in ("cart", "disk", "tape", "custom") and it.ok)


def card_platform(card):
    """(key, how) for the machine a card is set up for.

    how is "cfg" when its settings file says so -- COCO2.CFG, COCO3.CFG or
    TANG09.CFG in the root, each starting with its machine's own mark --
    "guess" when there is none but its files look like one machine's (the
    CoCo 2 only writes COCO2.CFG once a setting is saved), "several" when
    more than one settings file is there, and (None, "empty") for a card
    with nothing of any machine's on it."""
    found = []
    for k in PROFILE_ORDER:
        p = card_cfg_path(card, k)
        if p:
            try:
                with open(p, "rb") as f:
                    head = f.read(8)
            except OSError:
                continue
            if head.startswith(PLATFORMS[k].cfg_magic):
                found.append(k)
    coco_files = bool(platform_files(card, "coco2"))
    files_files = bool(platform_files(card, "tang09", auto=False))
    if len(found) == 1:
        return found[0], "cfg"
    if len(found) > 1:
        cocos = [k for k in found if PLATFORMS[k].layout == "coco"]
        if cocos and (coco_files or not files_files):
            return cocos[0], "several"
        return found[0], "several"
    if coco_files:
        roms = [p for _, p in platform_files(card, "coco2")
                if p.upper().endswith(".ROM") and os.path.getsize(p) == 32768]
        with platform("coco3"):
            if any(rom_role(p) == "basic" for p in roms):
                return "coco3", "guess"
        return "coco2", "guess"
    if files_files:
        return "tang09", "guess"
    return None, "empty"


# --------------------------------------------------------------------------
# What the card and this computer last agreed on
# --------------------------------------------------------------------------
# A file that differs between the card and its profile could have changed on
# either side: the machine saved to a disk, or a newer build of a game was
# put in the folder here.  So after every transfer and every sync this
# program keeps, for that card, the size and SHA-1 of every file of the
# machine's that was on it then.  A card file still matching that record has
# not been touched by the machine; one that does not, has.  The record lives
# in ~/.config/coco2-sdcard/cards/, named by the card's FAT volume serial, so
# reformatting a card starts it afresh.  With no record yet, the newer of the
# two files' dates decides (the FPGA writes sectors in place and never dates
# a file, so a card file keeps the date it was copied on).
def card_id(card):
    real = os.path.realpath(card)
    try:
        r = subprocess.run(["findmnt", "-n", "-o", "SOURCE,TARGET", "--target", real],
                           capture_output=True, text=True, timeout=10)
        src, tgt = (r.stdout.strip().split(None, 1) + [""])[:2]
        if tgt == real and src.startswith("/dev/"):
            u = subprocess.run(["lsblk", "-no", "UUID", src], capture_output=True,
                               text=True, timeout=10).stdout.strip()
            u = re.sub(r"[^A-Za-z0-9-]", "", u)
            if u:
                return "fat-" + u
    except (OSError, subprocess.SubprocessError, ValueError):
        pass
    return "dir-" + hashlib.sha1(real.encode()).hexdigest()[:16]


def records_dir():
    return os.path.join(os.path.dirname(CONFIG_PATH), "cards")


def _load_record_json(card, key):
    try:
        with open(os.path.join(records_dir(), card_id(card) + ".json")) as f:
            rec = json.load(f)
        if rec.get("platform") == key:
            return rec
    except (OSError, ValueError, AttributeError):
        pass
    return {}


def load_record(card, key):
    """{path below the card, upper case: [size, sha1]} for the machine, or {}."""
    return {k: list(v) for k, v in _load_record_json(card, key).get("files", {}).items()}


def load_disk_bases(card, key):
    """{path below the card, upper case: {NAME.EXT: sha1}}: what was in each
    Disk BASIC disk when the two sides last agreed on it (for merging)."""
    d = _load_record_json(card, key).get("disks", {})
    return d if isinstance(d, dict) else {}


def save_record(card, key, files, disks=None):
    os.makedirs(records_dir(), exist_ok=True)
    path = os.path.join(records_dir(), card_id(card) + ".json")
    with open(path + ".tmp", "w") as f:
        json.dump({"platform": key, "card": os.path.realpath(card),
                   "saved": time.strftime("%Y-%m-%dT%H:%M:%S"), "files": files,
                   "disks": disks or {}}, f)
    os.replace(path + ".tmp", path)


def disk_listings(card, key, agreed):
    """{rel, upper case: Disk BASIC listing} of each disk on the card whose
    copy there is still what `agreed` ({rel: [size, sha1]}) says."""
    out = {}
    for rel, path in platform_files(card, key):
        r = rel.upper()
        is_disk = r.endswith(".DSK")
        if not is_disk or r not in agreed:
            continue
        try:
            data = read(path)
        except OSError:
            continue
        if [len(data), hashlib.sha1(data).hexdigest()] != list(agreed[r]):
            continue
        lst = rsdos.listing(data)
        if lst is not None:
            out[r] = lst
    return out


def _sha1_hex(path):
    return _digest_file(path).hex()


def snapshot(card, key):
    """The record of a card as it is now: every file of the machine's."""
    return {rel.upper(): [os.path.getsize(p), _sha1_hex(p)]
            for rel, p in platform_files(card, key)}


def record_card(card, key):
    """After a transfer: the card as written is what the two sides agree on."""
    files = snapshot(card, key)
    save_record(card, key, files, disk_listings(card, key, files))


# --------------------------------------------------------------------------
# Profiles
# --------------------------------------------------------------------------
PROFILE_HOME = os.path.join(os.path.expanduser("~"), "CoCo Nano profiles")
SYNC_FOLDER = {"disk": "Disks", "tape": "Tapes", "custom": "Custom ROMs",
               "file": "Files", "cart": "Cartridges", "rom": "System ROMs"}
SAVES_FOLDER = "SAVES"              # where the tapes the machine recorded go


# The default folders: one folder, ~/CoCo Nano profiles, holding a folder for
# each machine and each kind of file, and a copy of this program's settings
# (settings.json).  install.sh makes them, a new install starts out pointed at
# them, and copying that one folder somewhere keeps everything: paste it back
# after installing again (or on another computer) and the folders and the
# settings come back with it.  Any folder can still be changed in the window.
# The CoCo 3 shares the CoCo 2's cartridges, disks, tapes and custom ROMs
# (COCO_SHARED_KINDS), so it has only its own System ROMs and Prints.
LIBRARY_KINDS = {"coco2": ("cart", "disk", "tape", "rom", "custom"),
                 "coco3": ("rom",), "tang09": ("file",)}
LIBRARY_README = "README.txt"
SETTINGS_BACKUP = "settings.json"


def library_folder(key, kind):
    """The default folder for one kind of file of one machine."""
    if key == "coco3" and kind in COCO_SHARED_KINDS:
        key = "coco2"
    return os.path.join(PROFILE_HOME, PLATFORMS[key].name, SYNC_FOLDER[kind])


def library_prints(key):
    return os.path.join(PROFILE_HOME, PLATFORMS[key].name, "Prints")


def make_library():
    """Make the default folders (those missing) and the README in them.
    Returns the folders it made."""
    made = []
    want = [library_folder(k, kind) for k, kinds in LIBRARY_KINDS.items() for kind in kinds]
    want += [library_prints(k) for k in ("coco2", "coco3")]
    for d in want:
        if not os.path.isdir(d):
            os.makedirs(d, exist_ok=True)
            made.append(d)
    readme = os.path.join(PROFILE_HOME, LIBRARY_README)
    if not os.path.exists(readme):
        with open(readme, "w") as f:
            f.write(
                "CoCo Nano profiles -- the Nano SD Card program's default folders\n"
                "\n"
                "Put your files here and the program copies them onto the card:\n"
                "  CoCo 2/Cartridges   -> /CARTS     (the CoCo 3 uses them too)\n"
                "  CoCo 2/Disks        -> /DISKS     (the CoCo 3 uses them too)\n"
                "  CoCo 2/Tapes        -> /TAPES     (the CoCo 3 uses them too)\n"
                "  CoCo 2/Custom ROMs  -> /CUSTOM    (the CoCo 3 uses them too)\n"
                "  CoCo 2/System ROMs  -> /ROM2\n"
                "  CoCo 3/System ROMs  -> /ROM3\n"
                "  Tang09/Files        -> /TANG09\n"
                "  CoCo 2/Prints, CoCo 3/Prints: what each CoCo printed\n"
                "\n"
                "settings.json is a copy of the program's settings (the folders\n"
                "chosen, the options, each machine's settings), kept up to date.\n"
                "\n"
                "To keep a backup, copy this whole folder.  After installing the\n"
                "program again, or on another computer, paste it back into your\n"
                "home folder as \"CoCo Nano profiles\" before starting the program\n"
                "and every folder and setting comes back.  Folders can still be\n"
                "changed in the program's Folders tab.\n")
    return made


def _has_files(path):
    try:
        with os.scandir(path) as it:
            return any(not e.name.startswith(".") for e in it)
    except OSError:
        return False


def _default_folder(key, kind, guess=""):
    """The default folder: the library's once anything is in it (a backup
    pasted back), else a folder found in the project, else the library's."""
    lib = library_folder(key, kind)
    if _has_files(lib) or not (guess and os.path.isdir(guess)):
        return lib
    return guess


def default_profile(key):
    p = PLATFORMS[key]
    proj = fpga_project()
    fw = os.path.join(os.path.dirname(proj), p.project, "release") if proj else ""
    if p.layout == "files":
        return {"sources": {"file": _default_folder(key, "file")}, "enabled": {"file": True},
                "replace": True, "prune": False, "firmware_dir": fw,
                "card_cfg": ""}
    found = default_sources()
    if key == "coco2":
        sources = {k: _default_folder(key, k, v) for k, v in found.items()}
    else:
        # The CoCo 3 runs the CoCo 2's cartridges, disks and tapes, so it
        # starts out sharing those folders; its ROM is its own.
        sources = {k: _default_folder("coco2", k, v) for k, v in found.items()
                   if k in COCO_SHARED_KINDS}
        roms = os.path.join(os.path.dirname(proj), p.project, "roms") if proj else ""
        if not (roms and os.path.isfile(os.path.join(roms, "coco3.rom"))):
            roms = ""
        sources["rom"] = _default_folder(key, "rom", roms)
    old_prints = os.path.join(os.path.expanduser("~"), f"{p.name.replace(' ', '')} prints")
    return {"sources": sources,
            "enabled": {k: True for k in FOLDERS},
            "blank_tapes": True, "folders": True,
            "replace": True, "tidy": False, "prune": False,
            "write_cfg": False,
            "settings": dataclasses.asdict(Settings.from_word(p.default_word)),
            "save_prints": True,
            # where printouts went before the default folders, if it is there
            "prints_dir": old_prints if os.path.isdir(old_prints) else library_prints(key),
            "firmware_dir": fw, "card_cfg": ""}


def profile_sources(prof, key, need=()):
    """The profile's folders, kind -> path.  A kind in `need` with no folder
    chosen gets one under ~/CoCo Nano profiles/<machine>/, made now and kept in
    the profile, so a sync always has somewhere to put what it brings back."""
    src = dict(prof.get("sources") or {})
    for kind in need:
        if not src.get(kind):
            src[kind] = library_folder(key, kind)
            os.makedirs(src[kind], exist_ok=True)
            prof.setdefault("sources", {})[kind] = src[kind]
            prof.setdefault("enabled", {})[kind] = True
        elif kind in need:
            os.makedirs(src[kind], exist_ok=True)
    return src


def profile_cfg(prof, key):
    """The settings file to put on a card for this profile that has none: the
    one last synced off a card, with the clusters it held cleared (they point
    into a card that has been rewritten since), else the settings chosen
    here if they are to be written, else the machine's own defaults."""
    p = PLATFORMS[key]
    try:
        data = bytes.fromhex(prof.get("card_cfg") or "")
    except ValueError:
        data = b""
    if p.layout == "files":
        return data[:16] if data.startswith(p.cfg_magic) else FILES_DEFAULT_CFG
    if data.startswith(p.cfg_magic) and len(data) >= 18:
        return (data[:10] + bytes(8) + data[18:512]).ljust(512, b"\0")
    with platform(key):
        if prof.get("write_cfg"):
            return cfg_bytes(Settings.from_dict(prof.get("settings") or {}))
        return cfg_bytes(Settings.default())


# --------------------------------------------------------------------------
# Sync: what the machine saved on the card, back into its profile
# --------------------------------------------------------------------------
@dataclasses.dataclass
class SyncResult:
    platform: str
    copied: list = dataclasses.field(default_factory=list)     # (card path, PC path)
    moved: list = dataclasses.field(default_factory=list)      # (from, to) on the card
    kept: list = dataclasses.field(default_factory=list)       # (card path, why)
    leftovers: list = dataclasses.field(default_factory=list)  # (card path, why)
    conflicts: list = dataclasses.field(default_factory=list)  # card paths
    merged: list = dataclasses.field(default_factory=list)     # (card path, PC path, [what])
    problems: list = dataclasses.field(default_factory=list)
    prints: list = dataclasses.field(default_factory=list)
    cfg: bytes = b""


def _all_zero(path):
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            if chunk.count(0) != len(chunk):
                return False
    return True


def _copy_verified(src, dest, digest):
    """Copy a card file to the PC and read it back.  A file it replaces is
    kept beside it as NAME~, which no transfer copies."""
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    tmp = dest + ".partial"
    try:
        shutil.copyfile(src, tmp)
        with open(tmp, "rb+") as f:
            os.fsync(f.fileno())
        if _sha1_hex(tmp) != digest:
            raise OSError(f"{dest}: the copy does not read back as the card's file")
        if os.path.exists(dest):
            os.replace(dest, dest + "~")
        os.replace(tmp, dest)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def _free_name(name, taken_here, taken_there):
    """A name for a tape in SAVES: its own if free on both sides, else the
    next TAPEnn, as the CoCo would have called it."""
    if name.upper() not in taken_here and name.upper() not in taken_there:
        return name
    stem, _, ext = name.upper().rpartition(".")
    for i in range(100):
        n = f"TAPE{i:02d}.{ext or 'CAS'}"
        if n not in taken_here and n not in taken_there:
            return n
    return unique_name(short_base(stem, "TAPE"), ext or "CAS", taken_here | taken_there)


def _list_upper(d):
    try:
        return {n.upper(): n for n in os.listdir(d)}
    except OSError:
        return {}


def sync_card(card, key, prof, log=print, progress=None, cancel=None, switching=False,
              all_disks=False, merge=None):
    """Bring what the machine wrote on the card back into its profile.

    Every disk and tape is compared with its source and with the record of
    the last transfer (load_record):
      * the same as the profile's                   nothing to do
      * changed on the card                         copied over the profile's,
                                                    which is kept as NAME~
      * changed only on the PC                      left: the transfer that
                                                    follows puts the PC's on
      * on the card only (a NEW BLANK DISK, a disk  copied into the profile,
        copied there by hand)                       in the same folder
      * on the card only, but the record shows the  left: it was deleted here
        PC had it and still unchanged
    A tape in /TAPES/BLANK that is not a blank any more -- the CoCo renames a
    blank TAPEnn when it records into it -- is MOVED: into SAVES in the
    profile's tape folder and into /TAPES/SAVES on the card, so the blank
    folder gets its blank back on the next transfer.  ROM set folders in
    /CUSTOM come back too.  Cartridges and ROMs are never written by the
    machine and do not come back; ones on the card only are listed in
    `leftovers`, which a switch must ask about before it deletes them.  The
    settings file comes back as bytes in result.cfg, for the profile.
    Nothing on the card is deleted here.

    all_disks (the Sync button's "all disks that differ"): every disk on the
    card that is not the same as the copy here comes back, whatever the
    record or the dates say, and those deleted here too; the copy here is
    kept as NAME~.  Without it only the disks the machine changed come back.

    merge (default: the profile's merge_disks, on): a Disk BASIC disk that
    changed on BOTH sides -- a newer game here, its high scores saved on the
    card -- is merged file by file (rsdos.merge) instead of one side winning:
    ours with the files the machine saved put into it.  The disk here before
    is kept as NAME~, and the card's as NAME.card~ if a file of it is not in
    the result.  The same with no record, when the two simply differ."""
    if merge is None:
        merge = prof.get("merge_disks", True)
    progress = progress or (lambda frac, text: None)
    cancel = cancel or (lambda: False)
    res = SyncResult(key)
    rec = load_record(card, key)
    bases = load_disk_bases(card, key)
    agree = dict(rec)
    p = PLATFORMS[key]
    cfgp = card_cfg_path(card, key)
    if cfgp:
        res.cfg = read(cfgp)
    with platform(key):
        if p.layout == "coco":
            srcs = profile_sources(prof, key, need=("disk", "tape"))
            _sync_coco(card, prof, srcs, rec, agree, res, log, progress, cancel, switching,
                       all_disks, bases if merge else None)
            if prof.get("save_prints") and prof.get("prints_dir") and card_prints(card):
                try:
                    res.prints = save_prints(card, prof["prints_dir"], log=log)
                except (OSError, RuntimeError) as e:
                    res.problems.append(f"printouts: {e}")
        else:
            srcs = profile_sources(prof, key, need=("file",))
            _sync_files(card, prof, srcs, rec, agree, res, log, progress, cancel)
    if res.cfg:
        prof["card_cfg"] = res.cfg[:512].hex()
    save_record(card, key, agree, disk_listings(card, key, agree))
    progress(1.0, "synced")
    return res


def _decide(rel, path, src, rec, res, log, force=False, can_merge=False):
    """What to do with one card file that has a source: "same", "pc" (the
    PC's goes on the card), "copy" (the card's comes back; always, if it
    differs, with force), or "merge" (a disk changed on both sides, or with
    no record, both Disk BASIC disks: see _merge_back)."""
    size, c = os.path.getsize(path), _sha1_hex(path)
    s = _sha1_hex(src)
    if c == s:
        return "same", c
    if force:
        return "copy", c
    r = rec.get(rel.upper())
    if r and r == [size, c]:
        res.kept.append((rel, "changed on this computer since: the transfer puts it on"))
        return "pc", c
    if r and r[1] == s:
        return "copy", c                    # only the machine changed it
    if can_merge and _is_rsdos(path) and _is_rsdos(src):
        return "merge", c
    if not r and os.path.getmtime(src) > os.path.getmtime(path) + 2:
        res.kept.append((rel, "the copy here is newer: the transfer puts it on"))
        return "pc", c
    if r and r[1] != s:
        res.conflicts.append(rel)
        log(f"note  {rel} changed on the card AND here; the card's is kept, "
            f"the one here is now {os.path.basename(src)}~")
    return "copy", c


def _is_rsdos(path):
    try:
        if os.path.getsize(path) not in rsdos.SIZES:
            return False
        rsdos.read(read(path))
        return True
    except (OSError, rsdos.NotRSDOS):
        return False


def _write_verified(data, dest):
    """Bytes to a file here, read back; the file it replaces kept as NAME~."""
    tmp = dest + ".partial"
    try:
        with open(tmp, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        if _sha1_hex(tmp) != hashlib.sha1(data).hexdigest():
            raise OSError(f"{dest}: the merged disk does not read back")
        if os.path.exists(dest):
            os.replace(dest, dest + "~")
        os.replace(tmp, dest)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def _merge_back(rel, path, src, digest, base, res, log, agree):
    """A disk changed on both sides: ours with what the machine saved on the
    card's copy merged into it, file by file.  The card's copy is then what
    the two sides agree on (the next transfer puts the merged disk on)."""
    try:
        card_img, pc_img = read(path), read(src)
        m = rsdos.merge(base, card_img, pc_img)
    except (OSError, rsdos.NotRSDOS) as e:
        res.problems.append(f"{rel}: {e}")
        log(f"FAILED {rel}: {e}")
        return
    agree[rel.upper()] = [len(card_img), digest]
    what = m.lines()
    if m.card_lost:
        try:
            _copy_verified(path, src + ".card~", digest)
            what.append(f"the card's whole disk kept as {os.path.basename(src)}.card~")
        except OSError as e:
            res.problems.append(f"{rel}: {e}")
            return
    if not m.changed():
        res.kept.append((rel, "the copy here already has what the machine saved; "
                              "the transfer puts it on"))
        if m.card_lost:
            res.merged.append((rel, src, what))
        return
    try:
        _write_verified(m.image, src)
    except OSError as e:
        res.problems.append(f"{rel}: {e}")
        log(f"FAILED {rel}: {e}")
        return
    res.merged.append((rel, src, what))
    res.conflicts.extend(f"{rel}: {n}" for n in m.conflicts)
    log(f"merge {rel} -> {src} (yours before it kept as {os.path.basename(src)}~)")
    for line in what:
        log(f"      {line}")


def _bring_back(rel, path, dest, digest, res, log, agree):
    try:
        _copy_verified(path, dest, digest)
        res.copied.append((rel, dest))
        agree[rel.upper()] = [os.path.getsize(path), digest]
        log(f"sync  {rel} -> {dest}")
    except OSError as e:
        res.problems.append(f"{rel}: {e}")
        log(f"FAILED {rel}: {e}")


def _new_home(root, sub_dirs, card_sub, name, digest):
    """Where a file that is only on the card goes in the profile: the source
    folder its card folder came from, else one named as the card's.  None if
    an identical file is already there."""
    d = sub_dirs.get(card_sub.upper())
    if d is None:
        d = os.path.join(root, *sub_parts(card_sub)) if card_sub else root
    have = _list_upper(d)
    if name.upper() in have:
        q = os.path.join(d, have[name.upper()])
        if os.path.isfile(q) and _sha1_hex(q) == digest:
            return None
        stem, _, ext = name.rpartition(".")
        taken = set(have)
        return os.path.join(d, unique_name(short_base(stem or name, "FILE"), ext or "DAT",
                                           taken))
    return os.path.join(d, name)


def _sync_coco(card, prof, srcs, rec, agree, res, log, progress, cancel, switching,
               all_disks=False, bases=None):
    folders = prof.get("folders", True)
    items = scan_sources(srcs, blank_tapes=True, folders=folders)
    index, sub_dirs = {}, {}
    for it in items:
        kind = "custom" if it.kind == "romset" else it.kind
        index[(it.kind, it.sub.upper(), it.card_name)] = it
        if it.sub and it.src and not it.gen:
            root = srcs.get(kind) or ""
            if root and it.src.startswith(os.path.join(root, "")):
                sub_dirs.setdefault((it.kind, it.sub.upper()), os.path.dirname(it.src))
    alias_kind = {a: k for k, (_, alts) in FOLDERS.items() for a in alts}
    files = platform_files(card, PLATFORM.key)
    for i, (rel, path) in enumerate(files):
        if cancel():
            raise Cancelled()
        progress(i / max(1, len(files)) * 0.95, f"comparing {rel}")
        parts = rel.split("/")
        name = parts[-1]
        ext = name.upper().rsplit(".", 1)[-1] if "." in name else ""
        if len(parts) == 1:
            kind, sub = "cart", ""
        else:
            kind = alias_kind.get(parts[0].upper())
            sub = "/".join(parts[1:-1])
        depth = len(parts) - 2
        if kind in FOLDER_KINDS and depth <= MAX_DEPTH and ext in ACCEPT[kind]:
            pass
        elif kind == "custom" and depth == 1 and ext in ACCEPT[kind]:
            kind = "romset"
        elif kind in ("rom", "custom") and depth <= 0 and ext in ACCEPT[kind]:
            pass
        else:
            res.leftovers.append((rel, "a file the machine does not list"))
            continue
        syncable = kind in ("disk", "tape", "romset")

        # a tape the machine recorded into, still in the blank folder
        if kind == "tape" and sub.upper() == BLANK_FOLDER:
            if name.upper() in BLANK_TAPES and _all_zero(path):
                res.kept.append((rel, "a blank tape"))
                continue
            _move_named_tape(card, rel, path, srcs["tape"], res, log, agree)
            continue

        it = index.get((kind, sub.upper(), name.upper()))
        if it is not None and it.gen:
            # made here from the PC's files: a blank tape, COCOBAS.ROM, a
            # converted WAV.  The next transfer makes it again.
            res.kept.append((rel, "made from the files here"))
            continue
        if it is not None and it.src:
            if not syncable:
                if _sha1_hex(path) == _sha1_hex(it.src):
                    agree[rel.upper()] = [os.path.getsize(path), _sha1_hex(path)]
                continue                   # the machine never writes these
            what, c = _decide(rel, path, it.src, rec, res, log,
                              force=all_disks and kind == "disk",
                              can_merge=bases is not None and kind == "disk")
            if what == "same":
                agree[rel.upper()] = [os.path.getsize(path), c]
            elif what == "copy":
                _bring_back(rel, path, it.src, c, res, log, agree)
            elif what == "merge":
                _merge_back(rel, path, it.src, c,
                            bases.get(rel.upper()) if rel.upper() in rec else None,
                            res, log, agree)
            continue

        # only on the card
        c = _sha1_hex(path)
        size = os.path.getsize(path)
        if kind == "tape" and (protected_name("tape", name.upper()) or size == BLANK_TAPE_SIZE) \
                and _all_zero(path):
            res.kept.append((rel, "a blank tape"))
            continue
        r = rec.get(rel.upper())
        if r and r == [size, c] and not (all_disks and kind == "disk"):
            res.kept.append((rel, "deleted on this computer"))
            continue
        if not syncable:
            res.leftovers.append((rel, f"a {KIND_NAME.get(kind, kind)} on the card only"))
            continue
        root_kind = "custom" if kind == "romset" else kind
        dest = _new_home(srcs[root_kind] if srcs.get(root_kind)
                         else profile_sources(prof, PLATFORM.key, need=(root_kind,))[root_kind],
                         {s: d for (k, s), d in sub_dirs.items() if k == kind},
                         sub, name, c)
        if dest is None:
            agree[rel.upper()] = [size, c]
            continue
        _bring_back(rel, path, dest, c, res, log, agree)



def _move_named_tape(card, rel, path, tape_root, res, log, agree):
    """TAPEnn.CAS in /TAPES/BLANK -> SAVES, on the card and in the profile."""
    parts = rel.split("/")
    card_saves_parent = os.path.join(card, parts[0])
    have = _list_upper(card_saves_parent)
    card_saves = os.path.join(card_saves_parent, have.get(SAVES_FOLDER, SAVES_FOLDER))
    pc_have = _list_upper(tape_root)
    pc_saves = os.path.join(tape_root, pc_have.get(SAVES_FOLDER, SAVES_FOLDER))
    c = _sha1_hex(path)
    here, there = set(_list_upper(card_saves)), set(_list_upper(pc_saves))
    there_same = {n for n in there
                  if os.path.isfile(os.path.join(pc_saves, _list_upper(pc_saves)[n]))
                  and _sha1_hex(os.path.join(pc_saves, _list_upper(pc_saves)[n])) == c}
    name = parts[-1].upper()
    if name in there_same and name not in here:
        new = name
    else:
        new = _free_name(name, here, there)
    try:
        if new not in there_same:
            _copy_verified(path, os.path.join(pc_saves, new), c)
        os.makedirs(card_saves, exist_ok=True)
        target = os.path.join(card_saves, new)
        os.rename(path, target)
        new_rel = f"{parts[0]}/{os.path.basename(card_saves)}/{new}"
        res.moved.append((rel, new_rel))
        res.copied.append((rel, os.path.join(pc_saves, new)))
        agree.pop(rel.upper(), None)
        agree[new_rel.upper()] = [os.path.getsize(target), c]
        log(f"move  {rel} -> {new_rel}, and into {pc_saves}")
    except OSError as e:
        res.problems.append(f"{rel}: {e}")
        log(f"FAILED {rel}: {e}")


def _sync_files(card, prof, srcs, rec, agree, res, log, progress, cancel):
    root = srcs["file"]
    items = scan_files(root)
    index, sub_dirs = {}, {}
    for it in items:
        index[(it.sub.upper(), it.card_name)] = it
        if it.sub:
            sub_dirs.setdefault(it.sub.upper(), os.path.dirname(it.src))
    files = platform_files(card, "tang09", auto=False)
    for i, (rel, path) in enumerate(files):
        if cancel():
            raise Cancelled()
        progress(i / max(1, len(files)) * 0.95, f"comparing {rel}")
        parts = rel.split("/")
        sub, name = "/".join(parts[:-1]), parts[-1]
        it = index.get((sub.upper(), name.upper()))
        if it is not None:
            what, c = _decide(rel, path, it.src, rec, res, log)
            if what == "same":
                agree[rel.upper()] = [os.path.getsize(path), c]
            elif what == "copy":
                _bring_back(rel, path, it.src, c, res, log, agree)
            continue
        c, size = _sha1_hex(path), os.path.getsize(path)
        r = rec.get(rel.upper())
        if r and r == [size, c]:
            res.kept.append((rel, "deleted on this computer"))
            continue
        dest = _new_home(root, sub_dirs, sub, name, c)
        if dest is None:
            agree[rel.upper()] = [size, c]
            continue
        _bring_back(rel, path, dest, c, res, log, agree)


def switch_clear(card, key, res, drop_leftovers=False, log=print, cancel=None):
    """After a sync, take one machine's files off the card so another's can
    go on: every file of its layout, its settings file, and the folders they
    leave empty.  `res` must be this card's sync for that machine, with no
    problems.  Files the sync listed as leftovers are deleted only with
    drop_leftovers; otherwise they stay where they are.  /PRINTS stays.
    Returns a list of problems."""
    cancel = cancel or (lambda: False)
    if res.platform != key:
        raise ValueError("the sync was for another machine")
    if res.problems:
        raise ValueError("the sync had problems, so nothing is deleted")
    keep = set() if drop_leftovers else {rel.upper() for rel, _ in res.leftovers}
    problems = []
    n = 0
    for rel, path in platform_files(card, key):
        if cancel():
            raise Cancelled()
        if rel.upper() in keep:
            continue
        try:
            os.remove(path)
            n += 1
        except OSError as e:
            problems.append(f"{rel}: {e}")
    for rel, path in sorted(platform_files(card, key, dirs=True),
                            key=lambda t: -t[0].count("/")):
        try:
            os.rmdir(path)
        except OSError:
            pass
    cfgp = card_cfg_path(card, key)
    if cfgp:
        os.remove(cfgp)
    os.sync()
    log(f"took {n} {PLATFORMS[key].name} file(s) off the card"
        + (f", left {len(keep)} it had only there" if keep else ""))
    try:
        os.remove(os.path.join(records_dir(), card_id(card) + ".json"))
    except OSError:
        pass
    return problems


# --------------------------------------------------------------------------
# Cards: find, mount, eject, format
# --------------------------------------------------------------------------
@dataclasses.dataclass
class Card:
    path: str          # /dev/sdb1
    size: int
    label: str
    fstype: str        # vfat / exfat / ...
    fsver: str         # FAT32 / FAT16 / ...
    mountpoint: str
    removable: bool
    model: str

    def title(self):
        gb = self.size / 1e9
        fs = self.fsver or self.fstype or "no filesystem"
        where = self.mountpoint or "not mounted"
        name = self.label or self.model or os.path.basename(self.path)
        return f"{name}  —  {gb:.1f} GB  {fs}  ({os.path.basename(self.path)}, {where})"

    @property
    def fat32(self):
        return self.fstype == "vfat" and self.fsver == "FAT32"


def list_cards(include_images=True):
    """Removable or hot-plugged volumes a card could be on."""
    try:
        r = subprocess.run(
            ["lsblk", "-J", "-b", "-o",
             "NAME,PATH,SIZE,RM,HOTPLUG,TRAN,TYPE,FSTYPE,FSVER,LABEL,MOUNTPOINT,MODEL"],
            capture_output=True, text=True, timeout=10)
        tree = json.loads(r.stdout)["blockdevices"]
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        return []
    cards = []

    def walk(dev, top):
        kids = dev.get("children") or []
        removable = bool(top.get("rm") or top.get("hotplug")
                         or top.get("tran") in ("usb", "mmc")
                         or str(top.get("name", "")).startswith("mmcblk"))
        is_image = top.get("type") == "loop"
        usable = dev.get("type") in ("part", "disk", "loop") and dev.get("fstype") \
            and dev.get("fstype") not in ("crypto_LUKS", "LVM2_member", "swap")
        if usable and (removable or (is_image and include_images
                                      and dev.get("fstype") == "vfat")):
            cards.append(Card(dev["path"], int(dev.get("size") or 0),
                              dev.get("label") or "", dev.get("fstype") or "",
                              dev.get("fsver") or "", dev.get("mountpoint") or "",
                              removable, (top.get("model") or "").strip()))
        elif removable and not kids and dev.get("type") == "disk" \
                and int(dev.get("size") or 0) > 0 and not dev.get("fstype"):
            cards.append(Card(dev["path"], int(dev.get("size") or 0), "", "", "",
                              "", True, (top.get("model") or "").strip()))
        for k in kids:
            walk(k, top)

    for d in tree:
        walk(d, d)
    cards.sort(key=lambda c: (not c.removable, c.path))    # real cards first
    return cards


def udisks(*args):
    r = subprocess.run(["udisksctl", *args], capture_output=True, text=True,
                       timeout=120)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip())
    return r.stdout.strip()


def mountpoint_of(path):
    try:
        return subprocess.run(["lsblk", "-no", "MOUNTPOINT", path], capture_output=True,
                              text=True, timeout=10).stdout.strip().splitlines()[0]
    except (OSError, subprocess.SubprocessError, IndexError):
        return ""


def mount(card):
    """Mount a card through udisks.  A card just put in is often being
    mounted by the desktop at the same moment, so a refusal is checked
    against where the card is now, and tried once more."""
    for attempt in range(2):
        try:
            out = udisks("mount", "-b", card.path)
            m = re.search(r" at (.+?)\.?$", out)
            if m:
                return m.group(1)
        except (RuntimeError, OSError, subprocess.SubprocessError):
            if attempt:
                raise
        mp = mountpoint_of(card.path)
        if mp:
            return mp
        time.sleep(1.0)
    return mountpoint_of(card.path)


def eject(card):
    os.sync()
    if card.mountpoint:
        udisks("unmount", "-b", card.path)
    # power off the whole reader, if udisks will; not fatal if it will not
    parent = subprocess.run(["lsblk", "-no", "PKNAME", card.path],
                            capture_output=True, text=True).stdout.strip()
    try:
        udisks("power-off", "-b", f"/dev/{parent}" if parent else card.path)
    except RuntimeError:
        pass


def format_fat32(card, label="COCONANO"):
    """Erase `card` (a partition or a bare device) as FAT32.

    First through UDisks, the service that mounts and ejects the card: for a
    removable device of the user at the desk it formats with no password
    (polkit's org.freedesktop.udisks2.modify-device is "yes" for an active
    session), and it is asked not to prompt.  Only if it says no -- or the
    card is small enough that its mkfs might choose FAT16 -- is mkfs.vfat run
    as root through pkexec, which asks for the password.  (pkexec alone used
    to be the way, and a desktop whose polkit password helper hangs never got
    past it.)"""
    if not card.removable:
        raise RuntimeError("refusing to format a device that is not removable")
    if card.mountpoint:
        udisks("unmount", "-b", card.path)
    err = ""
    if card.size >= 600 * 1024 * 1024:            # mkfs.fat's own choice is FAT32
        obj = "/org/freedesktop/UDisks2/block_devices/" + os.path.basename(card.path)
        r = subprocess.run(
            ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2",
             "--object-path", obj, "--method", "org.freedesktop.UDisks2.Block.Format",
             "vfat", "{'label': <'%s'>, 'auth.no_user_interaction': <true>}"
             % label[:11].upper().replace("'", ""), "--timeout", "600"],
            capture_output=True, text=True, timeout=660)
        if r.returncode == 0:
            card.fstype, card.fsver, card.label, card.mountpoint = "vfat", "FAT32", label, ""
            return mount(card)
        err = (r.stderr or r.stdout).strip()
    mkfs = shutil.which("mkfs.vfat") or "/usr/sbin/mkfs.vfat"
    r = subprocess.run(["pkexec", mkfs, "-F", "32", "-n", label[:11].upper(),
                        card.path], capture_output=True, text=True, timeout=600)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip() or err or "format cancelled")
    card.fstype, card.fsver, card.label, card.mountpoint = "vfat", "FAT32", label, ""
    return mount(card)


# --------------------------------------------------------------------------
# Remembered choices
# --------------------------------------------------------------------------
CONFIG_PATH = os.path.join(os.path.expanduser("~"), ".config", "coco2-sdcard",
                           "config.json")


def default_sources():
    # The folders beside the FPGA project -- fpga/cart, fpga/disks, ... -- or
    # in fpga/coco2nano/, wherever this program is: inside the project
    # (coco2/coco2_sdcard) or, as it was until 2026-10-02, beside it.
    proj = fpga_project()
    bases = ([os.path.dirname(proj)] if proj else []) + [os.path.dirname(HERE)]
    bases += [os.path.join(b, "coco2nano") for b in list(bases)]
    # and inside each machine's folder of the CoCo Nano tree (coco3/cart ...)
    bases += [os.path.join(os.path.dirname(HERE), p.project) for p in PLATFORMS.values()]
    guess = {"cart": ("cart", "carts"), "disk": ("disks", "disk", "DISKS"),
             "tape": ("tape", "tapes"), "rom": ("roms", "rom"),
             "custom": ("custom", "customs")}
    out = {}
    for kind, names in guess.items():
        out[kind] = next((os.path.join(b, n) for b in bases for n in names
                          if os.path.isdir(os.path.join(b, n))), "")
    return out


def _read_json(path):
    try:
        with open(path) as f:
            got = json.load(f)
        return got if isinstance(got, dict) else {}
    except (OSError, ValueError):
        return {}


def _map_paths(obj, fn):
    if isinstance(obj, dict):
        return {k: _map_paths(v, fn) for k, v in obj.items()}
    if isinstance(obj, list):
        return [_map_paths(v, fn) for v in obj]
    return fn(obj) if isinstance(obj, str) else obj


def _paths_to_backup(cfg):
    """Folders in the home folder written as ~/..., so the backup works for
    another user name or computer."""
    home = os.path.expanduser("~")
    return _map_paths(cfg, lambda s: "~" + s[len(home):]
                      if s == home or s.startswith(home + os.sep) else s)


def _paths_from_backup(cfg):
    return _map_paths(cfg, lambda s: os.path.expanduser(s)
                      if s == "~" or s.startswith("~" + os.sep) else s)


def load_config():
    """{"profile": the one chosen, "profiles": {key: its folders, options,
    settings and firmware folder}, "last_folder": ...}.  A config from before
    profiles (2026-10-20) was the CoCo 2's, and becomes its profile."""
    cfg = {"profile": "coco2", "last_folder": "", "sync_all": False,
           "profiles": {k: default_profile(k) for k in PROFILE_ORDER}}
    saved = _read_json(CONFIG_PATH)
    restored = not saved
    if restored:
        # a new install: the settings kept with the default folders, if a
        # backup of them has been pasted back
        saved = _paths_from_backup(_read_json(os.path.join(PROFILE_HOME, SETTINGS_BACKUP)))
    if "profiles" not in saved:
        saved = {"profile": "coco2", "last_folder": saved.get("last_folder", ""),
                 "profiles": {"coco2": saved}}
    if saved.get("profile") in PLATFORMS:
        cfg["profile"] = saved["profile"]
    cfg["last_folder"] = saved.get("last_folder") or ""
    cfg["sync_all"] = bool(saved.get("sync_all", False))
    for key, prof in cfg["profiles"].items():
        got = (saved.get("profiles") or {}).get(key) or {}
        for name in prof:
            if name in got:
                if isinstance(prof[name], dict) and isinstance(got[name], dict):
                    prof[name].update(got[name])
                else:
                    prof[name] = got[name]
        # Restored from a backup: a folder that is not on this computer (the
        # project somewhere else) becomes its default folder instead.
        if restored:
            for kind, path in list((prof.get("sources") or {}).items()):
                if path and not os.path.isdir(path) and kind in SYNC_FOLDER:
                    prof["sources"][kind] = library_folder(key, kind)
            if prof.get("prints_dir") and not os.path.isdir(prof["prints_dir"]):
                prof["prints_dir"] = library_prints(key)
        # Settings that have since been removed (tape_monitor and the sound
        # troubleshooting bits) may still be in an old config file; Settings()
        # refuses unknown fields, so drop them rather than fail to start.
        if "settings" in prof:
            known = {f.name for f in dataclasses.fields(Settings)}
            prof["settings"] = {k: v for k, v in prof["settings"].items() if k in known}
    return cfg


def current_profile(cfg):
    return cfg["profiles"][cfg["profile"]]


def save_config(cfg):
    os.makedirs(os.path.dirname(CONFIG_PATH), exist_ok=True)
    tmp = CONFIG_PATH + ".tmp"
    with open(tmp, "w") as f:
        json.dump(cfg, f, indent=2)
    os.replace(tmp, CONFIG_PATH)
    # and a copy with the default folders, for a backup of them to carry
    if os.path.isdir(PROFILE_HOME):
        back = os.path.join(PROFILE_HOME, SETTINGS_BACKUP)
        try:
            with open(back + ".tmp", "w") as f:
                json.dump(_paths_to_backup(cfg), f, indent=2)
            os.replace(back + ".tmp", back)
        except OSError:
            pass


# --------------------------------------------------------------------------
# Programming the FPGA
# --------------------------------------------------------------------------
# The card and the board are two halves of the same job, so the program that
# writes the card can also put a build on the board.  What it programs is a
# FIRMWARE ZIP, the one portable form of a build: the FPGA project's `make`
# writes release/coco2nano-firmware-<version>.zip (tools/make_firmware.py)
# holding the bitstream, a manifest with its SHA-256, and the project's own
# flash.sh.  This program does NOT reimplement the programming: it checks the
# zip and runs that flash.sh, which knows the device, both programmers and
# what their failure modes mean, so there is one place that can be wrong --
# and a zip can be flashed on a computer that has no FPGA project at all.
FPGA_GUESSES = (
    os.path.dirname(HERE),                       # coco2/coco2_sdcard, as it was
    os.path.join(os.path.dirname(HERE), "coco2"),
    os.path.join(HERE, "..", "coco2"),
)
FIRMWARE_FORMAT = 1          # the newest manifest format this program reads
FIRMWARE_DEVICE = "GW2AR-18C"


def fpga_project(path=None):
    """The CoCo 2 FPGA project directory: the one this program is in, or
    one beside it.  None if neither."""
    for p in ([path] if path else FPGA_GUESSES):
        if not p:
            continue
        p = os.path.abspath(p)
        if os.path.isfile(os.path.join(p, "tools", "flash.sh")) \
           and os.path.isfile(os.path.join(p, "VERSION")):
            return p
    return None


@dataclasses.dataclass
class Firmware:
    path: str             # the zip
    version: str          # e.g. 20261002.02b
    built: str            # ISO date and time the bitstream was made
    size: int             # of the bitstream
    sha256: str
    bitstream: str        # its name inside the zip
    platform: str = ""    # the machine it is: a PLATFORMS key, "" if unknown
    uf2: str = ""         # the Pico keyboard firmware inside it, if any
    edition: str = ""     # "6309" for the CoCo 3's 6309 edition, else ""

    def label(self):
        """What to call it: 'CoCo 3', or 'CoCo 3 6309 edition'."""
        name = PLATFORMS[self.platform].name if self.platform else "Nano"
        return f"{name} {self.edition} edition" if self.edition else name


def firmware_platform(manifest, bitstream):
    """Which machine a firmware zip builds: its manifest's name, else its
    bitstream's file name (a manifest with neither format nor name)."""
    for k, p in PLATFORMS.items():
        if manifest.get("name") == p.fw_name:
            return k
    for k, p in PLATFORMS.items():
        if os.path.basename(bitstream) == p.bitstream:
            return k
    return ""


def read_firmware(path):
    """Check a firmware zip and say what is in it.  Raises ValueError with a
    sentence fit to show the user if it is not one, or is damaged.

    Two kinds of manifest are read: the CoCos' (tools/make_firmware.py:
    format 1, device, bitstream, size, sha256) and the older kind with only
    version and sha256, its bitstream the one .fs in the zip, which is taken
    as format 0."""
    try:
        z = zipfile.ZipFile(path)
    except (OSError, zipfile.BadZipFile) as e:
        raise ValueError(f"{os.path.basename(path)} is not a zip file ({e})") from None
    with z:
        names = set(z.namelist())
        if "manifest.json" not in names:
            raise ValueError(f"{os.path.basename(path)} is not a Nano "
                             "firmware zip: it has no manifest.json")
        try:
            m = json.loads(z.read("manifest.json"))
        except ValueError:
            raise ValueError("its manifest.json cannot be read") from None
        if not isinstance(m, dict) or not isinstance(m.get("format", 0), int) \
                or not isinstance(m.get("sha256"), str):
            raise ValueError("its manifest.json is not a firmware manifest")
        fmt = m.get("format", 0)
        if fmt > FIRMWARE_FORMAT:
            raise ValueError(f"it is a newer kind of firmware zip (format "
                             f"{fmt}) than this program knows: update "
                             "the SD card program")
        if fmt >= 1 and m.get("device") != FIRMWARE_DEVICE:
            raise ValueError(f"it is for a {m.get('device') or 'different'} "
                             f"FPGA, not the Tang Nano 20K's {FIRMWARE_DEVICE}")
        fs = m.get("bitstream", "")
        if fmt == 0 and not fs:
            top = [n for n in names if n.lower().endswith(".fs") and "/" not in n]
            fs = top[0] if len(top) == 1 else ""
        for need in (fs, "flash.sh"):
            if not need or need not in names:
                raise ValueError(f"it is missing {need or 'its bitstream'}")
        h = hashlib.sha256()
        size = 0
        with z.open(fs) as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
                size += len(chunk)
        if h.hexdigest() != m.get("sha256") or size != m.get("size", size):
            raise ValueError("its bitstream does not match its manifest: the "
                             "zip is damaged, download or build it again")
        uf2 = sorted((n for n in names if n.lower().endswith(".uf2") and "/" not in n),
                     key=lambda n: n != PICO_UF2)
        built = m.get("built") or ""
        if not built:
            info = z.getinfo(fs)
            built = "%04d-%02d-%02dT%02d:%02d:%02d" % info.date_time
    return Firmware(path=os.path.abspath(path), version=str(m.get("version", "?")),
                    built=str(built), size=size, sha256=m["sha256"], bitstream=fs,
                    platform=firmware_platform(m, fs), uf2=uf2[0] if uf2 else "",
                    edition=str(m.get("edition", "")))


def _zip_version(name):
    m = re.search(r"(\d{8}\.\d+[a-z]?)", name)
    return m.group(1) if m else ""


# Other editions of a machine's firmware, as their zips are named: the CoCo
# 3's 6309 edition (coco3/Makefile: make 6309) is the same machine with an
# HD6309, flashed from the same profile.
EDITION_PREFIXES = {"coco3": {"coco3nano-6309-firmware-": "6309"}}


def zip_edition(name):
    """The edition a firmware zip's name says it is ("6309"), or ""."""
    n = os.path.basename(name).lower()
    for eds in EDITION_PREFIXES.values():
        for pre, ed in eds.items():
            if n.startswith(pre):
                return ed
    return ""


def find_firmware(folder, key=None, edition=None):
    """The firmware zips in a folder, newest build first (by the version in
    the name, which sorts as a date), then newest file.  With a machine's
    key, only that machine's (by the name its project gives its zips), every
    edition of it; with `edition` too ("" for the standard one, "6309"),
    that edition's come first."""
    try:
        names = os.listdir(folder)
    except OSError:
        return []
    if key:
        prefixes = [PLATFORMS[key].zip_prefix] + list(EDITION_PREFIXES.get(key, {}))
    else:
        prefixes = [p.zip_prefix for p in PLATFORMS.values()] + \
                   [q for eds in EDITION_PREFIXES.values() for q in eds]
    zips = [os.path.join(folder, n) for n in names
            if n.lower().endswith(".zip")
            and (any(n.lower().startswith(q) for q in prefixes)
                 or (not key and "firmware" in n.lower()))]
    return sorted(zips, key=lambda p: (edition is None or zip_edition(p) == edition,
                                       _zip_version(os.path.basename(p)),
                                       os.path.getmtime(p)), reverse=True)


def firmware_folder(project=None, key="coco2"):
    """Where a machine's firmware zip is most likely to be: its project's
    release/ folder, beside this one's."""
    project = project or fpga_project()
    if not project:
        return None
    if key == "coco2":
        return os.path.join(project, "release")
    return os.path.join(os.path.dirname(project), PLATFORMS[key].project, "release")


def flash_firmware(path, mode="flash", log=print, cancel=None):
    """Program the board from a firmware zip, streaming the programmer's own
    output to `log`.

    mode "flash" writes the board's SPI flash, which survives a power cycle;
    "sram" loads it into the FPGA until the next power off.  The zip is
    checked first (read_firmware raises ValueError if it is not right), then
    its bitstream and flash.sh are unpacked into a scratch folder and the
    script is run there.  Returns the exit status: 0 is success, and the
    script's message says what went wrong otherwise -- usually the board not
    being plugged in, no programmer installed, or ftdi_sio holding the JTAG
    interface.
    """
    if mode not in ("flash", "sram"):
        raise ValueError("mode must be 'flash' or 'sram'")
    cancel = cancel or (lambda: False)
    fw = read_firmware(path)
    work = tempfile.mkdtemp(prefix="coco2-firmware-")
    try:
        with zipfile.ZipFile(path) as z:
            for name in (fw.bitstream, "flash.sh"):
                with z.open(name) as src, \
                     open(os.path.join(work, os.path.basename(name)), "wb") as dst:
                    shutil.copyfileobj(src, dst)
        fs = os.path.join(work, os.path.basename(fw.bitstream))
        # read_firmware checked the zip; this checks what reached the disk
        h = hashlib.sha256()
        with open(fs, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        if h.hexdigest() != fw.sha256:
            raise ValueError("the bitstream changed while it was unpacked")
        log(f"firmware {fw.version}, {fw.size} bytes, SHA-256 checked")
        proc = subprocess.Popen(["bash", os.path.join(work, "flash.sh"), mode],
                                cwd=work, text=True, env={**os.environ, "FS": fs},
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            for line in proc.stdout:
                log(line.rstrip("\n"))
                if cancel():
                    # Never kill it mid-write: a half-written SPI flash leaves
                    # the board unbootable.  Cancelling only stops us watching.
                    log("cancel ignored: the programmer is writing the board")
        finally:
            proc.stdout.close()
        return proc.wait()
    finally:
        shutil.rmtree(work, ignore_errors=True)


# --------------------------------------------------------------------------
# The keyboard's Pico
# --------------------------------------------------------------------------
# The Pico that reads the USB keyboard runs ONE firmware for all three
# machines (coco2/tools/pico/coco_kbd.c, from 2026-10-20): each machine's keys
# go where only that machine reads them, so changing the board's machine never
# means changing the Pico's.  Before that each machine had a fork, so a Pico
# last flashed from one of those needs this one once.  A Pico held in BOOTSEL
# as it is plugged in shows up as a drive, RPI-RP2, and takes a .uf2 copied
# onto it, then restarts on it.
PICO_UF2 = "coco_kbd.uf2"


def pico_firmware(key=None, fw=None, project=None):
    """(name, bytes) of the keyboard Pico's firmware: the one this project
    builds (tools/pico/build/coco_kbd.uf2), else the coco_kbd.uf2 in a
    firmware zip.  None if neither.  `key` is accepted for the callers that
    still say which machine they are setting up; every machine takes the
    same firmware.  A zip's other .uf2 (the old nano09_kbd.uf2) is a
    fork from before, and is never offered."""
    project = project or fpga_project()
    if project:
        p = os.path.join(project, "tools", "pico", "build", PICO_UF2)
        if os.path.isfile(p):
            return PICO_UF2, read(p)
    if fw is not None and fw.uf2 == PICO_UF2:
        with zipfile.ZipFile(fw.path) as z:
            return fw.uf2, z.read(fw.uf2)
    return None


def pico_drives():
    """Mount points of Picos waiting in BOOTSEL."""
    out = []
    user = os.environ.get("USER") or ""
    for top in (f"/media/{user}", f"/run/media/{user}", "/media"):
        try:
            names = os.listdir(top)
        except OSError:
            continue
        for n in names:
            d = os.path.join(top, n)
            try:
                with open(os.path.join(d, "INFO_UF2.TXT")) as f:
                    if "RP2" in f.read(400) and d not in out:
                        out.append(d)
            except OSError:
                continue
    return out


def install_uf2(data, drive, name="firmware.uf2"):
    """Copy a .uf2 onto a Pico in BOOTSEL.  It restarts on its new firmware
    as soon as the last block lands, so the drive can vanish before the file
    is closed; that is success, not a failure."""
    if not data.startswith(b"UF2\n"):
        raise ValueError("that is not a .uf2 file")
    try:
        with open(os.path.join(drive, name), "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
    except OSError:
        if os.path.isdir(drive) and os.path.isfile(os.path.join(drive, "INFO_UF2.TXT")):
            raise
