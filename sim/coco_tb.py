#!/usr/bin/env python3
"""Run the real CoCo 2 ROMs against a Python port of the FPGA's disk controller.

There is no Verilog simulator on this machine, so every change to fdc1793.v has
had to be argued rather than tested.  This closes that gap for the one part
that matters: it boots Color BASIC and Disk Extended Color BASIC out of the
same ROM images the bitstream carries, points them at a real .DSK, types DIR,
and reports what happens.

The FDC model below is a line-by-line port of src/io/fdc1793.v -- if the two
disagree the model is wrong, not the hardware.  Everything else (PIA, SAM,
video) is stubbed to the minimum that lets the ROM boot.

    PYTHONPATH=<mc6809> python3 sim/coco_tb.py ../disks/frogger.dsk
"""

import sys, os

ROMS = os.path.join(os.path.dirname(__file__), "..", "..", "roms")


# --------------------------------------------------------------------------
# WD1793 subset -- port of src/io/fdc1793.v
# --------------------------------------------------------------------------
class FDC:
    FETCH_CYCLES = 900          # E cycles the SD read takes, ~1 ms

    # INTRQ after the last byte: fdc1793.v raises it in the same clock as the
    # CPU's read of byte 255, and a real 6809 cannot take an NMI raised in an
    # instruction's last cycle until the END OF THE NEXT one -- so the STA ,X+
    # after that LDA $FF4B stores the byte, and then the NMI ends the loop.
    # The model services interrupts at every instruction boundary, so raised
    # at once it took the NMI between the LDA and the STA and lost the last
    # byte of every sector.  Nothing noticed for months: a lost byte in a
    # directory or a picture shows as nothing much.  NitrOS-9's boot track
    # has code there (found 2026-09-29).  Six E cycles outlasts the rest of any
    # LDA and ends inside the STA, which is 4 cycles at the least.
    END_DLY = 6

    def __init__(self, image, spt=18, end_dly=None, use_halt=True):
        # end_dly / use_halt can also reproduce the earlier design, which
        # raised INTRQ a longer time after the last byte and expected HALT to
        # hold the CPU at the top of the loop in the meantime.
        self.end_dly_len = self.END_DLY if end_dly is None else end_dly
        self.use_halt = use_halt
        self.end_dly = 0
        self.img = bytearray(image)   # writable: SAVE modifies it
        self.spt = spt
        self.hdr = len(image) % 256
        self.track = 0; self.sector = 1; self.data = 0; self.dskreg = 0
        self.busy = 0; self.drq = 0; self.intrq = 0
        self.rnf = 0; self.seek_err = 0; self.lost = 0
        self.type2 = 0; self.wp = 0; self.xfer = 0
        self.rd_idx = 0; self.reading = 0
        self.wr_idx = 0; self.writing = 0
        self.wpend = 0            # E cycles left on the card write
        self.writes = []          # (track, sector, bytes) actually stored
        self.allow_write = False  # off by default: matches the shipped FDC
        self.buf = bytearray(256)
        self.pending = 0            # E cycles left on the "SD" fetch
        self.reqs = 0; self.last_t = 0; self.last_s = 0; self.last_err = 0
        self.idx_cnt = 0        # index hole, as on the hardware
        self.mounted = True
        self.log = []

    # --- status ----------------------------------------------------------
    def status(self):
        if self.type2:
            return ((0 if self.mounted else 1) << 7 | self.wp << 6 | 0 << 5 |
                    self.rnf << 4 | 0 << 3 | self.lost << 2 |
                    self.drq << 1 | self.busy)
        # bit 1 in Type I status is the index hole; DECB never reads it, but
        # the model tracks the hardware rather than only the parts in use.
        index = 1 if (self.mounted and self.idx_cnt < 40) else 0
        return ((0 if self.mounted else 1) << 7 | 0 << 6 | 1 << 5 |
                self.seek_err << 4 | 0 << 3 | (1 if self.track == 0 else 0) << 2 |
                index << 1 | self.busy)

    def read(self, a):
        # Reading the status register clears INTRQ, as the WD1793 does and as
        # fdc1793.v now does.
        if (a & 0x1F) == 0x08:
            self.intrq = 0
        a &= 0x1F
        if a == 0x08:
            v = self.status(); self.intrq = 0; return v
        if a == 0x09: return self.track
        if a == 0x0A: return self.sector
        if a == 0x0B:
            if self.reading:
                v = self.buf[self.rd_idx]
                if self.rd_idx == 0xFF:
                    self.reading = 0; self.drq = 0
                    if self.end_dly_len:
                        self.end_dly = self.end_dly_len
                    else:
                        self.intrq = 1; self.xfer = 0
                    self.log.append(("sector-complete",))
                else:
                    self.rd_idx += 1
                return v
            return self.data
        return 0xFF

    def write(self, a, v):
        a &= 0x1F
        if a == 0x00: self.dskreg = v; return
        if a == 0x09: self.track = v; return
        if a == 0x0A: self.sector = v; return
        if a == 0x0B:
            # bytes the CPU is feeding a write-sector command
            if self.writing:
                self.buf[self.wr_idx] = v
                if self.wr_idx == 0xFF:
                    # RS-DOS's write loop leaves only by NMI, so INTRQ goes up
                    # on this byte.  BUSY stays set until the card has it,
                    # which is what RS-DOS waits on before the next command.
                    self.writing = 0; self.drq = 0
                    self.xfer = 0; self.intrq = 1
                    self.wpend = self.FETCH_CYCLES
                else:
                    self.wr_idx += 1
                return
            self.data = v
            return
        if a != 0x08: return

        self.intrq = 0; self.rnf = 0; self.lost = 0; self.wp = 0
        c = v >> 4
        if c == 0x0:                                   # restore
            self.track = 0; self.type2 = 0; self.busy = 0
            self.intrq = 1; self.seek_err = 0
        elif c == 0x1:                                 # seek
            self.track = self.data; self.type2 = 0; self.busy = 0; self.intrq = 1
        elif c in (0x2, 0x3):
            self.type2 = 0; self.busy = 0; self.intrq = 1
        elif c in (0x4, 0x5):
            self.track = (self.track + 1) & 0xFF
            self.type2 = 0; self.busy = 0; self.intrq = 1
        elif c in (0x6, 0x7):
            if self.track: self.track -= 1
            self.type2 = 0; self.busy = 0; self.intrq = 1
        elif c in (0x8, 0x9):                          # read sector
            self.type2 = 1
            if self.mounted:
                self.busy = 1; self.reading = 0; self.xfer = 1
                self.rd_idx = 0; self.pending = self.FETCH_CYCLES
                self.reqs += 1; self.last_t = self.track; self.last_s = self.sector
                self.log.append(("read", self.track, self.sector))
            else:
                self.busy = 0; self.rnf = 1; self.intrq = 1; self.xfer = 0
        elif c in (0xA, 0xB):                          # write sector
            self.type2 = 1
            if not self.allow_write:
                self.busy = 0; self.wp = 1; self.intrq = 1
            elif self.mounted:
                self.busy = 1; self.writing = 1; self.xfer = 1
                self.wr_idx = 0; self.drq = 1
                self.log.append(("write", self.track, self.sector))
            else:
                self.busy = 0; self.rnf = 1; self.intrq = 1; self.xfer = 0
        elif c == 0xC:                                 # read address
            self.type2 = 1; self.busy = 0; self.rnf = 1; self.intrq = 1
        elif c == 0xD:                                 # force interrupt
            self.busy = 0; self.drq = 0; self.reading = 0
            self.type2 = 0; self.xfer = 0; self.intrq = 1
            self.log.append(("force-interrupt",))
        else:
            self.type2 = 1; self.busy = 0; self.wp = 1; self.intrq = 1

    def _store(self):
        """Put the collected sector into the image, as the card write would."""
        t, s = self.track, self.sector
        off = ((t * self.spt) + (s - 1)) * 256 + self.hdr
        ok = (self.mounted and 1 <= s <= self.spt and t < 80
              and off + 256 <= len(self.img))
        if ok:
            self.img[off:off + 256] = self.buf
            self.writes.append((t, s, bytes(self.buf)))
        else:
            self.rnf = 1
        self.busy = 0        # INTRQ went up when the last byte arrived

    # --- the sd_store side ------------------------------------------------
    def halt_req(self):
        # fdc1793.v's halt_req: a read waiting on the card, halt enabled.  On
        # by default since 2026-09-29, as the RTL now drives HALT.  The
        # END_DLY window after the last byte is not a wait for the card, so it
        # does not halt (in the RTL, INTRQ and xfer change in that clock).
        return (self.use_halt and bool(self.dskreg & 0x80) and self.xfer and self.type2
                and not self.writing and not self.drq and not self.intrq
                and not self.end_dly)

    def tick(self):
        """One E cycle."""
        self.idx_cnt = 0 if self.idx_cnt >= 2000 else self.idx_cnt + 1
        if self.end_dly:
            self.end_dly -= 1
            if self.end_dly == 0:
                self.intrq = 1; self.xfer = 0
        if self.wpend:
            self.wpend -= 1
            if self.wpend == 0:
                self._store()
        if self.pending:
            self.pending -= 1
            if self.pending == 0:
                t, s = self.track, self.sector
                ok = (self.mounted and 1 <= s <= self.spt and t < 80)
                off = ((t * self.spt) + (s - 1)) * 256 + self.hdr
                ok = ok and off + 256 <= len(self.img)
                self.busy = 0
                self.last_err = 0 if ok else 1
                if ok:
                    self.buf[:] = self.img[off:off + 256]
                    self.reading = 1; self.rd_idx = 0; self.drq = 1
                else:
                    self.rnf = 1; self.intrq = 1; self.reading = 0; self.xfer = 0

    def nmi_req(self):
        # Matches fdc1793.v: the CoCo's NMI is gated by type II as well, so a
        # type I command raising INTRQ does not pull it.  The model omitted
        # that for a long time, which is one reason it never reproduced the
        # mount fault.
        return bool(self.dskreg & 0x80) and bool(self.intrq) and bool(self.type2)


