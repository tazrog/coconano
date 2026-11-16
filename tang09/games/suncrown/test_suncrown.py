#!/usr/bin/env python3
"""test_suncrown.py -- THE SUNCROWN played in cocomini, from its disk.

    python3 test_suncrown.py        (builds first; a few minutes)

Each check is a short game: started on the title, or started as a saved
game at a chosen place (drive.start_at), driven by keys, and read back from
memory.  Pictures of each land in build/test_*.png."""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

FAILS = []


def check(name, ok, info=''):
    print('%-4s %s %s' % ('ok' if ok else 'FAIL', name, info))
    if not ok:
        FAILS.append(name)


def t_title_cave_sword():
    g = SC()
    g.start()
    check('a new game starts on the land', g.b('gstate') == 1 and g.b('area') == 0 and g.b('scrn') == 44)
    g.walk_to(x=32)
    g.walk('up', 60)
    g.step(150)
    check('the cave is entered', g.b('area') == 2 and g.b('cnum') == 1)
    g.walk_to(x=56)
    g.walk_to(y=110)
    g.step(20)
    check('the old man gives the sword', g.b('items') & 1 == 1)
    g.shot(os.path.join(HERE, 'build', 'test_cave.png'))
    g.step(100)
    g.walk_to(y=176)
    g.walk('down', 20)
    g.step(30)
    check('out of the cave', g.b('area') == 0 and g.b('scrn') == 44)
    g.walk_to(y=101)
    g.walk('right', 90)
    g.step(120)
    check('the screen slides east', g.b('scrn') == 45 and g.b('gstate') == 1, 'scrn %d' % g.b('scrn'))
    n = g.b('nfoes')
    for k in range(12):
        g.tap('space', 2)
        g.step(20)
    check('the sword (and its beam) kills', g.b('nfoes') < n, '%d -> %d' % (n, g.b('nfoes')))
    g.close()


def t_dungeon_boss_shard():
    g = SC()
    start_at(g, 16, 56, 80, keys=3, hpmax=32)
    g.walk('up', 30)
    g.step(40)
    check('down the stairs into the first dungeon', g.b('area') == 1 and g.b('room') == 0)
    for want in (3, 5, 7):
        for tries in range(4):          # (a foe may knock him back on the way)
            g.poke(S['lx'], [60, 0, 38 + 30, 0])
            g.step(2)
            g.walk('up', 40)
            g.step(80)
            if g.b('room') == want:
                break
    check('three locked doors, three keys', g.b('room') == 7 and g.b('keys') == 0)
    df = g.mem(S['DFLAGS'], 8)
    check('a door unlocked stays open on both sides', df[5] & 1 and df[7] & 4, df.hex())
    for k in range(40):
        g.poke(S['hp'], [32])
        g.poke(S['lx'], [40, 0, 38 + 63, 0])
        g.walk('right', 1)
        g.tap('space', 2)
        g.step(12)
        if g.b('nfoes') == 0:
            break
    check('the dragon falls', g.b('nfoes') == 0)
    g.step(40)
    rt = g.mem(S['ROOMT'], 176)
    check('its shut door opens', rt[94] == world.DUN_IX['door'])
    t = [a for a in actors(g) if a[0] == 8]
    check('a heart container comes', len(t) == 1 and t[0][11] == world.IT['container'])
    g.shot(os.path.join(HERE, 'build', 'test_boss.png'))
    g.walk_to(x=56)
    g.walk_to(y=150)
    g.step(100)
    check('the container taken', g.b('hpmax') == 32)
    g.walk_to(y=108)
    g.walk('right', 120)
    g.step(60)
    g.walk_to(x=56)
    g.walk_to(y=150)
    check('the shard taken', g.b('shards') == 1)
    g.step(200)
    check('out of the dungeon after the shard', g.b('area') == 0 and g.b('scrn') == 16)
    g.close()


def t_menu_items_save():
    g = SC()
    start_at(g, 44, 60, 120, items=1 | 4 | 8 | 16, bombs=4, rupees=10)
    g.tap('enter', 3)
    g.step(30)
    check('ENTER: the things carried', g.b('gstate') == 5)
    g.tap('down', 3)
    g.step(20)
    check('the boomerang chosen', g.b('bsel') == 1)
    g.tap('enter', 3)
    g.step(30)
    g.tap('b', 3)
    g.step(4)
    check('the boomerang thrown', any(a[0] == 5 for a in actors(g)))
    g.step(100)
    g.tap('enter', 3)
    g.step(20)
    g.tap('down', 3)
    g.step(10)
    g.tap('enter', 3)
    g.step(20)
    g.tap('b', 3)
    g.step(6)
    check('a bomb set', g.b('bombs') == 3 and any(a[0] == 6 for a in actors(g)))
    g.poke(S['hp'], [0])
    g.step(200)
    check('no hearts: game over', g.b('gstate') == 4)
    g.tap('down', 3)
    g.step(10)
    g.tap('space', 3)
    g.step(150)
    check('SAVE writes the disk', g.b('sverr') == 0 and g.b('svtrk') != 0)
    g.tap('up', 3)
    g.step(10)
    g.tap('space', 3)
    g.step(60)
    check('CONTINUE: three hearts at the start', g.b('gstate') == 1 and g.b('hp') == 6 and g.hero() == (60, 120))
    g.close()


