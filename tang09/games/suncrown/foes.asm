; ===========================================================================
; foes.asm -- the actors: the foes and how each moves, their shots, the
; hero's beam, arrows, boomerang and bombs, the things to pick up, the
; people in the caves; and each drawn
;
; The foes move as the original's do: from tile to tile, choosing a way at
; each (now and then toward the hero), never off the screen's floor; the
; octoroks spit rocks, the moblins shoot arrows, the goriyas throw their
; boomerangs, the ropes charge when the hero is in line, the tektites hop,
; the keese flit, the gels creep and stop.  The great foes have their own:
; the dragon breathes three fireballs, the spider's eye opens and only then
; can it be hurt, the wyrm roams, the Shadow King leaps about his hall.
; ===========================================================================
A_DX    equ     8               ; a shot's, a weapon's: its speed across (8.8)
A_DY    equ     13              ;   and down


; ---------------------------------------------------------------------------
; acts: a step of every actor
acts    ldy     #ACTS
ac1     lda     A_T,y
        beq     ac2
        asla
        ldx     #ATAB-2
        pshs    y
        jsr     [a,x]
        puls    y
ac2     leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     ac1
        rts
ATAB    fdb     f_foe,f_shot,f_beam,f_arrow,f_rang,f_bomb,f_blast,f_thing,f_puff,f_npc

; dacts: every actor drawn
dacts   ldy     #ACTS
dc1     lda     A_T,y
        beq     dc2
        asla
        ldx     #DTAB-2
        pshs    y
        jsr     [a,x]
        puls    y
dc2     leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     dc1
        rts
DTAB    fdb     d_foe,d_shot,d_beam,d_arrow,d_rang,d_bomb,d_blast,d_thing,d_puff,d_npc

; clracts: no actors
clracts ldx     #ACTS
ca1     clr     ,x+
        cmpx    #ACTS+NACT*AC_SIZE
        bne     ca1
        clr     <nfoes
        clr     <kingt
        rts

; newact: a free actor, cleared, in Y (carry clear); carry set if none
newact  ldy     #ACTS
na1     lda     A_T,y
        beq     na2
        leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     na1
        orcc    #1
        rts
na2     ldb     #AC_SIZE
na3     decb
        clr     b,y
        bne     na3
        andcc   #$FE
        rts

; findact: carry clear and Y the first actor of type A; carry set if none
findact ldy     #ACTS
fa1     cmpa    A_T,y
        beq     fa2
        leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     fa1
        orcc    #1
        rts
fa2     andcc   #$FE
        rts

; rnd: a random byte in A (B too)
rnd     ldd     <seed
        lsra
        rorb
        bcc     rnd1
        eora    #$B4
rnd1    std     <seed
        tfr     b,a
        rts

