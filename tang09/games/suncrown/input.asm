; ===========================================================================
; input.asm -- the keyboard (the game is played on it alone)
;
;   arrows      walk
;   SPACE or A  the sword
;   B, Z or X   the thing chosen for B
;   ENTER       the things carried (and, on the screens between, go on)
;
; Read at every field sync (readin, from fspoll), and handed to the rules a
; step at a time (rinput).  A press is counted when the key goes down, so a
; tap between two steps still counts.
; ===========================================================================

; readin: the keys now; the presses since the last step counted.  (Never
; CLR PIA0B: the 6809's CLR reads it first, and reading $FF02 clears the
; field sync's flag.)
readin  clr     <kuh
        clr     <kdh
        clr     <klh
        clr     <krh
        clr     <kah
        clr     <kbh
        clr     <kmh
        clr     <kany
        clra                    ; any key at all?
        sta     PIA0B
        lda     PIA0A
        coma
        anda    #$7F
        lbeq    ri8
        inc     <kany
        lda     #$F7            ; column 3: up (row 3)
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk1
        inc     <kuh
rk1     lda     #$EF            ; column 4: down
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk2
        inc     <kdh
rk2     lda     #$DF            ; column 5: left
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk3
        inc     <klh
rk3     lda     #$BF            ; column 6: right
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk4
        inc     <krh
rk4     lda     #$7F            ; column 7: the space bar
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk5
        inc     <kah
rk5     lda     #$FD            ; column 1: A (row 0)
        sta     PIA0B
        lda     PIA0A
        bita    #$01
        bne     rk6
        inc     <kah
rk6     lda     #$FB            ; column 2: B (row 0), Z (row 3)
        sta     PIA0B
        lda     PIA0A
        bita    #$01
        bne     rk7
        inc     <kbh
rk7     bita    #$08
        bne     rk8
        inc     <kbh
rk8     lda     #$FE            ; column 0: X (row 3), ENTER (row 6)
        sta     PIA0B
        lda     PIA0A
        bita    #$08
        bne     rk9
        inc     <kbh
rk9     bita    #$40
        bne     ri8
        inc     <kmh
ri8     lda     #$FF
        sta     PIA0B
        lda     <kah            ; the presses: gone down since the last field
        beq     rp1
        tst     <kap
        bne     rp1
        inc     <kac
rp1     lda     <kah
        sta     <kap
        lda     <kbh
        beq     rp2
        tst     <kbp
        bne     rp2
        inc     <kbc
rp2     lda     <kbh
        sta     <kbp
        lda     <kmh
        beq     rp3
        tst     <kmp
        bne     rp3
        inc     <kmc
rp3     lda     <kmh
        sta     <kmp
        rts

; rinput: the controls for this step of the rules: across and down (-1, 0,
; 1; down and right are 1), and the presses
rinput  clra
        ldb     <krh
        beq     rn1
        inca
rn1     ldb     <klh
        beq     rn2
        deca
rn2     sta     <cx_
        clra
        ldb     <kdh
        beq     rn3
        inca
rn3     ldb     <kuh
        beq     rn4
        deca
rn4     sta     <cy_
        lda     <kac
        sta     <ca_
        clr     <kac
        lda     <kbc
        sta     <cb_
        clr     <kbc
        lda     <kmc
        sta     <cm_
        clr     <kmc
        rts
