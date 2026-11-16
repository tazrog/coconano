"""art.py -- APEX GP's pictures, drawn here in Python as 8-bit palette images.

Everything is pixel art at the size it is shown nearest the camera on the
320 x 180 screen; the far sizes are scaled down from it by build.py.  Index 0
is the blitter's transparent key, so no picture uses it as a colour.
"""
import math
import random
from PIL import Image, ImageDraw

# --- the palette ------------------------------------------------------------------
# 0-15 are the text layer's colours (TXTPAL = 0); 16-255 are given out by name.
TEXT = [(0, 0, 0), (255, 255, 255), (255, 230, 40), (240, 40, 40),
        (80, 230, 255), (60, 220, 80), (255, 140, 20), (170, 170, 170),
        (20, 40, 160), (230, 60, 230), (120, 170, 255), (80, 80, 80),
        (255, 150, 170), (170, 255, 80), (150, 90, 40), (255, 255, 200)]
PAL = list(TEXT)
NAMES = {}


def col(name, rgb=None):
    """The palette index of a named colour (made the first time it is named)."""
    if name not in NAMES:
        assert rgb is not None, name
        assert len(PAL) < 256, 'palette full'
        NAMES[name] = len(PAL)
        PAL.append(tuple(rgb))
    return NAMES[name]


def ramp(name, a, b, n):
    """n colours from a to b, named name0 .. name(n-1)."""
    return [col('%s%d' % (name, i), tuple(round(a[k] + (b[k] - a[k]) * i / max(1, n - 1)) for k in range(3)))
            for i in range(n)]


INK = col('ink', (12, 12, 16))
WHITE = col('white', (250, 250, 250))
# the road and the grass
GRASS = [col('grass0', (40, 150, 40)), col('grass1', (32, 128, 34))]
ASPH = [col('asph0', (112, 112, 120)), col('asph1', (104, 104, 112))]
KERB = [col('kerbr', (224, 32, 32)), col('kerbw', (240, 240, 240))]
LINE = col('line', (236, 236, 236))
CHK = [col('chkb', (20, 20, 20)), col('chkw', (245, 245, 245))]

# --- a 5 x 7 font for the billboards and the title ----------------------------------
FONT5 = {
    'A': '01110 10001 10001 11111 10001 10001 10001', 'B': '11110 10001 10001 11110 10001 10001 11110',
    'C': '01111 10000 10000 10000 10000 10000 01111', 'D': '11110 10001 10001 10001 10001 10001 11110',
    'E': '11111 10000 10000 11110 10000 10000 11111', 'F': '11111 10000 10000 11110 10000 10000 10000',
    'G': '01111 10000 10000 10011 10001 10001 01111', 'H': '10001 10001 10001 11111 10001 10001 10001',
    'I': '11111 00100 00100 00100 00100 00100 11111', 'K': '10001 10010 10100 11000 10100 10010 10001',
    'L': '10000 10000 10000 10000 10000 10000 11111', 'M': '10001 11011 10101 10101 10001 10001 10001',
    'N': '10001 11001 10101 10011 10001 10001 10001', 'O': '01110 10001 10001 10001 10001 10001 01110',
    'P': '11110 10001 10001 11110 10000 10000 10000', 'R': '11110 10001 10001 11110 10100 10010 10001',
    'S': '01111 10000 10000 01110 00001 00001 11110', 'T': '11111 00100 00100 00100 00100 00100 00100',
    'U': '10001 10001 10001 10001 10001 10001 01110', 'V': '10001 10001 10001 10001 10001 01010 00100',
    'W': '10001 10001 10001 10101 10101 10101 01010', 'X': '10001 10001 01010 00100 01010 10001 10001',
    'Y': '10001 10001 01010 00100 00100 00100 00100', 'Z': '11111 00001 00010 00100 01000 10000 11111',
    '0': '01110 10011 10101 10101 10101 11001 01110', '1': '00100 01100 00100 00100 00100 00100 01110',
    '2': '01110 10001 00001 00010 00100 01000 11111', '3': '11110 00001 00001 01110 00001 00001 11110',
    '4': '00010 00110 01010 10010 11111 00010 00010', '5': '11111 10000 11110 00001 00001 10001 01110',
    '6': '01110 10000 10000 11110 10001 10001 01110', '7': '11111 00001 00010 00100 01000 01000 01000',
    '8': '01110 10001 10001 01110 10001 10001 01110', '9': '01110 10001 10001 01111 00001 00001 01110',
    ' ': '00000 00000 00000 00000 00000 00000 00000', '-': '00000 00000 00000 11111 00000 00000 00000',
    '.': '00000 00000 00000 00000 00000 01100 01100', '!': '00100 00100 00100 00100 00100 00000 00100',
}


