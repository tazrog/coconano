#!/usr/bin/env python3
"""The case for the CoCo Nano board REV 7 (100 x 100 mm): a bottom half and a
top half, tight to the board, a close-fitting window for every connector.

    python3 gen_coconano_case.py      writes coconano_case.scad / .stl (the bottom
                                  half), coconano_lid.scad / .stl (the top half,
                                  upside down as it prints) and
                                  coconano_lid_assembled.stl (the top half in
                                  place, for the renders); needs
                                  openscad.  ../coconano_pcb/render.py then
                                  renders the board in it.

Read from ../coconano_pcb/board_geometry.json, so the windows follow the parts
if the board changes.  The heights of the parts above the board are the ones
../coconano_pcb/render.py draws them at (PARTS below).

HOW IT GOES TOGETHER.  The case is split into two halves, the way a CoCo 2's
is, and the split line goes through the middle of every port's window: the
lower half of each window is in the bottom half, the upper half in the top.
Everywhere else the line runs round the case SPLIT over the board's top, and
it steps up where a window's centre is higher (the joystick sockets): the
bottom half rises there as a tab and the top half has a notch to match.  A
window whose centre is within SNAP of SPLIT is split on SPLIT itself, as long
as the part in it still drops past the line (checked).  So the board, with
everything that pokes into or through a wall (the DIN sockets' rings, the
headphone barrel, the DISPLAY button's plunger), drops into the bottom half from
above, and the top half comes down over it.

The DISPLAY button is not a port: it keeps its plain round
hole with the pocket for the switch's body, and the split line simply passes
through it, as it did through the old slot and tongue.  The Tang Nano HDMI and
the Pico micro-USB each sit over a lower opening (the DISPLAY button, the
USB-C cable slot) whose split their own column has to share, so each of those
two windows is whole in the top half; neither socket reaches into the wall,
so the top half comes down past them.

The two halves screw together from UNDERNEATH, as a real CoCo 2's do, so the
top is left clean for its vents.  Their join is stepped (check 12 below): a
lip on the bottom half's wall rises inside the top half's wall, so no gap
shows through it.  The top half carries four posts: two over the board's
mounting holes H4 and H5, and two in the west bay, off the board: W against
the west wall, level with H1, and SW in its south-west corner.  Four M3 x 16 countersunk screws go up through the bottom
half's floor (flat heads in countersinks) and thread into 2.5 mm pilots in
the top half's posts.  H4 and H5 each pass a standoff and the board, so they
clamp the board between a standoff and a post; W and SW each pass a pillar as tall as
standoff and board together, and only hold the halves.  H1, mid-way along
the west edge, lost its screw and post on 2026-12-11 to SW; since
2026-12-14 W, beside it against the west wall, has one, and H1, H2 in the
middle and H3 mid-way along the south edge are plain standoffs, no screw or
post, the floor flat under them.  A snap clip in the west bay,
just south of the USB-C clamp, hooks over the board's west edge near its
north-west corner and holds that corner down (check 14).

The top has two groups of vent slots toward the rear, one over each half of
the case, the slots running side to side, over the same band the old
front-to-back slots covered.

  rear   USB-C power (the extension's female end, in the west bay),
         Pico micro-USB (the keyboard's OTG plug),
         Tang Nano HDMI over the DISPLAY button, JOY LEFT, JOY RIGHT
  right  PHONES, microSD card (a hood over its socket inside, on the top half, check 13)
  left   nothing (the DevKitC's micro-USB window is gone, 2026-12-11: not needed)
  front  nothing (the RESET button is gone, 2026-11-25: Pause and End on the
         keyboard reset the machine)

Where a plug has to reach a socket through the wall, the wall is thinned from
the outside round the window (RELIEF) so the plug seats: 1 mm of wall left at
the HDMI, the micro-USB and the DIN sockets, 0.8 mm at the microSD card, and
0.5 mm round the DISPLAY button, which hangs 1.3 mm past the board's edge so
its plunger stands out of the case for a fingertip.

The USB-C power port (2026-12-11).  The case runs 0.6 in (XW) further west
than the board: a bay off the board's west edge.  The Nano's USB-C faces the
front; a 90 degree USB-C extension (0.66 ft, right-angle male to straight
female) plugs into it with the cable leaving west, runs west between the top
H1 and the DevKitC, drops into the bay and runs north along its floor to
the female end, which lies at the bay's rear,
its face flush with the outside of the rear wall, in line with the other
connectors.  The female end is clamped between the halves: its centre is on
the split, the bottom half has a block under it and the top half one over
it, each with half the pocket, crush ribs, and a shoulder behind it for the
strain relief.  The west wall has no window: the DevKitC's micro-USB
is not brought out.

Every check runs before anything is written; a failure writes nothing.
"""
import json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
GEO = os.path.join(HERE, '..', 'coconano_pcb', 'board_geometry.json')

# --- the board ----------------------------------------------------------------
g = json.load(open(GEO))
OFF = 0.05                       # board_geometry.json measures from the edge line's outside
BW, BH = g['board']['w'] - 2 * OFF, g['board']['h'] - 2 * OFF
FP = {f['ref']: f for f in g['footprints']}
def at(ref):
    x, y = FP[ref]['at']; return x - OFF, y - OFF
def box(ref):                    # courtyard: x0, x1, y0, y1 in board mm (y south)
    x, y, w, h = FP[ref]['bbox']; return x - OFF, x - OFF + w, y - OFF, y - OFF + h
def pads_mean(ref):
    p = [q['at'] for q in FP[ref]['pads'] if q['num']]
    return sum(a for a, _ in p) / len(p) - OFF, sum(b for _, b in p) / len(p) - OFF

# --- the case -----------------------------------------------------------------
CLR = 0.4        # board edge to wall
WALL = 2.5       # 2.5, not 2: the strips of wall between slots are the weak spots
FLOOR = 2.0
STAND = 4.0      # floor to the board's underside: clears the solder joints
PCB = 1.6
HEAD = 22.0      # board top to the lid's underside: the DIN sockets are 19.5,
                 # the Nano's HDMI socket 18.6
LID = 2.5        # the vent band takes a lot out of it
R_OUT = 2.5      # outer corner radius
FIT = 0.25       # tongue to slot, each side
TAB_FIT = 0.1    # the joystick tabs in the top half's notches: 0.1 at the sides, none
                 # on top, so no gap shows round them (it was FIT, 0.25 all round)
ZB = FLOOR + STAND           # board underside
ZT = ZB + PCB                # board top
ZW = ZT + HEAD               # wall top = the lid's underside
# THE WEST BAY (2026-12-11).  The case runs XW further west than the board, a
# bay off its west edge for the USB-C power port: the female end of a 90
# degree USB-C extension (0.66 ft), clamped between the halves at the bay's
# rear, its port facing out of the rear wall in line with the other
# connectors.  XLI is the inside face of the west wall.
XW = 0.6 * 25.4
XLI = -CLR - XW
X0, X1 = XLI - WALL, BW + CLR + WALL
# Reinforcement for the printed case.  Every thin place is three lines of a
# 0.4 mm nozzle or more: the wall left where a plug's moulding needs the
# outside thinned (KEEP; it was 1.0 mm, and 0.8 at the microSD card), which is
# also what the lid's tongues are thinned to beside their windows.  The
# outside thinning stops at the edge of its own slot, so the strips of wall
# between the slots keep their whole thickness.  Each slot's bottom corners
# are rounded (SLOT_R), in the tray and on the tongue alike, so a crack has no
# sharp corner to start from.
KEEP = 1.2
SLOT_R = 1.5
# The split between the halves: SPLIT over the board's top, stepping to the
# centre of any port's window more than SNAP from it.
SPLIT = 3.0
SNAP = 0.6
Y0, Y1 = -CLR - WALL, BH + CLR + WALL

# --- the parts that meet a wall, and their windows ------------------------------
# A window: (wall, shape, u, z, a, b, what, relief, keep)
#   wall   'rear' (y = 0), 'front' (y = BH), 'right' (x = BW), 'left' (x = 0)
#   u      position along the wall in board mm (x for rear / front, y for right)
#   z      height of the window's centre above the board's top
#   shape  'rect': a x b, width x height;  'circle': radius a;
#          'stadium': a x b, its ends half-rounds of radius b / 2
#   relief extra size of the outside thinning round it (0: none)
#   keep   the wall left there by the thinning
# The part's own cross-section in the wall is in PARTS: (window, u0, u1, z0, z1),
# checked to sit inside its window with at least 0.3 mm all round.
px, _ = pads_mean('U2')                  # the Pico's centre line
nx, _ = pads_mean('U1')                  # the Tang Nano's
W = []; PARTS = []
def window(*a):
    W.append(a); return len(W) - 1
# Pico micro-USB, 8 x 2.8 mm at 12.0-14.8 mm up (the Pico on 8.5 mm headers)
i = window('rear', 'rect', px, 13.4, 10.0, 4.8, 'Pico micro-USB (keyboard OTG plug)', 3.0, KEEP)
PARTS.append((i, px - 4.0, px + 4.0, 12.0, 14.8))
FLUSH = {i: 'U2'}                        # sockets that stop at the board's edge: no part in the wall
NOSTEP = {i}                             # windows with nothing in the wall: their column splits on SPLIT,
                                         # so a window wholly over it is whole in the top half
