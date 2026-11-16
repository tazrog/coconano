#!/usr/bin/env python3
"""Find out what a cartridge is waiting for, instead of guessing.

A cart sitting on a title screen polls something.  This records WHICH I/O
registers it touches and, for the keyboard, which columns it strobes -- and the
column identifies the key, because the CoCo's matrix is fixed:

         PB0    PB1    PB2    PB3    PB4    PB5    PB6    PB7
  PA0     @      A      B      C      D      E      F      G
  PA1     H      I      J      K      L      M      N      O
  PA2     P      Q      R      S      T      U      V      W
  PA3     X      Y      Z     up     down   left   right  space
  PA4     0      1      2      3      4      5      6      7
  PA5     8      9      :      ;      ,      -      .      /
  PA6   enter  clear  break   alt    ctrl    F1     F2    shift

    python3 tools/input_probe.py <cart.ccc> [seconds] [key] [press_at_s]

With a key it presses it at press_at_s and reports the PC histogram BEFORE and
AFTER separately, which is what says whether the key advanced the game, hung
it, or did nothing.  Guessing at inputs and watching an audio summary cannot
tell those three apart -- this can.

Reports, per second: reads of $FF00 (keyboard rows + joystick comparator),
writes to $FF02 (column strobe) with the column pattern histogram, writes to
$FF20 (the DAC, which is also the joystick trial value) and $FF01/$FF03 (the
control registers that select the joystick axis).
"""

import os
import sys
import collections

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))
import coco_tb as tb

E_HZ = 900_000

ROWS = ("@ABCDEFG", "HIJKLMNO", "PQRSTUVW", "XYZ" + "\x00\x00\x00\x00 ",
        "01234567", "89:;,-./", "\x00" * 8)
ROWNAMES = ("@ABCDEFG", "HIJKLMNO", "PQRSTUVW",
            "X Y Z up down left right space",
            "0 1 2 3 4 5 6 7", "8 9 : ; , - . /",
            "enter clear break alt ctrl F1 F2 shift")


def cols_of(strobe):
    """Columns pulled low in this strobe -- those are the ones being scanned."""
    return [b for b in range(8) if not (strobe >> b) & 1]


def keys_for_cols(cols):
    """Which keys a scan of these columns could possibly detect."""
    out = []
    for c in cols:
        col = []
        for r, names in enumerate(ROWNAMES):
            parts = names.split() if " " in names else list(names)
            if c < len(parts):
                col.append(parts[c])
        out.append("col%d={%s}" % (c, ",".join(x for x in col if x)))
    return "  ".join(out)


