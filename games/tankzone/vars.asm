; vars.asm -- the rest of the direct page (included inside it)
msc     rmb     1               ; mulsc's sine
msg     rmb     1               ;   and sign
odist   rmb     2               ; about how far the object is
uleft   rmb     2               ; the skyline at the screen's left edge
onaim   rmb     1               ; the enemy is in the sights
xfbeh   rmb     1               ; xform may give up on what is behind
; clip3d
cpl     rmb     1
cda     rmb     2
cdb     rmb     2
ca      rmb     6
cb      rmb     6
cpa     rmb     2
cpb     rmb     2
ccn     rmb     1
ct      rmb     1
; the HUD
thalf   rmb     1
hmchg   rmb     1               ; the messages changed on this page
msgs    rmb     1               ; the messages wanted (MS_ bits)
rsweep  rmb     1               ; the radar's sweep, 256 a turn
rsprev  rmb     1               ;   and where it was last frame
blipon  rmb     1
blipx   rmb     1
blipy   rmb     1
blipt   rmb     1               ; frames the blip stays lit
score   rmb     3               ; BCD
hiscore rmb     3
lives   rmb     1
; the game
rseed   rmb     2
gstate  rmb     1
pthous  rmb     2               ; the player's points, in thousands
ethous  rmb     2               ;   and the enemy's
bonus   rmb     1               ; the bonus tanks given (bits)
btime   rmb     1               ; MOTION BLOCKED BY OBJECT: frames left
bwas    rmb     1               ; ... and it was blocked last frame
crack   rmb     1               ; the windscreen is broken
dtimer  rmb     1
kfirek  rmb     1               ; the fire came from the space bar
kfacc   rmb     1               ; fire, gathered field by field
kfkacc  rmb     1
kfnow   rmb     1               ; ... and as it was at the last field
kfknow  rmb     1
ktap    rmb     1               ; taps of the right tread, counted (+ on)
krtf    rmb     1               ;   (and how it was the field before)
psteps  rmb     1               ; this frame's steps
pturn   rmb     1               ;   and turn
nx      rmb     2
nz      rmb     2
scnt    rmb     1
agg     rmb     1               ; how hard the enemy tries, 0-10
ebear   rmb     2               ; the bearing from the enemy to the player
edist   rmb     2               ;   and about how far
at_x    rmb     2
at_z    rmb     2
hsat    rmb     2               ; the initials' entry
icur    rmb     1               ;   the letter being set
irep    rmb     1
atim    rmb     1               ; the title's frames
lsc     rmb     1               ; the name's scale
; the sound
mixon   rmb     1
wpos    rmb     1               ; where mix writes in the ring
mleft   rmb     1
mn      rmb     1
mx      rmb     2
pn      rmb     1
pk      rmb     1
pbase   rmb     1               ; passB writes the engine under its sound
cAon    rmb     1               ; channel A: on, address, pairs left, priority
cAa     rmb     3
cAn     rmb     2
cApri   rmb     1
cBon    rmb     1               ; channel B
cBa     rmb     3
cBn     rmb     2
cBpri   rmb     1
cLon    rmb     1               ; the loop under B: on, which, its start,
cLsn    rmb     1               ;   where it is, pairs left, and its length
cLa     rmb     3
cLp     rmb     3
cLn     rmb     2
cLn0    rmb     2
ewave   rmb     1               ; the engine's note: 0 idle, 1 moving
eptrw   rmb     2               ;   its pairs (ENGW0 or ENGW1)
mclean  rmb     1               ; pairs of the engine alone still to write
C_ON    equ     0
C_A     equ     1
C_N     equ     4
C_PRI   equ     6
