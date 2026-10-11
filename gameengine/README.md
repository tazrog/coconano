# CoCo2 Game Engine

A Linux program for making Color Computer 2 games in 6809 machine code
without writing the machine code yourself.  You write the game in a small
BASIC-like language, draw its sprites and pictures in the built-in editor,
and the engine turns it into 6809 assembly, assembles it with `lwasm`, and
puts it on a disk (`.dsk`) and a tape (`.cas`).

The game it makes needs nothing from the BASIC ROMs, so it runs the same
under **Extended Color BASIC**, **Disk Extended Color BASIC** and COCO2 NANO
BASIC, on a real CoCo 2, in XRoar, and on the **CoCo2 Nano** -- and goes back
to BASIC when it ends.

```
python3 cge.py                         the editor
python3 cge.py build examples/starter  build from the command line
python3 cge.py run examples/starter    build, and run it in XRoar
python3 cge.py sim examples/starter    build, and play it on the Nano simulator
python3 cge.py modes                   the screen modes
```

Needs Python 3 with GTK 3 (PyGObject, which most Linux desktops have) and
`lwasm` from [lwtools](http://www.lwtools.ca/).  XRoar is optional (the Run
button); it needs your own CoCo ROMs where it looks for them.

## Making a game

1. **New** offers a template to start from -- each one a whole game to change
   (below) -- and a name; the game gets a folder of its own in `~/CoCo2Games`.
2. **Script** is the game.  The language is below and in the editor's
   **Reference** tab.
3. **Sprites** is where the pictures are drawn: sprites, and whole-screen
   pictures too (a sprite can be the size of the screen).
4. **Build** picks the memory the game may use and makes the files.
   **Run** starts XRoar (with its SDL window, `-ui sdl`) on the disk with
   `LOADM"NAME":EXEC` typed in.  What XRoar says goes to `build/xroar.log`,
   and if it stops at once, the Messages panel shows why.

On a CoCo with Disk BASIC: `LOADM"NAME":EXEC` (or `RUN"NAME"`, the little
loader the disk also has).  On the tape: `CLOADM:EXEC`.  On the CoCo2 Nano,
copy the `.dsk` into the card's `DISKS` folder.