# --------------------------------------------------------------------------
# MC6821 -- port of src/io/pia6821.v
# --------------------------------------------------------------------------
class PIA:
    """One 6821. Mirrors pia6821.v, including the port A / port B readback
    asymmetry and the "reading the data register clears the flags" behaviour
    the whole interrupt scheme depends on."""

    def __init__(self, name):
        self.name = name
        self.ddra = self.ora = self.cra = 0
        self.ddrb = self.orb = self.crb = 0
        self.pa_in = 0xFF
        self.pb_in = 0xFF
        self.ca1 = 1
        self.cb1 = 1
        self._ca1_d = 1
        self._cb1_d = 1

    # CA2/CB2 as outputs; input mode reads back as 1, as in the Verilog
    @property
    def ca2(self):
        return (self.cra >> 3) & 1 if (self.cra >> 5) & 1 else 1

    @property
    def cb2(self):
        return (self.crb >> 3) & 1 if (self.crb >> 5) & 1 else 1

    def set_ca1(self, v):
        rising = self.cra & 2
        if (v and not self._ca1_d) if rising else (self._ca1_d and not v):
            self.cra |= 0x80
        self._ca1_d = v

    def set_cb1(self, v):
        rising = self.crb & 2
        if (v and not self._cb1_d) if rising else (self._cb1_d and not v):
            self.crb |= 0x80
        self._cb1_d = v

    def read(self, rs):
        if rs == 0:
            if self.cra & 4:
                self.cra &= ~0xC0          # reading port A clears its flags
                # Pins driven as outputs read back what drives them (the DAC
                # bits on PIA1): Canyon Climber toggles its footstep with
                # LDB $FF20 / EORB #$40 / STB $FF20.
                return ((self.ora & self.ddra) | (self.pa_in & ~self.ddra)) & 0xFF
            return self.ddra
        if rs == 1:
            return self.cra
        if rs == 2:
            if self.crb & 4:
                self.crb &= ~0xC0          # reading port B clears its flags
                return (self.orb & self.ddrb) | (self.pb_in & ~self.ddrb) & 0xFF
            return self.ddrb
        return self.crb

    def write(self, rs, v):
        v &= 0xFF
        if rs == 0:
            if self.cra & 4: self.ora = v
            else:            self.ddra = v
        elif rs == 1:
            self.cra = (self.cra & 0xC0) | (v & 0x3F)
        elif rs == 2:
            if self.crb & 4: self.orb = v
            else:            self.ddrb = v
        else:
            self.crb = (self.crb & 0xC0) | (v & 0x3F)

    @property
    def irq(self):
        return bool((self.cra & 0x80 and self.cra & 1) or
                    (self.cra & 0x40 and self.cra & 8) or
                    (self.crb & 0x80 and self.crb & 1) or
                    (self.crb & 0x40 and self.crb & 8))


