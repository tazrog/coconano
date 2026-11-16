; ===========================================================================
; screen.asm -- the picture: a screen's tiles, the slide from one screen to
; the next, the status lines, and text
;
; A screen is 16 x 11 tiles, each two bytes by 14 lines, drawn into a
; background buffer (xbase) at the same offsets as on a page.  A picture on
; a page holding an older background copies the whole of it; otherwise it
; puts the background back under last time's sprites (unspr) and draws
; them again.  Going to the next screen, its tiles are drawn into the other
; buffer (xnew) and each picture shows the two side by side, a tile further
; on each time: 16 pictures across, 11 down, as the original slides.
;
; The status lines are RG6 seen as artifact colours: a byte's pixels are
; 00 black, 01 blue, 10 orange, 11 white.  The playfield's are CG6's:
; 00 green, 01 yellow, 10 blue, 11 red.
; ===========================================================================
C_BLU   equ     $55             ; whole bytes of a colour, the status lines'
C_ORA   equ     $AA
C_WHT   equ     $FF
P_YEL   equ     $55             ; and the playfield's
P_BLU   equ     $AA
P_RED   equ     $FF

; ---------------------------------------------------------------------------
; drawbg: ROOMT's tiles into the background buffer at U (its base)
drawbg  stu     <tmp4
        ldy     #ROOMT
        clr     <kk             ; the row
db1     ldb     <kk             ; its first line: (PTOP + 14 r) x 32
        lda     #TROW
        mul
        addb    #PTOP
        adca    #0
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        addd    <tmp4
        std     <tmp3
        lda     #16
        sta     <dcnt
db2     ldb     ,y+             ; this tile: TILES + t x 28
        lda     #28
        mul
        addd    #TILES
        tfr     d,u
        ldx     <tmp3
        ldd     ,u
        std     ,x
        ldd     2,u
        std     32,x
        ldd     4,u
        std     64,x
        ldd     6,u
        std     96,x
        ldd     8,u
        std     128,x
        ldd     10,u
        std     160,x
        ldd     12,u
        std     192,x
        ldd     14,u
        std     224,x
        leax    256,x
        ldd     16,u
        std     ,x
        ldd     18,u
        std     32,x
        ldd     20,u
        std     64,x
        ldd     22,u
        std     96,x
        ldd     24,u
        std     128,x
        ldd     26,u
        std     160,x
        ldd     <tmp3
        addd    #2
        std     <tmp3
        dec     <dcnt
        bne     db2
        pshs    y               ; (mix uses Y)
        jsr     mix
        puls    y
        inc     <kk
        lda     <kk
        cmpa    #11
        blo     db1
        rts

; tileat: the tile on the screen at colour pixel A, line B: its number in
; A, its flags in B, its place in tix (off the playfield: solid)
tileat  cmpb    #PTOP
        blo     ta8
        cmpb    #192
        bhs     ta8
        lsra                    ; the column
        lsra
        lsra
        pshs    a
        subb    #PTOP
        ldx     #DIV14
        abx
        ldb     ,x              ;   the row
        lda     #16
        mul
        addb    ,s+
        stb     <tix            ;   (its place in ROOMT)
        ldx     #ROOMT
        abx
        lda     ,x
        ldx     #TPROP
        ldb     a,x
        rts
ta8     clra
        ldb     #TS_SOLID
        rts
; tileset: tile A at column, row: B (row x 16 + column) in ROOMT, and the
; background buffer too, and the version moved on (the pages copy it)
tileset pshs    a,b
        ldx     #ROOMT
        abx
        sta     ,x
        jsr     redraw1
        puls    a,b,pc
; redraw1: the tile at B (row x 16 + column) drawn again into the background
redraw1 pshs    b
        ldx     #ROOMT
        abx
        lda     ,x
        sta     <tmp+1          ; the tile
        ldb     ,s
        tfr     b,a
        anda    #15
        sta     <tmp            ; the column
        lsrb
        lsrb
        lsrb
        lsrb                    ; the row
        lda     #TROW
        mul
        addb    #PTOP
        adca    #0
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        addd    <xbase
        addb    <tmp
        adca    #0
        addb    <tmp
        adca    #0
        tfr     d,x
        puls    b
        ldb     <tmp+1
        lda     #28
        mul
        addd    #TILES
        tfr     d,u
        ldb     #14
