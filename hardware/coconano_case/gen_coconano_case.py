#!/usr/bin/env python3
"""The case for the CoCo Nano board REV 7 (100 x 100 mm), in THREE parts
(2026-12-18): a TOP, a BACK panel and a BOTTOM, snapped together, with one
screw.

    python3 gen_coconano_case.py      writes, each as it prints:
        coconano_lid.scad / .stl      the top, upside down
        coconano_back.scad / .stl     the back panel, flat, outside face down
        coconano_case.scad / .stl     the bottom, flat
      and, in place for the renders (../coconano_pcb/render.py),
        coconano_lid_assembled.stl    the top
        coconano_case_assembled.stl   the bottom and the back panel together
      needs openscad.

Read from ../coconano_pcb/board_geometry.json, so the windows follow the parts
if the board changes.  The heights of the parts above the board are the ones
../coconano_pcb/render.py draws them at (PARTS below).

THE PARTS.
  TOP     the bulk of it: the top, the front, west and east walls, all the
          way down to the table.  The east wall has the PHONES and microSD
          windows, and inside it the microSD hood.  One post comes down from
          the top onto the board at its centre hole H2.  The rear is open:
          the walls stop at the inside of the back (YR).
  BACK    the whole rear face, its rounded corners included: every rear
          window (USB-C power, the Pico's micro-USB, HDMI, DISPLAY, the
          joysticks), and on its inside the USB-C TUNNEL.  It slides on to
          the rear of the top, over the rear connectors, and two fins on its
          inside snap into grooves in the top's west and east walls.
  BOTTOM  a plate.  It sits inside the foot of the top's walls (thinned from
          inside, RECESS, so the plate's top edge stops against the step),
          and under the back panel, whose bottom edge it locks: a rib along
          its rear edge in a groove under the panel.  Ridges round its edge
          snap into grooves in the walls.  It carries the standoffs and, in
          the west bay, the FORK behind the USB-C female end.

Every joint is inside: from outside the case is smooth, with only the seam
round the back panel and the plate's underside.  Each snap has 45 degree faces
both ways, so it pulls apart by hand (the screw out first).

THE SCREW.  One M3 x 16 countersunk, up through the bottom at H2, the board's
centre hole, into a pilot in the top's post: board clamped between the
standoff and the post, the three parts held together.  H1, H3, H4 and H5 are
plain standoffs under the board.

THE USB-C POWER PORT.  As before (2026-12-11) a 90 degree USB-C extension,
its right-angle male end in the Nano's USB-C with the cable leaving west into
the west bay (XW: the case is 0.6 in wider than the board there), its
straight female end at the bay's rear.  That end now slides into a TUNNEL on
the back panel's inside, from inside, port first, until it stops on a LIP at
the outside face; the lip's opening passes the plug's metal shell with room
round it.  When the bottom goes on, its fork stands behind the female end
round its collar, so pushing a plug in cannot push it back.  The tunnel is
TUN_CLR bigger than the end all round (measured 0.44 x 0.22 in, a flat oval,
0.63 in long), so it slides; the lip and the fork hold it.

ASSEMBLY.
  1. The extension's right-angle end into the Nano's USB-C.
  2. The top upside down.  The board in, parts down, SHIFT west of its place
     (the room is the west bay), then slid east: the PHONES barrel goes into
     its hole and the microSD socket under the hood.
  3. The extension's female end into the back panel's tunnel from inside.
  4. The back panel slid on to the rear, over the connectors, until its fins
     click.
  5. The bottom pressed on until it clicks: the fork behind the female end,
     the rib under the back panel.
  6. The screw, from below, at the middle.

PRINTING (PLA).  The top upside down, the back panel flat on its outside
face (2026-12-18: it stood on its bottom edge; flat, the outside face is the
smooth bed side, every window and the tunnel come out true, and it cannot
tip over), the bottom flat.  No supports: every overhang is 45 degrees or a
short bridge.  The back panel's fins stand up from it, so they bend across
their layers, but only 0.8% (checked: under 1.2%).

Every check runs before anything is written; a failure writes nothing.
"""
import json, os, shutil, subprocess, sys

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
WALL = 2.5
FLOOR = 2.0      # the bottom plate
STAND = 4.0      # plate to the board's underside: clears the solder joints
PCB = 1.6
HEAD = 22.0      # board top to the top's underside: the DIN sockets are 19.5
LID = 2.5        # the top
R_OUT = 2.5      # outer corner radius
ZB = FLOOR + STAND           # board underside
ZT = ZB + PCB                # board top
ZW = ZT + HEAD               # the top's underside
XW = 0.6 * 25.4              # the west bay
XLI = -CLR - XW              # the west wall's inside face
XRI = BW + CLR               # the east wall's
YR = -CLR                    # the back panel's inside face; the top's walls end here
YF = BH + CLR                # the front wall's inside face
X0, X1 = XLI - WALL, XRI + WALL
Y0, Y1 = YR - WALL, YF + WALL
KEEP = 1.2       # the thinnest wall, three lines of a 0.4 mm nozzle

# --- the windows ----------------------------------------------------------------
# A window: (wall, shape, u, z, a, b, what, relief, keep)
#   wall   'rear' (the back panel), 'right' (the top's east wall)
#   u      position along the wall in board mm (x for rear, y for right)
#   z      height of the window's centre above the board's top
#   shape  'rect': a x b;  'circle': radius a;  'stadium': a x b, half-round ends
#   relief extra size of the outside thinning round it (0: none), to `keep`
# The part's own cross-section in the wall is in PARTS: (window, u0, u1, z0,
# z1), checked to sit inside its window with at least 0.3 mm all round.
# (2026-12-18: the back panel is flush round every window, at the owner's
# word: no outside thinning round the micro-USB, HDMI or joystick windows, so
# a plug's moulding stops on the panel's 2.5 mm face)
px, _ = pads_mean('U2')                  # the Pico's centre line
nx, _ = pads_mean('U1')                  # the Tang Nano's
W = []; PARTS = []
def window(*a):
    W.append(a); return len(W) - 1
