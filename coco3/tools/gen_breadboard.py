#!/usr/bin/env python3
"""The breadboard build: one table, three pictures, and the step lists.

Everything the manual says about wiring the CoCo2 Nano up on a breadboard comes
out of the STEPS table below -- the pictures in docs/img/bb_stage*.svg AND the
numbered step lists the manual prints beside them.  Change a hole here and both
change together; there is no second copy to forget.

    python3 tools/gen_breadboard.py            # writes docs/img/bb_stage{1,2,3}.svg
    import gen_breadboard; gen_breadboard.steps_html(2)   # the manual's builder

Every connection is taken from the project's own sources, not re-derived:

  * Tang Nano header order     hardware/joystick_board/NETLIST.md, and the
                               Sipeed datasheet v1.3 p.5 it was checked against
  * FPGA pin functions         constraints/coco2.cst
  * the Pico's three wires     tools/pico/README.md  (GP0, GND, VBUS)
  * the joystick stage         docs/joysticks.md, "Point-to-point wire list"
  * the audio stage            docs/headphones.md, "On a breadboard"

WHY THE TANG NANO IS NOT ON THE BREADBOARD.  Its two header rows are 20.32 mm
-- 0.8 inch, eight pitches -- apart (Sipeed_TangNano20K.kicad_mod, pads at
x = +/-10.16; measured off Sipeed's datasheet drawing 2026-09-27 -- it was
wrongly 19.05 mm before).  So it does plug in, straddling the channel in
columns b and h, but its 22.55 mm body covers c-g and leaves one or two free
holes per pin: not enough.  It sits beside the board on female-to-male jumpers
instead, which is also how every one of the project's own breadboard bring-ups
was done.

The breadboard is a standard 830-point one drawn LANDSCAPE, the way most
breadboard pictures are: row 1 at the left, columns a-e in the lower half, f-j
in the upper half, the centre channel between e and f.
"""
import html
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "docs", "img")

# --- the Tang Nano's headers, counted from the USB-C end --------------------
# NETLIST.md: "East header (pads 1-20)" and "West header (pads 21-40)".  With
# the module component side up and USB-C at the top these are the LEFT and
# RIGHT headers; in the landscape pictures here USB-C points left, so header A
# is along the bottom edge (facing the breadboard) and header B along the top.
HDR_A = "73 74 75 85 77 15 16 27 28 25 26 29 30 31 17 20 19 18 3V3 GND".split()
HDR_B = "5V GND 76 80 42 41 56 54 51 48 55 49 86 79 GND 3V3 72 71 53 52".split()

def nano(label, header=None):
    """A Nano pin by its printed label.  GND and 3V3 appear more than once, so
    those take the header and position explicitly: ('A', 20)."""
    if header:
        h, pos = header
        row = HDR_A if h == "A" else HDR_B
        assert row[pos - 1] == label, (label, header)
        return ("nano", h, pos)
    hits = [("A", i + 1) for i, p in enumerate(HDR_A) if p == label] + \
           [("B", i + 1) for i, p in enumerate(HDR_B) if p == label]
    assert len(hits) == 1, (label, hits)
    return ("nano",) + hits[0]

def nano_desc(end):
    _, h, pos = end
    label = (HDR_A if h == "A" else HDR_B)[pos - 1]
    nth = {1: "1st", 2: "2nd", 3: "3rd"}.get(pos, "%dth" % pos)
    what = "pin <b>%s</b>" % label if label[0].isdigit() else "<b>%s</b>" % label
    return "Nano %s <span class=\"where\">(header %s, %s from USB-C)</span>" % (what, h, nth)

# --- colours ---------------------------------------------------------------
WIRE = {
    "red": "#d8262e", "black": "#1b1b1b", "orange": "#f07a18",
    "yellow": "#f2c21b", "white": "#f4f1e8", "blue": "#1f5fd0",
    "green": "#1e9b45", "purple": "#8a3fc4", "grey": "#8e8e8e",
    "brown": "#8a5325", "pink": "#e8559b", "cyan": "#1bb6c9",
}

# --- the build --------------------------------------------------------------
# Each step is a dict.  kind "wire": a jumper from `a` to `b`.  kind "part": a
# component placed on the board, drawn by its `draw` entry.  Holes are
# ("bb", row, column); rails are ("rail", "T+"/"T-"/"B-"/"B+", row) -- T is the
# pair along the top edge, B along the bottom, + red and - blue.
STEPS = []

def part(stage, ref, draw, text, **kw):
    STEPS.append(dict(kind="part", stage=stage, ref=ref, draw=draw, text=text, **kw))

def wire(stage, colour, a, b, text, lead=False):
    STEPS.append(dict(kind="wire", stage=stage, colour=colour, a=a, b=b,
                      text=text, lead=lead))

# ---- stage 1: the Tang Nano, the Pico and the reset button -----------------
wire(1, "black", nano("GND", ("A", 20)), ("rail", "T-", 52),
     "Ground from the Nano to the <b>top blue (&minus;)</b> rail, straight below it.")
wire(1, "red", nano("3V3", ("A", 19)), ("rail", "T+", 51),
     "3.3&nbsp;V from the Nano to the <b>top red (+)</b> rail. "
     "This is the <b>only</b> supply any rail ever carries.")
wire(1, "black", ("rail", "T-", 62), ("rail", "B-", 62),
     "Join the two blue rails at the right-hand end, so the bottom pair is live too.")
wire(1, "red", ("rail", "T+", 63), ("rail", "B+", 63),
     "Join the two red rails beside it.")
part(1, "U2", "pico",
     "Push the <b>Pico</b> in across the channel, rows 1&ndash;20, pins in "
     "columns <b>c</b> and <b>h</b>, micro-USB overhanging the left end. "
     "Pin&nbsp;1 is then hole <b>c1</b>.")
wire(1, "black", ("bb", 3, "b"), ("rail", "B-", 3),
     "Pico pin 3 (GND) from <b>b3</b> to the bottom blue rail.")
wire(1, "yellow", nano("31"), ("bb", 1, "a"),
     "The keyboard link: %s to <b>a1</b>, Pico pin 1 (GP0)." % nano_desc(nano("31")))
wire(1, "orange", nano("5V"), ("bb", 1, "j"),
     "5&nbsp;V: %s to <b>j1</b>, Pico pin 40 (VBUS). <b>Straight to the "
     "Pico &mdash; never to a rail.</b>" % nano_desc(nano("5V")))
part(1, "SW1", "button",
     "The <b>reset button</b> across the channel at rows 24&ndash;26, "
     "legs in <b>e24 f24 e26 f26</b>.")
wire(1, "white", nano("49"), ("bb", 24, "a"),
     "%s to <b>a24</b>, one corner of the button." % nano_desc(nano("49")))
wire(1, "black", ("bb", 26, "j"), ("rail", "T-", 26),
     "The <b>diagonally opposite</b> corner, <b>j26</b>, to the top blue rail.")

# ---- stage 2: the joystick converter and two sockets -----------------------
part(2, "U3", "mcp3008",
     "The <b>MCP3008</b> across the channel at rows 32&ndash;39, <b>notch to "
     "the left</b>. Pin 1 is then <b>e32</b> and pin 16 is <b>f32</b>.")
wire(2, "red", ("bb", 32, "j"), ("rail", "T+", 32), "Chip pin 16 (VDD), <b>j32</b>, to the top red rail.")
wire(2, "red", ("bb", 33, "j"), ("rail", "T+", 33), "Chip pin 15 (VREF), <b>j33</b>, to the top red rail.")
wire(2, "black", ("bb", 34, "j"), ("rail", "T-", 34), "Chip pin 14 (AGND), <b>j34</b>, to the top blue rail.")
wire(2, "black", ("bb", 39, "j"), ("rail", "T-", 39), "Chip pin 9 (DGND), <b>j39</b>, to the top blue rail.")
for r, ch in ((36, 4), (37, 5), (38, 6), (39, 7)):
    wire(2, "black", ("bb", r, "a"), ("rail", "B-", r),
         "Unused input CH%d, <b>a%d</b>, to the bottom blue rail." % (ch, r))
wire(2, "blue", nano("73"), ("bb", 38, "h"),
     "%s to <b>h38</b> &mdash; chip pin 10, CS." % nano_desc(nano("73")))
wire(2, "green", nano("74"), ("bb", 35, "h"),
     "%s to <b>h35</b> &mdash; chip pin 13, CLK." % nano_desc(nano("74")))
wire(2, "purple", nano("75"), ("bb", 37, "h"),
     "%s to <b>h37</b> &mdash; chip pin 11, DIN." % nano_desc(nano("75")))
wire(2, "grey", nano("77"), ("bb", 36, "h"),
     "%s to <b>h36</b> &mdash; chip pin 12, DOUT. "
     "<i>The one before it, 85, is skipped: it belongs to the microSD slot.</i>" % nano_desc(nano("77")))
part(2, "C1-C4", "wipercaps",
     "Four <b>100&nbsp;nF</b> caps, one from each of <b>a32 a33 a34 a35</b> "
     "to the bottom blue rail. They settle the four joystick inputs.")
part(2, "C5", "decap",
     "A <b>100&nbsp;nF</b> cap across the <b>top red and blue rails</b> right "
     "beside the chip, at row 31.")
part(2, "C6", "vrefcap",
     "The <b>1&nbsp;&micro;F</b> from <b>i33</b> (VREF) to the top blue rail. "
     "If it is an electrolytic, its <b>stripe goes to the blue rail</b>.")
