# CHOMP — an arcade maze game for the CoCo2 Nano

A Pac-Man-style game written for the CoCo2 Nano, as close to the arcade game
as the machine allows. It uses the same maze, speeds, ghost behaviour and
timers, level by level, plus sound and the joystick. It runs from a Disk
BASIC disk.

![the title](build/t_title.png)

## Playing it

1. Copy **`chomp.dsk`** into the `DISKS` folder of the Nano's microSD card,
   and mount it in drive 0.
2. In Disk Extended Color BASIC: **`RUN"CHOMP"`**.

The first run loads the pictures and sounds into the Nano's extended memory,
in about 7 seconds, and then the title appears. A run after a reset finds them
still there and starts at once.

| On the title | |
|---|---|
| **Fire button** | start, steering with the **right joystick** |
| **Space bar** | start, steering with the **arrow keys** |
| **S** | swap blue and orange, for a Nano whose artifact colours are set to phase B. The maze should be **blue**. The first swap takes about three seconds. |

In play, the arrow keys always work, and in joystick mode the stick works
too. Steering is four-way, like the arcade's stick. Push a direction before a
junction and he turns as soon as he can, cutting the corner as the arcade
lets him. A tap is enough: the direction is remembered for 0.4 s (24 fields)
after it is let go, so a turn asked for just before a junction is still
taken there. The arcade's stick stays where it is pushed, and a key does not,
so this makes a key turn as surely as the stick. A tap with no turn to take in
that time is forgotten, and he carries on the way he was going. The stick
counts as pushed a third of the way out from the middle.

When more than one way is held, the one pushed last wins. You can keep left
held and press up, and he turns up at the next opening. A stick moved from
left to up-left counts as up, and stays up while it is held there. A stick
pushed straight to a diagonal takes the way across the one he is going.

## What it takes from the Nano

None of this runs on a real CoCo 2:

- **The 6809 at double speed with the picture still on.** POKE 65497 (SAM
  R1) on a real CoCo 2 loses the display. The Nano's VDG reads memory
  through its own port, so the picture keeps going. The game needs all
  1.79 MHz.
- **Its 1 MB of extended memory** (`$FF50`-`$FF53`). The sprites, the maze
  pictures and all the sound live there: 130 KB, read through the port as
  the game draws and plays. The game needs firmware with extended memory
  (20261006 or later). Without it, it says so and stops.
- **64K mode** for the two screens and the clean copy of the maze.
- **Artifact colours** through the Nano's own filter. PMODE 4's black and
  white become black, blue, orange and white. Mixing them line by line gives
  the ghosts their colours: Blinky dark red-orange, Pinky pale pink, Inky light
  blue, Clyde light orange. Pac-Man is solid orange.

## The arcade game's rules

Positions are kept in the arcade's own pixels; the maze is 224 × 248 of them.
Only the drawing scales them, 1:1 across and ¾ down. A tile is exactly one
screen byte across. What is in:

- **The maze:** 240 dots, 4 energizers, the tunnels, the ghost house and its
  door. Two hidden tiles each side of the tunnel make it 32 wide, as in the
  arcade.
- **Speeds by level** as percentages of the arcade's 75.76 px/s:
  - Pac-Man: normal and frightened speeds.
  - Ghosts: normal, frightened and tunnel speeds.
  - Cruise Elroy 1 and 2: Blinky speeds up at 20/10 dots left on level 1, up
    to 120/60 on later levels. As Elroy he chases even in scatter mode, and
    after a death he waits until Clyde is out.
  - Pac-Man stops for 1 frame per dot and 3 per energizer.
- **Ghost movement:** each ghost picks its exit from the next tile one tile
  ahead, the shortest straight line to its target, ties going up, left, down,
  right. Ghosts never turn back except when forced, and never turn up from
  the four no-up tiles beside the house and Pac-Man's start.
- **Targets:**
  - Blinky goes for Pac-Man.
  - Pinky aims 4 ahead of him, with the arcade's up-direction overflow
    (4 up and 4 left).
  - Inky doubles the vector from Blinky to 2 ahead of Pac-Man.
  - Clyde chases unless within 8 tiles, when he heads for his corner.
  - In scatter each goes for its own corner.
- **Scatter and chase** on the arcade's schedule for levels 1, 2-4 and 5+.
  The ghosts reverse at each change, and the timer stops while they are blue.
- **Frightened ghosts:** times 6, 5, 4, 3, 2, 5, 2, 2, 1… seconds by level,
  with 5 or 3 flashes, or none from level 17. They choose at random. Eaten
  ghosts score 200, 400, 800, 1600, the game holds for a second showing the
  score, and the eyes go home and the ghost comes back out.
- **The ghost house:** Pinky leaves at once, Inky after 30 dots and Clyde
  after 60 on level 1 (0/0/50 on level 2, none after). Anyone is let out if
  no dot is eaten for 4 seconds (3 from level 5). After a death the house
  uses the arcade's single counter instead: 7, 17, 32.
- **Fruit** after 70 and 170 dots, for 9-10 seconds, cherry to key at
  100-5000 points. The panel shows the last seven levels' fruit.
- **Lives:** one extra life at 10,000. READY!, the death sequence, and the
  maze flashing at the end of a level. The high score is kept while the
  machine is on.

Not in, so far: the intermissions (cut scenes after levels 2, 5, 9, 13 and
17), the attract-mode demo, the second player, and level 256's broken
screen. After 255 it plays as level 21.

