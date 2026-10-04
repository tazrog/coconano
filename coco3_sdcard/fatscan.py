#!/usr/bin/env python3
"""Read a FAT32 volume's directory the way the CoCo 3 FPGA does.

This is the one part of the SD card tool that needs raw access to the card,
so it is kept separate, imports nothing from the rest of the tool, and only
READS.  It is run through pkexec when the card's block device is not readable
by the user, and directly on a disk image in the tests.

    fatscan.py <device-or-image>

Prints JSON:

    {"fat32": true, "spc": 8, "entries": {"ROMS/HDBDOS.ROM": 1234, ...},
     "listing": [[dir, name, first_cluster, size, is_dir], ...],  # dir order
     "lfn": [...]}                        # clusters of dirs holding long names

where each number is the file's FIRST CLUSTER -- which is what COCO3.CFG
stores to remember the boot ROM, because it does not change when files are
added elsewhere on the card.  The root, its subdirectories and two levels
below them are listed, which is as deep as the FPGA menu goes, and a folder
appears in the listing itself (is_dir) because the menu lists it too.

Partition handling matches sd_store.v: if sector 0 starts with a jump
instruction it is a bare volume boot record, otherwise it is an MBR and the
first partition's start LBA is at byte 454.
"""

import json
import struct
import sys


def main(path):
    with open(path, "rb") as dev:
        s0 = dev.read(512)
        if len(s0) < 512:
            raise SystemExit("cannot read sector 0")
        base = 0
        if s0[0] not in (0xEB, 0xE9):
            base = struct.unpack_from("<I", s0, 454)[0] * 512
            dev.seek(base)
            s0 = dev.read(512)
        bps, spc, rsvd, nfats = struct.unpack_from("<HBHB", s0, 11)
        fat16_size = struct.unpack_from("<H", s0, 22)[0]
        fat_size = struct.unpack_from("<I", s0, 36)[0]
        root = struct.unpack_from("<I", s0, 44)[0]
        fat32 = (bps == 512 and spc != 0 and fat16_size == 0 and fat_size != 0
                 and s0[82:87] == b"FAT32")
        out = {"fat32": bool(fat32), "spc": spc, "entries": {}, "listing": [],
               "lfn": []}
        if not fat32:
            print(json.dumps(out))
            return

        fat_off = base + rsvd * bps
        data_off = base + (rsvd + nfats * fat_size) * bps
        csize = spc * bps

        def next_cluster(c):
            dev.seek(fat_off + c * 4)
            return struct.unpack("<I", dev.read(4))[0] & 0x0FFFFFFF

        def read_dir(first):
            """Yield (name, is_dir, first_cluster, size) for live 8.3 entries."""
            c, seen = first, 0
            while 2 <= c < 0x0FFFFFF8 and seen < 65536:
                dev.seek(data_off + (c - 2) * csize)
                data = dev.read(csize)
                for i in range(0, len(data), 32):
                    e = data[i:i + 32]
                    if e[0] == 0x00:
                        return
                    if e[0] != 0xE5 and (e[11] & 0x0F) == 0x0F:
                        out["lfn"].append(first)   # a long name in this directory
                    if e[0] == 0xE5 or (e[11] & 0x0F) == 0x0F or (e[11] & 0x08):
                        continue
                    stem = e[0:8].decode("latin-1").rstrip()
                    ext = e[8:11].decode("latin-1").rstrip()
                    name = stem + ("." + ext if ext else "")
                    clus = (struct.unpack_from("<H", e, 20)[0] << 16) | \
                        struct.unpack_from("<H", e, 26)[0]
                    size = struct.unpack_from("<I", e, 28)[0]
                    yield name, bool(e[11] & 0x10), clus, size
                c = next_cluster(c)
                seen += 1

        def walk(where, first, depth):
            for name, is_dir, clus, size in list(read_dir(first)):
                if name in (".", ".."):
                    continue
                full = where + "/" + name if where else name
                out["listing"].append([where, name, clus, size, is_dir])
                if is_dir:
                    if depth > 0:
                        walk(full, clus, depth - 1)
                else:
                    out["entries"][full] = clus

        walk("", root, 3)          # /CARTS, its folders, and theirs
        print(json.dumps(out))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: fatscan.py <device-or-image>")
    main(sys.argv[1])
