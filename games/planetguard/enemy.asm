; ===========================================================================
; enemy.asm -- the enemies: how each moves, shoots, is born and dies
;
; Every one on the planet moves at every step, on the screen or not, as in
; the arcade game: the scanner shows them all, and a lander far away is
; still carrying off a humanoid.  Speeds are in 64ths of a pixel a step
; across, and 256ths of a line down.
; ===========================================================================
OT_LANDER equ   1
OT_MUTANT equ   2
OT_BOMBER equ   3
OT_POD  equ     4
OT_SWARM equ    5
OT_BAITER equ   6
OT_MAT  equ     7               ; materializing: O_K what it will be

LS_HUNT equ     0               ; a lander's states: looking for a humanoid,
LS_DROP equ     1               ;   dropping onto it,
LS_LIFT equ     2               ;   carrying it up

; enemies: a step for each
enemies clr     <nlm
        clr     <nlv
        ldx     #VISL           ; the list of those on the screen
        stx     <visp
        ldy     #OBJS
en1     lda     O_T,y
        beq     en9
        deca
        asla
        ldx     #ETAB
        jsr     [a,x]
        lda     O_T,y           ; (it may have died, or changed)
        beq     en9
        cmpa    #OT_BOMBER      ; landers, mutants, materializing: counted
        blo     en2
        cmpa    #OT_MAT
        bne     en3
en2     inc     <nlm
en3     cmpa    #OT_MAT         ; on the screen, or nearly: listed
        beq     en9
        ldd     O_X,y
        subd    <camx
        addd    #16*64
        cmpd    #(128+32)*64
        bhs     en9
        ldx     <visp
        sty     ,x++
        stx     <visp
        lda     O_T,y           ; (landers and mutants on the screen: counted)
        cmpa    #OT_BOMBER
        bhs     en9
        inc     <nlv
en9     leay    OB_SIZE,y
        cmpy    #OBJS+NOBJ*OB_SIZE/2
        bne     en9a
        jsr     mix             ; (halfway: the sound and the sync)
en9a    cmpy    #OBJS+NOBJ*OB_SIZE
        bne     en1
        ldx     <visp           ; the list's end
        ldd     #0
        std     ,x
        rts
ETAB    fdb     e_lander,e_mutant,e_bomber,e_pod,e_swarm,e_baiter,e_mat

; emove: X += DX, Y += DY (8.8), kept in the playfield
emove   ldd     O_X,y
        addd    O_DX,y
        std     O_X,y
        ldd     O_Y,y
        addd    O_DY,y
        cmpa    #PTOP
        bhs     em1
        lda     #PTOP
        clrb
        pshs    d
        ldd     O_DY,y          ; (bounced off the top)
        bpl     em0
        coma
        comb
        addd    #1
        std     O_DY,y
em0     puls    d
em1     cmpa    #GROUND-6
        bls     em2
        lda     #GROUND-6
        clrb
        pshs    d
        ldd     O_DY,y          ; (and the bottom)
        bmi     em1a
        coma
        comb
        addd    #1
        std     O_DY,y
em1a    puls    d
em2     std     O_Y,y
        rts

; onscr: carry set if the enemy at Y is on the screen
onscr   ldd     O_X,y
        subd    <camx
        cmpd    #124*64
        bhs     os1
        orcc    #1
        rts
os1     andcc   #$FE
        rts

; shoot: the enemy at Y fires when its timer runs out, if on the screen;
; the timer set again from A (the least) + rnd & B
shoot   dec     O_T1,y
        bne     sh9
        pshs    a,b
        jsr     rnd
        andb    1,s
        addb    ,s
        stb     O_T1,y
        puls    a,b
        bsr     onscr
        bcc     sh9
        tst     <plon
        beq     sh9
        jsr     efire
sh9     rts

; toward: D = the speed A (unsigned, x 4: 64ths) toward the ship across,
; the shorter way round
toward  pshs    a
        ldd     <plx
        subd    O_X,y
        bmi     tw1
        puls    b
        clra
        bra     tw2
tw1     puls    b
        negb
        lda     #$FF
tw2     aslb
        rola
        aslb
        rola
        rts