A project is a folder: `project.json` (name, memory model), `game.cgs` (the
script), `sprites.json` (the sprites).  `build/` gets `NAME.dsk`, `NAME.cas`,
`NAME.bin` (the LOADM file), `NAME.asm` (the 6809 source -- read it, it is
there to learn from) and `NAME.lst` (lwasm's listing).

## The Nano simulator

**▶ Nano** in the editor's header, **Run on the Nano simulator** under
Build, or `python3 cge.py sim PROJECT` all open a window with a CoCo 2 in it.
It runs `coco2/basic/tools/cocomini` live:
- XRoar's 6809, with Disk BASIC and the game's disk in drive 0;
- the Nano's 1 MB of extended memory, so NANO-model games run;
- the picture drawn as the Nano draws it: its palette, its character ROM
  and its artifact filter, 60 fields a second;
- the sound through PipeWire, PulseAudio or ALSA, whichever is there.

It types `LOADM"NAME":EXEC` itself. Pressing ▶ Nano again with it open
starts the new build in the same window, on the same BASIC, and closing the
editor closes it.

| | |
|---|---|
| keyboard | the CoCo's: Esc is BREAK, Home is CLEAR, Backspace the left arrow |
| mouse over the picture | the right joystick; the left button is its fire button |
| BASIC | your own Microsoft ROMs as XRoar keeps them (`~/.xroar/roms`: bas13, extbas11, disk11), or COCO2 NANO BASIC with NANO DOS |
| artifacts | phase A (the Nano's default), B, or off |
| also | Reset, Start again, the size (1-3×), Mute, frames a second |

It is not cycle-exact video. Each field shows the screen as it stands at the
field's end, so a game that changes modes partway down the screen looks
different there.

## The editor

```
+--------------+-------------------------------+------------------+
| Script       |                               | Help for the     |
| Sprites      |   the section you are in      | statement at the |
| Build        |                               | cursor, and the  |
| Reference    |                               | mode's colours;  |
| Project      |                               | the sprite's     |
| Toolbox      +-------------------------------+ settings; the    |
| Sprites      |   Messages                    | memory map       |
+--------------+-------------------------------+------------------+
```

- **Left:** the sections, the project, a **toolbox** of every statement in
  groups (with a search box), and the **sprites** as thumbnails.
- **Right:** whatever helps with the section you are in -- for the script,
  what the statement under the cursor does and the colours of the `MODE` in
  force there; for a sprite, its settings, a strip of its frames, a live
  preview and its memory; for a build, a picture of the memory map and the
  files.
- **Messages:** errors and warnings; click one to go to its line.  The script
  is checked as you type (a moment after you stop), so mistakes show before
  you build.

Drag and drop:

| Drag | Onto | Does |
|---|---|---|
| a statement from the toolbox | the script | puts it there, ready to fill in (double-click: at the cursor) |
| a sprite from the sprite list | the script | `SPRITE NAME, 0, 0` there |
| a colour from the right panel | the script | its number (click: at the cursor) |
| a picture from a file manager | the canvas | brings it into the frame, each pixel the nearest colour the mode has |
| a picture | the sprite list, or the window | a new sprite of its size (up to a whole screen) |
| a sprite, up or down | the sprite list | a new order |
| a frame | the frame strip | a new order (animation) |
| a game's folder, or its `.cgs` | the window | opens it |
| the disk, tape, LOADM file or source | a file manager or the SD card | copies it there |

## Templates and examples

Every folder in `examples/` is a complete game, and **New** offers each one as
a template:

| Template | Mode | Memory | Shows |
|---|---|---|---|
| Blank game | CG6, 2 pages | 32K | the shape of every game: a saved background, a loop, keys, a score |
| Cosmic Catch | CG6, 2 pages | 32K | sprites, HIT, sound, a saved background |
| Breakout | CG6 | 32K | arrays, collisions by arithmetic, drawing only what changes |
| Space Raid | CG6, 2 pages | 32K | animated sprites, shots and aliens in arrays, waves |
| Snake | SG4 | 32K | semigraphics blocks and text on one screen |
| Artifact colours | RG6A, 2 pages | 32K | PMODE 4's artifact colours, and asking which phase |
| City Flight | CG3, 2 pages | NANO | a world 8 screens long, 72 KB in the extra memory, scrolled with VIEW |
| Map Explorer | CG3 | NANO | a 128 x 128 map, 32 KB, in the extra memory by itself |

The toolbox's first group, **Ready-made**, has the pieces most games need,
to drag in: a game loop over a saved background, a title screen, score and
lives, moving with the arrows, something bouncing, a scrolling world, a big
map in extra memory, the artifact colour check, and a pause key.

## The CoCo2 Nano's extra memory, without trying

With the memory model set to **NANO**, the game uses the Nano's 1 MB of extra
memory by itself:

- **screen slots** (`SAVESCREEN`, `LOADSCREEN`, `VIEW`) live there: up to 128
  of them, 8 KB each;
- **every array of 512 bytes or more** lives there too: `DIM MAP(16383)` is
  32 KB, far more than a CoCo has room for, and reads and writes like any
  array.  `DIM A(10) IN XMEM` sends a small one there as well.  They start
  at 0, as BASIC's do;
- `VIEW x` turns the slots into one world up to 128 screens wide;
- `XPOKE` / `XPEEK` reach any byte of the megabyte.

The Build section's memory map says what went where.  The arrays fill the
megabyte from the bottom and the slots from the top; the build stops if they
would meet.  (XRoar has no extra memory: a NANO game needs the Nano, or the
64K model -- with fewer slots, and arrays in RAM -- to try it there.)

## The screen modes

Every mode the MC6847 and the SAM can make:

| Mode | Size | Colours | Bytes |
|---|---|---|---|
| `TEXT` | 32 x 16 characters | text | 512 |
| `SG4` | 64 x 32 blocks | 8 + black, one a byte | 512 |
| `SG6` | 64 x 48 blocks | 2 + black | 512 |
| `SG8` / `SG12` / `SG24` | 64 x 64 / 96 / 192 blocks | 8 + black | 2K / 3K / 6K |
| `CG1` | 64 x 64 | 4 | 1K |
| `RG1` | 128 x 64 | 2 | 1K |
| `CG2` | 128 x 64 | 4 | 2K |
| `RG2` (PMODE 0) | 128 x 96 | 2 | 1.5K |
| `CG3` (PMODE 1) | 128 x 96 | 4 | 3K |
| `RG3` (PMODE 2) | 128 x 192 | 2 | 3K |
| `CG6` (PMODE 3) | 128 x 192 | 4 | 6K |
| `RG6` (PMODE 4) | 256 x 192 | 2 | 6K |
| `RG6A` (PMODE 4, artifact colours) | 128 x 192 | black, blue, orange, white | 6K |

The colours are the CoCo2 Nano's own (`coco2/src/video/mc6847.v`), and the
sprite editor offers only what the chosen mode can show: the 4-colour modes
green, yellow, blue, red (colour set 0) or buff, cyan, magenta, orange (set
1); the 2-colour modes black and green, or black and buff.

The **semigraphics** modes draw with the text screen's blocks.  SG8, SG12
and SG24 are the old trick of stepping the SAM's rows faster while the VDG
still counts its 12-line character cells.  In all of them **the blocks of one
byte share a colour** -- the hardware's rule; the editor shows the bytes as
thick squares and keeps their blocks one colour, so what you draw is what
you get.  **SG6** does not exist on the CoCo2 Nano or on a CoCo 2 with the
MC6847T1 (it shows as SG4 there), and since the CoCo wires the VDG's A/S
pin to bit 7, which is also a colour bit, it has only two colours.  **RG6A**
is PMODE 4 seen on a television: artifact colours (turn them on in the
Nano's settings or XRoar), black, blue, orange and white -- the two hues swap
on a machine of the other phase.  The colours are the Nano's own:
`modes.artifact_row()` is a copy of its artifact filter, which the sprite
preview uses too, edges and all.  A game can't tell which phase a machine
has, so the usual way is to show the player a blue box, ask, and if it looks
orange use `ARTIFACT 1`, which swaps blue and orange in everything the game
draws (POINT still gives the colour it asked for).  `MODE PMODE0` to
`MODE PMODE4` work too (and `PMODE4A` for RG6A); every PMODE is offered in
both colour sets.

## Memory

| Model | For | What it changes |
|---|---|---|
| **32K** | any CoCo | everything below `$7C00`, where BASIC keeps its strings and stack |
| **64K** | a 64K CoCo | the SAM's all-RAM map while the game runs: screen slots and big arrays go to `$8000-$FEFF` |
| **NANO** | the CoCo2 Nano | screen slots in its 1 MB of extra memory; `XPOKE`/`XPEEK` reach all of it |

The game loads at `$0E00`: the screen pages first (one or two, on 512-byte
boundaries, as the SAM needs), then a page for the game's own direct page,
then the code, the sprites and the data; the variables, arrays and slots
after that are cleared when it starts, not loaded.  The build says how much
is left, and stops if the game would reach `$7C00`.  The 6809's interrupt
vectors stay in ROM in both of the SAM's maps (on the Nano too), so the
64K model only has to replace the IRQ's jump in page 1.

## Screen slots: the fast way to draw

Drawing a detailed background every frame is slow.  Draw it once,
`SAVESCREEN 0`, and each frame `LOADSCREEN 0` puts it back -- a copy two
bytes at a time, far faster than drawing -- then the sprites go on top and
`FLIP` shows it.  *Cosmic Catch* works this way.  In 32K the slots take RAM
(one CG6 slot is 6K); in 64K they go above `$8000` (five CG6 slots); on the
Nano there are 128 of them in its extra memory.

## The language

```
MODE m [, css [, pages]]      the screen (above).  pages 2: draw on one, show the other
CLS [c]   COLOR c   PLOT x, y [, c]   LINE x1, y1, x2, y2 [, c]
RECT x, y, w, h [, c]  (filled)   BOX x, y, w, h [, c]  (outlined)
SPRITE name, x, y [, frame]    a sprite drawn in the editor
TEXT x, y, item, ...           strings and numbers; TEXTCOLOR c [, background]
FLIP   VSYNC   WAIT frames     (60 frames a second)
SAVESCREEN n   LOADSCREEN n   SLOTS n
SOUND pitch, frames            pitch 1 (low) - 255 (high)
x = expression                 + - * / MOD = <> < > <= >= AND OR XOR NOT
DIM a(n) [, b(m) AS BYTE]   TABLE t = 1, 2, 3   CONST N = 1
IF c THEN ... [ELSE ...]       on one line, or with ELSEIF / ELSE / END IF
FOR v = a TO b [STEP k] ... NEXT      WHILE c ... WEND
DO [WHILE|UNTIL c] ... LOOP [WHILE|UNTIL c]      EXIT
name:  GOTO name     SUB name ... END SUB   CALL name   RETURN   END
POKE a, v   PEEK(a)   XPOKE bank, a, v   XPEEK(bank, a)   RANDOMIZE
ARTIFACT 0|1   RND(n)  ABS  SGN  MIN  MAX  FRAMES  KEY(UP) KEY("A")  ANYKEY  JOY(n)  FIRE(n)
POINT(x, y)  HIT(x1, y1, w1, h1, x2, y2, w2, h2)  WIDTH(sprite)  HEIGHT(sprite)
ASM ... END ASM                6809 assembly, as lwasm reads it (a variable X is V_X)
```

Numbers are whole, 16-bit and signed.  `RND(n)` is 0 to n-1.  Sprites in the
bitmap modes go anywhere to the pixel (they are stored once for each pixel
offset within a byte -- or once, set "whole bytes only", for less memory),
are clipped at the screen's edges, and can have **see-through** pixels where
the screen shows -- drawn with the checked swatch or the right button.
See-through is not one of the colours (the sprite carries its own mask), so
every colour of the mode stays free: all four in the 4-colour modes.  A
picture brought in keeps its transparent parts see-through.  Semigraphics sprites are placed in character cells.

## How it is checked

`tests/test_engine.py` builds small games (65 checks) and runs each on Microsoft's
Disk Extended Color BASIC 1.1 in `coco2/basic/tools/cocomini`, the CoCo2
Nano project's emulator, typing `LOADM"T":EXEC`, then reads what the
hardware would: the VDG mode from `$FF22`, the SAM's V and F bits, and the
screen page byte by byte.  Four more run the simulator's machine live
(`cocomini -G`): its colours and border, the stick and button reaching the
game exactly, the sound at two pitches, and 60 fields a second.  It covers every mode, sprites at every pixel
offset and clipped at each edge, two pages and FLIP, screen slots in all
three memory models, the arithmetic and every statement, KEY, the return
to BASIC, and the tape loaded with CLOADM on Extended BASIC alone.  It needs
`coco2/basic/build/ref16k.rom` and `disk11.rom` -- your own ROMs, which are
never in the repository.

## The files

| | |
|---|---|
| `cge.py` | the command line, and the editor when run on its own |
| `cge/compiler.py` | the language to 6809 assembly, and the memory layout |
| `cge/runtime.asm` | the 6809 runtime every game includes: modes, drawing, sprites, text, keys, joysticks, sound, numbers, slots |
| `cge/modes.py` | the modes, the Nano's palette, and pixels to bytes |
| `cge/sprites.py` | the sprite file, and sprites to the bytes `rt_sprite` draws |
| `cge/font.py` | the 3 x 5 font for text in the graphics modes |
| `cge/disk.py` | RS-DOS `.dsk` and `.cas` images |
| `cge/build.py` | compile, assemble, check, package; XRoar |
| `cge/nanosim.py` | the Nano simulator's window, on cocomini live |
| `cge/gui.py` | the editor (GTK 3; no cairo needed) |
| `cge/help.py` | every statement's help and toolbox snippet, and the ready-made pieces |
| `examples/` | the eight games, which are also New's templates (`project.json`'s `template`) |
