; ===========================================================================
; gfx.asm -- drawing on the screens
;
; A screen is the whole building: 1024 lines of 128 bytes in 16 blocks,
; 64 lines a block.  scrpos puts the block a line is in, and the next, in
; the window at $8000-$BFFF, so anything up to 64 lines tall from there is
; in reach at U, U+128, ...
;
; Sprites are drawn over what is there, and what was there is saved first
; (saverect) and put back before the next frame on that screen (restore),
; the last saved first.
; ===========================================================================

; scrpos: D = a line of the building, tx = a byte column -> U its address
; in the window, the blocks in the window, sblk the first.  D kept.
scrpos  pshs    d
        lslb
        rola
        lslb
        rola
        adda    <bufblk
        sta     <sblk
        sta     MMU4
        inca
        sta     MMU5
        puls    d
        pshs    d
        andb    #63
        lsrb
        tfr     b,a
        ldb     #0
        rorb
        addb    <tx
        adca    #$80
        tfr     d,u
        puls    d,pc

; saverect: U = a place on the screen, A = lines, B = bytes across (even,
; 2-16): copied into the save area and listed.  C set: no room (nothing
; saved).  U and X kept.
saverect
        stb     <sw
        sta     <sh
        pshs    x,u
        ldx     <rlp
        cmpx    <rlend
        bhs     svfull
        mul
        addd    <svp
        cmpd    <svend
        bhi     svfull
        lda     <sblk
        sta     ,x
        stu     1,x
        ldb     <sw
        stb     3,x
        lda     <sh
        sta     4,x
        ldy     <svp
        sty     5,x
        leax    7,x
        stx     <rlp
        ldx     #sv_end
        ldb     <sw
        lslb
        negb
        leax    b,x
        stx     <sjmp
sv_row  jmp     [sjmp]
        ldd     14,u
        std     14,y
        ldd     12,u
        std     12,y
        ldd     10,u
        std     10,y
        ldd     8,u
        std     8,y
        ldd     6,u
        std     6,y
        ldd     4,u
        std     4,y
        ldd     2,u
        std     2,y
        ldd     ,u
        std     ,y
sv_end  leau    128,u
        ldb     <sw
        leay    b,y
        dec     <sh
        bne     sv_row
        sty     <svp
        andcc   #$FE
        puls    x,u,pc
svfull  orcc    #1
        puls    x,u,pc

; copyrect: Y = bytes (B across, A lines, one line after another) onto the
; screen at U.  Y ends past them.
copyrect
        stb     <sw
        sta     <sh
        ldx     #cp_end
        lslb
        negb
        leax    b,x
        stx     <sjmp
cp_row  jmp     [sjmp]
        ldd     14,y
        std     14,u
        ldd     12,y
        std     12,u
        ldd     10,y
        std     10,u
        ldd     8,y
        std     8,u
        ldd     6,y
        std     6,u
        ldd     4,y
        std     4,u
        ldd     2,y
        std     2,u
        ldd     ,y
        std     ,u
cp_end  leau    128,u
        ldb     <sw
        leay    b,y
        dec     <sh
        bne     cp_row
        rts

; setback: the lists for the screen being drawn (back)
setback ldb     <back
        beq     sb0
        ldd     #RL1
        std     <rlbase
        addd    #RLN
        std     <rlend
        ldd     #SAVE1
        std     <svbase
        ldd     #SAVE1+$1000
        std     <svend
        ldd     <rlp1
        std     <rlp
        lda     #SCRB1
        sta     <bufblk
        rts
sb0     ldd     #RL0
        std     <rlbase
        addd    #RLN
        std     <rlend
        ldd     #SAVE0
        std     <svbase
        ldd     #SAVE0+$1000
        std     <svend
        ldd     <rlp0
        std     <rlp
        lda     #SCRB0
        sta     <bufblk
        rts

; endback: keep where the list got to, for next time
endback ldd     <rlp
        tst     <back
        beq     eb0
        std     <rlp1
        rts
