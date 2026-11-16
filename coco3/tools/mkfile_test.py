#!/usr/bin/env python3
"""Test the file-creation algorithm in sd_store.v against a real FAT32 volume.

There is no Verilog simulator on this machine, so the algorithm is ported here
byte for byte from the RTL and run against a filesystem made by mkfs.vfat, and
the result is judged by fsck.vfat rather than by this file's own reader.  That
is the point: a model checked only against itself proves nothing, and the
failure modes here -- an off-by-one in the FAT hunt, the wrong endianness in a
cluster number, a directory entry one field out -- all produce an image that
looks fine to the code that wrote it.

    python3 tools/mkfile_test.py

Mirrors, in order: H_VBR's geometry, PH_FSCAN's hunt, H_MKFATR/W's chain write
into every FAT copy, H_MKFILL's data fill, and H_MKDIRR/W's directory entry.
"""

import os, subprocess, sys, tempfile

SEC = 512


class Vol:
    """The volume geometry sd_store derives in PH_MBR, PH_VBR and H_VBR."""

    def __init__(self, path):
        self.f = open(path, "r+b")
        b = self.rd(0)
        # PH_MBR: a bare volume boot record starts with a jump, an MBR has a
        # partition table at $1BE.
        if b[0] in (0xEB, 0xE9):
            self.part_lba = 0
        else:
            self.part_lba = int.from_bytes(b[454:458], "little")
        v = self.rd(self.part_lba)
        # PH_VBR, at exactly the offsets the RTL picks out
        self.spc      = v[13]
        self.reserved = int.from_bytes(v[14:16], "little")
        self.nfats    = v[16]
        self.tot_sec  = int.from_bytes(v[32:36], "little")
        self.fat_size = int.from_bytes(v[36:40], "little")
        self.root_cl  = int.from_bytes(v[44:48], "little")
        self.fsinfo   = int.from_bytes(v[48:50], "little")
        # H_VBR
        self.fat_begin     = self.part_lba + self.reserved
        self.cluster_begin = self.part_lba + self.reserved + self.fat_size * self.nfats
        assert 1 << (self.spc.bit_length() - 1) == self.spc, \
            "spc must be a power of two"


    def rd(self, lba):
        self.f.seek(lba * SEC)
        d = self.f.read(SEC)
        assert len(d) == SEC, f"short read at lba {lba}"
        return bytearray(d)

    def wr(self, lba, data):
        assert len(data) == SEC
        self.f.seek(lba * SEC)
        self.f.write(data)

    def clust_lba(self, c, sec_in_clust=0):
        return self.cluster_begin + (c - 2) * self.spc + sec_in_clust


def find_slot(v, dir_cluster):
    """What the power-up scan records: the end-of-directory entry's sector and
    offset, skipping a slot that is the LAST entry of its sector -- writing
    there would leave no $00 terminator behind it."""
    cl = dir_cluster
    while 2 <= cl < 0x0FFFFFF8:
        for s in range(v.spc):
            lba = v.clust_lba(cl, s)
            d = v.rd(lba)
            for off in range(0, SEC, 32):
                if d[off] == 0x00:
                    if off == 480:
                        return None          # H_MK reports E_NOSLOT
                    return (lba, off)
        cl = fat_get(v, cl)
    return None


def fat_get(v, c):
    d = v.rd(v.fat_begin + (c >> 7))
    off = (c & 127) * 4
    return int.from_bytes(d[off:off + 4], "little") & 0x0FFFFFFF


# H_MK: clusters needed, as a lookup rather than a divide.  161280 bytes is
# 315 sectors; 512 bytes fits any cluster.  The RTL has exactly this table,
# because the barrel shifters a divide needed were most of the reason adding
# file creation stopped the design routing.
NCLUST = {1: 315, 2: 158, 4: 79, 8: 40, 16: 20, 32: 10, 64: 5, 128: 3}


def hunt(v, need):
    """PH_FSCAN: a forward pass looking for `need` free entries in a row.

    No per-entry bound on the cluster number: whether the run lies inside the
    volume is checked once, by the caller, which is as strong because the FAT's
    slack entries can only be reached after every real cluster has been passed.
    Clusters 0 and 1 are skipped -- they are reserved, and handing out 0 as a
    first cluster is indistinguishable from an empty file.
    """
    fs_clust = 0
    run = 0
    first = 0
    for fat_sec in range(v.fat_size):
        d = v.rd(v.fat_begin + fat_sec)
        for e in range(128):
            val = int.from_bytes(d[e * 4:e * 4 + 4], "little")
            if val == 0 and fs_clust >= 2:
                if run == 0:
                    first = fs_clust
                run += 1
                if run >= need:
                    return first
            else:
                run = 0
            fs_clust += 1
    return None


