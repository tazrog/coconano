#!/usr/bin/env python3
"""Boot the whole CoCo 3 in simulation, off a card, as the board does.

    python3 tools/coco3_sim.py [--ms 1500] [--step 100] [--disk FILE.ROM]

Builds a FAT32 card image (mkfs.vfat, loop-mounted through udisksctl, so no
root) holding /ROMS/COCO3.ROM -- roms/coco3.rom, which is yours to supply and
never goes in the repository -- and optionally a disk ROM, then runs
sim/rtl/tb_coco3.v: coco3_top with the real SDRAM controller and the real
card loader.  It prints a status line and the text screen every --step ms.

A cold start writes and tests all 512K before it prints anything, so the
banner needs a second or so of simulated time; budget about three seconds of
wall clock per simulated millisecond.
"""
import argparse
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RTL = os.path.join(ROOT, "sim", "rtl")
OUT = os.path.join(ROOT, "build", "coco3sim")


def udisks(*args):
    return subprocess.run(["udisksctl", *args, "--no-user-interaction"],
                          check=True, capture_output=True, text=True).stdout


def make_card(img, files):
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
        os.sync()
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop, "--no-user-interaction"],
                       capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop, "--no-user-interaction"],
                       capture_output=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ms", type=int, default=1500)
    ap.add_argument("--step", type=int, default=100)
    ap.add_argument("--rom", default=os.path.join(ROOT, "roms", "coco3.rom"))
    ap.add_argument("--disk", help="a disk ROM to put in /ROMS as well")
    ap.add_argument("--out", default=OUT,
                    help="work folder; give each run that overlaps another its own")
    a = ap.parse_args()
    out = a.out

    if not os.path.exists(a.rom):
        sys.exit(f"no {a.rom}: put the 32 KB CoCo 3 ROM there (it is not in the repository)")
    os.makedirs(out, exist_ok=True)
    files = {"ROMS/COCO3.ROM": open(a.rom, "rb").read()}
    if a.disk:
        files["ROMS/DISK11.ROM"] = open(a.disk, "rb").read()
    make_card(os.path.join(out, "card.img"), files)

    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_charrom.py"),
                    os.path.join(out, "charrom.hex")], check=True, capture_output=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_palette.py"),
                    os.path.join(out, "palette.hex")], check=True, capture_output=True)
    rtl = [l.split("./", 1)[1].strip() for l in open(os.path.join(ROOT, "build.tcl"))
           if l.startswith("add_file -type verilog")]
    vvp = os.path.join(out, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_coco3",
                    "-I", os.path.join(ROOT, "src", "video"),
                    os.path.join(RTL, "tb_coco3.v"), os.path.join(RTL, "gowin_prims.v"),
                    os.path.join(RTL, "sdram_device.v"), os.path.join(RTL, "sd_card_model.v")]
                   + [os.path.join(ROOT, f) for f in rtl], check=True)
    p = subprocess.Popen(["vvp", "-n", vvp, f"+ms={a.ms}", f"+step={a.step}"],
                         cwd=out, stdout=subprocess.PIPE, text=True)
    for line in p.stdout:
        print(line, end="", flush=True)
    return p.wait()


if __name__ == "__main__":
    sys.exit(main())
