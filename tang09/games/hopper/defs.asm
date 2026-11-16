; defs.asm -- the shapes of the game's tables
NLANE   equ     10              ; the lanes: the road's five, the river's five
LN_ROW  equ     0               ;   its row on the screen
LN_BG   equ     1               ;   its background byte (black road, blue river)
LN_POS  equ     2               ;   where its things are, colour pixels (8.8, 2)
LN_V    equ     4               ;   its speed a field (8.8, signed, 2)
LN_N    equ     6               ;   its things (1-4)
LN_TYPE equ     7               ;   LT_
LN_ANIM equ     8               ;   a croc's jaws: fields to the next snap
LN_DIVE equ     9               ;   the divers: where they are in DIVESEQ
LN_DT   equ     10              ;     and fields to the next step of it
LN_KERB equ     11              ;   a kerb (white line): 0 none, 1 its top, 2 its foot
LN_OBJ  equ     12              ;   each thing: where it is in the loop, its
LO_OFF  equ     0               ;     picture (OK_: a turtle group's first),
LO_KIND equ     1               ;     and LF_ flags
LO_FL   equ     2
LO_SIZE equ     3
LN_W    equ     24              ;   its widest thing
LN_SIZE equ     26
LT_ROAD equ     0
LT_LOGS equ     1
LT_TURT equ     2
LF_DIVE equ     1               ; turtles that dive
LF_CROC equ     2               ; a crocodile (its jaws snap)
WRAP    equ     160             ; a lane's loop, colour pixels
SL_ON   equ     8               ; a lane's picture, set up for drawing: its four
SL_NB   equ     9               ;   places (0-7), there at all, bytes a row,
SL_W    equ     10              ;   width, first byte at most if all on the
SL_XM   equ     11              ;   screen, and the routine that copies it
SL_RC   equ     12
SL_SIZE equ     14
MMAX    equ     5               ; background columns beside a thing at most

PS_DIRTY equ    0               ; a page: its still rows to draw again (2: bit r, row r)
PS_SCR  equ     2               ;   the screen it shows (SC_)
PS_FY   equ     3               ;   the frog as drawn there: its top line,
PS_FX   equ     4               ;     its first byte,
PS_FH   equ     5               ;     its lines (0: none)
PS_SX   equ     6               ;   the middle's snake as drawn there: its first
PS_SIZE equ     7               ;     byte ($FF: none)
FROGH   equ     10

; the screens
SC_PLAY equ     1               ; the playfield (the title shows it too)
SC_HOF  equ     2               ; the hall of fame
SC_INIT equ     3               ; a new name for it

; the game's states
GS_TITLE equ    0               ; the title, over the lanes
GS_HOF  equ     1               ; the hall of fame
GS_START equ    2               ; a round about to begin
GS_PLAY equ     3
GS_DIE  equ     4               ; a frog lost
GS_HOME equ     5               ; a frog home
GS_LEVEL equ    6               ; all five home: the round over
GS_OVER equ     7               ; the game over
GS_INIT equ     8               ; initials for the hall of fame
