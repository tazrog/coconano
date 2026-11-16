# SWARM — a convoy of aliens for the CoCo Nano

A shooting game in the style of the 1979 arcade game Galaxian. A convoy of
46 aliens sways across the top of the screen, beating its wings, and its
aliens peel off and dive at the ship below, turning as they fly and firing
as they come. A flagship brings its hornets with it as an escort.

The way it plays follows the arcade game's, and so do its kinds of alien,
its colours and its sounds. The pictures, the sounds and the tunes are this
game's own, and so is its name.

## Playing it

1. Copy **`SWARM1.DSK`** (the number is the version, shown on the title) into
   the `DISKS` folder of the Nano's microSD card, and mount it in drive 0
   (the disk must not be write-protected: the hall of fame is saved on it).
2. In Disk Extended Color BASIC: **`RUN"SWARM"`**.
3. The colours are the artifact colours: SETTINGS → ARTIFACT COLOR must be
   PHASE A or PHASE B, not OFF. On the title, **C** swaps blue and orange if
   they come out the wrong way round.

It reads its pictures and its sounds off the disk into the extended memory
(about ten seconds), then the title comes up: the score table, taking turns
with the hall of fame.

| On the title | |
|---|---|
| **Space bar** | a game on the keyboard |
| **Fire** (right stick) | a game on the joystick |
| **C** | blue and orange swapped |

| | Keyboard | Joystick |
|---|---|---|
| move | **←** / **→** | right stick across |
| fire | **space bar** | the right stick's button |

In a joystick game the keys still work too.

## The rules

- **The convoy:** 2 flagships, 6 hornets (orange), 8 emissaries (purple:
  blue and orange on alternate lines) and 30 drones (blue). It sways from
  side to side, its rows' wings beating one after another.
- **Diving:** single aliens peel off the edges of the convoy, loop out
  over the top and dive at the ship, steering for it until they are close
  and firing a shot or two on the way. Every few seconds a flagship comes
  with up to two hornets beside it. An alien that misses goes off the
  bottom of the screen, comes back in at the top and drops into its place.
  When six or fewer are left they all come, over and over, without going
  home.
- **The ship** has one missile, which waits on its nose: another cannot be
  fired until it has hit something or left the top of the screen. The ship
  is lost to an alien's shot or to an alien flying into it; the aliens out
  then go home, and the next ship comes.
- **Points:**

  | | In the convoy | Charging |
  |---|---|---|
  | drone | 30 | 60 |
  | emissary | 40 | 80 |
  | hornet | 50 | 100 |
  | flagship | 60 | 150 alone, 200 with one hornet beside it, 300 with two |

  A charging flagship whose hornets were both shot first is worth **800**
  (300 if it had one and it was shot first). A flagship's points are shown
  where it was hit.
- **Waves:** the convoy cleared, the next comes at once, its aliens quicker,
  more of them out at a time and shooting more; a flag is added at the
  bottom right for each wave.
- **Ships:** three, and a fourth at 7,000 points.
- **The hall of fame** keeps the ten best scores with three initials, on
  the disk. A score good enough for it asks for the initials: up and down
  change the letter, the space bar (or the button) takes it.

## What it takes from the Nano

SWARM needs the Nano's extended memory (at `$FF50`); without it, it says so
and stops. It runs the machine in 64K mode (SAM TY), the 6809 at 1.79 MHz
(SAM R1), and draws on three pages in turn, each going on the screen at a
field sync. The rules step 30 times a second; a picture is drawn after each,
about 28 a second.

### The picture

RG6, 256 × 192, seen as artifact colours: 128 colour pixels across, black,
blue, orange and white. It is the only VDG mode with black space and colour
in it (the four-colour modes have no black). Lines 16–183 are the playfield,
with the scores above and the ships in reserve and the flags below.

- **The stars** drift down the screen behind everything, a quarter of them
  out at a time.
- **The convoy** is compiled code: each alien's drawing is a routine of
  stores. Its columns are 8 pixels (two bytes) apart, so the whole convoy
  is one shift and each row one frame: a row costs one look-up, then a call
  for each alien in it. Its band of lines is cleared whole before each
  picture.
- **An alien out of the convoy** faces where it flies, one of 16 headings.
  `build.py` turns the level-winged frame on a grid of physical squares (a
  colour pixel is two lines wide), and the turned frames are bytes in the
  extended memory, copied in and or-ed onto the page. A second copy with
  blue and orange swapped serves phase B.

