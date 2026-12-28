#!/usr/bin/env python3
"""Assembly pictures for the manual, traced from the real board.

Reads hardware/coconano_pcb/board_geometry.json -- written by
export_geometry.py inside KiCad -- and draws one panel per assembly step:
parts fitted earlier in grey, this step's parts in colour with their values,
parts still to come as bare pads.  Every position and pad is the board's own,
so a part that moves on the board moves here the next time the manual builds.

    python3 tools/gen_assembly.py        # writes docs/img/asm_step*.svg

The steps are the manual's (section "Assembly, step by step"): lowest parts
first, so the board sits flat on the bench while each row is soldered.
"""
import html
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
GEOM = os.path.join(HERE, "..", "..", "hardware", "coconano_pcb", "board_geometry.json")
OUT = os.path.join(HERE, "..", "..", "docs", "img")

STEPS = [
    ("RESISTORS AND D1", ["R10", "R11", "R12", "R13", "R14", "R15", "D1"], "lying flat; D1's band to the left"),
    ("THE DIP-16 SOCKET AND JP1", ["U3", "JP1"], "notch to the silkscreen"),
    ("CERAMIC CAPACITORS", ["C1", "C2", "C3", "C4", "C5", "C6", "C10", "C11"], "no polarity"),
    ("THE DISPLAY BUTTON", ["SW4"], "it goes in before the Nano"),
    ("THE SIX MODULE HEADERS", ["U1", "U2", "U4"], "fit them on the modules first"),
    ("C12, THE ELECTROLYTIC", ["C12"], "+ leg in the square pad"),
    ("THE JOYSTICK SOCKETS", ["J1", "J2"], "buzz them out first"),
    ("THE HEADPHONE JACK", ["J3"], "barrel out over the edge"),
    ("THE microSD MODULE", ["J5"], "flat, eight wire links"),
]

S = 7.0            # px per mm
M = 34.0           # margin around the board
TOP = 58.0         # title band

def esc(t):
    return html.escape(str(t), quote=True)

FONT = "'Fira Sans', 'DejaVu Sans', sans-serif"

class Svg:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.p = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">'
                  % (w, h, w, h)]
    def add(self, s):
        self.p.append(s)
    def text(self, x, y, t, size=14, fill="#1c1a17", weight=700, anchor="start", extra=""):
        self.add('<text x="%.1f" y="%.1f" font-size="%s" font-weight="%s" fill="%s" '
                 'text-anchor="%s" font-family="%s" %s>%s</text>'
                 % (x, y, size, weight, fill, anchor, FONT, extra, esc(t)))
    def done(self):
        return "\n".join(self.p + ["</svg>"])

def X(mm):
    return M + mm * S

def Y(mm):
    return TOP + M + mm * S

def draw_pads(s, fp, fill="#d4ab47", ring="#7a5f1f"):
    for p in fp["pads"]:
        x, y = X(p["at"][0]), Y(p["at"][1])
        w, h = max(p["w"], 1.2) * S, max(p["h"], 1.2) * S
        if p["round"]:
            s.add('<ellipse cx="%.1f" cy="%.1f" rx="%.1f" ry="%.1f" fill="%s" stroke="%s" stroke-width="0.8"/>'
                  % (x, y, w / 2, h / 2, fill, ring))
        else:
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="%s" stroke-width="0.8"/>'
                  % (x - w / 2, y - h / 2, w, h, fill, ring))
        if p["drill"]:
            s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#1b2a20"/>' % (x, y, p["drill"] * S / 2))

def pad(fp, num):
    for p in fp["pads"]:
        if p["num"] == num:
            return X(p["at"][0]), Y(p["at"][1])
    return X(fp["at"][0]), Y(fp["at"][1])

