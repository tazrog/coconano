#!/usr/bin/env python3
"""Draw every menu screen in the Operator's Manual from the real menu RTL.

    python3 tools/manual_screens.py          # writes docs/img/menu/*.png

Each picture is one frame of src/video/menu_overlay.v, run in Icarus Verilog
by sim/rtl/tb_manual_screens.v with the menu's state set for that screen, and
the character generator the machine itself uses -- so the pictures are what
the machine draws, not a mock-up, and they follow any change to the menu.

The file names come from NAMES below, laid out as sd_store lays out its name
RAM.  Each picture is cropped to the menu panel and doubled, pixel for pixel.
"""
import os
import struct
import subprocess
import sys
import tempfile
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_menu_text  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "..", "docs", "img", "menu")
# src/edition.v first, as in build.tcl: the menu as the machine has it (no rename)
SRC = ["src/edition.v", "sim/rtl/tb_manual_screens.v", "src/video/menu_overlay.v",
       "src/video/video_timing.v", "src/mem/coco_memory.v", "sim/rtl/gowin_prims.v"]

# Catalogue entries, as the card scan would number them: CARTS, then DISKS,
# then TAPES, then the ROMs.  A trailing "/" marks a folder.
NAMES = {
    0: "ARCADE/", 1: "BLOCKS", 2: "CHESS", 3: "GALAXY", 4: "MAZERUN",
    5: "PINBALL", 6: "SPACEWAR", 7: "TENNIS",
    10: "GAMES/", 11: "ADVENTUR", 12: "BASICPRG", 13: "BLKJACK", 14: "MYWORK",
    15: "NEW01", 16: "UTILS",
    20: "BLANK3", 21: "BLANK4", 22: "CSAVE", 23: "STARTREK", 24: "TAPE01", 25: "TAPE02",
    30: "CLASSIC/", 31: "FROGGER", 32: "INVADERS", 33: "PACKMAN",
    40: "COCO1/", 41: "HDBDOS/", 42: "EDTASM", 43: "SUPERDOS",
    50: "BASIC13", 51: "EXTBAS11", 52: "DISK11", 53: "EDTASM", 54: "SUPERDOS",
    60: "PRINT01", 61: "PRINT02", 62: "PRINT03",
}

# A print job as the virtual printer files it -- what LLIST sends, CR LF line
# ends -- in names[1536-2047], where sd_store puts the page being viewed.
PRINT_PAGE = (
    "10 REM *** CHECKBOOK ***\r\n"
    "20 CLS:PRINT\"BALANCE\";B\r\n"
    "30 INPUT \"AMOUNT\";A\r\n"
    "40 IF A=0 THEN 90\r\n"
    "50 B=B+A\r\n"
    "60 PRINT \"NEW BALANCE IS\";B;\"DOLLARS AND THIS LINE IS LONGER THAN FIFTY-SIX COLUMNS\"\r\n"
    "70 GOTO 30\r\n"
    "90 PRINT \"DONE\"\r\n"
    "100 END\r\n"
    "\r\n"
    "Lower case prints too, on the T1 character set.\r\n"
).encode()
# Name slots (name RAM 1344 + slot*8, see tools/gen_menu_text.py): 0 and 1 the folders
# named in the title bar, 4-7 the disk in each drive.
SLOTS = {0: "ARCADE", 1: "CLASSIC", 4: "ADVENTUR", 5: "MYWORK"}


def dirbits(*ix):
    return "%x" % sum(1 << i for i in ix)


def keys(word):
    """A name as the rename editor holds it: CoCo matrix positions, 6 bits each."""
    v = 0
    for k, ch in enumerate(word):
        p = ord(ch) - ord("A") + 1 if ch.isalpha() else 32 + int(ch)
        v |= p << (6 * k)
    return "%x" % v


CART = dict(level=1, fbase=0, ffiles=8, ffirst=1, rows=9, dirs=dirbits(0))
DISK = dict(level=2, fbase=10, ffiles=7, ffirst=3, rows=10, dirs=dirbits(10),
            drvhave=3, drvidxs="%x" % (11 | (14 << 7)))
TAPE = dict(level=3, fbase=20, ffiles=6, ffirst=1, rows=7, tapem=1, tapeix=24)
PRN  = dict(level=5, fbase=60, ffiles=3, ffirst=1, rows=4)

