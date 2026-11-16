# APEX — a grand prix for the CoCo Nano

A racing game in the style of the 1982 arcade game Pole Position. One
track, seen from just behind the car: a qualifying lap against the clock,
then a four-lap race from the place on the grid the qualifying lap earned,
with the clock running and more time for every lap done. Other cars to get
past, signs beside the road, two gears, and bends that pull the car out
towards the grass.

The way it plays follows the arcade game's. The track, the car, the
pictures and the sounds are this game's own, and so is its name.

## Playing it

1. Copy **`APEX1.DSK`** (the number is the version, shown on the hall of
   fame) into the `DISKS` folder of the Nano's microSD card, and mount it in
   drive 0 (the disk must not be write-protected: the hall of fame is saved
   on it).
2. In Disk Extended Color BASIC: **`RUN"APEX"`**.

It reads its pictures and its road off the disk into the extended memory
(about ten seconds), then the title comes up: the car driving itself round
the track. The title takes turns with the hall of fame.

| On the title | |
|---|---|
| **Space bar** or **ENTER** | a game on the keyboard |
| **Fire** (right stick) | a game on the joystick |

| | Keyboard | Joystick |
|---|---|---|
| steer | **←** / **→** (harder the longer they are held) | right stick across (as far as it is pushed) |
| throttle | **↑** | the right stick's button |
| brake | **↓** | — |
| gears | **space bar** (LO ↔ HI) | stick pushed up: HI; pulled down: LO |

In a joystick game the keys still work too.

## The rules

- **Qualifying.** 85 seconds to get round. The lap is timed from the
  start line; the time decides the place on the grid, and points:

  | Lap under | 62 s | 65 s | 68 s | 71 s | 74 s | 77 s | 80 s | slower |
  |---|---|---|---|---|---|---|---|---|
  | Grid place | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
  | Points | 4000 | 2000 | 1400 | 1000 | 800 | 600 | 400 | 200 |

  The clock running out first is the end of the game: NOT QUALIFIED.
- **The race.** The cars line up two by two, the player's car in its place.
  Three beeps and a high one: GO. 80 seconds for the first lap, and 65 more
  at the line each time round (EXTENDED PLAY); four laps. The clock running
  out ends the game; finishing gives 200 points for every second left.
- **The car.** LO pulls hard up to 170 km/h and no further; HI is slow from
  low down but goes on to 300. The throttle let go, the car rolls on and
  slows; the brake stops it quickly. On the grass it shakes and slows to
  100 km/h. Steering moves it across the road, more the faster it goes, and
  a bend pulls it out by its sharpness times the speed squared: the sharp
  ones need it slower, or the car slides off.
- **Crashes.** Running into a slower car, or into a sign out on the grass,
  is a crash: the car explodes, and a new one starts there after a pause,
  standing (and in whichever gear it was in). A faster car may pass the
  player's car without touching it.
- **The other cars** drive their own lanes at their own speeds, changing
  lane now and then, but never just ahead of the player's car.
- **Points:** 10 for every 256 units along the track (2560 a lap), 50 for
  each car passed, the qualifying place's, and the finish bonus.
- **The hall of fame** keeps the eight best scores with three initials,
  on the disk. A score good enough for it asks for the initials: left and
  right change the letter, the space bar (or the button) takes it.

## What it takes from the Nano

APEX needs the Nano's extended memory (at `$FF50`); without it, it says
so and stops. It runs the machine in 64K mode (SAM TY), the 6809 at
1.79 MHz (SAM R1), and draws on three pages in turn, each going on the
screen at a field sync.

### The picture

The screen is 128 × 96 in four colours (VDG CG3, SAM V 4: 3 KB a page,
each row two scan lines). The HS interrupt changes the colour set at the
horizon, from a table counted from each field sync:

| Rows | | Colour set |
|---|---|---|
| 0–15 | the score lines: the time and the lap; the score, the gear, the speed | 1 (buff, cyan, magenta, orange) |
| 16–39 | the sky, the clouds and the mountains, turned as the road bends | 1 |
| 40–95 | the road, from the horizon to the car | 0 (green, yellow, blue, red) |

The hall of fame and the initials are whole pages in colour set 0.

The road is drawn a row at a time from the foot up. Row r (1–56) is
3136/r units ahead, and the track's segment there bends the road: the bend
adds to the road's slope, the slope to its place across, so a bend shows
first at the horizon and comes down the screen. The player's place across
moves the road the other way, more at the foot than far off. Each row's
road (kerbs, asphalt, centre line) is ready-made in bytes, in the two
phases of the kerbs' stripes and four places in a byte, with 32 bytes of
grass either side: so a row, wherever the road is, is one 32-byte copy.
The start line is chequered over the road afterwards.

