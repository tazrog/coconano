; ===========================================================================
; game.asm -- the rules: a step of the game, sixty a second
;
; As the original's:
;   - the hero walks the land a screen at a time, and the screen slides to
;     the next as he walks off its edge; he lines himself up with the
;     half-tile grid as he goes, and only his feet bump into things;
;   - SPACE thrusts the sword (none until the old man in the first cave
;     gives it); with every heart full it flies on as a beam;
;   - B uses the thing chosen for it: the boomerang (stuns, fetches),
;     bombs (blast foes and cracked walls), the bow (an arrow a rupee);
;   - a foe's touch or shot takes half a heart or more and knocks him back;
;     the shield turns rocks and arrows aimed at his front;
;   - dungeons: a key opens a locked door, shut doors open when a room's
;     foes are gone, a bomb opens a cracked wall; each has its treasure,
;     its great foe, a heart container and a shard of the Sun Crown;
;   - with no hearts left the game is over: CONTINUE, SAVE, or QUIT.
; ===========================================================================
GS_TITLE equ    0
GS_PLAY equ     1
GS_SLIDE equ    2
GS_DEAD equ     3
GS_OVER equ     4
GS_MENU equ     5
GS_END  equ     6

SC_PLAY equ     0               ; scrmode: the play, a slide, a text page
SC_SLIDE equ    1
SC_TEXT equ     2

SPDX    equ     $0100           ; the hero's walk: 1 pixel across a step,
SPDY    equ     $01C0           ;   1.75 lines down (as fast on the screen)
LXMAX   equ     120
LYMAX   equ     178

; rules: a step, by the state
rules   inc     <anim
        lda     <gstate
        asla
        ldx     #RTAB
        jmp     [a,x]
RTAB    fdb     r_title,r_play,r_slide,r_dead,r_over,r_menu,r_end

; ---------------------------------------------------------------------------
; picture: this step's picture, on the back page
picture lda     <scrmode
        beq     pplay
        cmpa    #SC_SLIDE
        beq     pslide
        ldx     <bps            ; a text page: drawn once on each page
        lda     <roomver
        cmpa    PS_RV,x
        beq     pt9
        sta     PS_RV,x
        jmp     [txtdraw]
pt9     rts
pslide  lda     <scrdir         ; on a step: two tiles across, one down
        ldb     #11
        anda    #1
        beq     ps1
        ldb     #16
        inc     <scrk
ps1     inc     <scrk
        cmpb    <scrk
        bhs     ps2
        stb     <scrk
ps2     jsr     slide           ; the two screens, side by side
        ldx     <bps
        lda     #$FF            ;   (the page holds no background now)
        sta     PS_RV,x
        jsr     slhero
        ldx     <bps
        clr     PS_NR,x
        jmp     hud
; slhero: the hero carried across with the screens
slhero  lda     <lx
        sta     <sp_x
        lda     <ly
        sta     <sp_y
        lda     <scrk
        ldb     <scrdir
        beq     shn
        cmpb    #2
        beq     shs
        ldb     #7
        mul
        cmpb    #120
        bls     sh_1
        ldb     #120
sh_1    lda     <scrdir
        cmpa    #3
        beq     shw
        negb                    ; east: from the right edge to the left
        addb    #120
shw     stb     <sp_x           ; west: from the left edge to the right
        bra     sh_9
shn     ldb     #13             ; north: from the top to the bottom
        mul
        addb    #PTOP
        stb     <sp_y
        bra     sh_9
shs     ldb     #13             ; south: from the bottom to the top
        mul
        negb
        addb    #178
        stb     <sp_y
sh_9    lda     <ldir
        asla
        ldx     #HPIC
        ldb     a,x
        jmp     dclip
pplay   ldx     <bps
        lda     <roomver
        cmpa    PS_RV,x
        beq     pp1
        sta     PS_RV,x
        clr     PS_NR,x
        jsr     copybg
        bra     pp2
pp1     jsr     unspr
pp2     jsr     mix
        jsr     dacts           ; the foes, the shots, the things
        jsr     dhero
        jsr     mix
        jmp     hud