def body(s, fp, state):
    """Draw a fitted part.  state: 'now' (this step) or 'done' (earlier)."""
    lib, ref = fp["lib"], fp["ref"]
    now = state == "now"
    def col(c_now, c_done):
        return c_now if now else c_done
    bx, by, bw, bh = fp["bbox"]
    if lib.startswith("R_Axial"):
        (x1, y1), (x2, y2) = pad(fp, "1"), pad(fp, "2")
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="2.4"/>'
              % (x1, y1, x2, y2, col("#b8b8b8", "#9aa39c")))
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s" stroke="%s" stroke-width="1.4"/>'
              % (x1, y1, 1.35 * S, col("#e0c98f", "#b7bfb9"), col("#8a7547", "#7d857f")))
    elif lib.startswith("C_Disc"):
        (x1, y1), (x2, y2) = pad(fp, "1"), pad(fp, "2")
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        ang = math.degrees(math.atan2(y2 - y1, x2 - x1))
        s.add('<ellipse cx="%.1f" cy="%.1f" rx="%.1f" ry="%.1f" fill="%s" stroke="%s" stroke-width="1.4" '
              'transform="rotate(%.1f %.1f %.1f)"/>'
              % (mx, my, 2.7 * S, 1.35 * S, col("#e39a33", "#b7bfb9"), col("#8a5419", "#7d857f"), ang, mx, my))
    elif lib.startswith("CP_Radial"):
        (x1, y1), (x2, y2) = pad(fp, "1"), pad(fp, "2")
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        r = 3.15 * S
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s" stroke="%s" stroke-width="1.6"/>'
              % (mx, my, r, col("#2156a8", "#aab3ad"), col("#0f2c5c", "#7d857f")))
        # minus stripe on pad 2's side
        side = 1 if x2 > x1 else -1
        s.add('<path d="M %.1f %.1f A %.1f %.1f 0 0 %d %.1f %.1f Z" fill="%s"/>'
              % (mx + side * r * 0.45, my - r * 0.89, r, r, 1 if side > 0 else 0,
                 mx + side * r * 0.45, my + r * 0.89, col("#dfe4ec", "#d0d6d1")))
        s.text(mx - side * r * 0.42, my + 7, "+", 20, col("#ffffff", "#eef1ef"), 900, "middle")
    elif lib.startswith("DIP-16"):
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="none" stroke="%s" stroke-width="%.1f"/>'
              % (X(bx + 0.6), Y(by + 0.6), (bw - 1.2) * S, (bh - 1.2) * S, col("#1c1a17", "#7d857f"), 3.2 if now else 2))
        # notch at pin 1's end
        p1 = pad(fp, "1")
        cx = X(bx + 0.6) if abs(p1[0] - X(bx)) < abs(p1[0] - X(bx + bw)) else X(bx + bw - 0.6)
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>' % (cx, Y(by + bh / 2), 1.2 * S, col("#1c1a17", "#7d857f")))
    elif lib.startswith("RaspberryPi_Pico") or lib.startswith("Sipeed"):
        # the headers: a black strip along each pad column
        xs = sorted(set(round(p["at"][0], 1) for p in fp["pads"]))
        cols = {}
        for p in fp["pads"]:
            cols.setdefault(round(p["at"][0], 1), []).append(p["at"][1])
        for x in (xs[0], xs[-1]):
            ys = cols[x]
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="%s"/>'
                  % (X(x) - 1.3 * S, Y(min(ys)) - 1.3 * S, 2.6 * S, (max(ys) - min(ys) + 2.6) * S,
                     col("#232323", "#8e978f")))
            for y in ys:
                s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
                      % (X(x) - 0.5 * S, Y(y) - 0.5 * S, 1.0 * S, 1.0 * S, col("#6b6b6b", "#b5bcb6")))
    elif lib.startswith("DIN6"):
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="%s" stroke="%s" stroke-width="1.5"/>'
              % (X(bx + 1), Y(max(by, 0)), (bw - 2) * S, (bh - 0.5) * S, col("#262626", "#98a19a"), col("#000", "#7d857f")))
        cx, cy = X(bx + bw / 2), Y(max(by, 0) + 6.5)
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>' % (cx, cy, 5.2 * S, col("#9a9a9a", "#c3c9c4")))
        s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>' % (cx, cy, 3.4 * S, col("#3a3a3a", "#a9b1ab")))
    elif lib.startswith("PJ-307"):
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="%s" stroke="%s" stroke-width="1.5"/>'
              % (X(bx + 0.8), Y(by + 0.6), (bw - 1.6 - 1.6) * S, (bh - 1.2) * S, col("#262626", "#98a19a"), col("#000", "#7d857f")))
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="%s"/>'
              % (X(bx + bw - 3.0), Y(by + bh / 2 - 3.0), 3.4 * S, 6.0 * S, col("#9aa0a6", "#c3c9c4")))
    elif lib.startswith("SW_Tactile"):
        # The plunger is on the side away from the pads -- worked out rather
        # than assumed, because the switch faced south until REV 3 and faces
        # east now.
        pcx = sum(p["at"][0] for p in fp["pads"]) / len(fp["pads"])
        pcy = sum(p["at"][1] for p in fp["pads"]) / len(fp["pads"])
        dx, dy = pcx - (bx + bw / 2), pcy - (by + bh / 2)
        if abs(dx) > abs(dy):                     # plunger east or west
            east = dx < 0
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="%s" stroke="%s" stroke-width="1.5"/>'
                  % (X(bx + (0.8 if east else 1.8)), Y(by + 1.6), (bw - 2.6) * S, (bh - 3.2) * S,
                     col("#e8e8e8", "#c3c9c4"), col("#555", "#7d857f")))
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="1.5" fill="%s"/>'
                  % (X(bx + bw - 2.6 if east else bx - 0.8), Y(by + bh / 2 - 1.8), 3.4 * S, 3.6 * S,
                     col("#1c1a17", "#8e978f")))
        else:                                     # plunger south or north
            north = dy > 0
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="%s" stroke="%s" stroke-width="1.5"/>'
                  % (X(bx + 1.6), Y(by + (1.8 if north else 0.8)), (bw - 3.2) * S, (bh - 2.6) * S,
                     col("#e8e8e8", "#c3c9c4"), col("#555", "#7d857f")))
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="1.5" fill="%s"/>'
                  % (X(bx + bw / 2 - 1.8), Y(by - 0.8 if north else by + bh - 2.6), 3.6 * S, 3.4 * S,
                     col("#1c1a17", "#8e978f")))
    elif lib.startswith("SD_Adafruit"):
        # the module lying flat, its card socket at the slot edge
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="%s" stroke="%s" stroke-width="1.5" opacity="0.92"/>'
              % (X(bx + 0.4), Y(by + 0.4), (bw - 0.8) * S, (bh - 0.8) * S, col("#2456d6", "#aab3ad"), col("#0f2c5c", "#7d857f")))
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="%s"/>'
              % (X(bx + bw - 16.0), Y(by + bh / 2 - 7.0), 15.0 * S, 14.0 * S, col("#e6e8ec", "#c3c9c4")))
        for p in fp["pads"]:
            s.add('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>'
                  % (X(p["at"][0]), Y(p["at"][1]), 0.8 * S, col("#d4ab47", "#b5bcb6")))
    elif lib.startswith("D_DO-41"):
        (x1, y1), (x2, y2) = pad(fp, "1"), pad(fp, "2")
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="2.4"/>'
              % (x1, y1, x2, y2, col("#b8b8b8", "#9aa39c")))
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        L, R = 2.6 * S, 1.35 * S                  # half length, radius
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="%s" stroke="%s" stroke-width="1.4"/>'
              % (mx - L, my - R, 2 * L, 2 * R, col("#2a2a2c", "#b7bfb9"), col("#000", "#7d857f")))
        side = -1 if x1 < x2 else 1               # the band at pad 1, the cathode
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
              % (mx + side * L * 0.62 - 0.45 * S, my - R, 0.9 * S, 2 * R, col("#dadada", "#e2e6e3")))
    elif lib.startswith("ESP32_DevKitC"):
        # two 1x19 headers, rows along x
        rows = {}
        for p in fp["pads"]:
            rows.setdefault(round(p["at"][1], 1), []).append(p["at"][0])
        for y, xs in rows.items():
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="%s"/>'
                  % (X(min(xs)) - 1.3 * S, Y(y) - 1.3 * S, (max(xs) - min(xs) + 2.6) * S, 2.6 * S,
                     col("#232323", "#8e978f")))
            for x in xs:
                s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
                      % (X(x) - 0.5 * S, Y(y) - 0.5 * S, 1.0 * S, 1.0 * S, col("#6b6b6b", "#b5bcb6")))
    elif lib.startswith("PinHeader"):
        xs = [p["at"][0] for p in fp["pads"]]; ys = [p["at"][1] for p in fp["pads"]]
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="1" fill="%s"/>'
              % (X(min(xs) - 1.27), Y(min(ys) - 1.27), (max(xs) - min(xs) + 2.54) * S,
                 (max(ys) - min(ys) + 2.54) * S, col("#232323", "#8e978f")))
        for x, y in zip(xs, ys):
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
                  % (X(x) - 0.4 * S, Y(y) - 0.4 * S, 0.8 * S, 0.8 * S, col("#d4ab47", "#b5bcb6")))

