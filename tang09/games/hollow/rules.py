"""rules.py -- THE HOLLOW KING's rules, as data and as a model.

Everything the 6809 engine knows about classes, spells, monsters and items is
in the tables here; build.py turns them into the engine's tables (tables.asm)
and sim.py plays the game with them, thousands of times a class, to check that
every class can win and that none wins far more often than the rest.  The
functions below are the same arithmetic the engine does (combat.asm, magic.asm,
items.asm): change one, change the other.

Dice are (count, sides, plus).  Levels are the character's (1-12); tiers are
the dungeon's (1-10).
"""
import random

# --- the abilities --------------------------------------------------------------
STATS = ['STR', 'DEX', 'CON', 'INT', 'WIS']


def mod(v):
    """an ability's modifier: 10-11 none, 12-13 +1 ... 18 +4, 8-9 -1"""
    return (v - 10) // 2


# --- the classes -----------------------------------------------------------------
# hd: hit die; bab: attack bonus = level * num // den; prime: the order the
# rolled abilities are given out in (best first); armor: the heaviest armour
# kind (0 none, 1 light, 2 medium, 3 heavy); shield: may carry one;
# weap: the weapon kinds it may use (bits, see WK_); sp: its spell ability
# (None: no spells), full: a full caster (spells from level 1) or not (from
# level 3); school: the spells it draws on (bits of SPELLS' 'who').
WK_LIGHT, WK_BLADE, WK_BLUNT, WK_HEAVY, WK_BOW, WK_STAFF = 1, 2, 4, 8, 16, 32
CLASSES = [
    dict(name='FIGHTER', hd=10, bab=(1, 1), prime=['STR', 'CON', 'DEX', 'WIS', 'INT'],
         armor=3, shield=True, weap=63, sp=None,
         blurb='A soldier, trained in every weapon and armour. Fighters hit hardest and '
               'last longest, strike twice a round from 7th level, and can catch their '
               'second wind once between rests (RALLY).'),
    dict(name='PALADIN', hd=10, bab=(1, 1), prime=['STR', 'WIS', 'CON', 'DEX', 'INT'],
         armor=3, shield=True, weap=WK_LIGHT | WK_BLADE | WK_BLUNT | WK_HEAVY | WK_STAFF, sp='WIS',
         blurb='A holy warrior of Saint Aldric. Heavy armour and a blessed blade; twice '
               'between rests can SMITE evil, and once LAY hands on wounds; prayers '
               'from 3rd level. The dead fear a paladin.'),
    dict(name='RANGER', hd=10, bab=(1, 1), prime=['DEX', 'STR', 'CON', 'WIS', 'INT'],
         armor=2, shield=False, weap=63, sp='WIS',
         blurb='A hunter of the hills. With a bow a ranger shoots twice a round, '
               'strikes beasts and giants hard, moves quietly, and learns a few '
               'woodland prayers from 3rd level.'),
    dict(name='CLERIC', hd=8, bab=(3, 4), prime=['WIS', 'CON', 'STR', 'DEX', 'INT'],
         armor=2, shield=True, weap=WK_BLUNT | WK_STAFF | WK_LIGHT, sp='WIS',
         blurb='A priest of the abbey\'s order. Clerics heal, bless and smite with '
               'prayer, TURN the walking dead, and fight with mace and shield.'),
    dict(name='THIEF', hd=8, bab=(3, 4), prime=['DEX', 'CON', 'STR', 'INT', 'WIS'],
         armor=1, shield=False, weap=WK_LIGHT | WK_BLADE | WK_BOW, sp=None,
         blurb='A burglar and knife-fighter. Thieves strike first and deadly from the '
               'shadows, find the weak spot with every light blade, open locks, find '
               'traps and hidden doors, slip away from any fight, and squeeze more '
               'gold from every hoard.'),
    dict(name='MAGE', hd=6, bab=(1, 2), prime=['INT', 'CON', 'DEX', 'WIS', 'STR'],
         armor=0, shield=False, weap=WK_STAFF | WK_LIGHT, sp='INT',
         blurb='A scholar of the arcane. Frail and poorly armed, but with spells that '
               'grow from magic missiles to fireballs that burn whole packs of foes.'),
]
CL_FIGHTER, CL_PALADIN, CL_RANGER, CL_CLERIC, CL_THIEF, CL_MAGE = range(6)

# experience needed for each level (level n needs XP_TABLE[n-1])
XP_TABLE = [0, 70, 170, 600, 1300, 2300, 3700, 5800, 8800, 12800, 18500, 27000]
MAXLEV = 12


def bab(cl, lev):
    n, d = CLASSES[cl]['bab']
    return lev * n // d


def sp_max(cl, lev, stats):
    c = CLASSES[cl]
    if not c['sp']:
        return 0
    m = mod(stats[STATS.index(c['sp'])])
    if cl == CL_MAGE:
        return max(0, 6 + lev * 2 + m * 2)
    if cl == CL_CLERIC:
        return max(0, 2 + lev * 2 + m * 2)
    if lev < 3:
        return 0
    return max(0, lev - 1 + m)


