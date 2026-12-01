#!/usr/bin/env python3
"""End-to-end test on a real FAT32 filesystem, no root needed.

Makes a FAT32 disk image, loop-mounts it through udisks, runs the transfer,
then reads the image back the way the FPGA's directory scan does.

    python3 tests/test_card.py
"""
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import sdcore  # noqa: E402

# the folder holding the FPGA project and your cart/, disks/, roms/ ...
FPGA = os.path.dirname(sdcore.fpga_project() or os.path.dirname(HERE))
failures = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        failures.append(what)


def catalogue(scan, place=""):
    """The FPGA's home menu: root *.CCC, then CARTS, DISKS, TAPES, ROMS, each
    folder's own folders and files in the card's directory order, MAX_ENTRIES
    at most.  A folder is an entry too, written here with a trailing /."""
    lst = scan["listing"]
    out = [n for d, n, c, s, isd in lst if d == "" and not isd and n.endswith(".CCC")]
    for kind in sdcore.ORDER:
        for d, n, c, s, isd in lst:
            if d not in sdcore.FOLDERS[kind][1]:
                continue
            if isd:
                if kind in sdcore.FOLDER_KINDS:
                    out.append(f"{d}/{n}/")
            elif n.rsplit(".", 1)[-1] in sdcore.ACCEPT[kind]:
                out.append(f"{d}/{n}")
    return out[:sdcore.MAX_ENTRIES], out


def in_folder(scan, path):
    """What the menu lists inside one folder of the card, in directory order."""
    kind = next(k for k in sdcore.ORDER
                if path.split("/")[0] in sdcore.FOLDERS[k][1])
    out = []
    for d, n, c, s, isd in scan["listing"]:
        if d != path:
            continue
        if isd:
            out.append(n + "/")
        elif n.rsplit(".", 1)[-1] in sdcore.ACCEPT[kind]:
            out.append(n)
    return out


def bare(entry):
    """CARTS/ARCADE/ -> ARCADE/, and a root cartridge as it is."""
    return entry.split("/", 1)[1] if "/" in entry else entry


