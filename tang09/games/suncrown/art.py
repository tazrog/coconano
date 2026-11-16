"""art.py -- THE SUNCROWN's pictures: the tiles of the land and the
dungeons, the hero, his foes, and the things he finds.

CG6, colour set 0: 128 x 192, four colours, a pixel two dots wide:

    g  green    y  yellow    b  blue    r  red    .  (a sprite: clear)

A tile is 8 pixels across by 14 lines down -- on a television very nearly
square -- and the screen is 16 tiles by 11 under the status lines.  A
sprite is the size of a tile.  The pictures are this game's own, drawn
after the kinds of thing the original had: a land of sand-coloured ground,
green trees, red rock and blue water; dungeons of brick and stone; a hero
in green with a sword and shield.
"""

VAL = {'g': 0, 'y': 1, 'b': 2, 'r': 3}

# ---------------------------------------------------------------------------
# the land's tiles, in the order the game numbers them; each (name, flags,
# picture).  Flags: S solid, W water (solid, but shots fly over), E an
# entrance (a cave's mouth, a dungeon's stairs), B can be bombed open,
# K the keep's gate (open once the three shards are found)
LAND = [
    ('ground', '', ['yyyyyyyy'] * 14),
    ('dots', '', ['yyyyyyyy', 'yyyyyyyy', 'yyyyyryy', 'yyyyyyyy', 'yyyyyyyy', 'yyyyyyyy',
                  'yyyyyyyy', 'yyyyyyyy', 'yryyyyyy', 'yyyyyyyy', 'yyyyyyyy', 'yyyyyyyy',
                  'yyyyyyyy', 'yyyyyyyy']),
    ('tree', 'S', ['yyggggyy', 'ygggyggy', 'gggggggg', 'ggyggggg', 'gggggyrg', 'gyggggrg',
                   'ggggrggg', 'ggrggggg', 'gggggggg', 'yggrgggy', 'yygrrgyy', 'yyyrryyy',
                   'yyyrryyy', 'yyrrrryy']),
    ('bush', 'S', ['yyyyyyyy', 'yyyyyyyy', 'yyggggyy', 'yggyggg y'.replace(' ', ''), 'ggggggyg',
                   'gyggggg g'.replace(' ', ''), 'ggggyggg', 'gggggggg', 'ygggggyy', 'yyggggyy',
                   'yyyyyyyy', 'yyyyyyyy', 'yyyyyyyy', 'yyyyyyyy']),
    ('rock', 'S', ['yyyyyyyy', 'yyrrrryy', 'yrrryrry', 'rrryrrrr', 'rryrrrrr', 'rrrrrryr',
                   'rrrrrrrr', 'ryrrrrrr', 'rrrryrrr', 'rrrrrrrr', 'yrrrrrry', 'yyrrrryy',
                   'yyyyyyyy', 'yyyyyyyy']),
    ('cliff', 'S', ['rrrrrrrr', 'rryrrrrr', 'rrrrryrr', 'ryrrrrrr', 'rrrrrrry', 'rrryrrrr',
                    'yrrrrrrr', 'rrrrryrr', 'rryrrrrr', 'rrrrrrrr', 'rrrryrrr', 'ryrrrrry',
                    'rrrrrrrr', 'rrryrrrr']),
    ('water', 'W', ['bbbbbbbb', 'bbbbbbbb', 'bbbyybbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb',
                    'bbbbbbbb', 'byybbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbyyb',
                    'bbbbbbbb', 'bbbbbbbb']),
    ('shore_n', 'W', ['yyyyyyyy', 'yyyyyyyy', 'bybybybb', 'bbbbbbbb', 'bbbbbbbb', 'bbbyybbb',
                      'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'byybbbbb', 'bbbbbbbb',
                      'bbbbbbbb', 'bbbbbbbb']),
    ('shore_s', 'W', ['bbbbbbbb', 'bbbbbbbb', 'bbbyybbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb',
                      'byybbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bybybybb',
                      'yyyyyyyy', 'yyyyyyyy']),
    ('shore_w', 'W', ['yybbbbbb', 'ybbbbbbb', 'yybbbbbb', 'ybbbybbb', 'yybbbbbb', 'ybbbbbbb',
                      'yybbbbbb', 'ybbbbbbb', 'yybbbbbb', 'ybbbbbyb', 'yybbbbbb', 'ybbbbbbb',
                      'yybbbbbb', 'ybbbbbbb']),
    ('shore_e', 'W', ['bbbbbbyy', 'bbbbbbby', 'bbbbbbyy', 'bbbybbby', 'bbbbbbyy', 'bbbbbbby',
                      'bbbbbbyy', 'bbbbbbby', 'bbbbbbyy', 'bybbbbby', 'bbbbbbyy', 'bbbbbbby',
                      'bbbbbbyy', 'bbbbbbby']),
    ('sand', '', ['yyyyyyyy', 'yyyryyyy', 'yyyyyyyy', 'yyyyyyry', 'yyyyyyyy', 'yryyyyyy',
                  'yyyyyyyy', 'yyyyyyyy', 'yyyyryyy', 'yyyyyyyy', 'yyyyyyyy', 'ryyyyyyy',
                  'yyyyyyyy', 'yyyyyyry']),
    ('bridge', '', ['rrrrrrrr', 'yyyyyyyy', 'rrrrrrrr', 'ryryryry', 'rrrrrrrr', 'yyyyyyyy',
                    'rrrrrrrr', 'ryryryry', 'rrrrrrrr', 'yyyyyyyy', 'rrrrrrrr', 'ryryryry',
                    'rrrrrrrr', 'yyyyyyyy']),
    ('cave', 'E', ['rrrrrrrr', 'rrryrrrr', 'rrbbbbrr', 'rbbbbbbr', 'rbbbbbbr', 'bbbbbbbb',
                   'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb', 'bbbbbbbb',
                   'bbbbbbbb', 'bbbbbbbb']),
    ('stairs', 'E', ['yyyyyyyy', 'yrrrrrry', 'yrbbbbry', 'yryyyyry', 'yrbbbbry', 'yryyyyry',
                     'yrbbbbry', 'yryyyyry', 'yrbbbbry', 'yryyyyry', 'yrbbbbry', 'yryyyyry',
                     'yrrrrrry', 'yyyyyyyy']),
    ('grave', 'S', ['yyyyyyyy', 'yyrrrryy', 'yrrrrrry', 'yrryyrry', 'yrrrrrry', 'yryyyyry',
                    'yrrrrrry', 'yrryyrry', 'yrrrrrry', 'yrrrrrry', 'rrrrrrrr', 'ryyyyyyr',
                    'yyyyyyyy', 'yyyyyyyy']),
    ('flowers', '', ['yyyyyyyy', 'yyryyyyy', 'yrgryyyy', 'yyryyyry', 'yygyyrgr', 'yyyyyyry',
                     'yyyyyygy', 'yyyyyyyy', 'yryyyyyy', 'rgryyyyy', 'yryyyryy', 'ygyyrgry',
                     'yyyyyryy', 'yyyyygyy']),
    ('statue', 'S', ['yyggggyy', 'yggyygyy', 'yggggggy', 'yggrrggy', 'yggggggy', 'ygyggygy',
                     'yggggggy', 'ggggggg g'.replace(' ', ''), 'gyggggyg', 'gggggggg', 'yggggggy',
                     'rrrrrrrr', 'ryyyyyyr', 'rrrrrrrr']),
    ('dun_l', 'S', ['rrrrrrrr', 'ryyyyyyy', 'ryrrrrrr', 'ryryyyyy', 'ryryrrrr', 'ryryrbbb',
                    'ryryrbbb', 'ryryrbbb', 'ryryrbbb', 'ryryrbbb', 'ryryrbbb', 'ryryrbbb',
                    'ryryrbbb', 'ryryrbbb']),
    ('dun_r', 'S', ['rrrrrrrr', 'yyyyyyyr', 'rrrrrryr', 'yyyyyryr', 'rrrryryr', 'bbbryryr',
                    'bbbryryr', 'bbbryryr', 'bbbryryr', 'bbbryryr', 'bbbryryr', 'bbbryryr',
                    'bbbryryr', 'bbbryryr']),
    ('gate', 'K', ['rrrrrrrr', 'ryyryyry', 'ryyryyry', 'rrrrrrrr', 'ryyryyry', 'ryyryyry',
                   'rrrrrrrr', 'ryyryyry', 'ryyryyry', 'rrrrrrrr', 'ryyryyry', 'ryyryyry',
                   'rrrrrrrr', 'ryyryyry']),
    ('crack', 'SB', ['rrrrrrrr', 'rryrrrrr', 'rrrrryrr', 'ryrrrrrr', 'rrrrrrry', 'rrryrrrr',
                     'yrrrrrrr', 'rrrrryrr', 'rryrrrrr', 'rrrrrrrr', 'rrrryrrr', 'ryrrrrry',
                     'rrrrrrrr', 'rrryrrrr']),
    ('path', '', ['yyyyyyyy'] * 14),
]

