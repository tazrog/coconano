#!/usr/bin/env python3
"""Profiles, sync and switching a card between machines, on folders standing
in for cards (tests/test_card.py does it on a real FAT32 image too).

    python3 tests/test_profiles.py
"""
import hashlib
import json
import os
import shutil
import sys
import tempfile
import time
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import sdcore  # noqa: E402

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


def age(path, secs=3600):
    t = time.time() - secs
    os.utime(path, (t, t))


def basic16():
    """A stand-in 16 KB BASIC: Extended then Color BASIC, RESET at $A027."""
    ext = b"EX" + bytes(8190)
    bas = bytes(8190) + b"\xa0\x27"
    return ext, bas


def transfer(card, key, prof, **kw):
    """What a transfer does after its sync: plan, write, record."""
    with sdcore.platform(key):
        if sdcore.PLATFORMS[key].layout == "files":
            items = sdcore.scan_files(prof["sources"]["file"])
            plan = sdcore.make_plan(card, items, **kw)
        else:
            items = sdcore.scan_sources(prof["sources"])
            plan = sdcore.make_plan(card, items, write_cfg=False, **kw)
        plan.cfg_fallback = sdcore.profile_cfg(prof, key)
        problems = sdcore.execute(card, plan, log=lambda t: None)
        sdcore.record_card(card, key)
    return plan, problems