# The sockets' leads.  The functions are Tandy's (NETLIST.md, "The pin
# functions"); which solder tag is which is established with a meter, below.
wire(2, "yellow", ("sock", "J1", "X"), ("bb", 32, "c"), "Right socket <b>pin 1 (X)</b> lead to <b>c32</b> (chip CH0).", lead=True)
wire(2, "green", ("sock", "J1", "Y"), ("bb", 33, "c"), "Right socket <b>pin 2 (Y)</b> lead to <b>c33</b> (CH1).", lead=True)
wire(2, "yellow", ("sock", "J2", "X"), ("bb", 34, "c"), "Left socket <b>pin 1 (X)</b> lead to <b>c34</b> (CH2).", lead=True)
wire(2, "green", ("sock", "J2", "Y"), ("bb", 35, "c"), "Left socket <b>pin 2 (Y)</b> lead to <b>c35</b> (CH3).", lead=True)
for j, r in (("J1", 40), ("J2", 48)):
    side = "Right" if j == "J1" else "Left"
    wire(2, "black", ("sock", j, "GND"), ("rail", "B-", r), "%s socket <b>pin 3 (GND)</b> lead to the bottom blue rail." % side, lead=True)
    wire(2, "white", ("sock", j, "V+"), ("rail", "B+", r + 1),
         "%s socket <b>pin 5 (V+)</b> lead to the bottom <b>red</b> rail &mdash; 3.3&nbsp;V." % side, lead=True)
    wire(2, "black", ("sock", j, "SHIELD"), ("rail", "B-", r + 2),
         "%s socket <b>shell</b> to the bottom blue rail." % side, lead=True)
wire(2, "red", ("sock", "J1", "FIRE"), ("bb", 44, "c"), "Right socket <b>pin 4 (FIRE)</b> lead to <b>c44</b>.", lead=True)
wire(2, "orange", ("sock", "J1", "FIRE2"), ("bb", 44, "d"), "Right socket <b>pin 6 (FIRE2)</b>, the centre one, lead to <b>d44</b>, beside it.", lead=True)
wire(2, "pink", nano("51"), ("bb", 44, "a"),
     "%s to <b>a44</b>: the right joystick's button." % nano_desc(nano("51")))
wire(2, "red", ("sock", "J2", "FIRE"), ("bb", 46, "c"), "Left socket <b>pin 4 (FIRE)</b> lead to <b>c46</b>.", lead=True)
wire(2, "orange", ("sock", "J2", "FIRE2"), ("bb", 46, "d"), "Left socket <b>pin 6 (FIRE2)</b> lead to <b>d46</b>.", lead=True)
wire(2, "brown", nano("48"), ("bb", 46, "a"),
     "%s to <b>a46</b>: the left joystick's button." % nano_desc(nano("48")))

# ---- stage 3: the headphone output -----------------------------------------
# The refs are the PCB's (R10-R12, C10-C12), not headphones.md's R1-R3/C1-C3:
# stage 2 already has a C1-C6, and the manual's board section uses these.
wire(3, "cyan", nano("86"), ("bb", 45, "j"),
     "The audio pin: %s to <b>j45</b>." % nano_desc(nano("86")))
wire(3, "black", nano("GND", ("B", 15)), ("rail", "T-", 47),
     "Its own ground: %s to the top blue rail. Two positions from pin 86, "
     "and kept separate on purpose &mdash; it is the audio's return." % nano_desc(nano("GND", ("B", 15))))
part(3, "R10", "res", a=(45, "h"), b=(50, "h"), value="220 \u03a9", bands=("red", "red", "brown"),
     text="<b>R10, 220&nbsp;&Omega;</b> (red red brown) from <b>h45</b> to <b>h50</b>.")
part(3, "C10", "disc", a=(50, "j"), b=("T-", 50), value="47 nF",
     text="<b>C10, 47&nbsp;nF</b> from <b>j50</b> to the top blue rail.")
part(3, "R11", "res", a=(50, "g"), b=(55, "g"), value="220 \u03a9", bands=("red", "red", "brown"),
     text="<b>R11, 220&nbsp;&Omega;</b> from <b>g50</b> to <b>g55</b>.")
part(3, "C11", "disc", a=(55, "j"), b=("T-", 55), value="220 nF",
     text="<b>C11, 220&nbsp;nF</b> from <b>j55</b> to the top blue rail.")
part(3, "C12", "elec", a=(55, "h"), b=(58, "h"), value="220 \u00b5F",
     text="<b>C12, 220&nbsp;&micro;F</b>: its <b>+ leg in h55</b>, its "
          "<b>striped &minus; leg in h58</b>. The one part in this build with a "
          "wrong way round.")
part(3, "R12", "resup", a=(58, "j"), b=("T-", 58), value="1 k\u03a9", bands=("brown", "black", "red"),
     text="<b>R12, 1&nbsp;k&Omega;</b> (brown black red), standing up, from "
          "<b>j58</b> to the top blue rail.")
wire(3, "yellow", ("jack", "TIP"), ("bb", 58, "g"), "Jack <b>tip</b> lead to <b>g58</b>.", lead=True)
wire(3, "yellow", ("jack", "RING"), ("bb", 58, "f"),
     "Jack <b>ring</b> lead to <b>f58</b>. Tip and ring share a row: the "
     "sound is mono, so both ears get it.", lead=True)
wire(3, "black", ("jack", "SLEEVE"), ("rail", "T-", 61), "Jack <b>sleeve</b> lead to the top blue rail.", lead=True)

for i, s in enumerate(STEPS, 1):
    s["n"] = i

# --- geometry ---------------------------------------------------------------
P = 18.0                        # one breadboard pitch, 2.54 mm, in px
XB = 112.0                      # x of row 1
YB = 352.0                      # y of the top red rail
ROWS = 63
LANE = {"T+": 0, "T-": 1, "j": 3, "i": 4, "h": 5, "g": 6, "f": 7,
        "e": 10, "d": 11, "c": 12, "b": 13, "a": 14, "B-": 16, "B+": 17}

# The build is drawn in three colours, one per stage -- the TRS-80's own red,
# green and blue -- and the manual uses the same three for the stage headings.
STAGE_COL = {1: "#d8262e", 2: "#1e9b45", 3: "#1f5fd0"}

def hole(row, lane):
    return (XB + (row - 1) * P, YB + LANE[lane] * P)

# The Nano, drawn to scale above the board with USB-C pointing left.  Header B
# pin 1 (5V) sits above breadboard row 33, so pins 73-77 drop straight onto
# the converter's SPI pins at rows 35-38.
MM = P / 2.54
NX0 = XB + 32 * P
NYB = YB - 11.6 * P             # header B, along the top edge
NYA = NYB + 7.5 * P             # header A, 0.75 in below -- facing the board

def nano_xy(h, pos):
    return (NX0 + (pos - 1) * P, NYA if h == "A" else NYB)

SOCK = {"J1": (XB + 34 * P, YB + 23.6 * P), "J2": (XB + 49 * P, YB + 23.6 * P)}
SOCK_LEADS = ["X", "Y", "GND", "V+", "SHIELD", "FIRE", "FIRE2"]

# The 6-pin DIN 45322 socket, pin by pin: Tandy's numbers and functions
# (hardware/joystick_board/NETLIST.md, "The pin functions"), and where each
# contact sits, in degrees anticlockwise from 3 o'clock, seen from the BACK
# (solder side, notch at the bottom): 3 top, 2 upper LEFT, 1 lower LEFT,
# 4 upper RIGHT, 5 lower RIGHT, 6 centre.  From the front, left and right swap.
#
# Corrected 2026-09-26 on real hardware.  This first had the mirror image (1
# lower right, 5 lower left), and a breadboard wired from it put 3.3 V on the
# stick's X wiper: moving the stick left shorted the supply and restarted the
# FPGA until the wires were reversed.  The PCB had the same mirror.
#   (pin, lead, function, what it is on a CoCo, colour, angle from the back)
DIN_PINS = [
    (1, "X",     "X axis",      "left / right pot wiper",               "yellow", 210),
    (2, "Y",     "Y axis",      "up / down pot wiper",                  "green",  150),
    (3, "GND",   "Ground",      "pot rail and button return",           "black",   90),
    (4, "FIRE",  "Fire button", "to ground when pressed",               "red",     30),
    (5, "V+",    "Pot supply",  "+5 V on a CoCo, 3.3 V here",           "white",  -30),
    (6, "FIRE2", "Fire 2",      "centre contact, Deluxe sticks",        "orange", None),
]
DIN_OF = {lead: (pin, ang, col) for pin, lead, _, _, col, ang in DIN_PINS}

def din_xy(cx, cy, r, ang, front=False):
    """A contact's position; ang None is the centre."""
    if ang is None:
        return cx, cy
    a = math.radians(180 - ang if front else ang)
    return cx + math.cos(a) * r, cy - math.sin(a) * r
JACK = (XB + 60.2 * P, YB - 6.4 * P)

def end_xy(e):
    if e[0] == "bb":
        return hole(e[1], e[2])
    if e[0] == "rail":
        return hole(e[2], e[1])
    if e[0] == "nano":
        return nano_xy(e[1], e[2])
    if e[0] == "sock":
        cx, cy = SOCK[e[1]]
        k = SOCK_LEADS.index(e[2])
        return (cx - 3.3 * P + k * 1.1 * P, cy - 3.0 * P)
    if e[0] == "jack":
        k = ["TIP", "RING", "SLEEVE"].index(e[1])
        return (JACK[0] - 1.6 * P + k * 1.6 * P, JACK[1] + 2.6 * P)
    raise ValueError(e)

W, H = int(XB + ROWS * P + 80), int(YB + 32.4 * P)
FONT = "'Fira Sans', 'DejaVu Sans', sans-serif"

# --- SVG helpers ------------------------------------------------------------
def esc(t):
    return html.escape(str(t), quote=True)

class Svg:
    def __init__(self):
        self.parts = []
    def add(self, s):
        self.parts.append(s)
    def text(self, x, y, t, size=11, fill="#1c1a17", weight=400, anchor="start", extra=""):
        self.add('<text x="%.1f" y="%.1f" font-size="%s" font-weight="%s" fill="%s" '
                 'text-anchor="%s" font-family="%s" %s>%s</text>'
                 % (x, y, size, weight, fill, anchor, FONT, extra, esc(t)))