# the dungeons' tiles: the walls, the floor, the doors
DUNGEON = [
    ('floor', '', ['bbbbbbbb', 'bggggggb', 'bgbbbbgb', 'bgbbbbgb', 'bgbbbbgb', 'bgbbbbgb',
                   'bgbbbbgb', 'bgbbbbgb', 'bgbbbbgb', 'bgbbbbgb', 'bgbbbbgb', 'bgbbbbgb',
                   'bggggggb', 'bbbbbbbb']),
    ('wall', 'S', ['gggggggg', 'gygggyggg'[:8], 'yyyyyyyy', 'gggyggggg'[:8], 'ggggyggg', 'yyyyyyyy',
                   'gygggggy', 'ggggggyg', 'yyyyyyyy', 'gggyggggg'[:8], 'gggggyggg'[:8], 'yyyyyyyy',
                   'gygggyggg'[:8], 'gggggggg']),
    ('block', 'S', ['rrrrrrrr', 'ryyyyyyr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr',
                    'ryrrrryr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr',
                    'ryyyyyyr', 'rrrrrrrr']),
    ('statue', 'S', ['bbrrrrbb', 'brryyrrb', 'brrrrrrb', 'bryrryrb', 'brrrrrrb', 'bbrrrrbb',
                     'bbbrrbbb', 'bbrrrrbb', 'brrrrrrb', 'brryyrrb', 'brrrrrrb', 'bbrrrrbb',
                     'brrrrrrb', 'bbbbbbbb']),
    ('pool', 'W', ['gggggggg', 'gbbbbbbg', 'gbbbbbbg', 'gbbyybbg', 'gbbbbbbg', 'gbbbbbbg',
                   'gbbbbbbg', 'gbbbbbbg', 'gbbbbybg', 'gbbbbbbg', 'gbbbbbbg', 'gbbbbbbg',
                   'gbbbbbbg', 'gggggggg']),
    ('door', '', ['bbbbbbbb'] * 14),
    ('locked', 'SL', ['rrrrrrrr', 'ryyyyyyr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr', 'ryrbbryr',
                      'ryrbbryr', 'ryrrbryr', 'ryrrbryr', 'ryrrrryr', 'ryrrrryr', 'ryrrrryr',
                      'ryyyyyyr', 'rrrrrrrr']),
    ('shut', 'ST', ['rbrbrbrb', 'rbrbrbrb', 'yyyyyyyy', 'rbrbrbrb', 'rbrbrbrb', 'rbrbrbrb',
                    'yyyyyyyy', 'rbrbrbrb', 'rbrbrbrb', 'rbrbrbrb', 'yyyyyyyy', 'rbrbrbrb',
                    'rbrbrbrb', 'rbrbrbrb']),
    ('bwall', 'SB', ['gggggggg', 'gygggygg', 'yyyyyyyy', 'gggygggg', 'ggggyggg', 'yyyyyyyy',
                     'gygggggy', 'ggggggyg', 'yyyyyyyy', 'gggygggg', 'gggggygg', 'yyyyyyyy',
                     'gygggygg', 'gggggggg']),
    ('down', 'E', ['bbbbbbbb', 'brrrrrrb', 'brggggrb', 'bryyyyrb', 'brggggrb', 'bryyyyrb',
                   'brggggrb', 'bryyyyrb', 'brggggrb', 'bryyyyrb', 'brggggrb', 'bryyyyrb',
                   'brrrrrrb', 'bbbbbbbb']),
    ('dark', 'S', ['bbbbbbbb'] * 14),
    ('cavefloor', '', ['bbbbbbbb'] * 14),
    ('fire', 'S', ['bbbbbbbb', 'bbbrbbbb', 'bbrrbbbb', 'bbrrrbbb', 'brryrrbb', 'brryyrbb',
                   'rryyyrrb', 'rryyyyrb', 'bryyyrrb', 'bbrrrrbb', 'bbbrrbbb', 'bbbbbbbb',
                   'bbbbbbbb', 'bbbbbbbb']),
]
# each dungeon's colours: the four colours of the tiles above, mapped (the
# walls are tile 'g' and 'y'; the floor 'b' and 'g'): (g, y, b, r)
# (the floors all blue: four colours, and the hero and the foes need to
# show against them)
DPALETTE = [('g', 'y', 'b', 'r'),     # the first: green brick
            ('r', 'y', 'b', 'g'),     # the second: red brick
            ('y', 'r', 'b', 'g'),     # the third: yellow brick
            ('r', 'g', 'b', 'y')]     # the keep: red and green

