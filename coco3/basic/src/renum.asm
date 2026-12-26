; ---------------------------------------------------------------------------
; renum.asm -- RENUM [new][,[from][,step]]
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; As Extended BASIC does it: the lines from "from" (the first) on are
; numbered from "new" (10) in steps of "step" (10), and every line number
; after GO TO, GO SUB, THEN and ELSE -- and the rest of an ON ... GO TO
; list -- that names one of them is changed to match.  RUN's is not.  A
; number naming no line is left as it is, and said: UL 999 IN 2001 (the line
; it is in, by its new number).  Numbers that would come out of order, or
; past 63999, are ?FC and change nothing.
RN.NEW  equ     $0CA4                   ; the new first number (2)
RN.OLD  equ     $0CA6                   ; the first line renumbered (2)
RN.STP  equ     $0CA8                   ; the step (2)
RN.LIN  equ     $0CAA                   ; the line being looked through (2)
RN.BUF  equ     $0CAC                   ; a number's digits (6)
RN.BEG  equ     $0CB2                   ; where the old digits start (2)
RN.END  equ     $0CB4                   ; ... and end (2)
RN.CNT  equ     $0CB6                   ; how many new ones

RENUM   ldd     #10
        std     RN.NEW
        std     RN.STP
        clra
        clrb
        std     RN.OLD
        jsr     GETCCH                  ; new
        lbeq    rn3
        cmpa    #','
        lbeq    rn1
        jsr     LINNUM
        ldd     BINVAL
        std     RN.NEW
rn1     jsr     GETCCH                  ; ,from
        cmpa    #','
        lbne    rn3
        jsr     GETNCH
        cmpa    #','
        lbeq    rn2
        jsr     LINNUM
        ldd     BINVAL
        std     RN.OLD
rn2     jsr     GETCCH                  ; ,step
        cmpa    #','
        lbne    rn3
        jsr     GETNCH
        jsr     LINNUM
        ldd     BINVAL
        lbeq    FCERR
        std     RN.STP
rn3     ; the numbers must fit: after the line before the first renumbered,
        ; and the last no higher than 63999
        ldx     TXTTAB
        ldd     #0
        pshs    d                       ; the number before it
rn4     ldd     ,x                      ; (the end: nothing to renumber)
        lbeq    rn6
        ldd     2,x
        cmpd    RN.OLD
        lbhs    rn5
        std     ,s
        ldx     ,x
        lbra    rn4
rn5     ldd     RN.NEW                  ; the first new one: past the one
        cmpd    ,s                      ; before (if there is one before)
        lbhi    rn5a
        ldd     ,s
        lbne    FCERR
rn5a    pshs    x                       ; the last new one: count them
        ldd     RN.NEW
rn5b    ldx     ,x
        tst     ,x
        lbne    rn5c
        tst     1,x
        lbeq    rn5d
rn5c    addd    RN.STP
        lbcs    FCERR
        lbra    rn5b
rn5d    cmpd    #63999
        lbhi    FCERR
        puls    x
rn6     leas    2,s
        ; the references, while the lines still have their old numbers
        ldx     TXTTAB
rn7     ldd     ,x
        lbeq    rn20
        ldd     2,x
        std     RN.LIN
        leax    4,x
rn8     lda     ,x+                     ; through the line
        lbeq    rn7
        cmpa    #'"'
        lbeq    rn9
        cmpa    #TOKREM
        lbeq    rn10
        cmpa    #TOKTCK
        lbeq    rn10
        cmpa    #TOKDAT
        lbeq    rn11
        cmpa    #$FF                    ; a function: two bytes
        lbne    rn8a
        leax    1,x
        lbra    rn8
rn8a    cmpa    #TOKGO
        lbne    rn8b
rn8e    lda     ,x                      ; GO TO, GO SUB (spaces between)
        cmpa    #' '
        lbne    rn8f
        leax    1,x
        lbra    rn8e
rn8f
        cmpa    #TOKTO
        lbeq    rn8c
        cmpa    #TOKSUB
        lbne    rn8
rn8c    leax    1,x
        lbsr    rnlist                  ; a number, and a list after it
        lbra    rn8
rn8b    cmpa    #TOKTHN
        lbeq    rn8d
        cmpa    #TOKELS
        lbne    rn8
rn8d    lbsr    rnone                   ; THEN 100, ELSE 100
        lbra    rn8
rn9     lda     ,x+                     ; a string
        lbeq    rn7a
        cmpa    #'"'
        lbne    rn9
        lbra    rn8
rn10    lda     ,x+                     ; REM: the rest of the line
        lbne    rn10
rn7a    lbra    rn7
rn11    lda     ,x                      ; DATA: to the colon (strings kept)
        lbeq    rn8
        cmpa    #':'
        lbeq    rn8
        leax    1,x
        cmpa    #'"'
        lbne    rn11
rn11a   lda     ,x+
        lbeq    rn7a
        cmpa    #'"'
        lbne    rn11a
        lbra    rn11
rn20    ; and now the lines themselves
        ldx     TXTTAB
        ldd     RN.NEW
        pshs    d
