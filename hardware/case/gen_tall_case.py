#!/usr/bin/env python3
"""The TALL case for the CoCo Nano board: two halves that cover everything
on it, held together by four screws.  (The thin case, the thickness of a Program Pak, is
gen_case.py's; this one shares its board model, supports and checks.)

    python3 hardware/case/gen_tall_case.py      # writes the STLs and previews

Writes, next to this file:

    tall_case_base.stl    the bottom half, printed floor down, as it comes
    tall_case_lid.stl     the top half, printed UPSIDE DOWN (its top on the bed)
    tall_preview_*.svg    shaded views and a drawing from above

What is different from the thin case (the owner's asks, 2026-10-22):

  * It is 30 mm tall, so nothing stands up through the top: the joystick
    sockets and the Tang Nano's HDMI socket are inside, and every plug goes
    in through a window in a side that fits round it.  The windows are
    closed all round (the thin case's notches open at the top for cables are
    not needed).
  * Four screws, one in each corner, from underneath, and no screw at H1:
    a standoff from the top presses the board down onto a post under H1,
    with a pin on its end in H1's hole so the board cannot slide.  The
    corners are
    past the board's two ends: the case is 9 mm longer at the west end and
    5.7 mm at the east.  Its long sides stay where the thin case's are, 1 mm
    from the board's edges, because the joystick plugs only seat with the
    wall that close to their sockets (a DIN plug's shell is barely longer
    than the socket is deep), and the same goes for the HDMI, the USB-C and
    the keyboard's plug.  At the east end the headphone plug now
    comes 5.7 mm further in, through a round hole wide enough for its
    moulding (HEADPHONE_R).
  * The microSD card's opening is the thin case's: 30 mm wide in the top,
    carried on down the south side to the board's top.
  * The reset button has a round hole in the south side at its plunger,
    just big enough for a fingertip (or a pen).
  * Icons sunk ICON_D into the top by each connection: HDMI, the two
    joysticks (R = J1, the right port; L = J2, the left), the keyboard,
    power, the SD card and the sound (over the headphone jack) -- bold enough
    to print top down (see ICONS).

And nothing thin to print (2026-10-23): the halves meet at 17 mm, where the
seam crosses the keyboard's and the HDMI's windows instead of leaving a strip
under them; the joint is a step (a lip on the bottom half, a skirt on the
top), not a tongue in a groove; the corner bosses are joined to their
corners and the screw heads' counterbores have feet.  main() measures every
half's thickness and checks it.

Needs the manifold3d package (pip install manifold3d).
"""
import math
import os
import sys

import gen_case as g
from gen_case import (mf, np, box, cyl_z, cone_z, cyl_y, cyl_x, union, rbox, FP, BW, BH,
                      W_T, FLOOR, R_IN, PCB_T, Z_PCB_BOT, Z_BT, MODULE_Z, NANO_X, PICO_X,
                      DIN_X, DIN_Z, DIN_D, DIN_TOP, JACK_Y, JACK_Z, SW_X, SW_Z, H1_AT,
                      WIN_M, OPEN_R, VENT_W,
                      SCREW_CLR, HEAD_R, HEAD_DEPTH, PILOT_R, BOSS_R, FOOT_R, FOOT_Z,
                      STAND_R, SHANK_Z0, NANO_TOP,
                      NANO_BOX, NANO_PARTS)

HERE = os.path.dirname(os.path.abspath(__file__))
HEADER = "CoCo Nano tall case -- hardware/case/gen_tall_case.py"

# --- the shape -----------------------------------------------------------------
# PCB coordinates, as gen_case.py's: x east, y SOUTH, z up.
CORNER_IN = 3.6                  # a corner screw's centre, in from both walls
X0 = -(BOSS_R + 1.9 + CORNER_IN)  # the west end: the corner bosses 1.9 mm clear of the board
X1 = BW + 1.0 + BOSS_R + CORNER_IN  # the east end: the same, 1 mm clear of the board's edge
Y0, Y1 = g.Y0, g.Y1              # the long sides: the thin case's (the plugs need them)
CASE_L = X1 - X0 + 2 * W_T
CASE_W = Y1 - Y0 + 2 * W_T
CEIL = 1.8                       # the top: thicker than the thin case's, a span
                                 # with nothing standing up through it
Z_TOP = 30.0
Z_CEIL = Z_TOP - CEIL
# Where the halves meet: through the keyboard's and the HDMI's windows and near
# the joystick holes' middles, so that no opening leaves a thin strip of either
# half between it and the seam, and the headphone and reset holes are wholly in
# the bottom half's wall, with 4 mm of wall over them.  (At 14.2, between the
# two groups, the top half had 0.65 mm under the keyboard's window.)  The
# thin-part check in main() is what chose it.
Z_SPLIT = 17.0
ZM = Z_BT + MODULE_Z

# --- the walls, as gen_case.py's, round this case's own inside -------------------
def outline(d, z0, z1):
    return rbox(X0 - d, X1 + d, Y0 - d, Y1 + d, z0, z1, R_IN + d)

def shell(z0, z1):
    return outline(W_T, z0, z1)

def inside(z0, z1):
    return outline(0.0, z0, z1)

def ring(d0, d1, z0, z1):
    """The wall's part from d0 to d1 out from its inside face."""
    return outline(d1, z0, z1) - outline(d0, z0 - 1, z1 + 1)

# --- the joint ----------------------------------------------------------------------
# A step, not a tongue in a groove: the inner part of the bottom half's wall
# stands up as a lip, and the top half's wall comes down outside it as a
# skirt.  Each is a full 0.9 mm or more; a tongue in a groove left the top
# half 0.45 mm either side of the groove, all the way round.
LIP_T = 0.9                      # the bottom half's lip, from the inside face
LIP_CLR = 0.15                   # between the lip and the skirt
LIP_H = 1.6                      # how far the lip stands up
LIP_TOP = 0.3                    # room over it

def lip():
    return ring(0.0, LIP_T, Z_SPLIT - 0.01, Z_SPLIT + LIP_H)

