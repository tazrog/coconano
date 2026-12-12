"""CoCo Nano board, REV 7: 100 x 100 mm, every connector on the rear.

    python3 build_pcb.py        (KiCad 9 or 10's pcbnew Python; make_fab.sh runs it)

Writes coconano_pcb.kicad_pcb and netlist.json.  NETLIST.md is the design.

Coordinates: mm, x east, y SOUTH, (0, 0) the rear-left corner seen from the
front.  The REAR edge is y = 0.

  rear edge   Pico micro-USB (keyboard), Tang Nano HDMI with the DISPLAY
              button under it, JOY LEFT, JOY RIGHT
  right side  PHONES, near the rear corner (the rear edge is full: the four
              parts above already take 89.5 of its 100 mm, and the jack is 13),
              and the SD card module, its slot out of the right edge
  front edge  nothing: RESET and the cold start are Pause and End on the
              keyboard (2026-11-25), so SW1 and its J4 header are gone
  left side   the FujiNet ESP32-DevKitC (2026-12-10), its micro-USB toward
              the west edge but not brought out of the case (2026-12-11): the
              DevKitC stands in two female headers in the south-west corner,
              fed from the Nano's 5 V through D1, so one supply runs both

The Tang Nano's USB-C faces the front.  A 90 degree USB-C extension's
right-angle plug goes in there, its cable leaving to the west, past H1 and
into the case's west bay, to the extension's female end clamped in the case's
rear wall (../coconano_case/gen_coconano_case.py, 2026-12-11), so power and
programming are at the rear too.
The board leaves the space in front of the Nano's USB-C clear for that plug.

There is no schematic: the NETS table below is the source, and route.py (a
grid router) wires it.  Footprints are all in footprints.pretty.
"""
import json, os, sys
import pcbnew
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
os.chdir(HERE)
import route

MM = pcbnew.FromMM; TOMM = pcbnew.ToMM
# KiCad 9 names the rule area's pour flag differently from KiCad 10
if not hasattr(pcbnew.ZONE, 'SetDoNotAllowZoneFills'):
    pcbnew.ZONE.SetDoNotAllowZoneFills = pcbnew.ZONE.SetDoNotAllowCopperPour
LIB = os.path.join(HERE, 'footprints.pretty')

W, H = 100.0, 100.0
BOARD_NAME = 'CoCo Nano by tazrog'
BOARD_REV = 'PCB REV 7  2026-12-10'

b = pcbnew.CreateEmptyBoard()
b.GetDesignSettings().SetCopperLayerCount(2)

def add(name, ref, val, rot=0):
    fp = pcbnew.FootprintLoad(LIB, name); assert fp is not None, name
    b.Add(fp); fp.SetReference(ref); fp.SetValue(val)
    if rot: fp.SetOrientationDegrees(rot)
    return fp
def padpos(fp, num):
    for p in fp.Pads():
        if p.GetNumber() == num:
            q = p.GetPosition(); return TOMM(q.x), TOMM(q.y)
    raise KeyError((fp.GetReference(), num))
def put_pad_at(fp, num, x, y):
    px, py = padpos(fp, num); o = fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x + MM(x - px), o.y + MM(y - py)))
def put_centre(fp, x, y):
    xs = []; ys = []
    for p in fp.Pads():
        q = p.GetPosition(); xs.append(TOMM(q.x)); ys.append(TOMM(q.y))
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2; o = fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x + MM(x - cx), o.y + MM(y - cy)))
def crtyd(fp):
    bb = fp.GetCourtyard(pcbnew.F_CrtYd).BBox()
    return TOMM(bb.GetLeft()), TOMM(bb.GetRight()), TOMM(bb.GetTop()), TOMM(bb.GetBottom())
def move(fp, dx, dy):
    o = fp.GetPosition(); fp.SetPosition(pcbnew.VECTOR2I(o.x + MM(dx), o.y + MM(dy)))
def flush_n(fp, value=0.0):
    move(fp, 0, value - crtyd(fp)[2])
def flush_s(fp, value=H):
    move(fp, 0, value - crtyd(fp)[3])
def centre_x(fp, x):
    l, r, _, _ = crtyd(fp); move(fp, x - (l + r) / 2, 0)
def small_ref(fp, x=None, y=None, sz=0.8):
    t = fp.Reference()
    if x is not None: t.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
    t.SetTextSize(pcbnew.VECTOR2I(MM(sz), MM(sz))); t.SetTextThickness(MM(sz * 0.15))
    fp.Value().SetVisible(False)
def silk(txt, x, y, sz=1.0, layer=pcbnew.F_SilkS, mirror=False):
    t = pcbnew.PCB_TEXT(b); t.SetText(txt)
    t.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
    t.SetLayer(layer); t.SetTextSize(pcbnew.VECTOR2I(MM(sz), MM(sz)))
    t.SetTextThickness(MM(max(0.12, sz * 0.15)))
    if mirror: t.SetMirrored(True)
    b.Add(t)

