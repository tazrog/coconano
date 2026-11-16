; ===========================================================================
; actors.asm -- everything that moves but the hero
;
; Up to NACT at once, each ASIZE bytes at ACTS.  Positions are pixels and
; 1/256 (x from the level's left, y the line under the actor's feet), speeds
; 1/256 pixel a frame.  Enemies come out of the level's list as the camera
; reaches them, a block's width before they would be seen.
;
;   the walker (stomped: flat for half a second), the shelled one (stomped:
;   a shell; touched or stomped again it is kicked at 3 pixels a frame and
;   takes out what it meets), the mushroom (out of a block, then right at
;   one pixel), a coin out of a block, brick pieces, a block bumped from below
; ===========================================================================
NACT    equ     10
ASIZE   equ     16
ACTS    equ     $BB40           ; NACT * 16

A_K     equ     0               ; kind (K_), 0 free
A_X     equ     1               ; pixels (2), then 1/256
A_XF    equ     3
A_Y     equ     4               ; the line under its feet (2, signed), then 1/256
A_YF    equ     6
A_VX    equ     7               ; signed, 1/256 pixel a frame (2)
A_VY    equ     9
A_T     equ     11              ; a timer
A_S     equ     12              ; its state
A_C     equ     13              ; a block's column (bumps), its picture (pieces)
A_R     equ     14              ; ... and row
A_P     equ     15              ; its picture step

K_WALK  equ     1
K_KOOPA equ     2
K_SHELL equ     3
K_MUSH  equ     4
K_COIN  equ     5
K_PIECE equ     6
K_BUMP  equ     7
K_FLAT  equ     8
K_FLIP  equ     9               ; knocked out by a shell: falls off the screen
K_LIFTV equ     10              ; a lift, up and down
K_LIFTH equ     11              ;   ... and across
K_FBAR  equ     12              ; a firebar: six fireballs round its block
K_KING  equ     13              ; the Lava King, on his bridge
K_FLAME equ     14              ; his breath

G_ACT   equ     $0040           ; actors fall at 1/4 pixel a frame faster,
G_MAX   equ     $0400           ;   to 4 pixels a frame
V_WALK  equ     $0080           ; walkers: half a pixel a frame
V_SHELL equ     $0300
V_MUSH  equ     $0100

; ainit: none, and the list from its start
ainit   ldx     #ACTS
        ldb     #NACT*ASIZE
ai1     clr     ,x+
        decb
        bne     ai1
        ldd     #ENLIST
        std     <enext
        rts

; anew: a free actor in U, cleared, its kind A; carry set if there is none
anew    ldu     #ACTS
an1     tst     A_K,u
        beq     an2
        leau    ASIZE,u
        cmpu    #ACTS+NACT*ASIZE
        blo     an1
        orcc    #1
        rts
an2     pshs    a
        ldb     #ASIZE
        leax    ,u
an3     clr     ,x+
        decb
        bne     an3
        puls    a
        sta     A_K,u
        andcc   #$FE
        rts

; aspawn: the enemies the camera has come to
aspawn  tst     <inroom         ; (none in the bonus room)
        bne     as9
        ldx     <enext
        lda     ,x
        cmpa    #$FF
        beq     as9
        ldb     #16             ; its pixel column - 16 * 16 ...
        mul
        subd    #16
        subd    <camx
        cmpd    #256            ; ... within a block of the screen's right?
        bgt     as9
        ldb     2,x             ; its kind, from the list's (levels.py's KINDS)
        pshs    x
        ldx     #SPAWNK
        lda     b,x
        ldx     ,s
        jsr     anew
        puls    x
        bcs     as8
        lda     ,x
        ldb     #16
        mul
        std     A_X,u
        lda     1,x             ; standing on the block under its row
        inca
        ldb     #16
        mul
        std     A_Y,u
        ldd     #-V_WALK
        std     A_VX,u
as8     leax    3,x
        stx     <enext
        bra     aspawn
as9     rts

SPAWNK  fcb     K_WALK,K_KOOPA,K_LIFTV,K_LIFTH,K_FBAR,K_KING

; askip: the list on past those left of the camera (back from the room)
askip   ldx     <enext
asq1     lda     ,x
        cmpa    #$FF
        beq     asq9
        ldb     #16
        mul
        cmpd    <camx
        bhs     asq9
        leax    3,x
        bra     asq1
asq9     stx     <enext
        rts

; aupd: every actor one frame
aupd    jsr     aspawn
        ldu     #ACTS
