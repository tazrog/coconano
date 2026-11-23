; ===========================================================================
; main.asm -- TOWER SPY: the machine set up, the title, the frame loop
; ===========================================================================

main    sta     $FFD9           ; 1.79 MHz
        ; everything black while the screen changes over
        ldx     #PALET
mn1     clr     ,x+
        cmpx    #PALET+16
        blo     mn1
        lda     #$5C            ; the GIME's own modes, the MMU, its FIRQ,
        sta     INIT0           ;   $FE00 page fixed
        lda     #$20            ; the timer on 3.58 MHz, task 0
        sta     INIT1
        clr     IRQEN
        clr     FIRQEN
        lda     #$80            ; graphics, a line each
        sta     VMODE
        lda     #$1A            ; 192 lines, 128 bytes, 16 colours
        sta     VRES
        clr     VBORD
        clr     VSCRL
        clr     VHOFF
        ldd     #0
        std     VOFF
        ; the PIAs: the field IRQ on, the sound from the DAC
        lda     #$34
        sta     PIA0AC
        lda     #$35
        sta     PIA0BC
        lda     #$34
        sta     PIA1AC
        lda     #$3C
        sta     PIA1BC
        lda     PIA0A
        lda     PIA0B
        ; the variables
        ldx     #$1000
mn2     clr     ,x+
        cmpx    #$1C00
        blo     mn2
        lda     #1
        sta     <lfsr
        ldd     #$ACE1
        std     <rnd
        ldd     #RL0
        std     <rlp0
        ldd     #RL1
        std     <rlp1
        ldd     #$5000          ; a high score to beat: 5,000
        std     <hisc+1
        ; the interrupts
        lda     #$7E            ; (JMP)
        sta     FIRQV
        sta     IRQV
        ldx     #firqh
        stx     FIRQV+1
        ldx     #irqh
        stx     IRQV+1
        ldd     #SNDTMR
        stb     TMRLO
        sta     TMRHI
        lda     #$20            ; FIRQ on the timer
        sta     FIRQEN
        andcc   #$AF
        ; fall into the title

; ---------------------------------------------------------------------------
title   lds     #STACK
        lbsr    hush
        lda     #3
        lbsr    setpal
        lbsr    waitvb
        lbsr    waitvb
        clr     <back
        lda     #SCRB0
        sta     <bufblk
        ldd     #0
        std     <camy
        std     <flipoff
        lda     #1
        sta     <flipreq
        lbsr    drawtitle
        lbsr    fadein
        ldx     #t_title
        lbsr    playtune
        clr     <joyo
        lda     #$FF
        sta     <joyo           ; (keys held from before do not count)
tl1     lbsr    waitvb
        lbsr    readjoy
        lda     <joyp
        bita    #J_FIRE|J_START|J_JUMP
        bne     tl3
        ; C: RGB or composite colours
        lda     #$F7
        sta     PIA0B
        lda     PIA0A
        bita    #1
        bne     tl2
        tst     <t5
        bne     tl1
        lda     #1
        sta     <t5
        lda     <cmpmode
        eora    #1
        sta     <cmpmode
        clra
        lbsr    setpal
        bra     tl1
tl2     clr     <t5
        bra     tl1
tl3     ; a game
        lbsr    hush
        clr     <score
        clr     <score+1
        clr     <score+2
        clr     <lastsc
        lda     #3
        sta     <lives
        clr     <level

; ---------------------------------------------------------------------------
newlev  lds     #STACK
        lbsr    hush
        lbsr    fadeout
        lbsr    levinit
        lbsr    render
        ldd     #RL0
        std     <rlp0
        ldd     #RL1
        std     <rlp1
        ; show screen 0 at the top, draw on screen 1 first
        ldd     #0
        std     <flipoff
        lda     #1
        sta     <flipreq
        lbsr    waitflip
        lda     #1
        sta     <back
        clr     <gst
        lda     #1
        sta     <hudd
        lbsr    drawhud
        clr     <hudd
        ; LEVEL nn  GET READY
        ldx     #s_level
        ldu     #MSGTXT
