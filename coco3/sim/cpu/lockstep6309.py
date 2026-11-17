#!/usr/bin/env python3
"""Fuzz cpu6309e against XRoar's HD6309, bus cycle for bus cycle.

    python3 sim/cpu/lockstep6309.py [--seeds N] [--cycles C] [--native P]
                                    [--jobs J] [--seed S] [--show]

Each seed fills a 64 KB RAM with random bytes -- code, data, vectors and all --
and runs cpu6309e (tb6309.v) and sim/cpu/ref6309 on it from reset.  Random
bytes reach every opcode, postbyte and mode sooner or later, and LDMD with a
random operand switches native mode on and off as it goes.  --native P puts
an LDMD #1 at the reset vector in P percent of the seeds, so native mode is
reached at once in those.

A seed stops at its first difference.  Two traces agree when every bus cycle
is the same read or write in the same cycle -- the same address, except that
a read at $FFFF on either side matches any read (XRoar reads $FFFF for some
dummy cycles where the data sheet, and cpu6309e, read an address) -- the same
data written, and every register equal at every instruction start.

Byte values that start instructions the two cores time differently on
purpose are turned into NOP: 4D and 5D (inherent TST: XRoar takes one cycle
more than the data sheet gives) and 3C (CWAI: XRoar has a dead cycle more
before the stacking, in its 6809 too; cpu6809e and cpu6309e have the data
sheet's).

--emu checks the other half: cpu6309e in emulation mode beside cpu6809e
(tb_lock6309.v), with IRQ, FIRQ, NMI and HALT toggling (--irq, default 300).
The images keep to the documented 6809 page 0 opcodes; on those the two
cores must agree on every bus cycle and every register.  The only expected
differences are where the 6809 is undefined and the 6309 defines something:
indexed postbytes on W, E or F, and TFR/EXG between registers of different
sizes.  This is how the interrupts, HALT and SYNC are checked, since the
6309 core takes them exactly as the 6809 core does (calibrated on mc6809i),
which is not quite XRoar's timing.

Needs sim/cpu/ref6309 (sim/cpu/build_ref6309.sh) and iverilog.
"""
import argparse
import collections
import concurrent.futures as cf
import os
import random
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
REF = os.path.join(HERE, "ref6309")
AVOID = {0x4D, 0x5D, 0x3C}


def build(work):
    vvp = os.path.join(work, "tb6309.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, os.path.join(HERE, "tb6309.v"),
                    os.path.join(ROOT, "src", "cpu", "cpu6309e.v")], check=True)
    return vvp


def image(seed, native):
    rng = random.Random(seed)
    m = bytearray(rng.getrandbits(8) for _ in range(65536))
    for i, v in enumerate(m):
        if v in AVOID:
            m[i] = 0x12
    # Every image starts with LDS #, which arms NMI in both cores (cpu6309e
    # arms it at any change to S, XRoar only at the instructions that load
    # S), and in --native's share of them LDMD #1.
    start = (m[0xFFFE] << 8) | m[0xFFFF]
    if start > 0xFFE0:
        start = 0x1000
        m[0xFFFE:0x10000] = b"\x10\x00"
    pro = b"\x10\xCE" + bytes([0x40 | rng.randrange(0x40), rng.randrange(256)])
    if native:
        pro += b"\x11\x3D\x01"
    m[start:start + len(pro)] = pro
    return m


def parse(text):
    """[(kind, fields)] -- kind 'B' for a bus cycle, 'I' for an instruction start"""
    out = []
    for line in text.splitlines():
        p = line.split()
        if not p:
            continue
        if p[0] == "I":
            out.append(("I", tuple(p[1:])))
        elif p[0].isdigit() and len(p) >= 4:
            out.append(("B", (int(p[0]), p[1], p[2], p[3])))
    return out


def same_bus(r, n):
    _, rw1, a1, d1 = r
    _, rw2, a2, d2 = n
    if rw1 != rw2:
        return False
    if rw1 == "W":
        return a1 == a2 and d1 == d2
    return a1 == a2 or a1 == "ffff" or a2 == "ffff"


def compare(ref, new):
    """index of the first difference in the reference trace, or None"""
    # the reference's first I line comes before its trace starts
    i = j = 0
    while i < len(ref) and j < len(new):
        kr, fr = ref[i]
        kn, fn = new[j]
        if kr == "I" and kn == "I":
            if fr != fn:
                return i, j
            i += 1; j += 1
        elif kr == "B" and kn == "B":
            if not same_bus(fr, fn):
                return i, j
            i += 1; j += 1
        else:
            return i, j
    return None


# The reference sees each change of the lines this many cycles later (the
# testbench and ref6309 are lined up already: see tb_cpu.v).
REF_SHIFT = 0


