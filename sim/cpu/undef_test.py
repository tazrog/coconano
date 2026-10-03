#!/usr/bin/env python3
"""Undefined opcodes on cpu6809e against XRoar's 6809.

    python3 sim/cpu/undef_test.py

cpu6809e models the undefined opcodes -- and the page 2 and 3 forms of page
0 ones, the undefined indexed postbytes and the TFR/EXG register codes that do
not exist -- the way XRoar does, from hoglet67's and dfffffff's measurements of
real chips.  mc6809i models them differently, so lockstep.py cannot check them.

Each case loads known values into every register, runs the one instruction,
and pushes every register onto the stack (PSHS #$FF, then STS).  The writes
both cores make -- the instruction's own and the dump -- must be the same,
in the same order.  Timing is not compared: XRoar puts some dummy cycles at
$FFFF where the data sheet has a real address, and gives inherent TST three
cycles instead of two.

Needs sim/cpu/ref6809 (see README.md) and iverilog.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
REF = os.environ.get("REF6809", os.path.join(HERE, "ref6809"))

PROLOGUE = bytes([
    0x10, 0xCE, 0x70, 0x00,     # LDS #$7000
    0xCE, 0x60, 0x00,           # LDU #$6000
    0x8E, 0x30, 0x30,           # LDX #$3030
    0x10, 0x8E, 0x40, 0x40,     # LDY #$4040
    0x86, 0x20, 0x1F, 0x8B,     # LDA #$20; TFR A,DP
    0xCC, 0x81, 0xC5,           # LDD #$81C5
])
EPILOGUE = bytes([
    0x34, 0xFF,                 # PSHS PC,U,Y,X,DP,B,A,CC
    0x10, 0xFF, 0x01, 0x00,     # STS $0100
    0x20, 0xFE,                 # BRA *
])
OPERANDS = bytes([0x12, 0x34, 0x56, 0x78, 0x12, 0x12, 0x12, 0x12])


def cases():
    """(name, instruction bytes, CC before) -- CC set two ways for the ones
    that read flags."""
    undef0 = [0x01, 0x02, 0x05, 0x0B, 0x18, 0x1B, 0x38, 0x41, 0x42, 0x45, 0x4B,
              0x4E, 0x51, 0x52, 0x55, 0x5B, 0x5E, 0x61, 0x62, 0x65, 0x6B, 0x71,
              0x72, 0x75, 0x7B, 0x87, 0x8F, 0xC7, 0xCF]
    for op in undef0:
        mid = [0x84] if op >> 4 in (6,) else []          # ,X for the indexed ones
        for cc in (0x00, 0x0F):
            yield ("%02x cc%02x" % (op, cc), bytes([op] + mid) + OPERANDS, cc)
    # page 2/3 forms that fall through to page 0, and undefined ones
    for pre in (0x10, 0x11):
        for op in (0x12, 0x19, 0x1D, 0x30, 0x3A, 0x3D, 0x4C, 0x86, 0x8B, 0x97, 0xC3,
                   0xCC, 0xDD, 0x20, 0x21, 0x8D, 0x9F, 0xDF):
            mid = [0x84] if op >> 4 in (3, 6, 0xA, 0xE) else []
            yield ("%02x%02x" % (pre, op), bytes([pre, op] + mid) + OPERANDS, 0x05)
    # undefined indexed postbytes (LDA)
    for pb in (0x87, 0x8A, 0x8E, 0x97, 0x9A, 0x9E, 0x8F, 0xBF, 0x90, 0x92):
        yield ("a6 pb%02x" % pb, bytes([0xA6, pb]) + OPERANDS, 0x00)
    # TFR/EXG with register codes that do not exist or do not match in size
    for pb in (0x18, 0x81, 0x4A, 0xA4, 0x6E, 0xE6, 0x0F, 0xC9, 0x5B):
        for op in (0x1E, 0x1F):
            yield ("%02x %02x" % (op, pb), bytes([op, pb]) + OPERANDS, 0x00)


def image(code, cc):
    m = bytearray(65536)
    m[0xFFFE:0x10000] = b"\x10\x00"
    for v in range(0xFFF0, 0xFFFE, 2):                 # every vector -> BRA *
        m[v:v + 2] = b"\x50\x00"
    m[0x5000:0x5002] = b"\x20\xFE"
    setcc = bytes([0x1C, 0x00, 0x1A, cc])              # ANDCC #0; ORCC #cc
    prog = PROLOGUE + setcc + code
    m[0x1000:0x1000 + len(prog)] = prog
    # the epilogue sits where the instruction under test will have left PC
    # if it is no longer than the operand bytes allow; place it after them
    m[0x1000 + len(prog):0x1000 + len(prog) + len(EPILOGUE)] = EPILOGUE
    return m


def writes(trace):
    return [l.split()[2:4] for l in trace.splitlines() if " W " in l]


def main():
    if not os.access(REF, os.X_OK):
        print(f"no {REF}: build it as README.md says")
        return 2
    work = tempfile.mkdtemp(prefix="undef-")
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-DCORE_NEW", "-o", vvp, os.path.join(HERE, "tb_cpu.v"),
                    os.path.join(ROOT, "src", "cpu", "cpu6809e.v")], check=True)
    bad = 0
    n = 0
    for name, code, cc in cases():
        n += 1
        m = image(code, cc)
        b = os.path.join(work, "t.bin")
        h = os.path.join(work, "t.hex")
        open(b, "wb").write(m)
        open(h, "w").write("\n".join("%02x" % v for v in m) + "\n")
        ref = subprocess.run([REF, b, "200"], capture_output=True, text=True).stdout
        new = subprocess.run(["vvp", "-n", vvp, "+image=" + h, "+cycles=200"],
                             capture_output=True, text=True).stdout
        wr, wn = writes(ref), writes(new)
        # a case that branches away writes until the cycles run out, and the
        # two cores' timings differ (see above): compare what both wrote
        k = min(len(wr), len(wn))
        if k == 0 or wr[:k] != wn[:k]:
            bad += 1
            print(f"DIFFER {name}")
            print("   XRoar :", " ".join(f"{a}={d}" for a, d in wr[:22]))
            print("   new   :", " ".join(f"{a}={d}" for a, d in wn[:22]))
    print(f"\n{n - bad} of {n} undefined cases leave the same writes as XRoar")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
