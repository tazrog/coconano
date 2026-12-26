; ---------------------------------------------------------------------------
; fp.asm -- floating point
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The CoCo's 5-byte format: an exponent byte (excess 128; 0 means the value
; is 0) and a 32-bit mantissa, normalised so that its top bit is 1 -- which
; a packed number does not store: that bit holds the sign instead.  In an
; accumulator the mantissa is unpacked with its top bit set and the sign is
; kept apart, in bit 7 of FP0SGN / FP1SGN ($00 positive, $FF negative).
; FPSBYT is a ninth mantissa byte below FPA0's four, for rounding.
;
; Operations take FPA1 op FPA0 and leave the result in FPA0.

; --- moving numbers -----------------------------------------------------------
; LDFPA0: the packed number at X into FPA0
LDFPA0  ldd     ,x
        sta     FP0EXP
        stb     FP0SGN
        orb     #$80
        stb     FPA0
        ldd     2,x
        std     FPA0+1
        lda     4,x
        sta     FPA0+3
        clr     FPSBYT
        bra     sgnfix0
; LDFPA1: the packed number at X into FPA1
LDFPA1  ldd     ,x
        sta     FP1EXP
        stb     FP1SGN
        orb     #$80
        stb     FPA1
        ldd     2,x
        std     FPA1+1
        lda     4,x
        sta     FPA1+3
        lda     FP1SGN
        anda    #$80
        beq     lf1
        lda     #$FF
lf1     sta     FP1SGN
        rts
sgnfix0 lda     FP0SGN
        anda    #$80
        beq     sf0
        lda     #$FF
sf0     sta     FP0SGN
        rts

; STFPA0: FPA0, rounded, packed at X
STFPA0  lbsr    ROUND
        lda     FP0EXP
        sta     ,x
        lda     FPA0
        anda    #$7F
        ldb     FP0SGN
        andb    #$80
        pshs    b
        ora     ,s+
        sta     1,x
        ldd     FPA0+1
        std     2,x
        lda     FPA0+3
        sta     4,x
        rts

; FPA0 <-> FPA1
FA0TA1  ldd     FP0EXP
        std     FP1EXP
        ldd     FPA0+1
        std     FPA1+1
        ldd     FPA0+3
        std     FPA1+3                  ; FPA0+3 and FP0SGN
        rts
FA1TA0  ldd     FP1EXP
        std     FP0EXP
        ldd     FPA1+1
        std     FPA0+1
        ldd     FPA1+3
        std     FPA0+3
        clr     FPSBYT
        rts
FSWAP   ldd     FP0EXP                  ; (unrolled: it is in every add)
        ldx     FP1EXP
        std     FP1EXP
        stx     FP0EXP
        ldd     FPA0+1
        ldx     FPA1+1
        std     FPA1+1
        stx     FPA0+1
        ldd     FPA0+3
        ldx     FPA1+3
        std     FPA1+3
        stx     FPA0+3
        rts

; FZERO: FPA0 = 0
FZERO   clr     FP0EXP
        clr     FPA0
        clr     FPA0+1
        clr     FPA0+2
        clr     FPA0+3
        clr     FP0SGN
        clr     FPSBYT
        rts

; --- addition --------------------------------------------------------------
FSUB    tst     FP0EXP                  ; FPA1 - FPA0 = FPA1 + -FPA0
        beq     FADD                    ; (and not -0)
        com     FP0SGN
FADD    tst     FP1EXP
        beq     fadd9                   ; + 0
        tst     FP0EXP
        lbeq    FA1TA0                  ; 0 + FPA1
        ; the larger exponent into FPA1
        lda     FP1EXP
        cmpa    FP0EXP
        bhs     fadd1
        lbsr    FSWAP
fadd1   clr     FPSBYT
        lda     FP1EXP
        suba    FP0EXP                  ; how far FPA0 has to move right
        cmpa    #40
        lbhs    FA1TA0                  ; too small to matter
        ldb     FP1EXP
        stb     FP0EXP
        bsr     SHRA0                   ; FPA0 right A bits, into FPSBYT
        lda     FP0SGN
        eora    FP1SGN
        bmi     fsub1
        ; same signs: add the magnitudes
        ldd     FPA0+2
        addd    FPA1+2
        std     FPA0+2
        ldd     FPA0
        adcb    FPA1+1
        adca    FPA1
        std     FPA0
        bcc     fadd8
        ; carried: one bit right
        ror     FPA0
        ror     FPA0+1
        ror     FPA0+2
        ror     FPA0+3
        ror     FPSBYT
        inc     FP0EXP
        lbeq    OVERR
fadd8   lbra    ROUND
fadd9   rts
        ; different signs: FPA1 - FPA0, both as magnitudes