# The USB-C power port (2026-12-11; it was a round hole for a cable run out
# under the Pico, and before that a cradle under the Pico): a 90 degree USB-C
# extension, its right-angle male end in the Nano's USB-C with the cable
# leaving west, the cable run west between H1 and the DevKitC into the west
# bay, and its straight FEMALE end lying in the bay's rear, along the west
# wall, its face flush with the outside of the rear wall.  The housing's
# centre is on the split, so the halves clamp it, half in each: the bottom
# half's block under it, the top half's over it, a shoulder behind it for the
# strain relief (so a plug pushed in pushes the housing against it) and crush
# ribs in both halves of the pocket to grip it.  MEASURE YOURS: the pocket is
# cut to these.  (2026-12-14: measured on the owner's extension, a flat oval
# -- a stadium, its ends full half-rounds -- 0.44 x 0.22 in, the body 0.63 in
# long and 0.89 in with the grooved collar behind it, the collar flat,
# 0.30 x 0.15 in; the pocket was a 12 x 6.5 rectangle, 0.5 mm loose all round, and the
# housing pulled out with the plug.  Now an oval pocket 0.1 mm clear, crush
# ribs biting 0.25 mm, and a snug channel for the collar.)
EXT_FEM_W, EXT_FEM_H, EXT_FEM_L = 11.2, 5.6, 16.0   # the female end's body: a stadium, W x H, L long
EXT_SR_W, EXT_SR_H, EXT_SR_L = 7.6, 3.8, 6.6   # its grooved collar, behind the body: flat, 0.30 x 0.15 in; length
EXT_FACE = 0.0                           # its face, back from the wall's outside
EXT_RA_W, EXT_RA_L, EXT_RA_Z = 11.0, 7.6, (11.4, 17.1)  # the right-angle male end, past the Nano's edge, and its height
CABLE_D = 5.0                            # the extension's cable, thickest
UC = (XLI + -CLR) / 2                    # the female end's centre line: the middle of the bay
FEM_CLR, FEM_RIB = 0.1, 0.35             # pocket clearance round the housing; crush ribs (0.25 into it)
CL_SHOULDER = EXT_SR_L                   # the clamp behind the housing, the collar's channel through it
CL_E = -0.3                              # the clamp's east face: 0.3 clear of the board's edge
CL_Y1 = -CLR - WALL + EXT_FACE + EXT_FEM_L + FEM_CLR + CL_SHOULDER   # the clamp's south end
# the window through the wall is the pocket itself, so the wall grips the
# housing's face as the clamp grips the rest (so no 0.3 mm round it: CLAMPED)
i = window('rear', 'stadium', UC, SPLIT, EXT_FEM_W + 2 * FEM_CLR, EXT_FEM_H + 2 * FEM_CLR, 'USB-C power (extension female end)', 0, 0)
CLAMPED = {i}
PARTS.append((i, UC - EXT_FEM_W / 2, UC + EXT_FEM_W / 2, SPLIT - EXT_FEM_H / 2, SPLIT + EXT_FEM_H / 2))
CORNER_OK = {i}                          # backed by the clamp, solid to the corner: no sliver
# Tang Nano HDMI, 15 x 6 mm at 12.6-18.6 mm up
i = window('rear', 'rect', nx, 15.6, 17.0, 8.0, 'Tang Nano HDMI', 3.0, KEEP)
PARTS.append((i, nx - 7.5, nx + 7.5, 12.6, 18.6))
FLUSH[i] = 'U1'
# The button (DISPLAY; RESET was the second): the owner's 6 x 6 mm right-angle tactiles (the ones REV 3
# used, on the PTS645 footprint), with ROUND plungers long enough to reach out
# through the wall.  Each gets a plain round hole on the plunger's axis, as the
# REV 3 case had (5 mm then; 5.5 since 2026-11-26; the plunger's centre 3.5 mm up), and no dimple.  The
# board hangs each switch 1.3 mm past its edge, so the switch's body pokes a
# little into the wall: a POCKET in the wall's inside face takes it, deep
# enough for the body and no deeper.
BTN_HOLE, BTN_Z = 5.5, 3.5               # hole, and the plunger's centre above the board
BTN_PLUNGER = 4.0                        # the largest round plunger the hole is checked against
BODY_W, BODY_H = 6.0, 7.0                # the switch's face: 6 mm wide, up to 7 mm tall
BUTTONS = []; POCKETS = []
def button(wall, ref, name):
    c = sum(box(ref)[:2]) / 2
    l, r, t, b = box(ref)
    out = -t if wall == 'rear' else b - BH            # courtyard past the board edge
    into = out - 0.21 - CLR                           # the body's face into the wall
    i = window(wall, 'circle', c, BTN_Z, BTN_HOLE / 2, 0, name, 0, 0)
    PARTS.append((i, c - BTN_PLUNGER / 2, c + BTN_PLUNGER / 2, BTN_Z - BTN_PLUNGER / 2, BTN_Z + BTN_PLUNGER / 2))
    if into > 0:
        # (wall, u0, u1, z0, z1 over the board, depth into the wall)
        POCKETS.append((wall, c - BODY_W / 2 - 0.4, c + BODY_W / 2 + 0.4, -0.3, BODY_H + 0.3, into + 0.4))
    BUTTONS.append((ref, wall, name, c))
# DISPLAY, under the HDMI
button('rear', 'SW4', 'DISPLAY button')
# DIN sockets: a 14.4 mm ring round the socket, centre 10 mm up
for j, name in (('J2', 'JOY LEFT'), ('J1', 'JOY RIGHT')):
    jx, _ = at(j)
    i = window('rear', 'circle', jx, 10.0, 7.8, 0, name + ' (DIN)', 3.0, KEEP)
    PARTS.append((i, jx - 7.2, jx + 7.2, 2.8, 17.2))
# headphones: the 6 mm barrel, centre 3 mm up
jy = at('J3')[1]
i = window('right', 'circle', jy, 3.2, 3.75, 0, 'PHONES', 0, 0)   # 7.5 mm (7.0 until 2026-11-26); centre 3.2 up, 0.2 higher, 2026-12-05
PARTS.append((i, jy - 3.0, jy + 3.0, 0.0, 6.0))
# the microSD card: 11 mm wide, in the module's socket about 2-3 mm up
# (module 0.15 off the board, 1.6 thick, socket 1.8 tall)
SD_SHIFT = 1.6                           # the card sits 1.6 mm further front than the drawing (fitted: 1.0, then 1.2 more, 2026-11-26; 0.2 back toward the joysticks, 2026-11-27, 0.2 more, 2026-11-29, and 0.2 more, 2026-12-05)
cy = at('J5')[1] + 8.877 + SD_SHIFT
# 0.8 to 4.7 mm up: the top edge lowered 0.1 (it was 4.0 tall, to 4.8), 2026-11-29
i = window('right', 'rect', cy, 2.75, 13.0, 3.9, 'microSD card', 4.0, KEEP)
PARTS.append((i, cy - 5.5, cy + 5.5, 1.75, 3.55))

# the FujiNet ESP32-DevKitC (REV 7), in the board's south-west corner.  It
# stands as the Pico does: 8.5 mm sockets and its own 2.5 mm pin plastic put
# its underside 11.0 mm up; its board is 1.6 mm.  Its micro-USB faces the
# west wall, but the case has NO window for it (2026-12-11, at the owner's
# word: not needed); since the west bay it is 15 mm in from that wall anyway.
# Unplug the DevKitC, or open the case, to reach it.
DK_UNDER, DK_PCB = 11.0, 1.6
DK_TOP = DK_UNDER + DK_PCB + 3.4                 # the WROVER module's shield, the tallest thing on it
RECESSED = set()                                 # parts behind the wall, across the bay (none now)

def extent(w):                   # u0, u1, z0, z1 of a window
    wall, shape, u, z, a, b = w[:6]
    if shape == 'circle':
        return u - a, u + a, z - a, z + a
    return u - a / 2, u + a / 2, z - b / 2, z + b / 2

# windows on one wall that overlap along it share one slot (a COLUMN): from
# the lowest window's centre up to the top of the wall, as wide as all of them
cols = []
for wall in ('rear', 'front', 'right', 'left'):
    ws = sorted((extent(w)[0], extent(w)[1], k) for k, w in enumerate(W) if w[0] == wall)
    for u0, u1, k in ws:
        if cols and cols[-1][0] == wall and u0 < cols[-1][2]:
            cols[-1][2] = max(cols[-1][2], u1); cols[-1][3].append(k)
        else:
            cols.append([wall, u0, u1, [k]])
# each slot is 2.5 mm wider than its windows on each side, so its tongue has
# solid sides: it holds together where two windows are stacked, and has no
# thin horns beside a round window
POST = 2.5
COL = []
for wall, u0, u1, ks in cols:
    zb = min(W[k][3] for k in ks)
    if abs(zb - SPLIT) <= SNAP or all(k in NOSTEP for k in ks):
        zb = SPLIT                       # split on the line itself: no step
    COL.append((wall, u0 - POST, u1 + POST, zb, ks))
# two steps at the same height closer than STEP_JOIN become one, level between
# them (2026-12-05): the top half had a 4.9 mm tongue dropping between the two
# joystick tabs, and now sits level on one tab across both
STEP_JOIN = 8.0
k = 0
while k + 1 < len(COL):
    a, b = COL[k], COL[k + 1]
    if a[0] == b[0] and a[3] == b[3] != SPLIT and b[1] - a[2] < STEP_JOIN:
        COL[k:k + 2] = [(a[0], a[1], max(a[2], b[2]), a[3], a[4] + b[4])]
    else:
        k += 1
STEPS = [c for c in COL if c[3] != SPLIT]

