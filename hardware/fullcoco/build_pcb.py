"""Full CoCo main board: the CoCo Nano's electronics and a 61-key mechanical
keyboard on one two-layer, all through-hole board.

    python3 build_pcb.py        (KiCad 10's pcbnew Python)

Writes fullcoco.kicad_pcb and netlist.json.  See README.md for the design.

Coordinates: mm, x east, y SOUTH, (0, 0) the rear-left corner seen from the
front.  The REAR edge is y = 0 and carries every connector; the keyboard is
along the front.  The microSD card comes out of the RIGHT side (x = W) on an
extension lead from the Tang Nano's own slot.
"""
import json, os, sys
import pcbnew
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
os.chdir(HERE)
import layout, route

MM = pcbnew.FromMM; TOMM = pcbnew.ToMM
LIB = os.path.join(HERE, 'footprints.pretty')
U = layout.U

# --- board ------------------------------------------------------------------
W, H = layout.BOARD_W, layout.BOARD_H
KX0, KY0 = layout.KX0, layout.KY0     # the keyboard's top-left corner (14 x 5 units)
BOARD_NAME = 'Full CoCo by tazrog'
BOARD_REV = 'PCB REV 2  2026-11-08'

b = pcbnew.CreateEmptyBoard()
ds = b.GetDesignSettings()
ds.SetCopperLayerCount(2)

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
def flush_n(fp, value):
    l, r, t, bo = crtyd(fp); o = fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x, o.y + MM(value - t)))
def centre_x(fp, x):
    l, r, _, _ = crtyd(fp); o = fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x + MM(x - (l + r) / 2), o.y))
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

# --- the rear: modules and connectors ---------------------------------------
# x positions come from layout.REAR, which the case reads too.
RX = layout.REAR
# Tang Nano: HDMI out of the rear edge, USB-C toward the keyboard (a short
# right-angle USB-C extension takes it to the rear panel).  Its own microSD
# slot is NOT used: the card is in J5's module at the rear-right corner.
U1 = add('Sipeed_TangNano20K', 'U1', 'TangNano20K')
centre_x(U1, RX['NANO']); flush_n(U1, 0.0)

# Pico: its micro-USB out of the rear edge (USB gamepads, or a USB keyboard
# beside the built-in one, through an OTG adapter).  It scans the key matrix
# as well as bridging USB.
U2 = add('RaspberryPi_Pico_THT', 'U2', 'Pico')
centre_x(U2, RX['PICO']); flush_n(U2, 0.0)

# Joystick sockets on the rear edge, the right one nearer the right side as on
# a real CoCo.  The footprint's y = 0 is the board edge.
J1 = add('DIN6_240_RightAngle_Lumberg_0105_06', 'J1', 'JOY RIGHT')
J1.SetPosition(pcbnew.VECTOR2I(MM(RX['J1']), MM(0)))
J2 = add('DIN6_240_RightAngle_Lumberg_0105_06', 'J2', 'JOY LEFT')
J2.SetPosition(pcbnew.VECTOR2I(MM(RX['J2']), MM(0)))

# MCP3008 between and below them, with the wiper caps and decoupling as on
# the CoCo Nano board (moved together, same relative places).
ux = RX['U3']
U3 = add('DIP-16_W7.62mm_Socket', 'U3', 'MCP3008', 270)
put_centre(U3, ux, 34.0)
CAPS = []
for i, dx in enumerate([8.5, 3.5, -1.5, -6.5]):
    c = add('C_Disc_P5.00mm', 'C%d' % (i + 1), '10n', 270)
    put_pad_at(c, '2', ux + dx, 26.6); CAPS.append(c)
C5 = add('C_Disc_P5.00mm', 'C5', '100n', 270); put_pad_at(C5, '2', ux + 8.9, 46.6)
C6 = add('C_Disc_P5.00mm', 'C6', '1u', 270); put_pad_at(C6, '2', ux + 2.9, 46.6)

