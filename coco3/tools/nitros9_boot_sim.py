#!/usr/bin/env python3
"""Boot a NitrOS-9 floppy in the machine model: Disk BASIC, type DOS, run.

    python3 tools/nitros9_boot_sim.py <disk.dsk> [seconds after DOS]

The model's disk controller is the port of fdc1793.v in sim/coco_tb.py, and
SAM map type 1 (all RAM) is modelled as in tools/dsk_game_sim.py -- NitrOS-9
Level 1 runs in all-RAM mode.  Prints the text screen wherever the SAM's
display base points, and the sectors the controller served.
"""
import os
import sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))
import coco_tb as tb

dsk = sys.argv[1]
secs = float(sys.argv[2]) if len(sys.argv) > 2 else 20.0
tb.CPU = tb._load_cpu()
m = tb.Machine(dsk)
orig_r, orig_w = m.read_byte, m.write_byte

def read_byte(a):
    a &= 0xFFFF
    if (m.sam_ctrl & 0x8000) and 0x8000 <= a < 0xFF00:
        return m.ram[a]
    return orig_r(a)

WATCH = int(os.environ.get("WATCH", "0"), 16) if os.environ.get("WATCH") else None

def write_byte(a, v):
    a &= 0xFFFF
    if WATCH is not None and a == WATCH:
        print("write $%02X to $%04X at PC $%04X (TY=%d)" % (v & 0xFF, a, cpu.last_op_address, m.sam_ctrl >> 15))
    if (m.sam_ctrl & 0x8000) and 0x8000 <= a < 0xFF00:
        m.ram[a] = v & 0xFF
        return
    orig_w(a, v)

m.read_byte, m.write_byte = read_byte, write_byte
cpu = tb.CPU(m, tb.Cfg()); m.cpu = cpu
cpu.reset(); m.ram[0x71] = 0

import collections
TRACE_SWI = bool(os.environ.get("TRACE_SWI"))
ring = collections.deque(maxlen=int(os.environ.get("RING", "0")) or 1)

def step(n, keys=None):
    if keys is not None:
        m.keys = keys
    last = cpu.cycles
    for _ in range(n):
        if not m.fdc.halt_req():
            ring.append((cpu.program_counter.value, m.sam_ctrl >> 15))
            if TRACE_SWI and cpu.program_counter.value == 0x0103:
                sp = cpu.system_stack_pointer.value
                f = m.ram[sp:sp + 12]
                pc = f[10] << 8 | f[11]
                print("SWI2 $%02X from $%04X  A=%02X B=%02X X=%04X Y=%04X U=%04X"
                      % (m.ram[pc], pc - 2, f[1], f[2], f[4] << 8 | f[5], f[6] << 8 | f[7],
                         f[8] << 8 | f[9]))
            try:
                cpu.get_and_call_next_op()
            except (SystemExit, RuntimeError, NotImplementedError) as e:
                print("CPU stopped:", e)
                print("last PCs:", " ".join("%04X%s" % (p, "*" if t else "") for p, t in ring))
                print("FDC log:", m.fdc.log[-8:])
                print("RAM $7F20:", m.ram[0x7F20:0x7F40].hex())
                l0 = open(dsk, "rb").read()[:16]
                hits = [a for a in range(0x10000 - 16) if bytes(m.ram[a:a + 16]) == l0]
                print("LSN0's first 16 bytes found in RAM at:", ["$%04X" % a for a in hits])
                part = [a for a in range(0x10000 - 4) if bytes(m.ram[a:a + 4]) == l0[:4]]
                print("its first 4 bytes at:", ["$%04X" % a for a in part][:10])
                print("RAM $0500:", m.ram[0x500:0x530].hex())
                for a0 in (0xEF38, 0xF059, 0xF0F7, 0xF120):
                    print("code $%04X:" % a0, m.ram[a0:a0 + 24].hex())
                print("regs: A=%02X B=%02X X=%04X Y=%04X U=%04X DP=%02X CC=%02X" % (
                    cpu.accu_a.value, cpu.accu_b.value, cpu.index_x.value, cpu.index_y.value,
                    cpu.user_stack_pointer.value, cpu.direct_page.value, cpu.get_cc_value()))
                d = open(dsk, "rb").read()
                bt = d[34 * 18 * 256:35 * 18 * 256]
                k = bt.find(bytes(m.ram[0x7F27:0x7F2F]))
                print("that code is on the boot track at offset", hex(k) if k >= 0 else "nowhere")
                sp = cpu.system_stack_pointer.value
                print("S=$%04X  stack:" % sp, m.ram[sp:sp + 16].hex())
                for a0 in (0xFB30, 0xFB60):
                    print("code $%04X:" % a0, m.ram[a0:a0 + 24].hex())
                tbl = m.ram[0x46] << 8 | m.ram[0x47]
                print("sys table $%04X:" % tbl, m.ram[tbl:tbl + 0x60].hex())
                print("D.SysDis area $0020-$0060:", m.ram[0x20:0x60].hex())
                base, lines = screen()
                print("screen at $%04X:" % base)
                for l in lines:
                    print("   |" + l)
                sys.exit(1)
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

def screen():
    base = ((m.sam_ctrl >> 3) & 0x7F) << 9
    out = []
    for row in range(16):
        line = ""
        for col in range(32):
            c = m.ram[(base + row * 32 + col) & 0xFFFF] & 0x7F
            c &= 0x3F
            ch = chr(c + 0x40) if c < 0x20 else chr(c)
            line += ch
        out.append(line.rstrip())
    return base, out

step(6_000_000)
for ch in "DOS\r":
    step(30000, {tb.KEYPOS["\r"]} if ch == "\r" else tb.keys_for(ch))
    step(30000, set())
start = cpu.cycles
shown = 0
while cpu.cycles - start < secs * 894_886:
    step(200_000)
    t = (cpu.cycles - start) / 894_886
    if t >= shown:
        shown += 5
        print("t=%.0fs PC=$%04X TY=%d reads=%d" % (t, cpu.program_counter.value, m.sam_ctrl >> 15,
              len([e for e in m.fdc.log if e[0] == "read"])), flush=True)
base, lines = screen()
print("screen at $%04X:" % base)
for l in lines:
    print("   |" + l)
reads = [e for e in m.fdc.log if e[0] == "read"]
print("sector reads: %d, last %s" % (len(reads), reads[-4:]))