def board(s, g, usb_note=True):
    w, h = g["board"]["w"], g["board"]["h"]
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#dcebdf" stroke="#2f6b45" stroke-width="2"/>'
          % (X(0), Y(0), w * S, h * S))
    # the modules' outlines, as the silkscreen draws them
    for fp in g["footprints"]:
        bx, by, bw, bh = fp["bbox"]
        if fp["ref"] in ("U1", "U2", "U4"):
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="none" stroke="#5f8a6c" '
                  'stroke-width="1" stroke-dasharray="4 3" opacity="0.7"/>' % (X(bx), Y(max(by, 0)), bw * S, min(bh, h) * S))
    # the Nano's USB-C end, read off its rotation: drawn south, 180 = north
    nano = [f for f in g["footprints"] if f["ref"] == "U1"][0]
    usb_n = abs(nano.get("rot", 0)) % 360 == 180
    nb = nano["bbox"]
    if usb_note:
        s.text(X(nano["at"][0]), Y(0) + 16 if usb_n else Y(nb[1] + nb[3]) + 16, "USB-C this end", 12, "#2f6b45", 700, "middle")

def label(s, fp, txt, colour, placed):
    """A tag beside the part, clear of other tags."""
    bx, by, bw, bh = fp["bbox"]
    cx, cy = X(bx + bw / 2), Y(max(by, 0) + min(bh, 55) / 2)
    tw = 8.2 * len(txt) + 14
    for dx, dy in ((0, -1), (0, 1), (1, 0), (-1, 0), (1, -1), (-1, -1), (1, 1), (-1, 1)):
        tx = cx + dx * (bw * S / 2 + 18) - (tw / 2 if dx == 0 else (0 if dx > 0 else tw))
        ty = cy + dy * (min(bh, 55) * S / 2 + 20) - 11
        box = (tx, ty, tw, 22)
        if all(not (box[0] < b[0] + b[2] and b[0] < box[0] + box[2] and box[1] < b[1] + b[3] and b[1] < box[1] + box[3])
               for b in placed) and s.w - 4 > tx > 4 and ty > TOP + 4 and ty < s.h - 26:
            break
    placed.append(box)
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="22" rx="4" fill="%s" stroke="#1c1a17" stroke-width="1.2"/>'
          % (box[0], box[1], box[2], colour))
    s.text(box[0] + box[2] / 2, box[1] + 16, txt, 14, "#1c1a17", 900, "middle")

