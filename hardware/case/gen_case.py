#!/usr/bin/env python3
"""The THIN case for the CoCo2 Nano board, the size and shape of a Color
Computer Program Pak: two halves, the board lying flat in the bottom one.
(The tall case, which covers everything and has four corner screws, is
gen_tall_case.py's; it uses this file's board model, supports and helpers.)

    python3 hardware/case/gen_case.py            # writes the STLs and previews

Writes, next to this file:

    thin_case_base.stl    the bottom half, printed floor down, as it comes
    thin_case_lid.stl     the top half, printed UPSIDE DOWN (its top on the bed)
    thin_preview_*.svg    shaded views and drawings for checking without a slicer
    (the clash check runs every time: see main())

Everything is placed from ../joystick_board/board_geometry.json -- the same
footprint positions the PCB is built from -- so if the board moves, re-export
the geometry (see make_manual.sh) and run this again.

The shape.  A Program Pak, measured off a real one by the owner (2026-10-11),
is 108 mm long and 23.5 mm thick.  This is as thick, in a bottom half of
12.7 and a top half of 10.8, but 107 long, and not the pak's 76 mm wide: it
is only as wide as the board, 61.1 mm (the owner's choices, 2026-10-11).  The board with both modules on it is taller than
that inside: the Tang Nano's top (HDMI socket) is 1.4 mm above the case's
top, the joystick DIN sockets 1.8 mm.  They come up through openings in the
top, the Nano's doing for the vents over it too.  There is no cartridge
connector and no opening for one.

The board (100.1 x 55.1) lies along the case, as a Program Pak's own board
does, its east end at the label end -- the end that stands out of the
computer, with the game's name on it -- and the headphone jack out through
that end.  Its north edge, against one long side, has the two joystick DIN
sockets, nearest the label end, and the HDMI.  Its south edge, 1 mm from the
other long side, has the Tang Nano's USB-C power socket, the Pico's micro-USB
for the keyboard, the microSD card under the Nano, and the reset button.  The
power plug and the keyboard's OTG adapter go in through notches in the
south side; the card and the button are reached through two openings that
run from the top over that edge down the south side.  (The owner's choices, 2026-10-11, after trying the board
across a bigger case: the joysticks and the power socket are on the board's
two long edges, so with the board along the case the joysticks come out of
the side, at the label end's corner.)

How it goes together.  The board sits in the bottom half on a ledge, ribs and
posts placed where nothing is soldered underneath.  The top half's walls come
down onto the bottom half's, a tongue on the bottom one in a groove in the
top one lining them up.  One M3 screw goes in from underneath, through the
board's mounting hole (H1) into a standoff that comes down from the top
onto the board's ground pad, which clamps the board and holds the halves
together.  There is no room for any other: the case is as narrow as the
board.  Vents over and under the Tang Nano, the one
thing in here that gets warm.

The one number worth measuring before printing is MODULE_Z: how far the
underside of the Tang Nano and the Pico sit above the board.  It sets the
height of the HDMI and micro-USB openings, and the Nano's top is what sets
the case's inside height (with 0.7 mm to spare).  The default assumes 8.5 mm
female headers with the modules' male headers' 2.5 mm plastic on top.

(Until 2026-10-11 this was a stand with no lid; before 2026-10-10 a two-part
box the size of the board.)

Needs the manifold3d package (pip install manifold3d).
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
for extra in os.environ.get("CASE_PYLIB", "").split(os.pathsep):
    if extra:
        sys.path.insert(0, extra)
try:
    import manifold3d as mf
except ImportError:
    raise SystemExit("needs manifold3d: pip install manifold3d "
                     "(or point CASE_PYLIB at a directory holding it)")
import numpy as np

GEO = json.load(open(os.path.join(HERE, "..", "joystick_board", "board_geometry.json")))
FP = {f["ref"]: f for f in GEO["footprints"]}
BW, BH = GEO["board"]["w"], GEO["board"]["h"]          # 100.1 x 55.1

# --- parameters, mm ---------------------------------------------------------
# PCB coordinates throughout: x east, y SOUTH (KiCad's way), z up.  North is
# the DIN / HDMI / Pico micro-USB edge, south the Nano's USB-C and the reset
# button, east the headphone jack.
CART_L = 107.0                       # a real Program Pak's 108, less 1 mm (the owner's choice)
SOUTH_M = 1.0                        # inside the south wall, past the board's edge
H_BASE, H_LID = 12.7, 10.8            # the two halves: the pak's 23.5
W_T     = 2.0         # walls
FLOOR   = 1.4
CEIL    = 1.4
STANDOFF = 2.8        # floor to board underside: trimmed leads, 2.5 mm
PCB_T   = 1.6
R_IN    = 1.0         # inside corner radius; the outside is R_IN + W_T
SEG     = 64

# The Tang Nano and the Pico plug into 2.54 mm FEMALE headers on the board, and
# sit on their own male headers' plastic: board top to module underside is the
# socket's height plus that spacer.
FEMALE_H    = 8.5
MALE_SPACER = 2.5
MODULE_Z = FEMALE_H + MALE_SPACER

Z_PCB_BOT = FLOOR + STANDOFF
Z_BT      = Z_PCB_BOT + PCB_T          # the board's top face
Z_SPLIT   = H_BASE                     # where the halves meet
Z_TOP     = H_BASE + H_LID
Z_CEIL    = Z_TOP - CEIL               # the inside of the top

# The inside of the walls.  The case's length runs east-west, along the board.
# East, the label end: the headphone jack's barrel stands 3.3 mm past the
# board edge, its last 0.9 mm in its hole in the wall (so the case is 107
# long and still has 0.5 mm at the west end).  North, a long side: the DIN
# faces overhang the edge by 0.5 mm, the modules' sockets by up to 1.  West
# is the cartridge-opening end.
X1 = BW + 2.4
X0 = X1 - (CART_L - 2 * W_T)
Y0 = -1.0
Y1 = BH + SOUTH_M                      # as narrow as the board allows
CASE_W = Y1 - Y0 + 2 * W_T
assert X0 <= -0.3, "the board does not fit along the case"

# --- the parts' own positions, from the footprints ---------------------------
NANO_X = FP["U1"]["at"][0]                               # module centre line
NANO_Y = FP["U1"]["at"][1]
PICO_X = (FP["U2"]["pads"][0]["at"][0] + FP["U2"]["pads"][20]["at"][0]) / 2
DIN_X  = [FP["J1"]["at"][0], FP["J2"]["at"][0]]          # bore centres
DIN_Z  = 10.0         # Lumberg 0105: bore centre above the board
DIN_D  = 15.5         # bore is 14.0; the plug's shell passes this
DIN_TOP = 19.5        # the socket's height, by the data sheet
JACK_Y = FP["J3"]["at"][1]
JACK_Z = 3.0          # PJ-307 barrel centre above the board, 6 mm barrel
assert FP["U1"]["rot"] % 360 == 0, "gen_case.py expects the Nano's USB-C on the south edge"
assert round(abs(FP["U2"]["rot"])) % 360 == 180, "gen_case.py expects the Pico's micro-USB on the south edge"
SW_X   = sum(p["at"][0] for p in FP["SW1"]["pads"] if p["num"]) / 2
SW_Z   = 3.5          # right-angle tactile: plunger centre above the board
H1_AT  = next(p["at"] for p in FP["H1"]["pads"])
ZM     = MODULE_Z

# --- helpers: build in PCB coordinates, emit with y pointing NORTH -----------
def box(x0, x1, y0, y1, z0, z1):
    x0, x1 = min(x0, x1), max(x0, x1)
    y0, y1 = min(y0, y1), max(y0, y1)
    return mf.Manifold.cube([x1 - x0, y1 - y0, z1 - z0]).translate([x0, -y1, z0])

def cyl_z(x, y, r, z0, z1, seg=SEG):
    return mf.Manifold.cylinder(z1 - z0, r, r, seg).translate([x, -y, z0])

def cone_z(x, y, r0, r1, z0, z1, seg=SEG):
    return mf.Manifold.cylinder(z1 - z0, r0, r1, seg).translate([x, -y, z0])

def cyl_y(x, z, r, y0, y1, seg=SEG):
    """A cylinder along the PCB's y axis (a hole through a north/south wall)."""
    y0, y1 = min(y0, y1), max(y0, y1)
    c = mf.Manifold.cylinder(y1 - y0, r, r, seg).rotate([90, 0, 0])   # now along -Y
    return c.translate([x, -y0, z])

