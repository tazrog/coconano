#!/usr/bin/env python3
"""The TALL case for the CoCo Nano board: two halves that cover everything
on it, held together by four screws.  (The thin case, the thickness of a Program Pak, is
gen_case.py's; this one shares its board model, supports and checks.)

    python3 hardware/case/gen_tall_case.py      # writes the STLs and previews

Writes, next to this file:

    tall_case_base.stl    the bottom half, printed floor down, as it comes
    tall_case_base.3mf    the same, with its Cura settings (the Z seam hidden: CURA_SEAM)
    tall_case_lid.stl     the top half, printed UPSIDE DOWN (its top on the bed)
    tall_case_lid.3mf     the same, with its Cura settings (CURA_SEAM_LID)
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
    comes 5.7 mm further in, through a notch in the bottom half's wall wide
    enough for its moulding (HEADPHONE_W), round under the jack and open
    all the way up to the top half, which closes it.
  * The microSD card is reached through a slot in the south side, 30 mm
    wide, from the board's top to just under the top.  The top itself is
    closed there (2026-10-25: the thin case's opening went on through the
    top), but for the vents, with a solid band over the slot.
  * The reset button has a round hole in the south side at its plunger,
    just big enough for a fingertip (or a pen).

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
# half between it and the seam, and the reset hole is wholly in the bottom
# half's wall, with 4 mm of wall over it (the headphone notch is open up to
# the seam, in the bottom half only).  (At 14.2, between the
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
# the reset button's hole (south, x 89-97), the headphone notch (east, y 21.5-32.5)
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
HEADPHONE_W = 11.0               # the headphone notch: wide enough for a fat moulding
RESET_R = 3.5                    # a fingertip's worth, at the plunger
SD_OPEN = g.OPENS[0]             # the thin case's SD card opening: its width only, a slot in the side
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
    out.append(g.window_s((x0 + x1) / 2, x1 - x0, g.SD_NOTCH_Z, Z_CEIL, OPEN_R))   # (the top stays)
    out.append(cyl_y(SW_X, Z_BT + SW_Z, RESET_R, Y1 - 1, Y1 + W_T + 2))
    return union(out)

def headphone_notch():
    """The headphone plug's way in: a notch in the bottom half's east wall,
    round under the jack and open up through the top of that half, lip and
    all.  Not in cutters(): the top half's wall stays whole over it."""
    zc, r = Z_BT + JACK_Z, HEADPHONE_W / 2
    return (cyl_x(JACK_Y, zc, r, X1 - 1, X1 + W_T + 2)
            + box(X1 - 1, X1 + W_T + 2, JACK_Y - r, JACK_Y + r, zc, Z_SPLIT + LIP_H + 1))

# vents, in the top only (the floor is solid): one evenly spaced row of the
# thin case's slots, all the same, over the Tang Nano from its FPGA to its
# USB-C end, with a solid band EDGE_SOLID wide left along the south wall over
# the SD card's slot
EDGE_SOLID = 5.5
VENT_N, VENT_Y0, VENT_Y1 = 10, 16.5, 49.5
TOP_VENTS = [(g.TOP_VENTS[0][0], g.TOP_VENTS[0][1], VENT_Y0 + k * (VENT_Y1 - VENT_Y0) / (VENT_N - 1))
             for k in range(VENT_N)]

# The Pico's BOOTSEL button, held down to load the keyboard's firmware: a
# small hole in the top over it, and a tube down from the top that leads a
# pin (a straightened paper clip, a toothpick) onto its plunger.  Where it is
# comes from the Pico's 3D model (KiCad's RaspberryPi_Pico.step): the plunger,
# 2.3 x 1.2 mm, is 13.5 mm from the Pico's middle towards its USB end and
# 3.5 mm to one side (east, as it sits here, USB end south), and stands 3.5 mm
# over the Pico's underside.
assert round(abs(g.FP["U2"]["rot"])) % 360 == 180
PICO_Y = (g.FP["U2"]["pads"][0]["at"][1] + g.FP["U2"]["pads"][20]["at"][1]) / 2
BOOT_XY = (PICO_X + 3.5, PICO_Y + 13.5)
BOOT_Z = ZM + 3.5                # the plunger's top
BOOT_R = 1.25                    # the hole: 2.5 mm
BOOT_TUBE_R = BOOT_R + 1.2       # the tube's outside
BOOT_TUBE_Z = BOOT_Z + 1.0       # its end, 1 mm over the plunger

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
    b -= headphone_notch()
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
    bx, by = BOOT_XY             # the BOOTSEL hole and its tube
    l += cyl_z(bx, by, BOOT_TUBE_R, BOOT_TUBE_Z, Z_CEIL + 0.01)
    l -= cyl_z(bx, by, BOOT_R, BOOT_TUBE_Z - 1, Z_TOP + 1)
    for vx0, vx1, y in TOP_VENTS:
        l -= rbox(vx0, vx1, y - VENT_W / 2, y + VENT_W / 2, Z_CEIL - 1, Z_TOP + 1, VENT_W / 2)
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
    out.append(("finger at the SD card, from the south", cyl_y(NANO_X, ZM - 3.5, 7.0, BH + 0.5, BH + far)))
    out.append(("fingertip at reset", cyl_y(SW_X, Z_BT + SW_Z, 3.0, Y1 - 0.5, BH + far)))
    out.append(("1 mm pin down to the Pico's BOOTSEL button", cyl_z(*BOOT_XY, 0.5, BOOT_Z + 0.05, Z_TOP + 10)))
    return out