i = window('rear', 'rect', px, 13.4, 10.0, 4.8, 'Pico micro-USB (keyboard OTG plug)', 0, 0)
PARTS.append((i, px - 4.0, px + 4.0, 12.0, 14.8))
FLUSH = {i: 'U2'}                        # sockets that stop at the board's edge
i = window('rear', 'rect', nx, 15.6, 17.0, 8.0, 'Tang Nano HDMI', 0, 0)
PARTS.append((i, nx - 7.5, nx + 7.5, 12.6, 18.6))
FLUSH[i] = 'U1'
# the DISPLAY button: the owner's 6 x 6 mm right-angle tactile, a round
# plunger out through a plain round hole, and the switch's body (1.3 mm past
# the board's edge) in a pocket in the panel's inside face
BTN_HOLE, BTN_Z = 5.5, 3.5
BTN_PLUNGER = 4.0
BODY_W, BODY_H = 6.0, 7.0
BUTTONS = []; POCKETS = []
def button(wall, ref, name):
    c = sum(box(ref)[:2]) / 2
    l, r, t, b = box(ref)
    out = -t if wall == 'rear' else b - BH
    into = out - 0.21 - CLR
    i = window(wall, 'circle', c, BTN_Z, BTN_HOLE / 2, 0, name, 0, 0)
    PARTS.append((i, c - BTN_PLUNGER / 2, c + BTN_PLUNGER / 2, BTN_Z - BTN_PLUNGER / 2, BTN_Z + BTN_PLUNGER / 2))
    if into > 0:
        POCKETS.append((wall, c - BODY_W / 2 - 0.4, c + BODY_W / 2 + 0.4, -0.3, BODY_H + 0.3, into + 0.4))
    BUTTONS.append((ref, wall, name, c))
button('rear', 'SW4', 'DISPLAY button')
for j, name in (('J2', 'JOY LEFT'), ('J1', 'JOY RIGHT')):
    jx, _ = at(j)
    i = window('rear', 'circle', jx, 10.0, 7.8, 0, name + ' (DIN)', 0, 0)
    PARTS.append((i, jx - 7.2, jx + 7.2, 2.8, 17.2))
jy = at('J3')[1]
i = window('right', 'circle', jy, 3.2, 3.75, 0, 'PHONES', 0, 0)
PARTS.append((i, jy - 3.0, jy + 3.0, 0.0, 6.0))
PHONES_TIP = at('J3')[0] + 3.5           # the barrel's end, board x (render.py's PJ-307)
# the microSD card, in the module's socket.  (2026-12-18: the window and the
# hood 0.5 mm higher, SD_RAISE, at the owner's word)
SD_RAISE = 0.5
SD_SHIFT = 1.6                           # the card 1.6 mm further front than the drawing (fitted)
cy = at('J5')[1] + 8.877 + SD_SHIFT
i = window('right', 'rect', cy, 2.75 + SD_RAISE, 13.0, 3.9, 'microSD card', 4.0, KEEP)
PARTS.append((i, cy - 5.5, cy + 5.5, 1.75, 3.55))
# the USB-C power port: the tunnel's lip, on the bay's centre line
EXT_FEM_W, EXT_FEM_H, EXT_FEM_L = 11.2, 5.6, 16.0   # the female end: a stadium W x H, L long
EXT_SR_W, EXT_SR_H, EXT_SR_L = 7.6, 3.8, 6.6        # its flat grooved collar behind
EXT_RA_W, EXT_RA_L, EXT_RA_Z = 11.0, 7.6, (11.4, 17.1)  # the right-angle male end, past the Nano's edge
UC = (XLI + -CLR) / 2                    # the bay's centre line
ZC = 8.5                                 # the female end's centre, up from the case's underside
TUN_CLR, TUN_T = 0.25, 1.6               # the tunnel: room round the end, its wall
LIP_T, LIP_OVER = 0.8, 0.7               # the lip at the outside face, and how far it reaches over the end's face
LIP_W, LIP_H = EXT_FEM_W - 2 * LIP_OVER, EXT_FEM_H - 2 * LIP_OVER
USB_PLUG_W, USB_PLUG_H = 8.34, 2.56      # a USB-C plug's metal shell (the spec's)
i = window('rear', 'stadium', UC, ZC - ZT, LIP_W, LIP_H, 'USB-C power (the tunnel\'s lip)', 0, 0)
USB_W = i
# the FujiNet ESP32-DevKitC: 8.5 mm sockets, its underside 11.0 mm up, no window
DK_UNDER, DK_PCB = 11.0, 1.6
DK_TOP = DK_UNDER + DK_PCB + 3.4

def extent(w):                   # u0, u1, z0, z1 of a window (over the board)
    wall, shape, u, z, a, b = w[:6]
    if shape == 'circle':
        return u - a, u + a, z - a, z + a
    return u - a / 2, u + a / 2, z - b / 2, z + b / 2

# --- the screw and the standoffs ----------------------------------------------
SCREW_AT = at('H2')
SUPPORT_NAMES = ['H1', 'H3', 'H4', 'H5']
SUPPORTS = [at(n) for n in SUPPORT_NAMES]
SO_D, PILOT = 6.5, 2.5                   # standoff, and an M3 self-tapping pilot
POST_D, POST_MAX = 7.0, 8.5              # the top's post: at least, at most
CLEAR_D, HEAD_D = 3.4, 6.8
BOSS_D, SINK = 9.0, 0.2
CSK_DEPTH = (HEAD_D - CLEAR_D) / 2       # 90 degrees, for an M3 flat head (ISO 10642)
SCREW = 16.0
PILOT_DEPTH = 13.0
RIB_H, RIB_T = 1.5, 1.6                  # ribs under the top
GUS_T, GUS_H, GUS_L = 2.0, 12.0, 13.0    # the post's gussets under the top
FLARE_H, FLARE_D = 6.0, 15.0             # and its flare into it
TALLEST = 19.5
VENT_W, VENT_PITCH, VENT_Y = 1.8, 4.0, (12.0, 42.0)
VENT_MARGIN, VENT_GAP = 5.4, 6.0
VENT_X = (XLI + VENT_MARGIN, XRI - VENT_MARGIN)
VENT_MID = (VENT_X[0] + VENT_X[1]) / 2