# the screws: H4 and H5 through the board, W and SW in the west bay's south-west
# corner, off the board (2026-12-11, in place of H1: the DevKitC fills the
# board's own south-west corner).  SW_IN from the inside of the west and
# front walls, so its post is moulded into both, as H4's is.
SW_IN = 5.0
# (2026-12-14: no screw at H3, mid-way along the south edge: the floor is
# flat under it, and a plain standoff, as at H1, still holds the board up)
# (2026-12-14: H1, H2 and H3 have no screws, only plain standoffs inside
# and a flat floor under them; a screw goes up W instead, a post in the
# west bay against the west wall, level with H1, W_IN from the wall's
# inside -- the post's own radius, so it stands against the wall and leaves
# the cable as much of the bay as it can, east of it, on its way north)
W_IN = 3.5                               # (POST_D / 2: POST_D is set below)
NAMES = ['H4', 'H5', 'W', 'SW']
HOLES = [at(n) for n in NAMES[:2]] + [(XLI + W_IN, at('H1')[1]), (XLI + SW_IN, BH + CLR - SW_IN)]
WI, SWI = 2, 3                           # W's and SW's indices
BAY = {WI, SWI}                          # posts off the board: a pillar up to the board's top, not a standoff
SUPPORT_NAMES = ['H1', 'H2', 'H3']
SUPPORTS = [at(n) for n in SUPPORT_NAMES]  # plain standoffs, no screw and no post over them
SO_D, PILOT = 6.5, 2.5                   # standoff, and an M3 self-tapping pilot
POST_D, CLEAR_D, HEAD_D = 7.0, 3.4, 6.8  # lid posts (at least), the screw's clearance, the countersink's mouth
POST_MAX = 8.5                           # a post grows to this where its neighbours leave room
WEB_T, WEB_REACH = 2.0, 6.0              # posts within WEB_REACH of a wall are moulded into it, no thinner than WEB_T
FUSE = 1.0                               # how far a post's brace runs into the wall above the lip
BOSS_D, SINK = 9.0, 0.2                  # floor boss round each countersink; the head sits this far in
CSK_DEPTH = (HEAD_D - CLEAR_D) / 2       # a 90 degree countersink, for an M3 flat head (ISO 10642 / DIN 7991)
SCREW = 16.0                             # M3 x 16 countersunk: overall, head included, up into the lid's post
PILOT_DEPTH = 13.0                       # the pilot up each post, from the board's top
# reinforcement
FLARE_H, FLARE_D = 4.0, 12.0             # each lid post widens to this where it meets the lid
RIB_H, RIB_T = 1.5, 1.6                  # ribs under the lid: depth, thickness
# a post with no web to a wall (H2, in the middle) stands alone off the thin
# top and snapped there: it gets a deeper, wider flare and four tapered
# gussets, GUS_H deep at the post and down to RIB_H at their ends, GUS_L out
# from its centre (the north one on to the rib beside the vent band)
GUS_T, GUS_H, GUS_L = 2.0, 12.0, 13.0
LONE_FLARE_H, LONE_FLARE_D = 6.0, 15.0
BEAD = 2.0                               # fillet along the inside of the walls at the floor
TALLEST = 19.5                           # the DIN sockets, the tallest part on the board
# the vents: two groups, one over each half of the top, toward the rear; the
# slots run side to side, stacked front to back over the band VENT_Y, and the
# groups span VENT_X with VENT_GAP of solid top (and a rib under it) between
# (2026-12-11: centred on the case, west bay included, VENT_MARGIN in from
# the inside of each side wall, as they were before the bay)
VENT_W, VENT_PITCH, VENT_Y = 1.8, 4.0, (12.0, 42.0)
VENT_MARGIN, VENT_GAP = 5.4, 6.0
VENT_X = (XLI + VENT_MARGIN, BW + CLR - VENT_MARGIN)
VENT_MID = (VENT_X[0] + VENT_X[1]) / 2

# --- checks -------------------------------------------------------------------
fails = []
PROUD = {}
# 1. every part sits in its window with 0.3 mm round it
for k, u0, u1, z0, z1 in PARTS:
    w = W[k]
    if w[1] == 'circle':
        r = max(u1 - w[2], w[2] - u0, z1 - w[3], w[3] - z0)
        if r > w[4] - 0.3: fails.append('%s: part %.1f mm round, window %.1f' % (w[6], r, w[4]))
    else:
        a0, a1, b0, b1 = extent(w)
        if k in CLAMPED:
            a0, a1, b0, b1 = a0 - 0.3, a1 + 0.3, b0 - 0.3, b1 + 0.3
        if u0 < a0 + 0.3 or u1 > a1 - 0.3 or z0 < b0 + 0.3 or z1 > b1 - 0.3:
            fails.append('%s: part (%.1f..%.1f, %.1f..%.1f) not inside its window' % (w[6], u0, u1, z0, z1))
# 2. so the board drops into the bottom half and the top half comes down over
#    it: where its column splits, at height s, a part's sections below s pass
#    down through the bottom half's opening at s, and its sections above s
#    pass up through the top half's.  The opening at s is the window's chord
#    there; a round part is taken as round, centred in its box.
def chord(w, h):                 # half-width of window w at height h over the board
    wall, shape, u, z, a, b = w[:6]
    if shape == 'circle':
        return (a * a - (h - z) ** 2) ** 0.5 if abs(h - z) < a else 0.0
    if shape == 'stadium':
        r = b / 2
        return a / 2 - r + (r * r - (h - z) ** 2) ** 0.5 if abs(h - z) < r else 0.0
    return a / 2 if abs(h - z) <= b / 2 else 0.0
def part_hw(w, part, h):         # half-width of the part at height h (0 outside it)
    k, u0, u1, z0, z1 = part
    if not z0 <= h <= z1:
        return 0.0
    if w[1] == 'circle':
        r, zc = (u1 - u0) / 2, (z0 + z1) / 2
        return max(0.0, r * r - (h - zc) ** 2) ** 0.5
    return (u1 - u0) / 2
for part in PARTS:
    k, u0, u1, z0, z1 = part
    w = W[k]; s = [c for c in COL if k in c[4]][0][3]
    if k in RECESSED:
        continue                         # behind the wall, across the bay: the halves never meet it
    if k in FLUSH:
        # nothing of it is in the wall, so the halves go past it whatever
        # the split; checked from the module's courtyard
        if box(FLUSH[k])[2] < -0.01:
            fails.append('%s: %s reaches into the wall' % (w[6], FLUSH[k]))
        continue
    off = abs((u0 + u1) / 2 - w[2])
    room = chord(w, s) - off
    for i in range(201):
        h = z0 + (z1 - z0) * i / 200.0
        if part_hw(w, part, h) > room + 1e-6:
            fails.append('%s: does not pass the split %.1f mm up' % (w[6], s)); break
# 3. the windows stay below the lid and above the floor
for w in W:
    a0, a1, b0, b1 = extent(w)
    if b1 > HEAD - 1.0: fails.append('%s: window reaches the lid' % w[6])
    if ZT + b0 < FLOOR + 1.0: fails.append('%s: window reaches the floor' % w[6])
# 4. no sliver of wall under 3 mm between two slots, nor at a corner
def cut(c):
    # what a column takes out of the wall: the whole slot where the split
    # steps, else its windows and their reliefs (which stop at the slot)
    if c in STEPS:
        return c[1], c[2]
    e = [extent(W[k]) for k in c[4]]
    return (max(c[1], min(a[0] - W[k][7] for a, k in zip(e, c[4]))),
            min(c[2], max(a[1] + W[k][7] for a, k in zip(e, c[4]))))
for wall in ('rear', 'front', 'right', 'left'):
    cs = sorted((cut(c), c) for c in COL if c[0] == wall)
    sp = [s_ for s_, c in cs]
    for (a0, a1), (b0, b1) in zip(sp, sp[1:]):
        if b0 - a1 < 3.0: fails.append('%s wall: %.1f mm sliver between slots' % (wall, b0 - a1))
    start, end = (0.0, BH) if wall in ('right', 'left') else (-XW, BW)   # the rear and front run on across the bay
    ok = lambda c: any(k in CORNER_OK for k in c[4])
    if cs and ((sp[0][0] - start < 3.0 and not ok(cs[0][1])) or (end - sp[-1][1] < 3.0 and not ok(cs[-1][1]))):
        fails.append('%s wall: slot too near a corner' % wall)
# 4b. nothing thinner than three lines of a 0.4 mm nozzle where the wall is
#     thinned for a plug, and the rounded slot corners clear of every part
#     that slides down past them
for w in W:
    if w[7] and w[8] < 1.2: fails.append('%s: wall thinned to %.1f mm' % (w[6], w[8]))
for c in STEPS:
    if abs(c[3] - SPLIT) < 2 * SLOT_R:
        fails.append('%s: a step of the split too small to round' % ' + '.join(W[k][6] for k in c[4]))
    for k in c[4]:
        a0, a1, b0, b1 = extent(W[k])
        if a0 < c[1] + SLOT_R or a1 > c[2] - SLOT_R:
            fails.append('%s: meets a rounded corner of its step' % W[k][6])
if SPLIT < 1.0:
    fails.append('the split runs too near the board')
# 5. standoffs clear of every pad under the board
for name, (hx, hy) in list(zip(NAMES, HOLES)) + list(zip(SUPPORT_NAMES, SUPPORTS)):
    for ref, f in FP.items():
        if ref == name or ref in ('U1', 'U2', 'U4'):
            continue                     # modules stand 8.5 mm up: the standoff is under the board anyway
        for p in f['pads']:
            dx, dy = p['at'][0] - OFF - hx, p['at'][1] - OFF - hy
            if (dx * dx + dy * dy) ** 0.5 < SO_D / 2 + max(p['w'], p['h']) / 2 + 0.3:
                fails.append('standoff %s touches %s pad %s' % (name, ref, p['num']))
# 6. the lid's posts come down onto the board: clear of every part's courtyard,
#    and of the extension's right-angle male end in the Nano's USB-C (from
#    27.9 mm south of the Nano's centre) and its cable (not footprints): west
#    from the plug in a corridor between H1 and the DevKitC (south of H1's
#    post), then north up the west
#    bay, on its floor, to the
#    female end's clamp
ncx, ncy = at('U1')
PLUG_Y = ncy + 27.9
H1X, H1Y = at('H1')
CORR_Y0, CORR_Y1 = H1Y + POST_MAX / 2 + 0.3, box('U4')[2]     # the corridor, south of H1, north of the DevKitC
EXTRA = {'USB-C plug': (ncx - EXT_RA_W / 2, ncx + EXT_RA_W / 2, PLUG_Y, PLUG_Y + EXT_RA_L),
         'USB-C cable': (XLI, ncx, CORR_Y0, CORR_Y1),
         'USB-C clamp': (XLI, CL_E, -CLR, CL_Y1),
         # its run north up the bay, east of the W post: as wide as the collar and a little more
         'USB-C cable, bay': (XLI + 2 * W_IN + 0.3, XLI + 2 * W_IN + 0.3 + EXT_SR_W + 0.6, CL_Y1, CORR_Y1)}