def t_shop():
    g = SC()
    start_at(g, 34, 56, 70, rupees=100)
    g.walk('up', 40)
    g.step(150)
    check('the shop', g.b('area') == 2 and g.b('cnum') == 2)
    g.poke(S['lx'], [32, 0, 38 + 76, 0])
    g.walk('up', 6)
    g.step(30)
    check('bombs bought for 20', g.b('rupees') == 80 and g.b('bombs') == 4)
    g.close()


def t_secret_cave():
    g = SC()
    start_at(g, 13, 48, 60, items=1 | 16, bombs=4)
    g.poke(S['bsel'], [2])
    g.poke(S['lx'], [48, 0, 52, 0])
    g.walk('up', 2)
    g.tap('b', 3)
    g.step(40)
    g.walk('down', 8)
    g.step(120)
    check('a bomb opens the cracked wall',
          g.mem(S['LFLAGS'], 48)[13] == 1 and g.mem(S['ROOMT'], 16)[6] == world.LAND_IX['cave'])
    g.walk_to(x=48)
    g.walk('up', 60)
    g.step(150)
    check('the secret cave', g.b('area') == 2 and g.b('cnum') == 3)
    g.walk_to(x=56)
    g.walk_to(y=110)
    g.step(30)
    check('its thirty rupees', g.b('rupees') == 30)
    g.close()


def t_keep_end():
    g = SC()
    start_at(g, 11, 56, 150, shards=7, keys=2, hpmax=32, items=3)
    rt = g.mem(S['ROOMT'], 16)
    check('three shards open the gate', world.LAND_IX['gate'] not in rt)
    g.poke(S['lx'], [60, 0, 60, 0])
    g.walk('up', 40)
    g.step(60)
    check('through the gate to the keep', g.b('scrn') == 3)
    g.poke(S['lx'], [56, 0, 94, 0])
    g.walk('up', 40)
    g.step(60)
    for k in range(2):
        g.poke(S['lx'], [60, 0, 38 + 30, 0])
        g.step(2)
        g.walk('up', 40)
        g.step(80)
    check('the Shadow King\'s hall', g.b('area') == 1 and g.b('nfoes') == 1)
    for k in range(80):
        g.poke(S['hp'], [32])
        a = [x for x in actors(g) if x[0] == 1]
        if not a:
            break
        g.poke(S['lx'], [max(0, a[0][1] - 24), 0, min(a[0][3] + 7, 170), 0])
        g.walk('right', 1)
        g.tap('space', 2)
        g.step(10)
    g.step(200)
    check('the Shadow King falls: the end', g.b('gstate') == 6)
    g.shot(os.path.join(HERE, 'build', 'test_end.png'))
    g.tap('space', 3)
    g.step(60)
    check('and back to the title', g.b('gstate') == 0)
    g.close()


FDEF = {1: ('octo0', 1), 2: ('octo0', 2), 3: ('mob0', 2), 4: ('tek0', 1), 5: ('keese0', 1),
        6: ('gel0', 1), 7: ('stal0', 2), 8: ('gor0', 3), 9: ('rope0', 1), 10: ('dragon_0', 6),
        11: ('spider_0', 5), 12: ('wyrm_0', 8), 13: ('king_0', 12)}


def t_every_foe():
    g = SC()
    start_at(g, 16, 56, 80, hpmax=32)
    g.walk('up', 30)
    g.step(40)
    pos = [(24, 66), (96, 66), (24, 150), (96, 150), (40, 108), (80, 108)]
    for grp in ([1, 2, 3, 4, 5, 6], [7, 8, 9, 5, 6, 4], [10], [11], [12], [13]):
        acts = bytearray()
        for i, k in enumerate(grp):
            x, y = pos[i] if k < 10 else (60, 80)
            a = bytearray(16)
            a[0], a[1], a[3], a[8], a[11] = 1, x, y, FDEF[k][1], k
            a[10] = art.ORDER.index(FDEF[k][0])
            acts += a
        g.poke(S['ACTS'], acts + bytes(16 * 20 - len(acts)))
        g.poke(S['nfoes'], [len(grp)])
        n0 = int.from_bytes(g.mem(S['nframe'], 2), 'big')
        moved = set()
        start = {a[11]: (a[1], a[3]) for a in actors(g) if a[0] == 1}
        for t in range(18):
            g.poke(S['hp'], [32])
            g.poke(S['lx'], [60, 0, 140, 0])
            g.step(20)
            for a in actors(g):
                if a[0] == 1 and start.get(a[11]) != (a[1], a[3]):
                    moved.add(a[11])
        n1 = int.from_bytes(g.mem(S['nframe'], 2), 'big')
        ok = g.b('gstate') == 1 and n1 - n0 > 300 and moved >= set(grp)
        check('foes %s move and the game runs on' % grp, ok, 'moved %s, %d steps' % (sorted(moved), n1 - n0))
    g.close()


if __name__ == '__main__':
    r = subprocess.run([sys.executable, os.path.join(HERE, 'build.py'), '--nopng'], capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stdout + r.stderr)
    print(r.stdout.strip())
    from drive import SC, S, start_at, actors
    import art
    import world
    for t in (t_title_cave_sword, t_dungeon_boss_shard, t_menu_items_save, t_shop, t_secret_cave, t_keep_end, t_every_foe):
        t()
    print('%d failed' % len(FAILS) if FAILS else 'all passed')
    sys.exit(1 if FAILS else 0)