# --- the joints ------------------------------------------------------------------
# the bottom in the top: the walls' foot thinned from inside by RECESS over the
# plate's thickness; the plate PFIT clear of it, its top edge on the step
RECESS, PFIT = 1.2, 0.1
# ridges on the plate's edge (proud of it), grooves in the walls' foot
PR_H, PR_FLAT, PR_Z = 0.3, 0.3, FLOOR / 2      # proud, crest, crest's height
PR_CLR = 0.1
PR_SEGS = [('left', 4.0, 18.0), ('left', 42.0, 58.0), ('left', 80.0, 94.0),
           ('right', 4.0, 18.0), ('right', 42.0, 58.0), ('right', 80.0, 94.0),
           ('front', 5.0, 25.0), ('front', 40.0, 60.0), ('front', 75.0, 95.0)]   # u: board mm along the wall
# the back panel's lock: a rib on the plate in a groove under the panel
RIB_LOCK_T, RIB_LOCK_H, RIB_LOCK_CLR = 1.0, 0.8, 0.1
# the back panel's fins, inside the top's west and east walls: a vertical
# ridge near each fin's tip in a groove in the wall, the groove closed at both
# ends so the panel cannot lift either.  The fin's underside slopes up at 45
# degrees from its root, so it prints standing with no support.
FIN_T, FIN_L, FIN_GAP = 1.0, 9.0, 0.1
FR_H, FR_FLAT, FR_CLR = 0.35, 0.4, 0.1
FIN_TOP = ZW - 0.3
FIN_ROOT = {'left': None, 'right': ZT + 1.0}    # the fin's underside at its root (west: over the tunnel, set below)
SHIFT = 3.5                              # the board goes in this far west of its place, then slides east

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
for k in FLUSH:
    if box(FLUSH[k])[2] < -0.01:
        fails.append('%s: %s reaches into the wall' % (W[k][6], FLUSH[k]))
# 2. the windows stay under the top and over the plate
for w in W:
    a0, a1, b0, b1 = extent(w)
    if b1 > HEAD - 1.0: fails.append('%s: window reaches the top' % w[6])
    if ZT + b0 < FLOOR + 1.0: fails.append('%s: window reaches the plate' % w[6])
# 3. no sliver of wall under KEEP between two windows (with their reliefs) on
#    a wall, nor between a window and the wall's end
def gbox(w):
    a0, a1, b0, b1 = extent(w); r = w[7]
    return a0 - r, a1 + r, b0 - r, b1 + r
for wall in ('rear', 'right'):
    ws = [w for w in W if w[0] == wall]
    for m in range(len(ws)):
        for n in range(m + 1, len(ws)):
            a, b = gbox(ws[m]), gbox(ws[n])
            du = max(a[0] - b[1], b[0] - a[1], 0.0); dz = max(a[2] - b[3], b[2] - a[3], 0.0)
            if du < KEEP and dz < KEEP:
                    fails.append('%s wall: %s and %s %.1f mm apart' % (wall, ws[m][6], ws[n][6], max(du, dz)))
    lo, hi = (XLI, XRI) if wall == 'rear' else (YR, YF)
    for w in ws:
        a = gbox(w)
        if a[0] < lo + 1.0 or a[1] > hi - 1.0:
            fails.append('%s: too near the end of its wall' % w[6])
for w in W:
    if w[7] and w[8] < KEEP: fails.append('%s: wall thinned to %.1f mm' % (w[6], w[8]))
# 4. standoffs clear of every pad under the board
for name, (hx, hy) in [('H2', SCREW_AT)] + list(zip(SUPPORT_NAMES, SUPPORTS)):
    for ref, f in FP.items():
        if ref == name or ref in ('U1', 'U2', 'U4'):
            continue                     # modules stand 8.5 mm up: the standoff is under the board anyway
        for p in f['pads']:
            dx, dy = p['at'][0] - OFF - hx, p['at'][1] - OFF - hy
            if (dx * dx + dy * dy) ** 0.5 < SO_D / 2 + max(p['w'], p['h']) / 2 + 0.3:
                fails.append('standoff %s touches %s pad %s' % (name, ref, p['num']))
# 5. the top's post comes down on to the board at H2: clear of every part's
#    courtyard and of the extension's plug, as far as the board slides under
#    it going in (SHIFT east of H2); as thick as that room allows
ncx, ncy = at('U1')
PLUG_Y = ncy + 27.9
EXTRA = {'USB-C plug': (ncx - EXT_RA_W / 2, ncx + EXT_RA_W / 2, PLUG_Y, PLUG_Y + EXT_RA_L)}
def room_at(px_, py_, skip=('H2',)):
    others = {ref: box(ref) for ref in FP if ref not in skip}
    others.update(EXTRA)
    room = 99.0
    for ref, (l, rr, t, b) in others.items():
        nx_ = min(max(px_, l), rr); ny_ = min(max(py_, t), b)
        room = min(room, ((px_ - nx_) ** 2 + (py_ - ny_) ** 2) ** 0.5)
    return room
hx, hy = SCREW_AT
sweep = min(room_at(hx + SHIFT * k / 20, hy) for k in range(21))
PD = min(POST_MAX, int((sweep - 0.3) * 2 / 0.1) * 0.1)
if PD < POST_D:
    fails.append('the top\'s post: room for only %.1f mm' % PD)
#    its gussets under the top, each cut short to stay 0.3 mm clear of every
#    courtyard (the north one on to the rib beside the vent band)
GUSSETS = []
others = {}
for k in range(11):                      # every courtyard, at each step of the board's slide
    for ref in FP:
        if ref != 'H2':
            l, rr, t, b = box(ref); others[(ref, k)] = (l - SHIFT * k / 10, rr - SHIFT * k / 10, t, b)
    l, rr, t, b = EXTRA['USB-C plug']; others[('plug', k)] = (l - SHIFT * k / 10, rr - SHIFT * k / 10, t, b)