# --- the rear edge ------------------------------------------------------------
# Courtyard widths 21.6 (Pico), 23.7 (Nano), 22.1 + 22.1 (DIN): 89.5 of 100 mm.
X_PICO, X_NANO, X_J2, X_J1 = 11.6, 36.0, 61.0, 86.5

# Pico: micro-USB flush with the rear edge.  The keyboard plugs in there
# through an OTG adapter, exactly as before.
U2 = add('RaspberryPi_Pico_THT', 'U2', 'Pico')
centre_x(U2, X_PICO); flush_n(U2)

# Tang Nano: HDMI flush with the rear edge, USB-C toward the front (the 90
# degree extension goes in there).  Pad 1 is the USB-C end of the east row.
U1 = add('Sipeed_TangNano20K', 'U1', 'TangNano20K')
centre_x(U1, X_NANO); flush_n(U1)

# Joystick sockets, the right one nearer the right side as on a real CoCo.
# The footprint's y = 0 is the board edge.
J1 = add('DIN6_240_RightAngle_Lumberg_0105_06', 'J1', 'JOY RIGHT')
J1.SetPosition(pcbnew.VECTOR2I(MM(X_J1), MM(0)))
J2 = add('DIN6_240_RightAngle_Lumberg_0105_06', 'J2', 'JOY LEFT')
J2.SetPosition(pcbnew.VECTOR2I(MM(X_J2), MM(0)))

# MCP3008 below the sockets, between them, with its wiper caps and decoupling
# in places already proven to route.
UX = (X_J1 + X_J2) / 2
U3 = add('DIP-16_W7.62mm_Socket', 'U3', 'MCP3008', 270)
put_centre(U3, UX, 34.0)
CAPS = []
for i, dx in enumerate([8.5, 3.5, -1.5, -6.5]):
    c = add('C_Disc_P5.00mm', 'C%d' % (i + 1), '10n', 270)
    put_pad_at(c, '2', UX + dx, 26.6); CAPS.append(c)
C5 = add('C_Disc_P5.00mm', 'C5', '100n', 270); put_pad_at(C5, '2', UX + 8.9, 46.6)
C6 = add('C_Disc_P5.00mm', 'C6', '1u', 270); put_pad_at(C6, '2', UX + 2.9, 46.6)

# --- the right side: headphones -----------------------------------------------
# PJ-307 turned 180 degrees so the barrel (drawn toward -X) points east out of
# the right edge, the flange face on the edge, as REV 5 had it.  Its filter
# (R10-R12, C10-C12, the same values) sits just south of it.
J3 = add('PJ-307_Horizontal', 'J3', 'PHONES', 180)
J3.SetPosition(pcbnew.VECTOR2I(MM(W), MM(27.0)))
R10 = add('R_Axial_P10.16mm', 'R10', '220R'); put_pad_at(R10, '1', 86.5, 37.0)
R11 = add('R_Axial_P10.16mm', 'R11', '220R'); put_pad_at(R11, '1', 86.5, 41.0)
C10 = add('C_Disc_P5.00mm', 'C10', '47n'); put_pad_at(C10, '1', 85.5, 45.0)
C11 = add('C_Disc_P5.00mm', 'C11', '220n'); put_pad_at(C11, '1', 92.7, 45.0)
C12 = add('CP_Radial_D6.3mm_P2.50mm', 'C12', '220u 16V'); put_pad_at(C12, '1', 88.0, 51.0)
R12 = add('R_Axial_P10.16mm', 'R12', '1k'); put_pad_at(R12, '1', 72.5, 52.0)

# --- the front edge -----------------------------------------------------------
# A right-angle tactile, plunger out of the front edge.  The footprint draws
# the plunger toward -Y, so it is turned 180 degrees (checked below).  The
# front-panel S1 and S2 are gone: the Nano's own buttons do the same.
#
# Both tactiles (this and SW4, DISPLAY) hang TACT_OUT past the board's edge,
# so that their plungers stand out of the case far enough to press with a
# fingertip: the PTS645's plunger is only 0.56 mm proud of its body (7.35 mm
# deep overall, C&K), and the case wall is 2.4 mm out from the board.  1.3 mm
# keeps the pads' copper 0.67 mm inside the edge (the rule is 0.5) and clear
# of the Nano's silkscreen outline over SW4.
TACT_OUT = 1.3
def tact(ref, val, x):
    s = add('SW_Tactile_SPST_Angled_PTS645Vx31-2LFS', ref, val, 180)
    centre_x(s, x); flush_s(s, H + TACT_OUT); return s
