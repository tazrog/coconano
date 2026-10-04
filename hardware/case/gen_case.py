#!/usr/bin/env python3
"""A two-part printed case for the CoCo2 Nano joystick board.

    python3 hardware/case/gen_case.py            # writes the STLs and previews

Writes, next to this file:

    case_base.stl    the tray the board drops into, printed floor down
    case_lid.stl     the cover, printed UPSIDE DOWN (its top on the bed)
    preview_*.svg    shaded views for checking without a slicer
    (the clash check runs every time: see main())

Everything is placed from ../joystick_board/board_geometry.json -- the same
footprint positions the PCB is built from -- so if the board moves, re-export
the geometry (see make_manual.sh) and run this again.

How it goes together.  The case splits at the board's top surface.  The board
sits in the base on posts placed where nothing is soldered underneath.  The
lid's skirt slides down over a band round the top of the base, which lines
the two halves up, and ONE M3 screw holds the lot: it goes in from underneath,
through a counterbored hole in the base's boss, through the board's centre
hole (H1), and into a standoff that comes down from the lid's ceiling.  The
board is clamped between the boss and the standoff, and the lid is held down
by the same screw.  (There were six snap tabs until 2026-09-28; taken out at
the owner's request in favour of the screw.)

The look is plain (2026-09-29, at the owner's request; it was a little CoCo 2
with a keyboard, a bevel and a ROM Pak slot before): a box with its four
vertical corners rounded and its top and bottom edges sharp, nothing on it but
the vents over the Tang Nano's FPGA and, since 2026-10-02, an icon sunk into
the top over each connection (see ICONS).  Each opening is cut close round what
passes through it -- a plug's own outline plus a little -- rather than as a
slot up from the lid's edge.  The lid still drops straight on: the two
openings with something at the board edge behind them -- the headphone jack's
barrel and the reset button -- are slots up from the lid's bottom edge, so the
lid slides down past them.  The reset button is pressed through its 5 mm slot
in the south wall, with a pen tip or an opened paper clip: its plunger stops at
the board's edge, 4.7 mm inside the wall's outer face.

The one number worth measuring before printing is MODULE_Z: how far the
underside of the Tang Nano and the Pico sit above the board.  It sets the
height of the HDMI, USB-C and micro-USB openings.  The default assumes 8.5 mm
female headers with the modules' male headers' 2.5 mm plastic on top.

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
# the DIN / HDMI edge, south the USB edge and the reset button, east the
# headphone jack.  (The modules were turned round for a few hours on
# 2026-09-28 and turned back; the case follows the board either way, via
# USB_SOUTH below.)
FLOOR   = 2.0         # base floor
STANDOFF = 4.0        # floor to board underside: room for trimmed leads
PCB_T   = 1.6
# The wall is two skins where the halves meet: the base's BAND (inside) and
# the lid's SKIRT (outside), CLR apart.  Everywhere else a wall is W_T solid.
W_T     = 3.4         # wall thickness
BAND    = 1.6         # the base's band, standing up inside the skirt
CLR     = 0.2
SK      = W_T - BAND - CLR    # the lid's skirt: 1.6
SKIRT   = 5.0         # how far the skirt comes down over the band
# Outside corner radius, and the same corners concentric all the way in so the
# band and the skirt keep their thickness round the bends.  The limit is the
# board's square corners: with the inside of the wall rounded to R_OUT - W_T,
# the tightest one (north-east: 0.6 and 1.0 mm clear) keeps 0.2 mm at 2.2.
R_OUT   = 5.6
WALL    = W_T
CEIL    = 2.0         # lid top
HEADROOM = 24.0       # board top to the inside of the lid
# The Tang Nano and the Pico plug into 2.54 mm FEMALE headers on the board, and
# sit on their own male headers' plastic: board top to module underside is the
# socket's height plus that spacer.
FEMALE_H    = 8.5     # a standard 2.54 mm female header
MALE_SPACER = 2.5     # the plastic strip of the module's male header
MODULE_Z = FEMALE_H + MALE_SPACER
SEG     = 64          # facets on a circle

# clearance between the board edge and the inside of each wall; the north and
# south ones also swallow what overhangs the edge (DIN faces 0.5 mm, the
# modules' USB and HDMI up to about 1 mm)
GAP_W, GAP_E, GAP_N, GAP_S = 1.0, 0.6, 1.0, 1.3

Z_PCB_BOT = FLOOR + STANDOFF
Z_SPLIT   = Z_PCB_BOT + PCB_T          # board top = where base meets lid
Z_TOP     = Z_SPLIT + HEADROOM + CEIL
Z_SHOULDER = Z_SPLIT - SKIRT           # where the lid's skirt stops on the base

X0, X1 = -GAP_W, BW + GAP_E            # inside of the walls
Y0, Y1 = -GAP_N, BH + GAP_S

# --- the parts' own positions, from the footprints ---------------------------
NANO_X = FP["U1"]["at"][0]                               # module centre line
PICO_X = (FP["U2"]["pads"][0]["at"][0] + FP["U2"]["pads"][20]["at"][0]) / 2
DIN_X  = [FP["J1"]["at"][0], FP["J2"]["at"][0]]          # bore centres
DIN_Z  = 10.0         # Lumberg 0105: bore centre above the board
DIN_D  = 15.5         # bore is 14.0; the plug's shell passes this
JACK_Y = FP["J3"]["at"][1]
JACK_Z = 3.0          # PJ-307 barrel centre above the board, 6 mm barrel
# The modules' ends, read off the footprints' rotation so the case cannot
# quietly disagree with the board: the Nano's footprint is drawn USB-C south
# and the Pico's USB north, so 0 and 180 degrees put both USB sockets south.
USB_SOUTH = FP["U1"]["rot"] % 360 == 0 and abs(FP["U2"]["rot"]) % 360 == 180
assert USB_SOUTH, "gen_case.py expects both USB sockets on the south edge"
SW_X   = sum(p["at"][0] for p in FP["SW1"]["pads"] if p["num"]) / 2
SW_Z   = 3.5          # right-angle tactile: plunger centre above the board
SW_TIP = BH - 0.05    # the plunger reaches the south edge

# Openings through the north and south walls, each a rounded window cut round
# what passes through it: (name, wall, centre, width, bottom, top, corner
# radius), heights above the board.  Every one is the matching plug_paths()
# outline plus WIN_M a side, so the clash check proves the plug goes in and
# nothing more than that is open.  A 1 mm corner still clears a square-cornered
# plug at that margin (it needs r(1 - 1/sqrt 2) = 0.29); the USB-C plug is
# itself a stadium, and its window follows it.
WIN_M = 0.35
ZM = MODULE_Z
WINDOWS = [
    # HDMI: a 21 x 11 plug moulding centred on the socket
    ("HDMI",       "N", NANO_X, 21.0 + 2 * WIN_M, ZM - 0.6 - WIN_M, ZM + 10.4 + WIN_M, 1.0),
    # micro-USB with an OTG adapter on it, 12 x 8
    ("Pico USB",   "S", PICO_X, 12.0 + 2 * WIN_M, ZM - 1.6 - WIN_M, ZM + 6.4 + WIN_M, 1.0),
]
# The Tang Nano's USB-C end is the one exception, at the owner's request
# (2026-09-29): the slot it always had, 14 mm wide and open up from the lid's
# bottom edge to above the socket, because the Nano's microSD card goes in at
# that end, underneath the module, and needs room for fingers as well as for
# the USB-C plug.
NANO_USB_SLOT = (14.0, ZM + 7.5)     # width, top above the board
# (A 13 mm card notch under the HDMI window was cut too while it was not known
# which end the card goes in; the owner's request says the USB-C end, so it
# is gone.  SD_ENDS lists any other end that should get one.)
SD_ENDS = ()
SD_NOTCH = (13.0, ZM - 3.5)          # width, bottom above the board

# --- helpers: build in PCB coordinates, emit with y pointing NORTH -----------
def box(x0, x1, y0, y1, z0, z1):
    x0, x1 = min(x0, x1), max(x0, x1)
    y0, y1 = min(y0, y1), max(y0, y1)
    return mf.Manifold.cube([x1 - x0, y1 - y0, z1 - z0]).translate([x0, -y1, z0])

def cyl_z(x, y, r, z0, z1, seg=SEG):
    return mf.Manifold.cylinder(z1 - z0, r, r, seg).translate([x, -y, z0])

def cyl_y(x, z, r, y0, y1, seg=SEG):
    """A cylinder along the PCB's y axis (a hole through a north/south wall)."""
    y0, y1 = min(y0, y1), max(y0, y1)
    c = mf.Manifold.cylinder(y1 - y0, r, r, seg).rotate([90, 0, 0])   # now along -Y
    return c.translate([x, -y0, z])

