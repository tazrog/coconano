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

Each level has a bonus room: one screen, 16 columns after its last (`main`),
that the camera never scrolls to.  One pipe goes down into it (Down on its
mouth), and the room's pipe on its side brings him back up out of another
pipe further on: `warp` is (in pipe's column, its mouth's row, out pipe's
column, its mouth's row).
"""
ROWS = 11
GROUND = 9


class Level:
    def __init__(self, width, room=0):
        self.w = width + room
        self.main = width
        self.g = [[' '] * self.w for _ in range(ROWS)]
        self.enemies = []
        self.warp = None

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

    def room(self, ceiling=False):
        """the bonus room, one screen after the level: he drops in at its left,
        coins over a block of bricks, the way out a pipe on its side"""
        c0 = self.main
        for c in range(c0, c0 + 16):
            self.put(c, 9, '#')
            self.put(c, 10, '#')
            if ceiling and c > c0 + 3:
                self.put(c, 0, 'B')
        for r in range(0, 9):
            self.put(c0, r, 'B')
        for r in (6, 7, 8):
            self.row(c0 + 3, r, 'BBBBBBB')
        self.row(c0 + 3, 5, 'ooooooo')
        self.row(c0 + 4, 3, 'ooooo')
        self.row(c0 + 4, 1, 'ooooo')
        # the way out: a pipe on its side, its mouth to the left, and up the wall
        self.put(c0 + 12, 7, 'X')
        self.put(c0 + 12, 8, 'Y')
        self.put(c0 + 13, 7, '}')
        self.put(c0 + 13, 8, '}')
        for r in range(0, 9):
            self.put(c0 + 14, r, '{')
            self.put(c0 + 15, r, '}')

    def tree(self, c, r, w):
        """a treetop w blocks wide at row r, its stem down to the bottom
        (the stem is scenery: only the top is stood on)"""
        self.put(c, r, '(')
        for i in range(1, w - 1):
            self.put(c + i, r, '=')
        self.put(c + w - 1, r, ')')
        # its stem: one column under a narrow top, two under a wide one (less
        # of the screen to draw again as it scrolls)
        stem = [c + w // 2] if w <= 4 else [c + w // 2 - 1, c + w // 2]
        for i in stem:
            for rr in range(r + 1, ROWS):
                self.put(i, rr, '!')

    def floor(self, c0, c1, top=GROUND):
        """castle stone from row top to the bottom: the bottom two rows are
        the level's ground (drawn as castle stone), so the renderer's fast
        paths take them"""
        for c in range(c0, c1):
            for r in range(top, ROWS):
                self.put(c, r, '#' if r >= GROUND else '%')

    def lava(self, c0, c1):
        for c in range(c0, c1):
            self.put(c, ROWS - 2, '~')
            self.put(c, ROWS - 1, '&')

    def enemy(self, c, r, kind):
        self.enemies.append((c, r, kind))

    def check(self):
        for r in self.g:
            assert len(r) == self.w
        assert self.w <= 192
        if self.warp:
            ic, ir, oc, orow = self.warp
            for c, r in ((ic, ir), (oc, orow)):
                assert (self.g[r][c], self.g[r][c + 1]) == ('[', ']'), ('no pipe mouth', c, r)
        return self


def level1():
    L = Level(176, room=16)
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
    # down the fourth pipe to the bonus room, and up out of the short one
    # before the last staircase
    L.room()
    L.warp = (56, GROUND - 4, 156, GROUND - 2)
    return L.check()


def level2():
    L = Level(160, room=16)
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
    # down the tallest of the three pipes, and up out of the last
    L.room(ceiling=True)
    L.warp = (64, GROUND - 4, 72, GROUND - 2)
    return L.check()


def level3():
    """the treetops: high over a drop, with lifts where the gaps are wide"""
    L = Level(176)
    L.ground(0, 14)
    for c, r, w in ((6, 1, 1), (19, 0, 2), (33, 1, 1), (50, 0, 3), (66, 1, 1), (83, 0, 2),
                    (99, 1, 1), (115, 0, 3), (131, 1, 1), (148, 0, 2)):
        L.cloud(c, r, w)
    trees = [(16, 7, 4), (22, 6, 4), (28, 4, 5), (35, 7, 3), (40, 5, 6), (57, 5, 4), (63, 8, 3),
             (68, 6, 5), (75, 3, 4), (85, 6, 6), (93, 8, 3), (98, 5, 4), (104, 7, 5), (120, 7, 4),
             (126, 4, 5), (133, 7, 3), (138, 5, 6), (146, 8, 4)]
    for c, r, w in trees:
        L.tree(c, r, w)
    # coins over some of them
    for c, r, w in ((28, 4, 5), (57, 5, 4), (85, 6, 6), (126, 4, 5), (138, 5, 6)):
        L.row(c + 1, r - 3, 'o' * (w - 2))
    L.row(49, 2, 'ooo')
    L.row(112, 3, 'oooo')
    # lifts across the wide gaps: one sideways, one up and down, one sideways
    L.enemy(47, 4, 'z')
    L.enemy(80, 6, 'v')
    L.enemy(110, 6, 'z')
    # those on the treetops
    L.enemy(43, 4, 'k')
    L.enemy(70, 5, 'g')
    L.enemy(88, 5, 'k')
    L.enemy(106, 6, 'g')
    L.enemy(140, 4, 'k')
    # the ground again, the flag and the castle
    L.ground(152, 176)
    L.enemy(156, 8, 'g')
    L.enemy(158, 8, 'g')
    L.stair_up(158, 3)
    L.flag(163)
    L.castle(164)                   # (its door 3 blocks past the pole, as 1-1's)
    return L.check()


def level4():
    """the castle: lava, firebars, and the Lava King on his bridge"""
    L = Level(160)
    for c in range(L.w):
        L.put(c, 0, '%')
    for c in range(0, 16):
        L.put(c, 1, '%')
    L.floor(0, 14)
    L.lava(14, 17)
    L.floor(17, 30, top=8)
    L.put(23, 4, 'U'); L.enemy(23, 3, 'F')
    L.lava(30, 33)
    L.floor(33, 45)
    L.floor(38, 40, top=6)
    L.put(43, 5, 'U'); L.enemy(43, 4, 'F')
    L.lava(45, 49)
    L.floor(49, 52, top=7)
    L.lava(52, 55)
    L.floor(55, 70)
    for c in range(62, 69):
        for r in range(1, 4):
            L.put(c, r, '%')
    L.put(60, 5, 'U'); L.enemy(60, 4, 'F')
    L.put(67, 7, 'U'); L.enemy(67, 6, 'F')
    L.lava(70, 74)
    L.floor(74, 90, top=8)
    L.put(81, 4, 'U'); L.enemy(81, 3, 'F')
    L.lava(90, 93)
    L.floor(93, 110)
    L.floor(100, 104, top=6)
    L.put(107, 5, 'U'); L.enemy(107, 4, 'F')
    L.lava(110, 113)
    L.floor(113, 128, top=8)
    # the bridge over the lava, the Lava King on it, the axe at its end
    L.lava(128, 142)
    for c in range(128, 142):
        L.put(c, 8, '_')
    L.enemy(137, 7, 'K')
    L.put(142, 7, 'A')
    L.floor(142, 160, top=8)
    return L.check()


START = (2, 8)
LEVELS = {1: level1, 2: level2, 3: level3, 4: level4}
# the enemy list's kinds, in the order the game numbers them (actors.asm's SPAWNK):
# the walker, the shelled one, a lift that goes up and down, one that goes
# sideways, a firebar (its block), the Lava King
KINDS = ['g', 'k', 'v', 'z', 'F', 'K']
PREVIEW = {'g': 'goomba1', 'k': 'koopa1', 'v': 'lift', 'z': 'lift', 'F': 'fire', 'K': 'king1a'}
