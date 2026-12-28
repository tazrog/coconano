#!/usr/bin/env python3
"""Unit tests that need no card.   python3 tests/test_units.py"""
import os
import struct
import sys
import tempfile
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import sdcore  # noqa: E402

fails = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        fails.append(what)


# --- settings word matches menu.v -------------------------------------------
check(sdcore.Settings.from_dict({"real_kbd": True, "pal": True}).pal, "an old saved config with real_kbd still loads")
check(sdcore.Settings.from_dict({"joy_two": False, "vdg_t1": True}).vdg_t1, "and one with joy_two")
check(sdcore.Settings().word() == 0x0001, "defaults are menu.v's SET_DEFAULT $0001")
for field, bit in [("aspect_169", 2), ("vdg_t1", 3), ("pal", 4), ("kbd_pc", 5),
                   ("hdmi_mute", 6), ("dvi", 13)]:
    s = sdcore.Settings(**{'artifact': 0, field: True})
    check(s.word() == 1 << bit, f"{field} is settings[{bit}]")
check(sdcore.Settings(artifact=2).word() == 2, "artifact phase B is settings[1:0]=2")
# The bits the retired rows used must go out as zero: the FPGA masks them on
# the way in, so a card carrying them would silently disagree with the machine.
check(sdcore.Settings(artifact=0).word() & 0b0001_1111_1000_0000 == 0,
      "retired settings bits are written as zero")
# Bits 15:14 were SPEED POKE until 2026-11-30: retired, read and written as zero.
check(sdcore.Settings.from_word(0xC001).word() == 0x0001,
      "the old speed poke bits (15:14) are dropped on the way through")
RETIRED = 0b1101_1111_1000_0000     # 7 (joystick ports), 8 (real keyboard), 9-12, 14-15 (speed poke)
for w in (0x0001, 0x2612, 0x3FFE, 0x0000, 0x8001, 0x4000, 0x0081):
    back = sdcore.Settings.from_word(w).word()
    # The retired bits are dropped on the way through, exactly as the FPGA
    # drops them when it reads a card; everything else survives.
    check(back == w & ~RETIRED, f"word ${w:04X} round-trips, minus retired bits")
cfg = sdcore.cfg_bytes(sdcore.Settings())
check(len(cfg) == 512 and cfg[:8] == b"CC2CFG01", "CFG is 512 bytes with CC2CFG01")
check(cfg[8:10] == bytes([0x01, 0x00]),
      "the settings word, little endian (sd_store.v cfg_ch)")
# Bytes 10-13 held the boot ROM's first cluster.  Nothing is remembered any
# more -- the CoCo builds its machine out of /ROMS at every power-up -- so the
# field is written as zero, and an older card's value is read back only to be
# ignored.
check(cfg[10:14] == bytes(4), "and zero for the ROM set: /ROMS")
check(sdcore.parse_cfg(cfg)[1] == 0, "which parses back as no ROM set")
check(sdcore.parse_cfg(sdcore.cfg_bytes(sdcore.Settings(), 0x12345678))[1]
      == 0x12345678, "an older card's value can still be read off it")
check(sdcore.parse_cfg(b"junk" * 200) is None, "a file without the magic is refused")

# --- names ----------------------------------------------------------------
check(sdcore.short_base("dungeonsofdaggorath") == "DUNGEONS", "long names truncate to 8")
check(sdcore.short_base("clowns_ballowns") == "CLOWNSBA", "punctuation dropped")
check(sdcore.short_base("!!!", "CART") == "CART", "an empty name falls back")
taken = set()
names = [sdcore.unique_name("SAMENAME", "CCC", taken) for _ in range(12)]
check(len(set(names)) == 12 and all(len(n.split(".")[0]) <= 8 for n in names),
      f"collisions get suffixes within 8 chars ({names[1]}, {names[11]})")

# --- WAV ------------------------------------------------------------------
tmp = tempfile.mkdtemp()
good = os.path.join(tmp, "good.wav")
with wave.open(good, "wb") as w:
    w.setnchannels(1); w.setsampwidth(1); w.setframerate(22050)
    w.writeframes(bytes(range(256)) * 10)
