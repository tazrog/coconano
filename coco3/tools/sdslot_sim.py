#!/usr/bin/env python3
"""Two SD sockets: does sd_store find the card wherever it is?

Runs sim/rtl/tb_sdslot.v (the real sd_store.v, steered between the Tang
Nano's own slot and the carrier board's the way coco3_top.v does it) against
two blank FAT32 images, four ways:

  card in the Nano's slot only   -> ready on slot 0, header socket never clocked
  card in the header slot only   -> ready on slot 1 (after slot 0 gives up)
  a card in both                 -> ready on slot 0, header socket never clocked
  no card at all                 -> ST_ERR, as before

Needs iverilog and mkfs.vfat; no root.
"""
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = [os.path.join(ROOT, p) for p in (
    "sim/rtl/tb_sdslot.v", "sim/rtl/sd_card_model.v",
    "src/sd/sd_store.v", "src/sd/sd_spi.v")]

fails = 0


def check(cond, what):
    global fails
    print(("ok   " if cond else "FAIL ") + what)
    if not cond:
        fails += 1


def card(path):
    with open(path, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", path],
                   check=True, capture_output=True)


def main():
    with tempfile.TemporaryDirectory() as work:
        vvp = os.path.join(work, "tb.vvp")
        subprocess.run(["iverilog", "-g2012", "-s", "tb_sdslot", "-o", vvp,
                        "-I", os.path.join(ROOT, "src", "sd"), *SRC], check=True)
        card(os.path.join(work, "card_a.img"))
        card(os.path.join(work, "card_b.img"))

        def run(*args):
            out = subprocess.run(["vvp", "-n", vvp, *args], cwd=work,
                                 capture_output=True, text=True, check=True).stdout
            r = [l for l in out.splitlines() if l.startswith("RESULT")]
            t = [l for l in out.splitlines() if l.startswith("TIME_MS")]
            if not r:
                print(out)
                return None
            st, err, slot, ea, eb = map(int, r[0].split()[1:])
            print(f"     {' '.join(args) or '(no card)'}: status {st} err {err} "
                  f"slot {slot}, clocks A {ea} B {eb}, {t[0].split()[1]} ms")
            return st, err, slot, ea, eb

        r = run("+a=1")
        check(r and r[0] == 10 and r[2] == 0 and r[4] == 0,
              "Nano slot only: ready on slot 0, header socket untouched")
        r = run("+b=1")
        check(r and r[0] == 10 and r[2] == 1,
              "header slot only: ready on slot 1")
        r = run("+a=1", "+b=1")
        check(r and r[0] == 10 and r[2] == 0 and r[4] == 0,
              "both: the Nano's slot wins, header socket untouched")
        r = run()
        check(r and r[0] == 15, "no card: ST_ERR")

    print("PASS" if not fails else f"{fails} FAILED")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
