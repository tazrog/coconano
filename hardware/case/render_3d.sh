#!/usr/bin/env bash
# The board, and the board in its tall case, rendered by KiCad for the manual.
#
#   docs/img/case_3d_cover.png   the cover: the board in the tall case, the
#                                top see-through
#   docs/img/case_3d_tall.png    the tall case closed, for its section
#   docs/img/board_3d_angle.png  the bare board, for "The board in pictures"
#   docs/img/case_icon.png       the closed tall case, square, on nothing: the
#                                SD card program's icon, copied to
#                                coco2_sdcard/icon.png as well
#
#   ./render_3d.sh               all four
#   ./render_3d.sh icon          the icon only
#
# KiCad has no 3D models for the Tang Nano, the Lumberg DIN sockets or the
# PJ-307 jack, so simple stand-ins are made here from the same dimensions the
# case's clash model uses: the Nano as a black module on its two female
# headers, the sockets and the jack as black bodies.  The Pico's own model is
# lifted onto its headers the same way.
#
#   1. system python: the case halves and the stand-ins -> VRML in KiCad's
#      model frame (x east, y NORTH, z up from the board's top face, VRML
#      units of 0.1 inch)
#   2. KiCad's python: copies of the board with one extra footprint carrying
#      them as 3D models
#   3. kicad-cli pcb render
#
# Work files go in hardware/case/.render/ (the flatpak cannot see /tmp), which
# is removed at the end.
set -euo pipefail
ONLY="${1:-all}"
cd "$(dirname "$0")"
R="$PWD/.render"; mkdir -p "$R"
IMG="$PWD/../../docs/img"

python3 - "$R" <<'EOF'
import sys, numpy as np
import gen_case as g
import gen_tall_case as t
R = sys.argv[1]

def wrl(shapes, path):
    """shapes: [(manifold, (r, g, b), transparency)]"""
    with open(path, "w") as fh:
        fh.write("#VRML V2.0 utf8\n")
        for m, rgb, tr in shapes:
            mesh = m.to_mesh()
            v = np.asarray(mesh.vert_properties)[:, :3].copy()
            v[:, 2] -= g.Z_BT             # z from the board's top face
            v /= 2.54                        # KiCad reads VRML in 0.1 inch
            t = np.asarray(mesh.tri_verts)
            fh.write("Shape {\n appearance Appearance { material Material {"
                     " diffuseColor %.3f %.3f %.3f specularColor 0.25 0.25 0.25 shininess 0.3"
                     " transparency %.2f } }\n" % (rgb + (tr,)))
            fh.write(" geometry IndexedFaceSet { creaseAngle 0.6\n  coord Coordinate { point [\n")
            fh.write(",\n".join("%.4f %.4f %.4f" % tuple(p) for p in v))
            fh.write("] }\n  coordIndex [\n")
            fh.write(",\n".join("%d,%d,%d,-1" % tuple(f) for f in t))
            fh.write("] }\n}\n")

box, zs = g.box, g.Z_BT
fp = g.FP
black, metal, dark = (0.07, 0.07, 0.08), (0.72, 0.73, 0.75), (0.16, 0.16, 0.17)
parts = []
# female headers under both modules
for ref in ("U1", "U2"):
    for col in sorted(set(round(p["at"][0], 3) for p in fp[ref]["pads"])):
        ys = [p["at"][1] for p in fp[ref]["pads"] if abs(p["at"][0] - col) < 0.01]
        parts.append((box(col - 1.27, col + 1.27, min(ys) - 1.27, max(ys) + 1.27, zs, zs + g.FEMALE_H), black, 0))