def cyl_x(y, z, r, x0, x1, seg=SEG):
    c = mf.Manifold.cylinder(x1 - x0, r, r, seg).rotate([0, 90, 0])   # along +X
    return c.translate([x0, -y, z])

def union(parts):
    parts = [p for p in parts if p is not None]
    return mf.Manifold.batch_boolean(parts, mf.OpType.Add) if len(parts) > 1 else parts[0]

def rbox(x0, x1, y0, y1, z0, z1, r):
    """A box with its four vertical edges rounded."""
    parts = [box(x0 + r, x1 - r, y0, y1, z0, z1), box(x0, x1, y0 + r, y1 - r, z0, z1)]
    for x in (x0 + r, x1 - r):
        for y in (y0 + r, y1 - r):
            parts.append(cyl_z(x, y, r, z0, z1))
    return union(parts)

def outline(d, z0, z1):
    """The inside of the walls pushed d mm out, corners rounded concentrically,
    so the walls, the tongue and the groove keep their thickness round them."""
    return rbox(X0 - d, X1 + d, Y0 - d, Y1 + d, z0, z1, R_IN + d)

def shell(z0, z1):
    return outline(W_T, z0, z1)

def inside(z0, z1):
    return outline(0.0, z0, z1)

# --- the joint ---------------------------------------------------------------
# A tongue along the middle of the bottom half's wall top, in a groove in the
# top half's wall bottom: it lines the halves up and keeps a fingertip of
# light out of the seam.  0.15 mm clear a side, 0.3 mm over its top.
TONGUE_W, TONGUE_H = 0.8, 1.2
GROOVE_W, GROOVE_H = 1.1, 1.5

def ring(d_mid, w, z0, z1):
    return outline(d_mid + w / 2, z0, z1) - outline(d_mid - w / 2, z0 - 1, z1 + 1)

# --- where the board may be touched -----------------------------------------
PADS = [(p["at"][0], p["at"][1], max(p["w"], p["h"]) / 2)
        for f in GEO["footprints"] for p in f["pads"] if p.get("drill")]

def clear_of_pads(x, y, r, margin=1.0):
    return all(math.hypot(x - px, y - py) >= r + pr + margin for px, py, pr in PADS)

# Top-side envelopes: every footprint's box, plus the two modules' full
# outlines, which are over the board even where they have no pads.
NANO_BOX = (NANO_X - 11.3, NANO_X + 11.3, NANO_Y - 27.1, NANO_Y + 27.1)
# On the Nano's top only the HDMI socket, at its north end, stands taller than
# the case; everything else is NANO_PARTS or less (the USB-C socket is the
# tallest of them).  Measure yours.
HDMI_DEPTH = 12.5          # the HDMI socket, back from the board's north edge
NANO_PARTS = 3.3
PICO_BOX = (PICO_X - 10.6, PICO_X + 10.6, 1.0, BH - 0.05)
def top_boxes():
    out = [NANO_BOX, PICO_BOX]
    for f in GEO["footprints"]:
        x, y, w, h = f["bbox"]
        out.append((x, x + w, y, y + h))
    return out

def clear_of_top(x, y, r, margin=0.8):
    for bx0, bx1, by0, by1 in top_boxes():
        dx = max(bx0 - x, 0, x - bx1)
        dy = max(by0 - y, 0, y - by1)
        if math.hypot(dx, dy) < r + margin:
            return False
    return True

def pick(cands, ok, r, spacing):
    out = []
    for x, y in cands:
        if ok(x, y, r) and all(math.hypot(x - a, y - b) >= spacing for a, b in out):
            out.append((x, y))
    return out

# --- what holds the board up ----------------------------------------------------
# Three kinds of support, every one laid out by rule and then cut back wherever
# it would land on a solder joint (a lead, or a pad's fillet, underneath):
#
#   ledge   a 1.6 mm strip around the whole edge of the board, the way a
#           moulded case carries a PCB;
#   ribs    either side of each of the four header rows, because pushing a
#           module into its female headers is forty pins' worth of force, and
#           it wants the board held right beside the pins;
#   posts   round ones, added wherever the ledge and ribs leave a patch of
#           board more than GAP_MAX from any support -- under the DIN sockets,
#           which take a plug's push, above all.
LEDGE_W, RIB_W, POST_SR = 1.6, 1.6, 2.2
GAP_MAX = 10.0