# Headphone jack on the rear edge, barrel out (rotated so the barrel, drawn
# toward -X, points north), and its seven-part filter south of it.
jx = RX['J3']
J3 = add('PJ-307_Horizontal', 'J3', 'PHONES', -90)
put_pad_at(J3, '1', jx, 3.5)
R10 = add('R_Axial_P10.16mm', 'R10', '220R'); put_pad_at(R10, '1', jx - 14.0, 16.0)
R11 = add('R_Axial_P10.16mm', 'R11', '220R'); put_pad_at(R11, '1', jx, 16.0)
C10 = add('C_Disc_P5.00mm', 'C10', '47n'); put_pad_at(C10, '1', jx - 14.0, 22.5)
C11 = add('C_Disc_P5.00mm', 'C11', '220n'); put_pad_at(C11, '1', jx - 6.0, 22.5)
C12 = add('CP_Radial_D6.3mm_P2.50mm', 'C12', '220u 16V'); put_pad_at(C12, '1', jx + 3.0, 23.0)
R12 = add('R_Axial_P10.16mm', 'R12', '1k'); put_pad_at(R12, '1', jx - 14.0, 29.0)

# Reset, rear left: J4 goes to a panel push-button in the rear wall; SW1 is
# the same contact on the board, for the bench.  J4 is 24 mm in, clear of the
# panel button's body behind the rear wall.
J4 = add('PinHeader_1x02_P2.54mm', 'J4', 'RESET PANEL'); put_pad_at(J4, '1', RX['RESET'] - 3.0, 24.0)
SW1 = add('SW_PUSH_6mm', 'SW1', 'RESET'); put_pad_at(SW1, '1', RX['RESET'] + 3.0, 8.0)

# The SD card: a 6-pin SPI microSD module on J5, flat over the rear-right
# corner, its card slot at the board's right edge, so the card goes in through
# the right side of the case near its rear corner.  Wired to Nano header pads
# 8-11 (FPGA 27, 28, 25, 26), the FPGA's second copy of its SD bus.
J5 = add('SD_Module_SPI_6pin', 'J5', 'SD MODULE')
put_pad_at(J5, '1', W - (layout.SD_MOD_L - layout.SD_HDR_IN), layout.SD_Y - 2.5 * 2.54)

# Mounting holes: M3, plated, on GND.  Corners (the rear-right one is the SD
# module's, so that hole is further in), the front edge either side of the
# case's seam (x = W/2), the two ends of the gap between the rear zone and
# the keyboard, and four in the rear zone.  The case clamps the board at
# every one of them.
SEAM = W / 2
HOLES = [(4, 4), (W - 4, 34), (4, 66), (W - 4, 66), (4, 171), (W - 4, 171),
         (SEAM - 11, 171), (SEAM + 11, 171), (50, 30), (75, 10), (118, 45), (RX['USBC'], 42)]
for i, (x, y) in enumerate(HOLES):
    h = add('MountingHole_3.2mm_M3_Pad', 'H%d' % (i + 1), 'M3')
    h.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
    h.Reference().SetVisible(False); h.Value().SetVisible(False)

for fp in [R10, R11, C10, C11, C12, R12, C5, C6, J4, SW1, U3] + CAPS:
    small_ref(fp)

# --- the keyboard -----------------------------------------------------------
KEYS = layout.keys()
SW = []; D = []
DX_K, DX_A, DY = -1.02, 6.6, 8.8      # diode pads, from the key centre
ROW_Y = 11.5                           # the row wire on B.Cu, from the key centre
for n, k in enumerate(KEYS):
    k['x'] = KX0 + k['cx'] * U; k['y'] = KY0 + k['cy'] * U
    wname = ('%.2f' % k['w']).rstrip('0').rstrip('.')
    s = add('SW_MX_%su' % wname, 'SW%d' % (n + 10), k['legend'])
    s.SetPosition(pcbnew.VECTOR2I(MM(k['x']), MM(k['y'])))
    s.Reference().SetVisible(False); s.Value().SetVisible(False)
    d = add('D_DO35_P7.62mm', 'D%d' % (n + 10), '1N4148')
    put_pad_at(d, '1', k['x'] + DX_K, k['y'] + DY)
    d.Reference().SetVisible(False); d.Value().SetVisible(False)
    k['sw'] = s; k['d'] = d; k['net'] = 'K%d' % (n + 10)
    # the legend on the back, where the switch is soldered, mirrored
    silk(k['legend'], k['x'], k['y'] + 4.0, 1.2, pcbnew.B_SilkS, True)
    silk('R%dC%d' % (k['row'], k['col']), k['x'], k['y'] + 5.7, 0.8, pcbnew.B_SilkS, True)

