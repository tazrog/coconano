#!/usr/bin/env python3
"""The virtual printer on the real RTL, against a real FAT32 card image.

    python3 tools/printer_sim.py

Builds two cards with mkfs.vfat (loop-mounted through udisksctl, so no root)
and runs sim/rtl/tb_printer.v -- sd_store.v itself, talking SPI to
sim/rtl/sd_card_model.v -- against each:

  * one with /PRINTS (holding an old PRINT03.TXT) and its free space cut into
    holes too small for a job, so the hunt for a contiguous run has to skip
    them.  Two jobs are printed; the second is past 128 KB and has to carry
    on in a second file, with NEW BLANK DISK asked for in the middle of it.
  * one with no /PRINTS, where printing must go nowhere and never hold BASIC.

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


def make_card(img, prints):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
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
        if prints:
            put("PRINTS/PRINT03.TXT", OLD_PRINT)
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

    print("=== a card with /PRINTS")
    make_card(img, prints=True)
    run(work, img, 0)
    job1 = expand(b"".join(b"LINE %02d\r" % ln + (b"\n" if ln == 10 else b"")
                           for ln in range(40)))
    job2 = expand(bytes(0x0D if i % 61 == 60 else 0x41 + i % 26
                        for i in range(140000)))
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong"
          + ("" if fsck.returncode == 0 else ":\n" + fsck.stdout))
    with Mounted(img) as card:
        def read(rel):
            p = os.path.join(card, rel)
            return open(p, "rb").read() if os.path.exists(p) else None
        names = sorted(os.listdir(os.path.join(card, "PRINTS")))
        print("  /PRINTS:", " ".join(names))
        check(read("PRINTS/PRINT03.TXT") == OLD_PRINT, "PRINT03.TXT untouched")
        check(read("PRINTS/PRINT04.TXT") == job1,
              "PRINT04.TXT is job 1, CR LF line ends, the program's own LF not doubled")
        p5, p6 = read("PRINTS/PRINT05.TXT"), read("PRINTS/PRINT06.TXT")
        check(p5 is not None and len(p5) == ONE_FILE and p5 == job2[:ONE_FILE],
              "PRINT05.TXT is the first 128 KB of job 2")
        check(p6 is not None and p6 == job2[ONE_FILE:],
              "PRINT06.TXT is the rest of it, %d bytes" % (len(job2) - ONE_FILE))
        check(read("PRINTS/PRINT07.TXT") == b"SHORT\r\n",
              "PRINT07.TXT, printed with the menu on PRINTS, closed early and whole")
        check(names == ["PRINT03.TXT", "PRINT04.TXT", "PRINT05.TXT", "PRINT06.TXT",
                        "PRINT07.TXT"],
              "nothing else in /PRINTS")
        d = read("DISKS/NEW00.DSK")
        check(d == b"\xff" * DSK, "NEW00.DSK, asked for during job 2, made after it")
        check(read("DISKS/GAMES.DSK") == BASE["DISKS/GAMES.DSK"], "GAMES.DSK untouched")
        check(all(read("HOLES/H%02d.BIN" % k) == bytes([k]) * (60 * 512)
                  for k in range(1, 12, 2)),
              "the files between the holes are untouched")

    print("=== a card with no /PRINTS")
    make_card(img, prints=False)
    run(work, img, 1)
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong")
    with Mounted(img) as card:
        check(not os.path.exists(os.path.join(card, "PRINTS")), "and nothing was made")

    print("PRINTER SIM " + ("ALL PASSED" if not FAILS else "FAILED: %d" % len(FAILS)))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