; dhero: the hero (flashing while he is hurt), and his sword held out
dhero   lda     <lhurt
        anda    #2
        bne     dh9
        lda     <ldir           ; his picture: by the way he faces
        ldx     #HPIC
        tst     <latk
        beq     dh1
        ldx     #HATK
        ldb     a,x
        bra     dh2
dh1     ldb     <lhold
        beq     dh1a
        ldb     #FR_H_D0        ; (holding a thing up: facing out)
        bra     dh2
dh1a    asla
        ldb     <lstep
        lsrb
        lsrb
        lsrb
        andb    #1
        pshs    b
        ldb     a,x
        addb    ,s+
dh2     lda     <lx
        sta     <sp_x
        lda     <ly
        sta     <sp_y
        jsr     dclip
        tst     <lhold          ; the thing held up, over his head
        beq     dh3
        lda     <lx
        sta     <sp_x
        lda     <ly
        suba    #12
        sta     <sp_y
        ldb     <lholdi
        jsr     dclip
dh3     lda     <latk           ; the sword, out for the middle of the thrust
        cmpa    #3
        blo     dh9
        cmpa    #13
        bhi     dh9
        jsr     bladexy
        jmp     dclip
dh9     rts
; dclip: sprite B at sp_x, sp_y, if it is all on the playfield
dclip   lda     <sp_x
        cmpa    #120
        bhi     dh9
        lda     <sp_y
        cmpa    #PTOP
        blo     dh9
        cmpa    #178
        bhi     dh9
        jmp     drawspr
HPIC    fcb     FR_H_D0,FR_H_D1,FR_H_U0,FR_H_U1,FR_H_L0,FR_H_L1,FR_H_R0,FR_H_R1
HATK    fcb     FR_H_AD,FR_H_AU,FR_H_AL,FR_H_AR

; bladexy: the blade's picture in B and its place in sp_x, sp_y, by ldir
bladexy lda     <ldir
        asla
        asla
        ldx     #BLADE
        leax    a,x
        lda     <lx
        adda    ,x
        sta     <sp_x
        lda     <ly
        adda    1,x
        sta     <sp_y
        ldb     2,x
        rts
BLADE   fcb     1,12,FR_BLADE_VD,0  ; down: below him
        fcb     2,-12,FR_BLADE_V,0  ; up
        fcb     -7,0,FR_BLADE_H,0   ; left
        fcb     7,0,FR_BLADE_HR,0   ; right

; ---------------------------------------------------------------------------
; newgame: a new hero, or the saved one, on the land where he starts
newgame tst     <svok           ; a saved game: as it was
        bne     ng1
        ldx     #SAVE           ; a new one: nothing yet
ng0     clr     ,x+
        cmpx    #SAVEEND
        bne     ng0
        ldd     #$5343
        std     s_magic
        lda     #6              ; three hearts
        sta     hpmax
        lda     #STARTS         ; the meadow, by the cave
        sta     lscrn
        lda     #60
        sta     lentx
        lda     #120
        sta     lenty
ng1     jsr     clracts
        clr     <lhurt
        clr     <lfrz
        clr     <tuneb
        clr     <noexit
        lda     hpmax
        sta     hp
        lda     lscrn
        sta     <scrn
        clr     <area
        lda     lentx
        sta     <lx
        clr     <lx+1
        lda     lenty
        sta     <ly
        clr     <ly+1
        clr     <ldir
        jsr     loadland
        ldu     <xbase
        jsr     drawbg
        jsr     spawnfoes
        jmp     toplay

; toplay: the play, its tune
toplay  lda     #GS_PLAY
        sta     <gstate
        clr     <scrmode
        clr     <latk
        clr     <lkbt
        clr     <lhold
        inc     <roomver
        inc     <hudver
        ldx     #SPLTAB
        stx     <sptab
        jmp     areatune
areatune lda    #MU_LAND
        ldb     <area
        beq     at1
        lda     #MU_DUN
        cmpb    #1
        beq     at1
        clra                    ; (a cave: quiet)
at1     jmp     music

; ---------------------------------------------------------------------------
; r_play: a step of the play
r_play  tst     <cm_            ; ENTER: the things carried
        beq     rp0
        jmp     tomenu
rp0     lda     <kingt          ; the Shadow King gone: a moment, then the end
        beq     rp0a
        inc     <kingt
        cmpa    #150
        blo     rp0a
        jmp     toend
