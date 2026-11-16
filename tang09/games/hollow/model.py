"""model.py -- THE HOLLOW KING's mechanics, step by step, as the engine does them.

This is the specification of combat.asm, magic.asm and items.asm: the same
rolls in the same order, the same formulas.  sim.py plays whole games with it.
"""
import random
from rules import *

ARMOR_KINDS = {i['name']: i for i in ITEMS}


class Item:
    """an item as the engine holds one: base (index into ITEMS, or a gem/art),
    enchantment (-0..+3), ego, charges"""
    __slots__ = ('base', 'ench', 'ego', 'charges', 'gem', 'art', 'quest')

    def __init__(self, base=None, ench=0, ego=0, charges=0, gem=None, art=None, quest=None):
        self.base, self.ench, self.ego, self.charges = base, ench, ego, charges
        self.gem, self.art, self.quest = gem, art, quest

    @property
    def d(self):
        return ITEMS[self.base] if self.base is not None else None

    def value(self):
        if self.gem is not None:
            return GEMS[self.gem][1]
        if self.art is not None:
            return ARTS[self.art][1]
        if self.d is None:
            return 0
        v = self.d['val']
        if self.ench:
            v += [0, 300, 1200, 3000][self.ench]
        if self.ego:
            v += 1000
        return v

    def name(self):
        if self.gem is not None:
            return GEMS[self.gem][0]
        if self.art is not None:
            return ARTS[self.art][0]
        d = self.d
        s = d['name']
        if d['ic'] == IC_WEAPON and self.ego:
            s = EGO_W[self.ego] + ' ' + s
        if d['ic'] in (IC_ARMOR, IC_SHIELD) and self.ego:
            s = s + ' ' + EGO_A[self.ego]
        if self.ench:
            s = '+%d %s' % (self.ench, s)
        if self.charges:
            s += ' (%d)' % self.charges
        return s


def item_named(name, **k):
    for n, d in enumerate(ITEMS):
        if d['name'] == name:
            return Item(n, **k)
    raise KeyError(name)


def usable(cl, it):
    """may class cl use (wield, wear) item it"""
    d = it.d
    if d is None:
        return False
    c = CLASSES[cl]
    if d['ic'] == IC_WEAPON:
        return bool(d['wk'] & c['weap'])
    if d['ic'] == IC_ARMOR:
        return d['kind'] <= c['armor']
    if d['ic'] == IC_SHIELD:
        return c['shield']
    return True


STARTING_KIT = {
    CL_FIGHTER: ['LONGSWORD', 'CHAIN SHIRT', 'SHIELD', 'POTION OF HEALING', 'POTION OF HEALING'],
    CL_PALADIN: ['LONGSWORD', 'CHAIN SHIRT', 'SHIELD', 'POTION OF HEALING', 'HOLY WATER'],
    CL_RANGER: ['SHORT BOW', 'SHORT SWORD', 'LEATHER ARMOR', 'POTION OF HEALING', 'POTION OF HEALING'],
    CL_CLERIC: ['MACE', 'CHAIN SHIRT', 'SHIELD', 'POTION OF HEALING', 'HOLY WATER', 'HOLY WATER'],
    CL_THIEF: ['SHORT SWORD', 'DAGGER', 'STUDDED LEATHER', 'POTION OF HEALING', 'POTION OF HEALING',
               'POTION OF HEALING'],
    CL_MAGE: ['QUARTERSTAFF', 'ROBE', 'POTION OF HEALING', 'POTION OF HEALING', 'POTION OF HEALING',
              'WAND OF MISSILES'],
}
START_RATIONS = 6
START_HP_BONUS = 6


