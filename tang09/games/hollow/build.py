#!/usr/bin/env python3
"""build.py -- THE HOLLOW KING, built.

    python3 build.py      -> build/hollow.dsk and HOLLOW<n>.DSK

It gathers every word of the game (story.py, messages.py, the levels,
the names in rules.py), packs them with 128 byte-pair codes, lays out each
level (dungeon.py) and compiles its rooms' scripts, writes tables.asm (the
engine's tables), assembles the engine (lwasm), and puts it all on a disk:

    HOLLOW.BAS     the loader: RUN"HOLLOW"
    HKGAME.BIN     the engine: code and tables from $2A00
    HKTEXT.DAT     the shared text, for the extended memory at $00000
    HKLEV01-10.DAT each level, for the extended memory at $n0000
    HKSAVE.DAT     a granule for the saved game
"""
import os
import re
import subprocess
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, 'build')
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
sys.path.insert(0, HERE)
import dsk as disk
import rules
from rules import *
import story
import messages
import dungeon
import levels_a
import levels_b

VERSION = 1
LEVELS = [levels_a.L1, levels_a.L2, levels_a.L3, levels_a.L4, levels_a.L5,
          levels_b.L6, levels_b.L7, levels_b.L8, levels_b.L9, levels_b.L10]

# ---------------------------------------------------------------------------
# text
CODES = [('{NAME}', 1), ('{CLASS}', 2), ('{MONC}', 12), ('{MON}', 3), ('{COUNT}', 4), ('{ITEM}', 5),
         ('{N2}', 7), ('{N}', 6), ('{DIR}', 14), ('{SPELL}', 15)]
BAD = set('_{|}~`')


def enc(s):
    """a text as the engine's bytes (no terminator)"""
    s = s.strip() if '\n' in s else s          # (a one-line label keeps its spaces)
    s = s.replace('’', "'").replace('‘', "'").replace('“', '"').replace('”', '"')
    s = s.replace('—', '--').replace('–', '-')
    s = re.sub(r'[ \t]+\n', '\n', s)
    s = re.sub(r'\n\s*\n', '\x0b', s)
    s = s.replace('\n', ' ')
    s = re.sub(r'  +', ' ', s)
    for k, v in CODES:
        s = s.replace(k, chr(v))
    for ch in s:
        if ch in BAD or (ord(ch) > 126) or (ord(ch) < 32 and ord(ch) not in (1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 14, 15)):
            raise ValueError('a character the screen cannot show: %r in %r' % (ch, s[:60]))
    return s.encode('latin-1')


class Strings:
    """a table of strings: each gets a number (shared) or an offset (a level's)"""

    def __init__(self):
        self.items = []          # encoded bytes
        self.index = {}

    def add(self, text):
        b = enc(text) if isinstance(text, str) else text
        if b not in self.index:
            self.index[b] = len(self.items)
            self.items.append(b)
        return self.index[b]


def bpe(seqs, nmerge=128):
    """byte-pair packing: 128 codes ($80-$FF), each a pair of codes or bytes"""
    seqs = [list(s) for s in seqs]
    pairs = []
    for k in range(nmerge):
        counts = Counter()
        for s in seqs:
            for a, b in zip(s, s[1:]):
                counts[(a, b)] += 1
        if not counts:
            break
        (a, b), c = counts.most_common(1)[0]
        if c < 4:
            break
        code = 0x80 + k
        pairs.append((a, b))
        for i, s in enumerate(seqs):
            if len(s) < 2:
                continue
            out = []
            j = 0
            n = len(s)
            while j < n:
                if j + 1 < n and s[j] == a and s[j + 1] == b:
                    out.append(code)
                    j += 2
                else:
                    out.append(s[j])
                    j += 1
            seqs[i] = out
    while len(pairs) < 128:
        pairs.append((32, 32))
    return pairs, [bytes(s) for s in seqs]


def depth(pairs):
    memo = {}

    def d(c):
        if c < 0x80:
            return 0
        if c not in memo:
            a, b = pairs[c - 0x80]
            memo[c] = 1 + max(d(a), d(b))
        return memo[c]
    return max(d(0x80 + k) for k in range(128))


def ident(name):
    return re.sub(r'[^A-Z0-9]+', '_', name.upper()).strip('_')


# ---------------------------------------------------------------------------
# the items: rules' ITEMS, then gems, treasures and the quest's things
EF = ['none', 'heal', 'gheal', 'pstr', 'hero', 'speed', 'invis', 'antidote', 'restore', 'pfire',
      'holyw', 'sfire', 'slight', 'map', 'steleport', 'sprot', 'sturn', 'wmiss', 'wfrost', 'wsleep',
      'wlight', 'prot', 'regen', 'str', 'firew', 'wiz', 'health', 'ward', 'insight', 'ration', 'page',
      'bell', 'key', 'quest']
EFNAME = {'str': 'RSTR', 'steleport': 'STELE'}
QUEST = [
    dict(name='DIARY PAGE', ic=IC_QUEST, eff='page',
         desc='A page from the diary of Brother Wendel. READ it.'),
    dict(name="SEXTON'S KEY", ic=IC_KEY, eff='key', desc="A great iron key on a greasy thong."),
    dict(name='BONE KEY', ic=IC_KEY, eff='key', desc='A key carved from a single great thigh-bone.'),
    dict(name='SLUICE KEY', ic=IC_KEY, eff='key', desc='A small iron key on a red ribbon.'),
    dict(name='CAGE KEY', ic=IC_KEY, eff='key', desc='A crude goblin key, greasy and heavy.'),
    dict(name='RUNE KEY', ic=IC_KEY, eff='key', desc='A key of red stone, cut with a single rune.'),
    dict(name='SPORE KEY', ic=IC_KEY, eff='key', desc='A key grown from hardened fungus. It is warm.'),
    dict(name='GOLDEN KEY', ic=IC_KEY, eff='key', desc="A little key of silver and gold, Queen Isolde's."),
    dict(name='IRON KEY', ic=IC_KEY, eff='key', desc='A black iron key from the forge.'),
    dict(name='SILVER KEY', ic=IC_KEY, eff='key', desc='A key of mirror-bright silver.'),
    dict(name='KEY OF THE LAST SEAL', ic=IC_KEY, eff='key',
         desc='A key of black iron, cold as winter, cut with the last seal of Saint Aldric.'),
    dict(name='BRONZE CROWN', ic=IC_QUEST, eff='quest',
         desc='The crown of the Sanctum Bell: a great curved piece of bronze, green with age, inscribed with prayers.'),
    dict(name='SILVER TONGUE', ic=IC_QUEST, eff='quest',
         desc="The bell's clapper: a heavy bar of silver that rings faintly when you move."),
    dict(name='IRON YOKE', ic=IC_QUEST, eff='quest',
         desc='The yoke the bell hung from: a curved bar of iron, inscribed with prayers.'),
    dict(name='SANCTUM BELL', ic=IC_QUEST, eff='bell',
         desc='The Sanctum Bell of Greyhollow, whole again. RING it where it matters most.'),
    dict(name='RUNE OF MAKING', ic=IC_QUEST, eff='quest',
         desc='A rune of red-gold metal, warm to the touch, humming faintly. A dwarf-smith\'s treasure.'),
    dict(name="TAMSIN'S LOCKET", ic=IC_AMULET, eff='ward',
         desc="Tamsin's locket, with a lock of her mother's hair. It wards you against the dead (EQUIP it)."),
    dict(name='CLASSGIFT', ic=IC_MISC, eff='none', desc=''),
]