; ---------------------------------------------------------------------------
e_lander
        jsr     emove
        lda     O_ST,y
        cmpa    #LS_DROP
        lbeq    el_drop
        cmpa    #LS_LIFT
        lbeq    el_lift
        ; hunting: drifting along its height, now and then turning to a
        ; humanoid it has seen; above one, it drops
        tst     O_H,y
        bne     el2
        jsr     rnd
        andb    #15
        bne     el5
        jsr     hfind           ; a humanoid within 150 pixels, not taken
        bcc     el5
        lda     <tmp3           ; (1 + which)
        sta     O_H,y
el2     jsr     hptr            ; U: its humanoid; still on the ground?
        lda     H_ST,u
        cmpa    #HS_WALK
        beq     el3
        clr     O_H,y           ; taken by another, or gone
        bra     el5
el3     ldd     H_X,u           ; steer for it; over it, drop
        subd    O_X,y
        subd    #1*64           ; (its middle over the humanoid)
        addd    #2*64
        cmpd    #4*64
        bhs     el4
        lda     #LS_DROP
        sta     O_ST,y
        ldd     #0
        std     O_DX,y
        ldd     #$200           ; two lines a step
        std     O_DY,y
        bra     el6
el4     lda     <lspd
        jsr     toward2
        std     O_DX,y
el5     ldd     O_Y,y           ; its height: toward its own, gently
        cmpa    O_BY,y
        blo     el5a
        ldd     #-$30
        bra     el5b
el5a    ldd     #$30
el5b    std     O_DY,y
el6     jsr     rnd             ; and now and then it shoots
        bitb    #1
        beq     el6a
        lda     <ewait
        ldb     #63
        jmp     shoot
el6a    rts
el_drop jsr     hptr
        lda     H_ST,u
        cmpa    #HS_WALK
        beq     ed1
        clr     O_ST,y          ; it is gone: hunting again
        clr     O_H,y
        rts
ed1     lda     O_Y,y           ; down to it: took it
        adda    #5
        cmpa    H_Y,u
        blo     ed9
        lda     #HS_LAND
        sta     H_ST,u
        lda     #LS_LIFT
        sta     O_ST,y
        ldd     #-$60           ; slowly up (3/8 of a line a step)
        std     O_DY,y
        lda     #SN_GRAB
        jsr     snd
ed9     rts
el_lift jsr     hptr            ; up with it, the humanoid hanging under
        ldd     O_X,y
        addd    #1*64
        std     H_X,u
        lda     O_Y,y
        adda    #5
        sta     H_Y,u
        lda     O_Y,y
        cmpa    #PTOP+1
        bhi     ef8
        clr     H_ST,u          ; off the top: the two are a mutant
        clr     O_H,y
        clr     O_ST,y
        lda     #OT_MUTANT
        sta     O_T,y
        lda     #SN_HDIE
        jsr     snd
        pshs    y
        jsr     planetck
        puls    y
ef8     lda     <ewait
        ldb     #63
        jmp     shoot

; hptr: U at the lander's humanoid (O_H: 1 + which)
hptr    lda     O_H,y
        deca
        ldb     #HU_SIZE
        mul
        addd    #HUMS
        tfr     d,u
        rts

; hfind: U at the nearest walking humanoid within 150 pixels of the enemy
; at Y that no other lander is after (carry set, tmp3 = 1 + which), or carry
; clear
hfind   ldd     #$FFFF
        std     <hbest          ; the nearest so far: its distance, and which
        clr     <hbi
        ldu     #HUMS
        clr     <hwi            ; (1 + which, as U goes)
ehf1    inc     <hwi
        lda     H_ST,u
        cmpa    #HS_WALK
        bne     ehf5
        ldd     H_X,u           ; how far: |hx - x|, under 150 pixels
        subd    O_X,y
        bpl     ehf2
        coma
        comb
        addd    #1
ehf2    cmpd    #150*64
        bhs     ehf5
        cmpd    <hbest
        bhs     ehf5
        std     <hdist
        ldx     #OBJS           ; nobody after it already?
        lda     <hwi
ehf4    ldb     O_T,x
        cmpb    #OT_LANDER
        bne     ehf4a
        cmpa    O_H,x
        beq     ehf5
ehf4a   leax    OB_SIZE,x
        cmpx    #OBJS+NOBJ*OB_SIZE
        bne     ehf4
        ldd     <hdist          ; the nearest yet
        std     <hbest
        lda     <hwi
        sta     <hbi
