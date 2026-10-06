; ---------------------------------------------------------------------------
; expr.asm -- expressions
; ---------------------------------------------------------------------------
; Results: a number in FPA0 with VALTYP 0, or a string with VALTYP $FF and
; FPA0+2 pointing at its descriptor -- 5 bytes: length, 0, address, 0.
; Each level below parses its operands with the next level up and keeps the
; left one on the stack meanwhile, packed into 5 bytes (a string as its
; descriptor's address).  CHARAD is left on the first character after the
; expression.

; FRMEVL: any expression.  FRMNUM: a number, else ?TM.  FRMSTR: a string.
FRMEVL  jsr     RVEC15                  ; hook
        lbsr    STKCHK
        bra     eor
FRMNUM  bsr     FRMEVL
CHKNUM  tst     VALTYP
        lbne    TMERR
        rts
FRMSTR  bsr     FRMEVL
CHKSTR  tst     VALTYP
        lbeq    TMERR
        rts

; push / pop the value in FPA0 (5 bytes under the caller's return address)
PUSHV   puls    x                       ; our return address
        leas    -5,s
        pshs    x
        tst     VALTYP
        bne     pv1
        leax    2,s
        lbra    STFPA0
pv1     ldd     FPA0+2
        std     2,s
        rts
; POPV1: the pushed value into FPA1 (a number), or V4D (a string descriptor
; address) -- type by VALTYP of the LEFT operand, which the caller checked
POPV1   puls    u
        leax    ,s
        lbsr    LDFPA1
        leas    5,s
        jmp     ,u
POPVS   puls    u
        ldd     ,s
        std     V4D
        leas    5,s
        jmp     ,u

; --- OR / AND, on 16-bit integers ------------------------------------------
; Each level returns with A the character after it (each ends by reading
; it), so the level above need not read it again; only round its own loop
; does it.  NOT, which ends in GIVABF, reads it again itself.
eor     bsr     eand
eor1    cmpa    #TOKOR
        bne     eor9
        lbsr    CHKNUM
        lbsr    INTA0
        pshs    d
        jsr     GETNCH
        bsr     eand
        lbsr    CHKNUM
        lbsr    INTA0
        ora     ,s+
        orb     ,s+
        lbsr    GIVABF
        jsr     GETCCH
        bra     eor1
eor9    rts
eand    bsr     enot
ean1    cmpa    #TOKAND
        bne     eor9
        lbsr    CHKNUM
        lbsr    INTA0
        pshs    d
        jsr     GETNCH
        bsr     enot
        lbsr    CHKNUM
        lbsr    INTA0
        anda    ,s+
        andb    ,s+
        lbsr    GIVABF
        jsr     GETCCH
        bra     ean1
enot    jsr     GETCCH
        cmpa    #TOKNOT
        bne     erel
        jsr     GETNCH
        bsr     enot
        lbsr    CHKNUM
        lbsr    INTA0
        coma
        comb
        lbsr    GIVABF
        jmp     GETCCH

; --- relations: < = > and their combinations, numbers or strings ----------
; True is -1, false 0, as on the real machine.
erel    lbsr    eadd
erl1    clr     RELFLG
erl2    cmpa    #TOKGT
        blo     erl9
        cmpa    #TOKLT
        bhi     erl9
        suba    #TOKGT-1                ; > = 1, = = 2, < = 4
        cmpa    #3
        bne     erl3
        inca
erl3    ora     RELFLG
        sta     RELFLG
        jsr     GETNCH
        bra     erl2
erl9    tst     RELFLG
        beq     eor9                    ; no relation
        lbsr    PUSHV
        lda     VALTYP                  ; the left operand's type
        ldb     RELFLG
        pshs    d
        lbsr    eadd
        puls    d
        stb     RELFLG
        cmpa    VALTYP
        lbne    TMERR
        tsta
        bne     erlstr
        lbsr    POPV1
        lbsr    FCMP                    ; left ? right: 1 bigger, 0 equal, $FF smaller
        bra     erl4
erlstr  lbsr    POPVS
        lbsr    STRCMP
erl4    ; A: $FF left < right, 0 equal, 1 left > right  ->  the matching bit
        ldb     #4
        tsta
        bmi     erl5
        ldb     #2
        tsta
        beq     erl5
        ldb     #1
erl5    andb    RELFLG
        beq     erl6
        ldd     #-1
        bra     erl7
erl6    clra
        clrb
erl7    clr     VALTYP
        lbsr    GIVABF
        jsr     GETCCH
        bra     erl1

; --- + and - (and string concatenation) -------------------------------------
eadd    lbsr    emul
ead0    cmpa    #TOKPLS
        beq     ead2
        cmpa    #TOKMIN
        lbne    eor9
        lbsr    CHKNUM
        lbsr    PUSHV
        jsr     GETNCH
        lbsr    emul
        lbsr    CHKNUM
        lbsr    POPV1
        lbsr    FSUB
        bra     ead1
ead2    tst     VALTYP
        bne     eadst
        lbsr    PUSHV
        jsr     GETNCH
        lbsr    emul
        lbsr    CHKNUM
        lbsr    POPV1
        lbsr    FADD
        bra     ead1
eadst   lbsr    PUSHV
        jsr     GETNCH
        lbsr    emul
        lbsr    CHKSTR
        lbsr    POPVS
        lbsr    STRCAT
ead1    jsr     GETCCH
        bra     ead0

; --- * and / ----------------------------------------------------------------
emul    lbsr    eneg
emu0    cmpa    #TOKMUL
        beq     emu2
        cmpa    #TOKDIV
        bne     emu9
emu2    pshs    a
        lbsr    CHKNUM
        lbsr    PUSHV
        jsr     GETNCH
        lbsr    eneg
        lbsr    CHKNUM
        lbsr    POPV1
        puls    a
        cmpa    #TOKMUL
        bne     emu3
        lbsr    FMUL
        bra     emu1
emu3    lbsr    FDIV
emu1    jsr     GETCCH
        bra     emu0
emu9    rts

; --- unary minus, then ^ --------------------------------------------------
eneg    jsr     GETCCH
        cmpa    #TOKMIN
        bne     epow
        jsr     GETNCH
        bsr     eneg
        lbsr    CHKNUM
        tst     FP0EXP
        beq     emu9
        com     FP0SGN
        rts
epow    lbsr    ATOM
epw1    jsr     GETCCH
        cmpa    #TOKPOW
        bne     emu9
        lbsr    CHKNUM
        lbsr    PUSHV
        jsr     GETNCH
        lbsr    ATOM
        lbsr    CHKNUM
        lbsr    POPV1
        jsr     EXPJMP                  ; FPA1 ^ FPA0 (Extended BASIC's)
        bra     epw1

; --- an operand ---------------------------------------------------------------
ATOM    clr     VALTYP
        jsr     GETCCH
        bcs     atnum                   ; a digit
        cmpa    #'.'
        beq     atnum
        cmpa    #TOKPLS                 ; unary +: ignored
        bne     at1
        jsr     GETNCH
        bra     ATOM
at1     cmpa    #'"'
        lbeq    STRLIT
        cmpa    #'('
        beq     atpar
        cmpa    #$FF
        beq     atfun
        cmpa    #TOKNOT
        bne     at1a
        lbra    enot
at1a    cmpa    #TOKFN
        lbeq    FNCALL
        cmpa    #'&'
        lbeq    AMPER
at2     cmpa    #TOKMIN                 ; -x inside a power: -(2)^2 etc.
        bne     at3
        lbra    eneg
at3     cmpa    #'A'
        lblo    SNERR
        cmpa    #'Z'
        lbhi    SNERR
        ; a variable: its value
        lbsr    PTRGET
        stx     V4D
        tst     VALTYP
        bne     atvstr
        lbra    LDFPA0
atvstr  stx     FPA0+2                  ; a string variable: its descriptor
        rts
atnum   lbra    ASCFP
atpar   jsr     GETNCH
        lbsr    FRMEVL
CKRPAR  jsr     GETCCH
        cmpa    #')'
        lbne    SNERR
        jmp     GETNCH
CKLPAR  jsr     GETCCH
        cmpa    #'('
        lbne    SNERR
        jmp     GETNCH
CKCOMA  lbsr    CCHCOM
        lbne    SNERR
        jmp     GETNCH

; a function: $FF then its number.  Past this BASIC's own, the next stub's
; dispatcher gets it, with B = (token - $80) x 2 and A the next character.
atfun   jsr     GETNCH
        suba    #$80
        lsla
        tfr     a,b
        cmpb    #2*NFUNCS
        bhs     fn2
        ldx     #FUNDSP
        ldx     b,x
        pshs    x
        jmp     GETNCH                  ; into it on the next character
fn2     jsr     GETNCH
        jmp     [COMVE2+8]

; Shared pairs, each called from many places.  COMBYT: a comma, then
; GETBYT: a number 0-255 in B.
COMBYT  lbsr    CKCOMA
GETBYT  lbsr    FRMNUM
        lbra    BYTA0
COMNUM  lbsr    CKCOMA                  ; a comma, then a number
        lbra    FRMNUM
NXTNUM  jsr     GETNCH                  ; past this character, a number
        lbra    FRMNUM
GETUIN  lbsr    FRMNUM                  ; a number 0-65535 in D
        lbra    UINTA0
CCHCOM  jsr     GETCCH                  ; Z if the character is a comma
        cmpa    #','
        rts
INDIR   ldd     CURLIN                  ; Z in direct mode
        cmpd    #$FFFF
        rts
KBOFF   lda     #$FF                    ; no keyboard column driven
        sta     PIA0B
        rts
INCGX   ldd     <GX                      ; GX one on
        addd    #1
        std     <GX
        rts
CBFSET  ldx     #CASBUF                 ; the cassette buffer is the block's
        stx     CBUFAD
        rts
RNDHLF  ldx     #FPHALF                 ; FPA0 rounded to a whole number
        lbsr    LDADD
        lbra    FINT
STMUL   lbsr    STFPA0                  ; FPA0 to X, and FPA0 x FPA1 with it
        lbsr    FA0TA1
        lbra    FMUL
OPTCM   lbsr    OPTCOL                  ; [,colour [,mode]]: the mode in V4E
        clrb
        lbsr    OPTARG
        stb     V4E
        rts
CLCRTS  andcc   #$FE                    ; return with C clear
        rts
SECRTS  orcc    #1                      ; ... or set
        rts
PRCR    lda     #13                     ; a new line
        jmp     CHROUT
LDCMP   lbsr    LDFPA1                  ; the number at X against FPA0
        lbra    FCMP
LDADD   lbsr    LDFPA1                  ; FPA0 + the number at X
        lbra    FADD

; a function's single numeric argument in parentheses
FNARG   lbsr    CKLPAR
        lbsr    FRMNUM
        lbra    CKRPAR