def main():
    cart = sys.argv[1]
    secs = float(sys.argv[2]) if len(sys.argv) > 2 else 8.0
    key = sys.argv[3] if len(sys.argv) > 3 else None
    press_at = float(sys.argv[4]) if len(sys.argv) > 4 else secs / 2.0
    dsk = "/home/tazrog/Nextcloud/gw_gui/ghana.dsk"

    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    m.cart = open(cart, "rb").read()

    orig_read = m.read_byte
    orig_write = m.write_byte
    counts = collections.Counter()
    strobes = collections.Counter()
    rec = [False]
    # PC histogram, bucketed to 64 bytes so a loop shows as one line.
    pc_hist = [collections.Counter(), collections.Counter()]
    phase = [0]
    sam = [0]

    def read_byte(a):
        a &= 0xFFFF
        if rec[0] and 0xFF00 <= a <= 0xFFFF:
            counts["r%04X" % a] += 1
        if 0xE000 <= a < 0xFF00 and len(m.cart) > 0x2000:
            return m.cart[a - 0xC000]
        return orig_read(a)

    def write_byte(a, v):
        a &= 0xFFFF
        if rec[0]:
            if 0xFF00 <= a <= 0xFFFF:
                # SAM writes are bit-addressed over a 32-byte range; collapse
                # them to one line so they do not swamp the listing.
                counts["wSAM" if 0xFFC0 <= a < 0xFFE0 else "w%04X" % a] += 1
            if a == 0xFF02:
                strobes[v & 0xFF] += 1
        if 0xFFC0 <= a < 0xFFE0:
            b = 1 << ((a >> 1) & 0x0F)
            if a & 1: sam[0] |= b
            else:     sam[0] &= ~b
        return orig_write(a, v)

    m.read_byte = read_byte
    m.write_byte = write_byte
    m.sync_wait = False
    cfg = tb.Cfg()
    cpu = tb.CPU(m, cfg)
    m.cpu = cpu
    cpu.opcode_dict[0x13] = (4, lambda op: setattr(m, "sync_wait", True))
    cpu.reset()
    m.ram[0x71] = 0x00

    ecyc = [0]

    def step(n):
        lastc = cpu.cycles
        for _ in range(n):
            if m.sync_wait:
                w = 0
                while m.sync_wait and w < 200_000:
                    m.tick_video(); m.fdc.tick(); ecyc[0] += 1; w += 1
                    if m.fdc.nmi_req() or m.pia1.irq or m.pia0.irq:
                        m.sync_wait = False
                m.sync_wait = False
            if not m.fdc.halt_req():
                if rec[0]:
                    pc_hist[phase[0]][cpu.program_counter.value & ~0x3F] += 1
                cpu.get_and_call_next_op()
            el = cpu.cycles - lastc; lastc = cpu.cycles
            for _ in range(max(1, el)):
                m.tick_video(); m.fdc.tick()
                now = m.fdc.nmi_req()
                if now and not m.nmi_prev:
                    m.nmi_pending = True
                m.nmi_prev = now
                ecyc[0] += 1
            if m.nmi_pending:
                m.nmi_pending = False; tb.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F: tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I: tb.irq(cpu, m)

    step(6_000_000)
    entry = 0xC002 if bytes(m.cart[:2]) == b"DK" else 0xC000
    m.ram[0x71] = 0x00
    cpu.program_counter.set(entry)
    print("# entry $%04X, %.0fs, %d-byte cart" % (entry, secs, len(m.cart)))
    rec[0] = True
    base = ecyc[0]
    pressed = False
    while ecyc[0] - base < secs * E_HZ:
        t = (ecyc[0] - base) / E_HZ
        if key and not pressed and t >= press_at:
            pos = tb.keys_for(key)
            if pos:
                m.keys |= pos
                print("# key %r pressed at %.2fs" % (key, t))
            pressed = True
            phase[0] = 1
        elif pressed and m.keys and t >= press_at + 0.25:
            m.keys = set()
            print("# released at %.2fs" % t)
        step(150_000)

    print("\nSAM register at the end: $%04X  (P1=%d TY=%d V=%d)"
          % (sam[0], (sam[0] >> 10) & 1, (sam[0] >> 15) & 1, sam[0] & 7))

    for ph, label in ((0, "BEFORE the key"), (1, "AFTER the key")):
        h = pc_hist[ph]
        if not h:
            continue
        tot = sum(h.values())
        print("\nWhere the CPU was, %s (%d instructions):" % (label, tot))
        for pc, n in h.most_common(6):
            print("   $%04X-$%04X %9d  (%4.1f%%)%s"
                  % (pc, pc + 0x3F, n, 100.0 * n / tot,
                     "  <- in the cartridge" if pc >= 0xC000 else
                     "  <- in ROM" if pc >= 0x8000 else "  <- in RAM"))

    print("\nEvery I/O address the cart touched:")
    for k in sorted(counts, key=lambda x: -counts[x]):
        note = {"wFF20": "  <- 6-bit DAC", "wFF22": "  <- PIA1 PB: bit 1 is "
                "the single-bit sound, bits 3-7 the VDG mode",
                "wFF23": "  <- PIA1 CRB: CB2 is SNDEN",
                "wFF02": "  <- keyboard column strobe",
                "rFF00": "  <- keyboard rows + joystick comparator"}.get(k, "")
        print("   %-8s %9d%s" % (k, counts[k], note))

    if not strobes:
        print("\nNo writes to $FF02 at all -- it is not scanning the keyboard.")
    else:
        print("\nColumn strobes written to $FF02 (top 8):")
        tot = sum(strobes.values())
        for v, n in strobes.most_common(8):
            cols = cols_of(v)
            print("   $%02X  %8d  (%4.1f%%)  %s" %
                  (v, n, 100.0 * n / tot,
                   keys_for_cols(cols) if cols else "no column low"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