ehf5    leau    HU_SIZE,u
        cmpu    #HUMS+NHUM*HU_SIZE
        bne     ehf1
        lda     <hbi
        beq     ehf9
        sta     <tmp3
        deca
        ldb     #HU_SIZE
        mul
        addd    #HUMS
        tfr     d,u
        orcc    #1
        rts
ehf9    andcc   #$FE
        rts

; toward2: D = speed A (64ths, unsigned) toward the humanoid at U across
toward2 pshs    a
        ldd     H_X,u
        subd    O_X,y
        puls    a
        bmi     t2a
        clrb
        exg     a,b
        rts
t2a     nega
        tfr     a,b
        lda     #$FF
        rts

; ---------------------------------------------------------------------------
; e_mutant: straight for the ship, jittering, shooting
e_mutant
        lda     #24             ; across: toward the ship, at 1.5 pixels a step
        jsr     toward
        std     <tmp
        jsr     rnd
        andb    #63
        subb    #32
        sex
        addd    <tmp
        std     O_DX,y
        lda     <ply            ; down: toward the ship's line, jittering
        cmpa    O_Y,y
        blo     mu1
        ldd     #$140
        bra     mu2
mu1     ldd     #-$140
mu2     std     <tmp
        jsr     rnd
        andb    #$FF
        sex
        aslb
        rola
        addd    <tmp
        std     O_DY,y
        jsr     emove
        lda     <ewait
        lsra
        ldb     #31
        jmp     shoot

; e_bomber: slowly across, weaving, laying mines
e_bomber
        inc     O_PH,y
        inc     O_PH,y
        lda     O_PH,y          ; its height: weaving 16 lines round its own
        ldx     #SIN8
        lda     a,x
        asra
        asra
        asra
        adda    O_BY,y
        sta     O_Y,y
        ldd     O_X,y
        addd    O_DX,y
        std     O_X,y
        dec     O_T1,y          ; a mine now and then (eight at most about)
        bne     bm9
        lda     #60
        sta     O_T1,y
        clrb
        ldx     #BULS
bm0     lda     B_T,x
        cmpa    #BT_MINE
        bne     bm0a
        incb
bm0a    leax    BU_SIZE,x
        cmpx    #BULS+NBUL*BU_SIZE
        bne     bm0
        cmpb    #8
        bhs     bm9
        ldx     #BULS
bm1     tst     B_T,x
        beq     bm2
        leax    BU_SIZE,x
        cmpx    #BULS+NBUL*BU_SIZE
        bne     bm1
bm9     rts
bm2     lda     #BT_MINE
        sta     B_T,x
        ldd     O_X,y
        addd    #2*64
        std     B_X,x
        lda     O_Y,y
        adda    #2
        sta     B_Y,x
        lda     #150            ; five seconds
        sta     B_LIFE,x
        rts

; e_pod: drifting
e_pod   jmp     emove

; e_swarm: fast at the ship, bobbing, overshooting and turning back
e_swarm lda     #4              ; across: speeding up toward the ship
        jsr     toward
        addd    O_DX,y
        cmpd    #200
        ble     sw1
        ldd     #200
sw1     cmpd    #-200
        bge     sw2
        ldd     #-200
sw2     std     O_DX,y
        inc     O_PH,y
        lda     <ply            ; down: toward the ship's line, bobbing
        cmpa    O_Y,y
        blo     sw3
        ldd     #$C0
        bra     sw4
sw3     ldd     #-$C0
sw4     std     <tmp
        lda     O_PH,y
        asla
        asla
        asla
        ldx     #SIN8
        ldb     a,x
        sex
        aslb
        rola
        aslb
        rola
        addd    <tmp
        std     O_DY,y
        jsr     emove
        lda     <ewait
        lsra
        ldb     #31
        jmp     shoot

; e_baiter: keeping up with the ship and closing in, shooting often
e_baiter
        lda     #32             ; across: the ship's speed, and on at it
        jsr     toward
        addd    <plvx
        std     <tmp
        subd    O_DX,y          ; (a quarter of the way there each step)
        asra
        rorb
        asra
        rorb
        addd    O_DX,y
        std     O_DX,y
        lda     <ply
        cmpa    O_Y,y
        blo     ba1
        ldd     #$180
        bra     ba2