# --------------------------------------------------------------------------
# Cassette input -- the bit generation from tape_player.v
# --------------------------------------------------------------------------
class Tape:
    """Turns a CAS byte stream into transitions on PIA1 PA0.

    Bits are least significant first, one full cycle each: 2400 Hz for a 1,
    1200 Hz for a 0.  Timed in E cycles here rather than pixel clocks, which is
    the only difference from the hardware.
    """
    E_HZ = 900_000

    # The hardware does not stream the file: it pulls 256-byte windows off the
    # card into a local buffer.  That machinery is modelled here too, because
    # every tape fault so far has been in it rather than in the tone timing.
    WINDOW = 256
    FETCH_E = 900          # E cycles for a card read, about 1 ms

    def __init__(self, data, windowed=True):
        self.data = data
        self.windowed = windowed
        self.tbuf = bytearray(self.WINDOW)
        self.play_base = 0
        self.fetch_at = 0
        self.fetch_timer = 0
        self.have = False
        self.copy_done = False
        self.gaps = 0
        self.copies = 0
        self.pos = 0
        self.bit = 0
        self.phase = 0
        self.tick = 0
        self.level = 1
        self.motor = False
        self.fetch_timer = self.FETCH_E if windowed else 0
        self.half1 = self.E_HZ // 4800        # a 1 bit is 2400 Hz
        self.half0 = self.E_HZ // 2400        # a 0 bit is 1200 Hz
        self.done = False

    def rewind(self):
        self.pos = self.bit = self.phase = self.tick = 0
        self.level = 1
        self.done = False
        self.play_base = 0
        self.have = False
        self.copy_done = False
        self.fetch_at = 0
        self.fetch_timer = self.FETCH_E

    def _window(self):
        """The byte the player would see, out of its own copied window."""
        return self.tbuf[self.pos - self.play_base]

    def tick_e(self):
        if self.windowed:
            # the card read runs in the background, as on hardware
            if self.fetch_timer:
                self.fetch_timer -= 1
                if self.fetch_timer == 0:
                    self.have = True
            # first window
            if not self.copy_done and self.have:
                base = self.fetch_at
                chunk = self.data[base:base + self.WINDOW]
                self.tbuf[:len(chunk)] = chunk
                self.copy_done = True
                self.copies += 1
        if not self.motor or self.done:
            return
        byte = self.data[self.pos]
        half = self.half1 if (byte >> self.bit) & 1 else self.half0
        self.tick += 1
        if self.tick >= half:
            self.tick = 0
            if self.phase == 0:
                self.phase = 1
                self.level = 0
            else:
                self.phase = 0
                self.level = 1
                self.bit += 1
                if self.bit == 8:
                    self.bit = 0
                    self.pos += 1
                    if self.pos >= len(self.data):
                        self.done = True
                    elif self.windowed and self.pos - self.play_base >= self.WINDOW:
                        # window boundary: swap in the copy, ask for the next
                        if not self.copy_done:
                            self.gaps += 1          # would stall the tape here
                        self.play_base += self.WINDOW
                        self.copy_done = False
                        self.have = False
                        self.fetch_at = self.play_base + self.WINDOW
                        self.fetch_timer = self.FETCH_E


