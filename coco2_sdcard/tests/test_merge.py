#!/usr/bin/env python3
"""Disks changed on both sides, merged file by file (rsdos.py), and the sync
that does it, on folders standing in for cards.

    python3 tests/test_merge.py
"""
import os
import shutil
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import rsdos   # noqa: E402
import sdcore  # noqa: E402

fails = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        fails.append(what)


def blank():
    return bytearray(b"\xff" * 161280)


def disk(files):
    """A Disk BASIC disk holding files: [(NAME, EXT, type, bytes)]."""
    im = rsdos.Image(blank())
    for name, ext, t, data in files:
        e = name.ljust(8).encode() + ext.ljust(3).encode() + bytes([t, 0, 0, 0, 0]) + bytes(16)
        im.put(e, data)
    return bytes(im.img)


def contents(img):
    return {k: f.data for k, f in rsdos.read(img).items()}


def put(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return path


GAME1 = b"\x00game one" * 700          # a 6 KB machine-code program
GAME2 = b"\x00game two!" * 900         # its next build, bigger
SCORES0 = b"PGHF" + bytes(252)
SCORES1 = b"PGHF" + b"\x99" * 252     # the machine saved a new high score
NOTES = b"10 PRINT\"MINE\"\r"

tmp = tempfile.mkdtemp(prefix="coco2sd-merge-")
sdcore.CONFIG_PATH = os.path.join(tmp, "config", "config.json")
sdcore.PROFILE_HOME = os.path.join(tmp, "profiles")
try:
    # --- reading ----------------------------------------------------------------
    print("reading a Disk BASIC disk")
    d = disk([("PGGAME", "BIN", 2, GAME1), ("PGSCORES", "DAT", 1, SCORES0)])
    got = contents(d)
    check(got == {"PGGAME.BIN": GAME1, "PGSCORES.DAT": SCORES0},
          "every file reads back as written, to the byte")
    bad = bytearray(d)
    bad[rsdos.FAT + 60] = 0x05                 # a granule taken by no file
    try:
        rsdos.read(bad)
        check(False, "a disk with a granule no file owns is refused")
    except rsdos.NotRSDOS:
        check(True, "a disk with a granule no file owns is refused (it may hide data)")
    check(rsdos.listing(b"\0" * 161280) is None and rsdos.listing(b"x" * 1000) is None,
          "so are a disk of zeros and a file of the wrong size")

    # --- merging, with what both sides last had ------------------------------------
    print("\nmerging, with the base known")
    base_img = disk([("PGGAME", "BIN", 2, GAME1), ("PGSCORES", "DAT", 1, SCORES0),
                     ("OLD", "BAS", 0, b"10 END\r")])
    base = rsdos.listing(base_img)
    card = rsdos.Image(base_img)                # the machine: a new score, a new
    old = card.delete("PGSCORES.DAT")           # program saved, OLD killed
    card.put(old.entry, SCORES1, reuse=old.chain)
    card.put(b"MINE    BAS" + bytes([0, 0xFF, 0, 0, 0]) + bytes(16), NOTES)
    card.delete("OLD.BAS")
    pc = rsdos.Image(base_img)                  # here: the game rebuilt
    g = pc.delete("PGGAME.BIN")
    pc.put(g.entry, GAME2, reuse=g.chain)
    m = rsdos.merge(base, bytes(card.img), bytes(pc.img))
    got = contents(m.image)
    check(got.get("PGGAME.BIN") == GAME2, "the newer program, from here")
    check(got.get("PGSCORES.DAT") == SCORES1, "the score the machine saved, from the card")
    check(got.get("MINE.BAS") == NOTES and rsdos.read(m.image)["MINE.BAS"].ascii,
          "the program saved on the machine, added (still ASCII)")
    check("OLD.BAS" not in got, "the file killed on the machine, deleted")
    check(not m.conflicts and not m.card_lost, "no conflict, nothing of the card's lost")
    before = rsdos.read(bytes(pc.img))["PGSCORES.DAT"].chain
    check(rsdos.read(m.image)["PGSCORES.DAT"].chain == before,
          "the scores are in the granules they were in here (a game that reads "
          "their sectors where they were still finds them)")

    print("\nchanged on both sides")
    card2 = rsdos.Image(base_img)
    s = card2.delete("PGSCORES.DAT")
    card2.put(s.entry, SCORES1)
    gg = card2.delete("PGGAME.BIN")
    card2.put(gg.entry, GAME1[::-1])            # the machine changed the program too
    pc2 = rsdos.Image(base_img)
    s = pc2.delete("PGSCORES.DAT")
    pc2.put(s.entry, b"PGHF" + b"\x11" * 252)  # and the scores were reset here
    g = pc2.delete("PGGAME.BIN")
    pc2.put(g.entry, GAME2)
    m = rsdos.merge(base, bytes(card2.img), bytes(pc2.img))
    got = contents(m.image)
    check(got["PGSCORES.DAT"] == SCORES1, "a data file: the machine's")
    check(got["PGGAME.BIN"] == GAME2, "a program: the newer one here")
    check(sorted(m.conflicts) == ["PGGAME.BIN", "PGSCORES.DAT"] and m.card_lost,
          "both listed as conflicts, and the card's program said to be lost")

    print("\nwith no base known")
    m = rsdos.merge(None, bytes(card.img), bytes(pc.img))
    got = contents(m.image)
    check(got["PGGAME.BIN"] == GAME2 and got["PGSCORES.DAT"] == SCORES1
          and got["MINE.BAS"] == NOTES, "programs from here, data and new files from the card")
    check("OLD.BAS" in got, "and nothing deleted on a guess")

    full = disk([("BIG", "DAT", 1, bytes(rsdos.GRANS * 9 * 256 - 9 * 256))])
    fuller = rsdos.Image(full)
    b = fuller.delete("BIG.DAT")
    fuller.put(b.entry, bytes(rsdos.GRANS * 9 * 256))
    try:
        rsdos.merge(None, bytes(fuller.img), disk([("X", "BIN", 2, bytes(5000)),
                                                     ("BIG", "DAT", 1, bytes(100))]))
        check(False, "a merge that does not fit on a disk is refused")
    except IOError:
        check(True, "a merge that does not fit on a disk is refused")

    # --- the sync ----------------------------------------------------------------------
    print("\nthe sync merges a disk changed on both sides")
    pcdir = os.path.join(tmp, "pc")
    card_dir = os.path.join(tmp, "card")
    os.makedirs(card_dir)
    src = put(os.path.join(pcdir, "disks", "pguard.dsk"), base_img)
    plain = put(os.path.join(pcdir, "disks", "plain.dsk"), b"\x42" * 161280)
    prof = sdcore.default_profile("coco2")
    prof["sources"] = {"disk": os.path.join(pcdir, "disks")}
    prof["enabled"] = {"disk": True}
    with sdcore.platform("coco2"):
        items = sdcore.scan_sources(prof["sources"])
        plan = sdcore.make_plan(card_dir, items, write_cfg=False)
        sdcore.execute(card_dir, plan, log=lambda t: None)
        sdcore.record_card(card_dir, "coco2")
    on_card = os.path.join(card_dir, "DISKS", "PGUARD.DSK")
    check(os.path.isfile(on_card) and "DISKS/PGUARD.DSK" in sdcore.load_disk_bases(card_dir, "coco2"),
          "the transfer records what is in each Disk BASIC disk")
    check("DISKS/PLAIN.DSK" not in sdcore.load_disk_bases(card_dir, "coco2"),
          "but not for a disk that is not one")
    put(on_card, bytes(card.img))            # the machine saves its score ...
    put(src, bytes(pc.img))                  # ... and the game is rebuilt here
    put(os.path.join(card_dir, "DISKS", "PLAIN.DSK"), b"\x43" * 161280)
    put(plain, b"\x44" * 161280)
    res = sdcore.sync_card(card_dir, "coco2", prof, log=lambda t: None)
    got = contents(open(src, "rb").read())
    check(not res.problems and [r for r, _, _ in res.merged] == ["DISKS/PGUARD.DSK"],
          "one disk merged (%s)" % res.problems)
    check(got.get("PGGAME.BIN") == GAME2 and got.get("PGSCORES.DAT") == SCORES1
          and "OLD.BAS" not in got and got.get("MINE.BAS") == NOTES,
          "the disk here now has the new game, the machine's score and program")
    check(open(src + "~", "rb").read() == bytes(pc.img), "the disk here before it kept as NAME~")
    check(not os.path.exists(src + ".card~"), "nothing of the card's lost, so no NAME.card~")
    check(open(plain, "rb").read() == b"\x43" * 161280 and "DISKS/PLAIN.DSK" in res.conflicts,
          "a disk that is not Disk BASIC's: the card's kept, as before (a conflict)")
    with sdcore.platform("coco2"):
        items = sdcore.scan_sources(prof["sources"])
        plan = sdcore.make_plan(card_dir, items, write_cfg=False)
        st = {it.card_name: it.status for it in plan.items}
        check(st.get("PGUARD.DSK") == "replace", "the transfer then puts the merged disk on")
        sdcore.execute(card_dir, plan, log=lambda t: None)
        sdcore.record_card(card_dir, "coco2")
    check(open(on_card, "rb").read() == open(src, "rb").read(), "and it is on the card")
    res = sdcore.sync_card(card_dir, "coco2", prof, log=lambda t: None)
    check(not res.merged and not res.copied, "a sync after it has nothing to do")

    print("\nwithout merging")
    put(on_card, bytes(card2.img))
    put(src, bytes(pc2.img))
    prof["merge_disks"] = False
    res = sdcore.sync_card(card_dir, "coco2", prof, log=lambda t: None)
    check(not res.merged and open(src, "rb").read() == bytes(card2.img),
          "merge_disks off: the card's whole disk comes back, as before")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print("\n" + ("ALL PASSED" if not fails else f"{len(fails)} FAILED"))
sys.exit(1 if fails else 0)