ba1     ldd     #-$180
ba2     std     O_DY,y
        jsr     emove
        lda     #12
        ldb     #15
        jmp     shoot

; e_mat: materializing: the dots close in, then it is there
e_mat   dec     O_T2,y
        bne     ma9
        lda     O_K,y
        sta     O_T,y
        jsr     rnd             ; its height to hunt at, its way, its first shot
        andb    #63
        addb    #70
        stb     O_BY,y
        jsr     rnd             ; (two to four seconds after it is there)
        andb    #63
        addb    #60
        stb     O_T1,y
        lda     <lspd
        clrb
        exg     a,b
        tst     <seed
        bpl     ma1
        coma
        comb
        addd    #1
ma1     std     O_DX,y
ma9     rts

; ---------------------------------------------------------------------------
; ekill: the enemy at Y blown up, scored
ekill   lda     O_T,y
        cmpa    #OT_MAT
        beq     ek9
        pshs    a
        ldx     #OSCORE         ; its score
        deca
        ldb     #3
        mul
        leax    d,x
        jsr     addsc
        lda     ,s              ; its pieces, in its colour
        ldx     #OSCOL
        lda     a,x
        ldx     #cblu
        lda     a,x
        sta     <bcol
        ldx     O_X,y
        leax    2*64,x
        lda     O_Y,y
        adda    #2
        ldb     #12
        pshs    y
        jsr     boom
        puls    y
        lda     #SN_EXPL
        jsr     snd
        puls    a
        cmpa    #OT_LANDER      ; a lander's humanoid falls
        bne     ek2
        tst     O_H,y
        beq     ek3
        lda     O_ST,y
        cmpa    #LS_LIFT
        bne     ek3
        jsr     hptr
        lda     #HS_FALL
        sta     H_ST,u
        lda     H_Y,u
        sta     H_FY,u
        clr     H_YF,u
        ldd     #0
        std     H_VY,u
        bra     ek3
ek2     cmpa    #OT_POD         ; a pod bursts into swarmers
        bne     ek3
        tst     <nopop
        bne     ek3
        jsr     swarms
ek3     clr     O_T,y
ek9     rts

; swarms: five swarmers (seven from the fifth wave) out of the pod at Y
swarms  lda     #SN_SWARM
        jsr     snd
        lda     #5
        ldb     <wave
        cmpb    #5
        blo     sm1
        lda     #7
sm1     sta     <tmp3
sm2     tst     <tmp3
        beq     sm9
        jsr     ofree
        bcc     sm9
        lda     #OT_SWARM
        sta     O_T,x
        clr     O_ST,x
        ldd     O_X,y
        std     O_X,x
        lda     O_Y,y
        sta     O_Y,x
        clr     O_Y+1,x
        jsr     rnd             ; flying apart
        andb    #$7F
        subb    #$40
        sex
        aslb
        rola
        std     O_DX,x
        jsr     rnd
        andb    #$7F
        subb    #$40
        sex
        aslb
        rola
        aslb
        rola
        std     O_DY,x
        stb     O_PH,x
        lda     #20
        sta     O_T1,x
        dec     <tmp3
        bra     sm2
sm9     rts

; ofree: X at a free enemy slot (carry set), or carry clear
ofree   ldx     #OBJS
of1     tst     O_T,x
        beq     of2
        leax    OB_SIZE,x
        cmpx    #OBJS+NOBJ*OB_SIZE
        bne     of1
        andcc   #$FE
        rts
of2     clr     O_H,x
        clr     O_K,x
        clr     O_PH,x
        ldd     #0
        std     O_DX,x
        std     O_DY,x
        orcc    #1
        rts

; matspawn: an enemy of type A materializing somewhere off the screen
matspawn sta    <tmp4
        jsr     ofree
        bcc     ms9
        lda     #OT_MAT
        sta     O_T,x
        lda     <tmp4
        sta     O_K,x
        lda     #16
        sta     O_T2,x
        pshs    x
        jsr     farx
        puls    x
        std     O_X,x
        jsr     rnd
        andb    #63
        addb    #50
        stb     O_Y,x
        clr     O_Y+1,x
        lda     #SN_MATER
        jsr     snd