def cyl_x(y, z, r, x0, x1, seg=SEG):
    c = mf.Manifold.cylinder(x1 - x0, r, r, seg).rotate([0, 90, 0])   # along +X
    return c.translate([x0, -y, z])

def union(parts):
    out = None
    for p in parts:
        out = p if out is None else out + p
    return out

def rbox(x0, x1, y0, y1, z0, z1, r):
    """A box with its four vertical edges rounded."""
    parts = [box(x0 + r, x1 - r, y0, y1, z0, z1), box(x0, x1, y0 + r, y1 - r, z0, z1)]
    for x in (x0 + r, x1 - r):
        for y in (y0 + r, y1 - r):
            parts.append(cyl_z(x, y, r, z0, z1))
    return union(parts)

# --- the outline, at any distance d outside the inner wall line -------------
def outline(d, z0, z1):
    """The case outline pushed d mm out from the inside of the walls, with the
    corners rounded concentrically -- so the band, the skirt and the outside
    stay parallel all the way round."""
    r = R_OUT - (W_T - d)
    if r <= 0.05:
        return box(X0 - d, X1 + d, Y0 - d, Y1 + d, z0, z1)
    return rbox(X0 - d, X1 + d, Y0 - d, Y1 + d, z0, z1, r)

def shell(z0, z1):
    return outline(W_T, z0, z1)

def inside(z0, z1):
    return outline(0.0, z0, z1)

# --- where the board may be touched -----------------------------------------
PADS = [(p["at"][0], p["at"][1], max(p["w"], p["h"]) / 2)
        for f in GEO["footprints"] for p in f["pads"] if p.get("drill")]

def clear_of_pads(x, y, r, margin=1.0):
    return all(math.hypot(x - px, y - py) >= r + pr + margin for px, py, pr in PADS)

# Top-side envelopes: every footprint's box, plus the two modules' full
# outlines, which are over the board even where they have no pads.
NANO_BOX = (NANO_X - 11.3, NANO_X + 11.3, FP["U1"]["at"][1] - 27.1, FP["U1"]["at"][1] + 27.1)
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
#           it wants the board held right beside the pins, not 8 mm away;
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
    """Round posts: first at the spots picked as clear on top (a clear patch
    on top is a clear patch underneath), then wherever a patch of
    board is still GAP_MAX from anything -- never crowding another post."""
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

# The lid used to reach the board three ways: tapered pillars on the clear
# patches, pads on the tops of the two DIN sockets (19.5 mm tall by the data
# sheet), and a rail along the 1 mm of bare board west of the Pico.  The
# pillars were removed at the owner's request (2026-09-27): nothing loads the
# board once the case is shut.  The spots below are still picked, because the
# base's posts start from them -- a clear patch on top is a clear patch under.
POST_R = 1.6          # the clearance a spot needs around it
POST_RTOP = 3.2
# (54.2, 23.5) is kept for history but now loses to the board's centre
# mounting hole (H1, at 52.9, 27.5: a screw head sits there), so (53.0, 21.8),
# just north of it and clear of the Nano and J1, takes its place.
POSTS = pick([(54.2, 23.5), (53.0, 21.8), (54.2, 40.0), (82.5, 23.5), (82.5, 33.0), (60.0, 52.5),
              (70.0, 45.0), (84.0, 52.5), (99.1, 37.8)],
             lambda x, y, r: clear_of_top(x, y, r, 0.5), POST_R, 6.0)
DIN_TOP = 19.5
RAIL_X = 0.7          # the west rails reach this far onto the board
RAIL_Y = (4.0, 51.0)

BARS = bars()
# under the DIN sockets too: a plug is pushed in there
SUPPORTS = fill_posts(BARS, seeds=POSTS + [(x, 7.5) for x in DIN_X])

# --- the reset slot ----------------------------------------------------------
# 5 mm wide on the plunger's axis, round-topped, and open down to the lid's
# bottom edge so the lid slides down over the button (2026-10-04; a round hole
# before, which a button standing at or past the board edge caught on).  The
# plunger stops at the board's edge, GAP_S + W_T = 4.7 mm inside the outer
# face, so it is pressed with a pen tip or a paper clip, not a fingertip --
# which also keeps it from being knocked.
RESET_HOLE = 5.0