def item_list():
    out = []
    for it in ITEMS:
        out.append(dict(it, src='item'))
    for n, v in GEMS:
        out.append(dict(name=n, ic=IC_GEM, val=v, tier=1, src='gem'))
    for n, v in ARTS:
        out.append(dict(name=n, ic=IC_ART, val=v, tier=1, src='art'))
    for q in QUEST:
        out.append(dict(q, val=0, tier=99, src='quest'))
    return out


ALLITEMS = item_list()
ITEMID = {it['name']: n + 1 for n, it in enumerate(ALLITEMS)}
EGOW = ['', 'FLAMING', 'FROST', 'HOLY', 'VENOM', 'VAMPIRIC']
EGOA = ['', 'OF FIRE WARDING']


def spec(t):
    """an item spec from a level file or a kit: (name[, ench[, charges]]) or
    ('DIARY PAGE', n) or ('CLASSGIFT', set) -> 4 bytes"""
    name = t[0]
    if name == 'DIARY PAGE':
        return bytes([ITEMID[name], 0, t[1], 0])
    if name == 'CLASSGIFT':
        return bytes([ITEMID[name], 0, t[1], 0])
    ench = t[1] if len(t) > 1 else 0
    ego = 0
    if isinstance(ench, tuple):
        ench, ego = ench
    ch = t[2] if len(t) > 2 else 0
    it = ALLITEMS[ITEMID[name] - 1]
    if it['ic'] == IC_WAND and not ch:
        ch = it['charges'][0]
    return bytes([ITEMID[name], ench | (ego << 4), ch, 0])


GIFTS = {   # (L3 vault, L6 vault, L9 vault) for each class
    CL_FIGHTER: [('BROADSWORD', 2), ('BANDED MAIL', 1), ('GREATSWORD', (3, 1))],
    CL_PALADIN: [('LONGSWORD', (1, 3)), ('BANDED MAIL', 1), ('LONGSWORD', (3, 3))],
    CL_RANGER: [('LONG BOW', 1), ('SCALE MAIL', 1), ('LONG BOW', (3, 2))],
    CL_CLERIC: [('MORNING STAR', 2), ('SCALE MAIL', 1), ('MACE', (3, 3))],
    CL_THIEF: [('SHORT SWORD', 2), ('STUDDED LEATHER', 2), ('SHORT SWORD', (3, 5))],
    CL_MAGE: [('RING OF WIZARDRY',), ('RING OF PROTECTION', 2), ('WAND OF LIGHTNING', 0, 8)],
}
SHOPS = [
    [('POTION OF HEALING', 50), ('HOLY WATER', 30), ('RATION', 5), ('ANTIDOTE', 25),
     ('SCROLL OF MAPPING', 80), ('SCROLL OF TELEPORT', 200), ('POTION OF HEROISM', 100)],
    [('POTION OF HEALING', 50), ('POTION OF GREATER HEALING', 200), ('POTION OF RESTORATION', 250),
     ('RATION', 5), ('HOLY WATER', 30), ('SCROLL OF MAPPING', 80), ('SCROLL OF TELEPORT', 200),
     ('POTION OF STRENGTH', 80)],
    [('POTION OF HEALING', 50), ('POTION OF GREATER HEALING', 200), ('POTION OF RESTORATION', 250),
     ('POTION OF FIRE WARDING', 120), ('HOLY WATER', 30), ('SCROLL OF TELEPORT', 200),
     ('SCROLL OF PROTECTION', 150), ('POTION OF SPEED', 200)],
]
KITS = {
    CL_FIGHTER: [('LONGSWORD',), ('CHAIN SHIRT',), ('SHIELD',), ('POTION OF HEALING',), ('POTION OF HEALING',), ('RATION',)],
    CL_PALADIN: [('LONGSWORD',), ('CHAIN SHIRT',), ('SHIELD',), ('POTION OF HEALING',), ('HOLY WATER',), ('RATION',)],
    CL_RANGER: [('SHORT BOW',), ('LEATHER ARMOR',), ('SHORT SWORD',), ('POTION OF HEALING',), ('POTION OF HEALING',), ('RATION',)],
    CL_CLERIC: [('MACE',), ('CHAIN SHIRT',), ('SHIELD',), ('POTION OF HEALING',), ('HOLY WATER',), ('HOLY WATER',), ('RATION',)],
    CL_THIEF: [('SHORT SWORD',), ('STUDDED LEATHER',), ('DAGGER',), ('POTION OF HEALING',), ('POTION OF HEALING',), ('POTION OF HEALING',), ('RATION',)],
    CL_MAGE: [('QUARTERSTAFF',), ('ROBE',), ('POTION OF HEALING',), ('POTION OF HEALING',), ('POTION OF HEALING',), ('WAND OF MISSILES', 0, 5), ('RATION',)],
}

