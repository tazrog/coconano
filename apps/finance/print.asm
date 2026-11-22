; ===========================================================================
; print.asm -- the printer.  P on the register and on the reports prints
; what the screen shows as text, and the register can print every entry
; listed.  The CoCo's printer hangs off its serial socket, and this sends
; to it as Color BASIC does: a bit at a time on PIA1 PA1 ($FF20 bit 1), at
; BASIC's own rate (LPTBTD, $95: 88 for 600 baud, or whatever POKE 150 made
; it), waiting while the printer says BUSY on PIA1 PB0 ($FF22 bit 0).  So a
; real serial printer prints it, and the CoCo Nano files it on the SD card
; in /PRINTS like anything BASIC prints.  Nothing calls the ROMs.
;
; BREAK stops the printing at any point, also while a printer that is not
; there (or is off) says BUSY for ever.
; ===========================================================================

; lpstart: the delay for a bit, from BASIC's LPTBTD (88 if it is not set)
lpstart pshs    d
        ldd     LPTBTD
        bne     lps1
        ldd     #88
lps1
 ifdef COCO3
        lslb                    ; (the CPU at 1.79 MHz: twice the count)
        rola
 endc
        std     lp_dly
        clr     lp_stop
        puls    d,pc

; lpout: A to the printer.  Carry set if BREAK stopped it (and nothing sent)
lpout   pshs    d,x
        jsr     lpbrk           ; (BREAK looked for before each character:
        bcc     lpo1            ;   one goes in about a field at 600 baud)
        puls    d,x
        rts
lpo1    lda     PIA1B           ; the printer busy?
        lsra
        bcc     lpo2
        jsr     lpbrk
        bcc     lpo1
        puls    d,x
        rts                     ; (carry set)
lpo2    ldb     #2              ; mark
        bsr     lpbit
        clrb                    ; start
        bsr     lpbit
        lda     ,s
        sta     lp_c
        lda     #8
        sta     lp_n
lpo3    clrb                    ; eight bits, the lowest first
        lsr     lp_c
        bcc     lpo4
        ldb     #2
lpo4    bsr     lpbit
        dec     lp_n
        bne     lpo3
        ldb     #2              ; stop
        bsr     lpbit
lpo5    lda     PIA1B           ; and busy after it
        lsra
        bcc     lpo6
        jsr     lpbrk
        bcc     lpo5
        puls    d,x
        rts
lpo6    andcc   #$FE
        puls    d,x,pc

; lpbit: B to the data line, held for one bit
lpbit   stb     PIA1A
        ldx     lp_dly
lpd     exg     a,a             ; 16 cycles a count, as BASIC's
        leax    -1,x
        bne     lpd
        rts

; lpbrk: carry set if BREAK has been pressed (lp_stop set too)
lpbrk   pshs    a
        tst     lp_stop
        bne     lpb8
        jsr     inkey
        beq     lpb9
        cmpa    #K_BRK
        bne     lpb9
        inc     lp_stop
lpb8    orcc    #1
        puls    a,pc
lpb9    andcc   #$FE
        puls    a,pc

; prcr: the end of a line (the printers the CoCo drove fed the paper
; themselves on a carriage return); carry set if stopped
prcr    pshs    a
        lda     #13
        jsr     lpout
        puls    a,pc

; prrow: screen row A as text, the spaces at its end left off (and the
; margin, column 0, when it is blank), and the end of the line; carry set
; if stopped
prrow   pshs    d,x,y
        ldb     #COLS
        mul
        addd    #SHADOW
        tfr     d,x
        leay    COLS,x
prw1    pshs    x               ; (the spaces at the end)
        cmpy    ,s++
        beq     prw2
        lda     -1,y
        cmpa    #32
        bne     prw2
        leay    -1,y
        bra     prw1
prw2    sty     lp_end
        lda     ,x              ; (column 0 is the screen's margin)
        cmpa    #32
        bne     prw3
        leax    1,x
prw3    cmpx    lp_end
        bhs     prw5
        lda     ,x+
        cmpa    #127            ; (anything but a letter, a figure or a sign:
        blo     prw4            ;   a space)
        lda     #32
prw4    jsr     lpout
        bcs     prw9
        bra     prw3
prw5    jsr     prcr
        bcs     prw9
        jsr     lpbrk           ; (BREAK between lines too)
prw9    puls    d,x,y,pc

; rowblank: Z set if screen row A is all spaces
rowblank pshs   d,x
        ldb     #COLS
        mul
        addd    #SHADOW
        tfr     d,x
        ldb     #COLS
rbk1    lda     ,x+
        cmpa    #32
        bne     rbk9
        decb
        bne     rbk1
rbk9    puls    d,x,pc

; prscreen: the screen as text to the printer: the title bar, a blank
; line, then rows 1 to 22 (the blank ones at the bottom left off), and a
; blank line after.  The key bar says BREAK stops it while it prints; X the
; key bar to put back.  "Printed." (or "Printing stopped.") after it.
prscreen pshs   d,x,y
        jsr     lpstart
        lda     #ROWS-2         ; the last row with anything on it
prs1    jsr     rowblank
        bne     prs2
        deca
        bne     prs1
prs2    sta     lp_last
        ldx     #s_prfoot
        jsr     footer
        clra                    ; the title
        jsr     prrow
        bcs     prs8
        jsr     prcr
        bcs     prs8
        lda     #1
prs3    cmpa    lp_last
        bhi     prs7
        jsr     prrow
        bcs     prs8
        inca
        bra     prs3
prs7    jsr     prcr
prs8    ldx     2,s
        jsr     footer
        jsr     prdone
        puls    d,x,y,pc

; prdone: what came of it, on the message line
prdone  pshs    x
        ldx     #s_prdone
        tst     lp_stop
        beq     prd1
        ldx     #s_prstop
prd1    jsr     status
        puls    x,pc

; ispkey: Z set if A is P (either case)
ispkey  cmpa    #'P'
        beq     isp9
        cmpa    #'p'
isp9    rts

s_prfoot fcc    "Printing...  {BREAK} stop"
        fcb     0
s_prdone fcc    "Printed."
        fcb     0
s_prstop fcc    "Printing stopped."
        fcb     0
