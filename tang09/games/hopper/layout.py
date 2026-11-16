"""layout.py -- where everything is on HOPPER's screen, and how the lanes
start in each round.

The arcade screen is 224 pixels across and 256 down, in 16-pixel rows.  Here
it is 128 colour pixels across (each two of the CoCo's 256) and 192 lines
down, in 16 rows of 12 lines, so across is 4/7 of the arcade's and down 3/4.

  rows 0-1    the score line (ART)
  row 2       the five homes, in the hedge (S0)
  rows 3-7    the river: five lanes, the top one row 3 (S0)
  row 8       the middle sidewalk (S1)
  rows 9-13   the road: five lanes, the top one row 9 (ART)
  row 14      the sidewalk the frogs start from (S1)
  row 15      the frogs left, the round, the time (MONO)

Positions across are in colour pixels and 256ths (8.8); a lane's things all
move together, at the lane's speed, round a loop of WRAP pixels (as the
arcade's go round a loop wider than the screen, appearing at one edge after
leaving by the other).
"""
ROWH = 12
BAND = ['art', 'art', 's0', 's0', 's0', 's0', 's0', 's0', 's1',
        'art', 'art', 'art', 'art', 'art', 's1', 'mono']
# the VDG mode of each band ($FF22): RG6 white set, CG6 set 0, CG6 set 1,
# RG6 green set
MODEBYTE = {'art': 0xF8, 's0': 0xE0, 's1': 0xE8, 'mono': 0xF0}
WRAP = 160                       # a lane's loop, colour pixels

# the frog: its columns (13, as the arcade's: the middle and six each side),
# x of its left edge; the start; the homes
FROGW, FROGH = 9, 10
COLS = [64 + round(16 * k * 4 / 7) - 4 for k in range(-6, 7)]       # left edges
START_COL = 6
START_ROW = 14
HOME_ROW = 2
HOME_X = [COLS[0], COLS[3], COLS[6], COLS[9], COLS[12]]             # the bays' frog x
BAYW = 14                        # a bay's opening, colour pixels
HOP_FIELDS = 6                   # a hop takes this long (fields)

# objects: kind, its width (colour pixels)
OBJW = {'car1': 9, 'dozer': 9, 'car3': 9, 'racer': 9, 'truck': 18,
        'log3': 27, 'log4': 36, 'log6': 55, 'turt': 9, 'croc': 27}

# --- the lanes in the first round: (row, kind, speed px/field (+ right),
# [where each starts], group size for turtles) ------------------------------
# Speeds are in colour pixels a field, from the arcade's (its pixels a frame
# x 4/7); the first round slower (SPEED0), every round after faster
# (SPEEDUP), to a limit.
LANES = [
    # the road, bottom to top
    dict(row=13, kind='car1', v=-0.35, xs=[0, 52, 104]),
    dict(row=12, kind='dozer', v=+0.30, xs=[20, 72, 124]),
    dict(row=11, kind='car3', v=-0.45, xs=[10, 62, 114]),
    dict(row=10, kind='racer', v=+1.10, xs=[40]),
    dict(row=9, kind='truck', v=-0.55, xs=[0, 70]),
    # the river, bottom to top
    dict(row=7, kind='turt', v=-0.45, xs=[0, 40, 80, 120], group=3, dive=[1]),
    dict(row=6, kind='log3', v=+0.35, xs=[0, 52, 104]),
    dict(row=5, kind='log6', v=+0.80, xs=[0, 85]),
    dict(row=4, kind='turt', v=-0.50, xs=[0, 40, 80, 120], group=2, dive=[2]),
    dict(row=3, kind='log4', v=+0.55, xs=[10, 63, 116]),
]
SPEED0 = 0.60                    # the first round runs at this much of those,
SPEEDUP = 1.15                   # each round after x this (round 5 is the
SPEEDMAX = 2.0                   #   speeds above), to at most this many times
SPEEDN = 10                      # (rounds in the table; the last holds)
TIME_FIELDS = 60 * 30            # 30 seconds a frog: 60 half-seconds on the bar