# --- spells ------------------------------------------------------------------------
# who: the classes that may cast it, with the level each learns it at
# (class: level); cost: spell points; eff: what it does (magic.asm / sim.py)
SPELLS = [
    dict(name='MISSILE', who={CL_MAGE: 1}, cost=1, eff='missile',
         text='Two darts of blue force fly from your fingers, one more for each two '
              'levels you have, and never miss.'),
    dict(name='SLEEP', who={CL_MAGE: 1}, cost=2, eff='sleep',
         text='A drowsy charm on the weaker foes facing you. The dead and the '
              'mindless do not sleep.'),
    dict(name='SHIELD', who={CL_MAGE: 1}, cost=1, eff='shield',
         text='An unseen wall turns blows aside: +6 to your armour for this fight.'),
    dict(name='FIREBALL', who={CL_MAGE: 5}, cost=4, eff='fireball',
         text='A bead of fire bursts among your foes, burning each of them for a d6 '
              'a level.'),
    dict(name='HASTE', who={CL_MAGE: 6}, cost=4, eff='haste',
         text='Time slows for everyone but you: an extra blow each round of this fight.'),
    dict(name='LIGHTNING', who={CL_MAGE: 7}, cost=5, eff='lightning',
         text='A stroke of lightning at one foe: a d10 a level.'),
    dict(name='TELEPORT', who={CL_MAGE: 9}, cost=5, eff='teleport',
         text='You vanish, and stand again at the stair you came down by.'),
    dict(name='DISINTEGRATE', who={CL_MAGE: 11}, cost=8, eff='disint',
         text='A green ray that unmakes what it touches: 10d6 and a d6 a level.'),
    dict(name='CURE', who={CL_CLERIC: 1, CL_PALADIN: 3, CL_RANGER: 4}, cost=1, eff='cure',
         text='Healing light closes your wounds: a d8 and a point a level.'),
    dict(name='BLESS', who={CL_CLERIC: 1, CL_PALADIN: 3}, cost=1, eff='bless',
         text='Saint Aldric guides your hand: +2 to hit for this fight.'),
    dict(name='BARKSKIN', who={CL_RANGER: 3, CL_CLERIC: 4}, cost=2, eff='barkskin',
         text='Your skin grows hard as oak bark: +3 to your armour for this fight.'),
    dict(name='HOLD', who={CL_CLERIC: 3, CL_RANGER: 6}, cost=2, eff='hold',
         text='Binds one foe where it stands for a few rounds, unless it is too '
              'strong of will.'),
    dict(name='SMITE', who={CL_CLERIC: 1, CL_PALADIN: 5}, cost=2, eff='smite',
         text='Holy fire strikes one foe: a d8 and a point a level, twice that '
              'against the dead and the demons.'),
    dict(name='HEAL', who={CL_CLERIC: 6, CL_PALADIN: 10}, cost=4, eff='heal',
         text='Mends great wounds (4d8 and a point a level) and cures poison and '
              'the drain of the dead.'),
    dict(name='FLAMESTRIKE', who={CL_CLERIC: 8}, cost=5, eff='flamestrike',
         text='A pillar of holy fire on every foe before you: a d6 a level.'),
    dict(name='VOLLEY', who={CL_RANGER: 8}, cost=3, eff='volley',
         text='Arrows rain on every foe before you: two d6 and your level each.'),
]

# --- monsters ------------------------------------------------------------------------
# flags
MF_UNDEAD, MF_DEMON, MF_BEAST, MF_GIANT, MF_FIRE, MF_MINDLESS, MF_BOSS, MF_GHOST = (
    1, 2, 4, 8, 16, 32, 64, 128)
# special attacks (one each)
SA_NONE, SA_POISON, SA_PARALYZE, SA_DRAIN, SA_BREATH, SA_REGEN, SA_SPELL, SA_STEAL = range(8)

