#!/usr/bin/env python3
"""A FAT32 card image with files in it, without mounting anything.

    from fatimg import make_image, read_file
    make_image("card.img", {"DISKS/GAMES/ZORK.DSK": data, ...})

mkfs.vfat makes the file system; this writes the folders and files into it
directly: 8.3 names in capitals, every file and folder in consecutive
clusters, both FATs, FSInfo's free count and next free cluster.  It is for the simulations (tools/*_sim.py) on a machine where
udisksctl cannot loop-mount an image (no polkit agent, as in a script).
read_file() reads one back, by path, for the checks afterwards.
"""
import struct
import subprocess


class Fat32:
    def __init__(self, path):
        self.f = open(path, "r+b")
        bs = self.read(0, 512)
        self.bps = struct.unpack_from("<H", bs, 11)[0]
        self.spc = bs[13]
        rsvd = struct.unpack_from("<H", bs, 14)[0]
        self.nfats = bs[16]
        self.fatsz = struct.unpack_from("<I", bs, 36)[0]
        self.root = struct.unpack_from("<I", bs, 44)[0]
        self.fsinfo = struct.unpack_from("<H", bs, 48)[0]
        self.fat0 = rsvd * self.bps
        self.data0 = (rsvd + self.nfats * self.fatsz) * self.bps
        self.csize = self.spc * self.bps
        tot = struct.unpack_from("<I", bs, 32)[0] or struct.unpack_from("<H", bs, 19)[0]
        self.nclust = (tot * self.bps - self.data0) // self.csize
        self.next_free = self.root + 1

    def read(self, off, n):
        self.f.seek(off)
        return self.f.read(n)

    def write(self, off, b):
        self.f.seek(off)
        self.f.write(b)

    def coff(self, c):
        return self.data0 + (c - 2) * self.csize

    def fat_get(self, c):
        return struct.unpack("<I", self.read(self.fat0 + 4 * c, 4))[0] & 0x0FFFFFFF

    def fat_set(self, c, v):
        for k in range(self.nfats):
            self.write(self.fat0 + k * self.fatsz * self.bps + 4 * c, struct.pack("<I", v))

    def alloc(self, n):
        """n consecutive clusters, chained; the first one."""
        n = max(n, 1)
        first = self.next_free
        for i in range(n):
            self.fat_set(first + i, 0x0FFFFFFF if i == n - 1 else first + i + 1)
        self.next_free += n
        return first

    def chain(self, c):
        out = []
        while 2 <= c < 0x0FFFFFF8:
            out.append(c)
            c = self.fat_get(c)
        return out

    @staticmethod
    def name83(name):
        base, _, ext = name.upper().partition(".")
        return (base[:8].ljust(8) + ext[:3].ljust(3)).encode("ascii")

    def entries(self, dclust):
        for c in self.chain(dclust):
            blk = self.read(self.coff(c), self.csize)
            for i in range(0, self.csize, 32):
                yield c, i, blk[i:i + 32]

    def find(self, dclust, name):
        want = self.name83(name)
        for _, _, e in self.entries(dclust):
            if e[0] == 0:
                return None
            if e[0] != 0xE5 and e[11] != 0x0F and e[:11] == want:
                return e
        return None

    def add_entry(self, dclust, name, attr, clust, size):
        ent = self.name83(name) + bytes([attr]) + bytes(8) \
            + struct.pack("<H", clust >> 16) + bytes(4) \
            + struct.pack("<HI", clust & 0xFFFF, size)
        for c, i, e in self.entries(dclust):
            if e[0] in (0, 0xE5):
                self.write(self.coff(c) + i, ent)
                return
        raise RuntimeError("directory full (one cluster per folder here)")

    def mkdir(self, parent, name):
        e = self.find(parent, name)
        if e:
            return (struct.unpack_from("<H", e, 20)[0] << 16) | struct.unpack_from("<H", e, 26)[0]
        c = self.alloc(1)
        self.write(self.coff(c), bytes(self.csize))
        dot = lambda n, cl: n.ljust(11).encode() + b"\x10" + bytes(8) \
            + struct.pack("<H", cl >> 16) + bytes(4) + struct.pack("<HI", cl & 0xFFFF, 0)
        self.write(self.coff(c), dot(".", c) + dot("..", 0 if parent == self.root else parent))
        self.add_entry(parent, name, 0x10, c, 0)
        return c

    def put(self, path, data):
        parts = path.strip("/").split("/")
        d = self.root
        for p in parts[:-1]:
            d = self.mkdir(d, p)
        n = (len(data) + self.csize - 1) // self.csize
        c = self.alloc(n) if data else 0
        if data:
            self.write(self.coff(c), data + bytes(n * self.csize - len(data)))
        self.add_entry(d, parts[-1], 0x20, c, len(data))
        return c

    def lookup(self, path):
        d = self.root
        e = None
        for p in path.strip("/").split("/"):
            e = self.find(d, p)
            if e is None:
                return None
            d = (struct.unpack_from("<H", e, 20)[0] << 16) | struct.unpack_from("<H", e, 26)[0]
        return e, d

    def close(self):
        # FSInfo: the free count and where the next free cluster is
        off = self.fsinfo * self.bps
        used = self.next_free - 2
        self.write(off + 488, struct.pack("<II", self.nclust - used, self.next_free))
        self.f.close()


def make_image(img, files, size_mb=40, label="COCO2", spc=1):
    """spc: sectors a cluster (a real card's is 8-64; FAT32 needs 65525
    clusters, so a bigger one wants a bigger, sparse, image)"""
    with open(img, "wb") as f:
        f.truncate(size_mb * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-s", str(spc), "-n", label, img],
                   check=True, capture_output=True)
    fs = Fat32(img)
    # folders first, in the order they appear, so listings come out that way
    for rel in files:
        parts = rel.strip("/").split("/")
        d = fs.root
        for p in parts[:-1]:
            d = fs.mkdir(d, p)
    clusters = {}
    for rel, data in files.items():
        if rel.endswith("/"):
            continue
        clusters[rel] = fs.put(rel, data)
    fs.close()
    return clusters


def read_file(img, path):
    fs = Fat32(img)
    try:
        r = fs.lookup(path)
        if r is None:
            return None
        e, c = r
        size = struct.unpack_from("<I", e, 28)[0]
        out = b"".join(fs.read(fs.coff(k), fs.csize) for k in fs.chain(c))
        return out[:size]
    finally:
        fs.f.close()


def exists(img, path):
    fs = Fat32(img)
    try:
        return fs.lookup(path) is not None
    finally:
        fs.f.close()