au1     jsr     fspoll          ; (keeps U)
        lda     A_K,u
        beq     au2
        stu     <acur
        asla
        ldx     #AUPDT-2
        jsr     [a,x]
        ldu     <acur
au2     leau    ASIZE,u
        cmpu    #ACTS+NACT*ASIZE
        blo     au1
        rts
AUPDT   fdb     uwalk,uwalk,ushell,umush,ucoin,upiece,ubump,uflat,uflip
        fdb     ulift,ulift,ufbar,uking,uflame

; --- moving ----------------------------------------------------------------
; amovex: x by its speed
amovex  ldd     A_VX,u
        tfr     a,b             ; (sign into tmp)
        sex
        sta     <tmp
        ldd     A_VX,u
        addb    A_XF,u
        stb     A_XF,u
        adca    A_X+1,u
        sta     A_X+1,u
        lda     A_X,u
        adca    <tmp
        sta     A_X,u
        rts

; afall: gravity, y by its speed
afall   ldd     A_VY,u
        addd    #G_ACT
        cmpd    #G_MAX
        ble     af1
        ldd     #G_MAX
af1     std     A_VY,u
amovey  ldd     A_VY,u
        tfr     a,b
        sex
        sta     <tmp
        ldd     A_VY,u
        addb    A_YF,u
        stb     A_YF,u
        adca    A_Y+1,u
        sta     A_Y+1,u
        lda     A_Y,u
        adca    <tmp
        sta     A_Y,u
        rts

; awalk: a walker's frame: along, turned by walls, down onto blocks.
; Freed when it falls out of the bottom or is left behind off the left.
awalk   bsr     amovex
        ldd     A_X,u           ; the wall ahead, 4 lines over its feet
        addd    #13
        tst     A_VX,u
        bpl     aw1
        ldd     A_X,u
        addd    #2
aw1     std     <cx
        ldd     A_Y,u
        subd    #4
        std     <cy
        jsr     cellat
        bita    #F_SOLID
        beq     aw2
        ldd     A_VX,u          ; turned round
        coma
        comb
        addd    #1
        std     A_VX,u
        lda     #1
        sta     <abump          ; (a shell says so)
aw2     bsr     afall
        tst     A_VY,u
        bmi     aw4
        ldd     A_X,u
        addd    #8
        std     <cx
        ldd     A_Y,u
        std     <cy
        jsr     cellat
        bita    #F_SOLID
        beq     aw4
        ldd     A_Y,u           ; on the block's top
        andb    #$F0
        std     A_Y,u
        clr     A_YF,u
        ldd     #0
        std     A_VY,u
aw4     ; gone?
afchk  ldd     A_Y,u
        cmpd    #ROWS*16+32
        bgt     afree
        ldd     <camx
        subd    #48
        cmpd    A_X,u
        bgt     afree
        rts
afree   clr     A_K,u
        rts

; --- the kinds -------------------------------------------------------------
; the walker and the shelled one
uwalk   clr     <abump
        jsr     awalk
        tst     A_K,u
        beq     uw9
        inc     A_T,u           ; the legs, every 8 frames
        jsr     ahero           ; and the hero
uw9     rts

; a shell: still, or kicked along
ushell  clr     <abump
        jsr     awalk
        tst     A_K,u
        beq     us9
        ldd     A_VX,u
        beq     us2
        jsr     ashellhit       ; a moving shell takes out what it meets
us2     tst     A_T,u
        beq     us3
        dec     A_T,u           ; (just kicked: the hero cannot be hurt yet)
        rts
us3     jmp     ahero
us9     rts

; the mushroom: up out of its block for 16 frames, then along
umush   lda     A_S,u
        bne     um2
        ldd     A_Y,u
        subd    #1
        std     A_Y,u
        inc     A_T,u
        lda     A_T,u
        cmpa    #16
        blo     um1
        inc     A_S,u
        ldd     #V_MUSH
        std     A_VX,u
um1     jmp     ahero
um2     clr     <abump
        jsr     awalk
        tst     A_K,u
        beq     um9
        jmp     ahero
um9     rts

; a coin out of a block: up, back down, gone
ucoin   jsr     afall
        inc     A_T,u
        lda     A_T,u
        cmpa    #30
        blo     uc9
        clr     A_K,u
uc9     rts

; a piece of brick: thrown, no blocks in its way
upiece  jsr     amovex
        jsr     afall
        ldd     A_Y,u
        cmpd    #ROWS*16+32
        ble     up9
        clr     A_K,u
up9     rts

