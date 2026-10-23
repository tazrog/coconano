"""models.py -- TANK ZONE's wireframes, its battlefield and its skyline.

All of it is this game's own, drawn in the manner of the 1980 arcade game:
the obstacles (two pyramids, two boxes), the tanks, the missile, the saucer,
the shell, the pieces a tank breaks into, and the mountains round the
horizon with a volcano and a crescent moon.

Units are the battlefield's (the arcade's scale: a tank is about 640 long,
the far plane 31487 away).  A model faces +z, with x to its right and y up
from the ground.  Every model is drawn wire-frame, with no hidden lines, as
the arcade drew them.
"""

# name: (vertices [(x, y, z)], edges [(a, b)])
MODELS = {}


def box(x0, x1, y0, y1, z0, z1):
    v = [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1),
         (x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)]
    e = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4),
         (0, 4), (1, 5), (2, 6), (3, 7)]
    return v, e


def pyramid(r, h):
    v = [(-r, 0, -r), (r, 0, -r), (r, 0, r), (-r, 0, r), (0, h, 0)]
    e = [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (1, 4), (2, 4), (3, 4)]
    return v, e


def ring(v, e, pts, closed=True):
    """pts added as a loop (or a line), their indices returned."""
    base = len(v)
    v += pts
    n = len(pts)
    for i in range(n - (0 if closed else 1)):
        e.append((base + i, base + (i + 1) % n))
    return list(range(base, base + n))


# --- the obstacles ----------------------------------------------------------
MODELS['npyr'] = pyramid(320, 640)             # narrow pyramid
MODELS['wpyr'] = pyramid(440, 440)             # wide pyramid
MODELS['tbox'] = box(-300, 300, 0, 600, -300, 300)   # tall box
MODELS['sbox'] = box(-380, 380, 0, 300, -380, 380)   # short box

# --- the slow tank -------------------------------------------------------------
def tank():
    v, e = [], []
    bot = ring(v, e, [(-180, 0, -260), (180, 0, -260), (180, 0, 240), (-180, 0, 240)])
    deck = ring(v, e, [(-200, 100, -300), (200, 100, -300), (200, 100, 330), (-200, 100, 330)])
    for a, b in zip(bot, deck):
        e.append((a, b))
    tb = ring(v, e, [(-110, 100, -190), (110, 100, -190), (110, 100, 80), (-110, 100, 80)])
    tt = ring(v, e, [(-80, 190, -160), (80, 190, -160), (80, 190, 30), (-80, 190, 30)])
    for a, b in zip(tb, tt):
        e.append((a, b))
    g = ring(v, e, [(-14, 150, 50), (14, 150, 50), (14, 150, 430), (-14, 150, 430)], closed=False)
    e.append((g[3], g[0]))
    e.append((g[2], g[3]))      # (the muzzle)
    post = ring(v, e, [(0, 190, -120), (0, 250, -120)], closed=False)
    return v, e


def scaled(model, k):
    v, e = model
    return [(round(x * k), round(y * k), round(z * k)) for x, y, z in v], e


# The enemies are drawn half as big again as the arcade's proportions would
# have them against the obstacles: at a quarter of its resolution, a tank
# that far off was a few pixels lost in the horizon line.
EBIG = 1.4
MODELS['tank'] = scaled(tank(), EBIG)
# the slow tank's radar dish, turning on its post
MODELS['dish'] = scaled(([(-60, 245, 0), (60, 245, 0), (45, 300, 10), (-45, 300, 10)],
                         [(0, 1), (1, 2), (2, 3), (3, 0)]), EBIG)
DISH_AT = round(-120 * EBIG)   # its post's place along the tank


# --- the super tank: low, a wedge, a long gun -------------------------------------
def stank():
    v, e = [], []
    bot = ring(v, e, [(-180, 0, -280), (180, 0, -280), (180, 0, 260), (-180, 0, 260)])
    top = ring(v, e, [(-200, 90, -310), (200, 90, -310), (200, 90, 40), (-200, 90, 40)])
    nose = ring(v, e, [(-150, 30, 360), (150, 30, 360)], closed=False)
    e += [(bot[0], top[0]), (bot[1], top[1]), (top[3], nose[0]), (top[2], nose[1]),
          (bot[3], nose[0]), (bot[2], nose[1])]
    tb = ring(v, e, [(-100, 90, -230), (100, 90, -230), (100, 90, -20), (-100, 90, -20)])
    tt = ring(v, e, [(-60, 150, -200), (60, 150, -200), (60, 150, -60), (-60, 150, -60)])
    for a, b in zip(tb, tt):
        e.append((a, b))
    ring(v, e, [(0, 125, -40), (0, 125, 470)], closed=False)
    return v, e