# --- pictures -------------------------------------------------------------------------------------
def top_map(path):
    """From above, to scale: the board, the vents, the screws."""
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
    for vx0, vx1, y in TOP_VENTS:
        o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="#2b2b2e"/>'
                 % (X(vx0), Y(y - VENT_W / 2), (vx1 - vx0) * S, VENT_W * S, VENT_W / 2 * S))
    o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#2b2b2e"/>' % (X(BOOT_XY[0]), Y(BOOT_XY[1]), BOOT_R * S))
    for x, y in CORNERS:
        o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="none" stroke="#c9a227" stroke-width="2.5"/>'
                 % (X(x), Y(y), 2.8 * S))
    lab = [(Y(-2), "north: joysticks J1 (right) and J2 (left), HDMI"),
           (Y(JACK_Y), "east, the label end: headphones"),
           (Y(JACK_Y) + 20, "gold: the four corner screws"),
           (Y(JACK_Y) + 40, "the small hole: the Pico's BOOTSEL button"),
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
            ("keyboard window",) + KEY_Z,
            ("reset hole", Z_BT + SW_Z - RESET_R, Z_BT + SW_Z + RESET_R),
            ("SD card's slot", g.SD_NOTCH_Z, Z_CEIL)]

# --- for Cura -------------------------------------------------------------------------------------
# The bottom half is also written as a 3MF that carries its own Cura settings,
# so it opens ready to slice with its Z seam hidden: every layer's walls start
# at the back-left corner (the joystick side's corner at the end away from the
# label), a rounded corner that no opening crosses at any height, on the side
# that faces away in use.  Relative, so the seam follows the part wherever it
# is moved on the plate.  Cura applies a 3MF object's "cura:" metadata as that
# model's own settings (its 3MF reader, via Savitar).  The point aimed at is
# just outside the corner: a point far off to the back left (Cura's "Back
# Left") put the seam 30 mm along the back instead, when sliced with Cura
# 5.13's own CuraEngine; this one puts it on the corner's curve (checked from
# the G-code, every layer).
CURA_SEAM = {"z_seam_type": "back",          # Z Seam Alignment: User Specified
             "z_seam_relative": "True",      #   x, y from the part's centre (+y the back)
             "z_seam_x": "%.1f" % -(CASE_L / 2 + 0.4),
             "z_seam_y": "%.1f" % (CASE_W / 2 + 0.45)}
# The top half prints upside down, turned over end to end, so its joystick
# side is at the FRONT of the plate: the same corner (and so one seam line
# down that corner of the closed case) is its front left.
CURA_SEAM_LID = dict(CURA_SEAM, z_seam_y="%.1f" % -(CASE_W / 2 + 0.45))
CURA_PLATE = (220.0, 220.0)      # centred on an Ender-3 Pro's plate (Cura's 3MF origin is its front left)