# --- the one screw -------------------------------------------------------------
# M3 pan head from underneath: base boss -> board (H1) -> lid standoff.
SCREW_CLR  = 1.7      # clearance hole through the base, 3.4 mm
HEAD_R     = 3.1      # counterbore for an ISO 7045 pan head (5.6 mm) + play
HEAD_DEPTH = 2.8      # the head sits inside the bottom, not proud of it
FOOT_R     = 4.2      # the boss is this wide up to FOOT_Z, round the counterbore;
FOOT_Z     = 3.3      # below where any lead of the board reaches (6.0 - 2.5)
STAND_R    = 2.8      # lid standoff where it lands on the board's 6.4 mm pad
STAND_FLARE = (4.5, 4.0)   # radius at the ceiling, and how far down the flare runs
PILOT_R    = 1.25     # 2.5 mm pilot: M3 self-tapping, or a machine screw cut in
PILOT_DEPTH = 14.0    # deep enough for an M3 x 16
SCREW_LEN  = 12.0     # recommended: M3 x 12 -> see screw_engagement()

# --- the base -----------------------------------------------------------------
H1_AT = next(p["at"] for p in FP["H1"]["pads"]) if "H1" in FP else None
BOSS_R = 3.0          # under the board's centre hole; the screw passes through
def make_base():
    b = shell(0, Z_SHOULDER) + outline(BAND, Z_SHOULDER - 0.01, Z_SPLIT)
    b -= inside(FLOOR, Z_SPLIT + 1)
    for p0, p1, w in BARS:
        b += bar_solid(p0, p1, w, FLOOR - 0.01, Z_PCB_BOT)
    for x, y in SUPPORTS:
        b += cyl_z(x, y, POST_SR, FLOOR - 0.01, Z_PCB_BOT)
    if H1_AT:
        hx, hy = H1_AT
        b += cyl_z(hx, hy, BOSS_R, FLOOR - 0.01, Z_PCB_BOT)
        b += cyl_z(hx, hy, FOOT_R, 0.0, FOOT_Z)
        b -= cyl_z(hx, hy, SCREW_CLR, -1, Z_PCB_BOT + 1)
        b -= cyl_z(hx, hy, HEAD_R, -1, HEAD_DEPTH)
    # the jack's barrel sits at board level and passes into the east wall
    b -= box(X1 - 0.1, X1 + W_T + 2, JACK_Y - 3.6, JACK_Y + 3.6, Z_SPLIT - 1.2, Z_SPLIT + 1)
    # floor vents under the Tang Nano, which is what gets warm
    for k in range(7):
        y = 12 + k * 5.0
        b -= rbox(NANO_X - 8, NANO_X + 8, y, y + 1.8, -1, FLOOR + 1, 0.9)
    # recesses for stick-on feet
    for x, y in ((6, 6), (6, BH - 6), (BW - 6, 6), (BW - 6, BH - 6)):
        b -= cyl_z(x, y, 4.2, -1, 0.8)
    return b

# --- the vents -------------------------------------------------------------------
NANO_Y = FP["U1"]["at"][1]
VENT_N, VENT_P, VENT_L, VENT_W = 5, 4.0, 16.0, 1.8

# --- the icons on top ------------------------------------------------------------
# One over each connection (2026-10-02, at the owner's request), sunk ICON_D
# into the top rather than raised.  The lid prints top down, so the top is the
# first layer: sunk, the icons are gaps in the first few layers and the layer
# above bridges them, and the top still lies flat on the bed.  Raised, they
# would be the first thing printed and the lid would sit on them.
#
# Every line is ICON_W wide and every land between two lines at least as
# wide, so a 0.4 mm nozzle draws them with the first layer squashed and all.
# Placed in PCB coordinates; drawn in the top's own frame, x east and y north,
# so they read with north at the top -- standing at the USB side.
ICON_D = 0.6          # three 0.2 mm layers deep; the ceiling keeps 1.4 mm
ICON_W = 1.0          # line width
CS = mf.CrossSection

def strokes(lines, w=ICON_W):
    """Polylines drawn with a round pen w wide."""
    pen = CS.circle(w / 2, 24)
    segs = []
    for pts in lines:
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            segs.append(CS.batch_hull([pen.translate([x0, y0]), pen.translate([x1, y1])]))
    return CS.batch_boolean(segs, mf.OpType.Add)

def filled(*polys):
    """A filled shape, its corners rounded to the pen's radius: the nozzle
    cannot draw them sharper, and this way what is modelled is what prints."""
    r = ICON_W / 2
    return CS([list(p) for p in polys], mf.FillRule.EvenOdd).offset(
        -r, mf.JoinType.Round).offset(r, mf.JoinType.Round)

def arc(cx, cy, r, a0, a1, n=40):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * k / n)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * k / n))) for k in range(n + 1)]

def add(*shapes):
    return CS.batch_boolean(list(shapes), mf.OpType.Add)

# A stroke font for the few letters wanted, on a grid 6 high.
GLYPHS = {
    "J": (4, [[(4, 6), (4, 1.6), (2.8, 0), (1.2, 0), (0, 1.6)]]),
    "1": (3.6, [[(0.6, 4.6), (2.2, 6), (2.2, 0)], [(0.6, 0), (3.6, 0)]]),
    "2": (4, [[(0, 4.6), (1.1, 6), (2.9, 6), (4, 4.8), (4, 3.9), (0, 0), (4, 0)]]),
    "H": (4, [[(0, 0), (0, 6)], [(4, 0), (4, 6)], [(0, 3), (4, 3)]]),
    "D": (4, [[(0, 0), (0, 6), (2.3, 6), (4, 4.4), (4, 1.6), (2.3, 0), (0, 0)]]),
    "M": (5, [[(0, 0), (0, 6), (2.5, 2.4), (5, 6), (5, 0)]]),
    "I": (2, [[(0, 6), (2, 6)], [(1, 0), (1, 6)], [(0, 0), (2, 0)]]),
}

def text(s, height):
    """s centred on (0, 0), capitals `height` mm tall."""
    k = (height - ICON_W) / 6.0
    gap = max(1.6 * k, 2 * ICON_W)
    widths = [GLYPHS[c][0] * k for c in s]
    x = -(sum(widths) + gap * (len(s) - 1)) / 2
    lines = []
    for c, wd in zip(s, widths):
        lines += [[(x + px * k, (py - 3) * k) for px, py in pl] for pl in GLYPHS[c][1]]
        x += wd + gap
    return strokes(lines)

