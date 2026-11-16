#!/usr/bin/env python3
"""Load Personal Finance data the way a person does: prompt, wait, ENTER.

The cartridge's LOAD ($D9E6) turns the cassette motor on, shows its prompt,
and waits for ENTER with the motor still running -- on a real recorder the
tape does not move until PLAY is pressed, so nothing is missed.  Only after
ENTER does it call CSRDON and BLKIN.  A player that starts the tape at
motor-on plays the leader and the first block into that wait, and the read
that follows fails: ERROR 2 ($D9FA).

    old   tape runs from motor-on (tape_player.v before 260916.02a)
    new   leader is held until the CPU reads $FF20 HOLD_READS times with no
          write to it in between -- a cassette read loop, not a beep

It also checks WHAT was loaded: BLKIN happily picks up at a later block when
the start of the file played out during the prompt, which reports no error
and leaves the wrong data in memory.

    python3 tools/pf_prompt_test.py <tape.cas> [enter_after_seconds]
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim")); sys.path.insert(0, HERE)
import coco_tb as tb
from cload_sim import LeadTape, attach

CART = "/home/tazrog/Nextcloud/fpga/cart/personalfinanceII.ccc"


def run(path, hold, enter_after, secs=60):
    tb.CPU = tb._load_cpu()
    m = tb.Machine("/home/tazrog/Nextcloud/gw_gui/ghana.dsk"); m.fdc.mounted = False
    m.cart = open(CART, "rb").read()
    tape = LeadTape(open(path, "rb").read(), hold=hold); m.tape = tape
    attach(m, tape)
    ram_at = {}
    cpu = tb.CPU(m, tb.Cfg()); m.cpu = cpu; cpu.reset(); m.ram[0x71] = 0

    def step(n):
        last = cpu.cycles
        for _ in range(n):
            cpu.get_and_call_next_op()
            el = max(1, cpu.cycles - last); last = cpu.cycles
            for _ in range(el): m.tick_video()
            if m.pia1.irq and not cpu.F: tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I: tb.irq(cpu, m)
            if cpu.program_counter.value == 0xD9FA:
                return "ERROR 2"
            if cpu.program_counter.value == 0x3F03:
                return "loaded " + ("the right data" if bytes(m.ram[0x465:0x465 + len(WANT)]) == WANT
                                    else "WRONG data")
        return None

    step(3_000_000)
    cpu.program_counter.set(0xC000); step(2_000_000)          # cartridge up
    m.ram[0x3F00:0x3F05] = bytes([0xBD, 0xD9, 0xE6, 0x20, 0xFE])  # JSR LOAD ; BRA *
    cpu.program_counter.set(0x3F00)
    t0 = cpu.cycles; pressed = released = False
    while cpu.cycles - t0 < secs * 900_000:
        el = (cpu.cycles - t0) / 900_000
        if not pressed and el >= enter_after:
            m.keys = tb.keys_for("\r"); pressed = True; tp = el
        if pressed and not released and el >= tp + 0.1:
            m.keys = set(); released = True
        r = step(2000)
        if r:
            return f"{r} after {el:.1f} s (motor on the whole prompt)"
    return "timed out"


if __name__ == "__main__":
    path = sys.argv[1]
    # what the first copy on the tape should put at $0465: every data block
    raw = open(path, "rb").read(); WANT = b""; i = 0
    while True:
        j = raw.find(b"\x55\x3c", i)
        if j < 0: break
        t, l = raw[j + 2], raw[j + 3]
        if t == 0xFF: break
        if t == 1: WANT += raw[j + 4:j + 4 + l]
        i = j + 5 + l
    wait = float(sys.argv[2]) if len(sys.argv) > 2 else 4.0
    for name, hold in (("old", False), ("new", True)):
        print(f"  {name}: ENTER at {wait:.0f} s -> {run(path, hold, wait)}")
