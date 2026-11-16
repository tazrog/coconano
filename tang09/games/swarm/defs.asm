; defs.asm -- the shapes of the game's tables
NDIV    equ     14              ; the aliens out of the convoy: a slot each
DV_SIZE equ     16
D_ST    equ     0               ;   0 free, else DS_
D_SLOT  equ     1               ;   its place in the convoy (row x 10 + column)
D_X     equ     2               ;   its middle across, colour pixels (8.8, 2)
D_Y     equ     4               ;   and down, lines (8.8, 2)
D_A     equ     6               ;   its heading (256 a turn, 0 down, 64 right)
D_DA    equ     7               ;   peeling off: its turn a step (signed)
D_T     equ     8               ;   steps left in this state
D_K     equ     9               ;   its kind (0 flagship ... 3 drone)
D_LEAD  equ     10              ;   an escort: its flagship's slot + 1 (0 none)
D_OFX   equ     11              ;   an escort: across from its flagship (pixels, signed)
D_SH    equ     12              ;   shots left this dive
D_SPD   equ     13              ;   its speed (16ths of a line a step)
D_ESC   equ     14              ;   a flagship: escorts it took, escorts lost
D_ESL   equ     15
DS_PEEL equ     1               ;   looping out of the convoy
DS_DIVE equ     2               ;   coming down at the ship
DS_ESC  equ     3               ;   an escort, flying with its flagship
DS_BACK equ     4               ;   back in from the top, to its place

NBUL    equ     10              ; the aliens' shots
BU_SIZE equ     6
B_ON    equ     0
B_X     equ     1               ;   across (8.8, 2)
B_Y     equ     3               ;   down (lines)
B_DX    equ     4               ;   across a step (256ths of a pixel, signed, 2)

NEXP    equ     6               ; explosions
EX_SIZE equ     5
E_T     equ     0               ;   0 none, else steps into it
E_F     equ     1               ;   its first frame (XF_ABOOM or XF_PBOOM)
E_X     equ     2               ;   its middle (pixels)
E_Y     equ     3               ;   (lines)
E_P     equ     4               ;   points to show after it (FLAGPT index + 1, 0 none)

NSLOT   equ     60              ; the convoy: six rows of ten
FSX     equ     8               ;   its columns, colour pixels apart
FSY     equ     12              ;   its rows, lines apart
FTOP    equ     26              ;   its top row's top line
FXMIN   equ     4               ;   its left edge sways between these
FXMAX   equ     128-4-80
