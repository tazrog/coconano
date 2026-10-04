#!/usr/bin/env python3
"""Build a NitrOS-9 boot floppy the CoCo2 Nano's disk controller can boot.

    python3 tools/nitros9_floppy.py <NitrOS-9 SDC image> <out.dsk>

The NitrOS-9 image made for the CoCo SDC cartridge (NOSSDC.dsk) boots as far
as its title screen here and stops: its Boot module is boot_sdc, which puts a
CoCo SDC into command mode (`LDA #$43 / STA $FF40`) and loads the system
through the SDC's own interface.  This machine has a WD1793 at $FF40, not an
SDC, so the answer never comes.  (Found 2026-09-29.)

Everything a floppy system needs is already on that image, in
/NITROS9/6809L1/MODULES: boot_1773, the rb1773 driver and 35-track
single-sided descriptors.  So this builds a standard 35-track, single-sided,
18-sector disk -- 161280 bytes, the shape the FPGA's drive takes -- with:

  track 34     the source's boot track (REL, Krn, KrnP2, Init) with its Boot
               module swapped for boot_1773_6ms; Disk BASIC's DOS command
               reads this track and runs it
  OS9Boot      the source's OS9Boot, minus the SDC modules (RBSuper,
               llcocosdc, SD0, SD1 and its /DD) and with the 35-track
               single-sided DD and D0-D3 in place of the 40-track D0-D2
  /CMDS        every command that fits, less the DriveWire and network ones
  /SYS/errmsg  and a startup file

Nothing is invented: every module is a byte-for-byte copy of one on the
source image, and the RBF filesystem is written the way format lays it out.
"""
import os
import sys
import time

SPT, TRACKS = 18, 35
TOTAL = SPT * TRACKS                 # 630 sectors
BOOT_TRACK = 34
BOOT_LSN = BOOT_TRACK * SPT          # 612: the DOS command's track

SDC_ONLY = {"RBSuper", "llcocosdc", "SD0", "SD1", "DD", "D0", "D1", "D2"}
FLOPPY = ["ddd0_35s.dd", "d0_35s.dd", "d1_35s.dd", "d2_35s.dd", "d3_35s.dd"]
# DriveWire, network and CoCo 3 graphics commands: nothing here to talk to.
# shellplus duplicates shell; the three debuggers are left for space.
SKIP_CMDS = {"dw", "telnet", "httpd", "inetd", "tuneport", "grfdrv", "gfx",
             "megaread", "padrom", "mpi", "calldbg", "shellplus", "minted",
             "ded", "disasm", "debug"}


# --- reading the source (RBF) ------------------------------------------------
class RBF:
    def __init__(self, path):
        self.d = open(path, "rb").read()
        l0 = self.d[:256]
        self.lsn0 = l0
        self.dir = int.from_bytes(l0[8:11], "big")
        self.bt = int.from_bytes(l0[21:24], "big")
        self.bsz = int.from_bytes(l0[24:26], "big")

    def sec(self, lsn):
        return self.d[lsn * 256:(lsn + 1) * 256]

    def read(self, fd):
        f = self.sec(fd)
        size = int.from_bytes(f[9:13], "big")
        out = b""
        for i in range(48):
            e = f[16 + 5 * i:21 + 5 * i]
            lsn, n = int.from_bytes(e[:3], "big"), int.from_bytes(e[3:5], "big")
            if n == 0:
                break
            out += self.d[lsn * 256:(lsn + n) * 256]
        return f, out[:size]

    def ls(self, fd):
        _, data = self.read(fd)
        out = []
        for i in range(0, len(data), 32):
            e = data[i:i + 32]
            if e[0] == 0:
                continue
            nm = b""
            for c in e[:29]:
                nm += bytes([c & 0x7F])
                if c & 0x80:
                    break
            nm = nm.rstrip(b"\x00").decode("latin1")
            if nm not in (".", ".."):
                out.append((nm, int.from_bytes(e[29:32], "big")))
        return out

    def find(self, path):
        fd = self.dir
        for part in path.strip("/").split("/"):
            fd = dict(self.ls(fd))[part]
        return fd


