"""world.py -- THE SUNCROWN's world: the land above, its caves, and the
dungeons under it.

The land is 8 screens across by 6 down, each 16 tiles by 11.  The south is
open meadow, where the hero starts, beside the cave of the sword; the west
is forest (the first dungeon), the east a great lake (the second, on its
island), the north mountains (the third), and at the top of the land the
Shadow King's keep, behind a gate that opens only to the three shards of
the Sun Crown.

Screens are made from a biome and their exits, a clear cross through the
middle keeping every exit reachable; the ones that matter are drawn by
hand.  A dungeon is a grid of rooms, each 16 x 11 with walls two tiles
thick and a door in the middle of a wall where it joins another.
"""
import random

import art

LAND_IX = {name: i for i, (name, f, r) in enumerate(art.LAND)}
DUN_IX = {name: i for i, (name, f, r) in enumerate(art.DUNGEON)}
W, H = 8, 6
COLS, ROWS = 16, 11

# --- the foes, by number (enemy.asm's FT_)
FOES = ['octo', 'octob', 'mob', 'tek', 'keese', 'gel', 'stal', 'gor', 'rope',
        'dragon', 'spider', 'wyrm', 'king']
FT = {n: i + 1 for i, n in enumerate(FOES)}

LCH = {'.': 'ground', ',': 'dots', 'T': 'tree', 'b': 'bush', 'o': 'rock', '#': 'cliff', '~': 'water',
       '^': 'shore_n', 'v': 'shore_s', '<': 'shore_w', '>': 'shore_e', ':': 'sand', '=': 'bridge',
       'C': 'cave', 'S': 'stairs', '+': 'grave', '*': 'flowers', 'A': 'statue', '[': 'dun_l',
       ']': 'dun_r', 'G': 'gate', 'X': 'crack', '_': 'path'}
DCH = {'.': 'floor', '#': 'wall', 'B': 'block', 'A': 'statue', '~': 'pool', 'D': 'door', 'L': 'locked',
       'H': 'shut', 'X': 'bwall', 'v': 'down', ' ': 'dark', '_': 'cavefloor', 'F': 'fire'}


def parse(rows, ch, ix):
    assert len(rows) == ROWS and all(len(r) == COLS for r in rows), rows
    return [ix[ch[c]] for r in rows for c in r]


# ---------------------------------------------------------------------------
# the land: each screen's biome and the places that matter
BIOME = [
    # 0       1        2        3        4        5        6        7
    ['mount', 'mount', 'mount', 'keep', 'mount', 'mount', 'mount', 'mount'],   # 0
    ['mount', 'mount', 'meadow', 'gate', 'meadow', 'mount', 'mount', 'mount'],  # 1
    ['forest', 'forest', 'meadow', 'meadow', 'meadow', 'lake', 'lake', 'lake'],  # 2
    ['forest', 'forest', 'grave', 'meadow', 'meadow', 'lake', 'lake', 'lake'],   # 3
    ['forest', 'forest', 'desert', 'desert', 'meadow', 'meadow', 'lake', 'lake'],  # 4
    ['forest', 'grave', 'desert', 'meadow', 'meadow', 'meadow', 'meadow', 'meadow'],  # 5
]
START = (4, 5)
# walls between screens: (c, r, side) closed ('E' or 'S' of the screen)
CLOSED = {(2, 0, 'E'), (3, 0, 'E'), (2, 1, 'E'), (3, 1, 'E'),   # the keep: only through its gate
          (4, 1, 'N'), (2, 1, 'N'),
          (6, 2, 'S'), (6, 3, 'E'), (7, 2, 'S'),               # the lake's island
          (1, 3, 'E'), (0, 4, 'E')}

