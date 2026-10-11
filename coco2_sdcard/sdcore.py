"""Card layout logic for the CoCo 2 FPGA SD card tool.

Everything here is independent of the window, so it can be driven from the
command line and tested against a disk image.

What the FPGA expects (from coco2/src/sd/sd_store.v):

  * FAT32.  It reads short 8.3 names only, so every file is given one: up to
    eight upper-case letters and digits, and an extension it recognises.
  * /CARTS  *.CCC   cartridges, at most 16 KB
    /DISKS  *.DSK   RS-DOS images, at most 512 sectors (256 KB)
    /TAPES  *.CAS *.WAV   WAV as 8-bit mono PCM with a plain 44-byte header
    /ROMS   *.ROM *.CCC   16 KB replaces BASIC, smaller loads as a cartridge
    /COCO2.CFG      settings: "CC2CFG01", settings word, the ROM set (10-13)
    Singular folder names (CART, DISK, TAPE, ROM) and COCO for ROMS also work,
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
  * /PRINTS, where the virtual printer files every print job as PRINTnn.TXT
    (FPGA build 20261002.02b on).  The CoCo only prints to the card if the
    folder is there, so every transfer makes it.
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
    "rom":  ("ROMS",  ("ROMS", "ROM", "COCO")),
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

NEWDSK_RE = re.compile(r"^NEW[0-9][0-9]\.DSK$")
# The CoCo's printer: one file a print job, PRINT01.TXT up, in /PRINTS
PRINTS_FOLDER = "PRINTS"
PRINTS_ALIASES = ("PRINTS", "PRINT")        # what sd_store.v accepts
PRINT_RE = re.compile(r"^PRINT[0-9][0-9]\.TXT$", re.IGNORECASE)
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
    vdg_t1: bool = False       # bit 3     MC6847T1 lowercase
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


def cfg_bytes(settings, boot_cluster=0):
    """The 512 bytes of COCO2.CFG, laid out as sd_store.v's cfg_ch().

    Bytes 10-13 are the ROM set: the first cluster of the folder of /CUSTOM
    the CoCo builds its machine from, picked in its menu, or 0 for /ROMS.
    (They held a boot ROM's cluster before FPGA build 260921.03a, and were
    zero from then until ROM sets.)  Bytes 14-17 are the first cluster of the
    last tape mounted.  Both are the FPGA's to write: this leaves them zero,
    and execute() keeps an existing card's."""
    return (b"CC2CFG01" + struct.pack("<HI", settings.word(), boot_cluster)
            ).ljust(512, b"\0")


def parse_cfg(data):
    """(Settings, bytes 10-13) from COCO2.CFG, or None if not valid.  The
    second value is what an older card left in the retired boot-ROM field."""
    if len(data) < 14 or data[:8] != b"CC2CFG01":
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
    kind: str                 # cart / disk / tape / rom
    card_name: str            # 8.3 name on the card
    size: int
    src: str = ""             # source path, "" for generated content
    note: str = ""            # shown in the preview
    ok: bool = True           # can go on the card at all
    include: bool = True      # the user's tick
    gen: str = ""             # "blank", "cocobas", "wavconv", "card"
    status: str = ""          # filled in by make_plan(): new / replace / same ...
    sub: str = ""             # folder below the card folder, "" at its top

    @property
    def where(self):
        """CARTS/ARCADE -- the card folder this goes in."""
        return join_sub(FOLDERS[self.kind][0], self.sub)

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
                              and d.upper() not in BACKUP_SKIP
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


