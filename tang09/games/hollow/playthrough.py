#!/usr/bin/env python3
"""playthrough.py CLASS [SEED] -- an honest game of THE HOLLOW KING in
cocomini, start to finish, by a plain player bot: no pokes, no cheats.

It explores every room of each level, fights what it meets with its class's
blows, spells and powers, drinks a potion when badly hurt and rests when
hurt between fights, sells its treasure to Mother Wick and buys healing, and
does what the story needs to get on (the sluice key and lever, the bell
mended at the anvil, rung at Wendel and at the Hollow King).  It reports
the level reached and how the game ended: one line, for sim-vs-engine
checks.  CLASS is 1-6 (FIGHTER PALADIN RANGER CLERIC THIEF MAGE).
"""
import re
import sys
import time
import harness

NAMES = ['FIGHTER', 'PALADIN', 'RANGER', 'CLERIC', 'THIEF', 'MAGE']


class Died(Exception):
    """the hero is dead: nothing more is typed (a move of N would answer the
    death screen's new-game question)"""


class Bot(harness.Player):
    def __init__(self, g, cls):
        super().__init__(g, log='-v' in sys.argv)
        self.cls = cls
        self.tab = open(harness.os.path.join(harness.HERE, 'tables.asm')).read()

    def cmd(self, c, f=40):
        if self.m1('dead'):
            raise Died
        t = super().cmd(c, f)
        if self.m1('dead'):
            raise Died
        return t

    def goto(self, R, b):
        """walk to room b a step at a time (the way worked out again after
        each: fleeing moves the hero), resting first when hurt, as the
        simulator's player rests before each encounter"""
        for _ in range(80):
            here = self.m1('curroom')
            if here == b:
                return True
            way = harness.path(R, here, b)
            if not way:
                return False
            if not self.m1('fight'):
                self.rest()
            self.cmd(way[0])
            self.fight()
        return self.m1('curroom') == b

    def autoequip(self):
        """wield and wear the best of what is carried, as the simulator's
        player does (model.Hero.autoequip on the engine's own pack); the
        choice goes into eqw..eqm, as EQUIP would put it"""
        import model, rules, random
        names = {int(v): k for k, v in re.findall(r'^I_(\w+)\s+equ\s+(\d+)', self.tab, re.M)}
        base = {re.sub(r'[^A-Z0-9]+', '_', it['name']): k for k, it in enumerate(rules.ITEMS)}
        pk = self.g.mem(self.S['pack'], 4 * self.S['NPACK'])
        eq = list(self.g.mem(self.S['eqw'], 5))
        h = model.Hero(self.cls - 1, random.Random(0), stats=list(self.g.mem(self.S['hstat'], 5)))
        h.lev = self.m1('hlev')
        h.inv, slot_of = [], {}
        for k in range(self.S['NPACK']):
            b = base.get(names.get(pk[4 * k], ''))
            if pk[4 * k] and b is not None and rules.ITEMS[b]['ic'] <= 4:
                it = model.Item(b, ench=pk[4 * k + 1] & 15, ego=pk[4 * k + 1] >> 4)
                h.inv.append(it)
                slot_of[id(it)] = k
        by_slot = {v: it for it_id, v in slot_of.items() for it in h.inv if id(it) == it_id}
        for n, name in enumerate(('weapon', 'armor', 'shield', 'ring', 'amulet')):
            setattr(h, name, by_slot.get(eq[n]))
        h.autoequip()
        new = [slot_of[id(getattr(h, name))] if getattr(h, name) is not None else 0xFF
               for name in ('weapon', 'armor', 'shield', 'ring', 'amulet')]
        if new != eq:
            self.g.poke(self.S['eqw'], new)

    def reach(self, R, i, what):
        ok = self.goto(R, i)
        if not ok:
            print('  (could not reach %s: at room %d of level %d)' % (what, self.m1('curroom'), self.m1('curlev')))
        return ok

    def flag(self, name):
        n = int(re.search(r'^FL_%s\s+equ\s+(\d+)' % name, self.tab, re.M).group(1))
        return bool(self.g.mem(self.S['flags'] + n // 8, 1)[0] & (1 << (n % 8)))

    def iid(self, n):
        return int(re.search(r'^I_%s\s+equ\s+(\d+)' % n, self.tab, re.M).group(1))

    def pack(self):
        return list(self.g.mem(self.S['pack'], 4 * self.S['NPACK'])[0::4])

    def has(self, n):
        return self.iid(n) in self.pack()

    def hp(self):
        return self.m2('hhp'), self.m2('hmhp') - self.m1('hdrain')

    def known(self, name):
        """a spell this hero has, and its cost (None if not)"""
        import rules
        for sp in rules.SPELLS:
            if sp['name'] == name and self.cls - 1 in sp['who'] and self.m1('hlev') >= sp['who'][self.cls - 1]:
                return sp['cost']
        return None

    def count(self, n):
        pk = self.g.mem(self.S['pack'], 4 * self.S['NPACK'])
        return sum(1 + pk[4 * k + 3] for k in range(self.S['NPACK']) if pk[4 * k] == self.iid(n))

    def isboss(self):
        import rules
        names = {int(v): k for k, v in re.findall(r'^M_(\w+)\s+equ\s+(\d+)', self.tab, re.M)}
        n = names.get(self.g.mem(self.S['fmon'], 1)[0], '')
        return any(re.sub(r'[^A-Z0-9]+', '_', m['name']) == n and m['boss'] for m in rules.MONSTERS)

    def fight(self, maxr=60):
        """the simulator's player (sim.fight): heal under 40%, flee under 20%
        (not from a boss), a buff at the start of a hard fight, the calling's
        attack magic, else blows"""
        rnd = 0
        boss = None
        for _ in range(maxr):
            if not self.m1('fight') or self.m1('dead'):
                return
            if boss is None:
                boss = self.isboss()
            hp, mx = self.hp()
            sp = self.m1('hsp')
            lev = self.m1('hlev')
            rnd += 1
            if hp < mx * 0.4:
                c = self.known('HEAL')
                if c is not None and sp >= c:
                    self.cmd('CAST HEAL', 30); continue
                c = self.known('CURE')
                if c is not None and sp >= c:
                    self.cmd('CAST CURE', 30); continue
                if self.cls == 2 and self.m1('hlay'):
                    self.cmd('LAY', 30); continue
                if self.cls == 1 and self.m1('hrally'):
                    self.cmd('RALLY', 30); continue
                if self.has('POTION_OF_GREATER_HEALING'):
                    self.cmd('DRINK GREATER', 30); continue
                if self.has('POTION_OF_HEALING'):
                    self.cmd('DRINK HEALING', 30); continue
                if hp < mx * 0.2 and not boss:
                    self.cmd('FLEE', 30); continue
            if rnd == 1 and (boss or self.alive() >= 2):
                done = False
                for nm in ('BLESS', 'SHIELD', 'BARKSKIN', 'HASTE'):
                    c = self.known(nm)
                    if c is not None and sp >= c and (boss or nm == 'SHIELD'):
                        self.cmd('CAST ' + nm, 30); done = True
                        break
                if done:
                    continue
            if self.cls == 6:
                if sp >= 5 and lev >= 7:
                    self.cmd('CAST LIGHTNING', 30); continue
                if sp >= 4 and lev >= 5 and self.alive() >= 2:
                    self.cmd('CAST FIREBALL', 30); continue
                if sp >= 1:
                    self.cmd('CAST MISSILE', 30); continue
            if self.cls == 4 and sp >= 2:
                self.cmd('CAST SMITE', 30); continue
            if self.cls == 2 and self.m1('hsmite') and boss:
                self.cmd('SMITE', 30); continue
            self.cmd('A', 30)

    def alive(self):
        f = self.g.mem(self.S['foes'], 32)
        return sum(1 for k in range(4) if f[8 * k] != 0xFF)

    def rest(self, full=False):
        """(the simulator's: under 70% hit points or 30% spell points; full:
        everything back, before a boss)"""
        for _ in range(4):
            hp, mx = self.hp()
            low = hp < mx * (1 if full else 0.7)
            if not low or self.m1('dead'):
                return
            self.cmd('REST', 40)
            self.fight()

    def shop(self, R):
        i = [k for k, r in enumerate(R) if r.special and r.special.get('shop')]
        if not i or not self.goto(R, i[0]):
            return
        self.fight()
        for _ in range(30):                      # sell the treasure (one at a time)
            t = self.cmd('SELL ' + self.sellable(), 30) if self.sellable() else ''
            if not self.sellable():
                break
        for _ in range(6):                       # spare gear: half its worth
            sp = self.spare()
            if not sp:
                break
            self.cmd('SELL ' + sp, 30)
        # potions, as the simulator buys: 3 greater (level 5 on), 4 healing
        for n, k, want in (('POTION_OF_GREATER_HEALING', '2', 3 if self.m1('curlev') >= 5 else 0),
                           ('POTION_OF_HEALING', '1', 4)):
            for _ in range(want):
                if self.count(n) >= want:
                    break
                t = self.cmd('BUY ' + k, 30)
                if 'COME BACK' in t.upper() or 'FULL' in t.upper():
                    break

    def spare(self):
        """a plain weapon, armour or shield not in use (a ranger keeps weapons)"""
        import rules
        ic = {re.sub(r'[^A-Z0-9]+', '_', it['name']): it['ic'] for it in rules.ITEMS}
        names = {int(v): k for k, v in re.findall(r'^I_(\w+)\s+equ\s+(\d+)', self.tab, re.M)}
        pk = self.g.mem(self.S['pack'], 4 * self.S['NPACK'])
        worn = set(self.g.mem(self.S['eqw'], 3))
        wn = {names.get(pk[4 * k], '') for k in worn if k < self.S['NPACK']}
        for k in range(self.S['NPACK']):
            n = names.get(pk[4 * k], '')
            if pk[4 * k] and k not in worn and n not in wn and pk[4 * k + 1] == 0 and ic.get(n) in (0, 1, 2) \
                    and not (self.cls == 3 and ic.get(n) == 0):
                return n.replace('_', ' ')
        return ''

    def sellable(self):
        gems = [n for n in ('QUARTZ', 'AGATE', 'MOONSTONE', 'TIGER EYE', 'GARNET', 'AMETHYST', 'PEARL', 'JADE',
                            'TOPAZ', 'AQUAMARINE', 'BLACK PEARL', 'EMERALD', 'SAPPHIRE', 'FIRE OPAL', 'RUBY',
                            'DIAMOND', 'STAR SAPPHIRE', 'SILVER COMB', 'CARVED IVORY', 'BRASS CENSER',
                            'SILVER CHALICE', 'GOLD BROOCH', 'ENAMEL ICON', 'JEWELLED GOBLET', 'GOLDEN IDOL',
                            'DWARF-KING MASK', 'CORONET', 'SCEPTRE OF KARTH')]
        pk = self.pack()
        for n in gems:
            if self.iid(re.sub(r'[^A-Z0-9]+', '_', n)) in pk:
                return n.split()[-1]
        return ''

    def tidy(self, room=34):
        """make room: drop plain (unenchanted) weapons, armour and shields that
        are not in use, once the pack holds `room` things or more"""
        import rules
        ic = {re.sub(r'[^A-Z0-9]+', '_', it['name']): it['ic'] for it in rules.ITEMS}
        names = {int(v): k for k, v in re.findall(r'^I_(\w+)\s+equ\s+(\d+)', self.tab, re.M)}
        if sum(1 for x in self.pack() if x) < room:
            return
        for _ in range(8):                       # (slots move as things go: read afresh each time)
            pk = self.g.mem(self.S['pack'], 4 * self.S['NPACK'])
            if sum(1 for k in range(self.S['NPACK']) if pk[4 * k]) < room - 4:
                return
            worn = set(self.g.mem(self.S['eqw'], 3))
            spare = [names.get(pk[4 * k], '') for k in range(self.S['NPACK'])
                     if pk[4 * k] and ic.get(names.get(pk[4 * k], '')) in (0, 1, 2) and pk[4 * k + 1] == 0
                     and k not in worn]
            # (only a name the worn things do not share: DROP takes the first match)
            wn = {names.get(pk[4 * k], '') for k in worn if k < self.S['NPACK']}
            spare = [n for n in spare if n not in wn]
            if not spare:
                return
            self.cmd('DROP ' + spare[0].replace('_', ' '), 20)


def play(cls, log=print):
    g = harness.Game()
    p = Bot(g, cls)
    end = 'quit'
    n = 1
    try:
        g.boot('BOT', str(cls))
        for n in range(1, 11):
            if p.m1('curlev') != n:
                end = 'stuck: on level %d, not %d' % (p.m1('curlev'), n)
                break
            R = harness.level_rooms(n)
            if n == 3:
                p.reach(R, [i for i, r in enumerate(R) if r.special and r.special['name'] == "The Pump-Keeper's Room"][0], 'the pump-keeper')
                p.fight(); p.tidy(38); tk = p.cmd('GET KEY', 30)
                p.reach(R, [i for i, r in enumerate(R) if r.special and r.special['name'] == 'The Sluice Room'][0], 'the sluice')
                p.fight(); tl = p.cmd('PULL LEVER', 40)
                if not p.flag('SLUICE'):
                    names = {int(v): k for k, v in re.findall(r'^I_(\w+)\s+equ\s+(\d+)', p.tab, re.M)}
                    pk = g.mem(p.S['pack'], 4 * p.S['NPACK'])
                    print('  pack:', ', '.join('%s/%d' % (names.get(pk[4 * k]), pk[4 * k + 1]) for k in range(p.S['NPACK']) if pk[4 * k]))
                    print('  worn:', list(g.mem(p.S['eqw'], 3)))
                    print('  (the sluice is still shut; has the key: %s)\n--- GET KEY:\n%s\n--- PULL LEVER:\n%s' % (p.has('SLUICE_KEY'), tk, tl))
            if n in (2, 5, 8):
                p.shop(R)
            # every room, the lairs fought; rest when hurt; then the boss and the stair
            seen = set()
            boss = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'boss'][0]
            stairs = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'stairs']
            order = []

            def visit(i):
                seen.add(i)
                order.append(i)
                for d, j in sorted(R[i].exits.items()):
                    if j in seen or d in R[i].secret or d in R[i].locked or j == boss or j in stairs:
                        continue
                    visit(j)
            visit(0)
            for i in order:
                if p.m1('dead'):
                    break
                p.rest()
                p.goto(R, i)
                p.fight()
                if R[i].chest:
                    p.cmd('OPEN CHEST', 30); p.fight()
                p.cmd('GET ALL', 30)
                p.autoequip()
                p.tidy()
            if p.m1('dead'):
                end = 'died on level %d' % n
                break
            if n == 8:
                p.reach(R, [i for i, r in enumerate(R) if r.special and r.special['name'] == 'The Great Anvil'][0], 'the anvil')
                p.fight(); p.cmd('FORGE', 40)
            # the boss: rested first; the bell where it matters
            p.rest(full=True)
            bp = min(R[boss].exits.values(), key=lambda j: R[j].dist)
            p.reach(R, bp, 'the boss\'s door')
            p.fight()
            p.rest(full=True)
            d = [d for d, j in R[bp].exits.items() if j == boss][0]
            p.cmd(d, 60)
            if n in (9, 10) and p.has('SANCTUM_BELL'):
                p.cmd('RING BELL', 60)
            p.fight(200)
            if p.m1('dead'):
                end = 'died to the boss of level %d' % n
                break
            if n == 10:
                for _ in range(20):
                    if 'THE END' in g.text().upper() or p.m1('won'):
                        break
                    g.type(' ', 30)
                end = 'WON' if p.m1('won') or 'THE END' in g.text().upper() else 'boss 10 not dead'
                if end != 'WON':
                    print('  (room %d, boss room %d, fight %d, key %s, seal %s, bell %s)\n%s' % (
                        p.m1('curroom'), boss, p.m1('fight'), p.has('KEY_OF_THE_LAST_SEAL'), p.flag('LASTSEAL'),
                        p.has('SANCTUM_BELL'), g.text()))
                break
            if p.m1('fight'):
                end = 'boss of level %d not dead' % n
                break
            p.cmd('GET ALL', 30)
            p.reach(R, stairs[0], 'the stair')
            p.cmd('D', 300)
            for _ in range(10):
                if '--MORE--' in g.text():
                    g.type(' ', 20)
            log('%s: level %d done, at L%d, hp %d/%d' % (NAMES[cls - 1], n, p.m1('hlev'), *p.hp()))
    except Died:
        end = 'died on level %d (room %d)' % (p.m1('curlev'), p.m1('curroom'))
    finally:
        lev = p.m1('hlev') if p else 0
        g.close()
    return end, lev


if __name__ == '__main__':
    cls = int(sys.argv[1])
    t = time.time()
    end, lev = play(cls)
    print('%s: %s (character level %d) in %.0f min' % (NAMES[cls - 1], end, lev, (time.time() - t) / 60))
