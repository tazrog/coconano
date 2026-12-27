; LPOKE address,byte / LPEEK(address): the extended memory, from 0 to the
; last byte there is (8388607 on the CoCo 2 Nano).  BASIC's own big arrays
; fill it from 0 up, so a program's data goes at the top.  ?FC past its end
; or with none.  (On a CoCo 3 the address is one in its RAM.)
LPOKE   lbsr    FRMNUM
        lbsr    m3_lpad
        lda     H.FARP+2                ; (the byte may be an LPEEK)
        pshs    a
        ldd     H.FARP
        pshs    d
        lbsr    COMBYT
        stb     H.CELL
        puls    d
        std     H.FARP
        puls    a
        sta     H.FARP+2
        ldx     #H.CELL
        ldy     #1
        lbra    XWR
LPEEK   lbsr    FNARG
        lbsr    m3_lpad
        ldx     #H.CELL
        ldy     #1
        lbsr    XRD
        ldb     H.CELL
        lbra    GIVBYT
; m3_lpad: FPA0 into H.FARP, if there is a byte there
m3_lpad tst     FP0SGN
        lbmi    FCERR
        lbsr    FIXA0                   ; a whole number
        tst     V40
        lbne    FCERR
        tst     FPA0
        lbne    FCERR
        ldd     FPA0+1
        cmpd    H.FARLM
        lbhs    FCERR
        std     H.FARP
        lda     FPA0+3
        sta     H.FARP+2
        rts