fsub1   clra
        suba    FPSBYT
        sta     FPSBYT
        ldd     FPA1+2
        sbcb    FPA0+3
        sbca    FPA0+2
        std     FPA0+2
        ldd     FPA1
        sbcb    FPA0+1
        sbca    FPA0
        std     FPA0
        bcc     fsub2
        ; it went negative: FPA0 was the larger, negate and keep its sign
        lbsr    NEGMAN
        bra     fsub3
fsub2   lda     FP1SGN
        sta     FP0SGN                  ; FPA1 was the larger
fsub3   lbra    NORM

; SHRA0: FPA0's mantissa A bits right, through FPSBYT (A < 40)
SHRA0   tsta
        beq     shr9
shr1    cmpa    #8
        blo     shr3
        ; a whole byte
        ldb     FPA0+3
        stb     FPSBYT
        ldb     FPA0+2
        stb     FPA0+3
        ldb     FPA0+1
        stb     FPA0+2
        ldb     FPA0
        stb     FPA0+1
        clr     FPA0
        suba    #8
        bra     shr1
shr3    tsta
        beq     shr9
shr4    lsr     FPA0
        ror     FPA0+1
        ror     FPA0+2
        ror     FPA0+3
        ror     FPSBYT
        deca
        bne     shr4
shr9    rts

; NEGMAN: two's complement of FPA0's mantissa and FPSBYT, as one number
NEGMAN  com     FPA0
        com     FPA0+1
        com     FPA0+2
        com     FPA0+3
        com     FPSBYT
        inc     FPSBYT
        bne     ngm9
        inc     FPA0+3
        bne     ngm9
        inc     FPA0+2
        bne     ngm9
        inc     FPA0+1
        bne     ngm9
        inc     FPA0
ngm9    rts

; NORM: shift FPA0 left until its top bit is set, then round.  NORMX: the
; same without the rounding, FPSBYT kept as extra precision.
NORM    bsr     NORMX
        bra     ROUND
NORMX   tst     FP0EXP
        lbeq    FZERO
nrm1    lda     FPA0
        bne     nrm3
        ; a whole byte at once
        ldd     FPA0+1
        std     FPA0
        lda     FPA0+3
        ldb     FPSBYT
        std     FPA0+2
        clr     FPSBYT
        lda     FP0EXP
        suba    #8
        lbls    FZERO                   ; underflow: 0
        sta     FP0EXP
        ldd     FPA0
        bne     nrm1
        ldd     FPA0+2
        bne     nrm1
        lbra    FZERO                   ; nothing left
nrm2    lsl     FPSBYT
        rol     FPA0+3
        rol     FPA0+2
        rol     FPA0+1
        rol     FPA0
        dec     FP0EXP
        lbeq    FZERO
nrm3    lda     FPA0
        bpl     nrm2
        rts

; ROUND: FPSBYT's top bit rounds the mantissa up
ROUND   lda     FPSBYT
        bpl     rnd9
        clr     FPSBYT
        inc     FPA0+3
        bne     rnd9
        inc     FPA0+2
        bne     rnd9
        inc     FPA0+1
        bne     rnd9
        inc     FPA0
        bne     rnd9
        ; rounded all the way: 1.0000 at the next exponent
        lda     #$80
        sta     FPA0
        inc     FP0EXP
        lbeq    OVERR
rnd9    clr     FPSBYT
        rts

; --- multiplication -----------------------------------------------------------
; The 32 x 32 product, from 16 8 x 8 MULs into an 8-byte sum at V40.  Only
; its top five bytes are kept: the mantissa and FPSBYT.  FMULX leaves the
; result unrounded.
FMUL    bsr     FMULX
        bra     ROUND
FMULX   tst     FP0EXP
        lbeq    FZERO
        tst     FP1EXP
        lbeq    FZERO
        lda     FP0SGN
        eora    FP1SGN
        sta     FP0SGN
        ; the exponent: e0 + e1 - 128, checked for range
        ldb     FP0EXP
        clra
        addb    FP1EXP
        adca    #0
        subd    #$80
        lble    FZERO                   ; too small
        cmpd    #$100
        lbhs    OVERR
        stb     FP0EXP
        ldx     #V40
        clr     ,x
        clr     1,x
        clr     2,x
        clr     3,x
        clr     4,x
        clr     5,x
        clr     6,x
        clr     7,x
        ; FPA0's guard byte counts too, so chained FMULXs lose nothing:
        ; FPA1[i] x guard lands at bytes i+4 and i+5
        ldb     FPSBYT
        beq     fmg9
        ldu     #FPA1
        ldy     #V40+5
fmg1    lda     ,u+
        ldb     FPSBYT
        mul
        bsr     fmadd
        leay    1,y
        cmpy    #V40+8
        blo     fmg1
        lda     ,u                      ; FPA1+3: only the high byte is kept
        ldb     FPSBYT
        mul
        tfr     a,b
        clra
        leay    -1,y
        bsr     fmadd