M = lambda **k: k                     # (just a dict)
MONSTERS = [
    # ---- tier 1: the abbey crypt
    M(name='GIANT RAT', tier=1, hd=1, hp=None, ac=11, atk=1, dmg=(1, 4, 0), n=1, flags=MF_BEAST,
      sa=SA_NONE, xp=8, tc=0, group=(1, 3),
      desc='A rat the size of a terrier, grey and scabbed, its yellow teeth bared.'),
    M(name='VAMPIRE BAT', tier=1, hd=1, ac=13, atk=2, dmg=(1, 4, 0), n=1, flags=MF_BEAST, sa=SA_NONE,
      xp=10, tc=0, group=(1, 2),
      desc='A leathery bat with a wingspan like a cloak, shrieking as it dives.'),
    M(name='SKELETON', tier=1, hd=1, ac=13, atk=2, dmg=(1, 6, 0), n=1, flags=MF_UNDEAD | MF_MINDLESS,
      sa=SA_NONE, xp=15, tc=1, group=(1, 2),
      desc='Old bones held together by nothing you can see, a rusted blade in its fist.'),
    M(name='ZOMBIE', tier=1, hd=2, ac=10, atk=2, dmg=(1, 8, 0), n=1, flags=MF_UNDEAD | MF_MINDLESS,
      sa=SA_NONE, xp=18, tc=1, group=(1, 2),
      desc='A monk of the abbey, three days dead, still in his robe, shambling toward you.'),
    M(name='CRYPT SPIDER', tier=1, hd=2, ac=13, atk=2, dmg=(1, 6, 0), n=1, flags=MF_BEAST,
      sa=SA_POISON, xp=25, tc=1, group=(1, 1),
      desc='A pale spider as big as a shield, dropping on a thread from the dark.'),
    M(name='GHOUL', tier=1, hd=2, ac=13, atk=2, dmg=(1, 4, 1), n=1, flags=MF_UNDEAD, sa=SA_PARALYZE,
      xp=35, tc=2, group=(1, 1),
      desc='A grey, hairless thing that was a man, with long black nails and a hungry grin.'),
    # ---- tier 2: the ossuary
    M(name='SKELETON WARRIOR', tier=2, hd=3, ac=15, atk=4, dmg=(1, 8, 0), n=1,
      flags=MF_UNDEAD | MF_MINDLESS, sa=SA_NONE, xp=40, tc=2, group=(1, 2),
      desc='A skeleton in the mail of the old abbey guard, shield and sword still ready.'),
    M(name='GIANT CENTIPEDE', tier=2, hd=2, ac=14, atk=4, dmg=(1, 6, 0), n=1, flags=MF_BEAST,
      sa=SA_POISON, xp=30, tc=0, group=(1, 2),
      desc='Two yards of red, clicking segments and a pair of dripping mandibles.'),
    M(name='SHADOW', tier=2, hd=3, ac=13, atk=4, dmg=(1, 6, 0), n=1, flags=MF_UNDEAD,
      sa=SA_DRAIN, xp=55, tc=1, group=(1, 1),
      desc='A darkness shaped like a man, that slides along the wall with no one to cast it.'),
    M(name='BONE HOUND', tier=2, hd=3, ac=14, atk=4, dmg=(1, 8, 0), n=1,
      flags=MF_UNDEAD | MF_MINDLESS | MF_BEAST, sa=SA_NONE, xp=45, tc=0, group=(1, 3),
      desc='The skeleton of a great hound, its jaws working, a red light in its sockets.'),
    M(name='POLTERGEIST', tier=2, hd=3, ac=15, atk=4, dmg=(1, 6, 1), n=1, flags=MF_UNDEAD,
      sa=SA_NONE, xp=50, tc=1, group=(1, 1),
      desc='Skulls and candlesticks hurl themselves at you from empty air, and something laughs.'),
    # ---- tier 3: the cisterns
    M(name='GIANT FROG', tier=3, hd=3, ac=12, atk=4, dmg=(1, 8, 0), n=1, flags=MF_BEAST, sa=SA_NONE,
      xp=45, tc=0, group=(1, 3),
      desc='A bloated frog the size of a calf, its tongue lashing out like a whip.'),
    M(name='GIANT LEECH', tier=3, hd=3, ac=11, atk=5, dmg=(1, 6, 0), n=1, flags=MF_BEAST,
      sa=SA_DRAIN, xp=50, tc=0, group=(1, 2),
      desc='A black leech as long as your arm, its sucker ringed with teeth.'),
    M(name='DROWNED ONE', tier=3, hd=4, ac=12, atk=5, dmg=(1, 8, 1), n=1, flags=MF_UNDEAD | MF_MINDLESS,
      sa=SA_NONE, xp=60, tc=2, group=(1, 3),
      desc='A bloated corpse in a monk\'s robe, streaming black water, eyes white as milk.'),
    M(name='WATER SNAKE', tier=3, hd=3, ac=14, atk=5, dmg=(1, 6, 0), n=1, flags=MF_BEAST,
      sa=SA_POISON, xp=55, tc=0, group=(1, 2),
      desc='A green-black snake as thick as your leg, sliding out of the water.'),
    M(name='SCALED LURKER', tier=3, hd=4, ac=15, atk=5, dmg=(1, 8, 1), n=1, flags=0, sa=SA_NONE,
      xp=70, tc=3, group=(1, 2),
      desc='A lizard-man with a fish-bone spear and a hide of mottled green scales.'),
    # ---- tier 4: the goblin warrens
    M(name='GOBLIN', tier=4, hd=2, ac=14, atk=4, dmg=(1, 6, 0), n=1, flags=0, sa=SA_STEAL, xp=30, tc=2,
      group=(2, 4),
      desc='A wiry goblin in scraps of stolen armour, all teeth and grabbing fingers.'),
    M(name='GOBLIN ARCHER', tier=4, hd=2, ac=13, atk=5, dmg=(1, 8, 0), n=1, flags=0, sa=SA_NONE, xp=35,
      tc=2, group=(2, 3),
      desc='A goblin with a short black bow, already drawing as you come in.'),
    M(name='HOBGOBLIN', tier=4, hd=4, ac=16, atk=6, dmg=(1, 8, 1), n=1, flags=0, sa=SA_NONE, xp=80, tc=3,
      group=(1, 2),
      desc='A tall, orange-skinned hobgoblin in good mail, with a soldier\'s cold eyes.'),
    M(name='WORG', tier=4, hd=5, ac=14, atk=6, dmg=(2, 4, 1), n=1, flags=MF_BEAST, sa=SA_NONE, xp=90,
      tc=0, group=(1, 2),
      desc='A wolf as big as a pony, grey and scarred, that snarls words in Goblin.'),
    M(name='GOBLIN SHAMAN', tier=4, hd=4, ac=13, atk=5, dmg=(1, 6, 0), n=1, flags=0, sa=SA_SPELL, xp=95,
      tc=4, group=(1, 1),
      desc='A hunched goblin hung with bones and feathers, green fire flickering in its hands.'),
    M(name='BUGBEAR', tier=4, hd=5, ac=16, atk=6, dmg=(2, 6, 0), n=1, flags=MF_GIANT, sa=SA_NONE, xp=110,
      tc=3, group=(1, 1),
      desc='A huge, hairy goblin-kin with a spiked club and a bear\'s shambling strength.'),
    # ---- tier 5: the dwarf-halls
    M(name='GARGOYLE', tier=5, hd=5, ac=17, atk=7, dmg=(1, 6, 1), n=2, flags=0, sa=SA_NONE, xp=130,
      tc=2, group=(1, 2),
      desc='A grey stone gargoyle that was a carving a moment ago, unfolding its wings.'),
    M(name='RUST BEETLE', tier=5, hd=5, ac=17, atk=6, dmg=(1, 10, 0), n=1, flags=MF_BEAST, sa=SA_NONE,
      xp=110, tc=0, group=(1, 2),
      desc='A beetle the size of a barrel, its shell the colour of old copper.'),
    M(name='CAVE TROLL', tier=5, hd=6, ac=15, atk=7, dmg=(2, 6, 1), n=1, flags=MF_GIANT, sa=SA_REGEN,
      xp=170, tc=3, group=(1, 1),
      desc='A stooped grey troll with arms to its knees, its wounds closing as you watch.'),
    M(name='DEEP DWARF', tier=5, hd=5, ac=17, atk=7, dmg=(1, 8, 2), n=1, flags=0, sa=SA_NONE, xp=140,
      tc=4, group=(1, 2),
      desc='A bald, grey-skinned dwarf of the deep roads, in black iron, hating you silently.'),
    M(name='ANIMATED ARMOR', tier=5, hd=6, ac=18, atk=7, dmg=(1, 10, 1), n=1, flags=MF_MINDLESS,
      sa=SA_NONE, xp=150, tc=2, group=(1, 2),
      desc='An empty suit of dwarven plate that clanks forward, its visor dark.'),
    # ---- tier 6: the fungal deep
    M(name='SPORE FOLK', tier=6, hd=5, ac=13, atk=7, dmg=(1, 8, 1), n=1, flags=0, sa=SA_PARALYZE,
      xp=150, tc=2, group=(2, 3),
      desc='A walking mushroom taller than you, puffing clouds of choking spores.'),
    M(name='VIOLET CREEPER', tier=6, hd=5, ac=12, atk=7, dmg=(1, 8, 0), n=2, flags=MF_MINDLESS,
      sa=SA_DRAIN, xp=160, tc=0, group=(1, 2),
      desc='A purple fungus that drags itself along on rotting tendrils.'),
    M(name='HOOK HORROR', tier=6, hd=7, ac=16, atk=8, dmg=(1, 10, 1), n=2, flags=MF_BEAST, sa=SA_NONE,
      xp=230, tc=2, group=(1, 2),
      desc='A beaked thing like a vulture grown into a bear, with hooks for hands, clacking.'),
    M(name='PHASE SPIDER', tier=6, hd=6, ac=15, atk=8, dmg=(1, 10, 0), n=1, flags=MF_BEAST,
      sa=SA_POISON, xp=210, tc=2, group=(1, 1),
      desc='A spider that blinks in and out of the world, never quite where you strike.'),
    M(name='MOUTH-MASS', tier=6, hd=6, ac=11, atk=8, dmg=(1, 6, 2), n=2, flags=MF_MINDLESS,
      sa=SA_NONE, xp=200, tc=1, group=(1, 1),
      desc='A heaving lump of flesh covered in mouths, all of them gibbering at once.'),
    # ---- tier 7: the court of the hollow king
    M(name='WIGHT', tier=7, hd=6, ac=15, atk=8, dmg=(1, 8, 2), n=1, flags=MF_UNDEAD, sa=SA_DRAIN,
      xp=240, tc=4, group=(1, 3),
      desc='A courtier of the dead city in rotting silks, cold light in its eyes.'),
    M(name='WRAITH', tier=7, hd=7, ac=16, atk=9, dmg=(1, 10, 1), n=1, flags=MF_UNDEAD | MF_GHOST,
      sa=SA_DRAIN, xp=290, tc=3, group=(1, 2),
      desc='A hooded shape of smoke and hatred, whose touch freezes the heart.'),
    M(name='MUMMY', tier=7, hd=8, ac=17, atk=9, dmg=(2, 6, 2), n=1, flags=MF_UNDEAD, sa=SA_NONE,
      xp=310, tc=5, group=(1, 1),
      desc='A wrapped corpse with a golden mask, smelling of resin and the grave.'),
    M(name='DEATH SQUIRE', tier=7, hd=7, ac=18, atk=9, dmg=(1, 10, 2), n=1, flags=MF_UNDEAD,
      sa=SA_NONE, xp=280, tc=4, group=(1, 2),
      desc='A dead knight\'s squire in blackened mail, still fighting a war three hundred years over.'),
    M(name='SPECTER', tier=7, hd=8, ac=16, atk=9, dmg=(1, 8, 2), n=1, flags=MF_UNDEAD | MF_GHOST,
      sa=SA_DRAIN, xp=320, tc=3, group=(1, 1),
      desc='The weeping ghost of a lady of the court, terrible in her grief.'),
    # ---- tier 8: the ashen forge
    M(name='FIRE BEETLE', tier=8, hd=5, ac=16, atk=8, dmg=(2, 6, 0), n=1, flags=MF_BEAST | MF_FIRE,
      sa=SA_NONE, xp=180, tc=0, group=(2, 3),
      desc='A beetle glowing like a coal, smoke curling from under its shell.'),
    M(name='SALAMANDER', tier=8, hd=8, ac=17, atk=10, dmg=(2, 6, 2), n=1, flags=MF_FIRE, sa=SA_NONE,
      xp=360, tc=4, group=(1, 2),
      desc='A serpent with a man\'s chest and arms and a burning spear, hot as a forge.'),
    M(name='HELL HOUND', tier=8, hd=7, ac=16, atk=9, dmg=(1, 10, 1), n=1, flags=MF_BEAST | MF_FIRE,
      sa=SA_BREATH, xp=330, tc=1, group=(1, 2),
      desc='A black hound with eyes like embers and smoke pouring from its jaws.'),
    M(name='MAGMA MEPHIT', tier=8, hd=6, ac=16, atk=9, dmg=(1, 8, 1), n=1, flags=MF_FIRE,
      sa=SA_BREATH, xp=260, tc=2, group=(1, 2),
      desc='A small, cackling imp of cooling rock with dripping molten wings.'),
    M(name='FIRE ELEMENTAL', tier=8, hd=9, ac=17, atk=10, dmg=(2, 8, 0), n=1,
      flags=MF_FIRE | MF_MINDLESS, sa=SA_NONE, xp=400, tc=0, group=(1, 1),
      desc='A roaring column of living flame, taller than a man, roaring wordlessly.'),
    # ---- tier 9: the mirror labyrinth
    M(name='DOPPELGANGER', tier=9, hd=8, ac=16, atk=10, dmg=(1, 12, 2), n=1, flags=0, sa=SA_NONE,
      xp=380, tc=4, group=(1, 2),
      desc='Grey, smooth and eyeless, until it smiles with your own face.'),
    M(name='MIRROR SHADE', tier=9, hd=9, ac=17, atk=11, dmg=(1, 10, 2), n=1, flags=MF_UNDEAD | MF_GHOST,
      sa=SA_DRAIN, xp=450, tc=3, group=(1, 2),
      desc='A darkness that steps out of the glass, wearing the shape of someone who drowned in it.'),
    M(name='GLASS GOLEM', tier=9, hd=10, ac=18, atk=11, dmg=(2, 8, 2), n=1, flags=MF_MINDLESS, sa=SA_NONE,
      xp=480, tc=2, group=(1, 1),
      desc='A giant of jointed mirror-glass, your reflection broken across its chest.'),
    M(name='THOUGHT-EATER', tier=9, hd=9, ac=16, atk=10, dmg=(1, 8, 2), n=1, flags=0, sa=SA_SPELL,
      xp=500, tc=5, group=(1, 1),
      desc='A thin grey thing with a swollen head and no mouth, whose voice is inside your skull.'),
    M(name='MIMIC', tier=9, hd=9, ac=16, atk=11, dmg=(2, 8, 0), n=1, flags=MF_MINDLESS, sa=SA_NONE,
      xp=420, tc=5, group=(1, 1),
      desc='The chest you were about to open grows teeth and a long, sticky tongue.'),
    # ---- tier 10: the hollow pit
    M(name='IMP', tier=10, hd=7, ac=18, atk=10, dmg=(1, 6, 3), n=1, flags=MF_DEMON, sa=SA_POISON,
      xp=350, tc=3, group=(1, 2),
      desc='A red, grinning imp with a scorpion\'s tail, flitting just out of reach.'),
    M(name='BONE FIEND', tier=10, hd=11, ac=19, atk=12, dmg=(2, 8, 2), n=1, flags=MF_DEMON,
      sa=SA_POISON, xp=650, tc=4, group=(1, 1),
      desc='A tall skeletal devil with a hooked tail, its ribs wrapped in dried skin.'),
    M(name='CARRION FIEND', tier=10, hd=10, ac=18, atk=12, dmg=(2, 6, 3), n=2, flags=MF_DEMON,
      sa=SA_NONE, xp=600, tc=3, group=(1, 2),
      desc='A great vulture-demon with a bald, wrinkled neck, stinking of the battlefield.'),
    M(name='HOLLOW KNIGHT', tier=10, hd=10, ac=20, atk=12, dmg=(1, 12, 3), n=1, flags=MF_UNDEAD,
      sa=SA_DRAIN, xp=620, tc=5, group=(1, 2),
      desc='A guardsman of the Hollow King in crowned black armour, empty inside but for cold.'),
    M(name='HORNED FIEND', tier=10, hd=12, ac=19, atk=13, dmg=(2, 10, 2), n=1, flags=MF_DEMON | MF_GIANT,
      sa=SA_BREATH, xp=750, tc=4, group=(1, 1),
      desc='A horned demon twice your height with a whip of fire and a blade of black iron.'),
    # ---- the bosses, one a level (fixed hit points)
    M(name='SEXTON', tier=1, hd=4, hp=26, ac=14, atk=4, dmg=(1, 8, 1), n=1,
      flags=MF_UNDEAD | MF_BOSS, sa=SA_PARALYZE, xp=200, tc=6, group=(1, 1), boss=1,
      desc='The abbey\'s gravedigger, now a ghoul lord, huge and grey, a spade-blade in each hand.'),
    M(name='BONE WARDEN', tier=2, hd=7, hp=55, ac=16, atk=7, dmg=(2, 6, 1), n=1,
      flags=MF_UNDEAD | MF_MINDLESS | MF_BOSS, sa=SA_NONE, xp=400, tc=6, group=(1, 1), boss=2,
      desc='A giant built from a hundred skeletons, a door of bone for a shield.'),
    M(name='DROWNED ABBOT', tier=3, hd=8, hp=72, ac=16, atk=8, dmg=(1, 10, 2), n=1,
      flags=MF_UNDEAD | MF_BOSS, sa=SA_DRAIN, xp=600, tc=6, group=(1, 1), boss=3,
      desc='Abbot Hollis, bloated and blue, his crozier dripping, his voice a gurgle of prayer turned to curses.'),
    M(name='SKARG THE GOBLIN KING', tier=4, hd=9, hp=85, ac=17, atk=9, dmg=(1, 12, 2), n=2,
      flags=MF_BOSS, sa=SA_NONE, xp=800, tc=6, group=(1, 1), boss=4,
      desc='A hulking hobgoblin in a crown of bent spoons and a cloak of rat pelts, swinging two axes.'),
    M(name='IRON SENTINEL', tier=5, hd=10, hp=110, ac=19, atk=10, dmg=(2, 10, 0), n=1,
      flags=MF_MINDLESS | MF_BOSS, sa=SA_NONE, xp=1000, tc=6, group=(1, 1), boss=5,
      desc='A dwarf-shaped golem of black iron three times your height, steam hissing from its joints.'),
    M(name='MOTHER SPORE', tier=6, hd=11, hp=130, ac=15, atk=10, dmg=(2, 8, 2), n=2,
      flags=MF_MINDLESS | MF_BOSS, sa=SA_POISON, xp=1300, tc=6, group=(1, 1), boss=6,
      desc='A vast, pulsing mound of purple fungus that fills the cavern, its tendrils thick as trees.'),
    M(name='SER CORVANE', tier=7, hd=13, hp=150, ac=20, atk=12, dmg=(2, 8, 3), n=2,
      flags=MF_UNDEAD | MF_BOSS, sa=SA_DRAIN, xp=1700, tc=6, group=(1, 1), boss=7,
      desc='The Black Knight, Maldrek\'s champion, in plate the colour of a moonless night.'),
    M(name='VHARZUL THE ASHEN WYRM', tier=8, hd=15, hp=180, ac=20, atk=13, dmg=(2, 10, 2), n=2,
      flags=MF_FIRE | MF_BOSS, sa=SA_BREATH, xp=2300, tc=6, group=(1, 1), boss=8,
      desc='A dragon the grey of cold ash, embers glowing between its scales, coiled about the great anvil.'),
    M(name='BROTHER WENDEL', tier=9, hd=14, hp=170, ac=18, atk=12, dmg=(2, 8, 2), n=2,
      flags=MF_BOSS, sa=SA_SPELL, xp=2600, tc=6, group=(1, 1), boss=9,
      desc='The novice who broke the bell, gaunt, wild-eyed, a crown of cold light on his head.'),
    M(name='MALDREK THE HOLLOW KING', tier=10, hd=18, hp=240, ac=21, atk=14, dmg=(2, 10, 3), n=2,
      flags=MF_UNDEAD | MF_BOSS, sa=SA_DRAIN, xp=5000, tc=6, group=(1, 1), boss=10,
      desc='A crowned king of bone in robes of rotted cloth-of-gold, whose eyes are two holes into the cold.'),
    # ---- not a monster of any level: you, in the mirror (stats copied at fight time)
    M(name='REFLECTION', tier=9, hd=10, hp=1, ac=10, atk=0, dmg=(1, 8, 0), n=1, flags=MF_BOSS,
      sa=SA_NONE, xp=900, tc=5, group=(1, 1), mirror=1,
      desc='Yourself, exactly, but smiling a smile you have never smiled.'),
]
for _m in MONSTERS:
    _m.setdefault('hp', None)
    _m.setdefault('boss', 0)
    _m.setdefault('mirror', 0)
    # its article: 1 "the" (counted: "a", "an"), 0 none (a proper name), 2 "your"
    _m.setdefault('art', 0 if _m['name'] in ('SKARG THE GOBLIN KING', 'SER CORVANE', 'VHARZUL THE ASHEN WYRM',
                                             'BROTHER WENDEL', 'MALDREK THE HOLLOW KING') else
                  2 if _m['name'] == 'REFLECTION' else 1)