if CORR_Y1 - CORR_Y0 < CABLE_D + 1.0:
    fails.append('USB-C cable: only %.1f mm between H1 and the DevKitC' % (CORR_Y1 - CORR_Y0))
if HOLES[SWI][1] - POST_MAX / 2 < CORR_Y1:
    fails.append('USB-C cable: the SW post is in its way into the bay')
if (CL_E - (UC + EXT_FEM_W / 2 + FEM_CLR)) < KEEP:
    fails.append('USB-C clamp: its east wall is under %.1f mm' % KEEP)
if ZT + SPLIT - EXT_FEM_H / 2 - FEM_CLR - FLOOR < 1.5:
    fails.append('USB-C clamp: under 1.5 mm of floor under the female end')
if UC - EXT_FEM_W / 2 - FEM_CLR < XLI:
    fails.append('USB-C clamp: the female end does not fit the bay')
#    Each post is as thick as its neighbours allow, from POST_D up to
#    POST_MAX, so the screw's pilot has as much plastic round it as there is
#    room for.
def post_room(i):
    hx, hy = HOLES[i]
    others = {ref: box(ref) for ref in FP if ref != NAMES[i]}
    others.update(EXTRA)
    room = 99.0
    for ref, (l, rr, t, b) in others.items():
        nx_ = min(max(hx, l), rr); ny_ = min(max(hy, t), b)
        room = min(room, ((hx - nx_) ** 2 + (hy - ny_) ** 2) ** 0.5)
    return room
PD = []
for i in range(len(HOLES)):
    d = min(POST_MAX, int(post_room(i) * 2 / 0.1) * 0.1)
    if d < POST_D:
        fails.append('lid post %s: room for only %.1f mm' % (NAMES[i], d))
    PD.append(max(d, POST_D))
# 6b. each post near a wall is moulded into it (it was tied to it by a 2 mm
#     web, 2026-11-29): a BRACE as wide as the post, from its centre to the
#     wall (to both, at a corner, filling the corner), the full height under
#     the top.  Below the lip's top it stops FIT short of the wall's inside
#     face, so the bottom half's lip still rises past it; above, it runs FUSE
#     into the wall itself.  Narrowed (no thinner than WEB_T) where a part's
#     courtyard needs it, to stay 0.3 mm clear of every one.
WEBS = []                        # (post, sides, (x0, x1, y0, y1) below the lip, width)
def brace(i, sides, w, inset):
    hx, hy = HOLES[i]
    x0, x1, y0, y1 = hx - w / 2, hx + w / 2, hy - w / 2, hy + w / 2
    if 'left' in sides:  x0 = XLI + inset         # across the west bay, over the cable on its floor
    if 'right' in sides: x1 = BW + CLR - inset
    if 'rear' in sides:  y0 = -CLR + inset
    if 'front' in sides: y1 = BH + CLR - inset
    return x0, x1, y0, y1
for i, (hx, hy) in enumerate(HOLES):
    sides = [side for side, dist in (('left', hx), ('right', BW - hx), ('rear', hy), ('front', BH - hy))
             if dist <= WEB_REACH]
    if not sides:
        continue
    others = {ref: box(ref) for ref in FP if ref != NAMES[i]}
    others.update(EXTRA)
    w = PD[i]
    while w >= WEB_T - 1e-6:
        r_ = brace(i, sides, w, FIT)
        if all(r_[1] + 0.3 <= l or r_[0] - 0.3 >= rr or r_[3] + 0.3 <= t or r_[2] - 0.3 >= b
               for l, rr, t, b in others.values()):
            WEBS.append((i, sides, r_, round(w, 2))); break
        w -= 0.1
    else:
        fails.append('lid post %s: no room for a brace to the %s wall' % (NAMES[i], ' and '.join(sides)))
#     where a brace runs into a wall, the wall there is whole: no window's
#     slot along it
for i, sides, r_, w in WEBS:
    x0, x1, y0, y1 = brace(i, sides, w, -FUSE)
    for side in sides:
        a0, a1 = (y0, y1) if side in ('left', 'right') else (x0, x1)
        for c in COL:
            if c[0] == side and a0 < c[2] and a1 > c[1]:
                fails.append('lid post %s: its brace meets a window in the %s wall' % (NAMES[i], side))
# 6c. gussets for the posts with no web, each arm cut short to stay 0.3 mm
#     clear of every courtyard; an arm shorter than the flare is dropped
GUSSETS = []
LONE = [i for i in range(len(HOLES)) if not any(w[0] == i for w in WEBS)]
for i in LONE:
    hx, hy = HOLES[i]
    others = {ref: box(ref) for ref in FP if ref != NAMES[i]}
    others.update(EXTRA)
    for side, (dx, dy) in (('west', (-1, 0)), ('east', (1, 0)), ('north', (0, -1)), ('south', (0, 1))):
        want = GUS_L
        if side == 'north':
            want = hy - (VENT_Y[1] + 1.5)          # on to the vent band's rib
        L = PD[i] / 2
        while L + 0.25 <= want:
            e = (hx + dx * (L + 0.25), hy + dy * (L + 0.25))
            x0, x1 = sorted((hx, e[0])); y0, y1 = sorted((hy, e[1]))
            x0 -= GUS_T / 2 * (dx == 0); x1 += GUS_T / 2 * (dx == 0)
            y0 -= GUS_T / 2 * (dy == 0); y1 += GUS_T / 2 * (dy == 0)
            if not all(x1 + 0.3 <= l or x0 - 0.3 >= rr or y1 + 0.3 <= t or y0 - 0.3 >= b
                       for l, rr, t, b in others.values()):
                break
            L += 0.25
        if L >= LONE_FLARE_D / 2 + 1.0:
            GUSSETS.append((i, side, dx, dy, L))
    if len([g for g in GUSSETS if g[0] == i]) < 3:
        fails.append('lid post %s: room for only %d gussets' % (NAMES[i], len([g for g in GUSSETS if g[0] == i])))
# 7. each button's body, where it pokes into the wall, fits its pocket; the
#    pocket leaves at least 1 mm of wall round the hole; and the body slides
#    down its slot as the board goes in
for ref, wall, name, c in BUTTONS:
    for pw, u0, u1, z0, z1, d in POCKETS:
        if pw == wall and u0 < c < u1:
            if WALL - d < 1.0: fails.append('%s: only %.1f mm of wall left by its pocket' % (name, WALL - d))
            # the pocket runs through the split, so the body passes it both ways
            col = [k for k in COL if k[0] == wall and k[1] <= c <= k[2]][0]
            if not z0 < col[3] < z1:
                fails.append('%s: the split misses its pocket' % name)
            PROUD[name] = d
# 8. the screws: the flat head sits in its countersink inside the floor boss, the
#    thread reaches well into the post's pilot and stops short of its end
bite = SINK + SCREW - ZT
if not (8.0 <= bite <= PILOT_DEPTH - 1.0):
    fails.append('M3 x %g bites %.1f mm into the lid posts (want 8 to %.1f)' % (SCREW, bite, PILOT_DEPTH - 1))
if SINK + CSK_DEPTH > FLOOR + 1.5 - 1.0 or HEAD_D > BOSS_D - 2.0:
    fails.append('countersink does not fit its boss')
if PILOT_DEPTH > HEAD - 2.0:
    fails.append('pilot runs too near the top of the lid')
# 10. the reinforcement stays clear of the parts: the ribs under the lid sit
#     above the tallest part, and each post's flare misses the tall parts
#     (the DIN sockets, 19.5 mm; the Nano's HDMI, 18.6 mm at its north end;
#     its USB-C, 15.9 mm, and the extension's plug in it, at its south)
if HEAD - RIB_H < TALLEST + 0.5:
    fails.append('ribs under the lid come within %.1f mm of the DIN sockets' % (HEAD - RIB_H - TALLEST))
TALL = [(box('J1'), 19.5), (box('J2'), 19.5), ((nx - 7.5, nx + 7.5, 0.0, 12.5), 18.6)]
TALL += [(box('U1'), 15.9), (EXTRA['USB-C plug'], EXT_RA_Z[1])]              # the Nano's USB-C end, and the plug in it
TALL += [(box('U4'), DK_TOP)]                                                  # the DevKitC (REV 7)
for i, (hx, hy) in enumerate(HOLES):
    for (l, rr, t, b), h in TALL:
        fh, fd = (LONE_FLARE_H, LONE_FLARE_D) if i in LONE else (FLARE_H, FLARE_D)
        if h <= HEAD - fh:
            continue                     # below the flare: the post itself, checked in 6
        rf = PD[i] / 2 + max(0.0, h - (HEAD - fh)) / fh * (fd - PD[i]) / 2
        nx_ = min(max(hx, l), rr); ny_ = min(max(hy, t), b)
        if ((hx - nx_) ** 2 + (hy - ny_) ** 2) ** 0.5 < rf + 0.5:
            fails.append('lid post %s flare hits a part %.1f mm tall' % (NAMES[i], h))
# 9. the vents stay over the board, clear of the lid's posts
VENTS = []                               # slot rear edges, y from the board's rear
y = VENT_Y[0]
while y + VENT_W <= VENT_Y[1] + 0.01:
    VENTS.append(y); y += VENT_PITCH