# The DISPLAY button: a right-angle tactile, the PTS645 RESET used to be, on
# the REAR edge directly under the Tang Nano's HDMI socket, between the
# module's two header rows.  Each press steps to the next display mode (HDMI
# 480p, HDMI 576p, MONITOR 480p, MONITOR 576p).  The Nano stands 8.5 mm up on
# its female headers and the switch is 3.9 mm tall, so it fits under the
# module; the footprint draws the plunger toward -Y, which is already out of
# the rear edge, below the HDMI plug.  Solder it before the Nano goes in.  The
# courtyard overlap with U1 is deliberate: coconano_pcb.kicad_dru allows
# exactly this pair.
SW4 = add('SW_Tactile_SPST_Angled_PTS645Vx31-2LFS', 'SW4', 'DISPLAY')
centre_x(SW4, X_NANO); flush_n(SW4, -TACT_OUT)
for _g in SW4.GraphicalItems():            # its outline is hidden under the Nano,
    if _g.GetLayer() == pcbnew.F_SilkS:     # and would cross the Nano's own:
        _g.SetLayer(pcbnew.F_Fab)           # keep it on the fab layer only
UNDER_MODULE = {('SW4', 'U1')}

# The SD card: an Adafruit 254 "MicroSD card breakout board+" (31.75 x 25.4
# mm, a push-push microSD socket, its own 3.3 V regulator and a 74HC4050
# level shifter; runs from 5 V), its card slot on the RIGHT edge, between the
# two right-hand mounting holes.  Its pins, from adafruit/MicroSD-breakout-board:
# 5V 3V GND CLK DO DI CS CD.  NO header: the module lies flat on the board, its
# eight header holes over J5's pads, and a short wire (a cut-off resistor
# lead) is soldered through each pair of holes.  So nothing of this board's
# top copper may be under it but those pads: see SD_KEEPOUT, which the router
# and the pour both respect.  Nano header pads 8-11 (FPGA 27, 28, 25, 26:
# sd2_* in constraints/coco2.cst), the FPGA's second copy of its SD bus.
J5 = add('SD_Adafruit_254_MicroSD', 'J5', 'ADAFRUIT 254')
_l, _r, _t, _b = crtyd(J5)
# centred between H5 (y 62) and H4 (y 95.5), the slot edge flush with the board's
move(J5, W - _r, (62.0 + 95.5) / 2 - (_t + _b) / 2)

# Mounting holes, M3, plated, on GND.
# H3 was (4.5, 95.5) until REV 7: the DevKitC took the corner, and a lid post
# cannot come down through it, so H3 is east of the module.
HOLES = [(4.5, 57.5), (51.0, 58.5), (61.5, 95.5), (95.5, 95.5), (95.5, 62.0)]
for i, (x, y) in enumerate(HOLES):
    h = add('MountingHole_3.2mm_M3_Pad', 'H%d' % (i + 1), 'M3')
    h.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
    h.Reference().SetVisible(False); h.Value().SetVisible(False)

# --- the south-west corner: FujiNet (2026-12-10) -----------------------------
# An ESP32-DevKitC V4 (DevKitC-VE) in two 1x19 female headers, rows 25.4 mm
# apart, its micro-USB out of the LEFT edge so the console and reflashing stay
# reachable.  Seen from above with the USB to the west, the 3V3/5V header (J2)
# is the north row and the GND/IO21 header (J3) the south row.  It stands
# about 8.5 mm up, so D1 and the speed resistors lie flat underneath it; only
# the speed jumper, JP1, is outside it, east of the module, where a finger can
# reach it.  See docs/fujinet.md.
#
#   FUJI_TX   Nano pad 38 (FPGA 71, PIA1 PA1)  -> DevKitC IO33 (its RX)
#   FUJI_RX   Nano pad 37 (FPGA 72, PIA1 PB0)  <- DevKitC IO21 (its TX)
#   +5V       Nano pad 21 -> D1 (1N5817) -> DevKitC 5V.  The diode lets the
#             DevKitC's own USB be plugged in while the board is on: whichever
#             5 V is higher feeds the ESP32 and the two never join.
#   speed     SVP and SVN each 10k to GND (R13, R14); the DevKitC's own 3V3
#             through R15 (1k) to JP1's middle pin, jumpered to SVP (CoCo 2,
#             57,600) or SVN (CoCo 3, 115,200).
# Espressif's drawing (esp32_devkitc_v4_dimensions.pdf): the 5V / CLK pins are
# 1.29 mm from the USB end of the DevKitC's board, and its micro-USB stands
# about 1 mm past that.  1.4 mm is as close to the edge as their pads can go
# (0.55 mm of copper to the edge, the rule is 0.5), which puts the DevKitC's
# board edge 0.11 mm inside ours and the USB's face 0.9 mm outside it.
DK_USB_TO_PIN, DK_LEN, DK_ANT = 1.29, 48.26, 6.04
DK_PIN19_X = 1.4
DK_ROW_N = 72.0           # the J2 row; J3 is 25.4 mm south of it
U4 = add('ESP32_DevKitC_V4_Socket', 'U4', 'ESP32-DevKitC')
put_pad_at(U4, '19', DK_PIN19_X, DK_ROW_N)
D1 = add('D_DO-41_P10.16mm', 'D1', '1N5817')
put_pad_at(D1, '1', 4.0, 75.6)                    # cathode to the DevKitC's 5V, west
# the speed resistors stand north-south beside SVN, SVP and 3V3 (J2 pins 4, 3, 1)
R14 = add('R_Axial_P10.16mm', 'R14', '10k', 270); put_pad_at(R14, '1', 38.5, 76.0)
R13 = add('R_Axial_P10.16mm', 'R13', '10k', 270); put_pad_at(R13, '1', 42.5, 76.0)
R15 = add('R_Axial_P10.16mm', 'R15', '1k', 270); put_pad_at(R15, '1', 46.5, 76.0)
# the back's lettering goes under the module, west of the resistors: no copper
# on the back there (BACK_TEXT is kept clear by the router, below)
BACK_TEXT = (2.5, 79.0, 37.0, 95.8)
BACK_X = (BACK_TEXT[0] + BACK_TEXT[2]) / 2
JP1 = add('PinHeader_1x03_P2.54mm', 'JP1', 'SPEED')
put_pad_at(JP1, '1', 61.5, 78.0)
UNDER_MODULE |= {('D1', 'U4'), ('R13', 'U4'), ('R14', 'U4'), ('R15', 'U4')}

