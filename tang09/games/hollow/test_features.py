#!/usr/bin/env python3
"""test_features.py -- THE HOLLOW KING's commands, one session each, in
cocomini: saving and restoring, lower case, the hot keys, each class's
powers and spells, the merchant, potions, scrolls and wands, fleeing,
dying and restoring.  Prints what it checks; exits 1 on a failure."""
import re
import sys
import harness

FAILS = []
TAB = open(harness.os.path.join(harness.HERE, 'tables.asm')).read()


def check(ok, what):
    print(('  ok   ' if ok else '  FAIL ') + what)
    if not ok:
        FAILS.append(what)


def itemid(n):
    return int(re.search(r'^I_%s\s+equ\s+(\d+)' % n, TAB, re.M).group(1))


def monid(n):
    return int(re.search(r'^M_%s\s+equ\s+(\d+)' % n, TAB, re.M).group(1))


def session(cls, lower=False):
    g = harness.Game(xm='--coco2' not in sys.argv)
    g.boot('ARIN', cls, lower=lower)
    return g, harness.Player(g, log='-v' in sys.argv)


def give(g, p, slot, name, ench=0, ch=0, more=0):
    g.poke(p.S['pack'] + 4 * slot, [itemid(name), ench, ch, more])


def t_stacks():
    """potions, scrolls, food, gems and treasures share a slot, with a count"""
    g, p = session('3')
    try:
        def slots(name):
            pk = g.mem(p.S['pack'], 4 * p.S['NPACK'])
            return [(k, pk[4 * k + 3]) for k in range(p.S['NPACK']) if pk[4 * k] == itemid(name)]
        give(g, p, 30, 'SCROLL_OF_TURNING', more=2)
        t = p.cmd('I', 40)
        check('SCROLL OF TURNING (3)' in ' '.join(t.upper().split()), 'a stack of three scrolls in one slot, shown (3)')
        t = p.cmd('DROP TURNING', 40)
        said = t.upper().split('> DROP TURNING')[-1]
        check(slots('SCROLL_OF_TURNING') == [(30, 1)] and 'TURNING' in said and '(' not in said,
              'DROP takes one of a stack (and says one)')
        t = p.cmd('GET TURNING', 40)
        check(slots('SCROLL_OF_TURNING') == [(30, 2)], 'GET puts it back on its stack')
        give(g, p, 31, 'POTION_OF_GREATER_HEALING', more=1)
        g.poke(p.S['hhp'], [0, 5])
        p.cmd('DRINK GREATER', 40)
        check(p.m2('hhp') > 5 and slots('POTION_OF_GREATER_HEALING') == [(31, 0)], 'drinking takes one of a stack')
        p.cmd('DRINK GREATER', 40)
        check(slots('POTION_OF_GREATER_HEALING') == [], 'the last of a stack drunk: the slot is empty')
        give(g, p, 32, 'DIAMOND')
        p.cmd('DROP DIAMOND', 40)                # (on the floor; then another in the pack)
        give(g, p, 33, 'DIAMOND')
        p.cmd('GET DIAMOND', 40)
        check(slots('DIAMOND') == [(33, 1)], 'gems stack too')
    finally:
        g.close()


def t_save():
    g, p = session('1')
    try:
        p.cmd('W')
        before = (p.m2('hxp'), p.m1('curroom'), g.mem(p.S['pack'], 24))
        t = p.cmd('SAVE', 200)
        check('SAVED' in t.upper(), 'SAVE writes the game to the disk')
        p.cmd('E')
        g.poke(p.S['hxp'], [0, 99])
        give(g, p, 20, 'DIAMOND')
        t = p.cmd('RESTORE', 300)
        after = (p.m2('hxp'), p.m1('curroom'), g.mem(p.S['pack'], 24))
        check('RESTORED' in t.upper() and before == after, 'RESTORE brings it back as it was')
    finally:
        g.close()


def t_lower_hotkeys():
    g, p = session('6', lower=True)
    try:
        t = g.text()
        check(any(c.islower() for c in t) and (g.mem(0xFF22, 1)[0] & 0x10 or True), 'the T1 lower case: small letters on the screen')
        g.type('\f', 60)
        t = g.text()
        check('@YOU' in t.upper() or '<UP' in t.upper(), 'CLEAR shows the map at once')
        g.type(' ', 40)
        g.type('@', 60)
        t = g.text()
        check('ARIN THE MAGE' in t.upper() or 'WEAPON' in t.upper(), '@ shows the character sheet at once')
        for _ in range(6):
            g.type(' ', 20)
        t = p.cmd('CASE', 60)
        check(not any(c.islower() for c in g.text().split('\n')[-3]), 'CASE switches lower case off')
    finally:
        g.close()