for side, (dx, dy) in (('west', (-1, 0)), ('east', (1, 0)), ('north', (0, -1)), ('south', (0, 1))):
    want = GUS_L if side != 'north' else hy - (VENT_Y[1] + 1.5)
    L = PD / 2
    while L + 0.25 <= want:
        e = (hx + dx * (L + 0.25), hy + dy * (L + 0.25))
        x0, x1 = sorted((hx, e[0])); y0, y1 = sorted((hy, e[1]))
        x0 -= GUS_T / 2 * (dx == 0); x1 += GUS_T / 2 * (dx == 0)
        y0 -= GUS_T / 2 * (dy == 0); y1 += GUS_T / 2 * (dy == 0)
        if not all(x1 + 0.3 <= l or x0 - 0.3 >= rr or y1 + 0.3 <= t or y0 - 0.3 >= b
                   for l, rr, t, b in others.values()):
            break
        L += 0.25
    if L >= FLARE_D / 2 + 1.0:
        GUSSETS.append((side, dx, dy, L))
if len(GUSSETS) < 3:
    fails.append('the top\'s post: room for only %d gussets' % len(GUSSETS))
#    the flare misses the tall parts
TALL = [(box('J1'), 19.5), (box('J2'), 19.5), ((nx - 7.5, nx + 7.5, 0.0, 12.5), 18.6),
        (box('U1'), 15.9), (EXTRA['USB-C plug'], EXT_RA_Z[1]), (box('U4'), DK_TOP)]
for (l, rr, t, b), h in TALL:
    if h <= HEAD - FLARE_H:
        continue
    rf = PD / 2 + (h - (HEAD - FLARE_H)) / FLARE_H * (FLARE_D - PD) / 2
    for k in range(21):
        qx = hx + SHIFT * k / 20
        nx_ = min(max(qx, l), rr); ny_ = min(max(hy, t), b)
        if ((qx - nx_) ** 2 + (hy - ny_) ** 2) ** 0.5 < rf + 0.5:
            fails.append('the top\'s post: its flare hits a part %.1f mm tall' % h); break
if HEAD - RIB_H < TALLEST + 0.5:
    fails.append('ribs under the top come within %.1f mm of the DIN sockets' % (HEAD - RIB_H - TALLEST))
if VENT_Y[0] - PD / 2 - 1 < hy < VENT_Y[1] + PD / 2 + 1:
    fails.append('vents over the post')
# 6. the screw: the flat head in its countersink in the boss, the thread well
#    into the post's pilot and short of its end
bite = SINK + SCREW - ZT
if not (8.0 <= bite <= PILOT_DEPTH - 1.0):
    fails.append('M3 x %g bites %.1f mm into the post (want 8 to %.1f)' % (SCREW, bite, PILOT_DEPTH - 1))
if SINK + CSK_DEPTH > FLOOR + 1.5 - 1.0 or HEAD_D > BOSS_D - 2.0:
    fails.append('countersink does not fit its boss')
# 7. the button's body fits its pocket, leaving 1 mm of panel
for ref, wall, name, c in BUTTONS:
    for pw, u0, u1, z0, z1, d in POCKETS:
        if pw == wall and u0 < c < u1:
            if WALL - d < 1.0: fails.append('%s: only %.1f mm of wall left by its pocket' % (name, WALL - d))
            PROUD[name] = d
# 8. GOING IN.  The board goes into the top SHIFT west of its place, then
#    slides east: the PHONES barrel clear of the east wall before, and the
#    west bay room for it; nothing hangs from the top over the board's path
#    but the post (5) and the microSD hood, whose roof is over the socket
#    there too (13)
if PHONES_TIP - SHIFT > XRI - 0.3:
    fails.append('going in: the PHONES barrel does not clear the east wall (%.1f mm)' % (PHONES_TIP - SHIFT - XRI))
if -SHIFT < XLI + 1.0:
    fails.append('going in: the west bay is too narrow')
# 9. THE USB-C TUNNEL.  The end slides in with TUN_CLR round it; the lip
#    holds its face and passes a plug's metal shell with 0.5 mm round it; the
#    tunnel and its foot stay inside the bay, clear of the board
TW = EXT_FEM_W + 2 * TUN_CLR + 2 * TUN_T          # the tunnel's outside
TH = EXT_FEM_H + 2 * TUN_CLR + 2 * TUN_T
TUN_FACE = Y0 + LIP_T                             # the female end's face, board y
TUN_BACK = TUN_FACE + EXT_FEM_L                   # its back
TUN_Y1 = TUN_BACK - 0.5                           # the tunnel stops short of the back, so the fork meets the end
if LIP_W < USB_PLUG_W + 1.0 or LIP_H < USB_PLUG_H + 1.0:
    fails.append('USB-C lip: the plug\'s shell has under 0.5 mm round it')
if LIP_OVER < TUN_CLR + 0.3:
    fails.append('USB-C lip: holds the end\'s face by under 0.3 mm')
if UC - TW / 2 < XLI + 0.1:
    fails.append('USB-C tunnel: wider than the bay')
if UC + TW / 2 > -0.4:
    fails.append('USB-C tunnel: meets the board\'s edge')
if ZC - TH / 2 < FLOOR:
    fails.append('USB-C tunnel: under the plate')
TUN_TOP = ZC + TH / 2
FIN_ROOT['left'] = TUN_TOP + 1.0
# 10. THE FORK, on the bottom, behind the female end: a slot for its collar,
#     open at the top; its prongs hold the end's back past the collar
FORK_Y0, FORK_T = TUN_BACK + 0.1, 5.0
FORK_SLOT = EXT_SR_W / 2 + 0.4
FORK_BOT = ZC - EXT_SR_H / 2 - 0.4
FORK_TOP = ZC + EXT_FEM_H / 2 + 0.5
FORK_X = (XLI + 0.2, -0.5)
if EXT_FEM_W / 2 - FORK_SLOT < 1.0:
    fails.append('fork: holds the end by under 1 mm each side')
if FORK_BOT - (ZC - EXT_FEM_H / 2) < 0.3 or FORK_BOT < FLOOR + 1.0:
    fails.append('fork: the slot\'s floor misses the end')
# PLA: the prongs bend across their layers when a plug is pushed in; 30 N on
# the end's back, carried by both prongs, root stress under 12 MPa
pw_ = min(UC - FORK_SLOT - FORK_X[0], FORK_X[1] - (UC + FORK_SLOT))
stress = 30.0 * (ZC - FLOOR) / (2 * pw_ * FORK_T ** 2 / 6)   # (braced behind as well: this is without)
if stress > 12.0:
    fails.append('fork: %.0f MPa at its root' % stress)