VALUE = {"R10": "R10 220Ω", "R11": "R11 220Ω", "R12": "R12 1kΩ",
         "C1": "C1 10n", "C2": "C2 10n", "C3": "C3 10n", "C4": "C4 10n", "C5": "C5 100n",
         "C6": "C6 1µ", "C10": "C10 47n", "C11": "C11 220n", "C12": "C12 220µF",
         "U3": "U3 socket", "U1": "U1 headers", "U2": "U2 headers", "J1": "J1", "J2": "J2",
         "J3": "J3", "SW4": "SW4 DISPLAY",
         "R13": "R13 10k", "R14": "R14 10k", "R15": "R15 1kΩ", "D1": "D1 1N5817",
         "JP1": "JP1", "U4": "U4 headers",
         "J5": "J5 microSD"}

def render(step_i):
    g = json.load(open(GEOM))
    fps = {f["ref"]: f for f in g["footprints"]}
    W = int(2 * M + g["board"]["w"] * S)
    H = int(TOP + 2 * M + g["board"]["h"] * S)
    s = Svg(W, H)
    s.add('<rect width="%d" height="%d" fill="#ffffff"/>' % (W, H))
    title, refs, note = STEPS[step_i]
    s.add('<rect x="0" y="0" width="%d" height="44" fill="#ffffff"/>' % W)
    for k, c in enumerate(("#d8262e", "#1e9b45", "#1f5fd0")):
        s.add('<rect x="%.1f" y="44" width="%.1f" height="6" fill="%s"/>' % (k * W / 3, W / 3 + 1, c))
    s.add('<rect x="14" y="9" width="27" height="27" rx="3" fill="#f2c21b"/>')
    s.text(27.5, 29, str(step_i + 1), 19, "#1c1a17", 900, "middle")
    s.text(52, 30, "STEP %d · %s" % (step_i + 1, title), 19, "#1c1a17", 900)
    s.text(W - 16, 29, note, 13, "#5b554a", 700, "end")
    board(s, g)
    done = set(r for t, rs, n in STEPS[:step_i] for r in rs)
    for fp in g["footprints"]:
        draw_pads(s, fp)
    for fp in g["footprints"]:
        if fp["ref"] in done:
            body(s, fp, "done")
    for r in refs:
        bx, by, bw, bh = fps[r]["bbox"]
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="6" fill="#f2c21b" opacity="0.33"/>'
              % (X(bx) - 4, Y(max(by, 0)) - 4, bw * S + 8, min(bh, 55.1) * S + 8))
    for r in refs:
        body(s, fps[r], "now")
    placed = []
    for r in refs:
        label(s, fps[r], VALUE.get(r, r), "#f2c21b", placed)
    return s.done()


# --- the board map: everything fitted, each part named by what it does ------
MAP = [
    ("U2", "RASPBERRY PI PICO", "keyboard bridge", "#1e9b45"),
    ("U1", "TANG NANO 20K", "the FPGA: the whole CoCo", "#1c1a17"),
    ("U3", "MCP3008", "joystick converter", "#f2c21b"),
    ("J1", "J1", "right joystick", "#d8262e"),
    ("J2", "J2", "left joystick", "#d8262e"),
    ("J3", "J3", "headphones", "#1f5fd0"),
]