# small parts carry their reference in the middle of their body, where
# nothing else can overlap it
def mid_ref(fp, dy=0.0):
    xs = [padpos(fp, p.GetNumber()) for p in fp.Pads()]
    small_ref(fp, sum(x for x, _ in xs) / len(xs), sum(y for _, y in xs) / len(xs) + dy, 0.8)
for fp in [R10, R11, C10, C11, R12, C5, C6, D1, R13, R14, R15] + CAPS:
    mid_ref(fp)
mid_ref(C12, 2.1)
for fp in [U3, J5]:
    small_ref(fp)

# --- placement checks ---------------------------------------------------------
clash = []
body = {fp.GetReference(): crtyd(fp) for fp in b.GetFootprints()}
refs = sorted(body)
for i, r1 in enumerate(refs):
    a = body[r1]
    for r2 in refs[i + 1:]:
        c = body[r2]
        if a[0] < c[1] and c[0] < a[1] and a[2] < c[3] and c[2] < a[3] \
                and (r1, r2) not in UNDER_MODULE:
            clash.append(('courtyard', r1, r2))
# ... and the switch must really be between the header rows, clear of them
_x = [TOMM(p.GetPosition().x) for p in U1.Pads()]
_rows = (min(_x) + 1.0, max(_x) - 1.0)            # inner edges of the row pads
if not (_rows[0] < body['SW4'][0] and body['SW4'][1] < _rows[1]):
    clash.append(('SW4 not between the Nano header rows',))
# parts allowed past an edge: J3's barrel (east) and the tactiles' plungers
for ref, (l, r, t, bo) in body.items():
    east = W + (4.0 if ref == 'J3' else 0.6)
    west = -1.3 if ref == 'U4' else -0.6     # the DevKitC's micro-USB, out of the left edge
    north = -(TACT_OUT + 0.01) if ref == 'SW4' else -0.6
    south = H + 0.6
    if l < west or r > east or t < north or bo > south:
        clash.append(('off-board', ref, (round(l, 2), round(r, 2), round(t, 2), round(bo, 2))))
def mean(fp, axis):
    v = [padpos(fp, p.GetNumber())[axis] for p in fp.Pads() if p.GetNumber()]
    return sum(v) / len(v)
_l, _r, _t, _b = body['J3']
if mean(J3, 0) > (_l + _r) / 2: clash.append(('jack faces inward',))
# a PTS645's contacts are at its plunger end and its two pegs behind them
# (SW4 faces north, out of the rear)
for s, south in ((SW4, False),):
    pegs = [TOMM(p.GetPosition().y) for p in s.Pads() if not p.GetNumber()]
    if (mean(s, 1) < sum(pegs) / len(pegs)) == south: clash.append(('button faces inward', s.GetReference()))
_l, _r, _t, _b = body['J5']
if mean(J5, 0) > (_l + _r) / 2: clash.append(('SD slot faces inward',))
for c in CAPS:
    if padpos(c, '1')[1] > padpos(c, '2')[1]: clash.append(('cap pad 1 not north', c.GetReference()))
