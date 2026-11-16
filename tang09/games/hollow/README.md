# THE HOLLOW KING

*Beneath Greyhollow Abbey* -- a single-player text adventure in the spirit of
Dungeons & Dragons, for the CoCo Nano and a real 64K CoCo 2. One deep
dungeon, ten levels, and a story told chapter by chapter.

```
RUN"HOLLOW"
```

It needs Disk Extended Color BASIC and either:

- **a CoCo Nano**: the text and every level go into its 1 MB of extended
  memory (`$FF50`), each read from the disk once, and the game runs at double
  speed (it sets the SAM's R1 itself); or
- **a real CoCo 2 with 64K**: the shared text goes into the 16K of RAM under
  Color BASIC (`$8000`), and the current level into the 16K under Disk BASIC
  (`$C000`), read again from the disk at each stair. The ROMs stay in use;
  the game switches to all-RAM only for the moment it reads a byte. A 16K or
  32K CoCo is told it needs 64K.

The game finds out which by itself. It starts on a title picture (PMODE 4,
buff on black), shown while the text loads; press a key when the drive stops.

## The story

For three hundred years the bell of Greyhollow Abbey rang the hours over the
village of Ashwick. Three nights ago it stopped. The dead walk, the wells run
black, and every child dreams of a king made of bones counting backward from
ten. You go down into the abbey's crypt to find out why, and keep going:
through the ossuary of the founders, the drowned cisterns, the goblin warrens,
an old dwarf-hold, a forest of giant fungus, the buried court of a dead
city, the forge where its king's crown was made, a labyrinth of mirrors, and
at last the Pit.

Each level is a chapter, and the voice counts down as you reach it. On the
way are Brother Aldous, Mother Wick the ghostly pedlar, a captive girl from the
village, a dwarf-smith's ghost, a weeping queen, the pages of a young monk's
diary that tell how it all went wrong, and the three pieces of a broken
bell. Some of what you do changes how it ends.

## Making a hero

You pick a name and a calling, and your abilities (STR, DEX, CON, INT, WIS)
are rolled -- 4d6, the lowest dropped -- with the best rolls given to what
your calling needs most. ENTER keeps them, R rolls again.

Each level up adds the hit die's average, rounded up, plus your CON bonus
(a d10 gives 6, a d8 5, a d6 4), so no hero is left thin by bad rolls.

| Calling | Hit die | Armour | Strengths |
|---|---|---|---|
| Fighter | d10 | any, shield | hits hardest; two blows a round from 7th level; RALLY (second wind) |
| Paladin | d10 | any, shield | SMITE evil twice a rest, LAY on hands; prayers from 3rd level; the dead fear them |
| Ranger | d10 | light/medium | two shots a round with a bow; deadly to beasts and giants; woodland prayers from 3rd |
| Cleric | d8 | medium, shield | healing and holy SMITE from 1st level; TURN the dead; mace and shield |
| Thief | d8 | light | backstab from surprise; a second light blade from 5th; dodges; opens locks; always gets away; more gold |
| Mage | d6 | none | MISSILE and SHIELD from 1st level, then SLEEP, FIREBALL, HASTE, LIGHTNING, TELEPORT, DISINTEGRATE |

**Balance.** The classes were balanced in `sim.py`, which plays the whole
game thousands of times a class with the same arithmetic as the engine
(`model.py`): with a deliberately plain player, every class wins about half
its games or more (49-66%), and they die in different places. A real player,
who can save, flee and choose, does better.

## Playing

Type commands of a word or two and press ENTER.

| | |
|---|---|
| `N S E W U D` | move (or NORTH, ... DOWN, GO WEST) |
| `LOOK`, `LOOK AT x` (`X x`) | the room; something in it, carried, or the foe |
| `GET x`, `GET ALL`, `DROP x` | |
| `EQUIP x`, `REMOVE x` | wield or wear (your calling decides what is allowed) |
| `DRINK`, `EAT`, `READ`, `USE`, `THROW` | potions, rations, scrolls and diary pages, wands, holy water |
| `CAST` | lists your spells; `CAST FIREBALL` |
| `ATTACK` (`A`), `FLEE` | in a fight; a move in a fight is an attempt to flee |
| `SEARCH`, `OPEN CHEST`, `UNLOCK`, `PICK`, `BASH` | hidden doors, chests, locked doors |
| `TALK`, `PRAY`, `PULL`, `RING`, `SAY`, `FORGE` | when the room suggests it |
| `REST` | heals you whole if nothing is near (but something may come) |
| `LIST`, `BUY`, `SELL` | with Mother Wick |
| `RALLY`, `SMITE`, `LAY`, `TURN` | your calling's own powers |
| `SAVE`, `RESTORE` | the game on the disk (HKSAVE.DAT) |
| `CASE` | true lower case on or off |
| `HELP`, `SCORE`, `QUIT` | |

**Hot keys**, at the prompt, no ENTER: **CLEAR** (Home on a PC keyboard) shows
the map of what you have explored -- `@` you, `<` the way up, `>` the way down,
`$` the merchant, `?` a room you have only seen a door to, `+` a locked door --
and **@** shows the character sheet: level and experience, abilities, to-hit
and damage, what you wield and wear, gold, treasure and its worth, and the
magic you carry, then your pack. `I` lists the pack.

**The pack** holds 40 things. Potions, scrolls, rations, gems and treasures of
the same kind share one place, shown with how many there are --
`POTION OF HEALING (3)` -- and DROP, SELL, DRINK and READ take one at a
time.

**Lower case.** At the start the game asks whether to show true lower case.
Say yes on a CoCo 2 with the MC6847T1 (most later "B" boards), or on a Nano
with the T1 chosen in SETTINGS: the text is then in real small letters (the
T1's lower case, switched on with GM0). Without it
everything shows in capitals. `CASE` switches at any time.

Monsters get tougher, and treasure richer, the deeper you go: every level has
its own monsters, its own boss guarding the stair down, a locked vault (its
key is somewhere on the level), a hidden room, chests, traps and wandering
bands. Magic weapons and armour come with enchantments (+1 to +3) and egos
(flaming, frost, holy, venom, vampiric; armour of fire warding), and most of
what drops is something your calling can use. Three vaults hold a gift chosen
for your calling.

## Files

| | |
|---|---|
| `titleart.py` | draws the title picture (`build/title.png` to look at) |
| `story.py`, `levels_a.py`, `levels_b.py`, `messages.py` | all the words: the story, the ten levels and their special rooms, the engine's messages |
| `rules.py` | classes, spells, monsters (stats derived from tier and role), items |
| `model.py`, `sim.py` | the rules' arithmetic, and the balance simulator |
| `dungeon.py` | lays out each level (fixed seeds: the same every build) |
| `build.py` | packs the text (byte-pair codes, 90 KB to 51 KB), compiles the rooms' scripts, writes `tables.asm`, assembles, makes the disk |
| `hollow.asm` and the `.asm` files it includes | the 6809 engine (see `hollow.asm`'s header) |
| `harness.py`, `test_story.py`, `test_features.py`, `playthrough.py` | tests in cocomini |

`python3 build.py` makes `build/hollow.dsk` and `HOLLOW<n>.DSK`:

| On the disk | |
|---|---|
| `HOLLOW.BAS` | the loader |
| `HKGAME.BIN` | the engine: code and tables at `$2A00`-`$7FFF`, and the rooms' scripts, the hero's making and the disk code at `$1900`-`$25FF` |
| `HKTITLE.DAT` | the title picture, 6144 bytes, read to `$C000` |
| `HKTEXT.DAT` | the shared text (under 16K), read at start-up into the extended memory at `$00000` (a Nano) or the RAM at `$8000` (a CoCo 2) |
| `HKLEV01.DAT` ... `HKLEV10.DAT` | each level (rooms, scripts, its own words; each under `$3F00` bytes): into the extended memory at `$n0000` the first time it is reached, or into the RAM at `$C000` each time (a CoCo 2) |
| `HKSAVE.DAT` | one granule, written in place by SAVE |

The game keeps Color BASIC and Disk BASIC switched in: their keyboard routine,
their disk routine (DSKCON) and their interrupt. Its state is at
`$1000`-`$1883` (the graphics pages Disk BASIC leaves free), 1444 bytes of it
saved; the second part of the engine sits above it, below the loader's
BASIC line at `$2601`.

## Tests

All in cocomini (`../../basic/tools/cocomini`), with its disk and extended
memory:

```bash
python3 test_features.py    # save/restore, lower case, hot keys, every class's powers, items, fleeing, death
python3 test_story.py       # the whole story, all ten levels, to the ending (the hero made tough)
python3 test_story.py --coco2   # either test with --coco2: no extended memory, the data under the ROMs
python3 playthrough.py 1    # an honest game by a plain bot (1-6: the class)
python3 sim.py 1000         # the balance simulator
```