def render_map():
    g = json.load(open(GEOM))
    fps = {f["ref"]: f for f in g["footprints"]}
    W = int(2 * M + g["board"]["w"] * S) + 250
    H = int(TOP + 2 * M + g["board"]["h"] * S) + 20
    s = Svg(W, H)
    s.add('<rect width="%d" height="%d" fill="#ffffff"/>' % (W, H))
    board(s, g, usb_note=False)
    for fp in g["footprints"]:
        draw_pads(s, fp)
    for fp in g["footprints"]:
        if fp["ref"] not in ("U1", "U2", "U4", "D1", "R13", "R14", "R15"):
            body(s, fp, "now")
    # the modules themselves, seated
    for ref, fill, edge in (("U2", "#c4e6cf", "#0f5a2a"), ("U1", "#cfdcd4", "#0c1c13")):
        bx, by, bw, bh = fps[ref]["bbox"]
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="5" fill="%s" stroke="%s" '
              'stroke-width="2" opacity="0.94"/>' % (X(bx + 0.4), Y(max(by, 0) + 0.2), (bw - 0.8) * S,
                                                    (min(bh, 55.1) - 0.4) * S, fill, edge))
    # the DevKitC, seated over D1 and R13-R15: its board, then the WROVER can
    # and the antenna past its east end (Espressif's drawing: 48.26 x 27.94
    # mm, the antenna 6.04 mm beyond)
    u4 = fps["U4"]
    rows = sorted(set(round(p["at"][1], 2) for p in u4["pads"]))
    xs = [p["at"][0] for p in u4["pads"]]
    x0 = min(xs) - 1.4                    # the micro-USB end, west
    cy = (rows[0] + rows[-1]) / 2
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="#1b1b1b" stroke="#000" '
          'stroke-width="2" opacity="0.94"/>' % (X(x0), Y(cy - 13.97), 48.26 * S, 27.94 * S))
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="#b9bec4" stroke="#6d7178"/>'
          % (X(x0 + 48.26 - 25.5), Y(cy - 9), 19.0 * S, 18.0 * S))
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="#2d2d2d" stroke="#000"/>'
          % (X(x0 + 48.26 - 6.5), Y(cy - 9), 12.5 * S, 18.0 * S))
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="#c9cdd3" stroke="#6d7178"/>'
          % (X(x0 - 0.9), Y(cy - 3.9), 5.0 * S, 7.8 * S))
    s.text(X(x0 + 14), Y(cy) - 4, "ESP32-DevKitC", 15, "#ffffff", 900, "middle")
    s.text(X(x0 + 14), Y(cy) + 14, "FujiNet", 11.5, "#d4f0d3", 700, "middle")
    # U3's chip in its socket
    bx, by, bw, bh = fps["U3"]["bbox"]
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="#2a2a2c"/>'
          % (X(bx + 1.4), Y(by + 2.2), (bw - 2.8) * S, (bh - 4.4) * S))
    # the module connectors
    # the module connectors, at whichever ends the footprints' rotation puts
    # them (the Nano is drawn USB-C south; the modules were briefly turned
    # round on 2026-09-28)
    nx = fps["U1"]["at"][0]
    px_ = (fps["U2"]["bbox"][0] + fps["U2"]["bbox"][2] / 2)
    usb_n = abs(fps["U1"].get("rot", 0)) % 360 == 180
    # the Pico is drawn micro-USB north: 0 degrees puts it beside the HDMI,
    # 180 (the board's way) at the south edge
    pico_n = abs(fps["U2"].get("rot", 0)) % 360 == 0
    top_y, bot_y = -2.2, 52.8
    usb_y, hdmi_y = (top_y, bot_y) if usb_n else (bot_y, top_y)
    micro_y = top_y if pico_n else bot_y
    lab = lambda y: Y(-2.2) - 6 if y == top_y else Y(58.6)
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#c9cdd3" stroke="#6d7178"/>'
          % (X(nx - 7.5), Y(hdmi_y), 15.0 * S, 4.2 * S))
    s.text(X(nx), lab(hdmi_y), "HDMI", 13, "#1c1a17", 900, "middle")
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#c9cdd3" stroke="#6d7178"/>'
          % (X(nx - 4.2), Y(usb_y), 8.4 * S, 3.4 * S))
    s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#c9cdd3" stroke="#6d7178"/>'
          % (X(px_ - 3.9), Y(micro_y), 7.8 * S, 3.6 * S))
    s.text(X(nx) + (0 if usb_n else 20), lab(usb_y), "USB-C: power", 13, "#1c1a17", 900, "middle")
    s.text(X(px_) - (0 if micro_y == top_y else 10), lab(micro_y), "micro-USB: keyboard", 13, "#1c1a17", 900, "middle")
    for ref, name, what, col in MAP:
        bx, by, bw, bh = fps[ref]["bbox"]
        cx, cy = X(bx + bw / 2), Y(max(by, 0) + min(bh, 55) / 2)
        if ref in ("U1", "U2"):
            s.text(cx, cy - 6, name, 15, "#1c1a17", 900, "middle",
                   extra='transform="rotate(-90 %.1f %.1f)"' % (cx, cy - 6))
            s.text(cx + 18, cy, what, 11.5, "#3d3a34", 700, "middle",
                   extra='transform="rotate(-90 %.1f %.1f)"' % (cx + 18, cy))
    # the east-side parts get tags out to the right, with leaders
    tags = [("J1", "J1 · RIGHT JOYSTICK", "#d8262e"), ("J2", "J2 · LEFT JOYSTICK", "#d8262e"),
            ("C2", "C1–C4 · joystick filters", "#e39a33"),
            ("U3", "U3 · MCP3008 converter", "#f2c21b"), ("J3", "J3 · HEADPHONES", "#1f5fd0"),
            ("C6", "C5, C6 · converter supply", "#e39a33"),
            ("C12", "R10–R12, C10–C12 · audio filter", "#7fa7e8"),
            ("J5", "J5 · microSD card", "#7fa7e8"),
            ("SW4", "SW4 · DISPLAY", "#f07a18"),
            ("JP1", "JP1 · FujiNet speed jumper", "#f2c21b"),
            ("D1", "D1, R13–R15 · under the DevKitC", "#b7bfb9")]
    # top to bottom, so the leaders do not cross
    tags.sort(key=lambda t: fps[t[0]]["bbox"][1] + fps[t[0]]["bbox"][3] / 2)
    tx = X(g["board"]["w"]) + 24
    ty0 = Y(2)
    for k, (ref, txt, col) in enumerate(tags):
        bx, by, bw, bh = fps[ref]["bbox"]
        px, py = X(bx + bw / 2), Y(max(by, 0) + min(bh, 55) / 2)
        ty = ty0 + k * 44
        s.add('<polyline points="%.1f,%.1f %.1f,%.1f %.1f,%.1f" fill="none" stroke="#1c1a17" '
              'stroke-width="1.4" stroke-dasharray="3 2"/>' % (px, py, tx - 14, ty, tx, ty))
        s.add('<circle cx="%.1f" cy="%.1f" r="3.5" fill="#1c1a17"/>' % (px, py))
        s.add('<rect x="%.1f" y="%.1f" width="232" height="26" rx="4" fill="%s" stroke="#1c1a17" '
              'stroke-width="1.2"/>' % (tx, ty - 13, col))
        s.text(tx + 8, ty + 5, txt, 12.5, "#1c1a17" if col not in ("#d8262e", "#1f5fd0") else "#ffffff", 900)
    return s.done()