def lip_room():
    return ring(-LIP_CLR, LIP_T + LIP_CLR, Z_SPLIT - 1, Z_SPLIT + LIP_H + LIP_TOP)

# --- the screws -------------------------------------------------------------------
CORNERS = [(X0 + CORNER_IN, Y0 + CORNER_IN), (X0 + CORNER_IN, Y1 - CORNER_IN),
           (X1 - CORNER_IN, Y0 + CORNER_IN), (X1 - CORNER_IN, Y1 - CORNER_IN)]
CORNER_SCREW = 20.0              # M3 x 20, from underneath
CORNER_PILOT = 11.0
# Each counterbore goes 1.4 mm up past the floor into its boss, and the boss
# round it was only 0.4 mm thicker than it: a foot round each one, up past the
# head, makes that wall a full one.
CORNER_FOOT = (4.6, HEAD_DEPTH + 1.0)
# No screw at H1 (owner, 2026-10-24): the top's standoff holds the board down
# onto the post under it, and a pin on its end sits in H1's 3.2 mm hole.
H1_HOLE_R = 1.6
PIN_R, PIN_L = 1.4, 1.2               # 0.2 mm clear in the hole, into 1.6 mm of board

# --- holding the board still ----------------------------------------------------------------
# Nothing may rattle once the corner screws are in (owner, 2026-10-24), and a
# print or a board is never exactly its drawing, so the board is held by
# parts made to be crushed a little rather than by a nominal fit:
#  * three pads on the standoff's end, CRUSH_Z proud, press the board down
#    onto the post under H1 as the screws pull the halves together;
#  * ribs on the long walls and stops at the two ends, wedge-tipped, reach
#    CRUSH_XY past the board's edge, so it goes in with a push and the tips
#    give.  All of them stand on the floor and stop CRUSH_TOP_GAP under the
#    board's top, under the joystick sockets that overhang its north edge.
CRUSH_Z = 0.3
CRUSH_XY = 0.1
CRUSH_TOP_GAP = 0.3
PAD_R, PAD_AT = 0.5, 2.1               # on H1's copper ring, between the pin and its edge
RIB_W = 1.6                            # along the wall, at the wall
STOP_W = 2.0
TIP_MM = 0.9                           # how much of each tip is thin by design
# where each goes clear of the openings: the SD card's notch (south, x 23-53),
# the reset button's hole (south, x 89-97), the headphone hole (east, y 23-31)
RIBS_N = (8.0, 50.0, 92.0)             # x along the north wall
RIBS_S = (8.0, 62.0, 82.0)             # x along the south wall
STOPS_W = (14.0, 41.0)                 # y along the west end
STOPS_E = (12.0, 42.0)                 # y along the east end

TIP_Z = Z_PCB_BOT + 0.6                # the tip's top: lower than the rest, a lead-in

def wedge(base_pts, tip_pts, z0, z1):
    """A prism from a wide base, z0 to z1, to a line of tip, z0 to TIP_Z: its
    top slopes down to the tip, so the board's edge rides in over it."""
    (bx0, bx1, by0, by1), (tx0, tx1, ty0, ty1) = base_pts, tip_pts
    return mf.Manifold.batch_hull([box(bx0, bx1, by0, by1, z0, z1), box(tx0, tx1, ty0, ty1, z0, TIP_Z)])

def locators():
    z0, z1 = FLOOR - 0.01, Z_BT - CRUSH_TOP_GAP
    out = []
    for x in RIBS_N:
        out.append(wedge((x - RIB_W / 2, x + RIB_W / 2, Y0 - 0.5, Y0), (x - 0.005, x + 0.005, CRUSH_XY - 0.01, CRUSH_XY), z0, z1))
    for x in RIBS_S:
        out.append(wedge((x - RIB_W / 2, x + RIB_W / 2, Y1, Y1 + 0.5), (x - 0.005, x + 0.005, BH - CRUSH_XY, BH - CRUSH_XY + 0.01), z0, z1))
    # the end stops: a solid block out from the end wall, wedge-tipped like the ribs
    for y in STOPS_W:
        out.append(box(X0 - 0.5, -1.0, y - STOP_W / 2, y + STOP_W / 2, z0, z1))
        out.append(wedge((-1.01, -1.0, y - STOP_W / 2, y + STOP_W / 2), (CRUSH_XY - 0.01, CRUSH_XY, y - 0.005, y + 0.005), z0, z1))
    for y in STOPS_E:
        out.append(box(BW + 1.0, X1 + 0.5, y - STOP_W / 2, y + STOP_W / 2, z0, z1))
        out.append(wedge((BW + 1.0, BW + 1.01, y - STOP_W / 2, y + STOP_W / 2), (BW - CRUSH_XY, BW - CRUSH_XY + 0.01, y - 0.005, y + 0.005), z0, z1))
    return union(out)

def crush_tips():
    """The last TIP_MM of each rib and stop: thin on purpose, so it can give.
    The thin-material check leaves these out, and nothing else."""
    z0, z1, t = FLOOR - 0.1, Z_BT, TIP_MM
    out = [box(x - 1, x + 1, CRUSH_XY - t, CRUSH_XY + 0.1, z0, z1) for x in RIBS_N]
    out += [box(x - 1, x + 1, BH - CRUSH_XY - 0.1, BH - CRUSH_XY + t, z0, z1) for x in RIBS_S]
    out += [box(CRUSH_XY - t, CRUSH_XY + 0.1, y - 1.2, y + 1.2, z0, z1) for y in STOPS_W]
    out += [box(BW - CRUSH_XY - 0.1, BW - CRUSH_XY + t, y - 1.2, y + 1.2, z0, z1) for y in STOPS_E]
    return union(out) ^ locators()

def crush_pads():
    hx, hy = H1_AT
    return union([cyl_z(hx + PAD_AT * math.cos(math.radians(a)), hy + PAD_AT * math.sin(math.radians(a)),
                        PAD_R, Z_BT - CRUSH_Z, Z_BT + 0.01, 24) for a in (90, 210, 330)])

