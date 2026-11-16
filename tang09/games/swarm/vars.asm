; vars.asm -- the direct page ($0E00), the game's busiest variables
; --- the fields, the pages
rdy     rmb     1               ; a drawn page waits for the next sync
fsrp    rmb     1               ; the ring's read index at the last sync
flen    rmb     1               ; lines a field, mod 256 (6 NTSC, 56 PAL)
fskip   rmb     1
fpat    rmb     1               ; fields to the rules' next step
fpat5   rmb     1               ; (50 Hz: 2 2 1, round again)
lpend   rmb     1               ; steps of the rules to run
fresh   rmb     1               ; the rules have stepped: a picture to draw
nfield  rmb     2
nframe  rmb     2               ; the rules' steps
nrend   rmb     2               ; pictures drawn
bpage   rmb     2               ; the page being drawn: its address
bps     rmb     2               ;   ... and its state (PSTATE)
pshow   rmb     1               ; the pages (0-2): on the screen,
ppend   rmb     1               ;   waiting to go on at the next sync,
pdraw   rmb     1               ;   and being drawn
; --- the controls (kuh to kxh in this order: input.asm's)
kuh     rmb     1               ; held now: up, down, left, right,
kdh     rmb     1
klh     rmb     1
krh     rmb     1
kfh     rmb     1               ;   fire, (two unused), the C key
kbh     rmb     1
khh     rmb     1
kxh     rmb     1
kbtn    rmb     1               ; the sticks' buttons down
kfp     rmb     1               ; held at the last field
kbp     rmb     1
khp     rmb     1
kxp     rmb     1
kfc     rmb     1               ; presses since the last step
kbc     rmb     1
khc     rmb     1
kxc     rmb     1
cx_     rmb     1               ; this step's: across -1/0/1, down -1/0/1,
cy_     rmb     1
cfire   rmb     1               ;   presses
cbomb   rmb     1
chyp    rmb     1
cswap   rmb     1
cfh     rmb     1
joymode rmb     1               ; the sticks fly it (else the keys)
; --- drawing
scr     rmb     1               ; the screen this state wants (SCR_PLAY, or a text one)
scrseq  rmb     1
scrdraw rmb     2               ; a text screen's layout routine
scrtick rmb     2               ;   and its moving parts'
blp     rmb     2               ; the lists being filled: bytes, sprites, boxes
slp     rmb     2
rlp     rmb     2
ecnt    rmb     2
ecnt2   rmb     2
tmp     rmb     2
tmp2    rmb     2
tmp3    rmb     2
tmp4    rmb     2
tmpk    rmb     1
dy_     rmb     1
dfr     rmb     1
dsx     rmb     1
dbc     rmb     1
dw      rmb     1
dh      rmb     1
dcnt    rmb     1
dcol    rmb     1
dskip   rmb     1
tcol    rmb     1
tlead   rmb     1
tdbl    rmb     1               ; the big face twice as tall
cblu    rmb     1               ; the colours as whole bytes
cora    rmb     1
cwht    rmb     1
phase   rmb     1               ; 1: blue and orange swapped (artifact phase B)
xbank   rmb     1               ; the turned aliens' bank: $E0 or $E8 (by phase)
; --- the game
gstate  rmb     1
gtim    rmb     2
anim    rmb     1
seed    rmb     2
lives   rmb     1
score   rmb     3               ; BCD
bonusd  rmb     1               ; the bonus ship has been given
bcdtmp  rmb     3
wave    rmb     1
nflags  rmb     1               ; the flags shown for it
nleft   rmb     1               ; aliens left this wave (the convoy and out of it)
nhome   rmb     1               ;   in the convoy
nout    rmb     1               ;   out of it
fx      rmb     2               ; the convoy's left edge (8.8 pixels)
fdir    rmb     1               ; its sway: 0 right, 1 left
fbeat   rmb     1               ; its wings' beat (0-3: 0 1 2 1)
fbt     rmb     1               ; steps to the next beat
starsc  rmb     1               ; the stars' scroll
ststep  rmb     1
dtim    rmb     2               ; steps to the next dive
ftim    rmb     2               ; steps to the next flagship's attack
dmax    rmb     1               ; aliens out at once, at most, this wave
bspd    rmb     1               ; the shots' speed (16ths of a line a step)
dspd    rmb     1               ; the divers' speed
nowave  rmb     1               ; tests only: nothing dives, no wave ends
endless rmb     1               ; the last few: all dive, over and over
humson  rmb     1               ; the hum playing (1 slow, 2 fast)
humph   rmb     1               ; its throb: the field in it
; --- the ship
plx     rmb     2               ; its middle across (8.8 pixels)
plon    rmb     1               ; it is there (not in pieces)
mison   rmb     1               ; the missile: 0 on the ship, 1 flying
misx    rmb     1               ; flying: its column (pixels) and its top line
misy    rmb     1
; --- the rules' scratch
lh0     rmb     2
lh1     rmb     2
dvp     rmb     2
kk      rmb     1
kk2     rmb     1
hitd    rmb     1
; --- the sound
wpos    rmb     1               ; the ring: where mix writes next
con     rmb     1               ; a sound playing: its place, pairs left, priority
ca      rmb     3
cn      rmb     2
cpri    rmb     1
lon     rmb     1               ; the loop under it: its start, place, length, left
la      rmb     3
lp      rmb     3
ln0     rmb     2
ln      rmb     2
lsn     rmb     1
mclean  rmb     1               ; pairs of silence still to write
mleft   rmb     1
mn      rmb     1
mk4     rmb     1
; --- the screens between
tpage   rmb     1
hsr     rmb     1
ipos    rmb     1
irep    rmb     1
ini     rmb     3