; a block bumped from below: up 6 lines and back over 10 frames, then the
; block put back (as it was, or used); a walker standing on it is knocked out
ubump   inc     A_T,u
        lda     A_T,u
        cmpa    #10
        blo     ub9
        lda     A_C,u
        sta     <sc_c
        lda     A_R,u
        sta     <sc_r
        lda     A_S,u           ; the block it becomes
        clr     A_K,u
        jmp     setcell
ub9     rts

; a stomped walker, flat for half a second
uflat   inc     A_T,u
        lda     A_T,u
        cmpa    #30
        blo     uf9
        clr     A_K,u
uf9     rts

; knocked out: up a little, then down off the screen
uflip   jsr     amovex
        jsr     afall
        jmp     afchk

; --- touching the hero ----------------------------------------------------
; ahero: actor U against the hero: stomped, kicked, collected, or it hurts
ahero   lda     <hdead
        bne     ah9
        jsr     hpos
        ldd     A_X,u           ; across: their boxes overlap?
        addd    #13
        subd    <hpx
        subd    #3
        bmi     ah9             ; it is left of him
        ldd     <hpx
        addd    #12
        subd    A_X,u
        subd    #2
        bmi     ah9             ; right of him
        ldd     A_Y,u           ; down: his feet below its top ...
        subd    #14
        cmpd    <hfeet
        bgt     ah9
        ldd     <htop           ; ... and his head above its feet
        cmpd    A_Y,u
        bge     ah9
        lda     A_K,u
        cmpa    #K_MUSH
        beq     ahmush
        ; an enemy: stomped if he is coming down onto its top half
        tst     <hvy
        bmi     ahhit
        ldd     <hvy
        beq     ahhit
        ldd     A_Y,u
        subd    #8
        cmpd    <hfeet
        blt     ahhit
        jmp     astomp
ahhit   lda     A_K,u
        cmpa    #K_SHELL
        bne     ah1
        ldd     A_VX,u
        lbeq    akick           ; a shell lying still is kicked
ah1     jmp     hhurt
ah9     rts
ahmush  clr     A_K,u
        lda     #SC_1000
        jsr     addsc
        jmp     hgrow

; astomp: the hero lands on actor U
astomp  lda     A_K,u
        cmpa    #K_WALK
        bne     ast1
        lda     #K_FLAT
        sta     A_K,u
        clr     A_T,u
        bra     ast8
ast1    cmpa    #K_KOOPA
        bne     ast2
        lda     #K_SHELL
        sta     A_K,u
        ldd     #0
        std     A_VX,u
        lda     #8
        sta     A_T,u
        bra     ast8
ast2    ldd     A_VX,u          ; a shell: stopped, or kicked
        beq     akick
        ldd     #0
        std     A_VX,u
        lda     #8
        sta     A_T,u
ast8    lda     #SC_100
        jsr     addsc
        lda     #FX_STOMP
        jsr     sfx
        jmp     hbounce

; akick: a shell sent the way away from the hero
akick   ldd     #V_SHELL
        std     A_VX,u
        ldd     A_X,u
        addd    #8
        subd    <hpx
        subd    #8
        bpl     ak1
        ldd     #-V_SHELL
        std     A_VX,u
ak1     lda     #12             ; a moment before it can hurt him
        sta     A_T,u
        lda     #SC_400
        jsr     addsc
        lda     #FX_KICK
        jmp     sfx

; ashellhit: a moving shell U against every other enemy
ashellhit ldx   #ACTS
ssh1     cmpx    <acur
        beq     ssh3
        lda     A_K,x
        cmpa    #K_WALK
        beq     ssh2
        cmpa    #K_KOOPA
        bne     ssh3
ssh2     ldd     A_X,x           ; within a block either way?
        subd    A_X,u
        addd    #12
        cmpd    #24
        bhi     ssh3
        ldd     A_Y,x
        subd    A_Y,u
        addd    #12
        cmpd    #24
        bhi     ssh3
        lda     #K_FLIP         ; knocked out
        sta     A_K,x
        ldd     #-$0200
        std     A_VY,x
        ldd     A_VX,u
        std     A_VX,x
        lda     #SC_100
        pshs    x,u
        jsr     addsc
        lda     #FX_KICK
        jsr     sfx
        puls    x,u
ssh3     leax    ASIZE,x
        cmpx    #ACTS+NACT*ASIZE
        blo     ssh1
        rts

; --- the hero's head into a block ---------------------------------------
; hbump: the block at (cx, cy) was hit from below; A its flags
hbump   sta     <tmp2
        ldd     <cx
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        stb     <sc_c
        ldd     <cy
        lsrb
        lsrb
        lsrb
        lsrb
        stb     <sc_r
        lda     <tmp2
        bita    #F_QUEST
        bne     hbq
        bita    #F_BRICK
        bne     hbb
        lda     #FX_BUMP        ; ground, a used block: a thud
        jmp     sfx