# ---------------------------------------------------------------------------
# the sprites: 8 x 14, '.' clear
def sp(*rows):
    rows = list(rows)
    assert len(rows) <= 14, rows
    rows = rows + ['........'] * (14 - len(rows))
    assert all(len(r) == 8 for r in rows), rows
    return rows


def flip(rows):
    return [r[::-1] for r in rows]


HERO = {
    'h_d0': sp('........', '..ggg...', '.ggggg..', '.gyyyg..', '.yryry..', '.yyyyy..', '..ygg...',
               'rggggrrr', 'rggggrrr', 'yggggrrr', '.ggggg..', '.gg.gg..', '.rr..r..', '.....r..'),
    'h_d1': sp('........', '..ggg...', '.ggggg..', '.gyyyg..', '.yryry..', '.yyyyy..', '..ygg...',
               'rggggrrr', 'rggggrrr', 'yggggrrr', '.ggggg..', '.gg.gg..', '..r..rr.', '..r.....'),
    'h_u0': sp('........', '...ggg..', '..ggggg.', '..ggggg.', '..rgggr.', '..rrrrr.', '...rr...',
               'rrggggg.', 'rrgggggy', 'rrggggg.', '..ggggg.', '..gg.gg.', '..r..rr.', '..r.....'),
    'h_u1': sp('........', '...ggg..', '..ggggg.', '..ggggg.', '..rgggr.', '..rrrrr.', '...rr...',
               'rrggggg.', 'rrgggggy', 'rrggggg.', '..ggggg.', '..gg.gg.', '..rr..r.', '......r.'),
    'h_l0': sp('........', '..ggg...', '.ggggg..', 'gggyyg..', '.ryyry..', '.yyyyy..', '..yyg...',
               '.rrggg..', 'rrrgggy.', 'rrrggg..', '.rrggg..', '..gg.g..', '..rr.r..', '.....r..'),
    'h_l1': sp('........', '..ggg...', '.ggggg..', 'gggyyg..', '.ryyry..', '.yyyyy..', '..yyg...',
               '.rrggg..', 'rrrgggy.', 'rrrggg..', '.rrggg..', '..g.gg..', '..r.rr..', '..r.....'),
    'h_ad': sp('........', '..ggg...', '.ggggg..', '.gyyyg..', '.yryry..', '.yyyyy..', '..ygg...',
               'rgggggyr', 'rggggggr', 'rrggggrr', '.ggggg..', '.gg.gg..', '.rr..rr.', '........'),
    'h_au': sp('........', '...ggg..', '..ggggg.', '..ggggg.', '..rgggr.', '..rrrrr.', 'y..rr...',
               'yggggggr', '.ggggggr', '..gggggr', '..ggggg.', '..gg.gg.', '..rr..r.', '........'),
    'h_al': sp('........', '..ggg...', '.ggggg..', 'gggyyg..', '.ryyry..', '.yyyyy..', '..yyg...',
               'yyggggrr', '.gggggrr', '..gggg..', '..ggggg.', '..gg.gg.', '..rr.rr.', '........'),
}
HERO['h_r0'] = flip(HERO['h_l0'])
HERO['h_r1'] = flip(HERO['h_l1'])
HERO['h_ar'] = flip(HERO['h_al'])

