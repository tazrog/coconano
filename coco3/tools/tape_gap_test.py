#!/usr/bin/env python3
"""Record a Personal Finance save the way tape_record.v hears it.

Personal Finance writes its data file through BASIC's WRTLDR and BLKOUT, like
CSAVE, but it calls POLCAT between blocks so BREAK can stop the save.  That
keyboard scan leaves the DAC still for longer than tape_record.v's TOOLONG, so
the edge that ends the $55 after each block is thrown away, every later byte
lands one bit late, and the recorder -- which only hunted for $3C before its
first sync -- never lined up again.  The card got one good block per copy and
Personal Finance reported ERROR 2 on the load.

This runs the cartridge's own save routine ($D9A0: X = first byte, Y = end) in
the 6809 model, samples PIA1 port A and the motor every E cycle, and decodes it
with a transliteration of tape_record.v in both forms:

    old   sync is hunted for once per motor-on
    new   a gap longer than TOOLONG drops the framing, so the next block's $3C
          lines it up again -- which is what BASIC's own BLKIN does on a real
          tape, where it hunts bit by bit for every block

The result is checked the way a .CAS is read: byte-aligned $3C, type, length,
data, checksum.

    python3 tools/tape_gap_test.py [cart.ccc] [nbytes]
    CAS_OUT=file.cas ...   also writes the new recorder's tape, for
                           tools/pf_prompt_test.py to load back

1536 bytes (12 blocks), 2026-09-16:  old 5 good blocks of 39, 1 EOF.
new 39 of 39, 3 EOF, all three copies exact.
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))
import coco_tb as tb

CART = sys.argv[1] if len(sys.argv) > 1 else "/home/tazrog/Nextcloud/fpga/cart/personalfinanceII.ccc"
NBYTES = int(sys.argv[2]) if len(sys.argv) > 2 else 0x600
CLK_PER_E = 30                            # 27 MHz / 900 kHz
THRESH = 30 * 600                         # tape_record.v, in 27 MHz clocks
TOOLONG = 30 * 2000


def capture(stub_load=False, seconds=None):
    tb.CPU = tb._load_cpu()
    m = tb.Machine("/home/tazrog/Nextcloud/gw_gui/ghana.dsk")
    m.cart = open(CART, "rb").read()
    cpu = tb.CPU(m, tb.Cfg()); m.cpu = cpu
    cpu.reset(); m.ram[0x71] = 0
    trace = []                            # (dac, motor) per E cycle
    rec = [False]

    def step(n):
        last = cpu.cycles
        for _ in range(n):
            cpu.get_and_call_next_op()
            el = max(1, cpu.cycles - last); last = cpu.cycles
            if rec[0]:
                s = ((m.pia1.ora & m.pia1.ddra) & 0xFF, m.pia1.ca2)
                trace.extend([s] * el)
            for _ in range(el):
                m.tick_video()
            if m.pia1.irq and not cpu.F: tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I: tb.irq(cpu, m)

    step(3_000_000)                       # BASIC up
    if stub_load:
        # the cartridge's LOAD, left sitting at its prompt: motor on, beep
        cpu.program_counter.set(0xC000); step(2_000_000)
        m.ram[0x3F00:0x3F05] = bytes([0xBD, 0xD9, 0xE6, 0x20, 0xFE])
        cpu.program_counter.set(0x3F00)
        rec[0] = True
        while len(trace) < seconds * 900_000:
            step(2000)
        return trace, b""
    start, data = 0x1000, bytes((i * 7 + 3) & 0xFF for i in range(NBYTES))
    for i, b in enumerate(data):
        m.ram[start + i] = b
    # Three copies, motor left on, as the cartridge's own caller does:
    #   LDB #3 / L: LDX #start / LDY #end / JSR $D9A0 / DECB / BNE L / BRA *
    e = start + NBYTES
    m.ram[0x3F00:0x3F10] = bytes([0xC6, 0x03, 0x8E, start >> 8, start & 255,
                                  0x10, 0x8E, e >> 8, e & 255, 0xBD, 0xD9, 0xA0,
                                  0x5A, 0x26, 0xF3, 0x20])
    m.ram[0x3F10] = 0xFE
    cpu.program_counter.set(0x3F00)
    rec[0] = True
    while cpu.program_counter.value != 0x3F0F:
        step(2000)
    step(20000)
    return trace, data


def record(trace, new):
    """tape_record.v.  new: a pause drops the framing, nothing is written
    before a $3C, and leader is written ahead of it (96 $55 at the start of a
    burst, one after a pause)."""
    out = []; period = 0; above = above_d = False
    sh = 0; bitcnt = 0; synced = False; burst = False
    for dac, motor in trace:
        if not motor:
            period = 0; bitcnt = 0; synced = False; burst = False; above_d = above
            continue
        above_d, above = above, dac >= 0x80
        if above and not above_d:
            p = period
            if p < TOOLONG:
                nsh = ((1 if p < THRESH else 0) << 7) | (sh >> 1)
                sh = nsh
                if nsh == 0x3C and not synced:
                    synced = True; bitcnt = 0
                    if new:
                        out.extend([0x55] * (1 if burst else 96))
                    burst = True
                    out.append(0x3C)
                elif bitcnt == 7:
                    bitcnt = 0
                    if synced or not new:
                        out.append(nsh)
                else:
                    bitcnt += 1
            elif new:
                synced = False; bitcnt = 0
            period = 0
        else:
            period = min(period + CLK_PER_E, TOOLONG)
    return bytes(out)


def blocks(cas):
    good, i = [], 0
    while True:
        j = cas.find(b"\x55\x3c", i)
        if j < 0 or j + 4 > len(cas): break
        t, l = cas[j + 2], cas[j + 3]
        body = cas[j + 4:j + 4 + l]
        if len(body) == l and j + 4 + l < len(cas) and (t + l + sum(body)) & 255 == cas[j + 4 + l]:
            good.append((t, body)); i = j + 5 + l
        else:
            i = j + 1
    return good


OUT = os.environ.get("CAS_OUT")
beep, _ = capture(stub_load=True, seconds=3)
ok_all = True
for name, new in (("old", False), ("new", True)):
    n = len(record(beep, new))
    print(f"  {name}: LOAD prompt beep, motor on, 3 s -> {n} bytes to the card")
    if new and n:
        ok_all = False

trace, data = capture()
print(f"{len(trace)} E cycles captured, {NBYTES} bytes saved three times")
want = [data[k:k + 128] for k in range(0, NBYTES, 128)]
for name, rs in (("old", False), ("new", True)):
    cas = record(trace, rs)
    if rs and OUT:
        open(OUT, "wb").write(cas)
    got = blocks(cas)
    body = [b for t, b in got if t == 1]
    eofs = sum(1 for t, b in got if t == 0xFF)
    exact = body == want * 3
    print(f"  {name}: {len(got)} good blocks, {eofs} EOF, "
          f"{'all three copies exact' if exact else 'data does NOT match'}")
    if name == "new" and not (exact and eofs == 3):
        ok_all = False
print("PASS" if ok_all else "FAIL")
sys.exit(0 if ok_all else 1)