def corner_post(x, y, z0, z1):
    """A corner screw's boss joined to its corner: the round boss and a block
    out to both walls (a free-standing boss stood 0.1 mm off them)."""
    xa = X0 - 0.5 if x < 0 else X1 + 0.5
    ya = Y0 - 0.5 if y < BH / 2 else Y1 + 0.5
    return (cyl_z(x, y, BOSS_R, z0, z1) + box(xa, x, ya, y, z0, z1)) ^ outline(0.5, -1, 50)

def corner_foot(x, y):
    """Square, filling its corner, so it meets the walls square (a round one
    meets them at a slant and leaves knife edges)."""
    r = CORNER_FOOT[0]
    xa = X0 - 0.5 if x < 0 else X1 + 0.5
    ya = Y0 - 0.5 if y < BH / 2 else Y1 + 0.5
    return box(xa, x + (r if x < 0 else -r), ya, y + (r if y < BH / 2 else -r),
               FLOOR - 0.01, CORNER_FOOT[1]) ^ inside(-1, 50)

# --- the openings -------------------------------------------------------------------
HEADPHONE_R = 4.25               # the moulding of most 3.5 mm plugs (8.5 mm) passes
RESET_R = 3.5                    # a fingertip's worth, at the plunger
SD_OPEN = g.OPENS[0]             # the thin case's SD card opening, as it is
HDMI_PLUG = (20.0, 10.0)         # the HDMI plug's moulding, w x h (the thin case allows 21 x 11)
HDMI_ZC = ZM + 4.9               # the socket's middle
HDMI_Z = (HDMI_ZC - HDMI_PLUG[1] / 2 - WIN_M, HDMI_ZC + HDMI_PLUG[1] / 2 + WIN_M)
# The keyboard: a micro-USB (or a USB-C) plug into the Pico.  The window fits
# the plug's moulding, which has to come into the wall for the plug to seat
# (the socket is 3 mm inside the outside).
KEY_PLUG = (11.0, 7.0)           # w x h: micro-USB and slim USB-C mouldings
KEY_ZC = ZM + 2.4                # the Pico's socket's middle
KEY_W = KEY_PLUG[0] + 2 * WIN_M
KEY_Z = (KEY_ZC - KEY_PLUG[1] / 2 - WIN_M, KEY_ZC + KEY_PLUG[1] / 2 + WIN_M)
USB_C_Z = ZM + 1.6 + 1.65

def cutters():
    """The openings, through both halves at once."""
    out = []
    for x in DIN_X:              # round, through the north side
        out.append(cyl_y(x, Z_BT + DIN_Z, DIN_D / 2, Y0 - W_T - 2, Y0 + 1))
    out.append(g.window_n(NANO_X, HDMI_PLUG[0] + 2 * WIN_M, HDMI_Z[0], HDMI_Z[1], 1.0))
    out.append(g.window_s(PICO_X, KEY_W, KEY_Z[0], KEY_Z[1], 1.0))
    w, h = g.USB_C_WIN
    out.append(g.window_s(NANO_X, w, USB_C_Z - h / 2, USB_C_Z + h / 2, h / 2))
    x0, x1, _, _ = SD_OPEN
    out.append(g.window_s((x0 + x1) / 2, x1 - x0, g.SD_NOTCH_Z, Z_TOP + 5, OPEN_R))
    out.append(cyl_y(SW_X, Z_BT + SW_Z, RESET_R, Y1 - 1, Y1 + W_T + 2))
    out.append(cyl_x(JACK_Y, Z_BT + JACK_Z, HEADPHONE_R, X1 - 1, X1 + W_T + 2))
    return union(out)

# vents: the thin case's slots over the Tang Nano's FPGA, in the top only (the
# floor is solid), as far south as the power icon lets them come
TOP_VENTS = [v for v in g.TOP_VENTS if v[2] <= 28.0]

# --- the icons ------------------------------------------------------------------------
# Sunk into the top by each connection.  The top half prints top down, so they
# are recesses in its first layers, and a first layer squashed wide (the
# "elephant's foot") closes fine ones: so every stroke is 1.2 mm wide or more,
# every gap between strokes 1 mm or more (main() checks both), and they go
# ICON_D deep.  Drawn in a frame of their own, in mm: u east, v NORTH, so they
# read upright with the joystick side away from you.
ICON_D = 0.8
STROKE = 1.3
ICON_MIN_STROKE, ICON_MIN_GAP = 1.2, 1.0
CS = mf.CrossSection

def dot(u, v, r):
    return CS.circle(r, 32).translate([u, v])

def line(pts, w=STROKE):
    """A stroke along a polyline, round at its ends and corners."""
    segs = [CS.batch_hull([dot(*a, w / 2), dot(*b, w / 2)]) for a, b in zip(pts, pts[1:])]
    return CS.batch_boolean(segs, mf.OpType.Add) if len(segs) > 1 else segs[0]

def poly(pts):
    area = sum(u0 * v1 - u1 * v0 for (u0, v0), (u1, v1) in zip(pts, pts[1:] + pts[:1]))
    return CS([pts if area > 0 else pts[::-1]])       # (a clockwise outline is empty)

def outline2(pts, w=STROKE):
    """A closed outline drawn as a stroke."""
    p = poly(pts)
    return p.offset(w / 2, mf.JoinType.Round) - p.offset(-w / 2, mf.JoinType.Round)

def rrect(u0, u1, v0, v1, r):
    return CS.square([u1 - u0 - 2 * r, v1 - v0 - 2 * r]).translate([u0 + r, v0 + r]).offset(r, mf.JoinType.Round)

def union2(parts):
    return CS.batch_boolean(parts, mf.OpType.Add)

