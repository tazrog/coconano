"""art.py -- SWARM's pictures: the aliens, the ship, the explosions.

Drawn in colour pixels, the screen's own: RG6 seen through the artifact
colours, 128 across, each two dots wide and one line tall:

    .  black    b  blue    o  orange    w  white    p  purple

(phase A, the CoCo2 Nano's default; the game can swap blue and orange for
phase B).  Purple is not one of the four: it is blue and orange on
alternate lines, which the eye mixes.

The aliens are drawn once, in classes, and coloured by their kind: the
bug that the drones, the emissaries and the hornets share, and the
flagship's own.  The shapes are this game's own, drawn after the kinds of
thing the arcade game had: winged insects facing down at the player,
flapping as the convoy sways, and a crowned flagship.

    W  a wing     B  the body     E  the eyes     C  the crown (flagship)

A diving alien turns to face where it flies: build.py turns the level-
winged frame to sixteen headings on a grid of physical squares (a colour
pixel is two lines wide), so a turned alien keeps its shape.
"""
import math

# --- the convoy's two shapes, three wing beats each (nose down) ------------
BUG = [
    ['W.....W',
     'WW.B.WW',
     '.WWBWW.',
     '..BBB..',
     '.WBBBW.',
     'W.EBE.W',
     '...B...',
     '..B.B..'],
    ['.......',
     '...B...',
     'WWWBWWW',
     'WWBBBWW',
     '.WBBBW.',
     '..EBE..',
     '...B...',
     '..B.B..'],
    ['.......',
     '...B...',
     '..BBB..',
     '.WBBBW.',
     'WWBBBWW',
     'WWEBEWW',
     'W..B..W',
     '..B.B..'],
]

FLAG = [
    ['C..B..C',
     '.CBBBC.',
     'WBBCBBW',
     'WWBBBWW',
     '.WBBBW.',
     '..EBE..',
     '...B...',
     '..B.B..'],
    ['C..B..C',
     '.CBBBC.',
     '.BBCBB.',
     'WWBBBWW',
     'WWBBBWW',
     '..EBE..',
     '...B...',
     '..B.B..'],
    ['C..B..C',
     '.CBBBC.',
     '.BBCBB.',
     '.WBBBW.',
     'WWBBBWW',
     'WWEBEWW',
     'W..B..W',
     '..B.B..'],
]

# the kinds, top row of the convoy first: 0 the flagship, 1 the hornet (red),
# 2 the emissary (purple), 3 the drone (blue).  W wing, B body, E eyes, C crown
KINDS = [
    (FLAG, {'W': 'b', 'B': 'w', 'E': 'o', 'C': 'o'}),
    (BUG, {'W': 'o', 'B': 'w', 'E': 'b', 'C': 'o'}),
    (BUG, {'W': 'p', 'B': 'w', 'E': 'o', 'C': 'o'}),
    (BUG, {'W': 'b', 'B': 'w', 'E': 'o', 'C': 'o'}),
]

# --- the ship, its life marks, the wave flags --------------------------------
SHIP = ['...w...',
        '...w...',
        '..wow..',
        '..www..',
        '.bwwwb.',
        'bbwwwbb',
        'b.wow.b',
        'b.o.o.b']
LIFE = ['..w..',
        '.www.',
        'bwwwb',
        'b.o.b']
FLAGM = ['woo.',
         'wooo',
         'woo.',
         'w...',
         'w...']

# --- explosions --------------------------------------------------------------
ABOOM = [
    ['.........',
     '.........',
     '...o.o...',
     '....w....',
     '...wwo...',
     '....w....',
     '...o.o...',
     '.........'],
    ['.........',
     '..o...o..',
     '...owo...',
     '..owwwo..',
     '..wwowww.',
     '..owwwo..',
     '...owo...',
     '..o...o..'],
    ['.o..o..o.',
     '..o.w.o..',
     '.o.....o.',
     'ow..o..wo',
     '.o.....o.',
     '..o.w.o..',
     '.o..o..o.',
     '.........'],
    ['o...o...o',
     '.........',
     '.b.....b.',
     '.........',
     'o.......o',
     '.........',
     '.b.....b.',
     'o...o...o'],
]
PBOOM = [
    ['...........',
     '....o.o....',
     '...owwwo...',
     '..owwwwwo..',
     '...owwwo...',
     '....o.o....',
     '...........',
     '...........'],
    ['..o.....o..',
     '...o.w.o...',
     '.o.owwwo.o.',
     '..wwwowww..',
     '.o.owwwo.o.',
     '...o.w.o...',
     '..o.....o..',
     '...........'],
    ['o....w....o',
     '..o.....o..',
     '....owo....',
     'w..o.b.o..w',
     '....owo....',
     '..o.....o..',
     'o....w....o',
     '...........'],
    ['b....o....b',
     '...........',
     '..o.....o..',
     'o....b....o',
     '..o.....o..',
     '...........',
     'b....o....b',
     '...........'],
]