def icon_hdmi():
    # the socket's outline, its two lower corners cut off, with HDMI under it
    w, h, c = 13.0, 5.0, 2.2
    port = [(-w / 2, h / 2), (w / 2, h / 2), (w / 2, h / 2 - 1.6), (w / 2 - c, -h / 2),
            (-w / 2 + c, -h / 2), (-w / 2, h / 2 - 1.6), (-w / 2, h / 2)]
    return add(strokes([port]).translate([0, 3.6]), text("HDMI", 4.6).translate([0, -3.6]))

def icon_keyboard():
    # a keyboard: its case, two rows of keys and a space bar
    w, h = 17.0, 10.0
    out = strokes([[(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2), (-w / 2, -h / 2)]])
    def key(cx, cy, kw, kh=1.4):
        return filled([(cx - kw / 2, cy - kh / 2), (cx + kw / 2, cy - kh / 2),
                       (cx + kw / 2, cy + kh / 2), (cx - kw / 2, cy + kh / 2)])
    keys = [key(x * 2.6, y, 1.4) for y in (2.3, -0.1) for x in range(-2, 3)]
    keys.append(key(0, -2.5, 8.0))
    return add(out, *keys)

def icon_bolt():
    # power: a lightning bolt, filled
    k = 1.25
    return filled([(k * x, k * y) for x, y in
                   ((1.2, 6.0), (-3.4, -0.6), (-0.4, -0.6), (-1.3, -6.0), (3.4, 0.9), (0.4, 0.9))])

def icon_sd():
    # the microSD card that goes in at the same end: a card with its corner
    # clipped and three contacts along the top
    w, h, c = 8.0, 10.5, 2.0
    card = [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2 - c), (w / 2 - c, h / 2),
            (-w / 2, h / 2), (-w / 2, -h / 2)]
    pins = [[(x, 0.6), (x, 2.4)] for x in (-2.0, 0.0, 2.0)]
    return strokes([card] + pins)

def icon_reset():
    # reset: a circular arrow, open at the top.  The arc runs clockwise from
    # 60 deg round to 120 deg, and the head at that end points on, across
    # the gap
    r, a_end = 4.0, 120.0
    ring = strokes([arc(0, 0, r, 60, a_end - 360)])
    t = math.radians(a_end)
    ex, ey = r * math.cos(t), r * math.sin(t)
    tx, ty = math.sin(t), -math.cos(t)          # clockwise: the way it travels
    nx, ny = math.cos(t), math.sin(t)           # outward
    L, H = 3.4, 2.1
    head = filled([(ex + tx * L * 0.8, ey + ty * L * 0.8),
                   (ex - tx * L * 0.2 + nx * H, ey - ty * L * 0.2 + ny * H),
                   (ex - tx * L * 0.2 - nx * H, ey - ty * L * 0.2 - ny * H)])
    return add(ring, head)

def icon_audio():
    # audio: a speaker, sound coming out to the east, toward the jack
    body = filled([(-6.2, -1.6), (-4.2, -1.6), (-1.4, -4.2), (-1.4, 4.2), (-4.2, 1.6), (-6.2, 1.6)])
    waves = strokes([arc(-1.4, 0, 2.6, -48, 48, 16), arc(-1.4, 0, 5.0, -48, 48, 24)])
    return add(body, waves)

def icon_text(s):
    return lambda: text(s, 7.0)

ICON_Y_N, ICON_Y_S = 7.0, 47.6
# (what, PCB x, PCB y, the shape)
ICONS = [
    ("HDMI",     NANO_X, ICON_Y_N, icon_hdmi),
    ("J1",       FP["J1"]["at"][0], ICON_Y_N, icon_text("J1")),
    ("J2",       FP["J2"]["at"][0], ICON_Y_N, icon_text("J2")),
    ("keyboard", PICO_X, ICON_Y_S, icon_keyboard),
    # the Tang Nano's USB-C end takes the power and the microSD card
    ("power",    NANO_X - 5.0, ICON_Y_S, icon_bolt),
    ("SD card",  NANO_X + 5.0, ICON_Y_S, icon_sd),
    ("reset",    SW_X,   ICON_Y_S, icon_reset),
    ("audio",    BW - 4.0, JACK_Y, icon_audio),
]

def icon_shapes():
    """(what, the 2D shape placed on the top, in the top's own frame)."""
    return [(n, f().translate([x, -y])) for n, x, y, f in ICONS]

def icon_cut():
    return union(s.extrude(ICON_D + 1.0).translate([0, 0, Z_TOP - ICON_D]) for _, s in icon_shapes())

# --- the lid ------------------------------------------------------------------
def slot(wall, c, width, top, rounded=False):
    """A slot through a wall, open at the lid's bottom edge (the skirt's)."""
    z0, z1 = Z_SHOULDER - 1, Z_SPLIT + top
    if wall in "NS":
        y0, y1 = (Y0 - W_T - 3, Y0 + 1) if wall == "N" else (Y1 - 1, Y1 + W_T + 3)
        if rounded:
            r = width / 2
            return box(c - r, c + r, y0, y1, z0, z1 - r) + cyl_y(c, z1 - r, r, y0, y1)
        return box(c - width / 2, c + width / 2, y0, y1, z0, z1)
    x0, x1 = (X1 - 1, X1 + W_T + 3) if wall == "E" else (X0 - W_T - 3, X0 + 1)
    if rounded:
        r = width / 2
        return box(x0, x1, c - r, c + r, z0, z1 - r) + cyl_x(c, z1 - r, r, x0, x1)
    return box(x0, x1, c - width / 2, c + width / 2, z0, z1)

def window(wall, c, width, z0, z1, r):
    """A rounded window through the north or south wall."""
    y0, y1 = (Y0 - W_T - 3, Y0 + 1) if wall == "N" else (Y1 - 1, Y1 + W_T + 3)
    za, zb = Z_SPLIT + z0, Z_SPLIT + z1
    r = min(r, width / 2, (zb - za) / 2)
    x0, x1 = c - width / 2, c + width / 2
    parts = [box(x0 + r, x1 - r, y0, y1, za, zb), box(x0, x1, y0, y1, za + r, zb - r)]
    for x in (x0 + r, x1 - r):
        for z in (za + r, zb - r):
            parts.append(cyl_y(x, z, r, y0, y1))
    return union(parts)