rp0a    jsr     hero
        jsr     acts            ; the foes, the shots, the things
        jsr     lowhp
        jsr     typetext        ; a cave's words, a letter at a time
        tst     <tuneb          ; a jingle over: the tune again
        beq     rpt1
        dec     <tuneb
        bne     rpt1
        jsr     areatune
rpt1
        lda     hp
        bne     rp9
        jmp     todead
rp9     rts

; lowhp: the beep with a heart or less left
lowhp   lda     hp
        cmpa    #2
        bhi     lw9
        lda     <anim
        anda    #63
        bne     lw9
        lda     #FX_LOWHP
        jmp     sfx
lw9     rts

; ---------------------------------------------------------------------------
; hero: a step of the hero: knocked back, thrusting, or walking
hero    tst     <lhurt
        beq     he0
        dec     <lhurt
he0     tst     <lhold          ; holding a thing up: still
        beq     he0a
        dec     <lhold
        bne     he9
        jsr     heldend
        bra     he9
he0a    tst     <lfrz
        beq     he0b
        dec     <lfrz
        bra     he9
he0b    tst     <lkbt           ; knocked back: pushed, four times as fast
        beq     he1
        dec     <lkbt
        lda     <lkbd
        jsr     push4
        bra     he9
he1     tst     <latk           ; thrusting: the blade hits what it touches
        beq     he2
        dec     <latk
        jsr     bladehit
        bra     he9
he2     lda     <ca_            ; the sword
        beq     he3
        lda     items
        bita    #IB_SWORD|IB_WSWD
        beq     he3
        lda     #16
        sta     <latk
        lda     #FX_SWORD
        jsr     sfx
        jsr     beam
        bra     he9
he3     lda     <cb_            ; the thing on B
        beq     he4
        jsr     useb
he4     jsr     walk
he9     rts

; walk: a step in the way held (across first), lined up with the grid
walk    lda     <cx_
        beq     wk5
        ldb     #2              ; across: facing left or right
        tsta
        bmi     wk1
        incb
wk1     stb     <ldir
        jsr     liney           ; lined up with the half-tile rows
        lda     <ldir
        jsr     step
        inc     <lstep
        rts
wk5     lda     <cy_
        beq     wk9
        clrb                    ; down or up
        tsta
        bpl     wk6
        incb
wk6     stb     <ldir
        jsr     linex
        lda     <ldir
        jsr     step
        inc     <lstep
wk9     rts

; liney: the hero drawn toward the nearest half-tile row (7 lines)
liney   ldb     <ly
        subb    #PTOP
        ldx     #MOD7
        abx
        lda     ,x              ; its place in the half tile, 0-6
        beq     ly9
        cmpa    #4
        blo     ly1
        ldd     <ly             ; past the middle: down
        addd    #$0100
        std     <ly
        rts
ly1     ldd     <ly             ; else up
        subd    #$0100
        std     <ly
ly9     clr     <ly+1
        rts
; linex: likewise across, to the half-tile columns (4 pixels)
linex   lda     <lx
        anda    #3
        beq     lx9
        cmpa    #2
        blo     lx1
        ldd     <lx
        addd    #$0080
        std     <lx
        rts
lx1     ldd     <lx
        subd    #$0080
        std     <lx
lx9     rts

; push4: four steps the way A (knocked back), stopping at anything solid
push4   inc     <noexit
        pshs    a
        bsr     step
        lda     ,s
        bsr     step
        lda     ,s
        bsr     step
        puls    a
        bsr     step
        clr     <noexit
        rts

; step: the hero a step the way A (0 down 1 up 2 left 3 right) if his feet
; fit; off the screen's edge, on to the next; into a cave's mouth or a
; dungeon's stairs, in; against a locked door with a key, it opens
step    sta     <kk
        ldd     <lx             ; where he would be
        std     <tmp
        ldd     <ly
        std     <tmp2
        lda     <kk
        cmpa    #2
        blo     sq1
        beq     sq0
        ldd     <tmp            ; right
        addd    #SPDX
        std     <tmp
        cmpa    #LXMAX
        lbhi    exit_e
        bra     stck