hbb     tst     <hbig
        bne     hbbreak
        jsr     curtile         ; small: the brick bounces, and stays
        lbra    hbbounce
hbbreak clra                    ; big: it breaks
        jsr     setcell
        jsr     kill_on         ; (what stood on it goes too)
        lda     #SC_50
        jsr     addsc
        lda     #FX_BREAK
        jsr     sfx
        ldx     #PIECES
        lda     #4
        sta     <tmp
hbp1    lda     #K_PIECE
        pshs    x
        jsr     anew
        puls    x
        bcs     hbp9
        ldb     <sc_c
        lda     #16
        mul
        addd    ,x
        std     A_X,u
        ldb     <sc_r
        lda     #16
        mul
        addd    2,x
        std     A_Y,u
        ldd     4,x
        std     A_VX,u
        ldd     6,x
        std     A_VY,u
hbp9    leax    8,x
        dec     <tmp
        bne     hbp1
        rts
PIECES  fdb     0,8,-$0100,-$0500
        fdb     8,8,$0100,-$0500
        fdb     0,16,-$0100,-$0300
        fdb     8,16,$0100,-$0300
hbq     ; a question block: what is in it, out of the top
        lda     <tmp2
        bita    #F_MUSH
        bne     hbqm
        jsr     coinpop
        lda     <tmp2
        bita    #F_MULTI
        beq     hbq2
        dec     <multi          ; ten coins in all, then used
        bne     hbq3
        lda     #10
        sta     <multi
hbq2    lda     #1              ; a used block
        bra     hbbounce
hbq3    jsr     curtile
        bra     hbbounce
hbqm    lda     #K_MUSH
        jsr     anew
        bcs     hbq2
        ldb     <sc_c
        lda     #16
        mul
        std     A_X,u
        ldb     <sc_r
        incb
        lda     #16
        mul
        std     A_Y,u           ; its feet at the block's bottom, rising
        lda     #FX_SPROUT
        jsr     sfx
        bra     hbq2
; hbbounce: the block bounces as a sprite, then becomes block A
hbbounce pshs   a
        jsr     kill_on
        lda     #K_BUMP
        jsr     anew
        puls    a
        bcs     hbb9
        sta     A_S,u
        lda     <sc_c
        sta     A_C,u
        lda     <sc_r
        sta     A_R,u
        ldb     <sc_c
        lda     #16
        mul
        std     A_X,u
        ldb     <sc_r
        incb
        lda     #16
        mul
        std     A_Y,u
        lda     <sc_r           ; what it looks like while it bounces
        ldb     <sc_c
        jsr     tileof
        ldb     #0              ; picture: a brick, else the used block
        ldx     #FLAGS
        lda     a,x
        bita    #F_BRICK|F_MULTI
        bne     hbb1
        incb
hbb1    stb     A_P,u
        clra                    ; sky under it while it is up
        jsr     setcell
        lda     #FX_BUMP
        jmp     sfx
hbb9    rts

; curtile: A = the block at (sc_c, sc_r)
curtile lda     <sc_r
        ldb     <sc_c
; tileof: A = the block at column B, row A
tileof  pshs    a
        lda     #16
        mul
        addb    ,s+
        adca    #0
        addd    #MAP
        tfr     d,x
        lda     ,x
        rts

; coinpop: a coin up out of block (sc_c, sc_r)
coinpop lda     #K_COIN
        jsr     anew
        bcs     cp9
        ldb     <sc_c
        lda     #16
        mul
        std     A_X,u
        ldb     <sc_r
        lda     #16
        mul
        std     A_Y,u
        ldd     #-$0600
        std     A_VY,u
cp9     jsr     addcoin
        lda     #SC_200
        jmp     addsc

; kill_on: a walker standing on block (sc_c, sc_r) is knocked out
kill_on ldx     #ACTS
ko1     lda     A_K,x
        cmpa    #K_WALK
        beq     ko2
        cmpa    #K_KOOPA
        beq     ko2
        cmpa    #K_SHELL
        bne     ko3
ko2     ldb     <sc_r           ; its feet at the block's top?
        lda     #16
        mul
        cmpd    A_Y,x
        bne     ko3
        ldd     A_X,x
        addd    #8
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        cmpb    <sc_c
        bne     ko3
        lda     #K_FLIP
        sta     A_K,x
        ldd     #-$0300
        std     A_VY,x
        lda     #SC_100
        pshs    x
        jsr     addsc
        puls    x