def clear_runs(p0, p1, half, margin=0.5, step=0.25, min_len=3.0):
    """The stretches of the line p0-p1 where a bar half wide misses every pad."""
    (x0, y0), (x1, y1) = p0, p1
    L = math.hypot(x1 - x0, y1 - y0)
    n = max(1, int(L / step))
    ok = [clear_of_pads(x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n, half, margin)
          for k in range(n + 1)]
    runs, start = [], None
    for k, good in enumerate(ok + [False]):
        if good and start is None:
            start = k
        elif not good and start is not None:
            t0, t1 = start / n, (k - 1) / n
            if (t1 - t0) * L >= min_len:
                runs.append(((x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0),
                             (x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1)))
            start = None
    return runs

def bars():
    """(p0, p1, width) for every ledge and rib segment."""
    out = []
    e = LEDGE_W / 2 + 0.2                    # ledge centre, in from the edge
    for p0, p1 in (((e, e), (BW - e, e)), ((e, BH - e), (BW - e, BH - e)),
                   ((e, e), (e, BH - e)), ((BW - e, e), (BW - e, BH - e))):
        out += [(a, b, LEDGE_W) for a, b in clear_runs(p0, p1, LEDGE_W / 2)]
    for ref in ("U1", "U2"):
        pads = FP[ref]["pads"]
        for col in sorted(set(round(p["at"][0], 3) for p in pads)):
            ys = [p["at"][1] for p in pads if abs(p["at"][0] - col) < 0.01]
            for dx in (-2.45, 2.45):
                x = col + dx
                out += [(a, b, RIB_W) for a, b in
                        clear_runs((x, min(ys) - 1.0), (x, max(ys) + 1.0), RIB_W / 2)]
    return out

def bar_solid(p0, p1, w, z0, z1):
    # the ends come in by half a width, so the bar stays inside the swept
    # circle that clear_runs actually tested
    (x0, y0), (x1, y1) = p0, p1
    h = w / 2
    if abs(y1 - y0) < 1e-9:
        return box(min(x0, x1) + h, max(x0, x1) - h, y0 - h, y0 + h, z0, z1)
    return box(x0 - h, x0 + h, min(y0, y1) + h, max(y0, y1) - h, z0, z1)

def support_points(bs, posts):
    pts = []
    for (x0, y0), (x1, y1), w in bs:
        n = max(1, int(math.hypot(x1 - x0, y1 - y0)))
        pts += [(x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n) for k in range(n + 1)]
    return pts + list(posts)

def worst_gap(pts):
    """The point of the board farthest from any support, and how far."""
    P = np.array(pts)
    worst = (0, None)
    for gx in np.arange(1.0, BW, 1.0):
        for gy in np.arange(1.0, BH, 1.0):
            d = np.sqrt(((P - (gx, gy)) ** 2).sum(axis=1)).min()
            if d > worst[0]:
                worst = (d, (gx, gy))
    return worst

def fill_posts(bs, seeds=()):
    """Round posts: first at the seeds, then wherever a patch of board is
    still GAP_MAX from anything -- never crowding another post."""
    posts = [(x, y) for x, y in seeds if clear_of_pads(x, y, POST_SR, 0.6)]
    cands = [(float(x), float(y)) for x in np.arange(2.5, BW - 2.4, 0.5)
             for y in np.arange(2.5, BH - 2.4, 0.5) if clear_of_pads(x, y, POST_SR, 0.6)]
    for _ in range(40):
        d, (gx, gy) = worst_gap(support_points(bs, posts))
        if d <= GAP_MAX:
            break
        free = [c for c in cands if all(math.hypot(c[0] - a, c[1] - b) >= 3 * POST_SR for a, b in posts)]
        if not free:
            break
        best = min(free, key=lambda c: math.hypot(c[0] - gx, c[1] - gy))
        if math.hypot(best[0] - gx, best[1] - gy) >= d - 1.0:
            break                       # nothing that can go there would help
        posts.append(best)
    return posts

# A clear patch on top is a clear patch underneath, so these seed the posts.
SEEDS = pick([(53.0, 21.8), (54.2, 40.0), (82.5, 23.5), (82.5, 33.0), (60.0, 52.5),
              (70.0, 45.0), (84.0, 52.5), (99.1, 37.8)],
             lambda x, y, r: clear_of_top(x, y, r, 0.5), 1.6, 6.0)
BARS = bars()
SUPPORTS = fill_posts(BARS, seeds=SEEDS + [(x, 7.5) for x in DIN_X])

# --- the screws ------------------------------------------------------------------
# M3 pan heads from underneath, each in a counterbore so the case sits flat.
SCREW_CLR  = 1.7      # clearance hole through the bottom half, 3.4 mm
HEAD_R     = 3.1      # counterbore for an ISO 7045 pan head (5.6 mm) + play
HEAD_DEPTH = 2.8      # the head sits inside the bottom, not proud of it
PILOT_R    = 1.25     # 2.5 mm pilot: M3 self-tapping, or a machine screw cut in
# The board's: bottom-half boss -> board (H1) -> standoff from the top onto
# H1's 6.4 mm ground pad.  The boss carries a foot round the counterbore up to
# FOOT_Z, which is below where any lead under the board reaches.
BOSS_R     = 3.5        # wider than the counterbore (HEAD_R), or it stands on nothing
FOOT_R, FOOT_Z = 4.0, 1.6
STAND_R    = 2.8
STAND_FLARE = (3.0, 2.0)   # radius at the ceiling, and how far down: the Nano's opening is 3.1 away
H1_SCREW   = 12.0     # M3 x 12
H1_PILOT   = 13.0
# That is the only screw: the case is as narrow as the board and its ends
# have 0.5 and 2.4 mm beside it, so there is nowhere else for one.  The
# tongue in its groove keeps the halves lined up.
SHANK_Z0   = HEAD_DEPTH - 0.4    # where a seated head's underside is

