#!/usr/bin/env python3
"""Run a disk game in the machine model and draw its screen as the RTL would.

Boots the real ROMs with Disk BASIC against a .DSK, pokes a LOADM binary's
segments into RAM exactly where LOADM would put them, jumps to its EXEC
address, lets it run -- disk reads through the model of fdc1793.v included --
and paints the display from the SAM's F and V bits and $FF22, the way
mc6847.v fetches it.

    python3 tools/dsk_game_sim.py <disk.dsk> <FILE.BIN> [seconds] [out.png]

Written 2026-09-27 for Caladuri, which "loads then the screen goes garbled".
It shows its title from $C000, in the top half of 64K, and runs in all-RAM
mode (SAM TY) between disk reads, so the model gained TY here: coco_tb's
Machine reads ROM at $8000-$FEFF whatever TY says.  With TY set, everything
below $FF00 is RAM -- sam.v's sel_rom / sel_cart are gated on !map_type --
and with TY clear a write to $8000-$FEFF goes nowhere, as on the RTL and on a
real SAM (XRoar mc6883.c: nWE = is_RAM ? RnW : 1).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))
sys.path.insert(0, HERE)
import coco_tb as tb
import struct
import zlib


def write_png(path, w, h, rgb):
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    raw = b"".join(b"\0" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                 + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))

# mc6847.v's palette: 0-3 green/yellow/blue/red, 4-7 buff/cyan/magenta/orange
PAL = [(0x07, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x3B, 0x08, 0xFF),
       (0xCC, 0x00, 0x3B), (0xFF, 0xFF, 0xFF), (0x07, 0xE3, 0x99),
       (0xFF, 0x1C, 0xFF), (0xFF, 0x81, 0x00)]
BLACK = (0x00, 0x00, 0x00)


def dsk_file(dsk, name):
    """A file's bytes, by RS-DOS directory and granule map."""
    d = open(dsk, "rb").read()
    fat = d[(17 * 18 + 1) * 256:(17 * 18 + 1) * 256 + 68]
    want = name.upper()
    for s in range(3, 12):
        sec = d[(17 * 18 + s - 1) * 256:(17 * 18 + s) * 256]
        for i in range(0, 256, 32):
            e = sec[i:i + 32]
            if e[0] in (0, 0xFF):
                continue
            nm = e[:8].decode("latin1").strip() + "." + e[8:11].decode("latin1").strip()
            if nm != want:
                continue
            g, out = e[13], b""
            while True:
                t = g // 2 + (1 if g >= 34 else 0)
                o = (t * 18 + (g % 2) * 9) * 256
                v = fat[g]
                if v >= 0xC0:
                    return out + d[o:o + ((v & 0x3F) - 1) * 256 + (e[14] << 8 | e[15])]
                out += d[o:o + 9 * 256]
                g = v
    raise SystemExit("%s not on %s" % (name, dsk))


def segments(binf):
    i, segs, exe = 0, [], None
    while i < len(binf):
        t, n, a = binf[i], binf[i + 1] << 8 | binf[i + 2], binf[i + 3] << 8 | binf[i + 4]
        if t == 0:
            segs.append((a, binf[i + 5:i + 5 + n])); i += 5 + n
        else:
            exe = a; break
    return segs, exe


def render(m):
    """The frame as mc6847.v fetches it: base from SAM F, mode from $FF22."""
    f = (m.sam_ctrl >> 3) & 0x7F
    base = f << 9
    v = m.sam_ctrl & 7
    pb = m.pia1.orb & m.pia1.ddrb
    ag, gm, css = (pb >> 7) & 1, (pb >> 4) & 7, (pb >> 3) & 1
    W, H = 256, 192
    out = bytearray(W * H * 3)
    if not ag:
        return base, v, ag, gm, css, None
    # Only the two full-resolution modes: RG6 (GM 7, one bit a pixel) and
    # CG6 (GM 6, two bits), both 32 bytes a row, one row a line.  Anything
    # else is reported, not drawn.
    if gm not in (6, 7):
        return base, v, ag, gm, css, None
    for L in range(H):
        for bcol in range(32):
            byte = m.ram[(base + L * 32 + bcol) & 0xFFFF]
            for k in range(8):
                if gm == 7:
                    on = (byte >> (7 - k)) & 1
                    rgb = (PAL[4] if css else PAL[0]) if on else BLACK
                else:
                    pair = (byte >> (6 - 2 * (k // 2))) & 3
                    rgb = PAL[(css << 2) | pair]
                o = (L * W + bcol * 8 + k) * 3
                out[o:o + 3] = bytes(rgb)
    return base, v, ag, gm, css, out


def main():
    dsk, name = sys.argv[1], sys.argv[2]
    secs = float(sys.argv[3]) if len(sys.argv) > 3 else 6.0
    png = sys.argv[4] if len(sys.argv) > 4 else None

    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    orig_r, orig_w = m.read_byte, m.write_byte

    def read_byte(a):
        a &= 0xFFFF
        if (m.sam_ctrl & 0x8000) and 0x8000 <= a < 0xFF00:
            return m.ram[a]
        return orig_r(a)

    def write_byte(a, v):
        a &= 0xFFFF
        if (m.sam_ctrl & 0x8000) and 0x8000 <= a < 0xFF00:
            m.ram[a] = v & 0xFF; return
        orig_w(a, v)

    m.read_byte, m.write_byte = read_byte, write_byte
    cpu = tb.CPU(m, tb.Cfg()); m.cpu = cpu
    cpu.reset(); m.ram[0x71] = 0x00


    def step(n):
        last = cpu.cycles
        for _ in range(n):
            if not m.fdc.halt_req():
                cpu.get_and_call_next_op()
            el = cpu.cycles - last; last = cpu.cycles
            for _ in range(max(1, el)):
                m.tick_video(); m.fdc.tick()
                now = m.fdc.nmi_req()
                if now and not m.nmi_prev:
                    m.nmi_pending = True
                m.nmi_prev = now
            if m.nmi_pending:
                m.nmi_pending = False; tb.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F:
                tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                tb.irq(cpu, m)

    step(6_000_000)                                   # Disk BASIC up
    segs, exe = segments(dsk_file(dsk, name))
    for a, data in segs:
        for k, b in enumerate(data):
            m.ram[(a + k) & 0xFFFF] = b
    print("%s: %d segments, EXEC $%04X" % (name, len(segs), exe))
    cpu.program_counter.set(exe)
    start = cpu.cycles
    while cpu.cycles - start < secs * 894_886:
        step(20_000)
    log = [e for e in m.fdc.log if e[0] == "read"]
    print("sector reads: %d, first %s" % (len(log), log[:6]))
    print("PC $%04X  SAM $%04X (TY=%d)" % (cpu.program_counter.value, m.sam_ctrl, m.sam_ctrl >> 15))
    base, v, ag, gm, css, rgb = render(m)
    print("display $%04X  V=%d  AG=%d GM=%d CSS=%d" % (base, v, ag, gm, css))
    if rgb and png:
        # doubled, so the picture is big enough to judge
        W, H = 512, 384
        big = bytearray(W * H * 3)
        for y in range(H):
            for x in range(W):
                o = ((y // 2) * 256 + x // 2) * 3
                big[(y * W + x) * 3:(y * W + x) * 3 + 3] = rgb[o:o + 3]
        write_png(png, W, H, bytes(big))
        print("wrote", png)


if __name__ == "__main__":
    main()