nl1     lda     ,x+
        sta     ,u+
        bne     nl1
        lda     <level
        inca
        lbsr    dec2
        stx     MSGTXT+6
        ldx     #MSGTXT
        lda     #$FF
        lbsr    showmsg
        ldx     #t_start
        lbsr    playtune
        ; the first frames drawn before the lights come up
        lbsr    frame1
        lbsr    frame1
        lbsr    fadein

; the frame loop: draw on the screen not showing, ask for it to be shown,
; work out the next frame while waiting for that
gloop   lbsr    frame1
        lda     <gst
        beq     gloop
        cmpa    #2
        lbeq    title
        bra     newlev

frame1  lbsr    setback
        lbsr    restore
        lbsr    bgupd
        lbsr    drawall
        lbsr    endback
        ; show it at the camera's line
        ldd     <camy
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        tst     <back
        beq     fm1
        adda    #$40            ; (screen 1: $20000 / 8)
fm1     pshs    cc
        orcc    #$50
        std     <flipoff
        lda     #1
        sta     <flipreq
        puls    cc
        ; the next frame
        lbsr    readjoy
        lda     <joyp
        bita    #J_PAUSE
        beq     fm2
        lbsr    pause
fm2     lbsr    update
        bsr     waitflip
        lda     <back
        eora    #1
        sta     <back
        rts

; waitflip: until the screen asked for is showing
waitflip
        tst     <flipreq
        bne     waitflip
        rts

; waitvb: until the next field
waitvb  pshs    a
        lda     <vcnt
wv1     cmpa    <vcnt
        beq     wv1
        puls    a,pc

; pause: P again (or fire) to go on
pause   lbsr    hush
pa1     bsr     waitvb
        lbsr    readjoy
        lda     <joyp
        bita    #J_PAUSE|J_FIRE|J_START
        beq     pa1
        lda     <pls
        bne     pa9
        ldx     #t_game
        lbsr    playtune
pa9     clr     <joyp
        rts

; ---------------------------------------------------------------------------
; setpal: A = 0-3 (full brightness to black), 4 (the lights out)
setpal  pshs    d,x,u
        sta     <palsel
        ldb     <cmpmode
        beq     sp_1
        adda    #5
sp_1    ldb     #16
        mul
        ldx     #pals
        abx
        ldu     #PALBUF
sp_2    ldd     ,x++
        std     ,u++
        cmpu    #PALBUF+16
        blo     sp_2
        lda     #1
        sta     <palreq
        puls    d,x,u,pc

fadein  lda     #3
fi1     lbsr    setpal
        ldb     #4
fi2     bsr     waitvb
        decb
        bne     fi2
        deca
        bpl     fi1
        rts

fadeout lda     <palsel
        cmpa    #3
        bhs     fo9
fo1     inca
        lbsr    setpal
        ldb     #4
fo2     bsr     waitvb
        decb
        bne     fo2
        cmpa    #3
        blo     fo1
fo9     rts

; ---------------------------------------------------------------------------
; readjoy: the keys and the joystick -> joy (held), joyp (newly pressed)
keytab  fcb     $F7,8,J_UP              ; up arrow
        fcb     $EF,8,J_DOWN            ; down arrow
        fcb     $DF,8,J_LEFT            ; left arrow
        fcb     $BF,8,J_RIGHT           ; right arrow
        fcb     $7F,8,J_FIRE            ; space
        fcb     $FE,8,J_FIRE            ; X
        fcb     $FB,8,J_JUMP            ; Z
        fcb     $FE,$40,J_START         ; ENTER
        fcb     $FE,4,J_PAUSE           ; P
        fcb     0

