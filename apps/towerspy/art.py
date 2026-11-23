"""art.py -- TOWER SPY's pictures: the palette, the characters, the building's
pieces.  All drawn for this game.

Every picture is rows of letters, one a dot; KEY says which colour each
letter is ('.' is see-through in a sprite and colour 0 in a background
piece).  The screen is the GIME's 256x192 in 16 colours, two dots a byte,
the left one in bits 7-4.
"""

# ---------------------------------------------------------------------------
# The palette: (R, G, B), each 0-3, as the GIME's RGB output has them, and
# a composite value for a CoCo 3 on a TV (intensity * 16 + hue).
# Colours 1-7, 13 and 14 are the building's: the lights going out (a lamp
# shot down) turns those dark and leaves the people, the shots and the
# text (8-12, 15) as they are.
PAL = [
    ((0, 0, 0), 0),     # 0  black (and see-through in a sprite)
    ((2, 2, 1), 37),    # 1  wall
    ((1, 1, 0), 21),    # 2  wall panels, trim
    ((1, 1, 1), 16),    # 3  floor slab, concrete
    ((2, 2, 2), 32),    # 4  light grey: slab top, the lift's inside
    ((0, 0, 1), 12),    # 5  night blue: the shafts, the sky
    ((3, 0, 0), 7),     # 6  red: the doors with the files, the getaway car
    ((0, 1, 3), 11),    # 7  blue: the agents' doors
    ((3, 2, 1), 54),    # 8  skin
    ((0, 2, 0), 18),    # 9  the spy's jacket
    ((2, 0, 2), 25),    # 10 the agents' suits
    ((3, 3, 3), 48),    # 11 white
    ((3, 3, 0), 36),    # 12 yellow
    ((1, 1, 2), 27),    # 13 steel: cables, the lift's frame, the spy's trousers
    ((2, 1, 0), 22),    # 14 brown: wood, brick, earth
    ((0, 0, 0), 0),     # 15 black that is not see-through (shoes, hats, guns)
]
BUILDING = (1, 2, 3, 4, 5, 6, 7, 13, 14)


def gime_rgb(r, g, b):
    return ((r >> 1) << 5) | ((g >> 1) << 4) | ((b >> 1) << 3) | ((r & 1) << 2) | ((g & 1) << 1) | (b & 1)


