# PLANET GUARD — a planet's last defence, for the CoCo2 Nano

A game in the style of the 1981 arcade game Defender. You fly a ship over a
planet's mountains, eight screens round, and the planet's ten humanoids are
the thing to save: landers come down in fives to carry them off the top of
the screen, where lander and humanoid together become a mutant. Shoot a
lander that has one and the humanoid falls; catch it, and put it back down.
Lose them all and the planet blows up, and every lander left is a mutant.

The rules, the scores and the screen's layout follow the arcade game's. The
pictures, the planet's mountains, the sounds and the two little tunes are
this game's own, and so is its name.

## Playing it

1. Copy **`PGUARD6.DSK`** (the number is the version, shown on the title) into the `DISKS` folder of the Nano's microSD
   card, and mount it in drive 0 (the disk must not be write-protected:
   the hall of fame is saved on it).
2. In Disk Extended Color BASIC: **`RUN"GUARD"`**.

It reads its sounds, its sprites and its tables off the disk into the
extended memory (about 12 seconds), then the title comes up. The title takes
turns with the hall of fame.

| On the title | |
|---|---|
| **Fire** (either stick) | a game on the joysticks |
| **Space bar** | a game on the keyboard |
| **C** | swap blue and orange (for a Nano set to artifact phase B) |

