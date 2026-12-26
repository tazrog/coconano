; ---------------------------------------------------------------------------
; numio.asm -- numbers to text and back
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; --- FOUT: FPA0 as text at STRBUF, NUL terminated; X = STRBUF ----------------
; Nine significant digits.  Fixed notation from .01 up to 999999999, trailing
; zeros dropped; E notation outside it, with a sign and two digits:
; 1E+09, 1.5E-05.  A space in front of a positive number, '-' in front of a
; negative one.
FOUT    ldu     #STRBUF
        lda     #' '
        tst     FP0SGN
        bpl     fo1
        lda     #'-'
fo1     sta     ,u+
        clr     FP0SGN
        tst     FP0EXP
        bne     fo2
        lda     #'0'
        sta     ,u+
        lbra    foend
fo2     lbsr    FDIGS
        ldu     #STRBUF+1
        lda     V49
        ; fixed if -1 <= P <= 9   (.0123 up to 999999999)
        cmpa    #-1
        blt     foexp
        cmpa    #9
        bgt     foexp
        ldx     #DIGBUF
        tsta
        bgt     fo12
        ; P <= 0: "." then -P zeros then the digits
        lda     #'.'
        sta     ,u+
fo11    tst     V49
        beq     fo11a
        lda     #'0'
        sta     ,u+
        inc     V49
        bra     fo11
fo11a   ldb     V48
fo11b   lda     ,x+
        sta     ,u+
        decb
        bne     fo11b
        bra     foend
fo12    ; P > 0: digits, the point after P of them if any are left
        ldb     V48
fo13    lda     ,x+
        sta     ,u+
        dec     V49
        bne     fo14
        decb
        beq     foend                   ; no fraction
        lda     #'.'
        sta     ,u+
        bra     fo15
fo14    decb
        bne     fo13
        ; ran out of digits before the point: zeros up to it
fo14a   lda     #'0'
        sta     ,u+
        dec     V49
        bne     fo14a
        bra     foend
fo15    lda     ,x+
        sta     ,u+
        decb
        bne     fo15
        bra     foend
foexp   ; E notation: d[.ddd]E+nn, the exponent being P-1
        ldx     #DIGBUF
        lda     ,x+
        sta     ,u+
        ldb     V48
        decb
        beq     fe2
        lda     #'.'
        sta     ,u+
fe1     lda     ,x+
        sta     ,u+
        decb
        bne     fe1
fe2     lda     #'E'
        sta     ,u+
        lda     V49
        deca
        ldb     #'+'
        tsta
        bpl     fe3
        ldb     #'-'
        nega
fe3     stb     ,u+
        ldb     #'0'-1
fe4     incb
        suba    #10
        bcc     fe4
        adda    #10+'0'
        stb     ,u+
        sta     ,u+
foend   clr     ,u
        ldx     #STRBUF
        rts

; FDIGS: the nonzero |FPA0| as nine digits at DIGBUF, rounded; V49 = P,
; how many come before the decimal point; V48 = how many are significant.
FDIGS   ; scale x by a power of ten into 100000000 <= y < 1000000000, from
        ; an estimate of its decimal exponent off the binary one, and
        ; with one exact power of ten (two beyond 10^9) so the last digit
        ; is right.  V4D = the power's negative, the decimal exponent - 8.
        leas    -5,s
        leax    ,s
        lbsr    STFPA0                  ; x, kept for another try
        lda     FP0EXP
        suba    #129                    ; floor((exp-129) x log10 2)
        pshs    a
        bpl     fo2a
        nega
fo2a    ldb     #77                     ; 77/256 = .3008
        mul
        tst     ,s+
        bpl     fo2b
        lbsr    NEGD
fo2b    suba    #8
        sta     V4D
fo3     leax    ,s
        lbsr    LDFPA0
        lda     V4D
        nega                            ; k: x 10^k
        lbsr    SCAL10
fo4     ; in range?  The estimate can be one out either way.
        ldx     #FP1E9
        lbsr    LDCMP
        cmpa    #1
        beq     fo4a                    ; 1E9 > y
        inc     V4D
        bra     fo3
fo4a    ldx     #FP1E8
        lbsr    LDCMP
        cmpa    #1
        bne     fo5                     ; 1E8 <= y
        dec     V4D
        bra     fo3
fo5     leas    5,s
        ; to an integer, rounding on the first bit below it
        lda     FP0EXP
        nega
        adda    #$A0
        lbsr    SHRA0
        tst     FPSBYT
        bpl     fo5a
        inc     FPA0+3
        bne     fo5a
        inc     FPA0+2
        bne     fo5a
        inc     FPA0+1
        bne     fo5a
        inc     FPA0
fo5a    clr     FPSBYT
        ldu     #STRBUF+1               ; (the arithmetic used U)
        ; N's digits into V40.. by subtracting powers of ten
        ldy     #POW10
        ldx     #DIGBUF                 ; the nine digits
fo6     lda     #'0'-1
        pshs    a
fo7     inc     ,s
        ldd     FPA0+2
        subd    2,y
        std     FPA0+2
        ldd     FPA0
        sbcb    1,y
        sbca    ,y
        std     FPA0
        bcc     fo7
        ; one too many: add it back
        ldd     FPA0+2
        addd    2,y
        std     FPA0+2
        ldd     FPA0
        adcb    1,y
        adca    ,y
        std     FPA0
        puls    a
        sta     ,x+
        leay    4,y
        cmpy    #POW10+36
        blo     fo6
        ; N may have rounded up to 1000000000: 10 digits would not fit;
        ; the first digit then came out as ':' ('9'+1).  Make it 1E9.
        lda     DIGBUF
        cmpa    #'9'
        bls     fo8
        lda     #'1'
        sta     DIGBUF
        ldb     #'0'
        ldx     #DIGBUF+1
