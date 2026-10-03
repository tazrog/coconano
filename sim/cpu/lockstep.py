#!/usr/bin/env python3
"""Fuzz cpu6809e against mc6809i, bus cycle for bus cycle.

    python3 sim/cpu/lockstep.py [--seeds N] [--cycles C] [--irq P] [--jobs J]

Each seed fills a 64 KB RAM with random bytes -- code, data, vectors and all --
and runs both cores on their own copies of it, with the IRQ, FIRQ, NMI and
HALT lines toggled at random (tb_lock.v).  Random bytes reach every opcode,
every postbyte and every interrupt corner sooner or later.  A seed stops at its
first difference, and the differences are grouped by the instruction that was
running, with one example of each printed.

A difference is not automatically a bug in the new core: mc6809i departs from
the MC6809E data sheet in a few documented places (see README.md here), and
undefined opcodes are modelled after XRoar rather than after mc6809i.
sim/cpu/ref6809 (XRoar's core) settles which one is right.
"""
import argparse
import collections
import concurrent.futures as cf
import os
import random
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))


def build(work):
    vvp = os.path.join(work, "tb_lock.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, os.path.join(HERE, "tb_lock.v"),
                    os.path.join(ROOT, "src", "cpu", "cpu6809e.v"),
                    os.path.join(ROOT, "src", "cpu", "mc6809i.v")], check=True)
    return vvp


# --avoid known: the page 0 undefined opcodes, the page prefixes, and the three
# documented ones where mc6809i differs from the data sheet (SEX sets no flags,
# SWI reads PC twice, DAA's V) -- replaced by NOP so a run gets past them
AVOID = []


def image(seed, path):
    rng = random.Random(seed)
    data = bytearray(rng.getrandbits(8) for _ in range(65536))
    for i, v in enumerate(data):
        if v in AVOID:
            data[i] = 0x12
    with open(path, "w") as f:
        f.write("\n".join("%02x" % b for b in data) + "\n")


LIC = []


def run(vvp, work, seed, cycles, irq):
    img = os.path.join(work, "img%d.hex" % seed)
    image(seed, img)
    out = subprocess.run(["vvp", "-n", vvp, "+image=" + img, "+cycles=%d" % cycles,
                          "+seed=%d" % seed, "+irq=%d" % irq] + LIC,
                         capture_output=True, text=True).stdout
    os.remove(img)
    return seed, out


ROW = re.compile(r"^\s+(\d+)\s+([RW]) ([0-9a-f]{4}) ([0-9a-f]{2}) [L ]\s+([RW]) ([0-9a-f]{4}) ([0-9a-f]{2}) ([L ])")
# (a row goes on with the four line levels, which the classifier ignores)


# The documented MC6809 instruction set (data sheet Table 9).  Anything else
# is undefined: it is modelled after XRoar, not after mc6809i, so a difference
# there is expected and only counted.
DOC0 = set(range(0x00, 0x100)) - {
    0x01, 0x02, 0x05, 0x0B, 0x10, 0x11, 0x14, 0x15, 0x18, 0x1B, 0x38, 0x3E,
    0x41, 0x42, 0x45, 0x4B, 0x4E, 0x51, 0x52, 0x55, 0x5B, 0x5E,
    0x61, 0x62, 0x65, 0x6B, 0x71, 0x72, 0x75, 0x7B,
    0x87, 0x8F, 0xC7, 0xCD, 0xCF} | {0x10, 0x11}
DOC2 = set(range(0x21, 0x30)) | {0x3F, 0x83, 0x8C, 0x8E, 0x93, 0x9C, 0x9E, 0x9F, 0xA3, 0xAC,
                                 0xAE, 0xAF, 0xB3, 0xBC, 0xBE, 0xBF, 0xCE, 0xDE, 0xDF,
                                 0xEE, 0xEF, 0xFE, 0xFF}
DOC3 = {0x3F, 0x83, 0x8C, 0x93, 0x9C, 0xA3, 0xAC, 0xB3, 0xBC}
REG16, REG8 = {0, 1, 2, 3, 4, 5}, {8, 9, 10, 11}


def indexed(op):
    lo, hi = op & 0xFF, (op & 0xFF) >> 4
    return hi in (6, 0xA, 0xE) or lo in range(0x30, 0x34) and op < 0x100 or \
        (hi in (0xA, 0xE) and op >= 0x100)


def postbyte_ok(pb):
    if not pb & 0x80:
        return True
    mode, ind = pb & 0x0F, pb & 0x10
    if mode in (0x7, 0xA, 0xE):
        return False
    if ind and mode in (0x0, 0x2):
        return False
    if mode == 0xF and (not ind or pb & 0x60):
        return False                    # [n16] is 10011111 only
    return True


def known_mi(out, rows, bad):
    """A difference that is mc6809i's, documented in README.md here."""
    # CWAI then NMI: mc6809i never clears an NMI taken out of CWAI, and takes
    # it again at the handler's first fetch
    tail = rows[max(0, bad - 6):bad]
    if any(r[5] == "fffc" for r in tail) and rows[bad][5] == rows[bad - 1][5]:
        return "mc6809i: CWAI+NMI taken twice"
    return None


