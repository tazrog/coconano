# TOWER SPY

An elevator-spy arcade game for the **CoCo 3** (512K) and the **CoCo 3
Nano**, with an edition of its own for a **64K CoCo 2** (and the CoCo 2
Nano). Drop onto the roof of a 30-storey tower at night, ride its lifts
down floor by floor, slip through every red door to take the secret files
behind it, and get away in the car waiting in the garage. Agents come out
of the blue doors to stop you.

```
RUN"TOWERSPY"
```

The disk is [`TOWERSPY.DSK`](TOWERSPY.DSK), the same for both machines: the
loader starts the CoCo 3 edition on a CoCo 3 and the CoCo 2 edition on
anything else.

- **CoCo 3**: Tandy's Disk Extended Color BASIC (a real CoCo 3) or SUPER
  COCO NANO BASIC (the Nano's `COCO3.ROM`). It needs 512K; on a 128K CoCo 3
  the loader says so and stops.
- **CoCo 2**: a real 64K CoCo 2 with Disk Extended Color BASIC, or the
  CoCo 2 Nano with Microsoft's ROMs or its own NANO BASIC and NANO DOS. It
  needs 64K; with less, the loader says so and stops. It uses nothing the
  Nano adds (no extended memory, no double speed). See
  [The CoCo 2 edition](#the-coco-2-edition).

All of it (the name, the people, the building, the music) was made for
this game. It plays like the elevator-action arcade games of the early
'80s but copies none of them.

The player's manual, every rule with pictures from the game itself, is
[`manual/towerspy_manual.html`](manual/towerspy_manual.html): open it in a
browser, or print it to PDF. `manual/make_manual.sh` takes the pictures afresh
(`manual/shots.py`) and prints `TOWERSPY_Manual.pdf` with headless Chromium.

## Playing

| Key | Joystick (right) | |
|---|---|---|
| ← → | left, right | walk |
| ↑ | up | jump; at a red door, go in; in a lift, take it up |
| ↓ | down | duck; in a lift, take it down |
| SPACE or X | button 1 | fire |
| Z | button 2 (CoCo 3) | jump |
| P | | pause |
| C (title) | | RGB or composite colours |

Start with SPACE or ENTER, or the joystick's button (which turns the
joystick on).

- **Lifts** run up and down their shafts by themselves. Step into one when
  it stops at your floor, then hold ↑ or ↓ to ride it a floor at a time.
  No lift goes all the way: change lifts to get down. Don't stand under a
  lift coming down, and catch an agent under yours for 300.
- **Red doors** have the files. Stand in front of one and press ↑ (500).
  The HUD shows how many are left. The car won't go until you have them
  all.
- **Agents** walk at you and shoot high or low. Duck under the high shots
  and jump over the low ones. Shoot one (100) or jump-kick one (150). They
  duck and jump your shots too.
- **Lamps**: shoot one while jumping and it falls on whoever is under it
  (300), and the lights go out for a while.
- **The garage**: walk to the car with every file to finish the level
  (2000 bonus). A life every 10,000. Eight buildings, harder each time
  round.

## How it works

- **The screen**: the GIME's 256×192 in 16 colours. The *whole building*
  (32 storeys of 32 lines, 128K) is drawn once into each of two screens
  in the 512K (blocks `$00-$0F` and `$10-$1F`). Scrolling is just the
  GIME's vertical offset, and the page flip happens in the field IRQ, so
  the game runs at a steady 30 frames a second. Each screen keeps its own
  record of where each lift, door and lamp was last drawn, and only
  what changed is drawn again. A moving lift redraws only its top and
  bottom lines.
- **Sprites** are compiled by `build.py` into 6809 code (`LDD #/STD` for
  solid pairs, masked writes for edge bytes), two dot-shifts and two
  facings of every frame, in banks (blocks `$20` up) that the MMU puts at
  `$4000` to call. What is under each sprite is saved first and put
  back, last first, before that screen is drawn on again.
- **Sound**: three voices mixed in the GIME timer's FIRQ, about 3,500
  times a second, into the 6-bit DAC: the tune, the bass (or a sound
  effect's tone), and noise. The field IRQ steps the tunes and the
  effects 60 times a second.
- **Memory**: code `$C000-$FDFF` (blocks `$30`, `$31`), data and the start
  at `$6000`, variables at `$1000` (the direct page), save-under at
  `$2000-$3FFF`. The loader `LOADM`s each block's file at `$4000` with
  that block put there (`POKE &HFFA2`), as NANO LEDGER's CoCo 3 edition
  does.

## The CoCo 2 edition

The same building, rules, levels and tunes, made to fit a 64K CoCo 2's
0.89 MHz 6809 and 6847 VDG:

- **The picture** is PMODE 4 (256 x 192) seen through NTSC artifact colour:
  black, white, blue and orange, the CoCo 2's own four. The people and the
  building are drawn for it (`art2.py`): 8 colour dots across a figure.
  A CoCo 2 can power up with blue and orange the other way round; the
  title shows a red door, and **C** swaps them if it is blue. (A PAL CoCo
  2 shows no artifact colour: black and white.)
- **The whole building** is one 32K picture at `$0400-$83FF`, and the SAM's
  display offset shows the camera's 192 lines of it, for nothing, in steps
  of 16 lines: the view moves in quick half-storey steps rather than a line
  at a time. The code and data are in the RAM under the ROMs
  (`$8400-$EFFF`), the tables at `$F000`.
- **One screen**, drawn on while it shows. The sprites (a figure is a head,
  a body and legs, each kept shifted to the four places in a byte and
  facing each way) are put back and drawn again each frame just after the
  beam has gone below the spy, so he is never missing from a field. The
  HUD and the messages are overlays that stay up from frame to frame and
  are drawn again only when they must be.
- **The sound**: a CoCo 2 has no timer, so the 6809 makes it when it has
  nothing else to do. The effects play while a frame waits for its field;
  the tunes (two voices) play between the play: on the title, GET READY,
  a building cleared and GAME OVER. There is no tune during the play.
- **30 frames a second**, as the CoCo 3's, slowing for a frame now and
  then when the screen is busy.

The loader (from line 200) checks for 64K (`boot2.asm`, at `$2E00`),
LOADMs the game in two parts at `$3000`, has each copied up under the
ROMs, and starts it. No `PCLEAR`: NANO BASIC has none.

| | |
|---|---|
| `tspy2.asm` | the top: the start, the data, the includes |
| `defs2.asm` | the hardware, the memory map, the variables, the tables |
| `main2.asm` | start-up, the title, the frame loop, keys and joystick |
| `draw2.asm` | the HUD, the messages (overlays), the moving things |
| `bg2.asm` | the building: drawn whole, and kept up to date |
| `gfx2.asm` | addressing, the display offset, sprites, text, pieces |
| `snd2.asm` | the effects in the idle time, the tune player |
| `boot2.asm` | the loader's helper: 64K?, copy, start |
| `art2.py` | the pictures in the CoCo 2's four colours |
| `build2.py` | the CoCo 2 edition built (build.py calls it) |
| `harness2.py` | as `harness.py`, in `coco2/basic/tools/cocomini` |

`game.asm` (the rules), `levels.py` and `music.py` are both editions';
each has its own drawing of the moving things (`draw3.asm`, `draw2.asm`).

## Building

```bash
python3 build.py          # TOWERSPY.DSK (and build/towerspy.dsk)
```

It needs `lwasm` (lwtools); set `LWASM=` if it is not on the `PATH`.
The sources:

| | |
|---|---|
| `tspy.asm` | the top: memory map, strings, includes |
| `defs.asm` | the hardware, the variables, the tables |
| `main.asm` | start-up, the title, the frame loop, keys and joystick, palettes |
| `game.asm` | the rules: the spy, lifts, agents, shots, lamps, camera (both editions') |
| `draw3.asm` | the HUD, the messages, everything that moves, drawn |
| `bg.asm` | drawing the building and keeping each screen up to date |
| `gfx.asm` | screen addressing, save-under, sprites, boxes, text |
| `snd.asm` | the FIRQ synthesizer, the tune player, the effects |
| `art.py` | the palette, the characters and the building's pieces |
| `levels.py` | the eight buildings, made from seeds and checked to be passable |
| `music.py` | the tunes and the sound effects |

`harness.py` plays the game in `coco3/basic/tools/cocomini3` (live and
unpaced, under SUPER COCO NANO BASIC, or Tandy's ROMs with `tandy=True`):
hold keys, step frames, read and poke memory, take pictures. For it,
`cocomini3` now has the GIME's timer and its IRQ/FIRQ (TMR and VBORD).