def text5(img, x, y, s, c, sc=1, bold=False):
    px = img.load()
    for ch in s:
        rows = FONT5[ch].split()
        for r, bits in enumerate(rows):
            for k, b in enumerate(bits):
                if b == '1':
                    for dy in range(sc):
                        for dx in range(sc + (1 if bold else 0)):
                            xx, yy = x + k * sc + dx, y + r * sc + dy
                            if 0 <= xx < img.width and 0 <= yy < img.height:
                                px[xx, yy] = c
        x += 6 * sc
    return x


def text5w(s, sc=1):
    return len(s) * 6 * sc - sc


def new(w, h):
    return Image.new('P', (w, h), 0)


def rect(d, x0, y0, x1, y1, c):
    d.rectangle([x0, y0, x1, y1], fill=c)


# --- the cars, seen from behind ----------------------------------------------------
CAR_W, CAR_H = 72, 40
LIVERIES = {
    # body, body dark, body light, wing, wing text
    'player': ((228, 30, 30), (150, 14, 20), (255, 110, 100), (250, 250, 250), (228, 30, 30)),
    'yellow': ((250, 205, 30), (180, 140, 10), (255, 240, 140), (30, 30, 30), (250, 205, 30)),
    'blue':   ((40, 90, 230), (20, 45, 140), (120, 160, 255), (250, 250, 250), (40, 90, 230)),
    'green':  ((30, 170, 80), (14, 100, 44), (120, 230, 150), (250, 220, 40), (14, 100, 44)),
    'purple': ((150, 60, 210), (85, 30, 130), (205, 140, 255), (250, 250, 250), (150, 60, 210)),
}