ko3     leax    ASIZE,x
        cmpx    #ACTS+NACT*ASIZE
        blo     ko1
        rts

; --- 1-3's lifts, 1-4's firebars and the Lava King ------------------------------
; Scratch, in play (these are the level load's): a box for hovl, and a
; firebar's fireball and its step, in 1/8 pixels.
BX      equ     spd             ; its left and top, pixels (2 each)
BY      equ     spm
BW      equ     spd+2           ; its width and height
BH      equ     spm+2
FX      equ     mleft
FY      equ     mend
FDX     equ     mend0
FDY     equ     mn2

; hovl: does the hero's box meet the box BX, BY (its top left), BW x BH?
; Carry set: yes
hovl    jsr     hpos
        ldd     <BX             ; the box's right past his left (+3)?
        addb    <BW
        adca    #0
        subd    <hpx
        subd    #3
        ble     hov9
        ldd     <hpx            ; his right (+12) past its left?
        addd    #12
        subd    <BX
        ble     hov9
        ldd     <BY             ; its bottom below his top?
        addb    <BH
        adca    #0
        cmpd    <htop
        ble     hov9
        ldd     <hfeet          ; his feet below its top?
        cmpd    <BY
        ble     hov9
        orcc    #1
        rts
hov9    andcc   #$FE
        rts

; ulift: a lift, 48 pixels across, its top 8 lines over A_Y: up and down
; 48 pixels each way at a pixel every other frame (K_LIFTV), or across 112
; each way at a pixel a frame (K_LIFTH).  The hero standing on it (hlift)
; is carried with it.
LIFTVN  equ     96
LIFTHN  equ     112
ulift   inc     A_T,u
        ldd     #0
        std     <tmp            ; dy
        std     <tmp2           ; dx
        lda     A_K,u
        cmpa    #K_LIFTH
        beq     ul5
        lda     A_T,u           ; up and down
        cmpa    #LIFTVN
        blo     ul1
        clr     A_T,u
        com     A_S,u
ul1     lda     A_T,u
        bita    #1
        beq     ul9
        ldd     #1
        tst     A_S,u
        beq     ul2
        ldd     #-1
ul2     std     <tmp
        addd    A_Y,u
        std     A_Y,u
        bra     ul7
ul5     lda     A_T,u           ; across
        cmpa    #LIFTHN
        blo     ul6
        clr     A_T,u
        com     A_S,u
ul6     ldd     #1
        tst     A_S,u
        beq     ul6a
        ldd     #-1
ul6a    std     <tmp2
        addd    A_X,u
        std     A_X,u
ul7     cmpu    <hlift          ; him on it: carried the same way (whole
        bne     ul9             ;   pixels added to his 1/4096 places)
        tst     <hgnd
        beq     ul9
        ldd     <tmp2
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        addd    <hx
        std     <hx
        ldd     <tmp
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        addd    <hy
        std     <hy
ul9     jmp     afchk

; hland: is he, falling, on a lift's top?  Carry set: yes (his feet on it,
; hlift it)
hland   ldx     #ACTS
hl1     lda     A_K,x
        cmpa    #K_LIFTV
        beq     hl2
        cmpa    #K_LIFTH
        bne     hl8
hl2     ldd     <hpx            ; across: his feet (4 .. 11) over its 48
        addd    #11
        subd    A_X,x
        bmi     hl8
        ldd     A_X,x
        addd    #48
        subd    <hpx
        subd    #4
        ble     hl8
        ldd     <hfeet          ; down: his feet at its top, or just below
        subd    A_Y,x
        addd    #8
        bmi     hl8
        cmpd    #7
        bgt     hl8
        ldd     A_Y,x
        subd    #8
        std     <hfeet
        jsr     sety
        ldd     #0
        std     <hvy
        lda     #1
        sta     <hgnd
        clr     <hjumped
        stx     <hlift
        orcc    #1
        rts
hl8     leax    ASIZE,x
        cmpx    #ACTS+NACT*ASIZE
        blo     hl1
        andcc   #$FE
        rts

; ufbar: a firebar: six fireballs out from the middle of its block (A_X, A_Y
; its top left), 8 pixels apart, turning a step and two steps by turns (all
; the way round in under three seconds).  Any of them touched hurts him.
ufbar   inc     A_S,u
        lda     A_S,u
        anda    #1
        inca
        adda    A_T,u
        sta     A_T,u
        jsr     hpos            ; him within reach of its middle (56)?  Else
        ldd     A_X,u           ;   no ball can touch him
        addd    #8
        subd    <hpx
        subd    #8
        bpl     uf0
        coma
        comb
        addd    #1
