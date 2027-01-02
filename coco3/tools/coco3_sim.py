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
same bench with Verilator (~/opt/verilator, or the OSS CAD Suite's; it needs
g++) once, under build/vl, and reuses it until a source changes: about 0.12 s
of wall clock per simulated millisecond against iverilog's 2.7.  With --fast
as well (build/vl_fast) the 135 MHz serial clock goes too and it is 0.08 s:
a cartridge's title screen, four or five simulated seconds in, takes six
minutes.  Every run stops at --ms, and --limit is a hard wall-clock cap.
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


def fat32_write(img, files):
    """Put files (and their folders, one level deep) on the fresh FAT32 image
    that mkfs.vfat made, by hand: for when udisksctl may not loop-mount."""
    import struct
    d = bytearray(open(img, "rb").read())
    bps, = struct.unpack_from("<H", d, 11)
    spc = d[13]
    rsv, = struct.unpack_from("<H", d, 14)
    nfat = d[16]
    fatsz, = struct.unpack_from("<I", d, 36)
    rootc, = struct.unpack_from("<I", d, 44)
    fat0 = rsv * bps
    data0 = (rsv + nfat * fatsz) * bps
    csz = spc * bps
    nclus = (len(d) - data0) // csz + 2
    def fat_set(c, v):
        for k in range(nfat):
            struct.pack_into("<I", d, fat0 + k * fatsz * bps + 4 * c, v)
    def fat_get(c):
        return struct.unpack_from("<I", d, fat0 + 4 * c)[0] & 0x0FFFFFFF
    nxt = [rootc + 1]
    def alloc(n):
        cl = []
        while len(cl) < n:
            c = nxt[0]; nxt[0] += 1
            if c >= nclus:
                raise RuntimeError("card image full")
            if fat_get(c) == 0:
                cl.append(c)
        for a_, b_ in zip(cl, cl[1:] + [0x0FFFFFFF]):
            fat_set(a_, b_)
        return cl
    def coff(c):
        return data0 + (c - 2) * csz
    def name83(n):
        stem, _, ext = n.upper().partition(".")
        return (stem[:8].ljust(8) + ext[:3].ljust(3)).encode()
    def add_entry(dirc, name, attr, first, size):
        off = coff(dirc)
        for i in range(0, csz, 32):
            if d[off + i] in (0, 0xE5):
                e = name83(name) + bytes([attr]) + bytes(8) + \
                    struct.pack("<H", first >> 16) + bytes(4) + \
                    struct.pack("<HI", first & 0xFFFF, size)
                d[off + i:off + i + 32] = e
                return
        raise RuntimeError("folder full")
    dirs = {}
    for rel, data in files.items():
        parts = rel.split("/")
        parent = rootc
        if len(parts) == 2:
            if parts[0] not in dirs:
                c, = alloc(1)
                d[coff(c):coff(c) + csz] = bytes(csz)
                add_entry(c, ".", 0x10, c, 0)
                add_entry(c, "..", 0x10, 0, 0)
                d[coff(c):coff(c) + 11] = b".          "
                d[coff(c) + 32:coff(c) + 43] = b"..         "
                add_entry(rootc, parts[0], 0x10, c, 0)
                dirs[parts[0]] = c
            parent = dirs[parts[0]]
        cl = alloc(max(1, -(-len(data) // csz)))
        for i, c in enumerate(cl):
            chunk = data[i * csz:(i + 1) * csz]
            d[coff(c):coff(c) + len(chunk)] = chunk
        add_entry(parent, parts[-1], 0x20, cl[0], len(data))
    open(img, "wb").write(d)


def make_card(img, files):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO3", img],
                   check=True, capture_output=True)
    try:
        loop = udisks("loop-setup", "-f", img).strip().split(" as ")[1].rstrip(".")
    except subprocess.CalledProcessError:
        fat32_write(img, files)
        return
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
    ap.add_argument("--fire2", action="append", default=[], type=int, metavar="MS",
                    help="press the right stick's SECOND button for 150 ms at MS (repeatable)")
    ap.add_argument("--cfg", metavar="HEX",
                    help="settings word for a COCO3.CFG on the card (0089 = 2 MB)")
    ap.add_argument("--tape", help="a .CAS to put in /TAPES and on the deck at --mount-at")
    ap.add_argument("--auto", help="a file to put in /AUTO, for the auto start")
    ap.add_argument("--prints", action="store_true",
                    help="a /PRINTS folder on the card, for the virtual printer's jobs")
    ap.add_argument("--printjob", help="a text file to put in /PRINTS as PRINT01.TXT")
    ap.add_argument("--menukeys", type=int, metavar="MS",
                    help="at MS: Print Screen (PRINTS), DOWN, ENTER -- the first job in the viewer")
    ap.add_argument("--fuji", help="a FujiNet cartridge to put on the card as /FUJI/FUJI3.CCC")
    ap.add_argument("--f4-at", type=int, metavar="MS", help="press F4 (load it, drives off) at MS")
    ap.add_argument("--f5-at", type=int, metavar="MS", help="press F5 (load it) at MS")
    ap.add_argument("--type", dest="type_only", action="store_true",
                    help="type DIR and ENTER at --type-at, with or without a disk")
    ap.add_argument("--cart-at", type=int, default=600,
                    help="ms at which to load it, as the menu would")
    ap.add_argument("--hard-at", type=int, default=0,
                    help="ms at which to press HARD RESET, as the menu would")
    ap.add_argument("--fast", action="store_true",
                    help="leave out the HDMI transmitter, sound and menu drawing "
                         "(sim/rtl/sim_fast_stubs.v): a program runs the same, about "
                         "a quarter faster")
    ap.add_argument("--tcl", default="build.tcl",
                    help="the build script whose file list to simulate (build_6309.tcl: "
                         "the 6309 edition)")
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
    if a.fuji:
        files["FUJI/FUJI3.CCC"] = open(a.fuji, "rb").read()
    if a.dsk:
        files["DISKS/" + os.path.basename(a.dsk).upper()[:8].split(".")[0] + ".DSK"] = \
            open(a.dsk, "rb").read()
    if a.tape:
        files["TAPES/" + os.path.basename(a.tape).upper()[:8].split(".")[0] + ".CAS"] = \
            open(a.tape, "rb").read()
    if a.auto:
        stem, ext = os.path.splitext(os.path.basename(a.auto).upper())
        files["AUTO/" + stem[:8] + ext[:4]] = open(a.auto, "rb").read()
    if a.printjob:
        files["PRINTS/PRINT01.TXT"] = open(a.printjob, "rb").read()
    elif a.prints:
        files["PRINTS/README.TXT"] = b"The CoCo's print jobs.\r\n"
    if a.cfg:
        word = int(a.cfg, 16)
        files["COCO3.CFG"] = (b"CC3CFG01" + bytes([word & 255, word >> 8])).ljust(512, b"\0")
    make_card(os.path.join(out, "card.img"), files)

    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_charrom.py"),
                    os.path.join(out, "charrom.hex")], check=True, capture_output=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_palette.py"),
                    os.path.join(out, "palette.hex")], check=True, capture_output=True)
    # --tcl build_6309.tcl: the 6309 edition (make build_6309.tcl first)
    rtl = [l.split("./", 1)[1].strip() for l in open(os.path.join(ROOT, a.tcl))
           if l.startswith("add_file -type verilog")]
    if a.fast:
        left_out = ("hdmi_tx.v", "coco_audio.v", "vol_osd.v", "menu_overlay.v", "pillarbox.v")
        rtl = [f for f in rtl if os.path.basename(f) not in left_out]
        rtl.append(os.path.join("sim", "rtl", "sim_fast_stubs.v"))
    srcs = [os.path.join(RTL, f) for f in
            ("tb_coco3.v", "gowin_prims.v", "sdram_device.v", "sd_card_model.v")] \
         + [os.path.join(ROOT, f) for f in rtl]
    if a.verilator:
        exe = verilate(srcs, a.fast)
        cmd = [exe]
    else:
        vvp = os.path.join(out, "tb.vvp")
        subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_coco3",
                        "-I", os.path.join(ROOT, "src", "video")] + srcs, check=True)
        cmd = ["vvp", "-n", vvp]
    plus = [f"+cart={a.cart_at}"] if a.cart else []
    if a.hard_at:
        plus.append(f"+hard={a.hard_at}")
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
    for n, t in enumerate(a.fire2):
        plus.append(f"+fireb{n}={t}")
    if a.type_only:
        plus.append(f"+type={a.type_at}")
    if a.tape:
        # catalogue order is carts, disks, tapes
        plus += [f"+tape={a.mount_at}",
                 f"+tapeidx={(1 if a.cart else 0) + (1 if a.dsk else 0)}"]
    if a.dsk:
        # the disk's catalogue entry: after the cartridge, if there is one
        plus += [f"+mount={a.mount_at}", f"+dsk={1 if a.cart else 0}",
                 f"+type={a.type_at}"]
    if a.f4_at:
        plus.append(f"+f4={a.f4_at}")
    if a.f5_at:
        plus.append(f"+f5={a.f5_at}")
    if a.menukeys:
        plus.append(f"+menukeys={a.menukeys}")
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
OSS_CAD = os.path.expanduser("~/opt/oss-cad-suite")


