#!/usr/bin/env python3
"""test_nanodiag.py -- NANODIAG.DSK run in cocomini on Microsoft's Disk
Extended Color BASIC, driven from the keyboard as a user would, each test's
screen read back and its pictures and sound checked.

    python3 tools/nanodiag/test_nanodiag.py

Needs nanobasic/tools/cocomini and your own ROMs in nanobasic/build (ref16k.rom,
disk11.rom), as the games' tests do.  It also saves each graphics screen as
build/graphics_N.png.
"""
import os
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "joytest"))
sys.path.insert(0, HERE)
import make_nanodiag  # noqa: E402
import test_joytest as tj  # noqa: E402
from test_joytest import check, text  # noqa: E402

# cocomini's palette (cocomini.c PAL) and where it draws the 256 x 192
PAL = {"green": (0x07, 0xFF, 0x00), "yellow": (0xFF, 0xFF, 0x00), "blue": (0x3B, 0x08, 0xFF),
       "red": (0xCC, 0x00, 0x3B), "buff": (0xFF, 0xFF, 0xFF), "cyan": (0x07, 0xE3, 0x99),
       "magenta": (0xFF, 0x1C, 0xFF), "orange": (0xFF, 0x81, 0x00), "black": (0, 0, 0)}
OX, OY = 32, 24
KEY = {"1": (1, 4), "2": (2, 4), "3": (3, 4), "4": (4, 4), "X": (0, 3), "S": (3, 2),
       "ENTER": (0, 6), "SPACE": (7, 3)}
BUILD = os.path.join(HERE, "build")


def press(cc, k, hold=20):
    c, r = KEY[k]
    cc.send("k %d %d 1" % (c, r))
    cc.step(hold)
    cc.send("k %d %d 0" % (c, r))
    cc.step(5)


def wait_for(cc, what, row, frames=3000, col=0):
    for _ in range(0, frames, 20):
        cc.step(20)
        if what in text(cc.screen(), row, col, 32):
            return True
    return False


def colour_at(cc, x, y):
    """The colour cocomini drew at (x, y) of the 256 x 192 picture, by name."""
    i = ((OY + y) * 320 + OX + x) * 3
    rgb = tuple(cc.last[i:i + 3])
    return min(PAL, key=lambda n: sum((a - b) ** 2 for a, b in zip(PAL[n], rgb)))


def menu_ok(scr):
    return text(scr, 0, 3, 21) == "NANO DIAGNOSTICS DISK" and text(scr, 3, 2, 12) == "1  JOYSTICKS"


