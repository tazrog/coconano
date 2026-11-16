; defs.asm -- the shapes of the game's tables, and its numbers
; a road row (ROWI, r 0-56)
RI_HW   equ     0               ; half width, kerbs and all (pixels)
RI_DZ   equ     1               ; its distance less the row below's (2)
RI_Z    equ     3               ; its distance (2)
RI_K    equ     5               ; (64 - half width) x 128 (2)
RI_TM   equ     7               ; the last start of a whole row in its templates
RI_TP   equ     8               ; the templates: 2 phases x 4 places (2 each)
RI_CX   equ     24              ; the road's place across as last drawn (1/128 pixel, 2)
RI_SIZE equ     26
; a page: what it holds
PS_BGX  equ     0               ; the mountains as drawn ($FFFF: not)
PS_HUD  equ     2               ; the score lines' 32 characters
PS_SPT  equ     34              ; its bands' table, for the interrupt
PS_SIZE equ     36
; a picture's record (SPREC)
SP_W    equ     0               ; width (pixels)
SP_H    equ     1               ; height (rows)
SP_NB   equ     2               ; bytes a row, in each of the four places
SP_XA   equ     6               ; where each place is in the extended memory (3 each)
SP_SIZE equ     18
; a car (CARS)
NCAR    equ     6
CR_Z    equ     0               ; where along (16.8)
CR_V    equ     3               ; its speed now (as v)
CR_VT   equ     5               ;   and the speed it drives at
CR_X    equ     7               ; across (as plx)
CR_XT   equ     9               ;   where it is heading across
CR_T    equ     11              ; fields to its next change of lane
CR_F    equ     12              ; 1: ahead of the player
CR_SIZE equ     13
; a thing to draw (OBJL)
NOBJ    equ     16
OB_DZ   equ     0               ; its distance ahead
OB_R    equ     2               ; its row (1-56)
OB_K    equ     3               ; its picture (K_)
OB_X    equ     4               ; across (as plx)
OB_SIZE equ     6

; across, in 1/128 pixel a row (plx): the road's own scale
EDGE    equ     133             ; the kerb's outside
ASPH    equ     119             ; the asphalt's edge
PLXMAX  equ     320             ; as far out as the car goes
SIGNX   equ     300             ; a sign's middle
LANE    equ     76              ; the cars' two lanes, either side of the middle
CARHIT  equ     80              ; two cars this close across touch
SIGNHIT equ     118             ;   a car and a sign
HITZ0   equ     50              ; and along: a thing this far ahead (to HITZ1)
HITZ1   equ     84              ;   is level with the player's car
; speeds: v is 1/16 km/h, and moves the car v/256 units a field
VLO     equ     2720            ; LO's top (170 km/h)
VHI     equ     4800            ; HI's (300)
VOFF    equ     1600            ; on the grass it slows to this (100)

MROW1   equ     21              ; the message's two boxes: their top rows
MROW2   equ     31

; the game's states
GS_TITLE equ    0               ; the title, the car driving itself
GS_HOF  equ     1               ; the hall of fame
GS_DRIVE equ    2               ; qualifying or the race
GS_OVER equ     3               ; the game over
GS_INIT equ     4               ; initials for the hall of fame
NLAPS   equ     4               ; the race's laps
QTIME   equ     85              ; seconds for the qualifying lap
RTIME   equ     80              ;   for the race's first lap
XTIME   equ     65              ;   more at each lap after