ms9     rts

; matnear: an enemy of type A materializing on the screen, high up, not on
; top of the ship; the first of a group (B 0) over the humanoid nearest the
; screen's middle, the others anywhere across it
matnear sta     <tmp4
        pshs    b
        jsr     ofree
        puls    b
        bcc     mn9
        lda     #OT_MAT
        sta     O_T,x
        lda     <tmp4
        sta     O_K,x
        lda     #16
        sta     O_T2,x
        jsr     nearpos
        lda     #SN_MATER
        jsr     snd
mn9     rts

; nearpos: the enemy at X put on the screen (B 0: over a humanoid there)
nearpos tstb
        bne     mn0
        jsr     hnear           ; the humanoid nearest the screen's middle,
        bcc     mn0             ;   if there is one within 160 pixels
        jsr     rnd
        andb    #15
        subb    #8
        sex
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
        aslb
        rola
        addd    <hbx
        std     O_X,x
        bra     mn0a
mn0     jsr     rnd             ; else across: 8-119 pixels into the screen
        andb    #$6F
        addb    #8
        lda     #64
        mul
        addd    <camx
        pshs    d               ; ... where the screen will be once it is
        ldd     <plvx           ;   there (16 steps on, as the ship flies)
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        addd    ,s++
        std     O_X,x
mn0a    lda     <ply            ; (only if the ship is up at their height:
        cmpa    #84             ;   they come in at lines 44-75)
        bhs     mn1
        ldd     O_X,x
        subd    <plx            ; ... not within 20 of the ship
        addd    #20*64
        cmpd    #44*64
        bhs     mn1
        ldd     O_X,x
        addd    #48*64
        std     O_X,x
mn1     jsr     rnd
        andb    #31
        addb    #44
        stb     O_Y,x
        clr     O_Y+1,x
        rts

; hnear: carry set and hbx the place of the walking humanoid nearest the
; screen's middle, if one is within 160 pixels of it (X kept)
hnear   pshs    x
        ldd     #160*64
        std     <hbest
        clr     <hbi
        ldu     #HUMS
hn1     lda     H_ST,u
        cmpa    #HS_WALK
        bne     hn3
        ldd     <camx
        addd    #64*64
        pshs    d
        ldd     H_X,u
        subd    ,s++
        bpl     hn2
        coma
        comb
        addd    #1
hn2     cmpd    <hbest
        bhs     hn3
        std     <hbest
        ldd     H_X,u
        std     <hbx
        inc     <hbi
hn3     leau    HU_SIZE,u
        cmpu    #HUMS+NHUM*HU_SIZE
        bne     hn1
        puls    x
        tst     <hbi
        beq     hn9
        orcc    #1
        rts
hn9     andcc   #$FE
        rts

; farspawn: an enemy of type A, there at once, somewhere off the screen
farspawn sta    <tmp4
        jsr     ofree
        bcc     fs9
        lda     <tmp4
        sta     O_T,x
        pshs    x
        jsr     farx
        puls    x
        std     O_X,x
        jsr     rnd
        andb    #63
        addb    #60
        stb     O_Y,x
        stb     O_BY,x
        clr     O_Y+1,x
        lda     #40
        sta     O_T1,x
        jsr     rnd             ; its way: slowly one way or the other
        ldd     #32
        tst     <seed+1
        bpl     fs1
        ldd     #-32
fs1     std     O_DX,x
        jsr     rnd
        andb    #$3F
        subb    #$20
        sex
        std     O_DY,x
fs9     rts

; nearspawn: an enemy of type A just off the screen, behind the ship
nearspawn sta   <tmp4
        jsr     ofree
        bcc     ns9
        lda     <tmp4
        sta     O_T,x
        ldd     <camx
        tst     <plface
        bne     ns1
        subd    #24*64          ; facing right: in from the left
        bra     ns2
ns1     addd    #148*64
ns2     std     O_X,x
        lda     <ply
        sta     O_Y,x
        clr     O_Y+1,x
        lda     #20
        sta     O_T1,x
ns9     rts

; farx: D, a place across the planet at least 200 pixels from the ship
farx    jsr     rnd
        anda    #$9F            ; 0-623 pixels on (in 64ths)...
        addd    #200*64         ; ... from 200 on
        addd    <plx
        rts