def icon_keyboard():
    """An outline, three keys and a space bar."""
    p = [rrect(-7.0, 7.0, -4.5, 4.5, 1.2) - rrect(-5.7, 5.7, -3.2, 3.2, 0.4)]
    for u in (-3.4, 0.0, 3.4):
        p.append(rrect(u - 0.9, u + 0.9, 0.6, 2.0, 0.6))
    p.append(rrect(-3.5, 3.5, -1.95, -0.65, 0.6))
    return union2(p)

def icon_joystick(letter):
    """A base, the stick and its ball, and the port's letter, R or L."""
    p = [rrect(-4.2, 4.2, -4.8, -2.4, 0.6), line([(0.0, -2.4), (0.0, 1.4)], 1.3),
         dot(0.0, 3.0, 1.8)]
    lu, lv, lh = 6.0, -4.8, 6.0           # the letter: 6 mm high, east of the stick
    if letter == "R":
        p.append(line([(lu, lv), (lu, lv + lh), (lu + 2.2, lv + lh), (lu + 3.4, lv + lh - 1.2),
                       (lu + 3.4, lv + lh - 2.0), (lu + 2.2, lv + lh - 3.2), (lu, lv + lh - 3.2)], 1.2))
        p.append(line([(lu + 2.4, lv + lh - 3.2), (lu + 3.6, lv)], 1.2))
    else:
        p.append(line([(lu, lv + lh), (lu, lv), (lu + 3.2, lv)], 1.2))
    return union2(p)

def icon_hdmi():
    """The socket's face: wide at the top, its lower corners cut in."""
    shape = [(-6.0, 2.3), (6.0, 2.3), (6.0, 0.4), (4.2, -2.3), (-4.2, -2.3), (-6.0, 0.4)]
    return outline2(shape)

def icon_sd():
    """A card with its corner cut, and two contacts."""
    card = [(-4.5, -5.25), (4.5, -5.25), (4.5, 3.0), (2.25, 5.25), (-4.5, 5.25)]
    p = [outline2(card, 1.2)]
    for u in (-1.4, 1.4):
        p.append(line([(u, 0.8), (u, 2.4)], 1.2))
    return union2(p)

def icon_power():
    """The power symbol: a ring open at the top, a bar down into it."""
    r, a = 3.8, math.radians(50)
    ring_ = CS.circle(r + STROKE / 2, 64) - CS.circle(r - STROKE / 2, 64)
    ring_ -= poly([(0, 0), (-8 * math.sin(a), 8 * math.cos(a)), (8 * math.sin(a), 8 * math.cos(a))])
    caps = [dot(r * math.sin(s * a), r * math.cos(s * a), STROKE / 2) for s in (-1, 1)]
    return union2([ring_] + caps + [line([(0.0, 0.3), (0.0, 5.4)])])

def icon_sound():
    """A speaker, and two waves coming off it."""
    cone = poly([(-4.2, -1.5), (-2.6, -1.5), (0.0, -3.6), (0.0, 3.6), (-2.6, 1.5), (-4.2, 1.5)])
    p = [cone.offset(-0.65, mf.JoinType.Round).offset(0.65, mf.JoinType.Round)]   # no sharp tips
    a = math.radians(45)
    for r in (2.4, 4.6):
        arc = CS.circle(r + 0.6, 64) - CS.circle(r - 0.6, 64)
        arc ^= poly([(0, 0), (8 * math.cos(a), -8 * math.sin(a)), (8, 0), (8 * math.cos(a), 8 * math.sin(a))])
        p.append(arc)
        p += [dot(r * math.cos(a), s_ * r * math.sin(a), 0.6) for s_ in (-1, 1)]   # round ends
    return union2(p)

# where each sits: (name, drawing, centre x, centre y) in PCB coordinates
ICONS = [("HDMI", icon_hdmi(), NANO_X, 6.0),
         ("joystick R (J1)", icon_joystick("R"), DIN_X[0] - 1.5, 7.0),
         ("joystick L (J2)", icon_joystick("L"), DIN_X[1] - 1.5, 7.0),
         ("keyboard", icon_keyboard(), PICO_X, 49.5),
         ("power", icon_power(), NANO_X, 35.2),
         ("SD card", icon_sd(), SD_OPEN[1] + 6.5, 49.0),
         ("sound", icon_sound(), BW + 1.5, JACK_Y)]     # over the headphone jack

def icon_solid(cs, x, y):
    return cs.extrude(ICON_D + 1.0).translate([x, -y, Z_TOP - ICON_D])

def icons():
    return union([icon_solid(cs, x, y) for _, cs, x, y in ICONS])

def icon_print_ok(cs):
    """(narrowest stroke kept, narrowest gap kept): a stroke under
    ICON_MIN_STROKE is lost when the drawing is shrunk by half of it and grown
    back; a gap under ICON_MIN_GAP closes when it is grown by half of it and
    shrunk back."""
    a = cs.area()
    w = ICON_MIN_STROKE / 2 - 0.01
    opened = cs.offset(-w, mf.JoinType.Round).offset(w, mf.JoinType.Round)
    gq = ICON_MIN_GAP / 2 - 0.01
    closed = cs.offset(gq, mf.JoinType.Round).offset(-gq, mf.JoinType.Round)
    return opened.area() / a, closed.area() / a

# --- the bottom half --------------------------------------------------------------------
def make_base():
    b = shell(0, Z_SPLIT) - inside(FLOOR, Z_SPLIT + 1)
    b += lip()
    b += g.supports_solid()
    hx, hy = H1_AT
    b += cyl_z(hx, hy, BOSS_R, FLOOR - 0.01, Z_PCB_BOT)      # the post the board is held on
    b += locators()
    for x, y in CORNERS:
        b += corner_post(x, y, FLOOR - 0.01, Z_SPLIT)
        b += corner_foot(x, y)
    for x, y in CORNERS:
        b -= cyl_z(x, y, SCREW_CLR, -1, Z_SPLIT + 1)
        b -= cyl_z(x, y, HEAD_R, -1, HEAD_DEPTH)
    b -= cutters()
    return b

