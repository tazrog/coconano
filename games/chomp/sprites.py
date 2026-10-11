"""sprites.py -- every moving thing, as colour-pixel art.

A cell is 8 colour pixels (16 dots) across and 12 lines down -- the arcade's
16 x 16 sprite at this screen's scale.  Letters are colours:

    .  see-through     K black     B blue      O orange    W white
    P  peach (orange/white, checkered)          C light blue (blue/white)
    L  light orange (orange, orange, white)     R red-brown (orange/black)

Pac-Man and his death are drawn from geometry (a circle with a wedge out of
it, in the arcade's square pixels, squeezed to this screen's 3/4 height);
the ghosts and the fruit are drawn by hand."""
import math

CW, CH = 8, 12            # the cell, colour pixels x lines

def mix(ch, x, y):
    """The plain colour (0-3) a letter is at colour pixel x, line y.  The
    mixed colours alternate by LINE, not by pixel: the Nano's artifact
    filter turns pixel-to-pixel changes into coloured fringes, while lines
    of plain colour stay clean."""
    if ch == 'P': return 2 if y % 3 == 2 else 3      # pale pink: white, white, orange
    if ch == 'C': return 1 if y & 1 else 3           # light blue: white, blue
    if ch == 'R': return 0 if y & 1 else 2           # red-brown: orange, black
    if ch == 'L': return 3 if y % 3 == 2 else 2      # light orange: orange, orange, white
    return {'K': 0, 'B': 1, 'O': 2, 'W': 3}[ch]

# --- Pac-Man ----------------------------------------------------------------------
R_PAC = 6.6               # arcade pixels
def pac(angle, mouth, colour='O'):
    """angle: the way he faces (degrees, 0 right, 90 up); mouth: the wedge's
    half-angle in degrees (0 shut)."""
    g = [['.'] * CW for _ in range(CH)]
    for y in range(CH):
        for x in range(CW):
            hit = 0
            for sy in range(4):
                for sx in range(4):
                    ax = (2 * x + (sx + 0.5) / 2) - 7.0          # dots, centre at dot 7
                    ay = ((y + (sy + 0.5) / 4) - 6.0) / 0.75     # lines to arcade pixels
                    if ax * ax + ay * ay > R_PAC * R_PAC:
                        continue
                    a = math.degrees(math.atan2(-ay, ax))
                    d = abs((a - angle + 180) % 360 - 180)
                    if mouth > 0 and d < mouth and ax * ax + ay * ay > 0.6:
                        continue
                    hit += 1
            if hit >= 8:
                g[y][x] = colour
    return [''.join(r) for r in g]

DIRS = {'R': 0, 'L': 180, 'U': 90, 'D': 270}
PAC = {}
for d, a in DIRS.items():
    PAC[d + '1'] = pac(a, 28)        # half open
    PAC[d + '2'] = pac(a, 52)        # wide open
PAC['C'] = pac(0, 0)                 # shut: a full disc
# dying: the mouth opens from the top until nothing is left
DEATH = [pac(90, m) for m in (20, 40, 60, 80, 100, 120, 140, 160, 175)]
DEATH.append([
    "........",
    "..W..W..",
    "...WW...",
    ".W....W.",
    "...WW...",
    "..W..W..",
    "........",
    "........",
    "........",
    "........",
    "........",
    "........"])

# --- the ghosts -------------------------------------------------------------------
GHOST_BODY = [
    "..XXX...",
    ".XXXXX..",
    "XXXXXXX.",
    "XXXXXXX.",
    "XXXXXXX.",
    "XXXXXXX.",
    "XXXXXXX.",
    "XXXXXXX.",
    "XXXXXXX.",
    "XXXXXXX.",
]
SKIRT = {1: ["X.XX.XX.", "........"],
         2: ["XX.X.XX.", "X.....X."]}
# eyes: whites at columns 1-2 and 4-5, lines 3-5; the pupils look the way it goes
EYES = {'R': ((2, 4), (5, 4)), 'L': ((1, 4), (4, 4)), 'U': ((1, 3), (4, 3)), 'D': ((2, 5), (5, 5))}
EYE_SHIFT = {'R': 0, 'L': 0, 'U': 0, 'D': 0}

