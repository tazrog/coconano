; ---------------------------------------------------------------------------
; ctrl.asm -- structured statements: DO/LOOP, WHILE, block IF; KEY()
; ---------------------------------------------------------------------------
;   DO [WHILE c | UNTIL c] ... LOOP [WHILE c | UNTIL c]
;   WHILE c ... LOOP                 (WHILE as a statement is DO WHILE)
;   IF c THEN                        (THEN last on the line: a block)
;     ...
;   ELSE                             (first on its line)
;     ...
;   END IF
; A DO's frame goes on the stack like a FOR's: TOKDO, the line, and where
; the DO is, so that LOOP goes back through the DO and its test.
FSTFLG  equ     $3F                     ; the statement is the first on its line
DOSIZ   equ     5

; dofind: X = the address of the token before CHARAD (the DO or WHILE)
dofind  ldx     CHARAD
df1     lda     ,-x
        cmpa    #' '
        lbeq    df1
        rts

; DO [WHILE c | UNTIL c]
DO      lbsr    dofind
        lbsr    doframe
        jsr     GETCCH
        cmpa    #TOKWHL
        lbeq    do1
        cmpa    #TOKUNT
        lbne    do9
        lbsr    NXTNUM ; UNTIL: out when true
        tst     FP0EXP
        lbne    doout
do9     rts
do1     jsr     GETNCH                  ; WHILE: out when false
dowhl   lbsr    FRMNUM
        tst     FP0EXP
        lbne    do9
; doout: the loop is over before it began: its frame goes, and on past
; the LOOP that ends it
doout   puls    u
        leas    DOSIZ,s
        pshs    u
        clr     V4D                     ; no deeper than this one
        ldy     #cbloop
        lbsr    SCAN
        stx     CHARAD
        lbra    DATA                    ; past the LOOP's own test
; WHILE c as a statement
WHILE   lbsr    dofind
        lbsr    doframe
        lbra    dowhl
; doframe: a DO frame for X under our caller's return -- unless the newest
; frame is this DO's already (LOOP coming round again)
doframe puls    y                       ; our return
        puls    u                       ; the statement's
        lda     ,s
        cmpa    #TOKDO
        lbne    dfr1
        cmpx    3,s
        lbeq    dfr2
dfr1    pshs    x
        ldd     CURLIN
        pshs    d
        lda     #TOKDO
        pshs    a
dfr2    pshs    u
        lbsr    STKCHK
        jmp     ,y

; LOOP [WHILE c | UNTIL c]: round again through the DO, or out
LOOP    puls    u
        tfr     s,y                     ; the newest DO (loops inside it end)
lp1     lda     ,y
        cmpa    #TOKDO
        lbeq    lp2
        cmpa    #TOKFOR
        lbne    NFERR                   ; ?NF: LOOP without DO
        leay    FORSIZ,y
        lbra    lp1
lp2     tfr     y,s
        pshs    u
        jsr     GETCCH
        cmpa    #TOKWHL
        lbeq    lp3
        cmpa    #TOKUNT
        lbne    lpgo
        lbsr    NXTNUM ; UNTIL: out when true
        tst     FP0EXP
        lbeq    lpgo
        lbra    lpout
lp3     lbsr    NXTNUM ; WHILE: out when false
        tst     FP0EXP
        lbne    lpgo
lpout   puls    u
        leas    DOSIZ,s
        jmp     ,u
lpgo    ldd     3,s                     ; back to the DO, which tests again
        std     CURLIN
        ldx     5,s
        stx     CHARAD
        lda     ,x
        lbra    EXSTMT

; --- block IF ---------------------------------------------------------------------
; IFBLK: an IF's THEN ended the line and the test failed: on to the ELSE or
; END IF that answers it
IFBLK   ldd     #$00FF                  ; ELSE will do
        lbra    blk1
; BLKELS: ELSE met as the first statement of a line, the IF part having
; run: on past the END IF
BLKELS  ldd     #$0000
blk1    std     V4D                     ; V4D depth, V4E an ELSE will do
        ldy     #cbif
        lbsr    SCAN
        stx     CHARAD
        jsr     GETNCH                  ; the rest of that line runs
        lbra    EXSTMT

; ELSE as a statement: first on a line, a block's; else a one-line IF's, so
; the rest of the line goes
ELSE    tst     FSTFLG
        lbne    BLKELS
        lbra    REM

; --- SCAN: the program from CHARAD, statement by statement -----------------------
; For each statement Y is called with A its first character and X at it
; (spaces passed), and at each line's end with A = 0 and V4C the line's
; last character.  It returns C set to stop there, X where to go on from.
; V4B is set for the first statement of a line; V4A is the line number.
; Running off the end of the program is ?SN.
SCAN    ldd     CURLIN
        std     V4A
        clr     V4C                     ; this line does not count
        clr     V4B
        ldx     CHARAD
        lbra    sn3                     ; the rest of this statement first
