#!/usr/bin/env python3
"""sim.py -- play THE HOLLOW KING many times with each class, and count the wins.

    python3 sim.py [games-per-class]

The fights are combat.asm's, step by step (model.py has the arithmetic); the
dungeon is the real one's numbers: each level's lairs, wandering monsters,
chests and vault, its boss, the merchants on 2, 5 and 8, rests that use a
ration.  The player is a plain, sensible one: heals when hurt, casts what its
class is good at, rests when low, sells loot and buys potions.  A real player,
who can save and flee and plan, does better; what this measures is whether
any class is far ahead of or behind the others.
"""
import random
import sys
from rules import *
from model import *

LAIRS, WANDER, CHESTS = 11, 7, 3
REST_FIGHT = 20                  # % chance a rest is interrupted (+2 a tier)
SHOP_TIERS = (2, 5, 8)


class Foe:
    def __init__(self, m, rng, hero=None):
        self.m = m
        self.hp = monster_hp(m, rng)
        self.maxhp = self.hp
        self.ac, self.atk, self.dmg, self.n = m['ac'], m['atk'], m['dmg'], m['n']
        if m['mirror']:                  # your reflection: you
            self.hp = self.maxhp = hero.maxhp() * 3 // 4
            self.ac = hero.ac()
            self.atk = hero.tohit() - 2
            w = hero.weapon.d['dmg'] if hero.weapon else (1, 3, 0)
            self.dmg = (w[0], w[1], w[2] + (hero.weapon.ench if hero.weapon else 0) + mod(hero.st('STR')))
            self.n = hero.attacks()
        self.asleep = self.held = 0


def monsters_of(tier, boss=False):
    return [m for m in MONSTERS if m['tier'] == tier and bool(m['boss']) == boss and not m['mirror']]


class Dead(Exception):
    pass