# keep the USB-C plug's space clear: 12 mm in front of the Nano's USB-C
_l, _r, _t, nano_s = body['U1']
for ref, (l, r, t, bo) in body.items():
    if ref != 'U1' and l < X_NANO + 7 and r > X_NANO - 7 and t < nano_s + 12 and bo > nano_s:
        clash.append(('in the USB-C plug space', ref))
# the DevKitC's USB end really is on the west edge, its rows 25.4 mm apart
if not (padpos(U4, '19')[0] < padpos(U4, '1')[0] and abs(padpos(U4, '38')[1] - padpos(U4, '19')[1] - 25.4) < 0.01):
    clash.append(('DevKitC turned the wrong way',))
if clash:
    print('PLACEMENT:', clash); raise SystemExit(1)

# --- outline and silkscreen ---------------------------------------------------
for a, z in [((0, 0), (W, 0)), ((W, 0), (W, H)), ((W, H), (0, H)), ((0, H), (0, 0))]:
    s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pcbnew.VECTOR2I(MM(a[0]), MM(a[1]))); s.SetEnd(pcbnew.VECTOR2I(MM(z[0]), MM(z[1])))
    s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(MM(0.1)); b.Add(s)
for J, x, name in ((J1, X_J1, 'JOY RIGHT'), (J2, X_J2, 'JOY LEFT')):
    small_ref(J, x, 3.0)
    silk(name, x, 5.2, 0.9)
    silk('1=V+ 2=GND 3=X', x, 7.4, 0.8)
    silk('4=FIRE 5=Y 8=FIRE2', x, 9.6, 0.8)
small_ref(J3, 91.0, 34.5); silk('PHONES', 96.0, 34.5, 0.8)
# under the Nano: readable while fitting the button, hidden once it is in
_l, _r, _t, _b = body['SW4']
small_ref(SW4, (_l + _r) / 2, _b + 1.0, 0.8)
silk('DISPLAY', (_l + _r) / 2, _b + 2.4, 0.8)
silk('USB-C: 90 DEG PLUG, CABLE WEST', X_NANO, 60.5, 0.9)
silk('TO THE WEST BAY, OUT THE REAR', X_NANO, 62.0, 0.9)   # the case's west bay (2026-12-11)
silk('KEYBOARD', X_PICO, 2.4 + 52.6 + 1.6, 0.8)
for _g in U4.GraphicalItems():            # its outline and USB run past the west edge:
    if _g.GetLayer() == pcbnew.F_SilkS:     # keep them on fab, and draw the outline
        _g.SetLayer(pcbnew.F_Fab)           # again clipped to the board
_ux0 = 0.3; _ux1 = DK_PIN19_X - DK_USB_TO_PIN + DK_LEN; _uy0 = DK_ROW_N - 1.25; _uy1 = DK_ROW_N + 25.4 + 1.25
for a, z in [((_ux0, _uy0), (_ux1, _uy0)), ((_ux1, _uy0), (_ux1, _uy1)), ((_ux1, _uy1), (_ux0, _uy1))]:
    _s = pcbnew.PCB_SHAPE(b); _s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    _s.SetStart(pcbnew.VECTOR2I(MM(a[0]), MM(a[1]))); _s.SetEnd(pcbnew.VECTOR2I(MM(z[0]), MM(z[1])))
    _s.SetLayer(pcbnew.F_SilkS); _s.SetWidth(MM(0.12)); b.Add(_s)
small_ref(U4, 26.0, DK_ROW_N + 4.0, 1.0)
silk('FUJINET  ESP32-DevKitC', 26.0, DK_ROW_N + 21.0, 1.0)
silk('<- USB END', 9.0, DK_ROW_N + 12.7, 0.9)    # which way round it goes in; the case has no window for it (2026-12-11)
small_ref(JP1, 61.5, 75.6, 0.8)
silk('COCO2', 65.4, 78.0, 0.8); silk('COCO3', 65.4, 83.08, 0.8)
silk('SPEED', 61.5, 86.4, 0.8)
# the board's name on the back, which is otherwise bare
silk(BOARD_NAME, BACK_X, 81.6, 1.8, pcbnew.B_SilkS, True)
silk(BOARD_REV, BACK_X, 84.6, 1.2, pcbnew.B_SilkS, True)
silk('BUZZ J1/J2 PINS BEFORE SOLDERING', BACK_X, 87.2, 0.9, pcbnew.B_SilkS, True)
silk('REAR: USB-C  KEYBOARD  HDMI  DISPLAY  JOY L/R', BACK_X, 89.6, 0.8, pcbnew.B_SilkS, True)
silk('RIGHT: PHONES  SD CARD', BACK_X, 91.4, 0.8, pcbnew.B_SilkS, True)

