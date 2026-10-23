; ===========================================================================
; hiscore.asm -- the best ten scores, the initials, and the title's turns
;
; As the arcade's: a score good enough for the ten best asks for three
; letters (GREAT SCORE / ENTER YOUR INITIALS), changed with the right hand's
; control and taken with the fire button.  The title takes turns, eight
; seconds each, over the battlefield driving itself: the name flying up out
; of the distance with PRESS FIRE, then the ten best with the bonus tanks.
; (They are kept until the power goes off.)
; ===========================================================================
GS_INIT equ     4
HS_SIZE equ     6               ; score (3, BCD), initials (3)
NHS     equ     10
ATURN   equ     120             ; the title's turns: frames each

; hsinit: the table as it starts
hsinit  ldx     #HSDEF
        ldu     #HSTAB
        ldb     #NHS*HS_SIZE
hi1     lda     ,x+
        sta     ,u+
        decb
        bne     hi1
        ldd     HSTAB           ; the high score shown: the best
        std     <hiscore
        lda     HSTAB+2
        sta     <hiscore+2
        rts

; hsplace: carry set if the score is in the ten best: X its place, the
; ones below moved down a place to make room
hsplace ldx     #HSTAB
        ldb     #NHS
hq1     lda     <score
        cmpa    ,x
        bhi     hq2
        blo     hq1a
        lda     <score+1
        cmpa    1,x
        bhi     hq2
        blo     hq1a
        lda     <score+2
        cmpa    2,x
        bhi     hq2
hq1a    leax    HS_SIZE,x
        decb
        bne     hq1
        andcc   #$FE
        rts
hq2     stx     <tmp            ; move the rest down, from the bottom
        ldu     #HSTAB+(NHS-1)*HS_SIZE
hq3     cmpu    <tmp
        bls     hq4
        ldd     -HS_SIZE,u
        std     ,u
        ldd     -HS_SIZE+2,u
        std     2,u
        ldd     -HS_SIZE+4,u
        std     4,u
        leau    -HS_SIZE,u
        bra     hq3
hq4     ldx     <tmp
        ldd     <score
        std     ,x
        lda     <score+2
        sta     2,x
        lda     #1              ; "A", then two spaces
        sta     3,x
        clr     4,x
        clr     5,x
        orcc    #1
        rts

; gameover: after GAME OVER: the initials if it is one of the best, else
; the title
gameover
        jsr     hsplace
        bcc     go1
        stx     <hsat
        clr     <icur
        clr     <irep
        lda     #GS_INIT
        sta     <gstate
        lda     #SN_FANFARE
        jsr     snd
        rts
go1     jmp     newgame

; r_init: the initials: the right tread forward or back changes the letter
; (held, it goes on changing), fire takes it
r_init  jsr     engine
        ldx     <hsat
        lda     <icur
        leax    a,x
in0     lda     <ktap           ; taps since the last step first: a letter on
        beq     in0f            ;   (or back) for each
        bmi     in0a
        dec     <ktap
        lda     #1
        bra     in0c
in0a    inc     <ktap
        lda     #$FF
in0c    jsr     lstep
        lda     #8              ; (held, it goes on by itself after a while)
        sta     <irep
        bra     in0
in0f    lda     <kfire          ; then fire: the letter taken
        beq     in0b
        tst     <kfirep
        bne     in0b
        inc     <icur
        lda     <icur
        cmpa    #3
        blo     inxa
        ldd     HSTAB           ; all three: the best shown is the table's
        std     <hiscore
        lda     HSTAB+2
        sta     <hiscore+2
        jmp     newgame
inxa    lda     #1              ; the next starts at A
        sta     4,x
        rts
in0b    lda     <krt
        bne     in1
        clr     <irep
        rts
in1     tst     <irep
        beq     in2
        dec     <irep
        rts
in2     lda     #3
        sta     <irep
        lda     <krt
; lstep: the letter at X on one (A 1) or back one (A $FF): space, A-Z
lstep   sta     <tmp
        lda     3,x
        tst     <tmp
        bmi     ls3
        inca
        cmpa    #27
        blo     ls4
        clra
        bra     ls4
ls3     deca
        bpl     ls4
        lda     #26
ls4     sta     3,x
        rts

