; vars.asm -- the direct page ($0E00), the busiest variables
; --- the fields, the pages, the interrupt's bands
fscnt   rmb     1               ; field syncs, counted by the interrupt
fsseen  rmb     1               ;   ... as far as the main loop has seen
fsrp    rmb     1               ; the ring's read index at the last sync
lcnt    rmb     1               ; the interrupt: lines to the next band's edge
splp    rmb     2               ;   the band table, where it is
sptab   rmb     2               ;   and its start
flipv   rmb     1               ; a page for the interrupt to show at the sync (+$80)
lpend   rmb     1               ; steps of the rules to run
fresh   rmb     1               ; the rules have stepped: a picture to draw
rdy     rmb     1               ; a drawn page waits for the next sync
nfield  rmb     2
nframe  rmb     2               ; the rules' steps
nrend   rmb     2               ; pictures drawn
bpage   rmb     2               ; the page being drawn: its address
bps     rmb     2               ;   ... and its state
pshow   rmb     1               ; the page on the screen (0 A, 1 B)
pdraw   rmb     1               ; and the one drawn on
ldot    rmb     2               ; the loading screen's next dot
; --- the controls: held now (readin), presses since the last step
kuh     rmb     1
kdh     rmb     1
klh     rmb     1
krh     rmb     1
kah     rmb     1               ; SPACE: the sword
kbh     rmb     1               ; B (or X): the item
kmh     rmb     1               ; ENTER: the things carried
kap     rmb     1               ; held at the last field
kbp     rmb     1
kmp     rmb     1
kac     rmb     1               ; presses since the last step
kbc     rmb     1
kmc     rmb     1
cx_     rmb     1               ; this step's: across -1/0/1, down -1/0/1
cy_     rmb     1
ca_     rmb     1               ;   and the presses
cb_     rmb     1
cm_     rmb     1
kany    rmb     1               ; any key at all (the text screens)
; --- scratch
tmp     rmb     2
tmp2    rmb     2
tmp3    rmb     2
tmp4    rmb     2
xgr     rmb     1
ecnt    rmb     1
dcnt    rmb     1
tcol    rmb     1
tbg     rmb     1
tlead   rmb     1
kk      rmb     1
kk2     rmb     1
; --- a sprite being drawn (sprite.asm)
sp_x    rmb     2               ; its left, colour pixels (signed)
sp_y    rmb     2               ; its top line
sp_a    rmb     3               ; its four positions in the extended memory
sp_s    rmb     1
sp_xb   rmb     1
sp_p    rmb     3
sp_n    rmb     1
sp_t    rmb     2
; --- the sound (sound.asm)
mplay   rmb     1
mtrk0   rmb     2
mtrk    rmb     2
maddr   rmb     3
mrem    rmb     2
wpos    rmb     1
wpos0   rmb     1
mpairs  rmb     1
mtot    rmb     1
mn      rmb     1
mrest   rmb     1
nunder  rmb     2
fxon    rmb     1
fxp     rmb     2
fst     rmb     1
frun    rmb     2
fon     rmb     2
foff    rmb     2
famp    rmb     1
fkind   rmb     1
fnz     rmb     1
msrc    rmb     3
mdst    rmb     3
mtmp    rmb     3
mpi     rmb     1
mn2     rmb     2
sps     rmb     1
spm     rmb     3
spd     rmb     3
; --- the game
gstate  rmb     1
gtim    rmb     2
anim    rmb     1
seed    rmb     2
area    rmb     1               ; where the hero is: 0 the land, 1 a dungeon, 2 a cave
scrn    rmb     1               ; the land's screen (row x 8 + column)
room    rmb     1               ; a dungeon's room (its number in the world)
dnum    rmb     1               ; the dungeon (0-3)
cnum    rmb     1               ; the cave (1-6)
roomver rmb     1               ; the background's version: a page drawn from
hudver  rmb     1               ;   an older one is copied whole; the status lines'
xbase   rmb     2               ; the background buffer in use (its base)
xnew    rmb     2               ;   and the other (a screen being slid in)
scrdir  rmb     1               ; a slide: its way (0 N, 1 E, 2 S, 3 W) and step
scrk    rmb     1
nfoes   rmb     1               ; foes alive in this room
shuts   rmb     1               ; this room's shut doors are shut
lowbeep rmb     1
textp   rmb     2               ; a cave's words being typed: where in them
textx   rmb     2               ;   and where on the screen
textn   rmb     1
textt   rmb     1
dying   rmb     1
menus   rmb     1               ; the game-over menu: the line chosen
; --- the hero
lx      rmb     2               ; his left (8.8 colour pixels)
ly      rmb     2               ; his top (8.8 lines)
ldir    rmb     1               ; 0 down, 1 up, 2 left, 3 right
lstep   rmb     1               ; his walk's frame counter
latk    rmb     1               ; steps of the sword's thrust left
lhurt   rmb     1               ; steps of flashing left (hurt: not again)
lkbt    rmb     1               ; steps of being knocked back left
lkbd    rmb     1               ;   and the way
lhold   rmb     1               ; holding a thing up (steps left)
lholdi  rmb     1               ;   which (its sprite)
lfrz    rmb     1               ; steps he cannot move (a cave's words, a jingle)
; --- more of the game
scrmode rmb     1               ; the picture: 0 the play, 1 a slide, 2 a page
txtdraw rmb     2               ;   (a page: what draws it)
svok    rmb     1               ; a saved game (or the last) to go on with
svtrk   rmb     1               ; the saved game's sector on the disk
svsec   rmb     1
svdrv   rmb     1
sverr   rmb     1               ;   and the last save's status
ftile   rmb     1               ; the tile the hero's feet met
tix     rmb     1               ; tileat's tile: its place in ROOMT
tset    rmb     1               ; the tile set in TILES (0 the land ...)
hjing   rmb     1               ; the jingle playing
hexit   rmb     1               ; out of the dungeon when the shard is put away
tuneb   rmb     1               ; steps to the area's tune again
noexit  rmb     1               ; (knocked back: not off the screen)
kingt   rmb     1               ; the Shadow King gone: steps to the end
ckind   rmb     1               ; the cave (0-5)
textq   rmb     2               ; a cave's second line
ovmsg   rmb     2               ; the game-over page's message (0 none)
nx      rmb     1               ; near
ny      rmb     1
ntx     rmb     1
nty     rmb     1
nx2     rmb     2
tolx    rmb     1
toly    rmb     1
tdx     rmb     2
tdy     rmb     1
fsx     rmb     1               ; a shot's start
fsy     rmb     1
fdef    rmb     2               ; this foe's FDEF
hdmg    rmb     1               ; hitfoes: the blow, the way, any hit
hdir    rmb     1
hany    rmb     1
skind   rmb     1               ; spawnk
scount  rmb     1