# --------------------------------------------------------------------------
# Machine
# --------------------------------------------------------------------------
# CoCo keyboard matrix: position = row*8 + col (service manual 4.8)
ROWS = ["@ABCDEFG", "HIJKLMNO", "PQRSTUVW", "XYZ\x5e\x0a\x08\x09 ",
        "01234567", "89:;,-./"]
KEYPOS = {}
for r, s in enumerate(ROWS):
    for c, ch in enumerate(s):
        KEYPOS[ch] = (r, c)
KEYPOS["\r"] = (6, 0)          # ENTER
SHIFTPOS = (6, 7)

# The shifted characters, so a test can type a string literal.  Without these
# a quote mark could not be sent at all, and every test that wanted one --
# SAVE"NAME", OPEN"O" -- got ?TM ERROR from an unquoted command instead, which
# looks like a disk fault and is not one.
#
# These are the CoCo's own shift pairs, not a PC's: " is SHIFT-2 and @ is
# unshifted, which is the whole reason the keyboard bridge carries two
# matrices.
SHIFTED = {'"': '2', '!': '1', '#': '3', '$': '4', '%': '5', '&': '6',
           "'": '7', '(': '8', ')': '9', '*': ':', '+': ';', '=': '-',
           '<': ',', '>': '.', '?': '/'}


def keys_for(ch):
    """The matrix positions to hold down for one character, or None."""
    if ch in SHIFTED:
        return {KEYPOS[SHIFTED[ch]], SHIFTPOS}
    p = KEYPOS.get(ch.upper())
    return None if p is None else {p}


