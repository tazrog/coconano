#!/usr/bin/env python3
"""The tape as a cassette, on the real RTL against a real FAT32 card image.

    python3 tools/tape_multi_sim.py

Builds a card with mkfs.vfat (loop-mounted through udisksctl, so no root) with
a blank tape, a game's tape and a COCO2.CFG, and runs sim/rtl/tb_tape.v:
sd_store.v and tape_player.v themselves, talking SPI to
sim/rtl/sd_card_model.v, which reads and writes the image.  The testbench
records two files on the blank, rewinds, plays into the second, waits longer
than the old auto-rewind, plays on, and records a third after the play head.
Then F8 (to past the last recording) twice, a file recorded after each.

Then the image is checked from outside: the three recordings where they
belong in TAPE01.CAS, each recording's last window padded with leader, and
fsck.vfat clean.  Last, the power-up after (+phase2): the remembered tape back
on the deck, rewound, and still recordable.
"""
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")
sys.path.insert(0, os.path.join(ROOT, "coco2_sdcard"))
import sdcore  # noqa: E402

BLANK = 256 * 1024
FILES = {
    "TAPES/BLANK0.CAS": bytes(BLANK),
    "TAPES/BLANK1.CAS": bytes(BLANK),
    "TAPES/GAME.CAS": bytes((i * 13 + 1) & 0xFF for i in range(1500)),
    "COCO2.CFG": sdcore.cfg_bytes(sdcore.Settings()),
}


def one():
    return bytes((0x10 + k) & 0xFF for k in range(100))


def two():
    return bytes((0x80 + k) & 0xFF for k in range(300))


def three():
    return bytes((0xC0 + k) & 0xFF for k in range(50))


def four():
    return bytes((0x40 + k) & 0xFF for k in range(60))


def five():
    return bytes((0xE0 + k) & 0xFF for k in range(20))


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


def make_card(img):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
    with Mounted(img) as card:
        for rel, data in FILES.items():
            p = os.path.join(card, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())


FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def tape_after_two():
    """TAPE01 once ONE and TWO are on it: each in whole windows, padded."""
    t = bytearray(BLANK)
    t[0:100] = one()
    t[100:256] = b"\x55" * 156
    t[256:556] = two()
    t[556:768] = b"\x55" * 212
    return t


def run(vvp, work, *args):
    sim = subprocess.run(["vvp", "-n", vvp, *args], cwd=work,
                         capture_output=True, text=True, timeout=3600)
    print(sim.stdout)
    if "RTL ALL PASSED" not in sim.stdout:
        FAILS.append("the testbench " + " ".join(args))
    return sim.stdout


def main():
    work = tempfile.mkdtemp(prefix="tape_multi_sim_")
    img = os.path.join(work, "card.img")
    make_card(img)
    with open(os.path.join(work, "tape_expect.hex"), "w") as f:
        f.write("\n".join(f"{b:02x}" for b in tape_after_two()[:4096]) + "\n")
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_tape",
                    os.path.join(RTL, "tb_tape.v"),
                    os.path.join(RTL, "sd_card_model.v"),
                    os.path.join(ROOT, "src", "sd", "sd_store.v"),
                    os.path.join(ROOT, "src", "sd", "sd_spi.v"),
                    os.path.join(ROOT, "src", "io", "tape_player.v")],
                   check=True)
    out = run(vvp, work)
    at3 = None
    for line in out.splitlines():
        if line.startswith("THREE_AT"):
            at3 = int(line.split()[1])

    print("the card afterwards")
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    check(fsck.returncode == 0, "fsck.vfat finds nothing wrong"
          + ("" if fsck.returncode == 0 else ":\n" + fsck.stdout))
    with Mounted(img) as card:
        names = os.listdir(os.path.join(card, "TAPES"))
        check("TAPE01.CAS" in names and "BLANK0.CAS" not in names,
              f"BLANK0.CAS is TAPE01.CAS now ({sorted(names)})")
        t = open(os.path.join(card, "TAPES", "TAPE01.CAS"), "rb").read() \
            if "TAPE01.CAS" in names else b""
    want = tape_after_two()
    check(len(t) == BLANK, "still the blank's 256 KB")
    check(t[0:256] == bytes((0x33 + k) & 0xFF for k in range(10)) + b"\x55" * 246,
          "the last CSAVE over ONE, at the start, padded with leader")
    if at3 is None:
        check(False, "the testbench said where THREE went")
    else:
        check(at3 % 256 == 0 and 256 < at3 < 768,
              f"THREE went in at {at3}, the window after the play head inside TWO")
        check(t[256:at3] == want[256:at3], "TWO up to there, as recorded")
        w3 = bytes(three()) + b"\x55" * 206
        check(t[at3:at3 + 256] == w3, "THREE, padded with leader")
        check(t[at3 + 256:768] == want[at3 + 256:768], "what was after it untouched")
        check(t[768:1024] == bytes(256), "F8 left a blank window after THREE")
        check(t[1024:1280] == four() + b"\x55" * 196, "FOUR after it, padded")
        check(t[1280:1536] == bytes(256), "the second F8 left another")
        check(t[1536:1792] == five() + b"\x55" * 236, "FIVE after that")
        check(t[1792:] == bytes(BLANK - 1792), "and blank tape beyond")

    print("the power-up after")
    run(vvp, work, "+phase2")

    shutil.rmtree(work, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