fo7a    stb     ,x+
        cmpx    #DIGBUF+9
        blo     fo7a
        inc     V4D
fo8     ; digits: how many are left once trailing zeros go
        ldx     #DIGBUF+9
fo9     lda     ,-x
        cmpa    #'0'
        bne     fo10
        cmpx    #DIGBUF
        bhi     fo9
fo10    tfr     x,d
        subd    #DIGBUF-1               ; ndigits
        stb     V48
        ; P, digits before the point = exponent + 9
        lda     V4D
        adda    #9
        sta     V49
        rts

POW10   fdb     $05F5,$E100             ; 100000000
        fdb     $0098,$9680             ; 10000000
        fdb     $000F,$4240             ; 1000000
        fdb     $0001,$86A0             ; 100000
        fdb     $0000,$2710             ; 10000
        fdb     $0000,$03E8             ; 1000
        fdb     $0000,$0064             ; 100
        fdb     $0000,$000A             ; 10
        fdb     $0000,$0001             ; 1
FP1E8   fcb     $9B,$3E,$BC,$20,$00     ; 100000000
FP1E9   fcb     $9E,$6E,$6B,$28,$00     ; 1000000000
POW10F  fcb     $81,$00,$00,$00,$00     ; 1, 10, ... 1000000000
        fcb     $84,$20,$00,$00,$00
        fcb     $87,$48,$00,$00,$00
        fcb     $8A,$7A,$00,$00,$00
        fcb     $8E,$1C,$40,$00,$00
        fcb     $91,$43,$50,$00,$00
        fcb     $94,$74,$24,$00,$00
        fcb     $98,$18,$96,$80,$00
        fcb     $9B,$3E,$BC,$20,$00
        fcb     $9E,$6E,$6B,$28,$00
DIGBUF  equ     STRBUF+24               ; FOUT's digits, clear of its output

; PRTUNS: the unsigned 16-bit D as a number, no spaces (line numbers)
PRTUNS  lbsr    GIVUBF
        lbsr    FOUT
        leax    1,x                     ; past the sign's space
        lbra    STROUT

; --- ASCFP: the number at CHARAD into FPA0 ------------------------------------
; Digits, a point, more digits, then E with an optional sign and digits.  A
; leading sign is NOT handled here: in an expression that is an operator.
; CHARAD is left on the first character after the number.  The arithmetic
; uses the V scratch, so the state is kept on the stack:
;   0,s digits after the point   1,s point seen   2,s exponent   3,s its sign
ASCFP   jsr     RVEC19                  ; hook
        lbsr    FZERO
        clra
        clrb
        pshs    d
        pshs    d
        jsr     GETCCH
an1     bcs     andig
        cmpa    #'.'
        bne     an3
        tst     1,s
        bne     anend                   ; a second point ends it
        inc     1,s
        jsr     GETNCH
        bra     an1
andig   tst     1,s
        beq     an2
        inc     ,s
an2     suba    #'0'
        pshs    a
        ; FPA0 = FPA0 * 10 + digit (the first digit: no multiplying 0)
        lbsr    FA0TA1
        tst     FP0EXP
        beq     an2a
        ldx     #FPTEN
        lbsr    LDFPA0
        lbsr    FMUL
        lbsr    FA0TA1
an2a    puls    b
        clra
        lbsr    GIVABF
        lbsr    FADD
        jsr     GETNCH
        bra     an1
an3     cmpa    #'E'
        bne     anend
        jsr     GETNCH
        cmpa    #'-'
        beq     an4
        cmpa    #TOKMIN
        bne     an4a
an4     com     3,s
        jsr     GETNCH
        bra     an5
an4a    cmpa    #'+'
        beq     an4b
        cmpa    #TOKPLS
        bne     an5
an4b    jsr     GETNCH
an5     bcc     an6
        suba    #'0'
        pshs    a
        lda     3,s                     ; (2,s before the push)
        ldb     #10
        mul
        addb    ,s+
        stb     2,s
        jsr     GETNCH
        bra     an5
an6     tst     3,s
        beq     anend
        neg     2,s
anend   ; scale by 10^(E - places after the point)
        lda     2,s
        suba    ,s
        leas    4,s
        lbsr    SCAL10
        lbra    ROUND

; SCAL10: FPA0 x 10^A, A signed, unrounded: one exact power of ten, with
; 10^9 steps first beyond that
SCAL10  cmpa    #9
        ble     sc10b
        suba    #9
        pshs    a
        ldx     #POW10F+9*5
        lbsr    LDFPA1
        lbsr    FMULX
        puls    a
        bra     SCAL10
sc10b   cmpa    #-9
        bge     sc10c
        adda    #9
        ldx     #POW10F+9*5
        bsr     sc10dv
        bra     sc10b
sc10c   tsta
        beq     sc10e
        bmi     sc10d
        ldb     #5
        mul
        ldx     #POW10F
        abx
        lbsr    LDFPA1
        lbra    FMULX
sc10d   nega
        ldb     #5
        mul
        ldx     #POW10F
        abx
        clra
; sc10dv: FPA0 / the constant at X, FPA0's guard byte kept; A is kept
sc10dv  pshs    a
        lda     FPSBYT
        pshs    a
        lbsr    FA0TA1
        lbsr    LDFPA0
        puls    a
        sta     V45
        lbsr    FDIVG
        puls    a,pc
sc10e   rts