VENT_GROUPS = ((VENT_X[0], VENT_MID - VENT_GAP / 2), (VENT_MID + VENT_GAP / 2, VENT_X[1]))
for i, (hx, hy) in enumerate(HOLES):
    if VENT_Y[0] - PD[i] / 2 - 1 < hy < VENT_Y[1] + PD[i] / 2 + 1:
        fails.append('vents over the lid post at %s' % NAMES[i])
# 11. (the USB-C cradle under the Pico is gone, 2026-12-11: the clamp in the
#     west bay, checked in 6, holds the extension's female end now)
if EXT_SR_W + 2 * FEM_CLR > EXT_FEM_W - 2.0:
    fails.append('USB-C clamp: the shoulder behind the female end is under 1 mm')

# 12. THE OVERLAP.  The inner LIP_T of the bottom half's wall carries on up
#     past the split as a LIP, everywhere a window's slot does not cross the
#     wall, and the top half's wall is cut back from inside over it, to a
#     SKIRT 1.2 mm thick outside it.  So the join is stepped, not a plain butt
#     joint: no light or gap shows through it, it lines the halves up, and it
#     takes any sideways knock.  The screws hold the halves together.
LIP_T, LIP_GAP = 1.15, 0.15      # the lip, and its clearance inside the skirt
SKIRT = WALL - LIP_T - LIP_GAP   # the top half's wall outside the lip
LIP_H = 6.4                      # the lip, over the split
LIP_M = 0.5                      # the lip stops this short of a window's slot
LIP_STEP_M = 2.0                 # and this short of a joystick tab's, or of a slot whose wall is thinned
                                 # from outside (the microSD card's dimple): the top half's wall there is
                                 # cut through, or thinned to its inner KEEP, so this leaves 1.5 mm of
                                 # full wall between that and the skirt, not a 0.25 mm link
LIP_MIN = 6.0                    # a stretch shorter than this, between two slots or into a corner, is left out
ZS = ZT + SPLIT
LIP_TOP = ZS + LIP_H
LENGTH = {'rear': BW, 'front': BW, 'right': BH, 'left': BH}
LO = {'rear': XLI, 'front': XLI, 'right': -CLR, 'left': -CLR}   # each wall's inside corner at its low end
def lip_runs(wall, m):
    # the stretches of lip on a wall, in board mm along it, the windows'
    # slots (less a margin) cut out, and the short stretches dropped; a
    # stretch that reaches a corner runs on round it
    lo, hi = LO[wall] - WALL, LENGTH[wall] + CLR + WALL
    cuts = sorted((c[1] - mm, c[2] + mm) for c in COL if c[0] == wall
                  for mm in [LIP_STEP_M if c in STEPS or any(W[k][7] for k in c[4]) else LIP_M])
    runs, a = [], lo
    for c0, c1 in cuts:
        if c0 > a: runs.append([a, c0])
        a = max(a, c1)
    if a < hi: runs.append([a, hi])
    # (a stretch into a corner is measured to the inside corner)
    runs = [r for r in runs if min(r[1], LENGTH[wall] + CLR) - max(r[0], LO[wall]) >= LIP_MIN]
    return [(r0 + (m if r0 != lo else 0), r1 - (m if r1 != hi else 0)) for r0, r1 in runs]
def lip_gaps(wall, m):                   # the complement: where there is no lip
    lo, hi = LO[wall] - WALL - 1, LENGTH[wall] + CLR + WALL + 1
    out, a = [], lo
    for r0, r1 in lip_runs(wall, m):
        if r0 > a: out.append((a, r0))
        a = r1
    if a < hi: out.append((a, hi))
    return out
if SKIRT < 1.2 - 1e-6:
    fails.append('overlap: the skirt outside the lip is only %.2f mm' % SKIRT)
if LIP_T < 1.0:
    fails.append('overlap: the lip is only %.2f mm' % LIP_T)
# 12b. THE SNAP CATCHES (2026-12-05).  The rear wall has no lip and no screw
#     within 57 mm of it, so the rear corners stood open.  Near each rear
#     corner the lip carries a ridge on its outside face, SNAP_H proud of it
#     (SNAP_H - LIP_GAP into the skirt), 45 degrees above and below with a flat
#     crest, and the skirt has a groove to match, SNAP_CLR bigger all round:
#     the lip's free end, cut off at the rear wall, flexes in as the top half
#     comes down, and the ridge clicks into the groove.  Both faces are 45
#     degrees, so the halves still pull apart (screws out) by hand.
SNAP_H, SNAP_FLAT, SNAP_Z, SNAP_CLR = 0.45, 0.4, 3.2, 0.1   # proud, crest, crest's centre over the split, groove clearance
SNAPS = [('right', 1.5, 13.5), ('left', 1.5, 13.5)]        # (wall, u0, u1): u from the rear, board mm
def snap_profile(grow):
    e0, h, f = LIP_T - 0.05, SNAP_H + grow, SNAP_FLAT / 2 + grow
    zc = ZS + SNAP_Z
    return [(e0 - grow, zc - f - h - 0.05), (LIP_T + h, zc - f), (LIP_T + h, zc + f), (e0 - grow, zc + f + h + 0.05)]
for wall, u0, u1 in SNAPS:
    if not any(r0 + 1.0 <= u0 and u1 <= r1 - 1.0 for r0, r1 in lip_runs(wall, 0.0)):
        fails.append('snap catch on the %s wall: not on a stretch of lip' % wall)
    zt = max(z for e, z in snap_profile(SNAP_CLR))
    if zt > LIP_TOP - 1.0 or min(z for e, z in snap_profile(SNAP_CLR)) < ZS + 0.5:
        fails.append('snap catch on the %s wall: off the overlap' % wall)
    if SKIRT - (SNAP_H - LIP_GAP + SNAP_CLR) < 0.8:
        fails.append('snap catch: the skirt at its groove is under 0.8 mm')
if LIP_TOP + 0.2 > ZW - 3.0:
    fails.append('overlap: the lip runs too near the top')
# the webs from the top half's posts come down beside the lip: clear of it
for i, sides, (x0, x1, y0, y1), w in WEBS:
    if min(x0 - XLI, BW + CLR - x1, y0 + CLR, BH + CLR - y1) < FIT - 1e-6:
        fails.append('overlap: the brace from %s meets the lip' % NAMES[i])
# 13. THE microSD HOOD (2026-12-13).  Inside the right wall, on the top half:
#     the card's socket (on the Adafruit 254 module, flat on the board) opens
#     about 1 mm in from the wall's inside face, its top 1.15 mm under the
#     window's top edge, so a card pushed in a little high could ride over
#     the socket into the case.  A ROOF over the socket's mouth, HOOD_CLR
#     above the socket and HOOD_IN in from the wall, closes that gap, and a
#     LEAD-IN slopes from the window's top edge at the wall down to the roof
#     at the socket's mouth, so a high card is steered down into it.  The
#     roof's top slopes at 45 degrees up into the wall, so the top half still
#     prints top down with no support.  Nothing changes outside the case.
SD_MOUTH = at('J5')[0] + 29.87                  # the socket's mouth, board x (render.py's model)
SD_TOP = 0.15 + 3.4                             # the socket's top over the board
SD_W = 14.0                                     # the socket's width
HOOD_CLR, HOOD_IN, HOOD_ROOF = 0.2, 5.0, 1.5
HOOD_W = [k for k, w in enumerate(W) if w[6] == 'microSD card'][0]
HOOD_C = [c for c in COL if HOOD_W in c[4]][0]           # the card's column
HOOD_ZW = extent(W[HOOD_W])[3]                           # the window's top edge, over the board
HOOD_Z0 = SD_TOP + HOOD_CLR                              # the roof's underside, over the board
HOOD_E = -(BW + CLR - SD_MOUTH)                          # the socket's mouth, from the wall's inside face
HOOD_U = (W[HOOD_W][2] - SD_W / 2, W[HOOD_W][2] + SD_W / 2)
if HOOD_C[3] != SPLIT or HOOD_Z0 < SPLIT + 0.3:
    fails.append('microSD hood: not wholly in the top half')
if not (-2.0 < HOOD_E < -0.3):
    fails.append('microSD hood: the socket\'s mouth is %.1f mm from the wall' % -HOOD_E)
if HOOD_Z0 >= HOOD_ZW:
    fails.append('microSD hood: the roof is not under the window\'s top edge')
if not (HOOD_C[1] + 0.5 <= HOOD_U[0] and HOOD_U[1] <= HOOD_C[2] - 0.5):
    fails.append('microSD hood: wider than the card\'s slot (the lip runs beside it)')
for i, (hx, hy) in enumerate(HOLES):
    if (BW + CLR - HOOD_IN - PD[i] / 2 - 0.5 < hx and
            HOOD_U[0] - PD[i] / 2 - 0.5 < hy < HOOD_U[1] + PD[i] / 2 + 0.5):
        fails.append('microSD hood: meets the %s post' % NAMES[i])

if fails:
    print('CASE CHECK FAILED:'); [print('  ' + f) for f in fails]; sys.exit(1)

# --- OpenSCAD -----------------------------------------------------------------
# OpenSCAD coordinates: x as the board's, Y = BH - y (so the front is Y = 0 and
# the rear Y = BH), z up from the case's underside.  A wall's plane is mapped
# from 2D (u along the wall, v = z) with w running outward through it, from
# 0.5 mm inside the wall's inner face.
WMAP = {
    'rear':  '[[1,0,0,0],[0,0,1,%.3f],[0,1,0,0],[0,0,0,1]]' % (BH + CLR - 0.5),
    'front': '[[1,0,0,0],[0,0,-1,%.3f],[0,1,0,0],[0,0,0,1]]' % (-CLR + 0.5),
    'right': '[[0,0,1,%.3f],[-1,0,0,%.3f],[0,1,0,0],[0,0,0,1]]' % (BW + CLR - 0.5, BH),
    'left':  '[[0,0,-1,%.3f],[-1,0,0,%.3f],[0,1,0,0],[0,0,0,1]]' % (XLI + 0.5, BH),
}
def stadium2d(u, z, a, b):
    r = b / 2
    return 'hull() { translate([%.3f, %.3f]) circle(r = %.3f); translate([%.3f, %.3f]) circle(r = %.3f); }' % (
        u - a / 2 + r, z, r, u + a / 2 - r, z, r)
