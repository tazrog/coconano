; ===========================================================================
; draw.asm -- the picture: pages, sprites, the restore lists, text
;
; Two pages, A and B, and a clean copy of the screen (BGBUF: the maze, the
; dots, the text, the panel -- everything that does not move).  Each page has
; a list of the rectangles drawn on it since it was last clean; drawing a page
; starts by copying those back from BGBUF, then draws the sprites, recording
; them.  A change to the clean screen (a dot eaten, a score) goes onto both
; pages' lists, so each page picks it up the next time it is drawn.
; ===========================================================================

; flip: show the page just drawn; draw on the other one next
flip    clr     <rdy
        lda     <bflag
        bne     fl1
        lda     #F_PGA
        jsr     setf
        ldd     #PAGEB
        std     <bpage
        ldd     #LISTB
        std     <blist
        lda     #1
        sta     <bflag
        rts
fl1     lda     #F_PGB
        jsr     setf
        ldd     #PAGEA
        std     <bpage
        ldd     #LISTA
        std     <blist
        clr     <bflag
        rts

; erase: put back, from BGBUF, everything on the back page's list
erase   ldx     <blist
        ldb     ,x
        beq     er9
        stb     <ecnt
        clr     ,x
        leax    1,x
er1     ldd     ,x
        ldy     #BGBUF
        leay    d,y
        addd    <bpage
        tfr     d,u
        lda     2,x
        sta     <ew
        lda     3,x
        sta     <er
        leax    4,x
        pshs    x
        lda     <ew
        cmpa    #3
        beq     erw3c
        cmpa    #2
        beq     erw2
erg     ldb     <ew
erg1    lda     ,y+
        sta     ,u+
        decb
        bne     erg1
        ldb     #32
        subb    <ew
        leay    b,y
        leau    b,u
        dec     <er
        bne     erg
        bra     erdn
; a sprite's 3 x 12, unrolled: three rows to a pointer step keeps every
; offset an 8-bit one
erw3u   ldd     ,y
        std     ,u
        lda     2,y
        sta     2,u
        ldd     32,y
        std     32,u
        lda     34,y
        sta     34,u
        ldd     64,y
        std     64,u
        lda     66,y
        sta     66,u
        leay    96,y
        leau    96,u
        ldd     ,y
        std     ,u
        lda     2,y
        sta     2,u
        ldd     32,y
        std     32,u
        lda     34,y
        sta     34,u
        ldd     64,y
        std     64,u
        lda     66,y
        sta     66,u
        leay    96,y
        leau    96,u
        ldd     ,y
        std     ,u
        lda     2,y
        sta     2,u
        ldd     32,y
        std     32,u
        lda     34,y
        sta     34,u
        ldd     64,y
        std     64,u
        lda     66,y
        sta     66,u
        leay    96,y
        leau    96,u
        ldd     ,y
        std     ,u
        lda     2,y
        sta     2,u
        ldd     32,y
        std     32,u
        lda     34,y
        sta     34,u
        ldd     64,y
        std     64,u
        lda     66,y
        sta     66,u
        bra     erdn
erw3c   lda     <er
        cmpa    #12
        beq     erw3u
erw3    ldd     ,y
        std     ,u
        lda     2,y
        sta     2,u
        leay    32,y
        leau    32,u
        dec     <er
        bne     erw3
        bra     erdn
erw2    ldd     ,y
        std     ,u
        leay    32,y
        leau    32,u
        dec     <er
        bne     erw2
erdn    puls    x
        dec     <ecnt
        bne     er1
er9     rts

; addrect: (doff, dw, dr) onto the back page's list -- or, drawing static art
; (norect), onto both lists as a change to the clean screen
addrect tst     <norect
        bne     dirty2
        ldx     <blist
arx     ldb     ,x
        cmpb    #LISTMAX
        bhs     ar9
        inc     ,x
        lda     #4
        mul
        leax    d,x
        ldd     <doff
        std     1,x
        lda     <dw
        sta     3,x
        lda     <dr
        sta     4,x
ar9     rts

; dirty2: (doff, dw, dr) changed on the clean screen: both pages need it
dirty2  ldx     #LISTA
        bsr     arx
        ldx     #LISTB
        bra     arx

; drawspr: frame A at colour pixel <sx, line <sy, on <bpage (anything whose
; bytes would pass column <dlim is not drawn: the maze's edge, 28, for
; things in it).  A frame with 8 shifts is also moved by <shalf, the half
; colour pixel (one screen pixel) that place found; it is used up here.
drawspr ldb     #16
        mul
        ldx     #FRAMES
        leax    d,x
        ldb     <sx
        lda     1,x
        cmpa    #1
        bne     ds1
        clrb
        bra     ds2