MODELS['stank'] = scaled(stank(), EBIG)


# --- the missile: flying along +z, its middle at the origin -----------------------
def missile():
    v, e = [], []
    rear = ring(v, e, [(-40, -40, -200), (40, -40, -200), (40, 40, -200), (-40, 40, -200)])
    front = ring(v, e, [(-40, -40, 140), (40, -40, 140), (40, 40, 140), (-40, 40, 140)])
    for a, b in zip(rear, front):
        e.append((a, b))
    v.append((0, 0, 320))
    nose = len(v) - 1
    for f in front:
        e.append((f, nose))
    # three fins at the tail
    for tip, a, b in (((-150, -40, -260), rear[0], (-40, -40, -90)),
                      ((150, -40, -260), rear[1], (40, -40, -90)),
                      ((0, 150, -260), None, (0, 40, -90))):
        v.append(tip)
        t = len(v) - 1
        v.append(b)
        m = len(v) - 1
        if a is None:
            v.append((0, 40, -200))
            a = len(v) - 1
        e += [(a, t), (t, m)]
    return v, e


MODELS['missile'] = scaled(missile(), 1.3)


# --- the saucer -------------------------------------------------------------------
def saucer():
    import math
    v, e = [], []
    rim = ring(v, e, [(round(240 * math.cos(math.pi * k / 4)), 0, round(240 * math.sin(math.pi * k / 4)))
                      for k in range(8)])
    v.append((0, 110, 0))
    v.append((0, -70, 0))
    for r in rim:
        e.append((r, 8))
        e.append((r, 9))
    return v, e


MODELS['saucer'] = scaled(saucer(), 1.3)

# --- the shell ----------------------------------------------------------------------
MODELS['shell'] = ([(-30, 0, 0), (30, 0, 0), (0, -30, 0), (0, 30, 0), (0, 0, 60), (0, 0, -40)],
                   [(0, 2), (2, 1), (1, 3), (3, 0), (0, 4), (1, 4), (2, 4), (3, 4),
                    (0, 5), (1, 5), (2, 5), (3, 5)])

# --- what a tank breaks into (each turning as it flies) -------------------------------
MODELS['chunk1'] = ([(-80, 0, -60), (80, 0, -60), (60, 0, 70), (-70, 0, 60), (0, 90, 0)],
                    [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (1, 4), (2, 4), (3, 4)])
MODELS['chunk2'] = ([(-14, 0, -200), (14, 0, -200), (14, 0, 200), (-14, 0, 200)],
                    [(0, 1), (1, 2), (2, 3), (3, 0)])
MODELS['chunk3'] = ([(-40, -30, -120), (40, -30, -120), (40, 30, 110), (-40, 30, 110),
                     (-40, 40, -90), (40, 40, -90)],
                    [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (1, 5), (4, 5), (4, 3), (5, 2)])
MODELS['chunk4'] = ([(-90, 0, -50), (90, 0, -40), (70, 60, 60), (-60, 50, 50)],
                    [(0, 1), (1, 2), (2, 3), (3, 0), (0, 2)])
MODELS['chunk5'] = ([(-50, 0, -50), (60, 0, -30), (0, 0, 70), (10, 100, 0)],
                    [(0, 1), (1, 2), (2, 0), (0, 3), (1, 3), (2, 3)])
for _c in ('chunk1', 'chunk2', 'chunk3', 'chunk4', 'chunk5'):
    MODELS[_c] = scaled(MODELS[_c], EBIG)
CHUNKS = ['chunk1', 'chunk2', 'chunk3', 'chunk4', 'chunk5', 'dish']

# the order the game numbers them in (tz.asm's M_ equates)
ORDER = ['npyr', 'wpyr', 'tbox', 'sbox', 'tank', 'dish', 'stank', 'missile', 'saucer', 'shell',
         'chunk1', 'chunk2', 'chunk3', 'chunk4', 'chunk5']
OBSTACLES = ['npyr', 'wpyr', 'tbox', 'sbox']
# how near the centre of each a tank may come (the arcade's figures), and
# whether a shell is stopped by it (a short box is low enough to fire over)
OB_BLOCK = {'npyr': 0x340, 'tbox': 0x340, 'wpyr': 0x400, 'sbox': 0x3C0}
OB_SHELL = {'npyr': 0x1C0, 'tbox': 0x1C0, 'wpyr': 0x1F0, 'sbox': 0}

