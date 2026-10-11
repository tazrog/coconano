"""help.py -- every statement and function: the toolbox's snippets and the
help panel's explanations, from one table.

Each entry: (group, keyword, syntax, snippet, what it does).  The snippet is
what a drag from the toolbox drops into the script."""

GROUPS = ['Ready-made', 'Screen', 'Drawing', 'Sprites & text', 'Fast screens', 'Keys & sticks', 'Sound',
          'Numbers', 'Deciding', 'Repeating', 'Subroutines', 'Memory', 'Machine code']

ENTRIES = [
    ('Ready-made', '@LOOP', 'A game loop over a saved background', "CLS 2\n' ...draw the background here...\n"
     "SAVESCREEN 0\nDO\n  LOADSCREEN 0\n  ' ...move things and draw the sprites...\n  FLIP\nLOOP UNTIL KEY(BREAK)",
     'The fast way to make a game: the background drawn once and kept in a slot, put back each frame, the '
     'sprites on top, then FLIP.  Needs MODE m, css, 2 (two pages).'),
    ('Ready-made', '@TITLE', 'A title screen', 'CLS 2\nTEXTCOLOR 1\nTEXT 44, 80, "MY GAME"\n'
     'TEXT 24, 100, "PRESS SPACE TO START"\nFLIP\nDO\nLOOP UNTIL KEY(SPACE)\nRANDOMIZE',
     'A name, a wait for SPACE, and different random numbers each game.'),
    ('Ready-made', '@SCORE', 'Score and lives', 'TEXTCOLOR 1, 2\nTEXT 2, 2, "SCORE ", SCORE\nTEXT 96, 2, "LIVES ", LIVES',
     'The top line of the screen, written over each time (the 2 behind the text rubs out the old number).'),
    ('Ready-made', '@BOUNCE', 'Something bouncing', 'X = X + DX : Y = Y + DY\nIF X < 0 OR X > 124 THEN DX = -DX\n'
     'IF Y < 0 OR Y > 188 THEN DY = -DY', 'Moves X, Y by DX, DY, turning round at the edges.'),
    ('Ready-made', '@MOVE', 'Moving with the arrow keys', 'IF KEY(LEFT) AND X > 0 THEN X = X - 2\n'
     'IF KEY(RIGHT) AND X < 120 THEN X = X + 2\nIF KEY(UP) AND Y > 0 THEN Y = Y - 2\n'
     'IF KEY(DOWN) AND Y < 184 THEN Y = Y + 2', 'All four arrows, kept on the screen.'),
    ('Ready-made', '@WORLD', 'A scrolling world (VIEW)', "SLOTS 5\nFOR S = 0 TO 4\n  CLS 2\n"
     "  ' ...draw screen S of the world (and screen 4 the same as 0, so it wraps)...\n  SAVESCREEN S\nNEXT\n"
     "X = 0\nDO\n  VIEW X\n  FLIP\n  X = X + 4 : IF X >= 4 * 128 THEN X = 0\nLOOP UNTIL KEY(BREAK)",
     'A world several screens long, scrolling past.  Each CG6 screen is 6 KB: two or three fit in 32K, five in '
     '64K, and with memory NANO the CoCo2 Nano keeps up to 128 of them in its extra memory.'),
    ('Ready-made', '@BIGMAP', 'A big map in extra memory (Nano)', "DIM MAP(16383)\n' a 128 x 128 map: square X, Y is\n"
     "MAP(Y * 128 + X) = 1", '16384 numbers, 32 KB: far more than the CoCo has room for, kept in the CoCo2 '
     'Nano\'s extra memory by itself (memory NANO).  Reading and writing them works like any array.'),
    ('Ready-made', '@ARTIFACT', 'Artifact colour check', 'MODE RG6A, 1, 2\nCLS 0\nTEXTCOLOR 3\n'
     'TEXT 26, 20, "WHICH BOX IS BLUE?"\nRECT 16, 50, 40, 40, 1\nRECT 72, 50, 40, 40, 2\n'
     'TEXT 26, 100, "PRESS L OR R"\nFLIP\nDO\nLOOP UNTIL KEY("L") OR KEY("R")\nIF KEY("R") THEN ARTIFACT 1',
     'PMODE 4 artifact colours depend on the machine: ask once, and ARTIFACT 1 if the right-hand box is the blue one.'),
    ('Ready-made', '@PAUSE', 'Pause on P', 'IF KEY("P") THEN\n  DO\n  LOOP WHILE KEY("P")\n  DO\n  LOOP UNTIL KEY("P")\nEND IF',
     'P stops the game until P is pressed again.'),
    ('Screen', 'MODE', 'MODE m [, css [, pages]]', 'MODE CG6, 0, 2',
     'Picks the screen: TEXT, SG4, SG6, SG8, SG12, SG24, CG1, RG1, CG2, RG2, CG3, RG3, CG6, RG6 or '
     'RG6A -- or PMODE0 to PMODE4 (RG2, CG3, RG3, CG6, RG6), and PMODE4A for PMODE 4 in artifact '
     'colours (RG6A).  css is the colour set, 0 or 1.  pages 2 gives two screens: you draw on one while '
     'the other shows, then FLIP swaps them.'),
    ('Screen', 'CLS', 'CLS [colour]', 'CLS 0', 'Fills the screen being drawn on with one colour.'),
    ('Screen', 'ARTIFACT', 'ARTIFACT 0 | 1', 'ARTIFACT 1', 'In RG6A (PMODE 4 artifact colours): 1 swaps blue '
     'and orange in everything drawn, for a machine of the other phase.  POINT still gives the colour you '
     'asked for.  Show the player a blue box and ask: if it looks orange, ARTIFACT 1.'),
    ('Screen', 'FLIP', 'FLIP', 'FLIP', 'With two pages: shows the one just drawn, at the start of '
     'the next frame, and draws on the other.  Smooth movement without flicker.'),
    ('Screen', 'VSYNC', 'VSYNC', 'VSYNC', 'Waits for the next frame (60 a second).'),
    ('Screen', 'WAIT', 'WAIT frames', 'WAIT 30', 'Waits that many frames: 60 is one second.'),
    ('Drawing', 'COLOR', 'COLOR c', 'COLOR 1', 'The colour PLOT, LINE, RECT and BOX use when none is given.'),
    ('Drawing', 'PLOT', 'PLOT x, y [, c]', 'PLOT 10, 10, 1', 'One pixel (one block in the semigraphics modes).'),
    ('Drawing', 'LINE', 'LINE x1, y1, x2, y2 [, c]', 'LINE 0, 0, 127, 191, 3', 'A straight line.'),
    ('Drawing', 'RECT', 'RECT x, y, w, h [, c]', 'RECT 0, 180, 128, 12, 0', 'A filled box, w wide and h high.'),
    ('Drawing', 'BOX', 'BOX x, y, w, h [, c]', 'BOX 10, 10, 50, 30, 2', 'The outline of a box.'),
    ('Drawing', 'POINT', 'POINT(x, y)', 'POINT(X, Y)', 'The colour of the pixel at x, y: for checking '
     'what is there (has the player hit a wall?).'),
    ('Sprites & text', 'SPRITE', 'SPRITE name, x, y [, frame]', 'SPRITE SHIP, X, Y',
     'Draws a sprite from the Sprites section.  Its "shows through" colour lets the screen show; it is '
     'clipped at the edges.  frame picks an animation frame (from 0).'),
    ('Sprites & text', 'WIDTH', 'WIDTH(sprite)  HEIGHT(sprite)', 'WIDTH(SHIP)', "A sprite's size, for edges and collisions."),
    ('Sprites & text', 'HIT', 'HIT(x1, y1, w1, h1, x2, y2, w2, h2)', 'HIT(X, Y, WIDTH(SHIP), HEIGHT(SHIP), EX, EY, 8, 8)',
     'True (-1) when the two boxes overlap: did the sprites touch?'),
    ('Sprites & text', 'TEXT', 'TEXT x, y, item, item ...', 'TEXT 2, 2, "SCORE ", SCORE',
     'Prints words and numbers.  In TEXT and SG4, x and y are characters (32 x 16); in the other modes '
     'pixels, with a small 3 x 5 font.'),
    ('Sprites & text', 'TEXTCOLOR', 'TEXTCOLOR c [, background]', 'TEXTCOLOR 1, 2',
     'The colour TEXT uses, and a background box behind each letter (255: none).'),
    ('Fast screens', 'SAVESCREEN', 'SAVESCREEN slot', 'SAVESCREEN 0',
     'Copies the whole screen being drawn on into a slot.  Draw a background once, save it...'),
    ('Fast screens', 'LOADSCREEN', 'LOADSCREEN slot', 'LOADSCREEN 0',
     '...and put it back every frame: far faster than drawing it again.  Then draw the sprites and FLIP.'),
    ('Fast screens', 'SLOTS', 'SLOTS n', 'SLOTS 2', 'How many slots the game keeps (otherwise the highest used, plus one).'),
    ('Fast screens', 'VIEW', 'VIEW x', 'VIEW X', 'Slots 0, 1, 2... side by side make one wide world: VIEW puts '
     'a screen\'s width of it on the screen being drawn, starting x pixels in.  Make X bigger each frame and the '
     'world scrolls.  On the CoCo2 Nano (memory NANO) the world can be up to 128 screens long.'),
    ('Keys & sticks', 'KEY', 'KEY(name)', 'KEY(LEFT)', 'True (-1) while the key is held: UP DOWN LEFT RIGHT '
     'SPACE ENTER CLEAR BREAK SHIFT, or a letter or digit in quotes, KEY("A").  Several can be held at once.'),
    ('Keys & sticks', 'ANYKEY', 'ANYKEY', 'ANYKEY', 'True while any key at all is held.'),
    ('Keys & sticks', 'JOY', 'JOY(n)', 'JOY(0)', 'A joystick, 0 to 63: 0 the right stick across, 1 up and '
     'down, 2 and 3 the left stick.'),
    ('Keys & sticks', 'FIRE', 'FIRE(n)', 'FIRE(0)', 'True while a fire button is pressed: 0 the right, 1 the left.'),
    ('Sound', 'SOUND', 'SOUND pitch, frames', 'SOUND 200, 2', 'A beep: pitch 1 (low) to 255 (high), lasting '
     'that many frames.  The game waits while it plays.'),
    ('Numbers', 'LET', 'name = expression', 'SCORE = SCORE + 1', 'Whole numbers, -32768 to 32767.  '
     '+ - * / MOD, and = <> < > <= >= AND OR XOR NOT.'),
    ('Numbers', 'DIM', 'DIM a(n) [, b(m) AS BYTE] [IN XMEM]', 'DIM X(10), Y(10)', 'A list of numbers, a(0) '
     'to a(n).  AS BYTE: 0-255 each, half the memory.  With memory NANO, any array of 512 bytes or more lives '
     'in the CoCo2 Nano\'s 1 MB of extra memory by itself -- DIM MAP(10000) just works; IN XMEM sends a '
     'smaller one there too.'),
    ('Numbers', 'TABLE', 'TABLE name = n, n, ...', 'TABLE SPEEDS = 1, 2, 3, 5', 'A fixed list, read as name(i).  '
     'TABLE BYTE for small numbers.'),
    ('Numbers', 'CONST', 'CONST NAME = n', 'CONST LIVES = 3', 'A name for a fixed number.'),
    ('Numbers', 'RND', 'RND(n)', 'RND(100)', 'A random number from 0 to n-1.'),
    ('Numbers', 'RANDOMIZE', 'RANDOMIZE', 'RANDOMIZE', 'Different random numbers each game (from the clock).'),
    ('Numbers', 'FRAMES', 'FRAMES', 'FRAMES', 'Counts up 60 times a second: for timing and animation.'),
    ('Numbers', 'ABS', 'ABS(x)  SGN(x)  MIN(a, b)  MAX(a, b)', 'MIN(X, 120)', 'Size, sign, the smaller, the larger.'),
    ('Deciding', 'IF', 'IF c THEN ... ELSE ... END IF', 'IF X > 100 THEN\n  X = 100\nEND IF',
     'Does something only when c is true.  On one line: IF c THEN statement ELSE statement.  Or over '
     'several, with ELSEIF and ELSE, ending END IF.'),
    ('Deciding', 'GOTO', 'name:  GOTO name', 'GOTO START', 'Jumps to a label (a name and a colon at the start of a line).'),
    ('Repeating', 'FOR', 'FOR v = a TO b [STEP k] ... NEXT', 'FOR I = 1 TO 10\n\nNEXT', 'Counts v from a to b.'),
    ('Repeating', 'DO', 'DO ... LOOP [UNTIL c]', 'DO\n\nLOOP UNTIL LIVES = 0', 'Repeats; UNTIL or WHILE at the '
     'start or the end decides when to stop.  A game is usually one big DO loop.'),
    ('Repeating', 'WHILE', 'WHILE c ... WEND', 'WHILE X < 100\n\nWEND', 'Repeats while c is true.'),
    ('Repeating', 'EXIT', 'EXIT [FOR | DO | WHILE]', 'EXIT', 'Leaves the loop at once.'),
    ('Subroutines', 'SUB', 'SUB name ... END SUB', 'SUB NEWSTAR\n\nEND SUB', 'A piece of the game with a name, '
     'run with CALL name.  Put them after the main part.'),
    ('Subroutines', 'CALL', 'CALL name', 'CALL NEWSTAR', 'Runs a SUB, then carries on here.  RETURN leaves a SUB early.'),
    ('Subroutines', 'END', 'END', 'END', 'The end of the game: back to BASIC.'),
    ('Memory', 'POKE', 'POKE address, value  PEEK(address)', 'POKE 1024, 65', 'One byte of the 64K.'),
    ('Memory', 'XPOKE', 'XPOKE bank, address, value  XPEEK(bank, address)', 'XPOKE 0, 0, 42',
     'The CoCo2 Nano\'s 1 MB of extra memory (memory model NANO): 16 banks of 64K.'),
    ('Machine code', 'ASM', 'ASM ... END ASM', 'ASM\n        nop\nEND ASM', '6809 assembly, put into the game '
     'as it is (lwasm reads it).  A variable X is V_X.'),
]

BY_KEYWORD = {}
for _e in ENTRIES:
    BY_KEYWORD[_e[1]] = _e
for _alias, _k in (('HEIGHT', 'WIDTH'), ('SGN', 'ABS'), ('MIN', 'ABS'), ('MAX', 'ABS'), ('PEEK', 'POKE'),
                   ('XPEEK', 'XPOKE'), ('ELSE', 'IF'), ('ELSEIF', 'IF'), ('THEN', 'IF'), ('NEXT', 'FOR'),
                   ('LOOP', 'DO'), ('UNTIL', 'DO'), ('WEND', 'WHILE'), ('GOSUB', 'CALL'), ('RETURN', 'CALL')):
    BY_KEYWORD[_alias] = BY_KEYWORD[_k]