# the Tang Nano: its board, the FPGA, and USB-C / HDMI at the ends its
# rotation puts them (drawn USB-C south)
nx, ny = fp["U1"]["at"]
zm = zs + g.MODULE_Z
usb_n = abs(fp["U1"]["rot"]) % 360 == 180
parts.append((box(nx - 11.27, nx + 11.27, ny - 27.02, ny + 27.02, zm, zm + 1.6), (0.05, 0.05, 0.06), 0))
parts.append((box(nx - 4.3, nx + 4.3, ny - 4.3, ny + 4.3, zm + 1.6, zm + 2.8), dark, 0))
north_end, south_end = (-0.9, 6.5), (g.BH - 6.5, g.BH + 0.9)
parts.append((box(nx - 4.5, nx + 4.5, *(north_end if usb_n else south_end), zm + 1.6, zm + 4.9), metal, 0))
hd = (-0.9, 10.1) if not usb_n else (g.BH - 11.0, g.BH + 0.9)
parts.append((box(nx - 7.5, nx + 7.5, *hd, zm + 1.6, zm + 7.6), metal, 0))
# the two DIN sockets and the headphone jack
for x in g.DIN_X:
    parts.append((box(x - 10.5, x + 10.5, -0.49, 18.9, zs, zs + 19.5), black, 0))
    parts.append((g.cyl_y(x, zs + g.DIN_Z, 6.0, -0.6, 0.2), metal, 0))
jx0 = [f for f in g.GEO["footprints"] if f["ref"] == "J3"][0]["bbox"]
parts.append((box(g.BW - 11, g.BW - 0.2, jx0[1] + 0.3, jx0[1] + jx0[3] - 0.3, zs, zs + 6.2), black, 0))
parts.append((g.cyl_x(g.JACK_Y, zs + g.JACK_Z, 3.0, g.BW - 1, g.BW + 3.3), metal, 0))
wrl(parts, R + "/standins.wrl")
# the tall case's two halves, a dark bottom and a light top (the board sits
# in it where it sits in the thin case, so the stand-ins serve both)
wrl([(t.make_base(), (0.29, 0.29, 0.31), 0)], R + "/tall_base.wrl")
wrl([(t.make_lid(), (0.80, 0.79, 0.76), 0)], R + "/tall_lid.wrl")
open(R + "/module_z.txt", "w").write("%.3f" % g.MODULE_Z)
print("meshes written")
EOF

flatpak run --command=python3 --filesystem=home org.kicad.KiCad - "$R" <<'EOF'
import sys, pcbnew
R = sys.argv[1]
MODULE_Z = float(open(R + "/module_z.txt").read())
# the cover shows the board through a see-through top; the icon is closed
for name, models in (("bare", [("standins.wrl", 1.0)]),
                     ("open", [("standins.wrl", 1.0), ("tall_base.wrl", 1.0), ("tall_lid.wrl", 0.35)]),
                     ("closed", [("standins.wrl", 1.0), ("tall_base.wrl", 1.0), ("tall_lid.wrl", 1.0)])):
    b = pcbnew.LoadBoard("../joystick_board/coco2_joystick.kicad_pcb")
    # the Pico's own model sits on the board; lift it onto its headers
    for m in b.FindFootprintByReference("U2").Models():
        m.m_Offset.z = m.m_Offset.z + MODULE_Z
    fp = pcbnew.FOOTPRINT(b)
    fp.SetReference("RENDER"); fp.Reference().SetVisible(False); fp.Value().SetVisible(False)
    fp.SetPosition(pcbnew.VECTOR2I(0, 0))
    for f, opacity in models:
        m = pcbnew.FP_3DMODEL(); m.m_Filename = R + "/" + f; m.m_Opacity = opacity
        fp.Add3DModel(m)
    b.Add(fp)
    b.Save(R + "/%s.kicad_pcb" % name)
print("render boards saved")
EOF

K="flatpak run --command=kicad-cli --filesystem=home org.kicad.KiCad"
if [ "$ONLY" != icon ]; then
# The case runs far past the board, which is what the camera centres on, so
# the cover is rendered wide and cropped to what was drawn.
$K pcb render --side top --quality high --background transparent --perspective \
   --rotate "-40,0,-24" --zoom 0.34 --width 2600 --height 2600 \
   -o "$R/cover_raw.png" "$R/open.kicad_pcb" | tail -1
