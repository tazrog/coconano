"""art.py -- HOPPER's pictures, drawn here as characters.

The screen is in bands, each in a VDG mode of its own (the HS interrupt
switches the mode between them), so a picture is drawn in the colours of
the band it lives in.  Every mode used is 2 bits a pixel, 128 colour pixels
across, except the bottom line's, which is 1 bit a pixel:

  ART   RG6, white set, artifact colours: 0 black, 1 blue, 2 orange, 3 white
        (phase A) -- the score line and the road
  S0    CG6, colour set 0: 0 green, 1 yellow, 2 blue, 3 red -- the homes
        and the river
  S1    CG6, colour set 1: 0 buff, 1 cyan, 2 magenta, 3 orange -- the two
        sidewalks
  MONO  RG6, green set: 0 black, 1 green, a bit a pixel -- the lives and
        the time

A lane's things (cars, logs, turtles) are drawn whole, background and all,
in their band's colours.  The frog, the lady frog, the snake and the fly are
drawn over what is there (with a mask), and the frog may be in any band, so
it is drawn three ways: its parts (B body, S spots, E eyes) are given a
colour in each band.
"""

# --- the colours each band's characters stand for --------------------------
ART = {'k': 0, 'b': 1, 'o': 2, 'w': 3}
S0 = {'g': 0, 'y': 1, 'b': 2, 'r': 3}
S1 = {'w': 0, 'c': 1, 'm': 2, 'o': 3}
ENC = {'art': ART, 's0': S0, 's1': S1}

# the frog's parts in each band
FROGCOL = {'s0': {'B': 0, 'S': 1, 'E': 3},     # green, yellow spots, red eyes
           's1': {'B': 1, 'S': 0, 'E': 3},     # cyan, buff, orange
           'art': {'B': 3, 'S': 1, 'E': 2}}    # white, blue, orange
LADYCOL = {'s0': {'B': 1, 'S': 3, 'E': 0},     # the lady frog: yellow, red spots, green
           's1': {'B': 3, 'S': 0, 'E': 1},     #   eyes (red is the logs'); orange, buff,
           'art': {'B': 2, 'S': 3, 'E': 1}}    #   cyan; orange, white, blue (and the frog
                                               #   carrying her drawn so)

# --- the frog: 9 colour pixels x 10 lines, facing up; turned by turn() ----
FROG_SIT = [
    '.E.....E.',
    'BEBBBBBEB',
    'B.BBSBB.B',
    '.BBSSSBB.',
    '..BBSBB..',
    '.BBBBBBB.',
    'B.BBSBB.B',
    'BB.BBB.BB',
    'B.......B',
    '.........',
]
FROG_HOP = [
    'B.E...E.B',
    'BBEBBBEBB',
    '..BBSBB..',
    '..BSSSB..',
    '..BBSBB..',
    '..BBBBB..',
    '.BBBSBBB.',
    'B..BBB..B',
    'B.......B',
    'B.......B',
]


def turn(rows, d):
    """A picture facing up, turned to face d: 0 up, 1 right, 2 down, 3 left.
    The pixels are twice as wide as the lines are tall, so a turn is not a
    rotation: right and left are drawn from the up picture's columns as
    rows, squeezed back to 9 x 10 by taking every other line."""
    if d == 0:
        return list(rows)
    if d == 2:
        return list(reversed(rows))
    w, h = len(rows[0]), len(rows)
    # sideways: column c of the up picture becomes line c (from the top);
    # the 10 lines of the up picture become the 9 pixels across
    side = []
    for c in range(w):
        line = ''.join(rows[h - 1 - r][c] for r in range(h))      # facing right
        side.append(line[:9])
    side.append('.' * 9)
    if d == 3:
        side = [l[::-1] for l in side]
    return side


FROG_SIDE_SIT = [
    '.........',
    'B.B......',
    '.BBBB.EB.',
    'B.BBSBBEB',
    '.BBSSSBB.',
    '.BBSSSBB.',
    'B.BBSBBEB',
    '.BBBB.EB.',
    'B.B......',
    '.........',
]
FROG_SIDE_HOP = [
    '.........',
    'BB.......',
    '..BBBBEB.',
    '.BBBSBBEB',
    'BBBSSSBB.',
    'BBBSSSBB.',
    '.BBBSBBEB',
    '..BBBBEB.',
    'BB.......',
    '.........',
]


