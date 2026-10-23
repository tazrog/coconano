; ===========================================================================
; line.asm -- lines on the page being drawn (256 x 192, a bit a pixel)
;
; line8 draws from (lx0,ly0) to (lx1,ly1), both on the screen.  It is the
; one place nearly all the time goes, so each of its four ways (mostly
; across or mostly down, rightwards or leftwards) is eight copies of its
; loop, one for each bit of the byte: the mask is an immediate, and moving
; on a pixel is falling into the next copy.  Across, a byte's points are
; gathered in A and written once; down, each is written as it comes.  The
; error term is B, stepped by lfrac (the minor way's 256ths a point).
;
; line16 takes ends anywhere (16 bits, signed), cuts the line to the
; window (Cohen-Sutherland: x 0-255, y clt-191) and draws what is left.
; ===========================================================================

; line16: (px0,py0)-(px1,py1), cut to the window
line16  lda     <px0            ; all of it in the window?  (the usual case)
        ora     <px1
        ora     <py0
        ora     <py1
        bne     lc0
        lda     <py0+1
        cmpa    <clt
        blo     lc0
        cmpa    #VB
        bhi     lc0
        lda     <py1+1
        cmpa    <clt
        blo     lc0
        cmpa    #VB
        bhi     lc0
lcgo    lda     <px0+1
        sta     <lx0
        lda     <py0+1
        sta     <ly0
        lda     <px1+1
        sta     <lx1
        lda     <py1+1
        sta     <ly1
        jmp     line8
lc0     ldy     #px0
        bsr     ocode
        sta     <oc0
        ldy     #px1
        bsr     ocode
        sta     <oc1
lc1     lda     <oc0
        ora     <oc1
        beq     lcgo
        lda     <oc0
        anda    <oc1
        beq     lc2
        rts                     ; all of it off one side
lc2     tst     <oc0            ; the end to move: end 0 (swap if it is in)
        bne     lc3
        ldd     <px0
        ldx     <px1
        std     <px1
        stx     <px0
        ldd     <py0
        ldx     <py1
        std     <py1
        stx     <py0
        lda     <oc0
        ldb     <oc1
        sta     <oc1
        stb     <oc0
lc3     lda     <oc0
        bita    #3
        beq     lc5
        ; to an edge left or right: y0 += (y1-y0)(edge-x0)/(x1-x0), x0 = edge
        ldx     #0
        bita    #1
        bne     lc4
        ldx     #255
lc4     stx     <tmp
        ldd     <py1
        subd    <py0
        std     <mda
        ldd     <tmp
        subd    <px0
        std     <mdb
        ldd     <px1
        subd    <px0
        std     <mdc
        jsr     clipdiv
        addd    <py0
        std     <py0
        ldd     <tmp
        std     <px0
        bra     lc7
lc5     ; to the top or the bottom: x0 += (x1-x0)(edge-y0)/(y1-y0)
        ldb     <clt
        bita    #4
        bne     lc6
        ldb     #VB
lc6     clra
        std     <tmp
        ldd     <px1
        subd    <px0
        std     <mda
        ldd     <tmp
        subd    <py0
        std     <mdb
        ldd     <py1
        subd    <py0
        std     <mdc
        jsr     clipdiv
        addd    <px0
        std     <px0
        ldd     <tmp
        std     <py0
lc7     ldy     #px0
        bsr     ocode
        sta     <oc0
        bra     lc1

; ocode: the end at Y (x, then y): bit 0 left of 0, 1 right of 255, 2 above
; clt, 3 below VB
ocode   clra
        ldb     ,y
        bpl     oco1
        ora     #1
        bra     oco2
oco1    beq     oco2
        ora     #2
oco2    ldb     2,y
        bmi     oco3
        bne     oco4
        ldb     3,y
        cmpb    <clt
        blo     oco3
        cmpb    #VB
        bls     oco5
oco4    ora     #8
        rts
oco3    ora     #4
oco5    rts

; clipdiv: muldiv for clipping, where mdb lies between 0 and mdc: with
; both deltas under 256 (the usual), by a fraction of 256 and one multiply
clipdiv ldd     <mdc
        bpl     cdv1
        coma
        comb
        addd    #1
cdv1    tsta
        bne     muldiv
        stb     <tmp2+1         ; |mdc|
        ldd     <mda
        bpl     cdv2
        coma
        comb
        addd    #1
cdv2    tsta
        bne     muldiv
        stb     <tmp2           ; |mda|
        ldd     <mdb
        bpl     cdv3
        coma
        comb
        addd    #1
cdv3    tfr     b,a             ; |mdb| (no more than |mdc|)
        ldb     <tmp2+1
        jsr     fracof          ; B = |mdb| * 256 / |mdc|
        lda     <tmp2
        mul                     ; A = |mda| * that / 256
        tfr     a,b
        clra
        tst     <mda            ; the sign: mda's (mdb and mdc agree)
        bpl     cdv4
        coma
        comb
        addd    #1
cdv4    rts

; muldiv: D = mda * mdb / mdc, signed, toward 0 (the answer fits 16 bits)
muldiv  clr     <mds
        ldd     <mda
        bpl     md1
        com     <mds
        coma
        comb
        addd    #1
md1     std     <mda
        ldd     <mdb
        bpl     md2
        com     <mds
        coma
        comb
        addd    #1
md2     std     <mdb
        ldd     <mdc
        bpl     md3
        com     <mds
        coma
        comb
        addd    #1
md3     std     <mdc
        lda     <mda+1
        ldb     <mdb+1
        mul
        std     <mdp+2
        lda     <mda
        ldb     <mdb
        mul
        std     <mdp
        lda     <mda+1
        ldb     <mdb
        mul
        addd    <mdp+1
        std     <mdp+1
        bcc     md4
        inc     <mdp
md4     lda     <mda
        ldb     <mdb+1
        mul
        addd    <mdp+1
        std     <mdp+1
        bcc     md5
        inc     <mdp
md5     ldx     #16
md6     asl     <mdp+3
        rol     <mdp+2
        rol     <mdp+1
        rol     <mdp
        ldd     <mdp
        bcs     md7
        cmpd    <mdc
        blo     md8
md7     subd    <mdc
        std     <mdp
        inc     <mdp+3
md8     leax    -1,x
        bne     md6
        ldd     <mdp+2
        tst     <mds
        beq     md9
        coma
        comb
        addd    #1
md9     rts

; ---------------------------------------------------------------------------
; line8: (lx0,ly0)-(lx1,ly1), both on the screen
line8   lda     <lx1            ; a long line (128 or more either way): the
        suba    <lx0            ;   sound and the sync first
        bcc     l8a
        nega
l8a     ldb     <ly1
        subb    <ly0
        bcc     l8b
        negb
l8b     stb     <tmp
        ora     <tmp
        bpl     l8c
        jsr     mix
l8c     lda     <ly0
        cmpa    <ly1
        bls     ln1
        ldd     <lx0            ; downwards always: swap the ends
        ldx     <lx1
        stx     <lx0
        std     <lx1
ln1     lda     <ly0            ; the lines this page now has drawn on
        cmpa    <ymin
        bhs     ln1a
        sta     <ymin
ln1a    lda     <ly1
        cmpa    <ymax
        bls     ln1b
        sta     <ymax
ln1b    lda     <ly1
        suba    <ly0
        sta     <ldy
        beq     lnflat
lnf0    lda     <ly0
        ldb     #32
        mul
        addd    <bpage
        tfr     d,x
        ldb     <lx0
        lsrb
        lsrb
        lsrb
        abx                     ; X: the first point's byte
        ldb     <lx1
        subb    <lx0
        bcs     lnleft
        cmpb    <ldy
        bls     lnyr
        ; across, to the right: dx+1 points, a line down every 256/lfrac
        stb     <tmp
        incb
        stb     <lcnt
        lda     <ldy
        ldb     <tmp
        jsr     fracof
        stb     <lfrac
        ldb     <lx0
        andb    #7
        aslb
        ldu     #XRT
        ldu     b,u
        ldd     #$0080
        jmp     ,u
lnyr    ; down, to the right: dy+1 points
        stb     <tmp
        lda     <ldy
        inca
        sta     <lcnt
        lda     <tmp
        ldb     <ldy
        jsr     fracof
        stb     <lfrac
        ldb     <lx0
        andb    #7
        aslb
        ldu     #YRT
        ldu     b,u
        ldb     #$80
        jmp     ,u
lnleft  negb                    ; dx
        cmpb    <ldy
        bls     lnyl
        stb     <tmp
        incb
        stb     <lcnt
        lda     <ldy
        ldb     <tmp
        jsr     fracof
        stb     <lfrac
        ldb     <lx0
        andb    #7
        aslb
        ldu     #XLT
        ldu     b,u
        ldd     #$0080
        jmp     ,u
lnyl    stb     <tmp
        lda     <ldy
        inca
        sta     <lcnt
        lda     <tmp
        ldb     <ldy
        jsr     fracof
        stb     <lfrac
        ldb     <lx0
        andb    #7
        aslb
        ldu     #YLT
        ldu     b,u
        ldb     #$80
        jmp     ,u
lnflat  lda     <lx0            ; along one line: a span
        cmpa    <lx1
        bls     lnfl1
        ldb     <lx1
        sta     <lx1
        stb     <lx0
lnfl1   lda     <ly0
        jmp     hspan

; fracof: B = A * 256 / B, at most 255 (A <= B; 0 if B is 0)
fracof  tstb
        beq     fo0
        cmpb    #16             ; both under 16: the table
        bhs     fo2
        asla
        asla
        asla
        asla
        stb     <mt
        adda    <mt
        tfr     a,b
        clra
        ldu     #FRT
        leau    d,u
        ldb     ,u
        rts
fo2     pshs    a
        clra
        aslb
        rola
        ldu     #RCP8
        leau    d,u
        ldd     ,u
        sta     <mt
        lda     ,s
        mul
        sta     <mt+1
        puls    a
        ldb     <mt
        mul
        addb    <mt+1
        adca    #0
        tsta
        beq     fo1
        ldb     #255
fo1     rts
fo0     clrb
        rts

; hspan: line A from lx0 to lx1 (lx0 <= lx1)
hspan   ldb     #32
        mul
        addd    <bpage
        tfr     d,x
        ldb     <lx0
        lsrb
        lsrb
        lsrb
        abx
        stb     <tmp
        ldb     <lx1
        lsrb
        lsrb
        lsrb
        subb    <tmp            ; bytes after the first
        stb     <tmp
        ldu     #LMASK
        ldb     <lx0
        andb    #7
        lda     b,u             ; the first byte's points
        ldu     #RMASK
        ldb     <lx1
        andb    #7
        ldb     b,u             ; the last's
        tst     <tmp
        bne     hs1
        stb     <tmp+1          ; all in one byte
        anda    <tmp+1
        ora     ,x
        sta     ,x
        rts
hs1     stb     <tmp+1
        ora     ,x
        sta     ,x+
        lda     #$FF
        dec     <tmp
        beq     hs3
hs2     sta     ,x+
        dec     <tmp
        bne     hs2
hs3     lda     <tmp+1
        ora     ,x
        sta     ,x
        rts

; dot: a 2 x 2 point at (lx0, ly0), on the screen
dot     lda     <ly0
        ldb     #32
        mul
        addd    <bpage
        tfr     d,x
        ldb     <lx0
        lsrb
        lsrb
        lsrb
        abx
        ldu     #DOTM
        ldb     <lx0
        andb    #7
        lda     b,u
        sta     <tmp
        ora     ,x
        sta     ,x
        lda     <tmp
        ora     32,x
        sta     32,x
        cmpb    #7              ; its right half in the next byte
        bne     dt9
        lda     #$80
        ora     1,x
        sta     1,x
        lda     #$80
        ora     33,x
        sta     33,x
dt9     lda     <ly0
        cmpa    <ymin
        bhs     dt8
        sta     <ymin
dt8     inca
        cmpa    <ymax
        bls     dt7
        sta     <ymax
dt7     rts

; ---------------------------------------------------------------------------
; the eight copies, each way.  Across: A gathers the byte's points, B the
; error; down: A is the byte being written.
XRT     fdb     xr0,xr1,xr2,xr3,xr4,xr5,xr6,xr7
XLT     fdb     xl0,xl1,xl2,xl3,xl4,xl5,xl6,xl7
YRT     fdb     yr0,yr1,yr2,yr3,yr4,yr5,yr6,yr7
YLT     fdb     yl0,yl1,yl2,yl3,yl4,yl5,yl6,yl7

XR      macro
xr\1    ora     #\2
        addb    <lfrac
        bcs     xr\1s
        dec     <lcnt
        beq     xend
        endm
        XR      0,$80
        XR      1,$40
        XR      2,$20
        XR      3,$10
        XR      4,$08
        XR      5,$04
        XR      6,$02
        XR      7,$01
        ora     ,x              ; the byte is done: the next
        sta     ,x+
        clra
        bra     xr0
XRS     macro
xr\1s   ora     ,x              ; a line down after this point
        sta     ,x
        leax    32,x
        clra
        dec     <lcnt
        bne     xr\2
        rts
        endm
        XRS     0,1
        XRS     1,2
        XRS     2,3
        XRS     3,4
        XRS     4,5
        XRS     5,6
        XRS     6,7
xr7s    ora     ,x
        sta     ,x
        leax    33,x
        clra
        dec     <lcnt
        bne     xr0
        rts
xend    ora     ,x
        sta     ,x
        rts

XL      macro
xl\1    ora     #\2
        addb    <lfrac
        bcs     xl\1s
        dec     <lcnt
        beq     xend
        endm
        XL      7,$01
        XL      6,$02
        XL      5,$04
        XL      4,$08
        XL      3,$10
        XL      2,$20
        XL      1,$40
        XL      0,$80
        ora     ,x
        sta     ,x
        leax    -1,x
        clra
        bra     xl7
XLS     macro
xl\1s   ora     ,x
        sta     ,x
        leax    32,x
        clra
        dec     <lcnt
        bne     xl\2
        rts
        endm
        XLS     7,6
        XLS     6,5
        XLS     5,4
        XLS     4,3
        XLS     3,2
        XLS     2,1
        XLS     1,0
xl0s    ora     ,x
        sta     ,x
        leax    31,x
        clra
        dec     <lcnt
        bne     xl7
        rts

YR      macro
yr\1    lda     ,x
        ora     #\3
        sta     ,x
        leax    32,x
        addb    <lfrac
        bcs     yr\1s
        dec     <lcnt
        bne     yr\1
        rts
yr\1s   dec     <lcnt
        bne     yr\2
        rts
        endm
        YR      0,1,$80
        YR      1,2,$40
        YR      2,3,$20
        YR      3,4,$10
        YR      4,5,$08
        YR      5,6,$04
        YR      6,7,$02
yr7     lda     ,x
        ora     #$01
        sta     ,x
        leax    32,x
        addb    <lfrac
        bcs     yr7s
        dec     <lcnt
        bne     yr7
        rts
yr7s    leax    1,x
        dec     <lcnt
        bne     yr0
        rts

YL      macro
yl\1    lda     ,x
        ora     #\3
        sta     ,x
        leax    32,x
        addb    <lfrac
        bcs     yl\1s
        dec     <lcnt
        bne     yl\1
        rts
yl\1s   dec     <lcnt
        bne     yl\2
        rts
        endm
        YL      7,6,$01
        YL      6,5,$02
        YL      5,4,$04
        YL      4,3,$08
        YL      3,2,$10
        YL      2,1,$20
        YL      1,0,$40
yl0     lda     ,x
        ora     #$80
        sta     ,x
        leax    32,x
        addb    <lfrac
        bcs     yl0s
        dec     <lcnt
        bne     yl0
        rts
yl0s    leax    -1,x
        dec     <lcnt
        bne     yl7
        rts

; ---------------------------------------------------------------------------
; clrrows: lines A to B of the page being drawn, to black (A <= B); the
; sound kept going every 16 lines
clrrows sta     >cra
        stb     >crb
        subb    >cra
        incb
        stb     >crn            ; how many lines
        ldb     >crb            ; pushing down from the line after the last
        incb
        lda     #32
        mul
        addd    <bpage
        tfr     d,u
        ldd     #0
        ldx     #0
        ldy     #0
cr1     pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d
        dec     >crn
        beq     cr9
        lda     >crn
        anda    #15
        bne     cr2
        pshs    u
        jsr     mix
        puls    u
        ldx     #0
        ldy     #0
        clrb
cr2     clra
        bra     cr1
cr9     rts
