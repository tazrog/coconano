; ===========================================================================
; payrep.asm -- report 7: spending (or income) by payee, for a month, a
; year or all the time there is, the biggest first.
;
; Each payee's total is added up in the scratch bank ($F0000, 4 bytes a
; payee: 8K for 2,048) in one pass along the transactions of the time
; asked for (refunds, R_NEG, taken off).  The payees with anything are then
; ranked by the register's radix sort (list.asm: a 3-byte key, a total of
; 167,772.15 or more counted as that, less than nothing as nothing), which
; leaves their numbers in the list ($80000), smallest first.
; ===========================================================================

PR_N    equ     18              ; rows of payees (3-20)

; 7: by payee
rppay   jsr     rpstart
        clr     pr_mode         ; 0 a month, 1 a year, 2 all time
        clr     pr_kind         ; 0 spending, 1 income
q7pp0     lda     #T_REP
        jsr     ttl
        ldx     #s_sorting
        jsr     status
        jsr     prsum
        clr     pr_top
        clr     pr_top+1
q7pp1     jsr     prdraw
q7pp2     jsr     getkey
        jsr     upcase
        cmpa    #K_BRK
        beq     q7pp9
        cmpa    #'P'
        bne     q7pp3
        ldd     pr_top          ; every payee, all the pages
        std     lp_sv
        lda     #3
        ldb     #PR_N
        ldx     #q7pg
        jsr     prpages
        bra     q7pp2
q7pp3     clrb                    ; M Y A: the time
        cmpa    #'M'
        beq     q7ppmode
        incb
        cmpa    #'Y'
        beq     q7ppmode
        incb
        cmpa    #'A'
        beq     q7ppmode
        cmpa    #'I'
        beq     q7ppinc
        cmpa    #K_DOWN
        beq     q7ppdn
        cmpa    #K_UP
        beq     q7ppup
        ldb     pr_mode         ; < >: a month or a year on or back
        cmpb    #2
        beq     q7pp2
        cmpa    #K_RIGHT
        beq     q7ppr
        cmpa    #K_LEFT
        bne     q7pp2
        tstb                    ; back
        bne     q7ppl2
        dec     rp_m
        bne     q7pp0
        lda     #12
        sta     rp_m
q7ppl2    lda     rp_y
        beq     q7pp2
        dec     rp_y
        bra     q7pp0
q7ppr     lda     rp_y            ; on
        cmpa    #127
        bhs     q7pp2
        tstb
        bne     q7ppr2
        inc     rp_m
        lda     rp_m
        cmpa    #13
        blo     q7pp0
        lda     #1
        sta     rp_m
q7ppr2    inc     rp_y
        bra     q7pp0
q7ppmode  stb     pr_mode
        bra     q7pp0
q7ppinc   lda     pr_kind
        eora    #1
        sta     pr_kind
        bra     q7pp0
q7ppdn    ldd     pr_top          ; a page on, if there is one
        addd    #PR_N
        cmpd    nres
        bhs     q7pp2
        std     pr_top
        bra     q7pp1
q7ppup    ldd     pr_top          ; a page back
        beq     q7pp2
        subd    #PR_N
        std     pr_top
        bra     q7pp1
q7pp9     rts

; q7pg: (prpages) page A of the payees drawn; carry set if there is none
q7pg    cmpa    #$FF
        bne     q7pgp
        ldd     lp_sv           ; (the place shown before)
        bra     q7pg2
q7pgp   ldb     #PR_N
        mul
        beq     q7pg2           ; (the first page: always)
        cmpd    nres
        blo     q7pg2
        orcc    #1
        rts
q7pg2   std     pr_top
        jsr     prdraw
        andcc   #$FE
        rts

; prsum: each payee's total of the time asked for, at $F0000; pr_tot all
; of them; the payees with anything ranked in the list (nres of them)
prsum   lda     pr_mode         ; the dates
        beq     q7ps_m
        deca
        beq     q7ps_y
        ldd     #0
        std     d_from
        ldd     #$FFFF
        std     d_to
        bra     q7ps1
q7ps_m    lda     rp_m
        ldb     rp_y
        jsr     monthsum
        bra     q7ps1
q7ps_y    ldb     rp_y
        jsr     yearsum
q7ps1     lda     #XB_SCR         ; every payee's total 0
        ldx     #0
        jsr     xset
        ldd     npay
        lslb
        rola
        lslb
        rola
        tfr     d,y
        leay    ,y              ; (no payees: nothing to clear)
        beq     q7ps2
        clra
q7ps1a    XWRA
        leay    -1,y
        bne     q7ps1a
q7ps2     ldx     #pr_tot
        jsr     clr32
        ldd     d_from          ; one pass along the time
        jsr     lbound
        tfr     d,y
q7ps3     cmpy    nrec
        bhs     q7ps5
        tfr     y,d
        jsr     getrec
        ldd     REC+R_DATE
        cmpd    d_to
        bhi     q7ps5
        lda     REC+R_CAT       ; spending or income, as asked
        jsr     catp
        lda     C_TYPE,x
        cmpa    pr_kind
        bne     q7ps4
        ldx     #pr_tot
        jsr     pradd
        ldd     REC+R_PAY       ; and to its payee's total
        jsr     prget
        ldx     #ft
        jsr     pradd
        ldd     REC+R_PAY
        jsr     prset
        ldd     ft
        XWRA
        XWRB
        ldd     ft+2
        XWRA
        XWRB
