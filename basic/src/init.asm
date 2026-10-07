; ---------------------------------------------------------------------------
; init.asm -- reset, the banner, interrupts, the main loop and errors
; ---------------------------------------------------------------------------

; --- reset -------------------------------------------------------------------
; A warm start (the reset button on a running machine) keeps the program:
; it is allowed when RSTFLG holds $55 and RSTVEC points at a NOP, the same
; test every CoCo program that installs its own reset handler relies on.
RESET   orcc    #$50
        lds     #LINBUF+LBUFMX-1        ; somewhere safe until memory is sized
        clra
        tfr     a,dp
        lda     RSTFLG
        cmpa    #$55
        bne     COLD
        ldx     RSTVEC
        lda     ,x
        cmpa    #$12                    ; NOP
        bne     COLD
        jmp     ,x

COLD    lbsr    HWINIT
        ; the direct page to $E7 all 0 before anything is set in it: RAM
        ; holds whatever ran last (a reset keeps it), and a stray TRCFLG
        ; traced every program.  $E8 up is the disk ROM's, which sets its own.
        ldx     #0
        clra
cold6   sta     ,x+
        cmpx    #$E8
        blo     cold6
        ; size the RAM: write and read back the top of each 16K
        ldx     #$7FFF
        lda     #$55
        sta     ,x
        cmpa    ,x
        bne     cold16
        coma
        sta     ,x
        cmpa    ,x
        beq     cold32
cold16  ldx     #$3FFF
cold32  leax    -1,x                    ; the top byte is left alone
        stx     TOPRAM
        stx     MEMSIZ
        stx     STRTAB
        leax    -200,x                  ; 200 bytes of string space, as CLEAR 200
        stx     FRETOP
        ; page 1: interrupt vectors, RAM hooks, the command tables.  The
        ; software interrupts and NMI are left for programs to set.
        ldx     #IRQVEC
        ldy     #pg1img
cold1   lda     ,y+
        sta     ,x+
        cmpx    #FRQVEC+3
        blo     cold1
        ; the cassette's and printer's settings, the console's fields
        ldx     #DEVCFW
        ldy     #dvimg
cold1a  lda     ,y+
        sta     ,x+
        cmpx    #DEVWID+1
        blo     cold1a
        ldx     #CMPMID
        ldy     #csimg
cold1b  lda     ,y+
        sta     ,x+
        cmpx    #EXECJP+2
        blo     cold1b
        ldx     #RVEC0
        lda     #$39                    ; RTS: nothing hooked
cold2   sta     ,x+
        cmpx    #RVEC0+3*RVECS
        blo     cold2
        ldx     #COMVEC
        ldy     #stbimg
        ldb     #30
cold3   lda     ,y+
        sta     ,x+
        decb
        bne     cold3
        ldd     #USRTAB                 ; USR0-USR9: ?FC until set
        std     USRADR
        ldd     #FCERR
        ldx     #USRTAB
cold4   std     ,x++
        cmpx    #USRTAB+20
        blo     cold4
        ldd     #$FFFF
        std     KEYBUF
        std     KEYBUF+2
        std     KEYBUF+4
        std     KEYBUF+6
        lda     #$FF
        sta     CASFLG                  ; upper case
        ldd     #$4F2A                  ; RND's seed: anything but 0
        std     RVSEED+1
        std     RVSEED+3
        ldd     #$045E
        std     DEBVAL
        ldd     #POWER
        std     EXPJMP+1
        lda     #$7E
        sta     EXPJMP
        ; CHRGET into the direct page
        ldx     #GETNCH
        ldy     #chrimg
cold5   lda     ,y+
        sta     ,x+
        cmpx    #GETNCH+chrlen
        blo     cold5
        lbsr    CLRSCN
        lda     #3
        sta     FORCOL                  ; the colour drawn with
        lda     #6
        sta     <GRPRAM                  ; graphics pages from $0600
        ldd     #$02BA                  ; PLAY: octave 2, volume
        std     <OCTAVE
        ldd     #$4204                  ; ... note length 4
        std     <VOLLOW
        lda     #2                      ; ... tempo 2
        sta     <TEMPO
        ldd     #$2C05                  ; Extended BASIC's DLOAD speed, as it
        std     $E6                     ; leaves it
        lda     #$A5                    ; the Nano's extended memory port?
        sta     XMEM+2                  ; (after that image: it covers FARNO)
        suba    XMEM+2                  ; 0 if it is there
        sta     FARNO
        ldx     #PROGST+4*$600          ; PCLEAR 4
        stx     TXTTAB
        lbsr    NEWPGM
        ; the warm start vector
        ldx     #WARM
        stx     RSTVEC
        lda     #$55
        sta     RSTFLG
        ldx     #BANNER
        lbsr    STROUT
        ; NANO DOS, this BASIC's own disk ROM, in the cartridge slot starts
        ; itself: "DK" at $C000 (so the Nano does not autostart it as a
        ; cartridge), a branch, and "ND" at $C004.  Disk Extended Color BASIC
        ; is NOT started: it calls 145 places inside Microsoft's ROMs, which
        ; this one does not have, and it fails at once.
        ldd     $C004
        cmpd    #$4E44                  ; "ND"
        bne     cold9
        jmp     $C002
