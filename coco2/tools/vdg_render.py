#!/usr/bin/env python3
"""Render a frame the way mc6847.v would, so the picture can be looked at.

Dragonfire has now been argued about from three different sets of statistics
and got wrong twice.  Statistics cannot answer "does this look right"; a
picture can.  So this runs the cartridge, records every colour-set change with
its raster position, snapshots the display RAM at a field boundary, and paints
the frame under several CSS policies -- including the one the RTL currently
implements -- so they can be compared side by side.

    python3 tools/vdg_render.py <cart.ccc> [field] [seconds]

Geometry, all of it from mc6847.v rather than assumed:

    720 HDMI pixels  = 360 VDG pixels, the 256 active ones starting at 52
    h_total 858 HDMI = 429 VDG pixel slots per line
    one VDG line     = 57 E cycles (LINE_E in coco_tb.py)
    192 active lines start at V_OFF = (240-192)/2 = 24 on NTSC
    CG6              = 32 bytes a row, 4 pixels a byte, 2 bits each
"""

import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))
sys.path.insert(0, HERE)
import coco_tb as tb
from pngcrop import write_png

LINE_E, FIELD_L = 57, 262
V_OFF, H_OFF = 24, 52
# XRoar's MC6847 timing, which coco_tb now follows: active lines from 38, the
# first active pixel 15.875 E cycles after HS falls, one E cycle per CG6 byte.
V_ACT, H_ACT_E = tb.Machine.V_ACT, tb.Machine.H_ACT_E
VDG_SLOTS = 429                      # 858 HDMI / 2

# mc6847.v's palette function, verbatim
PAL = [(0x07, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x3B, 0x08, 0xFF),
       (0xCC, 0x00, 0x3B), (0xFF, 0xFF, 0xFF), (0x07, 0xE3, 0x99),
       (0xFF, 0x1C, 0xFF), (0xFF, 0x81, 0x00)]


def run(cart, secs, dsk):
    tb.CPU = tb._load_cpu()
    m = tb.Machine(dsk)
    m.cart = open(cart, "rb").read()
    m.sam_reg = 0
    orig_w, orig_r = m.write_byte, m.read_byte

    def write_byte(a, v):
        a &= 0xFFFF
        if 0xFFC0 <= a < 0xFFE0:
            bit = (a >> 1) & 0xF
            if a & 1: m.sam_reg |= (1 << bit)
            else:     m.sam_reg &= ~(1 << bit)
            return
        orig_w(a, v)

    def read_byte(a):
        a &= 0xFFFF
        if 0xE000 <= a < 0xFF00 and len(m.cart) > 0x2000:
            return m.cart[a - 0xC000]
        return orig_r(a)

    m.write_byte, m.read_byte = write_byte, read_byte
    m.sync_wait = False
    cfg = tb.Cfg(); cpu = tb.CPU(m, cfg); m.cpu = cpu
    # SYNC is 2 cycles before the wait and 2 dead cycles after the wake-up
    cpu.opcode_dict[0x13] = (2, lambda op: setattr(m, "sync_wait", True))
    cpu.reset(); m.ram[0x71] = 0x00

    ecyc = [0]
    css_ev = []                      # (e, css)
    snaps = {}                       # field index -> bytes of RAM
    rec = [False]
    lastcss = [None]

    def css_now():
        pb = m.pia1.orb & m.pia1.ddrb
        return (pb >> 3) & 1

    def step(n):
        lastc = cpu.cycles
        for _ in range(n):
            if m.sync_wait:
                w = 0
                while m.sync_wait and w < 200_000:
                    m.tick_video(); ecyc[0] += 1; w += 1
                    if m.pia1.irq or m.pia0.irq: m.sync_wait = False
                m.sync_wait = False
                for _ in range(2):
                    m.tick_video(); ecyc[0] += 1
            cpu.get_and_call_next_op()
            el = cpu.cycles - lastc; lastc = cpu.cycles
            for _ in range(max(1, el)):
                m.tick_video(); ecyc[0] += 1
                if rec[0]:
                    c = css_now()
                    if c != lastcss[0]:
                        css_ev.append((ecyc[0], c)); lastcss[0] = c
                    # snapshot RAM at each field boundary we care about
                    f = (ecyc[0] - base[0]) // (LINE_E * FIELD_L)
                    # Keep every tenth field over the whole run rather than
                    # the first forty.  The first forty are 0.67 s, and
                    # Dragonfire has not finished drawing its first screen
                    # by then -- every one of them came back blank.
                    if f % 10 == 0 and f not in snaps:
                        # the SAM base moves while a game runs, so it has to
                        # be captured WITH the frame, not read off the end
                        snaps[f] = (bytes(m.ram), m.sam_reg,
                                    m.pia1.orb & m.pia1.ddrb)
            if m.pia1.irq and not cpu.F: tb.firq(cpu, m)
            elif m.pia0.irq and not cpu.I: tb.irq(cpu, m)

    step(6_000_000)
    entry = 0xC002 if bytes(m.cart[:2]) == b"DK" else 0xC000
    m.ram[0x71] = 0x00
    cpu.program_counter.set(entry)
    base = [0]
    rec[0] = True
    # Align to the raster, not to whatever E cycle the cart happened to be
    # entered on.  coco_tb keeps `raster` as E cycles into the field, so the
    # field now running began `raster` cycles ago.  Taking ecyc[0] raw put
    # every sample at an arbitrary position in the frame, which is why a
    # screen that is CSS=0 throughout came back sampled as CSS=1 throughout.
    base[0] = ecyc[0] - m.raster
    lastcss[0] = css_now()
    css_ev.append((ecyc[0], lastcss[0]))
    # Driven by E cycles, not by an instruction count.  A budget of
    # `secs * 900000 / 8` instructions was a guess and covered 0.67 s, which is
    # before this game has drawn anything.
    target = int(secs * 900_000)
    while ecyc[0] - base[0] < target:
        step(150_000)
    return m, css_ev, snaps, base[0]