def car(livery, steer=0, phase=0):
    """A car from behind.  steer -1 left, 0, +1 right; phase turns the tyres."""
    body, dark, light, wing, wtext = LIVERIES[livery]
    B = col(livery + '_b', body)
    D = col(livery + '_d', dark)
    L = col(livery + '_l', light)
    WG = col(livery + '_w', wing)
    WT = col(livery + '_t', wtext)
    TY = col('tyre', (30, 30, 34))
    TH = col('tyre_hi', (70, 70, 78))
    TG = col('tyre_gr', (14, 14, 16))
    GB = col('gearbox', (60, 60, 66))
    MT = col('metal', (150, 150, 160))
    SH = col('shadow', (60, 60, 66))
    HL = col('helmet', (250, 250, 250))
    VI = col('visor', (30, 40, 70))
    RL = col('rainlight', (255, 60, 60))
    EX = col('exhaust', (90, 90, 96))
    img = new(CAR_W, CAR_H)
    d = ImageDraw.Draw(img)
    s = steer
    cx = 36 + s * 2                       # the body's middle moves with the steering
    # shadow on the road
    d.ellipse([3, 33, 68, 39], fill=SH)
    # front tyres peek out, on the side the car turns to
    if s:
        fx = 4 if s < 0 else 56
        rect(d, fx, 16, fx + 11, 28, TY)
        rect(d, fx + 2, 17, fx + 9, 18, TH)
    # rear tyres: big, rounded, treads that move
    for x0 in (0, 54):
        dy = (-1 if (s < 0 and x0 == 0) or (s > 0 and x0 == 54) else 0)
        d.rounded_rectangle([x0, 15 + dy, x0 + 17, 37 + dy], radius=4, fill=TY)
        for k in range(17 + dy, 36 + dy, 4):
            yy = k + (2 if phase else 0)
            if yy < 36 + dy:
                rect(d, x0 + 2, yy, x0 + 15, yy, TG)
        rect(d, x0 + 3, 16 + dy, x0 + 14, 16 + dy, TH)
    # suspension
    d.line([cx - 9, 24, 15, 22], fill=MT)
    d.line([cx - 9, 28, 15, 31], fill=MT)
    d.line([cx + 9, 24, 56, 22], fill=MT)
    d.line([cx + 9, 28, 56, 31], fill=MT)
    # the body / engine cover
    d.polygon([(cx - 13, 30), (cx - 10, 13), (cx + 10, 13), (cx + 13, 30)], fill=B)
    d.polygon([(cx - 10, 30), (cx - 7, 15), (cx - 4, 15), (cx - 6, 30)], fill=L)
    d.polygon([(cx + 6, 30), (cx + 4, 15), (cx + 7, 15), (cx + 10, 30)], fill=D)
    # sidepods
    rect(d, cx - 18, 21, cx - 13, 29, D)
    rect(d, cx + 13, 21, cx + 18, 29, D)
    # helmet over the engine cover
    d.ellipse([cx - 6, 7, cx + 6, 18], fill=HL)
    rect(d, cx - 5, 10, cx + 5, 12, VI)
    d.line([cx - 6, 14, cx + 6, 14], fill=B)
    # gearbox, diffuser, exhausts, the rain light
    rect(d, cx - 10, 30, cx + 10, 35, GB)
    for k in range(cx - 9, cx + 10, 3):
        rect(d, k, 33, k, 35, INK)
    rect(d, cx - 6, 27, cx - 4, 29, EX)
    rect(d, cx + 4, 27, cx + 6, 29, EX)
    rect(d, cx - 1, 31, cx + 1, 32, RL)
    # the rear wing on its pillars
    rect(d, cx - 2, 6, cx - 1, 13, GB)
    rect(d, cx + 1, 6, cx + 2, 13, GB)
    rect(d, cx - 22, 0, cx + 22, 6, WG)
    rect(d, cx - 22, 6, cx + 22, 6, D)
    rect(d, cx - 24, 0, cx - 22, 9, D)
    rect(d, cx + 22, 0, cx + 24, 9, D)
    label = {'player': 'APEX', 'yellow': 'NANO', 'blue': '6809', 'green': 'TANG', 'purple': 'HDMI'}[livery]
    text5(img, cx - text5w(label) // 2, 0, label, WT)
    return img


def explosion(frame, n=8):
    """A burst of fire and smoke over the car, frame 0..n-1."""
    w, h = 96, 72
    img = new(w, h)
    d = ImageDraw.Draw(img)
    rnd = random.Random(1234)
    FIRE = ramp('fire', (255, 250, 200), (255, 70, 0), 5)
    SMOKE = ramp('smoke', (130, 120, 115), (50, 46, 46), 4)
    t = frame / (n - 1)
    # debris
    for k in range(26):
        a = rnd.uniform(math.pi * 1.05, math.pi * 1.95)
        v = rnd.uniform(14, 44)
        px = 48 + math.cos(a) * v * t * 1.1
        py = 62 + math.sin(a) * v * t * 1.3 + 30 * t * t
        if 0 <= px < w - 2 and 0 <= py < h - 2:
            c = [INK, col('metal', (150, 150, 160)), col('player_b', (228, 30, 30))][k % 3]
            rect(d, int(px), int(py), int(px) + 1, int(py) + 1, c)
    # puffs: fire turning into smoke as they grow
    for k in range(14):
        a = rnd.uniform(math.pi, 2 * math.pi)
        r0 = rnd.uniform(0, 18)
        x = 48 + math.cos(a) * r0 * (0.4 + t)
        y = 56 + math.sin(a) * r0 * (0.4 + t) * 0.8 - 18 * t
        rad = (5 + rnd.uniform(0, 7)) * (0.5 + 1.2 * t)
        heat = 1 - t * 1.4 + rnd.uniform(-0.2, 0.2)
        if heat > 0:
            pal = FIRE
            levels = [(1.0, pal[4]), (0.75, pal[3]), (0.5, pal[2]), (0.3, pal[1]), (0.15, pal[0])]
            for f, c in levels:
                rr = rad * f * (0.6 + 0.4 * heat)
                d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=c)
        else:
            c = SMOKE[min(3, int(-heat * 4))]
            d.ellipse([x - rad, y - rad, x + rad, y + rad], fill=c)
    return img


# --- the signs beside the road ------------------------------------------------------
SIGN_W, SIGN_H = 84, 64


