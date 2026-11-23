; ===========================================================================
; main2.asm -- TOWER SPY, the CoCo 2 edition: the machine set up, the
; title, the frame loop
;
; A frame is two fields (30 a second): at the field, what was drawn last
; time is put back, the screen moved to the camera, the building brought
; up to date and everything drawn again; then the next frame is worked
; out, and the effects sound until the frame's two fields are up.  The
; picture is the building itself, so there is one screen, drawn on while
; it shows: the putting back and drawing are done first thing after the
; field, while the beam is off the picture.
; ===========================================================================

main    ; the PIAs: the field IRQ on, the sound from the DAC
        lda     #$34
        sta     PIA0AC          ; (line sync off; the analogue switch's low bit)
        lda     #$35
        sta     PIA0BC          ; the field sync, its IRQ on
        lda     #$34
        sta     PIA1AC          ; (the cassette's motor off)
        lda     #$3C
        sta     PIA1BC          ; the sound on
        lda     PIA0A
        lda     PIA0B
        ; the picture: graphics 256 x 192 (SAM V = 6), the building's top
        sta     SAMV0           ; V0 = 0
        sta     SAMV0+3         ; V1 = 1
        sta     SAMV0+5         ; V2 = 1
        lda     #VDGON
        sta     PIA1B
        ; the variables and the tables
        ldx     #0
mn1     clr     ,x+
        cmpx    #$0100
        blo     mn1
        ldx     #TABLES
mn2     clr     ,x+
        cmpx    #SAVEND
        blo     mn2
        lda     #1
        sta     <lfsr
        ldd     #$ACE1
        std     <rnd
        ldd     #$5000          ; a high score to beat: 5,000
        std     <hisc+1

        lbsr    mkswap
        lbsr    rlinit
        ; the interrupts
        lda     #$7E            ; (JMP)
        sta     IRQJMP
        sta     FIRQJMP
        ldx     #irqh
        stx     IRQJMP+1
        ldx     #firqh
        stx     FIRQJMP+1
        andcc   #$EF            ; IRQ on (FIRQ stays off)
        ; fall into the title

; ---------------------------------------------------------------------------
title   lds     #STACK
        lbsr    hush
        lbsr    drawtitle
tl1     ldx     #t_title
        lda     #1
        lbsr    playmus
        cmpa    #2
        bne     tl3
        ; C: blue and orange the other way round
        lbsr    swapgfx
        lbsr    drawtitle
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
        lbsr    levinit
        ; the screen on the building's top, black, while it is drawn (from the
        ; bottom up, so the storeys on the screen come last)
        ldd     #0              ; (the roof: the camera at the top)
        std     <camd
        lbsr    showcam
        ldx     #BLD
nl0     clr     ,x+
        cmpx    #BLD+6144
        blo     nl0
        lbsr    render
        lbsr    rlinit
        lbsr    ovclear
        clr     <gst
        clr     <blackt
        clr     <lmode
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
        lda     <vcnt
        sta     <lastfr
        ; the building as it starts, and its tune
        lbsr    bgupd
        lbsr    ovstep
        lbsr    ovdraw
        lbsr    drawall
        ldx     #t_start
        clra
        lbsr    playmus
        lda     #20             ; (the tune was the wait)
        sta     <plt
        lda     <vcnt
        sta     <lastfr

; the frame loop
gloop   lbsr    frame1
        lda     <gst
        beq     gloop
        cmpa    #2
        lbeq    title
        bra     newlev

frame1  lbsr    waitfr
        clr     <dbg
        lbsr    restore         ; the sprites off
        lbsr    lstep           ; the lights going out or coming back
        lda     #3
        sta     <dbg
        lbsr    ovstep          ; the overlays that must come off, off
        lda     #5
        sta     <dbg
        lbsr    bgupd
        lda     #6
        sta     <dbg
        lbsr    ovdraw          ; the overlays, then the sprites over them
        lda     #4
        sta     <dbg
        lbsr    drawall
        lda     #1
        sta     <dbg
        ; the next frame
        lbsr    readjoy
        lda     <joyp
        bita    #J_PAUSE
        beq     fm1
        lbsr    pause
fm1     lbsr    update
        lda     #2
        sta     <dbg
        ; how long the next frame waits after its field: until the beam is
        ; just below the spy's feet (70 lines of border first, then 57
        ; cycles a line: 52 + 0.8 samples a line, 72 cycles a sample)
        ldd     <plf
        subd    <camd
        bmi     fm1a
        cmpd    #191
        bls     fm1b
fm1a    ldd     #96
fm1b    addd    #2
        lda     #13
        mul                     ; (B: the line, up to 203)
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        addb    #52
        bcc     fm1c
        ldb     #255
fm1c    stb     <beamn
        ; a tune to play: now, with the picture still
        ldx     <ptune
        beq     fm9
        lbsr    stoptune
        clra
        lbsr    playmus
        lda     <plt
        cmpa    #20
        bls     fm2
        lda     #20
        sta     <plt
