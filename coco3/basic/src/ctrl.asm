; ---------------------------------------------------------------------------
; ctrl.asm -- the block IF
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
;   IF c THEN                        (THEN last on the line: a block)
;     ...
;   ELSE                             (first on its line)
;     ...
;   END IF
FSTFLG  equ     $3F                     ; the statement is the first on its line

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
; END IF as a statement: nothing to do
ENDIF   jmp     GETNCH

