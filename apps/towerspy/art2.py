"""art2.py -- TOWER SPY's pictures for the CoCo 2 edition, drawn for this game.

The CoCo 2's screen is PMODE 4 (256 x 192, two levels) seen through NTSC
artifact colour: each pair of dots is one colour dot, 128 across, in four
colours.  Letters: K black (00), B blue (01), O orange (10), W white (11),
'.' see-through in a sprite.  (That is phase A; a CoCo 2 that powers up in
the other phase shows blue and orange the other way round, and the game
swaps them for it: C on the title.)

Everything here is in colour dots: a character is 8 wide (16 of the game's
dots), the screen 128.  A byte holds four colour dots, the left in bits 7-6.
"""

CODE = {'K': 0, 'B': 1, 'O': 2, 'W': 3, '.': 0}

# ---------------------------------------------------------------------------
# The characters: parts 8 dots wide, facing right.  A frame is a head, a
# body and legs (or one part whole), stood on the bottom line of 24.

SPY_HEAD = [
    "..OOO...",
    ".OOOOO..",
    ".OOWWW..",
    ".OWWKW..",
    "..WWWW..",
    "...WW...",
]
AGENT_HEAD = [
    "...KKK..",
    "..KKKK..",
    ".KKKKKKK",
    "..WWKW..",
    "..WWWW..",
    "...WW...",
]
SPY_BODY = [
    "..WKW...",
    ".WWKWW..",
    ".WWKWWW.",
    ".WWWW.W.",
    ".WWWW.W.",
    ".WWWW.W.",
    ".WWWW.W.",
    "..WWW.W.",
    "..WWW...",
]
SPY_SHOOT = [
    "..WKW...",
    ".WWKWW..",
    ".WWKWWWW",
    ".WWWW.KK",
    ".WWWW...",
    ".WWWW...",
    ".WWWW...",
    "..WWW...",
    "..WWW...",
]
AGENT_BODY = [
    "..WKW...",
    ".BBKBB..",
    ".BBKBBB.",
    ".BBBB.B.",
    ".BBBB.B.",
    ".BBBB.B.",
    ".BBBB.B.",
    "..BBB.W.",
    "..BBB...",
]
AGENT_SHOOT = [
    "..WKW...",
    ".BBKBB..",
    ".BBKBBBW",
    ".BBBB.KK",
    ".BBBB...",
    ".BBBB...",
    ".BBBB...",
    "..BBB...",
    "..BBB...",
]
# The legs, the same for both: four poses a step (game.asm walkf), the
# stride a line shorter so the body dips as each foot comes down.
LEGS_STAND = [
    "..OOO...",
    "..OOO...",
    "..O.O...",
    "..O.O...",
    "..O.O...",
    "..O.O...",
    "..O.O...",
    "..K.K...",
    ".KK.KK..",
]
LEGS_STRIDE = [
    "..OOO...",
    ".OO.OO..",
    ".O...O..",
    ".O...OO.",
    "O.....O.",
    "O.....O.",
    "KK....KK",
    "KK....KK",
]
LEGS_CLOSE = [
    "..OOO...",
    "..OOOO..",
    ".OO..O..",
    ".O...O..",
    ".O...O..",
    "O....O..",
    "O.....O.",
    "KK...KK.",
    ".....KK.",
]
LEGS_PASS = [
    "..OOO...",
    "..OOO...",
    "...OOO..",
    "...O.O..",
    "...OO...",
    "...OKK..",
    "...O....",
    "..KK....",
    "..KK....",
]
LEGS_OPEN = [
    "..OOO...",
    "..OOOO..",
    "..O..OO.",
    ".O....O.",
    ".O....OO",
    "O....KK.",
    "O.......",
    "KK......",
    "KK......",
]


def whole(head, body, legs_wide, duck=False):
    return head + body + legs_wide


def duck(head, colour):
    c = colour
    return head + [
        "..WKW...",
        "." + c * 2 + "K" + c * 3 + "W",
        "." + c * 5 + "KK",
        "." + c * 5 + "..",
        "OOOOOO..",
        "OO..OO..",
        "O....O..",
        "KK...KK.",
        "KK...KK.",
    ]


