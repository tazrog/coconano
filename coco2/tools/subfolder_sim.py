#!/usr/bin/env python3
"""Menu subfolders on the real RTL, against a real FAT32 card image.

    python3 tools/subfolder_sim.py

Builds a card with mkfs.vfat (loop-mounted through udisksctl, so no root),
runs sim/rtl/tb_sdfold.v -- sd_store.v itself, talking SPI to
sim/rtl/sd_card_model.v, which reads and writes the image -- and then checks
the image from outside: that what the RTL wrote landed in the right files,
under the right names, in the right folders, and that fsck.vfat is clean.

The testbench's own checks cover what the menu sees (the lists, dir_bits,
the folder names for the title bar, the drive and tape stars); this covers
what the card ends up holding.
"""
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fatimg  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")

DSK = 161280


def games(s):   # GAMES.DSK: every byte of 256-byte sector s is s
    return bytes([s & 0xFF]) * 256


def zork(s):
    return bytes([(s + 0x80) & 0xFF]) * 256


FILES = {
    "ROOTCART.CCC": b"\x01" * 8192,
    "CARTS/GALAGA.CCC": b"\x11" * 8192,
    "CARTS/ARCADE/DIGDUG.CCC": b"\x22" * 8192,
    "CARTS/ARCADE/PACMAN.CCC": b"\x33" * 8192,
    "CARTS/ARCADE/SHOOT/ZAXXON.CCC": bytes((i & 0xFF) ^ 0x5A for i in range(16384)),
    "CARTS/ARCADE/SHOOT/DEEPER/HIDDEN.CCC": b"\x44" * 8192,
    "DISKS/GAMES.DSK": b"".join(games(s) for s in range(DSK // 256)),
    "DISKS/UTIL/ZORK.DSK": b"".join(zork(s) for s in range(DSK // 256)),
    "TAPES/BOUNCE.CAS": b"\x55" * 3000,
    "TAPES/SAVES/TAPE03.CAS": b"\x66" * 3000,
    "TAPES/SAVES/BLANK1.CAS": bytes(256 * 1024),
    "ROMS/DISK11.ROM": b"\x77" * 8192,
    "ROMS/SUB/OTHER.ROM": b"\x78" * 8192,
}


def udisks(*args):
    return subprocess.run(["udisksctl", *args, "--no-user-interaction"],
                          check=True, capture_output=True, text=True).stdout


class Mounted:
    """The image loop-mounted for the duration of a with block."""
    def __init__(self, img):
        self.img = img

    def __enter__(self):
        out = udisks("loop-setup", "-f", self.img)
        self.loop = out.strip().split(" as ")[1].rstrip(".")
        out = udisks("mount", "-b", self.loop)
        return out.strip().split(" at ", 1)[1].rstrip(".")

    def __exit__(self, *exc):
        subprocess.run(["udisksctl", "unmount", "-b", self.loop,
                        "--no-user-interaction"], capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", self.loop,
                        "--no-user-interaction"], capture_output=True)


class Card:
    """The image's files for a with block: loop-mounted where udisksctl may,
    otherwise read straight out of the image (tools/fatimg.py)."""
    def __init__(self, img):
        self.img = img

    def __enter__(self):
        try:
            self.m = Mounted(self.img)
            self.dir = self.m.__enter__()
        except subprocess.CalledProcessError:
            self.m = None
        return self

    def __exit__(self, *exc):
        if self.m:
            self.m.__exit__(*exc)

    def read(self, rel):
        if self.m is None:
            return fatimg.read_file(self.img, rel)
        with open(os.path.join(self.dir, rel), "rb") as f:
            return f.read()

    def there(self, rel):
        if self.m is None:
            return fatimg.exists(self.img, rel)
        return os.path.exists(os.path.join(self.dir, rel))


def make_card(img):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
    try:
        with Mounted(img) as card:
            for rel, data in FILES.items():
                p = os.path.join(card, rel)
                os.makedirs(os.path.dirname(p), exist_ok=True)
                with open(p, "wb") as f:
                    f.write(data)
                    f.flush()
                    os.fsync(f.fileno())
    except subprocess.CalledProcessError:   # no loop mount here: write it directly
        fatimg.make_image(img, FILES)


FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def main():
    work = tempfile.mkdtemp(prefix="subfolder_sim_")
    img = os.path.join(work, "card.img")
    make_card(img)
    vvp = os.path.join(work, "tb.vvp")
    srcs = [os.path.join(RTL, "tb_sdfold.v"), os.path.join(RTL, "sd_card_model.v"),
            os.path.join(ROOT, "src", "sd", "sd_store.v"),
            os.path.join(ROOT, "src", "sd", "sd_spi.v")]
    # Icarus if it is there, otherwise Verilator (-D__ICARUS__: the same
    # behavioural stand-ins)
    if shutil.which("iverilog"):
        subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_sdfold"] + srcs, check=True)
        cmd = ["vvp", "-n", vvp]
    else:
        subprocess.run(["verilator", "--binary", "-j", "0", "--timing", "-Wno-fatal",
                        "-Wno-lint", "-Wno-style", "-D__ICARUS__", "--top-module", "tb_sdfold",
                        "--Mdir", os.path.join(work, "obj"), "-o", vvp] + srcs,
                       check=True, stdout=subprocess.DEVNULL)
        cmd = [vvp]
    sim = subprocess.run(cmd, cwd=work, capture_output=True, text=True)
    print(sim.stdout)
    if "RTL ALL PASSED" not in sim.stdout:
        FAILS.append("the testbench")

    print("the card afterwards")
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong"
          + ("" if fsck.returncode == 0 else ":\n" + fsck.stdout))
    with Card(img) as card:
        read, there = card.read, card.there

        check(there("DISKS/UTIL/ZORK2.DSK") and not there("DISKS/UTIL/ZORK.DSK"),
              "ZORK.DSK was renamed ZORK2.DSK, in UTIL")
        if there("DISKS/UTIL/ZORK2.DSK"):
            z = read("DISKS/UTIL/ZORK2.DSK")
            want = bytes((0x3C ^ i) for i in range(256))
            check(len(z) == DSK and z[307 * 256:308 * 256] == want,
                  "the write to drive 1 is in ZORK2, sector 307")
            rest = z[:307 * 256] + z[308 * 256:]
            check(rest == b"".join(zork(s) for s in range(DSK // 256) if s != 307),
                  "and nothing else in ZORK2 changed")
        g = read("DISKS/GAMES.DSK")
        want = bytes((0xC3 ^ i) for i in range(256))
        check(g[308 * 256:309 * 256] == want, "the write to drive 0 is in GAMES, sector 308")
        check(g[:308 * 256] + g[309 * 256:]
              == b"".join(games(s) for s in range(DSK // 256) if s != 308),
              "and nothing else in GAMES changed")
        check(there("DISKS/UTIL/NEW00.DSK") and not there("DISKS/NEW00.DSK"),
              "NEW BLANK DISK made NEW00.DSK in UTIL, not in /DISKS")
        if there("DISKS/UTIL/NEW00.DSK"):
            n = read("DISKS/UTIL/NEW00.DSK")
            check(n == b"\xff" * DSK, "NEW00.DSK is a blank disk")
        check(there("TAPES/SAVES/TAPE04.CAS") and not there("TAPES/SAVES/BLANK1.CAS"),
              "BLANK1.CAS became TAPE04.CAS, in SAVES")
        if there("TAPES/SAVES/TAPE04.CAS"):
            t = read("TAPES/SAVES/TAPE04.CAS")
            want = bytes((0x55 ^ (i & 0xFF)) for i in range(300))
            check(t[:300] == want, "the CSAVE bytes are at the start of TAPE04"
                  + ("" if t[:300] == want else f" (got {t[:16].hex()}, want {want[:16].hex()})"))
        for rel in ("ROOTCART.CCC", "CARTS/GALAGA.CCC", "CARTS/ARCADE/DIGDUG.CCC",
                    "CARTS/ARCADE/SHOOT/ZAXXON.CCC", "TAPES/BOUNCE.CAS",
                    "TAPES/SAVES/TAPE03.CAS", "ROMS/DISK11.ROM"):
            check(there(rel) and read(rel) == FILES[rel], f"{rel} untouched")
    shutil.rmtree(work, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
