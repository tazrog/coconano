#!/usr/bin/env python3
"""The case for the CoCo Nano board REV 6 (100 x 100 mm): a bottom half and a
top half, tight to the board, a close-fitting window for every connector.

    python3 gen_rev6_case.py      writes rev6_case.scad / .stl (the bottom
                                  half), rev6_lid.scad / .stl (the top half,
                                  upside down as it prints) and
                                  rev6_lid_assembled.stl (the top half in
                                  place, for the renders); needs
                                  openscad.  ../coconanopcb/render.py then
                                  renders the board in it.

Read from ../coconanopcb/board_geometry.json, so the windows follow the parts
if the board changes.  The heights of the parts above the board are the ones
../coconanopcb/render.py draws them at (PARTS below).

HOW IT GOES TOGETHER.  The case is split into two halves, the way a CoCo 2's
is, and the split line goes through the middle of every port's window: the
lower half of each window is in the bottom half, the upper half in the top.
Everywhere else the line runs round the case SPLIT over the board's top, and
it steps up where a window's centre is higher (the joystick sockets): the
bottom half rises there as a tab and the top half has a notch to match.  A
window whose centre is within SNAP of SPLIT is split on SPLIT itself, as long
as the part in it still drops past the line (checked).  So the board, with
everything that pokes into or through a wall (the DIN sockets' rings, the
headphone barrel, the two buttons' plungers), drops into the bottom half from
above, and the top half comes down over it.

The two buttons, RESET and DISPLAY, are not ports: each keeps its plain round
hole with the pocket for the switch's body, and the split line simply passes
through it, as it did through the old slot and tongue.  The Tang Nano HDMI and
the Pico micro-USB each sit over a lower opening (the DISPLAY button, the
USB-C cable slot) whose split their own column has to share, so each of those
two windows is whole in the top half; neither socket reaches into the wall,
so the top half comes down past them.

The two halves screw together from UNDERNEATH, as a real CoCo 2's do, so the
top is left clean for its vents.  The top half carries five posts, one over each of
the board's mounting holes (H1-H5).  Five M3 x 16 countersunk screws go up through the
bottom half's floor (flat heads in countersinks), through its standoffs and
the board, and thread into 2.5 mm pilots in the top half's posts: each one
clamps the board between a standoff and a post and holds the halves together.

The top has two groups of vent slots toward the rear, one over each half of
the case, the slots running side to side, over the same band the old
front-to-back slots covered.

  rear   Pico micro-USB (the keyboard's OTG plug) over the USB-C cable slot,
         Tang Nano HDMI over the DISPLAY button, JOY LEFT, JOY RIGHT
  right  PHONES, microSD card
  front  RESET

Where a plug has to reach a socket through the wall, the wall is thinned from
the outside round the window (RELIEF) so the plug seats: 1 mm of wall left at
the HDMI, the micro-USB and the DIN sockets, 0.8 mm at the microSD card, and
0.5 mm round the two buttons, which hang 1.3 mm past the board's edge so
their plungers stand out of the case for a fingertip.

The USB-C cable.  The Nano's USB-C faces the front; a short USB-C cable with a
90 degree plug goes in there with its cable leaving to the WEST, runs under
the Pico (between its two header rows: the Pico stands 8.5 mm up on them),
and leaves through the cable slot in the rear wall under the Pico's micro-USB.
Lay it in the lower half of its window before the top half goes on.

Every check runs before anything is written; a failure writes nothing.
"""
import json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
GEO = os.path.join(HERE, '..', 'coconanopcb', 'board_geometry.json')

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
ZB = FLOOR + STAND           # board underside
ZT = ZB + PCB                # board top
ZW = ZT + HEAD               # wall top = the lid's underside
X0, X1 = -CLR - WALL, BW + CLR + WALL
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
#   wall   'rear' (y = 0), 'front' (y = BH), 'right' (x = BW)
#   u      position along the wall in board mm (x for rear / front, y for right)
#   z      height of the window's centre above the board's top
#   shape  'rect': a x b, width x height;  'circle': radius a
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
# the USB-C cable, up to 5 mm thick, lying on the board under the Pico
i = window('rear', 'rect', px, 2.75, 6.0, 6.5, 'USB-C cable, under the Pico', 0, 0)
PARTS.append((i, px - 2.5, px + 2.5, 0.0, 5.0))
# Tang Nano HDMI, 15 x 6 mm at 12.6-18.6 mm up
i = window('rear', 'rect', nx, 15.6, 17.0, 8.0, 'Tang Nano HDMI', 3.0, KEEP)
PARTS.append((i, nx - 7.5, nx + 7.5, 12.6, 18.6))
FLUSH[i] = 'U1'
# The two buttons: the owner's 6 x 6 mm right-angle tactiles (the ones REV 3
# used, on the PTS645 footprint), with ROUND plungers long enough to reach out
# through the wall.  Each gets a plain round hole on the plunger's axis, as the
# REV 3 case had (5 mm, the plunger's centre 3.5 mm up), and no dimple.  The
# board hangs each switch 1.3 mm past its edge, so the switch's body pokes a
# little into the wall: a POCKET in the wall's inside face takes it, deep
# enough for the body and no deeper.
BTN_HOLE, BTN_Z = 5.0, 3.5               # hole, and the plunger's centre above the board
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
i = window('right', 'circle', jy, 3.0, 3.5, 0, 'PHONES', 0, 0)
PARTS.append((i, jy - 3.0, jy + 3.0, 0.0, 6.0))
# the microSD card: 11 mm wide, in the module's socket about 2-3 mm up
# (module 0.15 off the board, 1.6 thick, socket 1.8 tall)
cy = at('J5')[1] + 8.877
i = window('right', 'rect', cy, 2.8, 13.0, 4.0, 'microSD card', 4.0, KEEP)
PARTS.append((i, cy - 5.5, cy + 5.5, 1.75, 3.55))
# RESET
button('front', 'SW1', 'RESET')

