; ===========================================================================
; defs.asm -- TOWER SPY: the machine, the memory map, the variables
;
; The CPU's 64K while the game runs (MMU task 0):
;   $0000-$0FFF  (block $38) not used
;   $1000-$10FF  the direct page: the variables below
;   $1100-$1BFF  the tables: agents, shots, lifts, doors, lamps, the lists
;                of what was under each sprite, the HUD's pictures
;   $1C00-$1FFF  the stack
;   $2000-$3FFF  (block $39) what was under the sprites, a 4K for each screen
;   $4000-$5FFF  (slot 2) a bank: compiled sprites or the building's pieces
;   $6000-$7FFF  (block $3B) the data and the start
;   $8000-$BFFF  (slots 4, 5) the window on a screen: two blocks of it
;   $C000-$FDFF  (blocks $30, $31) the code
; Physical memory: the two screens are blocks $00-$0F and $10-$1F, each
; the whole building, 1024 lines of 128 bytes; the banks are $20 up.
; ===========================================================================

INIT0   equ     $FF90
INIT1   equ     $FF91
IRQEN   equ     $FF92
FIRQEN  equ     $FF93
TMRHI   equ     $FF94
TMRLO   equ     $FF95
VMODE   equ     $FF98
VRES    equ     $FF99
VBORD   equ     $FF9A
VSCRL   equ     $FF9C
VOFF    equ     $FF9D
VHOFF   equ     $FF9F
MMU0    equ     $FFA0
MMU2    equ     $FFA2
MMU4    equ     $FFA4
MMU5    equ     $FFA5
MMU6    equ     $FFA6
MMU7    equ     $FFA7
PALET   equ     $FFB0
PIA0A   equ     $FF00
PIA0AC  equ     $FF01
PIA0B   equ     $FF02
PIA0BC  equ     $FF03
PIA1A   equ     $FF20
PIA1AC  equ     $FF21
PIA1B   equ     $FF22
PIA1BC  equ     $FF23
FIRQV   equ     $FEF4           ; where the CoCo 3's ROM sends FIRQ
IRQV    equ     $FEF7           ;   and IRQ

DPAGE   equ     $10
SCRB0   equ     $00             ; the screens' first blocks
SCRB1   equ     $10

; the building
FLH     equ     32              ; lines a storey
NSTOREY equ     32
ROOF    equ     1
GARAGE  equ     30
FEETROW equ     27              ; the line in a storey the feet are on
CAMMAX  equ     1024-192

; the joystick / keys, as bits of joy
J_LEFT  equ     $01
J_RIGHT equ     $02
J_UP    equ     $04
J_DOWN  equ     $08
J_FIRE  equ     $10
J_JUMP  equ     $20
J_START equ     $40
J_PAUSE equ     $80

; ---------------------------------------------------------------------------
; the direct page
        org     $1000