HAND = {
    (4, 5): ['####C#....######', '##..........,..#', '#...............', '#.....oo...oo...',
             '...............,', '................', '................', '#.....oo...oo...',
             '#,..............', '#...............', '################'],
    (0, 2): ['TTTTTTTTTTTTTTTT', 'TT.....[]......T', 'T......SS......T', 'T...............',
             'T...T......T....', 'T...............', 'T...T......T....', 'T...............',
             'T..............T', 'TT............TT', 'TTTTTT....TTTTTT'],
    (7, 3): ['~~~~~~~~~~~~~~~~', '~vvvvvvvvvvvvvv~', '~>....[]......<~', '~>....SS......<~',
             '=>............<~', '=>.....o..o...<~', '=>............<~', '~>............<~',
             '~^^^^^^^^^^^^^^~', '~~~~~~~~~~~~~~~~', '~~~~~~~~~~~~~~~~'],
    (6, 3): ['~~~~~~~~~~~~~~~~', '~~~~~~~~~~~~~~~~', 'vvvvvvvvvvvvvvvv', '................',
             '...........=====', '...........=====', '...........=====', '^^^^^^^^^^^^^^^^',
             '~~~~~~~~~~~~~~~~', '~~~~~~~~~~~~~~~~', '~~~~~~~~~~~~~~~~'],
    (6, 0): ['################', '######[]########', '#.....SS.......#', '#...o......o...#',
             '#..............#', '#..............#', '#...o......o...#', '#...............',
             '##.............#', '###...........##', '######....######'],
    (3, 0): ['################', '#######[]#######', '#..A...SS...A..#', '#..............#',
             '#..A........A..#', '#..............#', '#..A........A..#', '#..............#',
             '##............##', '###..........###', '######....######'],
    (3, 1): ['######GGGG######', '##.....__.....##', '#......__......#', '#..oo..__..oo..#',
             '#......__.......', '#......__.......', '#......__.......', '#..oo..__..oo..#',
             '#......__......#', '##.....__.....##', '######....######'],
    (2, 4): ['#######C########', '#......,.......#', '#..............#', '#..:::.....:::..',
             '................', '................', '................', '#..:::.....:::..',
             '#..............#', '#..............#', '######....######'],
    (5, 1): ['######X#########', '#..............#', '#....o....o....#', '#...............',
             '................', '................', '................', '#....o....o....#',
             '#..............#', '##............##', '######....######'],
    (1, 1): ['#####C##########', '#..............#', '#..o.......o...#', '#...............',
             '#...............', '#...............', '#...............', '#..o.......o...#',
             '#..............#', '##............##', '######....######'],
    (7, 5): ['TTTTTTTTTTTTTTTT', 'T......C.......T', 'T...............', 'T...*.....*.....',
             '................', '................', '................', 'T...*.....*....T',
             'T..............T', 'TT............TT', 'TTTTTTTTTTTTTTTT'],
    (1, 5): ['TTTTTT....TTTTTT', 'T..............T', 'T..+..+..+..+...', 'T...............',
             'T..+..+..+..+...', 'T...............', 'T..+..+..+..+...', 'T...............',
             'T......C.......T', 'T..............T', 'TTTTTTTTTTTTTTTT'],
}

# what is where: the entrance tiles (column, row) of caves and dungeons
CAVE_AT = {(4, 5): (4, 0, 'sword'), (2, 4): (7, 0, 'shop'), (5, 1): (6, 0, 'money'),
           (1, 1): (5, 0, 'wsword'), (7, 5): (7, 1, 'fairy'), (1, 5): (7, 8, 'heart')}
DUNGEON_AT = {(0, 2): 0, (7, 3): 1, (6, 0): 2, (3, 0): 3}

# the foes of each biome: (kind, how many)
BFOES = {'meadow': [('octo', 4)], 'forest': [('mob', 3)], 'mount': [('tek', 4)],
         'lake': [('octob', 3)], 'desert': [('octob', 4)], 'grave': [('mob', 4)],
         'keep': [], 'gate': [('mob', 4)]}

WALLT = {'meadow': 'tree', 'forest': 'tree', 'mount': 'cliff', 'lake': 'tree', 'desert': 'rock',
         'grave': 'tree', 'keep': 'cliff', 'gate': 'cliff'}


PASS = {'.', ',', ':', '=', '_', '*', 'G'}