THINGS = {
    # the sword's blade: held out, and flying (the beam)
    'blade_v': sp('........', '...yy...', '...yy...', '...yy...', '...yy...', '...yy...', '...yy...',
                  '...yy...', '..rrrr..', '...rr...', '...rr...'),
    'blade_h': sp('........', '........', '........', '........', '........', '........',
                  'yyyyyrr.', 'yyyyyrrr', '......r.'),
    # things to pick up
    'heart': sp('........', '........', '........', '.rr.rr..', 'rrrrrrr.', 'rrrrrrr.', 'rrrrrrr.',
                '.rrrrr..', '..rrr...', '...r....'),
    'rupee': sp('........', '...y....', '..yyy...', '.yybyy..', '.ybyby..', '.yybyy..', '.ybyby..',
                '.yybyy..', '..yyy...', '...y....'),
    'rupee5': sp('........', '...b....', '..bbb...', '.bbybb..', '.bybyb..', '.bbybb..', '.bybyb..',
                 '.bbybb..', '..bbb...', '...b....'),
    'key': sp('........', '..yyy...', '.yy.yy..', '.yy.yy..', '..yyy...', '...y....', '...y....',
              '...yy...', '...y....', '...yy...', '...y....'),
    'bomb': sp('........', '.....y..', '....r...', '...rr...', '..bbbb..', '.bbbbbb.', '.bybbbb.',
               '.bbbbbb.', '.bbbbbb.', '..bbbb..'),
    'rang': sp('........', '........', '.rrrrr..', '.ryyyr..', '.rr.....', '.rr.....', '.rr.....',
               '.rr.....', '.rr.....', '........'),
    'rang2': sp('........', '........', '........', '........', '.rrrrrr.', '.ryyyyr.', '.rr..rr.',
                '........', '........', '........'),
    'bow': sp('........', '..rr....', '..ryy...', '..r.yy..', '..r..y..', '..r..y..', '..r..y..',
              '..r..y..', '..r.yy..', '..ryy...', '..rr....'),
    'sword': sp('........', '...y....', '...y....', '...y....', '...y....', '...y....', '...y....',
                '..rrr...', '...r....', '...r....'),
    'wsword': sp('........', '...b....', '...b....', '...b....', '...b....', '...b....', '...b....',
                 '..yyy...', '...y....', '...y....'),
    'container': sp('........', '........', '.yy.yy..', 'yrryrry.', 'yrrrrry.', 'yrrrrry.',
                    '.yrrry..', '..yry...', '...y....'),
    'shard': sp('........', '...y....', '...y....', '..yyy...', '..yyy...', '.yyyyy..', '.yyyyy..',
                'yyyyyyy.', 'yyyyyyy.', '........'),
    'potion': sp('........', '...yy...', '...gg...', '..rrrr..', '.rrrrrr.', '.rryrrr.', '.rrrrrr.',
                 '.rrrrrr.', '..rrrr..'),
    # the missiles
    'rock': sp('........', '........', '........', '........', '...rr...', '..rrrr..', '..ryrr..',
               '..rrrr..', '...rr...'),
    'arrow_v': sp('........', '...y....', '..yyy...', '...r....', '...r....', '...r....', '...r....',
                  '...r....', '..r.r...'),
    'arrow_h': sp('........', '........', '........', '........', '........', '........',
                  'y.......', 'yyrrrrrr', 'y.......'),
    'fire0': sp('........', '........', '...r....', '..ryr...', '.ryyyr..', '.ryyyr..', '..ryr...',
                '...r....'),
    'fire1': sp('........', '........', '..r.r...', '.ryyr...', '.ryyyr..', '..ryyr..', '...rr...'),
    # puffs: a foe's end, a foe's coming
    'puff0': sp('........', '........', '..y.y...', '.y...y..', '...r....', '.y...y..', '..y.y...'),
    'puff1': sp('........', '.y...y..', '..r.r...', '...y....', 'y.r.r.y.', '...y....', '..r.r...',
                '.y...y..'),
    'cloud': sp('........', '..yyy...', '.yyyyy..', 'yyygyyy.', 'yyyyyyy.', '.yyyyy..', '..yyy...'),
    'boom': sp('.r..y.r.', '..r..r..', 'r.yyy..r', '.yyryy..', 'yyrrryyr', '.yyryy..', 'r.yyy..r',
               '..r..r..', '.r..y.r.'),
}