# --- the openings ------------------------------------------------------------------
# Each is cut through both halves at once, so one that crosses the seam (the
# DIN holes) is simply shared between them.  WIN_M is the margin round a
# plug's outline; plug_paths() proves each plug still goes in.
WIN_M = 0.35

def window_n(c, width, za, zb, r):
    """A rounded window through the north wall, za..zb absolute."""
    y0, y1 = Y0 - W_T - 3, Y0 + 1
    r = min(r, width / 2, (zb - za) / 2)
    x0, x1 = c - width / 2, c + width / 2
    parts = [box(x0 + r, x1 - r, y0, y1, za, zb), box(x0, x1, y0, y1, za + r, zb - r)]
    for x in (x0 + r, x1 - r):
        for z in (za + r, zb - r):
            parts.append(cyl_y(x, z, r, y0, y1))
    return union(parts)

def window_s(c, width, za, zb, r):
    """A rounded window through the south wall, za..zb absolute."""
    y0, y1 = Y1 - 1, Y1 + W_T + 3
    r = min(r, width / 2, (zb - za) / 2)
    x0, x1 = c - width / 2, c + width / 2
    parts = [box(x0 + r, x1 - r, y0, y1, za, zb), box(x0, x1, y0, y1, za + r, zb - r)]
    for x in (x0 + r, x1 - r):
        for z in (za + r, zb - r):
            parts.append(cyl_y(x, z, r, y0, y1))
    return union(parts)

# The openings in the top, over the board's south edge: one over the Nano's
# USB-C end, where the microSD card goes in under it, and one over the reset
# button, whose plunger points south at the board's edge.  Each runs from a
# few millimetres over the board and on through the south wall, then down
# that wall into the bottom half (to SD_NOTCH_Z and RESET_NOTCH_Z), so the
# card and the plunger, right behind the wall, are reached from the side as
# well as from above.
SD_NOTCH_Z = Z_BT              # the bottom half's wall stays below the board's top
RESET_NOTCH_Z = Z_BT - 0.5     # ... and well below the plunger (SW_Z over the board)
OPENS = [(NANO_X - 15.0, NANO_X + 15.0, BH - 14.0, Y1 + W_T + 1.0),
         (SW_X - 5.5, SW_X + 5.5, BH - 6.0, Y1 + W_T + 1.0)]
# What stands taller than the case comes up through the top: the Tang Nano
# (and so its vents are the opening itself) and the two DIN sockets.
THROUGH_M = 0.5
THROUGH = [(NANO_BOX[0] - THROUGH_M, NANO_BOX[1] + THROUGH_M, NANO_BOX[2] - THROUGH_M,
            HDMI_DEPTH + 1.0)]
# The DIN sockets share one: between them the top half's north wall would be
# slivers held by a strip 1 mm wide, so over both the top half has no wall
# (DIN_SPAN, in cutters()) and the bottom half's wall is cut round the bores.
DIN_SPAN = (DIN_X[0] - 10.5 - THROUGH_M, DIN_X[1] + 10.5 + THROUGH_M)
THROUGH += [(DIN_SPAN[0], DIN_SPAN[1], Y0 - W_T - 1.0, 18.9 + THROUGH_M)]
# and the keyboard's OTG adapter stands up into the top too: a slot over it
THROUGH += [(PICO_X - 6.2, PICO_X + 6.2, BH - 1.0, Y1 + 1.0)]
OPEN_R = 3.0
# vents: slots across the Tang Nano in the top, and under it in the floor
VENT_W = 1.8
# Over the rest of the Nano, between the HDMI socket's opening and the SD
# card's, the top comes back, thinned from below to GRILLE_T so the Nano's
# low parts clear it, with slots across it over the FPGA.
GRILLE_T = 1.0
GRILLE = (NANO_BOX[0] - THROUGH_M, NANO_BOX[1] + THROUGH_M, HDMI_DEPTH + 1.0, BH - 14.0)
TOP_VENTS = [(NANO_X - 8.0, NANO_X + 8.0, y) for y in np.arange(16.5, BH - 16.0, 3.5)]
FLOOR_VENTS = [(NANO_X - 5.0, NANO_X + 5.0, y) for y in np.arange(9.0, BH - 6.0, 4.0)]
# the USB-C plug's window: the moulding round a USB-C plug is 12.4 x 6.8
USB_C_WIN = (12.4 + 2 * WIN_M, 6.8 + 2 * WIN_M)

def cutters():
    zm = Z_BT + ZM
    out = []
    for x in DIN_X:            # round, through the bottom half's north wall
        out.append(cyl_y(x, Z_BT + DIN_Z, DIN_D / 2, Y0 - W_T - 2, Y0 + 1))
    out.append(box(DIN_SPAN[0], DIN_SPAN[1], Y0 - W_T - 2, Y0 + 1, Z_SPLIT, Z_TOP + 5))
    # HDMI: the 21 x 11 plug moulding stands 0.2 mm above the case's top, so
    # its window is a notch open at the top
    out.append(window_n(NANO_X, 21.0 + 2 * WIN_M, zm - 0.6 - WIN_M, Z_TOP + 5, 1.0))
    # south: micro-USB with an OTG adapter on it, 12 x 8, and the USB-C plug
    # (both reach above the top, so both are notches open at the top)
    out.append(window_s(PICO_X, 12.0 + 2 * WIN_M, zm - 1.6 - WIN_M, Z_TOP + 5, 1.0))
    zc = zm + 1.6 + 1.65
    w, h = USB_C_WIN
    out.append(window_s(NANO_X, w, zc - h / 2, Z_TOP + 5, h / 2))
    # the SD card's and the reset button's openings, on down the south wall
    # into the bottom half
    for (ox0, ox1, _, _), zb in zip(OPENS, (SD_NOTCH_Z, RESET_NOTCH_Z)):
        out.append(window_s((ox0 + ox1) / 2, ox1 - ox0, zb, Z_TOP + 5, OPEN_R))
    # the headphone jack: its barrel's end is in the east wall's hole
    out.append(cyl_x(JACK_Y, Z_BT + JACK_Z, 3.3, X1 - 1, X1 + W_T + 2))
    return union(out)

# --- the bottom half --------------------------------------------------------------
def supports_solid():
    parts = [bar_solid(p0, p1, w, FLOOR - 0.01, Z_PCB_BOT) for p0, p1, w in BARS]
    parts += [cyl_z(x, y, POST_SR, FLOOR - 0.01, Z_PCB_BOT) for x, y in SUPPORTS]
    return union(parts)

