#!/usr/bin/env python3
"""The TALL case for the CoCo2 Nano board: two halves that cover everything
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
  * Four screws, one in each corner, from underneath.  The board's own
    screw at H1 stays, so the board is clamped as before.  The corners are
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
                      STAND_R, STAND_FLARE, H1_SCREW, H1_PILOT, SHANK_Z0, NANO_TOP,
                      NANO_BOX, NANO_PARTS)

HERE = os.path.dirname(os.path.abspath(__file__))
HEADER = "CoCo2 Nano tall case -- hardware/case/gen_tall_case.py"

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
H1_FOOT = (4.0, HEAD_DEPTH + 0.6)    # notched round the leads under the board near it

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

def h1_foot():
    hx, hy = H1_AT
    f = cyl_z(hx, hy, H1_FOOT[0], FLOOR - 0.01, H1_FOOT[1])
    for px, py, pr in g.PADS:
        if math.hypot(px - hx, py - hy) < H1_FOOT[0] + pr + 1.0 and math.hypot(px - hx, py - hy) > 0.1:
            f -= cyl_z(px, py, pr + 0.6, FOOT_Z, H1_FOOT[1] + 1, 24)
    return f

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
# floor is solid)
TOP_VENTS = g.TOP_VENTS

# --- the bottom half --------------------------------------------------------------------
def make_base():
    b = shell(0, Z_SPLIT) - inside(FLOOR, Z_SPLIT + 1)
    b += lip()
    b += g.supports_solid()
    hx, hy = H1_AT
    b += cyl_z(hx, hy, BOSS_R, FLOOR - 0.01, Z_PCB_BOT)
    b += h1_foot()
    for x, y in CORNERS:
        b += corner_post(x, y, FLOOR - 0.01, Z_SPLIT)
        b += corner_foot(x, y)
    for x, y in [H1_AT] + CORNERS:
        b -= cyl_z(x, y, SCREW_CLR, -1, Z_SPLIT + 1)
        b -= cyl_z(x, y, HEAD_R, -1, HEAD_DEPTH)
    b -= cutters()
    return b

# --- the top half -------------------------------------------------------------------------
def make_lid():
    l = shell(Z_SPLIT, Z_TOP) - inside(Z_SPLIT - 1, Z_CEIL)
    l -= lip_room()
    hx, hy = H1_AT
    l += cyl_z(hx, hy, STAND_R, Z_BT, Z_CEIL + 0.01)
    l += cone_z(hx, hy, STAND_R, STAND_FLARE[0], Z_CEIL - STAND_FLARE[1], Z_CEIL + 0.01)
    l -= cyl_z(hx, hy, PILOT_R, Z_BT - 1, Z_BT + H1_PILOT)
    for x, y in CORNERS:
        l += corner_post(x, y, Z_SPLIT, Z_CEIL + 0.01) - lip_room()
        l -= cyl_z(x, y, PILOT_R, Z_SPLIT - 1, Z_SPLIT + CORNER_PILOT)
    l -= cutters()
    x0, x1, y0, y1 = SD_OPEN
    l -= rbox(x0, x1, y0, y1, Z_CEIL - 1, Z_TOP + 1, OPEN_R)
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
    out.append(("finger at the SD card", cyl_z(NANO_X, BH + 3.0, 7.5, ZM - 4.0, Z_TOP + 10)))
    out.append(("fingertip at reset", cyl_y(SW_X, Z_BT + SW_Z, 3.0, Y1 - 0.5, BH + far)))
    return out

# --- pictures -------------------------------------------------------------------------------------
def top_map(path):
    """From above, to scale: the board, the openings, the vents, the screws."""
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
    for x, y in CORNERS + [H1_AT]:
        o.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="none" stroke="#c9a227" stroke-width="2.5"/>'
                 % (X(x), Y(y), 2.8 * S))
    lab = [(Y(-2), "north: joysticks J1 (right) and J2 (left), HDMI"),
           (Y(JACK_Y), "east, the label end: headphones"),
           (Y(JACK_Y) + 20, "gold: four corner screws and the board's"),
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
    for name, m in (("bottom", base), ("top", lid)):
        tv = thin_volume(m)
        check(tv <= THIN_ALLOW, "the %s half: %.1f mm3 thinner than %.2f mm (round faces' rims; %.0f allowed)"
              % (name, tv, THIN_MM, THIN_ALLOW))
    check((base ^ board).volume() < 1e-3, "nothing on the board touches the bottom half")
    check((lid ^ board).volume() < 1e-3, "nothing on the board touches the top half")
    din, hdmi = Z_BT + DIN_TOP, ZM + NANO_TOP
    check(Z_CEIL - max(din, hdmi) >= 1.0,
          "everything is inside: %.1f mm over the joystick sockets, %.1f over the HDMI socket"
          % (Z_CEIL - din, Z_CEIL - hdmi))
    # covered: the top is solid over the sockets that came up through the thin case's
    for name, (x0, x1, y0, y1) in (("joystick sockets", (DIN_X[0] - 10.5, DIN_X[1] + 10.5, -0.4, 18.9)),
                                   ("HDMI socket", (NANO_X - 7.5, NANO_X + 7.5, -0.9, g.HDMI_DEPTH))):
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
    ring_ = cyl_z(hx, hy, STAND_R + 0.01, Z_BT - 0.01, Z_BT + 0.05) - cyl_z(hx, hy, PILOT_R + 0.3, Z_BT - 1, Z_BT + 1)
    check((ring_ ^ lid).volume() > 0.1, "the standoff lands on the board's pad round H1")
    screws = [(H1_AT, H1_SCREW, Z_BT, H1_PILOT, "the board's")] + \
             [(c, CORNER_SCREW, Z_SPLIT, CORNER_PILOT, "corner %d's" % (k + 1)) for k, c in enumerate(CORNERS)]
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
    under = box(X0, X1, Y0, Y1, 0.0, FLOOR) - cyl_z(H1_AT[0], H1_AT[1], HEAD_R + 0.01, -1, 5)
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
    print("closed: %.2f x %.2f x %.2f mm; four M3 x %.0f in the corners and one M3 x %.0f at H1, "
          "all from underneath" % (size + (CORNER_SCREW, H1_SCREW)))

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