# ---------------------------------------------------------------------------
# verbs: (id name, handler, words)
VERBS = [
    ('N', 'v_move', ['N', 'NORTH']), ('S', 'v_move', ['S', 'SOUTH']), ('E', 'v_move', ['E', 'EAST']),
    ('W', 'v_move', ['W', 'WEST']), ('U', 'v_move', ['U', 'UP', 'ASCEND']),
    ('D', 'v_move', ['D', 'DOWN', 'DESCEND']),
    ('LOOK', 'v_look', ['L', 'LOOK']), ('EXAMINE', 'v_exam', ['X', 'EXAMINE', 'INSPECT', 'STUDY']),
    ('GET', 'v_get', ['GET', 'TAKE', 'GRAB']), ('DROP', 'v_drop', ['DROP', 'LEAVE']),
    ('INV', 'v_inv', ['I', 'INV', 'INVENTORY', 'PACK']),
    ('EQUIP', 'v_equip', ['EQUIP', 'WIELD', 'WEAR', 'HOLD', 'READY']),
    ('REMOVE', 'v_remove', ['REMOVE', 'UNEQUIP', 'UNWIELD']),
    ('USE', 'v_use', ['USE', 'APPLY', 'ZAP']), ('DRINK', 'v_use', ['DRINK', 'QUAFF']),
    ('EAT', 'v_use', ['EAT']), ('READ', 'v_use', ['READ']), ('CAST', 'v_cast', ['CAST']),
    ('ATTACK', 'v_attack', ['A', 'ATTACK', 'KILL', 'FIGHT', 'HIT', 'STRIKE', 'STAB']),
    ('FLEE', 'v_flee', ['FLEE', 'RUN', 'ESCAPE', 'RETREAT']), ('SEARCH', 'v_search', ['SEARCH']),
    ('OPEN', 'v_open', ['OPEN']), ('UNLOCK', 'v_unlock', ['UNLOCK']), ('PICK', 'v_pick', ['PICK']),
    ('BASH', 'v_bash', ['BASH', 'FORCE', 'BREAK', 'SMASH', 'KICK']),
    ('TALK', 'v_talk', ['TALK', 'SPEAK', 'ASK', 'GREET', 'HELLO']), ('BUY', 'v_buy', ['BUY', 'PURCHASE']),
    ('SELL', 'v_sell', ['SELL']), ('LIST', 'v_list', ['LIST', 'WARES']),
    ('REST', 'v_rest', ['REST', 'SLEEP', 'CAMP']), ('MAP', 'v_map', ['M', 'MAP']),
    ('CHAR', 'v_char', ['C', 'CHAR', 'CHARACTER', 'STATS', 'SHEET']), ('SAVE', 'v_save', ['SAVE']),
    ('RESTORE', 'v_restore', ['RESTORE', 'LOAD']), ('HELP', 'v_help', ['H', 'HELP', '?']),
    ('QUIT', 'v_quit', ['Q', 'QUIT']), ('PRAY', 'v_pray', ['PRAY', 'KNEEL']),
    ('PULL', 'v_pull', ['PULL', 'PUSH', 'LIFT', 'RAISE', 'LOWER']), ('RING', 'v_ring', ['RING']),
    ('SAY', 'v_say', ['SAY', 'SHOUT', 'CALL']), ('FORGE', 'v_forge', ['FORGE', 'MEND', 'REPAIR']),
    ('RIDE', 'v_ride', ['RIDE']), ('RALLY', 'v_rally', ['RALLY']), ('SMITE', 'v_smite', ['SMITE']),
    ('LAY', 'v_lay', ['LAY']), ('TURN', 'v_turn', ['TURN']), ('CASE', 'v_case', ['CASE', 'LOWERCASE']),
    ('SCORE', 'v_score', ['SCORE']), ('THROW', 'v_use', ['THROW', 'HURL']),
    ('GO', 'v_go', ['GO', 'WALK', 'CLIMB', 'ENTER']),
]
VB = {v[0]: n + 1 for n, v in enumerate(VERBS)}
VB['FIRST'], VB['ENTER'], VB['KILL'] = 60, 61, 62
HOOKVERB = {'move': None, 'talk': 'TALK', 'pray': 'PRAY', 'search': 'SEARCH', 'get': 'GET', 'say': 'SAY',
            'pull': 'PULL', 'open': 'OPEN', 'unlock': 'UNLOCK', 'pick': 'PICK', 'attack': 'ATTACK',
            'bash': 'BASH', 'ride': 'RIDE', 'read': 'READ', 'drink': 'DRINK', 'forge': 'FORGE',
            'use': 'USE', 'ring': 'RING', 'examine': 'EXAMINE', 'first': 'FIRST', 'enter': 'ENTER',
            'kill': 'KILL'}

# ---------------------------------------------------------------------------
# story flags: every name used in a level's scripts, and the engine's own
FLAGS = {}


def flag(name):
    if name not in FLAGS:
        FLAGS[name] = len(FLAGS)
        assert len(FLAGS) < 256
    return FLAGS[name]


for f in ('BELLRUNG', 'TAMSIN_FREE', 'WENDEL_FREE', 'BELLMADE'):
    flag(f)

EV = dict(END=0, PRINT=1, JNF=2, JF=3, JMP=4, SET=5, CLR=6, GIVE=7, GOLD=8, XP=9, HEAL=10, HURT=11,
          SPAWN=12, SECRET=13, GOTO=14, REVEAL=15, JNH=16, TAKE=17, JNC=18, STAT=19, MAXHP=20, ENCH=21,
          WIN=22, SHOP=23, DEFAULT=24, BLOCK=25, KILLROOM=26, MIRROR=27, STUN=28, JNFIGHT=29, GOFAR=30,
          HEALN=31, GIFT=32)
CLASSIDX = {c['name']: n for n, c in enumerate(CLASSES)}
MONID = {m['name']: n for n, m in enumerate(MONSTERS)}