fmg9    ; for each byte i of FPA1 and j of FPA0, add FPA1[i]*FPA0[j] at i+j+1
        ldu     #FPA1+3                 ; i = 3 .. 0
        ldy     #V40+7                  ; where i=3,j=3 lands (low byte)
fm1     ldx     #FPA0+3                 ; j = 3 .. 0
        pshs    y
fm2     lda     ,u
        ldb     ,x
        mul
        bsr     fmadd
        leay    -1,y
        leax    -1,x
        cmpx    #FPA0
        bhs     fm2
        puls    y
        leay    -1,y
        leau    -1,u
        cmpu    #FPA1
        bhs     fm1
        ; the product's top five bytes
        ldd     V40
        std     FPA0
        ldd     V40+2
        std     FPA0+2
        lda     V40+4
        sta     FPSBYT
        lbra    NORMX
; fmadd: D into the sum's two bytes -1,y and ,y, carrying upward
fmadd   addd    -1,y
        std     -1,y
        bcc     fma9
        pshs    y
        leay    -2,y
fma1    cmpy    #V40
        blo     fma8
        inc     ,y
        bne     fma8
        leay    -1,y
        bra     fma1
fma8    puls    y
fma9    rts

; --- division --------------------------------------------------------------
; FPA1 / FPA0, by restoring division: 40 quotient bits into FPA2..+3 and
; the guard, from FPA1's mantissa as the running remainder.  FDIVX leaves
; the result unrounded.
FDIV    bsr     FDIVX
        lbra    ROUND