sq0     ldd     <tmp            ; left
        subd    #SPDX
        std     <tmp
        lbcs    exit_w
        cmpa    #1
        lblo    exit_w
        bra     stck
sq1     tsta
        bne     sq2
        ldd     <tmp2           ; down
        addd    #SPDY
        std     <tmp2
        cmpa    #LYMAX
        lbhi    exit_s
        bra     stck
sq2     ldd     <tmp2           ; up
        subd    #SPDY
        std     <tmp2
        cmpa    #PTOP
        lblo    exit_n
stck    jsr     feet            ; his feet's two leading points: free?
        bcs     stno
        ldd     <tmp
        std     <lx
        ldd     <tmp2
        std     <ly
        tst     <noexit
        bne     st9
        jmp     entrance
stno    lda     <ftile          ; blocked: by a locked door?
        cmpb    #TS_LOCK|TS_SOLID
        bne     st9
        jmp     unlock
st9     rts

; feet: carry set if the hero's feet at (tmp, tmp2) touch anything solid,
; at the two points that lead the way kk; ftile, the tile, B its flags
feet    lda     <kk
        asla
        ldx     #FEETP
        leax    a,x
        asla
        leax    a,x             ; (6 bytes a way: two points, dx dy each)
        lda     <tmp
        adda    ,x
        ldb     <tmp2
        addb    1,x
        pshs    x
        jsr     tileat
        sta     <ftile
        puls    x
        bitb    #TS_SOLID|TS_WATER
        bne     ft8
        lda     <tmp
        adda    2,x
        ldb     <tmp2
        addb    3,x
        jsr     tileat
        sta     <ftile
        bitb    #TS_SOLID|TS_WATER
        bne     ft8
        andcc   #$FE
        rts
ft8     orcc    #1
        rts
FEETP   fcb     1,13,6,13,0,0   ; down: the bottom line's ends
        fcb     1,7,6,7,0,0     ; up: his middle line's ends
        fcb     0,7,0,13,0,0    ; left: his left side's lower half
        fcb     7,7,7,13,0,0    ; right

; entrance: standing on a cave's mouth or a dungeon's stairs: in
entrance lda    <lx
        adda    #4
        ldb     <ly
        addb    #10
        jsr     tileat
        bitb    #TS_ENTER
        beq     en9
        lda     <area
        bne     en9
        lda     LANDI+3         ; a cave
        beq     en1
        jmp     tocave
en1     lda     LANDI+4         ; a dungeon
        beq     en9
        jmp     todungeon
en9     rts

; ---------------------------------------------------------------------------
; the screen's edges: on to the next (in a cave, the way out)
exit_n  tst     <noexit
        bne     xx9
        lda     <area
        cmpa    #2
        beq     xx9
        clrb
        bra     slideto
exit_s  tst     <noexit
        bne     xx9
        lda     <area
        cmpa    #2
        lbeq    leavecave
        cmpa    #1              ; a dungeon's way out, south from its first room
        bne     xs1
        lda     ROOMI+8
        cmpa    #$FF
        lbeq    leavedun
xs1     ldb     #2
        bra     slideto
exit_w  tst     <noexit
        bne     xx9
        lda     <area
        cmpa    #2
        beq     xx9
        ldb     #3
        bra     slideto
exit_e  tst     <noexit
        bne     xx9
        lda     <area
        cmpa    #2
        beq     xx9
        ldb     #1
        bra     slideto
xx9     rts

; slideto: the slide to the next screen the way B (0 N 1 E 2 S 3 W): its
; tiles drawn into the other buffer, the foes cleared away
slideto stb     <scrdir
        lda     <area
        bne     sd5
        lda     <scrn           ; the land: the next screen
        ldx     #SDELTA
        adda    b,x
        sta     <scrn
        jsr     loadland
        bra     sd6
sd5     ldx     #ROOMI+6        ; a dungeon: the room through that door
        lda     b,x
        deca
        sta     <room
        jsr     loadroom
sd6     ldu     <xnew
        jsr     drawbg
        jsr     clracts
        lda     #GS_SLIDE
        sta     <gstate
        lda     #SC_SLIDE
        sta     <scrmode
        clr     <scrk
        clr     <latk
        rts