def bez(pts, t):
    """A point on a quadratic or cubic Bezier."""
    if len(pts) == 3:
        (x0, y0), (x1, y1), (x2, y2) = pts
        u = 1 - t
        return (u*u*x0 + 2*u*t*x1 + t*t*x2, u*u*y0 + 2*u*t*y1 + t*t*y2)
    (x0, y0), (x1, y1), (x2, y2), (x3, y3) = pts
    u = 1 - t
    return (u**3*x0 + 3*u*u*t*x1 + 3*u*t*t*x2 + t**3*x3,
            u**3*y0 + 3*u*u*t*y1 + 3*u*t*t*y2 + t**3*y3)

def path_d(pts):
    if len(pts) == 3:
        return "M %.1f %.1f Q %.1f %.1f %.1f %.1f" % (pts[0] + pts[1] + pts[2])
    return "M %.1f %.1f C %.1f %.1f %.1f %.1f %.1f %.1f" % (pts[0] + pts[1] + pts[2] + pts[3])

# --- the pieces -------------------------------------------------------------
def draw_board(s):
    x0, x1 = XB - 2.4 * P, XB + (ROWS - 1) * P + 2.4 * P
    y0, y1 = YB - 1.3 * P, YB + 18.3 * P
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="12" fill="#f5f1e6" '
          'stroke="#cbc3ae" stroke-width="1.6"/>' % (x0, y0, x1 - x0, y1 - y0))
    cy = YB + 8.5 * P
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#e2dccb"/>'
          % (x0 + 8, cy - 0.6 * P, x1 - x0 - 16, 1.2 * P))
    for lane, col, off in (("T+", "#d8262e", -0.55), ("T-", "#1f5fd0", 0.55),
                           ("B-", "#1f5fd0", -0.55), ("B+", "#d8262e", 0.55)):
        y = YB + LANE[lane] * P + off * P
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="2.4"/>'
              % (x0 + 18, y, x1 - 18, y, col))
    for lane, lab in (("T+", "+"), ("T-", "−"), ("B-", "−"), ("B+", "+")):
        y = YB + LANE[lane] * P + 5
        col = "#d8262e" if lab == "+" else "#1f5fd0"
        s.text(x0 + 7, y, lab, 15, col, 900)
        s.text(x1 - 7, y, lab, 15, col, 900, "end")
    for r in range(1, ROWS + 1):
        for lane in LANE:
            x, y = hole(r, lane)
            s.add('<rect x="%.1f" y="%.1f" width="5.4" height="5.4" rx="1" fill="#4a463d"/>'
                  % (x - 2.7, y - 2.7))
    for r in (1, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60):
        x = XB + (r - 1) * P
        s.text(x, YB + 2.25 * P, str(r), 10, "#857d6c", 700, "middle")
        s.text(x, YB + 15.25 * P, str(r), 10, "#857d6c", 700, "middle")
    for lane in "jihgfedcba":
        y = YB + LANE[lane] * P + 4
        s.text(XB - 1.45 * P, y, lane, 11.5, "#857d6c", 800, "middle")
        s.text(XB + (ROWS - 1) * P + 1.45 * P, y, lane, 11.5, "#857d6c", 800, "middle")

def draw_nano(s, used):
    bx0 = NX0 - 2.89 * MM - 0.5 * P      # the USB-C end
    bw = 54.04 * MM
    by0 = NYB - 0.69 * P
    bh = 22.55 * MM
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="6" fill="#1d3a2b" '
          'stroke="#0c1c13" stroke-width="1.6"/>' % (bx0, by0, bw, bh))
    s.add('<rect x="%.1f" y="%.1f" width="24" height="36" rx="4" fill="#c9cdd3" stroke="#6d7178"/>'
          % (bx0 - 13, by0 + bh / 2 - 18))
    s.add('<rect x="%.1f" y="%.1f" width="32" height="70" rx="3" fill="#c9cdd3" stroke="#6d7178"/>'
          % (bx0 + bw - 19, by0 + bh / 2 - 35))
    s.text(bx0 + 17, by0 + bh / 2 + 4.5, "USB-C", 11, "#e3ebe3", 800)
    s.text(bx0 + bw - 23, by0 + bh / 2 + 4.5, "HDMI", 11, "#e3ebe3", 800, "end")
    s.text(bx0 + bw / 2, by0 + bh / 2 + 1, "TANG NANO 20K", 17, "#ffffff", 900, "middle")
    s.text(bx0 + bw / 2, by0 + bh / 2 + 17, "beside the breadboard, on jumpers", 10.5, "#a9c7b1", 400, "middle")
    for h, row in (("A", HDR_A), ("B", HDR_B)):
        for pos, lab in enumerate(row, 1):
            x, y = nano_xy(h, pos)
            hot = (h, pos) in used
            s.add('<rect x="%.1f" y="%.1f" width="10" height="10" fill="%s" stroke="#6b5720"/>'
                  % (x - 5, y - 5, "#ffd24a" if hot else "#b99a45"))
            # Labels INSIDE the board, rotated, the way the module's own
            # silkscreen does it -- so the wires leave the pins uncovered.
            ty = y + 10 if h == "B" else y - 10
            anchor = "end" if h == "B" else "start"
            s.text(x + 4, ty, lab, 11.5, "#ffffff" if hot else "#9fb3a5", 800 if hot else 600,
                   anchor, extra='transform="rotate(-90 %.1f %.1f)"' % (x + 4, ty))
    s.text(bx0 + bw + 26, NYA + 6, "A", 17, "#1c1a17", 900)
    s.text(bx0 + bw + 26, NYB + 6, "B", 17, "#1c1a17", 900)

def draw_pico(s):
    yh, yc = hole(1, "h")[1], hole(1, "c")[1]
    x0, x1 = XB - 0.54 * P, XB + 19.54 * P
    yt, yb = yh - 0.65 * P, yc + 0.65 * P
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="5" fill="#1f9b4c" '
          'stroke="#0f5a2a" stroke-width="1.6"/>' % (x0, yt, x1 - x0, yb - yt))
    s.add('<rect x="%.1f" y="%.1f" width="28" height="34" rx="3" fill="#c9cdd3" stroke="#6d7178"/>'
          % (x0 - 20, (yt + yb) / 2 - 17))
    s.add('<rect x="%.1f" y="%.1f" width="36" height="36" rx="2" fill="#26292b"/>'
          % (XB + 8.5 * P, (yt + yb) / 2 - 18))
    s.text(XB + 14.3 * P, (yt + yb) / 2 - 1, "RASPBERRY PI PICO", 13, "#ffffff", 900, "middle")
    s.text(XB + 14.3 * P, (yt + yb) / 2 + 15, "micro-USB = keyboard", 10.5, "#d4f0d3", 400, "middle")
    for r in range(1, 21):
        for lane in ("c", "h"):
            x, y = hole(r, lane)
            s.add('<circle cx="%.1f" cy="%.1f" r="3.8" fill="#ead58f" stroke="#6b5720"/>' % (x, y))
    for (r, lane, lab, dy) in ((1, "c", "1", -9), (3, "c", "3", -9), (1, "h", "40", 17)):
        x, y = hole(r, lane)
        s.text(x, y + dy, lab, 10.5, "#ffffff", 900, "middle")

def draw_button(s):
    x = hole(25, "f")[0]
    cy = (hole(25, "f")[1] + hole(25, "e")[1]) / 2
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#2b2b2b" stroke="#000"/>'
          % (x - 1.4 * P, cy - 1.4 * P, 2.8 * P, 2.8 * P))
    s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#d23" stroke="#711"/>' % (x, cy, 0.65 * P))
    for r in (24, 26):
        for lane in ("e", "f"):
            hx, hy = hole(r, lane)
            s.add('<circle cx="%.1f" cy="%.1f" r="3.2" fill="#c4c4c4" stroke="#555"/>' % (hx, hy))
    s.text(x, cy + 2.3 * P, "RESET", 11, "#1c1a17", 900, "middle")

def draw_mcp(s):
    x0, x1 = XB + 30.55 * P, XB + 38.45 * P
    yf, ye = hole(32, "f")[1], hole(32, "e")[1]
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#2a2a2c" stroke="#000"/>'
          % (x0, yf - 0.45 * P, x1 - x0, ye - yf + 0.9 * P))
    s.add('<path d="M %.1f %.1f a 8 8 0 0 1 0 16 Z" fill="#555"/>' % (x0, (yf + ye) / 2 - 8))
    s.text((x0 + x1) / 2 + 4, (yf + ye) / 2 + 5, "MCP3008", 13, "#ffffff", 900, "middle")
    for i in range(8):
        for lane in ("e", "f"):
            hx, hy = hole(32 + i, lane)
            s.add('<rect x="%.1f" y="%.1f" width="6.5" height="6.5" fill="#cfcfcf"/>' % (hx - 3.25, hy - 3.25))
    hx, hy = hole(32, "e")
    s.add('<circle cx="%.1f" cy="%.1f" r="2.4" fill="#fff"/>' % (hx + 1, hy - 10))
    s.text(hx - 11, hy + 4, "1", 10.5, "#1c1a17", 900, "middle")
    hx, hy = hole(32, "f")
    s.text(hx - 11, hy + 4, "16", 10.5, "#1c1a17", 900, "middle")

def lead_line(s, a, b):
    s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#a3a3a3" stroke-width="1.8"/>'
          % (a[0], a[1], b[0], b[1]))

def disc(s, a, b, label, lx=10, ly=4):
    lead_line(s, a, b)
    mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
    ang = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
    s.add('<ellipse cx="%.1f" cy="%.1f" rx="9.5" ry="6.6" fill="#e39a33" stroke="#8a5419" '
          'transform="rotate(%.1f %.1f %.1f)"/>' % (mx, my, ang, mx, my))
    if label:
        if abs(a[0] - b[0]) < 1 and " " in label:
            ref, val = label.split(" ", 1)
            s.text(mx + 12, my - 2, ref, 10.5, "#6a4210", 900)
            s.text(mx + 12, my + 10, val, 9.5, "#6a4210", 700)
        else:
            s.text(mx + lx, my + ly, label, 10.5, "#6a4210", 800)