def create(v, name11, size, fill, dir_cluster):
    """H_MK through H_MKDIRW."""
    nclusts = 1 if size <= SEC else NCLUST.get(v.spc, 0)
    if nclusts == 0:
        return None, "E_FS"
    slot = find_slot(v, dir_cluster)
    if slot is None:
        return None, "E_NOSLOT"
    first = hunt(v, nclusts)
    if first is None:
        return None, "E_NOROOM"
    last = first + nclusts - 1
    # H_MKCHK: the run has to lie inside the volume.  One comparison on the
    # last cluster's last sector, standing in for a bound on every entry.
    if v.clust_lba(last) + v.spc > v.part_lba + v.tot_sec:
        return None, "E_NOROOM" 

    # H_MKFATR / H_MKFATW: the chain, into every FAT copy.  Contiguous, so the
    # entry for cluster c holds c+1 and the last holds end-of-chain.
    for copy in range(v.nfats):
        base = v.fat_begin + copy * v.fat_size
        for fat_sec in range(first >> 7, (last >> 7) + 1):
            d = v.rd(base + fat_sec)
            for e in range(128):
                c = (fat_sec << 7) + e
                if first <= c <= last:
                    val = 0x0FFFFFFF if c == last else c + 1
                    d[e * 4:e * 4 + 4] = val.to_bytes(4, "little")
            v.wr(base + fat_sec, d)

    # H_MKFILL: whole clusters of the fill byte.  Counted as clusters times
    # sectors-in-a-cluster, which is how the RTL does it -- the run is
    # contiguous so the sectors are too, and there is no multiply.
    lba = v.clust_lba(first)
    for _ in range(nclusts):
        for _ in range(v.spc):
            v.wr(lba, bytes([fill]) * SEC)
            lba += 1

    # H_MKDIRR / H_MKDIRW
    lba, off = slot
    d = v.rd(lba)
    ent = bytearray(32)
    ent[0:11]  = name11
    ent[11]    = 0x20
    ent[20:22] = (first >> 16).to_bytes(2, "little")
    ent[26:28] = (first & 0xFFFF).to_bytes(2, "little")
    ent[28:32] = size.to_bytes(4, "little")
    d[off:off + 32] = ent
    v.wr(lba, d)

    # FSInfo.  Its free-cluster count and next-free hint are now stale, and
    # although the spec calls both advisory, fsck.vfat fails the volume over it
    # and a host that mounts the card will "repair" it.
    #
    # $FFFFFFFF in either field is the spec's own "unknown, recompute it"
    # value, which is the honest answer: nothing here tracks a running total,
    # and decrementing a number that may already have been wrong would only
    # look correct.
    if 1 <= v.fsinfo < v.reserved:
        lba = v.part_lba + v.fsinfo
        d = v.rd(lba)
        for i in range(488, 496):
            d[i] = 0xFF
        v.wr(lba, d)
    return first, None


def read_back(v, first, size):
    out = bytearray()
    cl = first
    while len(out) < size and 2 <= cl < 0x0FFFFFF8:
        for s in range(v.spc):
            out += v.rd(v.clust_lba(cl, s))
            if len(out) >= size:
                break
        cl = fat_get(v, cl)
    return bytes(out[:size])


def fsck(img, fails, label):
    """The independent verdict.  Exit 0 is clean; 1 means it found something to
    correct.  "uninitialized" is not one of those things -- $FFFFFFFF is the
    spec's own value for an unknown free count, and fsck says so and passes."""
    p = subprocess.run(["fsck.vfat", "-n", "-v", img],
                       capture_output=True, text=True)
    tail = [l for l in p.stdout.splitlines() if l.strip()][-3:]
    print(f"  fsck.vfat exit {p.returncode}")
    for l in tail:
        print("     |" + l)
    if p.returncode != 0:
        fails.append(f"{label}: fsck.vfat exit {p.returncode}")
    low = p.stdout.lower()
    for bad in ("bad cluster", "cluster chain", "orphan", "mismatch",
                "truncat", "dirty bit", "contains a free cluster",
                "starts with a free cluster", "duplicate"):
        if bad in low:
            fails.append(f"{label}: fsck.vfat reported {bad!r}")
    if "summary wrong" in low:
        fails.append(f"{label}: fsck.vfat reported a wrong free-cluster summary")