def verilate(srcs, fast=False):
    """Build the bench with Verilator into build/vl once; rebuild only when a
    source is newer than the binary."""
    # --fast is a different source list, so a different binary
    vdir = os.path.join(ROOT, "build", "vl_fast" if fast else "vl")
    # the 6309 edition (--tcl build_6309.tcl) is other sources: its own build
    if any(f.endswith("cpu6309e.v") for f in srcs):
        vdir += "_6309"
    exe = os.path.join(vdir, "obj_dir", "tb")
    if os.path.exists(exe) and all(os.path.getmtime(f) < os.path.getmtime(exe) for f in srcs):
        return exe
    vbin = os.path.join(VL_HOME, "usr", "bin", "verilator")
    env = dict(os.environ, VERILATOR_ROOT=os.path.join(VL_HOME, "usr", "share", "verilator"))
    if not os.path.exists(vbin):
        # no private build: the OSS CAD Suite's, which finds its own root
        vbin = os.path.join(OSS_CAD, "bin", "verilator")
        env = dict(os.environ, PATH=os.path.join(OSS_CAD, "bin") + os.pathsep + os.environ["PATH"])
        env.pop("VERILATOR_ROOT", None)
    if not os.path.exists(vbin) and shutil.which("verilator"):
        vbin = shutil.which("verilator")      # the system's
        env = dict(os.environ)
        env.pop("VERILATOR_ROOT", None)
    print("verilating (a few minutes, once) ...", flush=True)
    # a stale obj_dir names the Verilator that made it in its .d files
    shutil.rmtree(os.path.join(vdir, "obj_dir"), ignore_errors=True)
    os.makedirs(vdir, exist_ok=True)
    subprocess.run([vbin, "--binary", "--timing", "-O3", "-CFLAGS", "-O2",
                    "-j", "8", "-Wno-fatal", "-Wno-lint", "-Wno-style", "-Wno-TIMESCALEMOD",
                    "-Wno-INITIALDLY", "-Wno-MULTIDRIVEN", "-Wno-ZERODLY", *(["-DSIM_FAST_CLK"] if fast else []), "--top-module", "tb_coco3",
                    "-I" + os.path.join(ROOT, "src", "video"), "-o", "tb"] + srcs,
                   cwd=vdir, env=env, check=True, stdout=subprocess.DEVNULL)
    return exe


if __name__ == "__main__":
    sys.exit(main())