def shape2d(w, grow=0.0):
    wall, shape, u, z, a, b = w[:6]
    if shape == 'circle':
        return 'translate([%.3f, %.3f]) circle(r = %.3f);' % (u, ZT + z, a + grow)
    if shape == 'stadium':
        return stadium2d(u, ZT + z, a + 2 * grow, b + 2 * grow)
    return 'translate([%.3f, %.3f]) square([%.3f, %.3f]);' % (
        u - a / 2 - grow, ZT + z - b / 2 - grow, a + 2 * grow, b + 2 * grow)
def in_wall(wall, body2d, w0, w1):
    return 'multmatrix(%s) translate([0, 0, %.3f]) linear_extrude(%.3f) { %s }' % (
        WMAP[wall], w0, w1 - w0, body2d)
def column2d(c, shrink=0.0, top=ZW + 1.0):
    # the slot, its two bottom corners rounded to SLOT_R
    wall, u0, u1, zb, ks = c
    a, b, z = u0 + shrink, u1 - shrink, ZT + zb
    return ('hull() { translate([%.3f, %.3f]) circle(r = %.3f); translate([%.3f, %.3f]) circle(r = %.3f); '
            'translate([%.3f, %.3f]) square([%.3f, %.3f]); }' % (
                a + SLOT_R, z + SLOT_R, SLOT_R, b - SLOT_R, z + SLOT_R, SLOT_R,
                a, z + SLOT_R, b - a, top - z - SLOT_R))
def relief(w):                   # the outside thinning round a window
    wall, shape, u, z, a, b, what, rel, keep = w
    if not rel:
        return ''
    # it stops short of the lid, and at the sides of its own slot, so the
    # wall between two slots keeps its whole thickness
    c = [c for c in COL if W.index(w) in c[4]][0]
    cap = 'translate([%.3f, 0]) square([%.3f, %.3f]);' % (c[1], c[2] - c[1], ZT + HEAD - 0.5)
    return in_wall(wall, 'intersection() { %s %s }' % (shape2d(w, rel), cap), 0.5 + keep, 0.5 + WALL + 1.0)

def outline(h, z0=0.0):
    return ('hull() for (x = [%.3f, %.3f]) for (y = [%.3f, %.3f]) '
            'translate([x, y, %.3f]) cylinder(r = %.3f, h = %.3f);' % (
                X0 + R_OUT, X1 - R_OUT, Y0 + R_OUT, Y1 - R_OUT, z0, R_OUT, h))

def step2d(c):
    # the split's step at a column: a tab rising from SPLIT to the column's
    # height, its top corners rounded and filleted into the line at its foot
    # (s above SPLIT), or a slot dropping to it, its bottom corners rounded
    # (s below SPLIT)
    wall, u0, u1, zs, ks = c
    R, zp, z = SLOT_R, ZT + SPLIT, ZT + zs
    if zs > SPLIT:
        return ('union() { hull() { translate([%.3f, %.3f]) circle(r = %.3f); translate([%.3f, %.3f]) circle(r = %.3f); '
                'translate([%.3f, %.3f]) square([%.3f, %.3f]); } '
                'difference() { translate([%.3f, %.3f]) square([%.3f, %.3f]); '
                'translate([%.3f, %.3f]) circle(r = %.3f); translate([%.3f, %.3f]) circle(r = %.3f); } }' % (
                    u0 + R, z - R, R, u1 - R, z - R, R, u0, zp - 1.0, u1 - u0, z - R - zp + 1.0,
                    u0 - R, zp - 0.01, u1 - u0 + 2 * R, R + 0.01, u0 - R, zp + R, R, u1 + R, zp + R, R))
    return column2d(c, 0.0, zp + 1.0)

# wall-local (u along the wall in board mm, e out from the wall's inside
# face, z up) to OpenSCAD's coordinates, on all four walls
WL = {
    'rear':  '[[1,0,0,0],[0,1,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (BH + CLR),
    'front': '[[1,0,0,0],[0,-1,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (-CLR),
    'right': '[[0,1,0,%.3f],[-1,0,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (BW + CLR, BH),
    'left':  '[[0,-1,0,%.3f],[-1,0,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (XLI, BH),
}
def wall_box(wall, u0, u1, e0, e1, z0, z1):
    return 'multmatrix(%s) translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        WL[wall], u0, e0, z0, u1 - u0, e1 - e0, z1 - z0)
def wall_prism(wall, u0, u1, pts):       # a profile in (e, z), run along the wall from u0 to u1
    return ('multmatrix(%s) multmatrix([[0,0,1,%.3f],[1,0,0,0],[0,1,0,0],[0,0,0,1]]) '
            'linear_extrude(%.3f) polygon([%s]);' % (
                WL[wall], u0, u1 - u0, ', '.join('[%.3f, %.3f]' % p for p in pts)))
def ring(inner, outer, z0, z1):          # a band round the inside of the walls, inner..outer out from them
    return ('translate([0, 0, %.3f]) linear_extrude(%.3f) difference() { '
            'offset(r = %.3f) translate([%.3f, %.3f]) square([%.3f, %.3f]); '
            'offset(delta = %.3f) translate([%.3f, %.3f]) square([%.3f, %.3f]); }' % (
                z0, z1 - z0, outer, XLI, -CLR, BW + CLR - XLI, BH + 2 * CLR,
                inner, XLI, -CLR, BW + CLR - XLI, BH + 2 * CLR))
def lip(cut):
    # the bottom half's lip (cut = False), its top edges chamfered in three
    # 0.2 mm steps (as the slicer would lay them), or the room the top half
    # leaves for it (cut = True), FIT longer at each end and LIP_GAP all round
    if cut:
        bands = [ring(-1.0, LIP_T + LIP_GAP, ZS - 0.5, LIP_TOP + 0.2)]
        m = -FIT
    else:
        bands = [ring(-1.0, LIP_T, ZS - 0.5, LIP_TOP - 0.6)] + [
            ring(0.1 * (k + 1), LIP_T - 0.4 * (k + 1) / 3, LIP_TOP - 0.6 + 0.2 * k, LIP_TOP - 0.4 + 0.2 * k)
            for k in range(3)]
        m = 0.0
    gaps = [wall_box(wall, g0, g1, -2.0, WALL + 1.0, ZS - 1.0, LIP_TOP + 1.0)
            for wall in ('rear', 'front', 'right', 'left') for g0, g1 in lip_gaps(wall, m)]
    return 'difference() { union() { %s } %s }' % (' '.join(bands), ' '.join(gaps))
def lower(grow):
    # everything that belongs to the bottom half: below the split line, with
    # its steps, and the lip above it.  grow > 0 widens the tabs and narrows
    # the slots, for the clearance the top half leaves round them, and makes
    # the lip the room the top half leaves for it; the flat of the line is
    # shared, so the halves sit on each other there.
    tabs = [c for c in STEPS if c[3] > SPLIT]
    slots = [c for c in STEPS if c[3] < SPLIT]
    out = ['difference() {', '  union() {',
           '    translate([%.3f, %.3f, -1]) cube([%.3f, %.3f, %.3f]);' % (X0 - 1, Y0 - 1, X1 - X0 + 2, Y1 - Y0 + 2, ZT + SPLIT + 1),
           '    ' + lip(grow > 0)]
    # the notch is the tab grown by TAB_FIT and dropped by it, so its sides
    # clear the tab by TAB_FIT and its top sits on the tab's, as the flat does
    tf = TAB_FIT if grow > 0 else 0.0
    out += ['    ' + in_wall(c[0], 'translate([0, %.3f]) offset(r = %.3f) { %s }' % (-tf, tf, step2d(c)), -0.5, WALL + 1.5) for c in tabs]
    out += ['  }']
    out += ['  ' + in_wall(c[0], 'offset(r = %.3f) { %s }' % (-grow, step2d(c)), -0.5, WALL + 1.5) for c in slots]
    out += ['}']
    return out

body = ['module body() {',
        '  // the closed case, before it is split',
        '  difference() {',
        '    ' + outline(ZW + LID),
        '    translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
            XLI, -CLR, FLOOR, BW + CLR - XLI, BH + 2 * CLR, ZW - FLOOR),
        '    // the windows']
body += ['    ' + in_wall(w[0], shape2d(w), 0.0, WALL + 1.5) + '  // ' + w[6] for w in W]
body += ['    // pockets in the inside face for the buttons\' bodies']
body += ['    ' + in_wall(pw, 'translate([%.3f, %.3f]) square([%.3f, %.3f]);' % (u0, ZT + z0, u1 - u0, z1 - z0), 0.0, 0.5 + d)
         for pw, u0, u1, z0, z1, d in POCKETS]
body += ['    // the wall thinned from outside where a plug has to reach in']
body += ['    ' + relief(w) for w in W if w[7]]
body += ['  }', '}']
# the bottom half's region exactly, and grown by the clearance for the top half
body += ['module lower0() {'] + ['  ' + l for l in lower(0.0)] + ['}',
         'module lower1() {'] + ['  ' + l for l in lower(FIT)] + ['}']

# THE USB-C CLAMP, in the west bay's rear: a block in each half, meeting on
# the split, with the female end's pocket half in each.  Board coordinates
# (y south) mapped to OpenSCAD's (Y = BH - y).
def bx(x0, x1, y0, y1, z0, z1):
    return 'translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (x0, BH - y1, z0, x1 - x0, y1 - y0, z1 - z0)