# 11. THE PLATE'S SNAPS: the ridges bend the walls' foot out; the groove
#     leaves 0.8 mm of wall
if WALL - RECESS - (PR_H - PFIT + PR_CLR) < 0.8:
    fails.append('plate snap: the wall at its groove is under 0.8 mm')
if PR_Z + PR_FLAT / 2 + PR_H + PR_CLR > FLOOR - 0.2 or PR_Z - PR_FLAT / 2 - PR_H - PR_CLR < 0.2:
    fails.append('plate snap: the ridge is not on the plate\'s edge')
# 12. THE BACK PANEL'S FINS: room inside each to bend, clear of the parts, and
#     the strain in PLA (bending along its layers) under 2%
FIN_STRAIN = 1.5 * FIN_T * FR_H / (FIN_L - 1.0) ** 2
if FIN_STRAIN > 0.012:                   # (printed flat, the fins bend across their layers)
    fails.append('back panel fins: %.1f%% strain' % (100 * FIN_STRAIN))
if FIN_TOP - (FIN_ROOT['left'] + FIN_L) < 4.0:
    fails.append('back panel fins: the west fin is under 4 mm at its tip')
ex = XRI - FIN_GAP - FIN_T - FR_H - 0.3              # the east fin, bent in
FIN_NEAR = [ref for ref in FP if box(ref)[1] > ex and box(ref)[2] < YR + FIN_L + 0.5]
if FIN_NEAR:
    fails.append('back panel fins: the east fin meets ' + ', '.join(FIN_NEAR))
# 13. THE microSD HOOD, inside the east wall: a roof over the card socket's
#     mouth, a lead-in from the window's top edge down to it, 45 degrees up
#     into the wall above, so it prints top down
SD_MOUTH = at('J5')[0] + 29.87
SD_TOP = 0.15 + 3.4
SD_W = 14.0
HOOD_CLR, HOOD_IN, HOOD_ROOF = 0.2, 5.0, 1.5
HOOD_W = [k for k, w in enumerate(W) if w[6] == 'microSD card'][0]
HOOD_ZW = extent(W[HOOD_W])[3]
HOOD_Z0 = SD_TOP + HOOD_CLR + SD_RAISE
HOOD_E = -(XRI - SD_MOUTH)
HOOD_U = (W[HOOD_W][2] - SD_W / 2, W[HOOD_W][2] + SD_W / 2)
if not (-2.0 < HOOD_E < -0.3):
    fails.append('microSD hood: the socket\'s mouth is %.1f mm from the wall' % -HOOD_E)
if HOOD_Z0 >= HOOD_ZW:
    fails.append('microSD hood: the roof is not under the window\'s top edge')
#     going in, the board passes under the hood: nothing under it taller than
#     its roof but the socket itself
for ref in FP:
    l, rr, t, b = box(ref)
    if ref != 'J5' and rr > XRI - HOOD_IN - 0.3 and b > HOOD_U[0] and t < HOOD_U[1]:
        fails.append('microSD hood: %s passes under it going in' % ref)
if fails:
    print('CASE CHECK FAILED:'); [print('  ' + f) for f in fails]; sys.exit(1)

