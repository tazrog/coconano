# THE SUNCROWN — an adventure for the CoCo Nano

An action adventure in the style of the 1986 game The Legend of Zelda. A
hero crosses a land of screens that slide one into the next. He finds a
sword in a cave and goes down into dungeons for the three shards of the Sun
Crown. With all three he opens the gate of the Shadow King's keep.

The way it plays follows the original's: its screens, rooms, foes, items,
colours and sounds. The pictures, the tunes, the map and the name are this
game's own.

It needs a CoCo Nano: the extended memory holds the world, the music and
the sprites.

## Playing it

1. Copy **`SUNCROWN1.DSK`** (the number is the version, shown on the title)
   into the `DISKS` folder of the Nano's microSD card. Mount it in drive 0.
   The disk must not be write-protected, because the game is saved on it.
2. In Disk Extended Color BASIC: **`RUN"SUNCROWN"`**.
3. The status lines use the artifact colours, so SETTINGS → ARTIFACT COLOR
   must be PHASE A or PHASE B, not OFF.

It reads the world off the disk, then makes its music and sprites in the
extended memory; the dots on the loading screen count the music. Then the
title comes up.

| On the title | |
|---|---|
| **Space bar** | a new game |
| **ENTER** | the saved game (shown when the disk holds one) |

The game is played on the keyboard only.

| In play | |
|---|---|
| **arrows** | walk |
| **Space bar** or **A** | the sword |
| **B**, **Z** or **X** | the item chosen for B |
| **ENTER** | the things carried: choose the item for B |

## The game

- **The land** is 8 screens across by 6 down: meadow in the south, forest
  in the west, a lake in the east and mountains in the north. Walking off a
  screen's edge slides the next one in. The map in the status lines shows
  where the hero is.
- **The sword** comes from the old man in the cave beside the starting
  screen. With every heart full, the sword's blow also flies on as a beam.
- **Caves:** the old man's sword, a shop, a secret cave behind a cracked
  rock wall (a bomb opens it), the blade of light for a hero with five
  hearts, a fairy who fills every heart, and a heart container. To buy
  something in the shop, touch it with enough rupees.
- **Dungeons:** the forest's, the island's in the lake and the mountain's.
  Locked doors take a key. Shut doors open when the room's foes are gone,
  and some keys and treasures appear only then. Cracked walls open to a
  bomb. Each dungeon holds an item (the boomerang, the bow), a great foe
  guarding a heart container, and a shard of the Sun Crown. Taking the
  shard leads out.
- **Items for B:** the boomerang stuns foes (keese and gels die of it) and
  fetches things it touches. Bombs cost nothing to use, but there are only
  as many as carried. Each arrow costs a rupee.
- **Foes:** octoroks spit rocks; moblins shoot arrows; tektites hop; keese
  flit; gels creep and stop; stalfos wander; goriyas throw boomerangs;
  ropes charge when the hero is in line. The great foes:
  - the dragon breathes three fireballs at once;
  - the spider can be hurt only while its eye is open;
  - the wyrm roams its hall;
  - the Shadow King leaps about his hall throwing fire.
- **The shield** turns rocks and arrows that meet the hero face on, unless
  he is thrusting the sword.
- **Hearts:** a touch or a shot takes half a heart or more. With a heart
  or less left, a warning beeps. With none left, the game is over:
  - **CONTINUE** goes on from the start of the land with three hearts,
    keeping everything found;
  - **SAVE** writes the game to the disk;
  - **QUIT** goes to the title, where **ENTER** goes on with the game.

## The screen

128 × 192 in four colours.

- The playfield is CG6 colour set 0: green, yellow, blue and red.
- The status lines above it are RG6 seen as artifact colours: black,
  blue, orange and white. The horizontal-sync interrupt changes the mode
  at their edge in every field.

Two pages are used: one is drawn while the other is shown. A screen's tiles
are drawn once into a background buffer. Each picture puts the background
back under last time's sprites, then draws them again. Sprites are 8 × 14,
kept in the extended memory in all four of their positions within a byte.

The same interrupt plays the sound, a sample a line. The music is three
voices, made from notes by the 6809 at start-up and kept in the extended
memory. A fourth voice plays the sound effects over it.

## Building

```bash
python3 build.py
```

This writes `build/suncrown.dsk`, `SUNCROWN1.DSK` and `build/land.png`, a
picture of the whole land. It needs `lwasm` and `../../tools/dsk.py`.

| File | What it holds |
|---|---|
| `sc.asm` | start-up, the machine set-up, the interrupt and the main loop |
| `game.asm` | the rules, the hero, screens, caves and dungeons |
| `foes.asm` | the actors: the foes, shots, weapons and things |
| `screen.asm` | tiles, slides, the status lines and text |
| `sprite.asm` | drawing sprites and the background put back under them |
| `title.asm` | the title, the things carried, the game-over page, the ending, caves' words, saving |
| `sound.asm` | music playback, effects and the mixer |
| `load.asm` | the data file and the saved game, through Disk BASIC's DSKCON |
| `input.asm` | the keyboard |
| `art.py` | tiles, sprites and dungeon palettes |
| `world.py` | the land, the caves and the dungeons |
| `music.py` | the tunes and the sound effects |

On the disk:

| File | What it holds |
|---|---|
| `SUNCROWN.BAS` | the game's loader |
| `SCGAME.BIN` | the game |
| `SCDATA.DAT` | the world, the tile sets, the music's notes and the sprites' rows |
| `SCSAVE.DAT` | the saved game, one sector |

## Testing

```bash
python3 test_suncrown.py
```

The tests play the game in `cocomini` (`../../basic/tools`) from its disk.
Some start from the title. Others start as a saved game at a chosen place
on the land. Each one presses keys and reads the results back from memory:

- the cave and the sword;
- a screen slide and a fight;
- a dungeon's locked doors, the dragon, its heart container and the shard;
- the things carried, the boomerang and bombs;
- game over, SAVE and CONTINUE;
- the shop;
- a bomb on the cracked wall, and the secret cave;
- the gate, the Shadow King and the ending;
- every kind of foe moving.

`drive.py` holds the helpers for the tests, and `harness.py` runs the
emulator.