def extent(w):                   # u0, u1, z0, z1 of a window
    wall, shape, u, z, a, b = w[:6]
    if shape == 'circle':
        return u - a, u + a, z - a, z + a
    return u - a / 2, u + a / 2, z - b / 2, z + b / 2

# windows on one wall that overlap along it share one slot (a COLUMN): from
# the lowest window's centre up to the top of the wall, as wide as all of them
cols = []
for wall in ('rear', 'front', 'right'):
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
    if abs(zb - SPLIT) <= SNAP:
        zb = SPLIT                       # split on the line itself: no step
    COL.append((wall, u0 - POST, u1 + POST, zb, ks))
STEPS = [c for c in COL if c[3] != SPLIT]

HOLES = [at('H%d' % i) for i in range(1, 6)]
SO_D, PILOT = 6.5, 2.5                   # standoff, and an M3 self-tapping pilot
POST_D, CLEAR_D, HEAD_D = 7.0, 3.4, 6.8  # lid posts (at least), the screw's clearance, the countersink's mouth
POST_MAX = 8.5                           # a post grows to this where its neighbours leave room
WEB_T, WEB_REACH = 2.0, 6.0              # webs from posts within WEB_REACH of a wall to the wall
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
VENT_W, VENT_PITCH, VENT_Y = 1.8, 4.0, (12.0, 42.0)
VENT_X, VENT_GAP = (5.0, 95.0), 6.0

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
for wall in ('rear', 'front', 'right'):
    sp = sorted((c[1], c[2]) for c in COL if c[0] == wall)
    for (a0, a1), (b0, b1) in zip(sp, sp[1:]):
        if b0 - a1 < 3.0: fails.append('%s wall: %.1f mm sliver between slots' % (wall, b0 - a1))
    end = BH if wall == 'right' else BW
    if sp and (sp[0][0] < 3.0 or end - sp[-1][1] < 3.0): fails.append('%s wall: slot too near a corner' % wall)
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
for i, (hx, hy) in enumerate(HOLES):
    for ref, f in FP.items():
        if ref == 'H%d' % (i + 1) or ref in ('U1', 'U2'):
            continue                     # modules stand 8.5 mm up: the standoff is under the board anyway
        for p in f['pads']:
            dx, dy = p['at'][0] - OFF - hx, p['at'][1] - OFF - hy
            if (dx * dx + dy * dy) ** 0.5 < SO_D / 2 + max(p['w'], p['h']) / 2 + 0.3:
                fails.append('standoff H%d touches %s pad %s' % (i + 1, ref, p['num']))