class Script:
    """a level's script compiler: ops (tuples) -> EV_ bytes"""

    def __init__(self, lvstr):
        self.lvstr = lvstr

    def compile(self, ops):
        out = bytearray()
        self.emit(ops, out)
        out.append(EV['END'])
        return bytes(out)

    def jump(self, out, code, args, cond_ops_then, cond_ops_else):
        """code args rel: jump to else if the condition fails"""
        out.append(code)
        out += bytes(args)
        out.append(0)
        at = len(out) - 1
        self.emit(cond_ops_then, out)
        if cond_ops_else:
            out.append(EV['JMP'])
            out.append(0)
            at2 = len(out) - 1
        else:
            at2 = None
        rel = len(out) - (at + 1)
        assert -128 <= rel <= 127, 'a script jump too far'
        out[at] = rel & 255
        if at2 is not None:
            self.emit(cond_ops_else, out)
            rel = len(out) - (at2 + 1)
            assert -128 <= rel <= 127, 'a script jump too far'
            out[at2] = rel & 255

    def emit(self, ops, out):
        for op in ops:
            k = op[0]
            if k == 'print':
                r = self.lvstr(op[1])
                out += bytes([EV['PRINT'], r >> 8, r & 255])
            elif k == 'ifflag':
                self.jump(out, EV['JNF'], [flag(op[1])], op[2], op[3])
            elif k == 'ifhas':
                self.jump(out, EV['JNH'], [ITEMID[op[1]]], op[2], op[3])
            elif k == 'ifclass':
                mask = 0
                for c in op[1]:
                    mask |= 1 << CLASSIDX[c]
                self.jump(out, EV['JNC'], [mask], op[2], op[3])
            elif k == 'iffight':
                self.jump(out, EV['JNFIGHT'], [], op[1], op[2])
            elif k == 'set':
                out += bytes([EV['SET'], flag(op[1])])
            elif k == 'clr':
                out += bytes([EV['CLR'], flag(op[1])])
            elif k == 'give':
                out.append(EV['GIVE'])
                out += spec(op[1:]) if len(op) > 1 else b''
            elif k in ('gold', 'xp'):
                out += bytes([EV[k.upper()], op[1] >> 8, op[1] & 255])
            elif k in ('heal', 'healn', 'hurt', 'maxhp', 'ench'):
                out += bytes([EV[k.upper()], op[1]])
            elif k == 'stat':
                out += bytes([EV['STAT'], STATS.index(op[1]), op[2]])
            elif k == 'take':
                out += bytes([EV['TAKE'], ITEMID[op[1]]])
            elif k == 'spawn':
                out += bytes([EV['SPAWN'], MONID[op[1]], op[2]])
            elif k == 'opensecret':
                out.append(EV['SECRET'])
            elif k in ('gofar', 'block', 'default', 'win', 'mirror', 'killroom', 'stun', 'reveal'):
                out.append(EV[k.upper()])
            elif k == 'gift':
                out += bytes([EV['GIFT'], op[1]])
            # ---- the story's bigger steps
            elif k == 'tamsin':
                self.emit([('print', """You get the cage open, and Tamsin scrambles out and throws her arms around you, filthy and fierce. "I knew someone would come," she says, although she clearly did not. She presses a locket into your hand. "It was my mother's. It keeps the dead off -- that's why the goblins never let the ghouls have me. You need it more than me." Then she is away up the tunnel toward Ashwick like a hare."""),
                           ('give', "TAMSIN'S LOCKET"), ('set', 'TAMSIN_FREE'), ('xp', 300)], out)
            elif k == 'forgebell':
                self.emit([('ifflag', 'BELLMADE', [('print', 'The anvil hums softly. Your work here is done.')], [
                    ('ifhas', 'BRONZE CROWN', [
                        ('ifhas', 'SILVER TONGUE', [
                            ('ifhas', 'IRON YOKE', [
                                ('take', 'BRONZE CROWN'), ('take', 'SILVER TONGUE'), ('take', 'IRON YOKE'),
                                ('print', """You lay the three pieces on the great anvil, and lift the black hammer, and strike. The anvil rings like a bell itself. Again, and again, and the bronze runs like water and knits together and the prayers cut into it blaze with white fire, and then it is done: the Sanctum Bell of Greyhollow, whole, gleaming, humming with a sound too deep to hear.

Far below you, something feels it, and is afraid."""),
                                ('give', 'SANCTUM BELL'), ('set', 'BELLMADE'), ('xp', 1000)],
                             [('print', 'You will need the iron yoke too. Its dragon guards it.')])],
                         [('print', 'You will need the silver tongue too, from the fungal deep.')])],
                     [('print', 'The anvil hums, waiting. You have nothing to mend on it yet.')])])], out)
            elif k == 'wendel':
                self.emit([('iffight', [
                    ('print', """You lift the Sanctum Bell and ring it, and its voice fills the hall and every mirror in it, a sound like the dawn. Brother Wendel screams, and the crown of cold light above his head shatters into a thousand pieces. He falls to his knees, and weeps, and when he lifts his face it is a boy's face again.

"Thank you," he whispers. "Oh, thank you. He's gone out of me." He presses a key of black iron into your hands. "The last seal. He made me keep it. Ring the bell in his hall, and strike while it rings. I will go up. I will tell them." He stumbles away up the glass stair, toward the light."""),
                    ('killroom',), ('set', 'WENDEL_FREE'), ('give', 'KEY OF THE LAST SEAL'), ('xp', 2600),
                    ('heal', 0)],
                    [('print', "The bell's voice rings through the mirrors, and a thousand reflections ring it with you.")])], out)
            elif k == 'ringking':
                self.emit([('iffight', [
                    ('ifflag', 'BELLRUNG', [('print', 'The bell rings on. The king\'s heart hides in his crown, and he is only bones now.')], [
                        ('print', """You lift the Sanctum Bell and ring it with all your strength. Its voice rolls through the Pit like the end of the world, and the Hollow King SCREAMS. The cold light pours out of his eyes and his ribs and his hands and into his crown, which blazes white, and he staggers. He is only bones now, and bones can break. STRIKE!"""),
                        ('set', 'BELLRUNG'), ('stun',)])],
                    [('print', "The bell's voice rolls down through the Pit, and far below, something screams.")])], out)
            elif k == 'shop':
                pass
            else:
                raise ValueError('a script op I do not know: %r' % (op,))