class Machine:
    def __init__(self, dsk):
        self.ram = bytearray(0x10000)
        rom = open(f"{ROMS}/extbas11.rom", "rb").read() + \
              open(f"{ROMS}/bas13.rom", "rb").read()
        self.rom = rom                                   # $8000-$BFFF
        try:
            cart = open(f"{ROMS}/Backup/disk11.rom", "rb").read()
        except OSError:
            cart = open(f"{ROMS}/disk11.rom", "rb").read()
        self.cart = cart                                 # $C000-$DFFF
        self.fdc = FDC(open(dsk, "rb").read())
        self.pia0 = PIA("pia0")
        self.pia1 = PIA("pia1")
        # PB2 high tells Colour BASIC this is a 64K machine, as the board does
        self.pia1.pb_in = 0x04
        self.raster = 0            # E cycles into the field
        self.tape = None           # set by the caller for a CLOAD test
        self.keys = set()
        self.sam_ctrl = 0
        # --- joystick ---------------------------------------------------------
        # Four axes, SEVEN bits each, 64 = centred, 127 = hard over, and two
        # fire buttons.  Seven because the DAC's top step sits below the pot's
        # end of travel, so the comparator is still high at DAC 63 when the
        # stick is pushed all the way -- see coco_joystick.v.
        #
        # PA7 was tied high, which is a stick jammed at one end for ever.  Any
        # cartridge that reads a stick before it will start -- and a title screen
        # waiting for a button is most of them -- then sat there, so a trace of it
        # caught the polling loop and never the game.  That is exactly what
        # happened to Downland and Canyon Climber.
        self.joy = [64, 64, 64, 64]     # right X, right Y, left X, left Y
        self.fire = set()               # 0 = right button, 1 = left
        self.cpu = None
        self.nmi_prev = False
        self.nmi_pending = False
        self.nmis = 0
        self.irqs = 0
        self.firqs = 0
        self.cart_irq_done = False

    # --- keyboard ---------------------------------------------------------
    def kb_rows(self):
        # a column is driven low only where port B is an output holding 0
        out = 0x7F
        for (r, c) in self.keys:
            driven_low = ((self.pia0.ddrb >> c) & 1) and not ((self.pia0.orb >> c) & 1)
            if driven_low:
                out &= ~(1 << r) & 0x7F
        # The fire buttons sit in parallel with keyboard rows 0 and 1, exactly as
        # they do on real hardware -- which is why a joystick button can register
        # as a keypress on a CoCo.  coco2_top.v composes PA the same way:
        # kb_rows[1] & joy_fire_left_n, kb_rows[0] & joy_fire_right_n.
        for b in self.fire:
            out &= ~(1 << b) & 0x7F
        return out

    def joy_cmp(self):
        # PIA0 PA7, the joystick comparator.  coco_joystick.v is
        #     cmp_r <= (axis > {dac, 1'b0})
        # with the axis chosen by {PIA0 CB2, CA2} -- the same two lines that
        # select the sound multiplexer, which is why reading a stick interrupts
        # the audio.  The DAC is PIA1 port A bits 7..2, and only the bits DDRA
        # has as outputs.
        dac = ((self.pia1.ora & self.pia1.ddra) >> 2) & 0x3F
        sel = ((self.pia0.cb2 & 1) << 1) | (self.pia0.ca2 & 1)
        return 1 if self.joy[sel] > (dac << 1) else 0

    # --- video timing, which is where the interrupts come from ------------
    # 0.9 MHz E, a 15.734 kHz VDG line and a 262-line field: HS on PIA0 CA1
    # and FS on CB1, exactly as mc6847.v drives them.  Without these the CPU
    # never takes an interrupt at all, which is the whole point of adding this.
    LINE_E  = 57        # E cycles per VDG scanline
    FIELD_L = 262       # scanlines per field
    # MC6847 raster, from XRoar's mc6847.h (in its half-pixel units, 912 a
    # line and so 16 an E cycle).  A line starts at the HS falling edge; HS is
    # low for tWHS = 64 units = 4 E cycles; the first active pixel is 254
    # units = 15.875 E cycles after the fall.  Active lines are 38..229 and FS
    # falls as line 230 begins, rising again at line 0.
    #
    # This used to put HS at the END of the line and FS 24 lines after the
    # active area, which is harmless to anything that only counts interrupts
    # and wrong for a cartridge that paints with its CPU loop, like Dragonfire.
    HS_E    = 4         # HS low for E cycles 0..3 of each line
    VBLANK  = 230       # FS asserted from this line on
    V_ACT   = 38        # first active line
    H_ACT_E = 15.875    # first active pixel, E cycles after HS falls

    def tick_video(self):
        self.raster += 1
        if self.raster >= self.LINE_E * self.FIELD_L:
            self.raster = 0
        line = self.raster // self.LINE_E
        col  = self.raster % self.LINE_E
        self.pia0.set_ca1(0 if col < self.HS_E else 1)          # HS, active low
        self.pia0.set_cb1(0 if line >= self.VBLANK else 1)      # FS, active low
        self.pia0.pa_in = (self.joy_cmp() << 7) | self.kb_rows()
        # the cartridge line is held high for a disk ROM, as the top level does
        self.pia1.set_cb1(1)
        if self.tape is not None:
            # motor is PIA1 CA2, and only counts when CA2 is an output
            self.tape.motor = bool((self.pia1.cra >> 5) & 1) and bool(self.pia1.ca2)
            self.tape.tick_e()
            self.pia1.pa_in = (self.pia1.pa_in & 0xFE) | self.tape.level

    # --- bus --------------------------------------------------------------
    # --- the SAM's 32K page select ---------------------------------------
    # $FFC0-$FFDF is write-only and bit-addressed: the address picks the bit
    # (cpu_addr[4:1]) and its low bit is the value.  Bit 10 is P1.
    #
    # In map type 0 (TY=0) the CPU's RAM window is $0000-$7FFF -- 32K of a 64K
    # array -- and P1 chooses which half it lands on.  The model used to ignore
    # this completely and index self.ram by the CPU address, which silently
    # pinned every machine to the lower half.  (Canyon Climber sets P1, but in
    # 16K mode, where it has no effect -- see below.)
    def ram_addr(self, a):
        if self.sam_ctrl & 0x8000:          # TY=1: all 64K, linear, P1 unused
            return a & 0xFFFF
        # P1 only selects a half in 64K mode (M=10).  Color BASIC writes $FFD5
        # at reset while M=01, so honouring P1 there moved the text screen to
        # $8400 and every screen dump read all '@'.
        if (self.sam_ctrl >> 13) & 3 != 2:
            return a & 0x7FFF
        return (((self.sam_ctrl >> 10) & 1) << 15) | (a & 0x7FFF)

    def read_byte(self, a):
        a &= 0xFFFF
        if a < 0x8000: return self.ram[self.ram_addr(a)]
        if a < 0xC000: return self.rom[a - 0x8000]
        if a >= 0xFFF0: return self.rom[0x3FF0 + (a & 0x0F)]
        if a >= 0xFF00:
            p = a & 0xFF
            if p < 0x20: return self.pia0.read(p & 3)
            if p < 0x40: return self.pia1.read(p & 3)
            if p < 0x60: return self.fdc.read(a)
            return 0xFF
        if a < 0xE000: return self.cart[a - 0xC000]
        return 0xFF

    def read_word(self, a):
        return (self.read_byte(a) << 8) | self.read_byte(a + 1)

    def write_byte(self, a, v):
        a &= 0xFFFF; v &= 0xFF
        if a < 0x8000: self.ram[self.ram_addr(a)] = v; return
        if 0xFFC0 <= a < 0xFFE0:
            b = 1 << ((a >> 1) & 0x0F)
            if a & 1: self.sam_ctrl |= b
            else:     self.sam_ctrl &= ~b
            return
        if 0xFF00 <= a < 0xFF20: self.pia0.write(a & 3, v); return
        if 0xFF20 <= a < 0xFF40: self.pia1.write(a & 3, v); return
        if 0xFF40 <= a < 0xFF60: self.fdc.write(a, v); return

    def write_word(self, a, v):
        self.write_byte(a, (v >> 8) & 0xFF); self.write_byte(a + 1, v & 0xFF)

    # unused by the CPU core but part of its memory interface
    def iter_bytes(self, s, e):
        for a in range(s, e): yield a, self.read_byte(a)


