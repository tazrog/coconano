#!/usr/bin/env python3
"""Where the BASIC ROM comes from, on the real sd_store against real cards.

    python3 tools/basic_rom_sim.py

The bitstream carries no BASIC: `src/mem/rom_basic.hex` is 16 KB of zeros and
the machine loads an operating system off the card instead.  This builds three
FAT32 cards with mkfs.vfat and runs sim/rtl/tb_basic.v -- sd_store.v itself,
talking SPI to sim/rtl/sd_card_model.v -- over each of them:

  1. /ROMS has a 16 KB ROM and the card has no COCO2.CFG.  It must come up on
     that ROM: dropping one in the folder is all a user should have to do.
  2. /ROMS has nothing 16 KB.  `bas_ok` must stay low, which is what holds the
     CPU in reset and puts the menu on screen.
  3. COCO2.CFG names a different 16 KB ROM.  The saved choice must win.

Needs iverilog and udisksctl; no root.
"""
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")
FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def cfg_boot_of(img):
    """Bytes 10-13 of COCO2.CFG, which used to hold a boot ROM's first
    cluster.  Nothing is remembered any more, so this is only read to prove
    that the field is written as zero and that whatever it holds is ignored."""
    loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    try:
        card = udisks("mount", "-b", loop).strip().split(" at ", 1)[1].rstrip(".")
        with open(os.path.join(card, "COCO2.CFG"), "rb") as f:
            return struct.unpack("<I", f.read(14)[10:14])[0]
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)


def real_roms():
    """The user's own Color BASIC, Disk BASIC and Extended BASIC, if they are
    on this machine.  Synthetic images prove the rules; these prove the rules
    are the right ones -- a real bas13.rom really does end $A027, and a real
    disk11.rom really does begin DK and carry the DISK EXTENDED banner that
    decides whether the cartridge is kept."""
    for d in (os.path.join(os.path.dirname(ROOT), "roms"),
              os.path.join(os.path.dirname(ROOT), "roms", "Backup")):
        got = {}
        for want, name in (("BAS13.ROM", "bas13.rom"),
                           ("DISK11.ROM", "disk11.rom"),
                           ("EXTBAS11.ROM", "extbas11.rom")):
            q = os.path.join(d, name)
            if os.path.isfile(q):
                with open(q, "rb") as f:
                    got["ROMS/" + want] = f.read()
        if len(got) == 3:
            return got
    return None


def cart_at(g):
    """The two bytes a load put at $C000, or None if nothing was loaded."""
    c = g.get("CART")
    return c[1] if c and c[0] == "1" else None


def decb_live(g):
    """Did the machine keep it as a disk ROM?  That needs the DISK EXTENDED
    banner, which only a real DECB image carries."""
    c = g.get("CART")
    return bool(c) and len(c) > 2 and c[2] == "1"


def hexof(vals):
    """The characters a run of "%02x" fields spells."""
    return "".join(chr(int(b, 16)) for b in vals)


def udisks(*args):
    return subprocess.run(["udisksctl", *args, "--no-user-interaction"],
                          check=True, capture_output=True, text=True).stdout


def rom(tag, size, basic=True):
    """A ROM whose first bytes say which file it is.

    `basic` puts a 6809 RESET vector into $A000-$BFFF in the last two bytes,
    which is what a real Color BASIC has there ($A027 in bas13.rom) and what
    the FPGA checks before believing an image is an operating system.  Without
    it this is a cartridge ROM, like the real hdbdos images, whose last two
    bytes are ordinary code."""
    body = tag.encode() + bytes((i * 7 + 3) & 0xFF for i in range(size - len(tag) - 2))
    return body + (b"\xa0\x27" if basic else b"\x44\x39")


def make_card(img, files, boot=None):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
    loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    try:
        card = udisks("mount", "-b", loop).strip().split(" at ", 1)[1].rstrip(".")
        for rel, data in files.items():
            p = os.path.join(card, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as f:
                f.write(data)
        if boot is not None:
            # 512 bytes: "CC2CFG01", the settings word, the boot ROM's cluster
            cfg = b"CC2CFG01" + struct.pack("<HI", 0x0001, boot) + bytes(498)
            with open(os.path.join(card, "COCO2.CFG"), "wb") as f:
                f.write(cfg)
        os.sync()
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)