# --- placement checks -------------------------------------------------------
clash = []
body = {}
for fp in b.GetFootprints():
    l, r, t, bo = crtyd(fp)
    body[fp.GetReference()] = (l, r, t, bo)
refs = sorted(body)
for i, r1 in enumerate(refs):
    a = body[r1]
    for r2 in refs[i + 1:]:
        c = body[r2]
        if a[0] < c[1] and c[0] < a[1] and a[2] < c[3] and c[2] < a[3]:
            clash.append(('courtyard', r1, r2))
for ref, (l, r, t, bo) in body.items():
    north = -4.0 if ref == 'J3' else -0.6
    if l < -0.6 or r > W + 0.6 or t < north or bo > H + 0.6:
        clash.append(('off-board', ref, (round(l, 2), round(r, 2), round(t, 2), round(bo, 2))))
_jl, _jr, _jt, _jb = body['J3']
if sum(padpos(J3, n)[1] for n in '12345') / 5 < (_jt + _jb) / 2:
    clash.append(('jack faces inward',))
for c in CAPS:
    if padpos(c, '1')[1] > padpos(c, '2')[1]: clash.append(('cap pad 1 not north', c.GetReference()))
if clash:
    print('PLACEMENT:', clash); raise SystemExit(1)

# --- outline and silkscreen -------------------------------------------------
for a, z in [((0, 0), (W, 0)), ((W, 0), (W, H)), ((W, H), (0, H)), ((0, H), (0, 0))]:
    s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pcbnew.VECTOR2I(MM(a[0]), MM(a[1]))); s.SetEnd(pcbnew.VECTOR2I(MM(z[0]), MM(z[1])))
    s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(MM(0.1)); b.Add(s)
silk(BOARD_NAME, 50.0, 50.0, 2.0)
silk(BOARD_REV, 50.0, 53.5, 1.2)
silk('ALL PARTS THROUGH-HOLE', 50.0, 56.5, 1.0)
silk('REAR EDGE: CONNECTORS.  RIGHT SIDE: SD CARD', 50.0, 58.3, 1.0)
silk('BUZZ J1/J2 PINS BEFORE SOLDERING', RX['U3'], 52.5, 0.9)
silk('USB-C PANEL', RX['USBC'], 4.0, 1.0); silk('SOCKET HERE', RX['USBC'], 5.6, 1.0)
silk('RESET', RX['RESET'] + 6.0, 15.5, 1.0); silk('J4: PANEL BUTTON', RX['RESET'] - 3.0, 30.5, 0.8)
silk('Nano SD slot: NOT USED', RX['NANO'], 59.5, 1.0)
for J in (J1, J2):
    x = TOMM(J.GetPosition().x)
    silk('1=V+ 2=GND 3=X', x, 7.4, 0.8)
    silk('4=FIRE 5=Y 8=FIRE2', x, 9.6, 0.8)
small_ref(J1, RX['J1'], 3.0); small_ref(J2, RX['J2'], 3.0)
silk('JOY RIGHT', RX['J1'], 5.2, 0.9); silk('JOY LEFT', RX['J2'], 5.2, 0.9)
small_ref(J5)

