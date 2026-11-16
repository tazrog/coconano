; ===========================================================================
; critters.asm -- the snake, the otter and the lady frog
;
; As the arcade game's:
;
;   the snake    from the second round, back and forth along the middle
;                sidewalk; from the fourth another rides a long log (row 5),
;                back and forth along it.  Touching one is the frog's end.
;   the otter    from the third round, now and then, across one of the
;                river's rows against its flow; it eats a frog sitting in
;                its way.
;   the lady     now and then on a log in row 6, walking along it.  A frog
;   frog         that lands on her carries her (it is drawn in her
;                colours), and home with her is 200 more.  She is lost
;                with the frog, or if her log takes her off the screen.
;
; Each is drawn over the lanes (mspr), all on the screen or not at all.
; ===========================================================================
SNY     equ     MEDROW*ROWH+4   ; the middle's snake: its top line,
SNV     equ     90              ;   its speed (8.8 a field),
SXMAX   equ     111             ;   x at the most (a 5-byte picture)
LSROW   equ     5               ; the log's snake: its row,
LSMAX   equ     55-17           ;   how far along its log at the most,
LSV     equ     64              ;   its speed
OTV     equ     192             ; the otter's speed
LADROW  equ     6               ; the lady frog: her row,
LADMAX  equ     27-9            ;   how far along her log at the most,
LADV    equ     48              ;   her speed,
LADGAP  equ     900             ;   fields between her visits

; critinit: as a round starts
critinit ldd    #0
        std     snx
        std     lso
        lda     #1
        sta     snd
        sta     lsd
        clr     oton
        clr     ladon
        lda     #$FF
        sta     lsx
        ldd     #300
        std     ott
        ldd     #600
        std     ladt
        rts

; critstep: each a field on
critstep inc    sna
        lda     <level          ; the middle's snake
        cmpa    #2
        blo     cs9
        ldx     #snx
        ldy     #SXMAX*256
        ldd     #SNV
        bsr     swing
        lda     #$FF            ; the log's
        sta     lsx
        lda     <level
        cmpa    #4
        blo     cs5
        ldx     #lso
        ldy     #LSMAX*256
        ldd     #LSV
        bsr     swing
        lda     #LSROW
        clrb
        bsr     objx
        adda    lso
        cmpa    #SXMAX
        bhi     cs5
        sta     lsx
cs5     lda     <level          ; the otter
        cmpa    #3
        blo     cs9
        bsr     otstep
cs9     bra     ladystep

; swing: the 8.8 at X (its way, 1 right, at X+2) by D, turned back at 0
; and at Y
swing   tst     2,x
        bne     swg2
        pshs    d
        ldd     ,x
        subd    ,s++
        bcc     swg1
        ldd     #0
        inc     2,x
swg1     std     ,x
        rts
swg2     addd    ,x
        pshs    y
        cmpd    ,s++
        blo     swg1
        tfr     y,d
        clr     2,x
        bra     swg1

; objx: thing B of the lane in row A: where it is in the loop, in A (U at
; the lane)
objx    ldx     #LANEOF
        pshs    b
        ldb     a,x
        lda     #LN_SIZE
        mul
        addd    #LANES
        tfr     d,u
        puls    b
        lda     #LO_SIZE
        mul
        leax    LN_OBJ,u
        abx
        lda     LO_OFF,x
        adda    LN_POS,u
        bcs     ox1
        cmpa    #WRAP
        blo     ox2
ox1     suba    #WRAP
ox2     rts

; otstep: the otter: across, or waiting to come
otstep  tst     oton
        bne     ot5
        ldd     ott
        subd    #1
        std     ott
        bne     ot9
        jsr     rnd             ; a row of the river, 3-7
        anda    #7
        cmpa    #5
        blo     ot1
        suba    #5
ot1     adda    #3
        sta     otr
        clrb
        bsr     objx            ; (U at its lane)
        inc     oton
        ldd     #0              ; against the flow: from the left if the lane
        tst     LN_V,u          ;   goes left
        bmi     ot2
        ldd     #SXMAX*256
ot2     std     otx
        rts
ot5     lda     otr
        clrb
        bsr     objx
        ldd     otx
        tst     LN_V,u
        bpl     ot6
        addd    #OTV            ; going right
        cmpd    #SXMAX*256
        bls     ot7
        bra     ot8
ot6     subd    #OTV
        bcs     ot8
ot7     std     otx
        rts
ot8     clr     oton            ; across: back in 4-8 seconds
        jsr     rnd
        tfr     a,b
        clra
        addd    #240
        std     ott
ot9     rts

; ladystep: the lady frog: on her log, or waiting to come
ladystep lda    ladon
        bne     la5
        ldd     ladt
        subd    #1
        std     ladt
        bne     la9
        ldd     #120            ; (no log near the left now: in 2 seconds)
        std     ladt
        jsr     rnd             ; one of the row's three logs
        anda    #3
        cmpa    #3
        blo     la1
        clra