def write_3mf(m, path, settings, name):
    import zipfile
    mesh = m.to_mesh()
    v = np.asarray(mesh.vert_properties)[:, :3].astype(float)
    t = np.asarray(mesh.tri_verts)
    lo, hi = v.min(axis=0), v.max(axis=0)
    v = v - [(lo[0] + hi[0]) / 2 - CURA_PLATE[0] / 2, (lo[1] + hi[1]) / 2 - CURA_PLATE[1] / 2, lo[2]]
    md = "".join('<metadata name="cura:%s" preserve="true">%s</metadata>' % kv for kv in settings.items())
    model = ('<?xml version="1.0" encoding="UTF-8"?>\n'
             '<model unit="millimeter" xml:lang="en-US" '
             'xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" '
             'xmlns:cura="http://software.ultimaker.com/xml/cura/3mf/2015/10">'
             '<metadata name="Title">%s</metadata><resources><object id="1" name="%s" type="model">'
             '<metadatagroup>%s</metadatagroup><mesh><vertices>' % (name, name, md)
             + "".join('<vertex x="%.4f" y="%.4f" z="%.4f"/>' % tuple(p) for p in v)
             + '</vertices><triangles>'
             + "".join('<triangle v1="%d" v2="%d" v3="%d"/>' % tuple(f) for f in t)
             + '</triangles></mesh></object></resources><build><item objectid="1"/></build></model>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",
                   '<?xml version="1.0" encoding="UTF-8"?>\n<Types xmlns="http://schemas.openxmlformats.org/'
                   'package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.'
                   'openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType='
                   '"application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>')
        z.writestr("_rels/.rels",
                   '<?xml version="1.0" encoding="UTF-8"?>\n<Relationships xmlns="http://schemas.openxmlformats.'
                   'org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" '
                   'Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>')
        z.writestr("3D/3dmodel.model", model)
    return len(t)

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
    lp = lip() - cutters() - headphone_notch()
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
    # the headphone notch: open right up through the bottom half, the top half
    # whole over it (as much of it there as along a plain stretch of that wall)
    r = HEADPHONE_W / 2
    zb = Z_BT + JACK_Z - r
    over = lambda y: (box(X1, X1 + W_T, y - r, y + r, Z_SPLIT - 0.5, Z_SPLIT + 4) ^ lid).volume()
    check((headphone_notch() ^ base).volume() < 1e-3 and abs(over(JACK_Y) - over(JACK_Y - 12)) < 0.01 * over(JACK_Y - 12)
          and zb - FLOOR >= 1.0,
          "the headphone notch, %.1f mm wide, from %.1f mm up through the bottom half's top (%.1f), "
          "the top half whole over it" % (HEADPHONE_W, zb, Z_SPLIT + LIP_H))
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
                                   ("HDMI socket", (NANO_X - 7.5, NANO_X + 7.5, -0.9, g.HDMI_DEPTH)),
                                   ("SD card's slot, %.1f mm in from the wall" % EDGE_SOLID,
                                    (SD_OPEN[0], SD_OPEN[1], Y1 - EDGE_SOLID, Y1 + W_T))):
        col = box(x0, x1, y0, y1, Z_CEIL + 0.05, Z_TOP - 0.05)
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
    gaps = [b[2] - a[2] for a, b in zip(TOP_VENTS, TOP_VENTS[1:])]
    check(len(set(round(v[1] - v[0], 3) for v in TOP_VENTS)) == 1 and max(gaps) - min(gaps) < 1e-6,
          "%d vent slots in the top over the Tang Nano, all %.0f x %.1f mm, %.2f mm apart"
          % (len(TOP_VENTS), TOP_VENTS[0][1] - TOP_VENTS[0][0], VENT_W, gaps[0]))
    bx, by = BOOT_XY
    check(abs(bx - PICO_X) < 10.5 and BOOT_TUBE_Z - BOOT_Z >= 0.9,
          "a %.1f mm hole over the Pico's BOOTSEL button at (%.1f, %.1f), its tube ending %.1f mm over the "
          "plunger, %.1f mm under the outside" % (2 * BOOT_R, bx, by, BOOT_TUBE_Z - BOOT_Z, Z_TOP - BOOT_Z))
    under = box(X0, X1, Y0, Y1, 0.0, FLOOR)
    for x, y in CORNERS:
        under -= cyl_z(x, y, HEAD_R + 0.01, -1, 5)
    check((under ^ base).volume() > 0.999 * under.volume(), "the floor is solid, but for the screws")

    if fails:
        print("FAILS %d -- nothing written" % fails)
        return fails
    nb = g.write_stl(base, os.path.join(HERE, "tall_case_base.stl"), HEADER)
    write_3mf(base, os.path.join(HERE, "tall_case_base.3mf"), CURA_SEAM, "tall_case_base")
    lid_print = lid.rotate([180, 0, 0])
    lid_print = lid_print.translate([0, 0, -lid_print.bounding_box()[2]])
    nl = g.write_stl(lid_print, os.path.join(HERE, "tall_case_lid.stl"), HEADER)
    write_3mf(lid_print, os.path.join(HERE, "tall_case_lid.3mf"), CURA_SEAM_LID, "tall_case_lid")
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
