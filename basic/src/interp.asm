; ---------------------------------------------------------------------------
; interp.asm -- tokens, program lines, and the statement loop
; ---------------------------------------------------------------------------

; --- CRUNCH: tokenize LINBUF in place ---------------------------------------
; Keywords are found through the command table stubs at $0120, so a disk
; BASIC's keywords tokenize the same way as this BASIC's own.  Statements
; are single bytes $80 up, numbered across the stubs in order; functions are
; $FF then $80 up, numbered the same way.  Nothing inside quotes is touched,
; and nothing after DATA (to the colon), REM or ' (to the end of the line).
; On entry CHARAD points at the text; on exit the tokenized line is
; at LINBUF, NUL terminated, and D holds its length including the NUL.
CRUNCH  jsr     RVEC23                  ; hook
        ldx     CHARAD                  ; read pointer
        ldu     #LINBUF                 ; write pointer, never ahead of X
        clr     V43                     ; mode: 0 normal, 1 DATA, 2 REM
cr1     lda     ,x
        lbeq    crend
        tst     V43
        lbmi    crcopy                  ; inside REM: copy to the end
        cmpa    #'"'
        lbne    cr2
        ; a string: copy through the closing quote
crq     sta     ,u+
        leax    1,x
        lda     ,x
        lbeq    crend
        cmpa    #'"'
        lbne    crq
        lbra    crcopy
cr2     cmpa    #':'
        lbne    cr2a
        clr     V43                     ; a colon ends DATA
        lbra    crcopy
cr2a    tst     V43
        lbne    crcopy                  ; DATA: copy
        cmpa    #'?'                    ; ? is PRINT
        lbne    cr3
        lda     #TOKPRT
        lbra    crtok
cr3     cmpa    #$27                    ; ' is :REM, stored as : and $83
        lbne    cr4
        ldd     #$3A83
        std     ,u++
        leax    1,x
        lda     #$FF
        sta     V43
        lbra    cr1
cr4     cmpa    #'0'                    ; digits and spaces start no keyword
        lblo    cr5
        cmpa    #'9'
        lbls    crcopy
cr5     cmpa    #' '
        lbeq    crcopy
        pshs    x
        lbsr    crfind
        lbcc    crrej                   ; not a keyword
        lbsr    kwword                  ; one that must be a word of its own?
        lbcs    crrej
        leas    2,s
        ; A = token, B nonzero if a function; X past the keyword
        tstb
        lbeq    crtok1
        ldb     #$FF
        stb     ,u+
        sta     ,u+
        lbra    cr1