# The tall case closed, from the south-west, where its windows are.
$K pcb render --side top --quality high --background transparent --perspective \
   --rotate "-50,0,24" --zoom 0.34 --width 2400 --height 2400 \
   -o "$R/tall_raw.png" "$R/closed.kicad_pcb" | tail -1
python3 - "$R/cover_raw.png" "$IMG/case_3d_cover.png" "$R/tall_raw.png" "$IMG/case_3d_tall.png" <<'PYEOF'
import sys, gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
for raw, out in zip(sys.argv[1::2], sys.argv[2::2]):
    src = GdkPixbuf.Pixbuf.new_from_file(raw)
    w, h, n, rs = src.get_width(), src.get_height(), src.get_n_channels(), src.get_rowstride()
    px = src.get_pixels()
    xs, ys = [], []
    for y in range(0, h, 3):
        row = px[y * rs:y * rs + w * n]
        for x in range(0, w, 3):
            if row[x * n + 3] > 40:
                xs.append(x); ys.append(y)
    m = 30
    x0, x1 = max(0, min(xs) - m), min(w, max(xs) + m)
    y0, y1 = max(0, min(ys) - m), min(h, max(ys) + m)
    src.new_subpixbuf(x0, y0, x1 - x0, y1 - y0).savev(out, "png", [], [])
    print("wrote", out, x1 - x0, "x", y1 - y0)
PYEOF
$K pcb render --side top --quality high --background opaque --perspective --floor \
   --rotate "-38,0,-22" --zoom 1.0 --width 1800 --height 1100 \
   -o "$IMG/board_3d_angle.png" "$R/bare.kicad_pcb" | tail -1
fi
# The icon: the closed tall case, seen from above its joystick corner, then
# cropped to what was drawn and centred on a square.
$K pcb render --side top --quality high --background transparent --perspective \
   --rotate "-52,0,-30" --zoom 0.30 --width 1600 --height 1600 \
   -o "$R/icon_raw.png" "$R/closed.kicad_pcb" | tail -1
python3 - "$R/icon_raw.png" "$IMG/case_icon.png" <<'EOF'
import sys, gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf, GLib
src = GdkPixbuf.Pixbuf.new_from_file(sys.argv[1])
w, h, n, rs = src.get_width(), src.get_height(), src.get_n_channels(), src.get_rowstride()
# The renderer casts a soft shadow onto a floor that is not drawn: pure black
# at low alpha, which at icon size is a grey smudge.  The case is
# opaque, and their anti-aliased edges have colour, so only that shadow goes.
px = bytearray(src.get_pixels())
for y in range(h):
    for o in range(y * rs, y * rs + w * n, n):
        if px[o + 3] < 160 and px[o] < 12 and px[o + 1] < 12 and px[o + 2] < 12:
            px[o + 3] = 0
src = GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(bytes(px)),
                                      GdkPixbuf.Colorspace.RGB, True, 8, w, h, rs)
xs, ys = [], []
for y in range(0, h, 2):
    row = px[y * rs:y * rs + w * n]
    for x in range(0, w, 2):
        if row[x * n + 3] > 8:
            xs.append(x)
            ys.append(y)
x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
side = int(max(x1 - x0, y1 - y0) * 1.04)
sq = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, side, side)
sq.fill(0x00000000)
src.copy_area(x0, y0, x1 - x0, y1 - y0, sq, (side - (x1 - x0)) // 2, (side - (y1 - y0)) // 2)
sq.scale_simple(256, 256, GdkPixbuf.InterpType.HYPER).savev(sys.argv[2], "png", [], [])
print("wrote", sys.argv[2])
EOF
cp "$IMG/case_icon.png" ../../coco2_sdcard/icon.png
rm -rf "$R"
if [ "$ONLY" = icon ]; then
    echo "wrote case_icon.png, and copied it to coco2_sdcard/icon.png"
else
    echo "wrote case_3d_cover.png, case_3d_tall.png, board_3d_angle.png and case_icon.png (copied to coco2_sdcard/icon.png)"
fi