# --- OpenSCAD -----------------------------------------------------------------
# OpenSCAD coordinates: x as the board's, Y = BH - y (the front is Y = 0 and
# the rear Y = BH), z up from the case's underside.  A wall's plane is mapped
# from 2D (u along the wall, v = z) with w running outward through it, from
# 0.5 mm inside the wall's inner face.
WMAP = {
    'rear':  '[[1,0,0,0],[0,0,1,%.3f],[0,1,0,0],[0,0,0,1]]' % (BH - YR - 0.5),
    'right': '[[0,0,1,%.3f],[-1,0,0,%.3f],[0,1,0,0],[0,0,0,1]]' % (XRI - 0.5, BH),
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
def relief(w):                   # the outside thinning round a window, short of the top
    if not w[7]:
        return ''
    cap = 'translate([%.3f, 0]) square([%.3f, %.3f]);' % (-50, 300, ZW - 0.5)
    return in_wall(w[0], 'intersection() { %s %s }' % (shape2d(w, w[7]), cap), 0.5 + w[8], 0.5 + WALL + 1.0)
def rbox(x0, x1, y0, y1, z0, z1, r):
    # a box with its vertical edges rounded (board x, y south)
    return ('hull() for (x = [%.3f, %.3f]) for (y = [%.3f, %.3f]) '
            'translate([x, y, %.3f]) cylinder(r = %.3f, h = %.3f);' % (
                x0 + r, x1 - r, BH - y1 + r, BH - y0 - r, z0, r, z1 - z0))
def outline(z0, z1):
    return rbox(X0, X1, Y0, Y1, z0, z1, R_OUT)
def bx(x0, x1, y0, y1, z0, z1):
    return 'translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]);' % (x0, BH - y1, z0, x1 - x0, y1 - y0, z1 - z0)
# wall-local (u along the wall in board mm, e out from the wall's inside
# face, z up) to OpenSCAD's coordinates
WL = {
    'front': '[[1,0,0,0],[0,-1,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (BH - YF),
    'right': '[[0,1,0,%.3f],[-1,0,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (XRI, BH),
    'left':  '[[0,-1,0,%.3f],[-1,0,0,%.3f],[0,0,1,0],[0,0,0,1]]' % (XLI, BH),
}
def wall_prism(wall, u0, u1, pts):       # a profile in (e, z), run along the wall from u0 to u1
    return ('multmatrix(%s) multmatrix([[0,0,1,%.3f],[1,0,0,0],[0,1,0,0],[0,0,0,1]]) '
            'linear_extrude(%.3f) polygon([%s]);' % (
                WL[wall], u0, u1 - u0, ', '.join('[%.3f, %.3f]' % p for p in pts)))
def ridge(e0, h, flat, zc, grow):        # a 45 degree ridge's (e, z) profile, proud h of e0
    f = flat / 2 + grow
    return [(e0 - grow - 0.05, zc - f - h - 0.05), (e0 + h + grow, zc - f), (e0 + h + grow, zc + f),
            (e0 - grow - 0.05, zc + f + h + 0.05)]

# --- the TOP ------------------------------------------------------------------
VENTS = []
y = VENT_Y[0]
while y + VENT_W <= VENT_Y[1] + 0.01:
    VENTS.append(y); y += VENT_PITCH
VENT_GROUPS = ((VENT_X[0], VENT_MID - VENT_GAP / 2), (VENT_MID + VENT_GAP / 2, VENT_X[1]))
HZ = ZT + HOOD_Z0
HTOP = HZ + HOOD_ROOF
RING_Y0 = YR + FIN_L + 1.0               # the ribs round the walls start behind the fins
# the fins' ridges, wall-local: (wall, u0, u1 along it), z from the fin's root
FINS = []
for wall in ('left', 'right'):
    zr = FIN_ROOT[wall]
    FINS.append((wall, zr, FIN_TOP))
def fin_groove(wall, zr, zt):
    # the groove for the ridge near the fin's tip (u = y from the rear, e out
    # of the wall): a vertical V, closed at both ends, the ridge's z range
    # (the tip's, above the 45 degree underside) and PR_CLR more
    u_c = YR + FIN_L - 1.5
    z0 = zr + FIN_L - 0.5 - FR_CLR
    return ('multmatrix(%s) translate([0, 0, %.3f]) linear_extrude(%.3f) polygon([%s]);' % (
        WL[wall], z0, zt - z0 - 0.5 + 2 * FR_CLR, ', '.join('[%.3f, %.3f]' % (u, e) for u, e in [
            (u_c - FR_FLAT / 2 - FR_H - FR_CLR - 0.05, -0.05), (u_c - FR_FLAT / 2 - FR_CLR, FR_H - FIN_GAP + FR_CLR),
            (u_c + FR_FLAT / 2 + FR_CLR, FR_H - FIN_GAP + FR_CLR), (u_c + FR_FLAT / 2 + FR_H + FR_CLR + 0.05, -0.05)])))
top = ['module top() {',
       '  difference() {',
       '    union() {',
       '      difference() {',
       '        intersection() { %s %s }' % (outline(0, ZW + LID), bx(X0 - 1, X1 + 1, YR, Y1 + 1, -1, ZW + LID + 1)),
       '        // inside, open at the rear and at the bottom',
       '        ' + bx(XLI, XRI, YR - 1, YF, -1, ZW),
       '        // the walls\' foot, thinned from inside for the plate',
       '        ' + bx(XLI - RECESS, XRI + RECESS, YR - 1, YF + RECESS, -1, FLOOR),
       '      }',
       '      // the post down on to the board at H2, flared into the top, and its gussets',
       '      translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, ZT, PD, HEAD + 0.01),
       '      translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = %.3f);' % (
           hx, BH - hy, ZW - FLARE_H, PD, FLARE_D, FLARE_H + 0.01)] + [
       '      hull() { translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]); translate([%.3f, %.3f, %.3f]) cube([%.3f, %.3f, %.3f]); }' % (
           hx - (GUS_T / 2 if dx == 0 else 0.05), BH - hy - (GUS_T / 2 if dy == 0 else 0.05), ZW - GUS_H,
           GUS_T if dx == 0 else 0.1, GUS_T if dy == 0 else 0.1, GUS_H + 0.01,
           hx + dx * L - (GUS_T / 2 if dx == 0 else 0.05), BH - hy - dy * L - (GUS_T / 2 if dy == 0 else 0.05), ZW - RIB_H,
           GUS_T if dx == 0 else 0.1, GUS_T if dy == 0 else 0.1, RIB_H + 0.01)
       for side, dx, dy, L in GUSSETS] + [
       '      // ribs under the top: along the front, west and east walls (not by the',
       '      // fins), either side of the vent band, and between its two groups',
       '      difference() {',
       '        ' + bx(XLI, XRI, RING_Y0, YF, ZW - RIB_H, ZW + 0.01),
       '        ' + bx(XLI + RIB_T, XRI - RIB_T, RING_Y0 - 1, YF - RIB_T, ZW - RIB_H - 1, ZW + 1),
       '      }'] + [
       '      ' + bx(XLI, XRI, yb - RIB_T / 2, yb + RIB_T / 2, ZW - RIB_H, ZW + 0.01)
       for yb in (VENT_Y[0] - 1.5, VENT_Y[1] + 1.5)] + [
       '      ' + bx(VENT_MID - RIB_T / 2, VENT_MID + RIB_T / 2, VENT_Y[0] - 1.5, VENT_Y[1] + 1.5, ZW - RIB_H, ZW + 0.01),
       '      // the microSD hood: a roof over the card socket\'s mouth and a lead-in down to it',
       '      ' + wall_prism('right', HOOD_U[0], HOOD_U[1], [
           (0.3, ZT + HOOD_ZW), (0.0, ZT + HOOD_ZW), (HOOD_E, HZ), (-HOOD_IN, HZ),
           (-HOOD_IN, HTOP), (0.3, HTOP + HOOD_IN + 0.3)]),
       '    }',
       '    // the windows in the east wall, and the microSD\'s outside thinning'] + [
       '    ' + in_wall('right', shape2d(w), 0.0, WALL + 1.5) + '  // ' + w[6] for w in W if w[0] == 'right'] + [
       '    ' + relief(w) for w in W if w[0] == 'right' and w[7]] + [
       '    // the grooves for the bottom\'s ridges, and a lead-in round the foot'] + [
       '    ' + wall_prism(wall, u0 - 0.5, u1 + 0.5, ridge(RECESS - 0.0, PR_H - PFIT, PR_FLAT, PR_Z, PR_CLR))
       for wall, u0, u1 in PR_SEGS] + [
       '    // the grooves for the back panel\'s fins'] + [
       '    ' + fin_groove(wall, zr, zt) for wall, zr, zt in FINS] + [
       '    // the pilot up the post for the screw from below; the top stays whole',
       '    translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, ZT - 1, PILOT, PILOT_DEPTH + 1),
       '    // the vents: two groups of side-to-side slots, toward the rear'] + [
       '    hull() for (x = [%.3f, %.3f]) translate([x, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (
           gx0 + VENT_W / 2, gx1 - VENT_W / 2, BH - y - VENT_W / 2, ZW - 1, VENT_W, LID + 2)
       for gx0, gx1 in VENT_GROUPS for y in VENTS] + [
       '  }',
       '}']