**Sound.** The siren speeds up as the maze empties, and there are the
frightened warble, the eyes going home, the wa-ka, eating a ghost or a fruit,
the extra life, the death and an intro tune. They are made the way the arcade
makes its sounds: 32-sample waveforms with a pitch and volume per frame. The
waveforms, sweeps and tune are this game's own; nothing is copied from the
arcade machine. `python3 sounds.py` writes each one as a WAV to listen to.

## How it works

| | |
|---|---|
| **Sound** | The HS interrupt plays one sample per scan line (15.7 kHz) from a 256-byte ring. It takes 13 bytes at BASIC's IRQ jump, `$010C`. The game fills the ring by mixing two 7.87 kHz streams from the extended memory: the siren channel (always looping: siren, frightened, eyes, or silence) and one effect. |
| **Picture** | PMODE 4, two pages, flipped in the vertical blank. Each page keeps a list of what was drawn on it, put back from the clean copy (`$8000`) before the next drawing. Sprites are 8 colour pixels by 12 lines, masked, and read from the extended memory. The moving ones are pre-shifted **8 ways, a screen pixel apart**: a colour pixel is two screen pixels and its colour is which of them is lit, so an odd shift is made from the picture with blue and orange swapped, and the two swaps cancel. They move a screen pixel at a time, half a colour pixel. At colour-pixel steps a Pac-Man eating dots (under a colour pixel a picture) had pictures where he did not move at all, which showed as a stall at every other dot. |
| **Time** | The rules run every field, 60 a second, and always first. A picture is drawn whenever the last one has been shown: every field when there is time (56 a second down an empty corridor), every other one when there is not (eating dots, about 43). Each is shown at the next field sync after it is finished, in the blanking. The Nano's VDG takes a new start address at once, not at the top of the picture, so a page shown any later than that is shown part way down: the old page above that line and the new one below it, a tear that moves. A field is about 29,800 cycles, and the sound is most of it: the interrupt takes about 14,700. The mixer adds the wa-ka (the effect playing most of the time) in the same pass as the siren, out of main RAM at `$B000`, and only fills the ring once 32 pairs are free; the score redraws only the digits that change; the sprite's 12-line draw and put-back are unrolled. `nskip` counts the fields a picture waited for the last one to be shown. |
| **Loading** | `CHOMP.BAS` sets R1 and LOADMs the game (10 KB at `$3000`). The game, while Disk BASIC is still in the ROM, reads `CHOMPD.DAT` itself, a sector at a time through DSKCON. It walks the directory and the FAT and decodes the sounds (4-bit deltas on the disk) straight into the extended memory. This takes about 7 s where LOADM took 30. |

Memory, once running:

| | |
|---|---|
| `$0000`-`$00FF` | the game's variables |
| `$010C` | the HS interrupt handler |
| `$0400` | the sample ring |
| `$0500` | the tile map: walls, dots, tunnel, the no-up tiles, the house |
| `$0900`, `$0A00` | each page's list of what to put back |
| `$0B00` | Pac-Man and the four ghosts |
| `$0E00` | page A |
| `$3000` | the game |
| `$8000` | the clean screen |
| `$9800` | page B |
| `$B000` | the wa-ka's two halves, copied out of the extended memory |

## Building and testing

```bash
python3 build.py         # build/chomp.dsk, and copy it to chomp.dsk yourself
python3 test_chomp.py    # 29 checks of the rules, in cocomini
```

`build.py` needs `lwasm` (lwtools). It writes `data.asm`: the sprites,
pre-shifted, the maze, the font, the tile map, the level tables and the
sound table. It packs the extended memory's contents into `CHOMPD.DAT`, and
writes `build/xmem.bin`, the same contents as one file for development.

The tests run the game in `coco2/basic/tools/cocomini`, live and unpaced
(`harness.py`). They set up moments by writing memory, then read back
positions, timers and states:
- Pac-Man's and the ghosts' speeds on levels 1 and 2, Elroy, the tunnel
  slowdown;
- the scatter/chase change at 7 s;
- the house releases;
- the scatter corners;
- energizers, eating a ghost and the eyes going home;
- death, game over, the last dot and level 2;
- the fruit, the extra life, the tunnel wrap, cornering, a tapped turn,
  a turn with the old key still held, the stick on a diagonal;
- the joystick, the colour swap, and the sound.

cocomini gained what this needed:
- SAM R1 double speed (114 cycles a line);
- `-x FILE` to preload the extended memory and `-Y FILE` to save it;
- `-o FILE` to save the final picture;
- `-u` for unpaced live mode;
- the live commands `d` (read memory) and `w` (write memory).

`./run.sh SECONDS OUT.ppm` runs the game headless and keeps its last picture.

| File | |
|---|---|
| `chomp.asm` | start-up, the interrupt, the sound mixer |
| `load.asm` | `CHOMPD.DAT` into the extended memory |
| `draw.asm` | pages, sprites, the restore lists, text, the panel |
| `game.asm` | the rules, the states, the title |
| `maze.py`, `gfx.py` | the maze, and its picture |
| `sprites.py` | Pac-Man, his death, the ghosts, the fruit |
| `sounds.py` | every sound |
| `build.py` | all of it into a disk |
| `harness.py`, `test_chomp.py`, `run.sh`, `ppm2png.py` | testing |