def ghost(body, frame, look=None, eyes_only=False, face=None):
    g = [list('.' * CW) for _ in range(CH)]
    rows = GHOST_BODY + SKIRT[frame]
    for y, r in enumerate(rows):
        for x, c in enumerate(r):
            if c == 'X' and not eyes_only:
                g[y][x] = body
    if look:
        for ex in (1, 4):
            for y in (3, 4, 5):
                for dx in (0, 1):
                    g[y][ex + dx] = 'W'
        for (px, py) in EYES[look]:
            g[py][px] = 'B'
            if py < 5: g[py + 1][px] = 'B'
    if face:                                  # frightened: two eyes and a wavy mouth
        fc, = face
        for (px, py) in ((2, 3), (4, 3)):
            g[py][px] = fc
        for x, y in ((1, 7), (2, 6), (3, 7), (4, 6), (5, 7)):
            g[y][x] = fc
    return [''.join(r) for r in g]

GHOSTS = {'red': 'R', 'pink': 'P', 'cyan': 'C', 'orange': 'L'}

# --- fruit ------------------------------------------------------------------------
FRUIT = {
 'cherry': ["......B.", ".....B..", "....B.B.", "...B..B.", "..B....B", ".OO...B.",
            "OOOO.OO.", "OWOOOOOO", "OOOOOWOO", ".OO.OOOO", ".....OO.", "........"],
 'strawberry': ["...B....", "..BBB...", ".OOOOO..", "OWOOWOO.", "OOOOOOO.", "OWOOOWO.",
                ".OOWOO..", ".OOOOO..", "..OWO...", "...O....", "........", "........"],
 'orange': ["...B....", "..BB....", ".LLLLL..", "LLLLLLL.", "LLLLLLL.", "LLLLLLL.",
            "LLLLLLL.", ".LLLLL..", "..LLL...", "........", "........", "........"],
 'apple': ["...B....", "..B.....", ".OO.OO..", "OOOOOOO.", "OWOOOOO.", "OWOOOOO.",
           "OOOOOOO.", ".OOOOO..", "..O.O...", "........", "........", "........"],
 'melon': ["...W....", "..CCC...", ".CBCBC..", "CBCBCBC.", "CCBCBCC.", "CBCBCBC.",
           ".CBCBC..", "..CCC...", "........", "........", "........", "........"],
 'galaxian': ["...W....", "..WWW...", "..OWO...", "BBOOOBB.", "B.OOO.B.", "B..O..B.",
              "B..O..B.", "...O....", "........", "........", "........", "........"],
 'bell': ["...L....", "..LLL...", ".LLLLL..", ".LWLLL..", ".LWLLL..", "LLLLLLL.",
          "LLLLLLL.", "WWWWWWW.", "...C....", "........", "........", "........"],
 'key': ["..CCC...", ".C...C..", ".C...C..", "..CCC...", "...W....", "...WW...",
         "...W....", "...WW...", "...W....", "...WW...", "........", "........"],
}
FRUIT_ORDER = ['cherry', 'strawberry', 'orange', 'apple', 'melon', 'galaxian', 'bell', 'key']

def sheet():
    """Every sprite, for looking at: (name, art) pairs."""
    out = []
    for k in ('R1', 'R2', 'L1', 'L2', 'U1', 'U2', 'D1', 'D2', 'C'):
        out.append(('pac ' + k, PAC[k]))
    for i, a in enumerate(DEATH):
        out.append(('death %d' % i, a))
    for name, c in GHOSTS.items():
        for f in (1, 2):
            for d in 'RLUD':
                out.append((name, ghost(c, f, d)))
    for f in (1, 2):
        out.append(('blue', ghost('B', f, face='P')))
        out.append(('flash', ghost('W', f, face='O')))
    for d in 'RLUD':
        out.append(('eyes', ghost('B', 1, d, eyes_only=True)))
    for n in FRUIT_ORDER:
        out.append((n, FRUIT[n]))
    return out

if __name__ == "__main__":
    import sys, gfx
    s = gfx.Screen()
    items = sheet()
    for i, (name, art) in enumerate(items):
        ox, oy = (i % 12) * 10 + 2, (i // 12) * 15 + 2
        for y, r in enumerate(art):
            for x, ch in enumerate(r):
                if ch != '.':
                    s.cpx(ox + x, oy + y, mix(ch, x, y))
    gfx.png(s, sys.argv[1] if len(sys.argv) > 1 else 'build/sprites.png', scale=4)