### The sound

The HS interrupt plays a sample each scan line (15.7 kHz) from the 256-byte
page its own `LDA` names.

- **The swarm's hum** is eight pages of their own, each a whole number of
  the buzz's periods: two buzzes (123 and 184 Hz, the quicker once a dozen
  aliens are left) at four loudnesses. Once a field the page is changed,
  which is the throb. Nothing is copied while only the hum plays.
- **Every other sound** plays from the sound ring, filled from the extended
  memory: the missile, a diving alien's whistle, a hit, a flagship hit, the
  ship blown up, the extra ship, the convoy cleared and the start's
  fanfare. A sound starts only over one that matters no more than it does;
  when it ends the hum comes back.

### The hall of fame on the disk

`SWSCORES.DAT` is one sector: `SWHF`, the ten entries (3 bytes of BCD
score, 3 initials), and a byte that makes the sector sum to zero. It is read
at start-up and written back in place, through Disk BASIC's own sector
routine, when a new name goes in.

## Building and testing

    python3 build.py        # build/swarm.dsk, and SWARM<n>.DSK
    python3 test_swarm.py   # the rules, played in cocomini

`build.py` needs `lwasm`, numpy and `../../tools/dsk.py`; it makes the
pictures, the turned aliens, the sounds, the hum's pages and every table
(`data.asm`, `spr.asm`), assembles the game, and writes the disk:

| File on the disk | |
|---|---|
| `SWARM.BAS` | the loader: double speed, `CLEAR 200,&H29FF`, `LOADM"SWGAME"`, `EXEC` |
| `SWGAME.BIN` | the game, at `$2A00` |
| `SWDATA.DAT` | records for the extended memory: an address (3 bytes), a count (2), a format (1), the bytes |
| `SWSCORES.DAT` | the hall of fame |

`test_swarm.py` starts the game off the disk as the board does and plays it
through the keyboard and the right stick, setting scenes by writing the
convoy, the aliens out of it and the shots into memory:

- **Setting up:** the loading, the title, the start.
- **The ship:** moving, the missile in the convoy and up a gap.
- **Scoring:** every kind of alien diving, the flagship's four values (and
  its points shown), the escorts shot first.
- **The aliens:** the dives from the edges, a flagship's attack, the return
  to the convoy, the last few coming again and again.
- **Losing ships and waves:** the ship lost to a shot and to an alien, a
  wave cleared, the fourth ship.
- **The hall of fame** written to a copy of the disk and read back.
- **The machine:** the pace, the stick, the colour swap, the hum and the
  ring, nothing left behind on any page, and a start over memory that is
  not all zero.

It needs `basic/tools/cocomini` and your own Disk Extended Color BASIC ROMs
in `basic/build` (`ref16k.rom`, `disk11.rom`).

| Source | |
|---|---|
| `sw.asm` | start-up, the machine, the HS interrupt, the pages, the main loop |
| `draw.asm` | the picture: the lists, the stars, the convoy, the aliens out, the shots, the ship, the explosions, the scores, text |
| `game.asm` | the rules: the ship and its missile, hits and points, losing a ship, waves |
| `alien.asm` | the convoy and the aliens that leave it: dives, escorts, shots, coming home |
| `title.asm` | the title, the hall of fame, the start, the initials, the colours |
| `sound.asm` | the hum's pages and the sound ring |
| `input.asm` | the keyboard and the stick |
| `load.asm` | the data file and the hall of fame, through DSKCON |
| `art.py`, `sounds.py`, `fonts.py` | the pictures, the sounds, the two faces |
| `defs.asm`, `vars.asm`, `gvars.asm` | the tables' shapes, the direct page, the variables up in RAM |
| `harness.py` | cocomini driven live from a script, for the tests |

### Memory while it runs

| | |
|---|---|
| `$010C` | the HS interrupt (its LDA's operand is the sound's page and place) |
| `$0E00` | the direct page's variables |
| `$0F00` | the sound ring |
| `$1200`, `$8000`, `$D000` | the three pages (6 KB each) |
| `$2A00` | the game |
| `$9800` | the compiled sprites (from the extended memory) |
| `$C600` | the hum's eight pages (likewise) |
| `$E800` | the variables: the convoy, the aliens out, the shots, the pages' state |
| `$F200` | each page's bytes to rub out |
| extended `$00000` | the sounds |
| extended `$E0000`, `$E8000` | the turned aliens and the explosions, phase A and phase B |
