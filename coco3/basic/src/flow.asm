; ---------------------------------------------------------------------------
; flow.asm -- FOR/NEXT, ON, data and input, memory statements
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; --- FOR var = start TO limit [STEP step] -----------------------------------
; The loop's frame, under the statement's return address:
;   0 TOKFOR   1 the variable's address   3 the step   8 its sign
;   9 the limit   14 the line   16 the text pointer after the FOR
FORSIZ  equ     18

FOR     lbsr    LET
        tst     VALTYP
        lbne    TMERR
        puls    u                       ; our return address
        ldx     VARPTR
        cmpx    #FARCEL                 ; not an element out in extended memory
        lbeq    SNERR
        tfr     s,y
        lbsr    FNDFOR                  ; a loop on this variable already?
        bne     for1
        leas    FORSIZ,y                ; it goes, with any opened since
for1    leas    -FORSIZ,s
        pshs    u
        lda     #TOKFOR
        sta     2,s
        ldx     VARPTR
        stx     3,s
        lda     #TOKTO
        lbsr    SYNCHR
        lbsr    FRMNUM
        leax    11,s
        lbsr    STFPA0
        lbsr    LDONE
        jsr     GETCCH
        cmpa    #TOKSTE
        bne     for2
        lbsr    NXTNUM
for2    leax    5,s
        lbsr    STFPA0
        clra                            ; the step's sign: 1, 0 or $FF
        tst     FP0EXP
        beq     for3
        inca
        tst     FP0SGN
        bpl     for3
        lda     #$FF
for3    sta     10,s
        ldd     CURLIN
        std     16,s
        ldd     CHARAD
        std     18,s
        lbra    STKCHK

; FNDFOR: the loop frame for the variable at X (any loop if X is 0), from Y
; up the stack, stopping at the first frame that is not a loop.  Z set and
; Y at it if found.
FNDFOR  lda     ,y
        cmpa    #TOKFOR
        bne     fnf9                    ; Z clear: none
        leax    ,x                      ; (X = 0: any loop)
        beq     fnf9
        cmpx    1,y
        beq     fnf9
        leay    FORSIZ,y
        bra     FNDFOR
fnf9    rts

; --- NEXT [var [,var ...]] ----------------------------------------------------
NEXT    ldx     #0
        jsr     GETCCH
        beq     nx1
nx0     lbsr    PTRGET
        tst     VALTYP
        lbne    TMERR
nx1     puls    u
        tfr     s,y
        bsr     FNDFOR
        lbne    NFERR                   ; ?NF: NEXT without FOR
        tfr     y,s                     ; loops opened inside this one end
        pshs    u
        ; var = var + step
        ldx     3,s
        lbsr    LDFPA0
        leax    5,s
        lbsr    LDADD
        ldx     3,s
        lbsr    STFPA0
        ; done once var has passed the limit in the step's direction
        leax    11,s
        lbsr    LDCMP ; limit against var
        adda    10,s
        beq     nx3
        ldd     16,s                    ; round again
        std     CURLIN
        ldd     18,s
        std     CHARAD
        rts
nx3     puls    u
        leas    FORSIZ,s
        pshs    u
        lbsr    CCHCOM
        bne     nx9
        jsr     GETNCH
        bra     nx0
nx9     rts

; --- ON n GOTO|GOSUB line, line ... ------------------------------------------
ON      cmpa    #TOKERR                 ; ON ERR GOTO / ON BRK GOTO
        lbeq    ONTRAP
        cmpa    #TOKBRK
        lbeq    ONTRAP
        lbsr    GETBYT
        pshs    b
        jsr     GETCCH
        cmpa    #TOKGO
        lbne    SNERR
        jsr     GETNCH
        cmpa    #TOKTO
        beq     on1
        cmpa    #TOKSUB
        lbne    SNERR
on1     pshs    a                       ; TO or SUB, above the count
        jsr     GETNCH
on2     dec     1,s
        beq     on4                     ; this one
        lbsr    LINNUM
        lbsr    CCHCOM
        bne     on3                     ; not that many: carry on after it
        jsr     GETNCH
        bra     on2
on3     puls    d,pc
on4     puls    a,b
        cmpa    #TOKSUB
        lbeq    GOSUB1
        lbra    GOTO1

; --- POKE addr, byte  /  PEEK(addr) ------------------------------------------
POKE    lbsr    GETUIN
        pshs    d
        lbsr    COMBYT
        puls    x
        stb     ,x
        rts
PEEK    lbsr    FNARG
        lbsr    UINTA0
        tfr     d,x
        ldb     ,x
        lbra    GIVBYT

; --- CLEAR [string space [, top of memory]] ----------------------------------
CLEAR   beq     clrs8
        lbsr    GETUIN
        pshs    d
        ldx     MEMSIZ
        lbsr    CCHCOM
        bne     clrs1
        lbsr    NXTNUM
        lbsr    UINTA0
        tfr     d,x
        cmpx    TOPRAM
        lbhi    OMERR