BAND = {"red": "#c8262c", "brown": "#6b3d1c", "black": "#111"}

def res(s, a, b, bands, label, upright=False):
    lead_line(s, a, b)
    if upright:
        s.add('<circle cx="%.1f" cy="%.1f" r="7.5" fill="#dcc79a" stroke="#8a7547"/>' % a)
        s.add('<circle cx="%.1f" cy="%.1f" r="2.6" fill="%s"/>' % (a[0], a[1], BAND[bands[0]]))
        ref, val = label.split(" ", 1)
        s.text(a[0] + 11, a[1] - 3, ref, 10.5, "#4d3c16", 900)
        s.text(a[0] + 11, a[1] + 9, val, 9.5, "#4d3c16", 700)
        return
    mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
    ang = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
    g = ['<g transform="rotate(%.1f %.1f %.1f)">' % (ang, mx, my),
         '<rect x="%.1f" y="%.1f" width="30" height="10" rx="4.5" fill="#dcc79a" stroke="#8a7547"/>'
         % (mx - 15, my - 5)]
    for k, bc in enumerate(bands):
        g.append('<rect x="%.1f" y="%.1f" width="3" height="10" fill="%s"/>' % (mx - 9.5 + k * 4.8, my - 5, BAND[bc]))
    g.append('<rect x="%.1f" y="%.1f" width="3" height="10" fill="#c9a23a"/>' % (mx + 8, my - 5))
    g.append("</g>")
    s.add("".join(g))
    s.text(mx, my + 17, label, 10.5, "#4d3c16", 800, "middle")

def elec(s, a, b, label):
    mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2 + 17
    lead_line(s, a, (mx, my))
    lead_line(s, b, (mx, my))
    s.add('<circle cx="%.1f" cy="%.1f" r="11.5" fill="#2156a8" stroke="#0f2c5c"/>' % (mx, my))
    # the minus stripe faces the minus leg (b)
    side = 1 if b[0] > a[0] else -1
    s.add('<path d="M %.1f %.1f A 11.5 11.5 0 0 %d %.1f %.1f Z" fill="#d7dde6"/>'
          % (mx + side * 4, my - 10.8, 1 if side > 0 else 0, mx + side * 4, my + 10.8))
    s.text(mx - side * 4.5, my + 4, "+", 12, "#ffffff", 900, "middle")
    s.text(mx, my + 25, label, 10.5, "#0f2c5c", 800, "middle")

def pt(e):
    return hole(e[0], e[1]) if isinstance(e[0], int) else hole(e[1], e[0])

def draw_part(s, st):
    d = st["draw"]
    if d == "pico":
        draw_pico(s)
    elif d == "button":
        draw_button(s)
    elif d == "mcp3008":
        draw_mcp(s)
    elif d == "wipercaps":
        for r in (32, 33, 34, 35):
            disc(s, hole(r, "a"), hole(r, "B-"), "")
        x, y = hole(29.4, "B+")
        s.text(x, y + 21, "C1–C4 100 nF", 10.5, "#6a4210", 800, "middle")
    elif d == "decap":
        disc(s, hole(31, "T+"), hole(31, "T-"), "C5", lx=-11, ly=-7)
    elif d == "vrefcap":
        a, b = hole(33, "i"), hole(33, "T-")
        mx, my = a[0] - 1.4 * P, (a[1] + b[1]) / 2
        lead_line(s, a, (mx, my)); lead_line(s, b, (mx, my))
        s.add('<circle cx="%.1f" cy="%.1f" r="9.5" fill="#2156a8" stroke="#0f2c5c"/>' % (mx, my))
        s.add('<path d="M %.1f %.1f A 9.5 9.5 0 0 1 %.1f %.1f Z" fill="#d7dde6"/>'
              % (mx - 9.3, my - 2, mx + 9.3, my - 2))
        s.text(mx + 13, my + 4, "C6 1 µF", 10.5, "#0f2c5c", 800)
    elif d in ("res", "resup", "disc", "elec"):
        a, b = pt(st["a"]), pt(st["b"])
        lab = "%s %s" % (st["ref"], st["value"])
        if d == "res":
            res(s, a, b, st["bands"], lab)
        elif d == "resup":
            res(s, a, b, st["bands"], lab, upright=True)
        elif d == "disc":
            disc(s, a, b, lab)
        else:
            elec(s, a, b, lab)

def draw_sockets(s):
    """Each socket seen from the BACK, where its leads are soldered: every
    contact numbered, and every lead drawn to its own contact."""
    for j, (cx, cy) in SOCK.items():
        name = "RIGHT JOYSTICK" if j == "J1" else "LEFT JOYSTICK"
        fy = cy + 2.5 * P                          # centre of the socket face
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#2b2b2b" stroke="#000"/>' % (cx, fy, 3.3 * P))
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#d6d2c8" stroke="#555"/>' % (cx, fy, 2.6 * P))
        # the key notch, in the gap at the bottom
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#2b2b2b"/>'
              % (cx - 0.3 * P, fy + 2.15 * P, 0.6 * P, 0.5 * P))
        for lead in SOCK_LEADS:
            x, y = end_xy(("sock", j, lead))
            if lead == "SHIELD":
                px, py = din_xy(cx, fy, 3.2 * P, 112)
                col = WIRE["black"]
            else:
                pin, ang, c = DIN_OF[lead]
                px, py = din_xy(cx, fy, 1.65 * P, ang)
                col = WIRE[c] if c != "white" else "#8f897b"
            s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="1.8" '
                  'stroke-opacity="0.8"/>' % (x, y, px, py, col))
            lab = "SHELL" if lead == "SHIELD" else "%d %s" % (DIN_OF[lead][0], lead)
            s.text(x - 3, y + 4, lab, 9.5, "#3d3a34", 800, "end",
                   extra='transform="rotate(-62 %.1f %.1f)"' % (x - 3, y + 4))
        for pin, lead, _, _, c, ang in DIN_PINS:
            px, py = din_xy(cx, fy, 1.65 * P, ang)
            s.add('<circle cx="%.1f" cy="%.1f" r="9.5" fill="%s" stroke="#1c1a17" stroke-width="1.6"/>'
                  % (px, py, WIRE[c]))
            ink = "#1c1a17" if c in ("yellow", "white") else "#ffffff"
            s.text(px, py + 4.3, str(pin), 12.5, ink, 900, "middle")
        s.text(cx, cy + 7.0 * P, name + ("  (JK1)" if j == "J1" else "  (JK2)"), 12.5, "#1c1a17", 900, "middle")
        s.text(cx, cy + 7.9 * P, "6-pin DIN, seen from the BACK — pins numbered", 10, "#6b665e", 400, "middle")

def draw_jack(s):
    x, y = JACK
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#2b2b2b" stroke="#000"/>'
          % (x - 2.6 * P, y - 1.2 * P, 5.2 * P, 2.8 * P))
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="#9aa0a6" stroke="#555"/>'
          % (x + 2.6 * P, y - 0.5 * P, 1.8 * P, 1.3 * P))
    s.text(x, y + 0.5 * P, "3.5 mm JACK", 11, "#ffffff", 900, "middle")
    for lead in ("TIP", "RING", "SLEEVE"):
        lx, ly = end_xy(("jack", lead))
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#8a8a8a" stroke-width="1.4"/>'
              % (lx, ly, lx, y + 1.6 * P))
        s.text(lx + 4, ly - 4, lead, 9.5, "#3d3a34", 800, "start",
               extra='transform="rotate(-50 %.1f %.1f)"' % (lx + 4, ly - 4))

def wire_pts(st):
    a, b = end_xy(st["a"]), end_xy(st["b"])
    (x1, y1), (x2, y2) = a, b
    if st["a"][0] == "nano":
        # Out of the header, then down onto the hole.  Header B's wires rise
        # first, over the module, because that is where the pins are.
        if st["a"][1] == "B":
            return [a, (x1, y1 - 2.4 * P), (x2, y2 - 6.0 * P), b]
        return [a, (x1, y1 + 2.8 * P), (x2, y2 - 3.4 * P), b]
    if st.get("lead"):
        up = y2 < y1
        return [a, (x1, y1 + (-2.2 if up else 2.2) * P), (x2, y2 + (2.4 if up else -2.4) * P), b]
    if abs(x1 - x2) < 1:
        return [a, (x1 + 0.95 * P, (y1 + y2) / 2), b]
    return [a, ((x1 + x2) / 2, min(y1, y2) - 1.3 * P), b]

def badge(s, x, y, n, colour, fade=False):
    op = 'opacity="0.3"' if fade else ""
    s.add('<circle cx="%.1f" cy="%.1f" r="10.2" fill="#ffffff" stroke="%s" stroke-width="2.8" %s/>'
          % (x, y, colour, op))
    s.text(x, y + 4.2, str(n), 11.5, "#1c1a17", 900, "middle", extra=op)

def draw_wire(s, st, fade):
    pts = wire_pts(st)
    col = WIRE[st["colour"]]
    lead = st.get("lead")
    w = 2.6 if lead else 5.2
    op = 0.2 if fade else 1.0
    d = path_d(pts)
    s.add('<path d="%s" fill="none" stroke="#000" stroke-opacity="%.2f" stroke-width="%.1f" '
          'stroke-linecap="round"/>' % (d, (0.28 if lead else 0.5) * op, w + 2.0))
    s.add('<path d="%s" fill="none" stroke="%s" stroke-opacity="%.2f" stroke-width="%.1f" '
          'stroke-linecap="round"/>' % (d, col, op, w))
    for (x, y) in (pts[0], pts[-1]):
        s.add('<rect x="%.1f" y="%.1f" width="7" height="7" fill="#111" opacity="%.2f"/>'
              % (x - 3.5, y - 3.5, op))