rd1     lda     ,u+
        sta     ,x
        lda     ,u+
        sta     1,x
        leax    32,x
        decb
        bne     rd1
        inc     <roomver
        rts

; ---------------------------------------------------------------------------
; copybg: the background (xbase) onto the back page, the whole playfield
copybg  ldd     <xbase
        addd    #PTOP*32
        tfr     d,u
        ldd     <bpage
        addd    #PTOP*32
        tfr     d,y
        lda     #192-PTOP
        sta     <ecnt
cb1     bsr     cpline
        leay    32,y
        lda     <ecnt
        anda    #15
        bne     cb2
        pshs    u,y
        jsr     mix
        puls    u,y
cb2     dec     <ecnt
        bne     cb1
        rts
; cpline: 32 bytes from U (on) to Y
cpline  pulu    d,x
        std     ,y
        stx     2,y
        pulu    d,x
        std     4,y
        stx     6,y
        pulu    d,x
        std     8,y
        stx     10,y
        pulu    d,x
        std     12,y
        stx     14,y
        pulu    d,x
        std     16,y
        stx     18,y
        pulu    d,x
        std     20,y
        stx     22,y
        pulu    d,x
        std     24,y
        stx     26,y
        pulu    d,x
        std     28,y
        stx     30,y
        rts
; cpn: B bytes (even, 0-32) from U on to Y; Y left where they start.  Four
; bytes a time with PULU into an unrolled line, entered part way along so
; its fixed offsets fall from Y on (Y moved back by as much first).
cpn     bitb    #2
        beq     cn1
        ldx     ,u++
        stx     ,y++
cn1     lsrb
        lsrb
        beq     cn9
        negb
        addb    #8              ; the chunk to start at, j
        stb     <tlead
        aslb
        aslb                    ; Y - 4j
        negb
        leay    b,y
        ldb     <tlead
        aslb
        ldx     #CPBT
        jmp     [b,x]
cn9     rts
CPBT    fdb     cpb0,cpb1,cpb2,cpb3,cpb4,cpb5,cpb6,cpb7
cpb0    pulu    d,x
        std     0,y
        stx     2,y
cpb1    pulu    d,x
        std     4,y
        stx     6,y
cpb2    pulu    d,x
        std     8,y
        stx     10,y
cpb3    pulu    d,x
        std     12,y
        stx     14,y
cpb4    pulu    d,x
        std     16,y
        stx     18,y
cpb5    pulu    d,x
        std     20,y
        stx     22,y
cpb6    pulu    d,x
        std     24,y
        stx     26,y
cpb7    pulu    d,x
        std     28,y
        stx     30,y
        rts

; slide: the slide's picture k (scrk, 1-16 across, 1-11 down) of its way
; (scrdir: 0 north, 1 east, 2 south, 3 west), the old screen at xbase, the
; new at xnew
slide   lda     <scrdir
        lbeq    slnorth
        cmpa    #2
        lbeq    slsouth
        clr     <kk             ; the line, 0-153
sl1     ldb     <kk
        addb    #PTOP
        clra
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        std     <tmp            ; the line's offset
        addd    <bpage
        tfr     d,y
        lda     <scrdir
        cmpa    #1
        bne     sl3
        ldd     <tmp            ; east: the old on by 2k, then the new
        addd    <xbase
        addb    <scrk
        adca    #0
        addb    <scrk
        adca    #0
        tfr     d,u
        ldb     #16             ;   (32 - 2k bytes)
        subb    <scrk
        aslb
        jsr     cpn
        ldd     <tmp            ; the new from the line's byte 32 - 2k
        addd    <bpage
        addd    #32
        subb    <scrk
        sbca    #0
        subb    <scrk
        sbca    #0
        tfr     d,y
        ldd     <tmp
        addd    <xnew
        tfr     d,u
        ldb     <scrk
        aslb
        jsr     cpn
        bra     sl4
