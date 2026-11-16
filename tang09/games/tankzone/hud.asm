; ===========================================================================
; hud.asm -- the top quarter: the messages, the radar, the score and tanks
;
; Laid out as the arcade's (its strings' places, at a quarter scale):
;
;   ENEMY IN RANGE              (radar)        tanks left
;   MOTION BLOCKED BY OBJECT                   SCORE        12000
;   ENEMY TO LEFT                              HIGH SCORE   34000
;
; The radar is drawn each picture (its circle copied in, the sweep and the
; blip on it).  The text is drawn on a page only when it is not already
; what that page shows: each page's state says what it has.
; ===========================================================================
PS_YMIN equ     0               ; the view's lines drawn on it
PS_YMAX equ     1
PS_MSG  equ     2               ; the messages on it (MS_ bits; $FF unknown)
PS_SC   equ     3               ; the score on it (3, BCD)
PS_HI   equ     6               ; the high score
PS_LIV  equ     9               ; the tanks shown
PS_BIG  equ     10              ; the big words over the view (0 none)
PS_LBL  equ     11              ; 1 once SCORE and HIGH SCORE are on it
PS_SIZE equ     16
MS_RANGE equ    1
MS_BLOCK equ    2
MS_LEFT equ     4
MS_RIGHT equ    8
MS_REAR equ     16

RAD_X   equ     128             ; the radar's middle
RAD_Y   equ     20
RAD_R   equ     15

; stext: the string at X (the font's numbers, $FF ends it) at x A (a
; multiple of 4), line B, in the small font
stext   pshs    a
        lda     #32
        mul
        addd    <bpage
        tfr     d,u
        puls    a
        tfr     a,b
        lsrb
        lsrb
        lsrb
        leau    b,u
        anda    #4
        sta     <thalf
stx1    ldb     ,x+
        cmpb    #$FF
        beq     stx9
        tfr     x,d             ; every 8 characters, the sound and the sync
        andb    #7
        bne     stx1a
        pshs    x,u
        jsr     mix
        puls    x,u
stx1a   ldb     -1,x
        lda     #5
        mul
        addd    #SMALLF
        tfr     d,y
        tst     <thalf
        bne     stx3
        ldb     #5              ; the left half of the byte
stx2    lda     ,y+
        ora     ,u
        sta     ,u
        leau    32,u
        decb
        bne     stx2
        leau    -160,u
        lda     #4
        sta     <thalf
        bra     stx1
stx3    leay    SMALLR-SMALLF,y ; the right half: the font shifted
        ldb     #5
stx4    lda     ,y+
        ora     ,u
        sta     ,u
        leau    32,u
        decb
        bne     stx4
        leau    -159,u
        clr     <thalf
        bra     stx1
stx9    rts

; btext: the string at X in the big font, a character a byte, from byte
; A of line B
btext   pshs    a
        lda     #32
        mul
        addd    <bpage
        tfr     d,u
        puls    b
        leau    b,u
bt1     ldb     ,x+
        cmpb    #$FF
        beq     bt9
        lda     #7
        mul
        addd    #BIGF
        tfr     d,y
        ldb     #7
bt2     lda     ,y+
        ora     ,u
        sta     ,u
        leau    32,u
        decb
        bne     bt2
        leau    -223,u
        bra     bt1
bt9     rts

; clrbox: lines B to B+A-1, bytes tmp to tmp+1 (inclusive), to black
clrbox  sta     <tmp2
        lda     #32
        mul
        addd    <bpage
        addb    <tmp
        adca    #0
        tfr     d,u
cb1     ldb     <tmp+1
        subb    <tmp
        incb
        clra
cb2     sta     ,u+
        decb
        bne     cb2
        ldb     <tmp+1
        subb    <tmp
        incb
        negb
        leau    b,u
        leau    32,u
        dec     <tmp2
        bne     cb1
        rts

; ---------------------------------------------------------------------------
; hudpage: the top quarter of the page being drawn, up to date
hudpage clr     <clt
        jsr     radar
        jsr     mix
        ldu     <bps
        ; the messages: each line drawn again only if it changed
        lda     <msgs
        eora    PS_MSG,u
        beq     hp4
        sta     <hmchg
        lda     <msgs
        sta     PS_MSG,u
        lda     <hmchg
        bita    #MS_RANGE
        beq     hp1
        ldb     #4
        jsr     hmclr
        lda     <msgs
        bita    #MS_RANGE
        beq     hp1
        ldx     #s_range
        lda     #12
        ldb     #4
        jsr     stext
hp1     lda     <hmchg
        bita    #MS_BLOCK
        beq     hp2
        ldb     #12
        jsr     hmclr
        lda     <msgs
        bita    #MS_BLOCK
        beq     hp2
        ldx     #s_block
        lda     #12
        ldb     #12
        jsr     stext
hp2     lda     <hmchg
        bita    #MS_LEFT|MS_RIGHT|MS_REAR
        beq     hp4
        ldb     #20
        jsr     hmclr
        lda     <msgs
        anda    #MS_LEFT|MS_RIGHT|MS_REAR
        beq     hp4
        ldx     #s_eleft
        bita    #MS_LEFT
        bne     hp3
        ldx     #s_eright
        bita    #MS_RIGHT
        bne     hp3
        ldx     #s_erear
