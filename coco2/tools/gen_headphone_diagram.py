#!/usr/bin/env python3
"""Draw docs/headphone_breadboard.svg.

Generated rather than hand-drawn because the hole grid, the component spans and
the labels all have to agree with each other and with docs/headphones.md.  Hand
editing an SVG this dense is how a resistor ends up spanning the wrong columns.

    python3 tools/gen_headphone_diagram.py
"""

import os

W, H = 1260, 700
CX0, CS, NCOL = 330, 34, 18          # column 1 centre, hole pitch, columns drawn
RJ = [150, 176, 202, 228, 254]       # rows J I H G F, upper half
RE = [320, 346, 372, 398, 424]       # rows E D C B A, lower half
RAIL_TP, RAIL_TM = 78, 104
RAIL_BM, RAIL_BP = 476, 502          # the minus rail is the one used as ground
BY0, BY1 = 60, 520

# Right header, read from the USB-C end.  13 is pin 86 and 15 is a ground.
HDR = ["5V", "GND", "76", "80", "42", "41", "56", "54", "51", "48",
       "55", "49", "86", "79", "GND", "3V3", "72", "71", "53", "52"]

RY = dict(zip("JIHGF", RJ)); RY.update(dict(zip("EDCBA", RE)))
def cx(i): return CX0 + (i - 1) * CS
def ry(r): return RY[r]
BX0, BX1 = CX0 - 40, cx(NCOL) + 40

o = []; A = o.append
A(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}"'
  f' height="{H}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif">')
A('<style>.t{fill:#14140f}.s{fill:#55554c}.lbl{font-size:15px;font-weight:600}'
  '.sm{font-size:12.5px}.tiny{font-size:11px}'
  '.wire{fill:none;stroke-width:5;stroke-linecap:round}</style>')
A(f'<rect width="{W}" height="{H}" fill="#fbfaf6"/>')
A('<text x="40" y="36" class="t" font-size="21" font-weight="700">Headphone '
  'output on the 1-bit audio pin &#8212; breadboard layout</text>')
A('<text x="40" y="54" class="s sm">Tang Nano 20K right header, positions 13 '
  'and 15. Full detail in docs/headphones.md</text>')

# --- the board's right header, so the positions can be counted off ----------
hx, hy, hp = 70, 128, 21
A(f'<rect x="{hx-14}" y="{hy-30}" width="150" height="{20*hp+48}" rx="8" fill="#1f2a20"/>')
A(f'<text x="{hx+61}" y="{hy-14}" class="tiny" fill="#cfe0cf" text-anchor="middle">TANG NANO 20K</text>')
A(f'<text x="{hx+61}" y="{hy-1}" class="tiny" fill="#8fa98f" text-anchor="middle">RIGHT HEADER</text>')
for i, nm in enumerate(HDR):
    y = hy + 18 + i * hp
    hot = (i + 1) in (13, 15)
    A(f'<circle cx="{hx+16}" cy="{y}" r="6.5" fill="{"#ffcf3f" if hot else "#8a9a8a"}" stroke="#0d140d"/>')
    A(f'<text x="{hx+30}" y="{y+4}" class="tiny" fill="{"#ffcf3f" if hot else "#b9c9b9"}">{i+1:>2}  {nm}</text>')
A(f'<text x="{hx+61}" y="{hy+18+20*hp+16}" class="tiny s" text-anchor="middle">counted from the USB-C end</text>')

# --- breadboard -------------------------------------------------------------
A(f'<rect x="{BX0}" y="{BY0}" width="{BX1-BX0}" height="{BY1-BY0}" rx="10" fill="#eceae2" stroke="#c8c4b6"/>')
A(f'<rect x="{BX0+18}" y="{RE[0]-46}" width="{BX1-BX0-36}" height="30" fill="#dedad0"/>')
for yy, col, sign in ((RAIL_TP, "#c8483a", "+"), (RAIL_TM, "#3a5fc8", "&#8211;"),
                      (RAIL_BM, "#3a5fc8", "&#8211;"), (RAIL_BP, "#c8483a", "+")):
    A(f'<line x1="{BX0+18}" y1="{yy}" x2="{BX1-18}" y2="{yy}" stroke="{col}" stroke-width="1.5" opacity="0.45"/>')
    A(f'<text x="{BX0+6}" y="{yy+4}" class="tiny" fill="{col}" text-anchor="middle">{sign}</text>')
    for i in range(1, NCOL + 1):
        A(f'<rect x="{cx(i)-3.5}" y="{yy-3.5}" width="7" height="7" fill="#9c988c"/>')
