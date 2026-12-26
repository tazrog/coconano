; ---------------------------------------------------------------------------
; math.asm -- polynomials and the transcendental functions
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; POLY: the polynomial at X evaluated at FPA0: a count byte, then the
; coefficients, highest power first.  Horner's rule; z is kept on the stack.
POLY    pshs    x
        leas    -5,s
        leax    ,s
        lbsr    STFPA0                  ; z
        ldx     5,s
        ldb     ,x+
        pshs    b                       ; [count][z][pointer]
        lbsr    LDFPA0                  ; the first coefficient
        leax    5,x
        stx     6,s
pl1     dec     ,s
        beq     pl9
        leax    1,s                     ; x z
        lbsr    LDFPA1
        lbsr    FMUL
        ldx     6,s                     ; + the next
        lbsr    LDFPA1
        leax    5,x
        stx     6,s
        lbsr    FADD
        bra     pl1
pl9     leas    8,s
        rts

; SIN(x): u = x / 2 pi, brought into -.5..+.5 and then folded into
; -.25..+.25 (sin is symmetric about a quarter turn); sin(2 pi u) is then
; u times a polynomial in u squared -- the Taylor series to u^15, which
; is good to better than 1E-10 there.
SIN     lbsr    FNARG
SINX    lbsr    FA0TA1
        ldx     #FP2PI
        lbsr    LDFPA0
        lbsr    FDIV                    ; u
        leas    -5,s
        leax    ,s
        lbsr    STFPA0
        lbsr    RNDHLF
        leax    ,s
        lbsr    LDFPA1
        lbsr    FSUB
        lda     FP0SGN                  ; |u| > .25: .5 - |u|, same sign
        clr     FP0SGN
        pshs    a
        ldx     #FPQRT
        lbsr    LDCMP
        tsta
        bpl     sin1
        ldx     #FPHALF
        lbsr    LDFPA1
        lbsr    FSUB
sin1    puls    a
        sta     FP0SGN
        leax    ,s
        lbsr    STMUL
        ldx     #SINTAB
        lbsr    POLY
        leax    ,s
        lbsr    LDFPA1
        leas    5,s
        lbra    FMUL

FPQRT   fcb     $7F,$00,$00,$00,$00     ; .25
FP2PI   fcb     $83,$49,$0F,$DA,$A2     ; 2 pi
SINTAB  fcb     8                       ; (2 pi)^(2k+1) / (2k+1)!, signs alternating
        fcb     $80,$B7,$D6,$DC,$F9     ; -0.7181223018
        fcb     $82,$74,$7A,$1A,$68     ; 3.819952585
        fcb     $84,$F1,$83,$A7,$EF     ; -15.09464258
        fcb     $86,$28,$3C,$1A,$44     ; 42.05869394
        fcb     $87,$99,$69,$66,$73     ; -76.70585975
        fcb     $87,$23,$35,$E3,$3C     ; 81.60524928
        fcb     $86,$A5,$5D,$E7,$31     ; -41.34170224
        fcb     $83,$49,$0F,$DA,$A2     ; 6.283185307

; PUSHF / POPF1: FPA0 to the stack (5 bytes under the return address) and
; back into FPA1; GETF0: the number pushed n bytes up the stack into FPA0
PUSHF   puls    x
        leas    -5,s
        pshs    x
        leax    2,s
        lbra    STFPA0
POPF1   puls    x
        pshs    x                       ; (keep the return)
        leax    2,s
        lbsr    LDFPA1
        puls    x
        leas    5,s
        jmp     ,x

; COS(x) = SIN(x + pi/2);  TAN(x) = SIN(x) / COS(x)
COS     lbsr    FNARG
COSX    ldx     #FPPI2
        lbsr    LDADD
        lbra    SINX
TAN     lbsr    FNARG
        lbsr    PUSHF                   ; x
        lbsr    SINX
        lbsr    PUSHF                   ; sin
        leax    5,s
        lbsr    LDFPA0
        lbsr    COSX
        lbsr    POPF1
        leas    5,s
        lbra    FDIV                    ; sin / cos

; LOG(x): x = m 2^e with m from 1/sqrt 2 to sqrt 2; ln m = s P(s^2) with
; s = (m-1)/(m+1); ln x = ln m + e ln 2.
LOG     lbsr    FNARG
LOGX    tst     FP0SGN
        lbmi    FCERR
        lda     FP0EXP
        lbeq    FCERR
        suba    #$80
        ldb     #$80                    ; m from .5 to 1 ...
        stb     FP0EXP
        ldx     FPA0
        cmpx    #$B505                  ; ... and below 1/sqrt 2: x 2
        bhs     lg1
        inc     FP0EXP
        deca
lg1     pshs    a                       ; e
        lbsr    PUSHF                   ; m
        lbsr    FA0TA1
        lbsr    LDONE
        lbsr    FSUB                    ; m - 1
        lbsr    PUSHF
        leax    5,s
        lbsr    LDFPA1
        lbsr    LDONE
        lbsr    FADD                    ; m + 1
        lbsr    POPF1
        lbsr    FDIV                    ; s
        leax    ,s
        lbsr    STMUL
        ldx     #LOGTAB
        lbsr    POLY
        lbsr    POPF1
        lbsr    FMUL                    ; ln m
        lbsr    PUSHF
        ldb     5,s                     ; + e ln 2
        sex
        lbsr    GIVABF
        ldx     #FPLN2
        lbsr    LDFPA1
        lbsr    FMUL
        lbsr    POPF1
        leas    1,s
        lbra    FADD

