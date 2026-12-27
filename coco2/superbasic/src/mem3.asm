; ---------------------------------------------------------------------------
; mem3.asm -- the CoCo 2 Nano's extended memory, and the banner
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The memory past 64K is behind the port at $FF50-$FF53 (defs.asm).  BASIC's
; big arrays fill it from address 0 up; a program's own data goes at the
; top.  A program may be part way through a row of bytes when it uses an
; element of such an array, so every use here puts the port's address back.

; XSET starts at FARADR; XRD copies Y bytes from there to X, XWR Y bytes
; from X to there, XZERO (from FARADR) Y zeros; each goes on from where the
; last stopped.  U kept.
XSET    ldd     FARADR
        std     H.FARP
        lda     FARADR+2
        sta     H.FARP+2
        rts
XZERO   lbsr    XSET
        ldb     #2
        lbra    m4_xgo
XWR     ldb     #1
        lbra    m4_xgo
XRD     clrb
m4_xgo  cmpy    #0
        lbeq    m4_xg9
        lda     XMEM+2                  ; the port as the program left it
        pshs    a
        lda     XMEM+1
        pshs    a
        lda     XMEM
        pshs    a
        lda     H.FARP
        sta     XMEM
        lda     H.FARP+1
        sta     XMEM+1
        lda     H.FARP+2                ; (the low byte last: it fetches)
        sta     XMEM+2
        tstb
        lbeq    m4_xrd
        decb
        lbeq    m4_xwr
m4_xz1  clra                            ; (CLR would read the port as well)
        sta     XMEMD
        leay    -1,y
        lbne    m4_xz1
        lbra    m4_xg8
m4_xrd  lda     XMEMD
        sta     ,x+
        leay    -1,y
        lbne    m4_xrd
        lbra    m4_xg8
m4_xwr  lda     ,x+
        sta     XMEMD
        leay    -1,y
        lbne    m4_xwr
m4_xg8  lda     XMEM                    ; where it stopped
        sta     H.FARP
        lda     XMEM+1
        sta     H.FARP+1
        lda     XMEM+2
        sta     H.FARP+2
        puls    a
        sta     XMEM
        puls    a
        sta     XMEM+1
        puls    a
        sta     XMEM+2
m4_xg9  rts

; MEMSIZ3: the extended memory, in K, from the high address bits the port
; has: written $FF, they read back 127 for 8 MB, 15 for 1 MB
; (And, being called once the disk system has cleared the variables, it
; sets the ones that do not start at 0.)
MEMSIZ3 lda     #$FF                    ; no error yet: ERNO -1
        sta     H.ERNO
        lda     #$A5                    ; is the port there?
        sta     XMEM+2
        suba    XMEM+2                  ; 0 if it is
        sta     FARNO
        ldx     #0
        tst     FARNO
        lbne    m4_ms1
        lda     #$FF
        sta     XMEM
        lda     XMEM
        ldb     #0
        stb     XMEM
        ldb     #64
        mul
        addd    #64
        tfr     d,x
m4_ms1  stx     H.XMEMK
        tfr     x,d                     ; its size / 256: K x 4
        aslb
        rola
        aslb
        rola
        std     H.FARLM
        sta     H.FARBL                 ; (0: none, arrays stay in the 64K)
        rts

; BANNER: the name, and the memory free: the program space and, with it,
; the extended memory
BANNER  ldx     #m4_banmsg
        lbsr    STROUT
        ldd     H.XMEMK
        lbeq    m4_bn1
        ldx     #m4_plus
        lbsr    STROUT
        ldd     H.XMEMK
        lbsr    PRTUNS
        ldx     #m4_xmemk
        lbsr    STROUT
m4_bn1  lda     #13
        jsr     CHROUT
        ldd     FRETOP
        subd    ARYEND
        lbsr    PRTUNS
        ldx     #m4_progm
        lbsr    STROUT
        ldd     H.XMEMK                 ; none: that was all of it
        lbeq    m4_bn9
        aslb                            ; K x 1024: x 4 in the middle bytes
        rola
        aslb
        rola
        std     H.FREE+1
        lda     #0
        sta     H.FREE
        sta     H.FREE+3
        ldd     FRETOP
        subd    ARYEND
        addd    H.FREE+2
        std     H.FREE+2
        lda     H.FREE+1
        adca    #0
        sta     H.FREE+1
        lda     H.FREE
        adca    #0
        sta     H.FREE
        ldd     H.FREE                  ; the 32 bits into FPA0, normalised
        std     FPA0
        ldd     H.FREE+2
        std     FPA0+2
        lda     #$A0
        sta     FP0EXP
        clr     FP0SGN
        clr     FPSBYT
        lbsr    NORM
        lbsr    FOUT
        leax    1,x                     ; (no sign's space)
        lbsr    STROUT
        ldx     #m4_allm
        lbra    STROUT
m4_bn9  rts

m4_banmsg
        fcc     "SUPER COCO2 NANO BASIC 1.0"
        fcb     13
        fcc     "(C) 2026 THE COCO NANO PROJECT"
        fcb     13
        fcc     "64K RAM"
        fcb     0
m4_plus fcc     " + "
        fcb     0
m4_xmemk
        fcc     "K XMEM"
        fcb     0
m4_progm
        fcc     " BYTES FOR PROGRAMS"
        fcb     13,0
m4_allm fcc     " BYTES FREE IN ALL"
        fcb     13,0
