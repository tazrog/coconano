#!/usr/bin/env python3
"""Run sd_store.v's rename against a real FAT32 image, byte for byte.

Renaming FILES from the menu is in the build from 260916.08a (folders are not
renamed, and the menu has no subfolders).  Keep this in step with sd_store.v:
G_START..G_NAME walk the entry's category folder, then the card's root, match
the entry by first cluster (files only), refuse a name another entry already
uses, and rewrite only the eight name bytes.

There is no Verilog simulator on this machine, so the rename was written and
shipped on static reasoning alone -- and it did not work.  This is the next
best thing: the same walk and the same write, transliterated from the RTL
(states G_START..G_NAME, the PH_REN parse, and the WM_DIR byte substitution)
and run against an image made by mkfs.vfat.  Anything it gets wrong here, the
RTL gets wrong on the card.

    python3 tools/rename_sim.py

Makes its own image, needs no root, and checks it afterwards with fsck.vfat.
"""

import os, struct, subprocess, sys, tempfile

SCRATCH = os.environ.get("SCRATCH", tempfile.gettempdir())


# --------------------------------------------------------------------------
# the volume, read the way sd_store's PH_MBR / PH_VBR do
# --------------------------------------------------------------------------
class Volume:
    def __init__(self, path):
        self.f = open(path, "r+b")
        sec0 = self.sec(0)
        # PH_MBR: a partition table entry at 446, or the VBR itself
        if sec0[510:512] == b"\x55\xaa" and sec0[450] != 0:
            self.part_lba = struct.unpack_from("<I", sec0, 454)[0]
        else:
            self.part_lba = 0
        v = self.sec(self.part_lba)
        self.spc      = v[13]
        self.reserved = struct.unpack_from("<H", v, 14)[0]
        self.nfats    = v[16]
        self.fat_size = struct.unpack_from("<I", v, 36)[0]
        self.root     = struct.unpack_from("<I", v, 44)[0]
        self.fat_begin = self.part_lba + self.reserved
        self.clust_begin = self.fat_begin + self.fat_size * self.nfats

    def sec(self, lba):
        self.f.seek(lba * 512)
        return self.f.read(512)

    def put(self, lba, data):
        assert len(data) == 512
        self.f.seek(lba * 512)
        self.f.write(data)

    def clust_lba(self, clust, sec_in_clust):
        return self.clust_begin + (clust - 2) * self.spc + sec_in_clust

    def next_clust(self, clust):
        # PH_FAT: the entry lives in fat_begin + clust>>7, at (clust&127)*4
        sec = self.sec(self.fat_begin + (clust >> 7))
        return struct.unpack_from("<I", sec, (clust & 127) * 4)[0] & 0x0FFFFFFF

    def close(self):
        self.f.close()


# --------------------------------------------------------------------------
# the scan, only as far as the rename needs it: the four folder clusters, and
# every entry's first cluster so an index can stand in for the menu's
# catalogue.  Same name tests as sd_store's hit_carts / accept_file.
# --------------------------------------------------------------------------
FOLDER = {0: (b"CARTS   ", b"CART    "), 1: (b"DISKS   ", b"DISK    "),
          2: (b"TAPES   ", b"TAPE    "), 3: (b"ROMS    ", b"ROM     ",
                                             b"COCO    ")}


def walk(vol, clust):
    """Every 32-byte entry of a directory, with the sector it came from."""
    while 2 <= clust < 0x0FFFFFF8:
        for s in range(vol.spc):
            lba = vol.clust_lba(clust, s)
            sec = vol.sec(lba)
            for off in range(0, 512, 32):
                yield lba, off, sec[off:off + 32]
        clust = vol.next_clust(clust)


def live(e):
    return e[0] not in (0x00, 0xE5) and (e[11] & 0x0F) != 0x0F


def folder_clust(vol, cat):
    for _, _, e in walk(vol, vol.root):
        if live(e) and (e[11] & 0x10) and e[0:8] in FOLDER[cat]:
            return struct.unpack_from("<H", e, 26)[0] | \
                   (struct.unpack_from("<H", e, 20)[0] << 16)
    return 0


def first_clust(e):
    return struct.unpack_from("<H", e, 26)[0] | \
           (struct.unpack_from("<H", e, 20)[0] << 16)


# --------------------------------------------------------------------------
# G_START .. G_NAME, and the WM_DIR write
# --------------------------------------------------------------------------
def ren_name_ch(keys, i):
    """The RTL's function: a matrix position as a character."""
    c = keys[i]
    if c == 0:
        return 0x20
    return 0x40 + c if c <= 26 else 0x10 + c


def rename(vol, cat, fold_clust, target_clust, isdir, keys):
    """Returns (ok, why) -- why 0 = name in use, 1 = not found."""
    name = bytes(ren_name_ch(keys, i) for i in range(8))
    found = None
    dup = False
    for root_pass in (False, True):
        start = fold_clust if not root_pass else vol.root
        if start < 2:
            continue
        for lba, off, e in walk(vol, start):
            # PH_REN's streaming name comparison, bytes 0..7
            nmatch = e[0:8] == name
            if not live(e):
                continue
            if found is None and bool(e[11] & 0x10) == isdir \
                    and first_clust(e) == target_clust:
                found = (lba, off)
            if nmatch and first_clust(e) != target_clust:
                dup = True
        if found is not None:
            break
    if found is None:
        return False, 1
    if dup:
        return False, 0
    # WM_DIR with ren_nameonly: bytes 0..7 of the entry, nothing else
    lba, off = found
    sec = bytearray(vol.sec(lba))
    sec[off:off + 8] = name
    vol.put(lba, bytes(sec))
    return True, 0


