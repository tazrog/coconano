#!/usr/bin/env python3
"""Where the CoCo 3's ROM comes from, on the real sd_store against real cards.

    python3 tools/basic_rom_sim.py

The bitstream carries no ROM: the machine loads one off the card.  This builds
FAT32 cards with mkfs.vfat and runs sim/rtl/tb_basic.v -- sd_store.v itself,
talking SPI to sim/rtl/sd_card_model.v -- over each of them:

  * /ROMS with the 32 KB ROM alone, and with a disk ROM beside it;
  * the same files named .BIN;
  * a card shared with a CoCo 2 (a 16 KB BASIC): no CoCo 3 ROM, so `bas_ok`
    stays low, which holds the CPU and puts the menu up;
  * a 32 KB ROM that is not called COCO3, listed first: COCO3 still wins;
  * HARD RESET and the menu's ROM row: the disk ROM is loaded again;
  * ROM sets: a folder of /CUSTOM picked, the power-up after it, STANDARD
    again, a set whose folder has gone, a set with no ROM in it.

The ROMs are synthetic -- shaped like the real ones (a RESET vector into the
ROM, "DK" and the DISK EXTENDED banner) -- so the test needs none of yours.
If roms/coco3.rom and a disk ROM are there, they are tried as well.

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
    """Bytes 10-13 of COCO3.CFG, which used to hold a boot ROM's first
    cluster.  Nothing is remembered any more, so this is only read to prove
    that the field is written as zero and that whatever it holds is ignored."""
    loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    try:
        card = udisks("mount", "-b", loop).strip().split(" at ", 1)[1].rstrip(".")
        with open(os.path.join(card, "COCO3.CFG"), "rb") as f:
            return struct.unpack("<I", f.read(14)[10:14])[0]
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)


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


def rom(tag, size=32768, basic=True):
    """A ROM whose first bytes say which file it is.

    `basic` puts a 6809 RESET vector into the ROM in its last two bytes -- a
    real CoCo 3 ROM has $8C1B there -- which is what the FPGA checks before
    believing an image is something the 6809 can start on."""
    body = tag.encode() + bytes((i * 7 + 3) & 0xFF for i in range(size - len(tag) - 2))
    return body + (b"\x8c\x1b" if basic else b"\x00\x39")


def diskrom(tag, size=8192, banner=True):
    """A disk ROM: "DK", and the banner Disk BASIC carries."""
    body = b"DK" + tag.encode() + (b" DISK EXTENDED COLOR BASIC " if banner else b"")
    return body + bytes((i * 5 + 1) & 0xFF for i in range(size - len(body)))


def total(data):
    return str(sum(data))


def make_card(img, files, boot=None):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO3", img],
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
            # 512 bytes: "CC3CFG01", the settings word, the ROM set's cluster
            cfg = b"CC3CFG01" + struct.pack("<HI", 0x0009, boot) + bytes(498)
            with open(os.path.join(card, "COCO3.CFG"), "wb") as f:
                f.write(cfg)
        os.sync()
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)


FATSCAN = os.path.join(ROOT, "coco3_sdcard", "fatscan.py")


def first_cluster(img, folder, name):
    """The file's first cluster, read the way COCO3.CFG stores it.  This is
    the SD card tool's reader, the same one it uses to write a boot ROM."""
    import json
    out = subprocess.run([sys.executable, FATSCAN, img],
                         check=True, capture_output=True, text=True).stdout
    return json.loads(out)["entries"][f"{folder}/{name}"]


