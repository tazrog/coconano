; ---------------------------------------------------------------------------
; misc3.asm -- the CoCo 3's other statements and functions: ON ERR GOTO,
; ON BRK GOTO, ERNO, ERLIN, LPOKE, LPEEK, BUTTON
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; ONTRAP: ON ERR GOTO line / ON BRK GOTO line (from ON, A the ERR or BRK
; token).  Line 0 turns the trap off.  The trap stays set after it is
; taken, as on the real machine.
ONTRAP  pshs    a
        jsr     GETNCH
        cmpa    #TOKGO
        lbne    SNERR
        jsr     GETNCH
        cmpa    #TOKTO
        lbne    SNERR
        jsr     GETNCH
        lbsr    LINNUM
        puls    a                       ; the token
        ldx     #H.ONERR
        cmpa    #TOKERR
        lbeq     m3_ot1
        ldx     #H.ONBRK
m3_ot1     ldd     BINVAL
        std     ,x
        rts

; ERTRAP: error B (an even offset) in a running program with ON ERR GOTO
; set: ERNO and ERLIN, the FOR and GOSUB frames gone, and on at the line.
; Returns (to ERROR) if there is no trap to take.
ERTRAP  ldx     H.ONERR
        lbeq     m3_et8
        pshs    b
        lbsr    INDIR                   ; not in direct mode
        puls    b
        lbeq     m3_et8
        lsrb
        stb     H.ERNO
        ldd     CURLIN
        std     H.ERLIN
        ldd     H.ONERR
; TRAPGO: on at line D, the stack started again
TRAPGO  std     BINVAL
        clr     DEVNUM
        clr     DIMFLG
        lds     FRETOP
        clr     ,-s                     ; the end of the frames
        sts     BOTSTK
        ldx     TXTTAB                  ; from the top: GOTO's search
        leax    -1,x
        stx     CHARAD
        lbsr    GOLINE
        lbra    EXECLP
m3_et8  lda     #$FF                    ; not trapped: ERNO -1, ERLIN 0, as
        sta     H.ERNO                  ; on the real machine
        clr     H.ERLIN
        clr     H.ERLIN+1
m3_et9     rts
; BRTRAP: BREAK in a running program with ON BRK GOTO set (from BRKCHK)
BRTRAP  ldd     H.ONBRK
        lbeq     m3_et9
        pshs    d
        lbsr    INDIR
        puls    d
        lbeq     m3_et9
        lbra     TRAPGO

; ERNO: the last error's number (-1 if none yet); ERLIN its line
ERNO    ldb     H.ERNO
        sex
        lbra    GIVABF
ERLIN   ldd     H.ERLIN
        lbra    GIVUBF

; LPOKE address,byte / LPEEK(address): the RAM by its physical address,
; 0 to the top of the 512K (or 2 MB)
LPOKE   lbsr     m3_lpaddr
        pshs    a,x
        lbsr    COMBYT
        puls    a,x
        lbsr    MAPWIN
        stb     ,x
        lbra    UNMAP
LPEEK   lbsr    FNARG
        lbsr     m3_lpadr0
        lbsr    MAPWIN
        ldb     ,x
        lbsr    UNMAP
        lbra    GIVBYT
; lpaddr: an address: A its block, X where it is in the window
m3_lpaddr  lbsr    FRMNUM
m3_lpadr0  tst     FP0SGN
        lbmi    FCERR
        lbsr    FIXA0                   ; a whole number
        tst     V40
        lbne    FCERR
        tst     FPA0
        lbne    FCERR
        ldb     FPA0+1                  ; past 2 MB?
        andb    #$E0
        lbne    FCERR
        ldd     FPA0+1                  ; the block: bits 20-13
        lslb
        rola
        lslb
        rola
        lslb
        rola
        pshs    a
        ldd     H.RAMKB                 ; past 512K but on a 2 MB machine?
        cmpd    #2048
        lbeq     m3_lp1
        lda     ,s
        cmpa    #$40
        lbhs    FCERR
m3_lp1     ldd     FPA0+2
        anda    #$1F
        addd    #WINDOW
        tfr     d,x
        puls    a,pc

; BUTTON(n): 1 while joystick button n is held: 0 the right stick's first
; button, 1 the left's, 2 the right's second, 3 the left's second
BUTTON  lbsr    FNARG
        lbsr    BYTA0
        cmpb    #3
        lbhi    FCERR
        lbsr    KBOFF                   ; no keyboard column down
        lda     PIA0A
        incb
m3_bt1     lsra
        decb
        lbne     m3_bt1
        ldb     #0
        lbcs     m3_bt2                     ; (a 1: not held)
        incb
m3_bt2     lbra    GIVBYT
