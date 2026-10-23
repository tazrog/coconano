; defs.asm -- the shapes of the game's tables
NOBJ    equ     32              ; the enemies: a slot each
OB_SIZE equ     16
O_T     equ     0               ;   what it is (0: a free slot; OT_ in enemy.asm)
O_ST    equ     1               ;   a lander's state
O_X     equ     2               ;   across, 64ths of a pixel (2)
O_Y     equ     4               ;   its top line, and 256ths (8.8, 2)
O_DX    equ     6               ;   its step across (2, signed)
O_DY    equ     8               ;   and down (8.8, 2, signed)
O_T1    equ     10              ;   steps to its next shot (or mine)
O_T2    equ     11              ;   materializing: steps left
O_H     equ     12              ;   a lander's humanoid: 1 + which, or 0
O_K     equ     13              ;   materializing: what it will be
O_BY    equ     14              ;   its own height (a lander's, a bomber's)
O_PH    equ     15              ;   a phase (the bomber's weave, the swarmer's bob)

NHUM    equ     10              ; the humanoids
HU_SIZE equ     10
H_ST    equ     0               ;   0 none, else HS_
H_X     equ     1               ;   across (2)
H_Y     equ     3               ;   its top line, and 256ths (8.8, 2)
H_YF    equ     4
H_VY    equ     5               ;   falling: its speed (8.8, 2)
H_FY    equ     7               ;   the line it began to fall from
H_DIR   equ     8               ;   walking: 1 or -1
HS_WALK equ     1
HS_LAND equ     2               ;   carried off by a lander
HS_FALL equ     3
HS_SHIP equ     4               ;   carried by the ship

NBUL    equ     24              ; the enemies' shots and the bombers' mines
BU_SIZE equ     10
B_T     equ     0               ;   0 none, BT_
B_X     equ     1
B_Y     equ     3               ;   8.8
B_YF    equ     4
B_DX    equ     5               ;   (2)
B_DY    equ     7               ;   8.8 (2)
B_LIFE  equ     9
BT_SHOT equ     1
BT_MINE equ     2

NPART   equ     40              ; the pieces of explosions
PA_SIZE equ     8
P_LIFE  equ     0
P_X     equ     1               ;   (2)
P_Y     equ     3               ;   8.8 (2)
P_YF    equ     4
P_DX    equ     5               ;   across: x 4 64ths a step (signed)
P_DY    equ     6               ;   down: 16ths of a line a step (signed)
P_C     equ     7               ;   its colour (a whole byte's)

NLAS    equ     4               ; the ship's beams
LA_SIZE equ     8
L_ON    equ     0
L_DIR   equ     1               ;   0 right, 1 left
L_Y     equ     2
L_AGE   equ     3
L_HEAD  equ     4               ;   across (2)
L_TAIL  equ     6               ;   (2)
