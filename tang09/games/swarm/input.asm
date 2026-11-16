; ===========================================================================
; input.asm -- the controls
;
; Read at every field sync (readin, from fspoll), and handed to the rules a
; step at a time (rinput).  The arcade game had a two-way stick for up and
; down, and buttons for thrust, reverse, fire, smart bomb and hyperspace; here
; the ship flies the way it is pushed (pushed the other way it turns round,
; as reverse did), and:
;
;   keyboard:  up/down arrows climb and dive, left/right fly that way,
;              SPACE fires, S (or B, or ENTER) a smart bomb, H hyperspace
;   sticks:    the right stick flies the ship and its button fires; the left
;              stick's button is the smart bomb and pushing it up hyperspace
;              (and the keys still work as well)
;
; A press is counted when it goes down, so a tap between two steps of the
; rules still fires.
; ===========================================================================
JLO     equ     20*4+2          ; the stick's thresholds on the DAC: under JLO
JHI     equ     44*4+2          ;   is one way, at or over JHI the other

; readin: the keys and sticks now; the presses since the last step counted
readin  clr     <kuh            ; held now: up, down, left, right
        clr     <kdh
        clr     <klh
        clr     <krh
        clr     <kfh            ; ... and the buttons
        clr     <kbh
        clr     <khh
        clr     <kxh            ;   (the C key's too)
        lda     #$FF            ; the sticks' buttons: no column down
        sta     PIA0B
        lda     PIA0A
        coma
        anda    #3
        sta     <kbtn           ; (a button down reads as keys in rows 0-1)
        tst     <joymode
        beq     ri2
        bita    #1
        beq     ri1
        inc     <kfh            ; the right stick's button fires
ri1     bita    #2
        beq     ri1a
        inc     <kbh            ; the left's is the smart bomb
ri1a    jsr     jread
ri2     clra                    ; any key at all?  (never CLR PIA0B: the
        sta     PIA0B           ;   6809's CLR reads it first, and reading
                                ;   $FF02 clears the field sync's flag)
        lda     PIA0A
        coma
        anda    #$7F
        beq     ri8
        ; each column wanted read once: a key down reads 0 on its row
        lda     #$F7            ; column 3: up (row 3), S (row 2), C (row 0)
        sta     PIA0B
        lda     PIA0A
        coma
        bita    #$08
        beq     rk1
        inc     <kuh
rk1     bita    #$04
        beq     rk2
        inc     <kbh
rk2     tst     <kbtn           ; (rows 0 and 1 are not to be trusted while a
        bne     rk3             ;   stick's button is down: it pulls them low)
        bita    #$01
        beq     rk3
        inc     <kxh
rk3     lda     #$EF            ; column 4: down
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk4
        inc     <kdh
rk4     lda     #$DF            ; column 5: left
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk5
        inc     <klh
rk5     lda     #$BF            ; column 6: right
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk6
        inc     <krh
rk6     lda     #$7F            ; column 7: the space bar
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk7
        inc     <kfh
rk7     lda     #$FE            ; column 0: H (row 1), ENTER (row 6)
        sta     PIA0B
        lda     PIA0A
        bita    #$40
        bne     rk8
        inc     <kbh
rk8     tst     <kbtn
        bne     ri8
        bita    #$02
        bne     rk9
        inc     <khh
rk9     lda     #$FB            ; column 2: B (row 0)
        sta     PIA0B
        lda     PIA0A
        bita    #$01
        bne     ri8
        inc     <kbh
ri8     lda     #$FF
        sta     PIA0B
        ; the presses: a button gone down since the last field
        lda     <kfh
        beq     ri8a
        tst     <kfp
        bne     ri8a
        lda     <kfc
        cmpa    #3
        bhs     ri8a
        inc     <kfc
ri8a    lda     <kfh
        sta     <kfp
        lda     <kbh
        beq     ri8b
        tst     <kbp
        bne     ri8b
        inc     <kbc
ri8b    lda     <kbh
        sta     <kbp
        lda     <khh
        beq     ri8c
        tst     <khp
        bne     ri8c
        inc     <khc
ri8c    lda     <khh
        sta     <khp
        lda     <kxh            ; (the C key, on the title: the colours swapped)
        beq     ri8d
        tst     <kxp
        bne     ri8d
        inc     <kxc
ri8d    lda     <kxh
        sta     <kxp
        rts

; jread: the right stick's X and Y, and the left stick's Y, each against two
; levels on the DAC.  The sound is switched off from the DAC for it (with
; PB1 an input the Nano's audio holds still: silent), and the sample the
; ring is at put back after.
jread   orcc    #$10
        lda     #$34
        sta     PIA1CB
        ldb     IRQ_RP
        ldx     #RING
        abx
        bsr     jaxis           ; the right stick's X (SEL1 low, SEL2 low)
        beq     jr1
        bmi     jr0
        inc     <klh            ; pushed left
        bra     jr1
jr0     inc     <krh
jr1     lda     #CRA_Y          ; its Y
        sta     PIA0CA
        bsr     jaxis
        beq     jr3
        bmi     jr2
        inc     <kuh
        bra     jr3
jr2     inc     <kdh
jr3     lda     #CRB_L          ; the left stick's Y
        sta     PIA0CB
        bsr     jaxis
        ble     jr4
        inc     <khh            ; pushed up: hyperspace
jr4     lda     #CRB_R
        sta     PIA0CB
        lda     #CRA_X
        sta     PIA0CA
        lda     ,x
        sta     DAC
        lda     #$3C
        sta     PIA1CB
        andcc   #$EF
        rts
; jaxis: 1 under JLO (left, up), $FF at or over JHI (right, down), else 0
jaxis   lda     #JLO
        sta     DAC
        ldb     PIA0A           ; bit 7: at or over JLO
        lda     #JHI
        sta     DAC
        lda     PIA0A           ; bit 7: at or over JHI
        bmi     ja1
        tstb
        bmi     ja2
        lda     #1
        rts
ja1     lda     #$FF
        rts
ja2     clra
        rts

; rinput: the controls for this step of the rules
rinput  clra
        ldb     <krh            ; across: -1 left, 1 right, 0 neither or both
        beq     rn1
        inca
rn1     ldb     <klh
        beq     rn2
        deca
rn2     sta     <cx_
        clra
        ldb     <kdh            ; up and down likewise (1 down)
        beq     rn3
        inca
rn3     ldb     <kuh
        beq     rn4
        deca
rn4     sta     <cy_
        lda     <kfc            ; the presses since the last step
        sta     <cfire
        clr     <kfc
        lda     <kbc
        sta     <cbomb
        clr     <kbc
        lda     <khc
        sta     <chyp
        clr     <khc
        lda     <kxc
        sta     <cswap
        clr     <kxc
        lda     <kfh            ; fire held (the menus' "any button")
        sta     <cfh
        rts