def floor_vents():
    """The slots under the Nano that miss every support (one that met a post
    would cut the post's foot away)."""
    sup = supports_solid()
    keep = []
    for x0, x1, y in FLOOR_VENTS:
        s = rbox(x0, x1, y - VENT_W / 2, y + VENT_W / 2, -1, FLOOR + 1, VENT_W / 2)
        if (s ^ sup).volume() < 1e-6:
            keep.append(s)
    return keep

def make_base():
    b = shell(0, Z_SPLIT) - inside(FLOOR, Z_SPLIT + 1)
    b += ring(W_T / 2, TONGUE_W, Z_SPLIT - 0.01, Z_SPLIT + TONGUE_H)
    b += supports_solid()
    hx, hy = H1_AT
    b += cyl_z(hx, hy, BOSS_R, FLOOR - 0.01, Z_PCB_BOT)
    b += cyl_z(hx, hy, FOOT_R, FLOOR - 0.01, FOOT_Z)
    b -= cyl_z(hx, hy, SCREW_CLR, -1, Z_PCB_BOT + 1)
    b -= cyl_z(hx, hy, HEAD_R, -1, HEAD_DEPTH)
    b -= cutters()
    for v in floor_vents():
        b -= v
    return b

# --- the top half ------------------------------------------------------------------
def make_lid():
    l = shell(Z_SPLIT, Z_TOP) - inside(Z_SPLIT - 1, Z_CEIL)
    l -= ring(W_T / 2, GROOVE_W, Z_SPLIT - 1, Z_SPLIT + GROOVE_H)
    # the standoff onto the board at H1, flared where it meets the top
    hx, hy = H1_AT
    l += cyl_z(hx, hy, STAND_R, Z_BT, Z_CEIL + 0.01)
    l += cone_z(hx, hy, STAND_R, STAND_FLARE[0], Z_CEIL - STAND_FLARE[1], Z_CEIL + 0.01)
    l -= cyl_z(hx, hy, PILOT_R, Z_BT - 1, Z_BT + H1_PILOT)
    l -= cutters()
    for x0, x1, y0, y1 in OPENS:
        l -= rbox(x0, x1, y0, y1, Z_CEIL - 1, Z_TOP + 1, OPEN_R)
    for x0, x1, y0, y1 in THROUGH:
        l -= rbox(x0, x1, y0, y1, Z_CEIL - 1, Z_TOP + 1, 1.0)
    gx0, gx1, gy0, gy1 = GRILLE
    l -= box(gx0, gx1, gy0, gy1, Z_CEIL - 1, Z_TOP - GRILLE_T)
    for vx0, vx1, y in TOP_VENTS:
        l -= rbox(vx0, vx1, y - VENT_W / 2, y + VENT_W / 2, Z_CEIL - 1, Z_TOP + 1, VENT_W / 2)
    return l

# --- a rough model of the board, for the clash check -------------------------
# Heights are generous estimates of each part.  The point is not a pretty
# render: it is that none of these may touch the case.
# J4 is its 8.5 mm header plus a Dupont housing on it, if one is fitted
HEIGHT = {"C": 9.0, "R": 11.0, "J1": DIN_TOP, "J2": DIN_TOP, "J3": 6.2, "SW1": 4.2,
          "U3": 5.5, "J4": 15.0}
NANO_TOP = 1.6 + 6.5      # the Nano's board and its tallest part, the HDMI socket

def board_model():
    parts = [box(0, BW, 0, BH, Z_PCB_BOT, Z_BT)]
    for f in GEO["footprints"]:
        ref = f["ref"]
        if ref in ("U1", "U2", "H1"):       # H1 is a hole, not a part
            continue
        h = HEIGHT.get(ref, HEIGHT.get(ref[0], 8))
        x, y, w, hh = f["bbox"]
        if ref == "J3":                          # body on the board, barrel out east
            parts.append(box(BW - 11, BW - 0.2, y + 0.3, y + hh - 0.3, Z_BT, Z_BT + h))
            parts.append(cyl_x(JACK_Y, Z_BT + JACK_Z, 3.0, BW - 1, BW + 3.3))
            continue
        if ref in ("J1", "J2"):                  # the Lumberg's own outline
            cx = f["at"][0]
            parts.append(box(cx - 10.5, cx + 10.5, -0.49, 18.9, Z_BT, Z_BT + DIN_TOP))
            continue
        # a footprint's box includes its courtyard margin; shrink it a little
        parts.append(box(x + 0.3, x + w - 0.3, y + 0.3, y + hh - 0.3, Z_BT, Z_BT + h))
    for ref in ("U1", "U2"):                     # the four female headers
        pads = FP[ref]["pads"]
        for col in set(round(p["at"][0], 3) for p in pads):
            ys = [p["at"][1] for p in pads if abs(p["at"][0] - col) < 0.01]
            parts.append(box(col - 1.27, col + 1.27, min(ys) - 1.27, max(ys) + 1.27,
                             Z_BT, Z_BT + FEMALE_H))
    zm = Z_BT + MODULE_Z
    for (bx0, bx1, by0, by1), top in ((NANO_BOX, 1.6 + NANO_PARTS), (PICO_BOX, 1.0 + 3.0)):
        parts.append(box(bx0, bx1, by0, by1, zm, zm + top))
    parts.append(box(NANO_X - 7.5, NANO_X + 7.5, -0.9, HDMI_DEPTH, zm + 1.6, zm + NANO_TOP))  # HDMI
    parts.append(box(NANO_X - 4.5, NANO_X + 4.5, 50, BH + 0.9, zm + 1.6, zm + 1.6 + 3.3))  # USB-C
    parts.append(box(PICO_X - 4.0, PICO_X + 4.0, BH - 5, BH + 0.2, zm + 1.0, zm + 1.0 + 2.8))  # micro-USB
    # leads under the board -- except at the mounting hole, where the boss meets it
    for px, py, pr in PADS:
        if math.hypot(px - H1_AT[0], py - H1_AT[1]) < 0.1:
            continue
        parts.append(cyl_z(px, py, pr + 0.2, Z_PCB_BOT - 2.5, Z_PCB_BOT, 16))
    return union(parts)