def stimulus(seed, cycles, per, path, shift=0):
    """IRQ, FIRQ and NMI toggled at random, about every `per` cycles each
    (NMI a quarter as often); HALT left alone"""
    rng = random.Random(seed * 7919 + 1)
    lv = [0, 0, 0, 0]
    with open(path, "w") as f:
        for c in range(cycles):
            ch = False
            for k, p in ((0, per), (1, per), (2, per * 4)):
                if rng.randrange(p) == 0:
                    lv[k] ^= 1; ch = True
            if ch:
                f.write("%d %d %d %d %d\n" % (max(0, c + shift), lv[0], lv[1], lv[2], lv[3]))


def run(vvp, work, seed, cycles, native, irq=0):
    m = image(seed, native)
    b = os.path.join(work, "s%d.bin" % seed)
    h = os.path.join(work, "s%d.hex" % seed)
    open(b, "wb").write(m)
    open(h, "w").write("\n".join("%02x" % v for v in m) + "\n")
    st, rst = [], []
    if irq:
        sp = os.path.join(work, "s%d.stim" % seed)
        stimulus(seed, cycles, irq, sp)
        rp = os.path.join(work, "s%d.rstim" % seed)
        stimulus(seed, cycles, irq, rp, REF_SHIFT)
        st, rst = [sp], [rp]
    ref = subprocess.run([REF, b, str(cycles)] + rst, capture_output=True, text=True).stdout
    new = subprocess.run(["vvp", "-n", vvp, "+image=" + h, "+cycles=%d" % cycles]
                         + ["+stim=" + x for x in st], capture_output=True, text=True).stdout
    os.remove(b); os.remove(h)
    for x in st + rst:
        os.remove(x)
    r, n = parse(ref), parse(new)
    # both start at the first opcode fetch; the reference prints no I line
    # for it, so line them up on the first bus cycle
    while r and r[0][0] == "I":
        r.pop(0)
    while n and n[0][0] == "I":
        n.pop(0)
    d = compare(r, n)
    if d is None:
        return seed, None
    i, j = d
    # the instruction that was running: the last I line before the difference
    last = None
    for k in range(i, -1, -1):
        if r[k][0] == "I":
            last = r[k][1]
            break
    pc = int(last[0], 16) if last else None
    ops = m[pc:pc + 5].hex() if pc is not None else "?"
    ctx = (r[max(0, i - 14):i + 4], n[max(0, j - 14):j + 4])
    return seed, (ops, last, ctx)


def show(ctx):
    r, n = ctx
    print("     XRoar                                   cpu6309e")
    for k in range(max(len(r), len(n))):
        a = r[k] if k < len(r) else ("", ())
        b = n[k] if k < len(n) else ("", ())
        fa = (a[0] + " " + " ".join(str(x) for x in a[1])) if a[0] else ""
        fb = (b[0] + " " + " ".join(str(x) for x in b[1])) if b[0] else ""
        mark = "" if fa == fb else "   <--"
        print("  %-52s %s%s" % (fa[:52], fb, mark))


# the MC6809's documented page 0 opcodes (as lockstep.py's DOC0)
DOC0 = set(range(0x00, 0x100)) - {
    0x01, 0x02, 0x05, 0x0B, 0x10, 0x11, 0x14, 0x15, 0x18, 0x1B, 0x38, 0x3E,
    0x41, 0x42, 0x45, 0x4B, 0x4E, 0x51, 0x52, 0x55, 0x5B, 0x5E,
    0x61, 0x62, 0x65, 0x6B, 0x71, 0x72, 0x75, 0x7B,
    0x87, 0x8F, 0xC7, 0xCD, 0xCF}


