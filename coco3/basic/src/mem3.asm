; ---------------------------------------------------------------------------
; mem3.asm -- the memory past 64K: sizing it, the window, the banner
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Other memory is reached through a window: task 0's $C000-$DFFF, where this
; BASIC's disk part normally is.  MAPWIN puts a block there and UNMAP puts
; the disk part back.  Nothing that runs while the window is moved may be in
; $C000-$DFFF, which is why this file and everything that calls MAPWIN are
; assembled above $E000; and the interrupts are masked meanwhile, because a
; handler might call into the disk part.

; MAPWIN: block A into the window, the interrupts masked.  UNMAP: the
; window back, and the interrupts as they were before the first MAPWIN.
; MAPWIN keeps every register but CC; UNMAP every one.
MAPWIN  pshs    b,cc
        tst     H.WMAP                  ; the first: keep the mask as it is
        lbne     m4_mw1
        ldb     ,s
        stb     H.WCC
        inc     H.WMAP
m4_mw1     ldb     ,s                      ; and return with it masked
        orb     #$50
        stb     ,s
        orcc    #$50
        sta     WINMMU
        sta     H.WINB
        puls    cc,b,pc
UNMAP   pshs    a,cc
        lda     #WINBLK
        sta     WINMMU
        sta     H.WINB
        clr     H.WMAP
        lda     ,s                      ; the mask from before
        anda    #$AF
        pshs    a
        lda     H.WCC
        anda    #$50
        ora     ,s+
        sta     ,s
        puls    cc,a,pc

; --- the far RAM: BASIC's big arrays --------------------------------------------
; Far addresses run from 0 over the blocks BASIC may use: $00-$2F, and on
; a 2 MB machine $40-$FF after them.  XSET starts at FARADR; XRD copies Y
; bytes from there to X, XWR Y bytes from X to there, XZERO (from FARADR)
; Y zeros; each goes on from where the last stopped.  U kept.
XSET    ldd     FARADR
        std     H.FARP
        lda     FARADR+2
        sta     H.FARP+2
        rts
XZERO   lbsr     XSET
        ldb     #2
        lbra     m4_xgo
XWR     ldb     #1
        lbra     m4_xgo
XRD     clrb
m4_xgo     cmpy    #0
        lbeq     m4_xg9
        pshs    b,u
m4_xg1     ldd     H.FARP                  ; the block: the address / 8K
        lslb
        rola
        lslb
        rola
        lslb
        rola
        cmpa    #48                     ; past $2F: $40 on
        lblo     m4_xg1a
        adda    #16
m4_xg1a    lbsr    MAPWIN
        ldd     H.FARP+1
        anda    #$1F
        addd    #WINDOW
        tfr     d,u
m4_xg2     lda     ,s
        lbeq     m4_xrd1
        deca
        lbeq     m4_xwr1
        clr     ,u+
        lbra     m4_xnx
m4_xwr1    lda     ,x+
        sta     ,u+
        lbra     m4_xnx
m4_xrd1    lda     ,u+
        sta     ,x+
m4_xnx     inc     H.FARP+2
        lbne     m4_xn1
        inc     H.FARP+1
        lbne     m4_xn1
        inc     H.FARP
m4_xn1     leay    -1,y
        lbeq     m4_xg8
        cmpu    #WINDOW+$2000
        lblo     m4_xg2
        lbra     m4_xg1                     ; on into the next block
m4_xg8     lbsr    UNMAP
        puls    b,u
m4_xg9     rts