def player_attack(h, f, rng, first=False, surprised=False):
    w = h.weapon
    roll_ = rng.randint(1, 20)
    if f.asleep or f.held:
        hit, crit = True, False
    else:
        hit = roll_ == 20 or (roll_ != 1 and roll_ + h.tohit() >= f.ac)
        crit = roll_ == 20
    if not hit:
        return 0
    if w:
        n, s, p = w.d['dmg']
        dmg = sum(rng.randint(1, s) for _ in range(n * (2 if crit else 1))) + p + w.ench
        if w.d['missile']:
            dmg += mod(h.st('DEX'))
        elif w.d['wk'] & WK_LIGHT:
            dmg += max(mod(h.st('STR')), mod(h.st('DEX')))
        else:
            dmg += mod(h.st('STR'))
    else:
        dmg = rng.randint(1, 3) + mod(h.st('STR'))
    if h.cl == CL_FIGHTER:
        dmg += h.lev // 5
    if h.cl == CL_THIEF and w and w.d['wk'] & WK_LIGHT:
        dmg += h.lev // 2
    if h.cl == CL_RANGER and f.m['flags'] & (MF_BEAST | MF_GIANT):
        dmg += 2
    if h.cl == CL_RANGER and w and w.d['missile']:
        dmg += h.lev // 3
    dmg += h.fightfx.get('dmg', 0)
    if w and w.ego:
        e = EGO_W[w.ego]
        if e == 'FLAMING' and not f.m['flags'] & MF_FIRE:
            dmg += rng.randint(1, 6)
        elif e == 'FROST':
            dmg += rng.randint(1, 6)
        elif e == 'HOLY' and f.m['flags'] & (MF_UNDEAD | MF_DEMON):
            dmg += rng.randint(1, 6) + rng.randint(1, 6)
        elif e == 'VENOM' and not f.m['flags'] & MF_UNDEAD:
            dmg += rng.randint(1, 4)
    if first and surprised:
        dmg *= 2 + h.lev // 3
    if h.fightfx.get('smite'):
        h.fightfx['smite'] = 0
        dmg += h.lev * (2 if f.m['flags'] & (MF_UNDEAD | MF_DEMON) else 1)
    if f.m['flags'] & MF_GHOST and not (w and (w.ench or w.ego)):
        dmg //= 2
    dmg = max(1, dmg)
    if w and w.ego and EGO_W[w.ego] == 'VAMPIRIC':
        h.heal(dmg // 3)
    f.asleep = 0
    return dmg


def spell_damage(h, f, dmg, rng, fire=False, holy=False):
    if fire and f.m['flags'] & MF_FIRE:
        return 0
    if holy and f.m['flags'] & (MF_UNDEAD | MF_DEMON):
        dmg *= 2
    if not f.m['boss'] and rng.randint(1, 4) == 1:
        dmg //= 2                      # it dodged some
    return dmg


def fight(h, foes, rng, st):
    """True: won; False: fled; raises Dead"""
    h.fightfx = {}
    surprised = h.cl == CL_THIEF and rng.randint(1, 100) <= min(80, 50 + 3 * h.lev)
    if h.cl == CL_RANGER and rng.randint(1, 100) <= 25:
        surprised = False
    rnd = 0
    lost_turn = False
    while True:
        alive = [f for f in foes if f.hp > 0]
        if not alive:
            h.fightfx = {}
            return True
        tgt = alive[0]
        boss = any(f.m['boss'] for f in alive)
        acted = False
        if lost_turn:
            lost_turn = False
            acted = True
        # --- heal when low
        if not acted and h.hp < h.maxhp() * 0.4:
            spells = {s['name']: s for s in h.spells()}
            if 'HEAL' in spells and h.sp >= 4:
                h.sp -= 4; h.heal(sum(rng.randint(1, 8) for _ in range(4)) + h.lev); h.drain = 0; acted = True
            elif 'CURE' in spells and h.sp >= 1:
                h.sp -= 1; h.heal(rng.randint(1, 8) + h.lev); acted = True
            elif h.cl == CL_PALADIN and h.layhands:
                h.layhands = 0; h.heal(3 * h.lev + 4); acted = True
            elif h.cl == CL_FIGHTER and h.rally:
                h.rally = 0; h.heal(rng.randint(1, 10) + h.lev); acted = True
            else:
                for nm, amt in (('POTION OF GREATER HEALING', (6, 8, 10)), ('POTION OF HEALING', (2, 8, 4))):
                    p = [i for i in h.inv if i.d and i.d['name'] == nm]
                    if p:
                        h.inv.remove(p[0]); h.heal(roll(amt, rng)); acted = True; st['potions'] += 1
                        break
            if not acted and not boss and h.hp < h.maxhp() * 0.2:
                if h.cl == CL_THIEF or rng.randint(1, 100) <= 50 + 5 * mod(h.st('DEX')):
                    h.fightfx = {}
                    st['fled'] += 1
                    return False
        # --- buffs at the start of a hard fight
        if not acted and rnd == 0 and (boss or len(alive) >= 2):
            spells = {s['name']: s for s in h.spells()}
            for nm, fx in (('BLESS', ('hit', 2)), ('SHIELD', ('ac', 6)), ('BARKSKIN', ('ac', 3)),
                           ('HASTE', ('haste', 1))):
                if nm in spells and h.sp >= spells[nm]['cost'] and (boss or nm == 'SHIELD'):
                    h.sp -= spells[nm]['cost']; h.fightfx[fx[0]] = h.fightfx.get(fx[0], 0) + fx[1]
                    acted = True
                    break
            if not acted and boss:
                for nm, fx in (('POTION OF SPEED', ('haste', 1)), ('POTION OF STRENGTH', ('dmg', 2)),
                               ('POTION OF HEROISM', ('hit', 2)), ('SCROLL OF PROTECTION', ('ac', 3))):
                    p = [i for i in h.inv if i.d and i.d['name'] == nm]
                    if p:
                        h.inv.remove(p[0]); h.fightfx[fx[0]] = h.fightfx.get(fx[0], 0) + fx[1]
                        if nm == 'POTION OF STRENGTH':
                            h.fightfx['hit'] = h.fightfx.get('hit', 0) + 2
                        acted = True
                        break
        # --- attack magic
        if not acted:
            spells = {s['name']: s for s in h.spells()}
            und = [f for f in alive if f.m['flags'] & MF_UNDEAD and not f.m['boss']]
            if 'FIREBALL' in spells and h.sp >= 4 and len(alive) >= 2 and \
                    not all(f.m['flags'] & MF_FIRE for f in alive):
                h.sp -= 4
                for f in alive:
                    f.hp -= spell_damage(h, f, sum(rng.randint(1, 6) for _ in range(min(h.lev, 10))), rng, fire=True)
                acted = True
            elif 'FLAMESTRIKE' in spells and h.sp >= 5 and (len(alive) >= 2 or boss):
                h.sp -= 5
                for f in alive:
                    f.hp -= spell_damage(h, f, sum(rng.randint(1, 6) for _ in range(min(h.lev, 12))), rng)
                acted = True
            elif 'VOLLEY' in spells and h.sp >= 3 and len(alive) >= 2:
                h.sp -= 3
                for f in alive:
                    f.hp -= spell_damage(h, f, rng.randint(1, 6) + rng.randint(1, 6) + h.lev, rng)
                acted = True
            elif h.cl == CL_CLERIC and und and h.sp >= 2 and any(f.m['hd'] <= h.lev + 3 for f in und):
                h.sp -= 2
                for f in und:
                    if f.m['hd'] <= h.lev:
                        f.hp = 0
                    elif f.m['hd'] <= h.lev + 3:
                        f.hp = -999          # fled: no reward
                acted = True
            elif 'DISINTEGRATE' in spells and h.sp >= 8 and boss:
                h.sp -= 8
                tgt.hp -= spell_damage(h, tgt, sum(rng.randint(1, 6) for _ in range(10)) + h.lev, rng)
                acted = True
            elif 'LIGHTNING' in spells and h.sp >= 5 and (boss or tgt.hp > 25):
                h.sp -= 5
                tgt.hp -= spell_damage(h, tgt, sum(rng.randint(1, 10) for _ in range(min(h.lev, 12))), rng)
                acted = True
            elif 'SMITE' in spells and h.sp >= 2 and h.cl in (CL_CLERIC, CL_PALADIN) and \
                    (h.cl == CL_CLERIC or boss or tgt.m['flags'] & (MF_UNDEAD | MF_DEMON)) and \
                    h.sp > h.spmax() // 3:
                h.sp -= 2
                tgt.hp -= spell_damage(h, tgt, rng.randint(1, 8) + h.lev, rng, holy=True)
                acted = True
            elif 'SLEEP' in spells and h.sp >= 2 and len(alive) >= 2 and h.lev <= 6 and \
                    any(f.m['hd'] <= h.lev + 1 and not f.asleep and
                        not f.m['flags'] & (MF_UNDEAD | MF_MINDLESS | MF_BOSS) for f in alive):
                h.sp -= 2
                budget = rng.randint(1, 4) + rng.randint(1, 4) + h.lev
                for f in alive:
                    if f.m['hd'] <= h.lev + 1 and not f.m['flags'] & (MF_UNDEAD | MF_MINDLESS | MF_BOSS) \
                            and f.m['hd'] <= budget:
                        budget -= f.m['hd']; f.asleep = 1
                acted = True
            elif 'MISSILE' in spells and h.sp >= 1 and h.cl == CL_MAGE:
                h.sp -= 1
                k = min(8, 2 + h.lev // 2)
                tgt.hp -= sum(rng.randint(1, 4) + 1 for _ in range(k))
                acted = True
            elif 'HOLD' in spells and h.sp >= 2 and boss is False and tgt.hp > 20 and \
                    not tgt.m['flags'] & MF_MINDLESS and h.cl == CL_CLERIC:
                h.sp -= 2
                if rng.randint(1, 20) + tgt.m['hd'] < 10 + h.lev:
                    tgt.held = rng.randint(1, 4)
                acted = True
        # --- wands and scrolls
        if not acted:
            for nm in ('WAND OF LIGHTNING', 'WAND OF FROST', 'WAND OF MISSILES'):
                ws = [i for i in h.inv if i.d and i.d['name'] == nm and i.charges > 0]
                if ws and (h.cl == CL_MAGE or boss or tgt.hp > 15):
                    ws[0].charges -= 1
                    if nm == 'WAND OF LIGHTNING':
                        for f in alive:
                            f.hp -= spell_damage(h, f, sum(rng.randint(1, 6) for _ in range(4)), rng)
                    elif nm == 'WAND OF FROST':
                        tgt.hp -= spell_damage(h, tgt, sum(rng.randint(1, 8) for _ in range(5)), rng)
                    else:
                        tgt.hp -= sum(rng.randint(1, 4) for _ in range(3)) + 3
                    acted = True
                    break
        if not acted and (boss or len(alive) >= 3):
            for nm in ('SCROLL OF FIREBALL', 'SCROLL OF LIGHTNING', 'HOLY WATER'):
                ss = [i for i in h.inv if i.d and i.d['name'] == nm]
                if not ss:
                    continue
                if nm == 'HOLY WATER' and not tgt.m['flags'] & (MF_UNDEAD | MF_DEMON):
                    continue
                h.inv.remove(ss[0])
                if nm == 'SCROLL OF FIREBALL':
                    for f in alive:
                        f.hp -= spell_damage(h, f, sum(rng.randint(1, 6) for _ in range(6)), rng, fire=True)
                elif nm == 'SCROLL OF LIGHTNING':
                    tgt.hp -= spell_damage(h, tgt, sum(rng.randint(1, 6) for _ in range(8)), rng)
                else:
                    tgt.hp -= rng.randint(1, 6) + rng.randint(1, 6) + 2
                acted = True
                break
        # --- weapons
        if not acted:
            if h.cl == CL_PALADIN and h.smite and (boss or tgt.m['flags'] & (MF_UNDEAD | MF_DEMON)):
                h.smite -= 1
                h.fightfx['smite'] = 1
            for k in range(h.attacks()):
                alive = [f for f in foes if f.hp > 0]
                if not alive:
                    break
                f = alive[0]
                d = player_attack(h, f, rng, first=(rnd == 0 and k == 0), surprised=surprised)
                f.hp -= d
                if f.m['sa'] == SA_REGEN:
                    pass
        # --- the dead and their loot
        for f in foes:
            if f.hp <= 0 and f.hp != -999 and not getattr(f, 'counted', False):
                f.counted = True
                h.gain_xp(f.m['xp'])
                loot(f.m['tc'], st['tier'], h, rng)
        alive = [f for f in foes if f.hp > 0]
        if not alive:
            h.fightfx = {}
            return True
        # --- their turn
        for f in alive:
            m = f.m
            if m['sa'] == SA_REGEN:
                f.hp = min(f.maxhp, f.hp + 3)
            if f.asleep:
                continue
            if f.held:
                f.held -= 1
                continue
            if m['sa'] == SA_BREATH and rnd % 3 == 0:
                d = sum(rng.randint(1, 6) for _ in range(max(1, m['hd'] // 2)))
                if h.save('DEX', m['tier']):
                    d = 0 if h.cl == CL_THIEF else d // 2
                elif h.cl == CL_THIEF:
                    d //= 2
                if m['flags'] & MF_FIRE and (h.fightfx.get('fire') or (h.ring and h.ring.d['eff'] == 'firew')):
                    d //= 2
                h.hp -= d
                continue
            if m['sa'] == SA_SPELL and rnd % 2 == 1:
                d = sum(rng.randint(1, 6) for _ in range(1 + m['hd'] // 4))
                if h.save('WIS', m['tier']):
                    d //= 2
                h.hp -= d
                continue
            special = False
            for a in range(f.n):
                r = rng.randint(1, 20)
                if r == 20 or (r != 1 and r + f.atk >= h.ac(m)):
                    n, s, p = f.dmg
                    d = sum(rng.randint(1, s) for _ in range(n * (2 if r == 20 else 1))) + p
                    h.hp -= max(1, d)
                    if not special and m['sa'] in (SA_POISON, SA_PARALYZE, SA_DRAIN, SA_STEAL):
                        special = True
                        if m['sa'] == SA_POISON and not h.save('CON', m['tier']):
                            h.hp -= sum(rng.randint(1, 4) for _ in range(1 + m['tier'] // 3))
                        elif m['sa'] == SA_PARALYZE and not (h.cl == CL_PALADIN and h.lev >= 3) \
                                and not h.fightfx.get('freed') and not h.save('WIS', m['tier']):
                            lost_turn = True
                            h.fightfx['freed'] = 1      # (not twice in a fight)
                        elif m['sa'] == SA_DRAIN and not (h.amulet and h.amulet.d['eff'] == 'ward') \
                                and not h.save('WIS', m['tier']):
                            h.drain += rng.randint(1, 4)
                            h.hp = min(h.hp, h.maxhp())
                        elif m['sa'] == SA_STEAL:
                            h.gold -= min(h.gold, rng.randint(1, 20) * m['tier'])
        if h.ring and h.ring.d['eff'] == 'regen':
            h.heal(1)
        if h.hp <= 0:
            raise Dead()
        rnd += 1


def group(m, rng, wandering=False):
    lo, hi = m['group']
    if wandering:
        hi = max(lo, hi - 1)
    return rng.randint(lo, hi)


def rest(h, rng, st):
    if rng.randint(1, 100) <= REST_FIGHT + 2 * st['tier']:
        m = rng.choice(monsters_of(st['tier']))
        fight(h, [Foe(m, rng) for _ in range(group(m, rng, True))], rng, st)
    h.hp = h.maxhp()
    h.sp = h.spmax()
    h.reset_rest()
    st['rests'] += 1
    return True


def shop(h, tier):
    keep = []
    for it in h.inv:
        if it.gem is not None or it.art is not None:
            h.gold += it.value()
        elif it.d and it.d['ic'] in (IC_WEAPON, IC_ARMOR, IC_SHIELD) and it not in (h.weapon, h.armor, h.shield) \
                and not (h.cl == CL_RANGER and it.d['ic'] == IC_WEAPON):
            h.gold += it.value() // 2
        else:
            keep.append(it)
    h.inv = keep
    if h.drain and h.gold >= 250:
        h.gold -= 250; h.drain = 0
    buy = [('POTION OF GREATER HEALING', 200)] if tier >= 5 else []
    buy += [('POTION OF HEALING', 50)]
    for nm, cost in buy:
        while h.gold >= cost and sum(1 for i in h.inv if i.d and i.d['name'] == nm) < (4 if cost < 100 else 3):
            h.gold -= cost; h.inv.append(item_named(nm))


def play(cl, rng):
    h = Hero(cl, rng)
    st = dict(tier=1, potions=0, rests=0, fled=0)
    try:
        for tier in range(1, 11):
            st['tier'] = tier
            ev = ['lair'] * LAIRS + ['wander'] * WANDER + ['chest'] * CHESTS
            rng.shuffle(ev)
            for k, e in enumerate(ev):
                if tier in SHOP_TIERS and k == len(ev) // 2:
                    shop(h, tier)
                if h.hp < h.maxhp() * 0.7 or (h.spmax() and h.sp < h.spmax() * 0.3):
                    rest(h, rng, st)
                if e == 'chest':
                    loot(4, tier, h, rng)
                    continue
                m = rng.choice(monsters_of(tier))
                fight(h, [Foe(m, rng) for _ in range(group(m, rng, e == 'wander'))], rng, st)
            # the level's fixed gifts (story rooms) and its vault
            if tier == 2:
                h.mhp += 5; h.hp += 5                  # Saint Aldric's tomb
            if tier == 4:
                h.inv.append(item_named('AMULET OF WARDING')); h.autoequip()   # Tamsin's locket
            if tier == 5 and h.weapon and h.weapon.ench < 3:
                h.weapon.ench += 1                     # Durgan's forge
            if tier in (3, 6, 9):
                loot(6, tier, h, rng)                  # the vault
            if tier == 9:                              # the mirror
                rest(h, rng, st)
                if not fight(h, [Foe(MONSTERS[-1], rng, h)], rng, st):
                    raise Dead()
            for _ in range(3):
                if h.hp < h.maxhp() or (h.spmax() and h.sp < h.spmax()):
                    rest(h, rng, st)
            boss = [m for m in monsters_of(tier, True)][0]
            foe = Foe(boss, rng)
            if tier == 10:                     # the bell rung: stunned a round, -3 armour
                foe.ac -= 3
                foe.held = 1
            if not fight(h, [foe], rng, st):
                raise Dead()
        return True, h, st
    except Dead:
        return False, h, st


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 400
    rng = random.Random(1)
    print('%-8s %6s  %s' % ('class', 'wins', 'deaths by level   (end level, potions, rests)'))
    for cl in range(6):
        wins, where, levs, pots, rests = 0, [0] * 11, 0, 0, 0
        for _ in range(n):
            won, h, st = play(cl, rng)
            wins += won
            if not won:
                where[st['tier']] += 1
            levs += h.lev
            pots += st['potions']
            rests += st['rests']
        print('%-8s %5.1f%%  %s   (L%.1f, %.0f, %.0f)' % (CLASSES[cl]['name'], 100.0 * wins / n,
                                                     ' '.join('%3d' % w for w in where[1:]),
                                                     levs / n, pots / n, rests / n))


if __name__ == '__main__':
    main()