# The numbers above are only a sketch: every monster's hit dice, armour,
# attack, damage and experience are worked out here from its dungeon tier
# and its ROLE -- power (-1 weak, 0 standard, 1 tough, 2 brute) and armour
# (-2..+3 against the tier's usual) -- so that the dungeon grows harder at the
# same rate as the hero does (sim.py checks it).
ROLE = {
    'GIANT RAT': (-1, -1), 'VAMPIRE BAT': (-1, 1), 'SKELETON': (0, 1), 'ZOMBIE': (0, -2),
    'CRYPT SPIDER': (0, 0), 'GHOUL': (1, 0),
    'SKELETON WARRIOR': (0, 2), 'GIANT CENTIPEDE': (-1, 0), 'SHADOW': (1, -1), 'BONE HOUND': (0, 0),
    'POLTERGEIST': (0, 1),
    'GIANT FROG': (-1, -2), 'GIANT LEECH': (-1, -2), 'DROWNED ONE': (0, -1), 'WATER SNAKE': (0, 0),
    'SCALED LURKER': (0, 1),
    'GOBLIN': (-1, 0), 'GOBLIN ARCHER': (-1, -1), 'HOBGOBLIN': (0, 2), 'WORG': (1, -1),
    'GOBLIN SHAMAN': (0, -1), 'BUGBEAR': (2, 0),
    'GARGOYLE': (0, 2), 'RUST BEETLE': (0, 2), 'CAVE TROLL': (2, -1), 'DEEP DWARF': (1, 2),
    'ANIMATED ARMOR': (0, 3),
    'SPORE FOLK': (-1, -2), 'VIOLET CREEPER': (0, -2), 'HOOK HORROR': (2, 0), 'PHASE SPIDER': (1, 0),
    'MOUTH-MASS': (1, -3),
    'WIGHT': (0, 0), 'WRAITH': (1, 0), 'MUMMY': (2, 1), 'DEATH SQUIRE': (1, 2), 'SPECTER': (1, 0),
    'FIRE BEETLE': (-1, 0), 'SALAMANDER': (1, 1), 'HELL HOUND': (0, 0), 'MAGMA MEPHIT': (-1, 0),
    'FIRE ELEMENTAL': (2, 0),
    'DOPPELGANGER': (0, 0), 'MIRROR SHADE': (1, 0), 'GLASS GOLEM': (2, 1), 'THOUGHT-EATER': (1, -1),
    'MIMIC': (1, 0),
    'IMP': (-1, 2), 'BONE FIEND': (1, 1), 'CARRION FIEND': (1, 0), 'HOLLOW KNIGHT': (1, 2),
    'HORNED FIEND': (2, 1),
}
# per attack damage dice, by their average
DICE = [(1, 3, 0), (1, 4, 0), (1, 6, 0), (1, 8, 0), (1, 6, 1), (1, 10, 0), (1, 8, 1), (2, 4, 1),
        (1, 12, 0), (2, 6, 0), (1, 10, 2), (2, 6, 1), (2, 8, 0), (2, 6, 2), (2, 8, 1), (2, 8, 2),
        (2, 10, 1), (2, 10, 2), (3, 8, 1), (3, 8, 2), (3, 10, 1), (3, 10, 3)]


