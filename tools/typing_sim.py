#!/usr/bin/env python3
"""Fast typing through the Pico bridge into the real Color BASIC ROM.

    python3 tools/typing_sim.py

A fast typist types a line into the user's own ROMs (../../roms) on
sim/coco_tb.py's 6809, twice: once through a model of the OLD bridge -- the
keys held at each 10 ms tick, SHIFT wherever the Shift key was at that tick --
and once through the NEW one, which is the firmware's own typing code
(tools/pico/coco_kbd.c, cut out and built for the host exactly as
tools/pico/run_tests.sh does) fed the same USB reports.

The typist: a key every 90 ms, each held 45 ms; Shift goes down 20 ms before
a shifted key and comes up 3, 5 or 8 ms after it -- the "quick Shift".  The
keyboard is polled every 8 ms, so whether Shift is in the key's first report
depends on where the polls fall.  The bar is what a PC would type from the
same reports (Shift as it was when each key went down), which is what the new
bridge must match every time.  The old one, on the 8 ms run, typed the closing
quote as 2.
"""
import os, subprocess, sys, tempfile, shutil

HERE = os.path.dirname(os.path.abspath(__file__))
PICO = os.path.join(HERE, "pico")
sys.path.insert(0, HERE)
import basic_listings_check as blc

HZ = 900_000          # the core's E clock
POLL = 8              # a full-speed keyboard's report interval
SHIFT_MOD = 0x02
# natural layout: USB usage for each character, and whether Shift is needed
USAGE = {c: 0x04 + i for i, c in enumerate("ABCDEFGHIJKLMNOPQRSTUVWXYZ")}
USAGE.update({"1": 0x1E, "2": 0x1F, " ": 0x2C, "\r": 0x28})
SHIFTED = {'"': "2", "!": "1"}


def typist(text, shift_up=8):
    """Physical events -> the USB reports a keyboard polled every POLL ms sends."""
    ev = []               # (t, 'down'/'up', what)
    t = 100
    for ch in text:
        key = SHIFTED.get(ch, ch)
        if ch in SHIFTED:
            ev += [(t - 20, "down", "SH"), (t + shift_up, "up", "SH")]
        ev += [(t, "down", USAGE[key]), (t + 45, "up", USAGE[key])]
        t += 90
    ev.sort(key=lambda e: e[0])
    reports, held, sh, i = [], [], False, 0
    last = None
    for poll in range(0, t + 200, POLL):
        while i < len(ev) and ev[i][0] <= poll:
            _, what, k = ev[i]
            if k == "SH":
                sh = what == "down"
            elif what == "down":
                held.append(k)
            else:
                held.remove(k)
            i += 1
        rep = (SHIFT_MOD if sh else 0, tuple(held))
        if rep != last:
            reports.append((poll, rep[0], list(rep[1])))
            last = rep
    return reports


def pc_types(reports):
    """What a PC makes of the same reports: Shift as it was when each key went down."""
    nat = {v: k for k, v in USAGE.items()}
    unshift = {v: k for k, v in SHIFTED.items()}
    out, prev = "", []
    for _, mods, keys in reports:
        for u in keys:
            if u not in prev:
                ch = nat[u]
                out += unshift.get(ch, ch) if (mods & 0x22) else ch
        prev = keys
    return out.rstrip("\r")


def old_bridge(reports):
    """The old firmware: every 10 ms, the live keys and the live Shift."""
    nat = {v: k for k, v in USAGE.items()}
    out, cur, j = [], (0, []), 0
    for tick in range(5, reports[-1][0] + 300, 10):
        while j < len(reports) and reports[j][0] <= tick:
            cur = reports[j][1:]
            j += 1
        mods, keys = cur
        pos = set()
        for u in keys:
            p = blc_pos(nat[u])
            if p is not None:
                pos.add(p)
        if mods & 0x22:
            pos.add(55)
        out.append((tick, pos))
    return out


def blc_pos(ch):
    import coco_tb as t
    if ch == "\r":
        return 48
    r, c = t.KEYPOS[ch]
    return r * 8 + c


def new_bridge(reports):
    d = tempfile.mkdtemp()
    src = open(os.path.join(PICO, "coco_kbd.c")).read()
    core = src[src.index("#define HOLD_MS"):src.index("// Every frame is the same shape")]
    open(os.path.join(d, "typecore.h"), "w").write(core)
    shutil.copy(os.path.join(PICO, "test_typing.c"), d)
    exe = os.path.join(d, "tt")
    subprocess.check_call(["cc", "-O1", "-w", "-o", exe, os.path.join(d, "test_typing.c")])
    inp = "".join("%d %x %s\n" % (t, m, " ".join("%x" % k for k in keys))
                  for t, m, keys in reports)
    res = subprocess.run([exe, "dump"], input=inp, capture_output=True, text=True, check=True)
    out = []
    for line in res.stdout.split("\n"):
        if not line.strip():
            continue
        t, nat, _ = line.split()
        b = bytes.fromhex(nat)
        out.append((int(t), {n for n in range(56) if (b[n >> 3] >> (n & 7)) & 1}))
    return out


def replay(s, timeline):
    t0 = s.cpu.cycles
    for t, pos in timeline:
        target = t0 + int(t * HZ / 1000)
        while s.cpu.cycles < target:
            s.step(50)
        s.m.keys = {(p >> 3, p & 7) for p in pos}
    s.m.keys = set()
    s.step(800_000)


def main():
    roms = os.path.join(HERE, "..", "..", "roms")
    if not os.path.exists(os.path.join(roms, "bas13.rom")):
        raise SystemExit("no ROMs in %s -- this test needs your own" % roms)
    dsk = os.path.join(tempfile.mkdtemp(), "t.dsk")
    shutil.copy(os.path.join(HERE, "..", "blank_disks", "BLANK0.DSK"), dsk)
    text = 'PRINT "A!B!C!D!"'
    fails = 0
    for up in (3, 5, 8):
        reports = typist(text + "\r", up)
        pc = pc_types(reports)
        print("Shift up %d ms after the key: a PC would type %r" % (up, pc))
        for name, tl, must in (("old bridge", old_bridge(reports), False),
                               ("new bridge", new_bridge(reports), True)):
            s = blc.Session(dsk)
            s.type("CLS")
            s.step(300_000)
            replay(s, tl)
            scr = [l for l in s.screen() if l.strip()]
            got = next((l for l in scr if l.startswith("PR")), "")
            ok = got == pc
            print("    %s: %-20r %s" % (name, got, "same as a PC" if ok else "DIFFERENT"))
            if must and not ok:
                fails += 1
    print("FAILS", fails)
    return fails


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