cold9   andcc   #$AF
        lbra    OKLOOP

; the warm start: the program survives
WARM    nop
        orcc    #$50
        clra
        tfr     a,dp
        lbsr    HWINIT
        lds     FRETOP
        lbsr    CLRSCN
        andcc   #$AF
        lbra    OKLOOP

; PIAs and SAM to the state BASIC runs in
HWINIT  clr     PIA0AC                  ; PIA0: DDRs selected
        clr     PIA0BC
        clr     PIA0A                   ; A in: keyboard rows
        lbsr    KBOFF
        lda     #$34                    ; data registers, CA2/CB2 low, no IRQ yet
        sta     PIA0AC
        lda     #$35                    ; field sync interrupt on CB1
        sta     PIA0BC
        clr     PIA1AC
        clr     PIA1BC
        lda     #$FE                    ; A: DAC 7:2 and printer 1 out, cassette in
        sta     PIA1A
        lda     #$F8                    ; B: VDG 7:3 out, the rest in
        sta     PIA1B
        lda     #$34
        sta     PIA1AC
        lda     #$37                    ; the cartridge's interrupt (FIRQ)
        sta     PIA1BC
        lda     #2                      ; printer line idle high
        sta     PIA1A
        clr     PIA1B                   ; text mode
        ; SAM: V = 000, display at $0400 (F1 set, the rest clear)
        ldx     #SAMV0
        ldb     #10
hw1     sta     ,x++                    ; clears V0-V2, F0-F6
        decb
        bne     hw1
        sta     SAMF0+3                 ; F1: $0400
        rts

; the page 1 image: the interrupt vectors' JMPs
pg1img  jmp     IRQSVC                  ; IRQ
        jmp     FIRQSV                  ; FIRQ


; the console's print fields: field width, last field, column, line width
dvimg   fcb     16,16,0,32
; the cassette's pulse thresholds and leader, the printer's baud and line
; delays, fields and width, and EXEC's address -- the published defaults
csimg   fcb     $12,$18,$0A             ; CMPMID CMP0 CMP1
        fdb     $0080                   ; SYNCLN
        fcb     $06                     ; BLKCNT
        fdb     $0058                   ; LPTBTD: 600 baud
        fdb     $0001                   ; LPTLND
        fcb     16,112,132,0            ; LPTCFW LPTLCF LPTWID LPTPOS
        fdb     FCERR                   ; EXECJP

; the command table stubs: this BASIC's own, then two empty ones
stbimg  fcb     NSTMTS
        fdb     STMTAB,STMDSP
        fcb     NFUNCS
        fdb     FUNTAB,FUNDSP
        fcb     ENSTMT                  ; Extended BASIC's
        fdb     ETAB,ESTDSP
        fcb     ENFUNC
        fdb     EFTAB,EFNDSP
        fcb     0                       ; a disk BASIC's goes here
        fdb     0,SNERR
        fcb     0
        fdb     0,SNERR

; CHRGET, copied to $9F.  GETNCH steps the text pointer, GETCCH reads the
; character there; both skip spaces, set Z at the end of a statement (NUL or
; colon) and C on a digit.
chrimg  inc     <CHARAD+1
        bne     chr1
        inc     <CHARAD
chr1    lda     >$0000                  ; CHARAD is this instruction's operand
        jmp     CHRCLS
chrlen  equ     *-chrimg

CHRCLS  cmpa    #':'
        bhs     chrc9                   ; ':' and above: Z if ':', C clear
        cmpa    #' '
        bne     chrc1
        jmp     GETNCH                  ; spaces are skipped
chrc1   suba    #'0'                    ; C set on a digit, Z on NUL, A kept
        suba    #-'0'
chrc9   rts

BANNER  fcc     "COCO2 NANO BASIC 1.0"
        fcb     13
        fcc     "(C) 2026 THE COCO2 NANO PROJECT"
        fcb     13,0

; --- interrupts ------------------------------------------------------------
; IRQ: the 60 Hz field sync.  TIMER counts, SOUND's duration counts down.
IRQSVC  lda     PIA0BC
        bpl     irq9                    ; not field sync
        lda     PIA0B                   ; clears the flag
        ldx     TIMVAL
        leax    1,x
        stx     TIMVAL
        ldx     SNDDUR
        beq     irq1
        leax    -1,x
        stx     SNDDUR