sn1     lda     ,x                      ; a statement: its first character
        cmpa    #' '
        lbne    sn2
        leax    1,x
        lbra    sn1
sn2     pshs    x
        jsr     ,y
        puls    x
        lbcs    sn9
        clr     V4B
sn3     lda     ,x+                     ; through it
        lbeq    sn6
        cmpa    #' '
        lbeq    sn3
        sta     V4C
        cmpa    #'"'
        lbeq    sn4
        cmpa    #':'
        lbeq    sn1
        cmpa    #TOKREM
        lbeq    sn5
        cmpa    #TOKTCK
        lbne    sn3
sn5     lda     ,x+                     ; REM: to the end of the line
        lbne    sn5
        lbra    sn6
sn4     lda     ,x+                     ; a string
        lbeq    sn6
        cmpa    #'"'
        lbne    sn4
        lbra    sn3
sn6     pshs    x
        clra
        jsr     ,y                      ; the line's end
        puls    x
        ldd     ,x++                    ; the next line
        lbeq    SNERR
        ldd     ,x++
        std     V4A
        std     CURLIN
        clr     V4C
        com     V4B
        lbra    sn1
sn9     rts

; cbif: the ELSE or END IF that answers a block IF
cbif    tsta
        lbne    cbi1
        lda     V4C                     ; a line ending THEN: one deeper
        cmpa    #TOKTHN
        lbne    cbno
        inc     V4D
        lbra    cbno
cbi1    cmpa    #TOKELS
        lbne    cbi2
        tst     V4B                     ; first on its line, at this depth,
        lbeq    cbno                    ; and ELSE wanted
        tst     V4D
        lbne    cbno
        tst     V4E
        lbne    cbyes
        lbra    cbno
cbi2    cmpa    #TOKEND
        lbne    cbno
        leax    1,x
cbi3    lda     ,x+                     ; END IF?
        cmpa    #' '
        lbeq    cbi3
        cmpa    #TOKIF
        lbne    cbno
        leax    -1,x
        stx     2,s                     ; (go on from the IF)
        tst     V4D
        lbeq    cbyes
        dec     V4D
cbno    lbra    CLCRTS
cbyes   lbra    SECRTS
; cbloop: the LOOP that ends a DO (or a WHILE)
cbloop  cmpa    #TOKDO
        lbeq    cbl1
        cmpa    #TOKWHL
        lbeq    cbl1
        cmpa    #TOKLOP
        lbne    cbno
        tst     V4D
        lbeq    cbyes
        dec     V4D
        lbra    cbno
cbl1    inc     V4D
        lbra    cbno

; END IF as a statement: nothing to do
ENDIF   jmp     GETNCH

; --- KEY(k): -1 while key k is held -----------------------------------------------
; k the key's character (letters either case; 94 10 8 9 the arrows, 32
; space, 13 ENTER, 12 CLEAR, 3 BREAK), 1 SHIFT, 0 any key at all.  The
; keyboard is read there and then, so several can be held at once.
KEY     lbsr    FNARG
        lbsr    BYTA0
        tstb
        lbne    ky1
        clr     PIA0B                   ; any: every column down
        lda     PIA0A
        ldb     #$FF
        stb     PIA0B
        ora     #$80
        coma                            ; nonzero: a key
        lbra    ky8
ky1     cmpb    #'a'
        lblo    ky2
        cmpb    #'z'
        lbhi    ky2
        subb    #32
ky2     lda     #55                     ; SHIFT
        cmpb    #1
        lbeq    ky4
        ldx     #KEYTAB                 ; where it is in the matrix
        clra
ky3     cmpb    a,x
        lbeq    ky4
        inca
        cmpa    #55
        lblo    ky3
        clra                            ; no such key
        lbra    ky8
ky4     pshs    a
        anda    #7                      ; its column down
        ldb     #$FE
ky5     tsta
        lbeq    ky6
        orcc    #1
        rolb
        deca
        lbra    ky5
ky6     stb     PIA0B
        lda     PIA0A
        ldb     #$FF
        stb     PIA0B
        puls    b
        lsrb                            ; its row's bit
        lsrb
        lsrb
ky7     lsra
        decb
        lbpl    ky7
        lda     #0
        lbcs    ky8                     ; (a 1: up)
        inca
ky8     tsta
        lbeq    ky9
        lda     #$FF
ky9     tfr     a,b
        sex
        clr     VALTYP
        lbra    GIVABF
