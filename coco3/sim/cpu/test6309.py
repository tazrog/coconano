#!/usr/bin/env python3
"""Directed tests of what the 6309 adds to interrupts, against XRoar.

    python3 sim/cpu/test6309.py

lockstep6309.py checks every instruction against XRoar with the interrupt
lines idle, and against cpu6809e with them toggling.  What neither reaches
is the 6309's own part of an interrupt: E and F stacked in native mode and
pulled again by RTI, FIRQ stacking everything when FM is set, a TFM broken
into by an interrupt and started again, and the traps (an undefined opcode,
a divide by zero) with BITMD reading why.

cpu6309e takes an interrupt a cycle or so from where XRoar does (see
lockstep6309.py), so these are compared by their results, not cycle by
cycle: each program ends in BRA *, and the registers there and every byte
of memory written must be the same on both.  Each test also checks its own
expectations, so a fault common to both would still show.

Needs sim/cpu/ref6309 (sim/cpu/build_ref6309.sh) and iverilog.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
REF = os.path.join(HERE, "ref6309")

VEC = {0xFFF0: 0x1400, 0xFFF2: 0x1500, 0xFFF4: 0x1500, 0xFFF6: 0x1200,
       0xFFF8: 0x1100, 0xFFFA: 0x1500, 0xFFFC: 0x1300, 0xFFFE: 0x1000}

# the interrupt handlers: each sets the mask bit in the stacked CC (so the
# line can stay asserted), clears what it can, records S at $2000, and RTIs
IRQ = bytes([0xA6, 0xE4, 0x8A, 0x10, 0xA7, 0xE4,      # LDA ,S  ORA #$10  STA ,S
             0x10, 0x86, 0x00, 0x00, 0x4F, 0x5F,      # LDW #0  CLRA  CLRB
             0x10, 0xFF, 0x20, 0x00, 0x3B])           # STS $2000  RTI
FIRQ = bytes([0xA6, 0xE4, 0x8A, 0x40, 0xA7, 0xE4,     # ... ORA #$40 (F)
              0x10, 0x86, 0x00, 0x00, 0x4F, 0x5F,
              0x10, 0xFF, 0x20, 0x00, 0x3B])
# the trap handler: BITMD #mask twice -- set, then cleared by the first --
# with CC stored after each, then stop
def trap(mask):
    return bytes([0x11, 0x3C, mask, 0x1F, 0xA8, 0xB7, 0x20, 0x10,     # BITMD  TFR CC,A  STA $2010
                  0x11, 0x3C, mask, 0x1F, 0xA8, 0xB7, 0x20, 0x11,     # again, $2011
                  0x10, 0xFF, 0x20, 0x00, 0x20, 0xFE])                # STS $2000  BRA *

LDS = bytes([0x10, 0xCE, 0x30, 0x00])                 # LDS #$3000
def LDMD(v): return bytes([0x11, 0x3D, v])
LDW1234 = bytes([0x10, 0x86, 0x12, 0x34])
AB = bytes([0x86, 0xAA, 0xC6, 0xBB])                  # LDA #$AA  LDB #$BB
LOOP = bytes([0x20, 0xFE])                            # BRA *


def image(main, irq=IRQ, firq=FIRQ, trap_mask=0x40, data=None):
    m = bytearray(65536)
    for v, a in VEC.items():
        m[v:v + 2] = bytes([a >> 8, a & 0xFF])
    for a, code in ((0x1000, main), (0x1100, irq), (0x1200, firq), (0x1300, LOOP),
                    (0x1400, trap(trap_mask)), (0x1500, LOOP)):
        m[a:a + len(code)] = code
    for a, d in (data or {}).items():
        m[a:a + len(d)] = d
    return m


TESTS = []


def test(name, main, stim=None, expect=None, **kw):
    TESTS.append((name, image(main, **kw), stim or [], expect or {}))


# --- native mode: IRQ stacks E and F; RTI pulls them back ---------------
test("native IRQ stacks and restores W",
     LDS + LDMD(1) + LDW1234 + AB + bytes([0x1C, 0xEF]) + LOOP,
     stim=[(60, 1, 0, 0, 0)],
     expect={"e": 0x12, "f": 0x34, "a": 0xAA, "b": 0xBB, "s": 0x3000, "mem2000": 0x3000 - 14})
# --- emulation mode: they are not, so the handler's LDW #0 stays ----------
test("emulation IRQ leaves W alone",
     LDS + LDMD(0) + LDW1234 + AB + bytes([0x1C, 0xEF]) + LOOP,
     stim=[(60, 1, 0, 0, 0)],
     expect={"e": 0x00, "f": 0x00, "a": 0xAA, "b": 0xBB, "mem2000": 0x3000 - 12})
# --- FIRQ: two bytes stacked; with FM set, everything ---------------------
test("FIRQ, FM clear",
     LDS + LDMD(1) + LDW1234 + AB + bytes([0x1C, 0xBF]) + LOOP,
     stim=[(60, 0, 1, 0, 0)],
     expect={"e": 0x00, "f": 0x00, "a": 0x00, "b": 0x00, "mem2000": 0x3000 - 3})
test("FIRQ, FM set: stacks all (native)",
     LDS + LDMD(3) + LDW1234 + AB + bytes([0x1C, 0xBF]) + LOOP,
     stim=[(60, 0, 1, 0, 0)],
     expect={"e": 0x12, "f": 0x34, "a": 0xAA, "b": 0xBB, "mem2000": 0x3000 - 14})
test("FIRQ, FM set: stacks all (emulation)",
     LDS + LDMD(2) + LDW1234 + AB + bytes([0x1C, 0xBF]) + LOOP,
     stim=[(60, 0, 1, 0, 0)],
     expect={"e": 0x00, "f": 0x00, "a": 0xAA, "b": 0xBB, "mem2000": 0x3000 - 12})
# --- NMI in native mode -----------------------------------------------------
NMI = bytes([0x10, 0x86, 0x00, 0x00, 0x10, 0xFF, 0x20, 0x00, 0x3B])   # LDW #0  STS  RTI
test("native NMI",
     LDS + LDMD(1) + LDW1234 + AB + LOOP,
     stim=[(60, 0, 0, 1, 0), (70, 0, 0, 0, 0)],
     expect={"e": 0x12, "f": 0x34, "mem2000": 0x3000 - 14})
TESTS[-1] = (TESTS[-1][0], image(LDS + LDMD(1) + LDW1234 + AB + LOOP), TESTS[-1][2], TESTS[-1][3])
TESTS[-1][1][0x1300:0x1300 + len(NMI)] = NMI
# --- TFM broken into by IRQs, and finished ------------------------------
PATTERN = bytes((i * 37 + 5) & 0xFF for i in range(64))
for nm in (0, 1):
    for opn, (src, dst, xend, yend, check) in {
            0x38: (0x4000, 0x5000, 0x4040, 0x5040, lambda m: m[0x5000:0x5040] == PATTERN),
            0x39: (0x403F, 0x503F, 0x3FFF, 0x4FFF, lambda m: m[0x5000:0x5040] == PATTERN),
            0x3A: (0x4000, 0x5000, 0x4040, 0x5000, lambda m: m[0x5000] == PATTERN[63]),
            0x3B: (0x4000, 0x5000, 0x4000, 0x5040, lambda m: m[0x5000:0x5040] == bytes([PATTERN[0]]) * 64),
    }.items():
        main = (LDS + LDMD(nm) + bytes([0x8E, src >> 8, src & 0xFF, 0x10, 0x8E, dst >> 8, dst & 0xFF,
                                       0x10, 0x86, 0x00, 0x40, 0x1C, 0xEF, 0x11, opn, 0x12]) + LOOP)
        # IRQ held for a while, then dropped and raised again: the handler
        # masks I in the stacked CC, so each pulse is taken once
        test("TFM %02x interrupted (%s)" % (opn, "native" if nm else "emulation"), main,
             stim=[(70, 1, 0, 0, 0)],
             expect={"e": 0, "f": 0, "x": xend, "y": yend, "check": check},
             irq=bytes([0xA6, 0xE4, 0x8A, 0x10, 0xA7, 0xE4, 0x10, 0xFF, 0x20, 0x00, 0x3B]),
             data={0x4000: PATTERN})
# --- the traps --------------------------------------------------------------
test("undefined opcode traps, IL set (native)",
     LDS + LDMD(1) + LDW1234 + bytes([0x15]) + LOOP,
     expect={"mem2010_z": 0, "mem2011_z": 1, "mem2000": 0x3000 - 14})
test("undefined page 2 opcode traps (emulation)",
     LDS + LDMD(0) + bytes([0x10, 0x87]) + LOOP,
     expect={"mem2010_z": 0, "mem2011_z": 1, "mem2000": 0x3000 - 12})
test("DIVD by zero traps, /0 set",
     LDS + LDMD(1) + bytes([0xCC, 0x01, 0x00, 0x11, 0x8D, 0x00]) + LOOP,
     trap_mask=0x80, expect={"mem2010_z": 0, "mem2011_z": 1})
test("DIVQ by zero traps",
     LDS + LDMD(0) + bytes([0xCC, 0x01, 0x00, 0x11, 0x8E, 0x00, 0x00]) + LOOP,
     trap_mask=0x80, expect={"mem2010_z": 0, "mem2011_z": 1})
test("TFM on a register it cannot use traps",
     LDS + LDMD(1) + bytes([0x11, 0x38, 0x16]) + LOOP,
     trap_mask=0xC0, expect={"mem2010_z": 1})
# --- SWI, SWI2, SWI3 in native mode -------------------------------------
for pre, vec in ((b"", 0x1500), (b"\x10", 0x1500), (b"\x11", 0x1500)):
    test("SWI%s native" % ({b"": "", b"\x10": "2", b"\x11": "3"}[pre]),
         LDS + LDMD(1) + LDW1234 + pre + b"\x3F" + LOOP,
         expect={"s": 0x3000 - 14})


def run_ref(m, stim, cycles, work):
    b = os.path.join(work, "t.bin")
    open(b, "wb").write(m)
    args = [REF, b, str(cycles)]
    if stim:
        sp = os.path.join(work, "t.stim")
        open(sp, "w").write("".join("%d %d %d %d %d\n" % s for s in stim))
        args.append(sp)
    return subprocess.run(args, capture_output=True, text=True).stdout


def run_new(m, stim, cycles, work, vvp):
    h = os.path.join(work, "t.hex")
    open(h, "w").write("\n".join("%02x" % v for v in m) + "\n")
    args = ["vvp", "-n", vvp, "+image=" + h, "+cycles=%d" % cycles]
    if stim:
        sp = os.path.join(work, "t.stim")
        open(sp, "w").write("".join("%d %d %d %d %d\n" % s for s in stim))
        args.append("+stim=" + sp)
    return subprocess.run(args, capture_output=True, text=True).stdout


def result(trace, m0):
    """(registers at the last instruction start, memory after every write)"""
    m = bytearray(m0)
    last = None
    for line in trace.splitlines():
        p = line.split()
        if not p:
            continue
        if p[0] == "I":
            last = p[1:]
        elif p[0].isdigit() and p[1] == "W":
            m[int(p[2], 16)] = int(p[3], 16)
    names = ["pc", "a", "b", "e", "f", "x", "y", "u", "s", "dp", "cc", "md", "v"]
    regs = dict(zip(names, (int(v, 16) for v in last))) if last else {}
    return regs, m


def check(exp, regs, m):
    bad = []
    for k, v in exp.items():
        if k == "check":
            if not v(m):
                bad.append("memory check failed")
        elif k == "mem2000":
            got = (m[0x2000] << 8) | m[0x2001]
            if got != v:
                bad.append("S in the handler %04x, expected %04x" % (got, v))
        elif k.startswith("mem201"):
            got = (m[int(k[3:7], 16)] >> 2) & 1
            if got != v:
                bad.append("Z after BITMD (%s) %d, expected %d" % (k[3:7], got, v))
        elif regs.get(k) != v:
            bad.append("%s = %s, expected %04x" % (k, "%04x" % regs[k] if k in regs else "?", v))
    return bad


def main():
    if not os.access(REF, os.X_OK):
        print("no sim/cpu/ref6309: run sim/cpu/build_ref6309.sh")
        return 2
    work = tempfile.mkdtemp(prefix="t6309-")
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, os.path.join(HERE, "tb6309.v"),
                    os.path.join(ROOT, "src", "cpu", "cpu6309e.v")], check=True)
    fails = 0
    for name, m, stim, exp in TESTS:
        cycles = 3000
        rr, rm = result(run_ref(m, stim, cycles, work), m)
        nr, nmem = result(run_new(m, stim, cycles, work, vvp), m)
        problems = []
        if rr != nr:
            problems.append("registers differ: XRoar %s / cpu6309e %s" % (
                " ".join("%s=%x" % kv for kv in rr.items()),
                " ".join("%s=%x" % kv for kv in nr.items())))
        if rm != nmem:
            diff = [a for a in range(65536) if rm[a] != nmem[a]]
            problems.append("memory differs at %d bytes, first %04x: XRoar %02x cpu6309e %02x" % (
                len(diff), diff[0], rm[diff[0]], nmem[diff[0]]))
        problems += ["cpu6309e: " + p for p in check(exp, nr, nmem)]
        problems += ["XRoar: " + p for p in check(exp, rr, rm)]
        print("%-44s %s" % (name, "ok" if not problems else "FAIL"))
        for p in problems:
            print("      " + p)
        fails += bool(problems)
    print("\n%d of %d passed" % (len(TESTS) - fails, len(TESTS)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