def jump(head, colour):
    c = colour
    return head + [
        "..WKW...",
        "." + c * 2 + "K" + c * 2 + "..",
        "." + c * 5 + "W.",
        "." + c * 4 + ".W.",
        "." + c * 4 + "...",
        ".OOOOOOK",
        ".OO...OK",
        ".O......",
        "O.......",
        "KK......",
        "KK......",
    ]


def dead(colour, hat):
    c = colour
    return [
        "........",
        hat + hat + "W" + c + c + "OOO",
        "WW" + c + c + c + "OOK",
        "." + c + c + c + "OOOK",
    ]


SPY_DUCK = duck(SPY_HEAD, 'W')
AGENT_DUCK = duck(AGENT_HEAD, 'B')
SPY_JUMP = jump(SPY_HEAD, 'W')
AGENT_JUMP = jump(AGENT_HEAD, 'B')
SPY_DEAD = dead('W', 'O')
AGENT_DEAD = dead('B', 'K')

LAMP = [
    "..KK..",
    "..KK..",
    ".WWWW.",
    "WWWWWW",
    "WOOOOW",
    ".O.O..",
]
BULLET = ["WW", "WW"]

# the parts, each a name and its rows (all 8 dots wide but the lamp's 6
# and the bullet's 2, padded on the right)
PARTS = [
    ('spy_head', SPY_HEAD), ('agent_head', AGENT_HEAD),
    ('spy_body', SPY_BODY), ('spy_shoot', SPY_SHOOT),
    ('agent_body', AGENT_BODY), ('agent_shoot', AGENT_SHOOT),
    ('legs_stand', LEGS_STAND), ('legs_stride', LEGS_STRIDE), ('legs_close', LEGS_CLOSE),
    ('legs_pass', LEGS_PASS), ('legs_open', LEGS_OPEN),
    ('spy_duck', SPY_DUCK), ('agent_duck', AGENT_DUCK),
    ('spy_jump', SPY_JUMP), ('agent_jump', AGENT_JUMP),
    ('spy_dead', SPY_DEAD), ('agent_dead', AGENT_DEAD),
    ('lamp', LAMP), ('bullet', BULLET),
]


def stack(*parts):
    """parts top to bottom, standing on line 23: [(part, line)]"""
    out, y = [], 24
    for name in reversed(parts):
        y -= len(dict(PARTS)[name])
        out.append((name, y))
    assert y >= 0
    return list(reversed(out))


def frames(who):
    """the nine frames in the CoCo 3 edition's order (S_SPY0-8)"""
    h, b, s = who + '_head', who + '_body', who + '_shoot'
    return [
        stack(h, b, 'legs_stand'),          # 0 standing
        stack(h, b, 'legs_stride'),         # 1 walking: the stride
        stack(h, b, 'legs_pass'),           # 2 the pass
        stack(who + '_duck'),               # 3 ducking
        [(who + '_jump', 0)],               # 4 jumping (the feet drawn raised)
        stack(h, s, 'legs_stand'),          # 5 shooting
        stack(who + '_dead'),               # 6 down
        stack(h, b, 'legs_close'),          # 7 walking: after the stride
        stack(h, b, 'legs_open'),           # 8 before the next
    ]


def sprites():
    """[(name, [(part, line)])] in sprite-number order"""
    out = [('spy%d' % i, f) for i, f in enumerate(frames('spy'))]
    out += [('agent%d' % i, f) for i, f in enumerate(frames('agent'))]
    out.append(('bullet', [('bullet', 0)]))
    out.append(('lamp', [('lamp', 0)]))
    return out


# ---------------------------------------------------------------------------
# The building's pieces, in colour dots.