# 6. the lid's posts come down onto the board: clear of every part's courtyard,
#    and of the Nano's USB-C plug and its cable (drawn in render.py, not
#    footprints): the plug 11 mm wide, 27.9-35.5 mm south of the Nano's
#    centre; the cable west from it to the Pico's centre line
ncx, ncy = at('U1')
EXTRA = {'USB-C plug': (ncx - 5.5, ncx + 5.5, ncy + 27.9, ncy + 35.5),
         'USB-C cable': (px - 2.0, ncx - 5.5, ncy + 31.7 - 2.0, ncy + 31.7 + 2.0)}
#    Each post is as thick as its neighbours allow, from POST_D up to
#    POST_MAX, so the screw's pilot has as much plastic round it as there is
#    room for.
def post_room(i):
    hx, hy = HOLES[i]
    others = {ref: box(ref) for ref in FP if ref != 'H%d' % (i + 1)}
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
        fails.append('lid post H%d: room for only %.1f mm' % (i + 1, d))
    PD.append(max(d, POST_D))
# 6b. a web from each post near a wall to that wall, under the lid, so the
#     post is not a lone pillar: WEB_T thick, from the post's centre to FIT
#     short of the wall, clear of every part's courtyard by 0.3 mm
WEBS = []
for i, (hx, hy) in enumerate(HOLES):
    for side, dist in (('left', hx), ('right', BW - hx), ('rear', hy), ('front', BH - hy)):
        if dist > WEB_REACH:
            continue
        if side == 'left':  r_ = (-CLR + FIT, hx, hy - WEB_T / 2, hy + WEB_T / 2)
        if side == 'right': r_ = (hx, BW + CLR - FIT, hy - WEB_T / 2, hy + WEB_T / 2)
        if side == 'rear':  r_ = (hx - WEB_T / 2, hx + WEB_T / 2, -CLR + FIT, hy)
        if side == 'front': r_ = (hx - WEB_T / 2, hx + WEB_T / 2, hy, BH + CLR - FIT)
        others = {ref: box(ref) for ref in FP if ref != 'H%d' % (i + 1)}
        others.update(EXTRA)
        if all(r_[1] + 0.3 <= l or r_[0] - 0.3 >= rr or r_[3] + 0.3 <= t or r_[2] - 0.3 >= b
               for l, rr, t, b in others.values()):
            WEBS.append((i, side, r_))
# 6c. gussets for the posts with no web, each arm cut short to stay 0.3 mm
#     clear of every courtyard; an arm shorter than the flare is dropped
GUSSETS = []
LONE = [i for i in range(len(HOLES)) if not any(w[0] == i for w in WEBS)]
for i in LONE:
    hx, hy = HOLES[i]
    others = {ref: box(ref) for ref in FP if ref != 'H%d' % (i + 1)}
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
        fails.append('lid post H%d: room for only %d gussets' % (i + 1, len([g for g in GUSSETS if g[0] == i])))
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
#     its USB-C, 15.9 mm, and the 90 degree plug in it, 17.1 mm, at its south)
if HEAD - RIB_H < TALLEST + 0.5:
    fails.append('ribs under the lid come within %.1f mm of the DIN sockets' % (HEAD - RIB_H - TALLEST))