| | Keyboard | Joysticks |
|---|---|---|
| climb / dive | **↑** / **↓** | right stick up / down |
| fly left / right (turning round, as the arcade's reverse) | **←** / **→** | right stick left / right |
| fire | **space** | right stick's button |
| smart bomb | **S** (or **B**, or **ENTER**) | left stick's button |
| hyperspace | **H** | left stick pushed up |

In a joystick game the keys still work too.

## The rules

As the arcade game's:

- **The ship** flies the way it faces and thrusts while pushed; pushed the
  other way it turns round and glides across the screen, so the view stays
  ahead of it. Let go, it slows to a stop.
- **The laser** is a long beam along the ship's line. It kills the first
  thing it reaches, humanoids included.
- **Landers** (150) come in groups of five, 10 in the first wave and 20 after:
  three of each group materialize on the screen (where it will be by then, as
  the ship flies), the first over the humanoid nearest its middle, and two
  further off. The next group comes after eight seconds, or as soon as nearly
  none are left, or when the screen has had none on it for two seconds. Once
  all of a wave's landers are in, two seconds of an empty screen call back
  up to three of those left, wherever they are (not one already carrying a
  humanoid off). Each lander
  hunts the nearest humanoid, drops onto it and carries it slowly up: an
  alarm sounds wherever on the planet it happens, over every other sound,
  and the humanoid blinks white on the scanner while it is carried. At the top
  of the screen the two become a **mutant** (150), which goes straight for
  the ship.
- **A humanoid** shot free falls. It dies if it falls far, and lands by itself
  from low down (250). Catch it with the ship (500) and fly down to the
  ground to put it back (500).
- **Bombers** (250) weave across laying mines. **Pods** (1000) burst into
  **swarmers** (150), five of them (seven from wave 5). **Baiters** (200) come
  for the ship when a wave goes on too long, and keep coming.
- **The planet**: with every humanoid gone it blows up, and every lander is a
  mutant from then on. It comes back, with ten humanoids, every fifth wave.
- **A wave ends** when its landers and mutants are all gone: a bonus of 100 x
  the wave (500 at most) for each humanoid left.
- **A smart bomb** blows up everything on the screen (a pod with its swarmers
  still in it). **Hyperspace** takes the ship somewhere else on the planet,
  and one time in eight, as in the arcade game, not in one piece.
- Three ships and three smart bombs, and one of each more every 10,000.
- **The scanner** at the top shows the whole planet with the ship in its
  middle and the screen's view marked: the mountains, the humanoids and
  every enemy.
- **The hall of fame**: the ten best, with three initials each. It is
  written to the disk (`PGSCORES.DAT`) as soon as a new name goes in, and
  read off it each time the game is run.

## What it takes from the Nano

None of this runs on a real CoCo 2:

- **The 6809 at double speed with the picture still on** (SAM R1).
- **The extended memory**, `$FF50`-`$FF53`:
  - `$00000`: 229 KB of sounds, as the ring's own bytes at 15.7 kHz;
  - `$F0000`: the compiled sprites, copied to `$9800`;
  - `$F8000`: the mountains' tables, copied to `$E800`.

  The game needs firmware with extended memory (20261006 or later). Without
  it, it says so and stops.
- **64K mode**, for three screens (`$1200`, `$8000`, `$D000`) and the tables.
- **RG6 seen through the artifact colours**: black, blue, orange and white,
  128 colour pixels across, the most colour the 6847 has on a black
  background. The arcade game had 16 colours; the ship is white, the
  landers blue, the mountains, mutants and pods orange.

### The picture

A picture is drawn on one of three screens while another is shown, and goes
up at the next field sync: the third means drawing never waits for a flip.
Each page keeps a list of what moved on it, and each picture starts by
rubbing just those out.

Every frame of every sprite is **compiled**: build.py writes it as 6809 code
(`lda #colours / ora n,x / sta n,x`, a byte at a time, for each of its four
positions in a byte), which draws it at 12 cycles a byte and rubs it out at
5. A sprite part off either edge of the screen is drawn from its bytes,
clipped, instead. The mountains are a line a pixel a column from a table of
the planet's 1024 columns.

The rules step 30 times a second (3 in 5 fields at 50 Hz), whatever the
picture does. Pictures come at about 22 a second in a busy wave.

### The sound

The arcade game's sound came from a CPU of its own that played one sound at
a time, the most important one winning. This game's does the same: one
stream, a sample a scan line (15.7 kHz) off the HS interrupt, a sound
started over another only if it matters as much, and the ship's thrust
underneath whenever it is thrusting and nothing else plays. The sounds are
stored as the ring's own bytes, so feeding the ring is a copy, two samples
for 16 cycles. The interrupt alone takes a third of the 6809's time.

On the disk each sound is packed at half the rate, 4 bits a sample (a
non-linear step, so a loud bang survives the packing). The loader doubles it
back up, each new sample after the mean of it and the one before.
`build/sound_preview.wav` has them all, one after another.

### The hall of fame on the disk

At start-up the game finds `PGSCORES.DAT` through Disk BASIC's DSKCON, notes
which sector it is on, and reads it if it is whole: "PGHF", the ten best,
and a byte that makes the sector sum to 0. When a new name goes in, the game
gives the machine back to Disk BASIC for a moment (its ROM, its direct page
and its interrupt) and writes that sector in place through DSKCON. A disk
that will not take the write (write-protected) only means the table is not
kept.

## Building and testing

```
python3 build.py         # PGUARD6.DSK (and build/planetguard.dsk for the tests)
python3 test_guard.py    # the rules, in cocomini
./run.sh 30 shot.png     # the game headless for 30 seconds, its picture
```

`build.py` needs `lwasm` and numpy. The tests need `basic/tools/cocomini`
and your own Disk Extended Color BASIC ROMs in `basic/build` (`ref16k.rom`,
`disk11.rom`). They load the game off its disk as the board does, set up a
scene where they need one by writing the enemies into memory, and check:

- the sounds, sprites and tables in place after loading;
- the title, the hall of fame, and a keyboard and a joystick game;
- the ship's top speed, turning round, its glide, climbing to the top;
- a lander shot (150, in pieces), and one behind the ship missed;
- a wave's opening: five at once, three on the screen, the next eight seconds on;
- an empty screen bringing more, and calling back those left;
- a lander dropping onto a humanoid, carrying it off, becoming a mutant;
- a falling humanoid caught (500) and put down (500); falls far and near;
- the planet blown up, every lander a mutant;
- a pod's swarmers; a smart bomb; hyperspace;
- a shot, a mine, the ship lost and back; landers and bombers shooting
  and laying mines; a baiter for a long wave;
- the wave's end and its bonus, and the next wave;
- the extra ship at 10,000;
- a great score's initials, written to the disk and read back on the next
  run;
- that no field sync is missed, and the picture rate;
- the blue/orange swap.

| File | |
|---|---|
| `pg.asm` | the machine, the memory map, the field syncs, the main loop |
| `defs.asm`, `vars.asm`, `gvars.asm` | the tables' shapes, the direct page, the variables up in RAM |
| `load.asm` | the data file off the disk through DSKCON; the hall of fame read and written |
| `input.asm` | the keyboard and the sticks |
| `draw.asm` | the pages, the sprites, the mountains, the scanner, the HUD, text |
| `game.asm` | the rules: the ship, its laser, humanoids, shots, pieces, waves, scores |
| `enemy.asm` | the enemies: how each moves, shoots, is born and dies |
| `title.asm` | the title, the hall of fame, a wave's start and end, game over, initials, the colour swap |
| `sound.asm` | the sound stream |
| `art.py`, `fonts.py`, `sounds.py` | the pictures, the lettering, the sounds |
| `build.py` | the compiled sprites, the mountains, the tables, the disk |