# ---------------------------------------------------------------------------
def build_level(L, glob):
    """level L's data (offsets from its base at $n0000)"""
    rooms = dungeon.generate(L, MONSTERS)
    strs = Strings()

    def lvstr(text):
        return strs.add(text)            # an index for now: offsets later

    script = Script(lambda t: 0x8000 | lvstr(t))   # (fixed up below)
    # gather: the header's strings, the sentence banks, each room
    blobs = {}
    title = lvstr(L['title'])
    chap = lvstr(L['chapter'])
    arrive = lvstr(L['arrive'])
    banks = {k: [lvstr(t) for t in L[k]] for k in ('a', 'b', 'c')}
    names = {}
    room_recs = []
    hooks_of = []
    scen_of = []
    items_of = []
    boss = stairs = entry = None
    shop = 0
    for i, r in enumerate(rooms):
        s = r.special
        rec = dict(r=r)
        if s:
            rec['name'] = lvstr(s['name'])
            rec['desc'] = lvstr(s['desc'])
        else:
            rec['name'] = lvstr(r.name)
        room_recs.append(rec)
        if s and s['role'] == 'boss':
            boss = i
        if s and s['role'] == 'stairs':
            stairs = i
        if s and s.get('shop'):
            shop = s['shop']
        if i == 0:
            entry = i
    # boss's way in (the gate) and the far room for GOFAR
    bossparent = min((j for j in rooms[boss].exits.values()), key=lambda j: rooms[j].dist)
    # ---- hooks
    for i, r in enumerate(rooms):
        s = r.special
        hk = []
        if s:
            for key, ops in s.get('hooks', {}).items():
                if isinstance(key, tuple):
                    kind, noun = key
                else:
                    kind, noun = key, ''
                if kind == 'shop':
                    continue
                if kind == 'move':
                    v = VB[noun]
                    nkey = b'\0\0\0\0'
                else:
                    v = VB[HOOKVERB[kind]]
                    nkey = (noun.upper() + '    ')[:4].encode() if noun else b'\0\0\0\0'
                hk.append((v, nkey, script.compile(ops)))
        # the gate: on the way into the boss's room
        bs = rooms[boss].special
        if i == bossparent and bs.get('gate'):
            for d, j in r.exits.items():
                if j == boss:
                    gf = bs['gate']
                    if gf == 'LASTSEAL':
                        ops = [('ifflag', gf, [('default',)], [
                            ('ifhas', L['key'], [
                                ('print', 'You set the black key in the great door, and turn it. The last seal of Saint Aldric breaks with a sound like a bell cracking, and the door swings open on the deep.'),
                                ('set', gf), ('default',)],
                             [('print', bs['gatemsg']), ('block',)])])]
                    else:
                        ops = [('ifflag', gf, [('default',)], [('print', bs['gatemsg']), ('block',)])]
                    hk.append((VB[d], b'\0\0\0\0', script.compile(ops)))
        hooks_of.append(hk)
        sc = []
        if s:
            for noun, text in s.get('scenery', {}).items():
                sc.append(((noun.upper() + '    ')[:4].encode(), lvstr(text)))
        scen_of.append(sc)
        items_of.append([spec(t) for t in r.items])
    # ---- lay it out: header, rooms, banks, hooks, scenery, items, strings
    n = len(rooms)
    assert n <= 48
    data = bytearray(32 + n * 24)
    def here():
        return len(data)
    bank_off = {}
    for k in ('a', 'b', 'c'):
        bank_off[k] = here()
        for idx in banks[k]:
            data += bytes([0x80 | 0, 0])          # (fixed up: string refs)
    hook_off, scen_off, item_off = [], [], []
    script_fix = []                               # (offset in data of a PRINT's string ref)
    for i in range(n):
        if hooks_of[i]:
            hook_off.append(here())
            data += bytes(7 * len(hooks_of[i]) + 1)
        else:
            hook_off.append(0)
    scripts_at = []
    for i in range(n):
        offs = []
        for v, nkey, code in hooks_of[i]:
            offs.append(here())
            data += code
        scripts_at.append(offs)
    for i in range(n):
        if scen_of[i]:
            scen_off.append(here())
            for nkey, sidx in scen_of[i]:
                data += nkey + bytes(2)
            data += bytes(6)
        else:
            scen_off.append(0)
    for i in range(n):
        if items_of[i]:
            item_off.append(here())
            for b in items_of[i]:
                data += b
            data += bytes([0, 0, 0, 0])
        else:
            item_off.append(0)
    # the strings, packed with the shared pairs (glob['pairs'] set in pass 2)
    return dict(L=L, rooms=rooms, strs=strs, data=data, bank_off=bank_off, banks=banks,
                hooks_of=hooks_of, hook_off=hook_off, scripts_at=scripts_at, scen_of=scen_of,
                scen_off=scen_off, item_off=item_off, room_recs=room_recs, title=title, chap=chap,
                arrive=arrive, boss=boss, stairs=stairs, entry=entry, far=bossparent, shop=shop)


def finish_level(lv, packed, pairs_ok=True):
    """the level's data with its strings appended and every reference fixed"""
    L, rooms, data = lv['L'], lv['rooms'], lv['data']
    soff = []
    for b in packed:
        soff.append(len(data))
        data += b + b'\0'
    assert len(data) < 0x8000, 'level %d data too big' % L['num']

    def ref(idx):
        return 0x8000 | soff[idx]
    # sentence banks
    for k in ('a', 'b', 'c'):
        o = lv['bank_off'][k]
        for j, idx in enumerate(lv['banks'][k]):
            r = ref(idx)
            data[o + 2 * j:o + 2 * j + 2] = bytes([r >> 8, r & 255])
    # hooks: their tables, and the PRINT refs inside the scripts
    for i in range(len(rooms)):
        if not lv['hooks_of'][i]:
            continue
        o = lv['hook_off'][i]
        for k, (v, nkey, code) in enumerate(lv['hooks_of'][i]):
            so = lv['scripts_at'][i][k]
            data[o + 7 * k:o + 7 * k + 7] = bytes([v]) + nkey + bytes([so >> 8, so & 255])
            fix_script(data, so, len(code), ref)
    # scenery
    for i in range(len(rooms)):
        if not lv['scen_of'][i]:
            continue
        o = lv['scen_off'][i]
        for k, (nkey, idx) in enumerate(lv['scen_of'][i]):
            r = ref(idx)
            data[o + 6 * k + 4:o + 6 * k + 6] = bytes([r >> 8, r & 255])
    # the header
    h = bytearray(32)
    h[0:2] = b'HK'
    h[2] = L['num']
    h[3] = len(rooms)
    h[4] = lv['entry']
    h[5] = lv['stairs'] if lv['stairs'] is not None else 0xFF
    h[6] = lv['boss']
    h[7] = ITEMID[L['key']] if L.get('key') else 0
    for k, at in (('a', 8), ('b', 10), ('c', 12)):
        o = lv['bank_off'][k]
        h[at:at + 2] = bytes([o >> 8, o & 255])
    for at, idx in ((14, lv['title']), (16, lv['chap']), (18, lv['arrive'])):
        r = ref(idx)
        h[at:at + 2] = bytes([r >> 8, r & 255])
    h[20] = lv['far']
    wm = [MONID[m['name']] for m in MONSTERS if m['tier'] == L['num'] and not m['boss'] and not m['mirror']][:6]
    h[21:27] = bytes(wm + [0xFF] * (6 - len(wm)))
    h[27] = lv['shop']
    data[0:32] = h
    # the rooms
    for i, r in enumerate(rooms):
        rec = bytearray(24)
        rec[0] = (r.x << 4) | r.y
        for k, d in enumerate('NSEWUD'):
            if d in r.exits:
                rec[1 + k] = r.exits[d]
            elif d == 'U' and r.up and L['num'] > 1:
                rec[1 + k] = 0xFE
            elif d == 'U' and r.up:
                rec[1 + k] = 0xFE        # (level 1's: a hook stops it)
            elif d == 'D' and r.down:
                rec[1 + k] = 0xFE
            else:
                rec[1 + k] = 0xFF
        rec[7] = sum(1 << 'NSEWUD'.index(d) for d in r.locked)
        rec[8] = sum(1 << 'NSEWUD'.index(d) for d in r.secret)
        kind = 0
        s = r.special
        if s:
            kind |= 1
        if r.chest:
            kind |= 2
        if r.trapped:
            kind |= 4
        if r.up:
            kind |= 8
        if r.down:
            kind |= 0x10
        if s and s['role'] == 'boss':
            kind |= 0x20
        if s and s['role'] == 'vault':
            kind |= 0x40
        if s and s.get('shop'):
            kind |= 0x80
        rec[9] = kind
        rec[10] = r.trap
        if r.monster:
            rec[11] = MONID[r.monster[0]]
            rec[12] = r.monster[1]
        else:
            rec[11] = 0xFF
        nr = ref(lv['room_recs'][i]['name'])
        rec[13:15] = bytes([nr >> 8, nr & 255])
        if s:
            dr = ref(lv['room_recs'][i]['desc'])
            rec[15:17] = bytes([dr >> 8, dr & 255])
        else:
            rec[15:18] = bytes(r.sent)
        for at, o in ((18, lv['hook_off'][i]), (20, lv['item_off'][i]), (22, lv['scen_off'][i])):
            rec[at:at + 2] = bytes([o >> 8, o & 255])
        data[32 + 24 * i:32 + 24 * i + 24] = rec
    return bytes(data)