# --- nets ---------------------------------------------------------------------
PICO_GND = ['3', '8', '13', '18', '23', '28', '33', '38']
NETS = {
 'GND': [('U1', '20'), ('U1', '22'), ('U1', '35')] + [('U2', p) for p in PICO_GND] +
        [('U3', p) for p in ['9', '14', '5', '6', '7', '8']] +
        [('J1', '2'), ('J1', 'E1'), ('J1', 'E2'), ('J2', '2'), ('J2', 'E1'), ('J2', 'E2')] +
        [('C%d' % i, '1') for i in (1, 2, 3, 4, 5, 6)] +
        [('SW4', '2'), ('J5', '3'),
         ('C10', '1'), ('C11', '1'), ('R12', '2'), ('J3', '1')] +
        [('H%d' % (i + 1), '1') for i in range(len(HOLES))] +
        [('U4', '14'), ('U4', '20'), ('U4', '26'), ('R13', '2'), ('R14', '2')],
 '+3V3': [('U1', '19'), ('U3', '16'), ('U3', '15'), ('C5', '2'), ('C6', '2'),
          ('J1', '1'), ('J2', '1')],
 # the Nano's USB-C 5 V: the Pico's VBUS (so the keyboard), and the SD module
 '+5V': [('U1', '21'), ('U2', '40'), ('J5', '1'), ('D1', '2')],
 # FujiNet: the bit-banger to the DevKitC (pads 20-38 are its J3 pins 1-19)
 'FUJI_TX': [('U1', '38'), ('U4', '8')],          # PA1 -> IO33
 'FUJI_RX': [('U1', '37'), ('U4', '25')],         # IO21 -> PB0
 'ESP_5V': [('D1', '1'), ('U4', '19')],
 # the DevKitC's own 3.3 V, kept apart from the Nano's +3V3
 'ESP_3V3': [('U4', '1'), ('R15', '1')],
 'SPD_COM': [('R15', '2'), ('JP1', '2')],
 'SPD_SVP': [('U4', '3'), ('R13', '1'), ('JP1', '1')],
 'SPD_SVN': [('U4', '4'), ('R14', '1'), ('JP1', '3')],
 'ADC_CS': [('U1', '1'), ('U3', '10')], 'ADC_CLK': [('U1', '2'), ('U3', '13')],
 'ADC_DIN': [('U1', '3'), ('U3', '11')], 'ADC_DOUT': [('U1', '5'), ('U3', '12')],
 'JOY1_X': [('J1', '3'), ('U3', '1'), ('C1', '2')], 'JOY1_Y': [('J1', '5'), ('U3', '2'), ('C2', '2')],
 'JOY2_X': [('J2', '3'), ('U3', '3'), ('C3', '2')], 'JOY2_Y': [('J2', '5'), ('U3', '4'), ('C4', '2')],
 'FIRE_R': [('J1', '4'), ('U1', '29')],
 'FIRE_L': [('J2', '4'), ('U1', '30')],
 # fire 2, the centre contact (Tandy pin 6, Lumberg hole 8), on its own pin
 # (FPGA 30, 41), read as a CoCo 3 reads it.  A one-button stick has no pin
 # 6: the pin stays at its pull-up.  Holes 1-5 are unchanged.
 'FIRE2_R': [('J1', '8'), ('U1', '13')],
 'FIRE2_L': [('J2', '8'), ('U1', '26')],
 # the DISPLAY button, to ground, on FPGA 29 (btn_vid_n)
 'VID_BTN_N': [('SW4', '1'), ('U1', '12')],
 'KBD_TX': [('U2', '1'), ('U1', '14')],
 'SD_CS': [('U1', '8'), ('J5', '7')], 'SD_MOSI': [('U1', '9'), ('J5', '6')],
 'SD_SCK': [('U1', '10'), ('J5', '4')], 'SD_MISO': [('U1', '11'), ('J5', '5')],
 'AUD_RAW': [('U1', '33'), ('R10', '1')],
 'AUD_A': [('R10', '2'), ('C10', '2'), ('R11', '1')],
 'AUD_B': [('R11', '2'), ('C11', '2'), ('C12', '1')],
 'PHONES': [('C12', '2'), ('R12', '1'), ('J3', '2'), ('J3', '3'), ('J3', '4'), ('J3', '5')],
}
with open('netlist.json', 'w') as f:
    json.dump({k: sorted(v) for k, v in NETS.items()}, f, indent=1, sort_keys=True)

fps = {f.GetReference(): f for f in b.GetFootprints()}
def pads(ref, num):
    r = [p for p in fps[ref].Pads() if p.GetNumber() == num]
    if not r: raise KeyError('%s.%s' % (ref, num))
    return r
netobj = {}
for name, members in NETS.items():
    ni = pcbnew.NETINFO_ITEM(b, name); b.Add(ni); netobj[name] = ni
    for ref, num in members:
        for p in pads(ref, num): p.SetNet(ni)

