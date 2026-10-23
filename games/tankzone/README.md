# TANK ZONE — a battlefield in green vectors for the CoCo2 Nano

A tank game in the style of the 1980 arcade game Battlezone. You command a
tank on a plain under a ring of mountains, a volcano and a crescent moon,
and an enemy hunts you: a slow tank first, then guided missiles and the
faster super tanks, with a saucer drifting about for the points. Everything
is wire-frame lines in green on black, drawn through each other as the
arcade drew them.

The rules, the speeds and the screen's layout follow the arcade game's.
Its 6502 program has a published commented disassembly
([6502disassembly.com](https://6502disassembly.com/va-battlezone/)), and
the numbers here come from its notes. The models, the battlefield, the
skyline, the sounds, the fanfare and the title are this game's own.

## Playing it

1. Copy **`tankzone.dsk`** into the `DISKS` folder of the Nano's microSD
   card, and mount it in drive 0.
2. In Disk Extended Color BASIC: **`RUN"TANKZONE"`**.

It reads its sounds and tables off the disk into the extended memory and
works out every model's 256 turns. That takes about 10 seconds after RUN,
then the title comes up. The title takes turns: the name flying in, then the
ten best scores. The tank behind it drives itself.

| On the title | |
|---|---|
| **Fire** (either stick) | a game on the two joysticks |
| **Space bar** | a game on the keyboard |

The tank has two treads, as the arcade's two sticks drive it:

| | Joysticks | Keyboard |
|---|---|---|
| left tread on / back | left stick up / down | **E** / **D** |
| right tread on / back | right stick up / down | **I** / **K** |
| forward / back | both up / both down | **↑** / **↓** |
| round to the left / right on the spot | left back and right on / the other way | **←** / **→** |
| fire | either button | **space** |

One tread on (or one back) turns while it moves. The arrows mix: **↑** with
**←** veers left.

## The rules

These are the arcade's, from its program's notes:

- **Moving:** both treads on is two steps a frame (192 units), one is a step
  and a turn of 1/512 of a circle, and opposite treads turn 2/512 on the spot.
  The game runs at 15 frames a second, as the arcade's does (15.625).
- **Shells:** one of yours at a time, 1024 units a frame for 127 steps.
  Obstacles stop shells, except the short boxes, which you can fire over.
  Driving into an obstacle shows **MOTION BLOCKED BY OBJECT** and shakes the
  view.
- **The enemy**, one at a time:
  - **Slow tank** (1000 points): turns towards a heading it picks every few
    seconds: at you, more surely the further you lead on points, and always
    when it is far off. It turns on the spot while it is well off that
    heading. It drives on until it is close, backs off what it runs into, and
    fires when it faces you squarely, once it has been about for two seconds.
  - **Missile** (2000): comes in from the sky, far out ahead of you, once the
    score is 10,000. It swerves after the first one and hops over obstacles.
    It can be shot only once it is down low. A tank you dodge for 50 seconds
    sends one.
  - **Super tank** (3000): after the sixth missile. It is twice as quick and
    turns twice as fast.
  - **Saucer** (5000): once you have 2000. It drifts about, harmless, and is
    not on the radar.
- **Hit:** the windscreen cracks, the view jolts, and three seconds later you
  are back somewhere else. You have three tanks, and a bonus tank at 15,000
  and at 100,000.
- **The radar** sweeps 15.5 degrees a frame. The enemy's blip lights, with a
  ping, as the sweep passes it. **ENEMY IN RANGE** flashes while it is within
  the far plane, and **ENEMY TO LEFT / RIGHT / REAR** shows while it is out
  of the view. The gunsight flashes when it is in your sights.
- **The ten best** are kept until the power goes off. A score good enough
  asks for three initials (GREAT SCORE / ENTER YOUR INITIALS): the right tread
  (right stick, ↑ ↓, I K) changes the letter and fire takes it.

Three things are changed from the arcade for a screen a quarter of its
resolution:
- **Size:** the enemies are drawn 1.4 times the size the arcade's proportions
  give them.
- **Spawn distance:** they come in at $3800 or $2000 units away, not $6000 or
  half that.
- **Turning:** they turn at 4/512 a frame (8 for the super tank), not 1/512.

As the arcade had them, a tank out there was a few pixels lost in the
horizon line, and wandered off before it had turned round.

## What it takes from the Nano

None of this runs on a real CoCo 2:

- **The 6809 at double speed with the picture still on** (SAM R1).
- **The extended memory**, `$FF50`-`$FF53`:
  - `$00000`: the sounds, as samples;
  - `$70000`: the reciprocal table, as read off the disk;
  - `$80000`: every model turned to each of its 256 angles, 150 KB. The
    4-way obstacles need only 64 angles and the 8-way saucer 32.

  The game needs firmware with extended memory (20261006 or later).
  Without it, it says so and stops.
- **64K mode**, for three screens and the tables:
  - the screens at `$1200`, `$8000` and `$D000`;
  - the reciprocals at `$A000`;
  - the ground table at `$C000`.
- **RG6 in colour set 0**: 256 × 192, green on black, the arcade's colours
  without its overlay. The arcade's top strip was red through a plastic film.
  A CoCo can switch colour set mid-picture, but RG6's only other colours are
  artifacts, and the radar's and the score's thin lines would come out as
  orange and blue fringes. So the whole screen stays green.

### The picture

The view is the arcade's: the bottom three quarters of the screen, a 45
degree view across it, and the skyline at 90 degrees across, so it slides
at half the rate of the battlefield as you turn, as it does there.

A picture is drawn on one of three screens while another is shown, and goes
up at the next field sync. The third means drawing never waits for a flip.
Each picture:

1. Clears the lines it drew on that screen last time.
2. Draws the horizon, the skyline and the volcano's sparks.
3. Turns the 21 obstacles and the rest into the eye's view and projects
   their points through a table of 65536 · 309 / Z.
4. Draws every edge.

An object behind or beside the view is dropped after a few byte-sized
multiplies. An edge that comes nearer than the near plane, or far out to the
side, is cut in three dimensions before it is projected. Lines are drawn by
eight unrolled copies of each loop, one for each bit of the byte.

Pictures come at 8-10 a second while driving about, fewer up against a big
obstacle: the arcade had a vector monitor and a math box. The rules always
step 15 times a second.

### The sound

The sound plays one sample a scan line (15.7 kHz) off the HS interrupt, as
in the Nano's other games. That interrupt alone takes half of the 6809's
time.

So the engine's note is exactly one or two beats to the 256-sample ring
(61 a second idling, 123 moving). It lies in the ring as it is and costs
nothing.

Only while a sound plays does the mixer write the ring, the engine's
samples plus the sound's:
- **channel A:** the bangs (the cannon, loud for yours and soft for the
  enemy's, and the explosions);
- **channel B:** the tones (the radar's ping, the new enemy's three boops,
  the bonus tank's four beeps, the knock and "merp" of running into
  something, the saucer's warble and the missile's buzz, which loop while
  they are about, and the fanfare).

All are made from noise and squares in `sounds.py`, and packed two samples
a byte on the disk. The controls are read at every field sync, so a quick
tap between two frames of the rules still counts.

## Building and testing

```
python3 build.py          # build/tankzone.dsk
python3 test_tankzone.py  # the rules, in cocomini
```

`build.py` needs `lwasm`. The tests need `basic/tools/cocomini` and your own
Disk Extended Color BASIC ROMs in `basic/build` (`ref16k.rom`,
`disk11.rom`). They load the game off its disk as the board does and check:

- that it plays exactly the same started over leftover memory as over
  cleared memory (the board does not clear it; the emulator does);
- the extended memory after power-up: every model's 256 turns exactly as
  the arithmetic says, every sound unpacked as packed, the reciprocals;
- the title, and a keyboard and a joystick game from it;
- the treads' speeds and turns, as the arcade's;
- a tank shot (1000, six pieces flying);
- being shot (the windscreen, a tank lost, back after);
- MOTION BLOCKED BY OBJECT, and how near an obstacle you can come;
- a missile out of the sky, and shot down (2000);
- the saucer (5000);
- the bonus tank at 15,000;
- game over with a great score: the initials into the table;
- that no field sync is missed, and the picture rate;
- the two sticks as the treads.

| File | |
|---|---|
| `tz.asm` | the machine, the memory map, the field syncs, the main loop |
| `load.asm` | the data file off the disk through DSKCON, packed sounds unpacked |
| `line.asm` | lines, spans, clipping, clearing |
| `view.asm` | the eye, the objects, the projection, the 3D clipping, the skyline, the gunsight |
| `hud.asm` | the top quarter: messages, radar, score, tanks |
| `pic.asm` | a picture; the controls; the models turned at power-up |
| `game.asm` | the rules: the player, the shells, the enemy, the saucer, the pieces |
| `hiscore.asm` | the ten best, the initials, the title's turns |
| `sound.asm` | the mixer and the sounds started |
| `models.py`, `fonts.py`, `sounds.py` | the models and the battlefield, the lettering, the sounds |