# --- the board's standoff, braced ---------------------------------------------------------
# The standoff onto H1 hangs 22 mm from the top and prints upside down, a
# pillar standing on the bed, so on its own it snapped off across its layers.
# It holds the board down on the post under H1 (there is no screw there), with
# a pin on its end in H1's hole.
# It is braced where the board leaves room: thicker above the Tang Nano's header, a wide
# cone at its root above the Tang Nano, and three fins -- east, north and
# south; the Nano is under the west side -- running down it from the top.
# Each is widest at the top, so it prints without support.  main() checks
# that all of it stays BRACE_CLR clear of everything on the board.
STAND_R2 = 3.0                       # the standoff above the Tang Nano's
STAND_R2_Z = Z_BT + g.FEMALE_H + 0.7 #   header (8.5 mm), 1.3 mm west of it
BRACE_R = 6.0                        # the root cone's radius at the top
BRACE_Z = Z_BT + MODULE_Z + 1.6 + NANO_PARTS + 0.6   # ... down to over the Nano's parts
FIN_T = 1.6                          # four lines of a 0.4 mm nozzle
FINS = [(0, 8.0, Z_BT + 9.0 + 1.2),            # east, over C4 (9 mm tall)
        (90, 5.0, Z_BT + 9.0 + 1.2),           # north, short of the joystick socket
        (-90, 8.0, Z_BT + 9.0 + 1.2)]          # south, short of the SD card's opening
BRACE_CLR = 0.5

def stand_brace():
    hx, hy = H1_AT
    out = [cyl_z(hx, hy, STAND_R2, STAND_R2_Z, Z_CEIL + 0.01),
           cone_z(hx, hy, STAND_R2, BRACE_R, BRACE_Z, Z_CEIL + 0.01)]
    for ang, length, z0 in FINS:
        r0 = STAND_R2 - 0.5
        root = box(0, 0.01, -FIN_T / 2, FIN_T / 2, z0, Z_CEIL + 0.01)
        tip = box(0, r0 + length, -FIN_T / 2, FIN_T / 2, Z_CEIL - 0.01, Z_CEIL + 0.01)
        fin = mf.Manifold.batch_hull([root.translate([r0, 0, 0]), tip])
        out.append(fin.rotate([0, 0, ang]).translate([hx, -hy, 0]))
    return union(out)

# --- the top half -------------------------------------------------------------------------
def make_lid():
    l = shell(Z_SPLIT, Z_TOP) - inside(Z_SPLIT - 1, Z_CEIL)
    l -= lip_room()
    hx, hy = H1_AT
    l += cyl_z(hx, hy, STAND_R, Z_BT, Z_CEIL + 0.01)
    l += stand_brace()
    l += cyl_z(hx, hy, PIN_R, Z_BT - PIN_L, Z_BT + 0.01)    # the pin into H1's hole
    l += crush_pads()
    for x, y in CORNERS:
        l += corner_post(x, y, Z_SPLIT, Z_CEIL + 0.01) - lip_room()
        l -= cyl_z(x, y, PILOT_R, Z_SPLIT - 1, Z_SPLIT + CORNER_PILOT)
    l -= cutters()
    x0, x1, y0, y1 = SD_OPEN
    l -= rbox(x0, x1, y0, y1, Z_CEIL - 1, Z_TOP + 1, OPEN_R)
    for vx0, vx1, y in TOP_VENTS:
        l -= rbox(vx0, vx1, y - VENT_W / 2, y + VENT_W / 2, Z_CEIL - 1, Z_TOP + 1, VENT_W / 2)
    l -= icons()
    return l

# --- what each plug, and a finger, needs ------------------------------------------------------
def plug_paths():
    far = 25
    out = []
    for x in DIN_X:
        out.append(("DIN plug at x=%.0f" % x, cyl_y(x, Z_BT + DIN_Z, 7.0, -0.6, -far)))
    w, h = HDMI_PLUG
    out.append(("HDMI plug", box(NANO_X - w / 2, NANO_X + w / 2, -1.0, -far, HDMI_ZC - h / 2, HDMI_ZC + h / 2)))
    w, h = KEY_PLUG
    out.append(("keyboard plug", box(PICO_X - w / 2, PICO_X + w / 2, BH + 0.3, BH + far,
                                     KEY_ZC - h / 2, KEY_ZC + h / 2)))
    # the headphone plug's sleeve into the barrel, and its moulding (8 mm) up to it
    out.append(("headphone plug", cyl_x(JACK_Y, Z_BT + JACK_Z, 2.9, BW + 3.4, BW + far)
                + cyl_x(JACK_Y, Z_BT + JACK_Z, 4.0, BW + 3.6, BW + far)))
    zc = USB_C_Z
    plug = (box(NANO_X - 2.8, NANO_X + 2.8, BH + 1.0, BH + far, zc - 3.4, zc + 3.4)
            + cyl_y(NANO_X - 2.8, zc, 3.4, BH + 1.0, BH + far)
            + cyl_y(NANO_X + 2.8, zc, 3.4, BH + 1.0, BH + far))
    out.append(("USB-C plug", plug))
    out.append(("finger at the SD card", cyl_z(NANO_X, BH + 3.0, 7.5, ZM - 4.0, Z_TOP + 10)))
    out.append(("fingertip at reset", cyl_y(SW_X, Z_BT + SW_Z, 3.0, Y1 - 0.5, BH + far)))
    return out