def make_lid():
    l = shell(Z_SPLIT, Z_TOP) - inside(Z_SPLIT - 1, Z_TOP - CEIL)
    l += outline(W_T, Z_SHOULDER + 0.2, Z_SPLIT + 0.01) - outline(BAND + CLR, Z_SHOULDER, Z_SPLIT + 0.02)
    # (no pillars: the lid's tapered pillars down to the board were removed on
    # 2026-09-27 -- nothing loads the board once it is shut, so they held
    # nothing.  POSTS still seeds the base's posts, which carry the board.)
    for x in DIN_X:
        l += box(x - 6, x + 6, 4.0, 15.0, Z_SPLIT + DIN_TOP, Z_TOP - CEIL + 0.01)
    l += box(X0 + 0.01, RAIL_X, RAIL_Y[0], RAIL_Y[1], Z_SPLIT, Z_TOP - CEIL + 0.01)
    # the screw standoff: from the ceiling down onto the board's ground pad at
    # H1, flared where it meets the ceiling, with a pilot for the M3 screw
    # coming up from underneath
    if H1_AT:
        hx, hy = H1_AT
        zc = Z_TOP - CEIL + 0.01
        l += cyl_z(hx, hy, STAND_R, Z_SPLIT, zc)
        l += mf.Manifold.cylinder(STAND_FLARE[1], STAND_R, STAND_FLARE[0], SEG).translate(
            [hx, -hy, zc - STAND_FLARE[1]])
        l -= cyl_z(hx, hy, PILOT_R, Z_SPLIT - 1, Z_SPLIT + PILOT_DEPTH)
    # DIN sockets: round holes through the north wall
    for x in DIN_X:
        l -= cyl_y(x, Z_SPLIT + DIN_Z, DIN_D / 2, Y0 - W_T - 2, Y0 + 1)
    for name, wall, c, w, z0, z1, r in WINDOWS:
        l -= window(wall, c, w, z0, z1, r)
    for wall in SD_ENDS:
        l -= window(wall, NANO_X, SD_NOTCH[0], SD_NOTCH[1], ZM + 1.0, 1.0)
    l -= slot("S", NANO_X, NANO_USB_SLOT[0], NANO_USB_SLOT[1])
    # the headphone jack: its barrel stands 3.3 mm out past the board edge,
    # so this one has to be a slot up from the lid's bottom edge; round-topped
    # and only 0.3 mm clear of the barrel
    l -= slot("E", JACK_Y, 6.6, JACK_Z + 3.3, rounded=True)
    # the reset button: a slot up from the lid's bottom edge, round-topped on
    # the plunger's axis, so the lid slides down over the button
    l -= slot("S", SW_X, RESET_HOLE, SW_Z + RESET_HOLE / 2, rounded=True)
    # vents over the Tang Nano's FPGA, the one thing in here that gets warm:
    # five slots centred on the module, clear of the screw's standoff
    for k in range(VENT_N):
        y = NANO_Y + (k - (VENT_N - 1) / 2) * VENT_P
        l -= rbox(NANO_X - VENT_L / 2, NANO_X + VENT_L / 2, y - VENT_W / 2, y + VENT_W / 2,
                  Z_TOP - CEIL - 1, Z_TOP + 1, VENT_W / 2)
    l -= icon_cut()
    return l

# --- a rough model of the board, for the clash check -------------------------
# Heights are generous estimates of each part.  The point is not a pretty
# render: it is that none of these may touch the case.
# J4 is its 8.5 mm header plus a Dupont housing on it, if one is fitted
HEIGHT = {"C": 9.0, "R": 11.0, "J1": 19.5, "J2": 19.5, "J3": 6.2, "SW1": 4.2, "U3": 5.5,
          "J4": 15.0}
def board_model():
    parts = [box(0, BW, 0, BH, Z_PCB_BOT, Z_SPLIT)]
    for f in GEO["footprints"]:
        ref = f["ref"]
        # H1 is a hole, not a part: its courtyard is the screw head's keep-out,
        # and since the head moved under the base the lid's standoff stands in it
        if ref in ("U1", "U2", "H1"):
            continue
        h = HEIGHT.get(ref, HEIGHT.get(ref[0], 8))
        x, y, w, hh = f["bbox"]
        if ref == "J3":                          # body on the board, barrel out east
            parts.append(box(BW - 11, BW - 0.2, y + 0.3, y + hh - 0.3, Z_SPLIT, Z_SPLIT + h))
            parts.append(cyl_x(JACK_Y, Z_SPLIT + JACK_Z, 3.0, BW - 1, BW + 3.3))
            continue
        if ref.startswith("J") and ref in ("J1", "J2"):   # the Lumberg's own outline
            cx = f["at"][0]
            parts.append(box(cx - 10.5, cx + 10.5, -0.49, 18.9, Z_SPLIT, Z_SPLIT + 19.5))
            continue
        # a footprint's box includes its courtyard margin; shrink it a little
        parts.append(box(x + 0.3, x + w - 0.3, y + 0.3, y + hh - 0.3, Z_SPLIT, Z_SPLIT + h))
    # the four female headers, and the two modules on them
    for ref in ("U1", "U2"):
        pads = FP[ref]["pads"]
        for col in set(round(p["at"][0], 3) for p in pads):
            ys = [p["at"][1] for p in pads if abs(p["at"][0] - col) < 0.01]
            parts.append(box(col - 1.27, col + 1.27, min(ys) - 1.27, max(ys) + 1.27,
                             Z_SPLIT, Z_SPLIT + FEMALE_H))
    for (bx0, bx1, by0, by1), top in ((NANO_BOX, 1.6 + 6.5), (PICO_BOX, 1.0 + 3.0)):
        parts.append(box(bx0, bx1, by0, by1, Z_SPLIT + MODULE_Z, Z_SPLIT + MODULE_Z + top))
    parts.append(box(NANO_X - 7.5, NANO_X + 7.5, -0.9, 4, Z_SPLIT + MODULE_Z + 1.6,
                     Z_SPLIT + MODULE_Z + 1.6 + 6.0))                     # HDMI, north
    parts.append(box(NANO_X - 4.5, NANO_X + 4.5, 50, BH + 0.9, Z_SPLIT + MODULE_Z + 1.6,
                     Z_SPLIT + MODULE_Z + 1.6 + 3.3))                     # USB-C, south
    parts.append(box(PICO_X - 4.0, PICO_X + 4.0, 50, BH + 0.2, Z_SPLIT + MODULE_Z + 1.0,
                     Z_SPLIT + MODULE_Z + 1.0 + 2.8))                     # micro-USB, south
    # leads under the board -- except at the mounting hole, which has none: the
    # base's boss is meant to meet the board there
    for px, py, pr in PADS:
        if H1_AT and math.hypot(px - H1_AT[0], py - H1_AT[1]) < 0.1:
            continue
        parts.append(cyl_z(px, py, pr + 0.2, Z_PCB_BOT - 2.5, Z_PCB_BOT, 16))
    # (the screw's head is under the base now, in its counterbore)
    return union(parts)