def css_at(ev, e):
    """CSS as it stood at absolute E cycle `e`."""
    lo, hi = 0, len(ev) - 1
    if e <= ev[0][0]: return ev[0][1]
    while lo < hi:
        mid = (lo + hi + 1) // 2
        if ev[mid][0] <= e: lo = mid
        else: hi = mid - 1
    return ev[lo][1]


def detector(ev, field_base, mode):
    """Which lines the RTL's blend is ON for, as a list of 192 booleans.

    `old` samples css once at each line end and compares with the previous
    sample -- which aliases, and cannot see an even number of changes inside a
    line.  `new` latches any edge during the line.  Everything else about the
    two is identical, including the four-line hysteresis.
    """
    on = []
    quiet = 7
    prev_sample = 0
    prev_moved = False
    for L in range(-8, 192):                 # a few lines of run-in
        lo = field_base + (V_OFF + L) * LINE_E
        hi = lo + LINE_E
        if mode == "old":
            # one sample a line, compared with the previous one, then four
            # lines of hysteresis -- what shipped before, and what aliases
            samp = css_at(ev, int(hi) - 1)
            moved = (samp != prev_sample)
            prev_sample = samp
            if moved:
                quiet = 0
            elif quiet != 7:
                quiet += 1
            if L >= 0:
                on.append(quiet < 4)
        else:
            # any edge during the line, no hysteresis, and it takes effect on
            # the NEXT line -- css_alt_r <= css_seen at vdg_line_end
            moved = any(lo <= e < hi for e, _ in ev)
            if L >= 0:
                on.append(prev_moved)
            prev_moved = moved
    return on