sl3     ldd     <tmp            ; west: the new's last 2k, then the old
        addd    <xnew
        addd    #32
        subb    <scrk
        sbca    #0
        subb    <scrk
        sbca    #0
        tfr     d,u
        ldb     <scrk
        aslb
        jsr     cpn
        ldd     <tmp            ; the old from the line's byte 2k
        addd    <bpage
        addb    <scrk
        adca    #0
        addb    <scrk
        adca    #0
        tfr     d,y
        ldd     <tmp
        addd    <xbase
        tfr     d,u
        ldb     #16
        subb    <scrk
        aslb
        jsr     cpn
sl4     lda     <kk
        anda    #15
        bne     sl5
        jsr     mix
sl5     inc     <kk
        lda     <kk
        cmpa    #192-PTOP
        lblo    sl1
        rts
; north: the new screen's last 14k lines over the old's first ones
slnorth lda     <scrk
        ldb     #TROW
        mul
        stb     <tmp3           ; 14k
        clr     <kk
sn1     ldb     <kk
        cmpb    <tmp3
        bhs     sn2
        addb    #192-PTOP       ; the new: line L + 154 - 14k
        subb    <tmp3
        ldx     <xnew
        bra     sn3
sn2     subb    <tmp3           ; the old: line L - 14k
        ldx     <xbase
sn3     bsr     slline
        inc     <kk
        lda     <kk
        cmpa    #192-PTOP
        blo     sn1
        rts
slsouth lda     <scrk
        ldb     #TROW
        mul
        stb     <tmp3
        clr     <kk
ss1     ldb     <kk
        addb    <tmp3           ; L + 14k
        cmpb    #192-PTOP
        bhs     ss2
        ldx     <xbase
        bra     ss3
ss2     subb    #192-PTOP
        ldx     <xnew
ss3     bsr     slline
        inc     <kk
        lda     <kk
        cmpa    #192-PTOP
        blo     ss1
        rts
; slline: playfield line B of the buffer at X onto playfield line kk
slline  stx     <tmp2
        addb    #PTOP
        clra
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        addd    <tmp2
        tfr     d,u
        ldb     <kk
        addb    #PTOP
        clra
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        addd    <bpage
        tfr     d,y
        jsr     cpline
        lda     <kk
        anda    #15
        bne     sll9
        jsr     mix
sll9    rts

; ---------------------------------------------------------------------------
; the status lines, drawn whole on a page whose version is old
hud     ldx     <bps
        lda     <hudver
        cmpa    PS_HV,x
        lbeq    hd99
        sta     PS_HV,x
        clr     <tbg            ; black
        ldx     <bpage
        ldb     #PTOP
        lda     #32
        jsr     clrbox
        jsr     minimap         ; the map
        jsr     mix
        lda     #C_WHT          ; the counts: a rupee, a key, a bomb
        sta     <tcol
        ldb     #FR_HRUP
        lda     #8
        ldx     #rupees
        jsr     hcount
        ldb     #FR_HKEY
        lda     #18
        ldx     #keys
        jsr     hcount
        ldb     #FR_HBOMB
        lda     #28
        ldx     #bombs
        jsr     hcount
        lda     #C_WHT          ; the B and A boxes
        sta     <tcol
        ldb     #3
        lda     #14
        jsr     rowadr2
        ldu     #s_b
        jsr     stext
        ldb     #3
        lda     #17
        jsr     rowadr2
        ldu     #s_a
        jsr     stext
        ldb     #10
        lda     #14
        jsr     hbox
        ldb     #10
        lda     #17
        jsr     hbox
        lda     bsel           ; B's thing
        beq     hd2
        ldx     #BICON-1
        ldb     a,x
        pshs    b
        ldb     #14
        lda     #14
        jsr     rowadr2
        puls    b
        jsr     hicon
hd2     lda     items          ; A: the sword, or the blade of light
        bita    #IB_SWORD|IB_WSWD
        beq     hd3
        ldb     #FR_HSWD
        bita    #IB_WSWD
        beq     hd2a
        ldb     #FR_HWSWD
hd2a    pshs    b
        ldb     #14
        lda     #17
        jsr     rowadr2
        puls    b
        jsr     hicon
hd3     jsr     mix
        ; -LIFE- and the hearts
        lda     #C_ORA
        sta     <tcol
        ldb     #3
        lda     #23
        jsr     rowadr2
        ldu     #s_life
        jsr     stext
        clr     <kk             ; the heart: 0-15