def hand_open(c, r, side):
    rows = HAND[(c, r)]
    if side == 'N':
        cells = [rows[0][x] for x in range(6, 10)]
    elif side == 'S':
        cells = [rows[ROWS - 1][x] for x in range(6, 10)]
    elif side == 'W':
        cells = [rows[y][0] for y in range(4, 7)]
    else:
        cells = [rows[y][COLS - 1] for y in range(4, 7)]
    return all(ch in PASS for ch in cells)


OPP = {'N': 'S', 'S': 'N', 'W': 'E', 'E': 'W'}


def exits(c, r):
    out = set()
    for side, (dc, dr) in (('N', (0, -1)), ('S', (0, 1)), ('W', (-1, 0)), ('E', (1, 0))):
        nc, nr = c + dc, r + dr
        if not (0 <= nc < W and 0 <= nr < H):
            continue
        mine = hand_open(c, r, side) if (c, r) in HAND else None
        theirs = hand_open(nc, nr, OPP[side]) if (nc, nr) in HAND else None
        if mine is not None and theirs is not None:
            assert mine == theirs, ((c, r), side)
        if mine is False or theirs is False:
            continue
        if mine is None and theirs is None and not exits_plain(c, r, side, nc, nr):
            continue
        out.add(side)
    return out


def exits_plain(c, r, side, nc, nr):
    if side == 'E' and (c, r, 'E') in CLOSED or side == 'W' and (nc, nr, 'E') in CLOSED:
        return False
    if side == 'S' and (c, r, 'S') in CLOSED or side == 'N' and (nc, nr, 'S') in CLOSED:
        return False
    if side == 'N' and (c, r, 'N') in CLOSED or side == 'S' and (nc, nr, 'N') in CLOSED:
        return False
    return True


def gen_screen(c, r):
    """a screen of its biome, its exits open"""
    rnd = random.Random(c * 31 + r * 7 + 1979)
    bio = BIOME[r][c]
    g = [['.'] * COLS for _ in range(ROWS)]
    wall = {'tree': 'T', 'cliff': '#', 'rock': 'o'}[WALLT[bio]]
    ex = exits(c, r)
    for x in range(COLS):
        g[0][x] = g[ROWS - 1][x] = wall
    for y in range(ROWS):
        g[y][0] = g[y][COLS - 1] = wall
    if 'N' in ex:
        for x in range(6, 10):
            g[0][x] = '.'
    if 'S' in ex:
        for x in range(6, 10):
            g[ROWS - 1][x] = '.'
    if 'W' in ex:
        for y in range(4, 7):
            g[y][0] = '.'
    if 'E' in ex:
        for y in range(4, 7):
            g[y][COLS - 1] = '.'
    # the middle cross is kept clear: rows 4-6, columns 6-9
    def free(x, y):
        return not (4 <= y <= 6 or 6 <= x <= 9) and 1 < x < COLS - 2 and 1 < y < ROWS - 2
    if bio in ('meadow', 'gate'):
        for (x, y) in ((3, 2), (12, 2), (3, 8), (12, 8)):
            if rnd.random() < 0.8:
                for dx in (0, 1):
                    g[y][x + dx] = 'b'
        for _ in range(3):
            x, y = rnd.randrange(2, 14), rnd.randrange(2, 9)
            if free(x, y):
                g[y][x] = ','
    elif bio == 'forest':
        for y in (2, 8):
            for x in range(2, 14, 2):
                if free(x, y) and rnd.random() < 0.75:
                    g[y][x] = 'T'
    elif bio == 'mount':
        for _ in range(7):
            x, y = rnd.randrange(2, 14), rnd.randrange(2, 9)
            if free(x, y):
                g[y][x] = 'o'
                if free(x + 1, y):
                    g[y][x + 1] = 'o'
    elif bio == 'lake':
        for y in range(2, 9):
            for x in range(2, 14):
                if free(x, y) and (x < 5 or x > 10) and 2 < y < 8:
                    g[y][x] = '~'
        for y in range(ROWS):
            for x in range(COLS):
                if g[y][x] == '~':
                    if g[y - 1][x] != '~':
                        g[y][x] = '^'
                    elif g[y + 1][x] != '~':
                        g[y][x] = 'v'
    elif bio == 'desert':
        for y in range(1, ROWS - 1):
            for x in range(1, COLS - 1):
                if g[y][x] == '.' and rnd.random() < 0.35:
                    g[y][x] = ':'
        for (x, y) in ((4, 3), (11, 3), (4, 7), (11, 7)):
            g[y][x] = 'A'
    elif bio == 'grave':
        for y in (2, 8):
            for x in range(3, 13, 3):
                if free(x, y):
                    g[y][x] = '+'
    return [''.join(row) for row in g]