def plug_paths():
    """What each cable's plug, a finger and the microSD card need, from each
    connector out through its opening."""
    far = 25
    zm = Z_BT + MODULE_Z
    out = []
    for x in DIN_X:
        out.append(("DIN plug at x=%.0f" % x, cyl_y(x, Z_BT + DIN_Z, 7.0, -0.6, -far)))
    out.append(("HDMI plug", box(NANO_X - 10.5, NANO_X + 10.5, -1.0, -far, zm + 4.9 - 5.5, zm + 4.9 + 5.5)))
    out.append(("OTG adapter", box(PICO_X - 6.0, PICO_X + 6.0, BH + 0.3, BH + far, zm + 2.4 - 4.0, zm + 2.4 + 4.0)))
    out.append(("headphone plug", cyl_x(JACK_Y, Z_BT + JACK_Z, 2.9, BW + 3.4, BW + far)))
    # the USB-C plug, 12.4 x 6.8, and its lead, straight in through the south side
    zc = zm + 1.6 + 1.65
    plug = (box(NANO_X - 2.8, NANO_X + 2.8, BH + 1.0, BH + far, zc - 3.4, zc + 3.4)
            + cyl_y(NANO_X - 2.8, zc, 3.4, BH + 1.0, BH + far)
            + cyl_y(NANO_X + 2.8, zc, 3.4, BH + 1.0, BH + far))
    out.append(("USB-C plug", plug))
    # a fingertip pushing the microSD card in under the Nano, from above
    out.append(("finger at the SD card", cyl_z(NANO_X, BH + 3.0, 7.5, zm - 4.0, Z_TOP + 10)))
    # and one pressing the reset plunger, straight in from the south
    out.append(("finger at reset", cyl_y(SW_X, Z_BT + SW_Z, 3.0, Y1 - 1.0, BH + far)))
    return out

# --- output -------------------------------------------------------------------
def write_stl(m, path, header="CoCo2 Nano thin case -- hardware/case/gen_case.py"):
    mesh = m.to_mesh()
    v = np.asarray(mesh.vert_properties)[:, :3]
    t = np.asarray(mesh.tri_verts)
    a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
    n = np.cross(b - a, c - a)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    rec = np.zeros(len(t), dtype=[("n", "<f4", 3), ("v", "<f4", (3, 3)), ("a", "<u2")])
    rec["n"] = n
    rec["v"] = np.stack([a, b, c], axis=1)
    with open(path, "wb") as fh:
        fh.write(header.encode().ljust(80, b" "))
        fh.write(np.uint32(len(t)).tobytes())
        fh.write(rec.tobytes())
    return len(t)

def svg_view(parts, path, az=-35.0, el=28.0, w=1100, h=760, title=""):
    """Flat-shaded painter's-algorithm render: no slicer needed to look."""
    A, E = math.radians(az), math.radians(el)
    R = np.array([[math.cos(A), -math.sin(A), 0],
                  [math.sin(A) * math.sin(E), math.cos(A) * math.sin(E), math.cos(E)],
                  [-math.sin(A) * math.cos(E), -math.cos(A) * math.cos(E), math.sin(E)]])
    polys = []
    light = np.array([-0.35, 0.45, 0.82]); light /= np.linalg.norm(light)
    allp = []
    for m, colour, dx in parts:
        mesh = m.to_mesh()
        v = np.asarray(mesh.vert_properties)[:, :3] + np.array(dx)
        t = np.asarray(mesh.tri_verts)
        allp.append((v, t, colour))
    pts = np.vstack([v for v, _, _ in allp]) @ R.T
    xmin, xmax, ymin, ymax = pts[:, 0].min(), pts[:, 0].max(), pts[:, 1].min(), pts[:, 1].max()
    sc = min((w - 60) / (xmax - xmin), (h - 90) / (ymax - ymin))
    for v, t, colour in allp:
        p = v @ R.T
        a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
        n = np.cross(b - a, c - a)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
        view = n @ R[2]
        shade = np.clip(0.35 + 0.65 * np.abs(n @ light), 0, 1)
        depth = p[t].mean(axis=1)[:, 2]
        for k in np.nonzero(view > 0)[0]:     # only faces turned to the camera
            q = p[t[k]]
            xs = 30 + (q[:, 0] - xmin) * sc
            ys = h - 30 - (q[:, 1] - ymin) * sc
            r, g, bl = (int(ch * shade[k]) for ch in colour)
            polys.append((depth[k], "M%.1f %.1fL%.1f %.1fL%.1f %.1fZ" % (xs[0], ys[0], xs[1], ys[1], xs[2], ys[2]),
                          "#%02x%02x%02x" % (r, g, bl)))
    polys.sort(key=lambda z: z[0])       # far first; depth grows toward the camera
    with open(path, "w") as fh:
        fh.write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">'
                 '<rect width="100%%" height="100%%" fill="#fffaf0"/>' % (w, h, w, h))
        fh.write('<text x="24" y="36" font-family="Fira Sans, sans-serif" font-weight="900" '
                 'font-size="22" fill="#1c1a17">%s</text>' % title)
        for _, d, col in polys:
            fh.write('<path d="%s" fill="%s" stroke="%s" stroke-width="0.4"/>' % (d, col, col))
        fh.write("</svg>")

