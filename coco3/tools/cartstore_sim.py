#!/usr/bin/env python3
"""Prove the cartridge store survives a 64K program, on the real coco3_top.

Written 2026-09-29 for Caladuri: Disk BASIC used to live in main RAM at
$C000, and an all-RAM program that drew its title there wrote over it.  Now
the cartridge is kept in the ninth bit of the 32 RAM blocks (coco_ram64k).
This loads a pseudo-random cartridge through coco3_top's loader port, then
runs a 6809 program out of low RAM that

  1. POKE 65497,0 for speed; compares $E000-$E0FF with its mirror at $C000
     (8 KB) or with the complement of it (the top half of a 16 KB image)
  2. map type 1, fills $0400-$FEFF with a pattern -- every RAM block, the
     cartridge's window and the BASIC ROM's included
  3. map type 0, compares $C000-$DFFF with the reference copy at $8000

and the testbench then reads the block RAM directly: all 8 KB of cartridge
bits right after the load and again at the end, and every byte of the fill.
The whole top simulates at about 7 minutes per 50 ms of CoCo time, so the
CPU only does what only the CPU can prove -- its own read path.

    python3 tools/cartstore_sim.py          8 KB cartridge (a disk ROM)
    python3 tools/cartstore_sim.py --big    16 KB cartridge
    --own-model                             sim/rtl/gowin_prims.v, not Gowin's
"""
import os, random, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
OUT = os.path.join(ROOT, "build", "simcart")
big = "--big" in sys.argv


class Asm:
    def __init__(self, org):
        self.org, self.b, self.lab, self.fix = org, [], {}, []

    def here(self):
        return self.org + len(self.b)

    def L(self, name):
        self.lab[name] = self.here()

    def e(self, *bs):
        self.b += list(bs)

    def w(self, v):
        self.b += [(v >> 8) & 0xFF, v & 0xFF]

    def br(self, op, name):                  # 8-bit relative
        self.e(op, 0); self.fix.append((len(self.b) - 1, name, 1))

    def lbr(self, ops, name):                # 16-bit relative
        self.e(*ops); self.e(0, 0); self.fix.append((len(self.b) - 2, name, 2))

    def done(self):
        for at, name, size in self.fix:
            d = self.lab[name] - (self.org + at + size)
            if size == 1:
                assert -128 <= d < 128, name
                self.b[at] = d & 0xFF
            else:
                self.b[at], self.b[at + 1] = (d >> 8) & 0xFF, d & 0xFF
        return bytes(self.b)


MODE = 0xBF00          # in the ROM: 0 = 8 KB image, 1 = 16 KB
RES, STEP = 0x0080, 0x0081

# --- the part that runs from RAM at $0200 -------------------------------------
a = Asm(0x0200)
def step(n):
    a.e(0x86, n); a.e(0xB7); a.w(STEP)                  # LDA #n / STA STEP
def cart_check(fail):
    a.e(0x8E); a.w(0xC000)                              # LDX #$C000
    a.e(0x10, 0x8E); a.w(0x8000)                        # LDY #$8000
    L = "cc%x" % fail; a.L(L)
    a.e(0xEC, 0x81)                                     # LDD ,X++
    a.e(0x10, 0xA3, 0xA1)                               # CMPD ,Y++
    a.lbr((0x10, 0x26), "f%x" % fail)                   # LBNE fail
    a.e(0x8C); a.w(0xE000)                              # CMPX #$E000
    a.br(0x26, L)                                       # BNE
# double speed from the start: the whole top is slow to simulate
a.e(0xB7); a.w(0xFFD9)                                  # STA $FFD9  R1
# the top half, 256 bytes of it: a mirror of $C000 for 8 KB, the complement
# of it for 16 KB
step(2)
a.e(0xF6); a.w(MODE)                                    # LDB MODE
a.e(0x8E); a.w(0xE000)                                  # LDX #$E000
a.e(0x10, 0x8E); a.w(0xC000)                            # LDY #$C000
a.L("hi")
a.e(0xA6, 0x80)                                         # LDA ,X+
a.e(0x5D)                                               # TSTB
a.br(0x27, "hi1")                                       # BEQ
a.e(0x43)                                               # COMA
a.L("hi1")
a.e(0xA1, 0xA0)                                         # CMPA ,Y+
a.lbr((0x10, 0x26), "fe2")                              # LBNE
a.e(0x8C); a.w(0xE100)                                  # CMPX #$E100
a.br(0x26, "hi")
# the fill, in map type 1
step(3)
a.e(0xB7); a.w(0xFFDF)                                  # STA $FFDF  TY=1
a.e(0xCE); a.w(0xFF00)                                  # LDU #$FF00
a.e(0xCC); a.w(0xA55A)                                  # LDD #$A55A
a.e(0x8E); a.w(0x3CC3)                                  # LDX #$3CC3
a.L("fill")
a.e(0x36, 0x16)                                         # PSHU D,X
a.e(0x11, 0x83); a.w(0x0400)                            # CMPU #$0400
a.br(0x26, "fill")
a.e(0xB7); a.w(0xFFDE)                                  # STA $FFDE  TY=0
# the cartridge through the CPU's own read path, after all that
step(4)
cart_check(0xE3)
# the fill is read back by the testbench, straight out of the block RAM
a.e(0xB7); a.w(0xFFDE)                                  # TY=0
a.e(0x86, 0x55)                                         # LDA #$55
a.L("out")
a.e(0xB7); a.w(RES)                                     # STA RES
a.L("hang"); a.br(0x20, "hang")
for code in (0xE2, 0xE3):
    a.L("f%x" % code)
    a.e(0xB7); a.w(0xFFDE)                              # back to TY=0
    a.e(0x86, code)                                     # LDA #code
    a.e(0x7E); a.w(a.lab["out"])                        # JMP out
