#!/usr/bin/env python3
"""Does the FPGA read the card this tool writes?

    python3 tests/test_rtl.py

Builds a FAT32 image, runs a real transfer into it -- subfolders, blank
disks, tidy -- and then lets the FPGA's own sd_store.v read it, through the
SD card model in coco2/sim/rtl.  The simulation prints the menu it builds:
the home page, and every folder it can open.  This compares that with the
menu the tool predicted, entry for entry, in order.

Needs iverilog and the coco2 project around it; without either it says
so and does nothing.  The tool itself never needs them.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import sdcore  # noqa: E402

COCO2 = sdcore.fpga_project() or os.path.join(os.path.dirname(os.path.dirname(HERE)), "coco2")
RTL = os.path.join(COCO2, "sim", "rtl")
failures = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        failures.append(what)


def stem(name):
    """What the menu shows: the eight-character name, no extension."""
    return name.rstrip("/").rsplit(".", 1)[0][:8]


TREE = {
    "carts/zanygolf.ccc": b"\x31" * 8192,
    "carts/Arcade/digdug.ccc": b"\x32" * 8192,
    "carts/Arcade/pacman.ccc": b"\x33" * 8192,
    "carts/Arcade/Shoot/zaxxon.ccc": b"\x34" * 8192,
    "carts/Adventure/pyramid.ccc": b"\x35" * 8192,
    "disks/utils/edtasm.dsk": b"\x36" * 161280,
    "disks/Games/zork.dsk": b"\x37" * 161280,
    "disks/Games/adventure.dsk": b"\x38" * 161280,
    "tapes/bounce.cas": b"\x39" * 3000,
    "tapes/Side A/pooyan.cas": b"\x3a" * 3000,
    "roms/hdbdosdw3cc2.rom": b"\x3b" * 8192,
}


def udisks(*args):
    return subprocess.run(["udisksctl", *args, "--no-user-interaction"],
                          check=True, capture_output=True, text=True).stdout


def parse(out):
    """The simulation's dump -> [(where, [(is_dir, name), ...], bounds)]."""
    lists, place, cur, bounds = [], None, None, None
    for line in out.splitlines():
        if line.startswith("AUTO"):
            continue
        if line.startswith("OPEN2 "):
            _, cat, a, b = line.split(None, 3)
            place = (int(cat), a.strip(), b.strip())
        elif line.startswith("OPEN "):
            parts = line.split(None, 2)
            place = None if parts[1] == "-1" else (int(parts[1]), parts[2].strip())
        elif line.startswith("LIST "):
            n, bd, bt, br, fc, fd = (int(x) for x in line.split()[1:])
            bounds, cur = (bd, bt, br), []
        elif line.startswith("ENT "):
            m = re.match(r"^ENT (\d+) ([DF]) ?(.*)$", line)
            cur.append((m.group(2) == "D", m.group(3).strip()))
        elif line == "END":
            lists.append((place, cur, bounds))
    return lists


def slice_of(entries, bounds, cat):
    bd, bt, br = bounds
    lo, hi = [(0, bd), (bd, bt), (bt, br)][cat]
    return entries[lo:hi]