def frog_frames():
    """[(name, rows)]: sit and hop for up, right, down, left"""
    out = []
    for d, nm in enumerate(('up', 'right', 'down', 'left')):
        if d == 0:
            sit, hop = FROG_SIT, FROG_HOP
        elif d == 2:
            sit, hop = list(reversed(FROG_SIT)), list(reversed(FROG_HOP))
        elif d == 1:
            sit, hop = FROG_SIDE_SIT, FROG_SIDE_HOP
        else:
            sit, hop = [l[::-1] for l in FROG_SIDE_SIT], [l[::-1] for l in FROG_SIDE_HOP]
        out += [('sit_' + nm, sit), ('hop_' + nm, hop)]
    return out


# --- the frog's deaths: on the road a splat, in the water rings; then the
# skull and crossbones, which every death ends with
DEATH = {
    'squash1': [
        '.........',
        '.........',
        'B..B.B..B',
        '.B.BBB.B.',
        '..BBEBB..',
        'BBBEBEBBB',
        '..BBEBB..',
        '.B.BBB.B.',
        'B..B.B..B',
        '.........'],
    'squash2': [
        '.........',
        'S...S...S',
        '.S.S.S.S.',
        '..S.S.S..',
        'SS.S.S.SS',
        '..S.S.S..',
        '.S.S.S.S.',
        'S...S...S',
        '.........',
        '.........'],
    'splash1': [
        '.........',
        '.........',
        '...SSS...',
        '..S...S..',
        '.S..S..S.',
        '.S..S..S.',
        '..S...S..',
        '...SSS...',
        '.........',
        '.........'],
    'splash2': [
        '..SSSSS..',
        '.S.....S.',
        'S..SSS..S',
        'S.S...S.S',
        'S.S...S.S',
        'S..SSS..S',
        '.S.....S.',
        '..SSSSS..',
        '.........',
        '.........'],
    'skull': [
        '..SSSSS..',
        '.SSSSSSS.',
        '.SEESEES.',
        '.SEESEES.',
        '..SSSSS..',
        '..S.S.S..',
        'S.......S',
        '.SS...SS.',
        '...SSS...',
        '.SS...SS.'],
}
# the death's colours: the skull white-ish in every band
DEATHCOL = {'s0': {'B': 0, 'S': 1, 'E': 3},
            's1': {'B': 1, 'S': 0, 'E': 3},
            'art': {'B': 3, 'S': 3, 'E': 2}}

# --- the road (ART: k black, b blue, o orange, w white), 8 lines, opaque ----
CARS = {
    # lane 1: a yellow saloon, going left (its front at the left)
    'car1': [
        'kooookooo',
        'kkoookkoo',
        'ooowwoooo',
        'oowwwwoook',
        'oowwwwoook',
        'oowwwwoook',
        'oowwwwoook',
        'ooowwoooo',
        'kkoookkoo',
        'kooookooo'],
    # lane 2: a bulldozer, going right (its blade at the right)
    'dozer': [
        'bbbkkkkkk',
        'bbbbbbbww',
        'kbbwwbbww',
        'kbbwwbbww',
        'kbbbbbbww',
        'kbbbbbbww',
        'kbbwwbbww',
        'kbbwwbbww',
        'bbbbbbbww',
        'bbbkkkkkk'],
    # lane 3: a blue-and-white saloon, going left
    'car3': [
        'kwwwkkwwk',
        'kwwwwwwwk',
        'wwbbwwbbw',
        'wbbbwbbbw',
        'wbbbwbbbw',
        'wbbbwbbbw',
        'wbbbwbbbw',
        'wwbbwwbbw',
        'kwwwwwwwk',
        'kwwwkkwwk'],
    # lane 4: the racing car, going right, fast (its nose at the right)
    'racer': [
        'wwkkkkwwk',
        'wwkkkkwwk',
        'kwwwwwwkk',
        'wwoowwwww',
        'wwobbowww',
        'wwobbowww',
        'wwoowwwww',
        'kwwwwwwkk',
        'wwkkkkwwk',
        'wwkkkkwwk'],
    # lane 5: the lorry, going left: its cab at the front (left)
    'truck': [
        'koookkkkkkkkkkkkkk',
        'oooookwwwwwwwwwwww',
        'obbwokwwwwwwwwwwww',
        'obbwokwwoowwoowwww',
        'obbwokwwoowwoowwww',
        'obbwokwwoowwoowwww',
        'obbwokwwoowwoowwww',
        'obbwokwwwwwwwwwwww',
        'oooookwwwwwwwwwwww',
        'koookkkkkkkkkkkkkk'],
}
for k in CARS:
    w = 18 if k == 'truck' else 9
    CARS[k] = [r[:w].ljust(w, 'k') for r in CARS[k]]
    assert len(CARS[k]) == 10, k