def section_view(base, lid, board, path):
    """The case cut east-west through the board's screw, as a flat drawing."""
    hx, hy = H1_AT
    def polys(m):
        # +90 about x takes the stored y (= -PCB y) to z, so the cut at the
        # hole is a z-slice at -hy
        return m.rotate([90, 0, 0]).slice(-hy).to_polygons()
    layers = [(polys(base), "#4a4a4e"), (polys(lid), "#cecbc4"), (polys(board), "#2f6b45")]
    x0, x1 = X0 - W_T - 3, X1 + W_T + 3
    K = 9.0
    W, H = int((x1 - x0) * K), int((Z_TOP + 4) * K) + 150
    X = lambda x: (x - x0) * K
    Zp = lambda z: 70 + (Z_TOP + 2 - z) * K
    out = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" '
           'font-family="Fira Sans, sans-serif">' % (W, H, W, H),
           '<rect width="100%%" height="100%%" fill="#fffaf0"/>',
           '<text x="20" y="38" font-size="24" font-weight="900" fill="#1c1a17">'
           'Section through the board\'s screw: west on the left, cut east-west through H1</text>']
    for P, col in layers:
        d = " ".join("M" + " L".join("%.1f,%.1f" % (X(p[0]), Zp(-p[1])) for p in poly) + " Z" for poly in P)
        out.append('<path d="%s" fill="%s" fill-rule="evenodd" stroke="#1c1a17" stroke-width="0.8"/>' % (d, col))
    for a, b, c, e in ((hx - 2.8, SHANK_Z0 - 2.4, hx + 2.8, SHANK_Z0),
                       (hx - 1.5, SHANK_Z0, hx + 1.5, SHANK_Z0 + H1_SCREW)):
        out.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#c9a227" stroke="#1c1a17" '
                   'stroke-width="1"/>' % (X(a), Zp(e), (c - a) * K, (e - b) * K))
    bite = SHANK_Z0 + H1_SCREW - Z_BT
    for z, t in ((SHANK_Z0 - 1.2, "M3 x %.0f pan head, from underneath" % H1_SCREW),
                 (Z_PCB_BOT + PCB_T / 2, "through the board's hole (H1)"),
                 (Z_BT + 5.0, "into the top's standoff, %.1f mm of thread" % bite)):
        out.append('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#1c1a17" stroke-width="1.2"/>'
                   % (X(hx + 2.0), Zp(z), X(hx + 7.0) - 4, Zp(z)))
        out.append('<rect x="%.1f" y="%.1f" width="%.1f" height="28" fill="#fffaf0" opacity="0.88"/>'
                   % (X(hx + 7.0) - 2, Zp(z) - 15, 10.6 * len(t)))
        out.append('<text x="%.1f" y="%.1f" font-size="21" font-weight="800" fill="#1c1a17">%s</text>'
                   % (X(hx + 7.0), Zp(z) + 7, t))
    out.append('<text x="20" y="%d" font-size="19" fill="#5b554a">dark = bottom half, light = top half, '
               'green = the board and its parts (simplified blocks), gold = the screw.</text>' % (H - 30))
    out.append("</svg>")
    with open(path, "w") as fh:
        fh.write("\n".join(out))

def top_map(path):
    """The whole case from above, to scale: where the board lies, the wide
    opening, the vents and the screws."""
    S, M = 5.0, 40
    ox0, ox1, oy0, oy1 = X0 - W_T, X1 + W_T, Y0 - W_T, Y1 + W_T
    W, H = int((ox1 - ox0) * S + 2 * M + 330), int((oy1 - oy0) * S + 2 * M + 40)
    X = lambda x: M + (x - ox0) * S
    Y = lambda y: M + 30 + (y - oy0) * S
    o = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" '
         'font-family="Fira Sans, sans-serif">' % (W, H, W, H),
         '<rect width="100%%" height="100%%" fill="#fffaf0"/>',
         '<text x="%d" y="34" font-weight="900" font-size="20" fill="#1c1a17">From above, to scale '
         '(%.1f x %.1f mm)</text>' % (M, ox1 - ox0, oy1 - oy0)]
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#cecbc4" stroke="#1c1a17" '
             'stroke-width="1.5"/>' % (X(ox0), Y(oy0), (ox1 - ox0) * S, (oy1 - oy0) * S, (R_IN + W_T) * S))
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="none" stroke="#2f8a4a" '
             'stroke-width="2" stroke-dasharray="7 4"/>' % (X(0), Y(0), BW * S, BH * S))
    for x0, x1, y0, y1 in OPENS + THROUGH:
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#2b2b2e"/>'
                 % (X(x0), Y(y0), (x1 - x0) * S, (y1 - y0) * S, OPEN_R * S))
    for vx0, vx1, y in TOP_VENTS:
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#2b2b2e"/>'
                 % (X(vx0), Y(y - VENT_W / 2), (vx1 - vx0) * S, VENT_W * S, VENT_W / 2 * S))
    for x, y in [H1_AT]:
        o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="none" stroke="#c9a227" stroke-width="2.5"/>'
                 % (X(x), Y(y), 2.8 * S))
    lab = [(X(ox1) + 14, Y(-2), "north side: joysticks J1 J2"),
           (X(ox1) + 14, Y(-2) + 20, "(by the label end), HDMI"),
           (X(ox1) + 14, Y(JACK_Y), "east, the label end: headphones"),
           (X(ox1) + 14, Y(NANO_Y) + 20, "gold: the one screw, from below"),
           (X(ox1) + 14, Y(BH) - 22, "the openings: microSD card, reset"),
           (X(ox1) + 14, Y(Y1) + 10, "south side: keyboard (OTG), USB-C power")]
    for x, y, t in lab:
        o.append('<text x="%.1f" y="%.1f" font-size="15" fill="#1c1a17">%s</text>' % (x, y, t))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))

fails = 0
def check(ok, what):
    global fails
    print(("  ok   " if ok else "  FAIL ") + what)
    if not ok:
        fails += 1