# --- nets -------------------------------------------------------------------
PICO_GND = ['3', '8', '13', '18', '23', '28', '33', '38']
NETS = {
 'GND': [('U1', '20'), ('U1', '22'), ('U1', '35')] + [('U2', p) for p in PICO_GND] +
        [('U3', p) for p in ['9', '14', '5', '6', '7', '8']] +
        [('J1', '2'), ('J1', 'E1'), ('J1', 'E2'), ('J2', '2'), ('J2', 'E1'), ('J2', 'E2')] +
        [('C%d' % i, '1') for i in (1, 2, 3, 4, 5, 6)] +
        [('SW1', '2'), ('J4', '2'), ('J5', '1'), ('C10', '1'), ('C11', '1'), ('R12', '2'), ('J3', '1')] +
        [('H%d' % (i + 1), '1') for i in range(len(HOLES))],
 '+3V3': [('U1', '19'), ('U3', '16'), ('U3', '15'), ('C5', '2'), ('C6', '2'),
          ('J1', '1'), ('J2', '1')],
 'ADC_CS': [('U1', '1'), ('U3', '10')], 'ADC_CLK': [('U1', '2'), ('U3', '13')],
 'ADC_DIN': [('U1', '3'), ('U3', '11')], 'ADC_DOUT': [('U1', '5'), ('U3', '12')],
 'JOY1_X': [('J1', '3'), ('U3', '1'), ('C1', '2')], 'JOY1_Y': [('J1', '5'), ('U3', '2'), ('C2', '2')],
 'JOY2_X': [('J2', '3'), ('U3', '3'), ('C3', '2')], 'JOY2_Y': [('J2', '5'), ('U3', '4'), ('C4', '2')],
 # fire 2 (the centre contact) in parallel with fire 1, as on the Nano board
 'FIRE_R': [('J1', '4'), ('J1', '8'), ('U1', '29')],
 'FIRE_L': [('J2', '4'), ('J2', '8'), ('U1', '30')],
 'RESET_N': [('SW1', '1'), ('J4', '1'), ('U1', '32')],
 'KBD_TX': [('U2', '1'), ('U1', '14')],
 '+5V': [('U1', '21'), ('U2', '40'), ('J5', '2')],
 # the SD module: Nano header pads 8-11 = FPGA 27, 28, 25, 26 (sd2_* in
 # constraints/coco2.cst)
 'SD_CS': [('U1', '8'), ('J5', '6')], 'SD_MOSI': [('U1', '9'), ('J5', '4')],
 'SD_SCK': [('U1', '10'), ('J5', '5')], 'SD_MISO': [('U1', '11'), ('J5', '3')],
 'AUD_RAW': [('U1', '33'), ('R10', '1')],
 'AUD_A': [('R10', '2'), ('C10', '2'), ('R11', '1')],
 'AUD_B': [('R11', '2'), ('C11', '2'), ('C12', '1')],
 'PHONES': [('C12', '2'), ('R12', '1'), ('J3', '2'), ('J3', '3'), ('J3', '4'), ('J3', '5')],
}
ROWNET = ['ROW%d' % r for r in range(layout.NROWS)]
COLNET = ['COL%d' % c for c in range(layout.NCOLS)]
for r in range(layout.NROWS):
    NETS[ROWNET[r]] = [('U2', str(layout.PICO_PIN[layout.ROW_GPIO[r]]))]
for c in range(layout.NCOLS):
    NETS[COLNET[c]] = [('U2', str(layout.PICO_PIN[layout.COL_GPIO[c]]))]
for k in KEYS:
    sref = k['sw'].GetReference(); dref = k['d'].GetReference()
    NETS[COLNET[k['col']]].append((sref, '1'))
    NETS[k['net']] = [(sref, '2'), (dref, '2')]          # switch -> anode
    NETS[ROWNET[k['row']]].append((dref, '1'))           # cathode -> row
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

# --- routing ----------------------------------------------------------------
route.resize(W, H)
ORDER = (['+3V3', 'AUD_RAW', 'JOY1_X', 'JOY1_Y', 'JOY2_X', 'JOY2_Y',
          'FIRE_L', 'FIRE_R', 'ADC_CS', 'ADC_CLK', 'ADC_DIN', 'ADC_DOUT',
          'AUD_A', 'AUD_B', 'PHONES', 'RESET_N', 'SD_CS', 'SD_MOSI', 'SD_SCK', 'SD_MISO',
          'KBD_TX', '+5V']
         + ROWNET + COLNET + [k['net'] for k in KEYS] + ['GND'])
if os.environ.get('ROUTE_ORDER'):
    head = os.environ['ROUTE_ORDER'].split(',')
    ORDER = head + [n for n in ORDER if n not in head]
assert set(ORDER) == set(NETS), set(ORDER) ^ set(NETS)
NI = {n: i for i, n in enumerate(ORDER)}
owner = route.build(b, ORDER)
used = route.new_used()

