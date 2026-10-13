; ===========================================================================
; hud.asm -- the score line: the hero's score, his coins, the world, the time
;
;       NANO           WORLD   TIME
;       000000  @x00    1-1     400
;
; The top 16 lines of both pages: words on lines 1-7, figures on 9-15.  A
; character is one byte across, 7 lines.  When a figure changes, each page
; gets the characters that differ from what it shows, as it is drawn.
; ===========================================================================
SC_50   equ     0               ; addsc's amounts
SC_100  equ     1
SC_200  equ     2
SC_400  equ     3
SC_1000 equ     4
SC_5000 equ     5
SCORES  fcb     $00,$00,$50
        fcb     $00,$01,$00
        fcb     $00,$02,$00
        fcb     $00,$04,$00
        fcb     $00,$10,$00
        fcb     $00,$50,$00

; addsc: amount A added to the score (BCD, 6 digits)
addsc   ldb     #3
        mul
        ldx     #SCORES
        abx
        lda     <score+2
        adda    2,x
        daa
        sta     <score+2
        lda     <score+1
        adca    1,x
        daa
        sta     <score+1
        lda     <score
        adca    ,x
        daa
        sta     <score
        inc     <hudchg
        rts

; addcoin: one more coin; a hundred are a life
addcoin lda     <coins
        adda    #1
        daa
        sta     <coins
        bne     ac1
        inc     <lives          ; (99 + 1 wrapped to 00)
        lda     #FX_1UP
        jsr     sfx
ac1     lda     #FX_COIN
        jsr     sfx
        inc     <hudchg
        rts

; hudwords: the words, on both pages
hudwords ldd    #PAGEA
        std     <tmp2
        bsr     hw1
        ldd     #PAGEB
        std     <tmp2
hw1     ldx     #s_hud1
        ldd     <tmp2
        addd    #32*1
        jmp     htext

; hudfig: the figures, on both pages, in full (the level's start)
hudfig  clr     <hudchg
        clr     <hudpend
        jsr     hudstr          ; the line into HUDBUF
        ldx     #HUDBUF         ; as both pages will show it
        ldu     #HUDA
        ldy     #HUDB
        ldb     #28
hfg1    lda     ,x+
        sta     ,u+
        sta     ,y+
        decb
        bne     hfg1
        ldd     #PAGEA+32*9
        bsr     hfg2
        ldd     #PAGEB+32*9
hfg2    ldx     #HUDBUF
        jmp     htext

; hudpage: the figures on the page being drawn, only the characters that
; differ from what that page shows (a tick of the time is one or two)
hudpage tst     <hudchg         ; one has changed: the line made again
        beq     hpg1
        clr     <hudchg
        jsr     hudstr
        lda     #3
        sta     <hudpend
hpg1    ldx     #HUDA           ; this page's: its bit, its copy
        lda     #1
        ldu     <bpage
        cmpu    #PAGEA
        beq     hpg2
        ldx     #HUDB
        lda     #2
hpg2    bita    <hudpend
        beq     hpg9
        coma
        anda    <hudpend
        sta     <hudpend
        stx     <tmp2
        clrb
hpg3    ldx     #HUDBUF
        lda     b,x
        ldx     <tmp2
        cmpa    b,x
        beq     hpg4
        sta     b,x
        pshs    b
        ldu     <bpage
        leau    32*9,u
        leau    b,u
        jsr     hchar
        puls    b
hpg4    incb
        cmpb    #28
        blo     hpg3
hpg9    rts

; hudstr: the figures' line, as characters, into HUDBUF
hudstr  ldx     #HUDBUF
        ldb     #32
        lda     #' '
hs1     sta     ,x+
        decb
        bne     hs1
        ldx     #HUDBUF+1
        lda     <score          ; the score: six digits
        bsr     hex2
        lda     <score+1
        bsr     hex2
        lda     <score+2
        bsr     hex2
        ldx     #HUDBUF+9
        lda     #'@'
        sta     ,x+
        lda     #'x'
        sta     ,x+
        lda     <coins
        bsr     hex2
        ldx     #HUDBUF+17
        lda     #'1'
        sta     ,x+
        lda     #'-'
        sta     ,x+
        lda     <lev
        adda    #'0'
        sta     ,x+
        ldx     #HUDBUF+25
        lda     <htime          ; the time: three digits (BCD, 2 bytes)
        anda    #$0F
        adda    #'0'
        sta     ,x+
        lda     <htime+1
        bsr     hex2
        clr     HUDBUF+32
        rts
hex2    pshs    a
        lsra
        lsra
        lsra
        lsra
        adda    #'0'
        sta     ,x+
        puls    a
        anda    #$0F
        adda    #'0'
        sta     ,x+
        rts

; htext: the text at X (0 ends it) at screen address D, a byte a character
htext   tfr     d,u
ht1     lda     ,x+
        beq     ht9
        pshs    x,u
        bsr     hchar
        puls    x,u
        leau    1,u
        bra     ht1
ht9     rts

; hchar: character A at screen address U, its 7 lines
hchar   pshs    u
        bsr     glyph           ; X = its 7 bytes
        puls    u
        lda     ,x+
        sta     ,u
        lda     ,x+
        sta     32,u
        lda     ,x+
        sta     64,u
        lda     ,x+
        sta     96,u
        lda     ,x+
        sta     128,u
        lda     ,x+
        sta     160,u
        lda     ,x+
        sta     192,u
        rts

; glyph: character A's 7 bytes in the level's colours: X
glyph   suba    #32             ; its number in the font, from a table
        ldx     #FONTIDX
        ldb     a,x
gl2     lda     #7
        mul
        pshs    d
        ldx     #FONT3          ; the title's box: on its red
        tst     <fontbox
        bne     gl3
        ldx     #FONT1          ; the open air's colours, or the dark's
        lda     <lmode
        cmpa    #$E0
        beq     gl3
        ldx     #FONT2
gl3     puls    d
        leax    d,x
        rts

s_hud1  fcc     " NANO           WORLD   TIME"
        fcb     0

; --- the time ----------------------------------------------------------------
; htick: a unit off the time every 24 frames; at none, the hero is lost
htick   tst     <hdead
        bne     ht19
        dec     <htsub
        bne     ht19
        lda     #24
        sta     <htsub
        lda     <htime+1
        ora     <htime
        beq     ht19
        lda     <htime+1
        adda    #$99            ; - 1 in BCD
        daa
        sta     <htime+1
        lda     <htime
        adca    #$99
        daa
        sta     <htime
        inc     <hudchg
        lda     <htime
        ora     <htime+1
        bne     ht19
        jmp     hdie
ht19    rts