; the sound engine (the FIRQ's own)
ph1     rmb     2
fr1     rmb     2
v1      rmb     1
ph2     rmb     2
fr2     rmb     2
v2      rmb     1
ph3     rmb     2
fr3     rmb     2
v3      rmb     1
lfsr    rmb     1
smp     rmb     1
; the tunes and the effects (the field IRQ's)
mon     rmb     1               ; a tune is playing
mtune   rmb     2               ; its header (to go round again)
m1p     rmb     2
m1t     rmb     1
m1v     rmb     1
m2p     rmb     2
m2t     rmb     1
m2v     rmb     1
mdone   rmb     1               ; a tune that stops has stopped
mdiv    rmb     1
stl     rmb     1               ; the effect tone: fields left, step, its change
stf     rmb     2
stdf    rmb     2
stv     rmb     1
stdv    rmb     1
stn     rmb     2               ; the next tone
snl     rmb     1               ; the effect noise
snf     rmb     2
sndf    rmb     2
snv     rmb     1
sndv    rmb     1
; the screen
vcnt    rmb     1               ; fields
lastfl  rmb     1               ; the field of the last flip
flipreq rmb     1
flipoff rmb     2
palreq  rmb     1
back    rmb     1               ; the screen being drawn: 0 or 1
bufblk  rmb     1               ; its first block
camy    rmb     2               ; the building's line at the top of the screen
tx      rmb     1               ; a byte column
sblk    rmb     1               ; the block scrpos put in the window
sw      rmb     1
sh      rmb     1
sjmp    rmb     2
rlp     rmb     2               ; the list of what is saved, and where
svp     rmb     2
rlbase  rmb     2
svbase  rmb     2
rlend   rmb     2
svend   rmb     2
rlp0    rmb     2
rlp1    rmb     2
sx      rmb     1               ; a sprite's place
sy      rmb     2
; the keys
joy     rmb     1
joyo    rmb     1
joyp    rmb     1               ; pressed since the last look
joyon   rmb     1               ; the joystick is in use
jsprev  rmb     1               ; what the stick showed last time
; for anyone
t0      rmb     1
t1      rmb     1
t2      rmb     1
t3      rmb     1
t4      rmb     1
t5      rmb     1
w0      rmb     2
w1      rmb     2
w2      rmb     2
w3      rmb     2
; the game
gst     rmb     1               ; GS_*
gtim    rmb     2
frame   rmb     1
rnd     rmb     2
cmpmode rmb     1               ; composite colours
palsel  rmb     1               ; the palette showing: 0-3 fade, 4 lights out
blackt  rmb     1               ; the lights are out for this long
score   rmb     3               ; BCD
hisc    rmb     3
lastsc  rmb     1               ; score's first byte when last looked at (extra lives)
lives   rmb     1
level   rmb     1               ; from 0
files   rmb     1               ; left to take
spawnt  rmb     1
spawnr  rmb     1
maxen   rmb     1
ecool   rmb     1
espd    rmb     1
hudd    rmb     1               ; the HUD must be drawn again
msgt    rmb     1               ; a message is up for this long
lockt   rmb     1
; the spy
plx     rmb     1               ; dot (left edge)
plf     rmb     2               ; the line the feet are on
pld     rmb     1               ; 0 right, 1 left
pls     rmb     1               ; PS_*
plt     rmb     1
plj     rmb     1               ; the jump's step, 0 on the ground
pljy    rmb     1               ; how high
pldk    rmb     1               ; ducking
plsh    rmb     1               ; the gun out for this long
plcool  rmb     1
plride  rmb     1               ; the lift (number + 1) the spy is in
planim  rmb     1
plinv   rmb     1               ; can't be hurt for this long
pldoor  rmb     1
plkick  rmb     1
; the level
ncar    rmb     1
ndoor   rmb     1
nlamp   rmb     1
gcx     rmb     1               ; the getaway car's dot
gcd     rmb     2               ; where it is drawn on each screen
; a lamp coming down
fll     rmb     1
flx     rmb     1
fly     rmb     2
flv     rmb     1
fls     rmb     1
dpend   equ     *

; ---------------------------------------------------------------------------
; the tables
ENEMY   equ     $1100           ; 4 agents, 16 bytes
NENEMY  equ     4
E_ST    equ     0               ; 0 none, 1 coming out of a door, 2 about, 3 down
E_X     equ     1
E_F     equ     2               ; (2) the feet's line
E_D     equ     4
E_T     equ     5
E_J     equ     6
E_JY    equ     7
E_DK    equ     8
E_CL    equ     9
E_AN    equ     10
E_DR    equ     11
E_RG    equ     12
E_TH    equ     13
E_S     equ     14
E_WK    equ     15

SHOTS   equ     $1140           ; 8 shots, 8 bytes
NSHOTS  equ     8
B_ON    equ     0               ; 0 none, 1 the spy's, 2 an agent's
B_X     equ     1
B_Y     equ     2               ; (2)
B_DX    equ     4
B_S     equ     5

CARS    equ     $1180           ; 8 lifts, 16 bytes
C_X     equ     0
C_Y     equ     1               ; (2) the top line
C_TOP   equ     3               ; (2)
C_BOT   equ     5               ; (2)
C_ST    equ     7               ; 0 waiting, 1 moving, 2 held by the spy
C_T     equ     8
C_DIR   equ     9               ; 1 down, -1 up
C_D0    equ     10              ; (2) where drawn on screen 0
C_D1    equ     12              ; (2)   and screen 1
C_TG    equ     14              ; (2) going to

DOORS   equ     $1200           ; 96 doors, 6 bytes
D_S     equ     0
D_X     equ     1
D_V     equ     2               ; 0 blue, 1 red, 2 open
D_T     equ     3
D_R0    equ     4               ; how drawn on each screen ($FF not yet)
D_R1    equ     5

LAMPS   equ     $1440           ; 64 lamps, 5 bytes
L_S     equ     0
L_X     equ     1
L_V     equ     2               ; 1 there, 0 shot down
L_R0    equ     3
L_R1    equ     4

RL0     equ     $1580           ; what each screen has saved: 16 of 7 bytes
RL1     equ     $15F0
RLN     equ     16*7
HUDL    equ     $1660           ; the HUD's left picture: 2 strips of 16 x 9
HUDR    equ     $1780           ;   and the right
HUDH    equ     9
MSGB    equ     $18A0           ; the message: 4 strips of 16 x 11
MSGH    equ     11
MSGTXT  equ     $1BC0           ; text being put together
PALBUF  equ     $1BE0
STACK   equ     $2000
SAVE0   equ     $2000
SAVE1   equ     $3000

GS_TITLE equ    0
GS_PLAY  equ    1

PS_PLAY equ     0
PS_DOOR equ     1
PS_DEAD equ     2
PS_EXIT equ     3
PS_INTRO equ    4
PS_OVER equ     5
PS_CLEAR equ    6