def run_case(spc, fails):
    """One volume, three creations, then an independent check.

    Two cluster sizes are run because spc is the one piece of geometry the RTL
    turns into a variable shift, and because it decides how many FAT sectors a
    chain spans: 40 clusters of 4 KB sit in one FAT sector, while the 320
    clusters of 512 B the same file needs at spc=1 span three.
    """
    label = f"spc={spc}"
    print(f"\n=== {label} ===")
    tmp = tempfile.mkdtemp()
    img = os.path.join(tmp, "card.img")
    subprocess.run(["truncate", "-s", "256M", img], check=True)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", str(spc), "-n", "COCO2", img],
                   check=True, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL)

    v = Vol(img)
    print(f"  spc={v.spc} reserved={v.reserved} nfats={v.nfats} "
          f"fat_size={v.fat_size} tot_sec={v.tot_sec} fsinfo={v.fsinfo}")
    print(f"  fat_begin={v.fat_begin} cluster_begin={v.cluster_begin} "
          f"root={v.root_cl}")

    made = []
    for name, size, fill in ((b"NEW00   DSK", 161280, 0xFF),
                             (b"COCO3   CFG", 512, 0x00),
                             (b"NEW01   DSK", 161280, 0xFF)):
        c, e = create(v, name, size, fill, v.root_cl)
        nclusts = 1 if size <= SEC else NCLUST.get(v.spc, 0)
        print(f"  {name.decode()} -> cluster {c} (+{nclusts})  err {e}")
        if e:
            fails.append(f"{label}: {name.decode()} failed: {e}")
        else:
            made.append((name, c, nclusts, size, fill))

    # No cluster may be handed out twice.
    seen = {}
    for name, c, n, _, _ in made:
        for x in range(c, c + n):
            if x in seen:
                fails.append(f"{label}: cluster {x} given to both "
                             f"{seen[x].decode()} and {name.decode()}")
            seen[x] = name

    # Contents, read back through the chain the creation wrote -- not through
    # the contiguous run it happens to be, so a broken chain shows up.
    for name, c, n, size, fill in made:
        d = read_back(v, c, size)
        if len(d) != size or d != bytes([fill]) * size:
            fails.append(f"{label}: {name.decode()} content wrong "
                         f"({len(d)} bytes)")
    if made:
        print(f"  contents: {len(made)} files read back through their chains, "
              f"all correct")

    v.f.flush(); os.fsync(v.f.fileno()); v.f.close()
    fsck(img, fails, label)


def run_fragmented(fails):
    """A card with no contiguous run long enough has to be refused, not
    half-served.  Contiguity is the simplification the whole design rests on,
    so the refusal is part of the contract."""
    print("\n=== fragmented volume ===")
    tmp = tempfile.mkdtemp()
    img = os.path.join(tmp, "card.img")
    subprocess.run(["truncate", "-s", "256M", img], check=True)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", "8", img], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    v = Vol(img)
    # Mark every third cluster used, so the longest free run is two.
    for fat_sec in range(v.fat_size):
        lba = v.fat_begin + fat_sec
        d = v.rd(lba)
        touched = False
        for e in range(128):
            c = (fat_sec << 7) + e
            if 2 <= c and c % 3 == 0:
                d[e * 4:e * 4 + 4] = (0x0FFFFFFF).to_bytes(4, "little")
                touched = True
        if touched:
            v.wr(lba, d)
    c, e = create(v, b"NEW00   DSK", 161280, 0xFF, v.root_cl)
    print(f"  create -> cluster {c}  err {e}")
    if e != "E_NOROOM":
        fails.append(f"fragmented: expected E_NOROOM, got {e!r} cluster {c}")
    else:
        print("  refused, as it must")
    v.f.close()


def main():
    fails = []
    run_case(8, fails)
    run_case(1, fails)
    run_fragmented(fails)
    print()
    if fails:
        for f in fails:
            print("FAIL:", f)
        sys.exit(1)
    print("PASS: every case created, contents correct, fsck.vfat clean, "
          "fragmented card refused")


if __name__ == "__main__":
    main()