FOES = {
    'octo0': sp('........', '..rrr...', '.rrrrr..', 'rryryrr.', 'rrrrrrr.', 'rryyyrr.', '.rrrrr..',
                'r.r.r.r.', '.r.r.r..', '........'),
    'octo1': sp('........', '..rrr...', '.rrrrr..', 'rryryrr.', 'rrrrrrr.', 'rryyyrr.', '.rrrrr..',
                '.r.r.r..', 'r.r.r.r.', '........'),
    'mob0': sp('..rr.rr.', '..rrrrr.', '.rryryrr', '.rrrrrrr', '..ryyyr.', '..bbbbb.', '.bbbbbbr',
               '.bbbbbbr', '..bbbbb.', '..b..b..', '..r..r..', '.rr..rr.'),
    'mob1': sp('..rr.rr.', '..rrrrr.', '.rryryrr', '.rrrrrrr', '..ryyyr.', '..bbbbb.', 'rbbbbbb.',
               'rbbbbbb.', '..bbbbb.', '..b..b..', '..r..r..', '..r..rr.'),
    'tek0': sp('........', '........', '........', '..rrrr..', '.rryyrr.', '.ryrryr.', 'r.rrrr.r',
               'r..rr..r', '.r....r.', '.r....r.'),
    'tek1': sp('........', '..rrrr..', '.rryyrr.', '.ryrryr.', '.rrrrrr.', 'r.r..r.r', 'r......r',
               'r......r'),
    'keese0': sp('........', '........', 'r......r', 'rr.yy.rr', '.rrrrrr.', '..rrrr..', '........'),
    'keese1': sp('........', '........', '...yy...', 'rrrrrrrr', 'r.rrrr.r', '........'),
    'gel0': sp('........', '........', '........', '........', '........', '...gg...', '..gggg..',
               '.gyggyg.', '.gggggg.', '..gggg..'),
    'gel1': sp('........', '........', '........', '........', '...gg...', '..gggg..', '..gyyg..',
               '..gggg..', '.gggggg.', '.gggggg.'),
    'stal0': sp('........', '..yyyy..', '.yyyyyy.', '.ybyyby.', '.yyyyyy.', '..ybyb..', '..yyyy..',
                'yyyyyyy.', 'y.yyy.y.', 'r.yyy.y.', 'r.y.y...', '..y.y...', '.yy.yy..'),
    'stal1': sp('........', '..yyyy..', '.yyyyyy.', '.ybyyby.', '.yyyyyy.', '..ybyb..', '..yyyy..',
                '.yyyyyyy', '.y.yyy.y', '.y.yyy.r', '...y.y.r', '...y.y..', '..yy.yy.'),
    'gor0': sp('........', '..yyyy..', '.yyyyyy.', '.yryyry.', '.yyrryy.', '..yyyy..', '.rrrrrr.',
               'yrrrrrry', 'yrrrrrry', '.rrrrrr.', '..r..r..', '.yy..yy.'),
    'gor1': sp('........', '..yyyy..', '.yyyyyy.', '.yryyry.', '.yyrryy.', '..yyyy..', '.rrrrrr.',
               'yrrrrrry', 'yrrrrrry', '.rrrrrr.', '..r..r..', '..yy.yy.'),
    'rope0': sp('........', '........', '........', '....rrr.', '...rryr.', '...rrrrr', '..rrr...',
                '.rrr....', 'rrr.....', 'rr.rrr..', '.rrr.rr.'),
    'rope1': sp('........', '........', '........', '....rrr.', '...rryr.', '...rrrrr', '...rrr..',
                '..rrr...', '..rr....', '.rrrrr..', 'rr..rrr.'),
    # the people in the caves, and the princess
    'oldman': sp('........', '..rrrr..', '.rrrrrr.', '.ryyyyr.', '.yyyyyy.', '.yyyyyy.', '..yyyy..',
                 '.rrrrrr.', 'rrrrrrrr', 'rrrrrrrr', 'yrrrrrry', '.rrrrrr.', '.rrrrrr.'),
    'trader': sp('........', '..gggg..', '.gggggg.', '.gyyyyg.', '.yryyry.', '.yyyyyy.', '..yrry..',
                 '.gggggg.', 'gggggggg', 'yggggggy', '.gggggg.', '.gggggg.', '.rr..rr.'),
    'fairy0': sp('........', 'y.....y.', 'yy...yy.', '.yyyyy..', '..ryr...', '.yyyyy..', 'yy.y.yy.',
                 'y..r..y.'),
    'fairy1': sp('........', '........', 'yy...yy.', '.yyyyy..', '..ryr...', '.yyyyy..', '...y....',
                 '...r....'),
    'princess': sp('...y....', '..yyy...', '.yrrry..', '.yyyyy..', 'yyryryy.', 'yyyyyyy.', '.yyyyy..',
                   '.bbbbb..', 'bbbbbbb.', 'bbbbbbb.', 'bbbbbbb.', 'bbbbbbb.', 'bbbbbbb.'),
}