def plug_paths():
    """What a cable's plug needs, from each connector out through the wall."""
    far = 25
    out = []
    for x in DIN_X:
        out.append(("DIN plug %.0f" % x, cyl_y(x, Z_SPLIT + DIN_Z, 7.0, -0.6, -far)))
    zm = Z_SPLIT + MODULE_Z
    out.append(("HDMI plug", box(NANO_X - 10.5, NANO_X + 10.5, -1.0, -far, zm + 4.9 - 5.5, zm + 4.9 + 5.5)))
    # a USB-C plug's moulding is a stadium, 12.4 x 6.8
    zc = zm + 3.25
    out.append(("USB-C plug", box(NANO_X - 2.8, NANO_X + 2.8, BH + 1.0, BH + far, zc - 3.4, zc + 3.4)
                + cyl_y(NANO_X - 2.8, zc, 3.4, BH + 1.0, BH + far)
                + cyl_y(NANO_X + 2.8, zc, 3.4, BH + 1.0, BH + far)))
    out.append(("OTG adapter", box(PICO_X - 6.0, PICO_X + 6.0, BH + 0.3, BH + far, zm + 2.4 - 4.0, zm + 2.4 + 4.0)))
    out.append(("headphone plug", cyl_x(JACK_Y, Z_SPLIT + JACK_Z, 2.9, BW + 3.4, BW + far)))
    # a pen tip or paper clip reaching the reset plunger through its hole
    out.append(("reset press", cyl_y(SW_X, Z_SPLIT + SW_Z, RESET_HOLE / 2 - 0.4, SW_TIP + 0.1, BH + far)))
    return out

# --- output -------------------------------------------------------------------
def write_stl(m, path):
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
        fh.write(b"CoCo2 Nano case -- hardware/case/gen_case.py".ljust(80, b" "))
        fh.write(np.uint32(len(t)).tobytes())
        fh.write(rec.tobytes())
    return len(t)

def svg_view(parts, path, az=-35.0, el=28.0, w=1100, h=720, title=""):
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
        # the floors of the icons sunk in the top, darkened so they show
        zc = (a[:, 2] + b[:, 2] + c[:, 2]) / 3 - dx[2]
        sunk = (n[:, 2] > 0.9) & (zc > Z_TOP - ICON_D - 0.05) & (zc < Z_TOP - 0.05)
        shade = np.where(sunk, shade * 0.45, shade)
        depth = p[t].mean(axis=1)[:, 2]
        # nothing stands above the top, so they are drawn last: sorting by
        # centroid lets the top's long triangles paint over them
        depth = np.where(sunk, 1e9, depth)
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
    """The case cut east-west through the screw, as a flat drawing: base, lid,
    the board model and the screw, with the three things the screw passes
    through labelled.  For the manual."""
    hx, hy = H1_AT
    def polys(m):
        # +90 about x takes the stored y (= -PCB y) to z, so the cut at the
        # hole is a z-slice at -hy
        return m.rotate([90, 0, 0]).slice(-hy).to_polygons()
    layers = [(polys(base), "#4a4a4e"), (polys(lid), "#cecbc4"), (polys(board), "#2f6b45")]
    x0, x1 = X0 - W_T - 3, X1 + W_T + 3
    K = 10.0
    W, H = int((x1 - x0) * K), int((Z_TOP + 4) * K) + 150
    X = lambda x: (x - x0) * K
    Zp = lambda z: 70 + (Z_TOP + 2 - z) * K
    out = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" '
           'font-family="Fira Sans, sans-serif">' % (W, H, W, H),
           '<rect width="100%%" height="100%%" fill="#fffaf0"/>',
           '<text x="20" y="38" font-size="26" font-weight="900" fill="#1c1a17">'
           'Section through the screw: west on the left, cut east-west through the board\'s centre hole</text>']
    for P, col in layers:
        d = " ".join("M" + " L".join("%.1f,%.1f" % (X(p[0]), Zp(-p[1])) for p in poly) + " Z" for poly in P)
        out.append('<path d="%s" fill="%s" fill-rule="evenodd" stroke="#1c1a17" stroke-width="0.8"/>' % (d, col))
    z_head = HEAD_DEPTH - 0.4
    for a, b, c, e in ((hx - 2.8, z_head - 2.4, hx + 2.8, z_head),
                       (hx - 1.5, z_head, hx + 1.5, z_head + SCREW_LEN)):
        out.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#c9a227" stroke="#1c1a17" '
                   'stroke-width="1"/>' % (X(a), Zp(e), (c - a) * K, (e - b) * K))
    bite = z_head + SCREW_LEN - Z_SPLIT
    for z, t in ((z_head - 1.2, "M3 x %.0f pan head, from underneath" % SCREW_LEN),
                 (Z_PCB_BOT + PCB_T / 2, "through the board's hole (H1)"),
                 (Z_SPLIT + 5.0, "into the lid standoff, %.1f mm of thread" % bite)):
        out.append('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#1c1a17" stroke-width="1.2"/>'
                   % (X(hx + 2.0), Zp(z), X(hx + 7.0) - 4, Zp(z)))
        out.append('<rect x="%.1f" y="%.1f" width="%.1f" height="28" fill="#fffaf0" opacity="0.88"/>'
                   % (X(hx + 7.0) - 2, Zp(z) - 15, 10.6 * len(t)))
        out.append('<text x="%.1f" y="%.1f" font-size="21" font-weight="800" fill="#1c1a17">%s</text>'
                   % (X(hx + 7.0), Zp(z) + 7, t))
    out.append('<text x="20" y="%d" font-size="19" fill="#5b554a">dark = base, light = lid, green = the '
               'board and its parts (simplified blocks), gold = the screw.</text>' % (H - 44))
    out.append('<text x="20" y="%d" font-size="19" fill="#5b554a">The east wall is open near the board '
               'here only because the cut passes through the headphone jack\'s slot.</text>' % (H - 18))
    out.append("</svg>")
    with open(path, "w") as fh:
        fh.write("\n".join(out))

