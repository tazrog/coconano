; ===========================================================================
; input.asm -- the controls
;
; Read at every field sync (readin, from fspoll), and handed to the rules a
; step at a time (rinput).  As the arcade game's four-way stick:
;
;   keyboard:  the arrows hop; SPACE (or ENTER) starts a game; C swaps
;              blue and orange (for a Nano set to artifact phase B)
;   sticks:    the right stick hops, its button starts a game
;
; A press is counted when it goes down, so a tap between two steps still
; hops, and a tap hops once however long it is down (the Nano's keyboard
; holds every key 40 ms or more).  Held on past HREP0 steps it hops on,
; a hop each HREP1 steps.
; ===========================================================================
JLO     equ     20*4+2          ; the stick's thresholds on the DAC: under JLO
JHI     equ     44*4+2          ;   is one way, at or over JHI the other
HREP0   equ     20              ; a way held: steps before it hops again,
HREP1   equ     8               ;   then steps between those hops

; readin: the keys and sticks now; the presses since the last step counted
readin  clr     <kuh            ; held now: up, down, left, right, fire, C
        clr     <kdh
        clr     <klh
        clr     <krh
        clr     <kfh
        clr     <kxh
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
        lda     #$F7            ; column 3: up (row 3), C (row 0)
        sta     PIA0B
        lda     PIA0A
        coma
        bita    #$08
        beq     rk1
        inc     <kuh
rk1     tst     <kbtn           ; (rows 0 and 1 are not to be trusted while a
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
rk7     lda     #$FE            ; column 0: ENTER (row 6)
        sta     PIA0B
        lda     PIA0A
        bita    #$40
        bne     ri8
        inc     <kfh
ri8     lda     #$FF
        sta     PIA0B
        ; the presses: gone down since the last field
        ldx     #kuh
        ldu     #kup
        ldy     #kuc
        ldb     #6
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

; jread: the right stick's X and Y, each against two levels on the DAC.
; The sound is switched off from the DAC for it (with PB1 an input the
; Nano's audio holds still), and the sample the ring is at put back after.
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
jr3     lda     #CRA_X
        sta     PIA0CA
        lda     ,x
        anda    #$FE            ; (not a band's mark)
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

; rinput: the controls for this step of the rules: cdir, the way to hop
; (-1 none, 0 up, 1 right, 2 down, 3 left): a way pressed since the last
; step first, else one held; and cfire, presses of fire, cswap of C
rinput  ldb     #$FF
        tst     <kuc
        beq     rn1
        clr     <kuc
        ldb     #0
rn1     tst     <krc
        beq     rn2
        clr     <krc
        ldb     #1
rn2     tst     <kdc
        beq     rn3
        clr     <kdc
        ldb     #2
rn3     tst     <klc
        beq     rn4
        clr     <klc
        ldb     #3
rn4     tstb
        bmi     rn4a
        lda     #HREP0          ; pressed: the hop, then a wait if it is held
        sta     <hrep
        bra     rn9
rn4a    tst     <kuh            ; none pressed: one held?
        beq     rn5
        lda     #0
        bra     rn8
rn5     tst     <krh
        beq     rn6
        lda     #1
        bra     rn8
rn6     tst     <kdh
        beq     rn7
        lda     #2
        bra     rn8
rn7     tst     <klh
        beq     rn9
        lda     #3
rn8     dec     <hrep           ; held long enough: it hops on
        bne     rn9
        tfr     a,b
        lda     #HREP1
        sta     <hrep
rn9     stb     <cdir
        lda     <kfc
        sta     <cfire
        clr     <kfc
        lda     <kxc
        sta     <cswap
        clr     <kxc
        lda     <kfh
        sta     <cfh
        rts