def check_land():
    """every screen's exits agree with its neighbours', and every cave and
    dungeon can be walked to from the start"""
    seen, todo = {START}, [START]
    while todo:
        c, r = todo.pop()
        for side in exits(c, r):
            dc, dr = {'N': (0, -1), 'S': (0, 1), 'W': (-1, 0), 'E': (1, 0)}[side]
            n = (c + dc, r + dr)
            assert OPP[side] in exits(*n), ((c, r), side)
            if n not in seen:
                seen.add(n)
                todo.append(n)
    for at in list(CAVE_AT) + list(DUNGEON_AT):
        assert at in seen, at
    return seen


def land():
    """[screen r*W+c] = 176 tile numbers"""
    check_land()
    out = []
    for r in range(H):
        for c in range(W):
            rows = HAND.get((c, r)) or gen_screen(c, r)
            out.append(parse(rows, LCH, LAND_IX))
    return out


def land_info():
    """each screen: its foes (kind, count), its cave (tile, kind) and its
    dungeon (tile, number): 8 bytes"""
    out = []
    for r in range(H):
        for c in range(W):
            foes = BFOES[BIOME[r][c]]
            if (c, r) == START:
                foes = []
            b = bytearray(8)
            if foes:
                b[0], b[1] = FT[foes[0][0]], foes[0][1]
            if (c, r) in CAVE_AT:
                x, y, kind = CAVE_AT[(c, r)]
                b[2], b[3] = y * COLS + x, CAVES.index(kind) + 1
            if (c, r) in DUNGEON_AT:
                b[4] = DUNGEON_AT[(c, r)] + 1
                rows = HAND[(c, r)]
                for y in range(ROWS):
                    for x in range(COLS):
                        if rows[y][x] == 'S':
                            b[5] = y * COLS + x
                            break
                    else:
                        continue
                    break
            out.append(bytes(b))
    return out


# ---------------------------------------------------------------------------
# the caves: what each holds
CAVES = ['sword', 'shop', 'money', 'wsword', 'fairy', 'heart']
CAVE_TEXT = {
    'sword': ('THE ROAD AHEAD IS PERILOUS.', 'TAKE THIS SWORD WITH YOU.'),
    'shop': ('GOODS FOR THE BRAVE.', 'TOUCH ONE TO BUY IT.'),
    'money': ('KEEP THIS QUIET, TRAVELLER.', 'IT IS YOURS.'),
    'wsword': ('THE BLADE OF LIGHT AWAITS', 'A HEART OF FIVE.'),
    'fairy': ('REST HERE A WHILE.', ''),
    'heart': ('YOU HAVE COME FAR.', 'TAKE THIS FOR YOUR TRAVELS.'),
}
# the things laid out in each (the item, its price; 0 free)
CAVE_GOODS = {'sword': [('sword', 0)], 'shop': [('bomb', 20), ('potion', 40), ('key', 60)],
              'money': [('rupee5', 0)], 'wsword': [('wsword', 0)], 'fairy': [('fairy0', 0)],
              'heart': [('container', 0)]}
CAVE_ROOM = ['                ', '                ', '##____________##', '##___F____F___##',
             '##____________##', '##____________##', '##____________##', '##____________##',
             '##____________##', '#######__#######', '#######__#######']