def modules(blob):
    """(name, bytes) for each OS-9 module in a run of them."""
    out, i = [], 0
    while i + 9 < len(blob):
        # a real header: the sync bytes, and its nine bytes XOR to $FF
        par = 0
        for b in blob[i:i + 9]:
            par ^= b
        size = blob[i + 2] << 8 | blob[i + 3]
        if blob[i] == 0x87 and blob[i + 1] == 0xCD and par == 0xFF and i + size <= len(blob):
            no = blob[i + 4] << 8 | blob[i + 5]
            n, j = b"", i + no
            while j < i + size:
                c = blob[j]
                n += bytes([c & 0x7F])
                j += 1
                if c & 0x80:
                    break
            out.append((n.decode("latin1"), blob[i:i + size]))
            i += size
        else:
            i += 1
    return out


def crc24(data):
    """OS-9's module CRC, bit-serial (polynomial $800063)."""
    crc = 0xFFFFFF
    for byte in data:
        crc ^= byte << 16
        for _ in range(8):
            crc <<= 1
            if crc & 0x1000000:
                crc ^= 0x800063
        crc &= 0xFFFFFF
    return crc


def module_valid(m):
    size = m[2] << 8 | m[3]
    if len(m) != size:
        return False
    parity = 0
    for b in m[:9]:
        parity ^= b
    return parity == 0xFF and crc24(m) == 0x800FE3


# --- writing the floppy (RBF) --------------------------------------------------
class Floppy:
    def __init__(self):
        self.img = bytearray(TOTAL * 256)
        self.used = set()
        self.next = 0

    def alloc(self, n):
        """n contiguous sectors, never over the boot track."""
        start = self.next
        if start + n > BOOT_LSN:
            raise SystemExit("disk full: %d sectors wanted at LSN %d" % (n, start))
        self.used.update(range(start, start + n))
        self.next = start + n
        return start

    def put(self, lsn, data):
        self.img[lsn * 256:lsn * 256 + len(data)] = data


def fd_sector(att, size, lsn, n, date, links=1):
    f = bytearray(256)
    f[0] = att
    f[3:8] = date
    f[8] = links
    f[9:13] = size.to_bytes(4, "big")
    f[13:16] = date[:3]
    if n:
        f[16:19] = lsn.to_bytes(3, "big")
        f[19:21] = n.to_bytes(2, "big")
    return f


def dir_entry(name, fd):
    e = bytearray(32)
    nb = name.encode("latin1")
    e[:len(nb)] = nb
    e[len(nb) - 1] |= 0x80
    e[29:32] = fd.to_bytes(3, "big")
    return e