fm2     lda     <vcnt
        sta     <lastfr
fm9     rts

; pause: P again (or fire) to go on
pause   lbsr    hush
pa1     lda     <vcnt
        inca
        lbsr    idle
        lbsr    readjoy
        lda     <joyp
        bita    #J_PAUSE|J_FIRE|J_START
        beq     pa1
        clr     <joyp
        lda     <vcnt
        sta     <lastfr
        rts

; setpal: A = 4: the lights go out; anything else: they come back.  A
; CoCo 2 has no palette, and the VDG's other colour set loses the artifact
; colours, so the walls themselves are made dark: each wall byte (blue and
; black dots, $44 or $11 by the line) is drawn with half its blue dots
; ($04, $10), a few lines a frame, down the screen (lstep); and back.
setpal  pshs    d
        cmpa    #4
        bne     stp1
        lda     #1
        sta     <lmode
        ldd     <camd
        std     <lcur
        std     <llo
        std     <lhi
        puls    d,pc
stp1    tst     <lmode
        beq     stp2
        lda     #2
        sta     <lmode
        ldd     <llo
        std     <lcur
stp2    puls    d,pc

; lstep: six lines of the walls, out or back (the sprites off the screen)
lstep   lda     <lmode
        beq     ls9
        lda     #6
        sta     <t5
ls1     ldd     <lcur
        cmpd    #2*FLH          ; the offices only (storeys 2-29)
        blo     ls6
        cmpd    #GARAGE*FLH
        bhs     ls6
        andb    #31             ; the wall's lines, 2-23 of a storey
        cmpb    #2
        blo     ls6
        cmpb    #24
        bhs     ls6
        bitb    #1              ; the wall's byte on this line, and it dark
        bne     ls2
        ldd     #$4404
        bra     ls3
ls2     ldd     #$1110
ls3
        bsr     swpdark
        ldd     <lcur
        lbsr    scrad
        addd    #1
        tfr     d,u
        ldb     #30
ls4     lda     ,u
        cmpa    <lpat
        bne     ls5
        lda     <ldark
        sta     ,u
ls5     leau    1,u
        decb
        bne     ls4
ls6     ; the next line
        ldd     <lcur
        addd    #1
        std     <lcur
        lda     <lmode
        cmpa    #2
        beq     ls8
        ; going out: round the screen and round again (the camera may move)
        ldd     <lcur
        cmpd    <lhi
        bls     ls6a
        std     <lhi
ls6a    subd    <camd
        cmpd    #192
        blo     ls7
        ldd     <camd
        std     <lcur
        cmpd    <llo
        bhs     ls7
        std     <llo
ls7     dec     <t5
        bne     ls1
ls9     rts
ls8     ; coming back: until the last line made dark
        ldd     <lcur
        cmpd    <lhi
        bls     ls7
        clr     <lmode
        rts

; swpdark: A = the wall's byte, B = it dark: lpat what is looked for and
; ldark what it becomes (the other way round when the lights come back)
swpdark sta     <lpat
        stb     <ldark
        lda     <lmode
        cmpa    #2
        bne     sd9
        lda     <lpat
        ldb     <ldark
        stb     <lpat
        sta     <ldark
sd9     rts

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
        lda     #J_FIRE         ; right button
        sta     <t0
        lda     #1
        sta     <joyon
rj1     lda     <t1
        bita    #2
        bne     rj3
        lda     <t0
        ora     #J_FIRE         ; left button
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
        ; the right joystick, against two levels of the DAC, the sound off
        ; meanwhile (so the levels tried are not heard), and the DAC back to
        ; the sound's level before it is on again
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
        clr     PIA1A
        lda     #$3C            ; sound on
        sta     PIA1BC
        andcc   #$EF
        ; only what this look and the last both saw counts, and a diagonal
        ; is walking: no jumping or ducking unless the stick is straight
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

; jsettle: time for the comparator after the DAC changes
jsettle nop
        nop
        nop
        rts

; ---------------------------------------------------------------------------
; drawtitle: the title picture, the high score on it, shown
drawtitle
        ldx     #ttitle
        ldu     #BLD
        lbsr    unrle
        tst     <phase
        beq     dt1
        lbsr    swapscr
dt1     ; the high score
        ldu     #MSGTXT
        ldx     #hisc
        ldb     #3
dt2     lda     ,x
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
        bne     dt2
        clr     ,u
        lda     #$FF
        sta     <g3
        ldd     #TT_HSY
        lbsr    scrad
        tfr     d,u
        ldx     #MSGTXT
        lda     #TT_HSX
        ldb     #32
        lbsr    text
        ldd     #0
        std     <camd
        lbsr    showcam
        lda     #VDGON
        sta     PIA1B
        rts