def set_boot(img, cluster):
    """Patch COCO3.CFG's boot cluster in place, as sd_store itself does."""
    loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    try:
        card = udisks("mount", "-b", loop).strip().split(" at ", 1)[1].rstrip(".")
        with open(os.path.join(card, "COCO3.CFG"), "r+b") as f:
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
    extra = [] if pick is None else [pick] if isinstance(pick, str) else [f"+pick={pick}"]
    cmd = ["vvp", "-n", vvp] + extra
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
        if p and p[0] in ("BAS", "OK", "ROM", "ENTRIES", "HEAD",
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
    """Power up on this card, then pick a ROM set off the list (+rset=<n> or
    +rstd) as the menu does; what the machine is afterwards."""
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


def main():
    work = tempfile.mkdtemp(prefix="basic_rom_sim_")
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_basic",
                    os.path.join(RTL, "tb_basic.v"),
                    os.path.join(RTL, "sd_card_model.v"),
                    os.path.join(ROOT, "src", "sd", "sd_store.v"),
                    os.path.join(ROOT, "src", "sd", "sd_spi.v")], check=True)

    c3, dk = rom("C3RM"), diskrom("d1")
    cart = {"CARTS/GAME.CCC": rom("CART", 16384, basic=False)}

    print("/ROMS holds the 32 KB ROM and nothing else")
    img = os.path.join(work, "one.img")
    make_card(img, {**cart, "ROMS/COCO3.ROM": c3})
    g = run(vvp, work, img)
    check(g.get("OK") == ["1"], "the machine has a ROM")
    check(hexof(g.get("HEAD", [])) == "C3RM" and g.get("ROM") == ["32768"],
          f"all 32 KB of it, from the start ({g.get('ROM')}, {hexof(g.get('HEAD', []))!r})")
    check(g.get("VEC") == ["8c1b"], f"with its RESET vector at the top ({g.get('VEC')})")
    check(g.get("SUMS", ["", ""])[0] == total(c3), "byte for byte")
    check(cart_at(g) is None, "and nothing in the cartridge slot")

    print("\nthe same with a disk ROM beside it")
    img = os.path.join(work, "two.img")
    make_card(img, {**cart, "ROMS/DISK11.ROM": dk, "ROMS/COCO3.ROM": c3})
    g = run(vvp, work, img)
    check(g.get("OK") == ["1"] and g.get("SUMS", ["", ""])[0] == total(c3),
          "the 32 KB ROM is in, whichever the folder lists first")
    check(cart_at(g) == "444b" and g.get("SUMS", ["", ""])[1] == total(dk),
          f"and the disk ROM is in the cartridge slot ({g.get('CART')})")
    c = g.get("CART", ["0"] * 5)
    check(c[2] == "1" and c[4] == "1" and c[3] == "0",
          f"kept as a disk ROM: banner, DK, not thrown out ({c})")

    print("\n   HARD RESET")
    got = pickset(vvp, work, img, "+hard")
    check(got.get("CART", ["0", ""])[0] == "1" and got.get("SUMS", ["", ""])[1] == total(dk),
          "loads the disk ROM again, as a power cycle does")
    print("\n   the menu's ROM row")
    got = pickset(vvp, work, img, "+forget")
    check(got.get("CART", ["0", ""])[0] == "1" and got.get("SUMS", ["", ""])[1] == total(dk),
          "loads the disk ROM again")

    print("\n   a cartridge picked from the list")
    got = pickset(vvp, work, img, "+pick=0")
    check(got.get("CART", ["0", "0000"])[1] == "4341" and got.get("CART")[2] == "0",
          f"goes into the slot in the disk ROM's place ({got.get('CART')})")
    check(got.get("ROM") == ["0"], "and the internal ROM is not touched")

    print("\na 16128-byte disk ROM dump, and both files named .BIN")
    big = diskrom("d2", 16128)
    img = os.path.join(work, "bin.img")
    make_card(img, {"ROMS/DISK21.BIN": big, "ROMS/COCO3.BIN": c3})
    g = run(vvp, work, img)
    check(g.get("OK") == ["1"] and g.get("SUMS", ["", ""])[0] == total(c3),
          "COCO3.BIN is taken for the ROM")
    check(cart_at(g) == "444b" and g.get("SUMS", ["", ""])[1] == total(big),
          f"and all of DISK21.BIN for the disk ROM ({g.get('CART')}, {g.get('SUMS')})")

    print("\na card shared with a CoCo 2: 16 KB of BASIC and a disk ROM")
    img = os.path.join(work, "c2.img")
    make_card(img, {"ROMS/COCOBAS.ROM": rom("BAS2", 16384), "ROMS/DECB11.ROM": dk})
    g = run(vvp, work, img)
    check(g.get("OK") == ["0"], "is no CoCo 3: the CPU is held and the menu says so")
    check(g.get("ROM") == ["0"], "and the CoCo 2's BASIC never goes into the ROM")

    print("\nanother 32 KB ROM listed before COCO3.ROM")
    img = os.path.join(work, "rank.img")
    make_card(img, {"ROMS/AAA.ROM": rom("OTHR"), "ROMS/COCO3.ROM": c3})
    g = run(vvp, work, img)
    check(hexof(g.get("HEAD", [])) == "C3RM", f"COCO3 wins by name ({hexof(g.get('HEAD', []))!r})")
    print("\na 32 KB ROM under any other name, alone")
    img = os.path.join(work, "any.img")
    make_card(img, {"ROMS/MYROM.ROM": rom("OTHR")})
    g = run(vvp, work, img)
    check(g.get("OK") == ["1"] and hexof(g.get("HEAD", [])) == "OTHR", "is the machine's ROM")
    print("\na 32 KB file that is no ROM (no RESET vector into it)")
    img = os.path.join(work, "bad.img")
    make_card(img, {"ROMS/COCO3.ROM": rom("JUNK", basic=False)})
    g = run(vvp, work, img)
    check(g.get("OK") == ["0"], "does not release the CPU")

    romsets(vvp, work, c3, dk)

    here = os.path.join(ROOT, "roms")
    real = os.path.join(here, "coco3.rom")
    if os.path.isfile(real):
        print("\nyour own roms/coco3.rom")
        files = {"ROMS/COCO3.ROM": open(real, "rb").read()}
        dname = next((f for f in sorted(os.listdir(here))
                      if f.lower().startswith("d") and 8192 <= os.path.getsize(os.path.join(here, f)) < 16384), None)
        if dname:
            files["ROMS/" + os.path.splitext(dname)[0].upper()[:8] + ".ROM"] = \
                open(os.path.join(here, dname), "rb").read()
        img = os.path.join(work, "real.img")
        make_card(img, files)
        g = run(vvp, work, img)
        check(g.get("OK") == ["1"] and g.get("VEC") == ["8c1b"],
              f"comes up, RESET vector $8C1B ({g.get('VEC')})")
        check(g.get("SUMS", ["", ""])[0] == total(files["ROMS/COCO3.ROM"]), "byte for byte")
        if dname:
            c = g.get("CART", ["0"] * 5)
            check(c[0] == "1" and c[1] == "444b" and c[2] == "1" and c[3] == "0",
                  f"with {dname} on top as its disk ROM ({c})")
            check(g.get("SUMS", ["", ""])[1] == total(files[[k for k in files if k != "ROMS/COCO3.ROM"][0]]),
                  "byte for byte")

    shutil.rmtree(work, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED: " + "; ".join(FAILS)))
    return 1 if FAILS else 0


def romsets(vvp, work, c3, dk):
    """ROM sets: folders of /CUSTOM, each a whole machine like /ROMS, picked
    off the ROM SETS list, saved in COCO3.CFG bytes 10-13 and built from at
    every power-up after."""
    alt, hdb = rom("ALT3"), diskrom("hb", banner=False)
    std = {"ROMS/COCO3.ROM": c3, "ROMS/DISK11.ROM": dk}
    sets = {"CUSTOM/ALT/ALT3.ROM": alt, "CUSTOM/ALT/DHDB.ROM": hdb,
            "CUSTOM/NOROM/DHDB.ROM": hdb,
            "CUSTOM/LOOSE.ROM": rom("LOOS", 8192, basic=False)}

    print("\nROM sets: folders of /CUSTOM")
    img = os.path.join(work, "sets.img")
    make_card(img, {**std, **sets}, boot=0)
    g = run(vvp, work, img)
    n_tot, b_rom_, b_cust_ = (int(x) for x in g["ENTRIES"])
    dirs = [d for d in (int(x) for x in g.get("DIRS", [])) if d >= b_cust_]
    check(g.get("OK") == ["1"] and hexof(g.get("HEAD", [])) == "C3RM",
          f"with nothing chosen it is /ROMS' machine ({hexof(g.get('HEAD', []))!r})")
    check(len(dirs) == 2, f"/CUSTOM lists its two folders as folders ({dirs})")
    check(g.get("RS", [""])[0] == "1", "and STANDARD is the set in use")
    if len(dirs) != 2:
        return
    alt_ix, nor_ix = dirs

    print("\n   picking /CUSTOM/ALT")
    after = os.path.join(work, "sets_alt.img")
    got = pickset(vvp, work, img, f"+rset={alt_ix}", keep=after)
    check(hexof(got.get("HEAD", [])) == "ALT3" and got.get("SUMS", ["", ""])[0] == total(alt),
          f"the machine is rebuilt on the set's ROM ({hexof(got.get('HEAD', []))!r})")
    check(got.get("OK") == ["1"], "and it runs")
    check(got.get("SUMS", ["", ""])[1] == total(hdb),
          f"the set's own disk ROM goes on top ({got.get('CART')})")
    rs = got.get("RS", ["?"] * 5)
    check(rs[0] == "0" and rs[1] == "1" and rs[2] == str(alt_ix),
          f"the list marks ALT as the set in use ({rs})")
    want = folder_cluster(after, "CUSTOM/ALT")
    check(cfg_boot_of(after) == want,
          f"COCO3.CFG bytes 10-13 hold the folder's cluster ({cfg_boot_of(after)}, want {want})")

    print("\n   the power-up after it")
    g = run(vvp, work, after)
    check(g.get("OK") == ["1"] and hexof(g.get("HEAD", [])) == "ALT3",
          f"comes straight up on the set ({hexof(g.get('HEAD', []))!r})")
    check(g.get("SUMS", ["", ""])[1] == total(hdb), "with its disk ROM")
    check(g.get("RS", ["?"])[0] == "0", "STANDARD is not marked")

    print("\n   STANDARD again")
    back = os.path.join(work, "sets_back.img")
    got = pickset(vvp, work, after, "+rstd", keep=back)
    check(hexof(got.get("HEAD", [])) == "C3RM" and got.get("SUMS", ["", ""])[1] == total(dk),
          f"/ROMS' machine is back, disk ROM and all ({hexof(got.get('HEAD', []))!r})")
    check(cfg_boot_of(back) == 0, f"and COCO3.CFG forgets the set ({cfg_boot_of(back)})")

    print("\n   a set with no 32 KB ROM in it")
    got = pickset(vvp, work, img, f"+rset={nor_ix}")
    check(got.get("OK") == ["0"],
          "holds the CPU and puts the menu up, as a card with no ROM does")

    print("\n   a set whose folder has gone")
    gone = os.path.join(work, "sets_gone.img")
    make_card(gone, {**std, "CUSTOM/LOOSE.ROM": rom("LOOS", 8192, basic=False)}, boot=0)
    set_boot(gone, first_cluster(gone, "CUSTOM", "LOOSE.ROM"))     # a file, not a folder
    g = run(vvp, work, gone)
    check(g.get("OK") == ["1"] and hexof(g.get("HEAD", [])) == "C3RM",
          f"falls back to /ROMS ({hexof(g.get('HEAD', []))!r})")
    check(g.get("RS", ["?"] * 4)[3] == "1", "and knows the saved set was no good")

    print("\n   a set picked on a card with no COCO3.CFG")
    nocfg = os.path.join(work, "sets_nocfg.img")
    make_card(nocfg, {**std, "CUSTOM/ALT/ALT3.ROM": alt})
    g = run(vvp, work, nocfg)
    ix = [int(x) for x in g.get("DIRS", [])][0]
    got = pickset(vvp, work, nocfg, f"+rset={ix}", keep=nocfg)
    check(hexof(got.get("HEAD", [])) == "ALT3", f"rebuilt on the set ({hexof(got.get('HEAD', []))!r})")
    check(cfg_boot_of(nocfg) == folder_cluster(nocfg, "CUSTOM/ALT"),
          "and COCO3.CFG was made to hold it")


if __name__ == "__main__":
    sys.exit(main())