VAL = {'.': 0, 'b': 1, 'o': 2, 'w': 3}


def colour(rows, pal):
    return [''.join(pal.get(c, c) for c in r) for r in rows]


def purple(rows):
    """'p' made real: blue on the frame's even lines, orange on its odd."""
    return [r.replace('p', 'b' if i % 2 == 0 else 'o') for i, r in enumerate(rows)]


def kind_frame(k, beat):
    shape, pal = KINDS[k]
    return purple(colour(shape[beat], pal))


def turned(k, a):
    """Kind k's level-winged frame turned to heading a (0-15, 0 nose down,
    4 nose right -- the way it flies -- 8 up, 12 left): (rows, dx, dy), the
    rows cropped and where their top-left is from the alien's middle (in
    colour pixels, lines).  Turned on a grid of physical squares: a colour
    pixel is two squares across, a line one."""
    shape, pal = KINDS[k]
    src = colour(shape[1], pal)
    h, w = len(src), len(src[0])
    cx, cy = w, h / 2.0                # the middle, in squares
    ang = a * 2 * math.pi / 16
    ca, sa = math.cos(ang), math.sin(ang)
    out = {}
    R = 9
    for ty in range(-R, R + 1):
        for tx in range(-R // 2 - 1, R // 2 + 2):
            # the target pixel's middle, in squares from the alien's middle
            px, py = 2 * tx + 1.0, ty + 0.5
            # turned back to where it came from (heading a turns the nose,
            # which points down, toward +x as a grows: anticlockwise on screen)
            sx = ca * px - sa * py
            sy = sa * px + ca * py
            ix = int(math.floor((sx + cx) / 2))
            iy = int(math.floor(sy + cy))
            if 0 <= iy < h and 0 <= ix < w and src[iy][ix] != '.':
                out[(tx, ty)] = src[iy][ix]
    xs = [p[0] for p in out]
    ys = [p[1] for p in out]
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    rows = [''.join(out.get((x, y), '.') for x in range(x0, x1 + 1)) for y in range(y0, y1 + 1)]
    return purple(rows), x0, y0


def check():
    for k in range(4):
        for b in range(3):
            f = kind_frame(k, b)
            assert len(f) == 8 and all(len(r) == 7 for r in f), (k, b)
    for f in [SHIP, LIFE, FLAGM] + ABOOM + PBOOM:
        assert all(len(r) == len(f[0]) for r in f)
        assert all(c in VAL for r in f for c in r)


def shifted(rows, s):
    """The frame drawn s colour pixels into its first byte: rows of bytes
    (4 colour pixels a byte, the leftmost in bits 7-6)."""
    w = len(rows[0])
    nb = (w + s + 3) // 4
    out = []
    for r in rows:
        px = [0] * s + [VAL[c] for c in r]
        px += [0] * (nb * 4 - len(px))
        out.append([(px[4 * b] << 6) | (px[4 * b + 1] << 4) | (px[4 * b + 2] << 2) | px[4 * b + 3]
                    for b in range(nb)])
    return out


# the compiled frames, in the order the game numbers them (its FR_ equates)
COMPILED = {}
for _k in range(4):
    for _b in range(3):
        COMPILED['k%d%d' % (_k, _b)] = kind_frame(_k, _b)
COMPILED['ship'] = SHIP
COMPILED['life'] = LIFE
COMPILED['flag'] = FLAGM
ORDER = list(COMPILED)

check()


def show():
    for name, rows in COMPILED.items():
        print(name)
        print('\n'.join(rows))
    for a in range(16):
        rows, dx, dy = turned(3, a)
        print('heading', a, dx, dy)
        print('\n'.join(rows))


if __name__ == '__main__':
    show()
