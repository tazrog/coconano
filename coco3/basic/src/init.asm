; ---------------------------------------------------------------------------
; init.asm -- reset, the banner, interrupts, the main loop and errors
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; --- the cold start ------------------------------------------------------------
; From boot3.asm, in RAM mode with the GIME set up.
COLD    lbsr    HWINIT
        ; the direct page to $E7 all 0 before anything is set in it: RAM
        ; holds whatever ran last (a reset keeps it), and a stray TRCFLG
        ; traced every program.  $E8 up is the disk ROM's, which sets its own.
        ldx     #0
        clra
cold6   sta     ,x+
        cmpx    #$E8
        lblo     cold6
        ldx     #$7FFF                  ; the top of the 32K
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
        lblo     cold1
        ldx     #FEVECS                 ; the 6809's vectors' JMPs, to page 1's
        ldy     #fevimg
cold1c  lda     #$7E
        sta     ,x+
        ldd     ,y++
        std     ,x++
        cmpx    #FEVECS+18
        lblo     cold1c
        ; the cassette's and printer's settings, the console's fields
        ldx     #DEVCFW
        ldy     #dvimg
cold1a  lda     ,y+
        sta     ,x+
        cmpx    #DEVWID+1
        lblo     cold1a
        ldx     #CMPMID
        ldy     #csimg
cold1b  lda     ,y+
        sta     ,x+
        cmpx    #EXECJP+2
        lblo     cold1b
        ldx     #RVEC0
        lda     #$39                    ; RTS: nothing hooked
cold2   sta     ,x+
        cmpx    #RVEC0+3*RVECS
        lblo     cold2
        ldx     #COMVEC
        ldy     #stbimg
        ldb     #30
cold3   lda     ,y+
        sta     ,x+
        decb
        lbne     cold3
        ldd     #USRTAB                 ; USR0-USR9: ?FC until set
        std     USRADR
        ldd     #FCERR
        ldx     #USRTAB
cold4   std     ,x++
        cmpx    #USRTAB+20
        lblo     cold4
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
        lblo     cold5
        lbsr    CLRSCN
        ldd     #$0300                  ; FORCOL 3, BAKCOL 0, as Extended's
        std     FORCOL
        ldd     #128                    ; the last point: the middle
        std     <HORDEF
        ldd     #96
        std     <VERDEF
        clr     <ANGLE                  ; DRAW's angle and scale (0: 4)
        clr     <SCALE
        lda     #$FF                    ; no error yet: ERNO -1
        sta     H.ERNO
        lda     #1                      ; HCOLOR 1,0
        sta     H.HFG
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
        lbsr    DKCHK                   ; a "DK" cartridge starts now, as
                                        ; Color BASIC's do (boot3.asm)
        andcc   #$BF                    ; a cartridge may start now (FIRQ),
                                        ; before the disk system and banner
        lbsr    DOSINI                  ; the disk system: its RAM, keywords, hooks
        ldx     #PROGST+4*$600          ; PCLEAR 4
        stx     TXTTAB
        lda     <GRPRAM                 ; PMODE 0 on page 1
        clrb
        std     <BEGGRP
        addd    #$600
        std     <ENDGRP
        lda     #16
        sta     <HORBYT
        lbsr    NEWPGM
        ; the warm start vector
        ldx     #WARM
        stx     RSTVEC
        lda     #$55
        sta     RSTFLG
        lbsr    MEMSIZ3                 ; the RAM past 64K, and the Nano's
        lbsr    BANNER                  ; extended memory: on the banner
cold9   andcc   #$AF
        lbra    OKLOOP

