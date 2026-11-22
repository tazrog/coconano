; ===========================================================================
; recur.asm -- recurring entries: a payee that comes again monthly, weekly,
; every two weeks or yearly (P_FLAG, RP_*), and the dates it is due.
;
; Monthly: on its usual day (P_DAY, or the month's last) of every month
; that has no entry for it yet.  Weekly and every two weeks: 7 or 14 days
; at a time from its last entry (P_LAST).  Yearly: its last entry's month
; and day, in each year after it.  An entry for the payee moves P_LAST on,
; so what is entered is never due again.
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

; ---------------------------------------------------------------------------
; nextdue: D the date weekly or two-weekly payee PAYB is next due: its last
; entry and 7 or 14 days (0 if it has none to count from).  dy dm dd kept.
nextdue pshs    x
        ldd     PAYB+P_LAST
        beq     nd9
        ldx     dy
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

; ---------------------------------------------------------------------------
; postmon: M -- the recurring payments due this month by today and not
; entered yet, each with its usual amount (its last one), on the days they
; are due.  UP and DOWN light one, ENTER (or E) changes its amount for this
; time, Y enters them all.  One the payee already has an entry for on that
; day is passed over, so nothing goes in twice.  An amount changed becomes
; the payee's usual one, as an entry typed in does.
PM_N    equ     18              ; the rows shown (3-20)
PM_ACOL equ     41              ; the amount's column
postmon jsr     findmiss
        lda     nmiss
        bne     pm0
        ldx     #s_nomiss
        jsr     status
        jmp     getkey
pm0     clr     pm_i            ; each one's amount: its usual one
pm0a    jsr     pmref
        ldd     ,x
        jsr     getpay
        ldd     PAYB+P_AMT
        std     ,u
        lda     PAYB+P_AMT+2
        sta     2,u
        inc     pm_i
        lda     pm_i
        cmpa    nmiss
        blo     pm0a
        clr     pm_sel
        clr     pm_top
pm1     lda     #T_ADD          ; the list
        jsr     ttl
        lda     #2
        ldb     #1
        jsr     at
        ldx     #s_pmhead
        jsr     puts
        lda     pm_top
        sta     pm_i
pm2     lda     pm_i
        cmpa    nmiss
        bhs     pm3
        suba    pm_top
        cmpa    #PM_N
        bhs     pm3
        adda    #3
        ldb     #1
        jsr     at
        jsr     pmitem
        inc     pm_i
        bra     pm2
pm3     ldx     #s_pmfoot
        jsr     footer
        ldx     #s_pmq
        jsr     status
pm3a    jsr     pmline
        jsr     getkey
        pshs    a
        jsr     pmline
        puls    a
        cmpa    #K_BRK
        beq     pm9
        cmpa    #K_UP
        beq     pmup
        cmpa    #K_DOWN
        beq     pmdn
        cmpa    #K_ENTER
        lbeq    pmed
        jsr     upcase
        cmpa    #'E'
        lbeq    pmed
        cmpa    #'N'
        beq     pm9
        cmpa    #'Y'
        bne     pm3a
        clr     pm_i            ; Y: every one entered
pm4     lda     pm_i
        cmpa    nmiss
        bhs     pm8
        jsr     pmrec
        ldd     REC+R_DATE      ; in already on that day?
        std     d_from
        std     d_to
        ldy     REC+R_PAY
        jsr     paidin
        bcc     pm5
        jsr     insrec
        bcs     pm8
        ldd     REC+R_PAY       ; its usual amount this one's, and its
        jsr     getpay          ;   last entry this one
        ldd     REC+R_AMT
        std     PAYB+P_AMT
        lda     REC+R_AMT+2
        sta     PAYB+P_AMT+2
        ldd     REC+R_DATE
        cmpd    PAYB+P_LAST
        bls     pm4b
        std     PAYB+P_LAST
pm4b    ldd     REC+R_PAY
        jsr     putpay
pm5     inc     pm_i
        bra     pm4
pm8     ldx     #s_pmdone
        jsr     status
        jsr     getkey
pm9     rts
pmup    lda     pm_sel
        beq     pm3a
        dec     pm_sel
        lda     pm_sel
        cmpa    pm_top
        bhs     pm3a
        sta     pm_top
        jmp     pm1
pmdn    lda     pm_sel
        inca
        cmpa    nmiss
        bhs     pm3a
        sta     pm_sel
        suba    #PM_N-1
        bls     pm3a
        cmpa    pm_top
        bls     pm3a
        sta     pm_top
        jmp     pm1
pmed    lda     pm_sel          ; ENTER: the lit one's amount typed
        sta     pm_i
        jsr     pmref
        ldx     #ft
        jsr     ld24
        clra                    ; (cents)
        jsr     fmtc
        jsr     nocomma
        ldu     #pm_buf
        jsr     strcpy
        lda     pm_sel
        suba    pm_top
        adda    #3
        sta     f_row
        ldb     #PM_ACOL        ; (the amount shown cleared)
        jsr     at
        ldb     #COLS-PM_ACOL
        jsr     spaces
        lda     #PM_ACOL
        sta     f_col
        lda     #10
        sta     f_w
        sta     f_max
        lda     #1
        sta     f_mode
        sta     f_fresh         ; (a figure typed replaces it)
        ldx     #pm_buf
        stx     f_buf
        ldx     #s_pmafoot
        jsr     footer
        ldx     #s_pmamt
        jsr     status
pme1    jsr     edit
        cmpa    #K_BRK
        beq     pme8
        cmpa    #K_ENTER
        bne     pme1
        ldx     #pm_buf
        jsr     parsamt
        bcc     pme2
        ldx     #s_badamt
        jsr     status
        bra     pme1
pme2    jsr     pmref
        ldd     pamt
        std     ,u
        lda     pamt+2
        sta     2,u
pme8    jmp     pm1
; pmref: X at due entry pm_i in miss[], U at its amount in mamt[]
pmref   pshs    d
        ldb     pm_i
        lda     #3
        mul
        ldu     #mamt
        leau    d,u
        ldb     pm_i
        lda     #4
        mul
        ldx     #miss
        leax    d,x
        puls    d,pc
; pmline: the lit one's light turned over
pmline  lda     pm_sel
        suba    pm_top
        adda    #3
        clr     curcol
        ldb     #COLS
        jmp     invcells
; pmrec: due entry pm_i made into REC (with its amount from mamt[]), and
; its payee in PAYB
pmrec   pshs    d,x,u
        jsr     pmref
        ldd     2,x
        std     REC+R_DATE
        ldd     ,x
        std     REC+R_PAY
        jsr     getpay
        lda     PAYB+P_CAT
        sta     REC+R_CAT
        ldd     ,u
        std     REC+R_AMT
        lda     2,u
        sta     REC+R_AMT+2
        puls    d,x,u,pc
; pmitem: due entry pm_i made into REC, and shown at the cursor
pmitem  pshs    d,x
        jsr     pmrec
        ldd     REC+R_DATE
        jsr     fmtds
        jsr     puts
        lda     #32
        jsr     putc
        ldx     #PAYB
        ldb     #LNAMEW
        jsr     putsn
        lda     REC+R_CAT
        ldb     #CNAMELEN
        jsr     prcat
        ldx     #ft
        ldu     #REC+R_AMT
        jsr     ld24
        lda     REC+R_CAT
        jsr     isinc
        bne     pmi2
        jsr     neg32
pmi2    lda     #F_PLUS
        ldb     #10
        jsr     prc
        puls    d,x,pc
s_nomiss fcc    "Every recurring payment due by today is in. (a key)"
        fcb     0
s_pmhead fcc    "Recurring payments due by today, not entered:"
        fcb     0
s_pmq   fcc     "Y enters them all as shown; ENTER changes one."
        fcb     0
s_pmfoot fcc    "{Y} enter all {ENTER} the amount {UP}/{DOWN} {BREAK} back"
        fcb     0
s_pmamt fcc     "The amount this time, for the one lit:"
        fcb     0
s_pmafoot fcc   "{ENTER} take it  {BREAK} leave it as it was"
        fcb     0
s_pmdone fcc    "Entered. (a key)"
        fcb     0
