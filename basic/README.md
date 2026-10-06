# COCO2 NANO BASIC

An original BASIC for the CoCo2 Nano, written from scratch for this project
(GPL v3), so the machine can run with no Microsoft or Tandy ROM at all.  It
is a 16 KB ROM for `$8000-$BFFF`; a BASIC in `/ROMS` on the card still takes
over, as before.

It keeps Color BASIC's language and everything other software relies on --
so Color BASIC programs, cartridges, tapes and the real Disk Extended Color
BASIC 1.1 all work -- and modernises the rest:

- **graphics in the style of pygame**: screens in their own pixels and
  colours, drawing commands that take the colour last, sprites that blit to
  the pixel, and two buffers with `FLIP`;
- **structured statements**: `DO`/`LOOP` with `WHILE`/`UNTIL`, `WHILE`
  loops, and block `IF` ... `ELSE` ... `END IF`;
- **game input and timing**: `KEY()` for keys held now, the joystick
  buttons, `WAIT` for frames;
- **long variable names**: every character counts (up to 63), so `DOG`,
  `DONE` and `DO1` are three variables, and `PLAYERSCORE` is not `PL`;
- **keywords are words**: a keyword is not found inside a name, so `TOTAL`,
  `DONE` and `DOG` are variables (Microsoft's BASIC read them as `TO`+`TAL`
  and so on).  A digit straight after a keyword only goes with the ones that
  take a number (`GOTO10`, `STEP2`) and with functions (`USR0`); `DO1` is a
  name.  Keywords need a space between them and names (`IF A>B THEN`,
  not `IFA>BTHEN`); programs loaded from tape or disk are already tokenised
  and are not affected.

Extended BASIC's graphics statements (`PMODE`, `PCLS`, `PSET`, `PRESET`,
`PCLEAR`, `PCOPY`, `DRAW`, `PUT`, and `LINE`/`CIRCLE`/`PAINT`/`GET` in
their old forms) are not in it: the new set takes their place.

## The language beyond Color BASIC

| | |
|---|---|
| `SCREEN n [,set [,buffers]]` | 0 text; 1 256x192 2 colours, 2 128x192 4, 3 128x192 2, 4 128x96 4, 5 128x96 2; colour set 0/1; 2 buffers to draw one while the other shows |
| `CLS [c]` | on a graphics screen, fill it with colour c; on text, c 0-8 fills with that colour's block |
| `COLOR fg [,bg]` | the colours used when a command gives none |
| `PLOT x,y [,c]` / `POINT(x,y)` | set / read a pixel (`POINT` is -1 off the screen) |
| `LINE x1,y1,x2,y2 [,c]` | a line (`LINE INPUT` is still `LINE INPUT`) |
| `RECT x,y,w,h [,c [,fill]]` | a rectangle, filled if fill is 1 |
| `CIRCLE x,y,r [,c [,fill]]` | a circle, filled if fill is 1 |
| `PAINT x,y [,c]` | fill the area of the point's colour |
| `GET array,x,y,w,h` | a sprite from the screen into a numeric array |
| `BLIT array,x,y [,mode]` | the sprite to the screen, anywhere to the pixel: 0 copy, 1 OR, 2 XOR, 3 AND |
| `FLIP` | at the next frame, show the buffer drawn on and draw on the other |
| `WAIT [n]` | wait n frames (60 a second) |
| `KEY(k)` | -1 while key k is held: its character, 94 10 8 9 the arrows, 32 space, 13 ENTER, 1 SHIFT, 0 any key |
| `JOYSTK(4)`, `JOYSTK(5)` | -1 while the right / left fire button is held |
| `DO [WHILE c \| UNTIL c]` ... `LOOP [WHILE c \| UNTIL c]` | loops; `WHILE c` ... `LOOP` too |
| `IF c THEN` (THEN last on the line) ... `ELSE` ... `END IF` | a block IF; ELSE first on its line |
| `TRON` / `TRON OFF` | line tracing |
| `EDIT n` | line n in the line editor, as LIST shows it; ENTER stores it (change the number to copy it), BREAK leaves it alone |
| `TIMER` | frames since start-up (and `TIMER=n`) |