# --- the joystick socket holes: what each one is, and where it goes ---------
# Every hole of J1 and J2 drawn where the board has it, coloured with the wire
# a Tandy joystick cable carries on that signal, from the top and from the
# solder side.  The signal comes from the pad's own net in board_geometry.json,
# so a socket that moves or a net that changes redraws itself -- and SOCKET
# below is checked against those nets, so the figure cannot quietly disagree
# with the copper.
#   net suffix -> (short label, Tandy pin, Tandy wire colour, swatch, ink)
SIGNAL = {
    "X":     ("X",      "1", "yellow", "#f2c21b", "#1c1a17"),
    "Y":     ("Y",      "2", "green",  "#1e9b45", "#ffffff"),
    "GND":   ("GND",    "3", "black",  "#1b1b1b", "#ffffff"),
    "FIRE":  ("FIRE",   "4", "red",    "#d8262e", "#ffffff"),
    "V+":    ("POWER",  "5", "white",  "#f4f1e8", "#1c1a17"),
    "FIRE2": ("FIRE 2", "6", "none",   "#f07a18", "#1c1a17"),
    "SHELL": ("SHIELD", "shell", "none", "#8e8e8e", "#ffffff"),
}
# Lumberg hole -> signal, as the silkscreen prints it (1=V+ 2=GND 3=X /
# 4=FIRE 5=Y 8=FIRE2) and as the owner buzzed a real socket out, 2026-09-27.
SOCKET = {"1": "V+", "2": "GND", "3": "X", "4": "FIRE", "5": "Y", "8": "FIRE2",
          "E1": "SHELL", "E2": "SHELL"}

def _hole_signal(ref, pad):
    """The signal on a socket hole, from its net -- and a check that it is the
    one SOCKET (and so the silkscreen) says."""
    net = pad["net"]
    side = "1" if ref == "J1" else "2"
    got = {"+3V3": "V+", "GND": "GND", "JOY%s_X" % side: "X", "JOY%s_Y" % side: "Y",
           ("FIRE_R" if ref == "J1" else "FIRE_L"): "FIRE",
           # REV 6: FIRE 2 has its own net and FPGA pin (NETLIST.md)
           ("FIRE2_R" if ref == "J1" else "FIRE2_L"): "FIRE2"}.get(net)
    want = SOCKET[pad["num"]]
    if want == "SHELL" and got == "GND":
        got = "SHELL"
    assert got == want, ("socket hole disagrees with the board", ref, pad["num"], net, want)
    return want

def _nano_label(pad_no):
    """A Tang Nano footprint pad as the pin number printed on the module."""
    import gen_breadboard as gb
    n = int(pad_no)
    return gb.HDR_A[n - 1] if n <= 20 else gb.HDR_B[n - 21]