def palettes():
    """[rgb fade 0-3, rgb blackout, cmp fade 0-3, cmp blackout]: 16 bytes each.
    Fade 0 is full brightness, 3 black."""
    out = []
    for cmp in (False, True):
        for lvl in range(4):
            row = []
            for i, ((r, g, b), c) in enumerate(PAL):
                if cmp:
                    inten = max(0, (c >> 4) - lvl)
                    v = 0 if (lvl == 3 or (inten == 0 and lvl > 0 and (c >> 4) == 0)) else (inten << 4) | (c & 15)
                    row.append(v)
                else:
                    row.append(gime_rgb(max(0, r - lvl), max(0, g - lvl), max(0, b - lvl)))
            out.append(row)
        row = []
        for i, ((r, g, b), c) in enumerate(PAL):
            if i in BUILDING:
                row.append(0 if cmp else gime_rgb(r // 3, g // 3, b // 3))
            else:
                row.append(c if cmp else gime_rgb(r, g, b))
        out.append(row)
    return out


# ---------------------------------------------------------------------------
# The characters: 16 dots by 24 lines, facing right, the feet on the
# bottom line.  Letters: H hair, S skin, E eye, J jacket, C shirt, P
# trousers, B shoes, G gun.  The spy and the agents are the same shapes
# in their own colours; an agent has a hat with a brim on.
SPY = {'H': 14, 'S': 8, 'E': 15, 'J': 9, 'C': 11, 'P': 13, 'B': 15, 'G': 15}
AGENT = {'H': 15, 'S': 8, 'E': 15, 'J': 10, 'C': 11, 'P': 10, 'B': 15, 'G': 15}

HEAD = [
    "......HHHH......",
    ".....HHHHHH.....",
    ".....HHHSSS.....",
    ".....HHSSES.....",
    ".....HSSSSSS....",
    "......SSSS......",
]
BODY_STAND = [
    "......CCC.......",
    ".....JJCJJJ.....",
    "....JJJJJJJJ....",
    "....JJJJJJJJ....",
    "....JJJJJ.JJ....",
    "....JJJJJ.JJ....",
    "....JJJJJ.JJ....",
    ".....JJJJ.SS....",
    ".....JJJJ.GG....",
]
BODY_SHOOT = [
    "......CCC.......",
    ".....JJCJJJ.....",
    "....JJJJJJJJJSGG",
    "....JJJJJJJ...G.",
    "....JJJJJJJ.....",
    "....JJJJJJJ.....",
    ".....JJJJJ......",
    ".....JJJJJ......",
    ".....JJJJJ......",
]
LEGS_STAND = [
    ".....PPPPP......",
    ".....PPPPP......",
    ".....PP.PP......",
    ".....PP.PP......",
    ".....PP.PP......",
    ".....PP.PP......",
    ".....PP.PP......",
    ".....BBB.BBB....",
    ".....BBB.BBB....",
]
# The walk: four poses a step, picked by how far along the floor the walker
# is (game.asm walkf), so the feet stay where they land.  The stride is a row
# shorter than the rest: the body dips a dot as each foot comes down.
LEGS_STRIDE = [                 # both feet down, wide apart
    ".....PPPPP......",
    "....PPP.PPP.....",
    "...PPP...PPP....",
    "...PP.....PP....",
    "..PP.......PP...",
    "..PP.......PP...",
    ".BBB........BBB.",
    ".BBB........BBB.",
]
LEGS_CLOSE = [                  # the front foot takes the weight, the back one lifts
    ".....PPPPP......",
    ".....PPPPPP.....",
    "....PPP..PP.....",
    "....PP...PP.....",
    "...PP....PP.....",
    "...PP.....PP....",
    "..PP......PP....",
    ".BB.......BBB...",
    "..........BBB...",
]
LEGS_PASS = [                   # one leg straight under, the other swinging past it
    ".....PPPPP......",
    ".....PPPPPP.....",
    "......PP.PPP....",
    "......PP..PP....",
    "......PP.PP.....",
    "......PP.BB.....",
    "......PP........",
    ".....BBB........",
    ".....BBB........",
]
LEGS_OPEN = [                   # the swinging leg reaches forward
    ".....PPPPP......",
    ".....PPPPPP.....",
    ".....PP..PPP....",
    "....PP....PP....",
    "....PP.....PP...",
    "...PP......PP...",
    "...PP.....BBB...",
    "..BBB...........",
    "..BBB...........",
]
DUCK = [
    "......HHHH......",
    ".....HHHHHH.....",
    ".....HHHSSS.....",
    ".....HHSSES.....",
    ".....HSSSSSS....",
    "......SSSS......",
    "....JJJCJJJ.....",
    "...JJJJJJJJJJ...",
    "...JJJJJJJJJSSGG",
    "...JJJJJJJJ...G.",
    "...PPPPPPPPP....",
    "..PPPPP..PPP....",
    "..PPP.....PP....",
    ".BBBB.....BBB...",
    ".BBBB.....BBB...",
]
JUMP = HEAD + [
    "......CCC.......",
    ".....JJCJJJ.....",
    "....JJJJJJJJSS..",
    "....JJJJJJJ.GG..",
    "....JJJJJJJ.....",
    ".....JJJJJ......",
    ".....PPPPPPPPPPB",
    ".....PPP.....PPB",
    ".....PP.........",
    "....PP..........",
    "...BBB..........",
    "...BBB..........",
]
DEAD = [
    "..HHH...........",
    ".HHSSJJJJJPPPP..",
    ".HSSSJJJJJPPPPBB",
    "..SSJJJJJJPPPPBB",
]


def pad24(rows):
    rows = list(rows)
    assert len(rows) <= 24
    return ["." * 16] * (24 - len(rows)) + rows


FRAMES = [
    pad24(HEAD + BODY_STAND + LEGS_STAND),      # 0 standing
    pad24(HEAD + BODY_STAND + LEGS_STRIDE),     # 1 walking: the stride
    pad24(HEAD + BODY_STAND + LEGS_PASS),       # 2 the pass
    pad24(DUCK),                                # 3 ducking (and shooting low)
    JUMP + ["." * 16] * (24 - len(JUMP)),       # 4 jumping (the feet are drawn raised)
    pad24(HEAD + BODY_SHOOT + LEGS_STAND),      # 5 shooting
    pad24(DEAD),                                # 6 down
    pad24(HEAD + BODY_STAND + LEGS_CLOSE),      # 7 walking: after the stride
    pad24(HEAD + BODY_STAND + LEGS_OPEN),       # 8 before the next
]


def agent_frame(rows):
    """an agent: the spy's shape with a hat brim on the head"""
    rows = [list(r) for r in rows]
    for y, r in enumerate(rows):
        if 'H' in ''.join(r):
            if y + 1 < len(rows) and ''.join(rows[y]).count('H') >= 3 and 'S' not in ''.join(rows[y]):
                # the crown: the line below it becomes the brim
                b = rows[y + 1]
                xs = [x for x, c in enumerate(b) if c in 'HS']
                if xs:
                    for x in range(max(0, xs[0] - 1), min(16, xs[-1] + 2)):
                        if b[x] in '.HS':
                            b[x] = 'H'
            break
    return [''.join(r) for r in rows]


def colour(rows, key):
    return [[0 if c == '.' else key[c] for c in r] for r in rows]


def flip(px):
    return [list(reversed(r)) for r in px]


BULLET = [[12, 12, 11, 11], [12, 12, 11, 11]]       # 4 x 2
LAMP_ROWS = [
    ".....DD.....",
    ".....DD.....",
    "...YYYYYY...",
    "..YYYYYYYY..",
    ".YYYYYYYYYY.",
    "..W..W..W...",
]
LAMP_KEY = {'D': 13, 'Y': 12, 'W': 11}


def sprites():
    """[(name, pixel rows)] in sprite-number order (art.SPRITES)"""
    out = []
    for i, f in enumerate(FRAMES):
        out.append(('spy%d' % i, colour(f, SPY)))
    for i, f in enumerate(FRAMES):
        out.append(('agent%d' % i, colour(agent_frame(f), AGENT)))
    out.append(('bullet', BULLET))
    out.append(('lamp', colour(LAMP_ROWS, LAMP_KEY)))
    return out


# ---------------------------------------------------------------------------
# The building's pieces (opaque, drawn at even dots): each rows of colours.

def img(rows, key):
    return [[key.get(c, 0) for c in r] for r in rows]


DOOR_ART = [
    "AAAAAAAAAAAAAAAA",
    "AMMMMMMMMMMMMMMA",
    "AMNNNNNNNNNNNNMA",
    "AMNMMMMMMMMMMNMA",
    "AMNM........MNMA",
    "AMNM........MNMA",
    "AMNM........MNMA",
    "AMNMMMMMMMMMMNMA",
    "AMNNNNNNNNNNNNMA",
    "AMMMMMMMMMMMKYMA",
    "AMMMMMMMMMMMMMMA",
    "AMNNNNNNNNNNNNMA",
    "AMNMMMMMMMMMMNMA",
    "AMNM........MNMA",
    "AMNM........MNMA",
    "AMNM........MNMA",
    "AMNM........MNMA",
    "AMNMMMMMMMMMMNMA",
    "AMNNNNNNNNNNNNMA",
    "AMMMMMMMMMMMMMMA",
    "AMMMMMMMMMMMMMMA",
    "AAAAAAAAAAAAAAAA",
]


def door(main, edge, panel):
    rows = []
    for r in DOOR_ART:
        rows.append([{'A': 14, 'M': main, 'N': edge, 'K': 15, 'Y': 12, '.': panel}[c] for c in r])
    return rows


DOOR_OPEN = [[14] + [0] * 14 + [14] if 0 < y < 21 else [14] * 16 for y in range(22)]
for _y in range(1, 21):
    DOOR_OPEN[_y][1] = 2                                    # a lit edge
    if _y > 14:
        DOOR_OPEN[_y][2:14] = [0] * 12

CAR_ROOF = ["SSSSSSSSSSSSSSSSSSSSSSSS",
            "SDDDDDDDDDDDDDDDDDDDDDDS",
            "SSSSSSSSSSYYYYSSSSSSSSSS"]
CAR_MID = "SSLLLLLLLLLLLLLLLLLLLLSS"
CAR_FLOOR = ["SSSSSSSSSSSSSSSSSSSSSSSS",
             "SDDDDDDDDDDDDDDDDDDDDDDS",
             "SDDDDDDDDDDDDDDDDDDDDDDS",
             "SSSSSSSSSSSSSSSSSSSSSSSS"]
CAR_KEY = {'S': 13, 'D': 3, 'L': 4, 'Y': 12}


def lift_car():
    rows = CAR_ROOF + [CAR_MID] * 25 + CAR_FLOOR
    assert len(rows) == 32
    return img(rows, CAR_KEY)


SHAFT_ROW = img(["5D555555555555555555D55D"], {'5': 5, 'D': 13})[0]
SHAFT_EDGE = 3

GETAWAY = [
    "..........RRRRRRRRRRRRRRRRRRRR..........................",
    ".........RRWWWWWWWWRRWWWWWWWWRR.........................",
    "........RRWWWWWWWWWRRWWWWWWWWWRR........................",
    ".......RRWWWWWWWWWWRRWWWWWWWWWWRR.......................",
    "......RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR.....",
    "....RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR...",
    "...RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRYY.",
    "...RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRYY.",
    "..RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR.",
    "..SSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSS.",
    "..RRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR.",
    "..RRRRRRKKKKKKRRRRRRRRRRRRRRRRRRRRRRRRRRKKKKKKRRRRRRRRR.",
    "..RRRRRKKKKKKKKRRRRRRRRRRRRRRRRRRRRRRRRKKKKKKKKRRRRRRRR.",
    "......KKKSSSKKK........................KKKSSSKKK.......",
    "......KKSSSSSKK........................KKSSSSSKK.......",
    "......KKKSSSKKK........................KKKSSSKKK.......",
    ".......KKKKKKK..........................KKKKKKK........",
]
GETAWAY = [r.ljust(56, '.')[:56] for r in GETAWAY]
GETAWAY_KEY = {'R': 6, 'W': 4, 'Y': 12, 'S': 13, 'K': 15}

# the floor numbers on the building's left wall: 3x5 figures
TINY = {
    '0': ["###", "#.#", "#.#", "#.#", "###"], '1': [".#.", "##.", ".#.", ".#.", "###"],
    '2': ["###", "..#", "###", "#..", "###"], '3': ["###", "..#", ".##", "..#", "###"],
    '4': ["#.#", "#.#", "###", "..#", "..#"], '5': ["###", "#..", "###", "..#", "###"],
    '6': ["###", "#..", "###", "#.#", "###"], '7': ["###", "..#", ".#.", ".#.", ".#."],
    '8': ["###", "#.#", "###", "#.#", "###"], '9': ["###", "#.#", "###", "..#", "###"],
    'R': ["##.", "#.#", "##.", "#.#", "#.#"], 'B': ["##.", "#.#", "##.", "#.#", "##."],
}


def plate(text):
    """8 dots by 7 lines: two figures, yellow on black"""
    rows = [[0] * 8 for _ in range(7)]
    x = 1 if len(text) == 2 else 3
    for ch in text:
        for y, r in enumerate(TINY[ch]):
            for k, c in enumerate(r):
                if c == '#':
                    rows[1 + y][x + k] = 12
        x += 4
    return rows


# ---------------------------------------------------------------------------
# a whole line of the building, 256 dots, for each kind of line

WALL_SIDE = 14          # the outside walls, dots 0-7 and 248-255


def line(fill, side=WALL_SIDE, panels=None):
    r = [fill] * 256
    if panels is not None:
        for x in range(8, 248):
            if (x - 8) % 40 == 39:
                r[x] = panels
    for x in list(range(8)) + list(range(248, 256)):
        r[x] = side
    return r


def brick_side(r, y):
    """mortar lines on the outside walls"""
    r = list(r)
    if y % 4 == 3:
        for x in list(range(8)) + list(range(248, 256)):
            r[x] = 2
    else:
        off = 0 if (y // 4) % 2 == 0 else 4
        for x in (off, 248 + off):
            r[x] = 2
    return r


def interior_lines():
    """the 32 lines of an office floor"""
    out = []
    for y in range(32):
        if y < 2:
            r = line(2)
        elif y < 24:
            r = line(1, panels=2)
        elif y < 28:
            r = line(14 if y < 27 else 2)
        elif y < 30:
            r = line(4)
        else:
            r = line(3)
        out.append(brick_side(r, y))
    return out


def roof_lines(stars):
    out = []
    for y in range(32):
        if y < 22:
            r = [5] * 256
            for (sx, sy) in stars:
                if sy == y:
                    r[sx] = 11
        elif y < 28:
            r = [5] * 256
            for x in range(4, 252):
                r[x] = 14 if y > 23 else 3          # the parapet
        elif y < 30:
            r = [4] * 256
        else:
            r = [3] * 256
        out.append(r)
    return out


def sky_lines(stars):
    out = []
    for y in range(32):
        r = [5] * 256
        for (sx, sy) in stars:
            if sy == y:
                r[sx] = 11 if (sx + sy) % 3 else 12
        out.append(r)
    # the moon
    for y in range(6, 18):
        for x in range(200, 216):
            if (x - 208) ** 2 + (y - 12) ** 2 <= 30 and not ((x - 211) ** 2 + (y - 10) ** 2 <= 22):
                out[y][x] = 12
    return out


def garage_lines():
    out = []
    for y in range(32):
        if y < 28:
            r = line(3, side=3, panels=None)
            for x in range(8, 248):
                if (x - 8) % 48 < 6:
                    r[x] = 13 if y > 1 else 2       # pillars
            if y < 2:
                r = [2] * 256
            if y > 25:
                r = [12 if (x // 6) % 2 else 15 for x in range(256)]   # hazard stripes
        elif y < 30:
            r = [13] * 256
        else:
            r = [3] * 256
        for x in range(248, 256):
            r[x] = 0 if 4 <= y < 28 else 14         # the way out
        for x in range(0, 8):
            r[x] = 14
        out.append(r)
    return out


def ground_lines():
    out = []
    for y in range(32):
        r = [14 if (x * 7 + y * 13) % 11 else 2 for x in range(256)]
        out.append(r)
    return out


def pack(rows):
    """dots to bytes, two to a byte, the left in bits 7-4"""
    out = []
    for r in rows:
        assert len(r) % 2 == 0, len(r)
        out.append(bytes((r[i] << 4) | r[i + 1] for i in range(0, len(r), 2)))
    return out