uf0     cmpd    #56
        bgt     uf3
        ldd     A_Y,u
        addd    #8
        subd    <hfeet
        bpl     uf0a
        coma
        comb
        addd    #1
uf0a    cmpd    #72
        bgt     uf3
        jsr     fbset
        lda     #6
        sta     <mpi
uf1     jsr     fball           ; this ball's box
        jsr     hovl
        bcc     uf2
        jsr     hhurt
        bra     uf3
uf2     jsr     fbnext
        dec     <mpi
        bne     uf1
uf3     ldd     <camx           ; (its balls reach 40 pixels: left behind
        subd    #96             ;   only well off the screen)
        cmpd    A_X,u
        lbgt    afree
        rts

; fbset: the first ball (the block's middle) and the step out, 1/8 pixels
fbset   ldd     A_X,u
        addd    #8
        aslb
        rola
        aslb
        rola
        aslb
        rola
        std     <FX
        ldd     A_Y,u           ; (A_Y is the top of its block: the list
        addd    #8              ;   names the row over it)
        aslb
        rola
        aslb
        rola
        aslb
        rola
        std     <FY
        ldx     #COS8
        ldb     A_T,u
        abx
        ldb     ,x
        sex
        std     <FDX
        ldx     #SIN8
        ldb     A_T,u
        abx
        ldb     ,x
        sex
        std     <FDY
        rts
; fball: this ball's 8 x 8 box (BX ..); fbnext: on to the next ball
fball   ldd     <FX
        asra
        rorb
        asra
        rorb
        asra
        rorb
        subd    #4
        std     <BX
        ldd     <FY
        asra
        rorb
        asra
        rorb
        asra
        rorb
        subd    #4
        std     <BY
        lda     #8
        sta     <BW
        sta     <BH
        rts
fbnext  ldd     <FX
        addd    <FDX
        std     <FX
        ldd     <FY
        addd    <FDY
        std     <FY
        rts

; uking: the Lava King: to and fro on his bridge (32 pixels left of where he
; started to 16 right), a jump every few seconds, fire now and then; his
; 32 x 32 hurts.  Off the bridge (it goes, at the axe), he falls.
uking   tst     A_R,u           ; (where he started, the first time)
        bne     uk0
        inc     A_R,u
        ldd     A_X,u
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        stb     A_C,u
uk0     inc     A_T,u
        jsr     amovex
        ldb     A_C,u
        lda     #16
        mul
        std     <tmp
        subd    #32
        cmpd    A_X,u
        blt     uk1
        ldd     #V_WALK
        std     A_VX,u
uk1     ldd     <tmp
        addd    #16
        cmpd    A_X,u
        bgt     uk2
        ldd     #-V_WALK
        std     A_VX,u
uk2     lda     A_T,u           ; a jump, every 256 frames
        bne     uk3
        ldd     A_VY,u
        bne     uk3
        ldd     #-$0300
        std     A_VY,u
uk3     lda     A_T,u           ; fire, half way between
        cmpa    #128
        bne     uk4
        pshs    u
        lda     #K_FLAME
        jsr     anew
        tfr     u,x
        puls    u
        bcs     uk4
        ldd     A_X,u
        subd    #12
        std     A_X,x
        ldd     A_Y,u
        subd    #18
        std     A_Y,x
        ldd     #-$0180
        std     A_VX,x
uk4     jsr     afall           ; down, and on the bridge if it is there
        tst     A_VY,u
        bmi     uk5
        ldd     A_X,u
        addd    #16
        std     <cx
        ldd     A_Y,u
        std     <cy
        jsr     cellat
        bita    #F_SOLID
        beq     uk5
        ldd     A_Y,u
        andb    #$F0
        std     A_Y,u
        clr     A_YF,u
        ldd     #0
        std     A_VY,u
uk5     ldd     A_X,u           ; his 32 x 32
        std     <BX
        ldd     A_Y,u
        subd    #32
        std     <BY
        lda     #32
        sta     <BW
        sta     <BH
        jsr     hovl
        bcc     uk6
        jsr     hhurt
uk6     jmp     afchk

; uflame: the King's breath: left at 1.5 pixels a frame; touched, it hurts
uflame  jsr     amovex
        ldd     A_X,u
        std     <BX
        ldd     A_Y,u
        subd    #8
        std     <BY
        lda     #16
        sta     <BW
        lda     #8
        sta     <BH
        jsr     hovl
        bcc     ufl9
        jsr     hhurt
ufl9    jmp     afchk

; adraw2: the many-piece kinds (A in A_K)
adraw2  cmpa    #K_FBAR
        beq     adfb
        cmpa    #K_KING
        lbeq    adkg
        cmpa    #K_FLAME
        lbeq    adfl
        ; a lift: three pieces
        ldd     #SP_LIFT&$FFFF
        std     <sp_a+1
        lda     #SP_LIFT>>16
        sta     <sp_a
        lda     #8
        sta     <sp_h
        ldd     A_X,u
        std     <FX
        ldd     A_Y,u
        addd    #16-8
        std     <FY
        lda     #3
        sta     <mpi
al1     ldd     <FX
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        ldd     <FY
        std     <sp_y
        jsr     drawspr
        ldd     <FX
        addd    #16
        std     <FX
        dec     <mpi
        bne     al1
        rts
adfb    ldu     <acur           ; a firebar: its six balls
        jsr     fbset
        lda     #6
        sta     <mpi
afb1    jsr     fball
        ldd     <BX             ; (its picture's drawn columns are 4 in)
        subd    #4
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        ldd     <BY
        addd    #16
        std     <sp_y
        jsr     drawball
        jsr     fbnext
        dec     <mpi
        bne     afb1
        rts
; drawball: a fireball (8 x 8) at sp_x, sp_y: wholly on the screen, its own
; quick way (its four positions from a table, eight rows straight); at an
; edge, drawspr's.
drawball ldd    <sp_x
        bmi     dbl8
        cmpd    #4*29
        bhi     dbl8
        ldd     <sp_y
        cmpd    #16
        blt     dbl8
        cmpd    #192-8
        bgt     dbl8
        lda     #8              ; (sprdirty wants these)
        sta     <sp_n
        ldd     <sp_x
        andb    #3
        stb     <sp_s
        ldd     <sp_x
        lsra
        rorb
        lsra
        rorb
        stb     <sp_xb
        jsr     sprdirty
        ldb     <sp_s           ; the port at this position's 48 bytes
        lda     #3
        mul
        ldx     #FIRES
        abx
        lda     ,x
        sta     XM0
        ldd     1,x
        std     XM1
        ldd     <sp_y           ; the screen: the page + line * 32 + byte
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        addd    <bpage
        addb    <sp_xb
        adca    #0
        tfr     d,y
        ldu     #XMD
        ldb     #8
dbl1    lda     ,y
        anda    ,u
        ora     ,u
        sta     ,y
        lda     1,y
        anda    ,u
        ora     ,u
        sta     1,y
        lda     2,y
        anda    ,u
        ora     ,u
        sta     2,y
        leay    32,y
        decb
        bne     dbl1
        rts
dbl8    ldd     #SP_FIRE&$FFFF
        std     <sp_a+1
        lda     #SP_FIRE>>16
        sta     <sp_a
        lda     #8
        sta     <sp_h
        jmp     drawspr
FIRES   fcb     SP_FIRE>>16
        fdb     SP_FIRE&$FFFF
        fcb     (SP_FIRE+48)>>16
        fdb     (SP_FIRE+48)&$FFFF
        fcb     (SP_FIRE+96)>>16
        fdb     (SP_FIRE+96)&$FFFF
        fcb     (SP_FIRE+144)>>16
        fdb     (SP_FIRE+144)&$FFFF

adkg    ldx     #SP_KING1A     ; the King: two halves, two steps
        ldy     #SP_KING1B
        lda     A_T,u
        anda    #16
        beq     akg1
        ldx     #SP_KING2A
        ldy     #SP_KING2B
akg1    stx     <sp_a+1
        lda     #SP_KING1A>>16
        sta     <sp_a
        sty     <FDX            ; (the right half, for after)
        lda     #32
        sta     <sp_h
        ldd     A_X,u
        std     <FX
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        ldd     A_Y,u
        subd    #32-16
        std     <FY
        std     <sp_y
        jsr     drawspr
        ldd     <FDX
        std     <sp_a+1
        lda     #SP_KING1B>>16
        sta     <sp_a
        lda     #32
        sta     <sp_h
        ldd     <FX
        addd    #16
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        ldd     <FY
        std     <sp_y
        jmp     drawspr
adfl    ldd     #SP_FLAME&$FFFF ; his breath
        std     <sp_a+1
        lda     #SP_FLAME>>16
        sta     <sp_a
        lda     #8
        sta     <sp_h
        ldd     A_X,u
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        ldd     A_Y,u
        subd    #8-16
        std     <sp_y
        jmp     drawspr

; --- drawing them -----------------------------------------------------------
adraw   ldu     #ACTS
ad1     lda     A_K,u
        beq     ad2
        stu     <acur
        jsr     mix
        ldu     <acur
        jsr     adraw1
        ldu     <acur
ad2     leau    ASIZE,u
        cmpu    #ACTS+NACT*ASIZE
        blo     ad1
        rts

; adraw1: actor U: its picture (an entry of APICS: address, rows) at its place
adraw1  lda     A_K,u
        cmpa    #K_LIFTV        ; (lifts, firebars, the King: more than one
        lbhs    adraw2          ;   picture)
        ldx     #APICK-1
        ldb     a,x             ; its first picture
        cmpa    #K_WALK
        bne     ap1
        lda     A_T,u           ; walkers: two steps, eight frames each
        anda    #8
        beq     ap9
        incb
        bra     ap9
ap1     cmpa    #K_KOOPA
        bne     ap2
        lda     A_T,u
        anda    #8
        beq     ap1a
        incb
ap1a    tst     A_VX,u          ; going right: the right-facing pair
        bmi     ap9
        addb    #2
        bra     ap9
ap2     cmpa    #K_COIN
        bne     ap3
        lda     A_T,u           ; a coin turns
        lsra
        lsra
        anda    #3
        cmpa    #3
        bne     ap2a
        lda     #1
ap2a    pshs    a
        addb    ,s+
        bra     ap9
ap3     cmpa    #K_BUMP
        bne     ap9
        addb    A_P,u
ap9     lda     #4              ; an entry: 3 bytes of address, its rows
        mul
        ldx     #APICS
        abx
        ldd     ,x
        std     <sp_a
        lda     2,x
        sta     <sp_a+2
        lda     3,x
        sta     <sp_h
        ldd     A_X,u
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        lda     A_K,u           ; its top: its feet less its height,
        cmpa    #K_BUMP         ;   on the screen 16 lines down
        bne     ap10
        ldb     A_T,u           ; a bump: up to 6 lines up, and back
        ldx     #BUMPY
        ldb     b,x
        clra
        std     <tmp
        ldd     A_Y,u
        subd    <tmp
        bra     ap11
ap10    ldd     A_Y,u
        subb    <sp_h
        sbca    #0
        addd    #16
ap11    std     <sp_y
        jmp     drawspr
BUMPY   fcb     2,4,6,6,5,4,3,2,1,0,0

; each kind's first picture in APICS
APICK   fcb     0,2,7,9,10,13,14,16,0
APICS   fcb     SP_GOOMBA1>>16
        fdb     SP_GOOMBA1&$FFFF
        fcb     16
        fcb     SP_GOOMBA2>>16
        fdb     SP_GOOMBA2&$FFFF
        fcb     16
        fcb     SP_KOOPA1_L>>16          ; 2: the shelled one, going left
        fdb     SP_KOOPA1_L&$FFFF
        fcb     24
        fcb     SP_KOOPA2_L>>16
        fdb     SP_KOOPA2_L&$FFFF
        fcb     24
        fcb     SP_KOOPA1>>16            ; 4: going right
        fdb     SP_KOOPA1&$FFFF
        fcb     24
        fcb     SP_KOOPA2>>16
        fdb     SP_KOOPA2&$FFFF
        fcb     24
        fcb     0                        ; (6 unused)
        fdb     0
        fcb     16
        fcb     SP_SHELL>>16             ; 7
        fdb     SP_SHELL&$FFFF
        fcb     16
        fcb     SP_SHELL>>16
        fdb     SP_SHELL&$FFFF
        fcb     16
        fcb     SP_MUSHROOM>>16          ; 9
        fdb     SP_MUSHROOM&$FFFF
        fcb     16
        fcb     SP_COIN1>>16             ; 10
        fdb     SP_COIN1&$FFFF
        fcb     16
        fcb     SP_COIN2>>16
        fdb     SP_COIN2&$FFFF
        fcb     16
        fcb     SP_COIN3>>16
        fdb     SP_COIN3&$FFFF
        fcb     16
        fcb     SP_PIECE>>16             ; 13
        fdb     SP_PIECE&$FFFF
        fcb     16
        fcb     SP_BUMP_BRICK>>16        ; 14
        fdb     SP_BUMP_BRICK&$FFFF
        fcb     16
        fcb     SP_BUMP_QUESTION>>16
        fdb     SP_BUMP_QUESTION&$FFFF
        fcb     16
        fcb     SP_GOOMBA_FLAT>>16       ; 16
        fdb     SP_GOOMBA_FLAT&$FFFF
        fcb     16
