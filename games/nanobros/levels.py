"""levels.py -- the two levels, laid out block by block.

A level is 11 rows of blocks (row 0 the top, rows 9-10 the ground) and W
columns, each block 16 x 16 of the arcade's pixels.  Each level is built here
by placing things -- ground, pipes, blocks, scenery -- so the layouts read
as what they are.  They are this game's own.

Cell letters (art.py's tiles):

    ' ' sky        '#' ground      'B' brick      '?' question (a coin)
    'M' question (a mushroom)      'C' brick with ten coins
    'H' hard block 'o' a coin      '[' ']' a pipe's mouth  '{' '}' its body
    'P' '|' the flagpole           castle: 't' top, 'w' wall, 'D' door top,
    'q' door, 'W' window           scenery: bushes 'b' 'n' 'd', hills '^' '/'
    '\\' 'm' 'f', clouds 'c' 'e' 'r'   level 2: 'X' 'Y' the exit pipe's mouth

Enemies are a list of (column, row, kind): 'g' the mushroom walker, 'k' the
shelled one.  The hero starts at START (column, row of his feet's block).
"""
ROWS = 11
GROUND = 9


class Level:
    def __init__(self, width):
        self.w = width
        self.g = [[' '] * width for _ in range(ROWS)]
        self.enemies = []

    def put(self, c, r, ch):
        if 0 <= c < self.w and 0 <= r < ROWS:
            self.g[r][c] = ch

    def ground(self, c0, c1):
        for c in range(c0, c1):
            self.put(c, 9, '#')
            self.put(c, 10, '#')

    def pit(self, c0, c1):
        for c in range(c0, c1):
            self.put(c, 9, ' ')
            self.put(c, 10, ' ')

    def row(self, c, r, s):
        for i, ch in enumerate(s):
            if ch != '.':
                self.put(c + i, r, ch)

    def pipe(self, c, h, floor=GROUND):
        top = floor - h
        self.put(c, top, '[')
        self.put(c + 1, top, ']')
        for r in range(top + 1, floor):
            self.put(c, r, '{')
            self.put(c + 1, r, '}')

    def stair_up(self, c, n, floor=GROUND):
        for i in range(n):
            for r in range(floor - 1 - i, floor):
                self.put(c + i, r, 'H')

    def stair_down(self, c, n, floor=GROUND):
        for i in range(n):
            for r in range(floor - (n - i), floor):
                self.put(c + i, r, 'H')

    def cloud(self, c, r, w):
        self.put(c, r, 'c')
        for i in range(w):
            self.put(c + 1 + i, r, 'e')
        self.put(c + 1 + w, r, 'r')

    def bush(self, c, w):
        self.put(c, 8, 'b')
        for i in range(w):
            self.put(c + 1 + i, 8, 'n')
        self.put(c + 1 + w, 8, 'd')

    def hill(self, c, big):
        if big:                     # five wide, three high
            self.put(c + 2, 6, '^')
            self.put(c + 1, 7, '/'); self.put(c + 2, 7, 'm'); self.put(c + 3, 7, '\\')
            self.put(c, 8, '/'); self.put(c + 1, 8, 'm'); self.put(c + 2, 8, 'f')
            self.put(c + 3, 8, 'm'); self.put(c + 4, 8, '\\')
        else:                       # three wide, two high
            self.put(c + 1, 7, '^')
            self.put(c, 8, '/'); self.put(c + 1, 8, 'm'); self.put(c + 2, 8, '\\')

    def flag(self, c):
        self.put(c, 0, 'P')
        for r in range(1, GROUND - 1):
            self.put(c, r, '|')
        self.put(c, GROUND - 1, 'H')

    def castle(self, c):
        # five wide: battlements, a window row, the door
        for i in range(5):
            self.put(c + i, 6, 't' if i in (0, 2, 4) else ' ')
        self.row(c, 6, 't.t.t')
        self.row(c, 7, 'wwWww')
        self.row(c, 8, 'wwDww')
        self.put(c + 2, 8, 'D')
        self.row(c + 1, 5, 't.t')
        self.put(c + 2, 5, 'W')

    def enemy(self, c, r, kind):
        self.enemies.append((c, r, kind))

    def check(self):
        for r in self.g:
            assert len(r) == self.w
        return self


