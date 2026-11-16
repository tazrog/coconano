; ===========================================================================
; objects.asm -- the cars and the signs, and the pictures of them
;
; A thing ahead (a car, a sign) is drawn at the row its distance falls on
; (RTABN, RTABF: 3136/dz), at that row's size (SZIDX picks the nearest
; size made at or under it), across from the row's middle by its place
; across times the row (plx is in 1/128 pixel a row).  They are drawn the
; farthest first, so the near ones cover them; then the player's car.
;
; A picture is masked: rows of (mask, data) byte pairs in the extended
; memory, in four places a pixel apart.  Each byte of the page under it is
; ANDed with the mask and ORed with the data; the rows are clipped at the
; screen's sides and, for the things on the road, at the horizon.
; ===========================================================================

; mkobjs: the things in sight into OBJL, the farthest first
mkobjs  clr     <nobj
        ldy     #OBJL
        ldx     #CARS
        lda     #NCAR
        sta     <tmp4
mo1     ldd     CR_Z,x
        subd    <camz
        cmpd    #ZNEAR
        blo     mo2             ; (behind as well: those are over 32767)
        cmpd    #ZFAR
        bhs     mo2
        std     OB_DZ,y
        jsr     rowof
        beq     mo2
        sta     OB_R,y
        lda     #K_CAR
        sta     OB_K,y
        ldd     CR_X,x
        std     OB_X,y
        leay    OB_SIZE,y
        inc     <nobj
mo2     leax    CR_SIZE,x
        dec     <tmp4
        bne     mo1
        ldx     <signp          ; the signs, from the first not yet passed
        lda     #8
        sta     <tmp4
ms1     ldd     ,x
        subd    <camz
        cmpd    #ZFAR
        bhs     ms9
        cmpd    #ZNEAR
        blo     ms2
        std     OB_DZ,y
        jsr     rowof
        beq     ms2
        sta     OB_R,y
        lda     2,x
        anda    #2
        lsra
        adda    #K_SIGN1
        sta     OB_K,y
        lda     2,x             ; its side: bit 0 (1 the right)
        lsra
        bcc     ms1a
        ldd     #SIGNX
        bra     ms1b
ms1a    ldd     #-SIGNX
ms1b    std     OB_X,y
        leay    OB_SIZE,y
        inc     <nobj
ms2     leax    3,x
        cmpx    #SIGNEND
        blo     ms3
        ldx     #SIGNS
ms3     dec     <tmp4
        bne     ms1
ms9     ; the farthest first: an insertion sort on the distance
        lda     <nobj
        cmpa    #2
        blo     so9
        ldx     #OBJL+OB_SIZE   ; X: the one being put in place
        deca
        sta     <tmp4
so1     ldd     ,x              ; it, aside
        std     <tmp
        ldd     2,x
        std     <tmp2
        ldd     4,x
        std     <tmp3
        tfr     x,u
so2     cmpu    #OBJL
        beq     so3
        ldd     -OB_SIZE,u      ; the one before it nearer: up one
        cmpd    <tmp
        bhs     so3
        std     ,u
        ldd     -OB_SIZE+2,u
        std     2,u
        ldd     -OB_SIZE+4,u
        std     4,u
        leau    -OB_SIZE,u
        bra     so2
so3     ldd     <tmp
        std     ,u
        ldd     <tmp2
        std     2,u
        ldd     <tmp3
        std     4,u
        leax    OB_SIZE,x
        dec     <tmp4
        bne     so1
so9     rts

; rowof: the row (1-56) a distance D (56-3135) falls on, in A (0: none)
rowof   cmpd    #1024
        bhs     rf1
        lsra
        rorb
        lsra
        rorb
        ldu     #RTABN
        lda     d,u
        rts
rf1     subd    #1024
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        ldu     #RTABF
        lda     d,u
        rts

; drawobjs: OBJL's things on the page
drawobjs lda    <nobj
        beq     dob9
        ldy     #OBJL
dob1    pshs    y
        lda     OB_R,y
        sta     <rr
        ldb     OB_K,y          ; the picture's record
        ldx     #KSIZED
        tst     b,x
        pshs    cc
        aslb
        ldx     #KBASE
        ldu     b,x
        puls    cc
        beq     dob2
        ldx     #SZIDX
        ldb     a,x
        lda     #SP_SIZE
        mul
        leau    d,u
dob2    stu     <sprec
        ldd     OB_X,y          ; across: the row's middle, and its place x r
        jsr     smulr
        lda     #RI_SIZE        ; (the row's middle, in ROWI)
        ldb     <rr
        mul
        ldx     #ROWI+RI_CX
        ldd     d,x             ; (its place, 1/128 pixel, from the middle)
        aslb
        rola
        tfr     a,b
        lda     #0
        sbca    #0
        addd    #64
        addd    <tmp2
        ldu     <sprec
        jsr     spleft
        lda     <rr
        adda    #HORIZ-1
        sta     <sy
        lda     #HORIZ
        sta     <sclip
        jsr     spdraw
        jsr     mix
        puls    y
        leay    OB_SIZE,y
        dec     <nobj
        bne     dob1
