; ===========================================================================
; text.asm -- the score lines, the messages, and text on the page
;
; The font is 5 x 7 in an 8-pixel cell (two bytes), 16 to a line.  A glyph
; row's bits become pixels through EXPN (a nibble to four pixels), then the
; colours: (pixels AND fg) OR (the rest AND bg), fg and bg colour bytes.
;
; The score lines (rows 1-7 and 9-15) are built as character codes in
; HUDTXT by the rules; each page remembers what it shows, and only the
; characters that differ are drawn again.
; ===========================================================================

; drawhud: the score lines on the page, where they have changed
drawhud ldx     <bps
        leay    PS_HUD,x
        ldu     #HUDTXT
        clrb                    ; the character's place (0-31)
dh1     lda     ,u+
        cmpa    ,y+
        beq     dh2
        sta     -1,y
        pshs    b,u,y
        bsr     hudch
        puls    b,u,y
dh2     incb
        cmpb    #32
        blo     dh1
        rts
; hudch: character A at place B (line B/16, column B mod 16)
hudch   pshs    a
        ldx     #$FF55          ; line 0: orange on cyan
        bitb    #16
        beq     hu1
        ldx     #$0055          ; line 1: buff on cyan
hu1     stx     <tx_fg
        jsr     settx
        tfr     b,a
        anda    #15
        asla
        ldx     <bpage
        leax    a,x
        bitb    #16
        beq     hu2
        leax    9*32,x
        bra     hu3
hu2     leax    1*32,x
hu3     puls    a
        ; (on into dchar)

; dchar: character A with its cell's top left at X, in CTAB's colours
dchar   ldb     #7
        mul
        addd    #BIGF
        tfr     d,u
        ldy     #CTAB
        lda     #7
        sta     <tx_n
dc1     ldb     ,u+
        tfr     b,a
        lsra
        lsra
        lsra
        lsra
        lda     a,y
        sta     ,x
        andb    #$0F
        ldb     b,y
        stb     1,x
        leax    32,x
        dec     <tx_n
        bne     dc1
        rts

; settx: CTAB for tx_fg on tx_bg: a nibble of a glyph row as its byte
settx   pshs    d,x,u
        ldd     <tx_fg
        cmpd    <ctcol
        beq     stx9
        std     <ctcol
        ldx     #EXPN
        ldu     #CTAB
stx1    lda     ,x+
        tfr     a,b
        anda    <tx_fg
        comb
        andb    <tx_bg
        stb     <tx_t
        ora     <tx_t
        sta     ,u+
        cmpu    #CTAB+16
        blo     stx1
stx9    puls    d,x,u,pc

; ctxt: the string at X centred on the line whose glyphs start at row A
ctxt    jsr     settx
        stx     <tmp3
        pshs    a
        clrb
ct0     lda     ,x+
        cmpa    #$FF
        beq     ct2
        incb
        bra     ct0
ct2     stb     <tmp2
        lda     #16
        suba    <tmp2
        sta     <tmp2+1         ; its first byte
        puls    a
        ldb     #32
        mul
        addd    <bpage
        addb    <tmp2+1
        adca    #0
        tfr     d,x
        ldu     <tmp3
ct3     lda     ,u+
        cmpa    #$FF
        beq     ct9
        pshs    x,u
        bsr     dchar
        puls    x,u
        leax    2,x
        bra     ct3
ct9     rts

; mline: the string at X as a message, centred on row A, in a box of
; tx_bg a pixel row and a byte bigger all round
mline   pshs    a,x
        clrb
tl0     lda     ,x+
        cmpa    #$FF
        beq     tl1
        incb
        bra     tl0
tl1     stb     <tmp2+1         ; its length L: the box from byte 15 - L,
        lda     #15
        suba    <tmp2+1
        sta     <tmp2
        lda     <tmp2+1         ;   2L + 2 bytes,
        asla
        adda    #2
        sta     <tmp2+1
        lda     ,s              ;   from the row above it, 9 rows
        deca
        ldb     #9
        bsr     fillr
        ldd     <tmp2
        std     <mbox
        puls    a,x
        jsr     ctxt
        ldd     <mbox           ; (the box, for setmsg)
        std     <tmp2
        rts