def _dice(avg):
    return min(DICE, key=lambda d: abs(d[0] * (d[1] + 1) / 2 + d[2] - avg))


def _derive():
    for m in MONSTERS:
        t = m['tier']
        if m['mirror']:
            continue
        if m['boss']:
            m['hp'] = round(14 + 8 * t + 0.9 * t * t)
            m['hd'] = max(3, t + 3)
            m['ac'] = 12 + t
            m['atk'] = 3 + t
            m['n'] = 1 if t < 4 else 2
            m['dmg'] = _dice((3.5 + 1.15 * t) * (1.0 if m['n'] == 1 else 0.62))
            m['xp'] = round(60 * 1.5 ** (t - 1))
            continue
        pw, aca = ROLE[m['name']]
        m['hd'] = max(1, round(0.85 * t + 0.4 + 0.7 * pw))
        m['ac'] = 11 + round(0.75 * t) + aca
        m['atk'] = round(0.8 * t) + 1 + (1 if pw >= 1 else 0)
        avg = (2.0 + 0.8 * t) * (1 + 0.15 * pw)
        if m['n'] == 2:
            avg *= 0.6
        m['dmg'] = _dice(avg)
        m['xp'] = round(12 * 1.42 ** (t - 1) * (1 + 0.3 * pw))