hp3     lda     #12
        ldb     #20
        jsr     stext
hp4     jsr     mix
        ; the score
        ldu     <bps
        ldd     <score
        cmpd    PS_SC,u
        bne     hp5
        lda     <score+2
        cmpa    PS_SC+2,u
        beq     hp6
hp5     ldd     <score
        std     PS_SC,u
        lda     <score+2
        sta     PS_SC+2,u
        ldd     #$1C1F          ; the figures: bytes 28-31, lines 14-18
        std     <tmp
        lda     #5
        ldb     #14
        jsr     clrbox
        ldx     #score
        jsr     figures
        ldx     #FIGBUF
        lda     #228
        ldb     #14
        jsr     stext
hp6     jsr     mix
        ldu     <bps
        ldd     <hiscore
        cmpd    PS_HI,u
        bne     hp7
        lda     <hiscore+2
        cmpa    PS_HI+2,u
        beq     hp8
hp7     ldd     <hiscore
        std     PS_HI,u
        lda     <hiscore+2
        sta     PS_HI+2,u
        ldd     #$1C1F
        std     <tmp
        lda     #5
        ldb     #24
        jsr     clrbox
        ldx     #hiscore
        jsr     figures
        ldx     #FIGBUF
        lda     #228
        ldb     #24
        jsr     stext
hp8     ldu     <bps            ; the words: once
        lda     PS_LBL,u
        cmpa    #1
        beq     hp9
        lda     #1
        sta     PS_LBL,u
        ldx     #s_score
        lda     #164
        ldb     #14
        jsr     stext
        ldx     #s_hiscore
        lda     #164
        ldb     #24
        jsr     stext
hp9     ldu     <bps            ; the tanks left
        lda     <lives
        cmpa    PS_LIV,u
        beq     hp11
        sta     PS_LIV,u
        ldd     #$1420          ; bytes 20-31, lines 4-8
        std     <tmp
        lda     #5
        ldb     #4
        jsr     clrbox
        ldu     <bps
        lda     PS_LIV,u
        beq     hp11
        cmpa    #6
        blo     hp9a
        lda     #6
hp9a    sta     <tmp2
        ldx     <bpage
        leax    4*32+20,x
hp10    ldu     #TICON
        ldb     #5
        pshs    x
hp10a   lda     ,u+
        sta     ,x
        leax    32,x
        decb
        bne     hp10a
        puls    x
        leax    2,x
        dec     <tmp2
        bne     hp10
hp11    rts

; hmclr: a message's line (starting at line B) to black
hmclr   pshs    b
        ldd     #$010D          ; bytes 1-13
        std     <tmp
        puls    b
        lda     #5
        jmp     clrbox

; figures: the score at X (3 bytes, BCD) as six figures, leading zeros as
; spaces, into FIGBUF; tmp3 its first figure's place, from the left
figures ldu     #FIGBUF
        ldb     #3
        lda     #1              ; still in the leading zeros
        sta     <tmp3
fg1     lda     ,x
        lsra
        lsra
        lsra
        lsra
        bsr     fgone
        lda     ,x+
        anda    #$0F
        cmpb    #1              ; the last figure: 0 if all were zero
        bne     fg2
        clr     <tmp3
fg2     bsr     fgone
        decb
        bne     fg1
        lda     #$FF
        sta     ,u
        rts
fgone   tsta
        bne     fgo1
        tst     <tmp3
        beq     fgo1
        clr     ,u+             ; (a space)
        rts
fgo1    clr     <tmp3
        adda    #C_0
        sta     ,u+
        rts

; radar: its circle copied in, the sweep, and the enemy's blip
radar   ldx     #RADARBG
        ldu     <bpage
        leau    (RAD_Y-RAD_R-1)*32+(RAD_X-16)/8,u
        ldb     #2*RAD_R+3
rd1     lda     ,x+
        sta     ,u
        lda     ,x+
        sta     1,u
        lda     ,x+
        sta     2,u
        lda     ,x+
        sta     3,u
        leau    32,u
        decb
        bne     rd1
        lda     #RAD_X          ; the sweep
        sta     <lx0
        lda     #RAD_Y
        sta     <ly0
        ldb     <rsweep
        clra
        aslb
        rola
        ldx     #SIN9
        leax    d,x
        lda     ,x
        ldb     #RAD_R-1
        jsr     smul8c
        adda    #RAD_X
        sta     <lx1
        lda     128,x
        ldb     #RAD_R-1
        jsr     smul8c
        nega
        adda    #RAD_Y
        sta     <ly1
        jsr     line8
        tst     <blipon         ; the blip
        beq     rd9
        lda     <blipx
        sta     <lx0
        lda     <blipy
        sta     <ly0
        jsr     dot
rd9     rts

; smul8c: A = A * B / 128, A signed, B 0-127, rounded
smul8c  tsta
        bpl     sc1
        nega
        mul
        addd    #64
        aslb
        rola
        nega
        rts
sc1     mul
        addd    #64
        aslb
        rola
        rts