eb0     std     <rlp0
        rts

; restore: put back everything saved on this screen, last first
restore ldx     <rlp
rs1     cmpx    <rlbase
        beq     rs9
        leax    -7,x
        lda     ,x
        sta     MMU4
        inca
        sta     MMU5
        ldu     1,x
        ldy     5,x
        lda     4,x
        ldb     3,x
        pshs    x
        bsr     copyrect
        puls    x
        bra     rs1
rs9     stx     <rlp
        ldd     <svbase
        std     <svp
        rts

; drawspr: A = sprite, B = variant (dir * 2 + dot & 1), sx = its dot,
; sy = the line of the top of its 24-line box.  Saved under, then drawn.
drawspr pshs    a
        lslb
        lslb
        lslb
        ldx     #sprtab
        abx
        puls    a
        ldb     #32
        mul
        leax    d,x
        lda     ,x
        sta     MMU2
        lda     <sx
        lsra
        adda    3,x
        sta     <tx
        ldb     4,x
        clra
        addd    <sy
        lbsr    scrpos
        lda     6,x
        ldb     5,x
        bsr     saverect
        bcs     ds9
        leau    128,u
        jsr     [1,x]
ds9     rts

; putbox: Y = a picture in strips of 16 bytes across (t0 strips, t1 lines
; each), D = the line, tx = the column: saved under and copied on
putbox  lbsr    scrpos
pb1     lda     <t1
        ldb     #16
        pshs    y
        lbsr    saverect
        puls    y
        bcs     pb9
        pshs    u
        lda     <t1
        ldb     #16
        bsr     copyrect
        puls    u
        leau    16,u
        dec     <t0
        bne     pb1
pb9     rts

; ---------------------------------------------------------------------------
; pictures of the building (in the bank BIMG, opaque, at even dots)

; putimg: X = the picture (width, lines, bytes), D = line, tx = column
putimg  lbsr    scrpos
        ldb     ,x+
        stb     <sw
        lda     ,x+
        sta     <sh
pi1     ldb     <sw
        pshs    u
pi2     lda     ,x+
        sta     ,u+
        decb
        bne     pi2
        puls    u
        leau    128,u
        dec     <sh
        bne     pi1
        rts

; putclip: as putimg but only the columns left of t5
putclip lbsr    scrpos
        ldb     ,x+
        stb     <sw
        lda     ,x+
        sta     <sh
pc1     ldb     <sw
        lda     <tx
        sta     <t4
        pshs    u
pc2     lda     ,x+
        pshs    a
        lda     <t4
        cmpa    <t5
        puls    a
        bhs     pc3
        sta     ,u
pc3     leau    1,u
        inc     <t4
        decb
        bne     pc2
        puls    u
        leau    128,u
        dec     <sh
        bne     pc1
        rts

; fillrect: D = line, tx = column, t0 = bytes across, t1 = lines, t2 = the byte
fillrect
        lbsr    scrpos
fr1_    ldb     <t0
        lda     <t2
        pshs    u
fr2_    sta     ,u+
        decb
        bne     fr2_
        puls    u
        leau    128,u
        dec     <t1
        bne     fr1_
        rts

; ---------------------------------------------------------------------------
; pictures in RAM (the HUD and the messages), in strips 16 bytes across:
; the dot (x, y) of a picture at Y, t1 lines tall, is in strip x / 32 at
; y * 16 + (x & 31) / 2.

; boxclr: Y = picture, t0 strips, t1 lines, A = the colour
boxclr  pshs    x,y
        tfr     a,b
        lslb
        lslb
        lslb
        lslb
        stb     <t2
        ora     <t2
        pshs    a
        lda     <t1
        ldb     <t0
        mul
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        tfr     d,x
        puls    a
bc1     sta     ,y+
        leax    -1,x
        bne     bc1
        puls    x,y,pc