; MEMSIZ3: how much RAM: 2 MB if block $40 is not block $00 (a GIME with the
; Nano's eight-bit bank registers), 512K if block $00 is not block $30, else
; 128K.  The test touches one byte of each and puts it back.  Then the
; blocks BASIC's arrays may use -- all but $30-$3F, which hold BASIC, its
; screens and the HSCREEN pages -- and the Nano's extended memory.
MEMSIZ3 ldd     #$4000                  ; block $40 against $00
        lbsr     m4_alias
        ldx     #2048
        ldb     #48+192
        lbcc     m4_ms2
        ldd     #$3000                  ; block $00 against $30
        lbsr     m4_alias
        ldx     #512
        ldb     #48
        lbcc     m4_ms2
        ldx     #128
        clrb
m4_ms2     stx     H.RAMKB
        stb     H.FARBL
        lda     #$20                    ; its size / 256
        mul
        std     H.FARLM
        ldx     #0
        tst     FARNO                   ; the extended memory port
        lbne     m4_ms3
        lda     #$FF                    ; its size: the high address bits it
        sta     XMEM                    ; has, read back, 64K each (63: 4 MB)
        lda     XMEM
        clr     XMEM
        ldb     #64
        mul
        addd    #64
        tfr     d,x
m4_ms3     stx     H.XMEMK
        rts
; alias: C set if block A and block B are the same memory
m4_alias   pshs    d
        lbsr    MAPWIN
        ldb     WINDOW+$1FFF            ; the first's byte
        lda     ,s
        pshs    b
        lda     2,s                     ; the second's
        lbsr    MAPWIN
        ldb     WINDOW+$1FFF
        pshs    b
        lda     #$5A
        sta     WINDOW+$1FFF
        lda     2,s
        lbsr    MAPWIN
        lda     #$A5                    ; the first changed: is the second?
        sta     WINDOW+$1FFF
        lda     3,s
        lbsr    MAPWIN
        ldb     WINDOW+$1FFF
        puls    a                       ; the second's own byte back
        sta     WINDOW+$1FFF
        lda     1,s
        lbsr    MAPWIN
        puls    a                       ; the first's
        sta     WINDOW+$1FFF
        lbsr    UNMAP
        cmpb    #$A5                    ; C set if it changed with the first
        lbeq     m4_al1
        andcc   #$FE
        puls    d,pc
m4_al1     orcc    #1
        puls    d,pc

; BANNER: the name, and the memory free -- the program space and, past it,
; the RAM BASIC's arrays can use and the Nano's extended memory
BANNER  ldx     #m4_banmsg
        lbsr    STROUT
        ldd     H.RAMKB                 ; " 512K RAM"
        lbsr    PRTUNS
        ldx     #m4_ramk
        lbsr    STROUT
        ldd     H.XMEMK
        lbeq     m4_bn1
        ldx     #m4_plus                   ; " + 4096K XMEM"
        lbsr    STROUT
        ldd     H.XMEMK
        lbsr    PRTUNS
        ldx     #m4_xmemk
        lbsr    STROUT
m4_bn1     lda     #13
        jsr     CHROUT
        ; the program space: MEM
        ldd     FRETOP
        subd    ARYEND
        lbsr    PRTUNS
        ldx     #m4_progm
        lbsr    STROUT
        ; and in all: that, the free blocks x 8K, the extended memory x 1K
        ldb     H.FARBL
        lda     #$20                    ; x 8192 = x $2000: B x $20 in the
        mul                             ; middle bytes
        clr     H.FREE
        std     H.FREE+1                ; (the low byte is 0 ...)
        clr     H.FREE+3
        ldd     FRETOP                  ; (... the MEM figure goes in now)
        subd    ARYEND
        addd    H.FREE+2
        std     H.FREE+2
        lda     H.FREE+1
        adca    #0
        sta     H.FREE+1
        ldd     H.XMEMK                 ; K x 1024: the K into bytes 1-2, x 4
        lslb
        rola
        lslb
        rola
        addd    H.FREE+1
        std     H.FREE+1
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

m4_banmsg  fcc     "SUPER COCO NANO BASIC 1.0"
        fcb     13
        fcc     "(C) 2026 THE COCO NANO PROJECT"
        fcb     13,0
m4_ramk    fcc     "K RAM"
        fcb     0
m4_plus    fcc     " + "
        fcb     0
m4_xmemk   fcc     "K XMEM"
        fcb     0
m4_progm   fcc     " BYTES FOR PROGRAMS"
        fcb     13,0
m4_allm    fcc     " BYTES FREE IN ALL"
        fcb     13,0