# --- routing ------------------------------------------------------------------
route.resize(W, H)
# The DISPLAY button's net goes straight after the supply and the audio: it
# leaves from under the Nano's HDMI end, where the corridors round the header
# rows are few, and anything routed before it can take them.
ORDER = ['+3V3', 'AUD_RAW', 'VID_BTN_N', 'JOY1_X', 'JOY1_Y', 'JOY2_X', 'JOY2_Y',
         'FIRE_L', 'FIRE_R', 'ADC_CS', 'ADC_CLK', 'ADC_DIN', 'ADC_DOUT',
         'SD_CS', 'SD_MOSI', 'SD_SCK', 'SD_MISO',
         'AUD_A', 'AUD_B', 'PHONES', 'FIRE2_R', 'FIRE2_L',
         'KBD_TX', 'FUJI_TX', 'FUJI_RX', 'ESP_3V3', 'SPD_COM', 'SPD_SVP', 'SPD_SVN',
         '+5V', 'ESP_5V', 'GND']
if os.environ.get('ROUTE_ORDER'):
    head = os.environ['ROUTE_ORDER'].split(',')
    ORDER = head + [n for n in ORDER if n not in head]
assert set(ORDER) == set(NETS), set(ORDER) ^ set(NETS)
NI = {n: i for i, n in enumerate(ORDER)}
owner = route.build(b, ORDER)
used = route.new_used()
# no track or via under the SD module, on either layer, east of its pad
# column (its west overhang, 2.5 mm, only covers its own header holes and the
# tracks into them).  Its underside carries solder joints that sit on the
# board's solder mask, so only bare mask may be under them.
_sl, _sr, _st, _sb = crtyd(J5)
SD_PADS_X = padpos(J5, '1')[0]
SD_KEEPOUT = (SD_PADS_X + 1.6, _st - 0.3, W, _sb + 0.3)
_k = route.GRID
for ix in range(int(SD_KEEPOUT[0] / _k), int(SD_KEEPOUT[2] / _k) + 2):
    for iy in range(int(SD_KEEPOUT[1] / _k), min(route.NY, int(SD_KEEPOUT[3] / _k) + 2)):
        if 0 <= ix < route.NX:
            owner[0][ix * route.NY + iy] = -2; owner[1][ix * route.NY + iy] = -2

# the back's lettering: no track on the back, and no via, inside BACK_TEXT
for ix in range(int(BACK_TEXT[0] / _k), int(BACK_TEXT[2] / _k) + 2):
    for iy in range(int(BACK_TEXT[1] / _k), int(BACK_TEXT[3] / _k) + 2):
        used[1][ix * route.NY + iy] = -3
        owner[1][ix * route.NY + iy] = -2

def ppos(ref, num):
    q = pads(ref, num)[0].GetPosition(); return TOMM(q.x), TOMM(q.y)

fails = []
def connect(name, a, t, layers=((0, 0), (0, 1), (1, 0), (1, 1))):
    ca = route.cell(*a); ct = route.cell(*t)
    for sl, gl in layers:
        p = route.astar(owner, used, NI[name], (ca[0], ca[1], sl), (ct[0], ct[1], gl))
        if p:
            route.mark(used, p, NI[name]); route.emit(b, p, netobj[name]); return True
    fails.append((name, a, t)); return False

def route_net(name, pts):
    """Nearest-first spanning tree over the net's pad positions."""
    pts = list(dict.fromkeys(pts))
    done = [pts[0]]; todo = pts[1:]
    while todo:
        a, t = min(((a, t) for a in done for t in todo),
                   key=lambda at: abs(at[0][0] - at[1][0]) + abs(at[0][1] - at[1][1]))
        connect(name, a, t)
        done.append(t); todo.remove(t)

for name in ORDER:
    if name == 'GND':
        continue
    route_net(name, [(TOMM(p.GetPosition().x), TOMM(p.GetPosition().y))
                     for r, n in NETS[name] for p in pads(r, n)])
    print('routed', name, flush=True)

# the router can leave two vias of one net a grid step apart where a path
# changes layer, goes one cell and changes back: keep one
_vias = [t for t in b.GetTracks() if t.Type() == pcbnew.PCB_VIA_T]
_kept = []
for v in _vias:
    p = v.GetPosition()
    if any(k.GetNetCode() == v.GetNetCode() and abs(TOMM(k.GetPosition().x - p.x)) < 0.6
           and abs(TOMM(k.GetPosition().y - p.y)) < 0.6 for k in _kept):
        b.Remove(v)
    else:
        _kept.append(v)