; ---------------------------------------------------------------------------
; near: carry set if actor Y's middle is within tolx across and toly down of
; (A, B) (a great foe's further by its size)
near    sta     <nx
        stb     <ny
        lda     <tolx
        sta     <ntx
        lda     <toly
        sta     <nty
        lda     A_X,y
        ldb     A_Y,y
        adda    #4
        addb    #7
        jsr     isbig
        bcc     ne1
        adda    #4
        addb    #7
        pshs    a
        lda     <ntx
        adda    #4
        sta     <ntx
        lda     <nty
        adda    #7
        sta     <nty
        puls    a
ne1     cmpa    <nx             ; |dx|
        bhs     ne2
        nega
        adda    <nx
        bra     ne3
ne2     suba    <nx
ne3     cmpa    <ntx
        bhs     ne8
        cmpb    <ny             ; |dy|
        bhs     ne4
        negb
        addb    <ny
        bra     ne5
ne4     subb    <ny
ne5     cmpb    <nty
        bhs     ne8
        orcc    #1
        rts
ne8     andcc   #$FE
        rts
; isbig: carry set if actor Y is a great foe
isbig   pshs    a
        lda     A_T,y
        cmpa    #AT_FOE
        bne     ib8
        lda     A_K,y
        cmpa    #FT_DRAGON
        blo     ib8
        orcc    #1
        puls    a,pc
ib8     andcc   #$FE
        puls    a,pc

; nearhero: near, about the hero's middle
nearhero lda    <lx
        adda    #4
        ldb     <ly
        addb    #7
        bra     near

; toward: in A the way (0 down 1 up 2 left 3 right) from actor Y toward the
; hero, by the longer of the two (a pixel across as two lines)
toward  lda     <lx
        suba    A_X,y
        sta     <tdx
        bpl     tw1
        nega
tw1     asla
        sta     <tdx+1          ; |dx| x 2
        lda     <ly
        suba    A_Y,y
        sta     <tdy
        bpl     tw2
        nega
tw2     cmpa    <tdx+1
        bhs     tw4
        lda     #3              ; across
        tst     <tdx
        bpl     tw3
        deca
tw3     rts
tw4     clra                    ; down
        tst     <tdy
        bpl     tw5
        inca
tw5     rts

; ---------------------------------------------------------------------------
; the foes
f_foe   lda     A_ST,y          ; coming (a puff of smoke): harmless
        cmpa    #$FF
        bne     fo1
        dec     A_TM,y
        bne     fo9
        clr     A_ST,y
        clr     A_TM,y
fo9     rts
fo1     tst     A_HIT,y
        beq     fo2
        dec     A_HIT,y
fo2     ldx     #FDEF           ; its kind's facts
        lda     A_K,y
        deca
        asla
        asla
        asla
        leax    a,x
        stx     <fdef
        jsr     touchhero
        tst     A_W,y           ; stunned (the boomerang): still
        beq     fo3
        dec     A_W,y
        rts
fo3     ldx     <fdef
        lda     3,x
        asla
        ldx     #AITAB
        jmp     [a,x]
AITAB   fdb     ai_walk,ai_tek,ai_bat,ai_walk,ai_dragon,ai_spider,ai_wyrm,ai_king

; touchhero: the hero hurt if the foe touches him, pushed away from it
touchhero lda   #6
        sta     <tolx
        lda     #11
        sta     <toly
        jsr     nearhero
        bcc     th9
        jsr     toward
        tfr     a,b
        ldx     <fdef
        lda     5,x
        jmp     hurt
th9     rts

; FDEF: each kind (FT_, from 1): its picture, its life, its steps to a
; tile, how it moves (AITAB), its shot (1 a rock, 2 an arrow, 3 fire, 4 a
; boomerang), the hearts its touch takes (halves), its ways (1 charges
; when the hero is in line, 2 stops between tiles), and 0
FDEF    fcb     FR_OCTO0,1,30,0,1,1,0,0         ; octorok
        fcb     FR_OCTO0,2,22,0,1,1,0,0         ; blue octorok
        fcb     FR_MOB0,2,30,0,2,1,0,0          ; moblin
        fcb     FR_TEK0,1,0,1,0,1,0,0           ; tektite
        fcb     FR_KEESE0,1,0,2,0,1,0,0         ; keese
        fcb     FR_GEL0,1,14,3,0,1,2,0          ; gel
        fcb     FR_STAL0,2,26,0,0,1,0,0         ; stalfos
        fcb     FR_GOR0,3,26,0,4,1,0,0          ; goriya
        fcb     FR_ROPE0,1,30,0,0,1,1,0         ; rope
        fcb     FR_DRAGON_0,6,0,4,3,2,0,0       ; the dragon
        fcb     FR_SPIDER_0,5,0,5,3,2,0,0       ; the spider
        fcb     FR_WYRM_0,8,0,6,0,2,0,0         ; the wyrm
        fcb     FR_KING_0,12,0,7,3,4,0,0        ; the Shadow King

; --- the walkers: a tile at a time
ai_walk lda     A_ST,y          ; stopped (a shot, a gel's rest)
        beq     aw0
        dec     A_TM,y
        bne     aw9
        clr     A_ST,y
aw9     rts
aw0     lda     A_TM,y
        bne     awmove
        jsr     snap            ; at a tile: shoot now and then, or go on
        ldx     <fdef
        lda     4,x
        beq     aw1
        jsr     rnd
        anda    #7
        bne     aw1
        jsr     fshoot
        lda     #1
        sta     A_ST,y
        lda     #20
        sta     A_TM,y
        rts
aw1     jmp     choose
awmove  jsr     movestep
        dec     A_TM,y
        bne     aw9
        ldx     <fdef           ; a gel rests at each tile
        lda     6,x
        bita    #2
        beq     aw9
        lda     #1
        sta     A_ST,y
        jsr     rnd
        anda    #31
        adda    #8
        sta     A_TM,y
        rts

; choose: a way for a walker at a tile: toward the hero a quarter of the
; time, else most often on as it was; the first of the four from there
; that is free.  A rope that has the hero in line charges.
choose  jsr     rnd
        cmpa    #64
        bhs     ch1
        jsr     toward
        bra     ch3
ch1     cmpa    #176
        bhs     ch2
        lda     A_D,y
        bra     ch3
ch2     anda    #3
ch3     sta     <kk
        lda     #4
        sta     <kk2
ch4     lda     <kk
        jsr     free
        bcc     ch5
        lda     <kk
        inca
        anda    #3
        sta     <kk
        dec     <kk2
        bne     ch4
        lda     #1              ; nowhere: wait
        sta     A_ST,y
        lda     #16
        sta     A_TM,y
        rts
ch5     lda     <kk
        sta     A_D,y
        ldx     <fdef
        lda     2,x
        ldb     6,x
        bitb    #1
        beq     ch6
        jsr     inline          ; a rope: the hero in line, that way?
        bcc     ch6x
        lda     #10             ;   (its charge)
        bra     ch6
ch6x    ldx     <fdef
        lda     2,x
ch6     sta     A_V,y
        sta     A_TM,y
        rts

; inline: carry set if the hero is in line the way kk from actor Y
inline  lda     <kk
        cmpa    #2
        bhs     il2
        lda     <lx             ; up or down: his column
        suba    A_X,y
        adda    #4
        cmpa    #8
        bhs     il8
        lda     <ly
        cmpa    A_Y,y
        bhi     il1             ; below
        lda     <kk
        cmpa    #1
        beq     il9
        bra     il8
il1     tst     <kk
        beq     il9
        bra     il8
il2     lda     <ly             ; across: his row
        suba    A_Y,y
        adda    #7
        cmpa    #14
        bhs     il8
        lda     <lx
        cmpa    A_X,y
        bhi     il3             ; to the right
        lda     <kk
        cmpa    #2
        beq     il9
        bra     il8
il3     lda     <kk
        cmpa    #3
        beq     il9
il8     andcc   #$FE
        rts
il9     orcc    #1
        rts

; free: carry clear if the tile the way A from actor Y is floor (and on
; the screen's floor: never out of its doors or off its edge)
free    asla
        ldx     #NEXTT
        leax    a,x
        lda     A_X,y
        adda    #4
        adda    ,x
        ldb     A_Y,y
        addb    #7
        addb    1,x
        ldx     #FBOUND         ; the floor: the land's, or a room's
        tst     <area
        beq     fr1
        leax    4,x
fr1     cmpa    ,x
        blo     fr8
        cmpa    1,x
        bhi     fr8
        cmpb    2,x
        blo     fr8
        cmpb    3,x
        bhi     fr8
        jsr     tileat
        bitb    #TS_SOLID|TS_WATER|TS_ENTER
        bne     fr8
        andcc   #$FE
        rts
fr8     orcc    #1
        rts
NEXTT   fcb     0,14,0,-14,-8,0,8,0
FBOUND  fcb     12,115,PTOP+21,PTOP+147         ; the land: a tile in from each edge
        fcb     20,107,PTOP+35,PTOP+119         ; a room: inside its walls

; snap: actor Y on its tile exactly
snap    lda     A_X,y
        adda    #4
        anda    #$F8
        sta     A_X,y
        clr     A_X+1,y
        ldb     A_Y,y
        subb    #PTOP-7
        ldx     #DIV14
        abx
        ldb     ,x
        ldx     #ROWY
        lda     b,x
        sta     A_Y,y
        clr     A_Y+1,y
        rts

; movestep: actor Y a step the way it faces, at its speed (A_V: steps a tile)
movestep ldb    A_V,y
        lda     #4
        mul
        ldx     #SPDT
        abx
        lda     A_D,y
        cmpa    #1
        bhi     mv3
        beq     mv1
        ldd     2,x             ; down
        bra     mv2
mv1     ldd     #0              ; up
        subd    2,x
mv2     addd    A_Y,y
        std     A_Y,y
        rts
mv3     cmpa    #3
        beq     mv4
        ldd     #0              ; left
        subd    ,x
        bra     mv5
mv4     ldd     ,x              ; right
mv5     addd    A_X,y
        std     A_X,y
        rts

; --- the tektite: sits, then hops in an arc
ai_tek  lda     A_ST,y
        bne     tk2
        lda     #FR_TEK0
        sta     A_SP,y
        dec     A_TM,y
        bpl     tk9
        inc     A_ST,y          ; a hop: across a pixel a step, either way,
        lda     #24             ;   and down or up a little
        sta     A_TM,y
        jsr     rnd
        ldx     #$0080
        tsta
        bpl     tk1
        ldx     #-$0080
tk1     stx     A_P,y
        anda    #3
        suba    #1
        cmpa    #2
        bne     tk1a
        clra
tk1a    sta     A_V,y           ;   (-1, 0 or 1 lines a step)
tk9     rts
tk2     lda     #FR_TEK1
        sta     A_SP,y
        ldd     A_X,y
        addd    A_P,y
        cmpa    #8
        blo     tk3
        cmpa    #112
        bls     tk4
tk3     ldd     #0              ; at the side: back the other way
        subd    A_P,y
        std     A_P,y
        bra     tk5
tk4     std     A_X,y
tk5     lda     #24             ; the arc: its rise and fall
        suba    A_TM,y
        ldx     #ARCV
        lda     a,x
        adda    A_V,y
        adda    A_Y,y
        cmpa    #PTOP+14
        blo     tk6
        cmpa    #PTOP+126
        bhi     tk6
        sta     A_Y,y
        bra     tk7
tk6     neg     A_V,y
tk7     dec     A_TM,y
        bne     tk9
        clr     A_ST,y
        jsr     rnd
        anda    #31
        adda    #12
        sta     A_TM,y
        rts
ARCV    fcb     -3,-3,-3,-2,-2,-2,-1,-1,-1,-1,0,0,0,0,1,1,1,1,2,2,2,3,3,3

; --- the keese: flits in eight ways, now and then rests
ai_bat  lda     A_ST,y
        beq     ba0
        dec     A_TM,y
        bne     ba9
        clr     A_ST,y
ba9     rts
ba0     dec     A_TM,y
        bpl     ba2
ba1     jsr     rnd             ; a new way
        tfr     a,b
        andb    #7
        stb     A_D,y
        anda    #$70
        cmpa    #$10
        bne     ba1a
        inc     A_ST,y          ; (or a rest)
        lda     #30
        sta     A_TM,y
        rts
ba1a    lsra
        lsra
        adda    #12
        sta     A_TM,y
ba2     lda     A_D,y
        ldb     #4
        mul
        ldx     #BATV
        abx
        ldu     #FLYB           ; (inside the room's walls, or the land's edge)
        tst     <area
        beq     ba2a
        leau    4,u
ba2a    ldd     A_X,y
        addd    ,x
        cmpa    ,u
        blo     ba3
        cmpa    1,u
        bhi     ba3
        std     <tmp
        ldd     A_Y,y
        addd    2,x
        cmpa    2,u
        blo     ba3
        cmpa    3,u
        bhi     ba3
        std     A_Y,y
        ldd     <tmp
        std     A_X,y
        rts
ba3     clr     A_TM,y          ; at the side: another way next step
        rts
FLYB    fcb     4,116,PTOP+4,PTOP+136,16,104,PTOP+28,PTOP+112
BATV    fdb     $0058,$009C,-$0058,$009C,$0058,-$009C,-$0058,-$009C
        fdb     $0070,0,-$0070,0,0,$00C4,0,-$00C4

; --- the dragon: up and down a little at the right, its mouth open to breathe
ai_dragon ldd   A_Y,y
        tst     A_Q,y
        bne     dra1
        subd    #$0060
        cmpa    #PTOP+42
        bhi     dra2
        inc     A_Q,y
        bra     dra2
dra1     addd    #$0060
        cmpa    #PTOP+84
        blo     dra2
        clr     A_Q,y
dra2     std     A_Y,y
        lda     #FR_DRAGON_0
        ldb     A_TM,y
        cmpb    #20
        bhs     dra3
        lda     #FR_DRAGON2_0
dra3     sta     A_SP,y
        inc     A_TM,y
        lda     A_TM,y
        cmpa    #160
        blo     dra9
        clr     A_TM,y
        lda     A_X,y           ; three fireballs from its mouth: at the hero,
        adda    #2              ;   above him and below
        ldb     A_Y,y
        addb    #4
        std     <fsx
        lda     <lx
        ldb     <ly
        jsr     fireat
        lda     <lx
        ldb     <ly
        subb    #30
        jsr     fireat
        lda     <lx
        ldb     <ly
        addb    #30
        jsr     fireat
        lda     #FX_BOMBSET
        jmp     sfx
dra9     rts

; --- the spider: across the top; its eye opens, then shuts (only open can
; it be hurt), and it spits fire as it opens
ai_spider ldd   A_X,y
        tst     A_Q,y
        bne     sp_1
        subd    #$0080
        cmpa    #20
        bhi     sp_2
        inc     A_Q,y
        bra     sp_2
sp_1    addd    #$0080
        cmpa    #92
        blo     sp_2
        clr     A_Q,y
sp_2    std     A_X,y
        lda     #FR_SPIDER_0
        ldb     A_TM,y
        cmpb    #70
        blo     sp_3
        lda     #FR_SPIDER2_0
sp_3    sta     A_SP,y
        inc     A_TM,y
        lda     A_TM,y
        cmpa    #170
        blo     sp_9
        clr     A_TM,y
        lda     A_X,y
        adda    #4
        ldb     A_Y,y
        addb    #14
        std     <fsx
        lda     <lx
        ldb     <ly
        jmp     fireat
sp_9    rts

; --- the wyrm: roams the hall, turning at its walls and now and then
ai_wyrm lda     #FR_WYRM_0
        ldb     <anim
        andb    #16
        beq     wy0
        lda     #FR_WYRM2_0
wy0     sta     A_SP,y
        lda     #12
        sta     A_V,y
        jsr     movestep
        lda     A_X,y
        cmpa    #20
        blo     wy2
        cmpa    #92
        bhi     wy2
        lda     A_Y,y
        cmpa    #PTOP+30
        blo     wy2
        cmpa    #PTOP+96
        bhi     wy2
        jsr     rnd
        anda    #63
        bne     wy9
        bra     wy3
wy2     jsr     movestep        ; (back from the wall, then about)
        lda     A_D,y
        eora    #1
        sta     A_D,y
        jsr     movestep
        jsr     movestep
wy3     jsr     rnd
        anda    #3
        sta     A_D,y
wy9     rts

; --- the Shadow King: leaps from place to place about his hall, throwing
; fire; red for a moment as he lands
ai_king lda     #FR_KING_0
        ldb     A_TM,y
        cmpb    #12
        bhs     kg1
        lda     #FR_KING2_0
kg1     sta     A_SP,y
        inc     A_TM,y
        lda     A_TM,y
        cmpa    #40
        beq     kg5
        cmpa    #130
        blo     kg9
        clr     A_TM,y          ; a leap
        jsr     rnd
        anda    #7
        cmpa    #6
        blo     kg2
        suba    #4
kg2     asla
        ldx     #KINGP
        ldd     a,x
        sta     A_X,y
        stb     A_Y,y
        clr     A_X+1,y
        clr     A_Y+1,y
        lda     #FX_STAIRS
        jmp     sfx
kg5     lda     A_X,y           ; fire at the hero
        adda    #4
        ldb     A_Y,y
        addb    #8
        std     <fsx
        lda     <lx
        ldb     <ly
        jsr     fireat
        lda     <lx
        ldb     <ly
        subb    #24
        jmp     fireat
kg9     rts
KINGP   fcb     24,PTOP+28,96,PTOP+28,24,PTOP+84,96,PTOP+84,60,PTOP+56,60,PTOP+28

; ---------------------------------------------------------------------------
; fshoot: actor Y shoots its kind's shot the way it faces
fshoot  ldx     <fdef
        lda     4,x
        cmpa    #3
        bne     fs1
        lda     A_X,y           ; fire: at the hero
        ldb     A_Y,y
        std     <fsx
        lda     <lx
        ldb     <ly
        jmp     fireat
fs1     sta     <kk2
        pshs    y
        lda     A_X,y
        ldb     A_Y,y
        std     <fsx
        lda     A_D,y
        sta     <kk
        jsr     newact
        bcs     fs9
        lda     #AT_SHOT
        sta     A_T,y
        lda     <kk2
        sta     A_K,y
        lda     <kk
        sta     A_D,y
        ldd     <fsx
        sta     A_X,y
        stb     A_Y,y
        ldb     #1
        jsr     dirvel
        lda     #36             ; (a boomerang: out so far, then back)
        sta     A_TM,y
fs9     puls    y,pc

; dirvel: actor Y's speed the way it faces (A_D), at speed B (1-3)
dirvel  lda     #4
        mul
        ldx     #VELT-4
        abx
        ldd     #0
        std     A_DX,y
        std     A_DY,y
        lda     A_D,y
        cmpa    #1
        bhi     dv2
        beq     dv1
        ldd     2,x
        std     A_DY,y
        rts
dv1     ldd     #0
        subd    2,x
        std     A_DY,y
        rts
dv2     cmpa    #3
        beq     dv3
        ldd     #0
        subd    ,x
        std     A_DX,y
        rts
dv3     ldd     ,x
        std     A_DX,y
        rts
VELT    fdb     $0100,$01C0,$0200,$0380,$0300,$0540

; fireat: a fireball from (fsx, fsy) toward (A, B)
fireat  pshs    y
        sta     <tdx
        stb     <tdy
        jsr     newact
        bcs     fi9
        lda     #AT_SHOT
        sta     A_T,y
        lda     #3
        sta     A_K,y
        ldd     <fsx
        sta     A_X,y
        stb     A_Y,y
        lda     <tdx            ; dx
        suba    <fsx
        sta     <tdx
        clra                    ; dy / 2 (it may not fit a byte whole)
        ldb     <tdy
        pshs    d
        clra
        ldb     <fsy
        nega
        negb
        sbca    #0
        addd    ,s++
        asra
        rorb
        stb     <tdy
        lda     #0              ; the way it mostly goes (for the knock)
        tstb
        bpl     fi0
        inca
fi0     sta     A_D,y
fi1     lda     <tdx            ; grown until the larger is 64 or more
        bpl     fi2
        nega
fi2     ldb     <tdy
        bpl     fi3
        negb
fi3     pshs    b
        cmpa    ,s+
        bhs     fi4
        tfr     b,a
fi4     tsta
        beq     fi5
        cmpa    #64
        bhs     fi5
        asl     <tdx
        asl     <tdy
        bra     fi1
fi5     ldb     <tdx            ; across: dx x 2 (0.5-1 pixel a step)
        sex
        aslb
        rola
        std     A_DX,y
        ldb     <tdy            ; down: dy/2 x 4
        sex
        aslb
        rola
        aslb
        rola
        std     A_DY,y
        lda     <tdx            ; (straight down if it was at him)
        ora     <tdy
        bne     fi9
        ldd     #$0200
        std     A_DY,y
fi9     puls    y,pc

; ---------------------------------------------------------------------------
; offfield: carry set if actor Y is off the playfield
offfield lda    A_X,y
        cmpa    #122
        bhi     of8
        lda     A_Y,y
        cmpa    #PTOP
        blo     of8
        cmpa    #180
        bhi     of8
        andcc   #$FE
        rts
of8     orcc    #1
        rts

; mover: actor Y on by its speed (A_DX, A_DY)
mover   ldd     A_X,y
        addd    A_DX,y
        std     A_X,y
        ldd     A_Y,y
        addd    A_DY,y
        std     A_Y,y
        rts

; f_shot: a foe's shot: on to the edge; the hero hurt, unless his shield
; turns it (a rock or an arrow, met face on, the sword not out)
f_shot  jsr     mover
        jsr     offfield
        bcs     sh8
        lda     A_K,y           ; a boomerang: back after a while
        cmpa    #4
        bne     sh1
        dec     A_TM,y
        bne     sh1
        ldd     #0
        subd    A_DX,y
        std     A_DX,y
        ldd     #0
        subd    A_DY,y
        std     A_DY,y
        lda     #5
        sta     A_K,y
sh1     lda     #5
        sta     <tolx
        lda     #9
        sta     <toly
        jsr     nearhero
        bcc     sh9
        lda     A_K,y
        cmpa    #2
        bhi     sh3
        tst     <latk
        bne     sh3
        lda     A_D,y
        eora    #1
        cmpa    <ldir
        bne     sh3
        lda     #FX_SHIELD
        jsr     sfx
        bra     sh8
sh3     lda     #1
        ldb     A_K,y
        cmpb    #3
        bne     sh4
        inca
sh4     ldb     A_D,y
        jsr     hurt
sh8     clr     A_T,y
sh9     rts

; f_beam: the sword's beam: a foe it meets is hurt; gone at the edge
f_beam  jsr     mover
        jsr     offfield
        bcs     bm8
        lda     #6
        sta     <tolx
        lda     #10
        sta     <toly
        jsr     swdmg
        ldb     A_D,y
        jsr     hitfoes
        bcc     bm_9
bm8     clr     A_T,y
bm_9    rts
; swdmg: the sword's blow in A (the blade of light's twice the sword's)
swdmg   lda     items
        bita    #IB_WSWD
        beq     sw1
        lda     #2
        rts
sw1     lda     #1
        rts

; f_arrow: an arrow: a foe it meets is hurt (twice the sword); gone at
; the edge or at a wall
f_arrow jsr     mover
        jsr     offfield
        bcs     ar8
        lda     #6
        sta     <tolx
        lda     #10
        sta     <toly
        lda     #2
        ldb     A_D,y
        jsr     hitfoes
        bcc     ar_9
ar8     clr     A_T,y
ar_9    rts

; f_rang: the boomerang: out a way, then back to the hand; a foe it meets is
; stunned (a keese or a gel killed); a thing it meets is fetched
f_rang  lda     A_ST,y
        bne     rg5
        jsr     mover
        dec     A_TM,y
        beq     rg4
        jsr     offfield
        bcs     rg4
        lda     A_X,y
        adda    #4
        ldb     A_Y,y
        addb    #7
        jsr     tileat
        bitb    #TS_SOLID
        bne     rg4
        bra     rg6
rg4     inc     A_ST,y          ; back
        bra     rg6
rg5     ldx     #$0200          ; toward the hero
        lda     <lx
        cmpa    A_X,y
        bhs     rg5a
        ldx     #-$0200
rg5a    stx     A_DX,y
        ldx     #$0380
        lda     <ly
        cmpa    A_Y,y
        bhs     rg5b
        ldx     #-$0380
rg5b    stx     A_DY,y
        jsr     mover
        lda     #6
        sta     <tolx
        lda     #10
        sta     <toly
        jsr     nearhero
        bcc     rg6
        clr     A_T,y           ; caught
        rts
rg6     lda     <anim           ; its whirr
        anda    #7
        bne     rg6a
        lda     #FX_RANG
        jsr     sfx
rg6a    lda     #6
        sta     <tolx
        lda     #10
        sta     <toly
        lda     A_X,y
        adda    #4
        ldb     A_Y,y
        addb    #7
        std     <nx2
        pshs    y               ; a foe: stunned; a thing: fetched
        ldy     #ACTS
rg7     lda     A_T,y
        cmpa    #AT_FOE
        bne     rg8
        lda     A_ST,y
        cmpa    #$FF
        beq     rg9
        ldd     <nx2
        jsr     near
        bcc     rg9
        lda     A_K,y           ; a keese, a gel: killed
        cmpa    #5
        beq     rg7a
        cmpa    #6
        bne     rg7b
rg7a    lda     #1
        jsr     foehit
        bra     rg7c
rg7b    jsr     isbig
        bcs     rg7c
        lda     #90
        sta     A_W,y
        lda     #FX_HIT
        jsr     sfx
rg7c    ldx     ,s              ; the boomerang comes back
        lda     #1
        sta     A_ST,x
        bra     rg9
rg8     cmpa    #AT_THING
        bne     rg9
        lda     A_P,y           ; (not a shop's)
        bne     rg9
        ldd     <nx2
        jsr     near
        bcc     rg9
        jsr     take
rg9     leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     rg7
        puls    y,pc

; hitfoes: every foe within tolx, toly of (actor Y's middle) hurt by A, knocked
; the way B; carry set if any
hitfoes sta     <hdmg
        stb     <hdir
        clr     <hany
        lda     A_X,y
        adda    #4
        ldb     A_Y,y
        addb    #7
        std     <nx2
        pshs    y
        ldy     #ACTS
hf1     lda     A_T,y
        cmpa    #AT_FOE
        bne     hf2
        lda     A_ST,y
        cmpa    #$FF
        beq     hf2
        ldd     <nx2
        jsr     near
        bcc     hf2
        lda     <hdmg
        jsr     foehit
        inc     <hany
hf2     leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     hf1
        puls    y
        tst     <hany
        beq     hf8
        orcc    #1
        rts
hf8     andcc   #$FE
        rts

; bladehit: the sword's thrust: every foe its blade touches hurt
bladehit lda    <latk
        cmpa    #3
        blo     bh9
        cmpa    #13
        bhi     bh9
        jsr     bladexy
        lda     #6
        sta     <tolx
        lda     #10
        sta     <toly
        jsr     swdmg
        sta     <hdmg
        clr     <hany
        lda     <sp_x
        adda    #4
        ldb     <sp_y
        addb    #7
        std     <nx2
        ldy     #ACTS
bh1     lda     A_T,y
        cmpa    #AT_FOE
        bne     bh2
        lda     A_ST,y
        cmpa    #$FF
        beq     bh2
        ldd     <nx2
        jsr     near
        bcc     bh2
        lda     <hdmg
        jsr     foehit
bh2     leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     bh1
bh9     rts

; foehit: foe Y hurt by A (if it is not flashing still); dead at no life
foehit  tst     A_HIT,y
        bne     fh9
        sta     <tmp4
        lda     A_K,y           ; the spider: only while its eye is open
        cmpa    #FT_SPIDER
        bne     fh1
        lda     A_TM,y
        cmpa    #70
        blo     fh1
        lda     #FX_SHIELD
        jmp     sfx
fh1     lda     A_HP,y
        suba    <tmp4
        bls     foekill
        sta     A_HP,y
        lda     #24
        sta     A_HIT,y
        lda     #FX_HIT
        jmp     sfx
fh9     rts

; foekill: foe Y gone in a puff, perhaps leaving a thing; the room's last:
; cleared.  The Shadow King's end is the game's.
foekill lda     #FX_KILL
        jsr     sfx
        dec     <nfoes
        jsr     isbig
        bcc     fk2
        lda     A_X,y           ; (the puff in the great foe's middle)
        adda    #4
        sta     A_X,y
        lda     A_Y,y
        adda    #7
        sta     A_Y,y
        clr     A_P,y
        lda     A_K,y
        cmpa    #FT_KING
        bne     fk3
        lda     #1
        sta     <kingt
        bra     fk3
fk2     jsr     rnd             ; a thing left: a rupee, a heart, bombs
        clrb
        cmpa    #70
        blo     fk2a
        ldb     #IT_RUPEE
        cmpa    #150
        blo     fk2a
        ldb     #IT_HEART
        cmpa    #190
        blo     fk2a
        clrb
        cmpa    #215
        blo     fk2a
        ldb     #IT_RUPEE5
        cmpa    #235
        blo     fk2a
        ldb     #IT_BOMB
        lda     items
        bita    #IB_BOMBS
        bne     fk2a
        ldb     #IT_RUPEE
fk2a    stb     A_P,y
fk3     lda     #AT_PUFF
        sta     A_T,y
        lda     #1
        sta     A_K,y
        lda     #16
        sta     A_TM,y
        tst     <nfoes
        bne     fk9
        jmp     roomclear
fk9     rts

; roomclear: a room's foes all gone: its shut doors open, its thing comes
roomclear lda   <area
        cmpa    #1
        bne     rc9
        ldb     <room
        ldx     #DFLAGS
        abx
        lda     ,x
        bita    #$40
        bne     rc9
        ora     #$40
        sta     ,x
        jsr     openshut
        bcc     rc1
        pshs    y
        ldu     <xbase
        jsr     drawbg
        puls    y
        inc     <roomver
        lda     #FX_DOOR
        jsr     sfx
rc1     lda     ROOMI+5         ; its thing, when the room is cleared
        beq     rc9
        jmp     roomitem
rc9     rts

; roomitem: a dungeon room's thing, if it is not taken, by the middle of the
; floor's last row
roomitem lda    ROOMI+4
        beq     ri_9
        ldb     <room
        ldx     #DFLAGS
        lda     b,x
        bita    #$10
        bne     ri_9
        pshs    y
        jsr     newact
        bcs     ri_8
        lda     #AT_THING
        sta     A_T,y
        lda     ROOMI+4
        sta     A_K,y
        ldx     #ITSPR-1
        lda     a,x
        sta     A_SP,y
        lda     #1
        sta     A_ST,y          ; (the room's own: taken for good)
        lda     #56
        sta     A_X,y
        lda     #PTOP+112
        sta     A_Y,y
        lda     #FX_HEART
        jsr     sfx
ri_8    puls    y
ri_9    rts

; ---------------------------------------------------------------------------
; spawnfoes: a screen's or a room's foes, where there is floor away from
; the hero (on the land, each coming in a puff); a room's thing if it lies
; there from the start
spawnfoes clr   <nfoes
        lda     <area
        cmpa    #2
        beq     sw9
        tsta
        bne     sw2
        lda     LANDI
        ldb     LANDI+1
        jmp     spawnk
sw2     ldb     <room
        ldx     #DFLAGS
        lda     b,x
        bita    #$40
        bne     sw5             ; cleared before: empty
        lda     ROOMI
        ldb     ROOMI+1
        jsr     spawnk
        lda     ROOMI+2
        ldb     ROOMI+3
        jsr     spawnk
        tst     <nfoes
        bne     sw5
        ldb     <room           ; (none at all: cleared)
        ldx     #DFLAGS
        lda     b,x
        ora     #$40
        sta     b,x
sw5     lda     ROOMI+5         ; its thing, if it is there now
        beq     sw6
        ldb     <room
        ldx     #DFLAGS
        lda     b,x
        bita    #$40
        beq     sw9
sw6     jmp     roomitem
sw9     rts

; spawnk: B foes of kind A
spawnk  tsta
        beq     sk9
        tstb
        beq     sk9
        sta     <skind
        stb     <scount
sk1     jsr     newact
        bcs     sk9
        lda     #AT_FOE
        sta     A_T,y
        lda     <skind
        sta     A_K,y
        deca
        asla
        asla
        asla
        ldx     #FDEF
        leax    a,x
        lda     ,x
        sta     A_SP,y
        lda     1,x
        sta     A_HP,y
        inc     <nfoes
        lda     <skind
        cmpa    #FT_DRAGON
        bhs     sk5
        jsr     spot            ; where
        lda     <tdx
        sta     A_X,y
        lda     <tdy
        sta     A_Y,y
        jsr     rnd
        anda    #3
        sta     A_D,y
        jsr     rnd
        anda    #15
        sta     A_TM,y          ; (they start at different times)
        tst     <area
        bne     sk4
        lda     #$FF            ; the land's come in a puff, after a while
        sta     A_ST,y
        jsr     rnd
        anda    #63
        adda    #45
        sta     A_TM,y
sk4     dec     <scount
        bne     sk1
sk9     rts
sk5     suba    #FT_DRAGON      ; a great foe: its own place
        asla
        ldx     #BOSSP
        ldd     a,x
        sta     A_X,y
        stb     A_Y,y
        lda     #3
        sta     A_D,y
        rts
BOSSP   fcb     96,PTOP+56,56,PTOP+28,56,PTOP+56,56,PTOP+42

; spot: a floor tile away from the hero, in tdx, tdy (tried 24 times)
spot    lda     #24
        sta     <kk2
so1     jsr     rnd
        anda    #15
        ldx     #SPCOL
        tst     <area
        beq     so2
        leax    16,x
so2     lda     a,x
        sta     <tdx
        jsr     rnd
        anda    #7
        ldx     #SPROW
        tst     <area
        beq     so3
        leax    8,x
so3     ldb     a,x
        stb     <tdy
        lda     <tdx            ; floor?
        adda    #4
        addb    #7
        jsr     tileat
        bitb    #TS_SOLID|TS_WATER|TS_ENTER
        bne     so8
        lda     <tdx            ; not by the hero
        suba    <lx
        adda    #24
        cmpa    #48
        bhs     so9
        lda     <tdy
        suba    <ly
        adda    #36
        cmpa    #72
        bhs     so9
so8     dec     <kk2
        bne     so1
so9     rts
SPCOL   fcb     8,16,24,32,40,48,56,64,72,80,88,96,104,112,32,88
        fcb     16,24,32,40,48,56,64,72,80,88,96,104,24,48,72,96
SPROW   fcb     PTOP+14,PTOP+28,PTOP+42,PTOP+56,PTOP+70,PTOP+84,PTOP+98,PTOP+112
        fcb     PTOP+28,PTOP+42,PTOP+56,PTOP+70,PTOP+84,PTOP+98,PTOP+112,PTOP+56

; ---------------------------------------------------------------------------
; f_bomb: a bomb: its fuse, then the blast
f_bomb  dec     A_TM,y
        bne     bb9
        lda     #AT_BLAST
        sta     A_T,y
        lda     #14
        sta     A_TM,y
        lda     #FX_BOMB
        jsr     sfx
        lda     #14             ; every foe near hurt
        sta     <tolx
        lda     #24
        sta     <toly
        lda     #4
        ldb     #0
        jsr     hitfoes
        jmp     bombwall
bb9     rts
f_blast dec     A_TM,y
        bne     bb9
        clr     A_T,y
        rts

; bombwall: a cracked wall by the blast at actor Y opened: on the land, the
; cave behind it (for good); in a dungeon, the way through
bombwall lda    #5
        sta     <kk
bw1     ldx     #BWOFF
        lda     <kk
        deca
        asla
        leax    a,x
        lda     A_X,y
        adda    #4
        adda    ,x
        ldb     A_Y,y
        addb    #7
        addb    1,x
        pshs    a,b
        jsr     tileat
        bitb    #TS_BOMB
        puls    a,b
        bne     bw3
        dec     <kk
        bne     bw1
        rts
bw3     tst     <area
        bne     bw5
        ldb     <tix            ; the land: the cave's mouth
        lda     #T_CAVE
        jsr     tileset
        ldb     <scrn
        ldx     #LFLAGS
        lda     #1
        sta     b,x
        bra     bw8
bw5     cmpb    #PTOP+28        ; a dungeon: which wall, by where
        blo     bw6
        cmpb    #PTOP+126
        bhs     bw7
        cmpa    #64
        lda     #3
        blo     bw5a
        lda     #1
bw5a    bra     bw5b
bw6     clra
        bra     bw5b
bw7     lda     #2
bw5b    pshs    y
        jsr     opendoor
        puls    y
bw8     lda     #MU_SECRET
        sta     <hjing
        jsr     music
        lda     #90             ; (the tune again after the jingle)
        sta     <tuneb
        rts
BWOFF   fcb     0,0,-10,0,10,0,0,-16,0,16

; ---------------------------------------------------------------------------
; f_thing: a thing to pick up (one left by a foe goes after a while)
f_thing lda     A_TM,y
        beq     tg1
        dec     A_TM,y
        bne     tg1
        clr     A_T,y
        rts
tg1     tst     <lhold
        bne     tg9
        lda     #6
        sta     <tolx
        lda     #11
        sta     <toly
        jsr     nearhero
        bcc     tg9
        jmp     take
tg9     rts

; take: thing Y taken: paid for (a shop's: then its others go), or the
; room's or cave's own marked taken; then had
take    ldb     A_P,y
        beq     tk_1
        cmpb    rupees
        bhi     tk_9
        negb
        addb    rupees
        stb     rupees
        jsr     clrgoods
        bra     tk_2
tk_1    clr     A_T,y
        lda     A_ST,y
        beq     tk_2
        jsr     marktaken
tk_2    lda     A_K,y
        jmp     got
tk_9    rts
; clrgoods: a shop's things all gone, and their prices
clrgoods pshs   y
        ldy     #ACTS
cg1     lda     A_T,y
        cmpa    #AT_THING
        bne     cg2
        lda     A_P,y
        beq     cg2
        clr     A_T,y
cg2     leay    AC_SIZE,y
        cmpy    #ACTS+NACT*AC_SIZE
        bne     cg1
        puls    y
        clr     <textn
        inc     <roomver
        jmp     clrprice

; f_puff: a foe's end: then its thing, if it left one
f_puff  dec     A_TM,y
        bne     pf9
        lda     A_P,y
        beq     pf8
        sta     A_K,y
        ldx     #ITSPR-1
        lda     a,x
        sta     A_SP,y
        lda     #AT_THING
        sta     A_T,y
        clr     A_P,y
        clr     A_ST,y
        lda     #250
        sta     A_TM,y
        rts
pf8     clr     A_T,y
pf9     rts

f_npc   rts

; ---------------------------------------------------------------------------
; the actors drawn.  dsp: sprite B at actor Y, if it is on the playfield
dsp     lda     A_X,y
        cmpa    #120
        bhi     dsp9
        sta     <sp_x
        lda     A_Y,y
        cmpa    #PTOP
        blo     dsp9
        cmpa    #178
        bhi     dsp9
        sta     <sp_y
        jmp     drawspr
dsp9    rts
; dsp2: the frame of two by the field count (A: its shift, 3 slow, 2 quick)
dsp2    pshs    b
        ldb     <anim
dsp2a   lsrb
        deca
        bne     dsp2a
        andb    #1
        addb    ,s+
        bra     dsp

d_foe   lda     A_ST,y
        cmpa    #$FF
        bne     df_1
        ldb     #FR_CLOUD
        bra     dsp
df_1    lda     A_HIT,y
        anda    #2
        bne     dsp9
        ldb     A_SP,y
        jsr     isbig
        bcs     df_3
        lda     A_K,y
        cmpa    #4              ; (a tektite's picture is its own)
        beq     dsp
        lda     #3
        cmpb    #FR_KEESE0
        bne     dsp2
        lda     #2
        bra     dsp2
df_3    lda     A_X,y           ; a great foe
        cmpa    #112
        bhi     dsp9
        sta     <sp_x
        lda     A_Y,y
        cmpa    #164
        bhi     dsp9
        sta     <sp_y
        jmp     dbig

d_shot  lda     A_K,y
        ldb     #FR_ROCK
        cmpa    #1
        beq     dsp
        cmpa    #2
        bne     ds_1
        ldx     #ARRPIC         ; an arrow: the way it flies
        lda     A_D,y
        ldb     a,x
        bra     dsp
ds_1    cmpa    #3
        bne     d_rang
        ldb     #FR_FIRE0
        lda     #2
        bra     dsp2
d_rang  ldb     #FR_RANG
        lda     #2
        bra     dsp2
d_beam  ldx     #BEAMPIC
        lda     A_D,y
        ldb     a,x
        lda     <anim           ; (it flickers)
        anda    #1
        bne     dsp9
        bra     dsp
d_arrow ldx     #ARRPIC
        lda     A_D,y
        ldb     a,x
        bra     dsp
d_bomb  ldb     #FR_BOMB
        bra     dsp
d_blast ldb     #FR_BOOM
        lda     A_TM,y
        cmpa    #7
        bhs     dsp
        ldb     #FR_CLOUD
        bra     dsp
d_thing lda     A_TM,y          ; (flashing as it goes)
        beq     dt1
        cmpa    #60
        bhs     dt1
        anda    #4
        bne     dsp9
dt1     ldb     A_SP,y
        cmpb    #FR_FAIRY0
        bne     dsp
        lda     #2
        bra     dsp2
d_puff  ldb     #FR_PUFF0
        lda     A_TM,y
        cmpa    #8
        bhs     dp_1
        incb
dp_1    bra     dsp
d_npc   ldb     A_SP,y
        lbra    dsp
ARRPIC  fcb     FR_ARROW_VD,FR_ARROW_V,FR_ARROW_H,FR_ARROW_HR
BEAMPIC fcb     FR_BLADE_VD,FR_BLADE_V,FR_BLADE_H,FR_BLADE_HR