# --- the battlefield: 21 obstacles on a field that wraps every 65536 ---------------
# (type, x, z, facing in 256ths of a turn)
FIELD = [
    ('npyr', 0x0000, 0x2800, 0), ('tbox', 0x1400, 0x4000, 32), ('wpyr', 0xE000, 0x3000, 0),
    ('sbox', 0x2C00, 0x1600, 0), ('npyr', 0xC800, 0x6C00, 16), ('tbox', 0x5000, 0x7000, 0),
    ('wpyr', 0x6800, 0x2000, 40), ('sbox', 0xA000, 0x1C00, 0), ('npyr', 0x8C00, 0x9000, 0),
    ('tbox', 0xB400, 0xC400, 24), ('wpyr', 0x3800, 0xB000, 0), ('sbox', 0xD800, 0xA400, 48),
    ('npyr', 0x1C00, 0xD800, 0), ('tbox', 0xF000, 0xE800, 0), ('wpyr', 0x7800, 0xD000, 0),
    ('sbox', 0x4400, 0x5400, 20), ('npyr', 0x6000, 0x4800, 0), ('tbox', 0x9800, 0x5C00, 8),
    ('wpyr', 0xC000, 0x8800, 0), ('sbox', 0x2400, 0x8C00, 0), ('npyr', 0xE400, 0xC000, 30),
]
assert len(FIELD) == 21

# --- the skyline: the whole way round, 1024 pixels of it at this screen's scale
# (256 across is 90 degrees, as the arcade's background is) ------------------------
# Each range is a line of (u, height) points; u = 0 is north, rising clockwise.
def _range(u0, pts):
    return [((u0 + du) % 1024, h) for du, h in pts]


SKYLINE = [
    _range(20, [(0, 0), (14, 9), (26, 5), (40, 16), (54, 10), (66, 20), (80, 12), (96, 6), (112, 0)]),
    _range(150, [(0, 0), (18, 12), (30, 8), (46, 22), (60, 15), (70, 26), (84, 18), (100, 24),
                 (118, 10), (132, 14), (150, 0)]),
    _range(330, [(0, 0), (20, 8), (34, 4), (52, 14), (70, 6), (88, 12), (104, 0)]),
    _range(460, [(0, 0), (16, 10), (28, 7), (44, 18), (58, 12), (76, 28), (92, 20), (106, 24),
                 (122, 8), (136, 0)]),
    # the volcano, south-west, its crater open at the top
    _range(600, [(0, 0), (22, 8), (34, 20), (40, 34), (45, 31), (50, 31), (55, 34), (62, 20),
                 (76, 8), (96, 0)]),
    _range(720, [(0, 0), (14, 6), (28, 16), (42, 10), (56, 22), (70, 14), (84, 18), (100, 8),
                 (114, 12), (128, 0)]),
    _range(880, [(0, 0), (20, 14), (32, 10), (48, 24), (62, 16), (76, 20), (90, 9), (108, 13),
                 (124, 0)]),
]
VOLCANO_U = 650                # its crater's middle
VOLCANO_H = 32                 # and height, in pixels above the horizon
MOON_U = 0                     # the moon is north
MOON_H = 40                    # its middle's height above the horizon


def moon():
    """The crescent: two arcs, as (u, height) lines."""
    import math
    outer = [(round(9 * math.sin(math.radians(a))), round(MOON_H + 9 * math.cos(math.radians(a))))
             for a in range(200, 341, 20)]
    inner = [(round(-3 + 7 * math.sin(math.radians(a))), round(MOON_H + 7.5 * math.cos(math.radians(a))))
             for a in range(205, 336, 26)]
    return outer, inner


def skyline_segments():
    """Every piece of the skyline as (u0, h0, u1, h1), u1 > u0 (it may run past
    1024: the game wraps it), the moon's arcs included."""
    out = []
    for line in SKYLINE:
        for (u0, h0), (u1, h1) in zip(line, line[1:]):
            if u1 < u0:
                u1 += 1024
            out.append((u0, h0, u1, h1))
    o, i = moon()
    for arc in (o, i):
        for (a, h0), (b, h1) in zip(arc, arc[1:]):
            u0, u1 = (MOON_U + a) % 1024, (MOON_U + b) % 1024
            if u1 < u0 and u0 - u1 > 512:
                u1 += 1024
            if u1 < u0:
                u0, h0, u1, h1 = u1, h1, u0, h0
            out.append((u0, h0, u1, h1))
    return out