# --- ground pour --------------------------------------------------------------
# solid to the pour: the module and ADC grounds (as on REV 5), the mounting
# holes, and the ground pads the thermal spokes could not all reach
for ref, nums in (('U1', ['20', '22', '35']), ('U2', PICO_GND),
                  ('U3', ['9', '14', '5', '6', '7', '8']), ('SW4', ['2']), ('C11', ['1']),
                  ('U4', ['14', '20', '26'])) + \
                 tuple(('H%d' % (i + 1), ['1']) for i in range(len(HOLES))):
    for num in nums:
        for p in pads(ref, num): p.SetLocalZoneConnection(pcbnew.ZONE_CONNECTION_FULL)
for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
    z = pcbnew.ZONE(b); z.SetLayer(layer); z.SetNet(netobj['GND'])
    z.SetLocalClearance(MM(0.2)); z.SetMinThickness(MM(0.25))
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
    z.SetThermalReliefGap(MM(0.3)); z.SetThermalReliefSpokeWidth(MM(0.4))
    z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    o = z.Outline(); o.NewOutline()
    for x, y in [(0.3, 0.3), (W - 0.3, 0.3), (W - 0.3, H - 0.3), (0.3, H - 0.3)]:
        o.Append(MM(x), MM(y))
    b.Add(z)
# and the same area as a KiCad rule area, so DRC holds it too: no tracks,
# vias or pour on F.Cu under the module (the back keeps its pour)
ra = pcbnew.ZONE(b); ra.SetIsRuleArea(True)
ra.SetLayer(pcbnew.F_Cu)
ra.SetDoNotAllowTracks(True); ra.SetDoNotAllowVias(True); ra.SetDoNotAllowZoneFills(True)
ra.SetDoNotAllowPads(False); ra.SetDoNotAllowFootprints(False)
ra.SetZoneName('SD module, no copper under it')
o = ra.Outline(); o.NewOutline()
for x, y in [(SD_KEEPOUT[0], SD_KEEPOUT[1]), (W - 0.3, SD_KEEPOUT[1]),
             (W - 0.3, SD_KEEPOUT[3]), (SD_KEEPOUT[0], SD_KEEPOUT[3])]:
    o.Append(MM(x), MM(y))
b.Add(ra)
rb = pcbnew.ZONE(b); rb.SetIsRuleArea(True)
rb.SetLayer(pcbnew.B_Cu)
rb.SetDoNotAllowTracks(True); rb.SetDoNotAllowVias(True); rb.SetDoNotAllowZoneFills(False)
rb.SetDoNotAllowPads(False); rb.SetDoNotAllowFootprints(False)
o = rb.Outline(); o.NewOutline()
for x, y in [(SD_KEEPOUT[0], SD_KEEPOUT[1]), (W - 0.3, SD_KEEPOUT[1]),
             (W - 0.3, SD_KEEPOUT[3]), (SD_KEEPOUT[0], SD_KEEPOUT[3])]:
    o.Append(MM(x), MM(y))
b.Add(rb)
# no pour under the DevKitC's WROVER antenna, on either layer: a ground plane
# under it detunes it.  (Tracks may cross; the antenna is 13 mm above them.)
_ax0 = DK_PIN19_X - DK_USB_TO_PIN + DK_LEN; _ax1 = _ax0 + DK_ANT
_ay0 = DK_ROW_N + 12.7 - 9.5; _ay1 = DK_ROW_N + 12.7 + 9.5
for _layer, _nm in ((pcbnew.F_Cu, 'antenna F'), (pcbnew.B_Cu, 'antenna B')):
    _ka = pcbnew.ZONE(b); _ka.SetIsRuleArea(True); _ka.SetLayer(_layer)
    _ka.SetDoNotAllowTracks(False); _ka.SetDoNotAllowVias(False); _ka.SetDoNotAllowZoneFills(True)
    _ka.SetDoNotAllowPads(False); _ka.SetDoNotAllowFootprints(False)
    _ka.SetZoneName('DevKitC antenna, no pour (%s)' % _nm)
    _o = _ka.Outline(); _o.NewOutline()
    for x, y in [(_ax0, _ay0), (_ax1, _ay0), (_ax1, _ay1), (_ax0, _ay1)]:
        _o.Append(MM(x), MM(y))
    b.Add(_ka)
b.Save('coconano_pcb.kicad_pcb')
# fill the pour on the board as read back from disk: KiCad 9's filler crashes
# on a board that was only ever built in memory
b = pcbnew.LoadBoard('coconano_pcb.kicad_pcb')
b.BuildConnectivity()
pcbnew.ZONE_FILLER(b).Fill(b.Zones())
b.Save('coconano_pcb.kicad_pcb')

print('board %g x %g mm' % (W, H))
print('tracks:', len([t for t in b.GetTracks() if t.Type() == pcbnew.PCB_TRACE_T]),
      'vias:', len([t for t in b.GetTracks() if t.Type() == pcbnew.PCB_VIA_T]))
print('UNROUTED:', fails if fails else 'NONE')
