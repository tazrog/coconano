#!/usr/bin/env python3
"""Draw the menu overlay's colours without a build.

    python3 tools/menu_render.py            # writes sim/menu_scene{0..4}.png

Runs sim/rtl/tb_menu_colours.v -- the real menu_overlay.v and character ROM
-- once per screen (root, DISKS, SETTINGS, TAPES) and writes each frame as a
PNG.  No PIL: the PNG is written with zlib.
"""
import os, subprocess, struct, sys, tempfile, zlib
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, "..")
SRC = ["sim/rtl/tb_menu_colours.v", "src/video/menu_overlay.v", "src/video/video_timing.v",
       "src/mem/coco_memory.v", "sim/rtl/gowin_prims.v"]
def png(path, w, h, px):
    raw = b"".join(b"\x00" + bytes(px[y * w * 3:(y + 1) * w * 3]) for y in range(h))
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                           + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))
exe = os.path.join(tempfile.mkdtemp(), "tb")
subprocess.check_call(["iverilog", "-g2012", "-I", "src", "-I", "src/video", "-o", exe] + SRC, cwd=ROOT)
for scene in range(5):
    subprocess.check_call(["vvp", "-n", exe, "+scene=%d" % scene], cwd=ROOT, stdout=subprocess.DEVNULL)
    W, H = 720, 480
    px = bytearray(W * H * 3)
    for l in open(os.path.join(ROOT, "menu_frame.txt")):
        x, y, c = l.split(); x, y, c = int(x), int(y), int(c, 16)
        i = (y * W + x) * 3; px[i:i + 3] = bytes(((c >> 16) & 255, (c >> 8) & 255, c & 255))
    os.remove(os.path.join(ROOT, "menu_frame.txt"))
    out = os.path.join(ROOT, "sim", "menu_scene%d.png" % scene)
    png(out, W, H, px); print("wrote", out)