# the great foes: each four sprites, a 2 x 2 block (top-left, top-right,
# bottom-left, bottom-right), 16 pixels by 28 lines
def big(rows):
    assert len(rows) == 28 and all(len(r) == 16 for r in rows), rows
    return [sp(*[r[c:c + 8] for r in rows[t:t + 14]]) for t in (0, 14) for c in (0, 8)]


DRAGON = big([
    '................', '..........rr....', '.........rrrr...', '........rryyrr..',
    '........rryrrrr.', '.........rrrrrrr', '.........rrryyy.', '.......rrrrr....',
    '......rrrrrr....', '.....rrggrrr....', '....rrgggrrr....', '...rrggggrrr....',
    '..rrrggggrrr....', '..rrrggggrrr....', '.rrrrggggrrr....', '.rrrrrgggrrr....',
    'rrrrrrrrrrrr....', 'rrrrrrrrrrr.....', 'rr.rrrrrrrr.....', 'r..rrrrrrr......',
    '...rrr..rrr.....', '...rr....rr.....', '..rrr....rrr....', '..r.r....r.r....',
    '................', '................', '................', '................'])
DRAGON2 = big([
    '................', '..........rr....', '.........rrrr...', '........rryyrr..',
    '........rryrrrr.', '.........rrrrrrr', '.........rrrryy.', '.......rrrrrr.yy',
    '......rrrrrr....', '.....rrggrrr....', '....rrgggrrr....', '...rrggggrrr....',
    '..rrrggggrrr....', '..rrrggggrrr....', '.rrrrggggrrr....', '.rrrrrgggrrr....',
    'rrrrrrrrrrrr....', 'rrrrrrrrrrr.....', 'rr.rrrrrrrr.....', 'r..rrrrrrr......',
    '..rrr...rrr.....', '..rr.....rr.....', '.rrr.....rrr....', '.r.r.....r.r....',
    '................', '................', '................', '................'])
