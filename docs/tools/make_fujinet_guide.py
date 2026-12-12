#!/usr/bin/env python3
"""Builds docs/FujiNet_Build_and_Wiring_Guide.pdf: how to build the FujiNet
(ESP32-DevKitC) for the CoCo Nano and wire it with jumper wires and the two
speed resistors.  Everything is drawn here with pycairo, so it needs
no browser.  Facts come from docs/fujinet.md and hardware/coconano_pcb/NETLIST.md.

    python3 docs/tools/make_fujinet_guide.py
"""
import math
import os
import cairo
import html
import re

HERE = os.path.dirname(os.path.abspath(__file__))
DOCS = os.path.dirname(HERE)
OUT = os.path.join(DOCS, "FujiNet_Build_and_Wiring_Guide.pdf")
RENDER = os.path.join(DOCS, "img", "board_3d_angle.png")

W, H = 612, 792
M = 44  # page margin


def hexc(h, a=1.0):
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255, a)


INK = hexc("1c1a17")
PAPER = hexc("fffaf0")
CREAM = hexc("f7f0de")
LINE = hexc("ddd2b7")
RED = hexc("d8262e")
GREEN = hexc("1e9b45")
BLUE = hexc("1f5fd0")
YELLOW = hexc("f2c21b")
ORANGE = hexc("f07a18")
GREY = hexc("8a8373")
WHITE = hexc("ffffff")

# jumper wire colours (also used in every table, so a colour means one wire)
W_TX = hexc("f2c21b")     # IO21 -> pad 37     yellow
W_RX = hexc("1f5fd0")     # pad 38 -> IO33     blue
W_GND = hexc("2a2724")    # grounds            black
W_3V3 = hexc("d8262e")    # 3V3 to + rail      red
W_SVP = hexc("f07a18")    # SVP                orange
W_SVN = hexc("8a3fd1")    # SVN                violet
W_5V = hexc("1e9b45")     # pad 21 5V -> 5V    green


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


# ---------------------------------------------------------------- primitives
def setc(cr, c):
    cr.set_source_rgba(*c)


FACES = {}


def face(family, weight, italic):
    """Cairo toy font for a Fira weight; fontconfig knows each weight as its own family."""
    if family == "Fira Mono":
        fam, bold = "Fira Mono", weight in ("bold", "heavy")
    else:
        fam = {"heavy": "Fira Sans Heavy", "medium": "Fira Sans Medium"}.get(weight, "Fira Sans")
        bold = weight == "bold"
    return (fam, cairo.FONT_SLANT_ITALIC if italic else cairo.FONT_SLANT_NORMAL,
            cairo.FONT_WEIGHT_BOLD if bold else cairo.FONT_WEIGHT_NORMAL)


TAG = re.compile(r"(<[^>]+>)")


def runs(markup, weight, family, color):
    """Tiny markup parser: <b> <i> <tt> <span foreground=...>.  Yields (text, face, size_k, colour)."""
    st = [(weight, False, family, color)]
    for part in TAG.split(markup):
        if not part:
            continue
        if part.startswith("<"):
            t = part.strip("<>/").split()[0]
            if part.startswith("</"):
                if len(st) > 1:
                    st.pop()
                continue
            w_, it, fam, col = st[-1]
            if t == "b":
                w_ = "heavy" if w_ == "heavy" else "bold"
            elif t == "i":
                it = True
            elif t == "tt":
                fam = "Fira Mono"
            elif t == "span":
                m = re.search(r"foreground=['\"](#[0-9a-fA-F]{6})", part)
                if m:
                    col = hexc(m.group(1))
            st.append((w_, it, fam, col))
            continue
        w_, it, fam, col = st[-1]
        yield html.unescape(part), face(fam, w_, it), (0.9 if fam == "Fira Mono" and family != "Fira Mono" else 1.0), col


def layout(cr, w, markup, size, color, weight, family):
    """Greedy word wrap; returns list of lines, each a list of (text, face, size, colour, width)."""
    lines, cur, cw = [], [], 0.0
    for txt, fc, k, col in runs(markup, weight, family, color):
        for tok in re.split(r"(\n| )", txt):
            if tok == "":
                continue
            if tok == "\n":
                lines.append(cur)
                cur, cw = [], 0.0
                continue
            cr.select_font_face(*fc)
            cr.set_font_size(size * k)
            adv = cr.text_extents(tok).x_advance
            if w and tok != " " and cw + adv > w and cur:
                while cur and cur[-1][0] == " ":
                    cw -= cur.pop()[4]
                lines.append(cur)
                cur, cw = [], 0.0
            if tok == " " and not cur:
                continue
            cur.append((tok, fc, size * k, col, adv))
            cw += adv
    lines.append(cur)
    return lines


def text(cr, x, y, w, markup, size=9.9, color=INK, weight="normal", align="left",
         family="Fira Sans", spacing=1.0, measure=False):
    """Draws markup in a box of width w with its top at y; returns height."""
    lines = layout(cr, w, markup, size, color, weight, family)
    lh = size * 1.22 * spacing
    if not measure:
        cr.save()
        for i, ln in enumerate(lines):
            tw = sum(t[4] for t in ln)
            bw = w if w else tw
            cx = x + {"left": 0, "center": (bw - tw) / 2, "right": bw - tw}[align]
            by = y + i * lh + size * 0.95
            for tok, fc, sz, col, adv in ln:
                cr.select_font_face(*fc)
                cr.set_font_size(sz)
                setc(cr, col)
                cr.move_to(cx, by)
                cr.show_text(tok)
                cx += adv
        cr.new_path()
        cr.restore()
    return len(lines) * lh


def label(cr, x, y, s, size=7, color=INK, weight="bold", align="center", rotate=0,
          family="Fira Sans"):
    """One-line label aligned on x, vertically centred on y.  Returns its width."""
    ln = layout(cr, 0, s, size, color, weight, family)[0]
    tw = sum(t[4] for t in ln)
    cr.save()
    cr.translate(x, y)
    if rotate:
        cr.rotate(math.radians(rotate))
    cx = {"center": -tw / 2, "left": 0, "right": -tw}[align]
    for tok, fc, sz, col, adv in ln:
        cr.select_font_face(*fc)
        cr.set_font_size(sz)
        setc(cr, col)
        cr.move_to(cx, size * 0.36)
        cr.show_text(tok)
        cx += adv
    cr.new_path()
    cr.restore()
    return tw


def rrect(cr, x, y, w, h, r):
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
    cr.close_path()


def box(cr, x, y, w, h, fill=None, stroke=None, r=3, lw=1):
    rrect(cr, x, y, w, h, r)
    if fill:
        setc(cr, fill)
        cr.fill_preserve() if stroke else cr.fill()
    if stroke:
        setc(cr, stroke)
        cr.set_line_width(lw)
        cr.stroke()


def line(cr, pts, color=INK, lw=1, dash=None):
    cr.save()
    setc(cr, color)
    cr.set_line_width(lw)
    if dash:
        cr.set_dash(dash)
    cr.move_to(*pts[0])
    for p in pts[1:]:
        cr.line_to(*p)
    cr.stroke()
    cr.restore()


def arrow(cr, x1, y1, x2, y2, color=INK, lw=1.4, head=6):
    line(cr, [(x1, y1), (x2, y2)], color, lw)
    a = math.atan2(y2 - y1, x2 - x1)
    setc(cr, color)
    cr.move_to(x2, y2)
    cr.line_to(x2 - head * math.cos(a - 0.4), y2 - head * math.sin(a - 0.4))
    cr.line_to(x2 - head * math.cos(a + 0.4), y2 - head * math.sin(a + 0.4))
    cr.close_path()
    cr.fill()


def dot(cr, x, y, r, color):
    cr.new_path()
    setc(cr, color)
    cr.arc(x, y, r, 0, 2 * math.pi)
    cr.fill()


def darker(c, k=0.55):
    return (c[0] * k, c[1] * k, c[2] * k, c[3])


