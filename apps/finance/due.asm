; ===========================================================================
; due.asm -- the dates a recurring payee is due (with recur.asm, whose
; header has the rules): the next one, whether it is entered, P_THRU moved
; on, one taken off M's list, and P_THRU for a ledger from before it.
; (Apart from recur.asm only so it goes below $8000, where there is room.)
; ===========================================================================

; gnext: D the first date after date D on which payee PAYB is due (carry
; set: none, or past the dates there are)
gnext   pshs    x
        std     gn_d
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_MON
        beq     gn_m
        cmpa    #RP_YR
        beq     gn_y
        ldb     #7
        cmpa    #RP_WK
        beq     gn_w
        ldb     #14
        cmpa    #RP_2WK
        bne     gnno
gn_w    stb     da_n            ; weekly, two-weekly: 7 or 14 days on
        ldd     gn_d
        jsr     dadd
        cmpd    gn_d            ; (past 2127: none)
        bls     gnno
        bra     gnok
gn_m    ldd     gn_d            ; monthly: its day (or the month's last),
        jsr     dunpack         ;   in D's month or the next
gm1     jsr     dim
        cmpa    PAYB+P_DAY
        bls     gm2
        lda     PAYB+P_DAY
        bne     gm2
        lda     #1
gm2     sta     dd
        jsr     dpack
        cmpd    gn_d
        bhi     gnok
        lda     dm
        ldb     dy
        jsr     mnext
        cmpb    #128
        bhs     gnno
        sta     dm
        stb     dy
        bra     gm1
gn_y    ldd     PAYB+P_LAST     ; yearly: its last entry's month and day,
        beq     gnno            ;   in D's year or the next
        jsr     dunpack
        lda     dm
        sta     gn_mo
        lda     dd
        sta     gn_dd
        ldd     gn_d
        jsr     dunpack
gy1     lda     gn_mo
        sta     dm
        jsr     dim             ; (29 February: the 28th otherwise)
        cmpa    gn_dd
        bls     gy2
        lda     gn_dd
gy2     sta     dd
        jsr     dpack
        cmpd    gn_d
        bhi     gnok
        inc     dy
        lda     dy
        cmpa    #128
        blo     gy1
gnno    orcc    #1
        puls    x,pc
gnok    andcc   #$FE
        puls    x,pc

; isskip: carry set if date gp_n after P_THRU (1 the first) is one taken
; off the list (PAYB's RP_SKIP bits)
isskip  pshs    d
        lda     gp_n
        beq     isn
        cmpa    #5
        bhi     isn
        ldb     PAYB+P_FLAG
        lsrb
        lsrb
        lsrb
is1     lsrb                    ; (bit 2 + gp_n into carry)
        deca
        bne     is1
        puls    d,pc
isn     andcc   #$FE
        puls    d,pc

; ispaid: carry clear if payee Y (in PAYB) has an entry (not a refund) for
; the date D it is due: in its month (monthly, yearly), within 3 days of
; it (weekly) or 7 before and 6 after (two-weekly).  None looked for when
; that starts after its last entry.
ispaid  pshs    d
        jsr     dunpack
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        ldb     #3
        stb     ip_n
        cmpa    #RP_WK
        beq     ipw
        ldb     #7
        stb     ip_n
        ldb     #6
        cmpa    #RP_2WK
        beq     ipw
        lda     #1              ; its month
        sta     dd
        jsr     dpack
        std     d_from
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        bra     ip1
ipw     stb     da_n            ; days after
        ldd     ,s
        jsr     dadd
        std     d_to
        lda     #-1             ; days before
        sta     dsx
        ldd     ,s
ipw1    jsr     dstep
        bcc     ipw2
        ldd     #0              ; (before the dates there are)
        bra     ipw3
ipw2    dec     ip_n
        bne     ipw1
ipw3    std     d_from
ip1     ldd     d_from
        cmpd    PAYB+P_LAST
        bhi     ipno
        jsr     paidin
        puls    d,pc
ipno    orcc    #1
        puls    d,pc

; settle: payee Y (in PAYB): P_THRU moved on over each date up to the work
; date that is entered or taken off the list, and PAYB put back
settle  pshs    d
        ldd     PAYB+P_THRU
        beq     stl9
stl1    jsr     gnext
        bcs     stl8
        cmpd    workdate
        bhi     stl8
        std     gp_g
        lda     PAYB+P_FLAG     ; the first after it taken off?
        bita    #8
        bne     stl2
        ldd     gp_g
        jsr     ispaid
        bcs     stl8
stl2    ldd     gp_g
        std     PAYB+P_THRU
        ldb     PAYB+P_FLAG     ; the bits on to the next
        tfr     b,a
        anda    #RP_MASK
        lsrb
        andb    #RP_SKIP
        pshs    b
        ora     ,s+
        sta     PAYB+P_FLAG
        ldd     gp_g
        bra     stl1
stl8    tfr     y,d
        jsr     putpay
stl9    puls    d,pc

; skipdue: payee Y's date D (due, in PAYB) taken off the list for good;
; carry set if it cannot be (five or more before it still due)
skipdue pshs    d,x
        jsr     settle
        clr     gp_n
        ldd     PAYB+P_THRU
        beq     skd8
skd1    jsr     gnext
        bcs     skd8
        inc     gp_n
        cmpd    ,s
        blo     skd1
        bne     skd8
        lda     gp_n
        cmpa    #5
        bhi     skd8
        ldb     #8              ; its bit
skd2    deca
        beq     skd3
        lslb
        bra     skd2
skd3    orb     PAYB+P_FLAG
        stb     PAYB+P_FLAG
        jsr     settle
        andcc   #$FE
        puls    d,x,pc
skd8    orcc    #1
        puls    d,x,pc

; thruinit: P_THRU for every payee that recurs and has none yet (a ledger
; from before it): the last date it was due before the work month, so
; what is due in the work month is due as before
thruinit pshs   d,x,y
        ldd     workdate        ; the day before the work month's 1st
        jsr     dunpack
        lda     #1
        sta     dd
        jsr     dpack
        pshs    d
        lda     #-1
        sta     dsx
        puls    d
        jsr     dstep
        bcc     ti0
        ldd     #1
ti0     std     ti_d
        ldy     #0
ti1     cmpy    npay
        bhs     ti9
        tfr     y,d
        jsr     getpay
        tst     PAYB            ; (a deleted one)
        beq     ti8
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        beq     ti8
        ldx     PAYB+P_THRU
        bne     ti8
        ldx     ti_d
        cmpa    #RP_WK
        blo     ti5
        cmpa    #RP_2WK
        bhi     ti5
        ldd     PAYB+P_LAST     ; weekly, two-weekly: on from its last
        beq     ti8             ;   entry while before the work month
ti2     std     gp_g
        jsr     gnext
        bcs     ti3
        cmpd    ti_d
        bls     ti2
ti3     ldx     gp_g
ti5     stx     PAYB+P_THRU
        tfr     y,d
        jsr     putpay
ti8     leay    1,y
        bra     ti1
ti9     puls    d,x,y,pc

; wday1: A the day of the week of the 1st of month dm of year dy (0
; Sunday); dy dm kept.  1 January 2000 was a Saturday; a year moves it on
; one day, and a leap year (every fourth from 2000, not 2100) two.
wday1   pshs    b
        lda     dy              ; the leap years before dy
        adda    #3
        lsra
        lsra
        ldb     dy
        cmpb    #100
        bls     wk1
        deca                    ; (2100)
wk1     adda    dy
        adda    #6
        bsr     mod7
        sta     cal_c
        ldb     dm              ; and the months before dm
        pshs    b
wk2     dec     dm
        beq     wk3
        jsr     dim
        adda    cal_c
        bsr     mod7
        sta     cal_c
        bra     wk2
wk3     puls    b
        stb     dm
        lda     cal_c
        puls    b,pc
; mod7: A less 7 until it is under 7
mod7    cmpa    #7
        blo     md9
        suba    #7
        bra     mod7
md9     rts
