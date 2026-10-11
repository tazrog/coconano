"""reference.py -- CoCo Game Script, the language, in one page (the editor's
Reference tab shows it, and the README has it too)."""

TEXT = r'''COCO GAME SCRIPT -- the language
=================================

Whole numbers only: -32768 to 32767.  No line numbers.  Upper or lower case.
A ' or REM starts a note.  A : puts two statements on one line.

THE SCREEN
  MODE m [, css [, pages]]    m: TEXT SG4 SG6 SG8 SG12 SG24 CG1 RG1 CG2 RG2
                              CG3 RG3 CG6 RG6 RG6A.  PMODE0-PMODE4 are
                              RG2 CG3 RG3 CG6 RG6, and PMODE4A is RG6A:
                              PMODE 4 in artifact colours (black, blue,
                              orange, white)
                              css: colour set 0 or 1.  pages: 1, or 2 to
                              draw on one while the other shows (FLIP)
  CLS [c]                     the page drawn on, all colour c
  COLOR c                     the colour used when none is given
  PLOT x, y [, c]             a pixel (a block in the semigraphics modes)
  LINE x1, y1, x2, y2 [, c]
  RECT x, y, w, h [, c]       a filled box     BOX x, y, w, h [, c]  outlined
  SPRITE name, x, y [, frame] a sprite from the Sprites tab (semigraphics
                              sprites are placed in character cells)
  TEXT x, y, item, item ...   strings and numbers.  TEXT and SG4: x, y in
                              characters (32 x 16); elsewhere in pixels,
                              with a 3 x 5 font
  TEXTCOLOR c [, background]  the text's colours (background 255: none)
  FLIP                        show the page just drawn (with 2 pages)
  VSYNC                       wait for the next frame (60 a second)
  WAIT n                      wait n frames
  ARTIFACT 0 | 1              RG6A: 1 swaps blue and orange, for a machine
                              of the other artifact phase

  Colours: 4-colour modes 0-3 (CSS 0 green yellow blue red, CSS 1 buff cyan
  magenta orange); 2-colour 0-1; semigraphics 0 off, 1-8 green yellow blue
  red buff cyan magenta orange (SG6: 1-2).  RG6A (PMODE 4 artifacts): 0
  black, 1 blue, 2 orange, 3 white.  All the blocks of one byte share
  a colour -- the hardware's rule, which the sprite editor shows.

SCREENS KEPT AWAY (slots)
  SAVESCREEN n                copy the page drawn on into slot n
  LOADSCREEN n                and back -- far faster than drawing it again
  SLOTS n                     how many (otherwise: the highest used + 1)
  VIEW x                      slots 0, 1, 2 ... side by side as one wide
                              world: a screen of it from x pixels in
  The slots live in RAM (32K), above $8000 (64K), or in the CoCo2 Nano's
  1 MB of extra memory (NANO), set by the project's memory model.

THE NANO'S EXTRA MEMORY (memory model NANO)
  XPOKE bank, address, value  XPEEK(bank, address)   bank 0-15: 1 MB

NUMBERS
  x = expression              + - * / MOD  = <> < > <= >=  AND OR XOR NOT
  DIM a(n) [, b(m) AS BYTE]   arrays 0..n (words, or bytes 0-255).  Memory
                              NANO: arrays of 512 bytes or more live in the
                              extra memory by themselves (IN XMEM: any)
  TABLE t = 1, 2, 3           a fixed list, read as t(i)  (TABLE BYTE ...)
  CONST NAME = 10
  POKE address, value         PEEK(address)
  RANDOMIZE                   new random numbers each game

FUNCTIONS
  RND(n) 0..n-1   ABS(x)  SGN(x)  MIN(a, b)  MAX(a, b)  FRAMES (counts 60 a second)
  KEY(UP)  KEY("A")  KEY(SPACE)  ...  -1 while held (UP DOWN LEFT RIGHT SPACE
           ENTER CLEAR BREAK SHIFT, or a letter, digit or : ; , - . /)
  ANYKEY   -1 while any key is held
  JOY(n)   0-63: 0 right stick across, 1 right up/down, 2 left across, 3 left up/down
  FIRE(n)  -1 while button n is pressed (0 right, 1 left)
  POINT(x, y)   the colour there
  HIT(x1, y1, w1, h1, x2, y2, w2, h2)   -1 if the two boxes overlap
  WIDTH(sprite)  HEIGHT(sprite)

SOUND
  SOUND pitch, frames         pitch 1 (low) to 255 (high)

DECIDING AND REPEATING
  IF c THEN statement [ELSE statement]        on one line, or:
  IF c THEN ... [ELSEIF c THEN ...] [ELSE ...] END IF
  FOR v = a TO b [STEP k] ... NEXT [v]        (k a fixed number)
  WHILE c ... WEND
  DO [WHILE c | UNTIL c] ... LOOP [WHILE c | UNTIL c]
  EXIT [FOR | DO | WHILE]     leave the loop
  name:   GOTO name           a label, and a jump to it
  SUB name ... END SUB        CALL name (or GOSUB name);  RETURN leaves early
  END                         back to BASIC

MACHINE CODE
  ASM
    ...6809 assembly, as lwasm reads it.  A variable X is V_X.
  END ASM
'''