clrs1    tfr     x,d
        subd    ,s++
        lbcs    OMERR
        pshs    d
        subd    #64
        lbcs    OMERR
        cmpd    VARTAB
        lbls    OMERR
        puls    d
        stx     MEMSIZ
        std     FRETOP
clrs8    lbsr    CLRVAR
        puls    u                       ; the stack starts again under it
        lds     FRETOP
        clr     ,-s
        jmp     ,u

; --- RESTORE ------------------------------------------------------------------
RESTOR  ldx     #0
        stx     DATTXT
        ldx     TXTTAB
        leax    -1,x
        stx     DATPTR
        rts

; --- READ var [, var ...] -------------------------------------------------------
; DATPTR is on the comma or end after the last item read.
READ    lbsr    PTRGET
        lda     VALTYP
        pshs    a,x
        ; the next item: after this comma, or in the next DATA statement
        ldx     DATPTR
        lda     ,x
        cmpa    #','
        beq     rd4a                    ; (the item is after the comma at X)
rd1     lda     ,x+
        beq     rd2
        cmpa    #TOKDAT
        beq     rd4
        inca                            ; $FF: a function, whose second byte
        bne     rd1                     ; is not DATA (PEEK is $FF $86, and
        leax    1,x                     ; $86 alone is DATA)
        bra     rd1
rd2     ldd     ,x++                    ; the next line
        lbeq    ODERR
        ldd     ,x++
        std     DATTXT
        bra     rd1
rd4     leax    -1,x                    ; the item is after X
rd4a    ldd     CHARAD
        pshs    d
        stx     CHARAD
        lda     #':'
        sta     ENDCHR
        lda     2,s
        sta     VALTYP
        lbsr    DATUM
        jsr     GETCCH
        beq     rd5
        cmpa    #','
        beq     rd5
        ldd     DATTXT                  ; a bad item: the error is the DATA
        std     CURLIN                  ; line's
        lbra    SNERR
rd5     ldx     CHARAD
        stx     DATPTR
        puls    d
        std     CHARAD
        puls    a,x
        lbsr    ASSIGN
        lbsr    CCHCOM
        bne     rd9
        jsr     GETNCH
        bra     READ
rd9     rts

; ASSIGN: the result to the variable at X (types already match); an element
; copied out of extended memory goes back there, to FARADR
ASSIGN  tst     VALTYP
        lbne    LETSTR
        lbsr    STFPA0
        cmpx    #FARCEL
        bne     asg9
        lbsr    XSET
        ldy     #5
        lbra    XWR
asg9    rts

; DATUM: the item after CHARAD as VALTYP's type: a number in FPA0, or a
; string temporary -- quoted, or up to a comma, ENDCHR or the end.
DATUM   jsr     GETNCH
        tst     VALTYP
        bne     dmstr
        clr     V4B
        cmpa    #'-'
        bne     dm1
        com     V4B
        jsr     GETNCH
        bra     dm2
dm1     cmpa    #'+'
        bne     dm2
        jsr     GETNCH
dm2     lbsr    ASCFP
        tst     V4B
        beq     dm3
        tst     FP0EXP
        beq     dm3
        com     FP0SGN
dm3     clr     VALTYP
        rts
dmstr   cmpa    #'"'
        lbeq    STRLIT
        ldx     CHARAD
        tfr     x,u
        clrb
dm4     lda     ,u
        beq     dm5
        cmpa    #','
        beq     dm5
        cmpa    ENDCHR
        beq     dm5
        leau    1,u
        incb
        bra     dm4
dm5     stu     CHARAD
        lbra    STRMK

; --- INPUT ["prompt";] var [, var ...] ----------------------------------------
INPUT   jsr     RVEC10                  ; hook
        lbsr    INDIR
        lbeq    IDERR                   ; not in direct mode
        ldd     CHARAD
        std     TINPTR                  ; for ?REDO
        jsr     GETCCH
        cmpa    #'#'
        bne     inp1
        lbsr    DEVSEL                  ; INPUT #-1: no prompt
        bra     inp3
inp1    cmpa    #'"'
        bne     inp2
        lbsr    PROMPT
inp2    ldx     #QPRMPT
        lbsr    STROUT
inp3    lbsr    INLINE
inp4    stx     <INPPTR
        ; the variables, from the line
inp5    lbsr    PTRGET
        pshs    x
        lda     VALTYP
        pshs    a
        ldd     CHARAD
        pshs    d
        ldx     <INPPTR
        stx     CHARAD
        clr     ENDCHR                  ; colons are data here
        lbsr    DATUM
        jsr     GETCCH
        beq     inp6
        cmpa    #','
        bne     inredo
inp6    ldx     CHARAD
        stx     <INPPTR
        puls    d
        std     CHARAD
        puls    a
        puls    x
        lbsr    ASSIGN
        lbsr    CCHCOM
        bne     inp8
        jsr     GETNCH
        ; more variables: the rest of this line, or ?? and another line
        ldx     <INPPTR
        lda     ,x
        bne     inp5
        tst     DEVNUM
        bne     inp6a
        ldx     #QQPRMT
        lbsr    STROUT
