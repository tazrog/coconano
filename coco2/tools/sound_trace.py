#!/usr/bin/env python3
"""Capture the PIA writes a real Colour BASIC SOUND command makes.

The audio path has been argued about from first principles several times and
twice guessed wrong, because nothing here could say what the ROM actually
does to the DAC and to SNDEN around a note.  This boots the real ROMs on the
6809 core in sim/coco_tb.py, types a SOUND command, and writes every change of
the five signals coco_audio.v listens to, timestamped in E cycles.

    python3 tools/sound_trace.py "SOUND 128,5" /tmp/sound.trace
    python3 tools/sound_trace.py x /tmp/cc.trace "" cart.ccc "2:sp 6:rt+4"

Output is one line per change:  <e_cycle> <selA> <selB> <snden> <dac> <pb1ddr> <pb1out>
"""

import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))

import coco_tb as tb


def capture(cmd, dsk, boot_cycles=6_000_000, run_cycles=1_200_000,
            cart=None, play=None):
    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    if cart:
        # A .ccc is a raw cartridge image at $C000.  Most are not "DK"
        # autostart carts -- clowns_ballowns.ccc opens with JMP $D15D -- so
        # the CART FIRQ handler's `JMP $C000` is done by hand below instead.
        m.cart = open(cart, "rb").read()
    cfg = tb.Cfg()
    cpu = tb.CPU(m, cfg)
    m.cpu = cpu
    cpu.reset()
    m.ram[0x71] = 0x00

    trace = []
    ecyc = [0]
    rec = [False]

    def state():
        p1, p0 = m.pia1, m.pia0
        dac = ((p1.ora & p1.ddra) >> 2) & 0x3F
        return (p0.ca2, p0.cb2, p1.cb2, dac,
                (p1.ddrb >> 1) & 1, (p1.orb >> 1) & 1)

    last = [None]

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
                ecyc[0] += 1
                if rec[0]:
                    s = state()
                    if s != last[0]:
                        trace.append((ecyc[0], s))
                        last[0] = s
            if m.nmi_pending:
                m.nmi_pending = False
                tb.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F:
                tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                tb.irq(cpu, m)

    step(boot_cycles)
    print("--- after boot ---")
    for l in tb.screen_text(m)[:4]:
        print("   |" + l)

    if cart:
        # What the cartridge FIRQ handler does: clear the warm-start flag and
        # enter the cartridge.  Then just run -- there is nothing to type.
        rec[0] = True
        last[0] = state()
        trace.append((ecyc[0], last[0]))
        m.ram[0x71] = 0x00
        # A "DK" cartridge is an AUTOSTART one: the ROM's CART handler tests
        # for that signature at $C000 and enters at $C002.  Entering at $C000
        # instead executes the signature itself -- $44 is LSRA and $4B is not
        # an instruction at all -- so the machine is off the rails before the
        # game's first byte.  Downland is one of these, which is why tracing it
        # produced nothing: it was never running.
        entry = 0xC002 if bytes(m.cart[:2]) == b"DK" else 0xC000
        cpu.program_counter.set(entry)
        print("--- cart entry $%04X%s ---"
              % (entry, "  (DK autostart)" if entry == 0xC002 else ""))
        # A cart that needs input makes no sound until it gets it.  Canyon
        # Climber wants SPACE (it polls keyboard column 7 only, never the
        # joystick) and then the arrow keys, and its sounds are event driven --
        # walking, jumping -- so a run that presses nothing traces silence.
        NAMES = {"sp": " ", "rt": "\t", "lf": "\x08", "up": "^",
                 "dn": "\n", "en": "\r"}
        sched = []
        for item in (play or "").split():
            when, _, what = item.partition(":")
            what, _, hold = what.partition("+")
            sched.append((float(when), NAMES.get(what, what),
                          float(hold) if hold else 0.25))
        sched.sort()
        E_HZ = 900_000
        held, nxt = [], 0
        t0 = ecyc[0]
        CHUNK = 20_000
        while ecyc[0] - t0 < run_cycles:
            t = (ecyc[0] - t0) / E_HZ
            while nxt < len(sched) and t >= sched[nxt][0]:
                when, ch, hold = sched[nxt]
                pos = tb.KEYPOS.get(ch.upper() if len(ch) == 1 else ch)
                if pos is None and len(ch) == 1:
                    pos = tb.KEYPOS.get(ch)
                if pos:
                    m.keys = m.keys | {pos}
                    held.append((t + hold, pos))
                    print("--- %r down at %.2fs ---" % (ch, t))
                nxt += 1
            for rel, pos in list(held):
                if t >= rel:
                    m.keys = m.keys - {pos}
                    held.remove((rel, pos))
            step(CHUNK)
        print("--- after entering the cartridge ---")
        for l in tb.screen_text(m)[:8]:
            print("   |" + l)
        return trace, trace[0][0], ecyc[0]

    # `cmd` may hold several commands separated by '|'; each is typed and run
    # in turn, which is how a repeated start/stop transient gets exercised.
    cmds = cmd.split("|")

    def typein(text):
        for ch in text:
            pos = tb.KEYPOS.get(ch.upper())
            if pos is None:
                continue
            step(12000, {pos})
            step(12000, set())

    typein(cmds[0])

    # start recording only once the first command line is in, so the boot's own
    # PIA traffic does not swamp the note
    rec[0] = True
    last[0] = state()
    trace.append((ecyc[0], last[0]))
    start = ecyc[0]

    for i, c in enumerate(cmds):
        if i:
            typein(c)
        pos = tb.KEYPOS.get("\r")
        step(12000, {pos})
        step(12000, set())
        step(run_cycles)

    print("--- after %r ---" % cmd)
    for l in tb.screen_text(m)[:8]:
        print("   |" + l)
    return trace, start, ecyc[0]


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "SOUND 128,5"
    out = sys.argv[2] if len(sys.argv) > 2 else "/tmp/sound.trace"
    dsk = sys.argv[3] if len(sys.argv) > 3 else os.path.join(
        HERE, "..", "..", "disks", "frogger.dsk")
    # A fourth argument is a .ccc to run instead of typing a command.
    cart = sys.argv[4] if len(sys.argv) > 4 else None
    # A fifth argument is a play script: "TIME:KEY[+HOLD] ..." with keys
    # sp rt lf up dn en.  Needed for any cart whose sound is event driven.
    play = sys.argv[5] if len(sys.argv) > 5 else None
    tr, s, e = capture(cmd, dsk, cart=cart, play=play,
                       run_cycles=(12_000_000 if play else 2_000_000)
                       if cart else 1_200_000)
    with open(out, "w") as f:
        f.write("# e_cycle selA selB snden dac pb1ddr pb1out\n")
        f.write("# span %d %d\n" % (s, e))
        for t, st in tr:
            f.write("%d %d %d %d %d %d %d\n" % (t, *st))
    print("\n%d changes over %d E cycles (%.3f s) -> %s"
          % (len(tr), e - s, (e - s) / 900_000.0, out))
