; ===========================================================================
; boot2.asm -- TOWER SPY's CoCo 2 loader's helper, at $2E00 (above BASIC's
; memory: the loader CLEARs to $2DFF, leaving Extended BASIC's four graphics
; pages where they are, as no PCLEAR is needed: NANO BASIC has none).  The
; loader LOADMs each part of the game at $3000 (where it says where it goes,
; and how long it is) and has this copy it up into the RAM under the ROMs,
; then starts it.
;
;   EXEC &H2E00   is there 64K?  PEEK(&H2E10) = 1 if so
;   EXEC &H2E03   the part at $3000 copied to its place
;   EXEC &H2E06   start the game (it does not come back)
; ===========================================================================
        org     $2E00
        bra     ram64
        nop
        bra     copy
        nop
        bra     go
        nop
        rmb     $10-9
ok64    fcb     0

; ram64: written and read back in all-RAM mode, and not the bottom half seen
ram64   pshs    cc
        orcc    #$50
        clr     ok64
        sta     $FFDF
        lda     $AE10
        pshs    a
        lda     #$55
        sta     $AE10
        cmpa    $AE10
        bne     r9
        lda     #$AA
        sta     $AE10
        cmpa    $AE10
        bne     r9
        lda     ok64            ; ($2E10, which $AE10 is not)
        bne     r9
        inc     ok64
r9      puls    a
        sta     $AE10
        sta     $FFDE
        puls    cc,pc

; copy: $3000 = where it goes, $3002 = how long, the bytes from $3004
copy    pshs    cc,d,x,y,u
        orcc    #$50
        sta     $FFDF
        ldu     $3000
        ldy     $3002
        ldx     #$3004
c1      lda     ,x+
        sta     ,u+
        leay    -1,y
        bne     c1
        sta     $FFDE
        puls    cc,d,x,y,u,pc

go      orcc    #$50
        sta     $FFDF
        jmp     $8400