FATSCAN = os.path.join(ROOT, "..", "sdcard", "fatscan.py")


def first_cluster(img, folder, name):
    """The file's first cluster, read the way COCO2.CFG stores it.  This is
    the SD card tool's reader, the same one it uses to write a boot ROM."""
    import json
    out = subprocess.run([sys.executable, FATSCAN, img],
                         check=True, capture_output=True, text=True).stdout
    return json.loads(out)["entries"][f"{folder}/{name}"]


def set_boot(img, cluster):
    """Patch COCO2.CFG's boot cluster in place, as sd_store itself does."""
    loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    try:
        card = udisks("mount", "-b", loop).strip().split(" at ", 1)[1].rstrip(".")
        with open(os.path.join(card, "COCO2.CFG"), "r+b") as f:
            f.seek(10)
            f.write(struct.pack("<I", cluster))
            f.flush()
            os.fsync(f.fileno())
        os.sync()
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)


def run(vvp, work, img, pick=None, keep=None):
    """Power the machine up on this card; with `pick`, then choose that
    catalogue entry off the COCO ROMS list, as the menu does.

    The card model writes through to the image, so `keep` saves the card as
    the machine left it -- which is how the next power-up is simulated."""
    shutil.copy(img, os.path.join(work, "card.img"))
    cmd = ["vvp", "-n", vvp] + ([f"+pick={pick}"] if pick is not None else [])
    out = subprocess.run(cmd, cwd=work, capture_output=True,
                         text=True, timeout=1800).stdout
    if keep:
        shutil.copy(os.path.join(work, "card.img"), keep)
    if "TB DONE" not in out:
        print(out[-2000:])
        FAILS.append("the simulation did not finish")
        return {}
    got = {}
    for line in out.splitlines():
        p = line.split()
        if p and p[0] in ("BAS", "OK", "ROM", "ENTRIES", "EXT", "COL",
                          "VEC", "CART", "RS", "DIRS", "SUMS"):
            got[p[0]] = p[1:]        # after "-- picked" these are overwritten
    return got


def folder_cluster(img, path):
    """A folder's first cluster, off the SD card tool's reader."""
    import json
    out = json.loads(subprocess.run([sys.executable, FATSCAN, img], check=True,
                                    capture_output=True, text=True).stdout)
    d, name = path.rsplit("/", 1)
    for e in out["listing"]:
        if e[0] == d and e[1] == name and e[4]:
            return e[2]
    raise KeyError(path)


def pickset(vvp, work, img, arg, keep=None):
    """Power up on this card, then do what the extra arguments say (+hard,
    +forget) as the menu does; what the machine is afterwards."""
    shutil.copy(img, os.path.join(work, "card.img"))
    args = [arg] if isinstance(arg, str) else list(arg)
    out = subprocess.run(["vvp", "-n", vvp, *args], cwd=work,
                         capture_output=True, text=True, timeout=1800).stdout
    if keep:
        shutil.copy(os.path.join(work, "card.img"), keep)
    if "TB DONE" not in out:
        print(out[-2000:])
        FAILS.append("the simulation did not finish")
        return {}
    got, seen = {}, False
    for line in out.splitlines():
        if line.startswith("-- picked"):
            seen, got = True, {}       # the last step's report is the answer
            continue
        p = line.split()
        if seen and p:
            got.setdefault(p[0], p[1:])
    return got