; the warm start: the program survives
WARM    nop
        orcc    #$50
        clra
        tfr     a,dp
        sta     H.WIDTH                 ; the 32-column screen, no HSCREEN
        sta     H.HMODE
        sta     G.SHOW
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
        sta     PIA1BC                  ; data registers, CB1 not yet
        lda     #2                      ; printer line idle high
        sta     PIA1A
        clrb                            ; text mode (a store: CLR would READ
        stb     PIA1B                   ; $FF22, which clears CB1's flag)
        ; Last of all, the cartridge's interrupt (FIRQ) on CB1, rising edge.
        ; Nothing may read $FF22 after this until the FIRQ is taken: the
        ; Nano raises CART once, a few microseconds after it sees this, and
        ; a read of the data register then would lose that one edge.
        lda     #$37
        sta     PIA1BC
        ; SAM: V = 000, display at $0400 (F1 set, the rest clear)
        ldx     #SAMV0
        ldb     #10
hw1     sta     ,x++                    ; clears V0-V2, F0-F6
        decb
        lbne     hw1
        sta     SAMF0+3                 ; F1: $0400
        rts

; where the constant page's vector JMPs go: SWI3 SWI2 FIRQ IRQ SWI NMI
fevimg  fdb     SW3VEC,SW2VEC,FRQVEC,IRQVEC,SWIVEC,NMIVEC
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
        lbne     chr1
        inc     <CHARAD
chr1    lda     >$0000                  ; CHARAD is this instruction's operand
        jmp     CHRCLS
chrlen  equ     *-chrimg

CHRCLS  cmpa    #':'
        lbhs     chrc9                   ; ':' and above: Z if ':', C clear
        cmpa    #' '
        lbne     chrc1
        jmp     GETNCH                  ; spaces are skipped
; Below ':' and not a space: C set on a digit, Z on NUL, A kept, N and V
; clear -- said with compares rather than arithmetic on A.
chrc1   cmpa    #'0'
        lbhs     chrc2                   ; '0'-'9'
        andcc   #$FE                    ; below '0': not a digit
        tsta                            ; Z on NUL
        rts
chrc2   orcc    #$01                    ; a digit: C set,
        andcc   #$FB                    ; and Z clear (CMPA set it for '0')
chrc9   rts

; --- interrupts ------------------------------------------------------------
; IRQ: the 60 Hz field sync.  TIMER counts, SOUND's duration counts down.
IRQSVC  lda     PIA0BC
        lbpl     irq9                    ; not field sync
        lda     PIA0B                   ; clears the flag
        ldx     TIMVAL
        leax    1,x
        stx     TIMVAL
        ldx     SNDDUR
        lbeq     irq1
        leax    -1,x
        stx     SNDDUR
irq1    ldx     <PLYTMR                  ; and PLAY's note
        lbeq     irq9
        leax    -1,x
        stx     <PLYTMR
irq9    rti

; FIRQ: the cartridge slot's CART line.  A Program Pak starts itself this way.
FIRQSV  tst     PIA1BC
        lbmi     firq1
        rti
firq1   lbra    CARTGO                  ; (boot3.asm)


; --- the main loop ---------------------------------------------------------
; OKLOOP starts the stack again; OKKEEP keeps the frames there were as the
; last statement started, so CONT, NEXT and RETURN still find them after
; STOP, END, BREAK or a direct line.
OKLOOP  ldx     FRETOP
        clr     ,-x                     ; the end of the FOR / GOSUB frames
        stx     BOTSTK
OKKEEP  jsr     RVEC12                  ; hook: a DOS gets in first
        clr     DEVNUM
        tst     G.SHOW                  ; back to the text screen
        lbeq     okl0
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
okl2    lbcs     okbrk
        stx     CHARAD
        jsr     GETNCH
        lbeq     okl1                    ; an empty line
        lbcs     okline                  ; a line number: store it
        lbsr    CRUNCH                  ; tokenize in place
        ldx     #LINBUF-1
        stx     CHARAD
        lbra    RUNDIR                  ; and run it
okbrk   lbsr    PRCR
        lbra     okl1
okline  lbsr    LINNUM                  ; BINVAL = the number
        lbsr    CRUNCH
        lbsr    INSLIN
        ldx     FRETOP                  ; a changed program: no frames
        clr     ,-x
        stx     BOTSTK
        tfr     x,s
        lbra     okl1

OKMSG   fcc     "OK"
        fcb     13,0

; STROUT: print the NUL-terminated string at X
STROUT  lda     ,x+
        lbeq     strx
        jsr     CHROUT
        lbra     STROUT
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
ERROR   lbsr    ERTRAP                  ; ON ERR GOTO
        jsr     RVEC16                  ; hook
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
        lbeq     err9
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
        lbsr    SCOLN
        tstb
        puls    a
        lbeq     crn9
        jmp     CHROUT
crn9    rts

; print CURLIN as a number
PRTLIN  ldd     CURLIN
        lbra    PRTUNS