hd4     lda     <kk
        asla                    ; 2k
        cmpa    hpmax
        bhs     hd99
        ldb     #FR_HFULL       ; full if hp >= 2k + 2
        adda    #2
        cmpa    hp
        bls     hd5
        ldb     #FR_HHALF       ; half if hp = 2k + 1
        deca
        cmpa    hp
        bls     hd5
        ldb     #FR_HEMP
hd5     pshs    b
        lda     <kk             ; its place: eight a row, two rows
        anda    #7
        adda    #23
        ldb     #13
        pshs    a
        lda     <kk
        cmpa    #8
        puls    a
        blo     hd6
        ldb     #21
hd6     jsr     rowadr2
        puls    b
        jsr     hicon
        inc     <kk
        bra     hd4
hd99    rts
s_b     fcb     C_B,$FF
s_a     fcb     C_A,$FF

; hcount: icon B at line A, byte 8; then X and the count at X (three
; figures) from byte 9
hcount  sta     <tmp3           ; the line
        stx     <tmp4           ; the count
        pshs    b
        ldb     <tmp3
        lda     #8
        jsr     rowadr2
        puls    b
        jsr     hicon
        ldb     [tmp4]
        ldu     #TBUF
        lda     #C_X
        sta     ,u+
        clra
hc1     cmpb    #100
        blo     hc2
        subb    #100
        inca
        bra     hc1
hc2     adda    #C_0
        sta     ,u+
        clra
hc3     cmpb    #10
        blo     hc4
        subb    #10
        inca
        bra     hc3
hc4     adda    #C_0
        sta     ,u+
        addb    #C_0
        stb     ,u+
        lda     #$FF
        sta     ,u
        ldb     <tmp3
        lda     #9
        jsr     rowadr2
        ldu     #TBUF
        jmp     stext

; hbox: a box's sides (white) at line B, byte A: two bytes across, 14 down
hbox    jsr     rowadr2
        ldd     #$FFFF
        std     ,x
        std     13*32,x
        ldb     #12
hb1     leax    32,x
        lda     ,x
        ora     #$C0
        sta     ,x
        lda     1,x
        ora     #$03
        sta     1,x
        decb
        bne     hb1
        rts

; hicon: a status line picture B (HUDI: 5 lines of a byte, the artifact
; colours) at X
hicon   lda     #5
        mul
        ldu     #HUDI
        leau    d,u
        ldb     #5
hi1     lda     ,u+
        sta     ,x
        leax    32,x
        decb
        bne     hi1
        rts

; minimap: a 24 x 24 square at bytes 1-6, lines 8-31: the land's 8 x 6
; screens, the hero's lit; or the dungeon's rooms seen, the hero's lit
minimap lda     <area
        cmpa    #2
        lbeq    mm9             ; (a cave: no map)
        ldx     <bpage
        leax    8*32+1,x
        lda     #C_BLU
        tst     <area
        beq     mm0
        clra                    ; (a dungeon: black, its rooms drawn on it)
mm0     ldb     #24
mm1     pshs    b
        ldb     #6
mm2     sta     ,x+
        decb
        bne     mm2
        leax    32-6,x
        puls    b
        decb
        bne     mm1
        tst     <area
        bne     mm5
        lda     <scrn           ; the land: the hero's screen, 2 x 3 white
        anda    #7
        ldb     #3
        mul
        addb    #4
        stb     <tmp
        lda     <scrn
        lsra
        lsra
        lsra
        ldb     #4
        mul
        addb    #8
        stb     <tmp+1
        ldd     #$0203
        jmp     mmbox
mm5     ldb     <dnum           ; a dungeon: each of its rooms seen
        ldx     #DROOM0
        lda     b,x
        sta     <kk             ;   (its first room)
        ldx     #DROOMN
        lda     b,x
        sta     <kk2            ;   (its rooms)
mm6     ldb     <kk
        ldx     #DFLAGS
        lda     b,x
        bita    #$20            ; seen
        beq     mm7
        jsr     mmroom
        lda     #C_ORA
        sta     <tcol
        ldd     #$0403
        jsr     mmboxc