ram_code = a.done()

# --- the part in ROM at $A000 that copies it down ------------------------------
r = Asm(0xA000)
r.e(0x1A, 0x50)                                         # ORCC #$50
r.e(0x10, 0xCE); r.w(0x0400)                            # LDS #$0400
r.e(0x8E); src_fix = len(r.b); r.w(0)                   # LDX #src
r.e(0x10, 0x8E); r.w(0x0200)                            # LDY #$0200
r.L("cp")
r.e(0xA6, 0x80)                                         # LDA ,X+
r.e(0xA7, 0xA0)                                         # STA ,Y+
r.e(0x8C); end_fix = len(r.b); r.w(0)                   # CMPX #end
r.br(0x26, "cp")
r.e(0x7E); r.w(0x0200)                                  # JMP $0200
src = r.here()
boot = bytearray(r.done())
boot[src_fix:src_fix + 2] = bytes([src >> 8, src & 0xFF])
end = src + len(ram_code)
boot[end_fix:end_fix + 2] = bytes([end >> 8, end & 0xFF])
boot += ram_code

rng = random.Random(0xC0C0)
lo = bytes(rng.randrange(256) for _ in range(8192))
cart = lo + (bytes(v ^ 0xFF for v in lo) if big else b"")

rom = bytearray(16384)
rom[0:8192] = lo                                        # $8000 reference copy
rom[0x2000:0x2000 + len(boot)] = boot                   # $A000 program
rom[MODE - 0x8000] = 1 if big else 0
rom[0x3FFE:0x4000] = b"\xA0\x00"                        # RESET -> $A000

os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, "rom.hex"), "w").write("\n".join("%02x" % v for v in rom) + "\n")
open(os.path.join(OUT, "cart.hex"), "w").write("\n".join("%02x" % v for v in cart) + "\n")

# Gowin's own simulation model of the block RAM, when the IDE is here: the
# primitive's real address map and write behaviour, not this project's
# stand-in.  (The stand-in once accepted a width the part does not have.)
GOWIN = os.path.expanduser("~/Gowin_V1.9.11.03_Education_Linux/IDE/simlib/gw2a/prim_sim.v")
defs = []
if os.path.exists(GOWIN) and "--own-model" not in sys.argv:
    lib = open(GOWIN).read()
    a = lib.index("module DPX9B "); b = lib.index("endmodule", a) + len("endmodule")
    open(os.path.join(OUT, "gowin_dpx9b.v"), "w").write("`timescale 1ns/1ps\n" + lib[a:b] + "\n")
    prims = os.path.join(OUT, "gowin_dpx9b.v"); defs = ["-DGOWIN_MODEL"]
    print("block RAM: Gowin's DPX9B model")
else:
    prims = "sim/rtl/gowin_prims.v"
    print("block RAM: sim/rtl/gowin_prims.v")
src_files = [prims, "sim/rtl/tb_cartstore.v"] + [
    l.split()[-1][2:] for l in open(os.path.join(ROOT, "build.tcl"))
    if l.startswith("add_file -type verilog")]
vvp = os.path.join(OUT, "tb.vvp")
subprocess.check_call(["iverilog", "-g2005", "-I", "src/video", "-s", "tb_cartstore",
                       "-o", vvp] + defs + src_files, cwd=ROOT)
p = subprocess.Popen(["vvp", "-n", vvp] + (["+big=1"] if big else []), cwd=ROOT,
                     stdout=subprocess.PIPE, text=True)
verdict = None
for line in p.stdout:
    print(line, end="", flush=True)
    if line.startswith("VERDICT"):
        verdict = line.split()[1]
p.wait()
sys.exit(0 if verdict == "PASS" else 1)
