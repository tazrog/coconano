; ===========================================================================
; recur.asm -- recurring entries: a payee that comes again monthly, weekly,
; every two weeks or yearly (P_FLAG, RP_*), and the dates it is due.
;
; Monthly: on its usual day (P_DAY, or the month's last) of every month
; that has no entry for it yet.  Weekly and every two weeks: 7 or 14 days
; at a time from its last entry (P_LAST).  Yearly: its last entry's month
; and day, in each year after it.  P_LAST is the date of the payee's latest
; entry that is not a refund, found from the transactions themselves
; (fixlast) whenever they have changed -- so an entry added, its date
; changed or deleted moves it on or back, and what is entered is never due
; again.  (It used to be kept only as entries were added, so one typed on
; one day and changed to an earlier one, or deleted, left it wrong; a
; ledger from then is put right as it loads.)
;
; payocc hands each due date in a range to a routine: the summary's
; reminder and M collect them (findmiss), the forecast adds them up.
; ===========================================================================

; payocc: each date in oc_from..oc_to on which payee Y (in PAYB) is due and
; not entered, to the routine at oc_fn: D the date, Y the payee, PAYB as it
; is (it may change X, U and D; carry set from it stops)
payocc  pshs    d,x,u
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_MON
        beq     po_mon
        cmpa    #RP_YR
        beq     po_yr
        ldb     #7
        cmpa    #RP_WK
        beq     po_w0
        ldb     #14
        cmpa    #RP_2WK
        beq     po_w0
po9     puls    d,x,u,pc

po_w0   stb     oc_step         ; weekly, every two weeks
        ldd     PAYB+P_LAST
        beq     po9             ; (no entry yet: nothing to count from)
po_w1   std     oc_d
        lda     oc_step
        sta     da_n
        ldd     oc_d
        jsr     dadd
        cmpd    oc_d            ; (past 2127: the end)
        bls     po9
        cmpd    oc_to
        bhi     po9
        cmpd    oc_from
        blo     po_w1
        std     oc_d
        jsr     [oc_fn]
        bcs     po9
        ldd     oc_d
        bra     po_w1

po_yr   ldd     PAYB+P_LAST     ; yearly: its last entry's month and day
        beq     po9
        jsr     dunpack
        lda     dm
        sta     oc_m
        lda     dd
        sta     oc_dd
        ldd     oc_from
        jsr     dunpack
        lda     dy
        sta     oc_y
po_y1   lda     oc_y
        sta     dy
        lda     oc_m
        sta     dm
        jsr     dim             ; (29 February: the 28th otherwise)
        cmpa    oc_dd
        bls     po_y2
        lda     oc_dd
po_y2   sta     dd
        jsr     dpack
        cmpd    oc_to
        bhi     po9
        cmpd    oc_from
        blo     po_y3
        cmpd    PAYB+P_LAST
        bls     po_y3
        jsr     [oc_fn]
        bcs     po9
po_y3   inc     oc_y
        lda     oc_y
        cmpa    #128
        blo     po_y1
        bra     po9

po_mon  ldd     oc_from         ; monthly: each month from oc_from's
        jsr     dunpack
        lda     dm
        sta     oc_m
        lda     dy
        sta     oc_y
po_m1   lda     oc_y
        cmpa    #128
        bhs     po9
        sta     dy
        lda     oc_m
        sta     dm
        lda     #1
        sta     dd
        jsr     dpack
        cmpd    oc_to
        bhi     po9
        std     d_from
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        jsr     dim             ; its day, or the month's last
        cmpa    PAYB+P_DAY
        bls     po_m2
        lda     PAYB+P_DAY
        bne     po_m2
        lda     #1
po_m2   sta     dd
        jsr     dpack
        cmpd    oc_to
        bhi     po_m3
        cmpd    oc_from
        blo     po_m3
        std     oc_d
        jsr     paidin          ; the month has one already?
        bcc     po_m3
        ldd     oc_d
        jsr     [oc_fn]
        bcs     po9
po_m3   lda     oc_m
        ldb     oc_y
        jsr     mnext
        sta     oc_m
        stb     oc_y
        bra     po_m1

; allocc: payocc for every payee that recurs (oc_from, oc_to, oc_fn set)
allocc  pshs    d,y
        jsr     fixlast
        ldy     #0
ao1     cmpy    npay
        bhs     ao9
        tfr     y,d
        jsr     getpay
        tst     PAYB            ; (a deleted one)
        beq     ao2
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        beq     ao2
        jsr     payocc
ao2     leay    1,y
        bra     ao1
ao9     puls    d,y,pc

; dadd: D the date D and da_n days on
dadd    pshs    x
        jsr     dunpack
dad1     tst     da_n
        beq     dad9
        jsr     dim             ; the days left in this month
        suba    dd
        cmpa    da_n
        bhs     dad8             ; it is in this month
        inca                    ; else to the 1st of the next
        nega
        adda    da_n
        sta     da_n
        lda     #1
        sta     dd
        inc     dm
        lda     dm
        cmpa    #13
        blo     dad1
        lda     #1
        sta     dm
        inc     dy
        lda     dy
        cmpa    #128
        blo     dad1
        ldd     #$FFFF          ; (beyond the dates there are)
        puls    x,pc
dad8     lda     dd
        adda    da_n
        sta     dd
dad9     jsr     dpack
        puls    x,pc

; ---------------------------------------------------------------------------
; findmiss: miss[] the recurring entries due in the work month up to the
; work date (today) and not entered yet, by date: nmiss of them (up to
; MAXMISS), each a payee and a date.  One due later in the month is not
; due yet: it waits for its day.
findmiss pshs   d,x,y,u
        clr     nmiss
        ldd     workdate
        std     oc_to           ; (nothing after today)
        jsr     dunpack
        lda     #1
        sta     dd
        jsr     dpack
        std     oc_from
        ldx     #fmadd
        stx     oc_fn
        jsr     allocc
        jsr     sortmiss
        puls    d,x,y,u,pc
; fmadd: payee Y on date D into miss[]; carry set when it is full
fmadd   pshs    d
        ldb     nmiss
        cmpb    #MAXMISS
        bhs     fma9
        lslb
        lslb
        ldx     #miss
        abx
        sty     ,x
        puls    d
        std     2,x
        inc     nmiss
        andcc   #$FE
        rts
fma9    puls    d
        orcc    #1
        rts

; sortmiss: miss[] by date (an insertion sort: there are few)
sortmiss pshs   d,x,y,u
        lda     #1
        sta     sm_i
sm1     lda     sm_i
        cmpa    nmiss
        bhs     sm9
        ldb     #4
        mul
        ldx     #miss
        leax    d,x             ; X the one placed now
sm2     cmpx    #miss
        bls     sm8
        ldd     2,x
        cmpd    -2,x            ; earlier than the one before: swap
        bhs     sm8
        ldu     -4,x
        ldy     -2,x
        ldd     ,x
        std     -4,x
        ldd     2,x
        std     -2,x
        stu     ,x
        sty     2,x
        leax    -4,x
        bra     sm2
sm8     inc     sm_i
        bra     sm1
sm9     puls    d,x,y,u,pc

; fixlast: if the transactions have changed since (lastold), each payee
; that recurs weekly, every two weeks or yearly gets P_LAST from them: the
; date of its latest entry that is not a refund.  (One with no entries
; keeps what it has: the day it was made to recur, to count from.)
fixlast pshs    d,x,y,u
        tst     lastold
        beq     fxl9
        clr     lastold
        ldy     #0
fxl1    cmpy    npay
        bhs     fxl9
        tfr     y,d
        jsr     getpay
        tst     PAYB            ; (a deleted one)
        beq     fxl3
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_WK
        blo     fxl3
        jsr     lastent
        cmpd    #0
        beq     fxl3
        cmpd    PAYB+P_LAST
        beq     fxl3
        std     PAYB+P_LAST
        tfr     y,d
        jsr     putpay
fxl3    leay    1,y
        bra     fxl1
fxl9    puls    d,x,y,u,pc

; lastent: D the date of payee Y's latest entry that is not a refund, or 0
; (the transactions are in date order: the first one met from the end)
lastent pshs    x,y
        sty     le_p
        ldy     nrec
le1     cmpy    #0
        beq     le8
        leay    -1,y
        tfr     y,d
        jsr     getrec
        ldd     REC+R_PAY
        cmpd    le_p
        bne     le1
        tst     REC+R_CAT
        bmi     le1
        ldd     REC+R_DATE
        puls    x,y,pc
le8     ldd     #0
        puls    x,y,pc

; nextdue: D the date weekly or two-weekly payee PAYB is next due: its last
; entry and 7 or 14 days (0 if it has none to count from)
nextdue pshs    x
        ldd     PAYB+P_LAST
        beq     nd9
        ldx     dy              ; (dy dm dd kept)
        pshs    x
        ldx     dd
        pshs    x
        ldb     #7
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_2WK
        bne     nd1
        ldb     #14
nd1     stb     da_n
        ldd     PAYB+P_LAST
        jsr     dadd
        puls    x
        stx     dd
        puls    x
        stx     dy
nd9     puls    x,pc

; ---------------------------------------------------------------------------
; paylast: D the date of payee ps_p's last entry that is not a refund (the
; work date if it has none)
paylast pshs    x,y
        ldy     nrec
