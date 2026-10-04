#!/usr/bin/env python3
"""Boot the whole CoCo 3 in simulation, off a card, as the board does.

    python3 tools/coco3_sim.py [--ms 1500] [--step 100] [--disk FILE.ROM]

Builds a FAT32 card image (mkfs.vfat, loop-mounted through udisksctl, so no
root) holding /ROMS/COCO3.ROM -- roms/coco3.rom, which is yours to supply and
never goes in the repository -- and optionally a disk ROM, then runs
sim/rtl/tb_coco3.v: coco3_top with the real SDRAM controller and the real
card loader.  It prints a status line and the text screen every --step ms.

A cold start writes and tests all 512K before it prints anything, so the
banner needs half a second or so of simulated time.  --verilator compiles the
same bench with Verilator (built once, under build/vl, and reused until a
source changes): about 0.12 s of wall clock per simulated millisecond against
iverilog's 2.7.  Every run stops at --ms, and --limit is a hard wall-clock cap.
"""
import argparse
import os
import shutil
import signal
import subprocess
import sys
import threading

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
    ap.add_argument("--cart", help="a .CCC to put in /CARTS")
    ap.add_argument("--dsk", help="a .DSK to put in /DISKS, mounted and DIRed")
    ap.add_argument("--trace", action="store_true",
                    help="log GIME/MMU/SAM writes, interrupts and the PC range")
    ap.add_argument("--frame", type=int, help="ms at which to save the picture as frame_<ms>.ppm")
    ap.add_argument("--frames", type=int, default=0, help="and another every this many ms")
    ap.add_argument("--watch", help="hex address: log CPU writes to the 16 bytes there")
    ap.add_argument("--pwatch", help="hex PHYSICAL address: the same, whatever maps to it")
    ap.add_argument("--busdump", type=int, help="ms at which to print raw bus cycles")
    ap.add_argument("--busn", type=int, default=2000, help="how many")
    ap.add_argument("--mount-at", type=int, default=650)
    ap.add_argument("--type-at", type=int, default=750)
    ap.add_argument("--key", action="append", default=[], metavar="MS:POS",
                    help="hold matrix position POS for 60 ms at MS (repeatable; "
                         "A=1..Z=26, ENTER=48, SPACE=31)")
    ap.add_argument("--fire", action="append", default=[], type=int, metavar="MS",
                    help="press the right joystick button for 150 ms at MS (repeatable)")
    ap.add_argument("--type", dest="type_only", action="store_true",
                    help="type DIR and ENTER at --type-at, with or without a disk")
    ap.add_argument("--cart-at", type=int, default=600,
                    help="ms at which to load it, as the menu would")
    ap.add_argument("--verilator", action="store_true",
                    help="compile with Verilator (~/opt/verilator) instead of iverilog")
    ap.add_argument("--limit", type=int, default=1800,
                    help="wall-clock seconds before the run is stopped regardless")
    ap.add_argument("--out", default=OUT,
                    help="work folder; give each run that overlaps another its own")
    a = ap.parse_args()
    out = os.path.abspath(a.out)

    if not os.path.exists(a.rom):
        sys.exit(f"no {a.rom}: put the 32 KB CoCo 3 ROM there (it is not in the repository)")
    os.makedirs(out, exist_ok=True)
    files = {"ROMS/COCO3.ROM": open(a.rom, "rb").read()}
    if a.disk:
        files["ROMS/DISK11.ROM"] = open(a.disk, "rb").read()
    if a.cart:
        files["CARTS/" + os.path.basename(a.cart).upper()[:8].split(".")[0] + ".CCC"] = \
            open(a.cart, "rb").read()
    if a.dsk:
        files["DISKS/" + os.path.basename(a.dsk).upper()[:8].split(".")[0] + ".DSK"] = \
            open(a.dsk, "rb").read()
    make_card(os.path.join(out, "card.img"), files)

    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_charrom.py"),
                    os.path.join(out, "charrom.hex")], check=True, capture_output=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_palette.py"),
                    os.path.join(out, "palette.hex")], check=True, capture_output=True)
    rtl = [l.split("./", 1)[1].strip() for l in open(os.path.join(ROOT, "build.tcl"))
           if l.startswith("add_file -type verilog")]
    srcs = [os.path.join(RTL, f) for f in
            ("tb_coco3.v", "gowin_prims.v", "sdram_device.v", "sd_card_model.v")] \
         + [os.path.join(ROOT, f) for f in rtl]
    if a.verilator:
        exe = verilate(srcs)
        cmd = [exe]
    else:
        vvp = os.path.join(out, "tb.vvp")
        subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_coco3",
                        "-I", os.path.join(ROOT, "src", "video")] + srcs, check=True)
        cmd = ["vvp", "-n", vvp]
    plus = [f"+cart={a.cart_at}"] if a.cart else []
    if a.trace:
        plus.append("+trace")
    if a.watch:
        plus.append(f"+watch={a.watch}")
    if a.pwatch:
        plus.append(f"+pwatch={a.pwatch}")
    if a.busdump:
        plus += [f"+busdump={a.busdump}", f"+busn={a.busn}"]
    if a.frame:
        plus += [f"+frame={a.frame}", f"+frames={a.frames}"]
    for n, kv in enumerate(a.key):
        t, pos = kv.split(":")
        plus += [f"+k{n}={t}", f"+kp{n}={pos}"]
    for n, t in enumerate(a.fire):
        plus.append(f"+fire{n}={t}")
    if a.type_only:
        plus.append(f"+type={a.type_at}")
    if a.dsk:
        # the disk's catalogue entry: after the cartridge, if there is one
        plus += [f"+mount={a.mount_at}", f"+dsk={1 if a.cart else 0}",
                 f"+type={a.type_at}"]
    p = subprocess.Popen(cmd + [f"+ms={a.ms}", f"+step={a.step}"] + plus,
                         cwd=out, stdout=subprocess.PIPE, text=True)
    # However this script is stopped -- its own limit, `timeout`, Ctrl-C --
    # the simulator goes with it.  A SIGTERM to this script used to leave the
    # simulator running on its own until it reached --ms.
    def stop(signum, frame):
        p.kill()
        sys.exit(f"STOPPED by signal {signum}")
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGHUP, stop)
    timer = threading.Timer(a.limit, p.kill)
    timer.start()
    try:
        for line in p.stdout:
            print(line, end="", flush=True)
    finally:
        timer.cancel()
    rc = p.wait()
    if rc < 0:
        print(f"STOPPED: hit the {a.limit} s wall-clock limit")
    return rc


VL_HOME = os.path.expanduser("~/opt/verilator")


def verilate(srcs):
    """Build the bench with Verilator into build/vl once; rebuild only when a
    source is newer than the binary."""
    vdir = os.path.join(ROOT, "build", "vl")
    exe = os.path.join(vdir, "obj_dir", "tb")
    if os.path.exists(exe) and all(os.path.getmtime(f) < os.path.getmtime(exe) for f in srcs):
        return exe
    env = dict(os.environ, VERILATOR_ROOT=os.path.join(VL_HOME, "usr", "share", "verilator"))
    print("verilating (a few minutes, once) ...", flush=True)
    subprocess.run([os.path.join(VL_HOME, "usr", "bin", "verilator"), "--binary", "--timing",
                    "-j", "8", "-Wno-fatal", "-Wno-lint", "-Wno-style", "-Wno-TIMESCALEMOD",
                    "-Wno-INITIALDLY", "-Wno-MULTIDRIVEN", "--top-module", "tb_coco3",
                    "-I" + os.path.join(ROOT, "src", "video"), "-o", "tb"] + srcs,
                   cwd=vdir, env=env, check=True, stdout=subprocess.DEVNULL)
    return exe


if __name__ == "__main__":
    sys.exit(main())
