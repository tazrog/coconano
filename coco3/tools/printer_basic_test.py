#!/usr/bin/env python3
"""printer_rx.v against the real Color BASIC printer routine.

    python3 tools/printer_basic_test.py

Boots the real ROMs in sim/coco_tb.py's machine, types a short program,
then LLIST and PRINT #-2, and runs every write to $FF20 and read of $FF22
through a line-by-line port of printer_rx.v.  The printer's BUSY line is
driven the way sd_store drives it -- high for a while after the first byte
of a job (the FAT hunt), and again every so often (a sector going out) --
so BASIC's own wait loops are exercised too.

Also run with BASIC's other baud rates (POKE 150) and at double speed
(the SAM's R1, POKE 65495), since the decoder counts writes and must not
care how far apart they are; and with SOUND playing, which writes $FF20
thousands of times and must decode as nothing.  And EDTASM+, if its ROM is
in ../cart: H prints the source and A /LP the assembly listing.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "sim"))
import coco_tb   # noqa: E402

CLK_PER_E = 30                   # 27 MHz / the E clock, near enough
POLL_WIN = (1 << 19) - 1         # printer_rx.v: since_poll saturates here


class PrinterRx:
    """printer_rx.v, transliterated; time is counted in 27 MHz clocks."""
    def __init__(self):
        self.last_poll = -10 ** 12
        self.line = 1
        self.n = 0
        self.sh = 0
        self.out = bytearray()
        self.at = []                      # the clock each character ended on

    def pb_read(self, clk):
        self.last_poll = clk

    def pa_write(self, clk, pa1):
        polled = (clk - self.last_poll) < POLL_WIN
        if self.n == 0:
            if self.line and not pa1 and polled:
                self.n = 1
        elif self.n == 9:
            self.n = 0
            if pa1:
                self.out.append(self.sh)
                self.at.append(clk)
        else:
            self.sh = (self.sh >> 1) | (pa1 << 7)
            self.n += 1
        self.line = pa1


class Rig(coco_tb.Machine):
    def __init__(self, dsk):
        super().__init__(dsk)
        self.prn = PrinterRx()
        self.busy_until = 0
        self.nbytes = 0

    def clk(self):
        return self.cpu.cycles * CLK_PER_E

    def read_byte(self, a):
        a &= 0xFFFF
        if a == 0xFF22 and self.pia1.crb & 4:
            self.prn.pb_read(self.clk())
            busy = 1 if self.cpu.cycles < self.busy_until else 0
            self.pia1.pb_in = 0x04 | busy
        return super().read_byte(a)

    def write_byte(self, a, v):
        a &= 0xFFFF
        if a == 0xFF20 and self.pia1.cra & 4:
            before = len(self.prn.out)
            self.prn.pa_write(self.clk(), (v >> 1) & 1)
            if len(self.prn.out) > before:
                # BUSY as sd_store raises it: long for a job's first byte,
                # a little for every 40th (a sector going out)
                self.nbytes += 1
                if self.nbytes == 1:
                    self.busy_until = self.cpu.cycles + 60000
                elif self.nbytes % 40 == 0:
                    self.busy_until = self.cpu.cycles + 3000
        super().write_byte(a, v)


def run(commands, label, cycles=6_000_000):
    m = Rig(os.path.join(ROOT, "..", "disks", "frogger.dsk")
            if os.path.exists(os.path.join(ROOT, "..", "disks", "frogger.dsk"))
            else __file__)
    cpu = coco_tb.CPU(m, coco_tb.Cfg())
    m.cpu = cpu
    cpu.reset()
    m.ram[0x71] = 0x00

    def step(n, keys=None):
        if keys is not None:
            m.keys = keys
        last = cpu.cycles
        for _ in range(n):
            cpu.get_and_call_next_op()
            elapsed = cpu.cycles - last
            last = cpu.cycles
            for _ in range(max(1, elapsed)):
                m.tick_video()
            if m.pia1.irq and not cpu.F:
                coco_tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                coco_tb.irq(cpu, m)

    step(3_000_000)
    for cmd in commands:
        for ch in cmd:
            k = coco_tb.keys_for(ch)
            if k is None:
                continue
            step(25000, k)
            step(25000, set())
        step(cycles if cmd.startswith(("LLIST", "PRINT#", "SOUND", "FOR")) else 300000)
    return m


def run_edtasm(image, keys):
    """EDTASM+ in the cartridge window, entered as its FIRQ would, and typed at."""
    class Edt(Rig):
        def read_byte(self, a):
            a &= 0xFFFF
            if 0xC000 <= a < 0xFF00:
                return image[a - 0xC000]
            return super().read_byte(a)
    m = Edt(__file__)
    cpu = coco_tb.CPU(m, coco_tb.Cfg())
    m.cpu = cpu
    cpu.reset()
    m.ram[0x71] = 0x00

    def step(n, k=None):
        if k is not None:
            m.keys = k
        last = cpu.cycles
        for _ in range(n):
            cpu.get_and_call_next_op()
            el = cpu.cycles - last
            last = cpu.cycles
            for _ in range(max(1, el)):
                m.tick_video()
            if m.pia1.irq and not cpu.F:
                coco_tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                coco_tb.irq(cpu, m)

    step(3_000_000)
    cpu.program_counter.set(0xC000)
    step(2_000_000)
    for cmd in keys:
        for ch in cmd:
            k = {(6, 2)} if ch == "\x03" else coco_tb.keys_for(ch)   # \x03 BREAK
            if k:
                step(25000, k)
                step(25000, set())
        step(500000)
    step(12_000_000)
    return bytes(m.prn.out)


FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def main():
    coco_tb.CPU = coco_tb._load_cpu()
    prog = ['10 PRINT "HELLO"\r', '20 FOR I=1 TO 3:PRINT I:NEXT\r']
    want = b'10 PRINT "HELLO"\r20 FOR I=1 TO 3:PRINT I:NEXT\r'

    print("LLIST at the default 600 baud")
    m = run(prog + ["LLIST\r"], "llist")
    print("   got %r" % bytes(m.prn.out))
    check(bytes(m.prn.out) == want, "LLIST decodes to the program, CR line ends")

    print('PRINT #-2 at 2400 baud (POKE 150,18) and double speed (POKE 65495,0)')
    m = run(["POKE150,18\r", "POKE65495,0\r", 'PRINT#-2,"ABC";123\r'], "fast")
    print("   got %r" % bytes(m.prn.out))
    check(bytes(m.prn.out) == b"ABC 123 \r", "PRINT #-2 decodes, at another baud and speed")

    def rate(m):
        a = m.prn.at
        return (len(a) - 1) / ((a[-1] - a[0]) / 27e6) if len(a) > 2 else 0

    print("speed: 600 baud as it comes, and POKE 150,1")
    slow = run(['PRINT#-2,"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"\r'], "slow")
    fast = run(["POKE150,1\r", 'PRINT#-2,"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"\r'], "p1")
    print("   %.0f characters a second, and %.0f with POKE 150,1" % (rate(slow), rate(fast)))
    check(bytes(fast.prn.out) == b"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789\r",
          "POKE 150,1 still decodes")
    check(rate(fast) > 5 * rate(slow), "and is several times quicker")

    print("SOUND, which writes $FF20 thousands of times")
    m = run(["SOUND100,20\r"], "sound", cycles=2_000_000)
    print("   got %r" % bytes(m.prn.out))
    check(len(m.prn.out) == 0, "SOUND prints nothing")

    print("random DAC writes, the printer bit with them: POKE 65312,RND(256)-1")
    m = run(["FORI=0TO255:POKE65312,RND(256)-1:NEXT\r"], "poke", cycles=4_000_000)
    print("   got %r" % bytes(m.prn.out))
    check(len(m.prn.out) == 0, "nothing, because no BUSY poll came before them")
    # and the same writes WITH a poll before each, to show the gate is what
    # stopped them: the decoder alone would have framed characters
    m.prn = PrinterRx()
    x = 12345
    for i in range(256):
        x = (x * 1103515245 + 12345) & 0x7FFFFFFF
        m.prn.pb_read(0)
        m.prn.pa_write(1, (x >> 16) & 1)
    check(len(m.prn.out) > 0, "(without the gate the same writes frame as %d characters)"
          % len(m.prn.out))

    # EDTASM+ prints through BASIC's own routine too: H for the source, and
    # A /LP for the assembler's listing.  Its ROM is not part of the project,
    # so this runs only if ../cart/edtasm.ccc is there.
    edt = os.path.join(ROOT, "..", "cart", "edtasm.ccc")
    if os.path.exists(edt):
        print("EDTASM+: H#:* and A /LP")
        out = run_edtasm(open(edt, "rb").read(),
                         ["I\r", " LDA #1\r", " RTS\r", "\x03", "H#:*\r", "\r"])
        print("   got %r" % out)
        check(out == b"00100  LDA #1\r00110  RTS\r", "H prints the source")
        out = run_edtasm(open(edt, "rb").read(),
                         ["I\r", " LDA #1\r", " RTS\r", "\x03", "A /LP/IM\r", "\r"])
        print("   got %r" % out)
        check(out.startswith(b"0814 86   01       00100  LDA #1\r")
              and b"TOTAL ERRORS" in out, "A /LP prints the assembly listing")
    else:
        print("(no ../cart/edtasm.ccc: EDTASM not tried)")

    print("PRINTER/BASIC TEST " + ("ALL PASSED" if not FAILS else "FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
