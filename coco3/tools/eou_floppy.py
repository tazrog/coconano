#!/usr/bin/env python3
"""Build a NitrOS-9 Ease of Use (EOU) boot floppy the CoCo 3 Nano can boot.

    python3 tools/eou_floppy.py <68EMU.dsk|63EMU.DSK> <68SDC.VHD|63SDC.VHD> <out.dsk>

EOU (lcurtisboyle.com/nitros9) ships as a 128 MB hard-drive image for a CoCo
SDC (xxSDC.VHD) and a boot floppy for emulators (xxEMU.dsk) whose /DD is
MAME's and VCC's virtual hard drive (EmuDsk at $FF80).  This machine has
neither: its disk is a WD1793 at $FF40 with single-sided 35- and 40-track
drives.  So this writes a standard 40-track, single-sided, 18-sector disk --
184320 bytes -- with:

  track 34   the EMU floppy's boot track as it is (REL, Boot = boot_1773, Krn):
             Disk BASIC's DOS command reads it and runs it
  OS9Boot    the EMU floppy's OS9Boot, less the virtual hard drive (EmuDsk,
             its DD and H1) and the 80-track double-sided D0-D2, plus EOU's
             own 35-track single-sided DD and D0-D3 descriptors with their
             cylinder count made 40 (and their CRCs made good again)
  sysgo      EOU's sysgo, from the root of the VHD
  /CMDS      grfdrv, shell, and the everyday commands (CMDS below), then
             BASIC09 and RunB if there is room
  /SYS       errmsg, and env.file with GShell's devices made /DD,/D0,/D1
  startup    a short one: no DriveWire, no fonts (they need the VHD's room)

GShell and the rest of EOU need the hard drive and do not fit a floppy.
Every module is a byte copy from EOU's own images; only the five descriptors
are patched, one byte each.  The 6809 and 6309 builds both work: the CPU is
told by which MODULES folder the VHD has.
"""
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nitros9_floppy import RBF, modules, crc24, module_valid, fd_sector, dir_entry  # noqa: E402

SPT, TRACKS = 18, 40
TOTAL = SPT * TRACKS                 # 720 sectors
BOOT_TRACK = 34
BOOT_LSN = BOOT_TRACK * SPT          # 612: the DOS command's track
TRACK_SECS = set(range(BOOT_LSN, BOOT_LSN + SPT))

EMU_ONLY = {"EmuDsk", "DD", "H1", "D0", "D1", "D2"}
DESCS = ["ddd0_35s.dd", "d0_35s.dd", "d1_35s.dd", "d2_35s.dd", "d3_35s.dd"]
# What a floppy system wants, in the order it is put on.  grfdrv first:
# CoWin, the console, loads it from the execution directory at boot.
CMDS = ["grfdrv", "shell", "dir", "list", "copy", "del", "deldir", "makdir",
        "rename", "attr", "free", "mfree", "procs", "proc", "date", "setime",
        "echo", "link", "load", "unlink", "merge", "mdir", "pwd", "pxd",
        "tee", "sleep", "ident", "dump", "cmp", "display", "wcreate", "xmode",
        "tmode", "dmode", "iniz", "deiniz", "format", "os9gen", "dsave",
        "backup", "build", "edit", "basic09", "pmap", "mmap", "smap", "devs",
        "irqs", "error", "touch", "more", "montype", "cputype", "Width",
        "palette", "bcolor", "fcolor", "border", "reboot", "tree", "dirsort",
        "runb"]
STARTUP = (b"echo * NitrOS-9 Ease of Use, floppy edition *\r"
           b"echo * on the CoCo 3 Nano: /DD is drive 0 *\r"
           b"link shell\r"
           b"shell i=/w1&\r"
           b"echo CLEAR switches windows.  The full EOU and GShell need the\r"
           b"echo 128 MB hard drive image, which this machine cannot mount.\r")


def patch_cyl(mod, cyl):
    """A RBF device descriptor with IT.CYL ($17-$18) set, CRC made good."""
    m = bytearray(mod)
    m[0x17:0x19] = cyl.to_bytes(2, "big")
    c = crc24(m[:-3]) ^ 0xFFFFFF
    m[-3:] = c.to_bytes(3, "big")
    assert module_valid(bytes(m))
    return bytes(m)


class Disk:
    def __init__(self):
        self.img = bytearray(TOTAL * 256)
        self.used = set(TRACK_SECS)
        self.next = 0

    def alloc(self, n):
        """n contiguous sectors, stepping over the boot track."""
        s = self.next
        if any(x in TRACK_SECS for x in range(s, s + n)):
            s = BOOT_LSN + SPT
        if s + n > TOTAL:
            return None
        self.used.update(range(s, s + n))
        self.next = s + n
        return s

    def put(self, lsn, data):
        self.img[lsn * 256:lsn * 256 + len(data)] = data