def fix_script(data, start, length, ref):
    """the PRINTs in a script hold string indices: make them references"""
    p = start
    end = start + length
    sizes = {0: 1, 1: 3, 2: 3, 3: 3, 4: 2, 5: 2, 6: 2, 7: 5, 8: 3, 9: 3, 10: 2, 11: 2, 12: 3, 13: 1,
             14: 2, 15: 1, 16: 3, 17: 2, 18: 3, 19: 3, 20: 2, 21: 2, 22: 1, 23: 2, 24: 1, 25: 1, 26: 1,
             27: 1, 28: 1, 29: 2, 30: 1, 31: 2, 32: 2}
    while p < end:
        op = data[p]
        if op == 1:
            idx = ((data[p + 1] << 8) | data[p + 2]) & 0x7FFF
            r = ref(idx)
            data[p + 1] = r >> 8
            data[p + 2] = r & 255
        p += sizes[op]


# ---------------------------------------------------------------------------
def main():
    os.makedirs(BUILD, exist_ok=True)
    glob = Strings()
    gid = {}

    def g(key, text):
        gid[key] = glob.add(text)
        return gid[key]
    # the shared strings
    for k, v in messages.MSGS.items():
        g('MS_' + k, v)
    for k in ('INTRO', 'LOWER_ASK', 'NAME_ASK', 'CLASS_ASK', 'STATS_HELP', 'READY', 'HELP', 'DEATH',
              'DEATH_ASK', 'VICTORY', 'VICTORY_TAMSIN', 'VICTORY_WENDEL', 'VICTORY_END', 'QUIT_ASK', 'SAVED',
              'RESTORED', 'NO_SAVE', 'SAVE_FAIL'):
        g('ST_' + k, getattr(story, k))
    for n, t in enumerate(story.DIARY):
        g('DIARY%d' % (n + 1), t)
    for it in ALLITEMS:
        g('IN_' + ident(it['name']), it['name'])
        if it.get('desc'):
            g('ID_' + ident(it['name']), it['desc'])
    plural = {'GIANT LEECH': 'GIANT LEECHES', 'DEEP DWARF': 'DEEP DWARVES', 'ANIMATED ARMOR': 'SUITS OF ANIMATED ARMOR',
              'MOUTH-MASS': 'MOUTH-MASSES', 'SPORE FOLK': 'SPORE FOLK', 'REFLECTION': 'YOUR REFLECTIONS'}
    for m in MONSTERS:
        g('MN_' + ident(m['name']), m['name'])
        g('MP_' + ident(m['name']), plural.get(m['name'], m['name'] + 'S'))
        g('MD_' + ident(m['name']), m['desc'])
    for c in CLASSES:
        g('CN_' + c['name'], c['name'])
        g('CB_' + c['name'], c['blurb'])
    for sp in SPELLS:
        g('SN_' + sp['name'], sp['name'])
        g('SX_' + sp['name'], sp['text'])
    for d in ('north', 'south', 'east', 'west', 'up', 'down'):
        g('DIR_' + d.upper(), d)
    for k, w in enumerate(['', 'a ', 'two ', 'three ', 'four ']):
        g('NUM%d' % k, w if w else ' ')
    for s in STATS:
        g('STAT_' + s, s)
    for k, e in enumerate(EGOW[1:] + EGOA[1:]):
        g('EGO_' + ident(e), e)
    for k, t in enumerate(['The floor gives way beneath you!', 'Darts hiss out of the walls!',
                           'A cloud of choking gas bursts up from the floor!',
                           'A blade swings out of the wall!']):
        g('TRAP%d' % k, t)
    # the levels (their strings gathered; laid out after packing)
    lvs = [build_level(L, glob) for L in LEVELS]
    # pack everything with one set of pairs
    allseqs = list(glob.items)
    for lv in lvs:
        allseqs += lv['strs'].items
    pairs, packed = bpe(allseqs)
    dp = depth(pairs)
    assert dp <= 18, 'pairs nest too deep: %d' % dp
    gpacked = packed[:len(glob.items)]
    k = len(glob.items)
    lvdata = []
    for lv in lvs:
        m = len(lv['strs'].items)
        lvdata.append(finish_level(lv, packed[k:k + m]))
        k += m
    raw = sum(len(s) + 1 for s in allseqs)
    pk = sum(len(s) + 1 for s in packed)
    # the shared text: index (3 bytes a string) then the strings
    n = len(gpacked)
    idx = bytearray()
    body = bytearray()
    at = 3 * n
    for b in gpacked:
        idx += bytes([at >> 16, (at >> 8) & 255, at & 255])
        body += b + b'\0'
        at += len(b) + 1
    text = bytes(idx + body)
    # the tables
    write_tables(gid, pairs)
    # assemble
    r = subprocess.run(['lwasm', '--format=decb', '-o', os.path.join(BUILD, 'hkgame.bin'),
                        '--list=' + os.path.join(BUILD, 'hkgame.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, 'hollow.sym'), 'hollow.asm'],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        print(r.stdout[-6000:], r.stderr[-3000:])
        sys.exit(1)
    sym = syms()
    assert sym['STATEEND'] <= sym['lowcode'], 'the state runs into the low code: $%04X' % sym['STATEEND']
    assert sym['lowend'] <= 0x2600, 'the low code runs past $25FF (BASIC\'s loader line): $%04X' % sym['lowend']
    assert sym['progend'] <= 0x8000, 'the code runs past $8000: $%04X' % sym['progend']
    # the disk
    d = disk.blank()
    bas = '10 CLEAR 200,&H29FF:LOADM"HKGAME":EXEC\r'          # (the game sets the Nano's speed itself)
    disk.put(d, 'HOLLOW', 'BAS', bas.encode(), 0, True)
    disk.put(d, 'HKGAME', 'BIN', open(os.path.join(BUILD, 'hkgame.bin'), 'rb').read(), 2, False)
    assert len(text) <= 0x4000, 'the shared text will not fit a CoCo 2 ($8000-$BFFF): %d' % len(text)
    for L, ld in zip(LEVELS, lvdata):
        assert len(ld) <= 0x3F00, 'level %d will not fit a CoCo 2 ($C000-$FEFF)' % L['num']
    import titleart
    disk.put(d, 'HKTITLE', 'DAT', records([((0xFF << 16) | 0xC000, titleart.main())]), 1, False)
    disk.put(d, 'HKTEXT', 'DAT', records([(0, text)]), 1, False)
    for L, ld in zip(LEVELS, lvdata):
        disk.put(d, 'HKLEV%02d' % L['num'], 'DAT', records([(L['num'] << 16, ld)]), 1, False)
    disk.put(d, 'HKSAVE', 'DAT', bytes(9 * 256), 1, False)
    open(os.path.join(BUILD, 'hollow.dsk'), 'wb').write(d)
    open(os.path.join(HERE, 'HOLLOW%d.DSK' % VERSION), 'wb').write(d)
    free = sum(1 for gr in d[disk._off(17, 2):disk._off(17, 2) + 68] if gr == 0xFF)
    print('text: %d strings, %d bytes -> %d packed (%.0f%%), pairs nest %d deep' % (
        len(allseqs), raw, pk, 100.0 * pk / raw, dp))
    print('shared text %d bytes; levels %s bytes' % (len(text), ' '.join(str(len(x)) for x in lvdata)))
    print('state $1000-$%04X (save %d bytes), code $%04X-$%04X and $2A00-$%04X (tables from $%04X); disk %d granules free' % (
        sym['STATEEND'], sym['SAVELEN'], sym['lowcode'], sym['lowend'], sym['progend'], sym['CLASSTAB'], free))


def records(parts):
    out = bytearray()
    for a, blob in parts:
        step = 0x4000
        for k in range(0, len(blob), step):
            chunk = blob[k:k + step]
            out += bytes([(a + k) >> 16, ((a + k) >> 8) & 255, (a + k) & 255]) + len(chunk).to_bytes(2, 'big')
            out += bytes([0]) + chunk
    out += b'\0\0\0\0\0\0'
    return bytes(out)


def syms():
    out = {}
    for l in open(os.path.join(BUILD, 'hollow.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


def fcb(vals, per=16):
    return ['        fcb     ' + ','.join(str(v) for v in vals[i:i + per]) for i in range(0, len(vals), per)] or []


def fdb(vals, per=8):
    return ['        fdb     ' + ','.join(str(v) for v in vals[i:i + per]) for i in range(0, len(vals), per)] or []


def write_tables(gid, pairs):
    T = ['; tables.asm -- made by build.py: do not edit (it follows the code)']
    eq = lambda n, v: T.append('%-16s equ     %s' % (n, v))
    for k, v in gid.items():
        if k.startswith(('MS_', 'ST_')):
            eq(k, v)
    # ---- classes
    for n, c in enumerate(CLASSES):
        eq('CL_' + c['name'], n)
    for name, off in (('CL_NAME', 0), ('CL_HD', 2), ('CL_BABN', 3), ('CL_BABD', 4), ('CL_ARMOR', 5),
                      ('CL_SHIELD', 6), ('CL_WEAP', 7), ('CL_SPSTAT', 8), ('CL_PRIME', 9), ('CL_KIT', 14),
                      ('CL_BLURB', 16), ('CL_SIZE', 18)):
        eq(name, off)
    T.append('CLASSTAB')
    for n, c in enumerate(CLASSES):
        T += fdb([gid['CN_' + c['name']]])
        T += fcb([c['hd'], c['bab'][0], c['bab'][1], c['armor'], 1 if c['shield'] else 0, c['weap'],
                  STATS.index(c['sp']) if c['sp'] else 255] + [STATS.index(s) for s in c['prime']])
        T += fdb(['KIT%d' % n, gid['CB_' + c['name']]])
    for n in range(6):
        T.append('KIT%d' % n)
        b = b''.join(spec(t) for t in KITS[n]) + b'\0'
        T += fcb(list(b))
    # ---- spells: LV (one a class), NAME, COST, EFF, TEXT
    SE = ['missile', 'sleep', 'shield', 'fireball', 'haste', 'lightning', 'disint', 'bless', 'barkskin',
          'hold', 'smite', 'flamestrike', 'volley', 'cure', 'heal', 'teleport']
    for n, e in enumerate(SE):
        eq('SE_' + {'barkskin': 'BARK', 'flamestrike': 'FLAME'}.get(e, e.upper()), n)
    for name, off in (('SP_LV', 0), ('SP_NAME', 6), ('SP_COST', 8), ('SP_EFF', 9), ('SP_TEXT', 10),
                      ('SP_SIZE', 12)):
        eq(name, off)
    eq('NSPELL', len(SPELLS))
    T.append('SPELLTAB')
    for sp in SPELLS:
        T += fcb([sp['who'].get(c, 0) for c in range(6)])
        T += fdb([gid['SN_' + sp['name']]])
        T += fcb([sp['cost'], SE.index(sp['eff'])])
        T += fdb([gid['SX_' + sp['name']]])
    # ---- monsters
    for n, m in enumerate(MONSTERS):
        eq('M_' + ident(m['name']), n)
    for name, val in (('MF_UNDEAD', MF_UNDEAD), ('MF_DEMON', MF_DEMON), ('MF_BEAST', MF_BEAST),
                      ('MF_GIANT', MF_GIANT), ('MF_FIRE', MF_FIRE), ('MF_MINDLESS', MF_MINDLESS),
                      ('MF_BOSS', MF_BOSS), ('MF_GHOST', MF_GHOST)):
        eq(name, val)
    for n, s in enumerate(['NONE', 'POISON', 'PARALYZE', 'DRAIN', 'BREATH', 'REGEN', 'SPELL', 'STEAL']):
        eq('SA_' + s, n)
    for name, off in (('MO_NAME', 0), ('MO_PLUR', 2), ('MO_DESC', 4), ('MO_TIER', 6), ('MO_HD', 7),
                      ('MO_AC', 8), ('MO_ATK', 9), ('MO_DN', 10), ('MO_DS', 11), ('MO_DP', 12), ('MO_N', 13),
                      ('MO_FLAGS', 14), ('MO_SA', 15), ('MO_XP', 16), ('MO_TC', 18), ('MO_BOSSHP', 19),
                      ('MO_GROUP', 21), ('MO_ART', 22), ('MO_SIZE', 23)):
        eq(name, off)
    T.append('MONTAB')
    for m in MONSTERS:
        nm = ident(m['name'])
        T += fdb([gid['MN_' + nm], gid['MP_' + nm], gid['MD_' + nm]])
        dn, ds, dp = m['dmg']
        T += fcb([m['tier'], m['hd'], m['ac'], m['atk'], dn, ds, dp, m['n'], m['flags'], m['sa']])
        T += fdb([m['xp']])
        T += fcb([m['tc']])
        T += fdb([m['hp'] if m['boss'] or m['mirror'] else 0])
        T += fcb([(m['group'][0] << 4) | m['group'][1], m['art']])
    # ---- items
    for n, c in enumerate(['WEAPON', 'ARMOR', 'SHIELD', 'RING', 'AMULET', 'POTION', 'SCROLL', 'WAND', 'GEM',
                           'ART', 'FOOD', 'KEY', 'QUEST', 'MISC']):
        eq('IC_' + c, n)
    for n, e in enumerate(EF):
        eq('EF_' + EFNAME.get(e, e.upper()), n)
    for name, val in (('WK_LIGHT', WK_LIGHT), ('WK_BLADE', WK_BLADE), ('WK_BLUNT', WK_BLUNT),
                      ('WK_HEAVY', WK_HEAVY), ('WK_BOW', WK_BOW), ('WK_STAFF', WK_STAFF), ('IF_TWO', 1),
                      ('IF_MISSILE', 2)):
        eq(name, val)
    for n, e in enumerate(EGOW):
        if e:
            eq('EGO_' + e, n)
    eq('NEGOW', len(EGOW))
    eq('NEGOA', len(EGOA))
    for name, off in (('IT_NAME', 0), ('IT_CLASS', 2), ('IT_DN', 3), ('IT_KIND', 3), ('IT_DS', 4),
                      ('IT_DP', 5), ('IT_WK', 6), ('IT_FLAGS', 7), ('IT_AC', 8), ('IT_DEXCAP', 9),
                      ('IT_VAL', 10), ('IT_TIER', 12), ('IT_EFF', 13), ('IT_DESC', 14), ('IT_SIZE', 16)):
        eq(name, off)
    for name, n in ITEMID.items():
        eq('I_' + ident(name), n)
    gem0 = ITEMID[GEMS[0][0]]
    art0 = ITEMID[ARTS[0][0]]
    eq('I_GEM0', gem0)
    eq('I_ART0', art0)
    T.append('ITEMTAB')
    T += fcb([0] * 16)                       # (id 0: nothing)
    for it in ALLITEMS:
        nm = ident(it['name'])
        T += fdb([gid['IN_' + nm]])
        if it['ic'] == IC_WEAPON:
            dn, ds, dp = it['dmg']
        elif it['ic'] == IC_ARMOR:
            dn, ds, dp = it['kind'], 0, 0
        elif it['ic'] == IC_WAND:
            dn, ds, dp = it['charges'][0], it['charges'][1], 0
        else:
            dn = ds = dp = 0
        flags_ = (1 if it.get('two') else 0) | (2 if it.get('missile') else 0)
        T += fcb([it['ic'], dn, ds, dp, it.get('wk') or 0, flags_, it.get('ac') or 0,
                  it.get('dexcap') if it['ic'] == IC_ARMOR else 9])
        T += fdb([it['val']])
        eff = it.get('eff') or ('ration' if it['name'] == 'RATION' else 'none')
        T += fcb([min(255, it['tier']), EF.index(eff)])
        T += fdb([gid.get('ID_' + nm, 0)])
    # loot: kinds, odds, lists
    LK = ['POTION', 'SCROLL', 'RATION', 'GEM', 'ART', 'WEAPON', 'ARMOR', 'JEWEL', 'WAND']
    for n, k in enumerate(LK):
        eq('LK_' + k, n)
    T.append('LOOTODDS')
    T += fcb([28, 40, 54, 70, 76, 86, 93, 97, 255])
    T.append('TCCHANCE')
    T += fcb([0, 20, 35, 50, 65, 80, 100])
    lists = {'POTION': [IC_POTION], 'SCROLL': [IC_SCROLL], 'WEAPON': [IC_WEAPON], 'ARMOR': [IC_ARMOR, IC_SHIELD],
             'JEWEL': [IC_RING, IC_AMULET], 'WAND': [IC_WAND]}
    T.append('LOOTLISTS')
    T += fdb(['LL_' + k if k in lists else 0 for k in LK])
    for k, ics in lists.items():
        T.append('LL_' + k)
        vals = []
        for it in ITEMS:
            if it['ic'] in ics and it['name'] not in ('ROBE',):
                vals += [ITEMID[it['name']], it['tier']]
        T += fcb(vals + [255])
    top = lambda L, t: min(L, 3 + t * L // 10)
    T.append('GEMTOP')
    T += fcb([top(len(GEMS), t) for t in range(11)])
    T.append('ARTTOP')
    T += fcb([top(len(ARTS), t) for t in range(11)])
    T.append('EGOW')
    T += fdb([0] + [gid['EGO_' + ident(e)] for e in EGOW[1:]])
    T.append('EGOA')
    T += fdb([0] + [gid['EGO_' + ident(e)] for e in EGOA[1:]])
    # shops, gifts, the experience table
    T.append('SHOPTAB')
    T += fdb(['SHOP%d' % n for n in range(len(SHOPS))])
    for n, sh in enumerate(SHOPS):
        T.append('SHOP%d' % n)
        for name, price in sh:
            T += fcb([ITEMID[name], price >> 8, price & 255])
        T += fcb([0])
    T.append('GIFTTAB')
    for st in range(3):
        for c in range(6):
            T += fcb(list(spec(GIFTS[c][st])))
    T.append('XPTAB')
    T += fdb(XP_TABLE)
    eq('MAXLEV', MAXLEV)
    # verbs
    for k, v in VB.items():
        eq('VB_' + k, v)
    T.append('VERBTAB')
    for k, h, words in VERBS:
        for w in words:
            T += fcb([len(w)] + [ord(ch) for ch in w] + [VB[k]])
    T += fcb([0])
    T.append('VERBJ')
    T += fdb([h for k, h, words in VERBS])
    # flags, small string tables, the pairs
    for k, v in FLAGS.items():
        eq('FL_' + k, v)
    T.append('DIRNAMES')
    T += fdb([gid['DIR_' + d] for d in ('NORTH', 'SOUTH', 'EAST', 'WEST', 'UP', 'DOWN')])
    T.append('NUMWORDS')
    T += fdb([gid['NUM%d' % k] for k in range(5)])
    T.append('STATNAME')
    T += fdb([gid['STAT_' + s] for s in STATS])
    T.append('TRAPMSG')
    T += fdb([gid['TRAP%d' % k] for k in range(4)])
    T.append('DIARYSTR')
    T += fdb([gid['DIARY%d' % (k + 1)] for k in range(10)])
    T.append('BPEPAIRS')
    T += fcb([v for p in pairs for v in p])
    T.append('TABLEEND')
    open(os.path.join(HERE, 'tables.asm'), 'w').write('\n'.join(T) + '\n')


if __name__ == '__main__':
    main()
