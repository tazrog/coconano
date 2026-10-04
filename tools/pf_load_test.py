#!/usr/bin/env python3
"""Load a Personal Finance data tape with the cartridge's own load routine.

Runs $DA08 (CSRDON, then BLKIN into $0465 until the $FF block) in the 6809
model against a .CAS played the way tape_player.v plays one, and reports
whether it came back through the normal exit or went to the error path.

    python3 tools/pf_load_test.py <tape.cas> [seconds]

With the 2026-09-16 TAPE03.CAS as recorded (one block per copy lined up):
error.  With the same bits re-framed per block: loads.
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim")); sys.path.insert(0, HERE)
import coco_tb as tb
from cload_sim import LeadTape

CART = "/home/tazrog/Nextcloud/fpga/cart/personalfinanceII.ccc"

def run(path, secs=90):
    tb.CPU = tb._load_cpu()
    m = tb.Machine("/home/tazrog/Nextcloud/gw_gui/ghana.dsk"); m.fdc.mounted = False
    m.cart = open(CART, "rb").read()
    m.tape = LeadTape(open(path, "rb").read())
    cpu = tb.CPU(m, tb.Cfg()); m.cpu = cpu; cpu.reset(); m.ram[0x71] = 0
    def step(n):
        last = cpu.cycles
        for _ in range(n):
            cpu.get_and_call_next_op()
            el = max(1, cpu.cycles - last); last = cpu.cycles
            for _ in range(el): m.tick_video()
            if m.pia1.irq and not cpu.F: tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I: tb.irq(cpu, m)
    step(3_000_000)
    m.ram[0x3F00:0x3F05] = bytes([0xBD, 0xDA, 0x08, 0x20, 0xFE])   # JSR $DA08 ; BRA *
    cpu.program_counter.set(0x3F00)
    start = cpu.cycles
    while cpu.cycles - start < secs * 900_000:
        try:
            step(5000)
        except RuntimeError as e:
            return f"crashed out of the loader ({e})", None, m.ram[0x81]
        pc = cpu.program_counter.value
        if pc == 0x3F03:
            return "loaded", bytes(m.ram[0x0465:0x0465 + 0x1000]), m.ram[0x81]
        if not (0xA000 <= pc < 0xE000 or 0x3F00 <= pc < 0x3F05):
            return f"left the loader (PC ${pc:04X})", None, m.ram[0x81]
    return f"timed out (PC ${cpu.program_counter.value:04X})", None, m.ram[0x81]

if __name__ == "__main__":
    r, data, err = run(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 90)
    print(f"{os.path.basename(sys.argv[1])}: {r}, CSRERR=${err:02X}")