ZS_ = ZT + SPLIT
FEM_Y1 = -CLR - WALL + EXT_FACE + EXT_FEM_L       # the housing's back
PH = EXT_FEM_H / 2 + FEM_CLR                      # the pocket's half height
def stadium_y(w, h, y0, y1):
    # a stadium w x h (ends half-rounds) centred on UC, ZS_, from board y0 to y1
    return ('translate([0, %.3f, 0]) rotate([90, 0, 0]) linear_extrude(%.3f) %s' % (
        BH - y0, y1 - y0, stadium2d(UC, ZS_, w, h)))
def fem_pocket():
    hw = EXT_FEM_W / 2 + FEM_CLR
    return [stadium_y(2 * hw, 2 * PH, -CLR - WALL - 1.0, FEM_Y1 + FEM_CLR),
            # the collar's channel through the shoulder, cut to the flat
            # collar, out through the clamp's south end: the body's back
            # stands against the step on all four sides
            stadium_y(EXT_SR_W + 2 * FEM_CLR, EXT_SR_H + 2 * FEM_CLR, FEM_Y1, CL_Y1 + 1.0),
            # a lead-in round the pocket's mouth at the outside of the wall
            'hull() { %s %s }' % (stadium_y(2 * hw + 1.2, 2 * PH + 1.2, -CLR - WALL - 0.01, -CLR - WALL),
                                  stadium_y(2 * hw, 2 * PH, -CLR - WALL + 0.6, -CLR - WALL + 0.61))]
def fem_ribs(top):
    # crush ribs along the pocket's floor (bottom half) or roof (top half)
    z = ZS_ + PH if top else ZS_ - PH
    return ['translate([%.3f, %.3f, %.3f]) rotate([90, 0, 0]) cylinder(d = %.3f, h = %.3f, $fn = 16);' % (
        UC + dx, BH + CLR - 1.0, z, 2 * FEM_RIB, FEM_Y1 - (-CLR) - 2.5) for dx in (-RIB_DX, RIB_DX)]
RIB_DX = (EXT_FEM_W - EXT_FEM_H) / 2 - 0.6        # the ribs on the oval's flat floor and roof, in from its ends
# the bottom block: floor to the split, fused into the west and rear walls
clamp_lo = ['// the USB-C clamp, bottom half: the block under the female end',
            'union() { difference() { ' + bx(XLI - 0.5, CL_E, -CLR - 0.5, CL_Y1, FLOOR - 0.01, ZS_)
            + ' ' + ' '.join(fem_pocket()) + ' } ' + ' '.join(fem_ribs(False)) + ' }']
# the top block: the split to the top, clear of the bottom half's lip on the
# west wall (which is the inner LIP_T of the wall itself: 0.3 for the snap
# catch's flex inward and 0.15 more) up to the lip's top, then into the wall
LIP_ROOM = 0.45
clamp_hi = ['      // the USB-C clamp, top half: the block over the female end',
            '      union() { difference() { union() { '
            + bx(XLI + LIP_ROOM, CL_E, -CLR - 0.5, CL_Y1, ZS_, ZW + 0.01) + ' '
            + bx(XLI - 0.5, CL_E, -CLR - 0.5, CL_Y1, LIP_TOP + 0.3, ZW + 0.01)
            + ' } ' + ' '.join(fem_pocket()) + ' } ' + ' '.join(fem_ribs(True)) + ' }']
# the microSD hood (check 13): one wall-local (e, z) profile run along the
# inside of the right wall over the socket's width, fused 0.3 into the wall
HZ = ZT + HOOD_Z0
HTOP = HZ + HOOD_ROOF
hood = ['      // the microSD hood, inside: a roof over the card socket\'s mouth and a lead-in down to it',
        '      ' + wall_prism('right', HOOD_U[0], HOOD_U[1], [
            (0.3, ZT + HOOD_ZW), (0.0, ZT + HOOD_ZW), (HOOD_E, HZ), (-HOOD_IN, HZ),
            (-HOOD_IN, HTOP), (0.3, HTOP + HOOD_IN + 0.3)])]
if UC - EXT_FEM_W / 2 - FEM_CLR < XLI + LIP_ROOM + 0.8:
    print('CASE CHECK FAILED:\n  USB-C clamp: the female end does not clear the west wall\'s lip'); sys.exit(1)

# 14. THE SNAP CLIP (2026-12-14): the board's north-west corner held down.
#     A cantilever arm stands in the west bay beside the board's west edge,
#     just south of the USB-C clamp; a hook at its top reaches CLIP_HOOK over
#     the board's top, its underside CLIP_UP over it, and slopes back above,
#     so the board pushes the arm aside going in and it snaps over the edge.
#     The arm's root is sunk into the floor (a slot round it, CLIP_SKIN of
#     floor left under it) for length: the bend is spread along it.
CLIP_T, CLIP_W = 1.0, 6.0                # the arm: thick (across, x), wide (along the edge, y)
CLIP_GAP, CLIP_HOOK, CLIP_UP = 0.25, 0.5, 0.1   # off the board's edge; the hook over the board; over its top
CLIP_RAMP, CLIP_SKIN = 1.2, 0.6          # the hook's slope above, its height; the floor under the root
CLIP_Y0 = CL_Y1 + 1.0                    # south of the clamp
CLIP_Y1 = CLIP_Y0 + CLIP_W
CX1 = -CLIP_GAP; CX0 = CX1 - CLIP_T
CZ0, CZH = CLIP_SKIN, ZT + CLIP_UP
CLIP_L = CZH - CZ0                       # the arm's free length, root to hook
CLIP_DEF = CLIP_GAP + CLIP_HOOK          # how far it bends as the board goes past
CLIP_STRAIN = 1.5 * CLIP_T * CLIP_DEF / CLIP_L ** 2
if CLIP_STRAIN > 0.025:
    fails.append('snap clip: %.1f%% strain bending past the board' % (100 * CLIP_STRAIN))
for f in FP.values():
    for q in f['pads']:
        x, y = q['at'][0] - OFF, q['at'][1] - OFF
        if x - max(q['w'], q['h']) / 2 < CLIP_HOOK + 0.5 and CLIP_Y0 - 1 < y < CLIP_Y1 + 1:
            fails.append('snap clip: its hook over pad %s of %s' % (q['num'], f['ref']))
if CX0 - 1.0 < UC + EXT_SR_W / 2 + 1.0:
    fails.append('snap clip: no room to bend beside the cable')
if fails:
    print('CASE CHECK FAILED:\n  ' + '\n  '.join(fails)); sys.exit(1)
def clip_xz(pts, y0, y1):
    # an (x, z) profile run from board y0 to y1
    return 'translate([0, %.3f, 0]) rotate([90, 0, 0]) linear_extrude(%.3f) polygon([%s]);' % (
        BH - y0, y1 - y0, ', '.join('[%.3f, %.3f]' % p for p in pts))
clip_arm = clip_xz([(CX0, CZ0), (CX1, CZ0), (CX1, CZH), (CLIP_HOOK, CZH), (CLIP_HOOK, CZH + 0.3),
                    (CX1, CZH + 0.3 + CLIP_RAMP), (CX0, CZH + 0.3 + CLIP_RAMP)], CLIP_Y0, CLIP_Y1)
clip_lo = ['// the snap clip at the board\'s north-west corner (check 14)', clip_arm]
clip_cut = ['// its slot in the floor, round the arm\'s root',
            'difference() { translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]); %s }' % (
                CX0 - 0.8, BH - CLIP_Y1 - 0.8, CZ0, CX1 + 0.6 - (CX0 - 0.8), CLIP_W + 1.6, FLOOR + 1.0, clip_arm)]

tray = ['// CoCo Nano REV 6 case, the bottom half -- generated by gen_coconano_case.py; edit that, not this',
        '$fn = 64;'] + body + [
        '// everything, less the screws\' holes: clearance right through the floor,',
        '// boss and standoff, and a countersink for the flat head from below',
        'difference() {',
        'union() {',
        'intersection() { body(); lower0(); }',
        '// the snap catches: a ridge on the lip near each rear corner'] + [
        wall_prism(wall, u0, u1, snap_profile(0.0)) for wall, u0, u1 in SNAPS] + clamp_lo + clip_lo + [
    '// a fillet along the inside of every wall at the floor, under the board',
    'intersection() {',
    '  translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (XLI, -CLR, FLOOR - 0.01, BW + CLR - XLI, BH + 2 * CLR, BEAD + 0.01),
    '  difference() {',
    '    translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (XLI, -CLR, FLOOR - 0.01, BW + CLR - XLI, BH + 2 * CLR, BEAD),
    '    hull() {',
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, 0.01]);' % (XLI + BEAD, -CLR + BEAD, FLOOR - 0.01, BW + CLR - XLI - 2 * BEAD, BH + 2 * CLR - 2 * BEAD),
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, 0.01]);' % (XLI, -CLR, FLOOR + BEAD, BW + CLR - XLI, BH + 2 * CLR),
    '    }',
    '  }',
    '}',
    '// standoffs under the board\'s mounting holes H4, H5 and pillars up to',
    '// the board\'s top for the W and SW posts in the bay, each on a boss in the',
    '// floor, the screw\'s clearance through it and its head sunk from below',
    'difference() {',
    '  union() {'] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
        hx, BH - hy, FLOOR - 0.01, PD[i] if i in BAY else SO_D, (ZT if i in BAY else ZB) - FLOOR + 0.01)
    for i, (hx, hy) in enumerate(HOLES)] + [
    '    // H1, H2 and H3: plain standoffs, solid, no screw',
    ] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
        hx, BH - hy, FLOOR - 0.01, SO_D, STAND + 0.01) for hx, hy in SUPPORTS] + [
    '    translate([%.3f, %.3f, 0]) cylinder(d = %.2f, h = %.3f);' % (
        hx, BH - hy, BOSS_D, FLOOR + 1.5) for hx, hy in HOLES] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = 1.5);' % (
        hx, BH - hy, FLOOR + 1.5 - 0.01, BOSS_D, SO_D) for hx, hy in HOLES] + [
    '  }'] + [
    '}'] + ['}'] + [
    'translate([%.3f, %.3f, -1]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, CLEAR_D, (ZT if i in BAY else ZB) + 2)
    for i, (hx, hy) in enumerate(HOLES)] + [
    'translate([%.3f, %.3f, -1]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, HEAD_D, SINK + 1)
    for hx, hy in HOLES] + [
    'translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = %.3f);' % (hx, BH - hy, SINK - 0.01, HEAD_D, CLEAR_D, CSK_DEPTH + 0.01)
    for hx, hy in HOLES] + clip_cut + [
    '}']