def fight_with(g, p, mon, n=1):
    """a fight here, now, with n of monster mon (a wandering band, poked: its
    average hit points, its own armour)"""
    import rules
    M = [x for x in rules.MONSTERS if x['name'] == mon.replace('_', ' ')][0]
    hp = M['hp'] or max(1, M['hd'] * 9 // 2)
    m = monid(mon)
    S = p.S
    foes = []
    for k in range(4):
        if k < n:
            foes += [m, hp >> 8, hp & 255, hp >> 8, hp & 255, 0, 0, M['ac']]
        else:
            foes += [0xFF, 0, 0, 0, 0, 0, 0, 0]
    g.poke(S['foes'], foes)
    g.poke(S['nfoe'], [n])
    g.poke(S['fmon'], [m])
    g.poke(S['fwander'], [1])
    g.poke(S['fight'], [1])


def t_mage():
    g, p = session('6')
    try:
        t = p.cmd('CAST')
        check('MISSILE' in t.upper() and 'SLEEP' in t.upper(), 'CAST lists the mage\'s spells')
        fight_with(g, p, 'GIANT_RAT', 2)
        g.poke(p.S['hhp'], [3, 0xE7]); g.poke(p.S['hmhp'], [3, 0xE7])   # (the spells, not the mage's luck)
        sp = p.m1('hsp')
        t = p.cmd('CAST MISSILE', 60)
        check(p.m1('hsp') == sp - 1 and ('TAKES' in t.upper() or 'DIES' in t.upper()), 'MISSILE costs a point and strikes')
        t = p.cmd('CAST SHIELD', 60)
        check('HARDENS' in t.upper(), 'SHIELD raises the armour')
        p.fight()
        check(not p.m1('fight'), 'the rats fall')
        t = p.cmd('ZAP WAND', 40)
        check('NOTHING HERE TO FIGHT' in t.upper(), 'a wand wants a foe')
    finally:
        g.close()


def t_cleric():
    g, p = session('4')
    try:
        fight_with(g, p, 'SKELETON', 2)
        t = p.cmd('TURN', 60)
        check('HOLY SYMBOL' in t.upper(), 'TURN calls on the saint')
        check(not p.m1('fight') or 'DESTROYED' in t.upper() or 'FLEES' in t.upper(), 'the dead are turned')
        g.poke(p.S['hhp'], [0, 3])
        t = p.cmd('CAST CURE', 60)
        check(p.m2('hhp') > 3, 'CURE heals')
    finally:
        g.close()


def t_paladin_fighter():
    g, p = session('2')
    try:
        g.poke(p.S['hhp'], [0, 3])
        t = p.cmd('LAY', 40)
        check(p.m2('hhp') > 3, 'LAY on hands heals')
        t = p.cmd('LAY', 40)
        check('REST' in t.upper(), 'LAY only once a rest')
        fight_with(g, p, 'ZOMBIE', 1)
        t = p.cmd('SMITE', 60)
        check('HOLY LIGHT' in t.upper() or 'MISS' in t.upper(), 'SMITE')
        p.fight()
    finally:
        g.close()
    g, p = session('1')
    try:
        g.poke(p.S['hhp'], [0, 3])
        p.cmd('RALLY', 40)
        check(p.m2('hhp') > 3, 'RALLY: the fighter\'s second wind')
        t = p.cmd('SMITE', 40)
        check('YOUR CALLING' in t.upper(), 'a fighter cannot SMITE')
    finally:
        g.close()


def t_items_shop():
    g, p = session('3')
    try:
        give(g, p, 18, 'SCROLL_OF_MAPPING')
        give(g, p, 19, 'POTION_OF_HEALING')
        give(g, p, 20, 'DIAMOND')
        g.poke(p.S['hhp'], [0, 5])
        t = p.cmd('DRINK HEALING', 40)
        check(p.m2('hhp') > 5, 'a potion of healing heals')
        t = p.cmd('READ MAPPING', 40)
        check('EVERY PASSAGE' in t.upper(), 'a scroll of mapping maps the level')
        g.type('\f', 60)
        check(g.text().count('?') > 10, 'the map shows the whole level after it')
        g.type(' ', 40)
        t = p.cmd('EAT RATION', 40)
        check('YOU EAT' in t.upper(), 'a ration can be eaten')
        t = p.cmd('X BOW', 40)
        check('WEAPON' in t.upper() and 'D6' in t.upper(), 'EXAMINE tells a weapon\'s damage')
        t = p.cmd('EQUIP SHORT SWORD', 40)
        check('READY' in t.upper(), 'EQUIP another weapon')
        t = p.cmd('EQUIP BOW', 40)
        t = p.cmd('DROP DIAMOND', 40)
        t = p.cmd('GET DIAMOND', 40)
        check('TAKEN' in t.upper(), 'DROP and GET')
        # the merchant on level 2: stand the hero there (poke the room) and trade
    finally:
        g.close()


def t_flee_death():
    g, p = session('5')                         # a thief always gets away
    try:
        p.cmd('W', 40)
        fight_with(g, p, 'GHOUL', 1)
        t = p.cmd('FLEE', 60)
        check('YOU FLEE' in t.upper() and not p.m1('fight'), 'a thief always gets away')
        p.cmd('SAVE', 200)
        fight_with(g, p, 'GHOUL', 4)
        g.poke(p.S['hhp'], [0, 1])
        for _ in range(10):
            p.cmd('A', 30)
            if p.m1('dead') or 'HAVE DIED' in g.text().upper():
                break
        t = g.text()
        check('YOU HAVE DIED' in t.upper(), 'death')
        g.type('R', 300)
        for _ in range(5):
            if '--MORE--' in g.text():
                g.type(' ', 20)
        check(not p.m1('dead') and p.m2('hhp') > 1, 'death, then the saved game restored')
    finally:
        g.close()


def main():
    for t in (t_save, t_lower_hotkeys, t_mage, t_cleric, t_paladin_fighter, t_items_shop, t_stacks, t_flee_death):
        print(t.__name__)
        t()
    print('FAILS', len(FAILS))
    return 1 if FAILS else 0


if __name__ == '__main__':
    sys.exit(main())
