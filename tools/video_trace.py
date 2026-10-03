#!/usr/bin/env python3
"""Log the video mode a cartridge asks for, as it asks for it.

Dragon Fire comes up in the wrong colour mode on the board and flicks to the
right one for an instant when BREAK is pressed.  Both halves of that are
invisible from the RTL alone: the mode is five PIA1 port B bits plus the SAM's
three V bits, written at different times by different code, and nothing here
could say what the cartridge actually puts in them.

So: boot the real ROMs, enter the cartridge, and print every change of the
full mode word -- the VDG's own bits and the SAM's together.  Optionally press
BREAK part way through, which is the one input that changes what is on screen.

    python3 tools/video_trace.py /home/tazrog/Nextcloud/cart/dragonfire.ccc

Output is one line per change:
    <e_cycle> AG=x GM=nnn CSS=x  DDRB=xx  SAM_V=nnn F=nnnnnnn base=$xxxx TY=x
"""

import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))

import coco_tb as tb


class Sam:
    """The SAM's write-only control register, as sam.v decodes it.

    $FFC0-$FFDF: the address picks the bit (cpu_addr[4:1]) and the low address
    bit is the value.  Bits 0-2 are V0-V2, 3-9 are F0-F6, 10 is P1, 11-12 are
    R0-R1, 13-14 are M0-M1 and 15 is TY.
    """

    def __init__(self):
        self.reg = 0

    def write(self, a):
        bit = (a >> 1) & 0xF
        if a & 1:
            self.reg |= (1 << bit)
        else:
            self.reg &= ~(1 << bit)

    @property
    def v(self):     return self.reg & 7
    @property
    def f(self):     return (self.reg >> 3) & 0x7F
    @property
    def base(self):  return self.f << 9
    @property
    def ty(self):    return (self.reg >> 15) & 1