def billboard(kind):
    img = new(SIGN_W, SIGN_H)
    d = ImageDraw.Draw(img)
    POST = col('post', (90, 90, 96))
    POSTD = col('postd', (50, 50, 56))
    # two posts
    for x in (14, 66):
        rect(d, x, 30, x + 3, 63, POST)
        rect(d, x + 3, 30, x + 3, 63, POSTD)
    if kind == 'tang09':
        bg, fg, fr = col('bb_blue', (20, 60, 200)), WHITE, col('bb_yel', (255, 220, 30))
        rect(d, 0, 0, 83, 35, fr)
        rect(d, 3, 3, 80, 32, bg)
        x = 42 - text5w('TANG09', 2) // 2
        text5(img, x, 6, 'TANG09', fg, 2, bold=True)
        text5(img, 42 - text5w('COMPUTER') // 2, 24, 'COMPUTER', fr)
    elif kind == 'cpu':
        bg, fg = col('bb_red', (210, 30, 30)), col('bb_yel', (255, 220, 30))
        rect(d, 0, 0, 83, 35, WHITE)
        rect(d, 2, 2, 81, 33, bg)
        text5(img, 42 - text5w('6809', 3) // 2, 4, '6809', fg, 3, bold=True)
        text5(img, 42 - text5w('8 BIT POWER') // 2, 26, '8 BIT POWER', WHITE)
    elif kind == 'nano':
        bg = col('bb_grn', (20, 130, 60))
        rect(d, 0, 0, 83, 35, INK)
        rect(d, 2, 2, 81, 33, bg)
        text5(img, 42 - text5w('NANO', 2) // 2, 5, 'NANO', WHITE, 2, bold=True)
        text5(img, 42 - text5w('FPGA RACING') // 2, 23, 'FPGA RACING', col('bb_yel', (255, 220, 30)))
    elif kind in ('left', 'right'):
        # chevrons: black on yellow, pointing the way the road turns
        Y = col('chev_y', (255, 210, 0))
        rect(d, 0, 2, 83, 33, INK)
        rect(d, 2, 4, 81, 31, Y)
        for k in range(4):
            x0 = 8 + k * 18
            if kind == 'left':
                pts = [(x0 + 12, 7), (x0 + 4, 18), (x0 + 12, 29), (x0 + 6, 29), (x0 - 2, 18), (x0 + 6, 7)]
            else:
                pts = [(x0 + 2, 7), (x0 + 10, 18), (x0 + 2, 29), (x0 + 8, 29), (x0 + 16, 18), (x0 + 8, 7)]
            d.polygon(pts, fill=INK)
    elif kind == 'lights':
        # the start gantry's lights board (lit by the game with the text layer)
        rect(d, 8, 0, 75, 35, INK)
        for k in range(4):
            d.ellipse([12 + k * 16, 10, 24 + k * 16, 22], fill=col('lamp_off', (70, 20, 20)))
    return img


def tree():
    img = new(SIGN_W, SIGN_H)
    d = ImageDraw.Draw(img)
    T = col('trunk', (110, 70, 30))
    G = ramp('leaf', (90, 200, 70), (20, 90, 30), 4)
    rect(d, 38, 40, 45, 63, T)
    rnd = random.Random(7)
    for layer, c in enumerate(G[::-1]):
        for k in range(10):
            x = 42 + rnd.uniform(-26, 26) * (1 - layer * 0.15)
            y = 26 + rnd.uniform(-20, 14) - layer * 2
            r = rnd.uniform(9, 14) * (1 - layer * 0.12)
            d.ellipse([x - r, y - r, x + r, y + r], fill=c)
    return img


# --- the sky and the mountains, round 360 degrees ---------------------------------
PAN_W = 1024          # one turn
PAN_H = 56            # screen rows 16-71
PAN_Y = 16


def panorama():
    W = PAN_W
    img = new(W, PAN_H)
    px = img.load()
    rnd = random.Random(42)
    # sky: a gradient in bands
    SKY = ramp('sky', (40, 110, 230), (170, 215, 255), 8)
    for y in range(PAN_H):
        c = SKY[min(7, y * 8 // 46)]
        for x in range(W):
            px[x, y] = c
    # clouds
    CL = [col('cloud', (250, 250, 255)), col('cloud_s', (205, 220, 240))]
    d = ImageDraw.Draw(img)
    for k in range(9):
        x = rnd.randrange(W)
        y = rnd.randrange(2, 14)
        for j in range(5):
            w = rnd.randrange(10, 26)
            h = rnd.randrange(3, 6)
            xx = x + rnd.randrange(-14, 14)
            yy = y + rnd.randrange(-2, 3)
            for off in (0, -W):
                d.ellipse([xx + off, yy + 1, xx + w + off, yy + h + 1], fill=CL[1])
                d.ellipse([xx + off, yy, xx + w + off, yy + h], fill=CL[0])

    def ridge(seed, base, amp, rough):
        r = random.Random(seed)
        n = 32
        pts = [r.uniform(0, 1) for _ in range(n)]
        out = []
        for x in range(W):
            f = x * n / W
            i = int(f)
            t = f - i
            a, b = pts[i % n], pts[(i + 1) % n]
            v = a + (b - a) * (3 * t * t - 2 * t * t * t)
            v += rough * math.sin(x * 0.21 + seed) * math.sin(x * 0.053 + seed * 2)
            out.append(base - amp * v)
        return out

    # far mountains: blue-grey with snow on the high parts
    FAR = col('mtn_far', (110, 120, 170))
    FARS = col('mtn_fars', (90, 98, 150))
    SNOW = col('snow', (240, 245, 255))
    hf = ridge(3, 44, 30, 0.12)
    for x in range(W):
        top = int(hf[x])
        shade = FARS if hf[x] > hf[x - 1] else FAR       # the slopes facing away are darker
        for y in range(max(0, top), PAN_H):
            px[x, y] = shade
        if top < 24:
            for y in range(max(0, top), min(PAN_H, top + (24 - top) // 2 + 1)):
                px[x, y] = SNOW
    # near hills: green, with a treeline
    NEAR = col('hill', (40, 110, 50))
    NEARD = col('hill_d', (28, 84, 38))
    hn = ridge(11, 54, 14, 0.25)
    for x in range(W):
        top = int(hn[x])
        for y in range(max(0, top), PAN_H):
            px[x, y] = NEARD if (y - top) > 3 and (x // 3 + y) % 5 == 0 else NEAR
        if x % 5 == 0 and top > 2:
            px[x, top - 1] = NEARD
            px[x, top - 2] = NEARD
    # the horizon line: a dark band where the grass meets the hills
    for x in range(W):
        px[x, PAN_H - 1] = NEARD
    # the city on the far side of the circuit: small grey towers
    TW = [col('tower', (150, 150, 165)), col('tower_d', (115, 115, 130)), col('window', (250, 230, 120))]
    x = 600
    while x < 760:
        w = rnd.randrange(5, 11)
        h = rnd.randrange(8, 20)
        top = PAN_H - 4 - h
        for xx in range(x, x + w):
            for y in range(top, PAN_H - 4):
                px[xx % W, y] = TW[0] if xx - x < w - 2 else TW[1]
        for y in range(top + 2, PAN_H - 6, 3):
            for xx in range(x + 1, x + w - 2, 2):
                px[xx % W, y] = TW[2]
        x += w + rnd.randrange(0, 4)
    # the wrap: 320 more columns, the first ones again
    full = new(W + 320, PAN_H)
    full.paste(img, (0, 0))
    full.paste(img.crop((0, 0, 320, PAN_H)), (W, 0))
    return full


# --- the title's big letters --------------------------------------------------------
def title_logo():
    """'APEX GP' in big italic letters, for the title screen."""
    s = 'APEX GP'
    sc = 5
    w = text5w(s, sc) + 24
    h = 7 * sc + 8
    img = new(w, h)
    flat = new(w, h)
    text5(flat, 4, 2, s, 1, sc, bold=True)
    fp = flat.load()
    p = img.load()
    O = col('logo_o', (120, 10, 10))
    G = ramp('logo', (255, 240, 80), (255, 90, 0), 5)
    for y in range(h):
        sh = (h - y) // 3                  # italic
        for x in range(w):
            if fp[x, y]:
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (2, 2), (1, 2)):
                    xx, yy = x + sh + dx, y + dy
                    if 0 <= xx < w and 0 <= yy < h and not fp[min(w - 1, max(0, xx - sh)), yy] and p[xx, yy] == 0:
                        p[xx, yy] = O
    for y in range(h):
        sh = (h - y) // 3
        for x in range(w):
            if fp[x, y] and x + sh < w:
                p[x + sh, y] = G[min(4, (y - 2) * 5 // (7 * sc))]
    return img


def palette_bytes():
    out = []
    for r, g, b in PAL + [(0, 0, 0)] * (256 - len(PAL)):
        out += [r, g, b]
    return out
