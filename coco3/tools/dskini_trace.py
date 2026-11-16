#!/usr/bin/env python3
"""Find out what RS-DOS's DSKINI actually asks the disk controller to do.

"Create a new blank disk" needs a format, and fdc1793.v answers the WD1793's
write-track command with WRITE PROTECT -- so DSKINI cannot get started.  What
it would take to answer properly is not guessable: it depends on how RS-DOS's
format loop terminates, which is either a byte count of its own or an NMI from
the controller, and the two want opposite behaviour.

So ask the ROM.  Boot DECB on the 6809 core, type DSKINI, and log every
controller access with a running byte count.

    python3 tools/dskini_trace.py <disk.dsk> [fmt_bytes]

`fmt_bytes` is how many bytes the modelled controller accepts per write-track
before raising INTRQ.  0 means never raise it, which is the measurement that
says whether the loop counts for itself.
"""

import os, sys, collections

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))

import coco_tb as tb


def patch_fdc(FDC, fmt_bytes, log):
    """Model write-track as accept-and-discard, which is the whole of what a
    JV1 image needs: the file holds sector DATA and no address marks, so there
    is nothing in a track image worth storing."""

    orig_write = FDC.write

    def write(self, a, v):
        v &= 0xFF
        p = a & 0x1F
        if p == 0x0B and getattr(self, "formatting", False):
            self.fmt_cnt += 1
            if fmt_bytes and self.fmt_cnt >= fmt_bytes:
                self.formatting = False
                self.drq = 0
                self.xfer = 0
                self.busy = 0
                self.intrq = 1
                log.append(("fmt-end", self.track, self.fmt_cnt))
            return
        if p == 0x08 and (v >> 4) in (0xE, 0xF):
            self.type2 = 1
            self.formatting = True
            self.fmt_cnt = 0
            self.busy = 1
            self.drq = 1
            self.xfer = 1
            self.intrq = 0
            self.rnf = 0
            self.wp = 0
            log.append(("fmt-start", self.track, 0))
            return
        if p == 0x08 and (v >> 4) == 0xD and getattr(self, "formatting", False):
            self.formatting = False
            log.append(("fmt-forced", self.track, self.fmt_cnt))
        return orig_write(self, a, v)

    FDC.write = write


def main():
    dsk = sys.argv[1]
    fmt_bytes = int(sys.argv[2]) if len(sys.argv) > 2 else 0

    log = []
    patch_fdc(tb.FDC, fmt_bytes, log)

    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    m.fdc.allow_write = True          # a format has to be able to write
    m.fdc.formatting = False
    m.fdc.fmt_cnt = 0
    cfg = tb.Cfg()
    cpu = tb.CPU(m, cfg)
    m.cpu = cpu
    cpu.reset()
    m.ram[0x71] = 0x00

    def step(n, keys=None):
        if keys is not None:
            m.keys = keys
        lastc = cpu.cycles
        for _ in range(n):
            if not m.fdc.halt_req():
                cpu.get_and_call_next_op()
            elapsed = cpu.cycles - lastc
            lastc = cpu.cycles
            for _ in range(max(1, elapsed)):
                m.tick_video()
                m.fdc.tick()
                now = m.fdc.nmi_req()
                if now and not m.nmi_prev:
                    m.nmi_pending = True
                m.nmi_prev = now
            if m.nmi_pending:
                m.nmi_pending = False
                tb.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F:
                tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                tb.irq(cpu, m)

    step(6_000_000)
    print("--- after boot ---")
    for l in tb.screen_text(m)[:3]:
        print("   |" + l)

    for ch in "DSKINI 0":
        pos = tb.KEYPOS.get(ch.upper())
        if pos is None:
            continue
        step(12000, {pos})
        step(12000, set())
    step(12000, {tb.KEYPOS["\r"]})
    step(12000, set())

    m.fdc.log.clear()
    log.clear()
    step(8_000_000)

    print("--- after DSKINI 0 ---")
    for l in tb.screen_text(m)[:8]:
        print("   |" + l)

    kinds = collections.Counter(e[0] for e in m.fdc.log)
    print("\ncontroller commands:", dict(kinds))
    fk = collections.Counter(e[0] for e in log)
    print("write-track events:", dict(fk))
    starts = [e for e in log if e[0] == "fmt-start"]
    ends   = [e for e in log if e[0] in ("fmt-end", "fmt-forced")]
    print(f"tracks formatted: {len(starts)}   terminations: {len(ends)}")
    if ends:
        counts = collections.Counter(e[2] for e in ends)
        print("bytes accepted per track:", dict(counts))
    tracks = sorted({e[1] for e in starts})
    print("tracks seen:", tracks[:40], "..." if len(tracks) > 40 else "")
    print("sector writes:", len(m.fdc.writes),
          sorted({(t, s) for t, s, _ in m.fdc.writes})[:20])


if __name__ == "__main__":
    main()
