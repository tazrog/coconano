; ===========================================================================
; sprite.asm -- sprites onto the back page, straight out of the extended
; memory, and the background put back under them
;
; A sprite is 8 pixels by 14 lines, kept in its four positions in a byte,
; one after another (84 bytes each, 336 a sprite, at XSPR): each row three
; (mask, data) byte pairs.  Drawn, each screen byte becomes (screen AND
; mask) OR data, the mask and the data read from the port as they are
; needed:
;
;       lda  k,y / anda ,u / ora ,u / sta k,y        18 cycles a byte
;
; Each sprite drawn is listed for its page (its first byte); the next
; picture on that page copies the background buffer's bytes back over the
; same three bytes by fourteen lines before anything is drawn.
; ===========================================================================

; drawspr: sprite B with its left at colour pixel sp_x (0-120), its top at
; line sp_y (the playfield's: 38-178)
drawspr pshs    b               ; its four positions: XSPR + n x 336
        lda     #80
        mul
        adda    ,s+             ;   (n x 80 + n x 256)
        std     <sp_t
        lda     <sp_x           ; this position: + (x and 3) x 84
        anda    #3
        ldx     #SHOFF
        ldb     a,x
        clra
        addd    <sp_t
        ldx     #XSPR>>16
        stx     <tmp            ; (the bank in tmp+1)
        pshs    d
        lda     <tmp+1
        sta     XM0
        puls    d
        std     XM1
        ldb     <sp_y           ; the screen: the page + line x 32 + x / 4
        clra
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        addd    <bpage
        std     <tmp
        ldb     <sp_x
        lsrb
        lsrb
        clra
        addd    <tmp
        tfr     d,y
        ldx     <bps            ; listed for this page
        ldb     PS_NR,x
        cmpb    #RL_MAX
        bhs     ds0
        inc     PS_NR,x
        lda     <pdraw
        beq     ds00
        addb    #RL_MAX
ds00    aslb
        ldx     #RLIST
        abx
        sty     ,x
ds0     ldu     #XMD
        lda     #7              ; two rows a time round
        sta     <sp_n
ds3     lda     ,y
        anda    ,u
        ora     ,u
        sta     ,y
        lda     1,y
        anda    ,u
        ora     ,u
        sta     1,y
        lda     2,y
        anda    ,u
        ora     ,u
        sta     2,y
        lda     32,y
        anda    ,u
        ora     ,u
        sta     32,y
        lda     33,y
        anda    ,u
        ora     ,u
        sta     33,y
        lda     34,y
        anda    ,u
        ora     ,u
        sta     34,y
        leay    64,y
        dec     <sp_n
        bne     ds3
        rts
SHOFF   fcb     0,84,168,252

; unspr: the background back under every sprite listed on the back page
unspr   ldx     <bps
        ldb     PS_NR,x
        beq     us9
        clr     PS_NR,x
        stb     <ecnt
        ldx     #RLIST
        lda     <pdraw
        beq     us1
        leax    RL_MAX*2,x
us1     stx     <tmp2
us2     ldx     <tmp2
        ldy     ,x++
        stx     <tmp2
        tfr     y,d             ; the background's same byte
        subd    <bpage
        addd    <xbase
        tfr     d,u
        lda     #7
        sta     <sp_n
us3     ldd     ,u
        std     ,y
        lda     2,u
        sta     2,y
        ldd     32,u
        std     32,y
        lda     34,u
        sta     34,y
        leau    64,u
        leay    64,y
        dec     <sp_n
        bne     us3
        dec     <ecnt
        bne     us2
us9     rts

; dbig: a great foe: sprites B .. B+3 as a block two wide and two tall,
; its top-left at sp_x, sp_y
dbig    pshs    b
        jsr     drawspr
        lda     <sp_x
        adda    #8
        sta     <sp_x
        ldb     ,s
        incb
        jsr     drawspr
        lda     <sp_y
        adda    #14
        sta     <sp_y
        ldb     ,s
        addb    #3
        jsr     drawspr
        lda     <sp_x
        suba    #8
        sta     <sp_x
        puls    b
        addb    #2
        jmp     drawspr