TALL = [(box('J1'), 19.5), (box('J2'), 19.5), ((nx - 7.5, nx + 7.5, 0.0, 12.5), 18.6)]
TALL += [(box('U1'), 15.9), (EXTRA['USB-C plug'], 17.1)]   # the Nano's USB-C end, and the plug in it
for i, (hx, hy) in enumerate(HOLES):
    for (l, rr, t, b), h in TALL:
        fh, fd = (LONE_FLARE_H, LONE_FLARE_D) if i in LONE else (FLARE_H, FLARE_D)
        if h <= HEAD - fh:
            continue                     # below the flare: the post itself, checked in 6
        rf = PD[i] / 2 + max(0.0, h - (HEAD - fh)) / fh * (fd - PD[i]) / 2
        nx_ = min(max(hx, l), rr); ny_ = min(max(hy, t), b)
        if ((hx - nx_) ** 2 + (hy - ny_) ** 2) ** 0.5 < rf + 0.5:
            fails.append('lid post H%d flare hits a part %.1f mm tall' % (i + 1, h))
# 9. the vents stay over the board, clear of the lid's posts
VENTS = []                               # slot rear edges, y from the board's rear
y = VENT_Y[0]
while y + VENT_W <= VENT_Y[1] + 0.01:
    VENTS.append(y); y += VENT_PITCH
VENT_GROUPS = ((VENT_X[0], BW / 2 - VENT_GAP / 2), (BW / 2 + VENT_GAP / 2, VENT_X[1]))
for i, (hx, hy) in enumerate(HOLES):
    if VENT_Y[0] - PD[i] / 2 - 1 < hy < VENT_Y[1] + PD[i] / 2 + 1:
        fails.append('vents over the lid post at H%d' % (i + 1))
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
}
def shape2d(w, grow=0.0):
    wall, shape, u, z, a, b = w[:6]
    if shape == 'circle':
        return 'translate([%.3f, %.3f]) circle(r = %.3f);' % (u, ZT + z, a + grow)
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

def lower(grow):
    # everything that belongs to the bottom half: below the split line, with
    # its steps.  grow > 0 widens the tabs and narrows the slots, for the
    # clearance the top half leaves round them; the flat of the line is
    # shared, so the halves sit on each other there.
    tabs = [c for c in STEPS if c[3] > SPLIT]
    slots = [c for c in STEPS if c[3] < SPLIT]
    out = ['difference() {', '  union() {',
           '    translate([%.3f, %.3f, -1]) cube([%.3f, %.3f, %.3f]);' % (X0 - 1, Y0 - 1, X1 - X0 + 2, Y1 - Y0 + 2, ZT + SPLIT + 1)]
    out += ['    ' + in_wall(c[0], 'offset(r = %.3f) { %s }' % (grow, step2d(c)), -0.5, WALL + 1.5) for c in tabs]
    out += ['  }']
    out += ['  ' + in_wall(c[0], 'offset(r = %.3f) { %s }' % (-grow, step2d(c)), -0.5, WALL + 1.5) for c in slots]
    out += ['}']
    return out

body = ['module body() {',
        '  // the closed case, before it is split',
        '  difference() {',
        '    ' + outline(ZW + LID),
        '    translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
            -CLR, -CLR, FLOOR, BW + 2 * CLR, BH + 2 * CLR, ZW - FLOOR),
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