# Entry costs in E cycles, as XRoar's mc6809.c spends them: two peeks, a dead
# cycle, the stacking (12 bytes, or 3 for FIRQ), a dead cycle, the two-byte
# vector and one more dead cycle.  These were free, which moved everything an
# interrupt handler does earlier in the raster.
def nmi(cpu, mem):
    cpu.cycles += 19
    cpu.E = 1
    cpu.push_irq_registers()
    cpu.F = 1; cpu.I = 1
    cpu.program_counter.set(mem.read_word(0xFFFC))


def irq(cpu, mem):
    cpu.cycles += 19
    cpu.E = 1
    cpu.push_irq_registers()
    cpu.I = 1
    cpu.program_counter.set(mem.read_word(0xFFF8))


def firq(cpu, mem):
    cpu.cycles += 10
    cpu.E = 0
    cpu.push_firq_registers()
    cpu.F = 1; cpu.I = 1
    cpu.program_counter.set(mem.read_word(0xFFF6))


# --------------------------------------------------------------------------
# Driver
# --------------------------------------------------------------------------
class Cfg:
    RAM_START = 0x0000; RAM_END = 0x7FFF
    ROM_START = 0x8000; ROM_END = 0xFFFF
    BURST_COUNT = 1
    def __init__(self): self.trace = False


def screen_text(m):
    """The VDG text screen at $0400, as characters."""
    out = []
    for row in range(16):
        line = ""
        for col in range(32):
            b = m.ram[0x400 + row * 32 + col]
            c = b & 0x3F
            ch = chr(c + 0x40) if c < 0x20 else chr(c)
            line += ch if 32 <= ord(ch) < 127 else "."
        out.append(line.rstrip())
    return out