_derive()

# --- items -----------------------------------------------------------------------------
IC_WEAPON, IC_ARMOR, IC_SHIELD, IC_RING, IC_AMULET, IC_POTION, IC_SCROLL, IC_WAND, IC_GEM, \
    IC_ART, IC_FOOD, IC_KEY, IC_QUEST, IC_MISC = range(14)
I = lambda **k: k
ITEMS = [
    # weapons: dmg, wk (kind bits), two-handed, missile
    I(name='DAGGER', ic=IC_WEAPON, dmg=(1, 4, 0), wk=WK_LIGHT, val=4, tier=1),
    I(name='QUARTERSTAFF', ic=IC_WEAPON, dmg=(1, 6, 0), wk=WK_STAFF, two=1, val=2, tier=1),
    I(name='SHORT SWORD', ic=IC_WEAPON, dmg=(1, 6, 0), wk=WK_LIGHT | WK_BLADE, val=10, tier=1),
    I(name='MACE', ic=IC_WEAPON, dmg=(1, 6, 1), wk=WK_BLUNT, val=8, tier=1),
    I(name='LONGSWORD', ic=IC_WEAPON, dmg=(1, 8, 0), wk=WK_BLADE, val=15, tier=1),
    I(name='BATTLE AXE', ic=IC_WEAPON, dmg=(1, 8, 1), wk=WK_HEAVY, val=12, tier=2),
    I(name='WAR HAMMER', ic=IC_WEAPON, dmg=(1, 8, 0), wk=WK_BLUNT, val=12, tier=1),
    I(name='FLAIL', ic=IC_WEAPON, dmg=(1, 8, 1), wk=WK_BLUNT, val=14, tier=2),
    I(name='SPEAR', ic=IC_WEAPON, dmg=(1, 8, 0), wk=WK_HEAVY, val=6, tier=1),
    I(name='BROADSWORD', ic=IC_WEAPON, dmg=(2, 4, 1), wk=WK_BLADE, val=20, tier=2),
    I(name='MORNING STAR', ic=IC_WEAPON, dmg=(2, 4, 1), wk=WK_BLUNT, val=16, tier=2),
    I(name='GREATSWORD', ic=IC_WEAPON, dmg=(2, 6, 0), wk=WK_HEAVY, two=1, val=40, tier=3),
    I(name='GREATAXE', ic=IC_WEAPON, dmg=(1, 12, 1), wk=WK_HEAVY, two=1, val=35, tier=3),
    I(name='SLING', ic=IC_WEAPON, dmg=(1, 4, 0), wk=WK_STAFF | WK_LIGHT, missile=1, val=2, tier=1),
    I(name='SHORT BOW', ic=IC_WEAPON, dmg=(1, 6, 0), wk=WK_BOW, two=1, missile=1, val=25, tier=1),
    I(name='LONG BOW', ic=IC_WEAPON, dmg=(1, 8, 0), wk=WK_BOW, two=1, missile=1, val=60, tier=2),
    I(name='CROSSBOW', ic=IC_WEAPON, dmg=(1, 10, 0), wk=WK_BOW, two=1, missile=1, val=50, tier=2),
    # armour: ac, kind (1 light 2 medium 3 heavy), dex cap
    I(name='PADDED ARMOR', ic=IC_ARMOR, ac=1, kind=1, dexcap=9, val=5, tier=1),
    I(name='LEATHER ARMOR', ic=IC_ARMOR, ac=2, kind=1, dexcap=9, val=10, tier=1),
    I(name='STUDDED LEATHER', ic=IC_ARMOR, ac=3, kind=1, dexcap=9, val=45, tier=2),
    I(name='CHAIN SHIRT', ic=IC_ARMOR, ac=4, kind=2, dexcap=2, val=100, tier=2),
    I(name='SCALE MAIL', ic=IC_ARMOR, ac=5, kind=2, dexcap=2, val=150, tier=3),
    I(name='CHAIN MAIL', ic=IC_ARMOR, ac=6, kind=3, dexcap=0, val=150, tier=3),
    I(name='BANDED MAIL', ic=IC_ARMOR, ac=7, kind=3, dexcap=0, val=250, tier=4),
    I(name='PLATE ARMOR', ic=IC_ARMOR, ac=8, kind=3, dexcap=0, val=600, tier=5),
    I(name='ROBE', ic=IC_ARMOR, ac=0, kind=0, dexcap=9, val=1, tier=1),
    # shields
    I(name='BUCKLER', ic=IC_SHIELD, ac=1, val=5, tier=1),
    I(name='SHIELD', ic=IC_SHIELD, ac=2, val=10, tier=1),
    I(name='TOWER SHIELD', ic=IC_SHIELD, ac=3, val=30, tier=3),
    # rings (eff) and amulets
    I(name='RING OF PROTECTION', ic=IC_RING, eff='prot', val=500, tier=2),
    I(name='RING OF REGENERATION', ic=IC_RING, eff='regen', val=2500, tier=6),
    I(name='RING OF STRENGTH', ic=IC_RING, eff='str', val=1000, tier=4),
    I(name='RING OF FIRE WARDING', ic=IC_RING, eff='firew', val=800, tier=5),
    I(name='RING OF WIZARDRY', ic=IC_RING, eff='wiz', val=1500, tier=4),
    I(name='AMULET OF HEALTH', ic=IC_AMULET, eff='health', val=1500, tier=4),
    I(name='AMULET OF WARDING', ic=IC_AMULET, eff='ward', val=1200, tier=3),
    I(name='AMULET OF INSIGHT', ic=IC_AMULET, eff='insight', val=1200, tier=3),
    # potions
    I(name='POTION OF HEALING', ic=IC_POTION, eff='heal', val=50, tier=1),
    I(name='POTION OF GREATER HEALING', ic=IC_POTION, eff='gheal', val=200, tier=5),
    I(name='POTION OF STRENGTH', ic=IC_POTION, eff='pstr', val=80, tier=2),
    I(name='POTION OF HEROISM', ic=IC_POTION, eff='hero', val=100, tier=3),
    I(name='POTION OF SPEED', ic=IC_POTION, eff='speed', val=200, tier=5),
    I(name='POTION OF INVISIBILITY', ic=IC_POTION, eff='invis', val=150, tier=3),
    I(name='ANTIDOTE', ic=IC_POTION, eff='antidote', val=25, tier=1),
    I(name='POTION OF RESTORATION', ic=IC_POTION, eff='restore', val=250, tier=5),
    I(name='POTION OF FIRE WARDING', ic=IC_POTION, eff='pfire', val=120, tier=6),
    I(name='HOLY WATER', ic=IC_POTION, eff='holyw', val=30, tier=1),
    # scrolls
    I(name='SCROLL OF FIREBALL', ic=IC_SCROLL, eff='sfire', val=300, tier=3),
    I(name='SCROLL OF LIGHTNING', ic=IC_SCROLL, eff='slight', val=300, tier=4),
    I(name='SCROLL OF MAPPING', ic=IC_SCROLL, eff='map', val=80, tier=1),
    I(name='SCROLL OF TELEPORT', ic=IC_SCROLL, eff='steleport', val=200, tier=2),
    I(name='SCROLL OF PROTECTION', ic=IC_SCROLL, eff='sprot', val=150, tier=2),
    I(name='SCROLL OF TURNING', ic=IC_SCROLL, eff='sturn', val=150, tier=2),
    # wands (charges)
    I(name='WAND OF MISSILES', ic=IC_WAND, eff='wmiss', charges=(6, 10), val=600, tier=2),
    I(name='WAND OF FROST', ic=IC_WAND, eff='wfrost', charges=(4, 7), val=1200, tier=5),
    I(name='WAND OF SLEEP', ic=IC_WAND, eff='wsleep', charges=(4, 8), val=800, tier=3),
    I(name='WAND OF LIGHTNING', ic=IC_WAND, eff='wlight', charges=(4, 7), val=1500, tier=7),
    # food
    I(name='RATION', ic=IC_FOOD, val=5, tier=1),
]
for _i in ITEMS:
    for k in ('two', 'missile', 'ac', 'kind', 'dexcap', 'wk', 'eff', 'dmg', 'charges'):
        _i.setdefault(k, 0 if k not in ('eff', 'dmg', 'charges') else None)