readjoy clr     <t0
        lda     #$FF            ; the buttons: no keys selected
        sta     PIA0B
        lda     PIA0A
        sta     <t1             ; (rows held down by a button are no use for keys)
        bita    #1
        bne     rj1
        lda     #J_FIRE         ; right button 1
        sta     <t0
        lda     #1
        sta     <joyon
rj1     lda     <t1
        bita    #2
        bne     rj2
        lda     <t0
        ora     #J_FIRE         ; left button 1
        sta     <t0
rj2     lda     <t1
        bita    #4
        bne     rj3
        lda     <t0
        ora     #J_JUMP         ; right button 2 (the CoCo 3's)
        sta     <t0
rj3     ldx     #keytab
rj4     lda     ,x
        beq     rj6
        sta     PIA0B
        lda     PIA0A
        coma
        anda    1,x
        anda    <t1
        beq     rj5
        lda     <t0
        ora     2,x
        sta     <t0
rj5     leax    3,x
        bra     rj4
rj6     lda     #$FF
        sta     PIA0B
        tst     <joyon
        beq     rj9
        ; the right joystick, against two levels of the DAC.  The sound is
        ; switched off meanwhile, so the levels tried are never heard (the
        ; Nano holds the sound where it was; a CoCo 3 only blinks), and the
        ; DAC goes back to the sound's level before it is switched on again.
        orcc    #$50
        lda     #$34            ; sound off
        sta     PIA1BC
        clr     <t2
        lda     #18*4           ; X: left of 18?
        sta     PIA1A
        bsr     jsettle
        lda     PIA0A
        bmi     rj7
        lda     #J_LEFT
        sta     <t2
rj7     lda     #46*4           ;    right of 46?
        sta     PIA1A
        bsr     jsettle
        lda     PIA0A
        bpl     rj7a
        lda     <t2
        ora     #J_RIGHT
        sta     <t2
rj7a    lda     #$3C            ; Y
        sta     PIA0AC
        lda     #18*4
        sta     PIA1A
        bsr     jsettle
        lda     PIA0A
        bmi     rj8
        lda     <t2
        ora     #J_UP
        sta     <t2
rj8     lda     #46*4
        sta     PIA1A
        bsr     jsettle
        lda     PIA0A
        bpl     rj8a
        lda     <t2
        ora     #J_DOWN
        sta     <t2
rj8a    lda     #$34            ; X again: the sound's own source
        sta     PIA0AC
        lda     <smp
        sta     PIA1A
        lda     #$3C            ; sound on
        sta     PIA1BC
        andcc   #$AF
        ; only what this look and the last both saw counts (a stick on the
        ; edge of a level does not flicker), and a diagonal is walking: no
        ; jumping or ducking from the stick unless it is pushed straight
        lda     <t2
        tfr     a,b
        anda    <jsprev
        stb     <jsprev
        bita    #J_LEFT|J_RIGHT
        beq     rj8b
        anda    #$FF-J_UP-J_DOWN
rj8b    ora     <t0
        sta     <t0
rj9     lda     <t0
        sta     <joy
        lda     <joyo
        coma
        anda    <joy
        sta     <joyp
        lda     <joy
        sta     <joyo
        rts

; jsettle: time for the comparator after the DAC changes (about 13 us)
jsettle nop
        nop
        nop
        nop
        nop
        nop
        rts

; ---------------------------------------------------------------------------
; the title, drawn on screen 0 at the top

drawtitle
        ; the night sky
        lda     #SCRB0
        sta     <bufblk
        ldd     #0
        std     <w0
dt1     clr     <tx
        lda     #128
        sta     <t0
        lda     #64
        sta     <t1
        lda     #$55
        sta     <t2
        ldd     <w0
        lbsr    fillrect
        ldd     <w0
        addd    #64
        std     <w0
        cmpd    #192
        blo     dt1
        ; stars
        ldx     #tstars
dt2     lda     ,x+
        beq     dt3
        sta     <t4
        ldb     ,x+
        clra
        std     <w0
        lda     #11
        sta     <t3
        lbsr    fdot
        bra     dt2
