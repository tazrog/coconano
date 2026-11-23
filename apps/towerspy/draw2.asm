; ===========================================================================
; draw2.asm -- the CoCo 2 edition's HUD, messages and moving things (the
; rules in game.asm are both editions')
; ===========================================================================

; the HUD: the score and lives on the left, the files left on the right
drawhud lda     #HUDH
        ldb     #HUDLW
        ldu     #HUDL
        lbsr    boxclr
        ldb     #HUDRW
        ldu     #HUDR
        lbsr    boxclr
        ; the score: six figures, then X and the lives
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
        lda     #$FF
        sta     <g3
        ldx     #MSGTXT
        ldu     #HUDL+HUDLW
        lda     #2
        ldb     #HUDLW
        lbsr    text
        ; the files
        ldx     #s_files
        ldu     #MSGTXT
dh2     lda     ,x+
        sta     ,u+
        bne     dh2
        lda     <files
        lbsr    dec2
        stx     MSGTXT+6
        lda     #$AA            ; orange
        lbsr    colour
        sta     <g3
        ldx     #MSGTXT
        ldu     #HUDR+HUDRW
        clra
        ldb     #HUDRW
        lbsr    text
        lda     <ovchg          ; (both boxes drawn again)
        ora     #3
        sta     <ovchg
        rts

; showmsg: X = the text, A = how long ($FF: until taken down)
showmsg pshs    d,x,y,u
        sta     <msgt
        lda     #MSGH
        ldb     #MSGW
        ldu     #MSGB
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
        ldb     #$FF
        stb     <g3
        ldb     #MSGW
        ldu     #MSGB+MSGW*2
        lbsr    text
        lda     <ovchg
        ora     #4
        sta     <ovchg
        puls    d,x,y,u,pc

; ---------------------------------------------------------------------------
; vis: D = a sprite's top line: C clear if it is on the screen
vis     addd    #32
        subd    <camd
        cmpd    #192+32
        bhs     vs9
        andcc   #$FE
        rts
vs9     orcc    #1
        rts

; drawall: everything that moves, onto the building, its bytes kept
drawall ; the lamp coming down
        tst     <fll
        beq     da_0
        lda     <flx
        sta     <sx
        ldd     <fly
        std     <sy
        bsr     vis
        bcs     da_0
        lda     #S_LAMP
        clrb
        lbsr    drawspr
da_0    ; the spy first: he is the one the beam is timed for (waitfr)
        lda     <pls
        cmpa    #PS_DOOR
        beq     da_1
        cmpa    #PS_EXIT
        beq     da_1
        cmpa    #PS_CLEAR
        beq     da_1
        lda     <plinv
        beq     da_10
        lda     <frame
        anda    #2
        bne     da_1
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
        lda     <t5
        lbsr    drawspr
da_1    ; the agents (over the spy, if they are in front of him)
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
        lda     <t5
        lbsr    drawspr
da_8    leax    16,x
        cmpx    #ENEMY+NENEMY*16
        lblo    da_2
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
        lda     #S_BULLET
        clrb
        lbsr    drawspr
da_22   leax    8,x
        cmpx    #SHOTS+NSHOTS*8
        blo     da_21
da_30   rts

; ---------------------------------------------------------------------------
; The overlays: the HUD's two boxes and the message.  Each stays on the
; screen from frame to frame, with what was under it kept, and is taken
; off and drawn again only when it must be: the camera has moved, its
; picture has changed, or the building under it is to be drawn on (ovband).
; They go on before the sprites, so a sprite crossing one is kept and put
; back with the overlay under it.

; ovdef: each one's picture, where what is under it is kept, its byte
; column, its line below the camera's, lines, bytes across
ovdef   fdb     HUDL,OVS0
        fcb     1,2,HUDH,HUDLW
        fdb     HUDR,OVS1
        fcb     HUDRX,2,HUDH,HUDRW
        fdb     MSGB,OVS2
        fcb     0,70,MSGH,MSGW