class Hero:
    def __init__(self, cl, rng, stats=None):
        self.cl, self.rng = cl, rng
        if stats is None:
            rolls = sorted((sum(sorted(rng.randint(1, 6) for _ in range(4))[1:]) for _ in range(5)),
                           reverse=True)
            stats = [0] * 5
            for v, s in zip(rolls, CLASSES[cl]['prime']):
                stats[STATS.index(s)] = v
        self.stats = stats
        self.weapon = self.armor = self.shield = self.ring = self.amulet = None
        self.fightfx = {}
        self.lev, self.xp = 1, 0
        self.mhp = CLASSES[cl]['hd'] + mod(self.st('CON')) + START_HP_BONUS
        self.hp = self.mhp
        self.drain = 0
        self.gold = 20 + rng.randint(1, 20)
        self.rations = START_RATIONS
        self.inv = []
        self.weapon = self.armor = self.shield = self.ring = self.amulet = None
        for n in STARTING_KIT[cl]:
            it = item_named(n)
            if it.d['ic'] == IC_WAND:
                it.charges = 5
            self.inv.append(it)
        self.autoequip()
        self.sp = self.spmax()
        self.reset_rest()
        self.fightfx = {}

    # ---- the numbers on the sheet
    def st(self, s):
        v = self.stats[STATS.index(s)]
        if s == 'STR' and self.ring and self.ring.d['eff'] == 'str':
            v += 2
        if s == 'CON' and self.amulet and self.amulet.d['eff'] == 'health':
            v += 2
        if s == 'WIS' and self.amulet and self.amulet.d['eff'] == 'insight':
            v += 2
        return v

    def spmax(self):
        v = sp_max(self.cl, self.lev, [self.st(s) for s in STATS])
        if v and self.ring and self.ring.d['eff'] == 'wiz':
            v += 4
        return v

    def maxhp(self):
        return self.mhp - self.drain

    def ac(self, vs=None):
        a = 10
        dexcap = 9
        if self.armor:
            a += self.armor.d['ac'] + self.armor.ench
            dexcap = self.armor.d['dexcap']
        if self.shield:
            a += self.shield.d['ac'] + self.shield.ench
        a += min(mod(self.st('DEX')), dexcap)
        if self.ring and self.ring.d['eff'] == 'prot':
            a += max(1, self.ring.ench)
        if self.amulet and self.amulet.d['eff'] == 'ward' and vs is not None and \
                vs['flags'] & (MF_UNDEAD | MF_DEMON):
            a += 2
        if self.cl == CL_THIEF:
            a += 1 + self.lev // 3
        a += self.fightfx.get('ac', 0)
        return a

    def attacks(self):
        n = 1
        if self.cl == CL_FIGHTER and self.lev >= 7:
            n = 2
        if self.cl == CL_RANGER and self.weapon and self.weapon.d['missile'] and self.weapon.d['wk'] & WK_BOW:
            n = 2
        if self.cl == CL_PALADIN and self.lev >= 7:
            n = 2
        if self.cl == CL_THIEF and self.lev >= 5 and self.weapon and self.weapon.d['wk'] & WK_LIGHT:
            n = 2
        if self.fightfx.get('haste'):
            n += 1
        return n

    def tohit(self):
        w = self.weapon.d if self.weapon else None
        if w and w['missile']:
            m = mod(self.st('DEX'))
        elif w and w['wk'] & WK_LIGHT:
            m = max(mod(self.st('STR')), mod(self.st('DEX')))
        else:
            m = mod(self.st('STR'))
        return bab(self.cl, self.lev) + m + (self.weapon.ench if self.weapon else 0) + \
            self.fightfx.get('hit', 0)

    def reset_rest(self):
        self.rally = self.layhands = 1
        self.smite = 2

    # ---- equipment
    def score(self, it):
        d = it.d
        if d['ic'] == IC_WEAPON:
            # expected damage a round with it, as this class
            n, s, p = d['dmg']
            v = n * (s + 1) / 2 + p + it.ench + (2 if it.ego else 0)
            if d['missile']:
                v += mod(self.st('DEX'))
            elif d['wk'] & WK_LIGHT:
                v += max(mod(self.st('STR')), mod(self.st('DEX')))
            else:
                v += mod(self.st('STR'))
            n_at = 1
            if self.cl == CL_FIGHTER and self.lev >= 7:
                n_at = 2
            if self.cl == CL_PALADIN and self.lev >= 7:
                n_at = 2
            if self.cl == CL_RANGER and d['wk'] & WK_BOW:
                n_at = 2
                v += self.lev // 3
            if self.cl == CL_THIEF and d['wk'] & WK_LIGHT:
                v += self.lev // 2
                if self.lev >= 5:
                    n_at = 2
            return v * n_at + it.ench * 0.6
        if d['ic'] in (IC_ARMOR, IC_SHIELD):
            return d['ac'] + it.ench + (min(mod(self.st('DEX')), d['dexcap']) if d['ic'] == IC_ARMOR else 0)
        return 0

    def autoequip(self):
        for slot, ic in (('weapon', IC_WEAPON), ('armor', IC_ARMOR), ('shield', IC_SHIELD)):
            best = getattr(self, slot)
            for it in self.inv:
                if it.d and it.d['ic'] == ic and usable(self.cl, it):
                    if best is None or self.score(it) > self.score(best):
                        best = it
            setattr(self, slot, best)
        if self.weapon and self.weapon.d['two']:
            self.shield = None
        for slot, ic in (('ring', IC_RING), ('amulet', IC_AMULET)):
            if getattr(self, slot) is None:
                for it in self.inv:
                    if it.d and it.d['ic'] == ic:
                        setattr(self, slot, it)
                        break

    def gain_xp(self, x):
        self.xp += x
        while self.lev < MAXLEV and self.xp >= XP_TABLE[self.lev]:
            self.lev += 1
            hd = CLASSES[self.cl]['hd']
            self.mhp += max(1, hd // 2 + 1 + mod(self.st('CON')))      # (the die's average, rounded up)
            self.drain = 0
            self.hp = self.maxhp()
            self.sp = self.spmax()
            self.weapon = None
            self.autoequip()

    def heal(self, n):
        self.hp = min(self.maxhp(), self.hp + n)

    def save(self, stat, tier):
        return self.rng.randint(1, 20) + self.lev // 2 + mod(self.st(stat)) >= 10 + tier

    def spells(self):
        return [s for s in SPELLS if self.cl in s['who'] and self.lev >= s['who'][self.cl]]


# --- the loot -------------------------------------------------------------------------
TC_CHANCE = [0, 20, 35, 50, 65, 80, 100]


def gen_item(tier, hero, rng, kind=None):
    """one random item for dungeon tier"""
    if kind is None:
        r = rng.randint(1, 100)
        kind = ('potion' if r <= 28 else 'scroll' if r <= 40 else 'ration' if r <= 54 else
                'gem' if r <= 70 else 'art' if r <= 76 else 'weapon' if r <= 86 else
                'armor' if r <= 93 else 'jewel' if r <= 97 else 'wand')
    if kind == 'ration':
        return 'ration'
    if kind in ('gem', 'art'):
        tab = GEMS if kind == 'gem' else ARTS
        top = min(len(tab), 3 + tier * len(tab) // 10)
        lo = max(0, top - 6)
        n = rng.randint(lo, top - 1)
        return Item(gem=n) if kind == 'gem' else Item(art=n)
    ics = {'potion': [IC_POTION], 'scroll': [IC_SCROLL], 'weapon': [IC_WEAPON],
           'armor': [IC_ARMOR, IC_SHIELD], 'jewel': [IC_RING, IC_AMULET], 'wand': [IC_WAND]}[kind]
    cand = [n for n, d in enumerate(ITEMS) if d['ic'] in ics and d['tier'] <= tier and d['name'] != 'ROBE']
    if kind in ('weapon', 'armor') and rng.randint(1, 4) != 1:
        good = [n for n in cand if usable(hero.cl, Item(n))]
        if good:
            cand = good
    if not cand:
        return None
    n = rng.choice(cand)
    it = Item(n)
    d = it.d
    if d['ic'] in (IC_WEAPON, IC_ARMOR, IC_SHIELD, IC_RING):
        r = rng.randint(1, 100)
        if tier <= 2:
            it.ench = 1 if r <= 30 else 0
        elif tier <= 5:
            it.ench = 2 if r <= 25 else 1 if r <= 75 else 0
        elif tier <= 8:
            it.ench = 3 if r <= 20 else 2 if r <= 60 else 1
        else:
            it.ench = 3 if r <= 50 else 2
        if d['ic'] == IC_RING and d['eff'] == 'prot':
            it.ench = max(1, it.ench)
        if d['ic'] == IC_WEAPON and rng.randint(1, 100) <= tier * 5:
            it.ego = rng.randint(1, len(EGO_W) - 1)
        if d['ic'] == IC_ARMOR and rng.randint(1, 100) <= tier * 3:
            it.ego = rng.randint(1, len(EGO_A) - 1)
    if d['ic'] == IC_WAND:
        lo, hi = d['charges']
        it.charges = rng.randint(lo, hi)
    return it


def loot(tc, tier, hero, rng, log=None):
    """what a dead monster (or a chest of class tc) leaves"""
    if rng.randint(1, 100) > TC_CHANCE[tc]:
        return
    g = rng.randint(1, 10 * tier) + 5 * tier
    if tc == 6:
        g = 50 * tier + rng.randint(1, 100 * tier)
    if hero.cl == CL_THIEF:
        g += g // 4
    hero.gold += g
    n = 1 if tc < 4 else 2 if tc < 6 else 3
    for k in range(n):
        if k > 0 and rng.randint(1, 2) == 1 and tc < 6:
            continue
        if tc == 6 and k == 0:
            it = gen_item(tier, hero, rng, rng.choice(['weapon', 'armor', 'jewel']))
        else:
            it = gen_item(tier, hero, rng)
        if it == 'ration':
            hero.rations += 1
        elif it is not None:
            hero.inv.append(it)
    hero.autoequip()