dt3     ; the skyline along the bottom
        ldx     #tsky
dt4     lda     ,x+
        beq     dt6
        sta     <tx
        lda     ,x+
        sta     <t0
        ldb     ,x+
        stb     <t1
        lda     #$22
        sta     <t2
        pshs    x
        ldd     #192
        subb    <t1
        sbca    #0
        lbsr    fillrect
        puls    x
        bra     dt4
dt6     ; lit windows
        ldx     #twin
dt7     lda     ,x+
        beq     dt8
        sta     <t4
        ldb     ,x+
        clra
        std     <w0
        lda     #12
        sta     <t3
        lbsr    fdot
        inc     <t4
        lbsr    fdot
        bra     dt7
dt8     ; the name, big
        lda     #3
        sta     <t2
        lda     #6
        sta     <t3
        lda     #49
        sta     <t4
        ldd     #22
        std     <w0
        ldx     #s_title
        lbsr    bigtext
        lda     #12
        sta     <t3
        lda     #47
        sta     <t4
        ldd     #20
        std     <w0
        ldx     #s_title
        lbsr    bigtext
        ; the words
        ldx     #ttext
dt9     lda     ,x+
        beq     dt10
        sta     <t3
        lda     ,x+
        sta     <t4
        ldb     ,x+
        clra
        std     <w0
        lda     #1
        sta     <t2
        lbsr    bigtext
dt9a    tst     ,x+
        bne     dt9a
        bra     dt9
dt10    ; the high score
        ldu     #MSGTXT
        ldx     #hisc
        ldb     #3
dt11    lda     ,x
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
        bne     dt11
        clr     ,u
        lda     #12
        sta     <t3
        lda     #128
        sta     <t4
        ldd     #142
        std     <w0
        lda     #1
        sta     <t2
        ldx     #MSGTXT
        lbsr    bigtext
        rts

; the words on the title: colour, x, line, text
ttext   fcb     11,40,52
        fcc     "TAKE THE SECRET FILES FROM"
        fcb     0
        fcb     11,34,62
        fcc     "THE RED DOORS, GET DOWN TO THE"
        fcb     0
        fcb     11,40,72
        fcc     "GARAGE AND GET AWAY IN THE CAR"
        fcb     0
        fcb     4,22,90
        fcc     "ARROWS: WALK  UP: JUMP  DOWN: DUCK"
        fcb     0
        fcb     4,22,100
        fcc     "SPACE OR X: FIRE    Z: JUMP TOO"
        fcb     0
        fcb     4,22,110
        fcc     "IN A LIFT: UP AND DOWN TAKE IT"
        fcb     0
        fcb     4,22,120
        fcc     "UP AT A RED DOOR: GO IN  P: PAUSE"
        fcb     0
        fcb     12,62,142
        fcc     "HIGH SCORE"
        fcb     0
        fcb     6,52,158
        fcc     "PRESS SPACE OR FIRE"
        fcb     0
        fcb     13,46,168
        fcc     "C: RGB / COMPOSITE COLOURS"
        fcb     0
        fcb     0

; stars: x, line
tstars  fcb     12,6,40,14,77,4,103,11,131,8,160,16,190,5,222,13,240,7,18,44,236,40
        fcb     60,9,150,2,210,1,90,18,30,30,250,26,6,24,200,30
        fcb     0
; the skyline: column, bytes across, lines high
tsky    fcb     1,9,10,10,8,16,18,12,8,30,6,13,36,10,6,46,14,11,60,8,14
        fcb     68,12,9,80,6,15,86,12,7,98,10,12,108,8,17,116,12,9
        fcb     0
; lit windows: x, line
twin    fcb     4,184,12,186,24,180,40,182,62,180,66,186,76,184,92,186,100,178
        fcb     124,186,140,184,150,182,176,185,180,179,196,184,214,183,220,187,236,181
        fcb     0