tray = ['// CoCo Nano REV 6 case, the bottom half -- generated by gen_rev6_case.py; edit that, not this',
        '$fn = 64;'] + body + [
        '// everything, less the screws\' holes: clearance right through the floor,',
        '// boss and standoff, and a countersink for the flat head from below',
        'difference() {',
        'union() {',
        'intersection() { body(); lower0(); }',
    '// a fillet along the inside of every wall at the floor, under the board',
    'intersection() {',
    '  translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (-CLR, -CLR, FLOOR - 0.01, BW + 2 * CLR, BH + 2 * CLR, BEAD + 0.01),
    '  difference() {',
    '    translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (-CLR, -CLR, FLOOR - 0.01, BW + 2 * CLR, BH + 2 * CLR, BEAD),
    '    hull() {',
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, 0.01]);' % (-CLR + BEAD, -CLR + BEAD, FLOOR - 0.01, BW + 2 * CLR - 2 * BEAD, BH + 2 * CLR - 2 * BEAD),
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, 0.01]);' % (-CLR, -CLR, FLOOR + BEAD, BW + 2 * CLR, BH + 2 * CLR),
    '    }',
    '  }',
    '}',
    '// standoffs under the board\'s five mounting holes, each on a boss in the',
    '// floor, the screw\'s clearance through it and its head sunk from below',
    'difference() {',
    '  union() {'] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
        hx, BH - hy, FLOOR - 0.01, SO_D, STAND + 0.01) for hx, hy in HOLES] + [
    '    translate([%.3f, %.3f, 0]) cylinder(d = %.2f, h = %.3f);' % (
        hx, BH - hy, BOSS_D, FLOOR + 1.5) for hx, hy in HOLES] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = 1.5);' % (
        hx, BH - hy, FLOOR + 1.5 - 0.01, BOSS_D, SO_D) for hx, hy in HOLES] + [
    '  }'] + [
    '}'] + ['}'] + [
    'translate([%.3f, %.3f, -1]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, CLEAR_D, ZB + 2)
    for hx, hy in HOLES] + [
    'translate([%.3f, %.3f, -1]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, HEAD_D, SINK + 1)
    for hx, hy in HOLES] + [
    'translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = %.3f);' % (hx, BH - hy, SINK - 0.01, HEAD_D, CLEAR_D, CSK_DEPTH + 0.01)
    for hx, hy in HOLES] + ['}']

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
    '      // webs tying the posts near a wall to the wall'] + [
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        x0, BH - y1, ZT + 0.5, x1 - x0, y1 - y0, HEAD - 0.5 + 0.01) for i, side, (x0, x1, y0, y1) in WEBS] + [
    '      // ribs under the top: round the inside of the walls, either side',
    '      // of the vent band, and between its two groups',
    '      difference() {',
    '        translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        -CLR, -CLR, ZW - RIB_H, BW + 2 * CLR, BH + 2 * CLR, RIB_H + 0.01),
    '        translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        -CLR + RIB_T, -CLR + RIB_T, ZW - RIB_H - 1, BW + 2 * CLR - 2 * RIB_T, BH + 2 * CLR - 2 * RIB_T, RIB_H + 2),
    '      }'] + [
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        -CLR, BH - yb - RIB_T / 2, ZW - RIB_H, BW + 2 * CLR, RIB_T, RIB_H + 0.01)
    for yb in (VENT_Y[0] - 1.5, VENT_Y[1] + 1.5)] + [
    '      translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (
        BW / 2 - RIB_T / 2, BH - VENT_Y[1] - 1.5, ZW - RIB_H, RIB_T, VENT_Y[1] - VENT_Y[0] + 3.0, RIB_H + 0.01),
    '    }']
lid += ['    // a pilot up each post for the screw from below; the top stays whole'] + [
    '    translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, ZT - 1, PILOT, PILOT_DEPTH + 1)
    for hx, hy in HOLES] + [
    '    // vents toward the rear: two groups of side-to-side slots, one over each half'] + [
    '    hull() for (x = [%.3f, %.3f]) translate([x, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
        gx0 + VENT_W / 2, gx1 - VENT_W / 2, BH - y - VENT_W / 2, ZW - 1, VENT_W, LID + 2)
    for gx0, gx1 in VENT_GROUPS for y in VENTS] + [
    '  }',
    '}']