def main():
    base, lid, board = make_base(), make_lid(), board_model()

    print("checks")
    check(base.status() == mf.Error.NoError and lid.status() == mf.Error.NoError,
          "both halves are closed, manifold solids")
    bb, lb = base.bounding_box(), lid.bounding_box()
    size = (max(bb[3], lb[3]) - min(bb[0], lb[0]), max(bb[4], lb[4]) - min(bb[1], lb[1]), Z_TOP)
    check(abs(size[0] - CART_L) < 0.01 and abs(size[1] - CASE_W) < 0.01,
          "outside %.2f x %.2f mm: 1 mm short of a Program Pak's length, the board's width" % size[:2])
    check(abs(bb[5] - (Z_SPLIT + TONGUE_H)) < 0.01 and abs(lb[5] - Z_TOP) < 0.01 and abs(lb[2] - Z_BT) < 0.01,
          "%.2f mm thick: a %.2f mm bottom half (and its tongue) and a %.2f mm top" % (Z_TOP, H_BASE, H_LID))
    check((base ^ lid).volume() < 1e-3, "the halves do not overlap")
    nb_, nl_ = len(base.decompose()), len(lid.decompose())
    check(nb_ == 1 and nl_ == 1, "each half is one piece, nothing left loose by the openings "
          "(%d and %d)" % (nb_, nl_))
    groove_free = (ring(W_T / 2, GROOVE_W, Z_SPLIT, Z_SPLIT + GROOVE_H)
                   - ring(W_T / 2, TONGUE_W, Z_SPLIT - 1, Z_SPLIT + TONGUE_H)) - cutters()
    check((groove_free ^ lid).volume() < 1e-3 and (groove_free ^ base).volume() < 1e-3,
          "the tongue sits in the groove with %.2f mm a side and %.1f mm over it"
          % ((GROOVE_W - TONGUE_W) / 2, GROOVE_H - TONGUE_H))
    check((base ^ board).volume() < 1e-3, "nothing on the board touches the bottom half")
    check((lid ^ board).volume() < 1e-3, "nothing on the board touches the top half")
    pico = Z_BT + MODULE_Z + 1.0 + 3.0
    nano = Z_BT + MODULE_Z + 1.6 + NANO_PARTS
    check(Z_CEIL - pico >= 0.3 and Z_TOP - GRILLE_T - nano >= 0.5,
          "inside the top: %.2f mm over the Pico, %.2f over the Tang Nano's parts under its "
          "vents; its HDMI socket stands %.2f mm and the DIN sockets %.2f mm above the top, "
          "up through their openings"
          % (Z_CEIL - pico, Z_TOP - GRILLE_T - nano, Z_BT + MODULE_Z + NANO_TOP - Z_TOP,
             Z_BT + DIN_TOP - Z_TOP))
    whole = base + lid
    for name, path in plug_paths():
        v = (whole ^ path).volume()
        check(v < 1e-3, "the %s has a clear way in" % name)
    d, where = worst_gap(support_points(BARS, SUPPORTS))
    check(d <= GAP_MAX, "under the board: %d ledge and rib segments and %d posts, no solder "
          "joint touched, no patch more than %.1f mm from a support" % (len(BARS), len(SUPPORTS), d))
    for ref, name in (("U1", "Tang Nano"), ("U2", "Pico")):
        cols = sorted(set(round(p["at"][0], 3) for p in FP[ref]["pads"]))
        near = [sum(1 for (x0, y0), (x1, y1), w in BARS
                    if abs(x0 - x1) < 1e-9 and 1.5 < abs(x0 - c) < 3.5
                    and abs(y1 - y0) > 20) for c in cols]
        check(all(k >= 1 for k in near), "the %s's header rows have ribs beside them" % name)
    touch = lambda m: (m ^ box(-5, BW + 5, -5, BH + 5, Z_PCB_BOT - 0.05, Z_BT + 0.05)).volume()
    check(touch(base) > 5 and touch(lid) > 0.5, "the bottom half carries the board and the top's standoff meets it")
    # the screws: each head in its counterbore, each shank clear through the
    # bottom half and ending in its pilot with enough thread
    for (x, y), length, z_in, pilot, name in [(H1_AT, H1_SCREW, Z_BT, H1_PILOT, "the board's")]:
        head = cyl_z(x, y, 2.8, 0.0, SHANK_Z0)
        shank = cyl_z(x, y, 1.2, SHANK_Z0, SHANK_Z0 + length)
        bite = SHANK_Z0 + length - z_in
        check((head ^ whole).volume() < 1e-3 and (shank ^ whole).volume() < 1e-3
              and 5.0 <= bite <= pilot - 0.5,
              "%s M3 x %.0f: head under the bottom, %.1f mm into the top's pilot (%.0f deep)"
              % (name, length, bite, pilot))
    hx, hy = H1_AT
    ring_ = cyl_z(hx, hy, STAND_R + 0.01, Z_BT - 0.01, Z_BT + 0.05) - cyl_z(hx, hy, PILOT_R + 0.3, Z_BT - 1, Z_BT + 1)
    check((ring_ ^ lid).volume() > 0.1, "the standoff lands on the board's pad round H1")
    nv = len(floor_vents())
    check(nv >= 4 and len(TOP_VENTS) >= 4,
          "%d vent slots in the top over the Tang Nano's FPGA, %d in the floor under it"
          % (len(TOP_VENTS), nv))

    if fails:
        print("FAILS %d -- nothing written" % fails)
        return fails
    nb = write_stl(base, os.path.join(HERE, "thin_case_base.stl"))
    lid_print = lid.rotate([180, 0, 0])            # printed top down
    lid_print = lid_print.translate([0, 0, -lid_print.bounding_box()[2]])
    nl = write_stl(lid_print, os.path.join(HERE, "thin_case_lid.stl"))
    print("thin_case_base.stl  %6d triangles  %.1f x %.1f x %.1f mm" % (nb, bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2]))
    print("thin_case_lid.stl   %6d triangles  %.1f x %.1f x %.1f mm" % (nl, lb[3] - lb[0], lb[4] - lb[1], lb[5] - lb[2]))
    print("closed: %.2f x %.2f x %.2f mm; one M3 x %.0f from underneath" % (size + (H1_SCREW,)))

    base_c, top_c, green = (84, 84, 88), (200, 200, 202), (40, 150, 70)
    top_map(os.path.join(HERE, "thin_preview_top.svg"))
    section_view(base, lid, board, os.path.join(HERE, "thin_preview_section.svg"))
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0))],
             os.path.join(HERE, "thin_preview_closed.svg"), az=-150, el=35,
             title="Closed, from the label end: the joystick side, the wide opening beyond")
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 30))],
             os.path.join(HERE, "thin_preview_exploded.svg"), az=-150, el=30,
             title="The top half lifted 30 mm")
    svg_view([(base, (232, 222, 196), (0, 0, 0)), (board, green, (0, 0, 0))],
             os.path.join(HERE, "thin_preview_base.svg"), az=-150, el=40,
             title="The bottom half with the board in it")
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0)), (board, green, (0, 0, 0))],
             os.path.join(HERE, "thin_preview_north.svg"), az=-180, el=12,
             title="The north side: keyboard, HDMI, joysticks J1 and J2 by the label end")
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0)), (board, green, (0, 0, 0))],
             os.path.join(HERE, "thin_preview_opening.svg"), az=-20, el=50,
             title="From the south: keyboard, USB-C power, the openings over the SD card and reset")
    print("FAILS", fails)
    return fails

if __name__ == "__main__":
    sys.exit(1 if main() else 0)
