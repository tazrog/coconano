#!/usr/bin/env python3
"""Show WHEN a cartridge makes sound, and what it does to make it.

Every audio trace of a cartridge so far has been an aggregate over the whole
run, and aggregates are how three wrong conclusions got drawn: a joystick poll
sweeping the DAC 21489 times swamps the note underneath it, and a title screen
waiting for a button looks exactly like a game that makes no sound.

So this reports per-second windows, and it can press the fire button to get
past a title screen -- which needs the joystick comparator that coco_tb.py only
grew when this was written, because with PA7 tied high a stick reads as jammed
and a game that polls one never starts.

    python3 tools/cart_audio.py <cart.ccc> [seconds] [fire_at_s] [key]
    python3 tools/cart_audio.py <cart.ccc> [seconds] --play "3:sp 5:rt+2 8:up"

The --play form is what finally mattered for Canyon Climber.  Its sounds are
EVENT driven -- footsteps, jumps, barrels -- so a run that starts the game and
then touches nothing is silent on real hardware too, and reporting that as
"the cart makes no sound" would be wrong.  Each item is TIME:KEY[+HOLD], with
keys sp rt lf up dn en and any single character.

`key` holds one keyboard key from that same moment.  Canyon Climber needs it:
input_probe.py showed the cart strobing keyboard column 7 and nothing else,
never touching $FF20, so it is waiting on a KEY and not on the joystick at
all -- and a fire press, which is what this tool did at first, leaves it
sitting on its title screen for ever.

Per window it prints how much of the time SNDEN was enabling the output, how
often the DAC moved while it was, how many distinct levels it used, and the
mean rate of DAC direction changes -- which is a crude pitch, and enough to
tell a note from a joystick scan.

It also reports the SINGLE-BIT output, PIA1 PB1, which it did not at first --
and that omission is why Canyon Climber looked silent.  The CoCo has two ways
to make a noise and this tool only watched one of them: a cart driving PB1
shows up as "SNDEN enabled, DAC never moves", which reads identically to a
cart making no sound at all.  PB1 only reaches the mux when DDRB bit 1 is set
to output, so both the direction bit and the level are tracked.
"""

import os, sys, collections

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))
import coco_tb as tb

E_HZ = 900_000


def run(cart, secs, fire_at, dsk, key=None, play=None):
    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    m.cart = open(cart, "rb").read()
    orig_read = m.read_byte

    def read_byte(a):
        a &= 0xFFFF
        if 0xE000 <= a < 0xFF00 and len(m.cart) > 0x2000:
            return m.cart[a - 0xC000]
        return orig_read(a)
    m.read_byte = read_byte

    m.sync_wait = False
    cfg = tb.Cfg()
    cpu = tb.CPU(m, cfg)
    m.cpu = cpu
    cpu.opcode_dict[0x13] = (4, lambda op: setattr(m, "sync_wait", True))
    cpu.reset()
    m.ram[0x71] = 0x00

    ecyc = [0]
    ev = []        # (e, snden, dac, sbs_en, sbs_level)
    rec = [False]
    last = [None]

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
            if rec[0]:
                p1 = m.pia1
                st = (p1.cb2, ((p1.ora & p1.ddra) >> 2) & 0x3F,
                      (p1.ddrb >> 1) & 1, (p1.orb >> 1) & 1)
                if st != last[0]:
                    ev.append((ecyc[0], st[0], st[1], st[2], st[3]))
                    last[0] = st
            if m.nmi_pending:
                m.nmi_pending = False; tb.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F: tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I: tb.irq(cpu, m)

    step(6_000_000)
    entry = 0xC002 if bytes(m.cart[:2]) == b"DK" else 0xC000
    m.ram[0x71] = 0x00
    cpu.program_counter.set(entry)
    print(f"# entry ${entry:04X}{'  (DK autostart)' if entry==0xC002 else ''}, "
          f"{secs}s, fire at {fire_at}s")
    rec[0] = True
    base = ecyc[0]

    # Instruction budget is generous: a cartridge in a tight poll loop runs far
    # more instructions per E cycle than one doing work.
    chunk = 150_000
    fired = False

    # --- the play script ---------------------------------------------------
    NAMES = {"sp": " ", "rt": "\t", "lf": "\x08", "up": "^", "dn": "\n",
             "en": "\r"}
    sched = []
    for item in (play or "").split():
        when, _, what = item.partition(":")
        what, _, hold = what.partition("+")
        sched.append((float(when), NAMES.get(what, what),
                      float(hold) if hold else 0.25))
    sched.sort()
    held = []      # (release_time, positions)
    nxt = 0
    while ecyc[0] - base < secs * E_HZ:
        t = (ecyc[0] - base) / E_HZ

        while nxt < len(sched) and t >= sched[nxt][0]:
            when, ch, hold = sched[nxt]
            pos = tb.keys_for(ch) if len(ch) == 1 else None
            if pos:
                m.keys |= pos
                held.append((t + hold, pos))
                print(f"# {ch!r} down at {t:.2f}s for {hold:.2f}s")
            nxt += 1
        for rel, pos in list(held):
            if t >= rel:
                m.keys -= pos
                held.remove((rel, pos))

        if fire_at is not None and not fired and t >= fire_at:
            if key:
                pos = tb.keys_for(key)
                if pos:
                    m.keys |= pos
                    print(f"# key {key!r} pressed at {t:.2f}s")
            else:
                m.fire = {0}
                print(f"# fire pressed at {t:.2f}s")
            fired = True
        elif fired and t >= fire_at + 0.25 and (m.fire or m.keys):
            m.fire = set()
            m.keys = set()
            print(f"# released at {t:.2f}s")
        step(chunk)
    return ev, base