# name: the menu's state for that picture
SCENES = {
    "home":         dict(level=0, sel=1, rows=9),
    "home_saved":   dict(level=0, sel=4, rows=9, msg=4),
    "carts":        dict(CART, sel=3),
    "carts_folder": dict(level=1, fbase=30, ffiles=4, ffirst=1, rows=5, sel=2,
                         foldcat=0, fdepth=1, dirs=dirbits(30)),
    "carts_empty":  dict(level=1, fbase=0, ffiles=0, ffirst=1, rows=2, sel=1, msg=5),
    "disks":        dict(DISK, sel=5),
    "disks_drive1": dict(DISK, sel=1, actdrive=1),
    "disks_new":    dict(DISK, sel=2, mkstat=2, newnum=2),
    "disks_mounted": dict(DISK, sel=6, msg=3),
    "tapes":        dict(TAPE, sel=5, tapeh=1),
    "tapes_mid":    dict(TAPE, sel=5, tapeh=0),
    "tapes_end":    dict(TAPE, sel=5, tapeh=0, tapeend=1),
    "tapes_ready":  dict(TAPE, sel=4, tapeix=23, tapeh=1, msg=6),
    "settings":     dict(level=4, sel=1, rows=7, settings=0x0001),
    "settings_monitor": dict(level=4, sel=5, rows=7, settings=0x2001, msg=7),
    "prints":       dict(PRN, sel=2),
    "prints_view":  dict(PRN, sel=1, viewon=1, renidx=60, viewlen=len(PRINT_PAGE)),
    "prints_view2": dict(PRN, sel=1, viewon=1, renidx=60, viewlen=len(PRINT_PAGE),
                         viewstart=PRINT_PAGE.index(b"60 PRINT")),
    "no_basic":     dict(level=0, sel=0, rows=9, nobasic=1),
}


def names_hex():
    # the RAM as the bitstream starts it -- the menu's labels --
    # then what the card scan and the drives put in it
    ram = gen_menu_text.image()
    for ix, nm in NAMES.items():
        ram[ix * 8: ix * 8 + 8] = nm.rstrip("/").ljust(8)[:8].encode()
    for slot, nm in SLOTS.items():
        a = gen_menu_text.SLOT_BASE + slot * 8
        ram[a: a + 8] = nm.ljust(8)[:8].encode()
    ram[1536: 1536 + len(PRINT_PAGE)] = PRINT_PAGE
    return "\n".join("%02x" % b for b in ram) + "\n"


def png(path, w, h, px):
    raw = b"".join(b"\x00" + bytes(px[y * w * 3:(y + 1) * w * 3]) for y in range(h))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n"
                           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                           + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main(only=None):
    os.makedirs(OUT, exist_ok=True)
    work = tempfile.mkdtemp(prefix="manual_screens_")
    open(os.path.join(work, "names.hex"), "w").write(names_hex())
    # the character generator reads its ROM by bare name, from where it runs
    import shutil
    for hx in ("charrom.hex", "rom_basic.hex"):
        for src in (os.path.join(ROOT, hx), os.path.join(ROOT, "src", "video", hx),
                    os.path.join(ROOT, "src", "mem", hx)):
            if os.path.exists(src):
                shutil.copy(src, os.path.join(work, hx))
                break
    exe = os.path.join(work, "tb")
    # Icarus Verilog if it is there, otherwise Verilator (the same testbench,
    # the same plusargs; it takes longer to build and less to run)
    if shutil.which("iverilog"):
        subprocess.check_call(["iverilog", "-g2012", "-I", "src", "-I", "src/video",
                               "-o", exe] + SRC, cwd=ROOT)
        run = ["vvp", "-n", exe]
    else:
        # -D__ICARUS__: the RTL's behavioural stand-ins (the character ROM's
        # $readmemh in place of a Gowin DPB), as under Icarus
        subprocess.check_call(["verilator", "--binary", "-j", "0", "--timing",
                               "-Wno-fatal", "-Wno-lint", "-Wno-style", "-D__ICARUS__",
                               "-Isrc", "-Isrc/video", "--top-module", "tb_manual_screens",
                               "--Mdir", os.path.join(work, "obj"), "-o", exe] + SRC,
                              cwd=ROOT, stdout=subprocess.DEVNULL)
        run = [exe]
    W, H, PAD, SCALE = 720, 480, 10, 2
    for name, st in SCENES.items():
        if only and name not in only:
            continue
        args = ["+%s=%s" % (k, v) for k, v in st.items()]
        subprocess.check_call(run + args, cwd=work, stdout=subprocess.DEVNULL)
        frame = {}
        for line in open(os.path.join(work, "menu_frame.txt")):
            x, y, c = line.split()
            frame[(int(x), int(y))] = int(c, 16)
        # the panel: whatever is not the menu's background, inside the thin
        # border the overlay draws round the whole screen
        from collections import Counter
        bg = Counter(frame.values()).most_common(1)[0][0]
        lit = [(x, y) for (x, y), c in frame.items()
               if c != bg and 8 <= x < W - 8 and 8 <= y < H - 8]
        x0 = max(min(x for x, _ in lit) - PAD, 0); x1 = min(max(x for x, _ in lit) + PAD, W - 1)
        y0 = max(min(y for _, y in lit) - PAD, 0); y1 = min(max(y for _, y in lit) + PAD, H - 1)
        w, h = (x1 - x0 + 1) * SCALE, (y1 - y0 + 1) * SCALE
        px = bytearray(w * h * 3)
        for yy in range(h):
            for xx in range(w):
                c = frame.get((x0 + xx // SCALE, y0 + yy // SCALE), 0)
                i = (yy * w + xx) * 3
                px[i:i + 3] = bytes(((c >> 16) & 255, (c >> 8) & 255, c & 255))
        out = os.path.join(OUT, name + ".png")
        png(out, w, h, px)
        print("wrote", os.path.relpath(out, ROOT), w, "x", h)


if __name__ == "__main__":
    main(set(sys.argv[1:]) or None)