def level1():
    L = Level(176)
    L.ground(0, 176)
    # scenery
    for c in (0, 48, 96, 144):
        L.hill(c, True)
        L.hill(c + 16, False)
    for c in (11, 41, 59, 89, 107, 137, 155):
        L.bush(c, (c // 11) % 3 + 1)
    for c, r, w in ((8, 1, 1), (19, 0, 1), (27, 1, 3), (36, 0, 2), (56, 1, 1), (67, 0, 1),
                    (75, 1, 3), (84, 0, 2), (104, 1, 1), (115, 0, 1), (123, 1, 3), (132, 0, 2)):
        L.cloud(c, r, w)
    # the first blocks
    L.put(15, 5, '?')
    L.row(19, 5, 'B?BMB')
    L.put(21, 1, '?')
    L.enemy(22, 8, 'g')
    # pipes, rising
    L.pipe(27, 2)
    L.pipe(37, 3)
    L.enemy(41, 8, 'g')
    L.pipe(45, 4)
    L.enemy(51, 8, 'g')
    L.enemy(53, 8, 'g')
    L.pipe(56, 4)
    # a hidden-looking run of bricks over the first pit
    L.pit(66, 68)
    L.row(74, 5, 'BMB')
    L.row(77, 1, 'BBBBBBBB')
    L.enemy(78, 0, 'g')
    L.enemy(80, 0, 'g')
    L.pit(83, 86)
    L.row(87, 1, 'BBB?')
    L.put(90, 5, 'C')
    L.enemy(93, 8, 'g')
    L.enemy(95, 8, 'g')
    L.row(96, 5, 'BB')
    L.put(102, 5, '?')
    L.put(105, 5, '?')
    L.put(105, 1, 'M')
    L.put(108, 5, '?')
    L.enemy(104, 8, 'k')
    L.enemy(112, 8, 'g')
    L.enemy(114, 8, 'g')
    L.put(114, 5, 'B')
    L.row(117, 1, 'BBB')
    L.row(124, 1, 'B??B')
    L.row(125, 5, 'BB')
    L.enemy(120, 8, 'g')
    L.enemy(122, 8, 'g')
    # the staircases and the gap between them
    L.stair_up(130, 4)
    L.stair_down(136, 4)
    L.stair_up(144, 4)
    L.put(148, 5, 'H'); L.put(148, 6, 'H'); L.put(148, 7, 'H'); L.put(148, 8, 'H')
    L.pit(149, 151)
    L.stair_down(151, 4)
    L.pipe(156, 2)
    L.enemy(158, 8, 'g')
    L.enemy(159, 8, 'g')
    # the long staircase to the flag
    L.stair_up(161, 8 if False else 6)
    L.put(167, 3, 'H'); L.put(167, 4, 'H'); L.put(167, 5, 'H'); L.put(167, 6, 'H')
    L.put(167, 7, 'H'); L.put(167, 8, 'H')
    L.flag(170)
    L.castle(171)
    return L.check()


def level2():
    L = Level(160)
    L.ground(0, 160)
    # the ceiling, and the wall at the start
    for c in range(6, 150):
        L.put(c, 0, 'B')
    for r in range(1, 9):
        L.put(0, r, 'B')
    L.row(10, 5, '?????')
    L.enemy(16, 8, 'g')
    L.enemy(18, 8, 'g')
    L.stair_up(21, 4)
    L.row(25, 4, 'oooo')
    L.row(29, 2, 'B.BB.B')
    L.row(29, 5, 'BMBBBB')
    L.enemy(32, 8, 'k')
    L.row(37, 1, 'oooooo')
    L.row(37, 2, 'BBBBBB')
    L.row(38, 6, 'BBBB')
    L.row(38, 5, 'oooo')
    L.pit(45, 47)
    L.row(48, 5, 'BBCBB')
    L.row(48, 4, 'ooooo')
    L.enemy(51, 8, 'g')
    L.enemy(53, 8, 'g')
    L.enemy(55, 8, 'g')
    L.pipe(58, 3)
    L.pipe(64, 4)
    L.enemy(68, 8, 'k')
    L.pipe(72, 2)
    L.pit(76, 79)
    L.row(80, 6, 'BBBBBBBB')
    L.row(80, 5, 'oooooooo')
    L.row(82, 2, 'BBBB')
    L.enemy(84, 5, 'g')
    L.row(92, 5, 'B?B')
    L.row(98, 3, 'HHH')
    L.row(98, 7, 'oo')
    L.enemy(104, 8, 'g')
    L.enemy(106, 8, 'g')
    L.pit(110, 113)
    L.row(114, 5, 'BBMBB')
    L.stair_up(122, 4)
    L.stair_down(126, 4)
    L.row(132, 4, 'oooo')
    L.row(132, 5, 'BBBB')
    L.enemy(136, 8, 'k')
    L.enemy(140, 8, 'g')
    # the exit: a pipe on its side, its mouth facing the way you walk
    for r in range(1, 9):
        L.put(152, r, 'B')
        L.put(153, r, 'B')
    L.put(150, 7, 'X')
    L.put(150, 8, 'Y')
    L.put(151, 7, '}')
    L.put(151, 8, '}')
    L.put(150, 1, ' ')
    for c in range(150, 160):
        L.put(c, 0, 'B')
    return L.check()


START = (2, 8)
LEVELS = {1: level1, 2: level2}
