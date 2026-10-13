; ===========================================================================
; sprite.asm -- a sprite onto the back page, straight out of the extended memory
;
; A sprite is kept in its four positions in a byte, one after another, each
; its rows of three (mask, data) byte pairs: so a row is six bytes, and a
; position h*6.  Drawn, each screen byte becomes (screen AND mask) OR data,
; the mask and the data read from the port as they are needed:
;
;       lda  k,y / anda ,u / ora ,u / sta k,y        16 cycles a byte
;
; Clipped to the play area (lines 16-191, bytes 0-31), and the pieces it
; covers are marked on this page, so the next frame drawn here puts the
; background back under it.
; ===========================================================================

; drawspr: the sprite at sp_a (3 bytes, its position 0), sp_h rows high, at
; screen pixel sp_x (signed), its top at screen line sp_y (signed)
drawspr ldd     <sp_x
        andb    #3
        stb     <sp_s
        ldd     <sp_x           ; the byte column, signed
        asra
        rorb
        asra
        rorb
        cmpd    #-2
        lblt    ds9
        cmpd    #31
        lbgt    ds9
        stb     <sp_xb
        ; the position's address: sp_a + s * h * 6
        lda     <sp_h
        ldb     #6
        mul
        std     <sp_t
        lda     <sp_s
        ldb     <sp_t+1
        mul
        std     <tmp
        lda     <sp_s
        ldb     <sp_t
        mul
        addb    <tmp
        stb     <tmp            ; tmp:tmp+1 = s * h * 6 (under 64K)
        ldd     <sp_a+1
        addd    <tmp
        std     <sp_p+1
        lda     <sp_a
        adca    #0
        sta     <sp_p
        ; rows: clipped to lines 16-191
        lda     <sp_h
        sta     <sp_n
        ldd     <sp_y
        cmpd    #16
        bge     ds1
        ; the top is above the play area: skip that many rows
        ldd     #16
        subd    <sp_y
        cmpb    <sp_n
        lbhs    ds9
        stb     <tmp
        lda     <sp_n
        suba    <tmp
        sta     <sp_n
        lda     <tmp
        ldb     #6
        mul
        addd    <sp_p+1
        std     <sp_p+1
        lda     <sp_p
        adca    #0
        sta     <sp_p
        ldd     #16
        std     <sp_y
ds1     ldd     <sp_y
        cmpd    <sp_ymax
        lbge    ds9
        addb    <sp_n           ; rows past sp_ymax (192, or a pipe's mouth)
        adca    #0              ;   dropped
        subd    <sp_ymax
        ble     ds2
        stb     <tmp
        lda     <sp_n
        suba    <tmp
        sta     <sp_n
ds2     ; the pieces it covers, marked on this page
        jsr     sprdirty
        ; the screen: the page + line * 32 + byte column
        ldd     <sp_y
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
        ldb     <sp_xb
        sex
        addd    <tmp
        tfr     d,y
        lda     <sp_p
        sta     XM0
        ldd     <sp_p+1
        std     XM1
        ldu     #XMD
        ldb     <sp_xb
        lbmi    dsclip
        cmpb    #29
        lbhi    dsclip
        lsr     <sp_n           ; two rows a time round (and one first,
        bcc     ds3a            ;   if they are odd)
        bsr     ds4
        leay    32,y
        tst     <sp_n
        beq     ds9
ds3a    lda     ,y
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
        bne     ds3a
ds9     rts
ds4     lda     ,y              ; three bytes a row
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
        rts

; a sprite at the screen's edge: byte by byte, those off it skipped
dsclip  ldb     <sp_xb          ; Y back to the line's start: the byte
        negb                    ;   column is added below, by each byte
        leay    b,y
        lda     <sp_xb
        sta     <sp_t
dc1     ldb     <sp_t           ; the byte column of this row's first byte
        lda     #3
        sta     <sp_t+1
dc2     cmpb    #31
        bhi     dc3             ; off the screen (unsigned: negative too)
        lda     b,y
        anda    ,u
        ora     ,u
        sta     b,y
        bra     dc4
dc3     lda     ,u              ; skip its mask and data
        lda     ,u
dc4     incb
        dec     <sp_t+1
        bne     dc2
        leay    32,y
        dec     <sp_n
        bne     dc1
        rts

; sprdirty: the pieces under rows sp_y .. +sp_n of byte columns sp_xb .. +2
; marked to be drawn again on this page
sprdirty ldd    <sp_y           ; the rows of blocks: (line - 16) / 16
        subd    #16
        lsrb
        lsrb
        lsrb
        lsrb
        stb     <sp_t           ; first
        ldd     <sp_y
        addb    <sp_n
        adca    #0
        subd    #17
        lsrb
        lsrb
        lsrb
        lsrb
        incb                    ; one past the last
        aslb
        ldx     #ONES
        ldd     b,x
        std     <tmp
        ldb     <sp_t
        aslb
        ldd     b,x
        coma
        comb
        anda    <tmp
        andb    <tmp+1
        std     <tmp            ; the rows' bits
        ldb     <sp_xb          ; pair columns: first and last, on the screen
        bpl     sd1
        clrb
sd1     lsrb
        stb     <sp_t
        ldb     <sp_xb
        addb    #2
        cmpb    #31
        ble     sd2
        ldb     #31
sd2     lsrb
        stb     <sp_t+1
        ldx     <bstate
        ldb     <sp_t
        aslb
        abx
sd3     ldd     PS_S,x
        ora     <tmp
        orb     <tmp+1
        std     PS_S,x
        leax    2,x
        inc     <sp_t
        ldb     <sp_t
        cmpb    <sp_t+1
        bls     sd3
        rts

; (1 << n) - 1 for n = 0..12
ONES    fdb     $0000,$0001,$0003,$0007,$000F,$001F,$003F,$007F
        fdb     $00FF,$01FF,$03FF,$07FF,$0FFF