def main():
    if not os.path.isfile(os.path.join(COCO2, "src", "sd", "sd_store.v")):
        print(f"no coco2 project at {COCO2}: nothing to check here")
        return 0
    if shutil.which("iverilog") is None or shutil.which("vvp") is None:
        print("iverilog is not installed: nothing to check here")
        return 0

    work = tempfile.mkdtemp(prefix="coco2sd-rtl-")
    img = os.path.join(work, "card.img")
    tree = os.path.join(work, "tree")
    for rel, data in TREE.items():
        p = os.path.join(tree, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "wb") as f:
            f.write(data)
    # the auto-start program: a Disk BASIC disk with GAME.BAS on it
    sys.path.insert(0, os.path.join(COCO2, "tools"))
    import dsk
    d = dsk.blank()
    dsk.put(d, "GAME", "BAS", b"\x26\x00\x00\x0a\x87\x20\x22\x48\x49\x22\x00\x00\x00",
            0, False)
    autodisk = os.path.join(tree, "disks", "Games", "game1.dsk")
    with open(autodisk, "wb") as f:
        f.write(d)
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
    loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    try:
        card = udisks("mount", "-b", loop).strip().split(" at ", 1)[1].rstrip(".")
        sources = {k: os.path.join(tree, k + "s") for k in sdcore.ORDER}
        sources["rom"] = os.path.join(tree, "roms")
        settings = sdcore.Settings()
        items = sdcore.scan_sources(sources)
        plan = sdcore.make_plan(card, items, tidy=True, write_cfg=True,
                                settings=settings,
                                auto={"on": True, "src": autodisk,
                                      "how": "run", "program": "GAME"})
        check(plan.auto.card_name == "GAME.DSK" and plan.auto.typed == 'RUN"GAME"',
              f"the auto start goes on as /AUTO/GAME.DSK, RUN\"GAME\" "
              f"({plan.auto.card_name}, {plan.auto.typed})")
        problems = sdcore.execute(card, plan, log=lambda t: None)
        check(problems == [], f"the transfer ran ({problems})")
        os.sync()
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)

    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_sdtool",
                    os.path.join(RTL, "tb_sdtool.v"),
                    os.path.join(RTL, "sd_card_model.v"),
                    os.path.join(COCO2, "src", "sd", "sd_store.v"),
                    os.path.join(COCO2, "src", "sd", "sd_spi.v")], check=True)
    print("running the FPGA's own sd_store.v over the card...")
    sim = subprocess.run(["vvp", "-n", vvp], cwd=work, capture_output=True,
                         text=True, timeout=3600)
    if "RTL DUMP DONE" not in sim.stdout:
        print(sim.stdout[-4000:])
        failures.append("the simulation did not finish")
        shutil.rmtree(work, ignore_errors=True)
        print("\n" + f"{len(failures)} FAILED")
        return 1
    lists = parse(sim.stdout)

    print("\nthe home menu")
    home = next(l for l in lists if l[0] is None)
    got = [("D" if d else "F", n) for d, n in home[1]]
    want = [("D" if n.endswith("/") else "F", stem(n)) for _, n in plan.catalogue]
    if got != want:
        print("   FPGA :", got)
        print("   tool :", want)
    check(got == want, f"the FPGA lists the {len(want)} entries the tool predicted, in order")
    ncart = sum(1 for k, _ in plan.catalogue if k in ("root", "cart"))
    ndisk = sum(1 for k, _ in plan.catalogue if k == "disk")
    ntape = sum(1 for k, _ in plan.catalogue if k == "tape")
    check(home[2] == (ncart, ncart + ndisk, ncart + ndisk + ntape),
          f"CARTS, DISKS and TAPES end where the tool says ({home[2]})")
    # There is no boot ROM any more -- COCO2.CFG carries settings and the last
    # tape, and the machine works out its ROMs from /ROMS at every power-up --
    # so there is nothing here to match against the catalogue.  The field
    # itself is checked in tests/test_units.py and tools/basic_rom_sim.py.

    print("\nevery folder the FPGA can open")
    kinds = {0: "cart", 1: "disk", 2: "tape"}
    seen = set()
    for place, entries, bounds in lists:
        if place is None:
            continue
        cat = place[0]
        where = "/".join(place[1:])
        seen.add((kinds[cat], where))
        got = [("D" if d else "F", n) for d, n in slice_of(entries, bounds, cat)]
        kids = plan.dirs.get((kinds[cat], where), [])
        files = plan.order.get((kinds[cat], where), [])
        want = [("D", stem(d.split("/")[-1])) for d in sorted(kids, key=str.upper)] + \
               [("F", stem(f)) for f in files]
        if got != want:
            print(f"   /{where} FPGA :", got)
            print(f"   /{where} tool :", want)
        check(got == want, f"/{sdcore.FOLDERS[kinds[cat]][0]}/{where} holds "
                           f"what the tool put there, in order")
    everywhere = {(k, p) for (k, p) in plan.order if p}
    check(seen == everywhere,
          f"the FPGA opened every folder the tool made ({sorted(everywhere - seen)})")

    print("\nthe auto-start program")
    auto = next((l.split() for l in sim.stdout.splitlines() if l.startswith("AUTO ")), [])
    check(auto[1:6] == ["1", str(len(plan.catalogue)), "1", "0", "GAME"],
          f"the FPGA finds /AUTO/GAME.DSK past every list, a disk, RUN, named GAME "
          f"({' '.join(auto[1:])})")
    go = next((l.split() for l in sim.stdout.splitlines() if l.startswith("AUTOGO ")), [])
    check(go[1:3] == ["1", "1"], f"asked for, it goes into drive 0 ({' '.join(go[1:])})")

    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong with the card")
    shutil.rmtree(work, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not failures else f"{len(failures)} FAILED"))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