# --- the BACK panel -------------------------------------------------------------
def stadium_y(cx, cz, w, h, y0, y1):     # a stadium w x h round (cx, cz), from board y0 to y1
    return ('translate([0, %.3f, 0]) rotate([90, 0, 0]) linear_extrude(%.3f) %s' % (
        BH - y0, y1 - y0, stadium2d(cx, cz, w, h)))
def fin(wall, zr, zt):
    # the fin: a plate FIN_T thick FIN_GAP in from the wall, FIN_L long from
    # the panel's inside face, its underside 45 degrees up from its root; a
    # ridge on its outside near the tip, over the tip's height
    e1 = -FIN_GAP; e0 = e1 - FIN_T
    sgn, xw = (1, XLI) if wall == 'left' else (-1, XRI)
    xa, xb = sorted((xw - sgn * e0, xw - sgn * e1))     # e is outward: west is -x, east +x
    prof = [(YR - 0.01, zr), (YR + FIN_L, zr + FIN_L), (YR + FIN_L, zt), (YR - 0.01, zt)]
    body = ('translate([%.3f, 0, 0]) rotate([90, 0, 90]) linear_extrude(%.3f) polygon([%s]);' % (
        xa, xb - xa, ', '.join('[%.3f, %.3f]' % (BH - u, z) for u, z in prof)))
    u_c = YR + FIN_L - 1.5
    zr0 = zr + FIN_L - 0.5
    rp = [(u_c - FR_FLAT / 2 - FR_H, 0.0), (u_c - FR_FLAT / 2, FR_H), (u_c + FR_FLAT / 2, FR_H), (u_c + FR_FLAT / 2 + FR_H, 0.0)]
    xr = xb if wall == 'right' else xa
    # the ridge, outward (toward the wall) from the fin's outside face
    ridge_ = ('translate([%.3f, 0, %.3f]) linear_extrude(%.3f) polygon([%s]);' % (
        xr, zr0, zt - 0.5 - zr0, ', '.join('[%.3f, %.3f]' % (sgn * -e, BH - u) for u, e in rp)))
    return body + ' ' + ridge_
TUN_FOOT = FLOOR                         # the tunnel's foot, down to the panel's bottom edge
back = ['module back() {',
        '  difference() {',
        '    union() {',
        '      intersection() { %s %s }' % (outline(FLOOR, ZW + LID), bx(X0 - 1, X1 + 1, Y0 - 1, YR, FLOOR, ZW + LID + 1)),
        '      // the USB-C tunnel on its foot',
        '      hull() { %s %s }' % (stadium_y(UC, ZC, TW, TH, YR - 0.01, TUN_Y1),
                                    bx(UC - TW / 2, UC + TW / 2, YR - 0.01, TUN_Y1, TUN_FOOT, ZC)),
        '      // the fins'] + [
        '      ' + fin(wall, zr, zt) for wall, zr, zt in FINS] + [
        '    }',
        '    // the rear windows, their outside thinning, the DISPLAY button\'s pocket'] + [
        '    ' + in_wall('rear', shape2d(w), 0.0, WALL + 1.5) + '  // ' + w[6] for w in W if w[0] == 'rear'] + [
        '    ' + relief(w) for w in W if w[0] == 'rear' and w[7]] + [
        '    ' + in_wall(pw, 'translate([%.3f, %.3f]) square([%.3f, %.3f]);' % (u0, ZT + z0, u1 - u0, z1 - z0), 0.0, 0.5 + d)
        for pw, u0, u1, z0, z1, d in POCKETS] + [
        '    // the tunnel: room for the female end behind the lip, and a chamfer at the lip\'s mouth',
        '    ' + stadium_y(UC, ZC, EXT_FEM_W + 2 * TUN_CLR, EXT_FEM_H + 2 * TUN_CLR, TUN_FACE, TUN_Y1 + 1),
        '    hull() { %s %s }' % (stadium_y(UC, ZC, LIP_W + 1.0, LIP_H + 1.0, Y0 - 0.01, Y0),
                                  stadium_y(UC, ZC, LIP_W, LIP_H, Y0 + 0.5, Y0 + 0.51)),
        '    // the groove under the panel for the bottom\'s rib',
        '    ' + bx(X0 + R_OUT, X1 - R_OUT, Y0 + WALL / 2 - RIB_LOCK_T / 2 - RIB_LOCK_CLR, Y0 + WALL / 2 + RIB_LOCK_T / 2 + RIB_LOCK_CLR,
                    FLOOR - 1, FLOOR + RIB_LOCK_H + RIB_LOCK_CLR),
        '  }',
        '}']

# --- the BOTTOM -------------------------------------------------------------------
def plate_ridge(wall, u0, u1):
    return wall_prism(wall, u0, u1, ridge(RECESS - PFIT, PR_H, PR_FLAT, PR_Z, 0.0))