for r in "JIHGFEDCBA":
    A(f'<text x="{BX0+6}" y="{ry(r)+4}" class="tiny s" text-anchor="middle">{r}</text>')
    for i in range(1, NCOL + 1):
        A(f'<rect x="{cx(i)-3.5}" y="{ry(r)-3.5}" width="7" height="7" fill="#9c988c"/>')
for i in (1, 5, 10, 15, 18):
    A(f'<text x="{cx(i)}" y="{BY1-6}" class="tiny s" text-anchor="middle">{i}</text>')
# between the two bottom rails, where nothing else lands
A(f'<text x="{BX1-14}" y="{RAIL_BM+18}" class="tiny" fill="#3a5fc8" text-anchor="end">the &#8211; rail is GND</text>')

def wire(x1, y1, x2, y2, col, bow=40):
    A(f'<path class="wire" stroke="{col}" d="M{x1} {y1} Q{(x1+x2)/2} {(y1+y2)/2-bow} {x2} {y2}"/>')

def res_h(c1, c2, r, label, bandtxt):
    """A resistor lying along one row, spanning two columns."""
    x1, x2, y = cx(c1), cx(c2), ry(r)
    A(f'<line x1="{x1}" y1="{y}" x2="{x2}" y2="{y}" stroke="#8d8474" stroke-width="2.5"/>')
    bw = (x2 - x1) * 0.5; bx = (x1 + x2) / 2 - bw / 2
    A(f'<rect x="{bx}" y="{y-9}" width="{bw}" height="18" rx="6" fill="#d8bb8a" stroke="#a8865a"/>')
    for k, c in enumerate(["#c8483a", "#c8483a", "#8a5a2b"]):
        A(f'<rect x="{bx+bw*(0.22+0.19*k)}" y="{y-9}" width="5" height="18" fill="{c}"/>')
    A(f'<text x="{(x1+x2)/2}" y="{y-15}" class="t lbl" text-anchor="middle">{label}</text>')
    A(f'<text x="{(x1+x2)/2}" y="{y+24}" class="s tiny" text-anchor="middle">{bandtxt}</text>')