# ---------------------------------------------------------------------------
# the dungeons: rooms on a grid; each its layout of blocks, its foes, and what
# it holds.  Doors: between two rooms side by side, 'D' open, 'L' locked
# (a key opens it), 'H' shut until the room's foes are gone, 'X' a wall a
# bomb opens.
LAYOUTS = {
    'empty': [],
    'corners': [(3, 3), (12, 3), (3, 7), (12, 7)],
    'pillars': [(4, 3), (7, 3), (8, 3), (11, 3), (4, 7), (7, 7), (8, 7), (11, 7)],
    'center': [(7, 5), (8, 5), (7, 4), (8, 4), (7, 6), (8, 6)],
    'rows': [(x, y) for y in (3, 7) for x in range(4, 12, 2)],
    'statues': [(5, 4), (10, 4), (5, 6), (10, 6)],
    'pool': [],
    'boss': [(3, 3), (12, 3), (3, 7), (12, 7)],
}

DUNGEONS = [
    {   # the first: the forest's
        'rooms': {
            (1, 3): ('empty', [], None),                         # the way in
            (0, 3): ('corners', [('keese', 3)], 'key'),
            (2, 3): ('rows', [('stal', 3)], 'key'),
            (1, 2): ('pillars', [('gel', 5)], None),
            (0, 2): ('statues', [('stal', 4)], 'rang'),
            (1, 1): ('center', [('keese', 4)], 'key'),
            (2, 1): ('corners', [('gel', 4), ('stal', 2)], None),
            (1, 0): ('boss', [('dragon', 1)], 'container'),
            (2, 0): ('empty', [], 'shard'),
        },
        'doors': {((1, 3), (0, 3)): 'D', ((1, 3), (2, 3)): 'D', ((1, 3), (1, 2)): 'L',
                  ((1, 2), (0, 2)): 'H', ((1, 2), (1, 1)): 'L', ((1, 1), (2, 1)): 'D',
                  ((1, 1), (1, 0)): 'L', ((1, 0), (2, 0)): 'H'},
        'enter': (1, 3), 'pal': 0,
    },
    {   # the second: the lake's
        'rooms': {
            (1, 3): ('empty', [], None),
            (1, 2): ('pillars', [('rope', 4)], 'key'),
            (0, 2): ('rows', [('gor', 3)], None),
            (0, 1): ('corners', [('gel', 6)], 'key'),
            (2, 2): ('center', [('keese', 5)], 'key'),
            (2, 1): ('statues', [('gor', 3)], 'bow'),
            (1, 1): ('rows', [('rope', 3), ('stal', 2)], None),
            (1, 0): ('boss', [('spider', 1)], 'container'),
            (0, 0): ('empty', [], 'shard'),
        },
        'doors': {((1, 3), (1, 2)): 'D', ((1, 2), (0, 2)): 'D', ((0, 2), (0, 1)): 'L',
                  ((1, 2), (2, 2)): 'D', ((2, 2), (2, 1)): 'H', ((1, 2), (1, 1)): 'L',
                  ((1, 1), (2, 1)): 'D', ((1, 1), (1, 0)): 'L', ((1, 0), (0, 0)): 'H',
                  ((0, 1), (1, 1)): 'X'},
        'enter': (1, 3), 'pal': 1,
    },
    {   # the third: the mountain's
        'rooms': {
            (1, 3): ('empty', [], None),
            (0, 3): ('corners', [('gor', 4)], 'key'),
            (1, 2): ('pillars', [('stal', 4), ('keese', 2)], None),
            (2, 2): ('rows', [('rope', 5)], 'key'),
            (2, 1): ('statues', [('gor', 4)], 'key'),
            (1, 1): ('center', [('gel', 4), ('gor', 2)], None),
            (0, 1): ('corners', [('stal', 5)], 'container'),
            (1, 0): ('boss', [('wyrm', 1)], 'container'),
            (0, 0): ('empty', [], 'shard'),
        },
        'doors': {((1, 3), (0, 3)): 'D', ((1, 3), (1, 2)): 'L', ((1, 2), (2, 2)): 'D',
                  ((2, 2), (2, 1)): 'L', ((2, 1), (1, 1)): 'H', ((1, 1), (0, 1)): 'X',
                  ((1, 1), (1, 0)): 'L', ((1, 0), (0, 0)): 'H'},
        'enter': (1, 3), 'pal': 2,
    },
    {   # the keep
        'rooms': {
            (1, 2): ('empty', [], None),
            (0, 2): ('pillars', [('stal', 5)], 'key'),
            (2, 2): ('rows', [('gor', 5)], 'key'),
            (1, 1): ('statues', [('stal', 3), ('gor', 3)], None),
            (1, 0): ('boss', [('king', 1)], None),
        },
        'doors': {((1, 2), (0, 2)): 'D', ((1, 2), (2, 2)): 'D', ((1, 2), (1, 1)): 'L',
                  ((1, 1), (1, 0)): 'L'},
        'enter': (1, 2), 'pal': 3,
    },
]
ITEMS = ['key', 'rang', 'bow', 'container', 'shard', 'bomb', 'rupee', 'heart', 'sword',
         'wsword', 'potion', 'rupee5', 'fairy0']