class Items(list):
    """scan_sources()'s result: the items, plus `left_out` -- the files found
    in a source folder that is not for their kind, which make_plan() names in
    a warning instead of copying."""
    left_out = ()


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
            it.ok, it.note = False, f"{size // 1024} KB, larger than the 16 KB cartridge window"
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

    # /ROMS and /CUSTOM are gathered together, because both hold ROM images
    # and which folder each one lands in is decided here: by the source folder
    # it came from first, then by what the image actually is.
    roms = [(p, "rom") for p, _, _, _ in found["rom"]] \
         + [(p, "custom") for p, _, _, _ in found["custom"]]
    # shallowest copy of each file name wins (roms/x.rom over roms/Backup/x.rom)
    roms.sort(key=lambda t: (t[0].count(os.sep), t[0].lower()))
    seen = {}
    for q, src in roms:
        seen.setdefault(os.path.basename(q).lower(), (q, src))
    # The two halves of stock BASIC only count as such from the ROM folder:
    # a bas13.rom put in the custom folder is a file the user wants listed.
    builtin = {b: (seen[b][0] if b in seen and seen[b][1] == "rom" else None)
               for b in BUILTIN_ROMS}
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
        system = (src == "rom"
                  and (role in ("basic", "extended")
                       or (role == "cart" and size < BASIC_SIZE
                           and base.startswith("D"))))
        kind = "rom" if system else "custom"
        it = Item(kind, unique_name(base, ext, names_in(kind)), size, p)
        if size == 0:
            it.ok, it.note = False, "empty file"
        elif size > ROM_MAX:
            it.ok, it.note = False, f"{size // 1024} KB, larger than 24 KB"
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
    if builtin["bas13.rom"]:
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
    items.sort(key=lambda it: (ORDER.index(it.kind), it.sub,
                               it.gen == "blank", it.card_name))
    items = Items(items)
    items.left_out = stray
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
              write_cfg=True, settings=None, enabled=None, drop=(), keep=()):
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

    Card files not in the source folders are added to `items` with
    gen="card", so each can be unticked; "oncard" is one left as it is.
    """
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
                if prune and f.path not in keep and not protected_name(kind, f.upper, f.size):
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
    if not got_basic:
        warnings.insert(0,
            "Nothing in /ROMS is a BASIC, so this card carries no operating "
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

    # The CoCo's printer only prints to the card when there is a /PRINTS
    if not find_ci(card, PRINTS_ALIASES):
        os.makedirs(os.path.join(card, PRINTS_FOLDER), exist_ok=True)
        log(f"made folder /{PRINTS_FOLDER} (where the CoCo's printer files its print jobs)")
    os.sync()

    if plan.write_cfg:
        progress(done[0] / total, "COCO2.CFG")
        # No boot ROM: the CoCo works out what to load from /ROMS itself.
        data = cfg_bytes(plan.settings)
        cfg = next((os.path.join(card, n) for n in os.listdir(card)
                    if n.upper() == "COCO2.CFG"), None)
        if cfg and os.path.getsize(cfg) >= 512:
            # Rewrite in place: same clusters, as the FPGA itself does.  Bytes
            # 10-13 are the ROM set the CoCo was told to use and 14-17 the
            # last tape it mounted, both put back at power-up; they belong to
            # the machine, so they are kept.
            with open(cfg, "r+b") as f:
                old = f.read(512)
                if old[:8] == b"CC2CFG01":
                    data = data[:10] + old[10:18] + data[18:]
                f.seek(0)
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
        else:
            _write(os.path.join(card, "COCO2.CFG"), data)
        log(f"write COCO2.CFG (settings ${plan.settings.word():04X})")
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
    """[(name, path)] of the print jobs on the card, oldest number first."""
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
# Not part of what the CoCo uses, so never copied into a backup.
BACKUP_SKIP = ("SYSTEM VOLUME INFORMATION", "$RECYCLE.BIN", "LOST.DIR")


def card_tree(card):
    """Every file on the card as (relative path, absolute path), in on-card
    directory order.  The order is kept on purpose: the FPGA lists each folder
    in the order its entries sit in the directory, so a backup unpacked onto a
    fresh card in this order gives the same menu."""
    out = []

    def walk(rel):
        here = os.path.join(card, rel) if rel else card
        for e in os.scandir(here):
            if e.name.upper() in BACKUP_SKIP or e.name.startswith(".Trash-"):
                continue
            r = os.path.join(rel, e.name) if rel else e.name
            if e.is_dir(follow_symlinks=False):
                walk(r)
            elif e.is_file(follow_symlinks=False):
                out.append((r, e.path))
    walk("")
    return out


def backup_name(card, label=""):
    tag = re.sub(r"[^A-Za-z0-9_-]+", "", label or "") or "SD"
    return f"COCO2-{tag}-backup-{time.strftime('%Y%m%d-%H%M%S')}.zip"


def backup_card(card, dest_dir, label="", log=print, progress=None, cancel=None):
    """Copy every file on the card into one zip in dest_dir.  Read-only on the
    card.  The zip is written under a temporary name, read back and checked
    against the card, and only then given its real name, so a zip with the
    final name is always a complete one.  Returns (zip path, files, bytes)."""
    progress = progress or (lambda frac, text: None)
    cancel = cancel or (lambda: False)
    if not os.path.isdir(card):
        raise RuntimeError(f"{card} is not a folder")
    if os.path.realpath(dest_dir).startswith(os.path.realpath(card) + os.sep) \
            or os.path.realpath(dest_dir) == os.path.realpath(card):
        raise RuntimeError("the backup cannot go onto the card it is backing up")
    os.makedirs(dest_dir, exist_ok=True)
    final = os.path.join(dest_dir, backup_name(card, label))
    files = card_tree(card)
    if not files:
        raise RuntimeError("the card has no files to back up")
    total = sum(os.path.getsize(a) for _, a in files) or 1
    tmp = final + ".partial"
    done = 0
    digests = {}
    try:
        with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for rel, path in files:
                if cancel():
                    raise Cancelled()
                progress(done / total * 0.9, f"backing up {rel}")
                data = read(path)
                digests[rel] = hashlib.sha256(data).hexdigest()
                # A zip cannot hold a date before 1980.  The files the CoCo
                # makes itself -- PRINTnn.TXT, NEWnn.DSK, COCO2.CFG -- carry
                # no date at all, which Linux shows as the first moment of
                # 1980 in UTC: 31 December 1979 anywhere west of Greenwich.
                # Those go in dated 1 January 1980; the bytes are unchanged.
                when = max(time.localtime(os.path.getmtime(path))[:6],
                           (1980, 1, 1, 0, 0, 0))
                info = zipfile.ZipInfo(rel.replace(os.sep, "/"), when)
                info.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(info, data)
                done += len(data)
                log(f"backup {rel}  ({len(data)} bytes)")
        # Read it back: every file present, and byte-for-byte what the card has.
        progress(0.95, "checking the backup")
        with zipfile.ZipFile(tmp) as z:
            bad = z.testzip()
            if bad:
                raise RuntimeError(f"the backup is damaged at {bad}")
            names = z.namelist()
            if len(names) != len(files):
                raise RuntimeError(f"the backup holds {len(names)} files, the card {len(files)}")
            for rel, _ in files:
                if hashlib.sha256(z.read(rel.replace(os.sep, "/"))).hexdigest() != digests[rel]:
                    raise RuntimeError(f"{rel} in the backup does not match the card")
        with open(tmp, "rb+") as f:
            os.fsync(f.fileno())
        os.replace(tmp, final)
    except BaseException:
        try:
            os.remove(tmp)
        except OSError:
            pass
        raise
    progress(1.0, "backup done")
    log(f"backed up {len(files)} files, {done} bytes, to {final}")
    return final, len(files), done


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


def mount(card):
    out = udisks("mount", "-b", card.path)
    m = re.search(r" at (.+?)\.?$", out)
    return m.group(1) if m else ""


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


def format_fat32(card, label="COCO2"):
    """Erase `card` (a partition or a bare device) as FAT32."""
    if not card.removable:
        raise RuntimeError("refusing to format a device that is not removable")
    if card.mountpoint:
        udisks("unmount", "-b", card.path)
    mkfs = shutil.which("mkfs.vfat") or "/usr/sbin/mkfs.vfat"
    r = subprocess.run(["pkexec", mkfs, "-F", "32", "-n", label[:11].upper(),
                        card.path], capture_output=True, text=True, timeout=600)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip() or "format cancelled")
    card.fstype, card.fsver, card.label, card.mountpoint = "vfat", "FAT32", label, ""
    return mount(card)


# --------------------------------------------------------------------------
# Remembered choices
# --------------------------------------------------------------------------
CONFIG_PATH = os.path.join(os.path.expanduser("~"), ".config", "coco2-sdcard",
                           "config.json")


def default_sources():
    # The folders beside the FPGA project -- fpga/cart, fpga/disks, ... --
    # wherever this program is: inside the project (coco2/coco2_sdcard) or,
    # as it was until 2026-10-02, beside it.
    proj = fpga_project()
    bases = ([os.path.dirname(proj)] if proj else []) + [os.path.dirname(HERE)]
    guess = {"cart": ("cart", "carts"), "disk": ("disks", "disk"),
             "tape": ("tape", "tapes"), "rom": ("roms", "rom"),
             "custom": ("custom", "customs")}
    out = {}
    for kind, names in guess.items():
        out[kind] = next((os.path.join(b, n) for b in bases for n in names
                          if os.path.isdir(os.path.join(b, n))), "")
    return out


def load_config():
    cfg = {"sources": default_sources(), "enabled": {k: True for k in FOLDERS},
           "blank_tapes": True, "folders": True,
           "replace": True, "tidy": False, "prune": False,
           "write_cfg": False, "settings": dataclasses.asdict(Settings()),
           "backup_dir": os.path.join(os.path.expanduser("~"), "CoCo2 SD backups"),
           "save_prints": True,
           "prints_dir": os.path.join(os.path.expanduser("~"), "CoCo2 prints"),
           "firmware_dir": ""}
    try:
        with open(CONFIG_PATH) as f:
            saved = json.load(f)
        for k in cfg:
            if k in saved:
                if isinstance(cfg[k], dict):
                    cfg[k].update(saved[k])
                else:
                    cfg[k] = saved[k]
    except (OSError, ValueError):
        pass
    # Settings that have since been removed (tape_monitor and the sound
    # troubleshooting bits) may still be in an old config file; Settings()
    # refuses unknown fields, so drop them rather than fail to start.
    known = {f.name for f in dataclasses.fields(Settings)}
    cfg["settings"] = {k: v for k, v in cfg["settings"].items() if k in known}
    return cfg


def save_config(cfg):
    os.makedirs(os.path.dirname(CONFIG_PATH), exist_ok=True)
    tmp = CONFIG_PATH + ".tmp"
    with open(tmp, "w") as f:
        json.dump(cfg, f, indent=2)
    os.replace(tmp, CONFIG_PATH)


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
    os.path.dirname(HERE),                       # coco2/coco2_sdcard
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


def read_firmware(path):
    """Check a firmware zip and say what is in it.  Raises ValueError with a
    sentence fit to show the user if it is not one, or is damaged."""
    try:
        z = zipfile.ZipFile(path)
    except (OSError, zipfile.BadZipFile) as e:
        raise ValueError(f"{os.path.basename(path)} is not a zip file ({e})") from None
    with z:
        names = set(z.namelist())
        if "manifest.json" not in names:
            raise ValueError(f"{os.path.basename(path)} is not a CoCo 2 Nano "
                             "firmware zip: it has no manifest.json")
        try:
            m = json.loads(z.read("manifest.json"))
        except ValueError:
            raise ValueError("its manifest.json cannot be read") from None
        if not isinstance(m, dict) or not isinstance(m.get("format"), int):
            raise ValueError("its manifest.json is not a firmware manifest")
        if m["format"] > FIRMWARE_FORMAT:
            raise ValueError(f"it is a newer kind of firmware zip (format "
                             f"{m['format']}) than this program knows: update "
                             "the SD card program")
        if m.get("device") != FIRMWARE_DEVICE:
            raise ValueError(f"it is for a {m.get('device') or 'different'} "
                             f"FPGA, not the Tang Nano 20K's {FIRMWARE_DEVICE}")
        fs = m.get("bitstream", "")
        for need in (fs, "flash.sh"):
            if need not in names:
                raise ValueError(f"it is missing {need or 'its bitstream'}")
        h = hashlib.sha256()
        size = 0
        with z.open(fs) as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
                size += len(chunk)
        if h.hexdigest() != m.get("sha256") or size != m.get("size"):
            raise ValueError("its bitstream does not match its manifest: the "
                             "zip is damaged, download or build it again")
    return Firmware(path=os.path.abspath(path), version=str(m.get("version", "?")),
                    built=str(m.get("built", "")), size=size,
                    sha256=m["sha256"], bitstream=fs)


def find_firmware(folder):
    """The firmware zips in a folder, newest build first (by the version in
    the name, which sorts as a date), then newest file."""
    try:
        names = os.listdir(folder)
    except OSError:
        return []
    zips = [os.path.join(folder, n) for n in names
            if n.lower().endswith(".zip") and "firmware" in n.lower()]
    return sorted(zips, key=lambda p: (os.path.basename(p), os.path.getmtime(p)),
                  reverse=True)


def firmware_folder(project=None):
    """Where a firmware zip is most likely to be: the project's release/."""
    project = project or fpga_project()
    return os.path.join(project, "release") if project else None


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
