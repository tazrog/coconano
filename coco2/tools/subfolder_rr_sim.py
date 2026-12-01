#!/usr/bin/env python3
"""Menu subfolders after the power-up puts the drives back.

    python3 tools/subfolder_rr_sim.py

A card whose COCO2.CFG remembers a disk from /DISKS in drive 0 and one from
/DISKS/UTIL in drive 1 (the mount records, bytes 64-127), run through
sim/rtl/tb_sdfold_rr.v: sd_store.v itself against sim/rtl/sd_card_model.v.
Built with tools/fatimg.py, so it needs no mount; Icarus or Verilator.
"""
import os
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fatimg  # noqa: E402
from subfolder_sim import FILES  # noqa: E402

ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")


def cluster_of(img, path):
    fs = fatimg.Fat32(img)
    try:
        return fs.lookup(path)[1]
    finally:
        fs.f.close()


def main():
    work = tempfile.mkdtemp(prefix="subfolder_rr_")
    img = os.path.join(work, "card.img")
    cfg = bytearray(512)
    files = dict(FILES)
    files["COCO2.CFG"] = bytes(cfg)
    spc = int(os.environ.get("SPC", "1"))
    fatimg.make_image(img, files, size_mb=40 if spc == 1 else 34 * spc, spc=spc)
    recs = [("DISKS/GAMES.DSK", "DISKS"), ("DISKS/UTIL/ZORK.DSK", "DISKS/UTIL")]
    cfg[0:8] = b"CC2CFG01"
    cfg[8:10] = struct.pack("<H", 0x0001)
    for k, (f, d) in enumerate(recs):
        cfg[64 + 8 * k: 72 + 8 * k] = struct.pack("<II", cluster_of(img, f), cluster_of(img, d))
    # rewrite COCO2.CFG's one cluster in place
    fs = fatimg.Fat32(img)
    fs.write(fs.coff(cluster_of(img, "COCO2.CFG")), bytes(cfg))
    fs.f.close()
    exe = os.path.join(work, "tb")
    srcs = [os.path.join(RTL, "tb_sdfold_rr.v"), os.path.join(RTL, "sd_card_model.v"),
            os.path.join(ROOT, "src", "sd", "sd_store.v"), os.path.join(ROOT, "src", "sd", "sd_spi.v")]
    if shutil.which("iverilog"):
        subprocess.run(["iverilog", "-g2012", "-o", exe, "-s", "tb_sdfold_rr"] + srcs, check=True)
        cmd = ["vvp", "-n", exe]
    else:
        subprocess.run(["verilator", "--binary", "-j", "0", "--timing", "-Wno-fatal", "-Wno-lint",
                        "-Wno-style", "-D__ICARUS__", "--top-module", "tb_sdfold_rr",
                        "--Mdir", os.path.join(work, "obj"), "-o", exe] + srcs,
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        cmd = [exe]
    sim = subprocess.run(cmd, cwd=work, capture_output=True, text=True)
    print(sim.stdout)
    shutil.rmtree(work, ignore_errors=True)
    return 0 if "RTL ALL PASSED" in sim.stdout else 1


if __name__ == "__main__":
    sys.exit(main())