ds1     andb    #3
        aslb                    ; the shift in screen pixels
        orb     <shalf
ds2     stb     <dsh
        clr     <shalf
        leay    6,x
        lda     b,y
        sta     <dw
        ldb     <sx
        asrb
        asrb
        stb     <dcol
        bmi     dsno
        addb    <dw
        cmpb    <dlim
        bhi     dsno
        lda     ,x
        sta     <dr
        lda     <dsh
        ldb     5,x
        mul
        addd    3,x
        std     <xa+1
        lda     2,x
        adca    #0
        sta     <xa
        ldd     <xa+1           ; phase B: its own copy
        addd    <pho+1
        std     <xa+1
        lda     <xa
        adca    <pho
        sta     <xa
        lda     <sy
        ldb     #32
        mul
        addb    <dcol
        adca    #0
        std     <doff
        jsr     addrect
        lda     <xa
        sta     XM0
        lda     <xa+1
        sta     XM1
        lda     <xa+2
        sta     XM2
        ldd     <doff
        addd    <bpage
        tfr     d,x
        lda     <dw
        cmpa    #3
        beq     dw3c
        cmpa    #2
        beq     dw2
        cmpa    #4
        beq     dw4
dw1     lda     ,x
        anda    XMD
        ora     XMD
        sta     ,x
        leax    32,x
        dec     <dr
        bne     dw1
dsno    rts
dw2     ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        leax    32,x
        dec     <dr
        bne     dw2
        rts
; a 3 x 12 sprite unrolled the same way
dw3u    ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        lda     2,x
        anda    XMD
        ora     XMD
        sta     2,x
        ldd     32,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     32,x
        lda     34,x
        anda    XMD
        ora     XMD
        sta     34,x
        ldd     64,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     64,x
        lda     66,x
        anda    XMD
        ora     XMD
        sta     66,x
        leax    96,x
        ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        lda     2,x
        anda    XMD
        ora     XMD
        sta     2,x
        ldd     32,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     32,x
        lda     34,x
        anda    XMD
        ora     XMD
        sta     34,x
        ldd     64,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     64,x
        lda     66,x
        anda    XMD
        ora     XMD
        sta     66,x
        leax    96,x
        ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        lda     2,x
        anda    XMD
        ora     XMD
        sta     2,x
        ldd     32,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     32,x
        lda     34,x
        anda    XMD
        ora     XMD
        sta     34,x
        ldd     64,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     64,x
        lda     66,x
        anda    XMD
        ora     XMD
        sta     66,x
        leax    96,x
        ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        lda     2,x
        anda    XMD
        ora     XMD
        sta     2,x
        ldd     32,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     32,x
        lda     34,x
        anda    XMD
        ora     XMD
        sta     34,x
        ldd     64,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     64,x
        lda     66,x
        anda    XMD
        ora     XMD
        sta     66,x
        rts
dw3c    lda     <dr
        cmpa    #12
        beq     dw3u
dw3     ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        lda     2,x
        anda    XMD
        ora     XMD
        sta     2,x
        leax    32,x
        dec     <dr
        bne     dw3
        rts
dw4     ldd     ,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     ,x
        ldd     2,x
        anda    XMD
        andb    XMD
        ora     XMD
        orb     XMD
        std     2,x
        leax    32,x
        dec     <dr
        bne     dw4
        rts

; bgspr: frame A at (<sx, <sy) drawn into the clean screen, both pages to follow
bgspr   ldx     <bpage
        pshs    x
        ldx     #BGBUF
        stx     <bpage
        inc     <norect
        ldb     #32
        stb     <dlim
        jsr     drawspr
        clr     <norect
        ldb     #28
        stb     <dlim
        puls    x
        stx     <bpage
        rts

; bgclr: clear (doff, dw, dr) on the clean screen, both pages to follow
bgclr   ldx     #BGBUF
        ldd     <doff
        leax    d,x
        lda     <dr
        pshs    a
bc1     ldb     <dw
bc2     clr     ,x+
        decb
        bne     bc2
        ldb     #32
        subb    <dw
        abx
        dec     ,s
        bne     bc1
        puls    a
        jmp     dirty2

; at: <doff = line B, column A
at      pshs    a
        lda     #32
        mul
        addb    ,s+
        adca    #0
        std     <doff
        rts

; text: the string at X (0 ends it), column A, line B, colour <tcolr
; ($FF white, $AA orange, $55 blue), onto the clean screen
text    sta     <tc
        stb     <tl
