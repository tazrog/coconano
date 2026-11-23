; ===========================================================================
; defs2.asm -- TOWER SPY, the CoCo 2 edition: the machine, the memory map,
; the variables
;
; A 64K CoCo 2 (or the CoCo 2 Nano) in all-RAM mode (SAM map type 1):
;   $0000-$00FF  the direct page: the variables below
;   $0100-$0112  the interrupt vectors' jumps (the ROM's vectors point here)
;   $0113-$03FF  the stack
;   $0400-$83FF  the whole building, 1024 lines of 32 bytes: PMODE 4, seen
;                through NTSC artifact colour.  The SAM's display offset
;                shows 192 lines of it, in steps of 16 lines.
;   $8400-$EFFF  the code and the data
;   $F000-$FEFF  the tables
; ===========================================================================

PIA0A   equ     $FF00
PIA0AC  equ     $FF01
PIA0B   equ     $FF02
PIA0BC  equ     $FF03
PIA1A   equ     $FF20
PIA1AC  equ     $FF21
PIA1B   equ     $FF22
PIA1BC  equ     $FF23
SAMV0   equ     $FFC0           ; the SAM's bits: even address clears, odd sets
SAMF0   equ     $FFC6
SAMTY0  equ     $FFDE           ; map type 0 (the ROMs) / $FFDF map type 1
IRQJMP  equ     $010C           ; where the ROM's IRQ vector goes
FIRQJMP equ     $010F

VDGON   equ     $F8             ; PIA1 B: graphics, 256 x 192, the artifact set
VDGOUT  equ     $F0             ;   the other set: the lights out

DPAGE   equ     $00
STACK   equ     $0400
BLD     equ     $0400           ; the building
BLDF    equ     BLD/512         ; its first display-offset step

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
        org     $0000
; the sound: the effects, played while the frame waits (snd2.asm)
ph1     rmb     2               ; the tone's phase
ph3     rmb     2               ; the noise's
lfsr    rmb     1
nlev    rmb     1               ; the noise's level now
smp     rmb     1               ; what the DAC holds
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
ptune   rmb     2               ; a tune to play when the frame is drawn
mp1     rmb     2               ; the tune player's
mp2     rmb     2
mt1     rmb     1
mt2     rmb     1
mf1     rmb     2
mf2     rmb     2
mph1    rmb     2
mph2    rmb     2
mloop   rmb     2
; the screen
vcnt    rmb     1               ; fields
lastfr  rmb     1               ; the field the last frame began
camy    rmb     2               ; the camera (the rules' own)
camd    rmb     2               ; the line at the top of the screen: camy to 16
samf    rmb     1               ; the display offset set
phase   rmb     1               ; blue and orange swapped
tx      rmb     1               ; a byte column
sx      rmb     1               ; a sprite's place
sy      rmb     2
rlp     rmb     2               ; the restore list, and where saving is up to
svp     rmb     2
hudy    rmb     2               ; where the HUD is drawn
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
; for the drawing
g0      rmb     1
g1      rmb     1
g2      rmb     1
g3      rmb     1
gw0     rmb     2
gw1     rmb     2
gw2     rmb     2
q0      rmb     1               ; the pieces' and the text's own
q1      rmb     1
q2      rmb     1
q3      rmb     1
q4      rmb     1
q5      rmb     1
ovchg   rmb     1               ; overlays whose pictures changed (bits 0-2)
ovl0    rmb     2               ; ovband's lines: from
ovl1    rmb     2               ;   up to
ovc     rmb     1
ovc0    rmb     1               ; ovband's byte columns: from
ovc1    rmb     1               ;   up to
lmode   rmb     1               ; the lights: 0 on, 1 going out, 2 coming back
lcur    rmb     2               ;   the line being done
llo     rmb     2               ;   the lines made dark: from
lhi     rmb     2               ;   up to
lpat    rmb     1               ;   this line's wall, and the wall dark
ldark   rmb     1
beamn   rmb     1               ; samples from the field to the beam below the spy
dbg     rmb     1               ; (written as each part of a frame ends: for the tests)
; the game
gst     rmb     1               ; GS_*
frame   rmb     1
rnd     rmb     2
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
gcd     rmb     2               ; where it is drawn
; a lamp coming down
fll     rmb     1
flx     rmb     1
fly     rmb     2
flv     rmb     1
fls     rmb     1
dpend   equ     *

; ---------------------------------------------------------------------------
; the tables
ENEMY   equ     $F000           ; 4 agents, 16 bytes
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

SHOTS   equ     $F040           ; 8 shots, 8 bytes
NSHOTS  equ     8
B_ON    equ     0               ; 0 none, 1 the spy's, 2 an agent's
B_X     equ     1
B_Y     equ     2               ; (2)
B_DX    equ     4
B_S     equ     5

CARS    equ     $F080           ; 8 lifts, 16 bytes
C_X     equ     0
C_Y     equ     1               ; (2) the top line
C_TOP   equ     3               ; (2)
C_BOT   equ     5               ; (2)
C_ST    equ     7               ; 0 waiting, 1 moving, 2 held by the spy
C_T     equ     8
C_DIR   equ     9               ; 1 down, -1 up
C_D0    equ     10              ; (2) where it is drawn
C_D1    equ     12              ; (2) (not used: one screen)
C_TG    equ     14              ; (2) going to

DOORS   equ     $F100           ; 80 doors, 6 bytes
D_S     equ     0
D_X     equ     1
D_V     equ     2               ; 0 blue, 1 red, 2 open
D_T     equ     3
D_R0    equ     4               ; how drawn ($FF not yet)
D_R1    equ     5

DFIRST  equ     $F2E0           ; each storey's first door (33: the end after)
LFIRST  equ     $F310           ;   and first lamp
LAMPS   equ     $F340           ; 64 lamps, 5 bytes
L_S     equ     0
L_X     equ     1
L_V     equ     2               ; 1 there, 0 shot down
L_R0    equ     3
L_R1    equ     4

RLIST   equ     $F480           ; what is saved: 20 of 6 bytes
RLN     equ     20*6
IMGM    equ     $F500           ; a piece's line shifted: masks
IMGD    equ     $F510           ;   and dots
MSGTXT  equ     $F520           ; text being put together
HUDL    equ     $F540           ; the HUD's left picture: 14 bytes x 9
HUDLW   equ     14
HUDR    equ     $F5C0           ;   and the right: 12 x 9
HUDRW   equ     12
HUDH    equ     9
HUDRX   equ     19              ; its byte column
MSGB    equ     $F640           ; the message: 32 x 11
MSGW    equ     32
MSGH    equ     11
SWAPT   equ     $F800           ; blue and orange swapped, a byte at a time (page-aligned)
OVL     equ     $F900           ; the overlays (the HUD's two boxes, the message): 3 of 8
OVS0    equ     $F920           ; what is under each: 126 bytes
OVS1    equ     $F9A0           ;   108
OVS2    equ     $FA10           ;   352
SAVEB   equ     $FB70           ; what is under the sprites
SAVEND  equ     $FF00
TABLES  equ     $F000           ; (the code and data end before)

GS_TITLE equ    0
GS_PLAY  equ    1

PS_PLAY equ     0
PS_DOOR equ     1
PS_DEAD equ     2
PS_EXIT equ     3
PS_INTRO equ    4
PS_OVER equ     5
PS_CLEAR equ    6