crtok1  cmpa    #TOKELS                 ; ELSE is stored after a colon, unless
        lbne    crt1                    ; it starts the line (a block's ELSE)
        cmpu    #LINBUF
        lbeq    crt1
        ldb     #':'
        stb     ,u+
crt1    sta     ,u+
        cmpa    #TOKDAT
        lbne    crt2
        lda     #1
        sta     V43
crt2    cmpa    #TOKREM
        lbne    cr1
        lda     #$FF
        sta     V43
        lbra    cr1
crrej   puls    x                       ; as plain text after all
        lbra    crcopy
crtok   sta     ,u+
        leax    1,x
        lbra    cr1
crcopy  lda     ,x+
        cmpa    #'a'                    ; lower case outside strings: upper
        lblo    crc1
        cmpa    #'z'
        lbhi    crc1
        tst     V43
        lbne    crc1
        suba    #$20
crc1    sta     ,u+
        lbra    cr1
crend   clr     ,u+
        clr     ,u+                     ; two more NULs: an end-of-program
        clr     ,u
        tfr     u,d
        subd    #LINBUF-1
        rts

; crfind: is there a keyword at X?  Searches each stub's statement table and
; then its function table.  C set if found: A the token number, B nonzero
; for a function, X past the keyword.  Spaces inside a keyword are not
; allowed, as on the real machine.
crfind  pshs    x,y,u
        ldu     #COMVEC
        lda     #$80                    ; next statement token
        sta     V44
        sta     V45                     ; next function token
cf1     tst     ,u                      ; statements in this stub
        lbeq    cf3
        ldy     1,u
        ldb     ,u
        lda     V44
        lbsr    cfscan
        lbcs    cfgot0
        lda     V44
        adda    ,u
        sta     V44
cf3     tst     5,u                     ; functions in this stub
        lbeq    cf4
        ldy     6,u
        ldb     5,u
        lda     V45
        lbsr    cfscan
        lbcs    cfgot1
        lda     V45
        adda    5,u
        sta     V45
cf4     leau    10,u
        cmpu    #COMVE3+10
        lblo    cf1
        andcc   #$FE                    ; not found
        puls    x,y,u,pc
cfgot0  clrb
        lbra    cfgot
cfgot1  ldb     #1
cfgot   leas    2,s                     ; drop the old X
        orcc    #1
        puls    y,u,pc
; scan B keywords from Y, the first numbered A, against the text at 2,s+2
; (the caller's X).  C set and X past it if one matches.
cfscan  pshs    a,b
cfs1    ldx     4,s                     ; the text (the caller's X, under our A,B and PC)
cfs2    lda     ,y+
        lbmi    cfs4                    ; the keyword's last letter
        cmpa    ,x+
        lbeq    cfs2
        ; no: skip the rest of this keyword
cfs3    lda     ,y+
        lbpl    cfs3
        lbra    cfs5
cfs4    anda    #$7F
        cmpa    ,x+
        lbne    cfs5
        ; matched: A = token
        puls    a,b
        lbra    SECRTS
cfs5    inc     ,s                      ; next token number
        dec     1,s
        lbne    cfs1
        puls    a,b
        lbra    CLCRTS

; kwword: C set if the keyword found (A, B as crfind left them; X past it)
; may not be one here.  A keyword made of letters is a word of its own:
; no keyword starts inside a name (going back over digits, the output must
; not end in a letter), and none runs on into one (it must not be followed
; by a letter) -- so TOTAL, DONE, DOG and A1TO are names.  Digits may
; follow (GOTO10, STEP2).  Run-ons that are part of the language stay:
; REMark, FNname, GO TO / GO SUB, and an M after (CLOADM, LOADM).
kwword  pshs    a,b,y
        lda     [6,s]                   ; (CRUNCH's X: where the keyword began)
        lbsr    ISLET                   ; + - * / and the rest: anywhere
        bcc     kwok
        leay    ,u
kw0     cmpy    #LINBUF                 ; back over the digits before it
        beq     kw0a
        lda     ,-y
        cmpa    #'0'
        blo     kw0b
        cmpa    #'9'
        bls     kw0
kw0b    lbsr    ISLET
        bcs     kwno
kw0a    ldd     ,s
        tstb
        bne     kw3                     ; (a function)
        cmpa    #TOKREM
        beq     kwok
        cmpa    #TOKFN
        beq     kwok
        cmpa    #TOKGO
        bne     kw3
        lda     ,x
        anda    #$DF
        cmpa    #'T'
        beq     kwok
        cmpa    #'S'
        beq     kwok
kw3     lda     -1,x                    ; TAB( and MID$ end in no letter:
        lbsr    ISLET                   ; anything may follow them
        bcc     kwok
        lda     ,x                      ; what follows: a digit only after
        cmpa    #'0'                    ; a function or a keyword that takes
        blo     kw3b                    ; a number (GOTO10, STEP2, USR0)
        cmpa    #'9'
        bhi     kw3b
        ldd     ,s
        tstb
        bne     kwok
        ldy     #DIGOK
kw3a    cmpa    ,y+
        beq     kwok
        tst     ,y
        bne     kw3a
        bra     kwno
kw3b    anda    #$DF                    ; and never a letter
        lbsr    ISLET
        bcc     kwok
        cmpa    #'M'                    ; but an M on its own
        bne     kwno
        lda     1,x
        anda    #$DF
        lbsr    ISLET
        bcs     kwno
kwok    andcc   #$FE
        puls    a,b,y,pc
kwno    orcc    #1
        puls    a,b,y,pc
DIGOK   fcb     TOKTO,TOKSUB,TOKTHN,TOKELS,TOKSTE,TOKRUN,TOKLST,TOKLLS,TOKRET,TOKGO,0

; ISALN: C set if A is a letter (either case) or a digit
ISALN   cmpa    #'0'
        lblo    isa9
        cmpa    #'9'
        lbls    isa8
        anda    #$DF
        lbra    ISLET
isa8    orcc    #1                      ; (not the shared returns: they are
        rts                             ; in the other half, no shorter, and
isa9    andcc   #$FE                    ; this is on every name's every
        rts                             ; character)

; --- LINNUM: the line number at CHARAD into BINVAL --------------------------
; Stops at the first non-digit, CHARAD on it.  ?SN past 63999.
LINNUM  ldx     #0
        stx     BINVAL
        jsr     GETCCH
ln1     lbcc    ln9
        suba    #'0'
        pshs    a
        ldd     BINVAL
        cmpd    #6399
        lbhi    ln8
        lslb                            ; x 10
        rola
        std     BINVAL
        lslb
        rola
        lslb
        rola
        addd    BINVAL
        addb    ,s+
        adca    #0
        std     BINVAL
        jsr     GETNCH
        lbra    ln1
ln8     leas    1,s
        lbra    SNERR
ln9     rts

; --- the program ------------------------------------------------------------
; Lines are  link(2) number(2) text NUL , the link pointing at the next
; line; the program ends with a zero link.  The byte before TXTTAB is kept
; NUL, so "the line after the one ending here" also finds the first line.
;
; FNDLIN: find line BINVAL.  C set if found, X at it; else X at the first
; line after it (or at the end marker).
FNDLIN  ldx     TXTTAB
fl1     ldd     ,x                      ; the link
        lbeq    fl9
        ldd     2,x
        cmpd    BINVAL
        lbeq    fl8
        lbhi    fl9
        ldx     ,x
        lbra    fl1
fl8     lbra    SECRTS
fl9     lbra    CLCRTS

; INSLIN: replace, insert or delete line BINVAL with the tokenized text in
; LINBUF.  An empty text deletes it.
INSLIN  lbsr    FNDLIN
        lbcc    ins2
        ; delete the old one: everything after it moves down
        ldu     ,x                      ; the next line
ins1    lda     ,u+
        sta     ,x+
        cmpu    VARTAB
        lblo    ins1
        stx     VARTAB
        lbsr    RELINK
ins2    tst     LINBUF
        lbeq    ins9                    ; no text: that was a delete
        lbsr    FNDLIN                  ; where it goes
        stx     V46
        ; its length: link, number, text, NUL
        ldu     #LINBUF
ins3    tst     ,u+
        lbne    ins3
        tfr     u,d
        subd    #LINBUF-4
        std     V48
        addd    VARTAB
        pshs    d                       ; the new VARTAB
        addd    #64                     ; and room left for the stack
        cmpd    FRETOP
        lbhs    OMERR
        ; open the gap from the top down
        ldu     VARTAB
        ldy     ,s
ins4    lda     ,-u
        sta     ,-y
        cmpu    V46
        lbhi    ins4
        puls    d
        std     VARTAB
        ldx     V46
        stx     ,x                      ; any link but 0; RELINK sets it
        ldd     BINVAL
        std     2,x
        leax    4,x
        ldu     #LINBUF
ins5    lda     ,u+
        sta     ,x+
        lbne    ins5
        lbsr    RELINK
ins9    lbra    CLRVAR

; RELINK: every line's link, from the text.  A link of 0 ends the program,
; so any nonzero placeholder works for a line being inserted.
RELINK  ldx     TXTTAB
rl1     ldd     ,x
        lbeq    rl9
        leau    4,x
rl2     tst     ,u+
        lbne    rl2
        stu     ,x
        tfr     u,x
        lbra    rl1
rl9     rts

; NEWPGM: no program
NEWPGM  ldx     TXTTAB
        clr     -1,x                    ; the NUL before the first line
        clr     ,x+
        clr     ,x+
        stx     VARTAB
        ; and no variables
CLRVAR  clra                            ; extended memory: all free
        clrb
        std     FARTOP
        sta     FARTOP+2
        ldx     VARTAB
        stx     ARYTAB
        stx     ARYEND
        ldx     MEMSIZ
        stx     STRTAB
        ldx     #STRSTK
        stx     TEMPPT
        ldx     TXTTAB
        leax    -1,x
        stx     DATPTR                  ; RESTORE
        clr     OLDPTR                  ; nothing to CONT
        clr     OLDPTR+1
        rts

; --- running -----------------------------------------------------------------
; Statements are called with the character after their token in A (from
; GETNCH) and return to the loop with CHARAD on the character that ends
; them: a colon, or the line's NUL.  A frame a statement leaves on the stack
; (GOSUB, FOR) goes UNDER its return address.
RUNDIR  ldx     #$FFFF
        stx     CURLIN
        lbra    nl2

EXECLP  jsr     RVEC20                  ; hook
        lbsr    BRKCHK
        ldx     CHARAD
        lda     ,x+
        lbeq    nextln
        cmpa    #':'
        lbne    SNERR                   ; junk after a statement
        leax    -1,x
        stx     CHARAD
        clr     <FSTFLG
        lbra    NEWSTT
nextln  sts     BOTSTK                  ; what a STOP or END keeps
        cmpx    #LINBUF                 ; the end of a direct line?
        lblo    nl1
        cmpx    #LINBUF+LBUFMX+2
        lbls    OKKEEP
nl1     ldd     ,x++                    ; the next line's link
        lbeq    ENDPGM                  ; the end of the program
        ldd     ,x++
        std     CURLIN
        leax    -1,x
        stx     CHARAD
        tst     TRCFLG
        lbeq    nl2
        lbsr    TRACE
nl2     lda     #$FF                    ; a line's first statement
        sta     <FSTFLG
NEWSTT  sts     BOTSTK
        jsr     GETNCH
        lbsr    EXSTMT
        lbra    EXECLP

; EXSTMT: execute the statement whose first character is in A
EXSTMT  lbeq    exs9                    ; an empty statement
        tsta
        lbpl    LET                     ; not a token: an assignment
        cmpa    #$FF
        lbeq    FFSTMT                  ; TIMER=
        cmpa    #$80+NSTMTS
        lbhs    exs2
        ; our own: through the table, entered with the next character
        suba    #$80
        lsla
        ldx     #STMDSP
        ldx     a,x
        pshs    x
        jmp     GETNCH
exs2    jmp     [COMVE2+3]              ; the next stub's, A the token
exs9    rts

; BRKCHK: BREAK stops the program; SHIFT-@ pauses it until another key.
; The keyboard is looked at once a tick of TIMER (60 a second), not before
; every statement: a key is down far longer than that, and a scan costs
; more than a short statement does.
BRKCHK  jsr     RVEC11                  ; hook
        lda     TIMVAL+1
        cmpa    BRKTIM
        lbeq    brk9
        sta     BRKTIM
        jsr     [$A000]
        lbeq    brk9
        cmpa    #3
        lbeq    STOP
        cmpa    #$13                    ; SHIFT-@
        lbeq    brk1
        sta     IKEYIM                  ; kept for INKEY$
        rts
brk1    jsr     [$A000]
        lbeq    brk1
        cmpa    #3
        lbeq    STOP
brk9    rts

TRACE   lda     #'['
        jsr     CHROUT
        lbsr    PRTLIN
        lda     #']'
        jmp     CHROUT

; --- statements -----------------------------------------------------------
; END: back to OK.  STOP (and BREAK): the same, with BREAK IN, and CONT can
; carry on from there.
END     cmpa    #TOKIF                  ; END IF: nothing to do
        lbeq    ENDIF
        jsr     GETCCH
        lbne    brk9
        orcc    #1                      ; C set: END
        lbra    stp0
STOP    andcc   #$FE                    ; C clear: STOP / BREAK
stp0    pshs    cc
        lbsr    INDIR
        lbeq    stp1                    ; direct mode: nothing to CONT
        std     OLDTXT
        ldx     CHARAD
        stx     OLDPTR
stp1    puls    cc
        lbcs    ENDPGM
        lbsr    PRCR ; always a new line first
        ldx     #BRKMSG
        lbsr    STROUT
        lbsr    INDIR
        lbeq    stp9
        ldx     #INMSG
        lbsr    STROUT
        lbsr    PRTLIN
stp9    lbsr    PRCR
ENDPGM  lbra    OKKEEP
BRKMSG  fcc     "BREAK"
        fcb     0

; CONT: carry on after STOP or BREAK
CONT    lbne    brk9
        ldx     OLDPTR
        lbeq    CNERR
        stx     CHARAD
        ldx     OLDTXT
        stx     CURLIN
        rts

; REM and ': skip to the end of the line
REM     ldx     CHARAD
rem1    lda     ,x
        lbeq    rem9
        leax    1,x
        lbra    rem1
rem9    stx     CHARAD
        rts

; DATA: skip to the end of the statement (quoted strings may hold colons)
DATA    ldx     CHARAD
dat1    lda     ,x
        lbeq    rem9
        cmpa    #':'
        lbeq    rem9
        leax    1,x
        cmpa    #'"'
        lbne    dat1
dat2    lda     ,x
        lbeq    rem9
        leax    1,x
        cmpa    #'"'
        lbne    dat2
        lbra    dat1

; NEW
NEW     lbne    brk9
        lbsr    NEWPGM
        lbra    OKLOOP

; RUN [line]: clear the variables and the stack, and go
RUN     jsr     RVEC18                  ; hook
        lbsr    CLRVAR
        lds     FRETOP
        clr     ,-s                     ; the end of the frames
        jsr     GETCCH
        lbne    run1
        ldx     TXTTAB
        leax    -1,x                    ; the NUL before the first line
        stx     CHARAD
        lbra    EXECLP
run1    lbsr    GOTO1
        lbra    EXECLP

; GO TO / GO SUB: GO is the token, TO and SUB follow it
GO      cmpa    #TOKTO
        lbeq    goto0
        cmpa    #TOKSUB
        lbne    SNERR
        ; GOSUB: under our return address goes a frame -- the marker, the
        ; line, and the text pointer at the line number (RETURN skips the
        ; rest of the statement from there)
        jsr     GETNCH
GOSUB1  puls    u                       ; our return address
        ldd     CHARAD
        pshs    d
        ldd     CURLIN
        pshs    d
        lda     #TOKSUB
        pshs    a
        pshs    u
        lbsr    STKCHK
GOTO1   lbsr    LINNUM
        ; find it: forward from this line if it is later, else from the top
        ldd     BINVAL
        ldx     CHARAD
        cmpx    #LINBUF                 ; from a direct line: the top
        lbhs    gt1
        cmpd    CURLIN
        lbls    gt1
gt0     tst     ,x+                     ; the start of the next line
        lbne    gt0
        lbra    gt2
gt1     ldx     TXTTAB
gt2     ldd     ,x
        lbeq    ULERR
        ldd     2,x
        cmpd    BINVAL
        lbeq    gt3
        lbhi    ULERR
        ldx     ,x
        lbra    gt2
gt3     leax    -1,x                    ; the NUL before it: the loop moves on
        stx     CHARAD
        rts
goto0   jsr     GETNCH
        lbra    GOTO1

; RETURN: back to the newest GOSUB, dropping any FOR loops opened since
RETURN  lbne    brk9
        leax    2,s                     ; past our return address
ret1    lda     ,x
        cmpa    #TOKFOR
        lbne    ret2
        leax    FORSIZ,x
        lbra    ret1
ret2    cmpa    #TOKSUB
        lbne    RGERR                   ; ?RG: RETURN without GOSUB
        ldd     1,x
        std     CURLIN
        ldd     3,x
        std     CHARAD
        puls    d                       ; our return address
        leas    5,x                     ; the frame and anything above it
        pshs    d
        lbra    DATA                    ; skip the rest of the GOSUB statement

; STKCHK: room for the stack?  ?OM if it has come within 32 bytes of the
; arrays.
STKCHK  pshs    d
        tfr     s,d
        subd    #32
        cmpd    ARYEND
        puls    d
        lblo    OMERR
        rts

; CLS: the screen to spaces

; IF expr THEN statements|line [ELSE ...]   (also IF expr GOTO line)
IF      lbsr    FRMNUM                  ; (A: the character after it)
        cmpa    #TOKGO
        lbeq    if1
        cmpa    #TOKTHN
        lbne    SNERR
if1     tst     FP0EXP
        lbne    iftrue
        cmpa    #TOKTHN                 ; THEN last on the line: a block
        lbne    if1a
        ldx     CHARAD
if1b    leax    1,x
        lda     ,x
        cmpa    #' '
        lbeq    if1b
        tsta
        lbne    if1a
        stx     CHARAD
        lbra    IFBLK
if1a
        ; false: an ELSE at this nesting, or the end of the line
        clr     IFCTR
        ldx     CHARAD
if2     lda     ,x+
        lbeq    if9
        cmpa    #'"'
        lbne    if3
if2a    lda     ,x+
        lbeq    if9
        cmpa    #'"'
        lbne    if2a
        lbra    if2
if3     cmpa    #TOKIF
        lbne    if4
        inc     IFCTR
        lbra    if2
if4     cmpa    #TOKELS
        lbne    if2
        dec     IFCTR
        lbpl    if2
        leax    -1,x
        stx     CHARAD                  ; on the ELSE
        lbra    ifgo
if9     leax    -1,x
        stx     CHARAD                  ; on the NUL
        rts
iftrue  jsr     GETCCH
        cmpa    #TOKGO
        lbeq    ifgoto                  ; IF x GOTO n: GO is the statement
ifgo    jsr     GETNCH                  ; past THEN / ELSE
        lbcs    ifline                  ; THEN 100: a GOTO
        lbra    EXSTMT
ifline  lbra    GOTO1
ifgoto  lbra    EXSTMT

