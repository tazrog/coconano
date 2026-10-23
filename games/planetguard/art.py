"""art.py -- PLANET GUARD's pictures: the ship, the enemies, the humanoids.

Each is drawn in colour pixels, the screen's own: RG6 seen through the
artifact colours, 128 of them across, each two dots wide, one line tall.

    .  black      b  blue      o  orange      w  white

(the colours of artifact phase A, the CoCo2 Nano's default: in phase B blue
and orange change places, and the game can swap them back).  The shapes are
this game's own, drawn after the kinds of thing the arcade game had: a long
ship with its cockpit at the back, the lander's dome and legs, the mutant's
spikes, the bomber's box, the pod and its swarmers, the baiter's flat
saucer, the little humanoids.  They are a little larger than a plain scaling
of the arcade's would make them, so that a 128-pixel screen can show them.

Every frame is at most 8 lines tall: the game draws each through the middle
of its rows with 8-bit offsets.
"""

SPRITES = {
    # the ship, facing right; its flame flickers
    'ship_r0': ['.ww......',
                '.wwwww...',
                'owwwwwwww',
                '.bbbbwww.'],
    'ship_r1': ['.ww......',
                '.wwwww...',
                'bwwwwwwww',
                'obbbbwww.'],
    # the lander, legs out and in
    'lander0': ['.bbb.',
                'bwbwb',
                'bbbbb',
                '.o.o.',
                'o...o'],
    'lander1': ['.bbb.',
                'bobob',
                'bbbbb',
                '.o.o.',
                '.o.o.'],
    # the mutant: a lander gone wrong, flashing
    'mutant0': ['o.o.o',
                '.www.',
                'wowow',
                '.www.',
                'o.o.o'],
    'mutant1': ['.o.o.',
                'owwwo',
                'wbwbw',
                'owwwo',
                '.o.o.'],
    # the bomber, turning
    'bomber0': ['bbbb',
                'bwwb',
                'bwwb',
                'bbbb'],
    'bomber1': ['wbbw',
                'bbbb',
                'bbbb',
                'wbbw'],
    # the pod, a spiky ball full of swarmers
    'pod0': ['o.o.o',
             '.bob.',
             'oowoo',
             '.bob.',
             'o.o.o'],
    'pod1': ['.o.o.',
             'obobo',
             '.owo.',
             'obobo',
             '.o.o.'],
    'swarm0': ['o.o',
               '.w.',
               'o.o'],
    'swarm1': ['.o.',
               'owo',
               '.o.'],
    # the baiter, long and flat and fast
    'baiter0': ['..bbbb..',
                'bwbwbwbb',
                '..bbbb..'],
    'baiter1': ['..bbbb..',
                'bbwbwbwb',
                '..bbbb..'],
    # a humanoid, walking
    'human0': ['w.',
               'oo',
               'oo',
               'bb',
               'b.',
               'b.'],
    'human1': ['w.',
               'oo',
               'oo',
               'bb',
               '.b',
               'b.'],
    # the HUD: a ship for each life left, a smart bomb for each held
    'life': ['ww...',
             'wwwww',
             'bbbw.'],
    'bomb': ['ooo',
             'ooo'],
}


def mirror(rows):
    return [r[::-1] for r in rows]


SPRITES['ship_l0'] = mirror(SPRITES['ship_r0'])
SPRITES['ship_l1'] = mirror(SPRITES['ship_r1'])

# the order the game numbers them in (its FR_ equates)
ORDER = ['ship_r0', 'ship_r1', 'ship_l0', 'ship_l1', 'lander0', 'lander1', 'mutant0', 'mutant1',
         'bomber0', 'bomber1', 'pod0', 'pod1', 'swarm0', 'swarm1', 'baiter0', 'baiter1',
         'human0', 'human1', 'life', 'bomb']

VAL = {'.': 0, 'b': 1, 'o': 2, 'w': 3}


def check():
    for name, rows in SPRITES.items():
        assert len(rows) <= 8, name
        w = len(rows[0])
        assert all(len(r) == w for r in rows), name
        assert all(c in VAL for r in rows for c in r), name


def size(name):
    rows = SPRITES[name]
    return len(rows[0]), len(rows)


def shifted(name, s):
    """The frame drawn s colour pixels into its first byte: a list of rows,
    each a list of bytes (4 colour pixels a byte, the leftmost in bits 7-6)."""
    rows = SPRITES[name]
    w = len(rows[0])
    nb = (w + s + 3) // 4
    out = []
    for r in rows:
        px = [0] * s + [VAL[c] for c in r]
        px += [0] * (nb * 4 - len(px))
        out.append([(px[4 * b] << 6) | (px[4 * b + 1] << 4) | (px[4 * b + 2] << 2) | px[4 * b + 3]
                    for b in range(nb)])
    return out


check()
