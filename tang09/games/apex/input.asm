; ===========================================================================
; input.asm -- the controls
;
; Read at every field sync (readin, from fspoll), and handed to the rules a
; step at a time (rinput):
;
;   keyboard:  left and right steer (harder the longer they are held), up
;              is the throttle, down the brake, the space bar changes gear
;              (and starts a game, as ENTER does)
;   sticks:    the right stick steers as far as it is pushed across; its
;              button is the throttle; pushed up it is in HI, pulled down
;              in LO, as the arcade's lever
;
; A press is counted when it goes down, so a tap between two steps still
; counts once.
; ===========================================================================
JLO     equ     16*4+2          ; the stick's thresholds up and down on the DAC:
JHI     equ     48*4+2          ;   under JLO is up, at or over JHI down

; readin: the keys and sticks now; the presses since the last step counted
readin  ldx     #kgh            ; held now: none
        ldb     #7
rd0     clr     ,x+
        decb
        bne     rd0
        lda     #$FF            ; the sticks' buttons: no column down
        sta     PIA0B
        lda     PIA0A
        coma
        anda    #3
        sta     <kbtn           ; (a button down reads as keys in rows 0-1)
        beq     ri0
        inc     <kfh
ri0     tst     <joymode
        beq     ri2
        jsr     jread
ri2     clra                    ; any key at all?  (never CLR PIA0B: the
        sta     PIA0B           ;   6809's CLR reads it first, and reading
                                ;   $FF02 clears the field sync's flag)
        lda     PIA0A
        coma
        anda    #$7F
        beq     ri8
        lda     #$F7            ; column 3: up (row 3)
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk1
        inc     <kgh
rk1     lda     #$EF            ; column 4: down
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk3
        inc     <kbh
rk3     lda     #$DF            ; column 5: left
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk4
        inc     <klh
rk4     lda     #$BF            ; column 6: right
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk5
        inc     <krh
rk5     lda     #$7F            ; column 7: the space bar
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk6
        inc     <ksh
rk6     lda     #$FE            ; column 0: ENTER (row 6)
        sta     PIA0B
        lda     PIA0A
        bita    #$40
        bne     ri8
        inc     <keh
ri8     lda     #$FF
        sta     PIA0B
        ; the presses: gone down since the last field
        ldx     #kgh
        ldu     #kgp
        ldy     #kgc
        ldb     #7
ri9     lda     ,x+
        beq     ri9a
        tst     ,u
        bne     ri9a
        inc     ,y
ri9a    sta     ,u+
        leay    1,y
        decb
        bne     ri9
        rts

; jread: the right stick: across to six bits, up and down against two
; levels, on the DAC.  The sound is switched off from the DAC for it (with
; PB1 an input the Nano's audio holds still); the interrupt, which writes
; the DAC every line, is held off only from each level written to its
; comparison read, so no line goes uncounted.
jread   lda     #$34
        sta     PIA1CB
        clr     <jx             ; across: a bit at a time, the top first
        lda     #32
        sta     <jbit
jr1     lda     <jx
        ora     <jbit
        tfr     a,b
        asla
        asla
        ora     #2
        orcc    #$10
        sta     DAC
        lda     PIA0A           ; bit 7: the stick at or over it
        andcc   #$EF
        tsta
        bpl     jr2
        stb     <jx
jr2     lsr     <jbit
        bne     jr1
        lda     #CRA_Y          ; up and down
        sta     PIA0CA
        clr     <jy
        lda     #JLO
        orcc    #$10
        sta     DAC
        ldb     PIA0A
        lda     #JHI
        sta     DAC
        lda     PIA0A
        andcc   #$EF
        tsta
        bpl     jr3
        dec     <jy             ; pulled down
        bra     jr4
jr3     tstb
        bmi     jr4
        inc     <jy             ; pushed up
jr4     lda     #CRA_X
        sta     PIA0CA
        lda     #$3C
        sta     PIA1CB
        rts

; rinput: the controls for this step of the rules
rinput  lda     <ksteer         ; the keys' steering builds up while held
        tst     <klh
        beq     rs1
        tsta
        ble     rs0
        clra
rs0     cmpa    #-12
        ble     rs4
        deca
        bra     rs4
rs1     tst     <krh
        beq     rs3
        tsta
        bge     rs2
        clra
rs2     cmpa    #12
        bge     rs4
        inca
        bra     rs4
rs3     clra
rs4     sta     <ksteer
        beq     rs6
        bmi     rs5
        adda    #3              ; a quarter, away from 0: 1-3
        lsra
        lsra
        bra     rs9
rs5     nega
        adda    #3
        lsra
        lsra
        nega
        bra     rs9
rs6     tst     <joymode        ; no keys: the stick, as far as it is pushed
        beq     rs9
        lda     <jx
        suba    #32
        pshs    cc
        bpl     rs7
        nega
rs7     adda    #2              ; (|d| + 2) / 7: 0 to 5 or so
        ldb     #37
        mul
        cmpa    #3
        bls     rs8
        lda     #3
rs8     puls    cc
        bpl     rs9
        nega
rs9     sta     <csteer
        lda     <kgh            ; the throttle: up, or a stick's button
        ora     <kfh
        sta     <cgas
        lda     <kbh
        sta     <cbrk
        clr     <cgear          ; the gears: the space bar the other one,
        tst     <ksc
        beq     rg1
        lda     #3
        sta     <cgear
rg1     tst     <joymode        ;   the stick up HI, down LO
        beq     rg3
        lda     <jy
        beq     rg3
        bmi     rg2
        lda     #2
        sta     <cgear
        bra     rg3
rg2     lda     #1
        sta     <cgear
rg3     lda     <ksc            ; start: the space bar, ENTER, a button
        ora     <kec
        ora     <kfc
        sta     <cstart
        lda     <klc
        sta     <cleft
        lda     <krc
        sta     <cright
        ldx     #kgc            ; the presses: counted
        ldb     #7
rg4     clr     ,x+
        decb
        bne     rg4
        rts
