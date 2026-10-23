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
; --- the controls (kuh to kxh in this order: input.asm's KEYS)
kuh     rmb     1               ; held now: up, down, left, right,
kdh     rmb     1
klh     rmb     1
krh     rmb     1
kfh     rmb     1               ;   fire, smart bomb, hyperspace, the C key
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
flash   rmb     1               ; pictures of a white playfield still to come
dcam    rmb     2               ; the camera this picture
blp     rmb     2               ; the lists being filled: bytes, sprites, runs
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
tcol    rmb     1
tlead   rmb     1
tdbl    rmb     1               ; the big face twice as tall
mk0     rmb     1               ; the orange pixel in each of a byte's places
mk1     rmb     1
mk2     rmb     1
mk3     rmb     1
mk0b    rmb     1               ; blue's first and last (the scanner's box)
mk3b    rmb     1
cblu    rmb     1               ; the colours as whole bytes (OSCOL: 0, 1, 2)
cora    rmb     1
cwht    rmb     1
cbeam   rmb     1
phase   rmb     1               ; 1: blue and orange swapped (artifact phase B)
; --- the game
gstate  rmb     1
gtim    rmb     1
anim    rmb     1
seed    rmb     2
planet  rmb     1               ; the planet is still there
lives   rmb     1
bombs   rmb     1
score   rmb     3               ; BCD
nxlife  rmb     1               ; the score's top byte for the next ship (BCD)
bcdtmp  rmb     3
wave    rmb     1
wlrem   rmb     1               ; landers still to come this wave
wltim   rmb     2               ; steps to the next group of them
wtime   rmb     2               ; steps into the wave
wbait   rmb     2               ; when the next baiter comes
lspd    rmb     1               ; this wave's lander speed (64ths)
ewait   rmb     1               ; and its shooting (steps between, at least)
bonus   rmb     1
nlm     rmb     1               ; landers, mutants and materializing ones about
npart   rmb     1               ; pieces flying
visp    rmb     2               ; the list of enemies on the screen (VISL)
visq    rmb     2
scbase  rmb     2
nowave  rmb     1
lgn     rmb     1
hbest   rmb     2               ; hfind: the nearest so far
hdist   rmb     2
hbi     rmb     1
hwi     rmb     1
hbx     rmb     2
grace   rmb     1
nlv     rmb     1               ; landers and mutants on the screen
quiet   rmb     1               ; steps with none of them on it               ; steps after a death before anything shoots               ; tests only: no landers come, no wave ends
nleft   rmb     1
; --- the ship
plx     rmb     2               ; across (64ths of a pixel)
ply     rmb     1               ; its top line
plvx    rmb     2
plface  rmb     1               ; 0 right, 1 left
spos    rmb     1               ; its place across the screen (pixels)
plon    rmb     1               ; it is there (not in pieces)
carry   rmb     1               ; it carries a humanoid
camx    rmb     2               ; the screen's left edge, across
; --- the rules' scratch
lh0     rmb     2
ls0     rmb     2
bdir    rmb     1
bcol    rmb     1
nopop   rmb     1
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
