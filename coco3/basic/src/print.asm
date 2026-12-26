; ---------------------------------------------------------------------------
; print.asm -- PRINT and LIST
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; PRTPRM: the current device's print parameters into DEVCFW (comma field
; width), DEVLCF (the last column a comma field may start at), DEVPOS (the
; column now) and DEVWID (the line width).  A disk BASIC sets its own files'
; through the hook.
PRTPRM  jsr     RVEC2                   ; hook
        pshs    d
        ldb     DEVNUM
        cmpb    #-2
        lbeq    pp2
        ; the screen (and the cassette, which never moves the column)
        lbsr    SCOLS                   ; fields of 16, the last at the width
        subb    #16                     ; less 16
        lda     #16
        std     DEVCFW
        lbsr    SCOLN
        tst     DEVNUM
        lbeq    pp1
        clrb
pp1     tfr     b,a
        lbsr    SCOLS
        std     DEVPOS                  ; DEVPOS, DEVWID
        puls    d,pc
pp2     ldd     LPTCFW                  ; the printer
        std     DEVCFW
        lda     LPTPOS
        ldb     LPTWID
        std     DEVPOS
        puls    d,pc

; --- PRINT [#dev,] [@pos,] items ------------------------------------------
PRINT   jsr     RVEC9                   ; hook (PRINT USING)
        jsr     GETCCH
        cmpa    #'#'
        lbne    prt1
        lbsr    DEVSEL                  ; #n, then a comma
prt1    lbsr    PRTPRM
        jsr     GETCCH
        cmpa    #'@'
        lbne    prt3
        ; PRINT @n: the cursor to screen position n
        lbsr    NXTNUM
        lbsr    UINTA0
        pshs    d
        lbsr    SCELLS                  ; on the screen?
        cmpd    ,s
        puls    d
        lbls    FCERR
        lbsr    SETIDX
        jsr     GETCCH
        lbeq    prtcr
        lda     #','
        lbsr    SYNCHR
        lbsr    PRTPRM
prt3    jsr     GETCCH
        lbeq    prtcr                   ; the end: a newline
        cmpa    #TOKUSG
        lbeq    USING
prt4    cmpa    #TOKTAB
        lbeq    prttab
        cmpa    #','
        lbeq    prtcom
        cmpa    #';'
        lbeq    prtsem
        ; an expression
        lbsr    FRMEVL
        tst     VALTYP
        lbne    prtstr
        lbsr    FOUT
        lbsr    STROUT
        lda     #' '
        ldb     DEVNUM
        incb
        beq     prtcas                  ; the cassette: a CR, not a space
        jsr     CHROUT
        lbra    prt3b
prtstr  lbsr    FRESTR
        lbsr    STRPRT
        ldb     DEVNUM
        incb
        lbne    prt3b
; On the cassette every item ends with a CR, so INPUT # reads each one
; back; commas and TAB write nothing, and no second CR ends the line.
prtcas  lbsr    PRCR
prt3b   jsr     GETCCH
        lbne    prt4
        ldb     DEVNUM
        incb
        lbeq    prt9
prtcr   lbsr    PRCR
prt9    clr     DEVNUM                  ; PRINT #-2 etc. last one statement
        rts
prtsem  jsr     GETNCH
        lbeq    prt9                    ; a trailing ; : no newline
        lbra    prt4
prtcom  ldb     DEVNUM
        incb
        lbeq    pc3
        lbsr    PRTPRM
        ldb     DEVPOS
        cmpb    DEVLCF
        lblo    pc1
        lbsr    PRCR ; past the last field: a new line
        lbra    pc3
pc1     ; spaces to the next multiple of the field width
        subb    DEVCFW
        lbcc    pc1
        negb
pc2     lda     #' '
        jsr     CHROUT
        decb
        lbne    pc2
pc3     jsr     GETNCH
        lbeq    prt9                    ; a trailing , : no newline
        lbra    prt4
prttab  ; TAB(n): spaces to column n, if not already past it
        lbsr    NXTNUM
        lbsr    BYTA0
        pshs    b
        lbsr    CKRPAR
        lbsr    PRTPRM
        puls    b
        lda     DEVNUM
        inca
        lbeq    prt3b
        subb    DEVPOS
        lbls    prt3b
pt1     lda     #' '
        jsr     CHROUT
        decb
        lbne    pt1
        lbra    prt3b

; STRPRT: B characters from X
STRPRT  tstb
        lbeq    sp9
sp1     lda     ,x+
        jsr     CHROUT
        decb
        lbne    sp1
sp9     rts

; DEVSEL: #n, then a comma; the device for this statement.  -1 cassette,
; -2 printer, 0 the screen; others (disk files) only through the hook.
DEVSEL  lbsr    NXTNUM
        lbsr    INTA0
        jsr     RVEC1                   ; hook: a disk BASIC's file numbers
        cmpd    #-2
        lblt    FCERR
        cmpd    #0
        lbgt    FCERR
        stb     DEVNUM
        jsr     GETCCH
        lbeq    dvs9
        lda     #','
        lbra    SYNCHR
dvs9    rts

; --- LIST [from][-[to]] ------------------------------------------------------
LLIST   lda     #-2
        sta     DEVNUM
LIST    lbsr    LRANGE
        pshs    d
        lbsr    lsgo
        clr     DEVNUM
        puls    d,pc
; LRANGE: [from][-[to]]: BINVAL from (0), D to ($FFFF)
LRANGE  ldd     #$FFFF
        pshs    d
        clra
        clrb
        std     BINVAL
        jsr     GETCCH
        lbeq    lr9
        lbcc    lr1
        lbsr    LINNUM
        ldd     BINVAL
        std     ,s
        jsr     GETCCH
        lbeq    lr9
lr1     cmpa    #TOKMIN
        lbne    SNERR
        ldd     #$FFFF
        std     ,s
        jsr     GETNCH
        lbeq    lr9
        ldd     BINVAL
        pshs    d
        lbsr    LINNUM
        ldd     BINVAL
        std     2,s
        puls    d
        std     BINVAL
lr9     puls    d,pc
; LISTAL: every line from BINVAL on, to the current device
LISTAL  ldd     #$FFFF
        pshs    d
        lbsr    lsgo
        puls    d,pc
lsgo    lbsr    FNDLIN
ls4     ldd     ,x
        lbeq    lsend
        ldd     2,x
        cmpd    2,s                     ; the last line (under our return)
        lbhi    lsend
        pshs    x
        lbsr    BRKCHK
        ldx     ,s
        ldd     2,x
        lbsr    PRTUNS
        lda     #' '
        jsr     CHROUT
        ldx     ,s
        leax    4,x
        lbsr    UNCRLN
        lbsr    PRCR
        puls    x
        ldx     ,x
        lbra    ls4
lsend   rts

; UNCRLN: print the tokenized text at X up to its NUL
UNCRLN  jsr     RVEC24                  ; hook
        clr     V4C                     ; inside quotes
ul1     lda     ,x+
        lbeq    ul9
        cmpa    #'"'
        lbne    ul2
        com     V4C
ul2     tst     V4C
        lbne    ulchr
        cmpa    #':'                    ; ELSE and ' are stored after a colon
        lbne    ul3
        ldb     ,x
        cmpb    #TOKELS
        lbeq    ul1
        cmpb    #TOKTCK
        lbeq    ul1
ul3     tsta
        lbpl    ulchr
        cmpa    #$FF
        lbeq    ulfn
        lbsr    TOKSTM                  ; the statement keyword
        lbra    ulkey
ulfn    lda     ,x+
        lbsr    TOKFUN
ulkey   ; print the keyword at Y, its last letter with bit 7 set
uk1     lda     ,y+
        pshs    a
        anda    #$7F
        lbsr    ulput
        puls    a
        tsta
        lbpl    uk1
        lbra    ul1
ulchr   lbsr    ulput
        lbra    ul1
ul9     rts
; ulput: A out -- or for EDIT, into the line at U
ulput   tst     EDFLG
        lbeq    CHROUT
        sta     ,u+
        rts

; TOKSTM / TOKFUN: Y = the keyword for statement token A / function A
TOKSTM  pshs    a,b,x
        ldx     #COMVEC
        ldb     #$80
        cmpa    #TOKSUP                 ; the CoCo 3's: at their own numbers
        lblo    ts1
        ldx     #SUPSTB
        ldb     #TOKSUP
ts1     addb    ,x
        pshs    b
        cmpa    ,s+
        lblo    ts2                     ; in this stub
        leax    10,x
        cmpx    #COMVE3+10
        lblo    ts1
        ldy     #QMARK                  ; an unknown token
        puls    a,b,x,pc
ts2     subb    ,x                      ; the stub's first token
        pshs    b
        suba    ,s+                     ; the index in its table
        ldy     1,x
        lbra    tokidx
TOKFUN  pshs    a,b,x
        ldx     #COMVEC
        ldb     #$80
        cmpa    #FNSUP
        lblo    tf1
        ldx     #SUPSTB
        ldb     #FNSUP
tf1     addb    5,x
        pshs    b
        cmpa    ,s+
        lblo    tf2
        leax    10,x
        cmpx    #COMVE3+10
        lblo    tf1
        ldy     #QMARK
        puls    a,b,x,pc
tf2     subb    5,x
        pshs    b
        suba    ,s+
        ldy     6,x
tokidx  tsta                            ; skip A keywords
        lbeq    ti9
ti1     ldb     ,y+
        lbpl    ti1
        deca
        lbne    ti1
ti9     puls    a,b,x,pc
QMARK   fcb     '?'+$80