SPIDER = big([
    '................', '................', '..r..........r..', '...r........r...',
    '....r.rrrr.r....', '.....rrrrrr.....', 'r...rrrrrrrr...r', '.r.rrrbbbbrrr.r.',
    '..rrrbyyyybrrr..', '...rrbyrryb rr..'.replace(' ', 'r')[:16], '..rrrbyyyybrrr..', '.r.rrrbbbbrrr.r.',
    'r...rrrrrrrr...r', '.....rrrrrr.....', '....r.rrrr.r....', '...r..r..r..r...',
    '..r..r....r..r..', '.r..r......r..r.', 'r..r........r..r', '................',
    '................', '................', '................', '................',
    '................', '................', '................', '................'])
SPIDER2 = big([
    '................', '................', '..r..........r..', '...r........r...',
    '....r.rrrr.r....', '.....rrrrrr.....', 'r...rrrrrrrr...r', '.r.rrrrrrrrrr.r.',
    '..rrrrrrrrrrrr..', '...rrrbbbbrrr...', '..rrrrrrrrrrrr..', '.r.rrrrrrrrrr.r.',
    'r...rrrrrrrr...r', '.....rrrrrr.....', '....r.rrrr.r....', '...r..r..r..r...',
    '..r..r....r..r..', '.r..r......r..r.', 'r..r........r..r', '................',
    '................', '................', '................', '................',
    '................', '................', '................', '................'])