rn21    ldd     ,x
        lbeq    rn22
        ldd     2,x
        cmpd    RN.OLD
        lblo    rn21a
        ldd     ,s
        std     2,x
        addd    RN.STP
        std     ,s
rn21a   lbsr    rnskip
        lbra    rn21
rn22    leas    2,s
        jsr     RELINK
        jsr     CLRVAR
        jmp     OKLOOP

; rnlist: X after GO TO / GO SUB: a number, then (an ON's) ", number" ...
rnlist  lbsr    rnone
        lda     ,x
        cmpa    #','
        lbne    rnl9
        leax    1,x
        lbra    rnlist
rnl9    rts
; rnone: a line number at X (spaces before it passed), if there is one,
; changed to its line's new number; X past it
rnone   lda     ,x                      ; spaces
        cmpa    #' '
        lbne    rno1
        leax    1,x
        lbra    rnone
rno1    cmpa    #'0'
        lblo    rno9
        cmpa    #'9'
        lbhi    rno9
        stx     RN.BEG                  ; where the digits start
        ldd     #0                      ; the number, in BINVAL
        std     BINVAL
rno2    lda     ,x
        suba    #'0'
        lblo    rno3
        cmpa    #9
        lbhi    rno3
        leax    1,x
        pshs    a
        ldd     BINVAL                  ; x 10 + the digit
        aslb
        rola
        pshs    d
        aslb
        rola
        aslb
        rola
        addd    ,s++
        addb    ,s+
        adca    #0
        std     BINVAL
        lbra    rno2
rno3    stx     RN.END                  ; where they end
        ldd     BINVAL
        cmpd    RN.OLD                  ; renumbered at all?
        lblo    rno9
        lbsr    rnnew                   ; its new number: D, C clear
        lbcs    rnul
        pshs    x                       ; its digits
        jsr     GIVUBF
        jsr     FOUT
        leax    1,x                     ; (past the sign's space)
        tfr     x,u
        ldx     #RN.BUF
rno4    lda     ,u+
        sta     ,x+
        lbne    rno4
        leax    -1-RN.BUF,x             ; their count
        tfr     x,d
        stb     RN.CNT
        puls    x
        lbsr    rnput                   ; in place of the old ones
        ldx     RN.BEG
        ldb     RN.CNT
        abx
        rts
rno9    rts
rnul    pshs    x                       ; UL 999 IN 2001
        ldx     #rnulm
        jsr     STROUT
        ldd     BINVAL
        jsr     PRTUNS
        ldx     #INMSG
        jsr     STROUT
        ldd     RN.LIN                  ; its line's new number
        std     BINVAL
        lbsr    rnnew
        lbcc    rnul1
        ldd     RN.LIN
rnul1   jsr     PRTUNS
        jsr     PRCR
        puls    x,pc
rnulm   fcc     "UL "
        fcb     0
; rnnew: the new number of line BINVAL in D; C set if there is no such line
; (or it is before the ones renumbered: its own number)
rnnew   pshs    x
        ldx     TXTTAB
        ldd     RN.NEW
        pshs    d
rnn1    ldd     ,x
        lbeq    rnn8
        ldd     2,x
        cmpd    BINVAL
        lbeq    rnn3
        cmpd    RN.OLD
        lblo    rnn2
        ldd     ,s
        addd    RN.STP
        std     ,s
rnn2    lbsr    rnskip
        lbra    rnn1
rnn3    cmpd    RN.OLD                  ; found
        lbhs    rnn4
        std     ,s                      ; (before them: the same)
rnn4    puls    d
        andcc   #$FE
        puls    x,pc
rnn8    puls    d
        orcc    #1
        puls    x,pc
; rnskip: X from a line's start to the next's, by its text (the links are
; out of date while references change length)
rnskip  leax    4,x
rnsk1   tst     ,x+
        lbne    rnsk1
        rts
; rnput: the digits at RN.BUF (RN.CNT of them) in place of RN.BEG..RN.END: the
; program moves up or down by the difference
rnput   ldd     RN.END                     ; the old length
        subd    RN.BEG
        pshs    d
        ldb     RN.CNT
        clra
        subd    ,s++                    ; new - old
        lbeq    rnp3
        pshs    d
        addd    VARTAB                  ; room for it?
        jsr     ROOM
        puls    d
        tsta
        lbmi    rnp2
        ; longer: from the top down
        pshs    d
        ldu     VARTAB
        ldx     VARTAB
        leax    d,x
rnp1    lda     ,-u
        sta     ,-x
        cmpu    RN.END
        lbhi    rnp1
        puls    d
        lbra    rnp2b
rnp2    ldu     RN.END                     ; shorter: from the bottom up
        ldx     RN.END
        leax    d,x
rnp2a   lda     ,u+
        sta     ,x+
        cmpu    VARTAB
        lblo    rnp2a
rnp2b   addd    VARTAB
        std     VARTAB
rnp3    ldx     RN.BEG                     ; the new digits
        ldu     #RN.BUF
        ldb     RN.CNT
rnp4    lda     ,u+
        sta     ,x+
        decb
        lbne    rnp4
        rts