; OVL, each: on, its line (2), its first byte on the screen (2)

; ovptr: A = an overlay -> X = its OVL, Y = its ovdef
ovptr   pshs    a,b
        ldb     #8
        mul
        ldx     #OVL
        abx
        ldy     #ovdef
        leay    b,y
        puls    a,b,pc

; ovrows: Y = an ovdef, X = bytes kept, U = the screen (kept): its lines
; copied, to the screen if A = 0, from it if A = 1 (two bytes at a time)
ovrows  pshs    u
        sta     <q4
        lda     6,y
        sta     <ovc
or1     ldb     7,y
        lsrb
        stb     <q5
        pshs    u
        tst     <q4
        bne     or3
or2     ldd     ,x++            ; to the screen
        std     ,u++
        dec     <q5
        bne     or2
        bra     or4
or3     ldd     ,u++            ; from it
        std     ,x++
        dec     <q5
        bne     or3
or4     puls    u
        leau    32,u
        dec     <ovc
        bne     or1
        puls    u,pc

; ovoff: A = an overlay: off the screen, what was under it put back
ovoff   pshs    d,x,y,u
        bsr     ovptr
        tst     ,x
        beq     of9
        clr     ,x
        ldu     3,x
        ldx     2,y             ; what was kept
        clra
        bsr     ovrows
of9     puls    d,x,y,u,pc

; ovon: A = an overlay: on the screen at the camera, what is under it kept
ovon    pshs    d,x,y,u
        bsr     ovptr
        tst     ,x
        bne     on9
        lda     #1
        sta     ,x
        ldb     5,y             ; its line
        clra
        addd    <camd
        std     1,x
        lbsr    scrad
        addb    4,y
        adca    #0
        std     3,x             ; its first byte
        tfr     d,u
        ldx     2,y             ; what is under it, kept
        lda     #1
        bsr     ovrows
        ldx     ,y              ; the picture over it
        clra
        bsr     ovrows
on9     puls    d,x,y,u,pc

; ovband: lines ovl0 up to ovl1, byte columns ovc0 up to ovc1, are to be
; drawn on: any overlay there off
ovband  pshs    d,x,y
        clra
ob1     pshs    a
        lbsr    ovptr
        tst     ,x
        beq     ob2
        lda     4,y             ; its columns
        cmpa    <ovc1
        bhs     ob2
        adda    7,y
        cmpa    <ovc0
        bls     ob2
        ldd     1,x             ; its first line
        cmpd    <ovl1
        bhs     ob2
        addb    6,y
        adca    #0
        cmpd    <ovl0
        bls     ob2
        lda     ,s
        lbsr    ovoff
ob2     puls    a
        inca
        cmpa    #3
        blo     ob1
        puls    d,x,y,pc

; ovstep: the overlays that must come off before the building is brought
; up to date (the camera moved, their pictures changed, the message gone)
ovstep  clra
ovs1     pshs    a
        lbsr    ovptr
        tst     ,x
        beq     ovs4
        ldb     5,y             ; where it would be now
        clra
        addd    <camd
        cmpd    1,x
        bne     ovs3
        lda     ,s              ; its picture changed?
        ldb     #1
ovs2     tsta
        beq     ovs2a
        lslb
        deca
        bra     ovs2
ovs2a    andb    <ovchg
        bne     ovs3
        lda     ,s
        cmpa    #2
        bne     ovs4
        tst     <msgt           ; the message gone?
        bne     ovs4
ovs3     lda     ,s
        lbsr    ovoff
ovs4     puls    a
        inca
        cmpa    #3
        blo     ovs1
        clr     <ovchg
        rts

; ovdraw: the overlays that should be on, on
ovdraw  clra
        lbsr    ovon
        lda     #1
        lbsr    ovon
        tst     <msgt
        beq     od9
        lda     #2
        lbsr    ovon
od9     rts

; ovclear: none on (the screen drawn afresh)
ovclear clr     OVL
        clr     OVL+8
        clr     OVL+16
        clr     <ovchg
        rts