def romsets(vvp, work):
    """ROM sets are gone (2026-11-30): the menu's ROM SETS / CUSTOM ROMS page
    and the machine's support for building itself from a folder of /CUSTOM.
    A card made for the old builds -- sets in /CUSTOM, and a COCO2.CFG whose
    bytes 10-13 still name one -- must come up on /ROMS, list nothing from
    /CUSTOM, and leave those bytes zero the next time the settings are saved."""
    std = {"ROMS/COCOBAS.ROM": rom("TAND", 16384),
           "ROMS/DISK11.ROM": b"DK" + rom("xx", 8192, basic=False)[2:]}
    nano = {"CUSTOM/NANO/NANOBAS.ROM": rom("NANO", 16384),
            "CUSTOM/NANO/DISKNANO.ROM": b"DK" + rom("nd", 8192, basic=False)[2:],
            "CUSTOM/ALONE.ROM": rom("ALON", 8192, basic=False)}

    print("\nno ROM sets: /CUSTOM is not read")
    img = os.path.join(work, "sets.img")
    make_card(img, {**std, **nano}, boot=0)
    set_boot(img, folder_cluster(img, "CUSTOM/NANO"))   # an old build's saved set
    g = run(vvp, work, img)
    n_tot, b_rom_, b_prn_ = (int(x) for x in g["ENTRIES"])
    check(g.get("OK") == ["1"] and hexof(g.get("EXT", [])) == "TAND",
          f"a saved set is ignored: /ROMS' machine (read {hexof(g.get('EXT', []))!r})")
    check(cart_at(g) == "444b", f"with /ROMS' disk ROM on top ({cart_at(g)})")
    check(b_prn_ - b_rom_ == 2 and n_tot == b_prn_,
          f"only /ROMS' two files are catalogued, nothing of /CUSTOM ({g['ENTRIES']})")
    check(not [d for d in (int(x) for x in g.get("DIRS", [])) if d >= b_rom_],
          "and no folder of /CUSTOM is listed")


def nano_pair():
    """NANO BASIC and NANO DOS: the real build if it is there, else
    stand-ins shaped like them (a reset vector into $A000-$BFFF, and "DK"
    with the DISK EXTENDED banner the FPGA keeps a disk ROM for)."""
    b = os.path.join(ROOT, "basic", "build")
    try:
        with open(os.path.join(b, "nanobasic.rom"), "rb") as f:
            bas = f.read()
        with open(os.path.join(b, "disknano.rom"), "rb") as f:
            dos = f.read()
        if len(bas) == 16384 and len(dos) == 8192:
            return bas, dos, True
    except OSError:
        pass
    dos = b"DK" + b"\x20\x10ND" + b"DISK EXTENDED" + bytes(8192 - 19)
    return rom("NANO", 16384), dos, False


def combined(vvp, work):
    """One file holding a BASIC and its disk ROM: 16 KB to $8000-$BFFF, the
    next 8 KB to the cartridge window, kept as a disk ROM, and loaded again
    by HARD RESET and the ROM row."""
    bas, dos, real = nano_pair()
    both = bas + dos
    sb, sd = sum(bas), sum(dos)
    print(f"\nBASIC and disk ROM in one 24 KB file ({'the real NANO build' if real else 'stand-ins'})")
    img = os.path.join(work, "comb.img")
    make_card(img, {"CARTS/GALAGA.CCC": rom("CART", 8192, basic=False),
                    "ROMS/NANOBDOS.ROM": both})
    for what, args in (("power-up", []), ("HARD RESET", ["+hard"]),
                       ("the ROM row", ["+forget"])):
        g = pickset(vvp, work, img, args) if args else run(vvp, work, img)
        print(f"   {what}")
        check(g.get("OK") == ["1"] and g.get("VEC") == [bas[-2:].hex()],
              "the BASIC runs, its reset vector at $BFFE")
        check(g.get("SUMS", ["?", "?"])[0] == str(sb),
              "all 16 KB of the BASIC is in the window, and only that")
        check(g.get("SUMS", ["?", "?"])[1] == str(sd),
              f"the last 8 KB is in the cartridge window ({g.get('SUMS')}, want {sd})")
        c = g.get("CART", ["0"] * 6)
        check(c[1] == "444b" and c[2] == "1" and c[3] == "0",
              f"kept as a disk ROM, not dropped as a cartridge ({c})")

    print("   beside a separate disk ROM")
    img3 = os.path.join(work, "comb_dk.img")
    dk = b"DK" + rom("zz", 8192, basic=False)[2:]
    make_card(img3, {"ROMS/NANOBDOS.ROM": both, "ROMS/DISK11.ROM": dk})
    g = run(vvp, work, img3)
    check(g.get("SUMS") == [str(sb), str(sum(dk))],
          f"the D-named disk ROM goes on top, as it does over any BASIC ({g.get('SUMS')})")

    print("   when it is not the BASIC the card starts on")
    img4 = os.path.join(work, "comb_std.img")
    make_card(img4, {"ROMS/COCOBAS.ROM": rom("TAND", 16384), "ROMS/NANOBDOS.ROM": both})
    g = run(vvp, work, img4)
    check(hexof(g.get("EXT", [])) == "TAND" and g.get("SUMS", ["?", "?"])[1] == "0",
          f"COCOBAS wins, with no disk ROM ({hexof(g.get('EXT', []))!r}, {g.get('SUMS')})")
    got = pickset(vvp, work, img4, ["+hard"])
    check(hexof(got.get("EXT", [])) == "TAND" and got.get("SUMS", ["?", "?"])[1] == "0",
          f"and HARD RESET does not load the other file's disk ROM ({got.get('SUMS')})")

    print("   a custom disk ROM without DISK EXTENDED in it")
    img6 = os.path.join(work, "comb_mydos.img")
    mydos = b"DK" + rom("md", 8192, basic=False)[2:]
    make_card(img6, {"ROMS/COCOBAS.ROM": rom("TAND", 16384), "ROMS/DMYDOS.ROM": mydos})
    g = run(vvp, work, img6)
    c = g.get("CART", ["0"] * 6)
    check(c[1] == "444b" and c[3] == "0",
          f"a D-named one in /ROMS goes on top and is kept ({c})")

    print("   a plain 16 KB BASIC")
    img5 = os.path.join(work, "comb_16.img")
    make_card(img5, {"ROMS/COCOBAS.ROM": bas})
    g = run(vvp, work, img5)
    check(g.get("SUMS") == [str(sb), "0"] and g.get("CART", ["1"])[0] == "0",
          f"writes nothing to the cartridge window ({g.get('SUMS')})")


