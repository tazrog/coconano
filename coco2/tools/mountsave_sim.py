#!/usr/bin/env python3
"""Disks and the tape kept across HARD RESET and a power cycle, on the real RTL.

    python3 tools/mountsave_sim.py

Builds a FAT32 card (mkfs.vfat, then the files written into the image by
the small FAT32 writer below, so neither root nor udisks is needed) with a
COCO2.CFG on it, and runs sim/rtl/tb_mountsave.v -- sd_store.v against
sim/rtl/sd_card_model.v -- three times on the same image, each run a fresh
power-up with nothing carried over but the card:

  1  mount disks at the top of /DISKS and in a folder of it, a tape from a
     folder of /TAPES, eject one, HARD RESET: everything stays and reads
  2  power on again: the same drives and the tape come back, with names
  3  ZORK.DSK deleted on a PC and its clusters given to a file in another
     folder: that drive stays empty, the rest come back

Uses iverilog when it is installed, otherwise Verilator.
"""
import os
import shutil
import subprocess
import sys
import tempfile

import struct

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from subfolder_sim import games, zork, DSK  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")
SRCS = [os.path.join(RTL, "tb_mountsave.v"), os.path.join(RTL, "sd_card_model.v"),
        os.path.join(ROOT, "src", "sd", "sd_store.v"),
        os.path.join(ROOT, "src", "sd", "sd_spi.v")]

