; gvars.asm -- the game's things, in plain RAM above the second screen
        org     $9B00
; the enemy
etype   rmb     1               ; ET_
ex      rmb     2
ez      rmb     2
ey      rmb     2               ; (a missile's height)
eyaw    rmb     2
eturn   rmb     2               ; the heading it wants
emc     rmb     1               ; frames to its next choice of heading
erez    rmb     1               ; frames since it came (to 255)
erev    rmb     1               ; frames still backing off
etime   rmb     2               ; frames it has been about
emin    rmb     2               ; (a missile) the nearest it has come
nmiss   rmb     1               ; missiles so far
espt    rmb     1               ; frames to the next
; the saucer
sstate  rmb     1               ; 0 none, 1 about, 2 going
sx      rmb     2
sz      rmb     2
syaw    rmb     2
shead   rmb     1
schg    rmb     1
sfade   rmb     1
stimer  rmb     1
; the shells: the player's, the enemy's
SH_ON   equ     0
SH_X    equ     1
SH_Z    equ     3
SH_VX   equ     5
SH_VZ   equ     7
SH_TTL  equ     9
SH_YAW  equ     10
SH_SIZE equ     12
shon    rmb     2*SH_SIZE
; a shell's burst
bon     rmb     1
bx      rmb     2
bz      rmb     2
; the pieces
CH_LIFE equ     0
CH_X    equ     1
CH_Z    equ     3
CH_Y    equ     5
CH_VX   equ     7
CH_VZ   equ     9
CH_VY   equ     11
CH_YAW  equ     13
CH_SPIN equ     15
CH_MOD  equ     17
CH_SIZE equ     19
NCHUNK  equ     6
CHUNK   rmb     NCHUNK*CH_SIZE
; the volcano's sparks
SP_LIFE equ     0
SP_UF   equ     1
SP_U    equ     3
SP_HF   equ     5
SP_H    equ     7
SP_VU   equ     8
SP_VH   equ     10
SP_SIZE equ     12
NSPARK  equ     5
SPARK   rmb     NSPARK*SP_SIZE
FIGBUF  rmb     8
HSTAB   rmb     10*6            ; the ten best: score (BCD), initials
HSBUF   rmb     20
hsrow   rmb     1
hsnum   rmb     1
cra     rmb     1
crb     rmb     1
crn     rmb     1
kbtn    rmb     1
; power-up's turning
rcnt    rmb     1
rang    rmb     1
rs      rmb     1
rc      rmb     1
rvn     rmb     1
rot1    rmb     2
rot2    rmb     2
rt3     rmb     2
rquad   rmb     1
sma     rmb     1
smb     rmb     1
vxa     rmb     3               ; the model's points in the extended memory
gvend   equ     *
