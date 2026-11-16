#!/usr/bin/env python3
"""The auto-start program: what goes in /AUTO, and the sync that brings a
disk the CoCo saved on back to the file it came from.  On folders standing in
for cards (tests/test_rtl.py has the FPGA read a real one).

    python3 tests/test_autostart.py
"""
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import rsdos   # noqa: E402
import sdcore  # noqa: E402

sys.path.insert(0, os.path.join(sdcore.fpga_project() or "", "tools"))
import dsk     # noqa: E402

fails = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        fails.append(what)


def put(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return path


def disk(*files):
    d = dsk.blank()
    for name, ext, data, ftype in files:
        dsk.put(d, name, ext, data, ftype, False)
    return bytes(d)


def add_file(path, name, ext, data, ftype=1):
    d = bytearray(sdcore.read(path))
    dsk.put(d, name, ext, data, ftype, False)
    put(path, bytes(d))


def cas(ftype, name=b"PROG    "):
    """A tape: a leader, then the name block (and nothing after it)."""
    blk = name + bytes([ftype, 0, 0, 0, 0, 0x0E, 0x00])
    body = bytes([0x00, len(blk)]) + blk
    return b"\x55" * 128 + b"\x55\x3C" + body + bytes([sum(body) & 0xFF]) + b"\x55"


def files_on(path):
    return {k: f.data for k, f in rsdos.read(sdcore.read(path)).items()}


def transfer(card, prof, spec, key="coco2"):
    with sdcore.platform(key):
        items = sdcore.scan_sources(prof["sources"], blank_tapes=False)
        plan = sdcore.make_plan(card, items, write_cfg=False, auto=spec)
        problems = sdcore.execute(card, plan, log=lambda t: None)
        sdcore.record_card(card, key)
    return plan, problems


def auto_dir(card):
    d = os.path.join(card, "AUTO")
    return sorted(os.listdir(d)) if os.path.isdir(d) else None


tmp = tempfile.mkdtemp(prefix="coco2sd-auto-")
sdcore.CONFIG_PATH = os.path.join(tmp, "config", "config.json")
sdcore.PROFILE_HOME = os.path.join(tmp, "profiles")
try:
    src = os.path.join(tmp, "src")
    game = put(os.path.join(src, "disks", "Games", "apex1.dsk"),
               disk(("APEX", "BAS", b"\x26\x00" + b"\x01" * 40, 0),
                    ("APEXGAME", "BIN", b"\x00" * 600, 2),
                    ("APEXDATA", "DAT", b"\x02" * 300, 1),
                    ("MY_PROG", "BAS", b"\x03" * 20, 0)))
    mltape = put(os.path.join(src, "tapes", "Space Raid.cas"), cas(2))
    bastape = put(os.path.join(src, "tapes", "adventure.cas"), cas(0))
    wav = put(os.path.join(src, "tapes", "song.wav"), b"RIFF" + bytes(40))
    cart = put(os.path.join(src, "carts", "Dungeons of Daggorath.rom"), b"\x44" * 8192)
    big = put(os.path.join(src, "carts", "huge.ccc"), b"\x45" * 20000)
    prof = {"sources": {"disk": os.path.join(src, "disks"),
                        "tape": os.path.join(src, "tapes"),
                        "cart": os.path.join(src, "carts")},
            "enabled": {"disk": True, "tape": True, "cart": True},
            "folders": True, "merge_disks": True}

    print("what a file can be started with")
    c = sdcore.auto_choices(game)
    check([(x["how"], x["program"]) for x in c] == [("run", "APEX"), ("exec", "APEXGAME")],
          f"a disk offers RUN\"APEX\" first, then LOADM\"APEXGAME\" ({c})")
    check(c[0]["label"] == 'RUN"APEX"' and c[1]["label"] == 'LOADM"APEXGAME":EXEC',
          "... shown as what the CoCo types")
    check(not any(x["program"] == "MY_PROG" for x in c),
          "a program whose name cannot be typed (MY_PROG) is not offered")
    check([x["how"] for x in sdcore.auto_choices(mltape)] == ["exec"],
          "a machine-code tape: CLOADM:EXEC")
    check([x["how"] for x in sdcore.auto_choices(bastape)] == ["run"],
          "a BASIC tape: CLOAD, then RUN")
    check([x["how"] for x in sdcore.auto_choices(wav)] == ["run", "exec"],
          "a WAV, which cannot be read here: either")
    check([x["how"] for x in sdcore.auto_choices(cart)] == ["cart"],
          "a cartridge starts by itself")

    print("\nits name in /AUTO says how")
    T = sdcore.auto_target
    check(T({"src": game, "program": "APEX"})[:3] == ("APEX.DSK", "disk", 'RUN"APEX"'),
          "APEX.BAS on a disk -> /AUTO/APEX.DSK")
    check(T({"src": game, "program": "APEXGAME"})[:3]
          == ("APEXGAME.DSM", "disk", 'LOADM"APEXGAME":EXEC'),
          "APEXGAME.BIN -> /AUTO/APEXGAME.DSM")
    check(T({"src": game})[0] == "APEX.DSK", "no program named: the disk's first BASIC one")
    check(T({"src": mltape})[:2] == ("SPACERAI.CAM", "tape"), "a machine-code tape -> .CAM")
    check(T({"src": bastape})[0] == "ADVENTUR.CAS", "a BASIC tape -> .CAS")
    check(T({"src": wav, "how": "exec"})[0] == "SONG.CAM", "a WAV said to be machine code -> .CAM")
    check(T({"src": cart})[:2] == ("DUNGEONS.CCC", "cart"), "a cartridge -> .CCC")
    for spec, what in (({"src": big}, "a cartridge over 16 KB"),
                       ({"src": game, "program": "GONE"}, "a program not on the disk"),
                       ({"src": game, "program": "MY_PROG"}, "a name it cannot type"),
                       ({"src": os.path.join(src, "nothere.dsk")}, "a file that is not there")):
        try:
            T(spec)
            check(False, f"{what} is refused")
        except ValueError as e:
            check(True, f"{what} is refused ({e})")

    print("\nthe transfer")
    card = os.path.join(tmp, "card")
    os.makedirs(card)
    spec = {"on": True, "src": game, "how": "run", "program": "APEX"}
    plan, problems = transfer(card, prof, spec)
    check(problems == [] and plan.auto.status == "new", f"it goes on ({plan.auto.status})")
    check(auto_dir(card) == ["APEX.DSK"] and
          sdcore.read(os.path.join(card, "AUTO", "APEX.DSK")) == sdcore.read(game),
          "/AUTO holds APEX.DSK, the disk as it is here")
    check(os.path.isfile(os.path.join(card, "DISKS", "GAMES", "APEX1.DSK")),
          "the menu's own copy is in /DISKS/GAMES as before")
    check(not any(n.upper().startswith("AUTO") for _, n in plan.catalogue),
          "/AUTO takes no menu entry")
    plan, _ = transfer(card, prof, spec)
    check(plan.auto.status == "same", "again: it is there already")
    plan, _ = transfer(card, prof, dict(spec, program="APEXGAME"))
    check(auto_dir(card) == ["APEXGAME.DSM"], "another program: only it is in /AUTO")
    plan, _ = transfer(card, prof, {"on": True, "src": mltape})
    check(auto_dir(card) == ["SPACERAI.CAM"], "a tape in place of the disk")
    plan, _ = transfer(card, prof, dict(spec, on=False))
    check(auto_dir(card) is None, "turned off: /AUTO goes")
    plan, _ = transfer(card, prof, {"on": True, "src": big})
    check(plan.auto.status == "bad" and any("Auto start" in w for w in plan.warnings),
          "a cartridge that cannot go on is a warning, and nothing is written")
    with sdcore.platform("coco3"):
        check(sdcore.auto_plan(card, spec).card_name == "",
              "the CoCo 3 has no auto start")

    print("\nthe sync brings the disk back to where it came from")
    transfer(card, prof, spec)
    add_file(os.path.join(card, "AUTO", "APEX.DSK"), "HISCORE", "DAT", b"ROG 999")
    res = sdcore.sync_card(card, "coco2", dict(prof, autostart=spec), log=lambda t: None)
    check(("AUTO/APEX.DSK", game) in res.copied,
          f"the disk the CoCo saved on comes back to {os.path.relpath(game, src)} "
          f"({res.copied}, {res.problems})")
    check("HISCORE.DAT" in files_on(game) and os.path.isfile(game + "~"),
          "... with the high score in it, the old one kept as apex1.dsk~")
    plan, _ = transfer(card, prof, spec)
    check(sdcore.read(os.path.join(card, "DISKS", "GAMES", "APEX1.DSK")) == sdcore.read(game),
          "the next transfer gives the menu's copy the high score too")

    print("\na disk changed on both sides is merged")
    os.remove(game + "~")
    rs = rsdos.Image(sdcore.read(game))
    rs.delete("APEX.BAS")
    put(game, bytes(rs.img))
    add_file(game, "APEX", "BAS", b"\x26\x00" + b"\x09" * 50, 0)       # a newer game here
    add_file(os.path.join(card, "AUTO", "APEX.DSK"), "LAPS", "DAT", b"62.1")  # a save there
    res = sdcore.sync_card(card, "coco2", dict(prof, autostart=spec), log=lambda t: None)
    got = files_on(game)
    check(bool(res.merged) and got.get("APEX.BAS", b"")[2:3] == b"\x09" and "LAPS.DAT" in got,
          f"the newer program here, and the file the CoCo saved there ({res.merged and res.merged[0][2]})")

    print("\nwith the file here gone, a changed disk is not lost")
    transfer(card, prof, spec)
    add_file(os.path.join(card, "AUTO", "APEX.DSK"), "MORE", "DAT", b"x")
    gone = dict(spec, src=os.path.join(src, "moved-away.dsk"))
    res = sdcore.sync_card(card, "coco2", dict(prof, autostart=gone), log=lambda t: None)
    back = os.path.join(src, "disks", "APEX.DSK")
    check(("AUTO/APEX.DSK", back) in res.copied and "MORE.DAT" in files_on(back),
          f"it comes into the disks folder as APEX.DSK ({res.copied})")

    print("\nswitching the card to another machine takes it off")
    res = sdcore.sync_card(card, "coco2", dict(prof, autostart=spec), log=lambda t: None)
    check(any(r.upper().startswith("AUTO/") for r, _ in sdcore.platform_files(card, "coco2")),
          "/AUTO is the CoCo 2's")
    sdcore.switch_clear(card, "coco2", res, log=lambda t: None)
    check(auto_dir(card) is None, "and goes with its other files")

    print("\nNano09")
    files = os.path.join(src, "nano")
    star = put(os.path.join(files, "Games", "star.bas"), b'10 PRINT "STAR"\n')
    put(os.path.join(files, "hello.bin"), b"\x00\x00\x01\x30\x00\x39\xff\x00\x00\x30\x00")
    nprof = {"sources": {"file": files}, "enabled": {"file": True}}
    nspec = {"on": True, "src": star, "how": "run", "program": ""}

    def ntransfer(card, spec, **kw):
        with sdcore.platform("nano09"):
            items = sdcore.scan_files(files)
            plan = sdcore.make_plan(card, items, auto=spec, **kw)
            problems = sdcore.execute(card, plan, log=lambda t: None)
            sdcore.record_card(card, "nano09")
        return plan, problems

    with sdcore.platform("nano09"):
        check([c["how"] for c in sdcore.auto_choices(star)] == ["run"],
              "a .BAS can be started")
        check(sdcore.auto_target(nspec)[:2] == ("AUTO.BAS", "file"),
              "it goes on as /AUTO/AUTO.BAS")
        check(sdcore.auto_choices(os.path.join(src, "disks", "Games", "apex1.dsk")) == [],
              "a CoCo disk cannot")
    ncard = os.path.join(tmp, "ncard")
    os.makedirs(ncard)
    plan, problems = ntransfer(ncard, nspec)
    check(problems == [] and auto_dir(ncard) == ["AUTO.BAS"]
          and os.path.isfile(os.path.join(ncard, "GAMES", "STAR.BAS")),
          f"/AUTO/AUTO.BAS beside the card's own GAMES/STAR.BAS ({problems})")
    plan, _ = ntransfer(ncard, nspec, prune=True)
    check(plan.auto.status == "same" and auto_dir(ncard) == ["AUTO.BAS"]
          and not any(it.status == "remove" for it in plan.items),
          "again, with remove-what-is-not-in-my-folder: /AUTO is not one of the files")
    put(os.path.join(ncard, "AUTO", "AUTO.BAS"), b'10 PRINT "STAR"\n20 PRINT "MORE"\n')
    res = sdcore.sync_card(ncard, "nano09", dict(nprof, autostart=nspec), log=lambda t: None)
    check(("AUTO/AUTO.BAS", star) in res.copied and b"MORE" in sdcore.read(star),
          f"a BASIC program saved over on the card comes back to Games/star.bas ({res.copied})")
    check(not any("AUTO" in d for _, d in res.copied if d != star),
          "and nowhere else")
    plan, _ = ntransfer(ncard, dict(nspec, on=False))
    check(auto_dir(ncard) is None, "turned off: /AUTO goes")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print("\n" + ("ALL PASSED" if not fails else f"{len(fails)} FAILED"))
sys.exit(1 if fails else 0)