# --- pictures -------------------------------------------------------------------------------------
def top_map(path):
    """From above, to scale: the board, the openings, the vents, the icons,
    the screws."""
    S, M = 5.0, 40
    ox0, ox1, oy0, oy1 = X0 - W_T, X1 + W_T, Y0 - W_T, Y1 + W_T
    W, H = int((ox1 - ox0) * S + 2 * M + 300), int((oy1 - oy0) * S + 2 * M + 40)
    X = lambda x: M + (x - ox0) * S
    Y = lambda y: M + 30 + (y - oy0) * S
    o = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" '
         'font-family="Fira Sans, sans-serif">' % (W, H, W, H),
         '<rect width="100%%" height="100%%" fill="#fffaf0"/>',
         '<text x="%d" y="34" font-weight="900" font-size="20" fill="#1c1a17">The tall case from '
         'above, to scale (%.1f x %.1f x %.1f mm)</text>' % (M, ox1 - ox0, oy1 - oy0, Z_TOP)]
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#cecbc4" stroke="#1c1a17" '
             'stroke-width="1.5"/>' % (X(ox0), Y(oy0), (ox1 - ox0) * S, (oy1 - oy0) * S, (R_IN + W_T) * S))
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="none" stroke="#2f8a4a" '
             'stroke-width="2" stroke-dasharray="7 4"/>' % (X(0), Y(0), BW * S, BH * S))
    x0, x1, y0, y1 = SD_OPEN
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#2b2b2e"/>'
             % (X(x0), Y(y0), (x1 - x0) * S, (min(y1, oy1) - y0) * S, OPEN_R * S))
    for vx0, vx1, y in TOP_VENTS:
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#2b2b2e"/>'
                 % (X(vx0), Y(y - VENT_W / 2), (vx1 - vx0) * S, VENT_W * S, VENT_W / 2 * S))
    for name, cs, cx, cy in ICONS:          # one path an icon, so its holes stay holes
        d = " ".join("M" + " L".join("%.1f,%.1f" % (X(cx + u), Y(cy - v)) for u, v in pts) + " Z"
                     for pts in cs.to_polygons())
        o.append('<path d="%s" fill="#5b554a" fill-rule="evenodd"/>' % d)
    for x, y in CORNERS:
        o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="none" stroke="#c9a227" stroke-width="2.5"/>'
                 % (X(x), Y(y), 2.8 * S))
    lab = [(Y(-2), "north: joysticks J1 (right) and J2 (left), HDMI"),
           (Y(JACK_Y), "east, the label end: headphones"),
           (Y(JACK_Y) + 20, "gold: the four corner screws"),
           (Y(Y1) + 10, "south: keyboard, power, SD card, reset")]
    for y, t in lab:
        o.append('<text x="%.1f" y="%.1f" font-size="15" fill="#1c1a17">%s</text>' % (X(ox1) + 14, y, t))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))

# --- thin parts -----------------------------------------------------------------------------------
# A half is sliced into 0.2 mm cubes, and each cube's thickness is the
# shortest run of solid through it along x, y or z.  A wall reads its own
# thickness; the rims of round faces read thin too (a chord near a tangent is
# short), which is why the check allows a little.
VOX = 0.2
THIN_MM = 0.85                   # two lines of a 0.4 mm nozzle
THIN_ALLOW = 25.0                # mm3 a half: round faces' rims

def _voxels(m, v=VOX):
    from PIL import Image, ImageDraw
    x0, y0, z0, x1, y1, z1 = m.bounding_box()
    nx, ny = int((x1 - x0) / v) + 3, int((y1 - y0) / v) + 3
    zs = np.arange(z0 + v / 2, z1, v)
    grid = np.zeros((len(zs), ny, nx), bool)
    for k, z in enumerate(zs):
        acc = np.zeros((ny, nx), bool)
        for poly in m.slice(z).to_polygons():
            if len(poly) >= 3:
                im = Image.new("1", (nx, ny), 0)
                ImageDraw.Draw(im).polygon([((p[0] - x0) / v + 1, (p[1] - y0) / v + 1) for p in poly], fill=1)
                acc ^= np.array(im, bool)
        grid[k] = acc
    return grid

