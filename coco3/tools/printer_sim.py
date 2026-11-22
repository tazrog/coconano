#!/usr/bin/env python3
"""The virtual printer on the real RTL, against a real FAT32 card image.

    python3 tools/printer_sim.py

Builds two cards with mkfs.vfat (loop-mounted through udisksctl, so no root)
and runs sim/rtl/tb_printer.v -- sd_store.v itself, talking SPI to
sim/rtl/sd_card_model.v -- against each:

The CoCo 3 files its printouts in /PRINTS3, its own; /PRINTS is the CoCo
2's, on a card the two share, and must be left alone.

  * one with /PRINTS3 (holding an old PRINT03.TXT), the CoCo 2's /PRINTS
    (holding a PRINT01.TXT of its own), and its free space cut into
    holes too small for a job, so the hunt for a contiguous run has to skip
    them.  Two jobs are printed; the second is past 128 KB and has to carry
    on in a second file, with NEW BLANK DISK asked for in the middle of it.
  * one with only the CoCo 2's /PRINTS, where printing must go nowhere (not
    into the CoCo 2's folder) and never hold BASIC.

Then it checks the images from outside: every byte of every PRINTnn.TXT
against what was sent (CR made CR LF, and a CR LF the program sent itself not
doubled), the old files untouched, and fsck.vfat clean.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")
sys.path.insert(0, HERE)
from subfolder_sim import Mounted   # noqa: E402

DSK = 161280
ONE_FILE = 131072                    # 256 sectors: sd_store's PRN_SECS


def games(s):
    return bytes([s & 0xFF]) * 256


BASE = {
    "CARTS/GALAGA.CCC": b"\x11" * 8192,
    "DISKS/GAMES.DSK": b"".join(games(s) for s in range(DSK // 256)),
    "TAPES/BOUNCE.CAS": b"\x55" * 3000,
    "ROMS/DISK11.ROM": b"\x77" * 8192,
}
OLD_PRINT = b"AN OLD PRINT\r\n"
COCO2_PRINT = b"THE COCO 2'S OWN\r\n"


MOUNT = [True]          # False: udisksctl may not loop-mount here (see Card)


def fsinfo_fix(img):
    """FSInfo's free count made right after fat32_write, which leaves it as
    mkfs.vfat wrote it (so fsck.vfat would complain about the card, not the
    printer)."""
    import struct
    d = bytearray(open(img, "rb").read())
    bps, = struct.unpack_from("<H", d, 11)
    rsv, nfat = struct.unpack_from("<H", d, 14)[0], d[16]
    fatsz, = struct.unpack_from("<I", d, 36)
    fsi, = struct.unpack_from("<H", d, 48)
    data0 = (rsv + nfat * fatsz) * bps
    nclus = (len(d) - data0) // (d[13] * bps) + 2
    fat = rsv * bps
    free = [c for c in range(2, nclus) if struct.unpack_from("<I", d, fat + 4 * c)[0] & 0x0FFFFFFF == 0]
    struct.pack_into("<II", d, fsi * bps + 488, len(free), free[0] if free else 0xFFFFFFFF)
    open(img, "wb").write(d)


def make_card(img, prints):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
    if MOUNT[0]:
        try:
            with Mounted(img):
                pass
        except subprocess.CalledProcessError:
            MOUNT[0] = False
            print("  (udisksctl may not loop-mount here: the card is built by hand,"
                  " without the free-space holes, and read back by hand)")
    if not MOUNT[0]:
        from coco3_sim import fat32_write
        files = dict(BASE)
        files["PRINTS/PRINT01.TXT"] = COCO2_PRINT
        if prints:
            files["PRINTS3/PRINT03.TXT"] = OLD_PRINT
        fat32_write(img, files)
        fsinfo_fix(img)
        return
    with Mounted(img) as card:
        def put(rel, data):
            p = os.path.join(card, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
        for rel, data in BASE.items():
            put(rel, data)
        put("PRINTS/PRINT01.TXT", COCO2_PRINT)       # the CoCo 2's, on both cards
        if prints:
            put("PRINTS3/PRINT03.TXT", OLD_PRINT)
            # Free space in holes of 60 clusters, too short for a 256-cluster
            # job, ahead of the big free space at the end of the card.
            for k in range(12):
                put("HOLES/H%02d.BIN" % k, bytes([k]) * (60 * 512))
            for k in range(0, 12, 2):
                os.remove(os.path.join(card, "HOLES/H%02d.BIN" % k))
            os.sync()


def expand(sent):
    """What the printer files: CR made CR LF, an LF straight after it dropped."""
    out = bytearray()
    after_cr = False
    for b in sent:
        if b == 0x0A and after_cr:
            after_cr = False
            continue
        out.append(b)
        if b == 0x0D:
            out.append(0x0A)
            after_cr = True
        else:
            after_cr = False
    return bytes(out)


class Card:
    """The card image's files, read through a loop mount, or by hand off the
    image when udisksctl may not mount it (one folder level is all it needs)."""
    def __init__(self, img):
        self.img = img

    def __enter__(self):
        if MOUNT[0]:
            self.m = Mounted(self.img)
            self.root = self.m.__enter__()
        return self

    def __exit__(self, *exc):
        if MOUNT[0]:
            self.m.__exit__(*exc)
        return False

    def _fat(self):
        import struct
        d = open(self.img, "rb").read()
        bps, = struct.unpack_from("<H", d, 11)
        spc, rsv, nfat = d[13], struct.unpack_from("<H", d, 14)[0], d[16]
        fatsz, rootc = struct.unpack_from("<I", d, 36)[0], struct.unpack_from("<I", d, 44)[0]
        fat0, data0, csz = rsv * bps, (rsv + nfat * fatsz) * bps, spc * bps

        def chain(c):
            while 2 <= c < 0x0FFFFFF8:
                yield c
                c = struct.unpack_from("<I", d, fat0 + 4 * c)[0] & 0x0FFFFFFF

        def data(c, size=None):
            b = b"".join(d[data0 + (k - 2) * csz:data0 + (k - 1) * csz] for k in chain(c))
            return b if size is None else b[:size]

        def entries(c):
            raw = data(c)
            for i in range(0, len(raw), 32):
                e = raw[i:i + 32]
                if e[0] == 0:
                    break
                if e[0] == 0xE5 or e[11] == 0x0F or e[11] & 8:
                    continue
                stem, ext = e[:8].decode("latin-1").rstrip(), e[8:11].decode("latin-1").rstrip()
                name = stem + ("." + ext if ext else "")
                if name in (".", ".."):
                    continue
                first = struct.unpack_from("<H", e, 20)[0] << 16 | struct.unpack_from("<H", e, 26)[0]
                yield name, e[11], first, struct.unpack_from("<I", e, 28)[0]
        return rootc, entries, data

    def _find(self, rel):
        rootc, entries, data = self._fat()
        c, parts = rootc, rel.upper().split("/")
        for i, part in enumerate(parts):
            hit = [e for e in entries(c) if e[0] == part]
            if not hit:
                return None
            name, attr, first, size = hit[0]
            if i == len(parts) - 1:
                return (attr, first, size, entries, data)
            c = first
        return None

    def exists(self, rel):
        if MOUNT[0]:
            return os.path.exists(os.path.join(self.root, rel))
        return self._find(rel) is not None

    def read(self, rel):
        if MOUNT[0]:
            p = os.path.join(self.root, rel)
            return open(p, "rb").read() if os.path.exists(p) else None
        f = self._find(rel)
        return None if f is None or f[0] & 0x10 else f[4](f[1], f[2])

    def listdir(self, rel):
        if MOUNT[0]:
            return os.listdir(os.path.join(self.root, rel))
        f = self._find(rel)
        return [e[0] for e in f[3](f[1])] if f else []


FAILS = []



def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def run(work, img, mode):
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_printer",
                    os.path.join(RTL, "tb_printer.v"),
                    os.path.join(RTL, "sd_card_model.v"),
                    os.path.join(ROOT, "src", "sd", "sd_store.v"),
                    os.path.join(ROOT, "src", "sd", "sd_spi.v")], check=True)
    log = os.path.join(work, "sim%d.log" % mode)
    with open(log, "w") as f:
        subprocess.run(["vvp", "-n", vvp, "+mode=%d" % mode], cwd=work, stdout=f)
    out = open(log).read()
    print(out)
    if "RTL ALL PASSED" not in out:
        FAILS.append("the testbench, mode %d" % mode)


def main():
    work = tempfile.mkdtemp(prefix="printer_sim_")
    img = os.path.join(work, "card.img")

    print("=== a card with /PRINTS3 (and the CoCo 2's /PRINTS)")
    make_card(img, prints=True)
    run(work, img, 0)
    job1 = expand(b"".join(b"LINE %02d\r" % ln + (b"\n" if ln == 10 else b"")
                           for ln in range(40)))
    job2 = expand(bytes(0x0D if i % 61 == 60 else 0x41 + i % 26
                        for i in range(140000)))
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong"
          + ("" if fsck.returncode == 0 else ":\n" + fsck.stdout))
    with Card(img) as card:
        read = card.read
        names = sorted(card.listdir("PRINTS3"))
        print("  /PRINTS3:", " ".join(names))
        check(sorted(card.listdir("PRINTS")) == ["PRINT01.TXT"]
              and read("PRINTS/PRINT01.TXT") == COCO2_PRINT,
              "the CoCo 2's /PRINTS left as it was")
        check(read("PRINTS3/PRINT03.TXT") == OLD_PRINT, "PRINT03.TXT untouched")
        check(read("PRINTS3/PRINT04.TXT") == job1,
              "PRINT04.TXT is job 1, CR LF line ends, the program's own LF not doubled")
        p5, p6 = read("PRINTS3/PRINT05.TXT"), read("PRINTS3/PRINT06.TXT")
        check(p5 is not None and len(p5) == ONE_FILE and p5 == job2[:ONE_FILE],
              "PRINT05.TXT is the first 128 KB of job 2")
        check(p6 is not None and p6 == job2[ONE_FILE:],
              "PRINT06.TXT is the rest of it, %d bytes" % (len(job2) - ONE_FILE))
        check(names == ["PRINT03.TXT", "PRINT04.TXT", "PRINT05.TXT", "PRINT06.TXT"],
              "nothing else in /PRINTS3")
        d = read("DISKS/NEW00.DSK")
        check(d == b"\xff" * DSK, "NEW00.DSK, asked for during job 2, made after it")
        check(read("DISKS/GAMES.DSK") == BASE["DISKS/GAMES.DSK"], "GAMES.DSK untouched")
        if MOUNT[0]:
            check(all(read("HOLES/H%02d.BIN" % k) == bytes([k]) * (60 * 512)
                      for k in range(1, 12, 2)),
                  "the files between the holes are untouched")

    print("=== a card with only the CoCo 2's /PRINTS")
    make_card(img, prints=False)
    run(work, img, 1)
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong")
    with Card(img) as card:
        check(not card.exists("PRINTS3"), "and nothing was made")
        check(sorted(card.listdir("PRINTS")) == ["PRINT01.TXT"]
              and card.read("PRINTS/PRINT01.TXT") == COCO2_PRINT,
              "nothing printed into the CoCo 2's /PRINTS")

    print("PRINTER SIM " + ("ALL PASSED" if not FAILS else "FAILED: %d" % len(FAILS)))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