la1     sta     ladk
        tfr     a,b
        lda     #LADROW
        bsr     objx
        cmpa    #40             ; all on the screen, near the left
        bhi     la9
        inc     ladon
        ldd     #LADMAX/2*256
        std     lado
        bra     la7
la5     cmpa    #2              ; on the frog
        beq     la9
        ldx     #lado           ; along her log
        ldy     #LADMAX*256
        ldd     #LADV
        lbsr    swing
la7     lda     #LADROW
        ldb     ladk
        bsr     objx
        adda    lado
        bcs     la8
        cmpa    #XMAX
        bhi     la8
        sta     ladx
        rts
la8     clr     ladon           ; taken off the screen
ladygone ldd    #LADGAP
        std     ladt
la9     rts

; critmeet: the frog against them: carry set if it is lost
critmeet lda    <fy             ; its row: where its middle is
        adda    #5
        tfr     a,b
        ldx     #LINEROW
        abx
        ldb     ,x
        stb     <ob_r
        cmpb    #MEDROW
        bne     cm2
        lda     <level          ; the middle's snake
        cmpa    #2
        blo     cm8
        lda     snx
        bra     cm6
cm2     tst     <fhop           ; the river: not in the air
        bne     cm8
        cmpb    #LSROW
        bne     cm3
        lda     lsx
        cmpa    #$FF
        beq     cm3
        bsr     cm6
        bcs     cm9
cm3     tst     oton
        beq     cm4
        ldb     <ob_r
        cmpb    otr
        bne     cm4
        lda     otx             ; the otter's 13 middle pixels
        ldb     #13
        bsr     crithit
        bcc     cm4
        lda     #2
        bra     cm7
cm4     lda     ladon
        cmpa    #1
        bne     cm8
        ldb     <ob_r
        cmpb    #LADROW
        bne     cm8
        lda     ladx            ; the lady: her middle 5 pixels
        inca
        ldb     #5
        bsr     crithit
        bcc     cm8
        lda     #2              ; she is on
        sta     ladon
        lda     #FX_LADY
        jsr     sfx
cm8     andcc   #$FE
        rts
cm6     ldb     #15             ; a snake's 15 middle pixels
        bsr     crithit
        bcc     cm8
        lda     #1
cm7     jsr     die
        orcc    #1
cm9     rts

; crithit: carry set if the frog (pixels fx+1 to fx+7) meets B pixels
; from A+1
crithit inca
        sta     <ob_x
        stb     <ob_w
        ldb     <fx
        incb
        clra
        std     <tmp
        jmp     overlap

; drawcrit: them, onto the page (their rows not marked: see mspr)
drawcrit lda    #2
        sta     <ms_nod
        lda     <level
        cmpa    #2
        blo     dc2
        lda     snx             ; the middle's snake (where, for restsnk)
        ldx     <bps
        lsra
        lsra
        sta     PS_SX,x
        lda     snx
        ldb     #SNY
        bsr     dcsnake
dc2     lda     lsx             ; the log's
        cmpa    #$FF
        beq     dc3
        ldb     #LSROW*ROWH+4
        bsr     dcsnake
dc3     tst     oton            ; the otter
        beq     dc4
        lda     otx
        sta     <ms_x
        lda     otr
        ldb     #ROWH
        mul
        addb    #2
        stb     <ms_y
        lda     sna
        lsra
        lsra
        anda    #1
        ldb     otr             ; its lane
        ldx     #LANEOF
        ldb     b,x
        pshs    a
        lda     #LN_SIZE
        mul
        addd    #LANES
        tfr     d,x
        puls    a
        tst     LN_V,x          ; heading right if its lane goes left
        bpl     dc3a
        adda    #2
dc3a    adda    #MK_OTTER1
        jsr     mspr
dc4     lda     ladon           ; the lady, on her log
        cmpa    #1
        bne     dc9
        lda     ladx
        sta     <ms_x
        lda     #LADROW*ROWH+1
        sta     <ms_y
        lda     #MK_L_SIT_LEFT
        tst     ladw
        beq     dc4a
        lda     #MK_L_SIT_RIGHT
dc4a    jmp     mspr
dc9     rts
; dcsnake: a snake at x A, line B, heading as the middle's (snd) or the
; log's (lsd) by which line
dcsnake sta     <ms_x
        stb     <ms_y
        lda     sna
        lsra
        lsra
        lsra
        anda    #1
        ldx     #snd
        cmpb    #SNY
        beq     dcs1
        ldx     #lsd
dcs1    tst     ,x
        beq     dcs2
        adda    #2
dcs2    adda    #MK_SNAKE1
        jmp     mspr
