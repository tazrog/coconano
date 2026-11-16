; vars.asm -- the direct page ($0E00), the game's busiest variables
; --- the fields, the pages
rdy     rmb     1               ; a drawn page waits for the next sync
fsrp    rmb     1               ; the ring's read index at this field's sync
fscnt   rmb     1               ; fields, counted by the interrupt
fsseen  rmb     1               ;   and as far as the main loop has seen
lcnt    rmb     1               ; the interrupt: lines to the next band's edge
splp    rmb     2               ;   its place in the table
sptab   rmb     2               ;   the table
fskip   rmb     1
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
; --- the controls (held now; at the last field; presses since the last step)
kgh     rmb     1               ; up (the throttle)
kbh     rmb     1               ; down (the brake)
klh     rmb     1               ; left
krh     rmb     1               ; right
ksh     rmb     1               ; the space bar (the gears; start)
keh     rmb     1               ; ENTER (start)
kfh     rmb     1               ; a stick's button (the throttle; start)
kgp     rmb     7
kgc     rmb     0               ; (the presses, in the same order)
kguc    rmb     1
kbc     rmb     1
klc     rmb     1
krc     rmb     1
ksc     rmb     1
kec     rmb     1
kfc     rmb     1
kbtn    rmb     1               ; the sticks' buttons down
jx      rmb     1               ; the stick: across (0-63),
jy      rmb     1               ;   and 1 pushed up, $FF pulled down, 0 neither
joymode rmb     1               ; the stick drives (the keys still do)
ksteer  rmb     1               ; the keys' steering, building up (-12 to 12)
csteer  rmb     1               ; this step's: steering (-3 to 3),
cgas    rmb     1               ;   the throttle,
cbrk    rmb     1               ;   the brake,
cgear   rmb     1               ;   a gear asked for (0 none, 1 LO, 2 HI, 3 the other),
cstart  rmb     1               ;   start pressed
cleft   rmb     1               ;   left, right pressed (the initials)
cright  rmb     1
; --- the game
gstate  rmb     1
gtim    rmb     2               ; fields in this state
seed    rmb     2
camz    rmb     3               ; the camera: where along (16.8)
camseg  rmb     2               ;   its segment of the track,
camrem  rmb     2               ;   units left in it
signp   rmb     2               ; the first sign not yet passed
v       rmb     2               ; speed (1/16 km/h)
gear    rmb     1               ; 0 LO, 1 HI
plx     rmb     2               ; across (1/128 pixel a row; + right)
drift   rmb     1               ; the bends' pull, its fraction
bgx     rmb     2               ; the mountains turned (pixels, 8.8)
crasht  rmb     1               ; fields left of a crash
bounce  rmb     1               ; the car shaken (on the grass)
offrd   rmb     1               ; on the grass
score   rmb     3               ; BCD
hiscore rmb     3
tsec    rmb     1               ; the time left: seconds,
tfld    rmb     1               ;   fields of this one
lap     rmb     1               ; lines crossed (lap 1 after the first)
qual    rmb     1               ; 1: the qualifying lap
lapf    rmb     2               ; this lap's fields
gridp   rmb     1               ; the place qualified for (1-8)
startt  rmb     2               ; fields to the start lights' GO
units   rmb     1               ; units along, towards the next points
msgt    rmb     2               ; fields left of the message (0: none)
nextst  rmb     1               ; the qualifying lap done: the race next
hsr     rmb     1               ; the hall of fame: the new rank
ipos    rmb     1               ;   the initial being chosen
ini     rmb     3               ;   the initials
; --- drawing the road
rseg    rmb     2               ; the segment at this row
rrem    rmb     2               ;   units left of it
rcw     rmb     2               ;   its bend
rdx     rmb     2               ; the road's slope across, a row
rx      rmb     2               ; its place across (1/128 pixel)
rs      rmb     1               ; the template's place (0-3), x 2
rsb     rmb     1               ;   its first byte on the screen
rr      rmb     1               ; the row (1-56)
rcnt    rmb     1               ; rows to the next look at the syncs
; --- drawing things
nobj    rmb     1
sprec   rmb     2               ; the picture: its record
sx      rmb     2               ;   its left (screen pixels)
sy      rmb     1               ;   its foot (screen row)
sclip   rmb     1               ;   the first row it may use
scol    rmb     1               ;   first byte on the screen,
sfirst  rmb     1               ;   bytes of it off the left,
scnt    rmb     1               ;   drawn a row,
snb     rmb     1               ;   bytes a row
srows   rmb     1               ;   rows
sxa     rmb     3               ;   the extended memory's address
sxs     rmb     2               ;   a row there (2 x nb)
sdst    rmb     2
; --- text
tx_fg   rmb     1               ; colour bytes ($00/$55/$AA/$FF)
tx_bg   rmb     1
tx_n    rmb     1
tx_t    rmb     1
ctcol   rmb     2               ; the colours CTAB is for
mbox    rmb     2
mbox1   rmb     2               ; the message's boxes: first byte, bytes
mbox2   rmb     2
jbit    rmb     1
; --- the sound
eamp    rmb     1               ; the engine: on (not 0),
kf      rmb     1               ;   its page (x 16),
edacc   rmb     1               ;   the fraction so far
fkind   rmb     1               ; an effect playing
fnum    rmb     1               ;   which (FX_)
fsp     rmb     2               ;   its next step
fst     rmb     1               ;   fields to it
fpage   rmb     1               ;   its page now
; --- scratch
tmp     rmb     2
tmp2    rmb     2
tmp3    rmb     2
tmp4    rmb     2
