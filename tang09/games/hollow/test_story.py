#!/usr/bin/env python3
"""test_story.py -- THE HOLLOW KING's story, start to finish, in cocomini.

The hero is made very hard to kill and every lair is emptied first (pokes),
so this tests the story's steps rather than the fighting: Brother Aldous,
the shrines, the bone door's riddle, the sluice, Tamsin's cage, Durgan's
forge, the mine cart, the mirror, the bell mended at the great anvil,
Wendel freed by it, the last seal, the bell rung at the Hollow King, and
the ending.  Each level's boss is fought (and must fall), and the stair
taken down.  Prints what it checks; exits 1 on a failure.
"""
import re
import sys
import harness

FAILS = []


def check(ok, what):
    print(('  ok   ' if ok else '  FAIL ') + what)
    if not ok:
        FAILS.append(what)


def special(R, name):
    for i, r in enumerate(R):
        if r.special and r.special['name'] == name:
            return i
    raise KeyError(name)


def main():
    g = harness.Game(xm='--coco2' not in sys.argv)
    try:
        g.boot('ARIN', '2')                      # a paladin
        p = harness.Player(g, log='-v' in sys.argv)
        S = p.S
        tab = open('tables.asm').read()
        itemid = lambda n: int(re.search(r'^I_%s\s+equ\s+(\d+)' % n, tab, re.M).group(1))

        def god():
            g.poke(S['hhp'], [0x27, 0x0F])       # 9999 hit points
            g.poke(S['hmhp'], [0x27, 0x0F])

        def clear_lairs(n, R):
            # each room's state: lair dead, trap sprung (RS_DEAD|RS_TRAP), but not the boss's
            base = S['RSTATE'] + (n - 1) * 48 * 2
            for i, r in enumerate(R):
                if r.special and r.special['role'] in ('boss',) or (r.special and r.special.get('monster')):
                    continue
                st = g.mem(base + 2 * i, 1)[0]
                g.poke(base + 2 * i, [st | 0x0A])

        def flag(name):
            n = int(re.search(r'^FL_%s\s+equ\s+(\d+)' % name, tab, re.M).group(1))
            return bool(g.mem(S['flags'] + n // 8, 1)[0] & (1 << (n % 8)))

        def has(name):
            pk = g.mem(S['pack'], 4 * S['NPACK'])
            return itemid(name) in pk[0::4]

        def kill_here():
            # (the story, not the fighting: no foe left with more than 30
            # hit points -- the mirror's copy of a 9999-point hero has 7499)
            f = list(g.mem(S['foes'], 32))
            for k in range(4):
                if f[8 * k] != 0xFF and (f[8 * k + 1] << 8 | f[8 * k + 2]) > 30:
                    f[8 * k + 1:8 * k + 3] = [0, 30]
            g.poke(S['foes'], f)
            for _ in range(80):
                if not p.m1('fight'):
                    return True
                god()
                p.cmd('A', 20)
            return not p.m1('fight')

        for n in range(1, 11):
            R = harness.level_rooms(n)
            check(p.m1('curlev') == n, 'on level %d' % n)
            clear_lairs(n, R)
            god()

            def at(name, *cmds):
                i = special(R, name)
                ok = p.goto(R, i)
                kill_here()
                outs = [p.cmd(c, 40) for c in cmds]
                return ok, ' '.join(o.replace('\n', ' ') for o in outs)
            if n == 1:
                ok, t = at("Brother Aldous's Rest", 'TALK')
                check(flag('ALDOUS_TOLD') and 'SOMETHING WORSE NOW' in t.upper(), 'Aldous tells the tale and gives his gifts')
                ok, t = at('Shrine of Saint Aldric', 'PRAY')
                check('WOUNDS CLOSE' in t.upper(), 'the shrine heals')
                p.log = True
                ok, t = at("A Novice's Hiding Place", 'GET PAGE', 'READ PAGE')
                p.log = '-v' in sys.argv
                check('LAUGHING. -- W.' in t.upper(), 'the first diary page reads')
                ok, t = at('The Fallen Vault', 'SEARCH')
                check(has('SCROLL_OF_MAPPING'), 'the fallen vault hides a scroll')
            if n == 2:
                ok, t = at("Mother Wick's Stall", 'LIST', 'BUY 1')
                check('MOTHER WICK' in t.upper() or 'DEARIE' in t.upper(), 'Mother Wick trades')
                ok, t = at("Saint Aldric's Tomb", 'PRAY')
                check('SAINT HIMSELF' in t.upper(), "Saint Aldric's blessing")
                ok, t = at('Hall of the Founders', 'SAY ALDRIC')
                check('BONES OF THE DOOR UNCLASP' in t.upper(), 'the riddle opens the bone door')
            if n == 3:
                ok, t = at("The Pump-Keeper's Room", 'GET KEY')
                ok, t = at('The Sluice Room', 'PULL LEVER')
                check('GATE GRINDS UPWARD' in t.upper(), 'the sluice is raised')
            if n == 4:
                p.log = True
                ok, t = at("The Jailer's Den")
                kill_here()
                p.cmd('GET KEY', 40)
                ok, t = at("The Jailer's Pit", 'OPEN CAGE')
                p.log = '-v' in sys.argv
                check(flag('TAMSIN_FREE') and has('TAMSIN_S_LOCKET'), 'Tamsin is freed and gives her locket')
            if n == 3:
                vault = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'vault'][0]
                p.goto(R, vault)
                t = p.cmd('LOOK', 40)
                check('+2 LONGSWORD' in t.upper() or 'HOLY LONGSWORD' in t.upper(), "the cellarer's hoard holds the paladin's gift (a holy longsword)")
            if n == 5:
                ok, t = at("The Steward's Room", 'GET PAGE')
                r0 = p.m1('curroom')
                ok, t = at('The Cart Station', 'PULL LEVER')
                check(p.m1('curroom') != special(R, 'The Cart Station') and 'BUFFERS' in t.upper(), 'the mine cart rides far away')
            if n == 6:
                ok, t = at('The Vision Pool', 'X POOL', 'DRINK')
                check('STRENGTH FLOODS' in t.upper(), 'the vision pool')
            if n == 7:
                ok, t = at("The Queen's Garden", 'TALK')
                check(has('GOLDEN_KEY'), "Queen Isolde's key")
            if n == 9:
                i = special(R, 'The Mirror of Truth')
                p.goto(R, min(R[i].exits.values(), key=lambda j: R[j].dist))
                d = [d for d, j in R[p.m1('curroom')].exits.items() if j == i][0]
                t = p.cmd(d, 60)
                check(p.m1('fight') and 'STEPS OUT OF THE GLASS' in ' '.join(t.upper().split()),   # (wrapped)
                      'your reflection steps out of the mirror')
                kill_here()
                check(has('SILVER_KEY') and flag('MIRROR9'), 'your reflection falls, and leaves a silver key')
            # the boss, then (level 5) Durgan, (8) the forge; the stair
            bi = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'boss'][0]
            bp = min(R[bi].exits.values(), key=lambda j: R[j].dist)       # the way in
            p.goto(R, bp)
            d = [d for d, j in R[bp].exits.items() if j == bi][0]
            p.cmd(d, 60)                                                   # (in, not fighting yet)
            if n == 9:
                # the mirror first, then Wendel with the bell
                pass
            if n == 9:
                p.log = True
                print('fight', p.m1('fight'), 'room', p.m1('curroom'), 'boss room', bi)
                t = p.cmd('RING BELL', 60)
                p.log = '-v' in sys.argv
                check(flag('WENDEL_FREE'), 'the bell frees Wendel')
            if n == 10:
                t = p.cmd('A', 30)
                check('SMOKE' in t.upper(), 'the Hollow King cannot be hurt before the bell')
                t = p.cmd('RING BELL', 60)
                check('ONLY BONES NOW' in t.upper(), 'the bell makes the Hollow King mortal')
            killed = kill_here()
            check(killed, 'the boss of level %d falls' % n)
            if n == 10:
                for _ in range(20):
                    t = g.text().upper()
                    if 'THE END' in t:
                        break
                    g.type(' ', 30)
                check('THE END' in g.text().upper() or p.m1('won'), 'the ending')
                break
            if n == 5:
                ok, t = at("Durgan's Forge", 'TALK')
                check('RUNE OF MAKING' in t.upper() and 'STRIKES THREE TIMES' in t.upper(), 'Durgan forges the weapon')
            if n == 8:
                ok, t = at('The Great Anvil', 'FORGE')
                check(has('SANCTUM_BELL'), 'the bell is mended at the great anvil')
            si = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'stairs'][0]
            p.goto(R, si)
            check(p.m1('curroom') == si, 'at the stair down of level %d' % n)
            p.cmd('D', 300)
            for _ in range(10):
                if '--MORE--' in g.text():
                    g.type(' ', 20)
            if n == 9:
                # the last seal's key: the gate on level 10 opens with it
                check(has('KEY_OF_THE_LAST_SEAL'), 'the key of the last seal')
    finally:
        g.close()
    print('FAILS', len(FAILS))
    return 1 if FAILS else 0


if __name__ == '__main__':
    sys.exit(main())