# ---------------------------------------------------------- jumper wires
def jumper(cr, pts, color, lw=3.4, end_a="dupont", end_b="dupont", ang_a=None, ang_b=None):
    """A jumper wire through pts (smoothed), with a Dupont housing or a solder
    joint at each end.  ang_* is the direction the housing points (degrees)."""
    def path():
        cr.move_to(*pts[0])
        if len(pts) == 2:
            cr.line_to(*pts[1])
            return
        # Catmull-Rom through the points
        P = [pts[0]] + pts + [pts[-1]]
        for i in range(1, len(P) - 2):
            p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
            c1 = (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
            c2 = (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
            cr.curve_to(*c1, *c2, *p2)
    cr.save()
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    path()
    setc(cr, darker(color, 0.45))
    cr.set_line_width(lw + 1.6)
    cr.stroke()
    path()
    setc(cr, color)
    cr.set_line_width(lw)
    cr.stroke()
    path()  # highlight
    setc(cr, (1, 1, 1, 0.28))
    cr.set_line_width(lw * 0.28)
    cr.stroke()
    cr.restore()
    for end, p, q, ang in ((end_a, pts[0], pts[1], ang_a), (end_b, pts[-1], pts[-2], ang_b)):
        if end == "dupont":
            a = math.degrees(math.atan2(q[1] - p[1], q[0] - p[0]))
            dupont(cr, p[0], p[1], a)
        elif end == "solder":
            dot(cr, p[0], p[1], 4.2, hexc("c9ccd1"))
            dot(cr, p[0] - 1.2, p[1] - 1.2, 1.6, (1, 1, 1, 0.8))


def dupont(cr, x, y, ang):
    """Black Dupont housing whose tip sits at (x, y), body pointing along ang."""
    cr.save()
    cr.translate(x, y)
    cr.rotate(math.radians(ang))
    box(cr, 0, -3.3, 13, 6.6, fill=hexc("1a1a1a"), stroke=hexc("000000"), r=1, lw=0.6)
    line(cr, [(3, -3.3), (3, 3.3)], hexc("444444"), 0.6)
    cr.restore()


def resistor(cr, x1, y1, x2, y2, bands=("964b00", "111111", "f07a18", "c9a227")):
    """10 kOhm through-hole resistor between two holes: brown-black-orange-gold."""
    L = math.hypot(x2 - x1, y2 - y1)
    a = math.atan2(y2 - y1, x2 - x1)
    cr.save()
    cr.translate(x1, y1)
    cr.rotate(a)
    line(cr, [(0, 0), (L, 0)], hexc("9da3aa"), 1.6)
    bl = min(26, L * 0.62)
    bx = (L - bl) / 2
    box(cr, bx, -4.6, bl, 9.2, fill=hexc("e8cf9d"), stroke=hexc("8e7646"), r=4.2, lw=0.8)
    for i, b in enumerate(bands):
        px = bx + bl * (0.22 + 0.17 * i) if i < 3 else bx + bl * 0.82
        cr.rectangle(px - 1.3, -4.5, 2.6, 9.0)
        setc(cr, hexc(b))
        cr.fill()
    cr.restore()
    for (x, y) in ((x1, y1), (x2, y2)):
        dot(cr, x, y, 1.8, hexc("9da3aa"))


# ------------------------------------------------------------- the DevKitC
TOP_HDR = ["5V", "CMD", "SD3", "SD2", "IO13", "GND", "IO12", "IO14", "IO27", "IO26",
           "IO25", "IO33", "IO32", "IO35", "IO34", "SVN", "SVP", "EN", "3V3"]
BOT_HDR = ["CLK", "SD0", "SD1", "IO15", "IO2", "IO0", "IO4", "IO16", "IO17", "IO5",
           "IO18", "IO19", "GND", "IO21", "RX", "TX", "IO22", "IO23", "GND"]
DK_W, DK_H, DK_P = 290, 150, 13.4


def dk_pin(bx, by, row, i):
    """(x, y) of pin i (0 = USB end) on the 'top' or 'bot' header."""
    return (bx + 26 + i * DK_P, by + 11 if row == "top" else by + DK_H - 11)


def devkitc(cr, bx, by, hi=None, title=True, vertical=False):
    """ESP32-DevKitC-VE, top view, lying down: USB on the left, antenna right.
    hi: {pin label: colour} for pins to ring."""
    hi = hi or {}
    # board
    box(cr, bx, by, DK_W, DK_H, fill=hexc("1b1b1f"), stroke=hexc("000000"), r=4, lw=1)
    # module: shield can + antenna overhang
    mx = bx + 112
    box(cr, mx, by + 30, 150, DK_H - 60, fill=hexc("b9bec5"), stroke=hexc("7b8087"), r=2)
    box(cr, mx + 150, by + 26, 40, DK_H - 52, fill=hexc("1d5a33"), stroke=hexc("0e2f1a"), r=2)
    for k in range(5):
        yy = by + 34 + k * 17
        line(cr, [(mx + 156, yy), (mx + 184, yy), (mx + 184, yy + 8), (mx + 160, yy + 8)],
             hexc("d4b35a"), 1.2)
    R = 90 if vertical else 0
    RV = 90 if vertical else -90
    if vertical:
        label(cr, mx + 75 + 6, by + DK_H / 2, "ESP32-WROVER-E", 8.5, hexc("3d4148"), "heavy", rotate=R)
        label(cr, mx + 75 - 8, by + DK_H / 2, "8 MB flash · 8 MB PSRAM", 6.3, hexc("4d5158"), "bold", rotate=R)
    else:
        label(cr, mx + 75, by + DK_H / 2 - 9, "ESP32-WROVER-E", 8.5, hexc("3d4148"), "heavy")
        label(cr, mx + 75, by + DK_H / 2 + 5, "8 MB flash · 8 MB PSRAM", 6.3, hexc("4d5158"), "bold")
    # USB socket, EN and BOOT buttons
    box(cr, bx - 7, by + DK_H / 2 - 11, 22, 22, fill=hexc("c9ccd1"), stroke=hexc("6d7178"), r=2)
    label(cr, bx + 4, by + DK_H / 2, "USB", 5.5, hexc("2c2f33"), "heavy", rotate=RV)
    for (yy, name) in ((by + 54, "EN"), (by + DK_H - 54, "BOOT")):
        box(cr, bx + 24, yy - 8, 20, 16, fill=hexc("d7d9dc"), stroke=hexc("6d7178"), r=2)
        dot(cr, bx + 34, yy, 4.6, hexc("2b2b2b"))
        if vertical:
            label(cr, bx + 34, yy + (14 if name == "EN" else -14), name, 6.3, WHITE, "heavy", rotate=R)
        else:
            label(cr, bx + 56, yy, name, 6.3, WHITE, "heavy", align="left")
    # headers and silkscreen labels
    for row, names in (("top", TOP_HDR), ("bot", BOT_HDR)):
        for i, n in enumerate(names):
            x, y = dk_pin(bx, by, row, i)
            box(cr, x - 5.4, y - 5.4, 10.8, 10.8, fill=hexc("111111"), stroke=hexc("333333"), r=0.8, lw=0.6)
            dot(cr, x, y, 2.3, hexc("d4b35a"))
            ly = y + 15 if row == "top" else y - 15
            col = hi.get(n, None)
            if col:
                box(cr, x - 6.4, ly - 9, 12.8, 18, fill=col, r=2)
                tc = INK if col in (W_TX, YELLOW) else WHITE
                label(cr, x, ly, n, 5.3, tc, "heavy", rotate=RV)
                cr.save()
                setc(cr, col)
                cr.set_line_width(1.8)
                cr.new_path()
                cr.arc(x, y, 7.4, 0, 2 * math.pi)
                cr.stroke()
                cr.restore()
            else:
                label(cr, x, ly, n, 5.3, hexc("e8e8e8"), "bold", rotate=RV)
    if title:
        label(cr, bx + 70, by + DK_H / 2, "ESP32-DevKitC", 8, WHITE, "heavy", rotate=RV)


# ---------------------------------------------------------- breadboard
BB_PITCH = 12.6


class Breadboard:
    """Half-size breadboard strip: + and - rails across the top, then
    5-hole columns a-e.  Holes addressed as ('+', i), ('-', i) or (col, row)."""

    def __init__(self, x, y, cols=17):
        self.x, self.y, self.cols = x, y, cols
        self.w = cols * BB_PITCH + 22
        self.h = 112

    def hole(self, where, i):
        if where == "+":
            return (self.x + 17 + i * BB_PITCH, self.y + 13)
        if where == "-":
            return (self.x + 17 + i * BB_PITCH, self.y + 26)
        col, row = where, i
        return (self.x + 17 + col * BB_PITCH, self.y + 48 + row * BB_PITCH)

    def draw(self, cr):
        box(cr, self.x, self.y, self.w, self.h, fill=hexc("f3f1ea"), stroke=hexc("b9b4a6"), r=4)
        line(cr, [(self.x + 8, self.y + 6.5), (self.x + self.w - 8, self.y + 6.5)], RED, 1.2)
        line(cr, [(self.x + 8, self.y + 33), (self.x + self.w - 8, self.y + 33)], BLUE, 1.2)
        label(cr, self.x + 7, self.y + 13, "+", 8, RED, "heavy")
        label(cr, self.x + 7, self.y + 26, "−", 9, BLUE, "heavy")
        for i in range(self.cols):
            for w in ("+", "-"):
                hx, hy = self.hole(w, i)
                box(cr, hx - 2.4, hy - 2.4, 4.8, 4.8, fill=hexc("57544d"), r=0.6)
            for r in range(5):
                hx, hy = self.hole(i, r)
                box(cr, hx - 2.4, hy - 2.4, 4.8, 4.8, fill=hexc("57544d"), r=0.6)
            if i % 5 == 0:
                hx, hy = self.hole(i, 0)
                label(cr, hx, hy - 8.5, str(i + 1), 5, GREY, "bold")
        for r, ch in enumerate("abcde"):
            hx, hy = self.hole(0, r)
            label(cr, hx - 9.5, hy, ch, 5.5, GREY, "bold")


# ---------------------------------------------------------- Tang Nano / pads
WEST = ["5V", "GND", "76", "80", "42", "41", "56", "54", "51", "48",
        "55", "49", "86", "79", "GND", "3V3", "72", "71", "53", "52"]


def pad_strip(cr, x, y, first=31, last=40, pitch=30, wired=None, pads=None):
    """Bottom of the Coconano board under the Tang Nano's west header,
    shown as a vertical strip of solder joints (USB-C end at the top).
    Returns {pad: (x, y)}."""
    wired = wired or {}
    pads = pads or list(range(first, last + 1))
    n = len(pads)
    h = n * pitch + 42
    box(cr, x - 34, y - 34, 168, h + 14, fill=hexc("2f5fae"), stroke=hexc("1a3e7a"), r=5)
    label(cr, x + 50, y - 22, "COCONANO BOARD · BOTTOM", 6.8, WHITE, "heavy")
    label(cr, x + 50, y - 11, "↑ toward the USB-C end (pad 21)", 6.3, hexc("cfe0ff"), "bold")
    pos = {}
    for k, pad in enumerate(pads):
        py = y + 8 + k * pitch
        if pad is None:
            for d in (-5, 0, 5):
                dot(cr, x, py + d, 1.4, hexc("cfe0ff"))
            label(cr, x + 14, py, "pads not used", 6.5, hexc("cfe0ff"), "bold", align="left")
            continue
        pos[pad] = (x, py)
        cr.save()
        setc(cr, hexc("e9edf2"))
        cr.set_line_width(2.4)
        cr.new_path()
        cr.arc(x, py, 7, 0, 2 * math.pi)
        cr.stroke()
        cr.restore()
        dot(cr, x, py, 4.6, hexc("c9ccd1"))
        dot(cr, x, py, 1.8, hexc("8d9299"))
        fn = WEST[pad - 21]
        txt = fn if fn in ("GND", "3V3", "5V") else f"FPGA {fn}"
        col = hexc("cfe0ff")
        weight = "bold"
        if pad in wired:
            col, weight = WHITE, "heavy"
        label(cr, x - 14, py, f"{pad}", 7, col, "heavy", align="right")
        label(cr, x + 14, py, f"{txt}", 7, col, weight, align="left")
    return pos


# ====================================================== page furniture
def page_frame(cr, n, section):
    setc(cr, PAPER)
    cr.paint()
    # three bars, like the manuals
    for i, c in enumerate((RED, GREEN, BLUE)):
        cr.rectangle(M, 26 + i * 5, 64, 3.2)
        setc(cr, c)
        cr.fill()
    label(cr, M + 74, 32, "COCO NANO · FUJINET BUILD &amp; WIRING GUIDE", 7.5, INK, "heavy", align="left")
    label(cr, W - M, 32, esc(section), 7.5, GREY, "bold", align="right")
    line(cr, [(M, 46), (W - M, 46)], LINE, 0.8)
    line(cr, [(M, H - 34), (W - M, H - 34)], LINE, 0.8)
    label(cr, M, H - 24, "CoCo Nano", 8, INK, "heavy", align="left")
    label(cr, W / 2, H - 24, str(n), 10, RED, "heavy")
    label(cr, W - M, H - 24, "FujiNet Guide", 7.5, GREY, "bold", align="right")


def heading(cr, y, step, title):
    """Big Radio-Shack style heading; returns y after it."""
    if step:
        box(cr, M, y, 52, 26, fill=RED, r=3)
        label(cr, M + 26, y + 13, step, 11, WHITE, "heavy")
        text(cr, M + 62, y + 1, 0, esc(title), 18, INK, "heavy")
    else:
        text(cr, M, y + 1, 0, esc(title), 18, INK, "heavy")
    return y + 38


def para(cr, y, markup, x=M, w=W - 2 * M, size=9.9, gap=7):
    return y + text(cr, x, y, w, markup, size, INK, spacing=1.12) + gap


def bullets(cr, y, items, x=M, w=W - 2 * M, size=9.6, gap=3.5, mark="■", mcol=RED):
    for it in items:
        box(cr, x + 2, y + 4.5, 5, 5, fill=mcol, r=0.5)
        y += text(cr, x + 14, y, w - 14, it, size, INK, spacing=1.1) + gap
    return y + 4


def numbered(cr, y, items, x=M, w=W - 2 * M, size=9.6, gap=4):
    for i, it in enumerate(items, 1):
        dot(cr, x + 7, y + 7, 7, BLUE)
        label(cr, x + 7, y + 7, str(i), 7.5, WHITE, "heavy")
        y += max(15, text(cr, x + 20, y, w - 20, it, size, INK, spacing=1.1)) + gap
    return y + 4


def callout(cr, y, kind, markup, x=M, w=W - 2 * M):
    col = {"NOTE": BLUE, "CAUTION": RED, "TIP": GREEN, "NOT YET TESTED": ORANGE}[kind]
    h = text(cr, 0, 0, w - 86, markup, 9.2, INK, measure=True, spacing=1.1) + 16
    h = max(h, 30)
    box(cr, x, y, w, h, fill=CREAM, stroke=col, r=3, lw=1.4)
    box(cr, x, y, 72, h, fill=col, r=3)
    cr.rectangle(x + 68, y, 4, h)
    setc(cr, col)
    cr.fill()
    text(cr, x + 4, y + h / 2 - 7, 64, kind, 7.6, WHITE, "heavy", align="center")
    text(cr, x + 80, y + 8, w - 86, markup, 9.2, INK, spacing=1.1)
    return y + h + 10


def code(cr, y, lines, x=M, w=W - 2 * M, size=8.6):
    lh = size * 1.45
    h = len(lines) * lh + 14
    box(cr, x, y, w, h, fill=hexc("1f2a22"), r=3)
    for i, ln in enumerate(lines):
        if ln.startswith("#"):
            col = hexc("8fb39a")
        else:
            col = hexc("7dff86")
        text(cr, x + 10, y + 7 + i * lh, 0, esc(ln), size, col, "medium", family="Fira Mono")
    return y + h + 10


def table(cr, y, cols, rows, x=M, size=8.6, head=True, swatch=None, rowh=None):
    """cols: list of (title, width).  swatch: {row index: colour} draws a wire
    colour chip in the first column."""
    swatch = swatch or {}
    widths = [c[1] for c in cols]
    tw = sum(widths)
    yy = y
    if head:
        box(cr, x, yy, tw, 17, fill=INK, r=2)
        cx = x
        for t, w_ in cols:
            text(cr, cx + 6, yy + 3.5, w_ - 10, esc(t).upper(), 7, WHITE, "heavy")
            cx += w_
        yy += 17
    for ri, r in enumerate(rows):
        hs = [text(cr, 0, 0, w_ - 12 - (16 if ci == 0 and ri in swatch else 0), c, size,
                   measure=True, spacing=1.05) for ci, (c, w_) in enumerate(zip(r, widths))]
        h = max(hs) + 8 if rowh is None else rowh
        if ri % 2 == 0:
            cr.rectangle(x, yy, tw, h)
            setc(cr, CREAM)
            cr.fill()
        cx = x
        for ci, (c, w_) in enumerate(zip(r, widths)):
            off = 0
            if ci == 0 and ri in swatch:
                box(cr, cx + 6, yy + h / 2 - 4, 12, 8, fill=swatch[ri], stroke=darker(swatch[ri]), r=1.5, lw=0.7)
                off = 16
            text(cr, cx + 6 + off, yy + 4, w_ - 12 - off, c, size, INK, spacing=1.05)
            cx += w_
        line(cr, [(x, yy + h), (x + tw, yy + h)], LINE, 0.6)
        yy += h
    return yy + 10


def fig_caption(cr, y, n, s, x=M, w=W - 2 * M):
    return y + text(cr, x, y, w, f"<b>Figure {n}.</b> {s}", 8.3, GREY, spacing=1.05) + 10


# ======================================================== the big pictures
def resistor_scene(cr, ox, oy, mode, show_labels=True):
    """Breadboard with the two 10k speed resistors above the DevKitC, and the
    four jumpers that feed it (3V3, GND, SVP, SVN).  mode: 'coco2' | 'coco3'.
    Returns (devkit x, devkit y) so callers can add more wires."""
    bb = Breadboard(ox + 120, oy, cols=13)
    bb.draw(cr)
    bx, by = ox, oy + 168
    devkitc(cr, bx, by, hi={"3V3": W_3V3, "SVP": W_SVP, "SVN": W_SVN, "GND": W_GND,
                            "IO21": W_TX, "IO33": W_RX})
    # resistor columns on the breadboard
    c_svp, c_svn = 6, 10
    up_rail_svp = "+" if mode == "coco2" else "-"
    up_rail_svn = "-" if mode == "coco2" else "+"
    # resistors: from rail hole above the column to hole a of the column
    resistor(cr, *bb.hole(up_rail_svp, c_svp - 1), *bb.hole(c_svp, 0))
    resistor(cr, *bb.hole(up_rail_svn, c_svn + 1), *bb.hole(c_svn, 0))
    # jumpers from DevKitC pins up into the breadboard (hole e of the column)
    p3v3 = dk_pin(bx, by, "top", 18)
    pgnd = dk_pin(bx, by, "top", 5)
    psvp = dk_pin(bx, by, "top", 16)
    psvn = dk_pin(bx, by, "top", 15)
    hsvp = bb.hole(c_svp, 4)
    hsvn = bb.hole(c_svn, 4)
    h3 = bb.hole("+", 12)
    hg = bb.hole("-", 1)
    jumper(cr, [psvn, (psvn[0], psvn[1] - 34), (hsvn[0], hsvn[1] + 26), hsvn], W_SVN, ang_a=90, ang_b=-90)
    jumper(cr, [psvp, (psvp[0] - 4, psvp[1] - 40), (hsvp[0] + 10, hsvp[1] + 30), hsvp], W_SVP, ang_a=90, ang_b=-90)
    jumper(cr, [p3v3, (p3v3[0] + 22, p3v3[1] - 50), (h3[0] + 30, h3[1] + 8), (h3[0] + 14, h3[1] - 8), h3],
           W_3V3, ang_a=90, ang_b=-90)
    jumper(cr, [pgnd, (pgnd[0] - 6, pgnd[1] - 46), (hg[0] - 40, hg[1] + 50), (hg[0] - 30, hg[1] - 10), hg],
           W_GND, ang_a=90, ang_b=-90)
    if show_labels:
        def tag(x, y, s, col, align="left"):
            label(cr, x, y, s, 7.2, col, "heavy", align=align)
        r1 = bb.hole(c_svp, 0)
        r2 = bb.hole(c_svn, 0)
        tag(r1[0] - 12, r1[1] - 22, "R1 10k", INK, "right")
        tag(r2[0] + 12, r2[1] - 22, "R2 10k", INK, "left")
        s1 = "SVP → 3V3 (high)" if mode == "coco2" else "SVP → GND (low)"
        s2 = "SVN → GND (low)" if mode == "coco2" else "SVN → 3V3 (high)"
        tag(bb.x - 8, bb.y + bb.h - 16, s1, W_SVP, "right")
        tag(bb.x + bb.w + 8, bb.y + bb.h - 16, s2, W_SVN, "left")
    return bx, by, bb


def full_wiring(cr, ox, oy, mode="coco3"):
    bx, by, bb = resistor_scene(cr, ox, oy, mode, show_labels=False)
    pads = pad_strip(cr, ox + 400, oy + 40, pads=[21, 22, None, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40],
                     pitch=24, wired={21: 1, 35: 1, 37: 1, 38: 1})
    p21 = dk_pin(bx, by, "bot", 13)   # IO21
    pg = dk_pin(bx, by, "bot", 12)    # GND
    p33 = dk_pin(bx, by, "top", 11)   # IO33
    jumper(cr, [p21, (p21[0] + 4, p21[1] + 40), (p21[0] + 120, p21[1] + 46), (pads[37][0] - 40, pads[37][1] + 18), pads[37]],
           W_TX, ang_a=-90, end_b="solder")
    jumper(cr, [pg, (pg[0] - 4, pg[1] + 52), (pg[0] + 150, pg[1] + 50), (pads[35][0] - 56, pads[35][1] + 30), pads[35]],
           W_GND, ang_a=-90, end_b="solder")
    jumper(cr, [p33, (p33[0] - 2, p33[1] - 22), (p33[0] + 110, p33[1] - 30), (pads[38][0] - 70, pads[38][1] - 40), pads[38]],
           W_RX, ang_a=90, end_b="solder")
    # 5 V from the Nano (pad 21) instead of a USB charger
    p5 = dk_pin(bx, by, "top", 0)
    jumper(cr, [p5, (p5[0] - 6, p5[1] - 60), (p5[0] + 20, oy - 16), (pads[21][0] - 120, oy - 20),
                (pads[21][0] - 30, pads[21][1] - 6), pads[21]], W_5V, end_b="solder")
    ux, uy = bx - 7, by + DK_H / 2
    label(cr, ux - 4, uy + 22, "USB: leave", 6.6, RED, "heavy", align="right")
    label(cr, ux - 4, uy + 31, "unplugged", 6.6, RED, "heavy", align="right")
    # wire tags along the route
    def tag(x, y, s, col):
        w_ = label(cr, 0, -1000, s, 7, INK, "heavy")
        box(cr, x - w_ / 2 - 5, y - 7.5, w_ + 10, 15, fill=WHITE, stroke=col, r=7, lw=1.6)
        label(cr, x, y, s, 7, INK, "heavy")
    tag(ox + 300, by + DK_H + 47, "IO21 → pad 37", W_TX)
    tag(ox + 278, by + DK_H + 69, "GND → pad 35", W_GND)
    tag(ox + 318, by - 25, "pad 38 → IO33", W_RX)
    tag(ox + 250, oy - 18, "pad 21 (5V) → DevKitC 5V", W_5V)
    return pads


def overview(cr, x, y, w):
    """Block diagram: keyboard, Pico, Tang Nano, DevKitC, WiFi."""
    def blk(bx, by, bw, bh, title, sub, col):
        box(cr, bx, by, bw, bh, fill=WHITE, stroke=col, r=5, lw=1.8)
        cr.rectangle(bx, by, bw, 5)
        setc(cr, col)
        cr.fill()
        label(cr, bx + bw / 2, by + 19, title, 9, INK, "heavy")
        text(cr, bx + 6, by + 29, bw - 12, sub, 7.2, GREY, "bold", align="center", spacing=1.0)
    # CoCo Nano board enclosure
    box(cr, x + 98, y, 212, 170, fill=hexc("eef3ea"), stroke=GREEN, r=8, lw=1.2)
    label(cr, x + 204, y + 12, "COCONANO REV 6 BOARD", 7.5, GREEN, "heavy")
    blk(x + 110, y + 26, 72, 54, "Pico", "keyboard\n(unchanged)", BLUE)
    blk(x + 212, y + 26, 86, 130, "Tang Nano 20K", "the CoCo 2 or 3\nin the FPGA\n\nPIA1 PA1 out\nPIA1 PB0 in", RED)
    blk(x, y + 26, 78, 54, "USB keyboard", "", GREY)
    arrow(cr, x + 78, y + 53, x + 110, y + 53, INK)
    arrow(cr, x + 182, y + 53, x + 212, y + 53, INK)
    label(cr, x + 197, y + 45, "pin 31", 6, GREY, "bold")
    dx = x + 400
    dw = w - 400
    blk(dx, y + 70, dw, 86, "ESP32-DevKitC", "FujiNet firmware\nfujinet-coco-devkitc", ORANGE)
    yy1, yy2, yy3, yy4 = y + 84, y + 104, y + 124, y + 144
    jumper(cr, [(dx, yy1), (x + 298, yy1)], W_TX, lw=2.6, end_a=None, end_b=None)
    arrow(cr, x + 312, yy1, x + 299, yy1, darker(W_TX, 0.8), 0.1, 7)
    jumper(cr, [(x + 298, yy2), (dx, yy2)], W_RX, lw=2.6, end_a=None, end_b=None)
    arrow(cr, dx - 13, yy2, dx, yy2, W_RX, 0.1, 7)
    jumper(cr, [(dx, yy3), (x + 298, yy3)], W_GND, lw=2.6, end_a=None, end_b=None)
    mid = (x + 298 + dx) / 2
    label(cr, mid, yy1 - 7, "IO21 → pad 37 (pin 72)", 6.4, INK, "heavy")
    label(cr, mid, yy2 - 7, "pad 38 (pin 71) → IO33", 6.4, INK, "heavy")
    label(cr, mid, yy3 - 7, "GND — pad 35", 6.4, INK, "heavy")
    jumper(cr, [(x + 298, yy4), (dx, yy4)], W_5V, lw=2.6, end_a=None, end_b=None)
    arrow(cr, dx - 13, yy4, dx, yy4, W_5V, 0.1, 7)
    label(cr, mid, yy4 - 7, "pad 21 (5V) → DevKitC 5V", 6.4, INK, "heavy")
    cx, cy = dx + dw / 2, y + 40
    for r in (8, 15, 22):
        cr.save()
        setc(cr, ORANGE)
        cr.set_line_width(2)
        cr.new_path()
        cr.arc(cx, cy + 12, r, math.radians(220), math.radians(320))
        cr.stroke()
        cr.restore()
    label(cr, cx, cy - 20, "WiFi → TNFS servers", 7, INK, "heavy")


def nano_header(cr, x, y, w):
    """Tang Nano 20K, top view, west header highlighted."""
    h = 120
    box(cr, x, y, w, h, fill=hexc("1d3a2b"), stroke=hexc("0c1c13"), r=8, lw=1.4)
    box(cr, x - 12, y + h / 2 - 16, 26, 32, fill=hexc("c9cdd3"), stroke=hexc("6d7178"), r=4)
    label(cr, x + 1, y + h / 2, "USB-C", 6, INK, "heavy", rotate=-90)
    box(cr, x + w - 20, y + h / 2 - 24, 30, 48, fill=hexc("c9cdd3"), stroke=hexc("6d7178"), r=3)
    label(cr, x + w - 5, y + h / 2, "HDMI", 6, INK, "heavy", rotate=-90)
    label(cr, x + w / 2, y + h / 2 - 6, "TANG NANO 20K — TOP VIEW", 11, WHITE, "heavy")
    label(cr, x + w / 2, y + h / 2 + 10, "positions counted from the USB-C end", 7.5, hexc("a9c7b1"), "bold")
    pitch = (w - 70) / 19
    special = {35: (W_GND, "GND"), 36: (RED, "3V3"), 37: (W_TX, "72"), 38: (W_RX, "71")}
    for i in range(20):
        px = x + 40 + i * pitch
        # west header (top)
        pad = 21 + i
        fn = WEST[i]
        col = special.get(pad, (None,))[0]
        box(cr, px - 5, y + 9, 10, 10, fill=hexc("ffd24a") if i == 0 else hexc("b99a45"), stroke=hexc("6b5720"), r=0.5)
        label(cr, px, y + 26, str(i + 1), 5.6, hexc("a9c7b1"), "bold")
        if col:
            box(cr, px - 12, y - 24, 24, 18, fill=col, r=3)
            label(cr, px, y - 15, fn, 7.4, INK if col == W_TX else WHITE, "heavy")
            label(cr, px, y - 32, f"{pad}", 6.6, INK, "heavy")
        else:
            label(cr, px, y - 15, fn, 7, hexc("6f6a60"), "bold")
        # east header (bottom)
        box(cr, px - 5, y + h - 19, 10, 10, fill=hexc("b99a45"), stroke=hexc("6b5720"), r=0.5)
    label(cr, x + 12, y - 15, "WEST", 6.5, GREY, "heavy", align="right")
    label(cr, x + 12, y - 32, "pad", 6.5, GREY, "heavy", align="right")
    label(cr, x + 12, y + h + 10, "EAST header (pads 1–20) — not used", 6.5, GREY, "bold", align="left")


def meter_check(cr, x, y):
    """A multimeter probing pad 35 (0 ohm to USB-C shell) and pad 36 (3.3 V)."""
    box(cr, x, y, 90, 130, fill=hexc("f2c21b"), stroke=hexc("8e6f05"), r=10, lw=1.4)
    box(cr, x + 10, y + 12, 70, 34, fill=hexc("b8c4a4"), stroke=hexc("4d5a3c"), r=3)
    label(cr, x + 45, y + 29, "3.30 V", 14, INK, "heavy", family="Fira Mono")
    dot(cr, x + 45, y + 78, 17, hexc("2a2a2a"))
    line(cr, [(x + 45, y + 78), (x + 45, y + 64)], WHITE, 2)
    dot(cr, x + 28, y + 114, 5, RED)
    dot(cr, x + 62, y + 114, 5, INK)


# ============================================================== pages
def p_cover(cr):
    setc(cr, PAPER)
    cr.paint()
    cr.rectangle(0, 0, W, 64)
    setc(cr, INK)
    cr.fill()
    label(cr, M, 32, "WIRING GUIDE", 10, WHITE, "heavy", align="left")
    label(cr, W - M, 32, "for REV 6 and REV 7 boards", 10, hexc("f2c21b"), "heavy", align="right")
    for i, c in enumerate((RED, GREEN, BLUE)):
        cr.rectangle(M, 100 + i * 9, 120, 5.5)
        setc(cr, c)
        cr.fill()
    text(cr, M, 136, 0, "FujiNet <span foreground='#d8262e'>for the CoCo Nano</span>", 34, INK, "heavy")
    text(cr, M, 182, W - 2 * M,
         "How to build the FujiNet on an ESP32-DevKitC and wire it to the Coconano board with "
         "jumper wires and two resistors — every connection drawn out.", 13, INK, "medium", spacing=1.1)
    # rainbow stripe
    for i, c in enumerate((RED, ORANGE, YELLOW, GREEN, BLUE)):
        cr.rectangle(0, 250 + i * 6, W, 6)
        setc(cr, c)
        cr.fill()
    # board render + wiring thumbnail
    img = cairo.ImageSurface.create_from_png(RENDER)
    cr.save()
    rrect(cr, M, 300, 250, 192, 6)
    cr.clip()
    s = 250 / img.get_width()
    cr.translate(M, 300 - 0)
    cr.scale(s, s)
    cr.set_source_surface(img, 0, 0)
    cr.paint()
    cr.restore()
    label(cr, M + 125, 500, "The REV 7 board, FujiNet plugged in", 7.5, GREY, "bold")
    cr.save()
    cr.translate(M + 268, 300)
    cr.scale(0.46, 0.46)
    full_wiring(cr, 30, 10, "coco3")
    cr.restore()
    label(cr, M + 400, 500, "…or wired to a REV 6 board", 7.5, GREY, "bold")
    y = 516
    y = text(cr, M, y, W - 2 * M, "<b>Inside</b>", 11, INK) + y + 4
    items = [
        ("1", "Parts and tools", "3"),
        ("2", "Check and flash the ESP32", "4"),
        ("3", "The speed resistors", "5"),
        ("4", "Find the pads on the Coconano board", "6"),
        ("4b", "Or: solder on top of the Tang Nano (every pin shown)", "7"),
        ("5", "Top view: the Nano and the FujiNet side by side", "9"),
        ("5", "Jumper-wire everything together (breadboard view)", "10"),
        ("6", "Load the FPGA edition and FujiDOS, first start", "11"),
        ("–", "Powering the FujiNet from the Nano", "12"),
        ("7", "Bench checks and troubleshooting", "13"),
        ("R7", "REV 7 board: the FujiNet plugs straight in", "14"),
    ]
    for st, t, pg in items:
        box(cr, M, y, 22, 15, fill=RED, r=2)
        label(cr, M + 11, y + 7.5, st, 7.5, WHITE, "heavy")
        text(cr, M + 28, y + 1, 400, esc(t), 10, INK, "bold")
        line(cr, [(M + 330, y + 11), (W - M - 20, y + 11)], LINE, 0.8, dash=[1, 2])
        label(cr, W - M, y + 7.5, pg, 10, RED, "heavy", align="right")
        y += 16.5
    callout(cr, 722,
            "NOTE",
            "<b>Bench-proved 2026-12-10</b> on the CoCo 2 edition: FujiDOS boots from the FujiNet at 57,600 "
            "baud, with the FPGA inverting both lines, on a REV 6 board wired by hand. Not yet proved: the "
            "CoCo 3 edition at 115,200, and a built REV 7 board (ordered).")


def p_overview(cr):
    page_frame(cr, 2, "How it fits together")
    y = heading(cr, 62, "", "How it fits together")
    y = para(cr, y,
             "A FujiNet talks to a real CoCo through its <b>serial port, the bit-banger</b>. Here an "
             "<b>ESP32-DevKitC</b> running FujiNet's own CoCo firmware does exactly that, wired to two spare "
             "pins of the Tang Nano 20K. Inside the FPGA those pins are PIA1 <b>PA1</b> (CoCo sends) and "
             "PIA1 <b>PB0</b> (CoCo receives). The Pico keeps doing the keyboard as before.")
    overview(cr, M, y + 30, W - 2 * M)
    y = fig_caption(cr, y + 222, 1, "The whole system. Four wires join the two boards: "
                    "TX (yellow), RX (blue), ground (black) and 5 V power from the Nano (green).")
    y = para(cr, y, "<b>What you get:</b> DriveWire disks from TNFS servers on the network and from the "
             "FujiNet's own storage, FujiNet's network device, clock and printer, and WiFi — all set up from "
             "FujiNet's CONFIG program on the CoCo.")
    y = heading(cr, y + 4, "", "The colour code used in every picture")
    rows = [
        ("<b>Yellow</b>", "DevKitC <b>IO21</b> (TX) → Coconano <b>pad 37</b>, FPGA pin 72", "FujiNet → CoCo (PB0)"),
        ("<b>Blue</b>", "Coconano <b>pad 38</b>, FPGA pin 71 → DevKitC <b>IO33</b> (RX)", "CoCo (PA1) → FujiNet"),
        ("<b>Black</b>", "DevKitC <b>GND</b> → Coconano <b>pad 35</b>; and GND → breadboard − rail", "shared ground"),
        ("<b>Green</b>", "Coconano <b>pad 21</b> (5V) → DevKitC <b>5V</b>", "powers the FujiNet"),
        ("<b>Red</b>", "DevKitC <b>3V3</b> → breadboard + rail", "pull-up supply"),
        ("<b>Orange</b>", "DevKitC <b>SVP</b> (GPIO 36) → resistor R1", "speed select A14"),
        ("<b>Violet</b>", "DevKitC <b>SVN</b> (GPIO 39) → resistor R2", "speed select A15"),
    ]
    y = table(cr, y, [("Wire", 92), ("From → to", 300), ("Job", 132)], rows,
              swatch={0: W_TX, 1: W_RX, 2: W_GND, 3: W_5V, 4: W_3V3, 5: W_SVP, 6: W_SVN})
    callout(cr, y, "TIP", "Any colours work electrically, but using the same ones as this guide makes it easy "
            "to check your wiring against the pictures.")


def p_parts(cr):
    page_frame(cr, 3, "Step 1 · Parts and tools")
    y = heading(cr, 62, "1", "Parts and tools")
    rows = [
        ("1", "<b>ESP32-DevKitC-VE</b> (WROVER-E module, 8 MB flash, 8 MB PSRAM)",
         "the FujiNet. The <tt>fujinet-coco-devkitc</tt> build is made for this exact board"),
        ("2", "<b>10 kΩ resistors</b>, ¼ W (brown-black-orange-gold)", "R1, R2: the speed select"),
        ("1", "1 kΩ resistor + SPDT switch or 3-pin jumper", "<i>optional</i>: switch CoCo 2 / CoCo 3"),
        ("1", "Small solderless breadboard (with + and − rails)", "holds the resistors"),
        ("4", "<b>Female–male Dupont jumpers</b> (~10 cm)", "DevKitC pins → breadboard: 3V3, GND, SVP, SVN"),
        ("4", "<b>Female jumpers</b>, one end cut and tinned (&lt; 20 cm)", "DevKitC 5V, GND, IO21, IO33 → pads 21, 35, 37, 38"),
        ("1", "Micro-USB cable", "for flashing only — the DevKitC runs on the Nano's 5 V"),
        ("1", "5 V USB-C supply, <b>2 A or more</b>", "for the Tang Nano, which now powers the FujiNet too"),
        ("1", "Your built Coconano REV 6 board", "with the Tang Nano 20K and Pico fitted (REV 7: see page 14)"),
    ]
    y = table(cr, y, [("Qty", 36), ("Part", 250), ("Used for", 238)], rows)
    y = heading(cr, y + 4, "", "Tools")
    y = bullets(cr, y, [
        "Soldering iron, thin solder, flux; wire strippers; side cutters",
        "Multimeter (to find the pads and to check the resistor levels)",
        "A PC with Git and Python for flashing (PlatformIO is installed by FujiNet's <tt>build.sh</tt>)",
        "The Gowin tools for the FPGA build (as for the standard edition)",
        "FujiDOS serial ROMs from <tt>RichStephens/fujidos-coco</tt> (yours to supply, not in this repo)",
    ])
    # a picture of the parts
    y += 6
    cr.save()
    cr.translate(M + 8, y + 18)
    cr.scale(0.62, 0.62)
    devkitc(cr, 0, 0)
    cr.restore()
    label(cr, M + 98, y + 8, "ESP32-DevKitC-VE", 7.5, GREY, "bold")
    # resistors
    for k in range(2):
        resistor(cr, M + 225, y + 40 + k * 26, M + 300, y + 40 + k * 26)
    label(cr, M + 262, y + 8, "2 × 10 kΩ", 7.5, GREY, "bold")
    # jumpers
    cols = (W_3V3, W_GND, W_SVP, W_SVN)
    for k, c in enumerate(cols):
        jumper(cr, [(M + 330, y + 30 + k * 13), (M + 380, y + 22 + k * 13), (M + 420, y + 34 + k * 13)], c, lw=2.8,
               end_a="dupont", end_b="dupont", ang_a=180, ang_b=0)
    for k, c in enumerate((W_TX, W_RX, W_GND, W_5V)):
        jumper(cr, [(M + 330, y + 90 + k * 13), (M + 380, y + 84 + k * 13), (M + 420, y + 92 + k * 13)], c, lw=2.8,
               end_a="dupont", end_b="solder", ang_a=180)
    label(cr, M + 375, y + 8, "Dupont jumpers", 7.5, GREY, "bold")
    label(cr, M + 375, y + 145, "4 with one end tinned", 7, GREY, "bold")
    bb = Breadboard(M + 446, y + 22, cols=5)
    bb.draw(cr)
    label(cr, M + 446 + bb.w / 2, y + 8, "breadboard", 7.5, GREY, "bold")
    y += 150
    fig_caption(cr, y, 2, "The parts. Four ordinary female–male jumpers go to the breadboard; the four "
                "that go to the Coconano board have one end cut, stripped and tinned so they can be soldered.")


def p_flash(cr):
    page_frame(cr, 4, "Step 2 · Check and flash the ESP32")
    y = heading(cr, 62, "2", "Check and flash the ESP32")
    y = para(cr, y, "Do this with the DevKitC <b>on its own</b>, plugged into the PC by USB and "
             "<b>not wired to the Coconano board</b>.")
    devkitc(cr, M + 112, y + 24, hi={"3V3": W_3V3, "SVP": W_SVP, "SVN": W_SVN, "GND": W_GND,
                                     "IO21": W_TX, "IO33": W_RX, "5V": GREY})
    bx, by = M + 112, y + 24
    # callouts
    arrow(cr, M + 60, by + 30, bx + 22, by + 54, RED)
    text(cr, M - 4, by - 6, 70, "<b>EN</b> = reset. Press after changing resistors.", 7.4, INK, spacing=1.0)
    arrow(cr, M + 60, by + DK_H - 14, bx + 22, by + DK_H - 54, RED)
    text(cr, M - 4, by + DK_H - 4, 70, "<b>BOOT</b>: hold if an upload won't start", 7.4, INK, spacing=1.0)
    arrow(cr, M + 60, by + DK_H / 2, bx - 9, by + DK_H / 2, RED)
    text(cr, M - 4, by + DK_H / 2 - 22, 68, "<b>USB</b> to the PC", 7.4, INK, spacing=1.0)
    y = by + DK_H + 14
    y = fig_caption(cr, y, 3, "ESP32-DevKitC, USB to the left, antenna to the right. The coloured pins are the "
                    "ones this guide uses. Silkscreen labels can differ slightly between board makers "
                    "(SVP/SVN may read VP/VN) — always go by what is printed on your board.")
    y = text(cr, M, y, 0, "<b>Check what firmware it already has</b>", 11, INK) + y + 4
    y = numbered(cr, y, [
        "Open a serial terminal on its port at <b>460,800 baud</b>, 8N1 (Linux <tt>/dev/ttyUSB0</tt>, Windows a "
        "CP210x COM port, Mac <tt>/dev/tty.usbserial-…</tt>) — or <tt>pio device monitor -b 460800</tt>.",
        "Press <b>EN</b>. Look for <tt>FujiNet &lt;version&gt; Started</tt> and the DriveWire speed line. "
        "<tt>FORCE_UART_BAUD set to 1000000</tt> or <tt>921600</tt> means a <b>cartridge build — reflash it</b>. "
        "Nothing readable: try 115,200; if that shows text, it is not a FujiNet debug build — reflash.",
    ])
    y = text(cr, M, y, 0, "<b>Flash FujiNet's DevKitC build</b>", 11, INK) + y + 4
    y = code(cr, y, [
        "git clone https://github.com/FujiNetWIFI/fujinet-firmware",
        "cd fujinet-firmware",
        "./build.sh -s fujinet-coco-devkitc",
        "# edit platformio.local.ini, in [env]:  upload_port = /dev/ttyUSB0",
        "#                                       monitor_port = /dev/ttyUSB0",
        "./build.sh -cbuf      # clean, build, upload firmware (-u) AND web UI (-f)",
        "./build.sh -m         # serial monitor, to watch it start",
    ])
    callout(cr, y, "CAUTION",
            "Do not use the <tt>fujinet-coco-becker</tt> or <tt>fujinet-coco-devkitc-centipede</tt> builds, and "
            "replace any DevKitC build from before 18 Oct 2026 (GPIO 14 reset bug, FujiNet #2034). Write down "
            "the commit you flashed: <tt>git log -1 --oneline</tt>.")


def p_resistors(cr):
    page_frame(cr, 5, "Step 3 · The speed resistors")
    y = heading(cr, 62, "3", "The speed resistors")
    y = para(cr, y,
             "At boot FujiNet reads <b>SVP (GPIO 36)</b> and <b>SVN (GPIO 39)</b> to pick its serial speed. "
             "These pins are input-only and have <b>no internal pull-up or pull-down</b>, so <b>both</b> need a "
             "10 kΩ resistor: one to 3V3 (reads high), the other to GND (reads low). Use the "
             "<b>DevKitC's own 3V3 pin</b>, never the Tang Nano's.")
    # two scenes, clipped to the resistor area
    for k, (mode, title, sub) in enumerate((("coco2", "CoCo 2 core · 57,600 baud", "SVP high · SVN low"),
                                            ("coco3", "CoCo 3 core · 115,200 baud", "SVP low · SVN high"))):
        x0 = M + k * 266
        box(cr, x0, y, 258, 300, fill=WHITE, stroke=LINE, r=5)
        cr.rectangle(x0, y, 258, 22)
        setc(cr, (GREEN, BLUE)[k])
        cr.fill()
        label(cr, x0 + 129, y + 11, title, 9, WHITE, "heavy")
        label(cr, x0 + 129, y + 32, sub, 8, INK, "heavy")
        cr.save()
        rrect(cr, x0 + 2, y + 40, 254, 258, 4)
        cr.clip()
        cr.translate(x0 - 125, y + 52)
        cr.scale(0.97, 0.97)
        resistor_scene(cr, 0, 0, mode, show_labels=False)
        cr.restore()
        # labels in page space
        lab = [("R1 → " + ("+ rail (3V3)" if mode == "coco2" else "− rail (GND)"), W_SVP),
               ("R2 → " + ("− rail (GND)" if mode == "coco2" else "+ rail (3V3)"), W_SVN)]
        box(cr, x0 + 4, y + 260, 150, 34, fill=WHITE, stroke=LINE, r=3)
        for j, (s, c) in enumerate(lab):
            box(cr, x0 + 8, y + 270 - j * 0 + j * 14 - 6, 10, 8, fill=c, r=1.5)
            label(cr, x0 + 22, y + 268 + j * 14, s, 7.4, INK, "heavy", align="left")
    y += 308
    y = fig_caption(cr, y, 4, "The breadboard sits above the DevKitC. Orange (SVP) and violet (SVN) jumpers each "
                    "run to their own breadboard column; R1 and R2 bridge from those columns to the + rail (fed "
                    "by the red 3V3 jumper) or the − rail (fed by the black GND jumper). The only difference "
                    "between the two pictures is which rail each resistor goes to.")
    rows = [
        ("<b>CoCo 2 core</b>", "3V3 —[10k]— SVP", "GND —[10k]— SVN", "57,600"),
        ("<b>CoCo 3 core</b>", "GND —[10k]— SVP", "3V3 —[10k]— SVN", "115,200"),
    ]
    y = table(cr, y, [("Core", 110), ("R1 (SVP / GPIO 36)", 145), ("R2 (SVN / GPIO 39)", 145), ("Baud", 124)], rows)
    y = callout(cr, y, "CAUTION",
                "Leaving the \"low\" pin unconnected is the easy mistake: it floats, may work on the bench, and "
                "then picks the wrong speed another day. <b>Both</b> pins always get a resistor.")
    # switch option schematic
    text(cr, M, y, 300, "<b>Option: switch between CoCo 2 and CoCo 3</b>", 10, INK)
    sy = y + 20
    text(cr, M, sy, 250, "Keep a 10 kΩ pull-down on <b>both</b> pins, and add one <b>1 kΩ</b> from 3V3 to a "
         "single-pole switch that feeds either SVP or SVN. The selected pin sits at ≈3.0 V (above the 2.5 V "
         "the ESP32 needs). FujiNet reads the pins only at boot: press <b>EN</b> after switching.",
         8.8, INK, spacing=1.08)
    sx = M + 300
    line(cr, [(sx, sy + 12), (sx + 20, sy + 12)], RED, 1.6)
    label(cr, sx - 4, sy + 12, "3V3", 7.5, RED, "heavy", align="right")
    resistor(cr, sx + 20, sy + 12, sx + 66, sy + 12, bands=("964b00", "111111", "d8262e", "c9a227"))
    label(cr, sx + 43, sy + 1, "1k", 7, INK, "heavy")
    line(cr, [(sx + 66, sy + 12), (sx + 84, sy + 12)], INK, 1.4)
    dot(cr, sx + 84, sy + 12, 2.6, INK)
    line(cr, [(sx + 84, sy + 12), (sx + 108, sy + 3)], INK, 1.8)
    label(cr, sx + 92, sy + 26, "switch", 6.5, GREY, "bold")
    gy = sy + 82
    for k, (nm, c) in enumerate((("SVP · CoCo 2", W_SVP), ("SVN · CoCo 3", W_SVN))):
        ty = sy + 2 + k * 22
        cr.new_path()
        setc(cr, INK)
        cr.set_line_width(1.2)
        cr.arc(sx + 110, ty, 2.6, 0, 2 * math.pi)
        cr.stroke()
        tx = sx + 135 + k * 26
        line(cr, [(sx + 113, ty), (sx + 205, ty)], c, 1.8)
        dot(cr, tx, ty, 2.2, c)
        resistor(cr, tx, ty, tx, gy)
        label(cr, sx + 209, ty, nm, 7, c, "heavy", align="left")
    line(cr, [(sx + 125, gy), (sx + 171, gy)], INK, 1.6)
    line(cr, [(sx + 131, gy + 4), (sx + 165, gy + 4)], INK, 1.3)
    line(cr, [(sx + 138, gy + 8), (sx + 158, gy + 8)], INK, 1.0)
    label(cr, sx + 180, gy + 2, "GND · 10k pull-down on each", 6.8, GREY, "bold", align="left")


def p_pads(cr):
    page_frame(cr, 6, "Step 4 · Find the pads")
    y = heading(cr, 62, "4", "Find the pads on the Coconano board")
    y = para(cr, y,
             "The two free FPGA pins are <b>71 and 72</b>, on Tang Nano header <b>pads 38 and 37</b>, next to "
             "<b>3V3 (pad 36)</b> and <b>GND (pad 35)</b>. All four are on the <b>west header</b> — the one whose "
             "first position at the USB-C end is <b>5V</b>, with GND beside it.")
    nano_header(cr, M + 20, y + 44, W - 2 * M - 40)
    y += 184
    y = fig_caption(cr, y, 5, "Tang Nano 20K seen from the top. Count from the USB-C end: positions 15 to 18 of "
                    "the west header are pads 35 (GND), 36 (3V3 — leave alone), 37 (FPGA pin 72) and 38 "
                    "(FPGA pin 71).")
    rows = [
        ("15th", "<b>35</b>", "<b>GND</b>", "DevKitC GND (black)"),
        ("16th", "36", "3V3", "<b>leave alone</b>"),
        ("17th", "<b>37</b>", "<b>FPGA pin 72</b> → PIA1 PB0", "from DevKitC IO21 TX (yellow)"),
        ("18th", "<b>38</b>", "<b>FPGA pin 71</b> ← PIA1 PA1", "to DevKitC IO33 RX (blue)"),
    ]
    y = table(cr, y, [("Position", 70), ("Pad", 50), ("What it is", 200), ("Wire", 204)], rows,
              swatch={0: W_GND, 2: W_TX, 3: W_RX})
    # bottom-of-board + meter picture
    y0 = y
    pads = pad_strip(cr, M + 46, y0 + 40, 33, 39, 25, wired={35: 1, 37: 1, 38: 1})
    meter_check(cr, M + 228, y0 + 30)
    mx, my = M + 228, y0 + 30
    jumper(cr, [(mx + 28, my + 114), (mx + 10, my + 150), (pads[36][0] + 60, pads[36][1] + 30), pads[36]], RED,
           lw=2.4, end_a=None, end_b=None)
    jumper(cr, [(mx + 62, my + 114), (mx + 70, my + 160), (mx - 30, my + 180)], W_GND, lw=2.4, end_a=None, end_b=None)
    label(cr, mx + 45, my + 196, "black probe → USB-C shell (GND)", 7, INK, "bold")
    text(cr, M + 340, y0 + 30, W - 2 * M - 340, "<b>Before soldering, check with a meter</b> (Tang Nano powered):\n"
         "– <b>pad 35</b> reads 0 Ω to the USB-C shell\n– <b>pad 36</b> reads 3.3 V\n"
         "– pads <b>37 and 38</b> are the next two, <i>away</i> from the USB-C end.\n\n"
         "The Tang Nano sits in female headers, so the pads are reached from the <b>bottom</b> of the board, "
         "where each header pin is soldered. Seen from below, east and west swap sides — trust the meter, "
         "not the picture.", 8.6, INK, spacing=1.1)
    y = y0 + 250
    y = fig_caption(cr, y, 6, "Bottom of the board under the west header (pads 33–39). Pad 36 measures 3.3 V; "
                    "pad 35 just before it is ground; 37 and 38 follow.")
    callout(cr, y, "CAUTION", "<b>Do not use pads 24 (pin 80) or 4 (pin 85)</b>: both are shared with the "
            "Tang Nano's own microSD slot.")


def side_view(cr, x, y):
    """Side view: Coconano board, female header, Tang Nano, wire soldered on top."""
    # Coconano PCB
    box(cr, x, y + 120, 300, 12, fill=hexc("2f5fae"), stroke=hexc("1a3e7a"), r=2)
    label(cr, x + 150, y + 126, "COCONANO BOARD", 6.5, WHITE, "heavy")
    # female header
    box(cr, x + 60, y + 78, 180, 42, fill=hexc("1a1a1a"), r=2)
    label(cr, x + 284, y + 99, "female header", 6.5, INK, "bold", align="left")
    # male pins into the socket
    for k in range(7):
        px = x + 75 + k * 25
        line(cr, [(px, y + 62), (px, y + 112)], hexc("d4b35a"), 2.2)
        cr.rectangle(px - 6, y + 66, 12, 10)
        setc(cr, hexc("2a2a2a"))
        cr.fill()
        # solder cone on top of the Nano
        cr.new_path()
        cr.move_to(px - 5, y + 50)
        cr.line_to(px + 5, y + 50)
        cr.line_to(px + 1.2, y + 42)
        cr.line_to(px - 1.2, y + 42)
        cr.close_path()
        setc(cr, hexc("c9ccd1"))
        cr.fill()
    # Tang Nano PCB
    box(cr, x + 40, y + 50, 220, 12, fill=hexc("1d3a2b"), stroke=hexc("0c1c13"), r=2)
    box(cr, x + 130, y + 38, 40, 12, fill=hexc("222222"), r=1)
    label(cr, x + 150, y + 44, "FPGA", 6, WHITE, "heavy")
    label(cr, x + 228, y + 56, "TANG NANO", 6, hexc("a9c7b1"), "heavy")
    # wire soldered to the top of one joint
    px = x + 75 + 1 * 25
    jumper(cr, [(px, y + 43), (px + 2, y + 20), (px + 40, y + 6), (px + 120, y + 4)], W_TX, lw=3,
           end_a="solder", end_b=None)
    arrow(cr, px - 40, y + 20, px - 6, y + 40, RED)
    text(cr, x - 6, y - 4, 90, "solder to the <b>top</b> of the pin joint", 7.4, INK, spacing=1.0)
    label(cr, x + 150, y + 146, "The board's pins go through the Nano, so each one is a solder joint on top.",
          7, GREY, "bold")


EAST = ["73", "74", "75", "85", "77", "15", "16", "27", "28", "25",
        "26", "29", "30", "31", "17", "20", "19", "18", "3V3", "GND"]


def nano_full(cr, cx, y0):
    """The whole Tang Nano 20K, top view, USB-C at the top.  Turned that way
    the west header (pads 21-40) is on the right and the east (1-20) on the
    left.  Every pin labelled; the three FujiNet joints wired."""
    pitch, bw = 20, 112
    bx = cx - bw / 2
    bh = 19 * pitch + 70
    box(cr, bx, y0, bw, bh, fill=hexc("1d3a2b"), stroke=hexc("0c1c13"), r=9, lw=1.4)
    box(cr, cx - 18, y0 - 12, 36, 26, fill=hexc("c9cdd3"), stroke=hexc("6d7178"), r=4)
    label(cr, cx, y0 + 1, "USB-C", 6.5, INK, "heavy")
    box(cr, cx - 26, y0 + bh - 20, 52, 30, fill=hexc("c9cdd3"), stroke=hexc("6d7178"), r=3)
    label(cr, cx, y0 + bh - 5, "HDMI", 6.5, INK, "heavy")
    box(cr, cx - 26, y0 + 150, 52, 52, fill=hexc("222222"), r=2)
    label(cr, cx, y0 + 170, "GW2AR-18", 6.4, WHITE, "heavy")
    label(cr, cx, y0 + 182, "FPGA", 6.4, hexc("a9c7b1"), "bold")
    label(cr, cx, y0 + 112, "TANG NANO 20K", 8.5, WHITE, "heavy")
    label(cr, cx, y0 + 124, "top view", 7, hexc("a9c7b1"), "bold")
    notes_w = {21: ("GREEN · 5V", W_5V), 24: ("microSD: no", GREY),
               35: ("BLACK wire", W_GND), 36: ("keep clear!", RED),
               37: ("YELLOW · IO21", darker(W_TX, 0.75)), 38: ("BLUE · IO33", W_RX)}
    notes_e = {4: ("microSD: no", GREY)}
    hiw = {21: W_5V, 35: W_GND, 36: RED, 37: W_TX, 38: W_RX}
    # column headings
    for side, sx, al in (("west", bx + bw + 16, "left"), ("east", bx - 16, "right")):
        sgn = 1 if al == "left" else -1
        hy = y0 + 22
        label(cr, sx, hy, "POS", 6, GREY, "heavy", align=al)
        label(cr, sx + sgn * 26, hy, "PAD", 6, GREY, "heavy", align=al)
        label(cr, sx + sgn * 52, hy, "FPGA PIN", 6, GREY, "heavy", align=al)
        label(cr, (bx + bw + 16) if side == "west" else (bx - 16), y0 + 8,
              "WEST HEADER" if side == "west" else "EAST HEADER", 7.5, INK, "heavy", align=al)
    pos = {}
    for i in range(20):
        py = y0 + 40 + i * pitch
        for side in ("west", "east"):
            pad = (21 + i) if side == "west" else (1 + i)
            fn = (WEST if side == "west" else EAST)[i]
            px = bx + bw - 12 if side == "west" else bx + 12
            pos[pad] = (px, py)
            col = hiw.get(pad) if side == "west" else None
            box(cr, px - 5.5, py - 5.5, 11, 11, fill=hexc("ffd24a") if i == 0 else hexc("b99a45"),
                stroke=hexc("6b5720"), r=0.6)
            al = "left" if side == "west" else "right"
            sgn = 1 if side == "west" else -1
            sx = bx + bw + 16 if side == "west" else bx - 16
            if col:
                rx = sx - 4 if side == "west" else sx + 4 - 108
                box(cr, rx, py - 7.5, 108, 15, fill=col, r=3)
                tc = INK if col == W_TX else WHITE
            else:
                tc = INK
                if i % 2 == 0:
                    rx = sx - 4 if side == "west" else sx + 4 - 108
                    box(cr, rx, py - 7.5, 108, 15, fill=CREAM, r=2)
            pin = fn if fn in ("5V", "GND", "3V3") else f"pin {fn}"
            label(cr, sx, py, str(i + 1), 7.5, tc, "heavy", align=al)
            label(cr, sx + sgn * 26, py, str(pad), 7.5, tc, "heavy", align=al)
            label(cr, sx + sgn * 52, py, pin, 7.5, tc, "bold" if not col else "heavy", align=al)
            nt = (notes_w if side == "west" else notes_e).get(pad)
            if nt:
                nx = sx + 112 if side == "west" else sx - 112
                label(cr, nx, py, nt[0], 7.2, nt[1], "heavy", align=al)
    # wires: over the board face, out past the HDMI end
    cy = y0 + bh + 34
    px, py = pos[21]
    jumper(cr, [(px, py), (px - 34, py + 16), (cx + 22, y0 + 240), (cx + 26, y0 + bh - 30), (cx + 28, cy - 12)],
           W_5V, lw=3, end_a="solder", end_b=None)
    jumper(cr, [(cx + 28, cy + 12), (cx + 30, cy + 24), (cx + 88, cy + 30)], W_5V, lw=3, end_a=None, end_b=None)
    for k, (pad, col) in enumerate(((35, W_GND), (37, W_TX), (38, W_RX))):
        px, py = pos[pad]
        ex = cx + 40 + k * 12
        jumper(cr, [(px, py), (px - 30 - k * 6, py + 6), (cx + 34 + k * 10, y0 + bh - 30),
                    (ex, cy - 12)], col, lw=3, end_a="solder", end_b=None)
        jumper(cr, [(ex, cy + 12), (ex + 4, cy + 22), (ex + 60, cy + 26 - k * 2)], col, lw=3, end_a=None, end_b=None)
    box(cr, cx + 18, cy - 12, 58, 24, fill=hexc("1a1a1a"), stroke=hexc("000000"), r=2)
    label(cr, cx + 12, cy - 3, "4-pin Dupont", 7, INK, "heavy", align="right")
    label(cr, cx + 12, cy + 7, "(unplug to lift the Nano out)", 6.5, GREY, "bold", align="right")
    label(cr, cx + 140, cy + 24, "to DevKitC: 5V · GND · IO21 · IO33", 7.2, INK, "heavy", align="left")
    return y0 + bh + 66


def p_top(cr):
    page_frame(cr, 7, "Step 4b · Wires on top of the Tang Nano")
    y = heading(cr, 62, "4b", "Or: solder the wires on top of the Tang Nano")
    y = para(cr, y,
             "You can solder the four wires to the <b>top</b> of the Tang Nano, at the joints where its header pins "
             "come through. Here is the <b>whole board</b>, every pin labelled. Turned with USB-C at the top, the "
             "<b>west header is on the right</b>: count down from the USB-C end to positions <b>1, 15, 17 and 18</b>.")
    y = nano_full(cr, W / 2, y + 24)
    fig_caption(cr, y, "5b", "The whole Tang Nano 20K from the top. POS is the position counted from the USB-C end, PAD the "
                "number used in this guide and the netlist, FPGA PIN the GW2AR-18 pin. Solder green to west 1 (5V), black to west 15 (GND), "
                "yellow to west 17 (pin 72) and blue to west 18 (pin 71). West 16, between them, is 3V3: keep it clear.")


def p_top2(cr):
    page_frame(cr, 8, "Step 4b · Soldering on top")
    y = heading(cr, 62, "4b", "Soldering on top: how")
    side_view(cr, M + 120, y + 16)
    y += 176
    y = bullets(cr, y, [
        "Check with the meter first: west position 15 reads 0 Ω to the USB-C shell, 16 reads 3.3 V.",
        "Take the Nano out of its sockets to solder it, and tin the joint first. Use a fine tip, little solder, and "
        "a few seconds per joint, so the pin does not loosen in the Nano.",
        "The joints at 15, 17 and 18 are 2.54 mm apart, with 3V3 at 16 in the middle: check with the meter that "
        "<b>nothing bridges to 16</b> before powering up.",
        "Lay the wires flat, away from the HDMI socket and off the FPGA chip; tape them down a few cm from the "
        "joints. Keep the whole run <b>under about 20 cm</b>, GND twisted with the signals.",
        "Fit a <b>4-pin Dupont connector</b> inline, close to the Nano, so the Nano can still be lifted out of its "
        "sockets without cutting anything.",
        "The other ends of the four wires go to the DevKitC's 5V, GND, IO21 and IO33 — next page shows "
        "both boards side by side.",
    ])
    callout(cr, y, "CAUTION",
            "The wires have to get out of the case to the DevKitC, and the top half of the case covers the Nano. "
            "Check there is a path for three thin wires before closing it; this guide has not checked the case "
            "for that.")


def devkitc_v(cr, bx, by, hi=None):
    """The DevKitC stood up: antenna at the top, USB at the bottom.  Its
    'top' header (3V3 … 5V) is then on the left, the 'bot' header on the right."""
    cr.save()
    cr.translate(bx, by + DK_W)
    cr.rotate(-math.pi / 2)
    devkitc(cr, 0, 0, hi=hi, vertical=True)
    cr.restore()


def dk_pin_v(bx, by, row, i):
    x, y = dk_pin(0, 0, row, i)
    return (bx + y, by + DK_W - x)


def nano_compact(cr, bx, y0, hi, notes):
    """Tang Nano upright (USB-C top), only the west header (right side) labelled.
    Returns {pad: (x, y)} for the west pads."""
    pitch, bw = 20, 100
    bh = 19 * pitch + 70
    cx = bx + bw / 2
    box(cr, bx, y0, bw, bh, fill=hexc("1d3a2b"), stroke=hexc("0c1c13"), r=9, lw=1.4)
    box(cr, cx - 18, y0 - 12, 36, 26, fill=hexc("c9cdd3"), stroke=hexc("6d7178"), r=4)
    label(cr, cx, y0 + 1, "USB-C", 6.5, INK, "heavy")
    box(cr, cx - 24, y0 + bh - 20, 48, 30, fill=hexc("c9cdd3"), stroke=hexc("6d7178"), r=3)
    label(cr, cx, y0 + bh - 5, "HDMI", 6.5, INK, "heavy")
    box(cr, cx - 24, y0 + 150, 48, 48, fill=hexc("222222"), r=2)
    label(cr, cx, y0 + 174, "FPGA", 6.4, WHITE, "heavy")
    label(cr, cx, y0 + 110, "TANG NANO", 7.5, WHITE, "heavy")
    label(cr, cx, y0 + 121, "20K · top", 6.5, hexc("a9c7b1"), "bold")
    sx = bx + bw + 12
    label(cr, sx, y0 + 22, "POS", 5.8, GREY, "heavy", align="left")
    label(cr, sx + 20, y0 + 22, "PAD", 5.8, GREY, "heavy", align="left")
    label(cr, sx + 42, y0 + 22, "PIN", 5.8, GREY, "heavy", align="left")
    label(cr, sx, y0 + 8, "WEST HEADER", 7, INK, "heavy", align="left")
    pos = {}
    for i in range(20):
        py = y0 + 40 + i * pitch
        for side in ("w", "e"):
            px = bx + bw - 12 if side == "w" else bx + 12
            box(cr, px - 5.5, py - 5.5, 11, 11, fill=hexc("ffd24a") if i == 0 else hexc("b99a45"),
                stroke=hexc("6b5720"), r=0.6)
        pad = 21 + i
        pos[pad] = (bx + bw - 12, py)
        col = hi.get(pad)
        if col:
            box(cr, sx - 4, py - 6.5, 76, 13, fill=col, r=3)
            tc = INK if col == W_TX else WHITE
        else:
            tc = INK
        fn = WEST[i]
        label(cr, sx, py, str(i + 1), 7, tc, "heavy", align="left")
        label(cr, sx + 20, py, str(pad), 7, tc, "heavy", align="left")
        label(cr, sx + 42, py, fn if fn in ("5V", "GND", "3V3") else fn, 7, tc, "heavy" if col else "bold", align="left")
        if pad in notes:
            label(cr, sx + 76, py, notes[pad][0], 6.2, notes[pad][1], "heavy", align="left")
    label(cr, bx + 12, y0 + bh + 20, "east header: not used", 6.3, GREY, "bold", align="left")
    return pos


def p_side(cr):
    page_frame(cr, 9, "Step 5 · Top view, side by side")
    y = heading(cr, 62, "5", "Top view: the Nano and the FujiNet side by side")
    y = para(cr, y, "Both boards seen from above, set for the <b>CoCo 3 core</b>. Four wires go between them — "
             "<b>green 5V, black GND, yellow TX, blue RX</b> — soldered on top of the Tang Nano's pin joints and "
             "plugged onto the DevKitC's header with Dupont housings. The speed resistors sit on the small breadboard.",
             size=9.4)
    y0 = y + 26
    npos = nano_compact(cr, M + 2, y0, {21: W_5V, 35: W_GND, 36: RED, 37: W_TX, 38: W_RX},
                        {36: ("keep clear", RED)})
    dbx, dby = W - M - 156, y0 + 112
    devkitc_v(cr, dbx, dby, hi={"5V": W_5V, "GND": W_GND, "IO21": W_TX, "IO33": W_RX,
                                "3V3": W_3V3, "SVP": W_SVP, "SVN": W_SVN})
    P = lambda row, i: dk_pin_v(dbx, dby, row, i)
    # breadboard with R1 / R2 (CoCo 3: SVP low, SVN high)
    bb = Breadboard(M + 236, y0 - 12, cols=7)
    bb.draw(cr)
    resistor(cr, *bb.hole("-", 1), *bb.hole(2, 0))
    resistor(cr, *bb.hole("+", 6), *bb.hole(5, 0))
    label(cr, bb.hole(2, 0)[0] - 10, bb.hole(2, 0)[1] - 22, "R1", 7, INK, "heavy", align="right")
    label(cr, bb.hole(5, 0)[0] + 12, bb.hole(5, 0)[1] - 22, "R2", 7, INK, "heavy", align="left")
    p3, psvp, psvn, pgl = P("top", 18), P("top", 16), P("top", 15), P("top", 5)
    h3, hsvp, hsvn, hg = bb.hole("+", 3), bb.hole(2, 4), bb.hole(5, 4), bb.hole("-", 5)
    jumper(cr, [p3, (p3[0] - 30, p3[1] - 4), (h3[0] + 50, h3[1] + 40), (h3[0] + 30, h3[1] - 10), h3], W_3V3, lw=2.8)
    jumper(cr, [psvp, (psvp[0] - 40, psvp[1]), (hsvp[0] + 10, hsvp[1] + 30), hsvp], W_SVP, lw=2.8)
    jumper(cr, [psvn, (psvn[0] - 30, psvn[1] + 2), (hsvn[0] + 4, hsvn[1] + 24), hsvn], W_SVN, lw=2.8)
    jumper(cr, [pgl, (dbx - 26, pgl[1] - 4), (dbx - 34, dby + 40), (hg[0] + 8, bb.y + bb.h + 12), hg],
           W_GND, lw=2.8)
    # the four board-to-board wires
    n21, n35, n37, n38 = npos[21], npos[35], npos[37], npos[38]
    lab_end = M + 2 + 100 + 12 + 80
    def via(p, dy):
        return [(p[0], p[1]), (p[0] + 8, p[1] + dy), (lab_end, p[1] + dy)]
    d5, dg, drx, dtx = P("top", 0), P("bot", 12), P("top", 11), P("bot", 13)
    jumper(cr, via(n21, 10) + [(lab_end + 40, n21[1] + 70), (d5[0] - 120, d5[1] + 10), (d5[0] - 30, d5[1] + 2), d5],
           W_5V, lw=3.2, end_a="solder")
    jumper(cr, via(n38, 10) + [(lab_end + 60, n38[1] - 30), (drx[0] - 60, drx[1] + 4), drx],
           W_RX, lw=3.2, end_a="solder")
    bot = dby + DK_W + 26
    jumper(cr, via(n35, -10) + [(lab_end + 50, n35[1] + 40), (dbx + 20, bot), (dbx + DK_H + 18, bot - 30),
                                (dg[0] + 26, dg[1] + 10), dg], W_GND, lw=3.2, end_a="solder")
    jumper(cr, via(n37, -10) + [(lab_end + 40, n37[1] + 40), (dbx + 30, bot + 12), (dbx + DK_H + 30, bot - 30),
                                (dtx[0] + 30, dtx[1] - 4), dtx], W_TX, lw=3.2, end_a="solder")
    label(cr, dbx + DK_H / 2, dby - 26, "ESP32-DevKitC (FujiNet)", 8, INK, "heavy")
    label(cr, dbx + DK_H / 2, dby + DK_W + 22, "USB: leave unplugged", 6.8, RED, "heavy")
    def tag(x, yy, s_, col):
        w_ = label(cr, 0, -1000, s_, 6.8, INK, "heavy")
        box(cr, x - w_ / 2 - 5, yy - 7.5, w_ + 10, 15, fill=WHITE, stroke=col, r=7, lw=1.6)
        label(cr, x, yy, s_, 6.8, INK, "heavy")
    tag(M + 300, y0 + 150, "pad 21 5V → DevKitC 5V", W_5V)
    tag(M + 300, y0 + 330, "pad 38 → IO33", W_RX)
    tag(M + 268, y0 + 404, "GND → pad 35", W_GND)
    tag(M + 268, y0 + 432, "IO21 → pad 37", W_TX)
    y = y0 + 19 * 20 + 100
    y = fig_caption(cr, y, "5c", "Top view of both boards. The DevKitC is stood up with its antenna at the top: its 3V3 … "
                    "5V header is on the left, facing the Nano; IO21 and the GND beside it are on the right, so the "
                    "yellow and black wires go round the bottom. For the CoCo 2 core, swap R1 and R2 between the rails.")
    callout(cr, y, "CAUTION", "West 16 (3V3) sits between the black and yellow joints: keep it clear. "
            "Never plug in the DevKitC's USB while the green wire is on and the board is powered.")


def p_wiring(cr):
    page_frame(cr, 10, "Step 5 · Jumper wiring")
    y = heading(cr, 62, "5", "Jumper-wire everything together")
    y = para(cr, y, "This is the complete build, shown set for the <b>CoCo 3 core</b> (115,200 baud). For the "
             "CoCo 2 core swap R1 and R2 between the rails, as on page 5. Power everything off while wiring.")
    cr.save()
    cr.translate(M + 44, y + 30)
    cr.scale(0.86, 0.86)
    full_wiring(cr, 0, 0, "coco3")
    cr.restore()
    y += 404
    y = fig_caption(cr, y, 7, "Complete wiring. Top: breadboard with R1/R2 fed by the red (3V3), black (GND), orange "
                    "(SVP) and violet (SVN) jumpers. Right: four wires soldered to the Coconano board at pads 21 (5V, "
                    "green), 35, 37 and 38. The DevKitC is powered from the Nano: leave its USB unplugged.")
    rows = [
        ("<b>IO21</b> (TX)", "bottom header, 14th from USB", "<b>pad 37</b> · FPGA 72", "soldered"),
        ("<b>IO33</b> (RX)", "top header, 12th from USB", "<b>pad 38</b> · FPGA 71", "soldered"),
        ("<b>GND</b>", "bottom header, 13th (beside IO21)", "<b>pad 35</b> · GND", "soldered — required"),
        ("<b>3V3</b>", "top header, at the antenna end", "breadboard <b>+ rail</b>", "Dupont"),
        ("<b>GND</b>", "top header, 6th from USB", "breadboard <b>− rail</b>", "Dupont"),
        ("<b>SVP</b>", "top header, 3rd from antenna end", "R1 column", "Dupont"),
        ("<b>SVN</b>", "top header, 4th from antenna end", "R2 column", "Dupont"),
        ("<b>5V</b>", "top header, 1st from USB", "<b>pad 21</b> · 5V", "soldered — power"),
    ]
    table(cr, y, [("DevKitC pin", 92), ("Where on the DevKitC", 170), ("Goes to", 160), ("How", 102)], rows,
          swatch={0: W_TX, 1: W_RX, 2: W_GND, 3: W_3V3, 4: W_GND, 5: W_SVP, 6: W_SVN, 7: W_5V}, size=8.2)


def p_wiring_notes(cr):
    page_frame(cr, 11, "Step 5 · Wiring rules · Step 6 · First start")
    y = heading(cr, 62, "", "Wiring rules")
    y = bullets(cr, y, [
        "<b>Direct connection, no inverter.</b> The FPGA inverts both lines to match "
        "FujiNet's UART 2: low is mark, so both wires idle at 0 V.",
        "Keep the four board-to-board wires <b>under about 20 cm</b>, and twist the ground wire with the signal wires.",
        "<b>Ground is required.</b> Without the shared GND the two boards cannot read each other's signals.",
        "The DevKitC is powered from the Nano: <b>pad 21 (5V) → DevKitC 5V</b> (green). Feed the Tang Nano "
        "from a 5 V supply of <b>at least 2 A</b>.",
        "<b>Never plug in the DevKitC's micro-USB while the board is powered</b> — remove the green wire first "
        "(page 12).",
    ])
    # twisted pair picture
    tx, ty = M + 40, y + 10
    for k in range(9):
        x = tx + k * 46
        jumper(cr, [(x, ty + 10), (x + 23, ty - 2), (x + 46, ty + 10)], W_GND, lw=2.8, end_a=None, end_b=None)
        jumper(cr, [(x, ty + 2), (x + 23, ty + 16), (x + 46, ty + 2)], W_TX, lw=2.8, end_a=None, end_b=None)
    label(cr, tx + 210, ty + 30, "twist GND with the signal wires · keep it short", 7.5, GREY, "bold")
    y = ty + 46
    y = heading(cr, y, "6", "Load the FPGA edition and FujiDOS")
    y = code(cr, y, [
        "cd coco2               # or coco3",
        "make fujinet           # builds impl/pnr/coco2_fujinet.fs",
        "make sram-fujinet      # try it: load into the FPGA until power-off",
        "make flash-fujinet     # keep it: write it to the Nano's flash",
    ])
    y = para(cr, y, "The FujiNet edition brings PIA1 PA1 out on pin 71 and pin 72 into PIA1 PB0 (through two "
             "flip-flops), and drops the virtual printer — <tt>LLIST</tt> goes to FujiNet's printer instead. "
             "Put the <b>serial</b> FujiDOS ROM for your machine (CoCo 2 @ 57,600 or CoCo 3 @ 115,200) in "
             "<tt>/CARTS</tt> as a <tt>.CCC</tt> and pick it from CARTS.", size=9.4)
    y = text(cr, M, y, 0, "<b>First start</b>", 11, INK) + y + 6
    # flow chart
    steps = ["Wire it,\nfit R1/R2,\npower DevKitC", "Load FujiNet\nedition, pick\nFujiDOS", "Join FujiNet's\nsetup WiFi AP,\nenter your WiFi",
             "Type DOS\non the CoCo", "CONFIG:\nTNFS hosts,\nmount disks"]
    bw = (W - 2 * M - 4 * 16) / 5
    for i, s in enumerate(steps):
        x = M + i * (bw + 16)
        box(cr, x, y, bw, 62, fill=WHITE, stroke=(RED, ORANGE, YELLOW, GREEN, BLUE)[i], r=6, lw=2)
        dot(cr, x + 12, y + 12, 8, (RED, ORANGE, darker(YELLOW, 0.85), GREEN, BLUE)[i])
        label(cr, x + 12, y + 12, str(i + 1), 8, WHITE, "heavy")
        text(cr, x + 4, y + 22, bw - 8, esc(s), 8, INK, "bold", align="center", spacing=1.0)
        if i < 4:
            arrow(cr, x + bw + 2, y + 31, x + bw + 14, y + 31, INK)
    y += 74
    y = callout(cr, y, "NOTE", "If nothing happens at <tt>DOS</tt>, keep the DevKitC's console open (460,800 baud) "
            "while you type it and watch for DriveWire activity, then work through the bench checks on the "
            "next page.")


def p_power(cr):
    page_frame(cr, 12, "Powering the FujiNet")
    y = heading(cr, 62, "", "Powering the FujiNet from the Nano")
    y = para(cr, y, "In this guide the DevKitC takes its 5 V from the <b>Coconano board's 5 V on pad 21</b>, so one "
             "USB-C cable into the Tang Nano runs everything. Its micro-USB is only for flashing and checking, "
             "with the green wire removed. Never both at once. (On a <b>REV 7</b> board this is on the PCB, "
             "through D1, and the micro-USB may stay plugged in: page 14.)")
    box(cr, M, y, W - 2 * M, 24, fill=W_5V, r=3)
    label(cr, M + 10, y + 12, "Used in this guide · pad 21 (5V) → DevKitC 5V pin", 9.5, WHITE, "heavy", align="left")
    y += 34
    pads = pad_strip(cr, M + 40, y + 36, 21, 24, 28, wired={21: 1})
    bx, by, k = M + 250, y + 40, 0.8
    cr.save()
    cr.translate(bx, by)
    cr.scale(k, k)
    devkitc(cr, 0, 0, hi={"5V": W_5V}, title=False)
    cr.restore()
    p5 = dk_pin(0, 0, "top", 0)
    p5 = (bx + p5[0] * k, by + p5[1] * k)
    jumper(cr, [p5, (p5[0], p5[1] - 22), (p5[0] - 60, pads[21][1] - 8), pads[21]], W_5V, lw=3, end_b="solder")
    def tag(x, yy, s_, col):
        w_ = label(cr, 0, -1000, s_, 7, INK, "heavy")
        box(cr, x - w_ / 2 - 5, yy - 7.5, w_ + 10, 15, fill=WHITE, stroke=col, r=7, lw=1.6)
        label(cr, x, yy, s_, 7, INK, "heavy")
    tag(M + 340, y + 12, "pad 21 (5V) → DevKitC 5V", W_5V)
    px, py = pads[21]
    box(cr, px + 11, py - 7, 26, 14, fill=hexc("2f5fae"), r=2)
    label(cr, px + 14, py, "5V", 7, WHITE, "heavy", align="left")
    ux, uy = bx - 6, by + DK_H * k / 2
    box(cr, ux - 40, uy - 9, 30, 18, fill=WHITE, stroke=GREY, r=3)
    label(cr, ux - 25, uy, "USB", 6.5, GREY, "heavy")
    line(cr, [(ux - 46, uy - 14), (ux - 4, uy + 14)], RED, 2.4)
    line(cr, [(ux - 46, uy + 14), (ux - 4, uy - 14)], RED, 2.4)
    label(cr, ux - 25, uy + 24, "unplugged!", 6.8, RED, "heavy")
    y += 192
    y = fig_caption(cr, y, 8, "A green wire from pad 21 (the first west-header position, 5V) to the DevKitC's 5V pin at "
                    "the USB end of its header. Ground is shared through the black wire at pad 35. TX, RX and the speed "
                    "resistors are wired as on the other pages.")
    y = bullets(cr, y, [
        "Use the DevKitC's <b>5V</b> pin — never feed its 3V3 from the Tang Nano's 3V3: the two regulators would fight.",
        "Power the Tang Nano from a 5 V supply of at least <b>2 A</b>; it now feeds the FPGA, Pico, keyboard "
        "<i>and</i> the ESP32's WiFi bursts (a few hundred mA at a time).",
        "To flash or watch the console, <b>unplug the green wire first</b> (or power the board off and unplug the "
        "4-pin connector), then plug in the micro-USB.",
    ])
    y = callout(cr, y, "CAUTION",
                "<b>Never plug the DevKitC's micro-USB in while the board is powered and the green wire is on</b>: that "
                "joins two 5 V supplies, the same rule as the Pico. Current draw has not yet been measured on the bench.")
    y = text(cr, M, y, 0, "<b>Alternative: the DevKitC's own micro-USB</b>", 11, INK) + y + 6
    para(cr, y, "If the board's supply is marginal, leave the green wire off and power the DevKitC from a USB "
         "charger instead. Keep the black GND wire: the boards must still share a ground. This also keeps WiFi "
         "current bursts off the Tang Nano's USB-C and leaves the console free.", size=9.2)


def p_bench(cr):
    page_frame(cr, 13, "Step 7 · Bench checks")
    y = heading(cr, 62, "7", "Bench checks and troubleshooting")
    y = text(cr, M, y, 0, "<b>The console tells you which speed it picked</b> (press EN, 460,800 baud):", 10, INK) + y + 6
    rows = [
        ("<tt>A14 High, A15 Low, 57600 baud</tt>", "CoCo 2 — correct"),
        ("<tt>A14 Low, A15 High, 115200 baud</tt>", "CoCo 3 — correct"),
        ("<tt>A14 Low, A15 Low, 38400 baud</tt>", "the <b>pull-up</b> is missing or on the wrong pin (check red jumper / rail)"),
        ("<tt>A14 and A15 High, (DRAGON) 57600 baud</tt>", "both read high: a <b>pull-down</b> is missing"),
    ]
    y = table(cr, y, [("Console line", 250), ("Meaning", 274)], rows)
    y = para(cr, y, "With a meter, DevKitC powered: the \"high\" pin reads ≈3.3 V (≈3.0 V with the switch), the "
             "\"low\" pin reads 0 V.")
    y = text(cr, M, y, 0, "<b>Prove it in this order, CoCo 2 core first</b>", 11, INK) + y + 6
    y = numbered(cr, y, [
        "<b>The edition builds:</b> <tt>make fujinet</tt> finishes and <tt>make report-fujinet</tt> shows it fits "
        "(the CoCo 2 core is at 99% of the chip). With no DevKitC plugged in, BASIC, disks and keyboard work as usual.",
        "<b>Right speed</b> on the console after EN: the <tt>57600 baud</tt> line.",
        "<b>Bytes arrive:</b> type <tt>DOS</tt> and watch the console. If nothing: check the <b>GND</b> wire, then "
        "<b>swap the yellow and blue wires</b>, then scope both lines — each should idle low (0 V).",
        "<b>CONFIG appears</b> — proves bit timing both ways.",
        "<b>A disk mounts</b> from a TNFS server and a program loads.",
        "<b>Typing still works</b> during disk traffic: no stuck or lost keys.",
        "Then the <b>CoCo 3 core</b>, with R1/R2 moved for 115,200.",
    ])
    y = text(cr, M, y, 0, "<b>Quick fault finder</b>", 11, INK) + y + 6
    rows = [
        ("Wrong or changing baud on every boot", "a speed pin is floating — fit both resistors; press EN after any change"),
        ("Console shows FORCE_UART_BAUD", "cartridge firmware — reflash <tt>fujinet-coco-devkitc</tt>"),
        ("Nothing at DOS, console silent", "GND wire, TX/RX swapped, or an old bitstream (both should idle at 0 V)"),
        ("Board browns out / resets", "Tang Nano supply under 2 A, or (REV 6 wiring) the DevKitC's USB also plugged in"),
        ("SD card errors", "you used pad 4 or 24 (pins 85/80) — those belong to the microSD slot"),
    ]
    y = table(cr, y, [("Symptom", 200), ("Look at", 324)], rows)
    y = callout(cr, y, "NOTE",
                "<b>The old RESET header (J4) can't be used.</b> It was removed with SW1 on 2026-11-25 (Pause and "
                "End now reset the machine), and it only ever carried one signal (pad 32, FPGA 49) plus GND. "
                "FujiNet needs two signals and GND, and the FPGA edition is built for pins 71/72 on pads 37/38.")
    text(cr, M, y + 4, W - 2 * M, "<b>Sources:</b> docs/fujinet.md; hardware/coconano_pcb/NETLIST.md; FujiNet firmware "
         "<tt>include/pinmap/coco_devkitc.h</tt> and <tt>lib/bus/drivewire/drivewire.cpp</tt> (readBaudConfig); "
         "fujidos-coco.", 7.6, GREY, spacing=1.05)


def picture(cr, path, x, y, w, crop=None):
    """A PNG at x, y, w wide; crop = (left, top, right, bottom) in the image's
    pixels.  Returns the height drawn."""
    img = cairo.ImageSurface.create_from_png(path)
    l, t, r, b = crop or (0, 0, img.get_width(), img.get_height())
    s = w / (r - l)
    h = (b - t) * s
    cr.save()
    rrect(cr, x, y, w, h, 5)
    cr.clip()
    cr.translate(x, y)
    cr.scale(s, s)
    cr.set_source_surface(img, -l, -t)
    cr.paint()
    cr.restore()
    box(cr, x, y, w, h, stroke=LINE, r=5, lw=0.8)
    return h


PCB = os.path.join(os.path.dirname(DOCS), "hardware", "coconano_pcb")


def p_rev7(cr):
    page_frame(cr, 14, "REV 7 · The FujiNet on the board")
    y = heading(cr, 62, "R7", "REV 7: the FujiNet plugs straight in")
    y = para(cr, y, "The REV 7 board has a socket for the <b>ESP32-DevKitC-VE</b> in its front-left corner: two "
             "<b>1x19 female headers</b>, 8.5 mm tall, like the Nano's and the Pico's. Every wire on pages 5–12 is "
             "a trace instead, so there is no breadboard and nothing to solder to the Nano. Flash the DevKitC on "
             "its own first (page 4), then plug it in.", size=9.4)
    pw = (W - 2 * M - 12) / 2
    h1 = picture(cr, os.path.join(PCB, "renders", "populated_front.png"), M, y, pw, (60, 260, 1720, 1420))
    picture(cr, os.path.join(PCB, "renders", "closed_rear.png"), M + pw + 12, y, pw, (30, 220, 1900, 1480))
    y += h1 + 6
    y = fig_caption(cr, y, 9, "Left: the DevKitC on its headers, micro-USB to the left, antenna to the right, "
                    "the COCO2 / COCO3 jumper (JP1) beside it. Right: the closed case from the rear; the power "
                    "socket is at the far right, in the case's west bay. The case has no window for the DevKitC.")
    rows = [
        ("Nano pad 38 (FPGA 71, PA1)", "DevKitC <b>IO33</b> (RX)", "TX, CoCo → FujiNet"),
        ("DevKitC <b>IO21</b> (TX)", "Nano pad 37 (FPGA 72, PB0)", "RX, FujiNet → CoCo"),
        ("Board 5 V (Nano pad 21)", "<b>D1</b> 1N5817 → DevKitC <b>5V</b>", "one supply; no back-feed"),
        ("DevKitC <b>3V3</b>", "R15 1 kΩ → <b>JP1</b> middle pin", "speed select feed"),
        ("DevKitC <b>SVP</b> / <b>SVN</b>", "JP1 pins 1 / 3, R13 / R14 10 kΩ to GND", "COCO2 = 1-2, COCO3 = 2-3"),
    ]
    y = table(cr, y, [("From", 170), ("To", 210), ("Job", 144)], rows, size=8.2)
    y = text(cr, M, y, 0, "<b>Build order</b>", 11, INK) + y + 4
    y = numbered(cr, y, [
        "Solder <b>D1</b> (band to the square pad) and <b>R13, R14, R15</b> flat: they sit <b>under</b> the DevKitC.",
        "Solder <b>JP1</b> and the two <b>1x19 female headers</b>. Plug the DevKitC in with its USB end to the left "
        "edge, as the <b>&lt;- USB END</b> marking shows.",
        "Put the jumper on <b>COCO2</b> (pins 1-2) or <b>COCO3</b> (pins 2-3) to match the FPGA core; press EN after moving it.",
        "Power it as usual (2 A or more): in the case, through the 90° USB-C extension that runs from the Nano "
        "to the socket in the rear wall. Then carry on from step 6 (page 11).",
    ], size=9.2, gap=2)
    callout(cr, y, "TIP", "The case has no opening for the DevKitC's micro-USB: open the case to reflash it or "
            "watch its console. Thanks to D1 it can be plugged in with the board on: whichever 5 V is higher "
            "feeds the ESP32, and the board's 5 V is never back-fed.")


def main():
    surf = cairo.PDFSurface(OUT, W, H)
    surf.set_metadata(cairo.PDFMetadata.TITLE, "CoCo Nano — FujiNet Build & Wiring Guide")
    cr = cairo.Context(surf)
    for p in (p_cover, p_overview, p_parts, p_flash, p_resistors, p_pads, p_top, p_top2, p_side, p_wiring, p_wiring_notes, p_power, p_bench, p_rev7):
        cr.save()
        p(cr)
        cr.restore()
        cr.show_page()
    surf.finish()
    print("wrote", OUT)


if __name__ == "__main__":
    main()