lid_asm = ['// CoCo Nano REV 6 case, the top half in place -- generated by gen_rev6_case.py',
           '$fn = 64;'] + lid + ['lid();']
lid_print = ['// CoCo Nano REV 6 case, the top half as it prints: top down, walls and posts up',
             '// -- generated by gen_rev6_case.py; edit that, not this',
             '$fn = 64;'] + lid + [
             'translate([0, %.3f, %.3f]) rotate([180, 0, 0]) lid();' % (Y0 + Y1, ZW + LID)]

import shutil
OUT = [('rev6_case', tray), ('rev6_lid', lid_print), ('rev6_lid_assembled', lid_asm)]
for name, lines in OUT:
    open(os.path.join(HERE, name + '.scad'), 'w').write('\n'.join(lines) + '\n')
HAVE_SCAD = bool(shutil.which('openscad'))
if HAVE_SCAD:
    for name, lines in OUT:
        subprocess.run(['openscad', '-q', '-o', os.path.join(HERE, name + '.stl'),
                        os.path.join(HERE, name + '.scad')], check=True)
    os.remove(os.path.join(HERE, 'rev6_lid_assembled.scad'))
json.dump({'floor': FLOOR, 'board_underside': ZB, 'board_top': ZT, 'split': ZT + SPLIT, 'wall_top': ZW,
           'lid_top': ZW + LID, 'screws': 'M3 x %g, five, up through the floor into the top half\'s posts' % SCREW},
          open(os.path.join(HERE, 'rev6_case.json'), 'w'), indent=1)
print('case %.1f x %.1f x %.1f mm (bottom half %.1f + top half %.1f), board top %.1f mm up, %.1f mm over it to the top'
      % (X1 - X0, Y1 - Y0, ZW + LID, ZT + SPLIT, ZW + LID - ZT - SPLIT, ZT, HEAD))
print('  split %.1f mm over the board, stepping at: %s' % (SPLIT, ', '.join(
    '%s %.1f' % (' + '.join(W[k][6] for k in c[4]), c[3]) for c in STEPS) or 'nowhere'))
for w in W:
    a0, a1, b0, b1 = extent(w)
    s_ = [c for c in COL if W.index(w) in c[4]][0][3]
    print('  %-5s %-36s %5.1f x %4.1f mm, %4.1f-%4.1f mm over the board, split at %4.1f%s' % (
        w[0], w[6], a1 - a0, b1 - b0, b0, b1, s_, '' if b0 < s_ < b1 else ' (whole in the %s half)' % ('top' if s_ <= b0 else 'bottom')))
print('  screws: five M3 x %g from below, %.1f mm into the top half\'s posts; %d vent slots in each of two groups'
      % (SCREW, SINK + SCREW - ZT, len(VENTS)))
for name, d in PROUD.items():
    print('  %s: %.1f mm round hole, %.1f mm up; the body in a %.1f mm pocket in the wall' % (name, BTN_HOLE, BTN_Z, d))
print('  top half posts: ' + ', '.join('H%d %.1f mm' % (i + 1, d) for i, d in enumerate(PD)))
print('  gussets: ' + (', '.join('H%d %s %.1f mm' % (i + 1, side, L) for i, side, dx, dy, L in GUSSETS) or 'none'))
print('  webs, post to wall: ' + (', '.join('H%d %s' % (i + 1, side) for i, side, r_ in WEBS) or 'none'))
print('  thinnest wall where a plug needs it thinned: %.1f mm; step corners rounded %.1f mm' % (min(w[8] for w in W if w[7]), SLOT_R))
if HAVE_SCAD:
    print('wrote rev6_case.scad/.stl, rev6_lid.scad/.stl, rev6_lid_assembled.stl')
else:
    print('wrote the .scad files only: the .stl files need openscad, which is not installed')
    sys.exit(2)
