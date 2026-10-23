"""rsdos.py -- Disk BASIC (RS-DOS) disk images, file by file: read one, and
merge the files the machine saved on a card's copy into a newer copy here.

The layout, as Disk Extended Color BASIC writes it: 35 tracks of 18 sectors
of 256 bytes (a 40-track image is the same disk with five more tracks DECB
never uses).  68 granules of 9 sectors, two a track, track 17 left out: it
holds the FAT (sector 2: one byte a granule, $FF free, 0-67 the next granule
of the file, $C0+n the last one with n of its sectors used) and the
directory (sectors 3-11: 32-byte entries, name 8, extension 3, type, ASCII
flag, first granule, bytes used in the last sector; $00 deleted, $FF the
end).

Only a disk that is all of that, exactly, is read: anything else (an OS-9
disk, a copy-protected one, a damaged one) is NotRSDOS, and is never
merged.

    merge(base, card, pc) -> Merged

`base` is the listing ({NAME.EXT: sha1 of its bytes}) of the disk as the two
sides last agreed on it, or None when that is not known.  Each file:

    the same on both                       kept
    changed only on the card               the card's        (the machine saved it)
    changed only here                      ours              (a newer program)
    new on the card                        added
    deleted on the card, unchanged here    deleted           (KILLed on the machine)
    changed on both                        a data or text file: the card's;
                                           a program: ours   (and a conflict)

With no base, a file that differs on the two sides is treated as changed on
both, and none is deleted.  The merged disk is built from OUR image, so
everything outside the files is ours; a file taken from the card goes back
into the granules ours used for it as far as they go, so a program that
reads its data file's sectors where they were still finds them."""

import hashlib

SEC = 256
SECS = 18
TRACKS = 35
DIR_TRACK = 17
GRANS = 68
GRAN_SECS = 9
SIZES = (TRACKS * SECS * SEC, 40 * SECS * SEC)        # 161280, 184320

TYPE_NAME = {0: "BASIC program", 1: "BASIC data", 2: "machine code", 3: "text"}
DATA_TYPES = (1, 3)


class NotRSDOS(ValueError):
    pass


def _off(track, sector):
    return (track * SECS + sector - 1) * SEC


FAT = _off(DIR_TRACK, 2)
DIR0, DIR1 = _off(DIR_TRACK, 3), _off(DIR_TRACK, 12)


def gran_sectors(g):
    """The (track, first sector) of granule g."""
    t = g // 2
    return t + (t >= DIR_TRACK), 1 + GRAN_SECS * (g & 1)


def sha1(b):
    return hashlib.sha1(bytes(b)).hexdigest()


class File:
    def __init__(self, entry, chain, data, slot):
        self.entry = bytes(entry)       # its 32-byte directory entry
        self.chain = chain              # its granules, in order
        self.data = data
        self.slot = slot                # where its entry is, in the image
        name = entry[:8].decode("latin-1").rstrip()
        ext = entry[8:11].decode("latin-1").rstrip()
        self.name = f"{name}.{ext}" if ext else name
        self.type = entry[11]
        self.ascii = entry[12] == 0xFF

    @property
    def is_data(self):
        return self.type in DATA_TYPES

    def what(self):
        return TYPE_NAME.get(self.type, f"type {self.type}") + (", ASCII" if self.ascii else "")


def read(img):
    """{NAME.EXT (upper): File} of a disk image, or NotRSDOS."""
    img = bytes(img)
    if len(img) not in SIZES:
        raise NotRSDOS(f"{len(img)} bytes is not a 35- or 40-track disk")
    fat = img[FAT:FAT + GRANS]
    for g, v in enumerate(fat):
        if not (v == 0xFF or v < GRANS or 0xC0 <= v <= 0xC0 + GRAN_SECS):
            raise NotRSDOS(f"granule {g}'s FAT entry ${v:02X} is not Disk BASIC's")
    used = {}
    out = {}
    for slot in range(DIR0, DIR1, 32):
        e = img[slot:slot + 32]
        if e[0] == 0xFF:
            break
        if e[0] == 0:
            continue
        if any(c < 0x20 or c > 0x7E for c in e[:11]):
            raise NotRSDOS("a directory entry that is not a file name")
        g, chain = e[13], []
        while True:
            if g >= GRANS or g in used or len(chain) >= GRANS:
                raise NotRSDOS("a file's granules do not chain as Disk BASIC's do")
            used[g] = slot
            chain.append(g)
            if fat[g] == 0xFF:
                raise NotRSDOS("a file runs into a free granule")
            if fat[g] >= 0xC0:
                break
            g = fat[g]
        nsec = fat[chain[-1]] - 0xC0
        last = int.from_bytes(e[14:16], "big")
        if nsec == 0 or last > SEC:
            raise NotRSDOS("a file's last granule does not say how much of it is used")
        data = bytearray()
        for i, g in enumerate(chain):
            t, s0 = gran_sectors(g)
            n = GRAN_SECS if i < len(chain) - 1 else nsec
            data += img[_off(t, s0):_off(t, s0) + n * SEC]
        del data[len(data) - SEC + last:]
        f = File(e, chain, bytes(data), slot)
        if f.name.upper() in out:
            raise NotRSDOS(f"{f.name} is in the directory twice")
        out[f.name.upper()] = f
    for g, v in enumerate(fat):
        if v != 0xFF and g not in used:
            raise NotRSDOS(f"granule {g} is taken but no file has it")
    return out