q7ps4     jsr     kpoll
        leay    1,y
        bra     q7ps3
q7ps5     jsr     rsinit          ; the payees with anything, as items
        ldd     #0
        std     nres
        std     pr_i
q7ps6     ldd     pr_i
        cmpd    npay
        bhs     q7ps8
        std     rs_idx
        jsr     prget
        ldx     #ft
        jsr     iszero32
        beq     q7ps7
        ldd     ft+1            ; the key: the total, as 3 bytes
        std     rs_key
        lda     ft+3
        sta     rs_key+2
        lda     ft
        beq     q7ps6k
        bpl     q7ps6b
        clra                    ; (less than nothing: as nothing)
        clrb
        std     rs_key
        sta     rs_key+2
        bra     q7ps6k
q7ps6b    ldd     #$FFFF          ; (too big for 3 bytes: as big as they go)
        std     rs_key
        sta     rs_key+2
q7ps6k    jsr     rsput
        ldd     nres
        addd    #1
        std     nres
q7ps7     jsr     kpoll
        ldd     pr_i
        addd    #1
        std     pr_i
        bra     q7ps6
q7ps8     ldd     nres            ; ranked, into the list
        beq     q7ps9
        lda     #3
        sta     rs_kb
        jsr     rspasses
        jsr     rsback
q7ps9     rts

; prset: the port at payee D's total.  prget: that total into ft
prset   lslb
        rola
        lslb
        rola
        tfr     d,x
        lda     #XB_SCR
        jmp     xset
prget   pshs    d,x
        jsr     prset
        ldx     #ft
        ldb     #4
q7pg1     XRDA
        sta     ,x+
        decb
        bne     q7pg1
        puls    d,x,pc

; pradd: the 4-byte total at X plus REC's amount (less it for R_NEG)
pradd   lda     REC+R_AMT
        sta     sram
        ldd     REC+R_AMT+1
        tst     REC+R_CAT
        lbmi    subamt
        addd    2,x
        std     2,x
        lda     1,x
        adca    sram
        sta     1,x
        bcc     q7pa9
        inc     ,x
q7pa9     rts

; prdraw: the report as it stands, from place pr_top in the ranking
prdraw  lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        ldx     #s_r7s
        tst     pr_kind
        beq     q7pd1
        ldx     #s_r7i
q7pd1     jsr     puts
        lda     pr_mode
        bne     q7pd2
        lda     rp_m            ; a month
        jsr     prmon
        lda     #32
        jsr     putc
        bra     q7pd3
q7pd2     deca
        bne     q7pd4
q7pd3     lda     rp_y            ; a year
        jsr     pryear
        bra     q7pd5
q7pd4     ldx     #s_r7all
        jsr     puts
q7pd5     SETTF   C_TEXT
        lda     #2
        ldb     #1
        jsr     at
        ldx     #s_r7h
        jsr     puts
        lda     #2
        jsr     invrow
        ldx     #tin            ; (the shares: of the total)
        ldu     #pr_tot
        jsr     cpy32
        clr     pr_r
q7pd6     lda     pr_r
        cmpa    #PR_N
        bhs     q7pd8
        clra
        ldb     pr_r
        addd    pr_top
        cmpd    nres
        bhs     q7pd8
        coma                    ; place nres-1-it: the biggest first
        comb
        addd    nres
        jsr     lstget
        pshs    d
        jsr     getpay
        lda     pr_r
        adda    #3
        ldb     #1
        jsr     at
        ldx     #PAYB
        ldb     #LNAMEW
        jsr     putsn
        lda     PAYB+P_CAT
        ldb     #CNAMELEN
        jsr     prcat
        puls    d
        jsr     prget
        ldx     #tpct           ; (its share first: prc uses ft)
        ldu     #ft
        jsr     pctof
        ldx     #ft
        clra
        ldb     #12
        jsr     prc
        ldx     #tpct
        ldb     #7
        jsr     prpct
        inc     pr_r
        bra     q7pd6
q7pd8     lda     #21             ; the total
        ldb     #1
        jsr     at
        ldx     #s_total
        jsr     puts
        lda     #32
        jsr     putc
        ldd     nres
        beq     q7pd9
        lda     #'('
        jsr     putc
        ldd     nres
        jsr     prnum
        ldx     #s_r7n
        jsr     puts
        ldd     nres            ; (one payee, more payees)
        cmpd    #1
        beq     q7pd8a
        lda     #'s'
        jsr     putc
q7pd8a  lda     #')'
        jsr     putc
        lda     #21
        ldb     #32
        jsr     at
        ldx     #pr_tot
        clra
        ldb     #12
        jsr     prc
        bra     q7pd10
q7pd9     ldx     #s_nothing
        jsr     puts
q7pd10    ldx     #s_r7foot
        jmp     footer
s_r7s   fcc     "SPENDING BY PAYEE, "
        fcb     0
s_r7i   fcc     "INCOME BY PAYEE, "
        fcb     0
s_r7all fcc     "ALL TIME"
        fcb     0
s_r7h   fcc     "Payee              Category          Amount  Share"
        fcb     0
s_r7n   fcc     " payee"
        fcb     0
s_r7foot fcc    "{<} {>} {M}onth {Y}ear {A}ll time {I}n/out {UP}/{DOWN} {P}rint {BREAK}"
        fcb     0