; boxdot: Y = picture, t1 lines, A = x, B = y, t3 = colour
boxdot  pshs    d,x
        pshs    a
        lda     #16
        mul                     ; D = y * 16
        tfr     d,x
        lda     ,s
        lsra
        lsra
        lsra
        lsra
        lsra                    ; the strip
        ldb     <t1
        lslb
        lslb
        lslb
        lslb                    ; (lines * 16: under 256 for 11 lines)
        mul
        leax    d,x
        lda     ,s+
        anda    #31
        lsra
        bcs     bd1
        leax    a,x
        tfr     y,d
        leax    d,x
        lda     ,x
        anda    #$0F
        ldb     <t3
        lslb
        lslb
        lslb
        lslb
        pshs    b
        ora     ,s+
        sta     ,x
        puls    d,x,pc
bd1     leax    a,x
        tfr     y,d
        leax    d,x
        lda     ,x
        anda    #$F0
        ora     <t3
        sta     ,x
        puls    d,x,pc

; boxtext: X = text (0 ends it), Y = picture, t1 its lines, A = the first
; dot, B = the line, t3 = colour.  Six dots a character.
boxtext pshs    d,x
        sta     <t4
        stb     <t5
bt1     lda     ,x+
        beq     bt9
        pshs    x
        suba    #32
        ldb     #7
        mul
        ldx     #font
        leax    d,x
        clr     <t2             ; the glyph's line
bt2     lda     ,x+
        pshs    x
        ldb     <t4
        stb     ,-s
bt3     lsla
        bcc     bt4
        pshs    a
        lda     1,s
        ldb     <t5
        addb    <t2
        bsr     boxdot
        puls    a
bt4     inc     ,s
        tsta
        bne     bt3
        leas    1,s
        puls    x
        inc     <t2
        ldb     <t2
        cmpb    #7
        blo     bt2
        puls    x
        lda     <t4
        adda    #6
        sta     <t4
        bra     bt1
bt9     puls    d,x,pc

; ---------------------------------------------------------------------------
; on the screen itself, a dot at a time (the title)

; fdot: w0 = line, t4 = x, t3 = colour
fdot    pshs    d,u
        lda     <t4
        lsra
        sta     <tx
        ldd     <w0
        lbsr    scrpos
        lda     <t4
        lsra
        bcs     fd1
        lda     ,u
        anda    #$0F
        ldb     <t3
        lslb
        lslb
        lslb
        lslb
        pshs    b
        ora     ,s+
        sta     ,u
        puls    d,u,pc
fd1     lda     ,u
        anda    #$F0
        ora     <t3
        sta     ,u
        puls    d,u,pc

; bigtext: X = text, t4 = x, w0 = line, t3 = colour, t2 = the scale
bigtext pshs    d,x,y
        ldd     <w0
        std     <w1
        lda     <t4
        sta     <t0
bg1     lda     ,x+
        lbeq    bg9
        pshs    x
        suba    #32
        ldb     #7
        mul
        ldx     #font
        leax    d,x
        ldd     <w1
        std     <w2
        lda     #7
        sta     <t1
bg2     lda     ,x+
        ldb     <t2
        stb     <t5
bg3     pshs    a
        pshs    a
        ldb     <t0
        stb     <t4
        ldb     #5
        pshs    b
bg4     lda     1,s
        lsla
        sta     1,s
        bcc     bg6
        ldb     <t2
bg5     pshs    b
        ldd     <w2
        std     <w0
        lbsr    fdot
        inc     <t4
        puls    b
        decb
        bne     bg5
        bra     bg7
bg6     lda     <t4
        adda    <t2
        sta     <t4
bg7     dec     ,s
        bne     bg4
        leas    2,s
        ldd     <w2
        addd    #1
        std     <w2
        puls    a
        dec     <t5
        bne     bg3
        dec     <t1
        bne     bg2
        puls    x
        lda     <t2
        ldb     #6
        mul
        addb    <t0
        stb     <t0
        lbra    bg1
bg9     ldd     <w1
        std     <w0
        puls    d,x,y,pc