pl1     cmpy    #0
        beq     pl8
        leay    -1,y
        tfr     y,d
        jsr     getrec
        ldd     REC+R_PAY
        cmpd    ps_p
        bne     pl1
        tst     REC+R_CAT
        bmi     pl1
        ldd     REC+R_DATE
        puls    x,y,pc
pl8     ldd     workdate
        puls    x,y,pc

; prrep: payee PAYB's repeat at the cursor, in 7 columns
prrep   pshs    d,x
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_YR
        bls     prr1
        clra
prr1    ldb     #8
        mul
        ldx     #s_reps
        abx
        jsr     puts
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_MON
        bne     prr2
        clra
        ldb     PAYB+P_DAY
        jsr     prnum
        bra     prr9
prr2    cmpa    #RP_WK          ; weekly, every two weeks: the day of the
        blo     prr9            ;   month it is next due (on to the next
        cmpa    #RP_2WK         ;   only once that one is entered)
        bhi     prr9
        jsr     nextdue
        cmpd    #0
        beq     prr9
        andb    #31
        clra
        jsr     prnum
prr9    puls    d,x,pc
s_reps  fcc     "       "       ; RP_NONE   (8 bytes each)
        fcb     0
        fcc     "Mon. "         ; RP_MON (then the day)
        fcb     0,0,0
        fcc     "Wk. "          ; RP_WK (then the day it is next due)
        fcb     0,0,0,0
        fcc     "2wk "          ; RP_2WK (the same)
        fcb     0,0,0,0
        fcc     "Yearly "       ; RP_YR
        fcb     0