def main():
    tmp = tempfile.mkdtemp(prefix="coco2sd-")
    img = os.path.join(tmp, "card.img")
    with open(img, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-n", "COCOTEST", img], check=True,
                   capture_output=True)
    out = subprocess.run(["udisksctl", "loop-setup", "-f", img, "--no-user-interaction"],
                         check=True, capture_output=True, text=True).stdout
    loop = out.strip().split()[-1].rstrip(".")
    try:
        out = subprocess.run(["udisksctl", "mount", "-b", loop, "--no-user-interaction"],
                             check=True, capture_output=True, text=True).stdout
        card = out.strip().split(" at ", 1)[1].rstrip(".")
        print(f"card image {img} on {loop} at {card}")

        sources = sdcore.default_sources()
        settings = sdcore.Settings(artifact=2, pal=True, dvi=True)
        items = sdcore.scan_sources(sources)
        plan = sdcore.make_plan(card, items, write_cfg=True, settings=settings)

        print("\nfirst transfer")
        problems = sdcore.execute(card, plan, log=lambda t: None)
        check(problems == [], f"no problems ({problems})")
        os.sync()
        scan = sdcore.fatscan(img)
        check(scan["fat32"], "image reads as FAT32")
        check(scan["lfn"] == [], "no long file names anywhere: the FPGA sees every name as written")
        menu, full = catalogue(scan)
        want = [it for it in items if it.ok and it.include]
        top = [it for it in want if not it.sub]
        tops = {(it.kind, it.sub.split("/")[0]) for it in want if it.sub}
        check(len(full) == len(top) + len(tops),
              f"menu has {len(full)} entries: {len(top)} files and {len(tops)} folders "
              "(BLANK among them)")
        check([bare(n) for n in full] == [n for _, n in plan.catalogue],
              "the menu is exactly what the tool predicted")
        check(len(full) <= sdcore.MAX_ENTRIES, f"fits the {sdcore.MAX_ENTRIES}-entry catalogue")
        sizes = {f"{d}/{n}" if d else n: s
                 for d, n, c, s, isd in scan["listing"] if not isd}
        for i in range(10):
            check(sizes.get(f"TAPES/BLANK/BLANK{i}.CAS") == 262144, f"BLANK{i}.CAS is 262144 bytes")
        for it in want:
            p = sdcore.file_on_card(card, it.kind, it.card_name, it.sub)
            check(p is not None and sdcore.read(p) == it.content(),
                  f"{it.where}/{it.card_name} matches its source")

        print("\nthe CoCo's printer: /PRINTS, and its printouts saved here")
        pd = [n for n in os.listdir(card) if n.upper() == "PRINTS"]
        check(pd == ["PRINTS"] and os.path.isdir(os.path.join(card, "PRINTS")),
              "a transfer makes /PRINTS, a plain 8.3 name, for the CoCo to print into")
        check(not any(n.upper().startswith("PRINTS") for n in full),
              "and it is not in the menu")
        job = b"10 PRINT 1\r\n20 GOTO 10\r\n"
        sdcore._write(os.path.join(card, "PRINTS", "PRINT01.TXT"), job)
        dest = os.path.join(tmp, "prints")
        got = sdcore.save_prints(card, dest, log=lambda t: None)
        check(got == ["PRINT01"] and sdcore.read(os.path.join(dest, "PRINT01.TXT")) == job
              and sdcore.read(os.path.join(dest, "PRINT01.pdf")).startswith(b"%PDF"),
              "PRINT01 saved as .TXT and .pdf")
        check(sdcore.save_prints(card, dest, log=lambda t: None) == [],
              "saving again saves nothing new")
        sdcore._write(os.path.join(card, "PRINTS", "PRINT01.TXT"), b"ANOTHER\r\n")
        got = sdcore.save_prints(card, dest, log=lambda t: None)
        check(got == ["PRINT01-2"] and sdcore.read(os.path.join(dest, "PRINT01.TXT")) == job,
              "a different job under a number already saved is PRINT01-2; nothing overwritten")
        check(os.path.exists(os.path.join(card, "PRINTS", "PRINT01.TXT")),
              "and the card's copy stays")
        os.remove(os.path.join(card, "PRINTS", "PRINT01.TXT"))

        print("\neach CoCo its own printouts: the CoCo 2's /PRINTS, the CoCo 3's /PRINTS3")
        check(os.path.isdir(os.path.join(card, "PRINTS3")),
              "a transfer makes /PRINTS3 too, for the CoCo 3 to print into")
        j2, j3 = b"FROM THE COCO 2\r\n", b"FROM THE COCO 3\r\n"
        sdcore._write(os.path.join(card, "PRINTS", "PRINT02.TXT"), j2)
        sdcore._write(os.path.join(card, "PRINTS3", "PRINT01.TXT"), j3)
        d2, d3 = os.path.join(tmp, "coco2 prints"), os.path.join(tmp, "coco3 prints")
        with sdcore.platform("coco2"):
            check([n for n, _ in sdcore.card_prints(card)] == ["PRINT02.TXT"],
                  "the CoCo 2 sees only /PRINTS")
            got2 = sdcore.save_prints(card, d2, log=lambda t: None)
        with sdcore.platform("coco3"):
            check([n for n, _ in sdcore.card_prints(card)] == ["PRINT01.TXT"],
                  "the CoCo 3 sees only /PRINTS3")
            got3 = sdcore.save_prints(card, d3, log=lambda t: None)
        check(got2 == ["PRINT02"] and sdcore.read(os.path.join(d2, "PRINT02.TXT")) == j2
              and not os.path.exists(os.path.join(d2, "PRINT01.TXT")),
              "the CoCo 2's saved into its folder, and only it")
        check(got3 == ["PRINT01"] and sdcore.read(os.path.join(d3, "PRINT01.TXT")) == j3
              and not os.path.exists(os.path.join(d3, "PRINT02.TXT")),
              "the CoCo 3's into its own")
        os.remove(os.path.join(card, "PRINTS", "PRINT02.TXT"))
        os.remove(os.path.join(card, "PRINTS3", "PRINT01.TXT"))

        print("\nten blank tapes in a folder of their own, and no blank disks")
        check(in_folder(scan, "TAPES/BLANK") == sdcore.BLANK_TAPES,
              "/TAPES/BLANK holds BLANK0.CAS to BLANK9.CAS, in order")
        check(sdcore.read(os.path.join(card, "TAPES", "BLANK", "BLANK7.CAS"))
              == bytes(262144), "and each is 256 KB of silence, like CSAVE.CAS")
        check(sum(1 for n in full if n == "TAPES/BLANK/") == 1
              and not any(n.startswith("TAPES/BLANK/BLANK") for n in full),
              "the ten cost the menu one entry, not ten")
        check(not os.path.isdir(os.path.join(card, "DISKS", "BLANK")),
              "no /DISKS/BLANK is made any more")
        saved = os.path.join(card, "TAPES", "BLANK", "BLANK2.CAS")
        kept = bytearray(sdcore.read(saved))
        kept[:6] = b"\x55\x55\x3c\x00\x0f\x00"   # as if CSAVE had recorded on it
        sdcore._write(saved, bytes(kept))
        items_b = sdcore.scan_sources(sources)
        plan_b = sdcore.make_plan(card, items_b, write_cfg=False)
        sdcore.execute(card, plan_b, log=lambda t: None)
        check(sdcore.read(saved) == bytes(kept),
              "a blank tape recorded on is never written over again")
        cfgp = os.path.join(card, "COCO2.CFG")
        got = sdcore.parse_cfg(sdcore.read(cfgp))
        check(got is not None and os.path.getsize(cfgp) == 512, "COCO2.CFG is 512 bytes with the magic")
        s, boot = got
        check(s.word() == settings.word(), f"settings word ${s.word():04X}")
        # A fresh card has no ROM set: the CoCo builds its machine from /ROMS.
        check(boot == 0, f"bytes 10-13 are zero: no ROM set, so /ROMS ({boot})")
        check(sdcore.read(cfgp)[:14] == b"CC2CFG01" + bytes([settings.word() & 255,
              settings.word() >> 8]) + bytes(4), "CFG bytes as sd_store.v reads them")

        print("\nrewriting COCO2.CFG keeps the tape the CoCo remembered, zeroes the old ROM set")
        with open(cfgp, "r+b") as f:
            f.seek(10); f.write((678).to_bytes(4, "little"))
            f.seek(14); f.write((12345).to_bytes(4, "little"))
        plan_c = sdcore.make_plan(card, sdcore.scan_sources(sources), write_cfg=True,
                                  settings=sdcore.Settings(pal=True))
        sdcore.execute(card, plan_c, log=lambda t: None)
        cfgb = sdcore.read(cfgp)
        check(cfgb[10:14] == bytes(4),
              "bytes 10-13, once the ROM set, written as zero (firmware 20261130 ignores them)")
        check(cfgb[14:18] == (12345).to_bytes(4, "little"), "tape cluster bytes 14-17 kept")
        check(sdcore.parse_cfg(cfgb)[0].pal, "new settings written")

        print("\nsecond transfer changes nothing")
        items2 = sdcore.scan_sources(sources)
        plan2 = sdcore.make_plan(card, items2, write_cfg=False)
        busy = [f"{it.card_name}:{it.status}" for it in items2
                if it.status not in ("same", "keep", "skip", "oncard")]
        check(busy == [], f"every file already on the card ({busy[:5]})")

        print("\na messy card: tidy keeps every file, renames, sorts, merges")
        rec = os.path.join(card, "TAPES", "BLANK", "BLANK3.CAS")
        data = bytearray(sdcore.read(rec)); data[:6] = b"\x55\x55\x3c\x00\x0f\x00"
        with open(rec, "r+b") as f:
            f.write(data)
        def put(rel, content):
            os.makedirs(os.path.dirname(os.path.join(card, rel)), exist_ok=True)
            with open(os.path.join(card, rel), "wb") as f:
                f.write(content)
        put("DISKS/NEW01.DSK", b"\xff" * 161280)
        put("DISKS/forthscreens1.dsk", b"\x01" * 161280)     # long name, not in source
        put("DISKS/blkjck.dsk", b"\x02" * 161280)            # lower case, fits 8.3
        put("DISKS/ive26.dsk", b"\x03" * 322560)             # too big for the FPGA
        put("cart/megabug.ccc", sdcore.read(os.path.join(sources["cart"], "megabug.ccc")))  # duplicate
        put("cart/mygame.ccc", b"\x04" * 4096)               # only in the alias folder
        put("CARTS/OLDGAME.CCC", b"\x12" * 8192)
        before = {}
        for kind in sdcore.ORDER:
            for f in sdcore.card_files(card, kind):
                before.setdefault(sdcore.read(f.path), f.name)
        items3 = sdcore.scan_sources(sources)
        plan3 = sdcore.make_plan(card, items3, tidy=True, write_cfg=False)
        check(any("renamed from forthscreens1.dsk" in it.note for it in items3), "long name will be renamed")
        check(sdcore.execute(card, plan3, log=lambda t: None) == [], "tidy ran")
        os.sync()
        after = set()
        for kind in sdcore.ORDER:
            for f in sdcore.card_files(card, kind):
                after.add(sdcore.read(f.path))
        lost = [n for c, n in before.items() if c not in after]
        check(lost == [], f"every distinct file is still on the card ({lost})")
        check(sdcore.read(rec) == bytes(data), "BLANK3.CAS recording survived")
        check(not os.path.isdir(os.path.join(card, "cart")), "/cart merged into /CARTS")
        scan = sdcore.fatscan(img)
        check(scan["lfn"] == [], "no long file names left")
        names = {n for d, n, c, s, isd in scan["listing"]}
        check({"BLKJCK.DSK", "FORTHSCR.DSK", "MYGAME.CCC", "OLDGAME.CCC", "NEW01.DSK", "IVE26.DSK"} <= names,
              "renamed and merged files are there under 8.3 names")
        menu, full = catalogue(scan)
        for kind in sdcore.ORDER:
            d = sdcore.FOLDERS[kind][0]
            got = [n.split("/", 1)[1] for n in full if n.startswith(d + "/")]
            dirs = [n for n in got if n.endswith("/")]
            nonblank = [n for n in got if not n.endswith("/") and n not in sdcore.BLANK_TAPES]
            check(dirs == sorted(dirs) and nonblank == sorted(nonblank)
                  and got[:len(dirs)] == dirs, f"{d} menu is A-Z, folders first")
        predicted = [n for _, n in plan3.catalogue]
        actual = [bare(n) for n in full]
        check(predicted == actual, "the tool's predicted menu is exactly what the card holds")

        print("\nprune removes only what is not in the source folders")
        items4 = sdcore.scan_sources(sources)
        plan4 = sdcore.make_plan(card, items4, prune=True, write_cfg=False)
        gone = sorted(it.card_name for it in items4 if it.status == "remove")
        check(gone == ["BLKJCK.DSK", "FORTHSCR.DSK", "IVE26.DSK", "MYGAME.CCC", "OLDGAME.CCC"],
              f"removes exactly the files not in the source ({gone})")
        check(sdcore.execute(card, plan4, log=lambda t: None) == [], "prune ran")
        check(os.path.exists(os.path.join(card, "DISKS", "NEW01.DSK")), "NEW01.DSK kept")
        check(sdcore.read(rec) == bytes(data), "recording kept")
        check(not os.path.exists(os.path.join(card, "CARTS", "OLDGAME.CCC")), "OLDGAME.CCC removed")

        print("\na recording renamed on the CoCo survives a prune")
        put("TAPES/PFDATA.CAS", b"\x55" * sdcore.BLANK_TAPE_SIZE)
        items6 = sdcore.scan_sources(sources)
        plan6 = sdcore.make_plan(card, items6, prune=True, write_cfg=False)
        check(not any(it.status == "remove" and it.card_name == "PFDATA.CAS" for it in items6),
              "a blank-sized tape with any name is not offered for removal")
        check(sdcore.execute(card, plan6, log=lambda t: None) == [], "prune ran")
        check(os.path.exists(os.path.join(card, "TAPES", "PFDATA.CAS")), "PFDATA.CAS kept")

        # A folder made by hand inside CARTS: the menu opens it, so the tool
        # lists what is in it too, and only prune -- "make the card match my
        # folders" -- ever removes any of it.
        print("\na folder made by hand on the card")
        hand = os.path.join(card, "CARTS", "ARCADE")
        os.makedirs(hand, exist_ok=True)
        sdcore._write(os.path.join(hand, "DIGDUG.CCC"), b"x" * 8192)
        items5 = sdcore.scan_sources(sources)
        plan5 = sdcore.make_plan(card, items5, write_cfg=False)
        row = [it for it in items5 if it.gen == "card" and it.card_name == "DIGDUG.CCC"]
        # "oncard" left where it is, or "tidy" kept and rewritten in A-Z
        # order -- every transfer keeps the menus sorted since 2026-10-01
        check(len(row) == 1 and row[0].sub == "ARCADE" and row[0].status in ("oncard", "tidy"),
              "what is in it is listed, so it can be seen and unticked")
        check(("cart", "ARCADE/") in plan5.catalogue,
              "the folder itself is one menu entry")
        check(sdcore.execute(card, plan5, log=lambda t: None) == [], "a plain transfer ran")
        check(os.path.isdir(hand) and os.path.exists(os.path.join(hand, "DIGDUG.CCC")),
              "and leaves the folder and what is in it alone")
        items5b = sdcore.scan_sources(sources)
        plan5b = sdcore.make_plan(card, items5b, prune=True, write_cfg=False)
        check(any(it.status == "remove" and it.full == "ARCADE/DIGDUG.CCC"
                  for it in items5b),
              "prune does offer to remove it, by its folder and name")
        check(sdcore.execute(card, plan5b, log=lambda t: None) == [], "prune ran again")
        check(not os.path.isdir(hand),
              "and the folder goes with the last file in it, so the menu has no empty page")

        print("\nthe source's own subfolders, on the card")
        tree = os.path.join(tmp, "tree")

        def grow(rel, data):
            q = os.path.join(tree, rel)
            os.makedirs(os.path.dirname(q), exist_ok=True)
            with open(q, "wb") as f:
                f.write(data)

        grow("carts/zanygolf.ccc", b"\x31" * 8192)
        grow("carts/Arcade/digdug.ccc", b"\x32" * 8192)
        grow("carts/Arcade/pacman.ccc", b"\x33" * 8192)
        grow("carts/Arcade/Shoot/zaxxon.ccc", b"\x34" * 8192)
        grow("carts/Adventure/pyramid.ccc", b"\x35" * 8192)
        grow("disks/Games/zork.dsk", b"\x36" * 161280)
        grow("disks/Games/adventure.dsk", b"\x37" * 161280)
        grow("tapes/Side A/bounce.cas", b"\x38" * 3000)
        mine = {"cart": os.path.join(tree, "carts"),
                "disk": os.path.join(tree, "disks"),
                "tape": os.path.join(tree, "tapes"), "rom": ""}
        on = {"cart": True, "disk": True, "tape": True, "rom": False}
        items12 = sdcore.scan_sources(mine, blank_tapes=False)
        plan12 = sdcore.make_plan(card, items12, write_cfg=False, enabled=on)
        check(sdcore.execute(card, plan12, log=lambda t: None) == [], "the transfer ran")
        os.sync()
        scan = sdcore.fatscan(img)
        check(scan["lfn"] == [], "no long names: a folder name is 8 characters too")
        for rel, want in [("CARTS/ARCADE/DIGDUG.CCC", b"\x32" * 8192),
                          ("CARTS/ARCADE/SHOOT/ZAXXON.CCC", b"\x34" * 8192),
                          ("CARTS/ADVENTUR/PYRAMID.CCC", b"\x35" * 8192),
                          ("DISKS/GAMES/ZORK.DSK", b"\x36" * 161280),
                          ("TAPES/SIDEA/BOUNCE.CAS", b"\x38" * 3000)]:
            p = os.path.join(card, rel)
            check(os.path.exists(p) and sdcore.read(p) == want,
                  f"/{rel} is on the card, byte for byte")
        check(in_folder(scan, "CARTS/ARCADE") == ["SHOOT/", "DIGDUG.CCC", "PACMAN.CCC"],
              f"a folder's own folder comes first, then its files A-Z "
              f"({in_folder(scan, 'CARTS/ARCADE')})")
        check(sdcore.file_on_card(card, "cart", "DIGDUG.CCC", "") is None,
              "nothing was flattened into /CARTS itself")
        menu, full = catalogue(scan)
        # Without a tidy the ORDER cannot be predicted exactly: FAT puts a new
        # entry in the first free slot, and this card has holes where earlier
        # tests deleted files.  Which entries there are is still exact, and
        # the tidy below checks the order.
        got12 = sorted(bare(n) for n in full)
        want12 = sorted(n for _, n in plan12.catalogue)
        if got12 != want12:
            print("   only on the card:", [n for n in got12 if n not in want12])
            print("   only predicted  :", [n for n in want12 if n not in got12])
        check(got12 == want12, "the menu holds what the tool predicted, folders and all")
        check(plan12.views["CARTS/ARCADE"] == len(in_folder(scan, "CARTS/ARCADE"))
              + len(menu) - len(in_folder(scan, "CARTS")),
              "and it says how many entries opening /CARTS/ARCADE makes")

        # Writing into a folder the card ALREADY HAS is a different path
        # through execute(): `real` maps the card's own spelling of each
        # folder, and getting that wrong wrote /DISKS/GAMES/GAMES/... -- one
        # level too deep for the FPGA's menu to reach, on a card that looked
        # fine.  Found on the user's own card, 2026-09-21.
        #
        # It takes a **two-level** path whose parent is already on the card:
        # `real` holds "GAMES/A" -> "Games/A", a PATH, and appending that to
        # the "Games" already built gives "Games/Games/A".  A one-level
        # folder can never show it, which is why a first draft of this test
        # passed against the bug.
        print("\na second transfer into folders the card already has")
        grow("carts/Arcade/Shoot/robotron.ccc", b"\x3b" * 8192)   # 2 levels, exists
        grow("disks/Games/pitfall.dsk", b"\x39" * 161280)         # 1 level, exists
        grow("carts/Arcade/defender.ccc", b"\x3a" * 8192)
        items12b = sdcore.scan_sources(mine, blank_tapes=False)
        plan12b = sdcore.make_plan(card, items12b, write_cfg=False, enabled=on)
        check(sdcore.execute(card, plan12b, log=lambda t: None) == [],
              "the second transfer ran")
        os.sync()
        for rel in ("CARTS/ARCADE/SHOOT/ROBOTRON.CCC",
                    "DISKS/GAMES/PITFALL.DSK", "CARTS/ARCADE/DEFENDER.CCC"):
            check(os.path.exists(os.path.join(card, rel)),
                  f"/{rel} went in beside what was already there")
        # Nothing anywhere under a card folder may hold a folder of its own
        # name: that is the shape the bug made, whatever the depth.
        nested = []
        for kind in ("cart", "disk", "tape"):
            top = os.path.join(card, sdcore.FOLDERS[kind][0])
            for root, dirs, _ in os.walk(top):
                for dd in dirs:
                    if dd.upper() == os.path.basename(root).upper():
                        nested.append(os.path.relpath(os.path.join(root, dd), card))
        check(nested == [], f"and no folder was nested inside itself ({nested})")
        check(sdcore.read(os.path.join(card, "CARTS/ARCADE/SHOOT/ZAXXON.CCC"))
              == b"\x34" * 8192,
              "the folder's earlier files are untouched")

        print("\nflattened instead, for an FPGA build before 260919.01a")
        flat = sdcore.scan_sources(mine, blank_tapes=False,
                                   folders=False)
        check(all(it.sub == "" for it in flat) and
              {it.card_name for it in flat if it.kind == "cart"} ==
              {"ZANYGOLF.CCC", "DIGDUG.CCC", "PACMAN.CCC", "ZAXXON.CCC",
               "PYRAMID.CCC", "DEFENDER.CCC", "ROBOTRON.CCC"},
              "every file goes straight into its card folder")

        print("\ntidy sorts the folders as well as the files")
        # made in an order no one would want to read them in
        for rel in ("CARTS/ZULU/ONE.CCC", "CARTS/ZULU/ALPHA.CCC", "CARTS/ALPHA/TWO.CCC"):
            put(rel, b"\x39" * 8192)
        items13 = sdcore.scan_sources(mine, blank_tapes=False)
        plan13 = sdcore.make_plan(card, items13, tidy=True, write_cfg=False, enabled=on)
        check(sdcore.execute(card, plan13, log=lambda t: None) == [], "tidy ran")
        os.sync()
        scan = sdcore.fatscan(img)
        check(scan["lfn"] == [], "still no long names")
        blanks = set(sdcore.BLANK_TAPES) | set(sdcore.BLANK_DISKS)
        seen = set()
        for d, n, c, sz, isd in scan["listing"]:
            top = d.split("/")[0]
            kind = next((k for k in sdcore.ORDER if top in sdcore.FOLDERS[k][1]), None)
            if kind is None or kind not in sdcore.FOLDER_KINDS or d in seen:
                continue
            seen.add(d)
            here = in_folder(scan, d)
            dirs = [q for q in here if q.endswith("/")]
            files = [q for q in here if not q.endswith("/")]
            plain = [q for q in files if q not in blanks]
            check(here[:len(dirs)] == dirs, f"/{d}: its folders come first")
            check(dirs == sorted(dirs), f"/{d}: the folders are A-Z ({dirs})")
            check(plain == sorted(plain), f"/{d}: the files are A-Z ({plain[:4]})")
            check(files[len(plain):] == sorted(files[len(plain):]),
                  f"/{d}: the blanks come last")
        check(sdcore.read(os.path.join(card, "CARTS", "ZULU", "ONE.CCC")) == b"\x39" * 8192,
              "a folder the card already had keeps its files through a tidy")
        menu, full = catalogue(scan)
        check([bare(n) for n in full] == [n for _, n in plan13.catalogue],
              "and the tidied menu is exactly what the tool predicted")

        print("\nunticking")
        extra = os.path.join(card, "DISKS", "SPARE.DSK")
        other = os.path.join(card, "DISKS", "OTHER.DSK")
        sdcore._write(extra, b"\x21" * 161280)
        sdcore._write(other, b"\x22" * 161280)
        items7 = sdcore.scan_sources(sources)
        plan7 = sdcore.make_plan(card, items7, write_cfg=False)
        rows = {it.card_name: it for it in items7 if it.gen == "card"}
        check(rows.get("SPARE.DSK") is not None and rows["SPARE.DSK"].status in ("oncard", "tidy"),
              "a card-only file is listed (so it can be unticked) even without tidy")
        check(sdcore.execute(card, plan7, log=lambda t: None) == [] and os.path.exists(extra),
              "left ticked, it stays")
        spare_path = rows["SPARE.DSK"].src
        plan8 = sdcore.make_plan(card, items7, write_cfg=False, drop={spare_path})
        st8 = {it.card_name: it.status for it in items7 if it.gen == "card"}
        check(st8.get("SPARE.DSK") == "remove" and st8.get("OTHER.DSK") in ("oncard", "tidy"),
              "unticked, only that one is marked for removal")
        check(("disk", "SPARE.DSK") not in plan8.catalogue, "and it leaves the menu")
        check(sdcore.execute(card, plan8, log=lambda t: None) == [], "transfer ran")
        check(not os.path.exists(extra) and os.path.exists(other),
              "the unticked file is deleted; the other stays")
        other_path = [it.src for it in items7 if it.card_name == "OTHER.DSK"][0]
        plan9 = sdcore.make_plan(card, items7, prune=True, write_cfg=False, keep={other_path})
        check([it.status for it in items7 if it.card_name == "OTHER.DSK"] in (["oncard"], ["tidy"]),
              "ticking back a file prune would remove keeps it")
        plan10 = sdcore.make_plan(card, items7, tidy=True, write_cfg=False, drop={other_path})
        check([it.status for it in items7 if it.card_name == "OTHER.DSK"] == ["remove"],
              "unticking works with tidy too")
        sdcore.execute(card, plan10, log=lambda t: None)
        check(not os.path.exists(other), "and the tidy transfer deletes it")
        # a source file already on the card: untick drops its card copy
        items11 = sdcore.scan_sources(sources)
        sdcore.make_plan(card, items11, write_cfg=False)
        src_it = next(it for it in items11 if it.kind == "cart" and it.status == "same")
        cpath = src_it._card.path
        src_it.include = False
        plan11 = sdcore.make_plan(card, items11, write_cfg=False, drop={cpath})
        check(src_it.status == "off" and any(it.src == cpath and it.status == "remove"
                                             for it in items11),
              f"unticking {src_it.card_name}, already on the card, removes the card copy")
        sdcore.execute(card, plan11, log=lambda t: None)
        check(not os.path.exists(cpath), "and it is gone after the transfer")

        print("\nevery transfer leaves the menus A-Z, without Tidy")
        sdcore._write(os.path.join(card, "DISKS", "ZZLAST.DSK"), b"\x31" * 161280)
        sdcore._write(os.path.join(card, "DISKS", "AAFIRST.DSK"), b"\x32" * 161280)
        check(not sdcore.card_sorted(card, "disk"), "two disks added by hand, out of order")
        items12s = sdcore.scan_sources(sources)
        plan12s = sdcore.make_plan(card, items12s, write_cfg=False)
        check("disk" in plan12s.tidy_kinds and
              any("A-Z order" in w and "/DISKS" in w for w in plan12s.warnings),
              "a plain transfer re-sorts /DISKS, and the preview says so")
        check(sdcore.execute(card, plan12s, log=lambda t: None) == [], "transfer ran")
        os.sync()
        bad = [k for k in sdcore.ORDER if not sdcore.card_sorted(card, k)]
        check(bad == [], f"every category's menus are A-Z, folders first ({bad})")
        check(os.path.exists(os.path.join(card, "DISKS", "ZZLAST.DSK")) and
              os.path.exists(os.path.join(card, "DISKS", "AAFIRST.DSK")),
              "and the hand-added disks are still there")
        scan = sdcore.fatscan(img)
        menu, full = catalogue(scan)
        check([bare(n) for n in full] == [n for _, n in plan12s.catalogue],
              "the menu is exactly what the tool predicted")
        stamp = {f.path: os.stat(f.path).st_mtime_ns
                 for k in sdcore.ORDER for f in sdcore.card_files(card, k)}
        items12t = sdcore.scan_sources(sources)
        plan12t = sdcore.make_plan(card, items12t, write_cfg=False)
        check(plan12t.tidy_kinds == set(), f"with nothing to change, nothing is re-sorted ({plan12t.tidy_kinds})")
        sdcore.execute(card, plan12t, log=lambda t: None)
        after = {f.path: os.stat(f.path).st_mtime_ns
                 for k in sdcore.ORDER for f in sdcore.card_files(card, k)}
        check(after == stamp, "and no file on the card is rewritten")

        print("\nsync, on FAT32: what the CoCo saved comes back")
        sdcore.CONFIG_PATH = os.path.join(tmp, "config", "config.json")
        sdcore.PROFILE_HOME = os.path.join(tmp, "profiles")
        # a profile of its own in the scratch folder: a sync writes into its
        # folders, so it must never be pointed at your real ones here
        mine = os.path.join(tmp, "profile")
        os.makedirs(os.path.join(mine, "disks", "Games"))
        os.makedirs(os.path.join(mine, "tapes"))
        sdcore._write(os.path.join(mine, "disks", "Games", "chess.dsk"), b"\x61" * 161280)
        prof = sdcore.default_profile("coco2")
        prof["sources"] = {"cart": "", "disk": os.path.join(mine, "disks"),
                           "tape": os.path.join(mine, "tapes"), "rom": "", "custom": ""}
        its = sdcore.scan_sources(prof["sources"])
        p13 = sdcore.make_plan(card, its, write_cfg=False,
                               enabled={k: bool(v) for k, v in prof["sources"].items()})
        check(sdcore.execute(card, p13, log=lambda t: None) == [], "the profile goes on")
        sdcore.record_card(card, "coco2")
        chess = sdcore.file_on_card(card, "disk", "CHESS.DSK", "GAMES")
        with open(chess, "r+b") as f:          # the CoCo saves into it in place
            f.seek(512)
            f.write(b"MOVE 12")
        blank = sdcore.file_on_card(card, "tape", "BLANK1.CAS", "BLANK")
        rec = os.path.join(os.path.dirname(blank), "TAPE07.CAS")
        os.rename(blank, rec)                  # as the CoCo renames it after CSAVE
        with open(rec, "r+b") as f:
            f.write(b"\x55" * 128 + b"\x3c\x00RECORDED")
        os.sync()
        res = sdcore.sync_card(card, "coco2", prof, log=lambda t: None)
        check(res.problems == [], f"no problems ({res.problems})")
        check(b"MOVE 12" in sdcore.read(os.path.join(mine, "disks", "Games", "chess.dsk")),
              "the saved game comes back into the profile's disk")
        check(b"RECORDED" in sdcore.read(os.path.join(mine, "tapes", "SAVES", "TAPE07.CAS")),
              "the recorded tape comes back into SAVES")
        os.sync()
        scan = sdcore.fatscan(img)
        names = {f"{d}/{n}" for d, n, c, sz, isd in scan["listing"] if not isd}
        check("TAPES/SAVES/TAPE07.CAS" in names and "TAPES/BLANK/TAPE07.CAS" not in names,
              "on the FAT, the tape moved from /TAPES/BLANK to /TAPES/SAVES")
        its = sdcore.scan_sources(prof["sources"])
        p14 = sdcore.make_plan(card, its, write_cfg=False,
                               enabled={k: bool(v) for k, v in prof["sources"].items()})
        check(sdcore.execute(card, p14, log=lambda t: None) == [], "the transfer after it")
        os.sync()
        scan = sdcore.fatscan(img)
        names = {f"{d}/{n}" for d, n, c, sz, isd in scan["listing"] if not isd}
        check("TAPES/BLANK/BLANK1.CAS" in names, "puts the blank back in /TAPES/BLANK")
        check(scan["lfn"] == [], "and the card still has no long names")
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        time.sleep(0.5)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        shutil.rmtree(tmp, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not failures else f"{len(failures)} FAILED"))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
