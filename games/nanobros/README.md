# NANO BROS. — a side-scrolling platform game for the CoCo2 Nano

A platform game in the style of the arcade and console classics, written for
the CoCo2 Nano: run, jump, stomp, kick shells, break bricks, hit question
blocks, slide down the flagpole, beat the Lava King at the axe. World 1 is
four levels: **1-1** the open air, **1-2** under the ground, **1-3** the
treetops, high over a drop, with lifts, and **1-4** the castle, with lava,
firebars and the Lava King on his bridge. Each is read off the disk only once
the one before is finished, into its place in the extended memory.

The pictures, the tunes and the levels are this game's own. The way the hero
moves and jumps follows the original console game's published physics, made
tighter and a little slower: let go, and he stops in 5 pixels from a walk and
14 from a run (the console game's own numbers slide him 24 and 65), and in
the air he eases off when nothing is held.

## Playing it

1. Copy **`nanobros.dsk`** into the `DISKS` folder of the Nano's
   microSD card, and mount it in drive 0.
2. In Disk Extended Color BASIC: **`RUN"NANOBROS"`**.

A level comes off the disk and is built in the extended memory while the
WORLD screen is up, with a bar filling as its music is made. The first time
takes longest, about 12 seconds after the program has loaded: 1-1's tune and
the two jingles are made then, and kept. 1-2 and 1-4 make their own tunes,
about 4-6 seconds; 1-3 has 1-1's tune again, so it is only read and built.
After a life is lost, the level is built again from what is already in the
extended memory, in under a second.

| On the title | |
|---|---|
| **Fire button** | start, steering with the **right joystick** |
| **Space bar** | start, steering with the **arrow keys** |

| In play | |
|---|---|
| **Left / right** (arrows, or the stick) | walk; hold one way for 50 frames (under a second) and he runs |
| **Space, the up arrow, or the fire button** | jump: hold it for a higher one |
| **Down** (arrow, or the stick) | big, he crouches (and can jump crouched); on the right pipe, down it |

There is one button, so it jumps, and there are no fireballs. Running, which
the console game gives a second button, comes from holding a way: after 50
frames he speeds up to running speed.

## The rules

- **The hero** is small; a **mushroom** makes him big. Big, he breaks bricks
  from below; small, he bumps them. Touched by an enemy, big goes small (and
  is safe for two seconds), and small is lost.
- **Question blocks** give a coin (200 points) or a mushroom. One brick in
  level 1 holds ten coins. Coins in the air are collected by touching them.
- **The walker** is flattened by a stomp (100 points). **The shelled one**,
  stomped, hides in its shell. Touch the shell or stomp it again and it is
  kicked, at 3 pixels a frame, knocking out the enemies in its way. It
  bounces off walls and can come back at you.
- **The flagpole** ends 1-1 and 1-3: the higher you take it, the more points
  (400, 1000 or 5000). Then the time left goes into the score, 50 a unit.
  1-2 ends at the pipe on its side at the far end: walk into its mouth.
- **The bonus rooms.** One pipe in 1-1 and in 1-2 goes down: stand on it and
  press Down (1-1: the fourth pipe; 1-2: the tallest of the three). He drops
  into a room of coins off the end of the level, where the camera never goes,
  and walks out through its pipe on its side, coming up out of a pipe further
  on (1-1: the short one before the last staircases; 1-2: the last of the
  three). The enemies in between are behind him.
- **The lifts** (1-3) carry him: one goes up and down, two go across. Off
  the treetops is a fall all the way down.
- **The castle** (1-4): lava is a fall, **firebars** turn six fireballs round
  a block and burn him, and the **Lava King** paces his bridge, jumps, and
  breathes fire; he cannot be stomped. Walk into the **axe** at the bridge's
  end: the bridge goes, and the King with it, and that is World 1.
- **The time** is 400 units, one every 24 frames. Out of time, or out of the
  bottom of the screen, is a life lost. You have three; a hundred coins are a
  life more.

## What it takes from the Nano

None of this runs on a real CoCo 2:

- **The 6809 at double speed with the picture still on** (SAM R1).
- **Its 1 MB of extended memory**, `$FF50`-`$FF53`. The level's pairs of
  blocks, each drawn in eight positions, take 256 bytes each (1-1 has 69
  different pairs). Each tune has its own place, made once: the open air's
  at `$20000` (160 KB of samples), under the ground's at `$50000`, the
  castle's at `$80000`, and the two jingles, the same for every level, at
  `$B0000`. The sprites in their four positions take 26 KB at `$C0000`, and
  the level file as read 14 KB at `$D0000`. The game needs firmware with
  extended memory (20261006 or later); without it, it says so and stops.
- **64K mode**, for the second screen, the map and the tables.
- **Two colour modes**: 1-1 and 1-3 are CG6 (128 × 192, four colours) in
  colour set 0: green, yellow, blue and red. 1-2 and 1-4 are RG6 through the
  Nano's artifact filter, whose four colours are black, blue, orange and
  white.

### The scrolling

A CoCo 2 has no hardware scroll, and redrawing 6 KB of screen a frame would
take most of the machine. So when a level is built, each different pair of
blocks side by side is drawn into the extended memory in its eight positions,
each a pixel further on, 256 bytes. Every cell (column c, row b) of the level
gets the number of its pair, so any piece of the scrolled level is three
byte-writes away. A frame draws the 16 × 11 pieces of the play area. A piece
is drawn only if it is not plain sky now, or was not sky on that page last
time, or a sprite was drawn over it there. The screen's sky is never drawn. When the two
bottom rows are plain ground all the way across, they are drawn as one
repeated pattern, pushed six bytes at a time; where there are pits, each
column of plain ground still gets its two rows from that pattern rather
than through the port. Pair 0 is always sky beside sky, so a piece that has
gone back to sky is known by its number.

Sprites are kept the same way, in their four positions in a byte with
masks, and drawn straight out of the extended memory at 16 cycles a byte.

The rules run every field, 60 times a second. The pictures come at a steady
30 a second. Where the screen is too full for that (two pictures in a row
late), they come at a steady 20 for a while, then go back to 30 after 12 in
a row that would have made it: never 30 and 20 by turns, which judders.
In 1-1 that is 30 through open country and 20 over the pits and the
stairs; 1-3 and 1-4 are mostly 20 where enemies, lifts and firebars are on
the screen. A firebar's six fireballs have their own quick drawing, and are
only tested against him when he is within reach.

A drawn page goes on the screen only at a field sync, in the 70 lines
between pictures, and so do the changes of screen into the game and back
out to the text screen. The Nano's display address is live, so a page changed
while the picture is going out would tear it. `mix` looks for the sync
whenever it is called, and so do the rules between their parts, so the
change comes within a few lines of the sync. A sync that comes while a page
is still being drawn is counted, not acted on.

The joystick is read with the sound switched off (PIA1 CB2): the
comparator's levels go out on the DAC, and the stick's Y is the cassette's
place on the sound switch, so read with the sound on they were a click
every frame. With it off, the Nano's sound bus holds its level through
the read.

The sound's interrupt takes about half of the 6809's time, so the picture
and the rules share the other half with the mixer.

### The sound

The music is three square-wave voices (a lead at 50%, a harmony at 25%, a
bass). It is on the disk as its notes, about 3 KB a level, and the 6809
makes it into samples itself (`musprep`, `synth`), the same arithmetic as
`music.py`'s `synth`, which the tests hold it to byte for byte. The squares
are band-limited: each edge is placed to a 16th of a sample and shared
between the two samples either side of it, which keeps the harmonics that
would fold back as static (inharmonic junk only 9-17 dB under the notes with
plain squares at this rate) 10-16 dB further down. A level's music is some
5000 to 40000 edges, so it is made once and kept in the extended memory; it
is played at 7.86 kHz. Each sample goes twice into the
256-sample ring that the HS interrupt plays out, one sample a scan line.
The sound effects are made by the game as it plays, on a fourth voice
(square, quarter-square or noise), stepped every frame from `music.py`'s
table: how many pairs of samples the square is on, then off. The mixer adds
it a run at a time, so a high whistle costs little more than a low one, and
`mix` is called often enough (every other column, every sprite, within the
block-making when a block is hit) that the ring never runs dry. Each level has its own tune, plus a jingle for a lost life and a
fanfare for the end of a course.

## Building and testing

```
python3 build.py         # build/nanobros.dsk, and the previews (build/level1.png ...)
python3 test_nanobros.py # the rules, in cocomini
```

`build.py` needs `lwasm`. The tests need `basic/tools/cocomini` and your own
Disk Extended Color BASIC ROMs in `basic/build` (`ref16k.rom`, `disk11.rom`).
They load the game off its disk as the board does and check:

- a question block's coin; stomping; bricks bumped and broken;
- the mushroom; being hurt big and small; a pit;
- the shell kicked into a walker;
- the flagpole, the castle, the time tally, and 1-2 read off the disk; 1-2's
  exit pipe and 1-3; 1-3's flagpole and 1-4;
- 1-3's lifts carrying him; 1-4's firebars and the Lava King hurting him,
  and his fire; the axe, the bridge, the King's fall, the end and the title;
- the title;
- how far he slides when let go, from a walk and from a run;
- crouching;
- each level's bonus room: down its pipe, in, out by the side pipe, and up
  out of the other;
- that the 6809 shifts the sprites and makes the music byte for byte as
  `build.py` and `music.py` make them.

| File | |
|---|---|
| `nb.asm` | the machine, the memory map, the game's flow |
| `load.asm` | the disk loader (through DSKCON), the level built in the extended memory, `setcell` |
| `render.asm` | the background, a piece at a time |
| `sprite.asm` | sprites, clipped, out of the extended memory |
| `play.asm` | the controls, the hero's physics and collisions |
| `actors.asm` | enemies, items, blocks bumped from below, lifts, firebars, the Lava King |
| `hud.asm` | the score line |
| `sound.asm` | the mixer, the effects, the music made from its notes |
| `art.py`, `levels.py`, `music.py` | the pictures, the levels, the tunes and effects |
