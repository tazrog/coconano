; ---------------------------------------------------------------------------
; ecb.asm -- the Extended BASIC keywords: tables, dispatch, the simpler ones
; ---------------------------------------------------------------------------
; Extended BASIC's keywords sit in the second command table stub, after
; Color BASIC's: statements $B5-$CD, functions $FF94-$FFA1.  As on every
; CoCo, a stub's dispatcher is handed everything past the stub before it
; and passes on what is not its own -- that is how a disk BASIC in the
; third stub gets its keywords run.
;   statements: A the token, CHARAD on it
;   functions:  B = (token - $80) x 2, A the character after it, CHARAD on
;               that character

; The numbering is fixed by Disk BASIC (its own keywords start at $CE and
; $FFA2, and it looks at $C8 followed by a comma, and takes $CA): the
; new keywords use the places Extended BASIC's graphics had.
ETAB    fcs     "DEL"
        fcs     "EDIT"
        fcs     "TRON"
        fcs     "UNTIL"
        fcs     "DEF"
        fcs     "LET"
        fcs     "LINE"
        fcs     "PLOT"
        fcs     "RECT"
        fcs     "FLIP"
        fcs     "SCREEN"
        fcs     "WAIT"
        fcs     "COLOR"
        fcs     "CIRCLE"
        fcs     "PAINT"
        fcs     "GET"
        fcs     "BLIT"
        fcs     "DO"
        fcs     "LOOP"
        fcs     "WHILE"
        fcs     "PLAY"
        fcs     "DLOAD"
        fcs     "RENUM"
        fcs     "FN"
        fcs     "USING"
EFTAB   fcs     "ATN"
        fcs     "COS"
        fcs     "TAN"
        fcs     "EXP"
        fcs     "FIX"
        fcs     "LOG"
        fcs     "POS"
        fcs     "SQR"
        fcs     "HEX$"
        fcs     "VARPTR"
        fcs     "INSTR"
        fcs     "TIMER"
        fcs     "KEY"
        fcs     "STRING$"
TOKUNT  equ     $B8
TOKLET  equ     $BA
TOKLIN  equ     $BB
TOKDO   equ     $C6
TOKLOP  equ     $C7
TOKWHL  equ     $C8
TOKFN   equ     $CC
TOKUSG  equ     $CD
ENSTMT  equ     $19
ENFUNC  equ     $0E
FNTIMR  equ     $9F
FNKEY   equ     $A0
EDISP   fdb     DEL,EDIT,TRON,SNERR,DEF,LET,LINE,PLOT
        fdb     RECT,FLIP,SCREEN,WAIT,COLOR,CIRCLE,PAINT,GET
        fdb     BLIT,DO,LOOP,WHILE,PLAY,DLOAD,RENUM,SNERR
        fdb     SNERR
EFDISP  fdb     ATN,COS,TAN,EXP,FIX,LOG,POS,SQR
        fdb     HEXS,VARPT,INSTR,TIMER,KEY,STRNGS

; the dispatchers named in the second stub
ESTDSP  cmpa    #$B5+ENSTMT
        bhs     esd1
        suba    #$B5
        lsla
        ldx     #EDISP
        ldx     a,x
        pshs    x
        jmp     GETNCH
esd1    jmp     [COMVE3+3]              ; a disk BASIC's, or ?SN
EFNDSP  cmpb    #2*(NFUNCS+ENFUNC)
        bhs     efd1
        ldx     #EFDISP-2*NFUNCS
        jmp     [b,x]
efd1    jmp     [COMVE3+8]

; --- TRON [OFF] -----------------------------------------------------------------
TRON    ldb     #$FF
        cmpa    #TOKOFF
        bne     tr1
        jsr     GETNCH
        clrb
tr1     stb     TRCFLG
        rts

; --- DEF FN name(arg) = expression ----------------------------------------------
; A function is a variable of its own kind (bit 7 set in its name): its value
; holds where the expression is in the program and the argument variable's
; address.
DEF     cmpa    #$FF                    ; DEF USRn = address
        bne     def1
        jsr     GETNCH
        cmpa    #FNUSR
        lbne    SNERR
        jsr     GETNCH
        lbsr    USRNO
        pshs    b
        lda     #TOKEQ
        lbsr    SYNCHR
        lbsr    GETUIN
        tfr     d,y
        puls    b
        ldx     USRADR
        abx
        sty     ,x
        rts