; EXP(x): t = x / ln 2 = n + f, f from -.5 to .5; e^x = 2^f 2^n, 2^f a
; polynomial in f.
EXP     lbsr    FNARG
EXPX    ldx     #FPL2E
        lbsr    LDFPA1
        lbsr    FMUL                    ; t
        lbsr    PUSHF
        lbsr    RNDHLF
        lda     FP0EXP
        cmpa    #$88
        bhs     ex8                     ; |n| >= 128: too big or too small
        lbsr    FA0TA1
        lbsr    INTA0
        pshs    b                       ; n
        lbsr    FA1TA0
        leax    1,s
        lbsr    LDFPA1
        lbsr    FSUB                    ; f = t - n
        ldx     #EXPTAB
        lbsr    POLY                    ; 2^f
        puls    b
        leas    5,s
        sex
        addb    FP0EXP
        adca    #0
        bmi     ex9                     ; underflow: 0
        lbne    OVERR
        tstb
        beq     ex9
        stb     FP0EXP
        rts
ex8     tst     FP0SGN
        lbpl    OVERR
        leas    5,s
ex9     lbra    FZERO

; SQR(x): Newton's method from x with its exponent halved
SQR     lbsr    FNARG
SQRX    tst     FP0EXP
        beq     sq9
        tst     FP0SGN
        lbmi    FCERR
        lbsr    PUSHF                   ; x
        lda     FP0EXP
        suba    #$80
        asra
        adda    #$80
        sta     FP0EXP                  ; y
        lda     #5
        pshs    a
sq1     lbsr    PUSHF                   ; y
        leax    6,s
        lbsr    LDFPA1
        lbsr    FDIV                    ; x / y
        lbsr    POPF1
        lbsr    FADD
        dec     FP0EXP                  ; / 2
        dec     ,s
        bne     sq1
        leas    6,s
sq9     rts

; ATN(x): for |x| > 1, pi/2 - ATN(1/x); above tan(pi/12), pi/6 +
; ATN((x sqrt 3 - 1)/(x + sqrt 3)); then x P(x^2).
ATN     lbsr    FNARG
ATNX    lda     FP0SGN
        clr     FP0SGN
        pshs    a                       ; the sign
        clr     ,-s                     ; 1: 1/x taken  2: pi/6 added (bits)
        ldx     #FPONE
        lbsr    LDCMP
        tsta
        bpl     atn1
        lbsr    FDIV                    ; 1/x
        inc     ,s
atn1     ldx     #FPT12
        lbsr    LDCMP
        tsta
        bpl     atn2
        lbsr    PUSHF                   ; x
        ldx     #FPSQ3
        lbsr    LDADD ; x + sqrt 3
        lbsr    PUSHF
        leax    5,s
        lbsr    LDFPA0
        ldx     #FPSQ3
        lbsr    LDFPA1
        lbsr    FMUL
        ldx     #FPONE
        lbsr    LDFPA1
        lbsr    FSUB
        com     FP0SGN                  ; x sqrt 3 - 1
        lbsr    FA0TA1
        leax    ,s
        lbsr    LDFPA0
        lbsr    FDIV
        leas    10,s
        lda     ,s
        ora     #2
        sta     ,s
atn2     lbsr    PUSHF                   ; x
        lbsr    FA0TA1
        lbsr    FMUL
        ldx     #ATNTAB
        lbsr    POLY
        lbsr    POPF1
        lbsr    FMUL
        lda     ,s
        bita    #2
        beq     atn3
        ldx     #FPPI6
        lbsr    LDADD
atn3     lda     ,s+
        lsra
        bcc     atn4
        ldx     #FPPI2                  ; pi/2 - it
        lbsr    LDFPA1
        lbsr    FSUB
        com     FP0SGN
atn4     puls    a
        tst     FP0EXP
        beq     atn5
        sta     FP0SGN
atn5     rts

; x ^ y: FPA1 ^ FPA0, through EXPJMP.  y = 0 gives 1, x = 0 gives 0; a
; negative x needs a whole y, and an odd one makes the answer negative.
POWER   tst     FP0EXP
        bne     pw1
        ldx     #FPONE
        lbra    LDFPA0
pw1     tst     FP1EXP
        lbeq    FZERO
        lbsr    PUSHF                   ; y
        lbsr    FA1TA0
        lbsr    PUSHF                   ; x
        clr     ,-s                     ; 0,s the answer's sign, 1,s x, 6,s y
        tst     FP0SGN
        bpl     pw2
        leax    6,s                     ; x < 0: y must be whole
        lbsr    LDFPA0
        lbsr    FINT
        leax    6,s
        lbsr    LDCMP
        tsta
        lbne    FCERR
        lbsr    FIXA0
        lda     FPA0+3                  ; and if it is odd
        anda    #1
        beq     pw2
        com     ,s
pw2     leax    1,s
        lbsr    LDFPA0
        clr     FP0SGN
        lbsr    LOGX
        leax    6,s
        lbsr    LDFPA1
        lbsr    FMUL
        lbsr    EXPX
        puls    a
        leas    10,s
        tst     FP0EXP
        beq     pw9
        sta     FP0SGN
pw9     rts