def place_badges(items, keep_out):
    """Nudge badges along their own wires until none overlaps another badge or
    a keep-out point.  items: (n, colour, pts, t)."""
    placed = []
    for n, col, pts, t in items:
        tt = t
        for _ in range(24):
            x, y = bez(pts, tt) if pts else (None, None)
            clash = any((x - px) ** 2 + (y - py) ** 2 < 23.5 ** 2 for _, _, px, py in placed)
            clash = clash or any((x - px) ** 2 + (y - py) ** 2 < 14 ** 2 for px, py in keep_out)
            if not clash:
                break
            tt -= 0.045
            if tt < 0.15:
                tt = t + 0.06
                t = tt
        placed.append((n, col, x, y))
    return placed

def render(stage):
    s = Svg()
    s.add('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">'
          % (W, H, W, H))
    s.add('<rect width="%d" height="%d" fill="#fffaf0"/>' % (W, H))
    titles = {1: "STAGE 1  ·  THE TANG NANO, THE PICO AND THE RESET BUTTON",
              2: "STAGE 2  ·  THE JOYSTICK CONVERTER AND TWO SOCKETS",
              3: "STAGE 3  ·  THE HEADPHONE OUTPUT"}
    s.add('<rect x="0" y="0" width="%d" height="50" fill="#1c1a17"/>' % W)
    for k, c in enumerate(("#d8262e", "#1e9b45", "#1f5fd0")):
        s.add('<rect x="%.1f" y="50" width="%.1f" height="7" fill="%s"/>' % (k * W / 3, W / 3 + 1, c))
    s.add('<rect x="22" y="12" width="26" height="26" rx="3" fill="%s"/>' % STAGE_COL[stage])
    s.text(35, 31.5, str(stage), 19, "#ffffff", 900, "middle")
    s.text(60, 33, titles[stage], 21, "#ffffff", 900)
    s.text(W - 24, 32, "each number is a step in the list", 13, "#bdb6a6", 400, "end")
    draw_board(s)
    for st in STEPS:
        if st["kind"] == "part" and st["stage"] <= stage:
            draw_part(s, st)
    if stage >= 2:
        draw_sockets(s)
    if stage >= 3:
        draw_jack(s)
    used = set()
    for st in STEPS:
        if st["kind"] == "wire" and st["stage"] <= stage:
            for e in (st["a"], st["b"]):
                if e[0] == "nano":
                    used.add((e[1], e[2]))
    draw_nano(s, used)
    for st in STEPS:
        if st["kind"] == "wire" and st["stage"] < stage:
            draw_wire(s, st, True)
    for st in STEPS:
        if st["kind"] == "wire" and st["stage"] == stage:
            draw_wire(s, st, False)
    # badges: this stage only, kept apart and off the holes they label
    items, keep = [], []
    for st in STEPS:
        if st["stage"] != stage:
            continue
        if st["kind"] == "wire":
            pts = wire_pts(st)
            t = 0.5 if len(pts) == 3 else (0.62 if st.get("lead") else 0.8)
            items.append((st["n"], WIRE[st["colour"]] if st["colour"] != "white" else "#9a9484", pts, t))
            keep += [pts[0], pts[-1]]
    for n, col, x, y in place_badges(items, keep):
        badge(s, x, y, n, col)
    for st in STEPS:
        if st["kind"] == "part" and st["stage"] == stage:
            x, y = part_anchor(st)
            badge(s, x, y, st["n"], STAGE_COL[stage])
    s.add("</svg>")
    return "\n".join(s.parts)

def part_anchor(st):
    d = st["draw"]
    if d == "pico":
        return hole(21.3, "h")[0], hole(1, "h")[1] - 0.9 * P
    if d == "button":
        x, y = hole(25, "f")
        return x + 2.2 * P, y - 0.6 * P
    if d == "mcp3008":
        return hole(39.4, "f")[0] + 1.3 * P, hole(32, "f")[1] - 0.2 * P
    if d == "wipercaps":
        x, y = hole(29.4, "B+")
        return x - 3.7 * P, y + 0.85 * P
    if d == "decap":
        x, y = hole(29.7, "T+")
        return x - 0.9 * P, y - 0.9 * P
    if d == "vrefcap":
        x, y = hole(33, "i")
        return x - 5.6 * P, y - 1.6 * P
    a, b = pt(st["a"]), pt(st["b"])
    mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
    if d == "res":
        return mx, my - 1.05 * P
    if d == "disc":
        return mx - 1.05 * P, my
    if d == "resup":
        return a[0] + 1.25 * P, a[1] + 1.05 * P
    if d == "elec":
        return mx - 1.5 * P, my + 1.0 * P
    return a[0] - 1.1 * P, a[1] + 1.2 * P

# --- the Tang Nano pin card -------------------------------------------------
# Every pin, big enough to read at the bench, coloured by the stage that uses
# it.  The functions are from constraints/coco2.cst.
PIN_USE = {
    "31": (1, "keyboard link"), "49": (1, "reset button"), "5V": (1, "5 V to Pico"),
    "73": (2, "SPI CS"), "74": (2, "SPI CLK"), "75": (2, "SPI DIN"), "77": (2, "SPI DOUT"),
    "51": (2, "right fire"), "48": (2, "left fire"), "86": (3, "audio out"),
    "85": ("x", "microSD — leave"), "80": ("x", "microSD — leave"),
    "55": ("x", "config — leave"),
}
for p in "25 26 27 28 29 30 41".split():
    PIN_USE[p] = ("k", "CoCo kbd row")
for p in "42 52 53 54 56 71 72 76".split():
    PIN_USE[p] = ("k", "CoCo kbd col")
for p in "15 16 17 18 19 20".split():
    PIN_USE[p] = ("l", "on-board LED")

def render_pincard():
    CW, CH = 1300, 520
    s = Svg()
    s.add('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">' % (CW, CH, CW, CH))
    s.add('<rect width="%d" height="%d" fill="#fffaf0"/>' % (CW, CH))
    q = 46.0                                 # pitch on the card
    x0, yb, ya = 210.0, 175.0, 175.0 + 7.5 * q * 0.52
    ya = yb + 170
    bx0, bw = x0 - 2.89 / 2.54 * q - 16, 54.04 / 2.54 * q
    by0, bh = yb - 34, (ya - yb) + 68
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="10" fill="#1d3a2b" stroke="#0c1c13" stroke-width="2"/>'
          % (bx0, by0, bw, bh))
    s.add('<rect x="%.1f" y="%.1f" width="40" height="60" rx="6" fill="#c9cdd3" stroke="#6d7178"/>' % (bx0 - 24, by0 + bh / 2 - 30))
    s.add('<rect x="%.1f" y="%.1f" width="52" height="110" rx="5" fill="#c9cdd3" stroke="#6d7178"/>' % (bx0 + bw - 30, by0 + bh / 2 - 55))
    s.text(bx0 + 28, by0 + bh / 2 + 6, "USB-C", 16, "#e3ebe3", 900)
    s.text(bx0 + bw - 38, by0 + bh / 2 + 6, "HDMI", 16, "#e3ebe3", 900, "end")
    s.text(bx0 + bw / 2, by0 + bh / 2 - 4, "TANG NANO 20K — TOP VIEW", 24, "#ffffff", 900, "middle")
    s.text(bx0 + bw / 2, by0 + bh / 2 + 20, "pins counted from the USB-C end, 1 to 20 along each header",
           14, "#a9c7b1", 400, "middle")
    cols = {1: STAGE_COL[1], 2: STAGE_COL[2], 3: STAGE_COL[3], "x": "#f2a413", "k": "#6f6a60", "l": "#6f6a60"}
    for h, row, y, up in (("B", HDR_B, yb, True), ("A", HDR_A, ya, False)):
        for pos, lab in enumerate(row, 1):
            x = x0 + (pos - 1) * q
            use = PIN_USE.get(lab)
            if lab in ("GND", "3V3"):
                stg = 1 if (h, pos) in (("A", 19), ("A", 20)) else (3 if (h, pos) == ("B", 15) else None)
                use = (stg, "power") if stg else None
            col = cols.get(use[0]) if use and use[0] is not None else "#6f6a60"
            live = use and use[0] in (1, 2, 3)
            s.add('<rect x="%.1f" y="%.1f" width="18" height="18" fill="%s" stroke="#6b5720" stroke-width="1.5"/>'
                  % (x - 9, y - 9, "#ffd24a" if live else "#b99a45"))
            # the number, outside the board
            ty = y - 26 if up else y + 38
            box = ('<rect x="%.1f" y="%.1f" width="40" height="24" rx="4" fill="%s"/>'
                   % (x - 20, ty - 18, col if (live or (use and use[0] == "x")) else "#e9e3d3"))
            s.add(box)
            s.text(x, ty, lab, 15, "#ffffff" if (live or (use and use[0] == "x")) else "#3d3a34", 900, "middle")
            s.text(x, y + (14 if up else -9), str(pos), 10, "#a9c7b1", 700, "middle")
            if use and use[1] != "power":
                fy = ty - 30 if up else ty + 16
                s.text(x + 4, fy, use[1], 11.5, col, 800, "start" if up else "end",
                       extra='transform="rotate(-55 %.1f %.1f)"' % (x + 4, fy))
    s.text(bx0 - 38, yb + 6, "B", 26, "#1c1a17", 900, "end")
    s.text(bx0 - 38, ya + 6, "A", 26, "#1c1a17", 900, "end")
    ly = CH - 18
    lx = 30
    for key, lab in ((1, "stage 1"), (2, "stage 2"), (3, "stage 3"), ("x", "leave alone"), ("k", "not used here")):
        s.add('<rect x="%.1f" y="%.1f" width="22" height="16" rx="3" fill="%s"/>' % (lx, ly - 12, cols[key]))
        s.text(lx + 30, ly + 1, lab, 14, "#1c1a17", 700)
        lx += 150
    s.add("</svg>")
    return "\n".join(s.parts)