def main():
    work = tempfile.mkdtemp(prefix="basic_rom_sim_")
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_basic",
                    os.path.join(RTL, "tb_basic.v"),
                    os.path.join(RTL, "sd_card_model.v"),
                    os.path.join(ROOT, "src", "sd", "sd_store.v"),
                    os.path.join(ROOT, "src", "sd", "sd_spi.v")], check=True)

    if os.environ.get("COMBINED_ONLY"):
        combined(vvp, work)
        print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
        return 1 if FAILS else 0
    if os.environ.get("ROMSETS_ONLY"):
        romsets(vvp, work)
        print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
        return 1 if FAILS else 0
    base = {"CARTS/GALAGA.CCC": rom("CART", 8192, basic=False),
            "ROMS/DISK11.ROM": rom("DECB", 8192, basic=False)}   # a cartridge
    big = {"ROMS/COCOBAS.ROM": rom("BAS1", 16384),
           "ROMS/HDBDOS.ROM": rom("BAS2", 16384)}

    print("a card with a 16 KB ROM and no COCO2.CFG")
    img1 = os.path.join(work, "one.img")
    make_card(img1, {**base, **big})
    g = run(vvp, work, img1)
    check(g.get("OK") == ["1"], "it comes up with a BASIC in the window")
    check(g.get("BAS", ["0"])[0] != "0", "a candidate was found in /ROMS")
    check(hexof(g.get("EXT", [])) == "BAS1",
          f"COCOBAS.ROM is what filled $8000 (read {hexof(g.get('EXT', []))!r})")
    check(g.get("ROM", ["0"])[0] == "16384", "all 16384 bytes of it, both halves")
    check(g.get("VEC") == ["a027"], "and its reset vector is at $BFFE")

    print("\nthe least a card can carry: an 8 KB Color BASIC")
    img8 = os.path.join(work, "eight.img")
    make_card(img8, {**base, "ROMS/COCOBAS.ROM": rom("CBAS", 8192)})
    g = run(vvp, work, img8)
    check(g.get("OK") == ["1"], "it starts on Color BASIC alone")
    check(hexof(g.get("COL", [])) == "CBAS",
          f"at $A000, where Color BASIC belongs (read {hexof(g.get('COL', []))!r})")
    check(g.get("VEC") == ["a027"], "with its reset vector at $BFFE")
    check(g.get("EXT") == ["00", "00", "00", "00"],
          f"and $8000 is left empty, which is a CoCo without Extended BASIC "
          f"(read {g.get('EXT')})")

    print("\nwith nothing chosen, the ranked BASIC wins over a lone Extended half")
    imge = os.path.join(work, "ecb.img")
    make_card(imge, {**base,
                     "ROMS/EXTBAS.ROM": rom("EX", 8192, basic=False),
                     "ROMS/COCOBAS.ROM": rom("CBAS", 8192)})
    g = run(vvp, work, imge)
    check(g.get("OK") == ["1"], "the machine starts")
    check(hexof(g.get("COL", [])) == "CBAS",
          f"on COCOBAS.ROM, which is a whole one (read {hexof(g.get('COL', []))!r})")
    check(hexof(g.get("EXT", [])) != "EX",
          "the Extended half is left alone until someone chooses it")

    print("\nan old COCO2.CFG naming the Extended half changes nothing")
    imgb = os.path.join(work, "ecbboot.img")
    make_card(imgb, {**base,
                     "ROMS/EXTBAS.ROM": rom("EX", 8192, basic=False),
                     "ROMS/COCOBAS.ROM": rom("CBAS", 8192)}, boot=0)
    set_boot(imgb, first_cluster(imgb, "ROMS", "EXTBAS.ROM"))
    g = run(vvp, work, imgb)
    check(hexof(g.get("COL", [])) == "CBAS",
          f"the ranked BASIC still wins (read {hexof(g.get('COL', []))!r})")
    check(g.get("OK") == ["1"], "so the machine starts")
    check(g.get("VEC") == ["a027"], "with Color BASIC's reset vector at $BFFE")

    print("\na card whose only ROM is an 8 KB cartridge")
    imgc = os.path.join(work, "cart.img")
    make_card(imgc, base)
    g = run(vvp, work, imgc)
    check(g.get("ROM", ["1"])[0] == "0",
          "nothing reaches the BASIC window: it is no BASIC and says so itself")
    check(g.get("OK") == ["0"], "so the machine does not start")

    print("\nthe ranking: a cartridge ROM listed first does not win")
    imgr = os.path.join(work, "rank.img")
    # DISK11 is listed before COCOBAS and is exactly as big.  Taking the first
    # 8 KB ROM in the folder would pick it, and the machine would not start.
    make_card(imgr, {"ROMS/DISK11.ROM": rom("DECB", 8192, basic=False),
                     "ROMS/COCOBAS.ROM": rom("CBAS", 8192)})
    g = run(vvp, work, imgr)
    check(g.get("OK") == ["1"], "it starts")
    check(hexof(g.get("COL", [])) == "CBAS",
          f"on COCOBAS.ROM, not the DECB above it (read {hexof(g.get('COL', []))!r})")

    print("\na card with nothing 8 KB in /ROMS")
    img2 = os.path.join(work, "two.img")
    make_card(img2, {"CARTS/GALAGA.CCC": rom("CART", 8192, basic=False),
                     "ROMS/SMALL.ROM": rom("TINY", 4096, basic=False)})
    g = run(vvp, work, img2)
    check(g.get("OK") == ["0"], "bas_ok stays low, so the CPU stays in reset")
    check(g.get("BAS", ["1"])[0] == "0", "nothing was taken for a BASIC")
    check(g.get("ROM", ["1"])[0] == "0", "and nothing was written to the window")

    print("\nnor does one naming the second of two 16 KB images")
    img3 = os.path.join(work, "three.img")
    make_card(img3, {**base, **big}, boot=0)
    clust = first_cluster(img3, "ROMS", "HDBDOS.ROM")
    set_boot(img3, clust)
    g = run(vvp, work, img3)
    check(g.get("OK") == ["1"], "it comes up with a BASIC in the window")
    check(hexof(g.get("EXT", [])) == "BAS1",
          f"and it is the ranked one, not the cluster the card names "
          f"(read {hexof(g.get('EXT', []))!r})")

    # The user's own card, 2026-09-20: three 8 KB files copied in by hand,
    # one of each kind, which is what found all this.
    real = real_roms()
    print("\nthe three-ROM card: Color BASIC, a DECB cartridge, Extended BASIC"
          + ("  (their real images)" if real else "  (stand-ins)"))
    imgu = os.path.join(work, "user.img")
    three = real or {
        "ROMS/BAS13.ROM": rom("CB", 8192),
        "ROMS/DISK11.ROM": b"DK" + rom("xx", 8192, basic=False)[2:],
        "ROMS/EXTBAS11.ROM": b"EX" + rom("xx", 8192, basic=False)[2:]}
    cb_head = "\xa1\xcb" if real else "CB"
    make_card(imgu, three)
    g = run(vvp, work, imgu)
    check(g.get("OK") == ["1"], "it starts: BAS13.ROM is a BASIC")
    check(hexof(g.get("COL", []))[:2] == cb_head,
          f"Color BASIC is at $A000 ({g.get('COL')})")
    # The half that was missing, and what made Disk BASIC fall back to plain
    # Color BASIC: DECB is an extension OF Extended BASIC.
    check(hexof(g.get("EXT", []))[:2] == "EX",
          f"and EXTBAS11.ROM is fetched in at $8000 with it ({g.get('EXT')})")
    # Nothing has ever been chosen on this card -- there is no COCO2.CFG at
    # all -- and the machine still comes up with drives, because /ROMS holds
    # a disk ROM and that is the whole of the question.
    check(cart_at(g) == "444b",
          f"and DISK11.ROM goes on top unasked ({cart_at(g)})")
    if real:
        check(decb_live(g), "a live disk ROM on a card nobody has configured")

    n_rom = int(g["ENTRIES"][1])
    print("\n   picking DISK11.ROM off the list")
    g = run(vvp, work, imgu, pick=n_rom + 1)
    check(cart_at(g) == "444b", f"it loads as a cartridge at $C000 ({cart_at(g)})")
    check(g.get("ROM", ["1"])[0] == "0", "nothing went near the BASIC window")
    check(g.get("OK") == ["1"], "so the machine still has its BASIC")
    if real:
        check(decb_live(g), "and it is kept as a disk ROM, banner and all")

    print("\n   picking EXTBAS11.ROM off the list")
    g = run(vvp, work, imgu, pick=n_rom + 2)
    check(hexof(g.get("EXT", []))[:2] == "EX", "Extended BASIC goes to $8000")
    check(hexof(g.get("COL", []))[:2] == cb_head, "with Color BASIC under it")
    check(g.get("OK") == ["1"], "and the machine has both halves")

    print("\n   picking BAS13.ROM off the list")
    g = run(vvp, work, imgu, pick=n_rom)
    check(hexof(g.get("COL", []))[:2] == cb_head,
          "it goes to $A000, not the cartridge window")
    check(g.get("OK") == ["1"], "and the machine keeps running")

    print("\n   choosing a ROM writes nothing to COCO2.CFG")
    # Nothing is remembered: the machine is built from /ROMS at every power-up
    # and a custom ROM is a choice for this session only.  Bytes 10-13 of
    # COCO2.CFG, which used to hold the boot ROM's cluster, stay zero -- and a
    # card that already has something there is not corrected, only ignored.
    imgm = os.path.join(work, "mix.img")
    make_card(imgm, three, boot=0)
    step = imgm
    for n, (name, off) in enumerate([("DISK11.ROM", 1), ("EXTBAS11.ROM", 2),
                                     ("BAS13.ROM", 0)]):
        nxt = os.path.join(work, f"mix{n}.img")
        run(vvp, work, step, pick=n_rom + off, keep=nxt)
        step = nxt
        check(cfg_boot_of(step) == 0,
              f"{n + 1}. chose {name}; the card still remembers nothing "
              f"(bytes 10-13 read {cfg_boot_of(step)})")
        g = run(vvp, work, step, keep=nxt)
        check(g.get("OK") == ["1"] and cart_at(g) == "444b",
              "   and the power-up after it is the whole machine again")
        check(hexof(g.get("EXT", []))[:2] == "EX", "   Extended BASIC at $8000")
        check(hexof(g.get("COL", []))[:2] == cb_head, "   Color BASIC at $A000")
        if real:
            check(decb_live(g), "   with a live disk ROM, read off /ROMS")

    print("\n/CUSTOM is not part of the machine, and not read at all")
    # Custom ROMs lived in /CUSTOM so that /ROMS holds exactly the operating
    # system.  Since 2026-11-30 the folder is not even catalogued: nothing in
    # it is a candidate for the BASIC, the Extended half or the disk ROM,
    # however it is named, and the menu has no list of it.
    imgx = os.path.join(work, "custom.img")
    make_card(imgx, {**three,
                     "CUSTOM/HDBDOS.ROM": b"DK" + rom("hd", 8192, basic=False)[2:],
                     "CUSTOM/DRAGON.ROM": rom("DR", 8192, basic=False)})
    g = run(vvp, work, imgx)
    n_tot, b_rom_, b_prn_ = (int(x) for x in g["ENTRIES"])
    check(b_prn_ - b_rom_ == 3, f"/ROMS has its three entries ({b_prn_ - b_rom_})")
    check(n_tot == b_prn_, f"and /CUSTOM none ({n_tot - b_prn_})")
    check(g.get("OK") == ["1"], "the machine starts")
    check(hexof(g.get("COL", []))[:2] == cb_head, "   Color BASIC at $A000")
    check(hexof(g.get("EXT", []))[:2] == "EX", "   Extended BASIC at $8000")
    check(cart_at(g) == "444b",
          f"   and /ROMS' own disk ROM on top, not either custom one "
          f"({cart_at(g)})")
    if real:
        check(decb_live(g), "   live, so the drives are there")

    print("\nthe order /ROMS lists them in must not decide anything")
    # The user's card, 2026-09-21: three hand-copied 8 KB files, so all three
    # ranked the same on their directory entries and the FIRST one won the
    # tie.  On a card listing disk11.rom first the machine loaded a cartridge
    # as its operating system, got no BASIC, and came up on the menu -- which
    # is why it only worked after picking BAS13 by hand.
    for first in ("DISK11.ROM", "EXTBAS11.ROM", "BAS13.ROM"):
        keys = ["ROMS/" + first] + [k for k in three if k != "ROMS/" + first]
        imgo = os.path.join(work, "order%s.img" % first[:3])
        make_card(imgo, {k: three[k] for k in keys})     # written in this order
        g = run(vvp, work, imgo)
        print(f"\n   /ROMS lists {first} first")
        check(g.get("OK") == ["1"], "   the machine starts with no help")
        check(hexof(g.get("COL", []))[:2] == cb_head, "   Color BASIC at $A000")
        check(hexof(g.get("EXT", []))[:2] == "EX", "   Extended BASIC at $8000")
        check(cart_at(g) == "444b", f"   the disk ROM on top ({cart_at(g)})")
        if real:
            check(decb_live(g), "   live: Disk Extended Color BASIC, unasked")

    print("\na choice saved by an older build does not keep the disk ROM out")
    # The user's own card, 2026-09-20: COCO2.CFG named cluster 623936, saved
    # back when picking ANY ROM saved it -- including a BASIC half.  Every
    # build after faithfully put that half back on top of the BASIC, where it
    # does nothing, and the disk ROM never loaded.  The card is asked what its
    # ROMs ARE, and that answer beats what it was once told.
    for named in ("EXTBAS11.ROM", "BAS13.ROM", "DISK11.ROM", None):
        imgs = os.path.join(work, "stale%s.img" % (named or "none"))
        make_card(imgs, three, boot=0)
        if named:
            set_boot(imgs, first_cluster(imgs, "ROMS", named))
        g = run(vvp, work, imgs)
        what = named or "a cluster that matches nothing"
        print(f"\n   COCO2.CFG says {what}")
        check(g.get("OK") == ["1"], "   the machine starts")
        check(hexof(g.get("COL", []))[:2] == cb_head, "   Color BASIC at $A000")
        check(hexof(g.get("EXT", []))[:2] == "EX", "   Extended BASIC at $8000")
        check(cart_at(g) == "444b",
              f"   and the disk ROM is on top either way ({cart_at(g)})")
        if real:
            check(decb_live(g), "   live, so the drives are there")

    print("\n/ROMS is scanned last, so the catalogue keeps room for it")
    # A card with more cartridges than the catalogue can hold used to push
    # /ROMS off the end -- and a machine with no BASIC will not start at all,
    # which is a far worse failure than a disk missing from a list.
    imgf = os.path.join(work, "crowd.img")
    crowd = {f"CARTS/GAME{i:03d}.CCC": rom("CART", 8192, basic=False)
             for i in range(130)}
    make_card(imgf, {**crowd, **three})
    g = run(vvp, work, imgf)
    n_tot, n_b_rom = int(g["ENTRIES"][0]), int(g["ENTRIES"][1])
    check(n_tot - n_b_rom == 3,
          f"all three ROMs are catalogued ({n_tot - n_b_rom} of 3), "
          f"with 130 cartridges ahead of them")
    check(g.get("OK") == ["1"], "so the machine still starts")
    check(cart_at(g) == "444b", "with its disk ROM")

    print("\nwhat is in /ROMS is the whole of the decision")
    # Three cards, nothing chosen on any of them, each carrying one ROM less
    # than the last.  The machine is whatever the card can make.
    for label, want, expect_cart in [
            ("BAS13 + EXTBAS11 + DISK11 -> a disk machine",
             ("BAS13.ROM", "EXTBAS11.ROM", "DISK11.ROM"), True),
            ("BAS13 + EXTBAS11 -> Extended BASIC, no drives",
             ("BAS13.ROM", "EXTBAS11.ROM"), False),
            ("BAS13 alone -> Color BASIC",
             ("BAS13.ROM",), False)]:
        print("\n   " + label)
        imgs = os.path.join(work, "only%d.img" % len(want))
        make_card(imgs, {("ROMS/" + n): three["ROMS/" + n] for n in want})
        g = run(vvp, work, imgs)
        check(g.get("OK") == ["1"], "   it starts")
        check(hexof(g.get("COL", []))[:2] == cb_head, "   Color BASIC at $A000")
        if "EXTBAS11.ROM" in want:
            check(hexof(g.get("EXT", []))[:2] == "EX", "   Extended BASIC at $8000")
        else:
            check(g.get("EXT") == ["00", "00", "00", "00"],
                  f"   and $8000 stays empty ({g.get('EXT')})")
        if expect_cart:
            check(cart_at(g) == "444b",
                  f"   and the disk ROM on top ({cart_at(g)})")
            if real:
                check(decb_live(g), "   live, so the drives are there")
        else:
            # Every 8 KB file out of /ROMS passes THROUGH the cartridge window
            # before it is read and put where it belongs, so bytes at $C000
            # prove nothing.  What matters is that the machine disowns them:
            # rom_nocart is what stops the 6809 entering a cartridge.
            c = g.get("CART", [])
            check(len(c) > 3 and c[3] == "1" and not decb_live(g),
                  f"   and no cartridge is left live at $C000 ({c})")

    print("\npower off and on: the card decides, not what you last picked")
    # Whatever ROM is loaded by hand is for this session.  Every power-up
    # rebuilds the machine from /ROMS, so it comes back the same way every
    # time -- there is no saved choice that can be wrong.
    for name, off in [("DISK11.ROM", 1), ("EXTBAS11.ROM", 2), ("BAS13.ROM", 0)]:
        imgp = os.path.join(work, f"cycle{off}.img")
        make_card(imgp, three, boot=0)
        after = os.path.join(work, f"cycle{off}-after.img")
        run(vvp, work, imgp, pick=n_rom + off, keep=after)
        check(cfg_boot_of(after) == 0,
              f"choosing {name} saved no boot ROM "
              f"(bytes 10-13 read {cfg_boot_of(after)})")
        g2 = run(vvp, work, after)
        check(g2.get("OK") == ["1"], "   and the next power-up has a BASIC")
        check(hexof(g2.get("EXT", []))[:2] == "EX", "   Extended BASIC at $8000")
        check(hexof(g2.get("COL", []))[:2] == cb_head, "   Color BASIC at $A000")
        check(cart_at(g2) == "444b" and (decb_live(g2) or not real),
              f"   and the disk ROM off /ROMS, whatever was picked "
              f"({g2.get('CART')})")

    print("\nand it comes back the same way, cycle after cycle")
    imgk = os.path.join(work, "keep.img")
    make_card(imgk, three, boot=0)
    step = imgk
    for n, (name, off) in enumerate([("DISK11.ROM", 1), ("EXTBAS11.ROM", 2),
                                     ("BAS13.ROM", 0), ("DISK11.ROM", 1)]):
        nxt = os.path.join(work, f"keep{n}.img")
        run(vvp, work, step, pick=n_rom + off, keep=nxt)
        step = nxt
        check(cfg_boot_of(step) == 0,
              f"{n + 1}. chose {name}; nothing was written to COCO2.CFG")
        g = run(vvp, work, step, keep=nxt)
        check(g.get("OK") == ["1"] and cart_at(g) == "444b",
              "   power cycle: the whole machine is back")
        check(hexof(g.get("EXT", []))[:2] == "EX", "   Extended BASIC under it")

    romsets(vvp, work)
    combined(vvp, work)

    shutil.rmtree(work, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