Every line typed -- a program line, a command, an `INPUT` -- can be edited
before ENTER: typing goes in at the cursor; left (a PC's Backspace) rubs
out the character before it; SHIFT-left and right move the cursor; CLEAR (a
PC's Home) goes to the start of the line and down to the end.

Coordinates may run off the screen: what is off it is not drawn.  Colours
are 0-3 on four-colour screens and 0-1 on two-colour ones.

Also from Extended BASIC: the maths (`^`, `SQR`, `EXP`, `LOG`, `SIN`,
`COS`, `TAN`, `ATN`, `FIX`), `DEF FN`, `HEX$`, `STRING$`, `INSTR`, `VARPTR`,
`POS`, `&H`/`&O`, `LINE INPUT`, `DEL`, `PRINT USING`, `PLAY`, `CLOADM`/
`CSAVEM`.

On the CoCo2 Nano, number arrays live in **extended memory**: 1 MB of the
board's SDRAM outside the 6809's 64K, through a port at `$FF50-$FF53`
(three address bytes, high first, then a data byte; the address steps on
after each read or write of the data byte).  So `DIM` of even a 50 KB array
costs main memory only its few bytes of header, and a program keeps the
CoCo's RAM for its text, strings and simple variables.  Each array can be up
to 64 KB (about 13,000 numbers); together they can fill the megabyte.  An
element is copied into a 5-byte cell in the direct page to be used, so
`VARPTR` of such an element gives that cell's address.  String arrays stay
in main memory.  The cold start looks for the port (it writes `$A5` to
`$FF52` and reads it back), and on a real CoCo, or anywhere without it, every
array stays in main memory as before.  `tools/cocomini -X` emulates the port;
`XMEM=1 tools/runtests.sh` runs every test with it.

Variables are stored with their whole names: a simple variable is a byte
of the name's length (bit 7 for a string, bit 6 for a `DEF FN`), the name,
then the 5-byte value; an array is its total length, that name byte and
name, then the subscripts and elements as before.  `VARPTR` still gives the
value's address; machine code that walked Microsoft's 7-byte entries would
need to follow the new layout.

## How it can be original and still compatible

The code is new.  It is written from what BASIC *does* -- the manuals, and
running the same programs on the real ROMs as a black box -- never from
Microsoft's code.  What has to be the same is the *interface* other software
depends on, and that is a set of facts, not code: the vector table at
`$A000` and the hardware vectors; the RAM map (the direct page, the `$0100`
vectors and RAM hooks, the command-table stubs, the buffers); the data
formats (program lines, variables, strings, floating point, cassette
blocks); token and error numbers; and the addresses inside BASIC that Disk
BASIC calls.  Disk BASIC also fixes the keyword numbering (its own start at
`$CE`), which is why the new keywords sit where Extended BASIC's graphics
were.

## Building and testing

```bash
make            # build/nanobasic.rom, 16 KB
make test       # every program in tests/
```

Needs `lwasm` (lwtools).  The sources use long branches throughout;
`tools/relax.py` shortens each one that fits.  If a half of the ROM
overflows, `tools/layout.py` shares the files between the halves again.

`tools/cocomini` is a headless CoCo 2 (XRoar's 6809 and a minimal machine,
with a cassette deck) that runs a ROM, types into it and prints the screen.
A test in `tests/` is run on Microsoft's ROMs (your own `bas13.rom` and
`extbas11.rom`, joined as `build/ref16k.rom`; neither is in the repository)
and on this one, and the screens must match.  Tests of this BASIC's own
features say `#GOLD` and are compared with their `.out` file instead
(`tools/runtests.sh --bless NAME` writes it).  `tools/shot.py` renders the
graphics screen a program leaves to a PNG.

Known differences from Microsoft's ROMs in the tests: the last digit of
some transcendental results (ours is the more accurate one) and `MEM`.

## Still to do

`RENUM`, `DLOAD`; the Disk BASIC entry points and RAM-hook call
sites; then building it into the bitstream.