irq1    ldx     <PLYTMR                  ; and PLAY's note
        beq     irq9
        leax    -1,x
        stx     <PLYTMR
irq9    rti

; FIRQ: the cartridge slot's CART line.  A Program Pak starts itself this way.
FIRQSV  tst     PIA1BC
        bmi     firq1
        rti
firq1   lda     PIA1B                   ; clear the flag
        lds     #LINBUF+LBUFMX-1
        clr     RSTFLG                  ; its reset is a cold start
        jmp     $C000


; --- the main loop ---------------------------------------------------------
; OKLOOP starts the stack again; OKKEEP keeps the frames there were as the
; last statement started, so CONT, NEXT and RETURN still find them after
; STOP, END, BREAK or a direct line.
OKLOOP  ldx     FRETOP
        clr     ,-x                     ; the end of the FOR / GOSUB frames
        stx     BOTSTK
OKKEEP  jsr     RVEC12                  ; hook: a DOS gets in first
        clr     DEVNUM
        tst     <SMODE                   ; back to the text screen
        beq     okl0
        clr     <SMODE
        lbsr    TXTMOD
okl0
        lds     BOTSTK
        ldx     #$FFFF
        stx     CURLIN
        lda     #13
        lbsr    CRIFNEED
        ldx     #OKMSG
        lbsr    STROUT
okl1    lbsr    LINEIN
okl2    bcs     okbrk
        stx     CHARAD
        jsr     GETNCH
        beq     okl1                    ; an empty line
        bcs     okline                  ; a line number: store it
        lbsr    CRUNCH                  ; tokenize in place
        ldx     #LINBUF-1
        stx     CHARAD
        lbra    RUNDIR                  ; and run it
okbrk   lbsr    PRCR
        bra     okl1
okline  lbsr    LINNUM                  ; BINVAL = the number
        lbsr    CRUNCH
        lbsr    INSLIN
        ldx     FRETOP                  ; a changed program: no frames
        clr     ,-x
        stx     BOTSTK
        tfr     x,s
        bra     okl1

OKMSG   fcc     "OK"
        fcb     13,0

; STROUT: print the NUL-terminated string at X
STROUT  lda     ,x+
        beq     strx
        jsr     CHROUT
        bra     STROUT
strx    rts

; --- errors ------------------------------------------------------------------
; B holds the error number, an even offset into the two-letter table.
NFERR   ldb     #0
        fcb     $8C                     ; CMPX #: skips the next LDB
SNERR   ldb     #2
        fcb     $8C
RGERR   ldb     #4
        fcb     $8C
ODERR   ldb     #6
        fcb     $8C
FCERR   ldb     #8
        fcb     $8C
OVERR   ldb     #10
        fcb     $8C
OMERR   ldb     #12
        fcb     $8C
ULERR   ldb     #14
        fcb     $8C
BSERR   ldb     #16
        fcb     $8C
DDERR   ldb     #18
        fcb     $8C
DV0ERR  ldb     #20
        fcb     $8C
IDERR   ldb     #22
        fcb     $8C
TMERR   ldb     #24
        fcb     $8C
OSERR   ldb     #26
        fcb     $8C
LSERR   ldb     #28
        fcb     $8C
STERR   ldb     #30
        fcb     $8C
CNERR   ldb     #32
        fcb     $8C
FDERR   ldb     #34
        fcb     $8C
AOERR   ldb     #36
        fcb     $8C
IOERR   ldb     #40
        fcb     $8C
FMERR   ldb     #42
        fcb     $8C
IEERR   ldb     #46
        fcb     $8C
UFERR   ldb     #50
ERROR   jsr     RVEC16                  ; hook
        clr     DEVNUM
        clr     DIMFLG                  ; (an error inside DIM)
        lds     FRETOP
        pshs    b
        lda     #13
        lbsr    CRIFNEED
        puls    b
        lda     #'?'
        jsr     CHROUT
        ldx     #ERRTAB
        abx
        lda     ,x+
        jsr     CHROUT
        lda     ,x
        jsr     CHROUT
        ldx     #ERRMSG
        lbsr    STROUT
        lbsr    INDIR
        beq     err9
        ldx     #INMSG
        lbsr    STROUT
        lbsr    PRTLIN
err9    lbsr    PRCR
        lbra    OKLOOP

ERRTAB  fcc     "NFSNRGODFCOVOMULBSDD/0IDTMOSLSSTCNFDAODNIOFMNOIEDSUFNE"
ERRMSG  fcc     " ERROR"
        fcb     0
INMSG   fcc     " IN "
        fcb     0

; a newline if the cursor is not at the start of a line
CRIFNEED pshs   a
        ldd     CURPOS
        andb    #$1F
        puls    a
        beq     crn9
        jmp     CHROUT
crn9    rts

; print CURLIN as a number
PRTLIN  ldd     CURLIN
        lbra    PRTUNS