def render(ram, ev, field_base, base_addr, policy):
    """256x192, two bits a pixel out of 32 bytes a row."""
    W, H = 256, 192
    out = bytearray(W * H * 3)
    blend_on = None
    if policy in ("rtl_old", "rtl_new"):
        blend_on = detector(ev, field_base, policy.split('_')[1])
    for L in range(H):
        line_e = field_base + (V_OFF + L) * LINE_E
        for bcol in range(32):
            byte = ram[(base_addr + L * 32 + bcol) & 0xFFFF]
            # when this byte is on screen, and when the one two before it was
            e_here = line_e + (H_OFF + 8 * bcol) * LINE_E / VDG_SLOTS
            e_2ago = line_e + (H_OFF + 8 * (bcol - 2)) * LINE_E / VDG_SLOTS
            if policy in ("rtl_old", "rtl_new"):
                # the RTL: blend when the detector says css is alternating,
                # otherwise the two-byte-delayed value
                css = None if blend_on[L] else css_at(ev, int(e_2ago))
            elif policy == "live":  css = css_at(ev, int(e_here))
            elif policy == "delay2": css = css_at(ev, int(e_2ago))
            # delay2 sampled N VDG pixels EARLIER, which moves the colour-set
            # map N pixels right: for lining the map up against a photograph
            # when the HS-to-first-pixel time is the unknown.
            # XRoar: byte b is coloured by CSS as latched at the boundary of
            # byte b-1, and a byte is exactly one E cycle.
            elif policy == "xroar":
                css = css_at(ev, int(field_base + (V_ACT + L) * LINE_E
                                     + H_ACT_E + bcol - 1))
            elif policy.startswith("xr"):
                css = css_at(ev, int(field_base + (V_ACT + L) * LINE_E
                                     + H_ACT_E + bcol - 1 - int(policy[2:])))
            elif policy.startswith("sh"):
                css = css_at(ev, int(e_2ago - int(policy[2:]) * LINE_E / VDG_SLOTS))
            # One sample per scanline, taken during horizontal blanking before
            # the line is painted.  If the MC6847 latches its mode inputs once
            # a character row rather than once a byte, this is what it shows --
            # and a game that stripes CSS inside the visible part of each line
            # would then come out in a single palette.
            elif policy == "perline": css = css_at(ev, int(line_e + 2))
            elif policy == "css0":  css = 0
            elif policy == "css1":  css = 1
            else:                   css = None          # blend
            for k in range(4):
                pair = (byte >> (6 - 2 * k)) & 3
                if css is None:
                    c1, c2 = PAL[pair], PAL[4 + pair]
                    rgb = ((c1[0]+c2[0])//2, (c1[1]+c2[1])//2, (c1[2]+c2[2])//2)
                else:
                    rgb = PAL[(css << 2) | pair]
                # CG6 is 128 pixels across -- 32 bytes of 4 -- and each is two
                # VDG pixels wide, so each lands twice on a 256-wide canvas.
                # Emitting it once left the right half of every frame black,
                # which is not even a CG6 colour.
                for d in (0, 1):
                    x = (bcol * 4 + k) * 2 + d
                    o = (L * W + x) * 3
                    out[o:o+3] = bytes(rgb)
    return W, H, out


def upscale(w, h, rgb, s):
    ow, oh = w * s, h * s
    o = bytearray(ow * oh * 3)
    for j in range(oh):
        row = rgb[(j // s) * w * 3:((j // s) + 1) * w * 3]
        base = j * ow * 3
        for i in range(ow):
            k = (i // s) * 3
            o[base + i*3:base + i*3 + 3] = row[k:k+3]
    return ow, oh, o


def main():
    cart = sys.argv[1]
    field = int(sys.argv[2]) if len(sys.argv) > 2 else 20
    secs = float(sys.argv[3]) if len(sys.argv) > 3 else 6.0
    dsk = sys.argv[4] if len(sys.argv) > 4 else \
        "/home/tazrog/Nextcloud/gw_gui/ghana.dsk"
    m, ev, snaps, base = run(cart, secs, dsk)
    print(f"{len(ev)} css changes, {len(snaps)} fields snapshotted")
    print(f"{'field':>6} {'SAM':>6} {'base':>6} {'AG/GM/CSS':>10}  nonzero bytes of 6144")
    live = []
    for f in sorted(snaps):
        ram, sam, pb = snaps[f]
        a0 = ((sam >> 3) & 0x7F) << 9
        nz = sum(1 for i in range(6144) if ram[(a0 + i) & 0xFFFF])
        if nz: live.append((nz, f))
        if nz or f % 50 == 0:
            print(f"{f:>6} ${sam:04X} ${a0:04X} "
                  f"{(pb>>7)&1}/{(pb>>4)&7}/{(pb>>3)&1:>6}  {nz}")
    if live:
        best = max(live)[1]
        if field not in [f for _, f in live]:
            print(f"\nfield {field} is blank; using {best}, which has "
                  f"{max(live)[0]} non-zero bytes")
            field = best
    ram, sam, pb = snaps[field]
    addr = ((sam >> 3) & 0x7F) << 9
    print(f"\nrendering field {field}: SAM ${sam:04X} base ${addr:04X} "
          f"AG={(pb>>7)&1} GM={(pb>>4)&7} CSS={(pb>>3)&1}")
    fb = base + field * LINE_E * FIELD_L

    # Where in the raster does CSS actually change?  The active display is
    # E cycles 6.9..39.9 of each 57-cycle line, on lines V_OFF..V_OFF+191.
    # If a game does its colour-set work in the blanking intervals, every
    # displayed byte sees a stable value and the busy toggle count is a red
    # herring -- which is the single thing three earlier analyses needed to
    # know and none of them asked.
    act_lo = H_OFF * LINE_E / VDG_SLOTS
    act_hi = (H_OFF + 256) * LINE_E / VDG_SLOTS
    inact = onact = inblank = onblank = 0
    for (e, c), (e2, _) in zip(ev, ev[1:]):
        dur = e2 - e
        pos = (e - base) % (LINE_E * FIELD_L)
        ln, col = pos // LINE_E, pos % LINE_E
        in_active = (V_OFF <= ln < V_OFF + 192) and (act_lo <= col < act_hi)
        if in_active:
            if c: onact += dur
            else: inact += dur
        else:
            if c: onblank += dur
            else: inblank += dur
    tot_a, tot_b = inact + onact, inblank + onblank
    print(f"\nCSS during the ACTIVE display: {100*onact/max(1,tot_a):5.1f}% high"
          f"   ({tot_a} E cycles)")
    print(f"CSS during BLANKING          : {100*onblank/max(1,tot_b):5.1f}% high"
          f"   ({tot_b} E cycles)")
    edges_a = sum(1 for e, c in ev
                  if (V_OFF <= ((e - base) % (LINE_E*FIELD_L)) // LINE_E
                      < V_OFF + 192)
                  and act_lo <= ((e - base) % (LINE_E*FIELD_L)) % LINE_E < act_hi)
    print(f"of {len(ev)} css changes, {edges_a} land inside the active display "
          f"({100*edges_a/max(1,len(ev)):.1f}%)")

    stem = os.path.basename(cart).split('.')[0]

    # The colour-set map itself, one pixel per displayed byte, black for 0 and
    # white for 1.  Structure here means the game is placing colour sets on
    # purpose and the job is to sample at the same instants the VDG does;
    # noise means the sample phase is wrong and no policy will fix it.
    mw, mh = 32, 192
    mp = bytearray(mw * mh * 3)
    for L in range(mh):
        le = fb + (V_OFF + L) * LINE_E
        for bc in range(mw):
            c = css_at(ev, int(fb + (V_ACT + L) * LINE_E + H_ACT_E + bc - 1))
            o = (L * mw + bc) * 3
            mp[o:o+3] = b'\xff\xff\xff' if c else b'\x00\x00\x00'
    w, h, px = upscale(mw, mh, mp, 8)
    write_png(f"/tmp/{stem}_cssmap.png", w, h, px)
    print(f"  wrote /tmp/{stem}_cssmap.png")

    pols = os.environ.get("POLICIES", "rtl_new blend css0 delay2").split()
    for pol in pols:
        w, h, px = render(ram, ev, fb, addr, pol)
        w, h, px = upscale(w, h, px, 2)
        fn = f"/tmp/{stem}_{pol}.png"
        write_png(fn, w, h, px)
        print(f"  wrote {fn}")


if __name__ == "__main__":
    main()
