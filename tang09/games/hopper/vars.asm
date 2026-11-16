; vars.asm -- the direct page ($0E00), the game's busiest variables
; --- the fields, the pages
rdy     rmb     1               ; a drawn page waits for the next sync
fsrp    rmb     1               ; the ring's read index at this field's sync
fscnt   rmb     1               ; fields, counted by the interrupt
fsseen  rmb     1               ;   and as far as the main loop has seen
lcnt    rmb     1               ; the interrupt: lines to the next band's edge
splp    rmb     2               ;   its place in the table
sptab   rmb     2               ;   the table (the playfield's, or all one)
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
; --- the controls (in these orders: readin goes through them)
kuh     rmb     1               ; held now: up, down, left, right, fire, C
kdh     rmb     1
klh     rmb     1
krh     rmb     1
kfh     rmb     1
kxh     rmb     1
kup     rmb     1               ; held at the last field
kdp     rmb     1
klp     rmb     1
krp     rmb     1
kfp     rmb     1
kxp     rmb     1
kuc     rmb     1               ; presses since the last step
kdc     rmb     1
klc     rmb     1
krc     rmb     1
kfc     rmb     1
kxc     rmb     1
kbtn    rmb     1               ; the sticks' buttons down
joymode rmb     1               ; the stick hops it (and the keys still do)
cdir    rmb     1               ; this step's: the way to hop (-1 none),
cfire   rmb     1               ;   presses of fire, of C,
cswap   rmb     1
cfh     rmb     1               ;   fire held
hrep    rmb     1               ; steps a way is to be held before it hops again
; --- drawing
tmp     rmb     2
tmp2    rmb     2
tmp3    rmb     2
tmp4    rmb     2
drow    rmb     2               ; a lane's row, on the page
dlane   rmb     2               ; the lane being drawn
dobj    rmb     1               ;   its things left
dpos    rmb     1               ;   where it is (whole pixels)
dlidx   rmb     1               ;   its number (0-9)
kno     rmb     1               ;   its paddling turtles' picture now
kdv     rmb     1               ;   its divers' or crocodile's ($FF: under)
dslp    rmb     2               ;   its slots
mcols   rmb     1               ;   background columns beside each thing
mside   rmb     1               ;   the side ($80: moving left, the right)
mbg     rmb     1               ;   the background byte
mgs     rmb     1
mgn     rmb     1
mgo     rmb     1
drow96  rmb     2               ;   its things' first line, less ROWCPY's -64
dcov    rmb     2               ;   what its things covered on this page
ncov    rmb     4               ;   and cover now: a bit a byte column
ob_x    rmb     1               ; a thing: where across (0-159)
ob_xb   rmb     1               ;   its first byte (signed)
ob_nb   rmb     1               ;   its bytes a row
ob_n    rmb     1               ;   of them drawn
ob_sk   rmb     1               ;   not drawn
ob_w    rmb     1               ;   its width
ob_k    rmb     1
ob_r    rmb     1
ms_x    rmb     1               ; a masked picture: where
ms_y    rmb     1
ms_nb   rmb     1
ms_h    rmb     1
ms_pl   rmb     1               ;   bytes a band-and-place block
ms_r    rmb     1
ms_bd   rmb     1               ;   the band its last row was in
ms_nod  rmb     1               ;   the frog: its still rows not marked
ms_a    rmb     2
ms_b    rmb     2
tx_x    rmb     1               ; text: the byte across, the line,
tx_y    rmb     1
tx_c    rmb     1               ;   its colour (a whole byte), the background's
tx_bg   rmb     1
tx_k    rmb     1
tx_p    rmb     2               ;   the text's next character
dmsg    rmb     2               ; the message in the box on the road (0: none)
dmsg2   rmb     2               ;   and its second line
phase   rmb     1               ; 1: blue and orange swapped (artifact phase B)
; --- the game
gstate  rmb     1
gtim    rmb     2               ; fields in this state (or left of it)
seed    rmb     2
score   rmb     3               ; BCD
hiscore rmb     3
bcdtmp  rmb     3
nxlife  rmb     1               ; an extra frog given
lives   rmb     1
level   rmb     1               ; the round (1 on)
homes   rmb     5               ; each bay: 0 empty, 1 a frog home
nhome   rmb     1
fly     rmb     1               ; the fly: its bay + 1 (0 none), and fields left
flyt    rmb     2
croch   rmb     1               ; a crocodile in a bay: its bay + 1, fields left
croct   rmb     2
; --- the frog
fx      rmb     2               ; its left edge, colour pixels (8.8)
fy      rmb     1               ; its top line
frow    rmb     1               ; its row
fhop    rmb     1               ; fields of its hop left (0: sitting)
fhdir   rmb     1               ; the hop's way
fdir    rmb     1               ; the way it faces
fbest   rmb     1               ; the highest row this frog has reached
ftime   rmb     2               ; fields left
fdie    rmb     1               ; how it died: 1 road, 2 water
fon     rmb     1               ; it is there (drawn)
qdir    rmb     1               ; a hop pressed during this one: next
ptheme  rmb     1               ; the tune in play (0-3)
tswim   rmb     1               ; the turtles' paddling picture (0-2)
swimt   rmb     1               ;   and fields to the next
tlast   rmb     1               ; the time bar: half-seconds left
thalf   rmb     1               ;   fields to the next
; --- the sound
mplay   rmb     1               ; music: a pattern playing
mtrack  rmb     1               ;   which track (0 none)
mtrk0   rmb     2               ;   the track's start, its place
mtrk    rmb     2
maddr   rmb     3               ;   where the pattern is at
mrem    rmb     2               ;   pairs left of it
fxon    rmb     1               ; an effect: on
fxp     rmb     2               ;   its next step
fst     rmb     1               ;   its square: high now
frun    rmb     2               ;   pairs to its next edge (8.8)
fon_    rmb     2               ;   pairs high, low
foff    rmb     2
famp    rmb     1               ;   its height x 4
fkind   rmb     1               ;   0 square, 1 noise
fnz     rmb     1
wpos    rmb     1               ; the ring: where mix writes next
wpos0   rmb     1
mpairs  rmb     1
mtot    rmb     1
mn      rmb     1
mrest   rmb     1
nunder  rmb     2
mxt     rmb     2               ; mix's own scratch
msrc    rmb     2               ; musprep's
mdst    rmb     3
mtmp    rmb     3
mpi     rmb     1
mbar    rmb     2
; --- the screens between
hsr     rmb     1
ipos    rmb     1
irep    rmb     1
ini     rmb     3