dob9    rts

; smulr: D (signed) x rr / 128 into tmp2 (signed)
smulr   clr     <tmp4+1
        tsta
        bpl     sm1
        com     <tmp4+1
        coma
        comb
        addd    #1
sm1     std     <tmp3
        lda     <tmp3+1
        ldb     <rr
        mul
        std     <tmp2
        lda     <tmp3
        ldb     <rr
        mul
        addb    <tmp2
        stb     <tmp2
        ldd     <tmp2
        aslb
        rola
        tfr     a,b
        clra
        tst     <tmp4+1
        beq     sm2
        coma
        comb
        addd    #1
sm2     std     <tmp2
        rts

; spleft: the picture at U centred on D: its left into sx
spleft  pshs    d
        ldb     SP_W,u
        lsrb
        clra
        std     <sx
        puls    d
        subd    <sx
        std     <sx
        rts

; drawcar: the player's car at the foot (or what is left of it)
drawcar lda     <crasht
        beq     dca1
        cmpa    #60
        blo     dca0
        ldb     #K_BOOM1        ; the explosion, flickering
        bita    #4
        beq     dca2
        ldb     #K_BOOM2
        bra     dca2
dca0    cmpa    #36             ; then nothing; then the car, blinking
        bhs     dca9
        bita    #4
        beq     dca9
dca1    lda     #NR+HORIZ-PCARH ; the car: its own code (it never moves across)
        suba    <bounce
        ldb     #32
        mul
        addd    <bpage
        tfr     d,x
        jmp     PCARC
dca2    aslb
        ldx     #KBASE
        ldu     b,x
        ldd     #64
        jsr     spleft
        lda     #NR+HORIZ-1
        suba    <bounce
        sta     <sy
        clr     <sclip
        jmp     spdraw
dca9    rts

; spdraw: the picture at U, its left at sx, its foot on row sy, no row
; above sclip
spdraw  stu     <sprec
        ldd     <sx
        andb    #3
        stb     <tmp            ; its place in a byte
        ldd     <sx
        asra
        rorb
        asra
        rorb
        stb     <scol           ; its first byte (signed)
        ldb     <tmp
        leax    SP_NB,u
        lda     b,x
        sta     <snb
        lda     <sy             ; rows: from its top, or sclip
        suba    SP_H,u
        inca
        clr     <tmp+1
        cmpa    <sclip
        bge     sd1
        nega
        adda    <sclip
        sta     <tmp+1          ; rows off the top
        lda     <sclip
sd1     sta     <tmp2           ; the first row drawn
        ldb     SP_H,u
        subb    <tmp+1
        lble    sdx
        stb     <srows
        clr     <sfirst         ; across: clipped at the sides
        ldb     <scol
        bpl     sd2
        negb
        stb     <sfirst
        cmpb    <snb
        lbhs    sdx
sd2     lda     #32
        suba    <scol
        lble    sdx
        cmpa    <snb
        bls     sd3
        lda     <snb
sd3     suba    <sfirst
        lbls    sdx
        sta     <scnt
        ldb     <tmp            ; the extended memory: its place's rows, on
        lda     #3              ;   past the rows and bytes clipped
        mul
        addb    #SP_XA
        leax    b,u
        lda     <tmp+1
        ldb     <snb
        mul
        addb    <sfirst
        adca    #0
        aslb
        rola
        addd    1,x
        std     <sxa+1
        lda     ,x
        adca    #0
        sta     <sxa
        ldb     <snb
        aslb
        stb     <sxs
        lda     <tmp2           ; the page: the first row, the first byte
        ldb     #32
        mul
        addd    <bpage
        std     <sdst
        ldb     <scol
        addb    <sfirst
        sex
        addd    <sdst
        std     <sdst
sdrow   lda     <sxa
        sta     XM0
        ldd     <sxa+1
        std     XM1
        ldx     <sdst
        ldb     <scnt
sdb     lda     ,x
        anda    XMD
        ora     XMD
        sta     ,x+
        decb
        bne     sdb
        ldd     <sdst
        addd    #32
        std     <sdst
        ldb     <sxs
        clra
        addd    <sxa+1
        std     <sxa+1
        bcc     sd5
        inc     <sxa
sd5     dec     <srows
        beq     sdx
        lda     <srows
        anda    #15
        bne     sdrow
        jsr     mix
        bra     sdrow
sdx     rts