DOOR = [                        # 8 x 22: M the door's colour
    "WWWWWWWW",
    "WMMMMMMW",
    "WMKKKKMW",
    "WMKMMKMW",
    "WMKMMKMW",
    "WMKKKKMW",
    "WMMMMMMW",
    "WMMMMMMW",
    "WMMMMWMW",
    "WMMMMMMW",
    "WMMMMMMW",
    "WMKKKKMW",
    "WMKMMKMW",
    "WMKMMKMW",
    "WMKMMKMW",
    "WMKKKKMW",
    "WMMMMMMW",
    "WMMMMMMW",
    "WMMMMMMW",
    "WMMMMMMW",
    "WMMMMMMW",
    "WWWWWWWW",
]
DOOR_OPEN = ["WWWWWWWW"] + ["WOKKKKKW"] * 20 + ["WWWWWWWW"]


def door(main):
    return [r.replace('M', main) for r in DOOR]


LIFT_W = 12                     # the shaft, 24 of the game's dots
# (its inside lines all alike: a lift that moves is drawn again at its top
# and bottom only)
LIFT_CAR = (["WWWWWWWWWWWW", "WBBBBBBBBBBW", "WWWWWOOWWWWW"]
            + ["WKKKKKKKKKKW"] * 25
            + ["WWWWWWWWWWWW", "WBBBBBBBBBBW", "WBBBBBBBBBBW", "WWWWWWWWWWWW"])
assert len(LIFT_CAR) == 32
SHAFT = "KWKKKKKKKKWK"

GETAWAY = [                     # 28 x 17
    ".....OOOOOOOOOO.............",
    "....OWWWWOWWWWOO............",
    "...OWWWWWOWWWWWOO...........",
    "..OOOOOOOOOOOOOOOOOOOOOOO...",
    ".OOOOOOOOOOOOOOOOOOOOOOOOO..",
    ".OOOOOOOOOOOOOOOOOOOOOOOOOWW",
    "OOOOOOOOOOOOOOOOOOOOOOOOOOWW",
    "OOOOOOOOOOOOOOOOOOOOOOOOOOO.",
    "WWWWWWWWWWWWWWWWWWWWWWWWWWW.",
    "OOOOOOOOOOOOOOOOOOOOOOOOOOO.",
    "OOOKKKOOOOOOOOOOOOOOKKKOOOO.",
    "OOKKKKKOOOOOOOOOOOOKKKKKOOO.",
    "..KKWKK............KKWKK....",
    "..KWWWK............KWWWK....",
    "..KKWKK............KKWKK....",
    "...KKK..............KKK.....",
    "............................",
]
GETAWAY_X0 = 0

TINY = {
    '0': ["###", "#.#", "#.#", "#.#", "###"], '1': [".#.", "##.", ".#.", ".#.", "###"],
    '2': ["###", "..#", "###", "#..", "###"], '3': ["###", "..#", ".##", "..#", "###"],
    '4': ["#.#", "#.#", "###", "..#", "..#"], '5': ["###", "#..", "###", "..#", "###"],
    '6': ["###", "#..", "###", "#.#", "###"], '7': ["###", "..#", ".#.", ".#.", ".#."],
    '8': ["###", "#.#", "###", "#.#", "###"], '9': ["###", "#.#", "###", "..#", "###"],
    'R': ["##.", "#.#", "##.", "#.#", "#.#"], 'B': ["##.", "#.#", "##.", "#.#", "##."],
}


def plate(text):
    """the floor number: 8 x 7, white on black"""
    rows = [['K'] * 8 for _ in range(7)]
    x = 0 if len(text) == 2 else 2
    for ch in text:
        for y, r in enumerate(TINY[ch]):
            for k, c in enumerate(r):
                if c == '#':
                    rows[1 + y][x + k] = 'W'
        x += 4
    return [''.join(r) for r in rows]


# ---------------------------------------------------------------------------
# The storeys: 32 lines of 128 colour dots each, by kind.  The outside
# walls are dots 0-3 and 124-127 (the game's 0-7 and 248-255).