def main():
    src_path, out_path = sys.argv[1], sys.argv[2]
    src = RBF(src_path)
    lt = time.localtime()
    date = bytes([lt.tm_year - 1900, lt.tm_mon, lt.tm_mday, lt.tm_hour, lt.tm_min])
    mod_dir = "/NITROS9/6809L1/MODULES"

    def src_file(path):
        return src.read(src.find(path))[1]

    # --- the boot track ---------------------------------------------------------
    bt = bytearray(src.d[BOOT_LSN * 256:(BOOT_LSN + SPT) * 256])
    boot_1773 = src_file(mod_dir + "/BOOTTRACK/boot_1773_6ms")
    assert module_valid(boot_1773), "boot_1773_6ms fails its own CRC"
    at = None
    for i in range(len(bt) - 6):
        if bt[i] == 0x87 and bt[i + 1] == 0xCD:
            if modules(bytes(bt[i:]))[0][0] == "Boot":
                at = i
                break
    old = modules(bytes(bt[at:]))[0][1]
    assert b"\x86\x43" in old, "the source's Boot is not boot_sdc (no LDA #$43)"
    end = at + len(boot_1773)
    assert end <= len(bt), "boot_1773 does not fit on the boot track"
    bt[at:at + len(old)] = bytes(len(old))
    bt[at:end] = boot_1773
    track_mods = [n for n, m in modules(bytes(bt[6:]))]

    # --- OS9Boot -------------------------------------------------------------------
    boot_mods = modules(src.d[src.bt * 256:src.bt * 256 + src.bsz])
    new = []
    for n, m in boot_mods:
        if n in SDC_ONLY:
            continue
        new.append((n, m))
        if n == "rb1773":
            for f in FLOPPY:
                dm = src_file(mod_dir + "/RBF/" + f)
                new += modules(dm)
    os9boot = b"".join(m for _, m in new)
    for n, m in new:
        assert module_valid(m), "%s fails its CRC" % n

    # --- the filesystem ------------------------------------------------------------
    fl = Floppy()
    lsn0 = fl.alloc(1)
    bitmap = fl.alloc(1)                       # 630 bits fit one sector
    root_fd = fl.alloc(1)
    root_dat = fl.alloc(1)                     # up to 8 entries
    boot_fd = fl.alloc(1)
    boot_at = fl.alloc((len(os9boot) + 255) // 256)
    fl.put(boot_at, os9boot)
    fl.put(boot_fd, fd_sector(0x03, len(os9boot), boot_at, (len(os9boot) + 255) // 256, date))

    def add_dir(entries, parent):
        """entries: [(name, fd)]; returns this directory's FD LSN."""
        fd = fl.alloc(1)
        body = dir_entry("..", parent) + dir_entry(".", fd)
        for n, f in entries:
            body += dir_entry(n, f)
        n = (len(body) + 255) // 256
        dat = fl.alloc(n)
        fl.put(dat, body)
        fl.put(fd, fd_sector(0xBF, len(body), dat, n, date))
        return fd

    def add_file(data, att):
        fd = fl.alloc(1)
        n = (len(data) + 255) // 256
        at = fl.alloc(n) if n else 0
        fl.put(at, data)
        fl.put(fd, fd_sector(att, len(data), at, n, date))
        return fd

    cmd_list = [(n, f) for n, f in src.ls(src.find("/CMDS")) if n not in SKIP_CMDS]
    cmds, skipped = [], []
    for n, f in sorted(cmd_list, key=lambda e: len(src.read(e[1])[1])):
        fsec, data = src.read(f)
        need = 1 + (len(data) + 255) // 256
        if fl.next + need + 4 > BOOT_LSN:        # leave room for dirs and startup
            skipped.append(n)
            continue
        cmds.append((n, add_file(data, fsec[0])))
    cmds.sort()
    errmsg = add_file(src_file("/SYS/errmsg"), 0x1B)
    startup = add_file(b"* Echo welcome message\r"
                       b"echo * Welcome to NitrOS-9 Level 1 *\r"
                       b"echo * on the CoCo2 Nano, floppy *\r"
                       b"date -t\r\r", 0x1B)

    # directories need their parent's FD before they exist, so root's FD LSN
    # is fixed first (root_fd) and the children point at it
    cmds_fd = add_dir(cmds, root_fd)
    sys_fd = add_dir([("errmsg", errmsg)], root_fd)
    root = (dir_entry("..", root_fd) + dir_entry(".", root_fd) + dir_entry("OS9Boot", boot_fd)
            + dir_entry("CMDS", cmds_fd) + dir_entry("SYS", sys_fd) + dir_entry("startup", startup))
    fl.put(root_dat, root)
    fl.put(root_fd, fd_sector(0xBF, len(root), root_dat, 1, date))

    fl.put(BOOT_LSN, bt)
    fl.used.update(range(BOOT_LSN, BOOT_LSN + SPT))

    bm = bytearray(256)
    for s in fl.used:
        bm[s // 8] |= 0x80 >> (s % 8)
    fl.put(bitmap, bm)

    l0 = bytearray(src.lsn0)
    l0[0:3] = TOTAL.to_bytes(3, "big")
    l0[3] = SPT
    l0[4:6] = ((TOTAL + 7) // 8).to_bytes(2, "big")
    l0[6:8] = (1).to_bytes(2, "big")
    l0[8:11] = root_fd.to_bytes(3, "big")
    l0[14:16] = (int(time.time()) & 0xFFFF).to_bytes(2, "big")
    l0[16] = 0x02                        # single sided, double density
    l0[17:19] = SPT.to_bytes(2, "big")
    l0[21:24] = boot_at.to_bytes(3, "big")
    l0[24:26] = len(os9boot).to_bytes(2, "big")
    l0[26:31] = date
    name = b"NitrOS-9 Level 1 CoCo2 Nano"
    l0[31:63] = bytes(32)
    l0[31:31 + len(name)] = name
    l0[31 + len(name) - 1] |= 0x80
    fl.put(lsn0, l0)

    open(out_path, "wb").write(fl.img)
    free = TOTAL - len(fl.used)
    print("boot track: %s" % ", ".join(track_mods))
    print("OS9Boot: %d bytes, %s" % (len(os9boot), ", ".join(n for n, _ in new)))
    print("CMDS: %d commands; left off for space: %s" % (len(cmds), ", ".join(skipped) or "none"))
    print("left off on purpose: %s" % ", ".join(sorted(SKIP_CMDS)))
    print("wrote %s: %d bytes, %d of %d sectors free" % (out_path, len(fl.img), free, TOTAL))


if __name__ == "__main__":
    main()