def supports_map(path):
    """Top-down map: the board, every solder joint, and what touches it."""
    S, M = 9.0, 40
    W, H = int(BW * S + 2 * M), int(BH * S + 2 * M + 70)
    X = lambda x: M + x * S
    Y = lambda y: M + 50 + y * S
    o = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">'
         '<rect width="100%%" height="100%%" fill="#fffaf0"/>' % (W, H, W, H),
         '<text x="%d" y="34" font-family="Fira Sans, sans-serif" font-weight="900" font-size="20" '
         'fill="#1c1a17">What holds the board, seen from above</text>' % M,
         '<text x="%d" y="56" font-family="Fira Sans, sans-serif" font-size="13" fill="#5b554a">'
         'tan: base ledge, ribs and posts under the board  ·  red: the lid\'s DIN pads and rail on top  ·  '
         'dots: solder joints</text>' % M]
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#2f8a4a" stroke="#1c1a17"/>'
             % (X(0), Y(0), BW * S, BH * S))
    for bx0, bx1, by0, by1 in (NANO_BOX, PICO_BOX):
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="none" stroke="#bfe6c9" '
                 'stroke-dasharray="6 4"/>' % (X(bx0), Y(by0), (bx1 - bx0) * S, (by1 - by0) * S))
    for p0, p1, w in BARS:
        (x0, y0), (x1, y1) = p0, p1
        h = w / 2
        if abs(y1 - y0) < 1e-9:
            r = (min(x0, x1) + h, y0 - h, abs(x1 - x0) - w, w)
        else:
            r = (x0 - h, min(y0, y1) + h, w, abs(y1 - y0) - w)
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#e8dec4" stroke="#8a7a52"/>'
                 % (X(r[0]), Y(r[1]), r[2] * S, r[3] * S))
    for x, y in SUPPORTS:
        o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#e8dec4" stroke="#8a7a52"/>' % (X(x), Y(y), POST_SR * S))
    for px, py, pr in PADS:
        o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#d9b44a" stroke="#6b5a1e" stroke-width="0.6"/>'
                 % (X(px), Y(py), pr * S))
    for x in DIN_X:
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="none" stroke="#d63c34" '
                 'stroke-width="2.5" stroke-dasharray="5 3"/>' % (X(x - 6), Y(4.0), 12 * S, 11 * S))
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#d63c34" fill-opacity="0.85"/>'
             % (X(0), Y(RAIL_Y[0]), RAIL_X * S, (RAIL_Y[1] - RAIL_Y[0]) * S))
    for t, x, y in (("PICO", PICO_X, 28), ("TANG NANO", NANO_X, 28), ("J1", DIN_X[0], 10), ("J2", DIN_X[1], 10)):
        o.append('<text x="%.1f" y="%.1f" text-anchor="middle" font-family="Fira Sans, sans-serif" '
                 'font-weight="900" font-size="15" fill="#ffffff" fill-opacity="0.8">%s</text>' % (X(x), Y(y), t))
    o.append('<text x="%.1f" y="%.1f" font-family="Fira Sans, sans-serif" font-size="12" fill="#5b554a">'
             'north: DIN sockets and HDMI  ·  south: USB and reset  ·  east: headphones</text>' % (X(0), Y(BH) + 24))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))

def top_map(path):
    """The lid's top seen from above, to scale: the icons, the vents, and
    which wall each connection comes out of."""
    S, M = 8.0, 46
    ox0, ox1, oy0, oy1 = X0 - W_T, X1 + W_T, Y0 - W_T, Y1 + W_T
    W, H = int((ox1 - ox0) * S + 2 * M), int((oy1 - oy0) * S + 2 * M + 60)
    X = lambda x: M + (x - ox0) * S
    Y = lambda y: M + 44 + (y - oy0) * S                  # PCB y, south down
    o = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" '
         'font-family="Fira Sans, sans-serif">' % (W, H, W, H),
         '<rect width="100%" height="100%" fill="#fffaf0"/>',
         '<text x="%d" y="34" font-weight="900" font-size="20" fill="#1c1a17">The lid from above: '
         'an icon over each connection, sunk %.1f mm into the top</text>' % (M, ICON_D)]
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#cecbc4" stroke="#1c1a17" '
             'stroke-width="1.5"/>' % (X(ox0), Y(oy0), (ox1 - ox0) * S, (oy1 - oy0) * S, R_OUT * S))
    for k in range(VENT_N):
        y = NANO_Y + (k - (VENT_N - 1) / 2) * VENT_P
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#1c1a17"/>'
                 % (X(NANO_X - VENT_L / 2), Y(y - VENT_W / 2), VENT_L * S, VENT_W * S, VENT_W / 2 * S))
    d = []
    for _, shp in icon_shapes():
        for poly in shp.to_polygons():
            d.append("M" + " L".join("%.1f,%.1f" % (X(p[0]), Y(-p[1])) for p in poly) + " Z")
    o.append('<path d="%s" fill="#4a4a4e" fill-rule="evenodd"/>' % " ".join(d))
    for t, x, y, anchor in (("north wall: HDMI, J1, J2", (ox0 + ox1) / 2, oy0 - 1.2, "middle"),
                            ("south wall: keyboard (OTG), power + SD card, reset", (ox0 + ox1) / 2, oy1 + 3.0, "middle")):
        o.append('<text x="%.1f" y="%.1f" text-anchor="%s" font-size="14" fill="#5b554a">%s</text>'
                 % (X(x), Y(y), anchor, t))
    o.append('<text x="%.1f" y="%.1f" font-size="14" fill="#5b554a" transform="rotate(90 %.1f %.1f)" '
             'text-anchor="middle">east wall: audio</text>' % (X(ox1) + 12, Y(JACK_Y), X(ox1) + 12, Y(JACK_Y)))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))