def _runs(a, axis):
    b = np.moveaxis(a, axis, -1)
    sh = b.shape
    flat = np.concatenate([b.reshape(-1, sh[-1]), np.zeros((b.size // sh[-1], 1), bool)], axis=1).ravel()
    rid = np.cumsum(flat & ~np.concatenate([[False], flat[:-1]])) * flat
    out = (np.bincount(rid)[rid] * flat).reshape(-1, sh[-1] + 1)[:, :-1].reshape(sh)
    return np.moveaxis(out, -1, axis)

def thin_volume(m, limit=THIN_MM, v=VOX):
    """mm3 of m thinner than limit."""
    g = _voxels(m, v)
    t = np.minimum(np.minimum(_runs(g, 0), _runs(g, 1)), _runs(g, 2)) * v
    return float((g & (t < limit - 1e-6)).sum()) * v ** 3

def openings():
    """(name, bottom, top) of each opening in a wall, for the seam check."""
    zj = Z_BT + DIN_Z
    return [("joystick holes", zj - DIN_D / 2, zj + DIN_D / 2), ("HDMI window",) + HDMI_Z,
            ("keyboard window",) + KEY_Z, ("headphone hole", Z_BT + JACK_Z - HEADPHONE_R, Z_BT + JACK_Z + HEADPHONE_R),
            ("reset hole", Z_BT + SW_Z - RESET_R, Z_BT + SW_Z + RESET_R)]

# --- the checks ---------------------------------------------------------------------------------
fails = 0
def check(ok, what):
    global fails
    print(("  ok   " if ok else "  FAIL ") + what)
    if not ok:
        fails += 1

def main():
    base, lid, board = make_base(), make_lid(), g.board_model()
    board -= cyl_z(H1_AT[0], H1_AT[1], H1_HOLE_R, Z_PCB_BOT - 1, Z_BT + 1)     # H1 is a hole
    whole = base + lid

    print("checks")
    check(base.status() == mf.Error.NoError and lid.status() == mf.Error.NoError,
          "both halves are closed, manifold solids")
    bb, lb = base.bounding_box(), lid.bounding_box()
    size = (max(bb[3], lb[3]) - min(bb[0], lb[0]), max(bb[4], lb[4]) - min(bb[1], lb[1]), lb[5])
    check(abs(size[0] - CASE_L) < 0.01 and abs(size[1] - CASE_W) < 0.01 and abs(size[2] - Z_TOP) < 0.01,
          "outside %.2f x %.2f x %.2f mm" % size)
    check((base ^ lid).volume() < 1e-3, "the halves do not overlap")
    nb_, nl_ = len(base.decompose()), len(lid.decompose())
    check(nb_ == 1 and nl_ == 1, "each half is one piece (%d and %d)" % (nb_, nl_))
    lp = lip() - cutters()
    free = (ring(0.0, LIP_T + LIP_CLR, Z_SPLIT, Z_SPLIT + LIP_H + LIP_TOP) - ring(0.0, LIP_T, Z_SPLIT - 1, Z_SPLIT + LIP_H)) - cutters()
    check((lp ^ base).volume() > 0.99 * lp.volume() and (free ^ lid).volume() < 1e-3 and (free ^ base).volume() < 1e-3,
          "the joint: a %.1f mm lip on the bottom half, %.1f mm high, in the top half's skirt "
          "(%.2f mm thick) with %.2f mm round it" % (LIP_T, LIP_H, W_T - LIP_T - LIP_CLR, LIP_CLR))
    seam = (Z_SPLIT, Z_SPLIT + LIP_H + LIP_TOP)
    for name, z0, z1 in openings():
        crossed = z0 < seam[0] and z1 > seam[1]
        clear = min(abs(z0 - seam[1]), abs(seam[0] - z1)) if z0 >= seam[1] or z1 <= seam[0] else 0
        round_ok = not name.endswith("holes") or min(Z_SPLIT - z0, z1 - Z_SPLIT) > (z1 - z0) / 4
        check((crossed and round_ok) or clear >= 2.0,
              "the seam at %.1f %s the %s (%.1f-%.1f)" % (Z_SPLIT, "crosses" if crossed else
                                                          "is %.1f mm from" % clear, name, z0, z1))
    for name, m in (("bottom", base - crush_tips()), ("top", lid)):
        tv = thin_volume(m)
        check(tv <= THIN_ALLOW, "the %s half: %.1f mm3 thinner than %.2f mm (round faces' rims, not the crush tips; %.0f allowed)"
              % (name, tv, THIN_MM, THIN_ALLOW))
    locs, pads = locators(), crush_pads()
    check(((base - locs) ^ board).volume() < 1e-3, "nothing on the board touches the bottom half")
    check(((lid - pads) ^ board).volume() < 1e-3, "nothing on the board touches the top half")
    # what is made to touch it touches only the board itself, CRUSH_* into it
    slab = box(0, BW, 0, BH, Z_PCB_BOT, Z_BT) - cyl_z(H1_AT[0], H1_AT[1], H1_HOLE_R, 0, 20)
    parts_only = board - slab
    for what, m, n, into in (("wall ribs and end stops", locs, len(RIBS_N + RIBS_S + STOPS_W + STOPS_E), CRUSH_XY),
                             ("standoff's crush pads", pads, 3, CRUSH_Z)):
        hits = [c for c in m.decompose() if (c ^ slab).volume() > 1e-4]
        check(len(hits) == n and (m ^ parts_only).volume() < 1e-6,
              "the %s: %d, each %.1f mm into the board itself and clear of its parts" % (what, len(hits), into))
    din, hdmi = Z_BT + DIN_TOP, ZM + NANO_TOP
    check(Z_CEIL - max(din, hdmi) >= 1.0,
          "everything is inside: %.1f mm over the joystick sockets, %.1f over the HDMI socket"
          % (Z_CEIL - din, Z_CEIL - hdmi))
    # covered: the top is solid over the sockets that came up through the thin case's
    for name, (x0, x1, y0, y1) in (("joystick sockets", (DIN_X[0] - 10.5, DIN_X[1] + 10.5, -0.4, 18.9)),
                                   ("HDMI socket", (NANO_X - 7.5, NANO_X + 7.5, -0.9, g.HDMI_DEPTH))):
        col = box(x0, x1, y0, y1, Z_CEIL + 0.05, Z_TOP - ICON_D - 0.05)
        top = (col ^ lid).volume()
        check(top > 0.98 * col.volume(), "the top is closed over the %s" % name)
    for name, path in plug_paths():
        check((whole ^ path).volume() < 1e-3, "the %s has a clear way in" % name)
    d, where = g.worst_gap(g.support_points(g.BARS, g.SUPPORTS))
    check(d <= g.GAP_MAX, "under the board: %d ledge and rib segments and %d posts, no patch more "
          "than %.1f mm from a support" % (len(g.BARS), len(g.SUPPORTS), d))
    touch = lambda m: (m ^ box(-5, BW + 5, -5, BH + 5, Z_PCB_BOT - 0.05, Z_BT + 0.05)).volume()
    check(touch(base) > 5 and touch(lid) > 0.5, "the bottom half carries the board and the top's standoff meets it")
    hx, hy = H1_AT
    ring_ = cyl_z(hx, hy, STAND_R + 0.01, Z_BT - 0.01, Z_BT + 0.05) - cyl_z(hx, hy, H1_HOLE_R + 0.2, Z_BT - 1, Z_BT + 1)
    check((ring_ ^ lid).volume() > 0.1, "the standoff lands on the board's pad round H1")
    pin = cyl_z(hx, hy, PIN_R + 0.15, Z_BT - PIN_L - 0.01, Z_BT - 0.01)
    check((pin ^ board).volume() < 1e-6 and (pin ^ lid).volume() > 0.9 * math.pi * PIN_R ** 2 * PIN_L,
          "the standoff's pin, %.1f mm, %.1f mm into H1's %.1f mm hole, %.2f mm clear"
          % (2 * PIN_R, PIN_L, 2 * H1_HOLE_R, H1_HOLE_R - PIN_R))
    post = cyl_z(hx, hy, BOSS_R - 0.2, Z_PCB_BOT - 0.05, Z_PCB_BOT - 0.01)
    check((post ^ base).volume() > 0.9 * post.volume(), "the post under H1 carries the board where the standoff presses")
    brace = stand_brace()
    near = max((brace ^ board.translate(d)).volume() for d in
               ([BRACE_CLR, 0, 0], [-BRACE_CLR, 0, 0], [0, BRACE_CLR, 0], [0, -BRACE_CLR, 0],
                [0, 0, BRACE_CLR], [0, 0, 0]))
    check(near < 1e-6, "the standoff's brace (cone %.0f mm, fins %.1f mm) %.1f mm clear of the board's parts"
          % (2 * BRACE_R, FIN_T, BRACE_CLR))
    screws = [(c, CORNER_SCREW, Z_SPLIT, CORNER_PILOT, "corner %d's" % (k + 1)) for k, c in enumerate(CORNERS)]
    for (x, y), length, z_in, pilot, name in screws:
        head = cyl_z(x, y, 2.8, 0.0, SHANK_Z0)
        shank = cyl_z(x, y, 1.2, SHANK_Z0, SHANK_Z0 + length)
        bite = SHANK_Z0 + length - z_in
        check((head ^ whole).volume() < 1e-3 and (shank ^ whole).volume() < 1e-3
              and 5.0 <= bite <= pilot - 0.5,
              "%s M3 x %.0f: head under the bottom, %.1f mm into the top's pilot (%.0f deep)"
              % (name, length, bite, pilot))
    for x, y in CORNERS:
        meet = cyl_z(x, y, BOSS_R - 0.1, Z_SPLIT - 0.05, Z_SPLIT + 0.05) - cyl_z(x, y, PILOT_R + 0.5, 0, 40)
        clear = math.hypot(max(0 - x, 0, x - BW), max(0 - y, 0, y - BH)) - BOSS_R
        check((meet ^ base).volume() > 0.5 and (meet ^ lid).volume() > 0.5 and clear >= 0.9,
              "the corner boss at (%.1f, %.1f) meets its other half, %.1f mm clear of the board"
              % (x, y, clear))
    check(len(TOP_VENTS) >= 4, "%d vent slots in the top over the Tang Nano's FPGA" % len(TOP_VENTS))
    # the icons: each wholly sunk into the top, in no opening, and printable
    opens = cutters() + rbox(SD_OPEN[0], SD_OPEN[1], SD_OPEN[2], SD_OPEN[3], 0, 40, OPEN_R)
    for vx0, vx1, y in TOP_VENTS:
        opens += rbox(vx0, vx1, y - VENT_W / 2, y + VENT_W / 2, 0, 40, VENT_W / 2)
    for name, cs, x, y in ICONS:
        sol = icon_solid(cs, x, y) ^ box(-50, 200, -50, 120, Z_TOP - ICON_D, Z_TOP)
        cut = sol.volume() - (sol ^ lid).volume()
        clear = (icon_solid(cs.offset(1.0, mf.JoinType.Round), x, y) ^ opens).volume()
        kept, shut = icon_print_ok(cs)
        b_ = cs.bounds()
        check(cut > 0.98 * sol.volume() and clear < 1e-6 and kept > 0.97 and shut < 1.03,
              "the %s icon, %.0f x %.0f mm, %.1f mm deep, 1 mm clear of every opening, strokes "
              ">= %.1f mm and gaps >= %.1f mm (%.2f %.2f)" % (name, b_[2] - b_[0], b_[3] - b_[1], ICON_D,
                                                             ICON_MIN_STROKE, ICON_MIN_GAP, kept, shut))
    for i, (n1, c1, x1, y1) in enumerate(ICONS):
        for n2, c2, x2, y2 in ICONS[i + 1:]:
            a = c1.offset(1.0, mf.JoinType.Round).translate([x1, -y1])
            b = c2.offset(1.0, mf.JoinType.Round).translate([x2, -y2])
            check((a ^ b).area() < 1e-6, "the %s and %s icons 2 mm apart or more" % (n1, n2))
    check(CEIL - ICON_D >= 1.0, "%.1f mm of top left under the icons" % (CEIL - ICON_D))
    under = box(X0, X1, Y0, Y1, 0.0, FLOOR)
    for x, y in CORNERS:
        under -= cyl_z(x, y, HEAD_R + 0.01, -1, 5)
    check((under ^ base).volume() > 0.999 * under.volume(), "the floor is solid, but for the screws")

    if fails:
        print("FAILS %d -- nothing written" % fails)
        return fails
    nb = g.write_stl(base, os.path.join(HERE, "tall_case_base.stl"), HEADER)
    lid_print = lid.rotate([180, 0, 0])
    lid_print = lid_print.translate([0, 0, -lid_print.bounding_box()[2]])
    nl = g.write_stl(lid_print, os.path.join(HERE, "tall_case_lid.stl"), HEADER)
    print("tall_case_base.stl  %6d triangles  %.1f x %.1f x %.1f mm" % (nb, bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2]))
    print("tall_case_lid.stl   %6d triangles  %.1f x %.1f x %.1f mm" % (nl, lb[3] - lb[0], lb[4] - lb[1], lb[5] - lb[2]))
    print("closed: %.2f x %.2f x %.2f mm; four M3 x %.0f in the corners, from underneath; "
          "no screw at H1" % (size + (CORNER_SCREW,)))

    base_c, top_c, green = (84, 84, 88), (200, 200, 202), (40, 150, 70)
    top_map(os.path.join(HERE, "tall_preview_top.svg"))
    g.svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0))],
               os.path.join(HERE, "tall_preview_closed.svg"), az=-150, el=35,
               title="The tall case, closed, from the label end: the joystick side")
    g.svg_view([(base, base_c, (0, 0, 0)), (lid, top_c, (0, 0, 0))],
               os.path.join(HERE, "tall_preview_south.svg"), az=-20, el=40,
               title="From the south: keyboard, power and the SD card's opening, reset")
    g.svg_view([(base, (232, 222, 196), (0, 0, 0)), (board, green, (0, 0, 0))],
               os.path.join(HERE, "tall_preview_base.svg"), az=-150, el=40,
               title="The bottom half with the board in it, and its four corner bosses")
    print("FAILS", fails)
    return fails

if __name__ == "__main__":
    sys.exit(1 if main() else 0)