# --- the MCP3008 pin card ----------------------------------------------------
# Every pin of the converter, what it does and where it goes -- on the board
# and on the breadboard.  check_mcp() holds this table to BOTH other sources:
# each pin's net must match hardware/joystick_board/netlist.json, and each
# breadboard hole must be one the STEPS table above actually uses.
#   (pin, name, net, function, board, breadboard, colour)
MCP_PINS = [
    (1,  "CH0",     "JOY1_X",   "Right joystick X",  "J1 X · C1 to ground",   "c32 socket lead · a32 cap", "yellow"),
    (2,  "CH1",     "JOY1_Y",   "Right joystick Y",  "J1 Y · C2 to ground",   "c33 socket lead · a33 cap", "green"),
    (3,  "CH2",     "JOY2_X",   "Left joystick X",   "J2 X · C3 to ground",   "c34 socket lead · a34 cap", "yellow"),
    (4,  "CH3",     "JOY2_Y",   "Left joystick Y",   "J2 Y · C4 to ground",   "c35 socket lead · a35 cap", "green"),
    (5,  "CH4",     "GND",      "Unused — grounded", "ground",                "a36 to blue rail",             "black"),
    (6,  "CH5",     "GND",      "Unused — grounded", "ground",                "a37 to blue rail",             "black"),
    (7,  "CH6",     "GND",      "Unused — grounded", "ground",                "a38 to blue rail",             "black"),
    (8,  "CH7",     "GND",      "Unused — grounded", "ground",                "a39 to blue rail",             "black"),
    (9,  "DGND",    "GND",      "Digital ground",    "ground",                     "j39 to blue rail",             "black"),
    (10, "CS/SHDN", "ADC_CS",   "Chip select",       "FPGA pin 73",                "h38 ← Nano 73",           "blue"),
    (11, "DIN",     "ADC_DIN",  "Data in",           "FPGA pin 75",                "h37 ← Nano 75",           "purple"),
    (12, "DOUT",    "ADC_DOUT", "Data out",          "FPGA pin 77",                "h36 → Nano 77",           "grey"),
    (13, "CLK",     "ADC_CLK",  "Clock",             "FPGA pin 74",                "h35 ← Nano 74",           "green"),
    (14, "AGND",    "GND",      "Analogue ground",   "ground",                     "j34 to blue rail",             "black"),
    (15, "VREF",    "+3V3",     "Reference, 3.3 V",  "3.3 V · C6 1 µF to ground", "j33 to red rail · C6 at i33", "red"),
    (16, "VDD",     "+3V3",     "Supply, 3.3 V",     "3.3 V · C5 to ground",  "j32 to red rail · C5 at row 31", "red"),
]

def mcp_hole(pin):
    """Where a pin sits: notch left, pins 1-8 along e32-e39, 16-9 along f32-f39."""
    return (31 + pin, "e") if pin <= 8 else (48 - pin, "f")

def check_mcp():
    import json
    nl = json.load(open(os.path.join(HERE, "..", "..", "hardware", "coconanopcb", "netlist.json")))
    net_of = {int(pad[1]): net for net, pads in nl.items() for pad in pads if pad[0] == "U3"}
    used = set()
    for st in STEPS:
        for k in ("a", "b"):
            e = st.get(k)
            if e and e[0] == "bb":
                used.add((e[1], e[2]))
            elif e and isinstance(e[0], int):
                used.add((e[0], e[1]))
    used |= {(r, "a") for r in (32, 33, 34, 35)} | {(33, "i")}
    for pin, name, net, _, _, bb, _ in MCP_PINS:
        assert net_of[pin] == net, "U3 pin %d is %s in netlist.json, not %s" % (pin, net_of[pin], net)
        row, lane = mcp_hole(pin)
        # the first hole named in the breadboard column must be in this pin's
        # row, on its side of the channel, and used by a step
        h = bb.split()[0]
        hr, hl = int(h[1:]), h[0]
        assert hr == row and (hl in "abcde") == (lane == "e"), (pin, h, row, lane)
        assert (hr, hl) in used, "pin %d: no step uses %s" % (pin, h)
    return len(MCP_PINS)

def render_mcpcard():
    CW, CH = 1300, 640
    s = Svg()
    s.add('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">' % (CW, CH, CW, CH))
    s.add('<rect width="%d" height="%d" fill="#fffaf0"/>' % (CW, CH))
    cx, top, pitch = CW / 2, 96.0, 58.0
    bw = 190.0
    y0 = top + 30
    bh = pitch * 7 + 60
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="8" fill="#2a2a2c" stroke="#000" stroke-width="2"/>'
          % (cx - bw / 2, top, bw, bh))
    s.add('<path d="M %.1f %.1f a 18 18 0 0 0 36 0 Z" fill="#fffaf0"/>' % (cx - 18, top))
    s.add('<circle cx="%.1f" cy="%.1f" r="7" fill="#fff"/>' % (cx - bw / 2 + 50, top + 50))
    s.text(cx, top + bh / 2 - 4, "MCP3008", 30, "#ffffff", 900, "middle",
           extra='transform="rotate(-90 %.1f %.1f)"' % (cx, top + bh / 2 - 4))
    for pin, name, net, func, board, bb, colour in MCP_PINS:
        left = pin <= 8
        k = pin - 1 if left else 16 - pin
        y = y0 + k * pitch
        px = cx - bw / 2 if left else cx + bw / 2
        d = -1 if left else 1
        col = WIRE[colour]
        # the leg
        s.add('<rect x="%.1f" y="%.1f" width="22" height="16" fill="#cfcfcf" stroke="#777"/>'
              % (px + (-22 if left else 0), y - 8))
        s.text(px - d * 14, y + 5, str(pin), 15, "#ffffff", 900, "middle")
        s.text(px - d * 36, y + 5, name, 13.5, "#e9e3d3", 800, "end" if not left else "start")
        # the leader and the label
        lx = px + d * 60
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="5" stroke-linecap="round"/>'
              % (px + d * 22, y, lx, y, col))
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#000" stroke-opacity="0.35" stroke-width="1"/>'
              % (px + d * 22, y + 3, lx, y + 3))
        bx = lx if not left else lx - 400
        s.add('<rect x="%.1f" y="%.1f" width="400" height="46" rx="5" fill="#ffffff" stroke="%s" stroke-width="2.6"/>'
              % (bx, y - 23, "#9a9484" if colour == "white" else col))
        s.add('<rect x="%.1f" y="%.1f" width="10" height="46" rx="2" fill="%s"/>'
              % (bx + (0 if not left else 390), y - 23, col))
        tx = bx + (18 if not left else 382)
        anchor = "start" if not left else "end"
        s.text(tx, y - 4, func, 15.5, "#1c1a17", 900, anchor)
        s.text(tx, y + 15, "board: %s   ·   breadboard: %s" % (board, bb), 11.5, "#5b554a", 600, anchor)
    s.text(40, 44, "MCP3008 — EVERY PIN, AND WHERE IT GOES", 24, "#1c1a17", 900)
    s.text(40, 68, "top view, notch up — the datasheet's view.  On the breadboard it lies notch LEFT, so pin 1 is e32 and pin 16 is f32.", 14, "#6b665e", 500)
    s.add("</svg>")
    return "\n".join(s.parts)

def mcp_table_html():
    rows = []
    for pin, name, net, func, board, bb, colour in MCP_PINS:
        rows.append('<tr><td class="pn"><span style="background:%s">%d</span></td><td><code>%s</code></td>'
                    '<td><b>%s</b></td><td>%s</td><td>%s</td></tr>'
                    % (WIRE[colour], pin, esc(name), esc(func), esc(board), esc(bb)))
    return ('<table class="mcp">\n<tr><th>Pin</th><th>Name</th><th>Does</th><th>On the board</th>'
            '<th>On the breadboard</th></tr>\n%s\n</table>' % "\n".join(rows))

# --- the DIN socket pin card ----------------------------------------------------
# The joystick socket twice, front and back, every contact numbered and
# coloured by what it does.  The colours are the breadboard's wire colours.
def render_dincard():
    CW, CH = 1300, 700
    s = Svg()
    s.add('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">' % (CW, CH, CW, CH))
    s.add('<rect width="%d" height="%d" fill="#fffaf0"/>' % (CW, CH))
    s.text(40, 44, "THE JOYSTICK SOCKET — WHICH PIN DOES WHAT", 24, "#1c1a17", 900)
    s.text(40, 68, "6-pin DIN 45322 (240°): five pins on an arc, one in the centre.  Key notch at the bottom in both views.",
           14, "#6b665e", 500)
    R = 150.0
    for k, (cx, front, title, sub) in enumerate((
            (330.0, True, "FRONT", "looking into the socket, where the joystick plugs in"),
            (970.0, False, "BACK", "the solder side, where the breadboard leads go"))):
        cy = 370.0
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#2b2b2b" stroke="#000" stroke-width="2"/>' % (cx, cy, R + 34))
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#d6d2c8" stroke="#555" stroke-width="2"/>' % (cx, cy, R))
        s.add('<rect x="%.1f" y="%.1f" width="34" height="30" fill="#2b2b2b"/>' % (cx - 17, cy + R - 22))
        s.text(cx, cy + R + 22, "KEY", 12, "#ffffff", 900, "middle")
        for pin, lead, func, coco, colour, ang in DIN_PINS:
            px, py = din_xy(cx, cy, 92, ang, front)
            col = WIRE[colour]
            s.add('<circle cx="%.1f" cy="%.1f" r="25" fill="%s" stroke="#1c1a17" stroke-width="3"/>' % (px, py, col))
            ink = "#1c1a17" if colour in ("yellow", "white") else "#ffffff"
            s.text(px, py + 9, str(pin), 26, ink, 900, "middle")
            # function label beside the contact, inside the face
            if ang is None:
                lx, ly, anc = px, py + 48, "middle"
            else:
                lx, ly = din_xy(cx, cy, 92 - 48, ang, front)
                lx, ly = px + (lx - px) * 0 , py
                right = (math.cos(math.radians(180 - ang if front else ang)) > 0)
                lx, anc = (px - 33, "end") if right else (px + 33, "start")
                ly = py + 5
            s.text(lx, ly, lead if lead != "V+" else "V+", 15, "#1c1a17", 900, anc)
        s.text(cx, 116, title, 22, "#1c1a17", 900, "middle")
        s.text(cx, 140, sub, 14, "#6b665e", 500, "middle")
    # the key
    y = 604
    x = 40
    for pin, lead, func, coco, colour, ang in DIN_PINS:
        s.add('<circle cx="%.1f" cy="%.1f" r="11" fill="%s" stroke="#1c1a17" stroke-width="2"/>' % (x + 11, y - 5, WIRE[colour]))
        s.text(x + 11, y, str(pin), 12, "#1c1a17" if colour in ("yellow", "white") else "#ffffff", 900, "middle")
        s.text(x + 28, y - 8, func, 13.5, "#1c1a17", 900)
        s.text(x + 28, y + 9, coco, 11, "#5b554a", 600)
        x += 205
    s.text(40, 660, "These are Tandy's own cable colors: yellow X, green Y, black ground, RED FIRE, WHITE +5 V.  "
           "Still go by pin number: other makers' sticks differ.", 13.5, "#b0201f", 700)
    s.text(40, 684, "The joystick's PLUG, looking at its pins, is laid out like the BACK view.", 13.5, "#1c1a17", 600)
    s.add("</svg>")
    return "\n".join(s.parts)