def _goes_to(g, ref, sig):
    fps = {f["ref"]: f for f in g["footprints"]}
    net = [p for p in fps[ref]["pads"] if SOCKET[p["num"]] == sig][0]["net"]
    on = [(f["ref"], p["num"]) for f in g["footprints"] for p in f["pads"] if p["net"] == net]
    if sig in ("X", "Y"):
        ch = [n for r, n in on if r == "U3"]
        cap = [r for r, n in on if r.startswith("C")]
        assert len(ch) == 1 and len(cap) == 1, (ref, sig, on)
        k = int(ch[0]) - 1
        return "MCP3008 pin %s (CH%d) &rarr; <code>JOYSTK(%d)</code>; %s 10&nbsp;nF to ground" % (ch[0], k, k, cap[0])
    if sig in ("FIRE", "FIRE2"):
        nano = [n for r, n in on if r == "U1"]
        assert len(nano) == 1, (ref, sig, on)
        # each button has a pin of its own: the other hole is not on this net
        assert not any(r == ref and n == ("8" if sig == "FIRE" else "4") for r, n in on), (ref, sig, on)
        return "Tang Nano pin %s" % _nano_label(nano[0])
    if sig == "V+":
        assert ("U1", "19") in on and ("U3", "16") in on, on
        return "the 3.3&nbsp;V rail: Nano 3V3, MCP3008 VDD"
    return "ground" if sig == "GND" else "ground, through the metal shell &mdash; a Deluxe returns its fire button this way"

def hole_table_html():
    g = json.load(open(GEOM))
    fps = {f["ref"]: f for f in g["footprints"]}
    for ref in ("J1", "J2"):
        for p in fps[ref]["pads"]:
            _hole_signal(ref, p)
    rows = []
    for hole in ("1", "2", "3", "4", "5", "8", "E1 E2"):
        sig = SOCKET[hole.split()[0]]
        name, tpin, wire, sw, ink = SIGNAL[sig]
        tandy = ("pin %s &middot; <b>%s</b> wire" % (tpin, wire) if wire != "none" else
                 ("pin 6 &middot; no wire on a 26-3008" if sig == "FIRE2" else "plug shell"))
        rows.append('<tr><td class="pn%s"><span style="background:%s">%s</span></td><td><b>%s</b></td>'
                    '<td>%s</td><td>%s</td><td>%s</td></tr>'
                    % (" lt" if ink != "#ffffff" else "", sw, hole.replace(" ", "/"), name, tandy,
                       _goes_to(g, "J1", sig), _goes_to(g, "J2", sig)))
    return ('<table class="mcp holes">\n<tr><th>Hole</th><th>Signal</th><th>Tandy plug</th>'
            '<th>J1, right joystick &mdash; goes to</th><th>J2, left joystick &mdash; goes to</th></tr>\n'
            '%s\n</table>' % "\n".join(rows))