def main():
    dsk, _ = make_nanodiag.build()
    os.makedirs(BUILD, exist_ok=True)
    print("the menu, and the joysticks")
    cc = tj.CoCo(dsk, run="DIAG", extra=["-X"])
    try:
        check(wait_for(cc, "NANO DIAGNOSTICS DISK", 0, 2000), "the menu comes up")
        scr = cc.screen()
        check(menu_ok(scr) and text(scr, 6, 2, 8) == "4  SOUND" and text(scr, 15, 0, 31).startswith("MEMORY TEST"),
              "its four tests, nothing scrolled off")
        press(cc, "1")
        check(wait_for(cc, "COCO2 NANO JOYSTICK TEST", 0, 2000), "1: the joystick test")
        check("X=MENU" in text(cc.screen(), 15, 0, 32), "which says X goes back")
        press(cc, "X")
        check(wait_for(cc, "NANO DIAGNOSTICS DISK", 0, 2000), "X: back to the menu")

        print("\nthe extended memory, there (cocomini -X)")
        press(cc, "2")
        check(wait_for(cc, "NANO EXTENDED MEMORY TEST", 0, 2000), "2: the memory test")
        cc.step(100)
        press(cc, "ENTER")
        check(wait_for(cc, "PASSED", 10, 6000), "ENTER: it runs, and passes")
        scr = cc.screen()
        bars = [scr[r * 32 + 8 + b] for r in (6, 7, 8) for b in range(16)]
        check(all(v == 0x8F for v in bars), "all 48 progress blocks green")
        blk = cc.mem(0x7F00, 3)
        check(blk == b"\0\0\0", "status 0, no wrong bytes (%s)" % blk.hex())
        press(cc, "S")
        check(wait_for(cc, "THE TEST WORKS", 12, 6000), "S: the self-check finds the byte put in on purpose")
        blk = cc.mem(0x7F00, 9)
        check(blk[0] == 2 and blk[1:3] == b"\0\x01" and blk[3:6] == bytes([5, 0xA5, 0xA5])
              and blk[6] == 5 and blk[7] == 0xFA and blk[8] == 1,
              "one wrong byte, at $5A5A5, $FA for $05, in pass 1 (%s)" % blk.hex())
        scr = cc.screen()
        check(scr[6 * 32 + 8 + 5] == 0xBF and scr[6 * 32 + 8 + 4] == 0x8F and scr[7 * 32 + 8 + 5] == 0x8F,
              "bank 5's block red in pass 1, the rest green")
        press(cc, "X")
        check(wait_for(cc, "NANO DIAGNOSTICS DISK", 0, 2000), "X: back to the menu")

        print("\nthe graphics")
        press(cc, "3")
        caps = []
        for n in range(1, 9):
            ok = wait_for(cc, "GRAPHICS %d OF 8" % n, 0, 3000)
            caps.append(ok)
            if not ok:
                break
            press(cc, "ENTER")
            if n <= 3:                  # a text screen: drawn when it says so
                wait_for(cc, "ENTER=NEXT", 15, 3000)
            else:                       # a graphics one: give it time to draw
                cc.step(600 if n < 8 else 2400)
            cc.picture(os.path.join(BUILD, "graphics_%d.png" % n))
            if n == 3:
                cols = [colour_at(cc, 30 * 8 + 4, c * 24 + 6) for c in range(8)]   # shape 15: solid
                check(cols == ["green", "yellow", "blue", "red", "buff", "cyan", "magenta", "orange"]
                      and text(cc.screen(), 15, 0, 10) == "ENTER=NEXT",
                      "SG4 shapes: a row of each colour, the prompt under them (%s)" % cols)
            if n == 2:
                cols = [colour_at(cc, 120, (3 + c) * 12 + 6) for c in range(8)]
                check(cols == ["green", "yellow", "blue", "red", "buff", "cyan", "magenta", "orange"],
                      "SG4: the eight colours, in order (%s)" % cols)
            if n == 5:
                cols = [colour_at(cc, c * 64 + 32, 70) for c in range(4)]
                check(cols == ["green", "yellow", "blue", "red"], "PMODE 1, colour set 0: four bars (%s)" % cols)
                press(cc, "SPACE")
                cc.step(20)
                cols = [colour_at(cc, c * 64 + 32, 70) for c in range(4)]
                check(cols == ["buff", "cyan", "magenta", "orange"], "SPACE: colour set 1 (%s)" % cols)
            if n == 7:
                cols = [colour_at(cc, 4, c * 48 + 24) for c in range(4)]
                check(cols == ["green", "yellow", "blue", "red"], "PMODE 3: four bars (%s)" % cols)
            if n == 8:
                a = colour_at(cc, 120, 96)
                b = colour_at(cc, 216, 96)
                check(a != b and a not in ("black", "buff") and b not in ("black", "buff"),
                      "PMODE 4, the white set: the stripes in two artifact colours (%s, %s)" % (a, b))
            press(cc, "ENTER")
        check(all(caps) and len(caps) == 8, "all eight screens, each captioned (%d)" % sum(caps))
        check(wait_for(cc, "GRAPHICS 1 OF 8", 0, 3000), "and round to the first again")
        press(cc, "X")
        check(wait_for(cc, "NANO DIAGNOSTICS DISK", 0, 3000), "X: back to the menu")
    finally:
        cc.close()

    print("\nthe extended memory, not there")
    cc = tj.CoCo(dsk, run="XMEM")
    try:
        check(wait_for(cc, "NANO EXTENDED MEMORY TEST", 0, 2000), "the memory test")
        cc.step(100)
        press(cc, "ENTER")
        check(wait_for(cc, "NO EXTENDED MEMORY FOUND", 10, 3000), "ENTER: it says there is none")
    finally:
        cc.close()

    print("\nthe sound")
    raw = os.path.join(tempfile.mkdtemp(), "sound.raw")
    cc = tj.CoCo(dsk, run="SOUND", extra=["-A", "cat > %s" % raw])
    try:
        check(wait_for(cc, "NANO SOUND TEST", 0, 2000), "the sound test")
        cc.step(60)
        press(cc, "3")
        ok = wait_for(cc, "LEVEL 31", 10, 6000, 0)
        for _ in range(400):
            cc.step(10)
            if "NOW" not in text(cc.screen(), 10, 0, 32):
                break
        press(cc, "4")
        wait_for(cc, "SINGLE-BIT", 10, 3000)
        for _ in range(400):
            cc.step(10)
            if "NOW" not in text(cc.screen(), 10, 0, 32):
                break
        cc.step(60)
    finally:
        cc.close()
    a = np.fromfile(raw, dtype="<i2").astype(float)
    tones = segments(a)
    print("   tones heard: %s" % ", ".join("%.0f Hz at %.0f" % (f, amp) for f, amp, _ in tones))
    check(len(tones) == 5, "five tones: four DAC levels, then the single-bit sound (%d)" % len(tones))
    if len(tones) == 5:
        check(all(abs(f - 440) < 15 for f, _, _ in tones), "each 440 Hz")
        amps = [amp for _, amp, _ in tones[:4]]
        check(all(b > 1.6 * a_ for a_, b in zip(amps, amps[1:])),
              "the DAC's four, each louder than the one before (%s)" % ", ".join("%.0f" % x for x in amps))
        check(all(abs(d - 0.7) < 0.05 for _, _, d in tones), "each 0.7 s long")
    print("\n" + ("ALL PASSED" if not tj.fails else "%d FAILED" % len(tj.fails)))
    return 1 if tj.fails else 0


def segments(a, rate=22050):
    """The tones in a recording: runs where the level swings, each with its
    frequency (zero crossings), its peak-to-peak and its length."""
    win = 441
    n = len(a) // win
    env = np.array([np.ptp(a[k * win:(k + 1) * win]) for k in range(n)])
    loud = env > 1000                  # (level 4 on the DAC swings about 2900)
    out, k = [], 0
    while k < n:
        if not loud[k]:
            k += 1
            continue
        j = k
        while j < n and loud[j]:
            j += 1
        if j - k >= 10:
            seg = a[(k + 1) * win:(j - 1) * win]
            s = np.sign(seg - seg.mean())
            up = np.nonzero((s[1:] > 0) & (s[:-1] <= 0))[0]      # rising edges
            f = (len(up) - 1) / ((up[-1] - up[0]) / rate)
            out.append((f, float(np.median(env[k + 1:j - 1])), (j - k) * win / rate))
        k = j
    return out


if __name__ == "__main__":
    sys.exit(main())