def main():
    cart = sys.argv[1]
    secs = float(sys.argv[2]) if len(sys.argv) > 2 else 12.0
    fire = float(sys.argv[3]) if len(sys.argv) > 3 \
        and not sys.argv[3].startswith("--") else None
    play = None
    key = None
    if "--play" in sys.argv:
        play = sys.argv[sys.argv.index("--play") + 1]
        fire = None
    elif len(sys.argv) > 4:
        key = sys.argv[4]
    dsk = "/home/tazrog/Nextcloud/gw_gui/ghana.dsk"
    ev, base = run(cart, secs, fire, dsk, key, play)
    print(f"# {len(ev)} changes\n")
    print(f"{'window':>10}  snden%  dacmoves  levels  dirchg/s  "
          f"1bit/s  note?")
    W = E_HZ                       # one second
    for w in range(int(secs)):
        lo, hi = base + w * W, base + (w + 1) * W
        seg = [t for t in ev if lo <= t[0] < hi]
        if len(seg) < 2:
            print(f"{w:>8}s      -         0       0         0       0  silent")
            continue
        on = 0
        for a, b in zip(seg, seg[1:]):
            if a[1]: on += b[0] - a[0]
        moves = sum(1 for a, b in zip(seg, seg[1:])
                    if a[1] and b[1] and a[2] != b[2])
        lv = len({t[2] for t in seg if t[1]})
        # PIA1 PB1 transitions while it is actually an output.  This is a
        # square wave straight into the mux, so its toggle rate IS the pitch:
        # two toggles per cycle, so 440 Hz is 880 toggles per second.
        sbs = sum(1 for a, b in zip(seg, seg[1:])
                  if a[3] and b[3] and a[4] != b[4])
        # direction changes of the DAC while enabled: a tone's fundamental
        dirs = 0
        prev = None
        sign = 0
        for t in seg:
            if not t[1]: continue
            d = t[2]
            if prev is not None and d != prev:
                ns = 1 if d > prev else -1
                if sign and ns != sign: dirs += 1
                sign = ns
            prev = d
        if sbs > 40:
            tag = "1-BIT TONE ~%dHz" % (sbs // 2)
        elif moves > 200 and lv > 2:
            tag = "TONE"
        elif moves or sbs:
            tag = "beep"
        else:
            tag = "-"
        print(f"{w:>8}s   {100*on/W:5.1f}  {moves:8d}  {lv:6d}  {dirs:8d}  "
              f"{sbs:6d}  {tag}")


if __name__ == "__main__":
    main()
