#!/usr/bin/env python3
"""Does a game see the stick at the END of its travel?

Runs a cartridge with the fire button held and the stick pushed fully one way,
and compares the machine's RAM afterwards against the same run with the stick
centred.  Nothing changing means the game never saw the push.

Both readings are available:

    new   seven bits of stick against the DAC's six, which is what
          coco_joystick.v does now, so the top code (63) can come back
    old   six against six, which cannot return 63 -- every axis topped out at
          62, and that is what this tool was written to prove

    python3 tools/joystick_edge_test.py [cart.ccc] [right|left] [seconds]

Downland, hard right, 4 s:  old 1 byte of RAM changed, new 239.  Hard left:
240 either way.  That is the whole bug -- the game tests for the end of travel,
which the old reading could never report -- and the whole fix.
"""

import os, sys, hashlib
HERE = "/home/tazrog/Nextcloud/fpga/coco2"
sys.path.insert(0, os.path.join(HERE, "sim"))
import coco_tb as tb

E_HZ = 900_000
CART = sys.argv[1] if len(sys.argv) > 1 else "/home/tazrog/Nextcloud/fpga/cart/downland.ccc"
WAY  = sys.argv[2] if len(sys.argv) > 2 else "right"
SECS = float(sys.argv[3]) if len(sys.argv) > 3 else 4.0


def run(mode, secs=None, hold=2.0):
    secs = SECS if secs is None else secs
    tb.CPU = tb._load_cpu()
    m = tb.Machine("/home/tazrog/Nextcloud/gw_gui/ghana.dsk")
    m.cart = open(CART, "rb").read()
    orig_read = m.read_byte

    def read_byte(a):
        a &= 0xFFFF
        if 0xE000 <= a < 0xFF00 and len(m.cart) > 0x2000:
            return m.cart[a - 0xC000]
        return orig_read(a)
    m.read_byte = read_byte
    m.sync_wait = False

    if mode == "old":
        # six bits both sides, which is what the RTL did until 2026-09-15
        m.joy_cmp = lambda: (
            1 if (m.joy[((m.pia0.cb2 & 1) << 1) | (m.pia0.ca2 & 1)] >> 1)
                 > (((m.pia1.ora & m.pia1.ddra) >> 2) & 0x3F) else 0)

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
    cpu.program_counter.set(0xC002 if bytes(m.cart[:2]) == b"DK" else 0xC000)
    m.ram[0x71] = 0x00
    m.fire = {0}                      # fire held, to get past the title
    base = ecyc[0]
    pushed = False
    while ecyc[0] - base < secs * E_HZ:
        t = (ecyc[0] - base) / E_HZ
        if not pushed and t >= hold:
            if mode == "centre":
                pass
            else:
                m.joy[0] = 0 if WAY == "left" else (127 if mode == "new" else 63 * 2 + 1)
            pushed = True
        step(100_000)
    return bytes(m.ram)


ram = {}
for mode in ("centre", "old", "new"):
    ram[mode] = run(mode)
    print(mode, "ram sha1", hashlib.sha1(ram[mode]).hexdigest()[:12])

for mode in ("old", "new"):
    diff = sum(1 for a in range(0x10000) if ram[mode][a] != ram["centre"][a])
    print("%6s hard %s differs from centred in %d bytes" % (mode, WAY, diff))
