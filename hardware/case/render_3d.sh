#!/usr/bin/env bash
# The board, and the board in its case, rendered by KiCad for the manual.
#
#   docs/img/case_3d_cover.png   the cover: the board inside the case, the lid
#                                see-through
#   docs/img/board_3d_angle.png  the bare board, for "The board in pictures"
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
cd "$(dirname "$0")"
R="$PWD/.render"; mkdir -p "$R"
IMG="$PWD/../../docs/img"

python3 - "$R" <<'EOF'
import sys, numpy as np
import gen_case as g
R = sys.argv[1]

def wrl(shapes, path):
    """shapes: [(manifold, (r, g, b), transparency)]"""
    with open(path, "w") as fh:
        fh.write("#VRML V2.0 utf8\n")
        for m, rgb, tr in shapes:
            mesh = m.to_mesh()
            v = np.asarray(mesh.vert_properties)[:, :3].copy()
            v[:, 2] -= g.Z_SPLIT             # z from the board's top face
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

box, zs = g.box, g.Z_SPLIT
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
wrl([(g.make_base(), (0.29, 0.29, 0.31), 0)], R + "/case_base.wrl")
wrl([(g.make_lid(), (0.81, 0.80, 0.78), 0)], R + "/case_lid.wrl")
open(R + "/module_z.txt", "w").write("%.3f" % g.MODULE_Z)
print("meshes written")
EOF

flatpak run --command=python3 --filesystem=home org.kicad.KiCad - "$R" <<'EOF'
import sys, pcbnew
R = sys.argv[1]
MODULE_Z = float(open(R + "/module_z.txt").read())
for name, models in (("bare", [("standins.wrl", 1.0)]),
                     ("cased", [("standins.wrl", 1.0), ("case_base.wrl", 1.0), ("case_lid.wrl", 0.30)])):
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
$K pcb render --side top --quality high --background transparent --perspective \
   --rotate "-40,0,-24" --zoom 0.86 --width 2000 --height 1250 \
   -o "$IMG/case_3d_cover.png" "$R/cased.kicad_pcb" | tail -1
$K pcb render --side top --quality high --background opaque --perspective --floor \
   --rotate "-38,0,-22" --zoom 1.0 --width 1800 --height 1100 \
   -o "$IMG/board_3d_angle.png" "$R/bare.kicad_pcb" | tail -1
rm -rf "$R"
echo "wrote case_3d_cover.png and board_3d_angle.png"
