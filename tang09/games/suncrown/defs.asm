; defs.asm -- the shapes of the game's tables, and what their numbers mean
NACT    equ     20              ; the actors: foes, shots, things, people
AC_SIZE equ     16
A_T     equ     0               ;   what it is (AT_; 0 a free slot)
A_X     equ     1               ;   its left (8.8 colour pixels)
A_Y     equ     3               ;   its top (8.8 lines)
A_D     equ     5               ;   the way it faces: 0 down 1 up 2 left 3 right
A_ST    equ     6               ;   its state
A_TM    equ     7               ;   steps in it
A_HP    equ     8               ;   a foe's life
A_HIT   equ     9               ;   steps of flashing (hurt) or of being stunned
A_SP    equ     10              ;   its first picture (SP_)
A_K     equ     11              ;   its kind: a foe's FT_, a thing's IT_, a shot's
A_V     equ     12              ;   its speed (16ths of a pixel a step)
A_P     equ     13              ;   (its own)
A_Q     equ     14
A_W     equ     15
AT_FOE  equ     1
AT_SHOT equ     2               ;   a foe's: A_K 1 a rock, 2 an arrow, 3 fire, 4 a boomerang
AT_BEAM equ     3               ;   the hero's: the sword's beam
AT_ARROW equ    4
AT_RANG equ     5
AT_BOMB equ     6
AT_BLAST equ    7
AT_THING equ    8               ;   a thing to pick up (A_K its IT_; A_P its price)
AT_PUFF equ     9               ;   a foe's end (A_K 1) or its coming (0)
AT_NPC  equ     10              ;   a cave's person, a fairy, the princess

PS_RV   equ     0               ; a page's state: the background version on it
PS_HV   equ     1               ;   the status lines' version on it
PS_NR   equ     2               ;   sprites to rub out (RLIST)
PS_SIZE equ     4
RL_MAX  equ     32

TS_SOLID equ    1               ; the tiles' flags (TPROP)
TS_WATER equ    2
TS_ENTER equ    4
TS_BOMB equ     8
TS_GATE equ     16
TS_LOCK equ     32
TS_SHUT equ     64

IB_SWORD equ    1               ; the things carried (items)
IB_WSWD equ     2
IB_RANG equ     4
IB_BOW  equ     8
IB_BOMBS equ    16

PTOP    equ     38              ; the playfield: under the status lines
TROW    equ     14              ; a tile's lines