def run(cart, dsk, boot_cycles=6_000_000, run_cycles=4_000_000, break_at=None,
        rate=1.0):
    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    m.cart = open(cart, "rb").read()
    m.sam = Sam()

    # Teach the machine's bus about the SAM.  The real one is write-only and
    # ignores reads, which is what the stock read path already does.
    orig_write = m.write_byte
    orig_read  = m.read_byte

    def write_byte(a, v):
        a &= 0xFFFF
        if 0xFFC0 <= a < 0xFFE0:
            m.sam.write(a)
            return
        orig_write(a, v)

    # coco_tb maps the cartridge as 8 KB, which is all a .DSK-booting DECB
    # needs.  Dragon Fire is 16 KB, and the board gives it the whole window
    # from $C000 to $FEFF -- so without this the top half reads as open bus
    # and the trace would be of a different program.
    def read_byte(a):
        a &= 0xFFFF
        if 0xE000 <= a < 0xFF00 and len(m.cart) > 0x2000:
            return m.cart[a - 0xC000]
        return orig_read(a)

    m.write_byte = write_byte
    m.read_byte  = read_byte

    # SYNC.  The MC6809 package raises NotImplementedError for it, and Dragon
    # Fire uses it -- which is itself worth knowing, because SYNC is how a
    # cartridge locks its writes to the raster.  The FPGA's core implements it
    # (CPUSTATE_SYNC waits for NMI, FIRQ or IRQ to assert, whatever the mask),
    # so model that: stop here and let the outer loop advance the raster until
    # a line asserts.
    m.sync_wait = False

    cfg = tb.Cfg()
    cpu = tb.CPU(m, cfg)
    m.cpu = cpu
    # Patched into the live dispatch table rather than onto the class: the
    # table is built from the decorator metadata the package attaches to each
    # method, so replacing the method just drops the opcode out of it.
    cpu.opcode_dict[0x13] = (4, lambda opcode: setattr(m, "sync_wait", True))
    cpu.reset()
    m.ram[0x71] = 0x00

    ecyc = [0]
    last = [None]
    out = []
    rec = [False]

    def state():
        p1 = m.pia1
        # The VDG sees the pin, so a bit configured as an input is not driven
        # by the output register.  Colour BASIC leaves DDRB at $F8, which makes
        # every mode bit an output, but a cartridge is free to differ -- and if
        # it did, that alone would explain the wrong mode.
        pb = p1.orb & p1.ddrb
        return (
            (pb >> 7) & 1,          # AG
            (pb >> 4) & 7,          # GM2..GM0
            (pb >> 3) & 1,          # CSS
            p1.ddrb,
            m.sam.v, m.sam.f, m.sam.ty,
        )

    def emit(tag=""):
        s = state()
        if s != last[0]:
            out.append((ecyc[0], s, tag))
            last[0] = s

    # How long the CPU sat in SYNC, and which line woke it -- the two facts
    # that say whether a mode write is raster-locked and to what.
    syncs = [0, 0, 0]        # woken by NMI, FIRQ, IRQ
    ticks = [0.0]            # fractional video E cycles owed

    def step(n):
        lastc = cpu.cycles
        for _ in range(n):
            if m.sync_wait:
                # Advance the raster until a line asserts, then resume.  Capped
                # so a cartridge waiting on an interrupt this machine never
                # raises shows up as a hang rather than spinning forever.
                waited = 0
                while m.sync_wait and waited < 200_000:
                    m.tick_video()
                    m.fdc.tick()
                    ecyc[0] += 1
                    waited += 1
                    if m.fdc.nmi_req():
                        m.sync_wait = False; syncs[0] += 1
                    elif m.pia1.irq:
                        m.sync_wait = False; syncs[1] += 1
                    elif m.pia0.irq:
                        m.sync_wait = False; syncs[2] += 1
                if m.sync_wait:
                    out.append((ecyc[0], state(), "SYNC NEVER WOKE"))
                    m.sync_wait = False
                    return
            if not m.fdc.halt_req():
                cpu.get_and_call_next_op()
            elapsed = cpu.cycles - lastc
            lastc = cpu.cycles
            # `rate` is video E cycles per CPU cycle.  1.0 is the 0.9 MHz this
            # core has always run at; 0.5 is the SAM's R1 doubling, and R0 lies
            # between because it speeds up non-RAM cycles only.
            #
            # The raster does NOT speed up with the CPU -- on real hardware and
            # in this core the VDG runs from its own clock -- so this is the
            # only honest way to ask where a cartridge's writes land relative
            # to the picture.  Measuring at 1.0 when the cartridge has set R0
            # is measuring the wrong machine, which is how the colour-set
            # analysis went wrong the first time.
            ticks[0] += max(1, elapsed) * rate
            while ticks[0] >= 1.0:
                ticks[0] -= 1.0
                m.tick_video()
                m.fdc.tick()
                now = m.fdc.nmi_req()
                if now and not m.nmi_prev:
                    m.nmi_pending = True
                m.nmi_prev = now
                ecyc[0] += 1
            if rec[0]:
                emit()
            if m.nmi_pending:
                m.nmi_pending = False
                tb.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F:
                tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                tb.irq(cpu, m)

    step(boot_cycles)
    rec[0] = True
    emit("boot")

    # Enter the cartridge the way the CART FIRQ handler does.
    m.ram[0x71] = 0x00
    # A "DK" cartridge is an AUTOSTART one: the ROM's CART handler tests for
    # that signature at $C000 and enters at $C002.  Entering at $C000 instead
    # executes the signature itself -- $44 is LSRA and $4B is not an
    # instruction at all -- so the machine is off the rails before the game's
    # first byte.  Downland is one of these, which is why tracing it produced
    # nothing: it was never running.
    entry = 0xC002 if bytes(m.cart[:2]) == b"DK" else 0xC000
    cpu.program_counter.set(entry)
    print(f"# cart entry ${entry:04X}"
          f"{'  (DK autostart)' if entry == 0xC002 else ''}")
    emit("enter-cart")

    if break_at is None:
        step(run_cycles)
    else:
        step(break_at)
        emit("pre-break")
        # BREAK is row 6, column 2 of the matrix.
        m.keys = {(6, 2)}
        step(120_000)
        emit("break-down")
        m.keys = set()
        step(run_cycles - break_at - 120_000)
        emit("break-up")

    print(f"# rate {rate}  SYNC wakeups: NMI {syncs[0]}  FIRQ {syncs[1]}  "
          f"IRQ {syncs[2]}  SAM reg ${m.sam.reg:04X} "
          f"(R0={(m.sam.reg>>11)&1} R1={(m.sam.reg>>12)&1})")
    return out


MODE = {
    # AG=0 is alphanumeric/semigraphics; AG=1 picks one of these by GM.
    0: "CG1   64x64x4   16 bytes/row",
    1: "RG1   128x64x2  16 bytes/row",
    2: "CG2   128x64x4  32 bytes/row",
    3: "RG2   128x96x2  16 bytes/row",
    4: "CG3   128x96x4  32 bytes/row",
    5: "RG3   128x192x2 16 bytes/row",
    6: "CG6   128x192x4 32 bytes/row",
    7: "RG6   256x192x2 32 bytes/row",
}


def main():
    cart = sys.argv[1]
    # 0 means "do not press BREAK", so the later arguments can be given
    # without inventing a cycle count.
    brk = int(sys.argv[2]) if len(sys.argv) > 2 else None
    if brk == 0:
        brk = None
    dsk = sys.argv[3] if len(sys.argv) > 3 else \
        "/home/tazrog/Nextcloud/gw_gui/ghana.dsk"
    rate = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
    rows = run(cart, dsk, break_at=brk, rate=rate)
    print(f"{'E cycle':>10}  AG GM CSS  DDRB  SAM_V  base   TY  mode")
    for ecyc, (ag, gm, css, ddrb, v, f, ty), tag in rows:
        mode = MODE[gm] if ag else "alpha / semigraphics"
        print(f"{ecyc:>10}   {ag}  {gm}   {css}   ${ddrb:02X}    {v}   "
              f"${f<<9:04X}   {ty}  {mode}   {tag}")
    print(f"\n{len(rows)} mode changes")


if __name__ == "__main__":
    main()