def run(dsk, type_text="DIR\r", boot_cycles=6_000_000, run_cycles=8_000_000,
        end_dly=None, use_halt=True, label="", mount_after_boot=False):
    m = Machine(dsk)
    if mount_after_boot:
        # The real sequence: the menu refuses to mount until DECB is loaded, so
        # DECB always boots against an empty drive and the disk appears later.
        m.fdc.mounted = False
    if end_dly is not None:
        m.fdc.end_dly_len = end_dly
    m.fdc.use_halt = use_halt
    if label: print(f"\n================ {label} ================")
    cfg = Cfg()
    cpu = CPU(m, cfg)
    m.cpu = cpu
    cpu.reset()

    # Cartridge autostart: Color BASIC arms PIA1 CB1 then takes a FIRQ whose
    # handler does CLR $71 / JMP $C000.  Simplest faithful stand-in is to clear
    # the warm-start flag and let the ROM's own cold path find the DK signature.
    m.ram[0x71] = 0x00

    def step(n, keys=None):
        if keys is not None:
            m.keys = keys
        # The controller is ticked once per CPU *cycle*, not once per
        # instruction.  Ticking per instruction made the SD fetch latency and
        # RS-DOS's DRQ timeout meaningless -- both are counted in cycles -- so
        # any fault that depends on how long something takes was invisible.
        last = cpu.cycles
        for _ in range(n):
            if not m.fdc.halt_req():
                cpu.get_and_call_next_op()
            elapsed = cpu.cycles - last
            last = cpu.cycles
            for _ in range(max(1, elapsed)):
                m.tick_video()
                m.fdc.tick()
                now = m.fdc.nmi_req()
                if now and not m.nmi_prev:
                    m.nmis += 1
                    m.nmi_pending = True
                m.nmi_prev = now
            # NMI is taken at an instruction boundary, as on the real part.
            if m.nmi_pending:
                m.nmi_pending = False
                nmi(cpu, m)
            elif m.pia1.irq and not cpu.F:
                m.firqs += 1
                firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                m.irqs += 1
                irq(cpu, m)

    step(boot_cycles)
    if mount_after_boot:
        print(f"$0982 after boot = ${m.ram[0x0982]:02X}")
        m.fdc.mounted = True
        print("disk inserted")
    print("--- after boot ---")
    for l in screen_text(m)[:6]:
        print("   |" + l)

    # type the command
    for ch in type_text:
        pos = KEYPOS.get(ch.upper())
        if pos is None:
            continue
        step(30000, {pos})
        step(30000, set())

    step(run_cycles)

    print("\n--- after typing %r ---" % type_text)
    for l in screen_text(m):
        print("   |" + l)

    f = m.fdc
    print(f"\nFDC: reqs={f.reqs} last=T{f.last_t}/S{f.last_s} err={f.last_err} "
          f"dskreg=${f.dskreg:02X} intrq={f.intrq} drq={f.drq} "
          f"rd_idx={f.rd_idx} reading={f.reading} nmis={m.nmis} "
          f"irqs={m.irqs} firqs={m.firqs}")
    print("DCSTA ($F0) = $%02X   $0982 = $%02X   $0983 = $%02X%02X"
          % (m.ram[0xF0], m.ram[0x0982], m.ram[0x0983], m.ram[0x0984]))
    print("log:", f.log[:12])
    return m


# Real MC6809 cycle counts where the MC6809 package differs.  It charges PSHS
# and PULS a flat 5 cycles whatever they move, and its indexed modes a flat
# +1, so any cycle-counted loop ran short.  Dragonfire's colour-set loop is
# exactly that -- LDD/STA/PSHS/PSHS/STB/PSHS/LEAX/BNE with S pointed at ROM, so
# the pushes are pure delay, adding to 57 cycles, one scanline -- and in the
# model it came to 33, which drew a diagonal barber pole that is not there on
# a real CoCo.  Figures from the Motorola data sheet.
_IDX_EXTRA = {0x0: 2, 0x1: 3, 0x2: 2, 0x3: 3, 0x4: 0, 0x5: 1, 0x6: 1,
              0x8: 1, 0x9: 4, 0xB: 4, 0xC: 1, 0xD: 5, 0xF: 5}