def emu_run(vvp, work, seed, cycles, irq):
    rng = random.Random(seed)
    m = bytearray(rng.getrandbits(8) for _ in range(65536))
    for i, v in enumerate(m):
        if v not in DOC0:
            m[i] = 0x12
    h = os.path.join(work, "e%d.hex" % seed)
    open(h, "w").write("\n".join("%02x" % v for v in m) + "\n")
    out = subprocess.run(["vvp", "-n", vvp, "+image=" + h, "+cycles=%d" % cycles,
                          "+seed=%d" % seed, "+irq=%d" % irq, "+lag=0"],
                         capture_output=True, text=True).stdout
    os.remove(h)
    if "LOCKSTEP OK" in out:
        return seed, None, None
    # the instruction running: the last opcode fetch before the bad cycle,
    # read from the image at the 6809's fetch address (cpu6809e's LIC "L")
    rows = [l.split() for l in out.splitlines() if l.strip()[:1].isdigit()]
    why = "?"
    bad = next((k for k, r in enumerate(rows) if r[-1] == "<--" or "<--" in r), len(rows) - 1)
    # the 6809's opcode fetch is the cycle after its LIC ("L" after its data)
    for j in range(bad - 1, -1, -1):
        r = rows[j]
        if len(r) > 7 and r[7] == "L" and j + 1 <= bad:
            f1 = rows[j + 1]
            op = int(f1[6], 16)
            pb = int(rows[j + 2][6], 16) if j + 2 < len(rows) else 0
            # any opcode fetched in the window that the 6809 does not define
            # (random code writes its own) -- the 6309 traps it
            fetched = [int(rows[i + 1][6], 16) for i in range(max(0, bad - 24), bad)
                       if len(rows[i]) > 7 and rows[i][7] == "L" and i + 1 <= bad]
            und = [v for v in fetched if v in (0x10, 0x11) or v not in DOC0]
            if und:
                why = "opcode %02x (6809: undefined)" % und[-1]
            elif op in (0x10, 0x11) or op not in DOC0:
                why = "opcode %02x (6809: undefined)" % op
            elif op >> 4 in (6, 0xA, 0xE) or op in (0x30, 0x31, 0x32, 0x33):
                low = pb & 0x0F
                if pb & 0x80 and (low in (0x7, 0xA, 0xE, 0xF) or (pb & 0x10 and low in (0x0, 0x2))):
                    why = "postbyte %02x (6809: undefined)" % pb
                else:
                    why = "%02x %02x" % (op, pb)
            elif op in (0x1E, 0x1F) and ((pb & 0x88) not in (0x00, 0x88) or
                                         {pb >> 4, pb & 15} & {6, 7, 12, 13, 14, 15}):
                why = "TFR/EXG %02x (6809: undefined register)" % pb
            else:
                why = "%02x" % op
            break
    return seed, why, out


def emu_main(a):
    work = tempfile.mkdtemp(prefix="ls6309e-")
    vvp = os.path.join(work, "tbl.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, os.path.join(HERE, "tb_lock6309.v"),
                    os.path.join(ROOT, "src", "cpu", "cpu6309e.v"),
                    os.path.join(ROOT, "src", "cpu", "cpu6809e.v")], check=True)
    seeds = [a.seed] if a.seed is not None else list(range(1, a.seeds + 1))
    groups = collections.OrderedDict()
    ok = 0
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        futs = [ex.submit(emu_run, vvp, work, s, a.cycles, a.irq or 300) for s in seeds]
        for fu in cf.as_completed(futs):
            seed, why, out = fu.result()
            if why is None:
                ok += 1
            else:
                groups.setdefault(why, []).append((seed, out))
    print(f"{ok} of {len(seeds)} seeds: cpu6309e (emulation) and cpu6809e the same for "
          f"{a.cycles} cycles, interrupts every ~{a.irq or 300}")
    for why, lst in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        expected = "undefined" in why
        print(f"{len(lst):4d} x  {why}{'  (expected)' if expected else ''}   seeds {sorted(s for s, _ in lst)[:8]}")
        if (a.show or a.seed is not None) and not expected:
            print("\n".join(l for l in lst[0][1].splitlines() if not l.startswith(("/", "VCD")))[-3000:])
    return 0 if all("undefined" in w for w in groups) else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--seeds", type=int, default=64)
    ap.add_argument("--seed", type=int, default=None, help="run just this seed, and show it")
    ap.add_argument("--cycles", type=int, default=20000)
    ap.add_argument("--native", type=int, default=50, help="percent of seeds started native")
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    ap.add_argument("--irq", type=int, default=0,
                    help="toggle IRQ and FIRQ about every P cycles, NMI every 4P (0: never)")
    ap.add_argument("--show", action="store_true", help="print each difference's trace")
    ap.add_argument("--emu", action="store_true",
                    help="cpu6309e in emulation mode against cpu6809e, with interrupts")
    a = ap.parse_args()
    if a.emu:
        return emu_main(a)
    if not os.access(REF, os.X_OK):
        print("no sim/cpu/ref6309: run sim/cpu/build_ref6309.sh")
        return 2
    work = tempfile.mkdtemp(prefix="ls6309-")
    vvp = build(work)
    seeds = [a.seed] if a.seed is not None else list(range(1, a.seeds + 1))
    groups = collections.OrderedDict()
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        futs = [ex.submit(run, vvp, work, s, a.cycles, (s * 37) % 100 < a.native, a.irq)
                for s in seeds]
        for fu in cf.as_completed(futs):
            seed, res = fu.result()
            if res is None:
                continue
            ops, last, ctx = res
            key = ops[:4] if ops[:2] not in ("10", "11") else ops[:4]
            groups.setdefault(key, []).append((seed, ops, last, ctx))
    bad = sum(len(v) for v in groups.values())
    print(f"{len(seeds) - bad} of {len(seeds)} seeds the same for {a.cycles} cycles")
    for key, lst in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        seed, ops, last, ctx = lst[0]
        print(f"\n{len(lst):4d} x  at {ops}  (seed {seed}; MD {last[11] if last else '?'})")
        if a.show or a.seed is not None:
            show(ctx)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