def main():
    base, lid = make_base(), make_lid()
    board = board_model()
    fails = 0
    def check(ok, what):
        nonlocal fails
        print(("  ok   " if ok else "  FAIL ") + what)
        fails += not ok
    check(base.status() == mf.Error.NoError and lid.status() == mf.Error.NoError,
          "both parts are closed, manifold solids")
    check((base ^ lid).volume() < 1e-3, "base and lid do not overlap")
    check((base ^ board).volume() < 1e-3, "nothing on the board touches the base")
    check((lid ^ board).volume() < 1e-3, "nothing on the board touches the lid")
    for name, path in plug_paths():
        v = ((base + lid) ^ path).volume()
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
    check(all(clear_of_pads(RAIL_X, y, 0.0, 0.3) for y in np.arange(RAIL_Y[0], RAIL_Y[1], 0.5)),
          "the west rails miss every solder joint")
    # the screw: its head fits the counterbore, the shank is clear through the
    # base and the board's hole, and it ends inside the standoff's pilot with
    # enough thread engaged
    if H1_AT:
        hx, hy = H1_AT
        head = cyl_z(hx, hy, 2.8, 0.0, 2.4)                 # ISO 7045 M3 pan head
        shank = cyl_z(hx, hy, 1.2, HEAD_DEPTH - 0.4, HEAD_DEPTH - 0.4 + SCREW_LEN)
        check((head ^ base).volume() < 1e-3, "the screw head sits in its counterbore, flush or under")
        check((shank ^ base).volume() < 1e-3 and (shank ^ lid).volume() < 1e-3,
              "an M3 x %.0f passes the base and the board and ends in the standoff's pilot" % SCREW_LEN)
        bite = HEAD_DEPTH - 0.4 + SCREW_LEN - Z_SPLIT
        check(5.0 <= bite <= PILOT_DEPTH - 0.5,
              "the screw bites %.1f mm into the standoff (5 mm minimum, pilot %.0f deep)" % (bite, PILOT_DEPTH))
        ring = cyl_z(hx, hy, STAND_R + 0.01, Z_SPLIT - 0.01, Z_SPLIT + 0.05) - cyl_z(hx, hy, PILOT_R + 0.3, Z_SPLIT - 1, Z_SPLIT + 1)
        check((ring ^ lid).volume() > 0.1, "the standoff lands on the board's pad round H1")
        check((cyl_z(hx, hy, 3.2, Z_SPLIT, Z_TOP) ^ board).volume() < 1e-3,
              "nothing on the board stands within 3.2 mm of the screw")
    # what holds the board: each must touch it and not pass into it
    touch = lambda m: (m ^ box(-5, BW + 5, -5, BH + 5, Z_PCB_BOT - 0.05, Z_SPLIT + 0.05)).volume()
    check(touch(base) > 5 and touch(lid) > 5, "base and lid both actually meet the board")
    # the icons on top: each sunk into solid ceiling, clear of the vents and
    # the edges, and every line and every land between lines printable
    vents = CS.batch_boolean([CS.square([VENT_L, VENT_W], True).translate(
        [NANO_X, -(NANO_Y + (k - (VENT_N - 1) / 2) * VENT_P)]) for k in range(VENT_N)], mf.OpType.Add)
    lid_solid = shell(Z_SPLIT, Z_TOP) - inside(Z_SPLIT - 1, Z_TOP - CEIL)
    ex0, ex1, ey0, ey1 = X0 - W_T + 2.5, X1 + W_T - 2.5, -(Y1 + W_T - 2.5), -(Y0 - W_T + 2.5)
    for name, shp in icon_shapes():
        a = shp.area()
        b = shp.bounds()
        # an opening (shrink, grow back) by h wipes out any line under 2h, and
        # a closing (grow, shrink back) fills any land under 2h: neither may
        # change the shape's pieces or holes, or leave behind more than the
        # sliver an acute joint does (simplify(): a boolean difference can
        # leave degenerate slivers that make offset() return nothing at all)
        h, R = ICON_W * 0.45, mf.JoinType.Round
        op, cl = shp.offset(-h, R).offset(h, R), shp.offset(h, R).offset(-h, R)
        topo = lambda m: (len(m.decompose()), m.num_contour())
        thin = topo(op) != topo(shp) or (shp - op).simplify(0.001).offset(-0.25, R).area() > 0.01
        tight = topo(cl) != topo(shp) or (cl - shp).simplify(0.001).offset(-0.25, R).area() > 0.01
        sunk = (shp.extrude(ICON_D).translate([0, 0, Z_TOP - ICON_D]) ^ lid_solid).volume()
        check(abs(sunk - a * ICON_D) < 1e-3 and (shp.offset(1.5, mf.JoinType.Round) ^ vents).area() < 1e-6
              and ex0 <= b[0] and b[2] <= ex1 and ey0 <= b[1] and b[3] <= ey1
              and not thin and not tight,
              "the %s icon: %.1f x %.1f mm, %.1f mm deep in solid top, clear of the vents and "
              "the edges, no line or land under %.1f mm" % (name, b[2] - b[0], b[3] - b[1], ICON_D, 2 * h))

    if fails:
        print("FAILS %d -- nothing written" % fails)
        return fails
    nb = write_stl(base, os.path.join(HERE, "case_base.stl"))
    # the lid is written the way it prints: flipped, top on the bed
    lid_print = lid.rotate([180, 0, 0])
    lb0 = lid_print.bounding_box()
    lid_print = lid_print.translate([0, 0, -lb0[2]])
    nl = write_stl(lid_print, os.path.join(HERE, "case_lid.stl"))
    bb, lb = base.bounding_box(), lid.bounding_box()
    print("case_base.stl  %6d triangles  %.1f x %.1f x %.1f mm" % (nb, bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2]))
    print("case_lid.stl   %6d triangles  %.1f x %.1f x %.1f mm" % (nl, lb[3] - lb[0], lb[4] - lb[1], lb[5] - lb[2]))
    print("closed case: %.1f x %.1f x %.1f mm; ONE M3 x 12 pan head from underneath holds base, board and lid"
          % (bb[3] - bb[0], bb[4] - bb[1], Z_TOP))

    tan, green, grey = (232, 222, 196), (40, 150, 70), (120, 120, 120)
    top_c, base_c = (200, 200, 202), (84, 84, 88)
    supports_map(os.path.join(HERE, "preview_supports.svg"))
    top_map(os.path.join(HERE, "preview_top.svg"))
    section_view(base, lid, board, os.path.join(HERE, "preview_section.svg"))
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 26))],
             os.path.join(HERE, "preview_exploded.svg"), title="CoCo2 Nano case -- lid lifted 26 mm")
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0))],
             os.path.join(HERE, "preview_closed.svg"), az=-25, el=40,
             title="Closed: an icon over every connection, vents over the FPGA")
    svg_view([(base, tan, (0, 0, 0)), (board, green, (0, 0, 0))],
             os.path.join(HERE, "preview_base.svg"), title="The base with the board in it")
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0))], os.path.join(HERE, "preview_north.svg"),
             az=-160, el=18, title="Closed, from the north: the two joysticks and HDMI")
    svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0))], os.path.join(HERE, "preview_south.svg"),
             az=20, el=18, title="Closed, from the south: keyboard (OTG), USB-C power, reset slot")
    print("FAILS", fails)
    return fails

if __name__ == "__main__":
    sys.exit(1 if main() else 0)