def din_table_html():
    """Pin by pin, where each socket's lead lands -- worked out from STEPS, so
    it is the same wiring the pictures and the step list show."""
    occ = occupants()
    def dest(j, lead):
        for st in STEPS:
            if st["kind"] != "wire":
                continue
            for near, far in ((st["a"], st["b"]), (st["b"], st["a"])):
                if near == ("sock", j, lead):
                    lab, where = resolve(far, occ, ("wire", st["n"]))
                    # the other fire lead of the same socket shares the row;
                    # say so plainly rather than as a second destination
                    parts = [x for x in lab.split(" and ") if "socket, pin" not in x
                             and not x.startswith("%s socket" % ("right" if j == "J1" else "left"))]
                    shared = len(parts) != len(lab.split(" and "))
                    lab = " and ".join(parts)
                    if shared:
                        lab += " (shared with pin %d)" % (6 if lead == "FIRE" else 4)
                    if far[0] == "bb":
                        return "%s &mdash; <b>%s</b>, step %d" % (esc(lab), where.split()[-1], st["n"])
                    return "%s, step %d" % (esc(lab), st["n"])
        raise ValueError((j, lead))
    rows = []
    for pin, lead, func, coco, colour, ang in DIN_PINS + [(None, "SHIELD", "Shell", "the metal body", "black", None)]:
        badge = ('<span style="background:%s">%s</span>' % (WIRE[colour], pin if pin else "&ndash;"))
        rows.append('<tr><td class="pn%s">%s</td><td><b>%s</b><br><small>%s</small></td><td>%s</td><td>%s</td></tr>'
                    % (" lt" if colour in ("yellow", "white") else "", badge, esc(func), esc(coco),
                       dest("J1", lead), dest("J2", lead)))
    return ('<table class="mcp din">\n<tr><th>Pin</th><th>Does</th><th>Right socket (JK1) goes to</th>'
            '<th>Left socket (JK2) goes to</th></tr>\n%s\n</table>' % "\n".join(rows))

# --- the step lists, for the manual -----------------------------------------
def steps_html(stage):
    rows = []
    for st in STEPS:
        if st["stage"] != stage:
            continue
        if st["kind"] == "wire":
            c = WIRE[st["colour"]]
            sw = ('<span class="sw%s" style="background:%s"></span>'
                  % (" lead" if st.get("lead") else "", c))
        else:
            sw = '<span class="sw part" style="background:%s">%s</span>' % (
                STAGE_COL[stage], esc(st["ref"].split("-")[0]))
        rows.append('<tr><td class="n"><span style="border-color:%s">%d</span></td>'
                    '<td class="k">%s</td><td>%s</td></tr>'
                    % (STAGE_COL[stage], st["n"], sw, st["text"]))
    return '<table class="steps">\n%s\n</table>' % "\n".join(rows)

# --- the point-to-point wire list ---------------------------------------------
# The same steps, told the way a wire list in an old service manual tells
# them: FROM a named pin TO a named pin.  A breadboard hole is only a place;
# what matters is which chip pin, part leg or connector shares its row, and
# resolve() works that out from the parts actually on the board -- so these
# words are derived from the same table as the pictures, not written again.

PICO_NAME = {1: "GP0", 3: "GND", 40: "VBUS"}
COLOUR_NAME = {"red": "Red", "black": "Black", "orange": "Orange", "yellow": "Yellow",
               "white": "White", "blue": "Blue", "green": "Green", "purple": "Purple",
               "grey": "Grey", "brown": "Brown", "pink": "Pink", "cyan": "Cyan"}
RAIL_NAME = {"T+": "3.3 V rail (top red)", "T-": "ground rail (top blue)",
             "B+": "3.3 V rail (bottom red)", "B-": "ground rail (bottom blue)"}
SOCK_NAME = {"J1": "right joystick socket", "J2": "left joystick socket"}
LEAD_NAME = {"SHIELD": "shell"}
LEAD_NAME.update({lead: "pin %d (%s)" % (pin, lead) for pin, lead, *_ in DIN_PINS})

# Notes kept from the step prose -- the warnings that must travel with a wire.
NOTES = [
    ("Nano", "3V3", "The only supply any rail ever carries."),
    ("Nano", "5V", "Straight to the Pico &mdash; never to a rail."),
    ("text", "diagonally opposite", "The corner diagonally opposite step 10's &mdash; whichever way the button went in."),
    ("Nano", "77", "Header A's 4th pin, 85, is skipped: it belongs to the microSD slot."),
    ("ref", "C6", "If it is an electrolytic, its stripe goes to the blue rail."),
    ("lead", "V+", "3.3 V here &mdash; on a real CoCo this pin is 5 V."),
    ("lead", "SHIELD", "Some Deluxe sticks return their button through the shell."),
    ("lead", "FIRE2", "In parallel with FIRE, so a Deluxe's centre-contact button works."),
    ("Nano", "86", "The audio signal."),
    ("NanoB15", "GND", "The audio's own return: two pins from 86, kept short and separate."),
    ("ref", "C12", "The one part with a wrong way round: + leg in h55, striped leg in h58."),
    ("ref", "R12", "Stands upright, like the board's."),
    ("lead", "RING", "Tip and ring share a row: the sound is mono, so both ears get it."),
]

def _node(row, lane):
    return (row, "L" if lane in "abcde" else "U")

def occupants():
    """Everything sitting in each half-row, with a priority: chip pins first,
    then part legs, then the far ends of wires."""
    occ = {}
    def put(row, lane, prio, label, who):
        occ.setdefault(_node(row, lane), []).append((prio, label, who))
    for k in range(1, 21):
        put(k, "c", 1, "Pico pin %d%s" % (k, " (%s)" % PICO_NAME[k] if k in PICO_NAME else ""), "U2")
        p = 41 - k
        put(k, "h", 1, "Pico pin %d%s" % (p, " (%s)" % PICO_NAME[p] if p in PICO_NAME else ""), "U2")
    put(24, "e", 1, "reset button, one leg", "SW1")
    put(26, "f", 1, "reset button, opposite leg", "SW1")
    put(24, "f", 1, "reset button (unused leg)", "SW1")
    put(26, "e", 1, "reset button (unused leg)", "SW1")
    for pin, name, *_ in MCP_PINS:
        r, l = mcp_hole(pin)
        put(r, l, 1, "MCP3008 pin %d (%s)" % (pin, name), "U3")
    for r, c in zip((32, 33, 34, 35), ("C1", "C2", "C3", "C4")):
        put(r, "a", 2, c, c)
    put(33, "i", 2, "C6", "C6")
    for st in STEPS:
        if st["kind"] == "part" and "a" in st:
            for k, e in (("a", st["a"]), ("b", st["b"])):
                if isinstance(e[0], int):
                    leg = ""
                    if st["draw"] == "elec":
                        leg = " + leg" if k == "a" else " − leg"
                    put(e[0], e[1], 2, "%s%s" % (st["ref"], leg), st["ref"])
        elif st["kind"] == "wire":
            for near, far in ((st["a"], st["b"]), (st["b"], st["a"])):
                if near[0] == "bb" and far[0] != "bb":
                    put(near[1], near[2], 3, describe(far)[0], ("wire", st["n"]))
    return occ

def describe(e):
    """(label, where) for a wire end that is NOT a breadboard hole."""
    if e[0] == "nano":
        _, h, pos = e
        lab = (HDR_A if h == "A" else HDR_B)[pos - 1]
        nth = {1: "1st", 2: "2nd", 3: "3rd"}.get(pos, "%dth" % pos)
        name = "Tang Nano pin %s" % lab if lab.isdigit() else "Tang Nano %s" % lab
        return name, "header %s, %s from USB-C" % (h, nth)
    if e[0] == "rail":
        return RAIL_NAME[e[1]], "any hole along it"
    if e[0] == "sock":
        return "%s, %s lead" % (SOCK_NAME[e[1]], LEAD_NAME.get(e[2], e[2])), "soldered to the socket"
    if e[0] == "jack":
        return "headphone jack, %s lead" % e[1].lower(), "soldered to the jack"
    raise ValueError(e)

def resolve(e, occ, me):
    """(label, where) for any end: a hole becomes whatever shares its row."""
    if e[0] != "bb" and not isinstance(e[0], int):
        if e[0] in ("T+", "T-", "B+", "B-"):
            return RAIL_NAME[e[0]], "any hole along it"
        return describe(e)
    row, lane = (e[1], e[2]) if e[0] == "bb" else (e[0], e[1])
    hole = "%s%d" % (lane, row)
    others = [o for o in occ.get(_node(row, lane), []) if o[2] != me]
    if not others:
        return "row %d" % row, "hole %s" % hole
    best = min(o[0] for o in others)
    labels = []
    for o in sorted(others, key=lambda o: (not o[1].startswith("Tang Nano"), o[1])):
        if o[0] == best and o[1] not in labels:
            labels.append(o[1])
    # two leads off one socket read as one: "... socket, FIRE and FIRE2 leads"
    socks = [l for l in labels if " socket, " in l and l.endswith(" lead")]
    if len(socks) == 2 and socks[0].split(",")[0] == socks[1].split(",")[0]:
        a, b = (x.split(", ")[1][:-5] for x in socks)
        merged = "%s, %s and %s leads" % (socks[0].split(",")[0], a, b)
        labels = [l for l in labels if l not in socks] + [merged]
    return " and ".join(labels), "hole %s" % hole

