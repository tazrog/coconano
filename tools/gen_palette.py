#!/usr/bin/env python3
"""The GIME's 64 colours as a monitor shows them, RGB and composite.

    python3 tools/gen_palette.py src/gime/palette.hex

128 lines of 24-bit RRGGBB: entries 0-63 are a colour on an RGB monitor
(CM-8), 64-127 the same colour on a composite monitor or TV.  gime_video.v
reads it as a block-RAM ROM, picked by SETTINGS > MONITOR.

Both are worked out from the voltages XRoar's author measured on a real GIME
(xroar src/coco3.c), not made up:

  RGB: each channel is two bits, and the four levels are 0, 1.0, 1.6 and
  2.0 V peak to peak -- not evenly spaced.  Scaled so the top one is full
  brightness: 0, 0.50, 0.80, 1.00.

  Composite: bits 5-4 are an intensity and bits 3-0 a hue.  Hue 0 (and
  colour 63) is a grey; otherwise the GIME switches between a low and a high
  voltage at the colour subcarrier, so luma is their average and saturation
  their difference, at a phase of (hue, skipping one step after hue 11) in
  sixteenths of a turn.  NTSC only, as on the machine: a PAL CoCo 3 had no
  composite colour of this kind.
"""
import math
import sys

RGB_LEVEL = [0.0, 0.460 / 0.920, 0.736 / 0.920, 1.0]

V_BURST_LOW, V0, V1, V2, V3, V4 = -0.210, 0.000, 0.170, 0.380, 0.580, 0.750
CMP = [(V0, V_BURST_LOW, V2), (V1, V0, V3), (V2, V1, V4), (V4, V2, V4)]


def byte(v):
    return max(0, min(255, int(round(v * 255))))


def rgb(c):
    r = RGB_LEVEL[((c >> 4) & 2) | ((c >> 2) & 1)]
    g = RGB_LEVEL[((c >> 3) & 2) | ((c >> 1) & 1)]
    b = RGB_LEVEL[((c >> 2) & 2) | (c & 1)]
    return byte(r), byte(g), byte(b)


def composite(c):
    intensity, phase = c >> 4, c & 15
    grey, lo, hi = CMP[intensity]
    # Scaled to the peak level.  XRoar lifts everything by 0.2 on top of
    # this; a television puts blanking at black, and so does this.
    grey, lo, hi = (v / V4 for v in (grey, lo, hi))
    if phase == 0 or c == 63:
        y, b_y, r_y = grey, 0.0, 0.0
    else:
        ph = ((phase + (phase >= 12)) + 9) % 16
        hue = 2 * math.pi * ph / 16 + 2 * math.pi * 15 / 1600
        amp = (hi - lo) / 2
        b_y = amp * math.sin(hue) / 1.414 / 0.504
        r_y = amp * math.cos(hue) / 1.414 / 0.711
        y = (hi + lo) / 2
    r = y + r_y
    b = y + b_y
    g = y - 0.1942 * b_y - 0.5094 * r_y
    return byte(r), byte(g), byte(b)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "palette.hex"
    with open(out, "w") as f:
        for c in range(64):
            f.write("%02x%02x%02x\n" % rgb(c))
        for c in range(64):
            f.write("%02x%02x%02x\n" % composite(c))
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