def classify(out):
    """The instruction running at the first difference, from mc6809i's side
    (the cycle after its last LIC is an opcode fetch), and whether it is a
    documented one."""
    rows = [m.groups() for m in map(ROW.match, out.splitlines()) if m]
    if not rows:
        return "?", False
    bad = next((i for i, r in enumerate(rows)
                if r[1] != r[4] or r[2] != r[5] or (r[1] == "W" and r[3] != r[6])), len(rows) - 1)
    # The instruction that went wrong started at the last fetch before the
    # bad cycle -- not at it: where mc6809i has already ended an instruction
    # and fetched the next one, the new core is still in the old one.
    fetch = None
    for i in range(bad, 0, -1):
        if rows[i - 1][7] == "L" and i < bad:
            fetch = i
            break
    if fetch is None:
        return "?", False
    k = known_mi(out, rows, bad)
    if k:
        return k, False
    b = [int(r[6], 16) for r in rows[fetch:]] + [0, 0, 0]
    if b[0] == 0x1D and "registers" in out:
        return "mc6809i: SEX sets no flags", False
    if b[0] == 0x19 and "registers" in out:
        return "DAA's V (undefined; hoglet67's measurement)", False
    if b[0] == 0x3F:
        return "mc6809i: SWI reads PC twice", False
    # an interrupt sequence reads PC twice and then $FFFF instead of fetching
    if rows[fetch][5] == rows[fetch + 1][5] if fetch + 1 < len(rows) else False:
        if fetch + 2 < len(rows) and rows[fetch + 2][5] == "ffff" and fetch + 2 <= bad:
            return "interrupt", True
    if b[0] in (0x10, 0x11):
        page, n = (2 if b[0] == 0x10 else 3), 1
        while b[n] in (0x10, 0x11):
            n += 1
        op, pbx = b[n], b[n + 1]
        name = "%02x%02x" % (b[0], op)
        doc = (op in (DOC2 if page == 2 else DOC3)) and n == 1
        idx = op >> 4 in (0xA, 0xE) or (page == 2 and op >> 4 == 0x6)
    else:
        op, pbx, name = b[0], b[1], "%02x" % b[0]
        doc = op in DOC0
        idx = op >> 4 in (0x6, 0xA, 0xE) or op in (0x30, 0x31, 0x32, 0x33)
    if doc and idx and not postbyte_ok(pbx):
        return name + " pb%02x" % pbx, False
    if doc and op in (0x1E, 0x1F):
        s, d = pbx >> 4, pbx & 15
        if not ((s in REG16 and d in REG16) or (s in REG8 and d in REG8)):
            return name + " %02x" % pbx, False
    return name, doc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=200)
    ap.add_argument("--first", type=int, default=1)
    ap.add_argument("--cycles", type=int, default=200000)
    ap.add_argument("--irq", type=int, default=400)
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    ap.add_argument("--show", type=int, default=1, help="examples per instruction")
    ap.add_argument("--avoid", default="",
                    help="byte values (hex, comma separated) replaced by NOP in the image, "
                         "or 'known' for the undefined opcodes and mc6809i's known differences")
    ap.add_argument("--lic", action="store_true", help="compare LIC as well")
    a = ap.parse_args()
    if a.lic:
        LIC.append("+lic")
    if a.avoid in ("known", "known+cwai"):
        AVOID.extend(sorted((set(range(256)) - DOC0) | {0x1D, 0x3F, 0x19, 0x10, 0x11}))
        if a.avoid == "known+cwai":         # mc6809i's CWAI+NMI bug poisons what follows
            AVOID.append(0x3C)
    elif a.avoid == "pages":                # the same, keeping the page 2/3 prefixes
        AVOID.extend(sorted((set(range(256)) - DOC0) | {0x1D, 0x3F, 0x19, 0x3C}))
        AVOID.remove(0x10) if 0x10 in AVOID else None
        AVOID.remove(0x11) if 0x11 in AVOID else None
    elif a.avoid:
        AVOID.extend(int(v, 16) for v in a.avoid.split(","))

    work = tempfile.mkdtemp(prefix="lockstep-")
    vvp = build(work)
    doc = collections.defaultdict(list)
    undoc = collections.Counter()
    ok = 0
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        futs = [ex.submit(run, vvp, work, s, a.cycles, a.irq)
                for s in range(a.first, a.first + a.seeds)]
        for f in cf.as_completed(futs):
            seed, out = f.result()
            if "LOCKSTEP OK" in out:
                ok += 1
            elif "MISMATCH" in out:
                name, documented = classify(out)
                if documented:
                    doc[name].append((seed, out))
                else:
                    undoc[name] += 1
            else:
                doc["no result"].append((seed, out))
    print(f"{ok} of {a.seeds} seeds ran {a.cycles} cycles in lockstep")
    print(f"{sum(undoc.values())} stopped at an undefined instruction or postbyte "
          f"(expected): " + ", ".join(f"{k} x{v}" for k, v in undoc.most_common()))
    print(f"{sum(len(v) for v in doc.values())} stopped at a documented one")
    for name, runs in sorted(doc.items(), key=lambda kv: -len(kv[1])):
        print(f"\n=== {name}: {len(runs)} seed(s): {sorted(r[0] for r in runs)[:12]}")
        for seed, out in runs[:a.show]:
            print("\n".join(l for l in out.splitlines() if not l.startswith(("tb_lock", "VCD"))))
    return 0 if not doc else 1


if __name__ == "__main__":
    sys.exit(main())
