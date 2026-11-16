#!/usr/bin/env python3
"""Check the monitor pillarbox against the normal picture, on the real RTL.

    python3 tools/vdg_narrow_sim.py

Runs sim/rtl/tb_vdg.v (video_timing + mc6847 + the character ROM) twice for
each of two modes -- text, and RG6 with artifact colour -- once in the normal
2:1 layout and once with `narrow` set, and compares one line VDG pixel by VDG
pixel.  In narrow mode each pair of VDG pixels takes three HDMI pixels from 168: the
even one two wide, the odd one one wide, with exactly the colour the normal layout
gives it at 104 + 2x, the pillars 40..119 and 600..679 (inside the 640 that
a monitor is sent) must be black, and the border must fill 120..167 and
552..599.

That is rgb_raw.  The output, rgb, must then even the pixels out: each three
HDMI pixels A, (A+B)/2, B, in text as well as graphics, so no column of a
glyph is wider than another.  In the normal layout text passes through
unblended.
"""
import os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
SRC = ["sim/rtl/tb_vdg.v", "src/video/video_timing.v", "src/video/mc6847.v",
       "src/mem/coco_memory.v", "sim/rtl/gowin_prims.v"]
LAT = 3          # hcount -> rgb_raw

def run(mode, narrow, line):
    d = tempfile.mkdtemp()
    exe = os.path.join(d, "tb")
    subprocess.check_call(["iverilog", "-g2005", "-o", exe] +
                          [os.path.join(ROOT, s) for s in SRC])
    # charrom.hex is read from the working directory, as the build does
    subprocess.check_call(["vvp", "-n", exe, "+mode=%d" % mode,
                           "+narrow=%d" % narrow, "+line=%d" % line],
                          cwd=ROOT, stdout=subprocess.DEVNULL)
    raw, out = {}, {}
    for l in open(os.path.join(ROOT, "vdg_line.txt")):
        h, r, o = l.split()
        raw[int(h)] = int(r, 16); out[int(h)] = int(o, 16)
    os.remove(os.path.join(ROOT, "vdg_line.txt"))
    # re-index to the hcount that produced each pixel
    return ({h: raw[(h + LAT) % 858] for h in range(720)},
            {h: out[(h + LAT + 2) % 858] for h in range(720)})

def avg(a, b):
    return sum((((a >> k) & 255) + ((b >> k) & 255)) // 2 << k for k in (0, 8, 16))

fails = 0
def check(ok, what):
    global fails
    print(("  ok   " if ok else "  FAIL ") + what)
    fails += not ok

for mode, name in ((0, "text + semigraphics"), (1, "RG6 artifact colour")):
    line = 200
    n_raw, n_out = run(mode, 0, line)
    w_raw, w_out = run(mode, 1, line)
    vdg = [n_raw[104 + 2 * x] for x in range(256)]
    check(all(n_raw[104 + 2 * x + 1] == vdg[x] for x in range(256)),
          "%s: normal layout is two clocks per VDG pixel" % name)
    bad = []
    for x in range(256):
        h0 = 168 + 3 * (x // 2) + 2 * (x % 2)
        span = [h0, h0 + 1] if x % 2 == 0 else [h0]
        if any(w_raw[h] != vdg[x] for h in span):
            bad.append(x)
    check(not bad, "%s: all 256 VDG pixels land in the pillarbox%s"
          % (name, "" if not bad else " (first bad x=%d)" % bad[0]))
    bad = []
    for x in range(0, 256, 2):
        h0 = 168 + 3 * (x // 2)
        want = [vdg[x], avg(vdg[x], vdg[x + 1]), vdg[x + 1]]
        if [w_out[h0 + i] for i in range(3)] != want:
            bad.append(x)
    check(not bad, "%s: narrow output is A, (A+B)/2, B for every pair%s"
          % (name, "" if not bad else " (first bad x=%d)" % bad[0]))
    if mode == 0:
        check(all(n_out[h] == n_raw[h] for h in range(720)),
              "%s: normal layout text is not blended" % name)
    check(len(set(vdg)) > 2, "%s: the line is not blank (%d colours)"
          % (name, len(set(vdg))))
    border = n_raw[10]
    check(all(w_raw[h] == 0 for h in list(range(0, 120)) + list(range(600, 720))),
          "%s: pillars are black" % name)
    check(all(w_raw[h] == border for h in list(range(120, 168)) + list(range(552, 600))),
          "%s: border fills the rest of the 4:3 frame" % name)

print("FAILS", fails)
sys.exit(1 if fails else 0)