def listing(img):
    """{NAME.EXT: sha1 of its bytes, type} of a disk image, or None if it is
    not a Disk BASIC disk."""
    try:
        return {k: sha1(f.data) for k, f in read(img).items()}
    except NotRSDOS:
        return None


class Image:
    """A disk image being changed a file at a time."""

    def __init__(self, img):
        self.img = bytearray(img)
        self.files = read(self.img)

    def fat(self, g):
        return self.img[FAT + g]

    def set_fat(self, g, v):
        self.img[FAT + g] = v

    def free(self):
        """The free granules, nearest the directory track first, as Disk
        BASIC hands them out (it keeps the head's travel short)."""
        fr = [g for g in range(GRANS) if self.fat(g) == 0xFF]
        return sorted(fr, key=lambda g: (abs(gran_sectors(g)[0] - DIR_TRACK), g))

    def delete(self, key):
        f = self.files.pop(key)
        for g in f.chain:
            self.set_fat(g, 0xFF)
        self.img[f.slot] = 0
        return f

    def put(self, entry, data, reuse=()):
        """A file with the given directory entry (its first granule and last
        bytes are filled in), into the granules `reuse` first, then free ones."""
        nsec = max(1, -(-len(data) // SEC))
        ngran = -(-nsec // GRAN_SECS)
        pool = [g for g in reuse if self.fat(g) == 0xFF] + \
               [g for g in self.free() if g not in reuse]
        if ngran > len(pool):
            raise IOError("the disk is full")
        chain = pool[:ngran]
        for i, g in enumerate(chain):
            t, s0 = gran_sectors(g)
            part = data[i * GRAN_SECS * SEC:(i + 1) * GRAN_SECS * SEC]
            for k in range(0, max(len(part), 1), SEC):
                o = _off(t, s0 + k // SEC)
                self.img[o:o + SEC] = bytes(part[k:k + SEC]).ljust(SEC, b"\0")
            last_n = nsec - GRAN_SECS * (ngran - 1)
            self.set_fat(g, chain[i + 1] if i + 1 < ngran else 0xC0 + last_n)
        last = len(data) - SEC * (nsec - 1) if data else 0
        e = bytearray(entry)
        e[13] = chain[0]
        e[14:16] = last.to_bytes(2, "big")
        slot = None
        for o in range(DIR0, DIR1, 32):
            if self.img[o] in (0, 0xFF):
                slot = o
                break
        if slot is None:
            raise IOError("the directory is full")
        end = self.img[slot] == 0xFF
        self.img[slot:slot + 32] = e
        if end and slot + 32 < DIR1:
            self.img[slot + 32] = 0xFF          # the directory still ends after it
        f = File(e, chain, bytes(data), slot)
        self.files[f.name.upper()] = f
        return f


class Merged:
    def __init__(self):
        self.image = b""
        self.taken = []         # (file, why) from the card
        self.added = []         # files new on the card
        self.deleted = []       # files the machine deleted
        self.kept = []          # (file, why) ours kept though the card's differs
        self.conflicts = []     # files changed on both sides
        self.card_lost = False  # something on the card's copy is not in the result

    def changed(self):
        return bool(self.taken or self.added or self.deleted)

    def lines(self):
        out = [f"{n}: the card's ({why})" for n, why in self.taken]
        out += [f"{n}: new on the card, added" for n in self.added]
        out += [f"{n}: deleted on the machine, deleted" for n in self.deleted]
        out += [f"{n}: ours kept ({why})" for n, why in self.kept]
        return out


def merge(base, card_img, pc_img):
    """The disk here with what the machine saved on the card's copy in it
    (see the module's notes).  Raises NotRSDOS if either is not a Disk BASIC
    disk, IOError if the result does not fit on one."""
    card = read(card_img)
    ours = Image(pc_img)
    m = Merged()
    names = sorted(set(card) | set(ours.files))
    for k in names:
        c, p = card.get(k), ours.files.get(k)
        ch = sha1(c.data) if c else None
        ph = sha1(p.data) if p else None
        if ch == ph:
            continue
        b = base.get(k) if base is not None else None
        if base is not None and ch == b:
            continue                           # only ours changed: ours stays
        if base is not None and ph == b:
            # only the card's changed
            if c is None:
                ours.delete(k)
                m.deleted.append(p.name)
            elif p is None:
                ours.put(c.entry, c.data)
                m.added.append(c.name)
            else:
                old = ours.delete(k)
                ours.put(c.entry, c.data, reuse=old.chain)
                m.taken.append((c.name, "the machine saved it"))
            continue
        # changed on both sides, or nothing known about the base
        if c is None:
            continue                           # never delete on a guess
        if p is None:
            if base is not None and b is not None:
                # we deleted it here, the machine changed it: keep the card's
                m.conflicts.append(c.name)
            ours.put(c.entry, c.data)
            m.added.append(c.name)
            continue
        if base is not None:
            m.conflicts.append(c.name)
        if c.is_data:
            old = ours.delete(k)
            ours.put(c.entry, c.data, reuse=old.chain)
            m.taken.append((c.name, f"{c.what()}: the machine's saved data"))
        else:
            m.kept.append((p.name, f"{p.what()}: the newer program is ours"))
            m.card_lost = True
    m.image = bytes(ours.img)
    read(m.image)                              # what we wrote must read back
    return m