def brick(y):
    if y % 4 == 3:
        return "KKKK"
    return "OOOK" if (y // 4) % 2 == 0 else "KOOO"


def wall_row(fill_even, fill_odd, y):
    """a wall line: dark blue, a dot in two lit, on alternate lines"""
    mid = ''.join(fill_even if (x + y) % 2 == 0 else fill_odd for x in range(120))
    return brick(y) + mid + brick(y)


def office():
    out = []
    for y in range(32):
        if y < 2:
            r = brick(y) + 'W' * 120 + brick(y)
        elif y < 24:
            r = wall_row('B', 'K', y)
        elif y < 27:
            r = brick(y) + 'O' * 120 + brick(y)
        elif y < 28:
            r = brick(y) + 'K' * 120 + brick(y)
        elif y < 30:
            r = brick(y) + 'W' * 120 + brick(y)
        else:
            r = brick(y) + ''.join('K' if x % 8 else 'W' for x in range(120)) + brick(y)
        out.append(r)
    return out


def roof():
    out = []
    for y in range(32):
        if y < 22:
            r = 'K' * 128
        elif y < 28:
            r = 'K' * 2 + ('W' if y < 24 else 'O') * 124 + 'K' * 2
        elif y < 30:
            r = 'W' * 128
        else:
            r = ''.join('K' if x % 8 else 'W' for x in range(128))
        out.append(r)
    return out


def sky():
    return ['K' * 128 for _ in range(32)]


def garage():
    out = []
    for y in range(32):
        if y < 2:
            r = 'W' * 128
        elif y < 26:
            r = ''.join('W' if (x - 4) % 24 < 2 else 'K' for x in range(128))     # pillars
        elif y < 28:
            r = ''.join('O' if (x // 3) % 2 else 'K' for x in range(128))     # hazard stripes
        elif y < 30:
            r = 'W' * 128
        else:
            r = ''.join('K' if x % 8 else 'W' for x in range(128))
        r = brick(y) + r[4:124] + ('K' * 4 if 4 <= y < 28 else brick(y))
        out.append(r)
    return out


def ground():
    return [''.join('O' if (x * 7 + y * 13) % 11 else 'K' for x in range(128)) for y in range(32)]


KINDS = [('sky', sky), ('roof', roof), ('office', office), ('garage', garage), ('ground', ground)]

# stars: (colour dot, line) in the sky storey and above the roof
SKY_STARS = [((x * 37 + 11) % 118 + 5, (x * 53 + 7) % 30) for x in range(26)]
ROOF_STARS = [((x * 41 + 3) % 118 + 5, (x * 29 + 5) % 20) for x in range(16)]
MOON = [(x, y) for y in range(6, 18) for x in range(100, 108)
        if (2 * x - 208) ** 2 + (y - 12) ** 2 <= 30 and not ((2 * x - 211) ** 2 + (y - 10) ** 2 <= 22)]


# ---------------------------------------------------------------------------
def pack(rows):
    """colour-dot rows (strings) to bytes, four dots a byte"""
    out = []
    for r in rows:
        assert len(r) % 4 == 0, (len(r), r)
        b = bytearray()
        for i in range(0, len(r), 4):
            v = 0
            for c in r[i:i + 4]:
                v = (v << 2) | CODE[c]
            b.append(v)
        out.append(bytes(b))
    return out


def masked(rows, shift, nbytes):
    """rows of colour dots shifted right by `shift` dots into nbytes:
    [(masks, datas)] a row, mask bits set where the screen shows through"""
    out = []
    for r in rows:
        m = d = 0
        for x, c in enumerate(r):
            p = x + shift
            assert p < nbytes * 4
            bit = (nbytes * 4 - 1 - p) * 2
            if c != '.':
                d |= CODE[c] << bit
            else:
                m |= 3 << bit
        for x in range(len(r) + shift, nbytes * 4):
            m |= 3 << ((nbytes * 4 - 1 - x) * 2)
        for x in range(shift):
            m |= 3 << ((nbytes * 4 - 1 - x) * 2)
        out.append((m.to_bytes(nbytes, 'big'), d.to_bytes(nbytes, 'big')))
    return out


def flip(rows):
    return [r[::-1] for r in rows]


def swap_phase(b):
    """a byte with blue and orange the other way round"""
    out = 0
    for k in range(4):
        p = (b >> (2 * k)) & 3
        if p in (1, 2):
            p ^= 3
        out |= p << (2 * k)
    return out