check(sdcore.wav_info(good)[0], "8-bit mono 22050 Hz WAV is used as it is")
bad = os.path.join(tmp, "bad.wav")
with wave.open(bad, "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(32000)
    w.writeframes(struct.pack("<hh", 16000, -16000) * 32000)
ok, desc = sdcore.wav_info(bad)
check(not ok and "32000" in desc, f"16-bit stereo 32 kHz needs converting ({desc})")
conv = sdcore.convert_wav(bad)
check(conv[:4] == b"RIFF" and conv[36:40] == b"data" and len(conv) == 44 + struct.unpack_from("<I", conv, 40)[0],
      "converted WAV has the plain 44-byte header the FPGA skips")
ch, rate, bits = struct.unpack_from("<H", conv, 22)[0], struct.unpack_from("<I", conv, 24)[0], struct.unpack_from("<H", conv, 34)[0]
check((ch, bits) == (1, 8) and rate in sdcore.WAV_RATES, f"converted to {rate} Hz 8-bit mono")
check(abs(len(conv) - 44 - 22050) < 5, "one second stays one second")
conv_path = os.path.join(tmp, "conv.wav")
open(conv_path, "wb").write(conv)
check(sdcore.wav_info(conv_path)[0], "the converted file passes the same check")

print("\nsubfolders are searched and files sorted by type")
FLAT = dict(blank_tapes=False, folders=False)
src = os.path.join(tmp, "src")
def put(rel, data):
    p = os.path.join(src, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "wb").write(data)
put("carts/megabug.ccc", b"\x01" * 8192)
put("carts/Arcade/digdug.ccc", b"\x02" * 8192)
put("carts/Arcade/pacman.rom", b"\x03" * 8192)       # .rom among carts: a cart
put("carts/Arcade/Deep/zaxxon.bin", b"\x04" * 8192)
put("carts/Arcade/Deep/Deeper/hidden.ccc", b"\x0d" * 8192)   # a third level
put("carts/Mixed/frogger.dsk", b"\x05" * 161280)     # a disk among the carts
put("carts/Mixed/story.cas", b"\x06" * 4000)         # a tape among the carts
put("carts/Mixed/readme.txt", b"hello")              # not a CoCo file
put("carts/.hidden/secret.ccc", b"\x07" * 8192)      # hidden folder: skipped
put("disks/Games/Adventure/zork.dsk", b"\x08" * 161280)
put("disks/Utils/edtasm.rom", b"\x09" * 8192)        # a ROM among the disks
put("tapes/Side A/bounce.cas", b"\x0a" * 3000)
put("tapes/Side A/megabug.ccc", b"\x01" * 8192)      # a cart in the tape folder: left out
put("carts/Classics/megabug.ccc", b"\x01" * 8192)    # same bytes as carts/megabug
put("roms/edtasm.ccc", b"\x0b" * 8192)               # a ROM image, but not the machine
sources = {k: os.path.join(src, k + "s") for k in ("cart", "disk", "tape", "rom")}
items = sdcore.scan_sources(sources, **FLAT)
got = {(it.kind, it.card_name) for it in items if it.ok}
for want in [("cart", "MEGABUG.CCC"), ("cart", "DIGDUG.CCC"), ("cart", "PACMAN.CCC"),
             ("cart", "ZAXXON.CCC"), ("disk", "ZORK.DSK"), ("tape", "BOUNCE.CAS"),
             ("cart", "EDTASM.CCC")]:      # a ROM that is not the machine: a cartridge
    check(want in got, f"{want[1]} goes to {sdcore.FOLDERS[want[0]][0]}")
# Each source folder supplies its own kind only (2026-10-01: a MYCARTS folder
# of cartridges kept among the disks doubled every cartridge on the card).
for name in ("FROGGER.DSK", "STORY.CAS", "EDTASM.ROM"):
    check(not any(it.card_name == name for it in items),
          f"{name}, kept in a folder for another kind, is not copied")
check(not any(it.src.endswith(os.path.join("Side A", "megabug.ccc")) for it in items),
      "a cartridge in the tape folder is not copied, not even as a duplicate")
lo = sorted((os.path.basename(p), k, fk) for p, k, fk, _ in items.left_out)
check(lo == [("edtasm.rom", "rom", "disk"), ("frogger.dsk", "disk", "cart"),
             ("megabug.ccc", "cart", "tape"), ("story.cas", "tape", "cart")],
      f"every file left out is reported ({lo})")
note = sdcore.make_plan("", items, write_cfg=False).warnings
check(any("1 disk in the Cartridges folder (Mixed)" in w for w in note),
      "the preview names what was left out and where")
check(not any(it.card_name.startswith("SECRET") for it in items), "hidden folders are skipped")
check(not any(it.card_name.startswith("README") for it in items), "non-CoCo files are ignored")
check(all(it.sub == "" for it in items), "flattened, nothing goes in a card folder")
zork = next(it for it in items if it.card_name == "ZORK.DSK")
check(zork.note == f"from disks{os.sep}Games{os.sep}Adventure", f"the preview says where it came from ({zork.note})")
mega = next(it for it in items if it.card_name == "MEGABUG.CCC")
check(mega.note == "", "a file loose in its own folder has no note")
both = dict(sources, disk=sources["cart"])                 # one folder chosen twice
n_both = sum(1 for it in sdcore.scan_sources(both, **FLAT) if it.kind == "disk")
check(n_both == 1, "a folder chosen for two kinds is not read twice")
nested = dict(sources, disk=src)                           # a source inside another
cards = [it for it in sdcore.scan_sources(nested, **FLAT) if it.kind == "cart" and it.ok]
# five cartridges, and roms/edtasm.ccc, a ROM that is not the machine (a cartridge too)
check(len(cards) == 6, f"a folder nested in another source is not read twice ({len(cards)} carts)")

print("\nthe same subfolders on the card")
fold = sdcore.scan_sources(sources, blank_tapes=False)
where = {}
for it in fold:                     # the same name can be in two folders now
    if it.ok:
        where.setdefault(it.card_name, it.where)
for name, want in [("MEGABUG.CCC", "CARTS"), ("DIGDUG.CCC", "CARTS/ARCADE"),
                   ("PACMAN.CCC", "CARTS/ARCADE"), ("ZAXXON.CCC", "CARTS/ARCADE/DEEP"),
                   ("ZORK.DSK", "DISKS/GAMES/ADVENTUR"), ("BOUNCE.CAS", "TAPES/SIDEA")]:
    check(where.get(name) == want, f"{name} goes to /{want} (got /{where.get(name)})")
check(all(it.where == "ROMS/COCO2" for it in fold if it.kind == "rom"),
      "ROMs stay flat: the FPGA lists no folders in /ROMS/COCO2 ("
      + ", ".join(sorted({it.where for it in fold if it.kind == "rom"})) + ")")
check(all(len(sdcore.sub_parts(it.sub)) <= sdcore.MAX_DEPTH for it in fold),
      "no folder is deeper than the two levels the FPGA can open")
deep = next(it for it in fold if it.card_name == "HIDDEN.CCC")
check(deep.sub == "ARCADE/DEEP" and "from" in deep.note,
      f"a third level is put in the second and the note says where it was ({deep.sub}, {deep.note})")
copy = next(it for it in fold if it.src.endswith(os.path.join("Classics", "megabug.ccc")))
check(copy.ok and copy.where == "CARTS/CLASSICS",
      "the same cart in another folder is kept: two folders, two entries")
zork2 = next(it for it in fold if it.card_name == "ZORK.DSK")
check(zork2.note == "", "and no note repeats what the folder column already says")

print("\nblank tapes go in /TAPES/BLANK, and no blank disks are made")
tapes = [it for it in sdcore.scan_sources(sources) if it.gen == "blank"]
check([it.card_name for it in tapes] == sdcore.BLANK_TAPES, "ten blank tapes, BLANK0-9.CAS")
check(all(it.sub == sdcore.BLANK_FOLDER and it.where == "TAPES/BLANK" for it in tapes),
      "all of them in /TAPES/BLANK, one menu entry for the ten")
check(all(it.size == sdcore.BLANK_TAPE_SIZE and it.content() == bytes(sdcore.BLANK_TAPE_SIZE)
          for it in tapes), "each is 256 KB of silence, like CSAVE.CAS")
check(not any(it.kind == "disk" and it.gen for it in sdcore.scan_sources(sources)),
      "no blank disks are added any more (the CoCo's NEW BLANK DISK makes one)")
check(sdcore.protected_name("disk", "BLANK4.DSK") and
      not sdcore.protected_name("disk", "ZORK.DSK"),
      "a blank disk an older version put on a card is still never overwritten or pruned")
check(sdcore.protected_name("tape", "BLANK4.CAS"), "nor is a blank tape")
put("tapes/Blank/mine.cas", b"\x0c" * 3000)              # a source folder of that name
clash = sdcore.scan_sources(sources)
mine = next(it for it in clash if it.card_name == "MINE.CAS")
check(mine.sub == "BLANK1", f"a source folder called Blank gets out of the way ({mine.sub})")
os.remove(os.path.join(src, "tapes/Blank/mine.cas"))
os.rmdir(os.path.join(src, "tapes/Blank"))

print("\na profile folder that is far too big is left out, with a warning")
huge = os.path.join(tmp, "huge")
os.makedirs(huge)
for i in range(sdcore.TOO_MANY_FILES + 5):
    open(os.path.join(huge, f"f{i}.bin"), "wb").close()
its = sdcore.scan_sources({"disk": huge})
check(not any(it.kind == "disk" for it in its) and its.problems[0].startswith("Disks:"),
      "a folder of thousands of files is not scanned, and the preview says why")
check(sdcore.folder_problem(os.path.expanduser("~")) and "home folder" in
      sdcore.folder_problem(os.path.expanduser("~")), "the home folder itself is refused")

print("\nfolders on the card take menu entries (the FPGA lists them)")
card = os.path.join(tmp, "card")
for rel in ("CARTS/ARCADE/DIGDUG.CCC", "CARTS/GALAGA.CCC", "TAPES/SAVES/TAPE01.CAS",
            "ROMS/COCO2/SUB/OTHER.ROM", "CARTS/.hidden/X.CCC"):
    pth = os.path.join(card, rel)
    os.makedirs(os.path.dirname(pth), exist_ok=True)
    open(pth, "wb").write(b"\x01" * 8192)
plan = sdcore.make_plan(card, [], write_cfg=False)
check(("cart", "ARCADE/") in plan.catalogue and ("tape", "SAVES/") in plan.catalogue,
      "a folder in CARTS or TAPES is counted")
check(not any(n == "SUB/" for _, n in plan.catalogue), "a folder in ROMS/COCO2 is not (the menu has none there)")
check(not any(n.startswith(".") for _, n in plan.catalogue), "hidden folders are not counted")
check(not any(n == "DIGDUG.CCC" for _, n in plan.catalogue), "files inside a folder are not top-level entries")
check(os.path.exists(os.path.join(card, "CARTS/ARCADE/DIGDUG.CCC")), "and are left alone")

print("\nthe card must carry a BASIC: the FPGA has none of its own")


def image(kind, size):
    """A ROM image the way the FPGA reads one: what its ends say is what it is."""
    body = (b"EX" if kind == "extended" else b"\x12\x34") + b"\x5a" * (size - 4)
    return body + (b"\xa0\x27" if kind == "basic" else b"\x44\x39")


for kind, size, want in [("basic", 8192, "basic"), ("basic", 16384, "basic"),
                         ("extended", 8192, "extended"), ("cart", 8192, "cart"),
                         ("basic", 4096, "cart")]:
    got = sdcore.rom_role(data=image(kind, size))
    check(got == want, f"a {size // 1024} KB {kind} image reads as {want} (got {got})")
# 24 KB: a BASIC, then its disk ROM -- the vector is at the BASIC's end
both = image("basic", 16384) + b"DK" + b"\x00" * 8190
check(sdcore.rom_role(data=both) == "basic", "a 24 KB BASIC + disk ROM reads as basic")
check(sdcore.rom_role(data=image("cart", 16384) + image("basic", 8192)) == "cart",
      "and one whose first 16 KB has no reset vector does not")
with tempfile.TemporaryDirectory() as t:
    pth = os.path.join(t, "basicdos.rom")
    open(pth, "wb").write(both)
    check(sdcore.rom_role(pth) == "basic", "the same, read from a file")
    its = sdcore.scan_sources({"rom": t})
    it = [i for i in its if i.src == pth]
    check(it and it[0].ok and it[0].kind == "rom",
          f"and it is copied to /ROMS/COCO2 ({[(i.kind, i.ok, i.note) for i in it]})")
REAL = os.path.join(sdcore.default_sources()["rom"] or "", "bas13.rom")
if os.path.isfile(REAL):
    check(sdcore.rom_role(data=open(REAL, "rb").read()) == "basic",
          "and the real bas13.rom is a BASIC")
else:
    print("  skip no bas13.rom of your own beside the project")

card2 = os.path.join(tmp, "card2")
os.makedirs(os.path.join(card2, "ROMS", "COCO2"), exist_ok=True)
open(os.path.join(card2, "ROMS", "COCO2", "DISK11.ROM"), "wb").write(image("cart", 8192))
plan = sdcore.make_plan(card2, [], write_cfg=False)
check(any("no operating system" in w for w in plan.warnings),
      "an 8 KB cartridge ROM is not a BASIC, and the preview says so")
open(os.path.join(card2, "ROMS", "COCO2", "EXTBAS.ROM"), "wb").write(image("extended", 8192))
plan = sdcore.make_plan(card2, [], write_cfg=False)
check(any("no operating system" in w for w in plan.warnings),
      "nor is an Extended half on its own")
open(os.path.join(card2, "ROMS", "COCO2", "COCOBAS.ROM"), "wb").write(image("basic", 8192))
plan = sdcore.make_plan(card2, [], write_cfg=False)
check(not any("no operating system" in w for w in plan.warnings),
      "an 8 KB Color BASIC is enough, and the warning goes")

print("\nCOCOBAS.ROM is made from whatever halves you have")
romdir = os.path.join(src, "roms")
keep = os.path.join(src, "keep_extbas")
os.rename(os.path.join(romdir, "extbas11.rom"), keep) if os.path.exists(
    os.path.join(romdir, "extbas11.rom")) else None
open(os.path.join(romdir, "bas13.rom"), "wb").write(image("basic", 8192))
its = sdcore.scan_sources(sources, blank_tapes=False)
cb = [it for it in its if it.card_name == "COCOBAS.ROM"]
check(len(cb) == 1 and cb[0].size == 8192 and len(cb[0].content()) == 8192,
      "with only bas13.rom it is 8 KB, Color BASIC on its own")
check("Extended" in cb[0].note, f"and the note says what is missing ({cb[0].note})")
open(os.path.join(romdir, "extbas11.rom"), "wb").write(image("extended", 8192))
its = sdcore.scan_sources(sources, blank_tapes=False)
cb = [it for it in its if it.card_name == "COCOBAS.ROM"]
check(len(cb) == 1 and len(cb[0].content()) == 16384,
      "with both halves it is 16 KB")
check(sdcore.rom_role(data=cb[0].content()) == "basic",
      "and what comes out is a BASIC the FPGA will start on")
os.remove(os.path.join(romdir, "bas13.rom"))
its = sdcore.scan_sources(sources, blank_tapes=False)
check(not any(it.card_name == "COCOBAS.ROM" for it in its)
      and any(it.card_name == "EXTBAS.ROM" for it in its),
      "with only the Extended half there is no COCOBAS to make, so it is "
      "copied as itself")

# --- the CoCo's printouts ----------------------------------------------------
import subprocess  # noqa: E402
import printout    # noqa: E402
pages, cols = printout.read_pages(b"ONE\r\nTWO\rTHREE\nFOUR\x0cFIVE\r\n")
check(pages == [["ONE", "TWO", "THREE", "FOUR"], ["FIVE"]] and cols == 80,
      "CR LF, CR and LF each end a line; a form feed starts a sheet")
pages, _ = printout.read_pages(b"A\tB\x08C\x1bXD\x01E\r\n")
check(pages == [["A" + " " * 7 + "CDE"]],
      "tab to column 8, backspace, ESC and its byte, control codes dropped")
pages, cols = printout.read_pages(b"X" * 100 + b"\r\n")
check(cols == 132 and pages == [["X" * 100]], "a line past 80 makes the job 132 columns")
pages, cols = printout.read_pages(b"Y" * 140 + b"\r\n")
check(cols == 132 and pages == [["Y" * 132, "Y" * 8]], "and past 132 it wraps")
pages, _ = printout.read_pages(b"".join(b"L%03d\r\n" % i for i in range(130)))
check([len(p) for p in pages] == [60, 60, 10], "60 lines a sheet")
check(printout.read_pages(b"") == ([[]], 80), "an empty job is one blank sheet")
check(all(len(printout.FONT[c]) == 12 for c in range(0x20, 0x7F)), "a glyph for every printable code")
with tempfile.TemporaryDirectory() as d:
    job = b'10 PRINT "HELLO (WORLD)"\r\n' + b"".join(b"%d\r\n" % i for i in range(70))
    pdf = printout.to_pdf(job, "PRINT01")
    with open(os.path.join(d, "p.pdf"), "wb") as f:
        f.write(pdf)
    info = subprocess.run(["pdfinfo", os.path.join(d, "p.pdf")],
                          capture_output=True, text=True)
    check(info.returncode == 0 and "Pages:           2" in info.stdout
          and "PRINT01" in info.stdout, "the PDF opens: two sheets, titled PRINT01")
    txt = subprocess.run(["pdftotext", "-layout", os.path.join(d, "p.pdf"), "-"],
                         capture_output=True, text=True).stdout
    check('10 PRINT "HELLO (WORLD)"' in txt and "\n69" in txt,
          "and its text reads back, brackets and all")

import zipfile  # noqa: E402

# --- firmware zips ------------------------------------------------------------
import hashlib  # noqa: E402
import json  # noqa: E402


def fw_zip(path, fs=b"\x5a" * 5000, **over):
    """A firmware zip like tools/make_firmware.py writes, with a flash.sh that
    reports what it was asked to do instead of programming anything."""
    m = {"format": 1, "name": "CoCo 2 Nano", "version": "20261003.01b",
         "board": "Sipeed Tang Nano 20K", "device": "GW2AR-18C",
         "bitstream": "coco2.fs", "size": len(fs),
         "sha256": hashlib.sha256(fs).hexdigest(), "built": "2026-10-03T09:00:00"}
    m.update(over)
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("manifest.json", json.dumps(m))
        z.writestr("coco2.fs", fs)
        z.writestr("flash.sh", 'echo "MODE=$1 SIZE=$(stat -c%s "$FS") '
                               'NAME=$(basename "$FS")"; exit 7\n')
    return path


def fw_refused(path):
    try:
        sdcore.read_firmware(path)
    except ValueError as e:
        return str(e)
    return ""


with tempfile.TemporaryDirectory() as d:
    good = fw_zip(os.path.join(d, "coco2nano-firmware-20261003.01b.zip"))
    fw = sdcore.read_firmware(good)
    check(fw.version == "20261003.01b" and fw.size == 5000,
          "a firmware zip reads: its version and bitstream size")
    out = []
    rc = sdcore.flash_firmware(good, "sram", log=out.append)
    check(rc == 7 and "MODE=sram SIZE=5000 NAME=coco2.fs" in out,
          "flashing runs the zip's own flash.sh on its unpacked bitstream, "
          "and returns its exit status")
    check(not [n for n in os.listdir(tempfile.gettempdir())
               if n.startswith("coco2-firmware-")
               and os.path.isfile(os.path.join(tempfile.gettempdir(), n, "coco2.fs"))],
          "and tidies the unpacked copy away")
    bad = fw_zip(os.path.join(d, "bad.zip"), sha256="0" * 64)
    check("damaged" in fw_refused(bad), "a bitstream that fails its SHA-256 is refused")
    out = []
    try:
        sdcore.flash_firmware(bad, "flash", log=out.append)
        ran = True
    except ValueError:
        ran = False
    check(not ran and not out, "and is never handed to the programmer")
    check("GW2AR-18C" in fw_refused(fw_zip(os.path.join(d, "w.zip"), device="GW1NR-9C")),
          "a zip for another FPGA is refused")
    check("newer" in fw_refused(fw_zip(os.path.join(d, "n.zip"), format=2)),
          "a newer manifest format is refused")
    with zipfile.ZipFile(os.path.join(d, "plain.zip"), "w") as z:
        z.writestr("coco2.fs", b"x")
    check("no manifest" in fw_refused(os.path.join(d, "plain.zip")),
          "a zip with no manifest is refused")
    with open(os.path.join(d, "x.zip"), "wb") as f:
        f.write(b"not a zip")
    check("not a zip" in fw_refused(os.path.join(d, "x.zip")),
          "a file that is not a zip is refused")
    fw_zip(os.path.join(d, "coco2nano-firmware-20261002.02b.zip"))
    fw_zip(os.path.join(d, "coco2nano-firmware-20260930.08b.zip"))
    names = [os.path.basename(p) for p in sdcore.find_firmware(d)]
    check(names[:3] == ["coco2nano-firmware-20261003.01b.zip",
                        "coco2nano-firmware-20261002.02b.zip",
                        "coco2nano-firmware-20260930.08b.zip"],
          "the newest build is offered first")

# the project's own packager makes a zip this program accepts
project = sdcore.fpga_project()
if project and os.path.isfile(os.path.join(project, "impl", "pnr", "coco2.fs")):
    with tempfile.TemporaryDirectory() as d:
        r = subprocess.run([sys.executable, os.path.join(project, "tools", "make_firmware.py"),
                            "--out", d], capture_output=True, text=True)
        zips = sdcore.find_firmware(d)
        if r.returncode == 0 and zips:
            fw = sdcore.read_firmware(zips[0])
            with open(os.path.join(project, "VERSION")) as f:
                v = f.read().strip()
            check(fw.version == v, f"tools/make_firmware.py makes a zip this "
                                   f"program accepts ({fw.version})")
        else:
            print("  skip the project's bitstream is older than its sources: "
                  + r.stderr.strip())

# the Emulator tab's FujiNet: its choices, the server, FujiDOS in CARTS
import emulator  # noqa: E402
c = {"emulator": {}}
f = emulator.fujinet(c)
check(f == {"on": False, "server": "localhost:65504", "start_pc": True, "pc_dir": ""},
      "FujiNet is off at first, FujiNet-PC on this computer's port 65504")
emulator.set_fujinet(c, on=True, server="localhost:65504")
check(c["emulator"]["fujinet"]["on"] and c["emulator"]["fujinet"]["server"] == "",
      "FujiNet on is kept; the default server is not written out")
check(emulator.split_server("[::1]:99") == ("::1", 99) and
      emulator.split_server("10.0.0.5") == ("10.0.0.5", 65504),
      "HOST:PORT, a bare host and [IPv6]:PORT are understood")
check(emulator.is_local("127.0.0.1:65504") and not emulator.is_local("fujinet.lan:65504"),
      "FujiNet-PC is started only for a server on this computer")
with tempfile.TemporaryDirectory() as d:
    for n in ("FUJIDOS.CCC", "fujidos3.ccc", "OTHER.CCC"):
        open(os.path.join(d, n), "wb").close()
    check(emulator.has_fujidos(d) == {"coco2": "FUJIDOS.CCC", "coco3": "fujidos3.ccc"},
          "FujiDOS in CARTS is found for each machine, in any case")

print("\nthe FujiNet cartridge F5 loads: /FUJI, and the ROM updater")
import fujirom  # noqa: E402
with tempfile.TemporaryDirectory() as d:
    src_f, card_f = os.path.join(d, "FUJI"), os.path.join(d, "card")
    os.makedirs(src_f)
    os.makedirs(card_f)

    def fput(name, data):
        with open(os.path.join(src_f, name), "wb") as f:
            f.write(data)
    fput("fuji2.rom", b"\x21" * 16384)
    fput("Fuji3.ccc", b"\x22" * 32768)
    fput("FUJIDOS.CCC", b"\x23" * 8192)
    fi = sdcore.scan_sources({"fuji": src_f}, blank_tapes=False)
    check([(i.card_name, i.where) for i in fi if i.ok] ==
          [("FUJI2.CCC", "FUJI"), ("FUJI3.CCC", "FUJI")],
          "FUJI2 and FUJI3 go to /FUJI, a .rom as .CCC, the CoCo 3's up to 32 KB")
    bad = next(i for i in fi if not i.ok)
    check(bad.card_name == "FUJIDOS.CCC" and "FUJI2.CCC" in bad.note,
          "any other name is not copied, and the preview says what F5 loads")
    plan = sdcore.make_plan(card_f, fi, write_cfg=False)
    check(plan.catalogue == [] and plan.views == {}, "/FUJI costs the CoCo's menus no entry")
    check(sdcore.execute(card_f, plan, log=lambda t: None) == []
          and sorted(os.listdir(os.path.join(card_f, "FUJI"))) == ["FUJI2.CCC", "FUJI3.CCC"],
          "the transfer writes them")
    again = sdcore.make_plan(card_f, sdcore.scan_sources({"fuji": src_f}, blank_tapes=False),
                             write_cfg=False)
    check({i.status for i in again.items if i.ok} == {"same"}, "and a second one leaves them")
    fput("fuji2.rom", b"\x21" * 16385)
    big = next(i for i in sdcore.scan_sources({"fuji": src_f}, blank_tapes=False)
               if i.card_name == "FUJI2.CCC")
    check(not big.ok and "16 KB" in big.note, "a FUJI2 over the CoCo 2's 16 KB window is refused")
    empty = os.path.join(d, "empty card")
    os.makedirs(empty)
    sdcore.execute(empty, sdcore.make_plan(empty, sdcore.Items(), write_cfg=False),
                   log=lambda t: None)
    check(os.path.isdir(os.path.join(empty, "FUJI")), "every transfer makes /FUJI")

    # the updater.  FujiDOS holds Disk BASIC, so it is not in the project: a
    # made-up ROM stands in for it, and the real one is used if it was built.
    for data, why in ((b"", "empty"), (b"\0" * 16384, "not a FujiNet ROM"),
                      (b"FUJI-DOS 9.9".ljust(16384, b"\0"), "does not know")):
        try:
            fujirom.convert(data)
            check(False, f"refused: {why}")
        except ValueError as e:
            check(why in str(e), f"a file that is {why!r} is refused, not patched")
    known = dict(fujirom.KNOWN)
    a, b = b"FUJI A" * 100, b"FUJI B" * 100
    fujirom.KNOWN[fujirom.sha1(a)] = fujirom.Known("coco2", fujirom.SERIAL, True, "A")
    fujirom.KNOWN[fujirom.sha1(b)] = fujirom.Known("coco2", fujirom.BECKER, True, "B")
    out = os.path.join(d, "out")
    pa, pb = os.path.join(d, "a.rom"), os.path.join(d, "b.rom")
    for q, data in ((pa, a), (pb, b)):
        with open(q, "wb") as f:
            f.write(data)
    quiet = dict(log=lambda t: None)
    dest = fujirom.update(pa, out, **quiet)
    check(dest == os.path.join(out, "FUJI2.CCC") and sdcore.read(dest) == a,
          "an updated ROM is written as FUJI2.CCC")
    fujirom.update(pb, out, replace=False, **quiet)
    check(sdcore.read(dest) == a, "Get FujiDOS leaves a FUJI2.CCC that is there")
    fujirom.update(pb, out, **quiet)
    check(sdcore.read(dest) == b and sdcore.read(dest + "~") == a and sdcore.read(pb) == b,
          "updating keeps the one before as FUJI2.CCC~, and the file chosen as it was")
    fujirom.KNOWN.clear()
    fujirom.KNOWN.update(known)
    check(fujirom.edition_in("", src_f, "/nowhere") is None, "no edition is guessed from unknown files")
    table = fujirom._deltas()
    check(all(k[0] in fujirom.KNOWN and v["to"] in fujirom.KNOWN
              and fujirom.KNOWN[v["to"]].edition == k[1]
              and fujirom.KNOWN[v["to"]].machine == fujirom.KNOWN[k[0]].machine
              for k, v in table.items()), "every change is from a known ROM to a known one, for its edition")
    # the released ROMs, wherever the apps built them: each edition's ROM of each
    apps = os.path.join(sdcore.HERE, "..", "apps")
    n = 0
    for rel in ("fujidos/build/released/fujidos-bitbanger-coco2.rom",
                "fujidos/build/released/fujidos-bitbanger-coco3.rom",
                "hdbdos/build/hdbdw3cc2.rom", "hdbdos/build/hdbdw3cc3.rom"):
        q = os.path.join(apps, rel)
        if not os.path.isfile(q):
            continue
        for ed in fujirom.EDITIONS:
            new, got = fujirom.convert(sdcore.read(q), ed)
            n += 1
            check(got.edition == ed and fujirom.KNOWN[fujirom.sha1(new)] is got
                  and got.name == f"FUJI{rel[-5]}.CCC",
                  f"{os.path.basename(rel)} for {ed}: {got.text}")
            if ed == fujirom.BECKER:
                try:
                    fujirom.convert(new, fujirom.SERIAL)
                    check(False, "a Becker ROM is refused for the FujiNet edition")
                except ValueError as e:
                    check("works only with" in str(e), "and that one is refused for the other edition")
                fdir = os.path.join(d, "ed", str(n))
                os.makedirs(fdir)
                with open(os.path.join(fdir, got.name), "wb") as f:
                    f.write(new)
                check(sdcore.fuji_edition({"profiles": {"coco2": {"sources": {"fuji": fdir}}}}) == ed
                      and sdcore.fuji_edition({"fujirom": {"edition": fujirom.SERIAL}}) == fujirom.SERIAL,
                      "the FUJI folder says which edition, unless one was chosen")
    if not n:
        print("  skip the released ROMs are not here (apps/fujidos and apps/hdbdos build them)")

print("\n" + ("ALL PASSED" if not fails else f"{len(fails)} FAILED"))
sys.exit(1 if fails else 0)