FDIVX   clr     V45                     ; FDIVG: V45 is a guard byte below FPA1
FDIVG   tst     FP0EXP
        lbeq    DV0ERR
        tst     FP1EXP
        lbeq    FZERO
        lda     FP0SGN
        eora    FP1SGN
        sta     RESSGN
        ldb     FP1EXP
        clra
        subb    FP0EXP
        sbca    #0
        addd    #$81
        lble    FZERO
        cmpd    #$100
        lbhs    OVERR
        stb     V4C                     ; hold the exponent
        ; remainder in V40..V45 (a spare top byte for the carry, and the
        ; dividend's guard below); the quotient's 40 bits a byte at a time
        ; into V46..V4A, each byte gathered in V4A (no further: V4B is
        ; VAL's sign, kept across ASCFP, which divides)
        clr     V40
        ldd     FPA1
        std     V41
        ldd     FPA1+2
        std     V43
        ldx     #V46
fd0     lda     #8
        sta     V4E
fd1     ; does the divisor go?  The top bytes nearly always say; only when
        ; they are equal does the low half decide
        lda     V40
        bne     fd2
        ldd     V41
        cmpd    FPA0
        bhi     fd2
        blo     fd4
        ldd     V43
        cmpd    FPA0+2
        blo     fd4
fd2     ldd     V43                     ; it goes: take it off, quotient bit 1
        subd    FPA0+2
        std     V43
        ldd     V41
        sbcb    FPA0+1
        sbca    FPA0
        std     V41
        lda     V40
        sbca    #0
        sta     V40
        orcc    #1
        bra     fd5
fd4     andcc   #$FE                    ; it does not: quotient bit 0
fd5     rol     V4A
        ; the remainder left
        lsl     V45
        rol     V44
        rol     V43
        rol     V42
        rol     V41
        rol     V40
        dec     V4E
        bne     fd1
        lda     V4A                     ; a quotient byte done
        sta     ,x+
        cmpx    #V4B
        bne     fd0
        ldd     V46
        std     FPA0
        ldd     V48
        std     FPA0+2
        lda     V4A
        sta     FPSBYT
        lda     RESSGN
        sta     FP0SGN
        lda     V4C
        sta     FP0EXP
        lbra    NORMX

; --- comparison -----------------------------------------------------------
; FCMP: compare FPA1 with FPA0.  A = 0 equal, 1 FPA1 bigger, $FF smaller.
; A zero is any number with exponent 0: its mantissa may be anything.
FCMP    lda     FP1EXP
        ora     FP0EXP
        beq     fceq                    ; both zero
        lda     FP1SGN
        cmpa    FP0SGN
        beq     fc1
        ; signs differ: the sign decides, even when one is zero
        lda     FP1SGN
        bmi     fclt
        bra     fcgt
fc1     ; same sign: compare magnitudes, then flip for negatives
        ldx     #FP1EXP
        ldu     #FP0EXP
        ldb     #5
fc2     lda     ,x+
        cmpa    ,u+
        bne     fc3
        decb
        bne     fc2
fceq    clra
        rts
fc3     bhi     fc4
        ; FPA1 smaller in magnitude
        lda     FP1SGN
        bmi     fcgt
fclt    lda     #$FF
        rts
fc4     lda     FP1SGN
        bmi     fclt
fcgt    lda     #1
        rts

; --- integers ------------------------------------------------------------
; GIVABF: the signed 16-bit D into FPA0
GIVABF  clr     FP0SGN
        tsta
        bpl     gv1
        com     FP0SGN
        lbsr    NEGD                    ; D = -D
gv1     clr     FPA0+2
        clr     FPA0+3
        clr     FPSBYT
        ; normalised here in D rather than by NORM: a 16-bit whole number
        ; is exact, and small ones (digits, 1, true and false) are common
        ldx     #$90                    ; 16 binary places
        tsta
        bne     gv2
        tstb
        lbeq    FZERO
        exg     a,b                     ; a byte at once
        leax    -8,x
gv2     tsta
        bmi     gv3
        lslb
        rola
        leax    -1,x
        bra     gv2
gv3     std     FPA0
        tfr     x,d
        stb     FP0EXP
        rts
; GIVUBF: the unsigned 16-bit D into FPA0
GIVUBF  clr     FP0SGN
        bra     gv1

; FPA0 as a 32-bit integer in FPA0..+3, truncated toward zero.  Returns
; with V40 = 0 if it fitted.  The fraction is lost; the sign is in FP0SGN.
FIXA0   lda     FP0EXP
        beq     fx0
        cmpa    #$A0
        bhi     fxbig
        nega
        adda    #$A0                    ; 32 - (exp - 128) = bits to drop
        lbsr    SHRA0
        clr     FPSBYT
        clr     V40
        rts
fx0     lbsr    FZERO
        clr     V40
        rts
fxbig   lda     #1
        sta     V40
        rts

PROMPT  lbsr    STRLIT                  ; "prompt"; printed
        lbsr    FRESTR
        lbsr    STRPRT
        lda     #';'
        lbra    SYNCHR
CCHCOM  jsr     GETCCH                  ; Z if the character is a comma
        cmpa    #','
        rts
INTM1   bsr     INTA0                   ; Z if the number is -1 (the tape)
        cmpd    #-1
        rts
LDONE   ldx     #FPONE                  ; FPA0 = 1
        lbra    LDFPA0

; INTA0: FPA0 as a signed 16-bit integer in D.  ?FC out of -32768..32767.
INTA0   bsr     UINTA0
        tst     FP0SGN
        bmi     ui9
        cmpd    #$7FFF
        lbhi    FCERR
        rts
; UINTA0: FPA0 as an unsigned 16-bit integer in D, 0..65535 (PEEK, POKE);
; negative values wrap as the real machine allows down to -32768
UINTA0  lbsr    FIXA0
        tst     V40
        lbne    FCERR
        ldd     FPA0
        lbne    FCERR
        ldd     FPA0+2
        tst     FP0SGN
        bpl     ui9
        cmpd    #$8000
        lbhi    FCERR
        lbsr    NEGD
ui9     rts
; BYTA0: FPA0 as 0..255 in B, ?FC otherwise
BYTA0   bsr     UINTA0
        tsta
        lbne    FCERR
        rts

; INT(): the largest integer not above FPA0
FINT    lda     FP0EXP
        cmpa    #$A0
        bhs     fint9                   ; already an integer
        tst     FP0SGN
        bpl     fint1
        ; negative: truncate, and if anything was dropped, one more down
        lbsr    FA0TA1
        lbsr    fint1
        lbsr    FCMP
        beq     fint9
        ldx     #FPONE
        lbsr    LDFPA1
        lda     #$FF
        sta     FP1SGN                  ; -1
        lbra    FADD
fint1   ; truncate toward zero: clear the fraction bits
        lda     FP0EXP
        beq     fint9
        cmpa    #$80
        bhi     fint2
        lbra    FZERO                   ; |x| < 1
fint2   suba    #$80                    ; integer bits
        ldx     #FPA0
fint3   cmpa    #8
        blo     fint4
        leax    1,x
        suba    #8
        bra     fint3
fint4   ldb     #$FF                    ; keep A bits of the byte at X
        tsta
        beq     fint6
fint5   lsrb
        deca
        bne     fint5
fint6   comb
        andb    ,x
        stb     ,x+
fint7   cmpx    #FPA0+4
        bhs     fint9
        clr     ,x+
        bra     fint7
fint9   clr     FPSBYT
        rts

FPONE   fcb     $81,$00,$00,$00,$00     ; 1
FPTEN   fcb     $84,$20,$00,$00,$00     ; 10
FPHALF  fcb     $80,$00,$00,$00,$00     ; .5

; NEGD: D = -D
NEGD    coma
        comb
        addd    #1
        rts