; fillr: B rows from row A, tmp2+1 bytes from byte tmp2, all tx_bg
fillr   stb     <tx_n
        ldb     #32
        mul
        addd    <bpage
        addb    <tmp2
        adca    #0
        tfr     d,x
fr1     pshs    x
        ldb     <tmp2+1
        lda     <tx_bg
fr2     sta     ,x+
        decb
        bne     fr2
        puls    x
        leax    32,x
        dec     <tx_n
        bne     fr1
        rts

; drawmsg: the message, if there is one, over the sky: its boxes from MIMG
; (and the mountains under them drawn again next time)
drawmsg ldd     <msgt
        beq     dm9
        ldx     <bps            ; ($0100: no place the mountains are drawn at,
        ldd     #$0100          ;   but not a whole-page screen's mark either)
        std     PS_BGX,x
        ldx     <bpage
        leax    MROW1*32,x
        ldu     #MIMG
        ldd     <mbox1
        bsr     dm1
        ldx     <bpage
        leax    MROW2*32,x
        ldu     #MIMG+10*32
        ldd     <mbox2
dm1     tstb                    ; A its first byte, B its bytes (0: none)
        beq     dm9
        leax    a,x
        leau    a,u
        lsrb
        stb     <tx_t
        lda     #9
        sta     <tx_n
dm2     pshs    x,u
        ldb     <tx_t
dm3     pulu    a
        sta     ,x+
        pulu    a
        sta     ,x+
        decb
        bne     dm3
        puls    x,u
        leax    32,x
        leau    32,u
        dec     <tx_n
        bne     dm2
dm9     rts

; setmsg: the message: X its first line, U its second (0: none), for D
; fields; drawn into MIMG (rows MROW1 and MROW2 on, as they would be on a
; page), buff on orange
setmsg  std     <msgt
        ldy     #MSG1
        bsr     sg0
        tfr     u,x
        ldy     #MSG2
        bsr     sg0
        ldd     <bpage
        pshs    d
        ldd     #MIMG-MROW1*32
        std     <bpage
        ldd     #$00FF
        std     <tx_fg
        ldd     #0
        std     <mbox1
        std     <mbox2
        ldx     #MSG1
        lda     ,x
        cmpa    #$FF
        beq     sg4
        lda     #MROW1+1
        jsr     mline
        ldd     <tmp2
        std     <mbox1
sg4     ldx     #MSG2
        lda     ,x
        cmpa    #$FF
        beq     sg5
        lda     #MROW2+1
        jsr     mline
        ldd     <tmp2
        std     <mbox2
sg5     puls    d
        std     <bpage
        rts
sg0     cmpx    #0
        beq     sg2
sg1     lda     ,x+
        sta     ,y+
        cmpa    #$FF
        bne     sg1
        rts
sg2     lda     #$FF
        sta     ,y
        rts

; --- building lines of text (the score lines, the messages) -----------------
; sput: the string at X to U, U on past it (not its end)
sput    lda     ,x+
        cmpa    #$FF
        beq     sp9
        sta     ,u+
        bra     sput
sp9     rts

; spc: B spaces at U
spc     lda     #C_SP
sc1     sta     ,u+
        decb
        bne     sc1
        rts

; num3: A as three digits at U; numw: D (0-999); leading noughts as spaces
num3    tfr     a,b
        clra
numw    pshs    d
        lda     #C_0
        sta     ,u
        ldd     ,s
nw1     cmpd    #100
        blo     nw2
        subd    #100
        inc     ,u
        bra     nw1
nw2     leau    1,u
        tfr     b,a
        ldb     #C_0
nw3     cmpa    #10
        blo     nw4
        suba    #10
        incb
        bra     nw3
nw4     stb     ,u+
        adda    #C_0
        sta     ,u+
        lda     -3,u
        cmpa    #C_0
        bne     nw5
        lda     #C_SP
        sta     -3,u
        lda     -2,u
        cmpa    #C_0
        bne     nw5
        lda     #C_SP
        sta     -2,u
nw5     puls    d,pc

; bcd6: the three BCD bytes at X as six digits at U
bcd6    ldb     #3
bc1     lda     ,x
        lsra
        lsra
        lsra
        lsra
        adda    #C_0
        sta     ,u+
        lda     ,x+
        anda    #15
        adda    #C_0
        sta     ,u+
        decb
        bne     bc1
        rts