def ppos(ref, num):
    q = pads(ref, num)[0].GetPosition(); return TOMM(q.x), TOMM(q.y)

# 1. the regular part of the matrix, laid by hand: switch pin 2 round the
#    east locating peg to the diode's anode (F.Cu), the cathode down to the
#    row wire, and one straight row wire per row (B.Cu).
row_x = {r: [] for r in range(layout.NROWS)}
for k in KEYS:
    x, y = k['x'], k['y']; net = netobj[k['net']]; ni = NI[k['net']]
    route.fixed(b, used, [(x + 2.54, y - 5.08), (x + DX_A, y - 5.08), (x + DX_A, y + DY)],
                0, net, ni)
    row_x[k['row']].append(x + DX_K)
# The row wire runs 11.5 mm below its keys' centres, which is 0.57 mm above
# the next row's stabiliser TOP holes (3.05 mm, 12.065 mm below this row's
# centre).  Where one is in the way the wire steps north round it, to just
# under the diodes' pads, and back.
NPTH = []
for fp in b.GetFootprints():
    for p in fp.Pads():
        if p.GetAttribute() == pcbnew.PAD_ATTRIB_NPTH:
            q = p.GetPosition(); NPTH.append((TOMM(q.x), TOMM(q.y), TOMM(p.GetDrillSize().x) / 2))
ROWPTS = {}
def clip(pts, x0, x1):
    """The part of a polyline (increasing x) between x0 and x1."""
    def at(x):
        for (a, ya), (c, yc) in zip(pts, pts[1:]):
            if a <= x <= c:
                return ya if c == a else ya + (yc - ya) * (x - a) / (c - a)
    out = [(x0, at(x0))] + [p for p in pts if x0 < p[0] < x1] + [(x1, at(x1))]
    return out
for r in range(layout.NROWS):
    y = KY0 + (r + 0.5) * U + ROW_Y
    xs = sorted(row_x[r])
    # laid out a little past both ends, so a hole just beyond the last
    # cathode still gets its step, then trimmed to the cathodes
    e0, e1 = xs[0] - 6, xs[-1] + 6
    pts = [(e0, y)]
    for hx, hy, hr in sorted(h for h in NPTH if e0 + 3 < h[0] < e1 - 3 and abs(h[1] - y) < h[2] + 0.45):
        yd = hy - hr - 0.45
        a = hr + 0.7 + (y - yd)
        pts += [(hx - a, y), (hx - hr - 0.7, yd), (hx + hr + 0.7, yd), (hx + a, y)]
    pts.append((e1, y))
    ROWPTS[r] = pts
    if xs[-1] > xs[0]:
        route.fixed(b, used, clip(pts, xs[0], xs[-1]), 1, netobj[ROWNET[r]], NI[ROWNET[r]])
# the cathodes' stubs down to their row wire (which may be stepped up there)
def y_at(pts, x):
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        if x0 <= x <= x1:
            return y0 if x1 == x0 else y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    raise ValueError(x)
for k in KEYS:
    rn = ROWNET[k['row']]; x = k['x'] + DX_K
    if len(row_x[k['row']]) == 1:
        continue                      # a row of one key: routed to its cathode
    route.fixed(b, used, [(x, k['y'] + DY), (x, y_at(ROWPTS[k['row']], x))], 1, netobj[rn], NI[rn])

fails = []
def connect(name, a, t, window=None, layers=((0, 0), (0, 1), (1, 0), (1, 1))):
    ca = route.cell(*a); ct = route.cell(*t)
    for sl, gl in layers:
        p = route.astar(owner, used, NI[name], (ca[0], ca[1], sl), (ct[0], ct[1], gl), window)
        if p:
            route.mark(used, p, NI[name]); route.emit(b, p, netobj[name]); return True
    if window is not None:
        return connect(name, a, t, None, layers)
    fails.append((name, a, t)); return False

