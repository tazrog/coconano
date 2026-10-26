#!/usr/bin/env python3
"""Dump the board's geometry to board_geometry.json for the manual's drawings.

Run inside KiCad's own Python, the same way as build_pcb.py:

    flatpak run --command=python3 org.kicad.KiCad export_geometry.py

The manual's assembly pictures (tools/gen_assembly.py) are traced from this
file rather than drawn by hand, so a part that moves on the board moves in the
manual the next time it is rebuilt -- the two cannot drift apart.

Coordinates are millimetres with the board's top-left corner at (0, 0), x to
the east and y to the south, exactly as KiCad draws the top side.
"""
import json
import os

import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
board = pcbnew.LoadBoard(os.path.join(HERE, "coco2_joystick.kicad_pcb"))

def mm(v):
    return round(pcbnew.ToMM(v), 3)

edge = board.GetBoardEdgesBoundingBox()
ox, oy = edge.GetX(), edge.GetY()

def xy(p):
    return [mm(p.x - ox), mm(p.y - oy)]

out = {
    "board": {"w": mm(edge.GetWidth()), "h": mm(edge.GetHeight())},
    "footprints": [],
}

for fp in board.GetFootprints():
    # The body outline: the front courtyard if the footprint has one, else the
    # bounding box of its graphics without the reference and value text.
    cy = fp.GetCourtyard(pcbnew.F_CrtYd)
    if cy.OutlineCount():
        bb = cy.BBox()
    else:
        bb = fp.GetBoundingBox(False)
    pads = []
    for pad in fp.Pads():
        size = pad.GetSize(pcbnew.F_Cu) if hasattr(pad, "GetSize") else pad.GetSize()
        try:
            drill = mm(pad.GetDrillSize().x)
        except Exception:
            drill = 0
        shape = pad.GetShape(pcbnew.F_Cu) if pad.GetShape.__code__.co_argcount > 1 else pad.GetShape()
        pads.append({
            "num": pad.GetNumber(),
            "at": xy(pad.GetPosition()),
            "w": mm(size.x), "h": mm(size.y),
            "round": shape in (pcbnew.PAD_SHAPE_CIRCLE, pcbnew.PAD_SHAPE_OVAL),
            "drill": drill,
            "net": pad.GetNetname(),
        })
    out["footprints"].append({
        "ref": fp.GetReference(),
        "value": fp.GetValue(),
        "lib": str(fp.GetFPID().GetLibItemName()),
        "at": xy(fp.GetPosition()),
        "rot": round(fp.GetOrientationDegrees(), 1),
        "bbox": [mm(bb.GetX() - ox), mm(bb.GetY() - oy),
                 mm(bb.GetWidth()), mm(bb.GetHeight())],
        "pads": pads,
    })

out["footprints"].sort(key=lambda f: f["ref"])
path = os.path.join(HERE, "board_geometry.json")
with open(path, "w") as fh:
    json.dump(out, fh, indent=1)
print("wrote", path, "--", len(out["footprints"]), "footprints,",
      out["board"]["w"], "x", out["board"]["h"], "mm")
