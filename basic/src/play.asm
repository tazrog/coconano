; ---------------------------------------------------------------------------
; play.asm -- PLAY and DRAW: the two little languages in a string
; ---------------------------------------------------------------------------
OCTAVE  equ     $DE                     ; 0-4 for octaves 1-5
VOLHI   equ     $DF                     ; the DAC's high and low for the volume
VOLLOW  equ     $E0
NOTELN  equ     $E1
TEMPO   equ     $E2
PLYTMR  equ     $E3                     ; fields left of the note (the IRQ counts)
DOTVAL  equ     $E5                     ; the length is dotted

; --- running a command string ---------------------------------------------------
; STRRUN: the string result through the interpreter at Y, which reads it
; with GETNCH as if it were program text.  It runs from a copy on the stack
; with a NUL after it -- string space can move under a running substring,
; and a NUL put in place would land on the next string.
STRRUN  lbsr    FRESTR                  ; X the text, B its length
        ldu     CHARAD
        pshs    u
        clr     ,-s                     ; the NUL
        abx
        tstb
        lbeq    sr2
sr1     lda     ,-x
        pshs    a
        decb
        lbne    sr1
sr2     lbsr    STKCHK
        leau    -1,s
        stu     CHARAD
        jsr     ,y
sr3     lda     ,s+                     ; off the stack, through the NUL
        lbne    sr3
        puls    u
        stu     CHARAD
        rts
; SUBSTR: "Xname;" -- the string variable's text, through Y
SUBSTR  pshs    y
        jsr     GETNCH
        lbsr    PTRGET
        lbsr    CHKSTR
        stx     FPA0+2
        puls    y
        pshs    y
        lbsr    STRRUN
        puls    y,pc
; SVAL: the number after a command letter: digits, "=variable;", or + / -
; for one more or less than A.  B the value, ?FC past 255; 1 if none.
SVAL    pshs    a
        jsr     GETNCH
        cmpa    #'+'
        lbne    sv1
        ldb     ,s+
        incb
        rts
sv1     cmpa    #'-'
        lbne    sv2
        ldb     ,s+
        decb
        rts
sv2     cmpa    #'='
        lbne    sv3
        jsr     GETNCH
        lbsr    PTRGET
        lbsr    CHKNUM
        lbsr    LDFPA0
        lbsr    BYTA0
        lbra    sv9                     ; (CHARAD on the ;)
sv3     ldb     #1
        lbcc    sv8                     ; no number
        lbsr    LINNUM
        ldd     BINVAL
        tsta
        lbne    FCERR
sv8     lbsr    BACKUP                  ; the next character is not ours
sv9     leas    1,s
        rts
; BACKUP: CHARAD back a character
BACKUP  ldu     CHARAD
        leau    -1,u
        stu     CHARAD
        rts

; --- PLAY string ------------------------------------------------------------------
PLAY    lbsr    FRMSTR
        lbsr    SNDON
        ldy     #PLAYS
        lbsr    STRRUN
        lda     #$7E
        sta     PIA1A
        lbra    SNDOFF

PLAYS   jsr     GETNCH
        lbeq    pys9
        ldx     #pnum
        lbcs    psgo1
        cmpa    #';'
        lbeq    PLAYS
        cmpa    #'A'
        lblo    psn
        ldx     #pletr
        cmpa    #'G'
        lbls    psgo1
        ldx     #PLYCMD
psc     cmpa    ,x
        lbeq    psgo
        leax    3,x
        tst     ,x
        lbne    psc
psn     lbra    FCERR
psgo    ldx     1,x
psgo1   jsr     ,x
        lbra    PLAYS
pys9     rts
PLYCMD  fcb     'O'
        fdb     pO
        fcb     'V'
        fdb     pV
        fcb     'L'
        fdb     pL
        fcb     'T'
        fdb     pT
        fcb     'P'
        fdb     pP
        fcb     'N'
        fdb     pN
        fcb     'X'
        fdb     pX
        fcb     0
pO      lda     OCTAVE
        inca
        lbsr    SVAL
        decb
        cmpb    #4
        lbhi    psn
        stb     OCTAVE
        rts
pV      lda     VOLHI                   ; the volume now
        suba    #$7E
        lsra
        lsra
        lbsr    SVAL
        cmpb    #31
        lbhi    psn
        lda     #4
        mul
        pshs    b
        lda     #$7E
        adda    ,s
        sta     VOLHI
        lda     #$7E
        suba    ,s+
        sta     VOLLOW
        rts
pL      lda     NOTELN
        lbsr    SVAL
        tstb
        lbeq    psn
        stb     NOTELN
        clr     DOTVAL
plyd1     jsr     GETNCH                  ; dotted
        cmpa    #'.'
        lbne    BACKUP
        inc     DOTVAL
        lbra    plyd1
pT      lda     TEMPO
        lbsr    SVAL
        tstb
        lbeq    psn
        stb     TEMPO
        rts
pP      lbsr    SVAL                    ; a rest of length B
        tstb
        lbeq    psn
        clr     ,-s
        lbra    pnot1
pN      lbsr    SVAL
        lbra    pnot0
pX      ldy     #PLAYS
        lbra    SUBSTR
pnum    lbsr    BACKUP                  ; a note by number
        lda     #1
        lbsr    SVAL
        lbra    pnot0
pletr   suba    #'A'                    ; a note by letter, perhaps # + or -
        ldx     #NOTLTR
        ldb     a,x
        pshs    b
        jsr     GETNCH
        cmpa    #'#'
        lbeq    pls1
        cmpa    #'+'
        lbne    pls2
pls1    inc     ,s
        lbra    pls3
pls2    cmpa    #'-'
        lbne    pls4
        dec     ,s
pls3    lbra    pls5
pls4    lbsr    BACKUP
pls5    puls    b
pnot0   cmpb    #12
        lbhi    psn
        pshs    b
        ldb     NOTELN
; pnot1: note (,s: 0 for a rest) for length B
pnot1   lda     TEMPO                   ; fields = 256 (384 dotted) / (T x L)
        mul
        pshs    d
        ldd     #256
        tst     DOTVAL
        lbeq    pd1
        ldd     #384
pd1     ldx     #0
pd2     subd    ,s
        lbcs    pd3
        leax    1,x
        lbra    pd2
pd3     leas    2,s
        cmpx    #0
        lbne    pd4
        leax    1,x                     ; at least one
pd4     stx     PLYTMR
        puls    b
        tstb
        lbeq    prest
        decb                            ; the half cycle, from octave 1's
        aslb
        ldx     #NOTTAB
        ldd     b,x
        ldx     OCTAVE-1                ; (OCTAVE in the low byte)
        pshs    x
pd5     dec     1,s
        lbmi    pd6
        lsra
        rorb
        lbra    pd5
pd6     leas    2,s
        subd    #15                     ; less the loop's own time, in 8s
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        tfr     d,y
pn2     lda     VOLHI
        sta     PIA1A
        tfr     y,x
pn3     leax    -1,x
        lbne    pn3
        lda     VOLLOW
        sta     PIA1A
        tfr     y,x
pn4     leax    -1,x
        lbne    pn4
        ldx     PLYTMR
        lbne    pn2
        rts
prest   ldx     PLYTMR
        lbne    prest
        rts
NOTLTR  fcb     10,12,1,3,5,6,8         ; A B C D E F G
NOTTAB  fdb     3420,3229,3047,2876,2715,2562,2419,2283,2155,2034,1920,1812