# the top half, in place
lid = body + ['module lid() {',
       '  difference() {',
       '    union() {',
       '      difference() { body(); lower1(); }',
       '      // posts down onto the board over its mounting holes, flared into the top'] + [
    '      translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
        hx, BH - hy, ZT, PD[i], HEAD + 0.01) for i, (hx, hy) in enumerate(HOLES)] + [
    '      translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = %.3f);' % (
        hx, BH - hy, ZW - fh, PD[i], fd, fh + 0.01)
    for i, (hx, hy) in enumerate(HOLES)
    for fh, fd in [(LONE_FLARE_H, LONE_FLARE_D) if i in LONE else (FLARE_H, FLARE_D)]] + [
    '      // gussets from the lone post(s) out under the top, tapering'] + [
    '      hull() { translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]); translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]); }' % (
        HOLES[i][0] - (GUS_T / 2 if dx == 0 else 0.05), BH - HOLES[i][1] - (GUS_T / 2 if dy == 0 else 0.05), ZW - GUS_H,
        GUS_T if dx == 0 else 0.1, GUS_T if dy == 0 else 0.1, GUS_H + 0.01,
        HOLES[i][0] + dx * L - (GUS_T / 2 if dx == 0 else 0.05), BH - HOLES[i][1] - dy * L - (GUS_T / 2 if dy == 0 else 0.05), ZW - RIB_H,
        GUS_T if dx == 0 else 0.1, GUS_T if dy == 0 else 0.1, RIB_H + 0.01)
    for i, side, dx, dy, L in GUSSETS] + [
    '      // the posts near a wall moulded into it: a brace as wide as the post,',
    '      // FIT clear of the wall beside the lip, run into the wall above it'] + [
    '      hull() { translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f); translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]); }' % (
        HOLES[i][0], BH - HOLES[i][1], z0, w, z1 - z0, x0, BH - y1, z0, x1 - x0, y1 - y0, z1 - z0)
    for i, sides, r_, w in WEBS
    for z0, z1, (x0, x1, y0, y1) in ((ZT + 0.5, LIP_TOP + 0.2, r_), (LIP_TOP + 0.2, ZW + 0.01, brace(i, sides, w, -FUSE)))] + [
    '      // ribs under the top: round the inside of the walls, either side',
    '      // of the vent band, and between its two groups',
    '      difference() {',
    '        translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        XLI, -CLR, ZW - RIB_H, BW + CLR - XLI, BH + 2 * CLR, RIB_H + 0.01),
    '        translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        XLI + RIB_T, -CLR + RIB_T, ZW - RIB_H - 1, BW + CLR - XLI - 2 * RIB_T, BH + 2 * CLR - 2 * RIB_T, RIB_H + 2),
    '      }'] + [
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        XLI, BH - yb - RIB_T / 2, ZW - RIB_H, BW + CLR - XLI, RIB_T, RIB_H + 0.01)
    for yb in (VENT_Y[0] - 1.5, VENT_Y[1] + 1.5)] + [
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        VENT_MID - RIB_T / 2, BH - VENT_Y[1] - 1.5, ZW - RIB_H, RIB_T, VENT_Y[1] - VENT_Y[0] + 3.0, RIB_H + 0.01)] + clamp_hi + hood + [
    '    }']
lid += ['    // the grooves the snap ridges on the bottom half click into'] + [
    '    ' + wall_prism(wall, u0 - 0.5, u1 + 0.5, snap_profile(SNAP_CLR)) for wall, u0, u1 in SNAPS] + [
    '    // a pilot up each post for the screw from below; the top stays whole'] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, ZT - 1, PILOT, PILOT_DEPTH + 1)
    for hx, hy in HOLES] + [
    '    // vents toward the rear: two groups of side-to-side slots, one over each half'] + [
    '    hull() for (x = [%.3f, %.3f]) translate([x, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
        gx0 + VENT_W / 2, gx1 - VENT_W / 2, BH - y - VENT_W / 2, ZW - 1, VENT_W, LID + 2)
    for gx0, gx1 in VENT_GROUPS for y in VENTS] + [
    '  }',
    '}']
lid_asm = ['// CoCo Nano REV 6 case, the top half in place -- generated by gen_coconano_case.py',
           '$fn = 64;'] + lid + ['lid();']
lid_print = ['// CoCo Nano REV 6 case, the top half as it prints: top down, walls and posts up',
             '// -- generated by gen_coconano_case.py; edit that, not this',
             '$fn = 64;'] + lid + [
             'translate([0, %.3f, %.3f]) rotate([180, 0, 0]) lid();' % (Y0 + Y1, ZW + LID)]

import shutil
OUT = [('coconano_case', tray), ('coconano_lid', lid_print), ('coconano_lid_assembled', lid_asm)]
for name, lines in OUT:
    open(os.path.join(HERE, name + '.scad'), 'w').write('\n'.join(lines) + '\n')
HAVE_SCAD = bool(shutil.which('openscad'))
if HAVE_SCAD:
    for name, lines in OUT:
        subprocess.run(['openscad', '-q', '-o', os.path.join(HERE, name + '.stl'),
                        os.path.join(HERE, name + '.scad')], check=True)
    os.remove(os.path.join(HERE, 'coconano_lid_assembled.scad'))
json.dump({'floor': FLOOR, 'board_underside': ZB, 'board_top': ZT, 'split': ZT + SPLIT, 'wall_top': ZW,
           'lid_top': ZW + LID, 'screws': 'M3 x %g, four, up through the floor into the top half\'s posts' % SCREW},
          open(os.path.join(HERE, 'coconano_case.json'), 'w'), indent=1)
print('case %.1f x %.1f x %.1f mm (bottom half %.1f + top half %.1f), board top %.1f mm up, %.1f mm over it to the top'
      % (X1 - X0, Y1 - Y0, ZW + LID, ZT + SPLIT, ZW + LID - ZT - SPLIT, ZT, HEAD))
print('  split %.1f mm over the board, stepping at: %s' % (SPLIT, ', '.join(
    '%s %.1f' % (' + '.join(W[k][6] for k in c[4]), c[3]) for c in STEPS) or 'nowhere'))
for w in W:
    a0, a1, b0, b1 = extent(w)
    s_ = [c for c in COL if W.index(w) in c[4]][0][3]
    print('  %-5s %-36s %5.1f x %4.1f mm, %4.1f-%4.1f mm over the board, split at %4.1f%s' % (
        w[0], w[6], a1 - a0, b1 - b0, b0, b1, s_, '' if b0 < s_ < b1 else ' (whole in the %s half)' % ('top' if s_ <= b0 else 'bottom')))
print('  screws: four M3 x %g from below, %.1f mm into the top half\'s posts; %d vent slots in each of two groups'
      % (SCREW, SINK + SCREW - ZT, len(VENTS)))
for name, d in PROUD.items():
    print('  %s: %.1f mm round hole, %.1f mm up; the body in a %.1f mm pocket in the wall' % (name, BTN_HOLE, BTN_Z, d))
print('  top half posts: ' + ', '.join('%s %.1f mm' % (NAMES[i], d) for i, d in enumerate(PD)))
print('  gussets: ' + (', '.join('%s %s %.1f mm' % (NAMES[i], side, L) for i, side, dx, dy, L in GUSSETS) or 'none'))
print('  posts moulded into the walls: ' + (', '.join('%s %s %.1f mm' % (NAMES[i], '+'.join(sides), w) for i, sides, r_, w in WEBS) or 'none'))
print('  microSD hood, inside: roof %.1f mm over the socket (%.1f mm over the board), %.1f mm in from the wall, %.1f mm wide; lead-in from the window\'s top edge'
      % (HOOD_CLR, HOOD_Z0, HOOD_IN, SD_W))
print('  thinnest wall where a plug needs it thinned: %.1f mm; step corners rounded %.1f mm' % (min(w[8] for w in W if w[7]), SLOT_R))
print('  west bay %.1f mm; USB-C clamp %.1f x %.1f mm at its rear for a %.1f x %.1f x %.1f mm female end, centre %.1f mm up (on the split), east wall %.1f mm'
      % (XW, CL_E - XLI, CL_Y1 + CLR, EXT_FEM_W, EXT_FEM_H, EXT_FEM_L, ZT + SPLIT, CL_E - (UC + EXT_FEM_W / 2 + FEM_CLR)))
print('  snap clip: %.1f mm arm %.1f mm wide at board y %.1f-%.1f, hook %.1f mm over the board\'s west edge; %.1f mm free, %.1f%% strain going past'
      % (CLIP_T, CLIP_W, CLIP_Y0, CLIP_Y1, CLIP_HOOK, CLIP_L, 100 * CLIP_STRAIN))
print('  USB-C cable: %.1f mm corridor between H1 and the DevKitC; SW post at %.1f, %.1f (board coordinates), H1-H3 plain standoffs'
      % (CORR_Y1 - CORR_Y0, HOLES[SWI][0], HOLES[SWI][1]))
if HAVE_SCAD:
    print('wrote coconano_case.scad/.stl, coconano_lid.scad/.stl, coconano_lid_assembled.stl')
else:
    print('wrote the .scad files only: the .stl files need openscad, which is not installed')
    sys.exit(2)