; ---------------------------------------------------------------------------
; the words over the view, by the state: called from overlay
; the title: its turns
otitle  lda     <atim
        cmpa    #ATURN
        bhs     ot5
        ; the name, flying up out of the distance (its first 24 frames)
        cmpa    #24
        bls     ot1
        lda     #24
ot1     asla                    ; the scale, 0..48: sixteenths of a unit,
        sta     <lsc            ;   three pixels at the end
        ldx     #LOGO
ot2     lda     ,x
        cmpa    #$80
        beq     ot4
        pshs    x
        ldb     <lsc
        jsr     smul8
        jsr     asr4
        addd    #128
        std     <px0
        ldx     ,s
        lda     1,x
        ldb     <lsc
        jsr     smul8
        jsr     asr4
        addd    #LOGO_Y
        std     <py0
        ldx     ,s
        lda     2,x
        ldb     <lsc
        jsr     smul8
        jsr     asr4
        addd    #128
        std     <px1
        ldx     ,s
        lda     3,x
        ldb     <lsc
        jsr     smul8
        jsr     asr4
        addd    #LOGO_Y
        std     <py1
        jsr     line16
        jsr     mix
        puls    x
        leax    4,x
        bra     ot2
ot4     lda     <atim           ; then the words
        cmpa    #24
        blo     ot8
        ldx     #s_press
        lda     #88
        ldb     #126
        jsr     stext
        ldx     #s_keys
        lda     #52
        ldb     #160
        jsr     stext
        ldx     #s_copy
        lda     #92
        ldb     #176
        jsr     stext
        lda     #126
        ldb     #182
        rts
ot8     lda     #$FF            ; (the lines saw to their own)
        clrb
        rts
ot5     ldx     #s_hihead       ; the ten best
        lda     #10
        ldb     #54
        jsr     btext
        ldx     #HSTAB
        lda     #70
        sta     >hsrow
        lda     #1
        sta     >hsnum
ot6     pshs    x
        jsr     hsline
        ldx     #HSBUF
        lda     #84
        ldb     >hsrow
        jsr     stext
        puls    x
        leax    HS_SIZE,x
        lda     >hsrow
        adda    #8
        sta     >hsrow
        inc     >hsnum
        lda     >hsnum
        cmpa    #NHS
        bls     ot6
        ldx     #s_bonus
        lda     #64
        ldb     #156
        jsr     stext
        ldx     #s_press
        lda     #88
        ldb     #172
        jsr     stext
        lda     #54
        ldb     #178
ot9     rts

; hsline: the line for the entry at X, numbered hsnum: "10  ABC  123000"
hsline  ldu     #HSBUF
        lda     >hsnum
        cmpa    #10
        blo     hl1
        lda     #C_0+1
        sta     ,u+
        lda     #C_0
        bra     hl2
hl1     clr     ,u+
        adda    #C_0
hl2     sta     ,u+
        clr     ,u+
        clr     ,u+
        lda     3,x
        sta     ,u+
        lda     4,x
        sta     ,u+
        lda     5,x
        sta     ,u+
        clr     ,u+
        clr     ,u+
        stu     <tmp4
        jsr     figures         ; (into FIGBUF)
        ldu     <tmp4
        ldx     #FIGBUF
hl3     lda     ,x+
        sta     ,u+
        cmpa    #$FF
        bne     hl3
        rts

; oinit: the initials' screen
oinit   ldx     #s_great
        lda     #10
        ldb     #58
        jsr     btext
        ldx     #s_enter
        lda     #90
        ldb     #76
        jsr     stext
        ldx     <hsat           ; the three letters, the one being set
        ldb     #0              ;   flashing
oi1     pshs    b,x
        cmpb    <icur
        bne     oi2
        lda     <nframe+1
        bita    #4
        bne     oi3
oi2     lda     3,x
        sta     <tmp4
        lda     #$FF
        sta     <tmp4+1
        ldx     #tmp4
        lda     ,s
        asla
        adda    #13
        ldb     #92
        jsr     btext
oi3     puls    b,x
        leax    1,x
        incb
        cmpb    #3
        blo     oi1
        ldx     #s_change
        lda     #36
        ldb     #120
        jsr     stext
        ldx     #s_select
        lda     #60
        ldb     #130
        jsr     stext
        lda     #58
        ldb     #134
        rts

asr4    asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        rts