The other cars and the signs are masked pictures in the extended memory, at
every size from 1 to 56 rows away and in four places a pixel apart; they
are drawn the farthest first, at the row their distance falls on, across
from that row's middle by their place times the row. The player's car never
moves across, so it is code: stores and masked bytes made by `build.py`.

Messages (PREPARE TO QUALIFY, the lights, EXTENDED PLAY, …) are drawn once
into a buffer when they are set, and copied over the sky each picture.

### The sound

The HS interrupt plays a sample each scan line from a 256-byte page, going
round it 61.4 times a second: a page holding k periods of a wave sounds at
k × 61.4 Hz. The game makes no sound while it runs; it only chooses the page,
once a field, by writing its high byte into the interrupt's own LDA:

- **the engine:** a pulse, high a third of its period, on fourteen pages
  (61–860 Hz). The revs (the speed in the gear) give a page and a
  fraction, and the fraction decides how often the page above is chosen
  instead, so the pitch sweeps between them.
- **the effects** are scripts of pages: the start beeps, noise for a crash
  (dying away over four loudnesses), the tyres squealing and the grass
  rumbling in turns with the engine, a chirp for each car passed, a
  two-note call at the line.

### The hall of fame on the disk

`APEXSCOR.DAT` is one sector: `APHF`, the eight entries (3 bytes of BCD
score, 3 initials), and a byte that makes the sector sum to zero. It is
read at start-up and written back in place, through Disk BASIC's own sector
routine, when a new name goes in.

## Building and testing

    python3 build.py        # build/apex.dsk, and APEX<n>.DSK
    python3 test_apex.py    # the rules, played in cocomini

`build.py` needs `lwasm` and `../../tools/dsk.py`; it makes the pictures,
the road's templates, the track, the sound's pages and every table
(`data.asm`), assembles the game, and writes the disk:

| File on the disk | |
|---|---|
| `APEX.BAS` | the loader: double speed, `CLEAR 200,&H29FF`, `LOADM"APEXGAME"`, `EXEC` |
| `APEXGAME.BIN` | the game, at `$2A00` |
| `APEXDATA.DAT` | records for the extended memory: an address (3 bytes), a count (2), a format (1), the bytes |
| `APEXSCOR.DAT` | the hall of fame |

`test_apex.py` starts the game off the disk as the board does and plays it
through the keyboard and the right stick, setting scenes by writing the
camera, the car and the other cars into memory: the title, the gears, the
grass, steering and the bends, crashes and passing, qualifying and the
grid, the race's laps and the finish, the time running out, the stick, the
picture's colours, and the hall of fame written to a copy of the disk. It
needs `basic/tools/cocomini` and your own Disk Extended Color BASIC ROMs in
`basic/build` (`ref16k.rom`, `disk11.rom`).

| Source | |
|---|---|
| `apex.asm` | start-up, the machine, the HS interrupt and its bands, the pages, the main loop |
| `road.asm` | the road, the start line, the mountains |
| `objects.asm` | the cars and the signs: where they are on the screen, their pictures |
| `text.asm` | the score lines, the messages, the font |
| `game.asm` | the rules: the car, the track, the other cars, the laps, the score lines' text |
| `title.asm` | the title, the hall of fame, the initials, the picture of each screen |
| `sound.asm` | the engine and the effects |
| `input.asm` | the keyboard and the stick |
| `load.asm` | the data file and the hall of fame, through DSKCON |
| `defs.asm`, `vars.asm`, `gvars.asm` | the tables' shapes, the direct page, the variables up in RAM |
| `harness.py` | cocomini driven live from a script, for the tests |

### Memory while it runs

| | |
|---|---|
| `$010C` | the HS interrupt (its LDA's operand is the sound's page and place) |
| `$0E00` | the direct page's variables |
| `$1200`, `$1E00`, `$8000` | the three pages (3 KB each) |
| `$2A00` | the game |
| `$6200` | the mountains: four places a pixel apart, 20 rows of 96 bytes each |
| `$8C00` | the road's templates, the player's car's code, the sound's pages |
| `$FB00` | the variables: the pages' state, the other cars, the things to draw, the message |
| extended `$00000` | the masked pictures, every size, four places each |