# --------------------------------------------------------------------------
# a card to try it on
# --------------------------------------------------------------------------
def keys_for(text):
    """A typed name as eight matrix positions, as menu.v's editor stores it."""
    out = []
    for ch in text.upper():
        if "A" <= ch <= "Z":
            out.append(ord(ch) - 0x40)
        elif "0" <= ch <= "9":
            out.append(ord(ch) - 0x10)
        else:
            raise ValueError(ch)
    return (out + [0] * 8)[:8]


def make_card(path, mb=32):
    with open(path, "wb") as f:
        f.truncate(mb * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-n", "COCO2", path],
                   check=True, capture_output=True)
    out = subprocess.run(["udisksctl", "loop-setup", "-f", path,
                          "--no-user-interaction"], check=True,
                         capture_output=True, text=True).stdout
    loop = out.strip().split(" as ")[1].rstrip(".")
    mnt = subprocess.run(["udisksctl", "mount", "-b", loop,
                          "--no-user-interaction"], check=True,
                         capture_output=True, text=True).stdout
    card = mnt.strip().split(" at ", 1)[1].rstrip(".")
    try:
        os.makedirs(os.path.join(card, "CARTS"), exist_ok=True)
        os.makedirs(os.path.join(card, "CARTS", "ARCADE"), exist_ok=True)
        os.makedirs(os.path.join(card, "TAPES"), exist_ok=True)
        for name, data in (("CARTS/GALAGA.CCC", b"g" * 8192),
                           ("CARTS/DONKEY.CCC", b"d" * 8192),
                           ("CARTS/ARCADE/DIGDUG.CCC", b"x" * 8192),
                           ("TAPES/BLANK0.CAS", bytes(256 * 1024)),
                           ("LOOSE.CCC", b"l" * 8192)):
            with open(os.path.join(card, name), "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
    finally:
        subprocess.run(["udisksctl", "unmount", "-b", loop,
                        "--no-user-interaction"], capture_output=True)
        subprocess.run(["udisksctl", "loop-delete", "-b", loop,
                        "--no-user-interaction"], capture_output=True)
    return path


def entry_of(vol, clust, want):
    for _, _, e in walk(vol, clust):
        if live(e) and e[0:11] == want:
            return e
    return None


FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def main():
    img = os.path.join(SCRATCH, "rename_sim.img")
    make_card(img)
    vol = Volume(img)
    carts = folder_clust(vol, 0)
    tapes = folder_clust(vol, 2)
    check(carts >= 2 and tapes >= 2, f"found /CARTS at cluster {carts}")

    # --- a file in the folder --------------------------------------------
    e = entry_of(vol, carts, b"GALAGA  CCC")
    ok, why = rename(vol, 0, carts, first_clust(e), False, keys_for("DUNGEON"))
    check(ok, "renamed GALAGA.CCC")
    got = entry_of(vol, carts, b"DUNGEON CCC")
    check(got is not None, "the new name is in /CARTS")
    if got:
        check(got[11] == e[11], "the attribute byte is unchanged")
        check(got[26:28] == e[26:28] and got[20:22] == e[20:22],
              "the first cluster is unchanged")
        check(got[28:32] == e[28:32], "the size is unchanged")
        check(bytes(got[8:11]) == b"CCC", "the extension is unchanged")

    # --- a folder is not a file: the match is files only (!dattr[4]) -----
    d = entry_of(vol, carts, b"ARCADE     ")
    ok, why = rename(vol, 0, carts, first_clust(d), False, keys_for("GAMES"))
    check(not ok and why == 1, "a folder is never matched, so never renamed")
    check(entry_of(vol, carts, b"ARCADE     ") is not None, "ARCADE untouched")

    # --- the same name again is not a duplicate of itself ----------------
    e3 = entry_of(vol, carts, b"DUNGEON CCC")
    ok, why = rename(vol, 0, carts, first_clust(e3), False, keys_for("DUNGEON"))
    check(ok, "renaming to its own name is allowed")

    # --- a name already in use -------------------------------------------
    e2 = entry_of(vol, carts, b"DONKEY  CCC")
    ok, why = rename(vol, 0, carts, first_clust(e2), False, keys_for("DUNGEON"))
    check(not ok and why == 0, "refuses a name that is already used")
    check(entry_of(vol, carts, b"DONKEY  CCC") is not None,
          "and leaves the entry alone")

    # --- a cartridge loose in the card's root ----------------------------
    r = entry_of(vol, vol.root, b"LOOSE   CCC")
    ok, why = rename(vol, 0, carts, first_clust(r), False, keys_for("FOUNDIT"))
    check(ok, "a cartridge in the root is renamed too (the root fallback)")
    check(entry_of(vol, vol.root, b"FOUNDIT CCC") is not None,
          "the root entry carries the new name")

    # --- a short name pads with spaces -----------------------------------
    t = entry_of(vol, tapes, b"BLANK0  CAS")
    ok, why = rename(vol, 2, tapes, first_clust(t), False, keys_for("TWO"))
    check(ok, "renamed a tape")
    check(entry_of(vol, tapes, b"TWO     CAS") is not None,
          "a short name is padded with spaces, not left ragged")

    # --- something not on the card at all --------------------------------
    ok, why = rename(vol, 0, carts, 0x0FFFFF0, False, keys_for("NOPE"))
    check(not ok and why == 1, "reports not-found for an entry that is gone")

    vol.close()
    fsck = subprocess.run(["fsck.vfat", "-n", img], capture_output=True,
                          text=True)
    check(fsck.returncode == 0,
          "fsck.vfat is happy with the volume afterwards")
    if fsck.returncode != 0:
        print(fsck.stdout, fsck.stderr)
    os.unlink(img)
    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
