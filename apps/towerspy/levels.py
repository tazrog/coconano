"""levels.py -- TOWER SPY's buildings, made here from a seed each.

The building is 32 storeys of 32 lines (slot 0 at the top):
    0      sky
    1      the roof, where the spy lands
    2-29   offices (floor 28 down to floor 1)
    30     the garage, with the getaway car
    31     the ground
A lift runs in a shaft 24 dots wide at one of the columns COLS, between a
top and a bottom storey.  The lifts make a chain from the roof to the
garage, each overlapping the next by a storey or more, so every storey can
be reached; a column can hold more than one lift, one above another.

Each level: lifts (x, top, bottom, start), doors (storey, x, red), lamps
(storey, x).  A red door has a file behind it; all of them must be taken
before the car will go.
"""
import random

COLS = (40, 116, 192)
SHAFT_W = 24
ROOF, GARAGE = 1, 30
CAR_X = 184                 # the getaway car, 56 dots: no lift column may reach it
DOOR_W, LAMP_W = 16, 12
NLEVELS = 8


def make(seed, nred):
    rnd = random.Random(seed * 7919 + 13)
    segs = []
    cur = ROOF
    col = rnd.choice(COLS)

    def free(c, top, bot):
        return all(not (sc == c and top <= sb + 1 and bot >= st - 1) for sc, st, sb, _ in segs)

    while True:
        bot = min(GARAGE, cur + rnd.randint(4, 8))
        if GARAGE - bot < 3:
            bot = GARAGE
        if bot == GARAGE and col + SHAFT_W > CAR_X - 8:
            # the last lift must not come down through the car
            col = rnd.choice([c for c in COLS if c + SHAFT_W <= CAR_X - 8 and free(c, cur, bot)])
        start = cur if not segs else rnd.randint(cur, bot)
        segs.append((col, cur, bot, start))
        if bot == GARAGE:
            break
        nxt = bot - rnd.randint(0, 2)
        nxt = max(nxt, cur + 1)
        choices = [c for c in COLS if c != col and free(c, nxt, nxt + 8)]
        if not choices:
            choices = [c for c in COLS if c != col]
        col = rnd.choice(choices)
        cur = nxt
    # a side lift or two, for another way round
    for _ in range(rnd.randint(1, 2)):
        for _try in range(40):
            c = rnd.choice(COLS)
            t = rnd.randint(3, 24)
            b = t + rnd.randint(3, 5)
            if b < GARAGE and free(c, t, b):
                segs.append((c, t, b, rnd.randint(t, b)))
                break

    def shafts_at(s):
        return [c for c, t, b, _ in segs if t <= s <= b]

    doors, lamps = [], []
    for s in range(2, GARAGE):
        blocked = [(c - 4, c + SHAFT_W + 4) for c in shafts_at(s)]
        placed = []
        want = rnd.randint(2, 3)
        for _try in range(60):
            if len(placed) >= want:
                break
            x = rnd.randrange(12, 248 - DOOR_W - 4, 2)
            if any(x < hi and x + DOOR_W > lo for lo, hi in blocked):
                continue
            if any(abs(x - px) < DOOR_W + 10 for px in placed):
                continue
            placed.append(x)
        for x in sorted(placed):
            doors.append([s, x, 0])
        nl = 1 if rnd.random() < 0.7 else 2
        lp = []
        for _try in range(60):
            if len(lp) >= nl:
                break
            x = rnd.randrange(14, 248 - LAMP_W - 4, 2)
            if any(x < hi + 2 and x + LAMP_W > lo - 2 for lo, hi in blocked):
                continue
            if any(abs(x - q) < 40 for q in lp):
                continue
            lp.append(x)
        for x in sorted(lp):
            lamps.append((s, x))
    # the red doors: on storeys spread down the building, one a storey
    bands = [list(range(2 + k * 28 // nred, 2 + (k + 1) * 28 // nred)) for k in range(nred)]
    for band in bands:
        cands = [d for d in doors if d[0] in band]
        if cands:
            rnd.choice(cands)[2] = 1
    return segs, doors, lamps


def check(segs, doors, lamps):
    # every storey from the roof to the garage has a lift
    for s in range(ROOF, GARAGE + 1):
        assert any(t <= s <= b for _, t, b, _ in segs), 'storey %d has no lift' % s
    # the chain: from the roof, lifts reach the garage
    reach = {ROOF}
    changed = True
    while changed:
        changed = False
        for _, t, b, _ in segs:
            if any(t <= s <= b for s in reach) and not all(s in reach for s in range(t, b + 1)):
                reach |= set(range(t, b + 1))
                changed = True
    assert GARAGE in reach
    for c, t, b, st in segs:
        assert t <= st <= b
        assert not (b == GARAGE and c + SHAFT_W > CAR_X - 8)
    for i, (c, t, b, _) in enumerate(segs):
        for c2, t2, b2, _ in segs[i + 1:]:
            assert c != c2 or b < t2 or b2 < t, 'two lifts in one shaft'
    assert len(doors) <= 96 and len(lamps) <= 64 and len(segs) <= 8, (len(doors), len(lamps), len(segs))


def asm():
    out = ['; levels.asm -- made by build.py from levels.py', '',
           'NLEVELS equ     %d' % NLEVELS, 'levtab']
    out.append('        fdb     ' + ','.join('lev%d' % i for i in range(NLEVELS)))
    total = []
    for i in range(NLEVELS):
        nred = 6 + i // 2
        segs, doors, lamps = make(i + 1, nred)
        check(segs, doors, lamps)
        reds = sum(d[2] for d in doors)
        total.append((len(segs), len(doors), len(lamps), reds))
        out.append('lev%d    fcb     %d          ; lifts: x, top, bottom, start' % (i, len(segs)))
        for c, t, b, st in segs:
            out.append('        fcb     %d,%d,%d,%d' % (c, t, b, st))
        out.append('        fcb     %d          ; doors: storey, x, red' % len(doors))
        for s, x, r in doors:
            out.append('        fcb     %d,%d,%d' % (s, x, r))
        out.append('        fcb     %d          ; lamps: storey, x' % len(lamps))
        for s, x in lamps:
            out.append('        fcb     %d,%d' % (s, x))
    return '\n'.join(out) + '\n', total


if __name__ == '__main__':
    print(asm()[1])