def cer(c, label, dy):
    """A ceramic cap from row A of a column straight down to the minus rail."""
    x, y = cx(c), ry('A')
    A(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{RAIL_BM}" stroke="#8d8474" stroke-width="2.5"/>')
    my = (y + RAIL_BM) / 2
    A(f'<path d="M{x-15} {my+11} Q{x} {my-17} {x+15} {my+11} Z" fill="#3f6fb0" stroke="#26497a"/>')
    A(f'<text x="{x+21}" y="{my+dy}" class="t lbl">{label}</text>')

wire(hx + 16, hy + 18 + 12 * hp, cx(2), ry('A'), "#d98a1f", 86)
wire(hx + 16, hy + 18 + 14 * hp, cx(1), RAIL_BM, "#2f2f2f", -66)
A('<text x="262" y="318" class="lbl" fill="#b5710f" text-anchor="middle">pin 86</text>')
A('<text x="280" y="556" class="lbl t" text-anchor="middle">GND</text>')

res_h(2, 6, 'D', "R1  220 &#937;", "red red brown")
cer(6, "C1  47 nF", 5)
res_h(6, 10, 'C', "R2  220 &#937;", "red red brown")
cer(10, "C2  220 nF", -8)          # raised clear of R3's labels

# C3, the coupling electrolytic: node B (col 10) to the output (col 15)
x1, x2, y = cx(10), cx(15), ry('E')
A(f'<line x1="{x1}" y1="{y}" x2="{x2}" y2="{y}" stroke="#8d8474" stroke-width="2.5"/>')
A(f'<rect x="{x1+24}" y="{y-28}" width="{x2-x1-48}" height="42" rx="7" fill="#2a3550" stroke="#161d2c"/>')
A(f'<rect x="{x2-38}" y="{y-28}" width="14" height="42" rx="3" fill="#c9cfdc"/>')
A(f'<text x="{x2-31}" y="{y-2}" class="t" font-size="17" font-weight="700" text-anchor="middle">&#8211;</text>')
A(f'<text x="{x1+36}" y="{y-2}" fill="#eef2f8" font-size="17" font-weight="700" text-anchor="middle">+</text>')
A(f'<text x="{(x1+x2)/2}" y="{y-54}" class="t lbl" text-anchor="middle">C3  220 &#181;F 16 V</text>')
A(f'<text x="{(x1+x2)/2}" y="{y-39}" class="s tiny" text-anchor="middle">electrolytic, + leg this side</text>')

# R3, the bleed, standing up from row B to the minus rail
x, y = cx(15), ry('B')
A(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{RAIL_BM}" stroke="#8d8474" stroke-width="2.5"/>')
mid = (y + RAIL_BM) / 2
A(f'<rect x="{x-9}" y="{mid-15}" width="18" height="30" rx="6" fill="#d8bb8a" stroke="#a8865a"/>')
for k, c in enumerate(["#8a5a2b", "#1a1a1a", "#c8483a"]):
    A(f'<rect x="{x-9}" y="{mid-11+k*7}" width="18" height="4" fill="{c}"/>')
A(f'<text x="{x+15}" y="{mid+1}" class="t lbl">R3  1 k&#937;</text>')
A(f'<text x="{x+15}" y="{mid+16}" class="s tiny">brown black red</text>')

# --- the jack ---------------------------------------------------------------
jx, jy = cx(NCOL) + 120, 296
A(f'<rect x="{jx-46}" y="{jy-58}" width="118" height="116" rx="9" fill="#2b2b2b" stroke="#111"/>')
A(f'<rect x="{jx+40}" y="{jy-16}" width="44" height="32" rx="5" fill="#9aa0a6"/>')
A(f'<circle cx="{jx+84}" cy="{jy}" r="13" fill="#1a1a1a" stroke="#9aa0a6" stroke-width="3"/>')
A(f'<text x="{jx+13}" y="{jy-68}" class="t lbl" text-anchor="middle">PJ-307</text>')
for k, (nm, col) in enumerate((("TIP", "#c8483a"), ("RING", "#2f8f4f"), ("SLEEVE", "#2f2f2f"))):
    yy = jy - 26 + k * 26
    A(f'<circle cx="{jx-38}" cy="{yy}" r="6" fill="{col}" stroke="#111"/>')
    A(f'<text x="{jx-26}" y="{yy+4}" class="tiny" fill="#e7e7e7">{nm}</text>')
for k, s in enumerate(("3.5 mm stereo jack", "tip + ring tied: mono source",
                       "solid-core pigtails, not stranded")):
    A(f'<text x="{jx+13}" y="{jy+76+k*16}" class="s tiny" text-anchor="middle">{s}</text>')
wire(cx(15), ry('C'), jx - 38, jy - 26, "#c8483a", 40)
wire(cx(15), ry('D'), jx - 38, jy, "#2f8f4f", 26)
wire(cx(NCOL), RAIL_BM, jx - 38, jy + 26, "#2f2f2f", 44)

# --- key --------------------------------------------------------------------
A(f'<text x="40" y="{H-84}" class="t lbl">Columns that are nodes:</text>')
for k, (c, d) in enumerate([("2", "pin 86 comes in"), ("6", "node A: R1 / C1 / R2"),
                            ("10", "node B: R2 / C2 / C3 +"),
                            ("15", "out: C3 &#8211; / R3 / tip / ring")]):
    x = 290 + k * 245
    A(f'<rect x="{x-22}" y="{H-100}" width="30" height="21" rx="5" fill="#ffcf3f" stroke="#a98a10"/>')
    A(f'<text x="{x-7}" y="{H-85}" class="t sm" font-weight="700" text-anchor="middle">{c}</text>')
    A(f'<text x="{x+16}" y="{H-85}" class="s sm">{d}</text>')
A(f'<text x="40" y="{H-52}" class="t sm">All five holes in one column, rows '
  'A&#8211;E, are the same node. Rows F&#8211;J are a different node in the same '
  'column &#8212; the centre channel splits them.</text>')
A(f'<text x="40" y="{H-30}" class="t sm" font-weight="700" fill="#a33">Do not '
  'leave out R1 and R2. 3.3 V across a 32 &#937; headphone is 100 mA from a pin '
  'configured to source 8.</text>')
A(f'<text x="40" y="{H-11}" class="s tiny">C3&#8217;s striped leg faces the '
  'jack. Resistors and ceramic caps have leads long enough to reach the &#8211; '
  'rail directly &#8212; trim them, do not stretch the parts.</text>')
A('</svg>')

out = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                   "..", "..", "docs", "headphone_breadboard.svg")
with open(out, "w") as f:
    f.write("\n".join(o))
print("wrote", os.path.normpath(out))