inp6a   lbsr    INLINE
        stx     <INPPTR
        bra     inp5
inp8    ldx     <INPPTR
        lda     ,x
        beq     inp9
        tst     DEVNUM
        bne     inp9
        ldx     #EXTRAM
        lbsr    STROUT
inp9    clr     DEVNUM
        rts
; INLINE: a line of input into LINBUF, X one before it -- typed (BREAK
; stops the program), or from the cassette (?IE past its end)
INLINE  tst     DEVNUM
        bne     inl2
        lbsr    LINEIN
        lbcs    STOP
        rts
inl2    lbsr    CINLIN
        lbcs    IEERR
        ldx     #LINBUF-1
        rts
inredo  leas    5,s
        tst     DEVNUM
        lbne    FDERR                   ; bad data in a file
        ldx     #REDOM
        lbsr    STROUT
        ldx     TINPTR
        stx     CHARAD
        lbra    INPUT
INPPTR  equ     TEMPTR
QPRMPT  fcc     "? "
        fcb     0
QQPRMT  fcc     "?? "
        fcb     0
REDOM   fcc     "?REDO"
        fcb     13,0
EXTRAM  fcc     "?EXTRA IGNORED"
        fcb     13,0

; --- EXEC [addr] ----------------------------------------------------------------
EXEC    beq     exe1
        lbsr    GETUIN
        std     EXECJP
exe1    jmp     [EXECJP]

; --- functions -----------------------------------------------------------------
SGN     lbsr    FNARG
        tst     FP0EXP
        beq     sgn9
        ldb     #1
        tst     FP0SGN
        bpl     sgn1
        ldb     #$FF
        sex
        lbra    GIVABF
sgn1    lbra    GIVBYT
sgn9    rts
ABS     lbsr    FNARG
        clr     FP0SGN
        rts
INT     lbsr    FNARG
        lbra    FINT
; USR[n](x): machine code at USR n's address (DEF USRn=), with x in FPA0
USR     lbsr    USRNO
        pshs    b
        lbsr    FNARG
        puls    b
        ldx     USRADR
        abx
        jmp     [,x]
; USRNO: an optional digit 0-9 after USR: B = it x 2
USRNO   clrb
        cmpa    #'0'
        blo     usn9
        cmpa    #'9'
        bhi     usn9
        suba    #'0'
        asla
        tfr     a,b
        jsr     GETNCH
usn9    rts

; MEM: the free memory between the arrays and the stack
MEM     tfr     s,d
        subd    ARYEND
        lbra    GIVABF

; RND(n): RND(0) a fraction from 0 up to 1; RND(n) a whole number 1 to n;
; RND(-n) starts the numbers again from a seed made of n, and gives a
; fraction.  A 32-bit xorshift generator in RVSEED+1..+4.
RND     lbsr    FNARG
        lbsr    FA0TA1                  ; FPA1 = n
        tst     FP1SGN
        bpl     rnd0
        ldd     FPA1                    ; never 0: the mantissa is normalised
        eora    FP1EXP
        std     RVSEED+1
        ldd     FPA1+2
        std     RVSEED+3
        clr     FP1EXP                  ; and a fraction, as RND(0)
        lda     #8                      ; stirred well: seeds alike are not
        fcb     $8C
rnd0    lda     #1
        pshs    a
rnd1    ldb     #13
        bsr     rgl
        ldb     #17
        bsr     rgr
        ldb     #5
        bsr     rgl
        dec     ,s
        bne     rnd1
        puls    a
        ; the fraction: the seed as a mantissa below 1
        ldd     RVSEED+1
        std     FPA0
        ldd     RVSEED+3
        std     FPA0+2
        clr     FPSBYT
        clr     FP0SGN
        lda     #$80
        sta     FP0EXP
        lbsr    NORM
        tst     FP1EXP
        beq     rndx9                    ; RND(0)
        clr     FP1SGN
        lbsr    FMUL                    ; x n
        lbsr    FINT
        ldx     #FPONE
        lbsr    LDFPA1
        lbra    FADD
rndx9    rts
rgl     bsr     rgcpy                   ; seed ^= seed << B
rgl1    asl     V43
        rol     V42
        rol     V41
        rol     V40
        decb
        bne     rgl1
        bra     rgxor
rgr     bsr     rgcpy                   ; seed ^= seed >> B
rgr1    lsr     V40
        ror     V41
        ror     V42
        ror     V43
        decb
        bne     rgr1
rgxor   ldd     RVSEED+1
        eora    V40
        eorb    V41
        std     RVSEED+1
        ldd     RVSEED+3
        eora    V42
        eorb    V43
        std     RVSEED+3
        rts
rgcpy   ldx     RVSEED+1
        stx     V40
        ldx     RVSEED+3
        stx     V42
        rts