# --- the river (S0: g green, y yellow, b blue water, r red), 8 lines, opaque -
# a log is its two ends and as much middle as its length needs
LOG_L = ['bbyyr', 'byrrr', 'yrryy', 'yryrr', 'yryry', 'yryry', 'yryrr', 'yrryy', 'byrrr', 'bbyyr']
LOG_M = ['r', 'y', 'r', 'r', 'r', 'r', 'r', 'r', 'r', 'r']    # (a column of the middle)
LOG_M2 = ['r', 'y', 'r', 'y', 'r', 'r', 'y', 'r', 'r', 'r']   # a knot, now and then
LOG_R = [r[::-1] for r in LOG_L]


def log(n):
    """A log n colour pixels long"""
    rows = []
    for r in range(10):
        mid = ''.join(LOG_M2[r] if (c % 7) == 3 else LOG_M[r] for c in range(n - 10))
        rows.append(LOG_L[r] + mid + LOG_R[r])
    return rows


TURTLE = {
    'turtle1': [
        'bbgbbbgbb',
        'bggbbbggb',
        'bbrrrrrbb',
        'brryyyrrb',
        'grryryyrg',
        'grryyryrg',
        'brryyyrrb',
        'bbrrrrrbb',
        'bggbbbggb',
        'bbgbbbgbb'],
    'turtle2': [
        'bbbgbgbbb',
        'bbggbggbb',
        'bbrrrrrbb',
        'brryyyrrb',
        'grryryyrg',
        'grryyryrg',
        'brryyyrrb',
        'bbrrrrrbb',
        'bbggbggbb',
        'bbbgbgbbb'],
    'turtle3': [
        'bgbbbbbgb',
        'ggbbbbbgg',
        'bbrrrrrbb',
        'brryyyrrb',
        'grryryyrg',
        'grryyryrg',
        'brryyyrrb',
        'bbrrrrrbb',
        'ggbbbbbgg',
        'bgbbbbbgb'],
    # diving: half under, then just a ring, then nothing
    'dive1': [
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbrrrbbb',
        'bbrryrrbb',
        'bbrryrrbb',
        'bbbrrrbbb',
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbbbbbbb'],
    'dive2': [
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbbybbbb',
        'bbbybybbb',
        'bbbbybbbb',
        'bbbbbbbbb',
        'bbbbbbbbb',
        'bbbbbbbbb'],
}

# the crocodile: 27 colour pixels (a long log's place), its head at the
# front (right: it swims with the logs, rightward); jaws shut and open
CROC_BODY = [
    'bbbbbbbbbbbgbbbgbbb',
    'bbbbgbbgbbgggbgggbb',
    'bbgggggggggggggggggg'[:19],
    'bggyggyggyggyggyggg',
    'ggggggggggggggggggg',
    'ggggggggggggggggggg',
    'bggyggyggyggyggyggg',
    'bbgggggggggggggggggg'[:19],
    'bbbbgbbgbbgggbgggbb',
    'bbbbbbbbbbbgbbbgbbb',
]
CROC_SHUT = [
    'bbbbbbbb',
    'ggbbbbbb',
    'gggrgggb',
    'gggggggg',
    'gggyyyyg',
    'gggyyyyg',
    'gggggggg',
    'gggggggb',
    'ggbbbbbb',
    'bbbbbbbb',
]
CROC_OPEN = [
    'ggggggbb',
    'gggggggg',
    'gggrbbbb',
    'ggbbbbbb',
    'gbbbbbbb',
    'gbbbbbbb',
    'ggbbbbbb',
    'ggggbbbb',
    'gggggggg',
    'ggggggbb',
]
CROC = {'croc_shut': [a + b for a, b in zip(CROC_BODY, CROC_SHUT)],
        'croc_open': [a + b for a, b in zip(CROC_BODY, CROC_OPEN)]}
for _k, _v in CROC.items():
    assert all(len(r) == 27 for r in _v) and len(_v) == 10, _k

# --- the homes (S0): the hedge, and a bay's things --------------------------
HEDGE = ['gygggygg', 'ggyggggy', 'gggygygg', 'yggggggg', 'ggygggyg', 'gggggygg',
         'gyggggyg', 'gggyggggg'[:8], 'ygggyggg', 'gggggggy', 'ggyggygg', 'gggggggg']
FLY = ['.y...y.', 'yyy.yyy', '.yyyyy.', '..rrr..', '..rrr..', '...r...']
CROC_HEAD = [   # in a bay: looking out, jaws towards you
    '..ggggggg..',
    '.ggrgggrgg.',
    'ggggggggggg',
    'gyggggggyg.',
    'ggggggggggg',
    '.gyyyyyyyg.',
    '..ggggggg..',
    '...........',
]

# --- the snake (on the median, S1; on a log, S0): 17 x 5, two wriggles, its
# body two pixels thick -------------------------------------------------------
SNAKE1 = ['.....SSS.....SSS.',
          '.SS.SSSSS...SSSSS',
          'SESSSS.SSS.SSS.SS',
          'SSSSS...SSSSS....',
          '.SS......SSS.....']
SNAKE2 = ['.......SSS.....SS',
          '.SS...SSSSS...SSS',
          'SESS.SSS.SSS.SSS.',
          'SSSSSSS...SSSSS..',
          '.SS.SS.....SSS...']
SNAKECOL = {'s1': {'S': 1, 'E': 3}, 's0': {'S': 0, 'E': 1}}

# --- the otter (in the river, S0): 15 x 8, seen from above, head to the
# left, two strokes of its paws; red-brown, a yellow nose, green eyes
OTTER1 = ['...B.....B.....',
          '.BBBB...BBB....',
          'BEBBBBBBBBBBB..',
          'SBBBBBBBBBBBBBB',
          'SBBBBBBBBBBBBBB',
          'BEBBBBBBBBBBB..',
          '.BBBB...BBB....',
          '...B.....B.....']
OTTER2 = ['.B.......B.....',
          '..BBB....BBB...',
          'BEBBBBBBBBBBB..',
          'SBBBBBBBBBBBBB.',
          'SBBBBBBBBBBBBBB',
          'BEBBBBBBBBBBB.B',
          '..BBB....BBB...',
          '.B.......B.....']
OTTERCOL = {b: {'B': 1, 'S': 3, 'E': 0} for b in ('s0', 's1', 'art')}

# --- the sidewalks (S1): purple, with a pattern of slabs -------------------
def sidewalk():
    """12 lines x 128 pixels: magenta slabs, buff joints, a kerb of orange at
    the edge that meets the road (the mode changes there: see hopper.asm)"""
    rows = []
    for y in range(12):
        r = ''
        for x in range(128):
            if y in (0, 11):
                c = 'o'                       # the kerbs
            elif y in (1, 10):
                c = 'm'
            elif y == 5 or (x % 16 == (0 if y < 5 else 8)):
                c = 'w' if (x + y) % 2 == 0 else 'm'
            else:
                c = 'm'
            r += c
        rows.append(r)
    return rows


def grid(rows, cmap):
    """rows of characters -> rows of colour indices (None: transparent)"""
    return [[None if ch == '.' else cmap[ch] for ch in r] for r in rows]


def size(rows):
    return len(rows[0]), len(rows)