def route_net(name, pts):
    """Nearest-first spanning tree over the net's pad positions."""
    pts = list(dict.fromkeys(pts))
    done = [pts[0]]; todo = pts[1:]
    while todo:
        a, t = min(((a, t) for a in done for t in todo),
                   key=lambda at: abs(at[0][0] - at[1][0]) + abs(at[0][1] - at[1][1]))
        connect(name, a, t, window=120)
        done.append(t); todo.remove(t)

KEYNETS = {k['net'] for k in KEYS}
# 2. the electronics, as on the Nano board but spread out
for name in ORDER:
    if name in ROWNET or name in COLNET or name in KEYNETS or name == 'GND':
        continue
    # every pad of a number: SW1 has two pad 1s, joined inside the switch,
    # and DRC wants copper between them too
    route_net(name, [(TOMM(p.GetPosition().x), TOMM(p.GetPosition().y))
                     for r, n in NETS[name] for p in pads(r, n)])
    print('routed', name, flush=True)

# 2b. ground pins the pour cannot reach.  Along a module header row nearly
#    every pad carries no net, so the pour keeps a dead band both sides of
#    it, and a GND pin there can end up touching no copper: route those to a
#    mounting hole, which is in the pour for certain.
def gnd_tie(a, targets):
    for t in targets:
        n = len(fails)
        connect('GND', ppos(*a), ppos(*t))
        if len(fails) == n: return
        fails.pop()                     # that one failed: try the next
    fails.append(('GND', a, 'no target reached'))
gnd_tie(('U2', '18'), [('U2', '23'), ('U2', '13'), ('U2', '28'), ('H11', '1'), ('U2', '8')])

# 3. each column, key to key down the rows, then the top key up to the Pico
for c in range(layout.NCOLS):
    ks = sorted([k for k in KEYS if k['col'] == c], key=lambda k: k['row'])
    for k0, k1 in zip(ks, ks[1:]):
        connect(COLNET[c], ppos(k0['sw'].GetReference(), '1'),
                ppos(k1['sw'].GetReference(), '1'), window=80, layers=((0, 0), (1, 1), (0, 1), (1, 0)))
for c in range(layout.NCOLS):
    k0 = min([k for k in KEYS if k['col'] == c], key=lambda k: k['row'])
    connect(COLNET[c], ppos('U2', str(layout.PICO_PIN[layout.COL_GPIO[c]])),
            ppos(k0['sw'].GetReference(), '1'))
    print('routed', COLNET[c], flush=True)
# 4. each row wire, from its west end, to the Pico
for r in range(layout.NROWS):
    k0 = min([k for k in KEYS if k['row'] == r], key=lambda k: k['x'])
    connect(ROWNET[r], ppos('U2', str(layout.PICO_PIN[layout.ROW_GPIO[r]])),
            ppos(k0['d'].GetReference(), '1'))
    print('routed', ROWNET[r], flush=True)

# --- ground pour ------------------------------------------------------------
for ref, nums in (('U1', ['20', '22', '35']), ('U2', PICO_GND),
                  ('U3', ['9', '14', '5', '6', '7', '8'])):
    for num in nums:
        for p in pads(ref, num): p.SetLocalZoneConnection(pcbnew.ZONE_CONNECTION_FULL)
for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
    z = pcbnew.ZONE(b); z.SetLayer(layer); z.SetNet(netobj['GND'])
    z.SetLocalClearance(MM(0.25)); z.SetMinThickness(MM(0.25))
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
    z.SetThermalReliefGap(MM(0.3)); z.SetThermalReliefSpokeWidth(MM(0.4))
    z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    o = z.Outline(); o.NewOutline()
    for x, y in [(0.3, 0.3), (W - 0.3, 0.3), (W - 0.3, H - 0.3), (0.3, H - 0.3)]:
        o.Append(MM(x), MM(y))
    b.Add(z)
pcbnew.ZONE_FILLER(b).Fill(b.Zones())
b.Save('fullcoco.kicad_pcb')

print('board %g x %g mm, %d keys' % (W, H, len(KEYS)))
print('tracks:', len([t for t in b.GetTracks() if t.Type() == pcbnew.PCB_TRACE_T]),
      'vias:', len([t for t in b.GetTracks() if t.Type() == pcbnew.PCB_VIA_T]))
print('UNROUTED:', fails if fails else 'NONE')