SDELTA  fcb     -8,1,8,-1

; r_slide: the slide is moved on by the pictures (two tiles a picture
; across, one down: it costs a page's worth of copying each); when it has
; reached the far side, the hero is at the new screen's other edge, and
; its foes come
r_slide lda     <scrdir
        anda    #1
        ldb     #11
        tsta
        beq     rs1
        ldb     #16
rs1     cmpb    <scrk
        bhi     rs9
        ldx     <xbase          ; the new background is the one now
        ldy     <xnew
        sty     <xbase
        stx     <xnew
        inc     <roomver
        inc     <hudver
        lda     <scrdir         ; the hero at the far side
        bne     rs2
        lda     #LYMAX-1
        sta     <ly
        bra     rs5
rs2     cmpa    #2
        bne     rs3
        lda     #PTOP
        sta     <ly
        bra     rs5
rs3     cmpa    #1
        bne     rs4
        lda     #2
        sta     <lx
        bra     rs5
rs4     lda     #LXMAX-2
        sta     <lx
rs5     lda     #GS_PLAY
        sta     <gstate
        clr     <scrmode
        jsr     roomin
rs9     rts

; roomin: a room or screen come into: seen (a dungeon), its foes
roomin  lda     <area
        cmpa    #1
        bne     ri1
        ldb     <room
        ldx     #DFLAGS
        lda     b,x
        ora     #$20
        sta     b,x
ri1     jmp     spawnfoes

; ---------------------------------------------------------------------------
; loadland: land screen scrn's tiles and facts; its tile set; a secret
; opened stays open
loadland lda    #0
        jsr     tileuse
        lda     <scrn
        ldb     #176
        mul
        addd    #XLAND&$FFFF
        tfr     d,x
        lda     #XLAND>>16
        ldu     #ROOMT
        ldy     #176
        jsr     xget
        lda     <scrn
        ldb     #8
        mul
        addd    #XLINFO&$FFFF
        tfr     d,x
        lda     #XLINFO>>16
        ldu     #LANDI
        ldy     #8
        jsr     xget
        ldb     <scrn           ; its secret, opened before: the cave's mouth
        ldx     #LFLAGS
        lda     b,x
        beq     ll9
        ldb     LANDI+2
        lda     #T_CAVE
        ldx     #ROOMT
        abx
        sta     ,x
ll9     lda     shards          ; the keep's gate, once the three are found
        cmpa    #7
        bne     ll10
        ldx     #ROOMT
        ldb     #176
ll9a    lda     ,x
        cmpa    #T_GATE
        bne     ll9b
        lda     #T_PATH
        sta     ,x
ll9b    leax    1,x
        decb
        bne     ll9a
ll10    rts

; loadroom: dungeon room `room`'s tiles and facts; its doors as they are now
loadroom lda    <dnum
        inca
        jsr     tileuse
        lda     <room
        ldb     #176
        mul
        addd    #XROOMS&$FFFF
        tfr     d,x
        lda     #XROOMS>>16
        adca    #0
        ldu     #ROOMT
        ldy     #176
        jsr     xget
        lda     <room
        ldb     #16
        mul
        addd    #XRINFO&$FFFF
        tfr     d,x
        lda     #XRINFO>>16
        ldu     #ROOMI
        ldy     #16
        jsr     xget
        ldb     <room           ; the doors opened before, open; a cleared
        ldx     #DFLAGS         ;   room's shut doors open
        lda     b,x
        sta     <tmp4
        clr     <kk             ; each way
lr1     lda     <tmp4
        ldb     <kk
        beq     lr2
lr1a    lsra
        decb
        bne     lr1a
lr2     bita    #1
        beq     lr3
        lda     <kk
        jsr     dooropen
lr3     inc     <kk
        lda     <kk
        cmpa    #4
        blo     lr1
        lda     <tmp4
        bita    #$40            ; cleared (or never had foes): shut doors open
        bne     lr8
        lda     ROOMI+1
        bne     lr9
lr8     jsr     openshut
lr9     rts

; dooropen: the door the way A (0 N 1 E 2 S 3 W) open in ROOMT
dooropen ldx    #DOORT
        asla
        asla
        leax    a,x
        ldu     #ROOMT
        ldb     #4
do1     lda     ,x+
        cmpa    #$FF
        beq     do2
        pshs    b,x
        tfr     a,b
        ldx     #ROOMT
        abx
        lda     #T_DOOR
        sta     ,x
        puls    b,x
do2     decb
        bne     do1
        rts
; the doors' tiles, each way: N E S W (four places, $FF none)
DOORT   fcb     7,8,23,24
        fcb     94,95,$FF,$FF
        fcb     151,152,167,168
        fcb     80,81,$FF,$FF

; openshut: every shut door in ROOMT open
; (carry set if there were any)
openshut ldx    #ROOMT
        ldb     #176
        clr     <tmp4+1
os1     lda     ,x
        cmpa    #T_SHUT
        bne     os2
        lda     #T_DOOR
        sta     ,x
        inc     <tmp4+1
os2     leax    1,x
        decb
        bne     os1
        tst     <tmp4+1
        beq     os3
        orcc    #1
        rts
os3     andcc   #$FE
        rts

; tileuse: tile set A (0 the land, 1-4 the dungeons, 5 the caves) into
; TILES and TPROP, if it is not there already
tileuse cmpa    <tset
        beq     tu9
        sta     <tset
        ldb     #$08            ; each set: 1792 bytes of tiles, 64 of flags
        mul                     ;   (1856, at $800 apart)
        tfr     b,a
        clrb
        addd    #XTILES&$FFFF
        tfr     d,x
        lda     #XTILES>>16
        ldu     #TILES
        ldy     #1792+64
        jsr     xget
tu9     rts

; ---------------------------------------------------------------------------
; unlock: a locked door met, a key spent: open, here and in the next room
unlock  lda     keys
        beq     ul9
        dec     keys
        inc     <hudver
        lda     <ly             ; which door: by where he is
        cmpa    #PTOP+28
        blo     ul1
        cmpa    #192-42
        bhs     ul2
        lda     <lx
        cmpa    #64
        blo     ul3
        lda     #1              ; east
        bra     ul4
ul1     clra                    ; north
        bra     ul4
ul2     lda     #2              ; south
        bra     ul4
ul3     lda     #3              ; west
ul4     jsr     opendoor
        lda     #FX_DOOR
        jmp     sfx
ul9     rts

; opendoor: the door the way A opened for good, in this room and the next
opendoor sta    <kk2
        ldx     #DBIT
        ldb     <room           ; this room's flag
        lda     a,x
        ldx     #DFLAGS
        ora     b,x
        sta     b,x
        ldx     #ROOMI+6        ; the next room's, the other way
        lda     <kk2
        ldb     a,x
        decb
        cmpb    #$FE
        bhs     od1
        lda     <kk2
        eora    #2
        ldx     #DBIT
        lda     a,x
        ldx     #DFLAGS
        ora     b,x
        sta     b,x
od1     lda     <kk2
        jsr     dooropen
        ldu     <xbase
        jsr     drawbg
        inc     <roomver
        rts
DBIT    fcb     1,2,4,8

; ---------------------------------------------------------------------------
; beam: with every heart full, the sword flies on (one at a time)
beam    lda     hp
        cmpa    hpmax
        bne     bm9
        lda     #AT_BEAM
        jsr     findact
        bcc     bm9             ; (one out already)
        jsr     newact
        bcs     bm9
        lda     #AT_BEAM
        sta     A_T,y
        jsr     herofront
        lda     <ldir
        sta     A_D,y
        ldb     #3
        jsr     dirvel
        lda     #FX_BEAM
        jsr     sfx
bm9     rts

; herofront: actor Y placed at the hero, a little out the way he faces
herofront lda   <lx
        sta     A_X,y
        clr     A_X+1,y
        lda     <ly
        sta     A_Y,y
        clr     A_Y+1,y
        lda     <ldir
        asla
        ldx     #FRONT
        leax    a,x
        lda     A_X,y
        adda    ,x
        sta     A_X,y
        lda     A_Y,y
        adda    1,x
        sta     A_Y,y
        rts
FRONT   fcb     0,10,0,-10,-6,0,6,0

; useb: the thing on B
useb    lda     bsel
        cmpa    #1
        beq     urang
        cmpa    #2
        lbeq    ubomb
        cmpa    #3
        lbeq    ubow
        rts
urang   lda     #AT_RANG        ; one at a time
        jsr     findact
        bcc     ur9
        jsr     newact
        bcs     ur9
        lda     #AT_RANG
        sta     A_T,y
        jsr     herofront
        lda     <ldir
        sta     A_D,y
        ldb     #2
        jsr     dirvel
        lda     #24             ; out for 24 steps, then back
        sta     A_TM,y
        clr     A_ST,y
        lda     #FX_RANG
        jsr     sfx
ur9     rts
ubomb   lda     bombs
        beq     ub9
        jsr     newact
        bcs     ub9
        dec     bombs
        inc     <hudver
        lda     #AT_BOMB
        sta     A_T,y
        jsr     herofront
        lda     #90             ; a second and a half
        sta     A_TM,y
        lda     #FX_BOMBSET
        jsr     sfx
ub9     rts
ubow    lda     rupees          ; an arrow costs a rupee
        beq     uw9
        lda     #AT_ARROW
        jsr     findact
        bcc     uw9
        jsr     newact
        bcs     uw9
        dec     rupees
        inc     <hudver
        lda     #AT_ARROW
        sta     A_T,y
        jsr     herofront
        lda     <ldir
        sta     A_D,y
        ldb     #3
        jsr     dirvel
        lda     #FX_ARROW
        jsr     sfx
uw9     rts

; ---------------------------------------------------------------------------
; hurt: the hero hurt by A half hearts, knocked back the way B (unless he
; is flashing already)
hurt    tst     <lhurt
        bne     hu9
        pshs    b
        nega
        adda    hp
        bpl     hu1
        clra
hu1     sta     hp
        inc     <hudver
        lda     #48
        sta     <lhurt
        lda     #4
        sta     <lkbt
        puls    b
        stb     <lkbd
        clr     <latk
        lda     #FX_HURT
        jsr     sfx
hu9     rts

; ---------------------------------------------------------------------------
; got: the hero has thing A (IT_)
got     inc     <hudver
        asla
        ldx     #GOTTAB-2
        jmp     [a,x]
GOTTAB  fdb     g_key,g_rang,g_bow,g_cont,g_shard,g_bomb,g_rupee,g_heart,g_sword
        fdb     g_wswd,g_potion,g_rup5,g_fairy

g_key   inc     keys
        lda     #FX_KEY
        jmp     sfx
g_rang  lda     items
        ora     #IB_RANG
        sta     items
        lda     #1
        sta     bsel
        ldb     #FR_RANG
        bra     holdup
g_bow   lda     items
        ora     #IB_BOW
        sta     items
        lda     #3
        sta     bsel
        ldb     #FR_BOW
        bra     holdup
g_cont  lda     hpmax
        cmpa    #32
        bhs     gc1
        adda    #2
        sta     hpmax
gc1     lda     hpmax
        sta     hp
        ldb     #FR_CONTAINER
        bra     holdup
g_shard ldb     <dnum           ; this dungeon's shard
        lda     #1
gs1     tstb
        beq     gs2
        asla
        decb
        bra     gs1
gs2     ora     shards
        sta     shards
        ldb     #FR_SHARD
        lda     #MU_SHARD
        sta     <hjing
        lda     #1
        sta     <hexit          ; (then out of the dungeon)
        bra     holdj
g_sword lda     items
        ora     #IB_SWORD
        sta     items
        ldb     #FR_SWORD
        bra     holdup
g_wswd  lda     items
        ora     #IB_WSWD
        sta     items
        ldb     #FR_WSWORD
        bra     holdup
g_bomb  lda     items
        ora     #IB_BOMBS
        sta     items
        lda     bsel
        bne     gb1
        lda     #2
        sta     bsel
gb1     lda     bombs
        adda    #4
        cmpa    #8
        bls     gb2
        lda     #8
gb2     sta     bombs
        lda     #FX_HEART
        jmp     sfx
g_rupee lda     #1
        bra     addrup
g_rup5  lda     #5
        ldb     <area           ; (the secret cave's gift: thirty)
        cmpb    #2
        bne     addrup
        lda     #30
addrup  adda    rupees
        bcc     ar1
        lda     #255
ar1     sta     rupees
        lda     #FX_RUPEE
        jmp     sfx
g_heart lda     hp
        adda    #2
        cmpa    hpmax
        bls     gh1
        lda     hpmax
gh1     sta     hp
        lda     #FX_HEART
        jmp     sfx
g_potion lda    hpmax
        sta     hp
        lda     #FX_FAIRY
        jmp     sfx
g_fairy lda     hpmax
        sta     hp
        lda     #FX_FAIRY
        jmp     sfx

; holdup: the hero holds thing B up, the item jingle; holdj: with jingle hjing
holdup  lda     #MU_ITEM
        sta     <hjing
holdj   stb     <lholdi
        lda     #80
        sta     <lhold
        clr     <latk
        lda     <hjing
        jmp     music
; heldend: the thing put away: the area's tune again (or out of the dungeon)
heldend tst     <hexit
        beq     he_1
        clr     <hexit
        jmp     leavedun
he_1    jmp     areatune

; marktaken: actor Y's thing gone for good: a room's, a cave's
marktaken pshs  a
        lda     <area
        cmpa    #1
        bne     mt1
        ldb     <room
        ldx     #DFLAGS
        lda     b,x
        ora     #$10
        sta     b,x
        puls    a,pc
mt1     cmpa    #2
        bne     mt9
        ldb     <cnum
        ldx     #CFLAGS-1
        lda     #1
        sta     b,x
mt9     puls    a,pc

; ---------------------------------------------------------------------------
; the caves and the dungeons
tocave  sta     <cnum
        lda     <scrn           ; where to come out: under the mouth
        sta     lscrn
        lda     <lx
        sta     lentx
        lda     <ly
        adda    #12
        sta     lenty
        lda     #2
        sta     <area
        lda     #5
        jsr     tileuse
        ldx     #XCAVE&$FFFF
        lda     #XCAVE>>16
        ldu     #ROOMT
        ldy     #176
        jsr     xget
        ldu     <xbase
        jsr     drawbg
        jsr     clracts
        lda     #60
        sta     <lx
        lda     #LYMAX-2
        sta     <ly
        lda     #1
        sta     <ldir
        lda     #FX_STAIRS
        jsr     sfx
        jsr     toplay
        jmp     cavein

leavecave clr   <area
        clr     <textn
        lda     lscrn
        sta     <scrn
        jsr     loadland
        ldu     <xbase
        jsr     drawbg
        jsr     clracts
        lda     lentx
        sta     <lx
        lda     lenty
        sta     <ly
        clr     <ldir
        jsr     toplay
        jmp     spawnfoes

todungeon deca
        sta     <dnum
        lda     <scrn
        sta     lscrn
        lda     <lx
        sta     lentx
        lda     <ly
        adda    #14
        sta     lenty
        lda     #1
        sta     <area
        ldb     <dnum           ; its first room
        ldx     #DENTER
        lda     b,x
        sta     <room
        jsr     loadroom
        ldu     <xbase
        jsr     drawbg
        jsr     clracts
        lda     #60
        sta     <lx
        lda     #LYMAX-14
        sta     <ly
        lda     #1
        sta     <ldir
        lda     #FX_STAIRS
        jsr     sfx
        jsr     toplay
        jmp     roomin

leavedun clr    <area
        lda     lscrn
        sta     <scrn
        jsr     loadland
        ldu     <xbase
        jsr     drawbg
        jsr     clracts
        lda     lentx
        sta     <lx
        lda     lenty
        sta     <ly
        clr     <ldir
        jsr     toplay
        jmp     spawnfoes

; ---------------------------------------------------------------------------
; todead: the hero has fallen: the tune stops, he spins, then the choice
todead  lda     #GS_DEAD
        sta     <gstate
        ldd     #120
        std     <gtim
        clra
        jsr     music
        lda     #FX_HURT
        jsr     sfx
        rts
r_dead  inc     <lstep          ; spinning
        lda     <anim
        anda    #7
        bne     rdd1
        lda     <ldir
        inca
        anda    #3
        sta     <ldir
rdd1    ldd     <gtim
        subd    #1
        std     <gtim
        bne     rdd9
        jmp     toover
rdd9    rts