def note_for(st):
    out = []
    for kind, key, note in NOTES:
        if kind == "Nano" and st["kind"] == "wire":
            for e in (st["a"], st["b"]):
                if e[0] == "nano" and (HDR_A if e[1] == "A" else HDR_B)[e[2] - 1] == key and \
                        not (key == "GND" and (e[1], e[2]) == ("B", 15)):
                    out.append(note)
        elif kind == "NanoB15" and st["kind"] == "wire" and ("nano", "B", 15) in (st["a"], st["b"]):
            out.append(note)
        elif kind == "lead" and st["kind"] == "wire" and st.get("lead"):
            if any(e[0] in ("sock", "jack") and e[-1] == key for e in (st["a"], st["b"])):
                out.append(note)
        elif kind == "ref" and st["kind"] == "part" and st["ref"] == key:
            out.append(note)
        elif kind == "text" and key in st["text"]:
            out.append(note)
    return out

def wire_list_html(stage):
    occ = occupants()
    rows = []
    for st in STEPS:
        if st["stage"] != stage:
            continue
        num = ('<td class="n"><span style="border-color:%s">%d</span></td>'
               % (STAGE_COL[stage], st["n"]))
        notes = note_for(st)
        nt = "".join('<div class="nt">%s</div>' % n for n in notes)
        if st["kind"] == "wire":
            me = ("wire", st["n"])
            if st.get("lead"):
                what = "%s lead" % ("Socket" if "sock" in (st["a"][0], st["b"][0]) else "Jack")
            elif "nano" in (st["a"][0], st["b"][0]):
                what = "%s jumper, F&ndash;M" % COLOUR_NAME[st["colour"]]
            else:
                what = "%s jumper" % COLOUR_NAME[st["colour"]]
            sw = ('<span class="sw%s" style="background:%s"></span>'
                  % (" lead" if st.get("lead") else "", WIRE[st["colour"]]))
            fa, fw = resolve(st["a"], occ, me) if st["a"][0] == "bb" else (
                describe(st["a"]) if st["a"][0] != "rail" else (RAIL_NAME[st["a"][1]], "any hole along it"))
            ta, tw = resolve(st["b"], occ, me) if st["b"][0] == "bb" else (
                describe(st["b"]) if st["b"][0] != "rail" else (RAIL_NAME[st["b"][1]], "any hole along it"))
            rows.append('<tr>%s<td class="k">%s<div class="w">%s</div></td>'
                        '<td><b>%s</b><div class="h">%s</div></td>'
                        '<td class="ar">&rarr;</td>'
                        '<td><b>%s</b><div class="h">%s</div>%s</td></tr>'
                        % (num, sw, what, esc(fa), esc(fw), esc(ta), esc(tw), nt))
        elif "a" in st or st["draw"] in ("wipercaps", "decap", "vrefcap"):
            sw = '<span class="sw part" style="background:%s">%s</span>' % (STAGE_COL[stage], esc(st["ref"].replace("-", "\u2013")))
            if st["draw"] == "wipercaps":
                what, fa, fw, ta, tw = ("100 nF &times; 4", "MCP3008 pins 1&ndash;4 (CH0&ndash;CH3)",
                                        "holes a32, a33, a34, a35", RAIL_NAME["B-"], "one hole each")
            elif st["draw"] == "decap":
                what, fa, fw, ta, tw = ("100 nF", RAIL_NAME["T+"], "row 31", RAIL_NAME["T-"], "row 31, beside the chip")
            elif st["draw"] == "vrefcap":
                what, fa, fw, ta, tw = ("1 &micro;F", "MCP3008 pin 15 (VREF)", "hole i33", RAIL_NAME["T-"], "row 33")
            else:
                me = st["ref"]
                what = "%s" % esc(st.get("value", ""))
                fa, fw = resolve(st["a"], occ, me)
                ta, tw = resolve(st["b"], occ, me)
                if st["draw"] == "elec":
                    fw += " · + leg"; tw += " · striped − leg"
                fa, fw, ta, tw = esc(fa), esc(fw), esc(ta), esc(tw)
            rows.append('<tr>%s<td class="k">%s<div class="w">%s</div></td>'
                        '<td><b>%s</b><div class="h">%s</div></td><td class="ar">&rarr;</td>'
                        '<td><b>%s</b><div class="h">%s</div>%s</td></tr>'
                        % (num, sw, what, fa, fw, ta, tw, nt))
        else:
            sw = '<span class="sw part" style="background:%s">%s</span>' % (STAGE_COL[stage], esc(st["ref"]))
            rows.append('<tr class="fit">%s<td class="k">%s<div class="w">Fit</div></td>'
                        '<td colspan="3">%s%s</td></tr>' % (num, sw, st["text"], nt))
    return ('<table class="wires">\n<tr><th>#</th><th>Wire or part</th><th>From</th><th></th>'
            '<th>To</th></tr>\n%s\n</table>' % "\n".join(rows))

def counts():
    """Jumper counts per stage, for the parts lists."""
    out = {}
    for st in STEPS:
        if st["kind"] != "wire":
            continue
        k = out.setdefault(st["stage"], {"fm": 0, "mm": 0, "lead": 0})
        if st.get("lead"):
            k["lead"] += 1
        elif "nano" in (st["a"][0], st["b"][0]):
            k["fm"] += 1
        else:
            k["mm"] += 1
    return out

def check():
    """Nothing may share a hole it should not.  A breadboard hole takes one
    lead, so two steps landing on the same hole is a drawing error."""
    seen = {}
    def claim(hole_, n):
        if hole_[0] in ("bb", "rail"):
            key = (hole_[1], hole_[2])
            assert key not in seen, "hole %s used by steps %d and %d" % (key, seen[key], n)
            seen[key] = n
    for st in STEPS:
        if st["kind"] == "wire":
            for e in (st["a"], st["b"]):
                if e[0] == "rail":
                    claim(("rail", e[2], e[1]), st["n"])
                else:
                    claim(e, st["n"])
        elif "a" in st:
            for e in (st["a"], st["b"]):
                if isinstance(e[0], int):
                    claim(("bb", e[0], e[1]), st["n"])
                else:
                    claim(("rail", e[1], e[0]), st["n"])
    # parts that occupy holes
    for r in range(1, 21):
        for lane in ("c", "h"):
            claim(("bb", r, lane), 5)
    for r in (24, 26):
        for lane in ("e", "f"):
            claim(("bb", r, lane), 9)
    for r in range(32, 40):
        for lane in ("e", "f"):
            claim(("bb", r, lane), 12)
    for r in (32, 33, 34, 35):
        claim(("bb", r, "a"), 25)
        claim(("rail", r, "B-"), 25)
    claim(("rail", 31, "T+"), 26)
    claim(("rail", 31, "T-"), 26)
    claim(("bb", 33, "i"), 27)
    claim(("rail", 33, "T-"), 27)
    return len(seen)

# rows (first, last) and the y range of each close-up
#   file suffix -> (stage, first row, last row, top, bottom)
DETAIL = {"stage1_detail":  (1, 0.0, 30.0, YB - 4.2 * P, YB + 18.2 * P),
          "stage2_detail":  (2, 25.6, 54.2, NYA - 62, YB + 22.2 * P),
          "stage2_sockets": (2, 27.4, 56.0, YB + 13.2 * P, YB + 32.4 * P),
          "stage3_detail":  (3, 40.5, 64.8, YB - 9.4 * P, YB + 9.3 * P)}

def main():
    os.makedirs(OUT, exist_ok=True)
    n = check()
    for stage in (1, 2, 3):
        p = os.path.join(OUT, "bb_stage%d.svg" % stage)
        with open(p, "w") as fh:
            fh.write(render(stage))
        print("wrote", os.path.relpath(p))
    # Close-ups of the two busiest stretches, cut from the SAME drawing by
    # narrowing its viewBox -- so a close-up can never disagree with the
    # whole-board picture it came from.
    for name, (stage, r0, r1, top, bot) in DETAIL.items():
        full = render(stage)
        x0 = XB + (r0 - 1) * P
        x1 = XB + (r1 - 1) * P
        y0, y1 = top, bot
        vb = 'viewBox="%.0f %.0f %.0f %.0f" width="%.0f" height="%.0f"' % (
            x0, y0, x1 - x0, y1 - y0, x1 - x0, y1 - y0)
        full = full.replace('viewBox="0 0 %d %d" width="%d" height="%d"' % (W, H, W, H), vb, 1)
        p = os.path.join(OUT, "bb_%s.svg" % name)
        with open(p, "w") as fh:
            fh.write(full)
        print("wrote", os.path.relpath(p))
    check_mcp()
    p = os.path.join(OUT, "mcp3008_pins.svg")
    with open(p, "w") as fh:
        fh.write(render_mcpcard())
    print("wrote", os.path.relpath(p), "-- all 16 pins match netlist.json and the steps")
    p = os.path.join(OUT, "din_pins.svg")
    with open(p, "w") as fh:
        fh.write(render_dincard())
    print("wrote", os.path.relpath(p))
    din_table_html()
    p = os.path.join(OUT, "nano_pins.svg")
    with open(p, "w") as fh:
        fh.write(render_pincard())
    print("wrote", os.path.relpath(p))
    print("%d steps, %d holes in use, no hole claimed twice" % (len(STEPS), n))
    print("jumpers per stage:", counts())

if __name__ == "__main__":
    main()