def1    lbsr    INDIR ; not in direct mode
        lbeq    IDERR
        lda     #TOKFN
        lbsr    SYNCHR
        bsr     FNVAR
        pshs    x
        lbsr    CKLPAR
        lbsr    PTRGET                  ; the argument
        lbsr    CHKNUM
        pshs    x
        lbsr    CKRPAR
        lda     #TOKEQ
        lbsr    SYNCHR
        puls    d
        puls    x
        std     2,x
        ldd     CHARAD
        std     ,x
        lbra    DATA                    ; on past the expression
FNVAR   lda     #$80
        sta     ARYDIS
        lbsr    PTRGET
        clr     ARYDIS
        lbra    CHKNUM

; FN name(arg) in an expression
FNCALL  jsr     GETNCH
        bsr     FNVAR
        ldd     ,x
        lbeq    UFERR                   ; never DEFined
        pshs    x
        lbsr    CKLPAR
        lbsr    FRMNUM
        lbsr    CKRPAR
        ; the argument variable's value goes aside, the argument in it
        ldx     ,s
        ldu     2,x
        leas    -5,s
        ldd     ,u
        std     ,s
        ldd     2,u
        std     2,s
        lda     4,u
        sta     4,s
        tfr     u,x
        lbsr    STFPA0
        ; the expression, from where DEF left it
        ldd     CHARAD
        pshs    d
        ldx     7,s
        ldx     ,x
        stx     CHARAD
        lbsr    FRMNUM
        puls    d
        std     CHARAD
        ; the argument variable back
        ldx     5,s
        ldu     2,x
        ldd     ,s
        std     ,u
        ldd     2,s
        std     2,u
        lda     4,s
        sta     4,u
        leas    7,s
        rts

; --- statements that start with a function token: TIMER= --------------------
FFSTMT  jsr     GETNCH
        cmpa    #FNTIMR
        lbne    SNERR
        jsr     GETNCH
        lda     #TOKEQ
        lbsr    SYNCHR
        lbsr    GETUIN
        std     TIMVAL
        rts

; --- functions ------------------------------------------------------------------
TIMER   ldd     TIMVAL
        clr     VALTYP
        lbra    GIVUBF

FIX     lbsr    FNARG
        lda     FP0SGN                  ; INT of the size, the sign kept
        clr     FP0SGN
        pshs    a
        lbsr    FINT
        puls    a
        sta     FP0SGN
        rts

; POS(device): the column printing is at
POS     lbsr    FNARG
        lbsr    INTA0
        lda     DEVNUM
        stb     DEVNUM
        lbsr    PRTPRM
        sta     DEVNUM
        ldb     DEVPOS
        lbra    GIVBYT