FILES = {
    "COCO2.CFG": b"CC2CFG01\x01\x00".ljust(512, b"\0"),
    "DISKS/GAMES.DSK": b"".join(games(s) for s in range(DSK // 256)),
    "DISKS/UTIL/ZORK.DSK": b"".join(zork(s) for s in range(DSK // 256)),
    "TAPES/BOUNCE.CAS": b"\x55" * 3000,
    "TAPES/SAVES/TAPE03.CAS": b"\x66" * 3000,
    "ROMS/DISK11.ROM": b"\x77" * 8192,
}


class Fat32:
    """Just enough FAT32 to put files and folders on a fresh mkfs.vfat image
    and delete one: 8.3 names, first free cluster first, FAT copies kept in
    step, FSInfo's free count marked unknown."""
    def __init__(self, img):
        self.f = open(img, "r+b")
        b = self.rd(0, 512)
        self.bps, self.spc = struct.unpack_from("<HB", b, 11)
        self.res, self.nfats = struct.unpack_from("<HB", b, 14)
        self.fatsz, = struct.unpack_from("<I", b, 36)
        self.root, = struct.unpack_from("<I", b, 44)
        self.fsinfo, = struct.unpack_from("<H", b, 48)
        self.csize = self.bps * self.spc
        self.data0 = (self.res + self.nfats * self.fatsz) * self.bps
        self.nclus = (os.path.getsize(img) - self.data0) // self.csize + 2
        self.fat = bytearray(self.rd(self.res * self.bps, self.fatsz * self.bps))

    def rd(self, off, n):
        self.f.seek(off)
        return self.f.read(n)

    def wr(self, off, data):
        self.f.seek(off)
        self.f.write(data)

    def get(self, c):
        return struct.unpack_from("<I", self.fat, c * 4)[0] & 0x0FFFFFFF

    def put(self, c, v):
        struct.pack_into("<I", self.fat, c * 4, v)

    def coff(self, c):
        return self.data0 + (c - 2) * self.csize

    def chain(self, c):
        out = []
        while 2 <= c < 0x0FFFFFF8:
            out.append(c)
            c = self.get(c)
        return out

    def alloc(self, n):
        free = [c for c in range(2, self.nclus) if self.get(c) == 0][:n]
        assert len(free) == n, "card full"
        for a, b in zip(free, free[1:] + [0x0FFFFFFF]):
            self.put(a, b)
        return free

    @staticmethod
    def name83(name):
        base, _, ext = name.upper().partition(".")
        return base.ljust(8).encode() + ext.ljust(3).encode()

    def entries(self, dirc):
        """(offset, 32 bytes) of every slot in a folder."""
        for c in self.chain(dirc):
            for i in range(0, self.csize, 32):
                yield self.coff(c) + i, self.rd(self.coff(c) + i, 32)

    def lookup(self, dirc, name):
        want = self.name83(name)
        for off, e in self.entries(dirc):
            if e[0] == 0:
                break
            if e[0] != 0xE5 and e[:11] == want:
                return off, e
        return None, None

    def add_entry(self, dirc, ent):
        for off, e in self.entries(dirc):
            if e[0] in (0, 0xE5):
                self.wr(off, ent)
                return
        last = self.chain(dirc)[-1]
        c = self.alloc(1)[0]
        self.put(last, c)
        self.wr(self.coff(c), bytes(self.csize))
        self.wr(self.coff(c), ent)

    @staticmethod
    def dirent(n83, attr, clus, size):
        return n83 + bytes([attr]) + bytes(8) + struct.pack("<H", clus >> 16) \
            + bytes(4) + struct.pack("<HI", clus & 0xFFFF, size)

    def folder(self, path):
        """The first cluster of a folder, made if it is not there."""
        c = self.root
        for part in [p for p in path.split("/") if p]:
            off, e = self.lookup(c, part)
            if e is None:
                n = self.alloc(1)[0]
                self.wr(self.coff(n), bytes(self.csize))
                self.wr(self.coff(n), self.dirent(b".          ", 0x10, n, 0)
                        + self.dirent(b"..         ", 0x10,
                                      0 if c == self.root else c, 0))
                self.add_entry(c, self.dirent(self.name83(part), 0x10, n, 0))
                c = n
            else:
                c = struct.unpack_from("<H", e, 20)[0] << 16 | struct.unpack_from("<H", e, 26)[0]
        return c

    def write(self, rel, data):
        d, _, name = rel.rpartition("/")
        dirc = self.folder(d)
        cl = self.alloc(max(1, -(-len(data) // self.csize)))
        for i, c in enumerate(cl):
            self.wr(self.coff(c), data[i * self.csize:(i + 1) * self.csize])
        self.add_entry(dirc, self.dirent(self.name83(name), 0x20, cl[0], len(data)))

    def delete(self, rel):
        d, _, name = rel.rpartition("/")
        off, e = self.lookup(self.folder(d), name)
        first = struct.unpack_from("<H", e, 20)[0] << 16 | struct.unpack_from("<H", e, 26)[0]
        for c in self.chain(first):
            self.put(c, 0)
        self.wr(off, b"\xE5")

    def close(self):
        for i in range(self.nfats):
            self.wr((self.res + i * self.fatsz) * self.bps, self.fat)
        self.wr(self.fsinfo * self.bps + 488, struct.pack("<II", 0xFFFFFFFF, 0xFFFFFFFF))
        self.f.close()


def make_card(img):
    with open(img, "wb") as f:
        f.truncate(40 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "1", "-n", "COCO2", img],
                   check=True, capture_output=True)
    fs = Fat32(img)
    for rel, data in FILES.items():
        fs.write(rel, data)
    fs.close()


def build(work):
    """A command that runs the testbench, with +phase=N appended."""
    if shutil.which("iverilog"):
        vvp = os.path.join(work, "tb.vvp")
        subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_mountsave", *SRCS],
                       check=True)
        return ["vvp", "-n", vvp]
    obj = os.path.join(work, "obj")
    subprocess.run(["verilator", "--binary", "--timing", "-Wno-fatal", "-Wno-lint",
                    "-Wno-style", "-Wno-TIMESCALEMOD", "--top-module", "tb_mountsave",
                    "-Mdir", obj, "-o", "tb", "-j", "0", *SRCS],
                   check=True, capture_output=True)
    return [os.path.join(obj, "tb")]


def main():
    work = tempfile.mkdtemp(prefix="mountsave_sim_")
    img = os.path.join(work, "card.img")
    make_card(img)
    run = build(work)
    failed = False
    for phase in (1, 2, 3):
        if phase == 3:
            fs = Fat32(img)
            fs.delete("DISKS/UTIL/ZORK.DSK")
            # the freed clusters go to a file somewhere else
            fs.write("DISKS/OTHER.DSK", b"\x99" * DSK)
            fs.close()
        sim = subprocess.run([*run, f"+phase={phase}"], cwd=work,
                             capture_output=True, text=True)
        print(sim.stdout)
        if "RTL ALL PASSED" not in sim.stdout:
            print(sim.stderr[-2000:])
            failed = True
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True, text=True)
    print(("  ok   " if fsck.returncode == 0 else "  FAIL ") + "fsck.vfat finds nothing wrong")
    failed |= fsck.returncode != 0
    if failed:
        print(f"FAILED (work left in {work})")
        sys.exit(1)
    shutil.rmtree(work)
    print("ALL PASSED")


if __name__ == "__main__":
    main()