tmp = tempfile.mkdtemp(prefix="coco2sd-prof-")
sdcore.CONFIG_PATH = os.path.join(tmp, "config", "config.json")
sdcore.PROFILE_HOME = os.path.join(tmp, "profiles")
quiet = dict(log=lambda t: None)
try:
    # --- the machines' own rules ----------------------------------------------
    print("each machine's rules")
    src = os.path.join(tmp, "rules")
    put(os.path.join(src, "carts", "rampage.ccc"), b"\x11" * 32768)
    put(os.path.join(src, "roms", "coco3.rom"), bytes(32766) + b"\x8c\x1b")
    for key, ok in (("coco2", False), ("coco3", True)):
        with sdcore.platform(key):
            its = sdcore.scan_sources({"cart": os.path.join(src, "carts"),
                                       "rom": os.path.join(src, "roms")})
            cart = next(i for i in its if i.kind == "cart")
            check(cart.ok == ok, f"a 32 KB cartridge {'fits' if ok else 'does not fit'} "
                                 f"the {sdcore.PLATFORM.name}")
    with sdcore.platform("coco3"):
        its = sdcore.scan_sources({"rom": os.path.join(src, "roms")})
        r = [i for i in its if i.kind == "rom"]
        check(len(r) == 1 and r[0].card_name == "COCO3.ROM" and r[0].ok,
              "the CoCo 3 ROM goes to /ROM3 as COCO3.ROM")
        check(sdcore.cfg_bytes(sdcore.Settings.default())[:10] == b"CC3CFG01\x09\x00",
              "COCO3.CFG starts CC3CFG01 and the CoCo 3's own defaults ($0009)")
    check(sdcore.PLATFORM.key == "coco2", "and the CoCo 2's rules are back after")

    # --- an old config becomes the CoCo 2 profile -----------------------------
    print("\nan old config becomes the CoCo 2's profile")
    os.makedirs(os.path.dirname(sdcore.CONFIG_PATH))
    with open(sdcore.CONFIG_PATH, "w") as f:
        json.dump({"sources": {"disk": "/x/DISKS"}, "prune": True, "tidy": True,
                   "backup_dir": "/old", "settings": {"vdg_t1": True, "tape_monitor": 1},
                   "firmware_dir": "/fw", "last_folder": "/card"}, f)
    cfg = sdcore.load_config()
    c2 = cfg["profiles"]["coco2"]
    check(cfg["profile"] == "coco2" and c2["sources"]["disk"] == "/x/DISKS"
          and c2["prune"] and c2["tidy"] and c2["firmware_dir"] == "/fw",
          "its folders and options are the CoCo 2 profile's")
    check(c2["settings"].get("vdg_t1") is True and "tape_monitor" not in c2["settings"]
          and "backup_dir" not in c2, "retired keys are dropped")
    check(cfg["last_folder"] == "/card" and set(cfg["profiles"]) == set(sdcore.PROFILE_ORDER),
          "and every machine has a profile")
    os.remove(sdcore.CONFIG_PATH)

    # --- the default folders and the settings kept with them -----------------
    print("\nthe default folders, and a backup of them pasted back")
    made = sdcore.make_library()
    check(os.path.isdir(sdcore.library_folder("coco2", "disk"))
          and os.path.isdir(sdcore.library_folder("coco3", "rom"))
          and os.path.isdir(sdcore.library_folder("tang09", "file"))
          and os.path.isfile(os.path.join(sdcore.PROFILE_HOME, sdcore.LIBRARY_README)),
          f"make_library makes a folder for each machine and kind ({len(made)})")
    check(sdcore.library_folder("coco3", "disk") == sdcore.library_folder("coco2", "disk"),
          "the CoCo 3 shares the CoCo 2's disks")
    cfg = sdcore.load_config()
    check(cfg["profiles"]["coco2"]["sources"]["tape"] == sdcore.library_folder("coco2", "tape")
          and cfg["profiles"]["tang09"]["sources"]["file"] == sdcore.library_folder("tang09", "file"),
          "a new install starts out with the default folders")
    real_home = os.environ.get("HOME")
    os.environ["HOME"] = home = os.path.join(tmp, "home")    # not your own
    os.makedirs(os.path.join(home, "my carts"), exist_ok=True)
    cfg["profiles"]["coco2"]["sources"]["cart"] = os.path.join(home, "my carts")
    cfg["profiles"]["coco2"]["sources"]["rom"] = "/not/on/this/computer"
    cfg["profiles"]["coco2"]["prune"] = True
    sdcore.save_config(cfg)
    back = os.path.join(sdcore.PROFILE_HOME, sdcore.SETTINGS_BACKUP)
    with open(back) as f:
        kept = json.load(f)
    check(kept["profiles"]["coco2"]["sources"]["cart"] == os.path.join("~", "my carts"),
          "the backup keeps the settings, home folders as ~")
    os.remove(sdcore.CONFIG_PATH)             # a new install
    cfg = sdcore.load_config()
    c2 = cfg["profiles"]["coco2"]
    check(c2["prune"] and c2["sources"]["cart"] == os.path.join(home, "my carts"),
          "with no config, the settings come back from the backup")
    check(c2["sources"]["rom"] == sdcore.library_folder("coco2", "rom"),
          "and a folder not on this computer becomes its default folder")
    with open(sdcore.CONFIG_PATH, "w") as f:
        json.dump({"profiles": {"coco2": {"sources": {"disk": "/unplugged/usb"}}}}, f)
    check(sdcore.load_config()["profiles"]["coco2"]["sources"]["disk"] == "/unplugged/usb",
          "but a folder chosen here is kept even while it is not there")
    os.remove(sdcore.CONFIG_PATH)
    os.remove(back)
    if real_home is not None:
        os.environ["HOME"] = real_home

    # --- a CoCo 2 card: transfer, the machine writes, sync --------------------
    print("\nsync: what the CoCo 2 wrote comes back")
    pc = os.path.join(tmp, "coco2")
    disks, tapes = os.path.join(pc, "disks"), os.path.join(pc, "tapes")
    roms, carts = os.path.join(pc, "roms"), os.path.join(pc, "carts")
    ext, bas = basic16()
    put(os.path.join(roms, "extbas11.rom"), ext)
    put(os.path.join(roms, "bas13.rom"), bas)
    put(os.path.join(carts, "megabug.ccc"), b"\x01" * 8192)
    zork = put(os.path.join(disks, "Games", "Zork I.dsk"), b"\x10" * 161280)
    rebuilt = put(os.path.join(disks, "Games", "tankzone.dsk"), b"\x20" * 161280)
    gone = put(os.path.join(disks, "old.dsk"), b"\x30" * 161280)
    put(os.path.join(tapes, "pooyan.cas"), b"\x55" * 4000)
    prof = sdcore.default_profile("coco2")
    prof["sources"] = {"cart": carts, "disk": disks, "tape": tapes, "rom": roms, "custom": ""}
    card = os.path.join(tmp, "card")
    os.makedirs(card)
    plan, problems = transfer(card, "coco2", prof)
    check(problems == [] and sdcore.card_platform(card) == ("coco2", "cfg"),
          "a first transfer writes COCO2.CFG, so the card says it is the CoCo 2's")
    check(sdcore.read(os.path.join(card, "COCO2.CFG"))[:10] == b"CC2CFG01\x01\x00",
          "with the CoCo 2's own defaults, as the FPGA uses with no file")

    # the CoCo saves to a disk, makes a new one, records a tape
    for p in (os.path.join(card, "DISKS", "GAMES", "ZORKI.DSK"),):
        with open(p, "r+b") as f:          # in place, as sd_store writes sectors
            f.seek(256)
            f.write(b"SAVED GAME")
    put(os.path.join(card, "DISKS", "NEW01.DSK"), b"\x44" * 161280)
    rec = os.path.join(card, "TAPES", "BLANK", "TAPE04.CAS")
    os.rename(os.path.join(card, "TAPES", "BLANK", "BLANK3.CAS"), rec)
    with open(rec, "r+b") as f:
        f.write(b"\x55" * 300 + b"PROGRAM")
    # ... and here, a newer build of a game, and a disk deleted
    put(rebuilt, b"\x21" * 161280)
    os.remove(gone)

    res = sdcore.sync_card(card, "coco2", prof, **quiet)
    check(res.problems == [], f"the sync has no problems ({res.problems})")
    card_zork = sdcore.read(os.path.join(card, "DISKS", "GAMES", "ZORKI.DSK"))
    check(sdcore.read(zork) == card_zork and b"SAVED GAME" in card_zork,
          "the disk the CoCo saved to is copied over the one here")
    check(sdcore.read(zork + "~") == b"\x10" * 161280,
          "and the one it replaced is kept as 'Zork I.dsk~'")
    check(sdcore.read(os.path.join(disks, "NEW01.DSK")) == b"\x44" * 161280,
          "a disk the CoCo made comes back, in the same folder")
    check(sdcore.read(rebuilt) == b"\x21" * 161280,
          "a disk rebuilt here is NOT overwritten by the card's older copy")
    check(not os.path.exists(gone), "a disk deleted here is not brought back")
    saved = os.path.join(tapes, "SAVES", "TAPE04.CAS")
    check(os.path.isfile(saved) and sdcore.read(saved).endswith(bytes(10))
          and b"PROGRAM" in sdcore.read(saved),
          "the tape the CoCo recorded goes to SAVES in the tape folder")
    check(not os.path.exists(rec) and os.path.isfile(
        os.path.join(card, "TAPES", "SAVES", "TAPE04.CAS")),
        "and is moved to /TAPES/SAVES on the card")
    check(not os.path.exists(os.path.join(tapes, "BLANK")),
          "blank tapes are never copied back")
    check(not any(r == "CARTS/MEGABUG.CCC" for r, _ in res.copied),
          "cartridges are not copied back")
    cfgd = sdcore.load_config()
    check(prof["card_cfg"][:16] == b"CC2CFG01".hex(), "the card's settings file is kept in the profile")

    plan, problems = transfer(card, "coco2", prof, prune=True)
    st = {(it.where, it.card_name): it.status for it in plan.items}
    check(st.get(("DISKS/GAMES", "TANKZONE.DSK")) == "replace",
          "the next transfer puts the rebuilt disk on")
    check(st.get(("TAPES/BLANK", "BLANK3.CAS")) == "new"
          and st.get(("TAPES/SAVES", "TAPE04.CAS")) in ("same", "keep"),
          "puts a blank back where the recorded tape was, and finds the tape in SAVES")
    check(st.get(("DISKS", "OLD.DSK")) == "remove",
          "and with prune, takes off the disk deleted here")
    check(sdcore.read(os.path.join(card, "DISKS", "GAMES", "TANKZONE.DSK")) == b"\x21" * 161280,
          "the card has the rebuilt game")
    res = sdcore.sync_card(card, "coco2", prof, **quiet)
    check(res.copied == [] and res.problems == [],
          f"a second sync finds nothing to bring back ({res.copied})")

    # --- the Sync button: every disk that differs comes back -------------------
    print("\nthe Sync button: every disk on the card that differs comes back")
    put(rebuilt, b"\x23" * 161280)          # rebuilt here again since the transfer
    card_copy = sdcore.read(os.path.join(card, "DISKS", "GAMES", "TANKZONE.DSK"))
    gone2 = os.path.join(disks, "Games", "zork i.dsk")
    res = sdcore.sync_card(card, "coco2", prof, **quiet)
    check(sdcore.read(rebuilt) == b"\x23" * 161280,
          "a transfer's sync still leaves a disk rebuilt here alone")
    os.remove(zork)                          # and one deleted here
    res = sdcore.sync_card(card, "coco2", prof, all_disks=True, **quiet)
    check(res.problems == [], f"no problems ({res.problems})")
    check(sdcore.read(rebuilt) == card_copy and sdcore.read(rebuilt + "~") == b"\x23" * 161280,
          "the button brings the card's copy back over it, keeping this one as NAME~")
    back = [d for r, d in res.copied if r.upper() == "DISKS/GAMES/ZORKI.DSK"]
    check(back and os.path.isfile(back[0]), "and a disk deleted here comes back too")
    check(not any(r.upper().startswith("TAPES") for r, d in res.copied),
          "the tapes still go by the usual rules (nothing new to bring back)")
    zork = back[0] if back else zork
    plan, problems = transfer(card, "coco2", prof)

    # --- no record yet: the dates decide --------------------------------------
    print("\nno record yet: the newer copy wins")
    os.remove(os.path.join(sdcore.records_dir(), sdcore.card_id(card) + ".json"))
    p = os.path.join(card, "DISKS", "GAMES", "ZORKI.DSK")
    with open(p, "r+b") as f:
        f.write(b"MORE")
    age(p, 7200)                          # copied on two hours ago, written since
    age(zork, 3 * 3600)
    put(rebuilt, b"\x22" * 161280)        # changed here just now
    age(os.path.join(card, "DISKS", "GAMES", "TANKZONE.DSK"), 3600)
    res = sdcore.sync_card(card, "coco2", prof, **quiet)
    check(sdcore.read(zork).startswith(b"MORE"), "an older-dated copy here takes the card's")
    check(sdcore.read(rebuilt) == b"\x22" * 161280, "a newer one here is left as it is")

    # --- one card, all three machines -------------------------------------------
    print("\nthe Tang09 goes on beside the CoCo 2, in /TANG09")
    put(os.path.join(card, "CARTS", "ONLYHERE.CCC"), b"\x77" * 4096)
    coco_before = sorted(r for r, _ in sdcore.platform_files(card, "coco2"))
    nfiles = os.path.join(tmp, "nano")
    put(os.path.join(nfiles, "hello.bin"), b"\x00\x00\x05\x0e\x00HELLO")
    put(os.path.join(nfiles, "Games", "pacman.bin"), b"\x01" * 3000)
    put(os.path.join(nfiles, "a very long name.bas"), b"10 PRINT 1\r")
    nprof = sdcore.default_profile("tang09")
    nprof["sources"]["file"] = nfiles
    plan, problems = transfer(card, "tang09", nprof)
    names = sorted(r for r, _ in sdcore.platform_files(card, "tang09"))
    check(problems == [] and names == ["AVERYLON.BAS", "GAMES/PACMAN.BIN", "HELLO.BIN"]
          and os.path.isfile(os.path.join(card, "TANG09", "GAMES", "PACMAN.BIN")),
          f"Tang09's files go into /TANG09 under 8.3 names, folders kept ({names})")
    check(sorted(r for r, _ in sdcore.platform_files(card, "coco2")) == coco_before
          and sdcore.card_cfg_path(card, "coco2"),
          "the CoCo 2's files and COCO2.CFG stay as they were")
    check(sdcore.read(os.path.join(card, "TANG09.CFG")) == sdcore.FILES_DEFAULT_CFG,
          "TANG09.CFG in the root marks the Tang09's part")
    check(sdcore.card_holds(card) == ["coco2", "tang09"], "the card holds both")

    # the Tang09 saves a program, which comes back
    put(os.path.join(card, "TANG09", "MYPROG.BAS"), b"10 GOTO 10\r")
    res = sdcore.sync_card(card, "tang09", nprof, **quiet)
    check(sdcore.read(os.path.join(nfiles, "MYPROG.BAS")) == b"10 GOTO 10\r",
          "a program the Tang09 saved comes back into its profile")
    res = sdcore.sync_card(card, "coco2", prof, **quiet)
    check(res.problems == [] and not any("TANG09" in r.upper() for r, _ in res.copied),
          "a CoCo 2 sync leaves /TANG09 alone")

    print("\nthe CoCo 3 goes on too, sharing the CoCo 2's folders")
    rom3 = os.path.join(tmp, "rom3")
    put(os.path.join(rom3, "coco3.rom"), bytes(32766) + b"\x8c\x1b")
    c3 = sdcore.default_profile("coco3")
    c3["sources"] = dict(prof["sources"], rom=rom3, custom="")
    c3cart = os.path.join(tmp, "c3carts")
    put(os.path.join(c3cart, "rampage.ccc"), b"\x33" * 32768)
    c3["sources"]["cart"] = c3cart
    rom2_before = sorted(os.listdir(os.path.join(card, "ROM2")))
    plan, problems = transfer(card, "coco3", c3)
    check(problems == [] and os.path.isfile(os.path.join(card, "ROM3", "COCO3.ROM")),
          "its ROM goes to /ROM3")
    check(sorted(os.listdir(os.path.join(card, "ROM2"))) == rom2_before,
          "and the CoCo 2's /ROM2 is left as it was")
    check(os.path.isfile(os.path.join(card, "CARTS", "RAMPAGE.CCC")),
          "its cartridge goes in the shared /CARTS")
    check(sdcore.card_holds(card) == ["coco2", "coco3", "tang09"], "the card holds all three")
    check(names == sorted(r for r, _ in sdcore.platform_files(card, "tang09"))
          or "MYPROG.BAS" in [r for r, _ in sdcore.platform_files(card, "tang09")],
          "and the Tang09's part is untouched")

    print("\na pruning CoCo 2 transfer keeps what the CoCo 3's profile puts there")
    conf = {"profiles": {"coco2": prof, "coco3": c3, "tang09": nprof}}
    plan, problems = transfer(card, "coco2", prof, prune=True,
                              shared_keep=sdcore.coco_shared_names(conf, "coco2"))
    check(os.path.isfile(os.path.join(card, "CARTS", "RAMPAGE.CCC")),
          "the CoCo 3's cartridge stays")
    check(not os.path.exists(os.path.join(card, "CARTS", "ONLYHERE.CCC")),
          "one neither profile has goes")
    check(os.path.isfile(os.path.join(card, "ROM3", "COCO3.ROM"))
          and os.path.isdir(os.path.join(card, "TANG09")),
          "and the other machines' own parts are never looked at")

    print("\nthe CoCo screen: shared folders set once, each CoCo its own ROMs")
    conf2 = {"profiles": {"coco2": dict(prof, sources=dict(prof["sources"]),
                                        enabled=dict(prof.get("enabled") or {}), tidy=True),
                          "coco3": dict(c3, sources=dict(c3["sources"], cart="/elsewhere"),
                                        enabled={})}}
    sdcore.mirror_coco(conf2)
    m3 = conf2["profiles"]["coco3"]
    check(all(m3["sources"].get(k) == prof["sources"].get(k) for k in ("cart", "disk", "tape", "custom"))
          and m3["sources"]["rom"] == rom3 and m3["tidy"] is True,
          "mirror_coco copies the shared folders and options to the CoCo 3, its ROMs kept")
    p3 = sdcore.coco3_rom_plan(card, conf2)
    roms3 = [it for it in p3.items if it.kind == "rom"]
    check(roms3 and all(it.where == "ROM3" for it in roms3)
          and not any(it.status in ("new", "replace", "remove") for it in p3.items
                      if it.kind != "rom"),
          "the CoCo 3's part of a CoCo transfer is its /ROM3 only")
    put(os.path.join(card, "AUTO", "APEX.DSK"), b"\x01" * 161280)
    res = sdcore.sync_card(card, "coco3", c3, **quiet)
    check(not any(r.upper().startswith("AUTO/") for r, _ in res.copied),
          "a CoCo 3 sync leaves /AUTO, the CoCo 2's auto start, alone")
    os.remove(os.path.join(card, "AUTO", "APEX.DSK"))

    print("\na card from before: the Tang09's files in its root")
    old = os.path.join(tmp, "oldcard")
    put(os.path.join(old, "TANG09.CFG"), sdcore.FILES_DEFAULT_CFG)
    put(os.path.join(old, "HELLO.BIN"), b"\x00\x00\x05\x0e\x00HELLO")
    put(os.path.join(old, "GAMES", "PACMAN.BIN"), b"\x01" * 3000)
    put(os.path.join(old, "MINE.TXT"), b"only on the card")
    check(sorted(r for r, _ in sdcore.platform_files(old, "tang09"))
          == ["GAMES/PACMAN.BIN", "HELLO.BIN", "MINE.TXT"],
          "its files are still found in the root")
    plan, problems = transfer(old, "tang09", nprof)
    check(problems == [] and sorted(os.listdir(old)) == ["TANG09", "TANG09.CFG"],
          f"the transfer moves them into /TANG09 ({sorted(os.listdir(old))})")
    check(sdcore.read(os.path.join(old, "TANG09", "MINE.TXT")) == b"only on the card",
          "nothing is lost on the way")

    # --- ROM sets --------------------------------------------------------------
    print("\nROM sets: folders in /CUSTOM")
    custom = os.path.join(pc, "custom")
    put(os.path.join(custom, "nanobasic.rom"), b"\x05" * 8192)
    put(os.path.join(custom, "My Set", "bas13.rom"), bas)
    put(os.path.join(custom, "My Set", "extbas11.rom"), ext)
    prof["sources"]["custom"] = custom
    card2 = os.path.join(tmp, "card2")
    os.makedirs(card2)
    plan, problems = transfer(card2, "coco2", prof)
    have = sorted(r for r, _ in sdcore.platform_files(card2, "coco2") if r.startswith("CUSTOM"))
    check(have == ["CUSTOM/MYSET/BAS13.ROM", "CUSTOM/MYSET/EXTBAS11.ROM",
                   "CUSTOM/NANOBASI.ROM"], f"a folder of the custom folder is a set ({have})")
    check(("custom", "MYSET/") in plan.catalogue, "and takes a menu entry")
    put(os.path.join(card2, "CUSTOM", "HDB", "HDBDOS.ROM"), b"\x09" * 8192)
    res = sdcore.sync_card(card2, "coco2", prof, **quiet)
    check(sdcore.read(os.path.join(custom, "HDB", "HDBDOS.ROM")) == b"\x09" * 8192,
          "a set made on the card by hand comes back")
    plan, _ = transfer(card2, "coco2", prof)
    check(all(it.status == "same" for it in plan.items if it.kind == "romset"),
          "and the sets are then the same on both sides")

    # --- firmware zips ------------------------------------------------------------
    print("\nfirmware for each machine")
    fwd = os.path.join(tmp, "fw")
    os.makedirs(fwd)
    fs = b"\x5a" * 4000
    uf2 = b"UF2\n" + bytes(508)
    with zipfile.ZipFile(os.path.join(fwd, "tang09-firmware-20261008.01.zip"), "w") as z:
        z.writestr("tang09.fs", fs)
        z.writestr("flash.sh", "exit 0\n")
        z.writestr("nano09_kbd.uf2", uf2)
        z.writestr("manifest.json", json.dumps(
            {"version": "20261008.01", "sha256": hashlib.sha256(fs).hexdigest()}))
    for v in ("20261003.04b", "20261004.02b"):
        with zipfile.ZipFile(os.path.join(fwd, f"coco3nano-firmware-{v}.zip"), "w") as z:
            z.writestr("coco3.fs", fs)
            z.writestr("flash.sh", "exit 0\n")
            z.writestr("manifest.json", json.dumps(
                {"format": 1, "name": "CoCo 3 Nano", "version": v,
                 "device": "GW2AR-18C", "bitstream": "coco3.fs", "size": len(fs),
                 "sha256": hashlib.sha256(fs).hexdigest()}))
    fw = sdcore.read_firmware(os.path.join(fwd, "tang09-firmware-20261008.01.zip"))
    check(fw.platform == "tang09" and fw.bitstream == "tang09.fs" and fw.uf2 == "nano09_kbd.uf2",
          "a Tang09 zip with an old-style manifest reads: its machine, bitstream and Pico firmware")
    check(sdcore.pico_firmware("tang09", fw, project=os.path.join(tmp, "none")) is None,
          "an old zip's own nano09_kbd.uf2 is a fork from before, never offered")
    with zipfile.ZipFile(os.path.join(fwd, "coco2nano-firmware-20261020.01b.zip"), "w") as z:
        z.writestr("coco2.fs", fs)
        z.writestr("flash.sh", "exit 0\n")
        z.writestr("coco_kbd.uf2", uf2)
        z.writestr("manifest.json", json.dumps(
            {"format": 1, "name": "CoCo 2 Nano", "version": "20261020.01b",
             "device": "GW2AR-18C", "bitstream": "coco2.fs", "size": len(fs),
             "sha256": hashlib.sha256(fs).hexdigest()}))
    fw2 = sdcore.read_firmware(os.path.join(fwd, "coco2nano-firmware-20261020.01b.zip"))
    check(all(sdcore.pico_firmware(k, fw2, project=os.path.join(tmp, "none"))
              == ("coco_kbd.uf2", uf2) for k in sdcore.PROFILE_ORDER),
          "every machine is offered the one keyboard firmware, coco_kbd.uf2")
    proj = sdcore.fpga_project()
    built = os.path.join(proj or "", "tools", "pico", "build", "coco_kbd.uf2")
    if proj and os.path.isfile(built):
        check(sdcore.pico_firmware("coco3")[0] == "coco_kbd.uf2"
              and sdcore.pico_firmware("coco3")[1] == sdcore.read(built),
              "the one the project builds comes first, for every machine")
    check([os.path.basename(p) for p in sdcore.find_firmware(fwd, "coco3")] ==
          ["coco3nano-firmware-20261004.02b.zip", "coco3nano-firmware-20261003.04b.zip"],
          "a profile is offered only its own machine's zips, newest first")
    check(sdcore.read_firmware(sdcore.find_firmware(fwd, "coco3")[0]).platform == "coco3",
          "and a CoCo 3 zip says it is one")
    drive = os.path.join(tmp, "RPI-RP2")
    put(os.path.join(drive, "INFO_UF2.TXT"), b"UF2 Bootloader v3.0\nModel: Raspberry Pi RP2\n")
    sdcore.install_uf2(uf2, drive)
    check(sdcore.read(os.path.join(drive, "firmware.uf2")) == uf2, "and is copied onto a Pico")
finally:
    sdcore.use_platform("coco2")
    shutil.rmtree(tmp, ignore_errors=True)

print("\n" + ("ALL PASSED" if not fails else f"{len(fails)} FAILED"))
sys.exit(1 if fails else 0)