IT = {n: i + 1 for i, n in enumerate(ITEMS)}


def side_of(a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    return {(0, -1): 'N', (0, 1): 'S', (-1, 0): 'W', (1, 0): 'E'}[(dx, dy)]


def dungeon_rooms():
    """every dungeon room: (dungeon, (x, y), tiles 176, info 16 bytes).
    info: foe kind and count, a second kind and count, the item (IT) and
    how it comes (0 lying there, 1 when the room's foes are gone), the
    rooms through each door N E S W (index + 1; $FF the way out; 0 none)"""
    rooms = []
    index = {}
    for d, D in enumerate(DUNGEONS):
        for xy in D['rooms']:
            index[(d, xy)] = len(rooms)
            rooms.append((d, xy))
    out = []
    for d, xy in rooms:
        D = DUNGEONS[d]
        lay, foes, item = D['rooms'][xy]
        g = [['#'] * COLS for _ in range(ROWS)]
        for y in range(2, 9):
            for x in range(2, 14):
                g[y][x] = '.'
        for (x, y) in LAYOUTS[lay]:
            g[y][x] = 'A' if lay == 'statues' else 'B'
        nb = [0, 0, 0, 0]
        for (a, b), kind in D['doors'].items():
            for me, other in ((a, b), (b, a)):
                if me != xy:
                    continue
                s = side_of(me, other)
                ch = {'D': 'D', 'L': 'L', 'H': 'H', 'X': 'X'}[kind]
                if s == 'N':
                    for x in (7, 8):
                        g[0][x] = g[1][x] = ch
                elif s == 'S':
                    for x in (7, 8):
                        g[9][x] = g[10][x] = ch
                elif s == 'W':
                    g[5][0] = g[5][1] = ch
                else:
                    g[5][14] = g[5][15] = ch
                nb['NESW'.index(s)] = index[(d, other)] + 1
        if xy == D['enter']:                                  # the way out, south
            for x in (7, 8):
                g[9][x] = g[10][x] = 'D'
            nb[2] = 0xFF
        info = bytearray(16)
        if foes:
            info[0], info[1] = FT[foes[0][0]], foes[0][1]
            if len(foes) > 1:
                info[2], info[3] = FT[foes[1][0]], foes[1][1]
        if item:
            info[4] = IT[item]
            info[5] = 1 if foes and item not in ('shard',) else 0
        info[6:10] = bytes(nb)
        info[10] = d
        info[11] = 1 if lay == 'boss' else 0
        out.append((d, xy, parse([''.join(r) for r in g], DCH, DUN_IX), bytes(info)))
    return out


def cave_tiles():
    return parse(CAVE_ROOM, DCH, DUN_IX)


def show():
    L = land()
    for r in range(H):
        for y in range(ROWS):
            line = ''
            for c in range(W):
                sc = L[r * W + c]
                inv = {v: k for k, v in LCH.items()}
                line += ''.join(inv[art.LAND[t][0]] if False else
                                {v: k for k, v in LCH.items()}[art.LAND[t][0]]
                                for t in sc[y * COLS:(y + 1) * COLS]) + ' '
            print(line)
        print()


if __name__ == '__main__':
    show()
    for d, xy, t, info in dungeon_rooms():
        print(d, xy, info.hex())