bottom = ['module bottom() {',
          '  difference() {',
          '    union() {',
          '      // the plate: inside the walls\' foot, and under the back panel',
          '      ' + bx(XLI - RECESS + PFIT, XRI + RECESS - PFIT, YR - 0.05, YF + RECESS - PFIT, 0, FLOOR),
          '      intersection() { %s %s }' % (outline(0, FLOOR), bx(X0 - 1, X1 + 1, Y0 - 1, YR - PFIT, 0, FLOOR)),
          '      // the ridges round its edge'] + [
          '      ' + plate_ridge(wall, u0, u1) for wall, u0, u1 in PR_SEGS] + [
          '      // the rib along its rear edge, in the groove under the back panel',
          '      ' + bx(X0 + R_OUT + 0.3, X1 - R_OUT - 0.3, Y0 + WALL / 2 - RIB_LOCK_T / 2, Y0 + WALL / 2 + RIB_LOCK_T / 2,
                        FLOOR - 0.01, FLOOR + RIB_LOCK_H),
          '      // the standoffs: H2 for the screw, on a boss; H1, H3, H4, H5 plain'] + [
          '      translate([%.3f, %.3f, %.3f]) cylinder(d = %.2f, h = %.3f);' % (sx, BH - sy, FLOOR - 0.01, SO_D, STAND + 0.01)
          for sx, sy in [SCREW_AT] + SUPPORTS] + [
          '      translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = 1.5);' % (hx, BH - hy, FLOOR - 0.01, BOSS_D, SO_D),
          '      // the fork behind the USB-C female end, its slot round the collar',
          '      difference() {',
          '        ' + bx(FORK_X[0], FORK_X[1], FORK_Y0, FORK_Y0 + FORK_T, FLOOR - 0.01, FORK_TOP),
          '        ' + bx(UC - FORK_SLOT, UC + FORK_SLOT, FORK_Y0 - 1, FORK_Y0 + FORK_T + 1, FORK_BOT, FORK_TOP + 1),
          '      }',
          '      // its prongs braced back along the floor, 45 degrees',
          '    ' + ' '.join(
              'translate([%.3f, 0, 0]) rotate([90, 0, 90]) linear_extrude(%.3f) polygon([[%.3f, %.3f], [%.3f, %.3f], [%.3f, %.3f]]);' % (
                  xa, xb - xa, BH - FORK_Y0 - FORK_T + 0.01, FLOOR - 0.01, BH - FORK_Y0 - FORK_T + 0.01, FORK_TOP - 1.0,
                  BH - FORK_Y0 - FORK_T - (FORK_TOP - 1.0 - FLOOR), FLOOR - 0.01)
              for xa, xb in ((FORK_X[0], UC - FORK_SLOT), (UC + FORK_SLOT, FORK_X[1]))),
          '    }',
          '    // the screw: clearance through boss and standoff, its head sunk from below',
          '    translate([%.3f, %.3f, -1]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, CLEAR_D, ZB + 2),
          '    translate([%.3f, %.3f, -1]) cylinder(d = %.2f, h = %.3f);' % (hx, BH - hy, HEAD_D, SINK + 1),
          '    translate([%.3f, %.3f, %.3f]) cylinder(d1 = %.2f, d2 = %.2f, h = %.3f);' % (
              hx, BH - hy, SINK - 0.01, HEAD_D, CLEAR_D, CSK_DEPTH + 0.01),
          '    // a notch under the rear edge, for a fingernail to lift it off',
          '    ' + bx(UC + 20.0, UC + 32.0, Y0 - 1, Y0 + 2.0, -1, 0.8),
          '  }',
          '}']

HDR = '// CoCo Nano REV 6 case, %s -- generated by gen_coconano_case.py; edit that, not this'
OUT = [
    ('coconano_lid', [HDR % 'the top, as it prints (upside down)', '$fn = 64;'] + top +
     ['translate([0, 0, %.3f]) rotate([0, 180, 0]) translate([%.3f, 0, 0]) top();' % (ZW + LID, -(X0 + X1))]),
    ('coconano_back', [HDR % 'the back panel, as it prints (flat, its outside face down)', '$fn = 64;'] + back +
     ['translate([0, 0, %.3f]) rotate([-90, 0, 0]) back();' % (BH - Y0)]),
    ('coconano_case', [HDR % 'the bottom, as it prints', '$fn = 64;'] + bottom + ['bottom();']),
    ('coconano_lid_assembled', ['$fn = 64;'] + top + ['top();']),
    ('coconano_case_assembled', ['$fn = 64;'] + back + bottom + ['back(); bottom();']),
]
for name, lines in OUT:
    open(os.path.join(HERE, name + '.scad'), 'w').write('\n'.join(lines) + '\n')
HAVE_SCAD = bool(shutil.which('openscad'))
if HAVE_SCAD:
    for name, lines in OUT:
        subprocess.run(['openscad', '-q', '-o', os.path.join(HERE, name + '.stl'),
                        os.path.join(HERE, name + '.scad')], check=True)
    for name in ('coconano_lid_assembled', 'coconano_case_assembled'):
        os.remove(os.path.join(HERE, name + '.scad'))
json.dump({'floor': FLOOR, 'board_underside': ZB, 'board_top': ZT, 'wall_top': ZW, 'lid_top': ZW + LID,
           'usb_c_centre': ZC, 'usb_c_face_y': TUN_FACE, 'bay_centre_x': UC,
           'parts': 'top, back panel, bottom; snapped together',
           'screws': 'one M3 x %g countersunk, up through the bottom at H2 into the top\'s post' % SCREW},
          open(os.path.join(HERE, 'coconano_case.json'), 'w'), indent=1)
print('case %.1f x %.1f x %.1f mm in three parts: top, back panel, bottom (%.1f mm plate); board top %.1f mm up'
      % (X1 - X0, Y1 - Y0, ZW + LID, FLOOR, ZT))
for w in W:
    a0, a1, b0, b1 = extent(w)
    print('  %-5s %-36s %5.1f x %4.1f mm, %4.1f-%4.1f mm over the board' % (w[0], w[6], a1 - a0, b1 - b0, b0, b1))
print('  screw: one M3 x %g countersunk at H2, %.1f mm into the top\'s %.1f mm post; %d gussets; %d vent slots in each of two groups'
      % (SCREW, bite, PD, len(GUSSETS), len(VENTS)))
print('  going in: the board %.1f mm west, then east; PHONES barrel %.1f mm clear of the wall then'
      % (SHIFT, XRI - (PHONES_TIP - SHIFT)))
print('  USB-C tunnel %.1f x %.1f mm inside (%.2f round the end), lip %.1f x %.1f mm opening, %.1f thick; centre %.1f mm up'
      % (EXT_FEM_W + 2 * TUN_CLR, EXT_FEM_H + 2 * TUN_CLR, TUN_CLR, LIP_W, LIP_H, LIP_T, ZC))
print('  fork: prongs %.1f mm, %.0f MPa at 30 N; back panel fins %.1f mm, %.2f%% strain; plate ridges %.2f mm into the walls'
      % (pw_, stress, FIN_T, 100 * FIN_STRAIN, PR_H - PFIT))
print('  microSD hood: roof %.1f mm over the board, window %.1f-%.1f mm' % (HOOD_Z0, extent(W[HOOD_W])[2], HOOD_ZW))
if HAVE_SCAD:
    print('wrote coconano_lid, coconano_back, coconano_case (.scad/.stl), and the two _assembled.stl')
else:
    print('wrote the .scad files only: the .stl files need openscad, which is not installed')
    sys.exit(2)
