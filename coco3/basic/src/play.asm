; ---------------------------------------------------------------------------
; play.asm -- PLAY and DRAW: the two little languages in a string
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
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
        lbeq    p_sr2
p_sr1     lda     ,-x
        pshs    a
        decb
        lbne    p_sr1
p_sr2     lbsr    STKCHK
        leau    -1,s
        stu     CHARAD
        jsr     ,y
p_sr3     lda     ,s+                     ; off the stack, through the NUL
        lbne    p_sr3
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
        lbne    p_sv1
        ldb     ,s+
        incb
        rts
p_sv1     cmpa    #'-'
        lbne    p_sv2
        ldb     ,s+
        decb
        rts
p_sv2     cmpa    #'='
        lbne    p_sv3
        jsr     GETNCH
        lbsr    PTRGET
        lbsr    CHKNUM
        lbsr    LDFPA0
        lbsr    BYTA0
        lbra    p_sv9                     ; (CHARAD on the ;)
p_sv3     ldb     #1
        lbcc    p_sv8                     ; no number
        lbsr    LINNUM
        ldd     BINVAL
        tsta
        lbne    FCERR
p_sv8     lbsr    BACKUP                  ; the next character is not ours
p_sv9     leas    1,s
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
        lbeq    p_pys9
        ldx     #p_pnum
        lbcs    p_psgo1
        cmpa    #';'
        lbeq    PLAYS
        cmpa    #'A'
        lblo    p_psn
        ldx     #p_pletr
        cmpa    #'G'
        lbls    p_psgo1
        ldx     #PLYCMD
p_psc     cmpa    ,x
        lbeq    p_psgo
        leax    3,x
        tst     ,x
        lbne    p_psc
p_psn     lbra    FCERR
p_psgo    ldx     1,x
p_psgo1   jsr     ,x
        lbra    PLAYS
p_pys9     rts
PLYCMD  fcb     'O'
        fdb     p_pO
        fcb     'V'
        fdb     p_pV
        fcb     'L'
        fdb     p_pL
        fcb     'T'
        fdb     p_pT
        fcb     'P'
        fdb     p_pP
        fcb     'N'
        fdb     p_pN
        fcb     'X'
        fdb     p_pX
        fcb     0
p_pO      lda     OCTAVE
        inca
        lbsr    SVAL
        decb
        cmpb    #4
        lbhi    p_psn
        stb     OCTAVE
        rts
p_pV      lda     VOLHI                   ; the volume now
        suba    #$7E
        lsra
        lsra
        lbsr    SVAL
        cmpb    #31
        lbhi    p_psn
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
p_pL      lda     NOTELN
        lbsr    SVAL
        tstb
        lbeq    p_psn
        stb     NOTELN
        clr     DOTVAL
p_plyd1     jsr     GETNCH                  ; dotted
        cmpa    #'.'
        lbne    BACKUP
        inc     DOTVAL
        lbra    p_plyd1
p_pT      lda     TEMPO
        lbsr    SVAL
        tstb
        lbeq    p_psn
        stb     TEMPO
        rts
p_pP      lbsr    SVAL                    ; a rest of length B
        tstb
        lbeq    p_psn
        clr     ,-s
        lbra    p_pnot1
p_pN      lbsr    SVAL
        lbra    p_pnot0
p_pX      ldy     #PLAYS
        lbra    SUBSTR
p_pnum    lbsr    BACKUP                  ; a note by number
        lda     #1
        lbsr    SVAL
        lbra    p_pnot0
p_pletr   suba    #'A'                    ; a note by letter, perhaps # + or -
        ldx     #NOTLTR
        ldb     a,x
        pshs    b
        jsr     GETNCH
        cmpa    #'#'
        lbeq    p_pls1
        cmpa    #'+'
        lbne    p_pls2
p_pls1    inc     ,s
        lbra    p_pls3
p_pls2    cmpa    #'-'
        lbne    p_pls4
        dec     ,s
p_pls3    lbra    p_pls5
p_pls4    lbsr    BACKUP
p_pls5    puls    b
p_pnot0   cmpb    #12
        lbhi    p_psn
        pshs    b
        ldb     NOTELN
; pnot1: note (,s: 0 for a rest) for length B
p_pnot1   lda     TEMPO                   ; fields = 256 (384 dotted) / (T x L)
        mul
        pshs    d
        ldd     #256
        tst     DOTVAL
        lbeq    p_pd1
        ldd     #384
p_pd1     ldx     #0
p_pd2     subd    ,s
        lbcs    p_pd3
        leax    1,x
        lbra    p_pd2
p_pd3     leas    2,s
        leax    ,x
        lbne    p_pd4
        leax    1,x                     ; at least one
p_pd4     stx     PLYTMR
        puls    b
        tstb
        lbeq    p_prest
        decb                            ; the half cycle, from octave 1's
        aslb
        ldx     #NOTTAB
        ldd     b,x
        ldx     OCTAVE-1                ; (OCTAVE in the low byte)
        pshs    x
p_pd5     dec     1,s
        lbmi    p_pd6
        lsra
        rorb
        lbra    p_pd5
p_pd6     leas    2,s
        subd    #15                     ; less the loop's own time, in 8s
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        tfr     d,y
p_pn2     lda     VOLHI
        sta     PIA1A
        tfr     y,x
p_pn3     leax    -1,x
        lbne    p_pn3
        lda     VOLLOW
        sta     PIA1A
        tfr     y,x
p_pn4     leax    -1,x
        lbne    p_pn4
        ldx     PLYTMR
        lbne    p_pn2
        rts
p_prest   ldx     PLYTMR
        lbne    p_prest
        rts
NOTLTR  fcb     10,12,1,3,5,6,8         ; A B C D E F G
NOTTAB  fdb     3420,3229,3047,2876,2715,2562,2419,2283,2155,2034,1920,1812