def main():
    emu_path, vhd_path, out_path = sys.argv[1:4]
    emu, vhd = RBF(emu_path), RBF(vhd_path)
    roots = dict(vhd.ls(vhd.find("/MODULES")))
    cpu = "6309L2" if "6309L2" in roots else "6809L2"
    rbf_dir = "/MODULES/%s/MODULES/RBF/" % cpu
    lt = time.localtime()
    date = bytes([lt.tm_year - 1900, lt.tm_mon, lt.tm_mday, lt.tm_hour, lt.tm_min])

    def vfile(path):
        return vhd.read(vhd.find(path))[1]

    # --- the boot track, as it is ----------------------------------------------
    bt = emu.d[BOOT_LSN * 256:(BOOT_LSN + SPT) * 256]
    assert bt[:2] == b"OS", "the EMU floppy's track 34 is not a boot track"
    boot = dict(modules(bt))["Boot"]
    assert b"\xff\x40" in boot or b"\xff\x48" in boot, "Boot is not a WD1773 booter"

    # --- OS9Boot -----------------------------------------------------------------
    descs = []
    for f in DESCS:
        descs += [patch_cyl(m, TRACKS) for _, m in modules(vfile(rbf_dir + f))]
    new = []
    for n, m in modules(emu.d[emu.bt * 256:emu.bt * 256 + emu.bsz]):
        if n in EMU_ONLY:
            continue
        new.append((n, m))
        if n == "rb1773":
            new += modules(b"".join(descs))
    assert any(n == "DD" for n, _ in new), "no rb1773 in the EMU OS9Boot"
    for n, m in new:
        assert module_valid(m), "%s fails its CRC" % n
    os9boot = b"".join(m for _, m in new)

    # --- the filesystem ------------------------------------------------------------
    dk = Disk()
    lsn0 = dk.alloc(1)
    bitmap = dk.alloc(1)
    root_fd = dk.alloc(1)
    root_dat = dk.alloc(1)
    nboot = (len(os9boot) + 255) // 256
    boot_fd = dk.alloc(1)
    boot_at = dk.alloc(nboot)
    dk.put(boot_at, os9boot)
    dk.put(boot_fd, fd_sector(0x03, len(os9boot), boot_at, nboot, date))

    def add_file(data, att):
        n = (len(data) + 255) // 256
        save = (dk.next, set(dk.used))
        fd = dk.alloc(1)
        at = dk.alloc(n) if n else 0
        if fd is None or at is None or dk.next > TOTAL - 12:    # room for dirs
            dk.next, dk.used = save
            return None
        dk.put(at, data)
        dk.put(fd, fd_sector(att, len(data), at, n, date))
        return fd

    def add_dir(entries, parent):
        fd = dk.alloc(1)
        body = dir_entry("..", parent) + dir_entry(".", fd)
        for n, f in entries:
            body += dir_entry(n, f)
        n = (len(body) + 255) // 256
        dat = dk.alloc(n)
        dk.put(dat, body)
        dk.put(fd, fd_sector(0xBF, len(body), dat, n, date))
        return fd

    sysgo = add_file(vfile("/sysgo"), 0x3F)
    errmsg = add_file(vfile("/SYS/errmsg"), 0x1B)
    env = vfile("/SYS/env.file").replace(b"RBFDEV=/DD,/H1,/D0", b"RBFDEV=/DD,/D0,/D1")
    env_fd = add_file(env, 0x1B)
    startup = add_file(STARTUP, 0x1B)
    assert None not in (sysgo, errmsg, env_fd, startup), "disk full"
    src_cmds = {n.lower(): f for n, f in vhd.ls(vhd.find("/CMDS"))}
    cmds, missing, skipped = [], [], []
    for n in CMDS:
        if n.lower() not in src_cmds:
            missing.append(n)
            continue
        fsec, data = vhd.read(src_cmds[n.lower()])
        fd = add_file(data, fsec[0])
        if fd is None:
            skipped.append(n)
        else:
            cmds.append((n, fd))

    cmds_fd = add_dir(sorted(cmds), root_fd)
    sys_fd = add_dir([("errmsg", errmsg), ("env.file", env_fd)], root_fd)
    root = (dir_entry("..", root_fd) + dir_entry(".", root_fd)
            + dir_entry("OS9Boot", boot_fd) + dir_entry("sysgo", sysgo)
            + dir_entry("CMDS", cmds_fd) + dir_entry("SYS", sys_fd)
            + dir_entry("startup", startup))
    dk.put(root_dat, root)
    dk.put(root_fd, fd_sector(0xBF, len(root), root_dat, 1, date))

    dk.put(BOOT_LSN, bt)
    bm = bytearray(256)
    for s in dk.used:
        bm[s // 8] |= 0x80 >> (s % 8)
    dk.put(bitmap, bm)

    l0 = bytearray(emu.lsn0)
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
    name = ("NitrOS-9 EOU %s CoCo3 Nano" % cpu[:4]).encode()
    l0[31:63] = bytes(32)
    l0[31:31 + len(name)] = name
    l0[31 + len(name) - 1] |= 0x80
    dk.put(lsn0, l0)

    open(out_path, "wb").write(dk.img)
    print("%s; boot track: %s" % (cpu, ", ".join(n for n, _ in modules(bt))))
    print("OS9Boot: %d bytes, %s" % (len(os9boot), ", ".join(n for n, _ in new)))
    print("CMDS: %d; not on the VHD: %s; no room: %s"
          % (len(cmds), ", ".join(missing) or "none", ", ".join(skipped) or "none"))
    print("wrote %s: %d bytes, %d of %d sectors free"
          % (out_path, len(dk.img), TOTAL - len(dk.used), TOTAL))


if __name__ == "__main__":
    main()
