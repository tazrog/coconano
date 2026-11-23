; ===========================================================================
; draw3.asm -- the CoCo 3 edition's HUD, messages and moving things, drawn
; on the screen being drawn (from game.asm, whose rules both editions share)
; ===========================================================================

; ---------------------------------------------------------------------------
; the HUD: the score and lives on the left, the files left on the right

drawhud lda     #2
        sta     <t0
        lda     #HUDH
        sta     <t1
        ldy     #HUDL
        clra
        lbsr    boxclr
        ldy     #HUDR
        clra
        lbsr    boxclr
        ; the score: six figures, then x and the lives
        ldu     #MSGTXT
        ldx     #score
        ldb     #3
dh1     lda     ,x
        lsra
        lsra
        lsra
        lsra
        adda    #'0'
        sta     ,u+
        lda     ,x+
        anda    #15
        adda    #'0'
        sta     ,u+
        decb
        bne     dh1
        lda     #' '
        sta     ,u+
        lda     #'X'
        sta     ,u+
        lda     <lives
        adda    #'0'
        sta     ,u+
        clr     ,u
        ldx     #MSGTXT
        ldy     #HUDL
        lda     #12
        sta     <t3
        lda     #2
        ldb     #1
        lbsr    boxtext
        ; the files
        ldx     #s_files
        ldu     #MSGTXT
dh2     lda     ,x+
        sta     ,u+
        bne     dh2
        lda     <files
        lbsr    dec2
        stx     MSGTXT+6
        ldx     #MSGTXT
        ldy     #HUDR
        lda     #6
        sta     <t3
        lda     #12
        ldb     #1
        lbsr    boxtext
        rts

; showmsg: X = the text, A = how long ($FF: until taken down)
showmsg pshs    d,x,y
        sta     <msgt
        lda     #4
        sta     <t0
        lda     #MSGH
        sta     <t1
        ldy     #MSGB
        clra
        lbsr    boxclr
        ; centred: (128 - 6 * length) / 2
        clrb
sm1     tst     b,x
        beq     sm2
        incb
        bra     sm1
sm2     lda     #6
        mul
        negb
        addb    #128
        lsrb
        tfr     b,a
        ldb     #2
        ldy     #MSGB
        pshs    a
        lda     #12
        sta     <t3
        puls    a
        lbsr    boxtext
        puls    d,x,y,pc

; ---------------------------------------------------------------------------
; drawing everything that moves, on the screen being drawn

; vis: D = a sprite's top line: C clear if it is on the screen
vis     addd    #32
        subd    <camy
        cmpd    #192+32
        bhs     vs9
        andcc   #$FE
        rts
vs9     orcc    #1
        rts

drawall ; the lamp coming down
        tst     <fll
        beq     da_1
        lda     <flx
        sta     <sx
        ldd     <fly
        std     <sy
        bsr     vis
        bcs     da_1
        lda     <flx
        anda    #1
        tfr     a,b
        lda     #S_LAMP
        lbsr    drawspr
da_1    ; the agents
        ldx     #ENEMY
da_2    lda     E_ST,x
        lbeq    da_8
        cmpa    #1
        bne     da_3
        ldb     E_T,x
        cmpb    #9
        lbhs    da_8            ; (still behind the door)
        clra
        bra     da_6
da_3    cmpa    #3
        bne     da_4
        lda     <frame
        anda    #2
        lbne    da_8
        lda     #6
        bra     da_6
da_4    lda     #4
        tst     E_J,x
        bne     da_6
        lda     #3
        tst     E_DK,x
        bne     da_6
        lda     #5
        tst     E_AN,x
        bne     da_6
        clra
        tst     E_T,x           ; walking
        beq     da_6
        lda     E_X,x
        ldb     E_D,x
        lbsr    walkf
da_6    adda    #S_AGENT0
        sta     <t5
        lda     E_X,x
        sta     <sx
        ldd     E_F,x
        subd    #23
        subb    E_JY,x
        sbca    #0
        std     <sy
        bsr     vis
        bcs     da_8
        ldb     E_D,x
        lslb
        lda     E_X,x
        anda    #1
        pshs    a
        addb    ,s+
        lda     <t5
        pshs    x
        lbsr    drawspr
        puls    x
da_8    leax    16,x
        cmpx    #ENEMY+NENEMY*16
        lblo    da_2
        ; the spy
        lda     <pls
        cmpa    #PS_DOOR
        beq     da_20
        cmpa    #PS_EXIT
        beq     da_20
        cmpa    #PS_CLEAR
        beq     da_20
        lda     <plinv
        beq     da_10
        lda     <frame
        anda    #2
        bne     da_20
da_10   lda     #S_SPY6
        ldb     <pls
        cmpb    #PS_DEAD
        beq     da_12
        cmpb    #PS_OVER
        beq     da_12
        lda     #S_SPY4
        tst     <plj
        bne     da_12
        lda     #S_SPY3
        tst     <pldk
        bne     da_12
        lda     #S_SPY5
        tst     <plsh
        bne     da_12
        lda     #S_SPY0
        tst     <planim
        beq     da_12
        lda     <plx
        ldb     <pld
        lbsr    walkf
        adda    #S_SPY0
da_12   sta     <t5
        lda     <plx
        sta     <sx
        ldd     <plf
        subd    #23
        subb    <pljy
        sbca    #0
        std     <sy
        ldb     <pld
        lslb
        lda     <plx
        anda    #1
        pshs    a
        addb    ,s+
        lda     <t5
        lbsr    drawspr
da_20   ; the shots
        ldx     #SHOTS
da_21   lda     B_ON,x
        beq     da_22
        lda     B_X,x
        sta     <sx
        ldd     B_Y,x
        std     <sy
        lbsr    vis
        bcs     da_22
        lda     B_X,x
        anda    #1
        tfr     a,b
        lda     #S_BULLET
        pshs    x
        lbsr    drawspr
        puls    x
da_22   leax    8,x
        cmpx    #SHOTS+NSHOTS*8
        blo     da_21
        ; the HUD
        lda     #2
        sta     <t0
        lda     #HUDH
        sta     <t1
        lda     #2
        sta     <tx
        ldy     #HUDL
        ldd     <camy
        addd    #2
        lbsr    putbox
        lda     #2
        sta     <t0
        lda     #94
        sta     <tx
        ldy     #HUDR
        ldd     <camy
        addd    #2
        lbsr    putbox
        ; a message
        tst     <msgt
        beq     da_30
        lda     #4
        sta     <t0
        lda     #MSGH
        sta     <t1
        lda     #32
        sta     <tx
        ldy     #MSGB
        ldd     <camy
        addd    #70
        lbsr    putbox
da_30   rts
