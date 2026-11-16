# APEX GP — a grand prix for the Tang09

A racing game in the style of the early-80s arcade racers: one circuit seen
from just behind the car, a qualifying lap against the clock, then a race of
four laps from the grid place it earned, with more time at the line each lap.
Rival cars to pass, signs and trees beside the road, two gears, and bends
that pull the car out towards the grass.

It plays the way those arcade games do. The circuit, the cars, the pictures,
the music and the name are this game's own.

## Running it

Copy `APEXGP.BIN` and `APEXGP.DAT` into the same folder on the SD card
(`make card` puts them in `/GAMES`), then:

```
/> CD GAMES
/GAMES> APEXGP
```

It reads its pictures (690 KB) into SDRAM, which takes about 5 seconds, then
shows the title, with the car driving itself round the circuit. The title and
the hall of fame take turns.

| | Keyboard | Joystick / gamepad |
|---|---|---|
| start | **Enter** or **Space** | fire |
| steer | **←** / **→** (harder the longer they are held) | stick across (as far as it is pushed) |
| accelerate | **↑** or **Z** | fire |
| brake | **↓** or **X** | second button |
| gear | **Space** toggles LO / HI | stick up: HI, down: LO |
| quit | **Esc** | |

## The rules

- **Qualifying.** 90 seconds on the clock. The lap is timed from the start
  line; the time gives the grid place and points. Under 64 s is first
  place, then one place for every 3 s more (8th from 82 s):
  4000, 2000, 1400, 1000, 800, 600, 400, 200 points. If the clock runs out
  first: NOT QUALIFIED, game over.
- **The race.** Eight cars on the grid, two by two. Three red lamps with a
  beep each, then green. 80 seconds for the first lap, and 68 more each
  time over the line. Four laps. Finishing gives 200 points for every second
  left.
- **The car.** LO pulls hard to 170 km/h and no further. HI is weak below
  100 but goes on to 300. With the throttle released the car rolls and slows,
  and the brakes stop it quickly. On the grass it shakes and slows to
  100 km/h. The faster it goes, the harder bends pull it out (curve × speed²),
  so the sharp ones need it slower.
- **Crashes.** Running into the back of a slower car, or into a sign on the
  grass, blows the car up. A new one starts standing, back on the road, while
  the clock keeps running.
- **Points.** 10 for every 128 units of track (2560 a lap), 50 for each car
  passed in the race, the grid place's points, and the finish bonus.
- **The hall of fame** keeps the five best scores with three initials, in
  `APEXGP.HI` next to the game. Left and right choose a letter; Space,
  Enter or fire takes it.

## How it works

The screen is the 320 × 180 bitmap at 8 bpp (4 × 4 pixels), drawn by the
blitter into two frame buffers in turn. The vertical-blank interrupt shows
each finished buffer. The text layer (80 × 45 cells of 16 × 16, see-through,
in a bold copy of the font) is on top, for the scores, messages and start
lamps. The CPU runs at 8.1 MHz. In the emulator a picture takes about half a
frame, so it runs at 60 pictures a second. The rules always step 60 times a
second, and if drawing falls behind, the rules catch up.

- **The road.** At start-up the blitter fills 1,728 template rows: for each of
  the 108 road rows, two stripe phases and two start-line chequer patterns,
  each at four byte offsets. That is 2.2 MB at `$300000`. A road row is then one
  aligned 320-byte copy from the right template. Row *dy* is 8192/*dy* units
  ahead. Bends are added up from the bottom of the screen: the track's
  curvature at each row adds to the road's slope, and the slope to its centre.
  The player's position across shifts the road the other way, more at the
  bottom than at the horizon.
- **The mountains** are a 1344 × 56 panorama in four copies, each one byte
  apart, so that every copy is aligned. Bends scroll it.
- **Cars and signs** are prescaled into 36 sizes by `build.py`. They are
  gathered, sorted far-to-near and drawn with keyed copies, with clipping at
  the screen edges.
- **Sound.** Voice 0 is the engine (sawtooth, pitch from the revs in the gear)
  and voice 1 is its growl, a quarter-duty square an octave down. Voice 2 is
  the tyres squealing in hard bends and under heavy braking. Voice 3 is the
  grass rumble. Voices 1–3 also play scripts for the start beeps, the crash,
  passing, the warning ticks and the jingles.

| Source | |
|---|---|
| `apexgp.asm` | start-up, loading, the road's templates, the interrupt, the main loop |
| `road.asm` | a picture: sky, mountains, road, cars and signs, the player's car |
| `play.asm` | the rules: input, the car's physics, the other cars, the autopilot, the states |
| `hud.asm` | the text layer, the sound and its scripts, the hall of fame |
| `art.py` | every picture, drawn in Python as palette pixel art |
| `build.py` | the track, the tables, the data file; assembles the game |

### Memory

| | |
|---|---|
| `$0000-$00FF` | variables (the direct page) |
| `$0100`, `$0200`, `$0300`, `$0380` | road centres per row, things to draw, the rival cars, the hall of fame |
| `$1000-$43xx` | the game and its tables |
| `$9000` | TangOS's font, kept while the game uses a bold copy |
| `$A000` | slot 5: the window the data file is read through |
| SDRAM `$010000` | `APEXGP.DAT` (pages 8-94) |
| SDRAM `$100000`, `$200000` | the two frame buffers |
| SDRAM `$280000` | the mountains, four copies |
| SDRAM `$300000` | the road's templates |

## Building and testing

```
python3 games/apexgp/build.py      (or: make apexgp; make card copies it to /GAMES)
emu/build/tang09emu-sdl --window --card build/card      (with sound)
```

The emulator has two new options for testing games like this one.
`--script FILE` holds and releases keys, moves the gamepad, pokes and peeks
memory, and saves screenshots at given frames. `--wav FILE` records the
sound chip. The window version now plays the sound too.

Not yet tried on the board. The emulator does not model SDRAM wait states or
the blitter's time. A frame copies about 70 KB with the blitter, and the CPU
uses about half a frame at 8.1 MHz. If the board falls to 30 pictures a
second, the game still plays at the right speed.