# gems and treasures: (name, base value); a level's are drawn from its band
GEMS = [('QUARTZ', 10), ('AGATE', 15), ('MOONSTONE', 25), ('TIGER EYE', 30), ('GARNET', 60),
        ('AMETHYST', 80), ('PEARL', 100), ('JADE', 120), ('TOPAZ', 200), ('AQUAMARINE', 250),
        ('BLACK PEARL', 400), ('EMERALD', 700), ('SAPPHIRE', 900), ('FIRE OPAL', 1100),
        ('RUBY', 1500), ('DIAMOND', 2200), ('STAR SAPPHIRE', 3000)]
ARTS = [('SILVER COMB', 25), ('CARVED IVORY', 40), ('BRASS CENSER', 30), ('SILVER CHALICE', 80),
        ('GOLD BROOCH', 120), ('ENAMEL ICON', 150), ('JEWELLED GOBLET', 300),
        ('GOLDEN IDOL', 600), ('DWARF-KING MASK', 900), ('CORONET', 1500), ('SCEPTRE OF KARTH', 2500)]

# weapon and armour egos (the high nibble of an item's second byte)
EGO_W = ['', 'FLAMING', 'FROST', 'HOLY', 'VENOM', 'VAMPIRIC']
EGO_A = ['', 'OF FIRE WARDING']


# ---------------------------------------------------------------------------------
# the model: the arithmetic the engine does
def roll(d, rng):
    n, s, p = d
    return sum(rng.randint(1, s) for _ in range(n)) + p


def monster_hp(m, rng):
    if m['hp']:
        return m['hp']
    return max(1, sum(rng.randint(1, 8) for _ in range(m['hd'])))