tx1     lda     ,x+
        beq     tx9
        pshs    x
        jsr     glyph
        puls    x
        inc     <tc
        bra     tx1
tx9     rts

; glyph: character A at (<tc, <tl)
glyph   suba    #32
        bcs     gl0
        cmpa    #58
        bls     gl1
gl0     clra
gl1     ldb     #5
        mul
        ldx     #FONT
        leax    d,x
        lda     <tc
        ldb     <tl
        jsr     at
        ldu     #BGBUF
        leau    d,u
        ldb     #5
gl2     lda     ,x+
        anda    <tcolr
        sta     ,u
        leau    32,u
        decb
        bne     gl2
        lda     #1
        sta     <dw
        lda     #5
        sta     <dr
        jmp     dirty2

; prbcd: the 6-digit BCD number at X, column A, line B; leading zeros are
; blanks, but the last two digits always show (the arcade's "00")
prbcd   sta     <tc
        stb     <tl
        stx     <tp
        sty     <tq             ; what is on the screen now, a digit a byte
        clr     <tmp2
        clrb
pb1     pshs    b
        ldx     <tp
        lsrb
        lda     b,x
        ldb     ,s
        bitb    #1
        bne     pb2
        lsra
        lsra
        lsra
        lsra
pb2     anda    #$0F
        bne     pb3
        tst     <tmp2
        bne     pb3
        cmpb    #4
        bhs     pb3
        lda     #' '-'0'
        bra     pb4
pb3     inc     <tmp2
pb4     adda    #'0'
        ldy     <tq             ; only a digit that changed is drawn: a score
        cmpa    ,y              ; that goes up by 10 redraws one or two, not
        beq     pb5             ; all twelve onto three screens
        sta     ,y
        jsr     glyph
pb5     ldy     <tq
        leay    1,y
        sty     <tq
        puls    b
        inc     <tc
        incb
        cmpb    #6
        blo     pb1
        rts

; the score line: "1UP 000000   HIGH 000000"
prscores lda    #$FF
        sta     <tcolr
        ldx     #score
        ldy     #shown
        lda     #4
        ldb     #SCORE_L
        jsr     prbcd
        ldx     #hiscore
        ldy     #shown+6
        lda     #17
        ldb     #SCORE_L
        jmp     prbcd

; the score line as a whole, onto a clean screen just made: every digit
hudtext lda     #$FF
        ldx     #shown
hu1     sta     ,x+             ; nothing shown yet, so all of them are drawn
        cmpx    #shown+12
        bne     hu1
        sta     <tcolr
        ldx     #s_1up
        lda     #0
        ldb     #SCORE_L
        jsr     text
        ldx     #s_high
        lda     #12
        ldb     #SCORE_L
        jsr     text
        jmp     prscores

; the panel: the lives in hand down column 28, the levels' fruit up 30
panel   lda     #28             ; clear it
        ldb     #MAZE_Y
        jsr     at
        lda     #4
        sta     <dw
        lda     #192-MAZE_Y
        sta     <dr
        jsr     bgclr
        lda     <lives
        beq     pn2
        cmpa    #5
        bls     pn0
        lda     #5
pn0     sta     <ctry
        lda     #MAZE_Y+2
        sta     <sy
pn1     lda     #112
        sta     <sx
        lda     #F_LIFE
        jsr     bgspr
        lda     <sy
        adda    #13
        sta     <sy
        dec     <ctry
        bne     pn1
pn2     lda     <level          ; the fruit: this level's and up to 6 before
        sta     <ctry
        lda     #179
        sta     <sy
        lda     #7
        sta     <cand
pn3     lda     <ctry
        beq     pn9
        cmpa    #21
        bls     pn4
        lda     #21
pn4     deca
        ldb     #26
        mul
        ldx     #LEVELS
        leax    d,x
        lda     19,x
        adda    #F_FR_CHERRY
        ldb     #120
        stb     <sx
        jsr     bgspr
        lda     <sy
        suba    #13
        sta     <sy
        dec     <ctry
        dec     <cand
        bne     pn3
pn9     rts

; copy a full screen from the extended memory (address in A:X, plus the
; phase offset) into the clean screen
xmtobg  pshs    a
        tfr     x,d
        addd    <pho+1
        std     <tmp
        puls    a
        adca    <pho
        sta     XM0
        lda     <tmp
        sta     XM1
        lda     <tmp+1
        sta     XM2
        ldx     #BGBUF
xb1     lda     XMD
        sta     ,x+
        cmpx    #BGBUF+6144
        bne     xb1
        rts