def render_holes():
    g = json.load(open(GEOM))
    fps = {f["ref"]: f for f in g["footprints"]}
    x0, x1, y0, y1 = 51.0, 100.0, -0.6, 19.6          # mm: the north strip
    K = 22.0                                             # px per mm
    PW, PH = (x1 - x0) * K, (y1 - y0) * K
    LM, W = 40.0, int((x1 - x0) * K + 80)
    top1 = 120.0
    top2 = top1 + PH + 110
    H = int(top2 + PH + 250)
    s = Svg(W, H)
    s.add('<rect width="%d" height="%d" fill="#ffffff"/>' % (W, H))
    s.add('<rect x="0" y="0" width="%d" height="44" fill="#ffffff"/>' % W)
    for k, c in enumerate(("#d8262e", "#1e9b45", "#1f5fd0")):
        s.add('<rect x="%.1f" y="44" width="%.1f" height="6" fill="%s"/>' % (k * W / 3, W / 3 + 1, c))
    s.text(20, 30, "THE JOYSTICK SOCKET HOLES — WHAT EACH ONE CARRIES", 20, "#1c1a17", 900)
    s.text(W - 20, 29, "colors = Tandy joystick cable", 13, "#5b554a", 700, "end")

    def panel(top, mirror, title, sub):
        def px(mm):
            return LM + ((x1 - mm) if mirror else (mm - x0)) * K
        def py(mm):
            return top + (mm - y0) * K
        s.text(LM, top - 38, title, 19, "#1c1a17", 900)
        s.text(LM, top - 16, sub, 13.5, "#5b554a", 600)
        s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
              % (LM, py(0), PW, PH - (0 - y0) * K, "#dcebdf" if not mirror else "#dcebdf"))
        s.add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#1c1a17" stroke-width="3"/>'
              % (LM, py(0), LM + PW, py(0)))
        s.text(LM + PW / 2, py(0) - 6, "NORTH EDGE — the joysticks plug in from this side", 12, "#1c1a17", 800, "middle")
        for ref, what in (("J1", "J1 · RIGHT JOYSTICK (JK1)"), ("J2", "J2 · LEFT JOYSTICK (JK2)")):
            fp = fps[ref]
            cx = fp["at"][0]
            a, b = px(cx - 10.5), px(cx + 10.5)
            s.add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="none" stroke="#5f8a6c" '
                  'stroke-width="1.6" stroke-dasharray="6 4"/>' % (min(a, b), py(0.2), abs(b - a), 18.6 * K))
            s.text(px(cx), py(8.2), what, 15, "#1c1a17", 900, "middle")
            for p in fp["pads"]:
                sig = _hole_signal(ref, p)
                name, tpin, wire, sw, ink = SIGNAL[sig]
                hx, hy = px(p["at"][0]), py(p["at"][1])
                r = (1.45 if p["num"] in ("E1", "E2") else 1.05) * K
                shape = ('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3"' % (hx - r, hy - r, 2 * r, 2 * r)
                         if p["num"] == "1" else '<circle cx="%.1f" cy="%.1f" r="%.1f"' % (hx, hy, r))
                s.add(shape + ' fill="%s" stroke="#1c1a17" stroke-width="2.5"/>' % sw)
                s.text(hx, hy + 6.5, p["num"], 17 if len(p["num"]) == 1 else 13, ink, 900, "middle")
                # the label, placed where it cannot meet a neighbour
                num = p["num"]
                east = (p["at"][0] > cx) != mirror      # drawn to the right of the socket centre
                if num in ("1", "2", "3"):
                    lx, ly, anc = hx, hy - r - 20, "middle"
                elif num in ("4", "5"):
                    lx, ly, anc = (hx + r + 8, hy + 5, "start") if east else (hx - r - 8, hy + 5, "end")
                elif num == "8":
                    lx, ly, anc = hx, hy + r + 18, "middle"
                else:
                    lx, ly, anc = hx, hy + r + 17, "middle"
                s.text(lx, ly, name, 13.5, "#1c1a17", 900, anc)
                if num in ("1", "2", "3"):
                    s.text(lx, ly - 15, "Tandy %s" % tpin, 10.5, "#3d3a34", 700, anc)
                elif num in ("4", "5"):
                    s.text(lx, ly + 13, "Tandy %s" % tpin, 10.5, "#3d3a34", 700, anc)
                elif num == "8":
                    s.text(lx + 44, ly, "(Tandy 6)", 10.5, "#3d3a34", 700, "start")
    panel(top1, False, "FROM THE TOP — the parts side, as the silkscreen reads",
          "Square pad = hole 1.  Dashed = the socket's outline.  J1 is on the left here, but it is the RIGHT port seen from outside the case.")
    panel(top2, True, "FROM UNDERNEATH — the solder side, board turned over left to right",
          "The same holes mirrored: J2 is now on the left.  This is the side you solder and buzz out.")
    # the key
    y = top2 + PH + 60
    s.text(LM, y - 22, "THE KEY — Tandy's own cable colors (26-3008 and Deluxe)", 15, "#1c1a17", 900)
    for k, sig in enumerate(("X", "Y", "GND", "FIRE", "V+", "FIRE2", "SHELL")):
        name, tpin, wire, sw, ink = SIGNAL[sig]
        x, yy = LM + (k % 4) * 270, y + (k // 4) * 46
        s.add('<rect x="%.1f" y="%.1f" width="26" height="26" rx="4" fill="%s" stroke="#1c1a17" stroke-width="2"/>'
              % (x, yy - 4, sw))
        s.text(x + 34, yy + 8, name, 14, "#1c1a17", 900)
        sub = ("%s wire · Tandy pin %s" % (wire, tpin) if wire != "none" else
               ("centre pin 6, Deluxe sticks only" if sig == "FIRE2" else "the metal lugs · ground"))
        s.text(x + 34, yy + 25, sub, 12, "#5b554a", 700)
    y += 46
    s.text(LM, y + 66, "Holes are Lumberg's numbers, the same as the silkscreen (1=V+ 2=GND 3=X / 4=FIRE 5=Y 8=FIRE2); "
           "the small \"Tandy\" numbers are the plug's.", 12.5, "#1c1a17", 700)
    s.text(LM, y + 88, "Colors are Tandy's.  Other makers' sticks differ — go by the function, "
           "and buzz the stick out if its leads are not these colors.", 12.5, "#b0201f", 700)
    return s.done()

def main():
    os.makedirs(OUT, exist_ok=True)
    for i in range(len(STEPS)):
        p = os.path.join(OUT, "asm_step%d.svg" % (i + 1))
        with open(p, "w") as fh:
            fh.write(render(i))
        print("wrote", os.path.relpath(p))
    p = os.path.join(OUT, "board_map.svg")
    with open(p, "w") as fh:
        fh.write(render_map())
    print("wrote", os.path.relpath(p))
    p = os.path.join(OUT, "joy_socket_holes.svg")
    with open(p, "w") as fh:
        fh.write(render_holes())
    hole_table_html()
    print("wrote", os.path.relpath(p), "-- every hole checked against its net")

if __name__ == "__main__":
    main()