KING = big([
    '.....bb..bb.....', '....bbbbbbbb....', '...bbbbbbbbbb...', '...bbyybbyybb...',
    '...bbrybbyrbb...', '...bbbbbbbbbb...', '....bbrrrrbb....', '.....bbbbbb.....',
    '..bbbbbbbbbbbb..', '.bbbbbbbbbbbbbb.', 'bbbbbbbbbbbbbbbb', 'bbybbbbbbbbbbybb',
    'bbybbbbbbbbbbybb', 'bbybbbbbbbbbbybb', 'yy.bbbbbbbbbb.yy', 'yy.bbbbbbbbbb.yy',
    '...bbbbbbbbbb...', '...bbbbbbbbbb...', '...bbbb..bbbb...', '...bbbb..bbbb...',
    '...bbb....bbb...', '...bbb....bbb...', '..rrrr....rrrr..', '..rrrr....rrrr..',
    '................', '................', '................', '................'])
KING2 = [[r.replace('b', 'y') for r in s] for s in KING]
KING = [[r.replace('b', 'r') for r in s] for s in KING]

THINGS['blade_vd'] = THINGS['blade_v'][::-1][3:] + ['........'] * 3
THINGS['blade_hr'] = flip(THINGS['blade_h'])
THINGS['arrow_vd'] = THINGS['arrow_v'][::-1]
THINGS['arrow_hr'] = flip(THINGS['arrow_h'])
WYRM = [[r.replace('r', 'Y').replace('g', 'r').replace('Y', 'y') for r in s] for s in DRAGON]
WYRM2 = [[r.replace('r', 'Y').replace('g', 'r').replace('Y', 'y') for r in s] for s in DRAGON2]

SPRITES = {}
SPRITES.update(HERO)
SPRITES.update(THINGS)
SPRITES.update(FOES)
for nm, parts in (('dragon', DRAGON), ('dragon2', DRAGON2), ('spider', SPIDER),
                  ('spider2', SPIDER2), ('king', KING), ('king2', KING2), ('wyrm', WYRM),
                  ('wyrm2', WYRM2)):
    for i, s in enumerate(parts):
        SPRITES['%s_%d' % (nm, i)] = s
ORDER = list(SPRITES)

# the status lines' little pictures, 4 pixels by 5 lines (a byte a line)
HEART_FULL = ['.r.r', 'rrrr', 'rrrr', '.rr.', '..r.']
HEART_HALF = ['.r.g', 'rrgg', 'rrgg', '.rg.', '..g.']
HEART_NONE = ['.g.g', 'g.gg', 'g..g', '.gg.', '..g.']


def check():
    for name, flags, rows in LAND + DUNGEON:
        assert len(rows) == 14 and all(len(r) == 8 for r in rows), name
        assert all(c in VAL for r in rows for c in r), name
    for name, rows in SPRITES.items():
        assert len(rows) == 14 and all(len(r) == 8 for r in rows), name
        assert all(c in VAL or c == '.' for r in rows for c in r), name


check()


def tile_bytes(rows, pal=None):
    """a tile: 14 rows of two bytes"""
    out = []
    for r in rows:
        if pal:
            r = ''.join(pal['gybr'.index(c)] for c in r)
        v = [VAL[c] for c in r]
        out += [(v[0] << 6) | (v[1] << 4) | (v[2] << 2) | v[3], (v[4] << 6) | (v[5] << 4) | (v[6] << 2) | v[7]]
    return out


def sprite_rows(rows):
    """a sprite as sprprep takes it: each row its two colour bytes, then its
    two mask bytes (a pixel drawn: 11)"""
    out = []
    for r in rows:
        col = [VAL.get(c, 0) for c in r]
        m = [0 if c == '.' else 3 for c in r]
        out += [(col[0] << 6) | (col[1] << 4) | (col[2] << 2) | col[3],
                (col[4] << 6) | (col[5] << 4) | (col[6] << 2) | col[7],
                (m[0] << 6) | (m[1] << 4) | (m[2] << 2) | m[3],
                (m[4] << 6) | (m[5] << 4) | (m[6] << 2) | m[7]]
    return out