mm7     inc     <kk
        dec     <kk2
        bne     mm6
        ldb     <room           ; the hero's, white
        stb     <kk
        jsr     mmroom
        ldd     #$0403
        jmp     mmbox
mm9     rts
; mmroom: room kk's square on the map: tmp its pixel across, tmp+1 its line
mmroom  ldb     <kk
        aslb
        ldx     #DXY
        abx
        lda     ,x              ; its column
        ldb     #5
        mul
        addb    #4
        stb     <tmp
        lda     1,x             ; its row
        ldb     #6
        mul
        addb    #9
        stb     <tmp+1
        rts
; mmbox: A pixels by B lines of white at pixel tmp, line tmp+1; mmboxc: of
; the colour tcol
mmbox   pshs    a
        lda     #C_WHT
        sta     <tcol
        puls    a
mmboxc  sta     <tmp2           ; across
        stb     <tmp2+1         ; down
mb1     lda     <tmp2
        sta     <dcnt
        lda     <tmp
        pshs    a
mb2     lda     <tmp
        ldb     <tmp+1
        jsr     pset
        inc     <tmp
        dec     <dcnt
        bne     mb2
        puls    a
        sta     <tmp
        inc     <tmp+1
        dec     <tmp2+1
        bne     mb1
        rts
; pset: the pixel at colour pixel A, line B of the back page, in tcol
pset    pshs    a
        lsra
        lsra
        pshs    a
        jsr     rowadr
        puls    b
        abx
        puls    a
        anda    #3
        ldu     #PIXM
        lda     a,u
        pshs    a
        coma
        anda    ,x
        sta     ,x
        puls    a
        anda    <tcol
        ora     ,x
        sta     ,x
        rts

; ---------------------------------------------------------------------------
; rowadr: X = the back page's line B, byte 0; rowadr2: line B, byte A
rowadr  clra
        aslb
        rola
        ldx     #ROW32
        ldd     d,x
        addd    <bpage
        tfr     d,x
        rts
rowadr2 pshs    a
        bsr     rowadr
        puls    b
        abx
        rts

; clrbox: A bytes by B lines from X cleared (to tbg's colour)
clrbox  sta     <dcnt
cbx1    pshs    x
        lda     <dcnt
        pshs    a
        lda     <tbg
cbx2    sta     ,x+
        dec     ,s
        bne     cbx2
        leas    1,s
        puls    x
        leax    32,x
        decb
        bne     cbx1
        rts

; stext: the string at U (character numbers, $FF ends) at X, the small face
; (3 x 5 in a byte), its pixels tcol and the rest tbg
stext   lda     ,u+
        cmpa    #$FF
        beq     stx9
        ldb     #5
        mul
        pshs    u,x
        ldu     #SMALLC
        leau    d,u
        ldb     #5
stx1    lda     ,u+
        pshs    a
        anda    <tcol
        sta     <tlead
        puls    a
        coma
        anda    <tbg
        ora     <tlead
        sta     ,x
        leax    32,x
        decb
        bne     stx1
        puls    u,x
        leax    1,x
        bra     stext
stx9    rts

; btext: likewise in the big face (5 x 7, two bytes), twice as tall
btext   lda     ,u+
        cmpa    #$FF
        beq     bt9
        ldb     #14
        mul
        pshs    u,x
        ldu     #BIGC
        leau    d,u
        ldb     #7
bt1     lda     ,u+
        anda    <tcol
        sta     ,x
        sta     32,x
        lda     ,u+
        anda    <tcol
        sta     1,x
        sta     33,x
        leax    64,x
        decb
        bne     bt1
        puls    u,x
        leax    2,x
        bra     btext
bt9     rts

; ctext: the string at U centred on line B in the small face; cbtext: the
; big face's likewise
ctext   bsr     slen
        nega
        adda    #32
        lsra
        jsr     rowadr2
        bra     stext
cbtext  bsr     slen
        asla
        nega
        adda    #32
        lsra
        jsr     rowadr2
        bra     btext
slen    pshs    u,b             ; (B, the line, kept)
        clra
sl_1    ldb     ,u+
        cmpb    #$FF
        beq     sl_2
        inca
        bra     sl_1
sl_2    puls    u,b,pc