def _fix_timing(CPU):
    import functools
    if getattr(CPU, "_timing_fixed", False):
        return CPU
    init, psh, pul, ea_idx = (CPU.__init__, CPU.instruction_PSH,
                              CPU.instruction_PUL, CPU.get_ea_indexed)

    def __init__(self, *a, **k):
        init(self, *a, **k)
        for op, n in ((0x1F, 6), (0x7E, 4)):
            if op in self.opcode_dict:
                self.opcode_dict[op] = (n, self.opcode_dict[op][1])

    def nbytes(post):
        return sum((2 if b >= 4 else 1) for b in range(8) if post >> b & 1)

    # functools.wraps matters: the package finds its opcode handlers by the
    # attributes its decorator leaves on them, and a bare wrapper drops PSHS.
    @functools.wraps(psh)
    def instruction_PSH(self, opcode, m, register):
        self.cycles += nbytes(m)
        if m == 0 and os.environ.get("OLD_MC6809I_PSH0"):
            self.cycles += 1       # mc6809i before its fix: empty PSHS was 6
        return psh(self, opcode, m, register)

    @functools.wraps(pul)
    def instruction_PUL(self, opcode, m, register):
        self.cycles += nbytes(m)
        return pul(self, opcode, m, register)

    @functools.wraps(ea_idx)
    def get_ea_indexed(self):
        post = self.memory.read_byte(self.program_counter.value)
        before = self.cycles
        ea = ea_idx(self)
        if not post & 0x80:
            extra = 1                                  # 5-bit offset
        else:
            extra = _IDX_EXTRA.get(post & 0x0F, 0)
            if post & 0x10:
                extra += 3                             # indirect
        self.cycles = before + extra
        return ea

    rti = CPU.instruction_RTI

    @functools.wraps(rti)
    def instruction_RTI(self, opcode):
        r = rti(self, opcode)
        if self.E:
            self.cycles += 9                           # 15 with the full state
        return r

    CPU.instruction_RTI = instruction_RTI

    # SWI, SWI2 and SWI3 raise NotImplementedError in the package.  NitrOS-9
    # makes every system call with SWI2, so they are filled in here (added
    # 2026-09-29): the whole state is stacked with E set, as for an IRQ; SWI
    # alone masks IRQ and FIRQ; vectors $FFFA, $FFF4, $FFF2.  19 cycles, 20
    # for the two-byte ones -- the package has already charged the opcode.
    def swi_like(orig, vector, mask, cycles):
        @functools.wraps(orig)
        def handler(self, opcode, *args):
            self.cycles += cycles
            self.E = 1
            self.push_irq_registers()
            if mask:
                self.F = 1; self.I = 1
            self.program_counter.set(self.memory.read_word(vector))
        return handler

    CPU.instruction_SWI = swi_like(CPU.instruction_SWI, 0xFFFA, True, 19)
    CPU.instruction_SWI2 = swi_like(CPU.instruction_SWI2, 0xFFF4, False, 20)
    CPU.instruction_SWI3 = swi_like(CPU.instruction_SWI3, 0xFFF2, False, 20)
    CPU.__init__ = __init__
    CPU.instruction_PSH = instruction_PSH
    CPU.instruction_PUL = instruction_PUL
    CPU.get_ea_indexed = get_ea_indexed
    CPU._timing_fixed = True
    return CPU


def _load_cpu():
    """Import the 6809 core, fetching it on first use.

    MC6809 is GPL v3, so it is not vendored into this tree; it is downloaded
    into sim/.deps/ instead, which keeps the licence boundary clean and the
    testbench reproducible from a bare checkout.
    """
    deps = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".deps")
    sys.path.insert(0, deps)
    try:
        from MC6809.components.cpu6809 import CPU
        return _fix_timing(CPU)
    except ImportError:
        pass
    import json, urllib.request, zipfile, io
    print("fetching the MC6809 core into sim/.deps ...")
    meta = json.load(urllib.request.urlopen(
        "https://pypi.org/pypi/MC6809/json", timeout=30))
    url = next(f["url"] for f in meta["urls"] if f["packagetype"] == "bdist_wheel")
    blob = urllib.request.urlopen(url, timeout=60).read()
    os.makedirs(deps, exist_ok=True)
    zipfile.ZipFile(io.BytesIO(blob)).extractall(deps)
    from MC6809.components.cpu6809 import CPU
    return _fix_timing(CPU)


if __name__ == "__main__":
    CPU = _load_cpu()
    globals()["CPU"] = CPU
    d = sys.argv[1] if len(sys.argv) > 1 else "../disks/frogger.dsk"
    run(d, mount_after_boot=True,
        label="DISK INSERTED AFTER BOOT (what the hardware actually does)")
    run(d, end_dly=8, use_halt=True,
        label="AS ORIGINALLY BUILT: INTRQ delayed 8 cycles, HALT driven")
    run(d, end_dly=8, use_halt=False,
        label="AS ACTUALLY FLASHED UNTIL NOW: delay kept, HALT removed")
    run(d, end_dly=0, use_halt=False,
        label="NOW: INTRQ immediate, no HALT")