; VARPTR(variable): where its value is (a string's: its descriptor)
VARPT   lbsr    CKLPAR
        lbsr    PTRGET
        lbsr    CKRPAR
        tfr     x,d
        clr     VALTYP
        lbra    GIVABF

; HEX$(n): n in hex, no leading zeros
HEXS    lbsr    FNARG
        lbsr    UINTA0
        ldx     #STRBUF
        pshs    b
        bsr     hxb
        puls    a
        bsr     hxb
        ldu     #STRBUF
        ldb     #4
hx4     lda     ,u                      ; the leading zeros go (not the last)
        cmpa    #'0'
        bne     hx5
        cmpb    #1
        beq     hx5
        leau    1,u
        decb
        bra     hx4
hx5     lbsr    STRALC
        lbsr    MEMMOV
        lbra    MAKTMP
hxb     pshs    a                       ; two digits of A
        lsra
        lsra
        lsra
        lsra
        bsr     hxd
        puls    a
        anda    #$0F
hxd     adda    #'0'
        cmpa    #'9'
        bls     hxd1
        adda    #7
hxd1    sta     ,x+
        rts

; STRING$(n, c$ or code)
STRNGS  lbsr    CKLPAR
        lbsr    GETBYT
        pshs    b
        lbsr    CKCOMA
        lbsr    FRMEVL
        tst     VALTYP
        beq     sg1
        lbsr    FRESTR
        tstb
        lbeq    FCERR
        ldb     ,x
        bra     sg2
sg1     lbsr    BYTA0
sg2     pshs    b
        lbsr    CKRPAR
        puls    a,b                     ; A the character, B the count
        pshs    a
        lbsr    STRALC
        puls    a
        pshs    b,x
        tstb
        beq     sg4
sg3     sta     ,x+
        decb
        bne     sg3
sg4     puls    b,x
        lbra    MAKTMP

; INSTR([start,] s$, t$): where t$ first comes in s$ from start, 0 if not
INSTR   lbsr    CKLPAR
        lbsr    FRMEVL
        ldb     #1
        tst     VALTYP
        bne     is1
        lbsr    BYTA0
        tstb
        lbeq    FCERR
        pshs    b
        lbsr    CKCOMA
        lbsr    FRMSTR
        puls    b
is1     pshs    b                       ; the start
        ldx     FPA0+2
        pshs    x                       ; s$
        lbsr    CKCOMA
        lbsr    FRMSTR
        lbsr    CKRPAR
        lbsr    FRESTR                  ; t$
        stx     V4D
        stb     V4C
        puls    x
        lbsr    FRETMP                  ; s$
        puls    a
        deca
        sta     V4A                     ; the position, from 0
        stb     V4B                     ; s$'s length
is2     lda     V4A                     ; room for t$ here?
        adda    V4C
        bcs     is7
        cmpa    V4B
        bhi     is7
        pshs    x
        ldb     V4A
        abx
        ldu     V4D
        ldb     V4C
is3     beq     is6                     ; all of it matched
        lda     ,x+
        cmpa    ,u+
        bne     is5
        decb
        bra     is3
is5     puls    x
        inc     V4A
        bra     is2
is6     puls    x
        ldb     V4A
        incb
        lbra    GIVBYT
is7     clrb
        lbra    GIVBYT

; --- DEL [from][-[to]] ------------------------------------------------------------
DEL     lbeq    FCERR
        lbsr    LRANGE
        pshs    d
        lbsr    FNDLIN                  ; the first to go
        tfr     x,u
dl1     ldd     ,x                      ; past the last
        beq     dl2
        ldd     2,x
        cmpd    ,s
        bhi     dl2
        ldx     ,x
        bra     dl1
dl2     lda     ,x+                     ; the rest down
        sta     ,u+
        cmpx    VARTAB
        blo     dl2
        stu     VARTAB
        lbsr    RELINK
        lbsr    CLRVAR
        lbra    OKLOOP

; --- EDIT line: the line in the line editor as LIST shows it; ENTER puts
; it back (as if typed: change its number to copy it) -------------------------
EDIT    lbsr    LINNUM
        lbsr    FNDLIN
        lbcc    ULERR
        pshs    x
        ldd     2,x                     ; its number
        lbsr    GIVUBF
        lbsr    FOUT
        leax    1,x
        ldu     #LINBUF
ed1     lda     ,x+
        beq     ed2
        sta     ,u+
        bra     ed1
ed2     lda     #' '
        sta     ,u+
        puls    x                       ; and its text
        leax    4,x
        com     EDFLG
        lbsr    UNCRLN
        clr     EDFLG
        tfr     u,d
        subd    #LINBUF
        lds     BOTSTK                  ; as from OK
        lbsr    LINEDT
        lbra    okl2

; --- LINE INPUT [#dev,] ["prompt";] string variable -------------------------------
LINPUT  jsr     GETNCH
        lbsr    INDIR
        lbeq    IDERR
        jsr     GETCCH
        cmpa    #'#'
        bne     li1
        lbsr    DEVSEL
        bra     li2
li1     cmpa    #'"'
        bne     li2
        lbsr    PROMPT
li2     lbsr    PTRGET
        lbsr    CHKSTR
        pshs    x
        lbsr    INLINE                  ; the line, all of it, as the string
        leax    1,x
        tfr     x,u
li3     tst     ,u+
        bne     li3
        tfr     u,d
        pshs    x
        subd    ,s++
        decb
        lbsr    STRMK
        puls    x
        lbsr    LETSTR
        clr     DEVNUM
        rts

; --- &H hex, &O octal (also & alone) constants, 0-65535 ----------------------------
AMPER   ldb     #3                      ; octal: three bits a digit
        jsr     GETNCH
        cmpa    #'O'
        beq     am1
        cmpa    #'H'
        bne     am2
        ldb     #4                      ; hex: four
am1     jsr     GETNCH
am2     pshs    b
        ldx     #0                      ; (A is the digit)
        pshs    x
am3     suba    #'0'                    ; the digit's value, or done
        blo     am9
        cmpa    #9
        bls     am4
        ldb     2,s
        cmpb    #4
        bne     am9
        suba    #'A'-'0'-10
        cmpa    #10
        blo     am9
        cmpa    #15
        bhi     am9
am4     cmpa    #7
        bls     am5
        ldb     2,s
        cmpb    #4
        bne     am9                     ; 8 and 9 are not octal
am5     ldb     2,s
am6     lsl     1,s
        rol     ,s
        lbcs    OVERR
        decb
        bne     am6
        ora     1,s
        sta     1,s
        jsr     GETNCH
        bra     am3
am9     puls    d
        leas    1,s
        lbra    GIVUBF

; --- not written yet -----------------------------------------------------------
DLOAD   lbra    SNERR
RENUM   lbra    SNERR
