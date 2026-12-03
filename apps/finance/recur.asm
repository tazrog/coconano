; ===========================================================================
; recur.asm -- recurring entries: a payee that comes again monthly, weekly,
; every two weeks or yearly (P_FLAG, RP_*), and the dates it is due.
;
; Monthly: on its usual day (P_DAY, or the month's last) of every month.
; Weekly and every two weeks: 7 or 14 days at a time.  Yearly: its last
; entry's month and day.  A date stays due until it is entered or taken
; off M's list (P_THRU and RP_SKIP, below), however long ago it was.
;
; payocc hands each due date in a range to a routine: the summary's
; reminder and M collect them (findmiss), the forecast adds them up.
; ===========================================================================

; P_THRU: every date a payee was due on or before it is settled (entered,
; or taken off M's list); those after it stay due until they are.  The
; bits RP_SKIP of P_FLAG are the dates after it taken off the list
; without an entry (bit 3 the first after it, up to five).  A weekly or
; two-weekly payee's dates are P_THRU and 7 or 14 days at a time; a
; monthly one's its day of each month; a yearly one's its last entry's
; month and day.  0: nothing is due (thruinit sets it at the start).
;
; Monthly and yearly: an entry in the month is the one due then.  Weekly:
; one within 3 days of the date, two-weekly within 7 before or 6 after
; (so one paid a day or two late or early still counts).

; payocc: each date in oc_from..oc_to on which payee Y (in PAYB) is due,
; not entered and not taken off the list, to the routine at oc_fn: D the
; date, Y the payee, PAYB as it is (it may change X, U and D; carry set
; from it stops)
payocc  pshs    d,x,u
        ldd     PAYB+P_THRU
        beq     po9
        clr     gp_n
po1     jsr     gnext
        bcs     po9
        std     gp_g
        cmpd    oc_to
        bhi     po9
        lda     gp_n            ; (the count stops at 255)
        inca
        beq     po2
        sta     gp_n
po2     ldd     gp_g
        cmpd    oc_from
        blo     po8
        jsr     isskip          ; taken off the list?
        bcs     po8
        ldd     gp_g
        jsr     ispaid          ; entered?
        bcc     po8
        ldd     gp_g
        jsr     [oc_fn]
        bcs     po9
po8     ldd     gp_g
        bra     po1
po9     puls    d,x,u,pc

; (gnext, isskip, ispaid, settle, skipdue, thruinit: in due.asm, below
; $8000 for room)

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
; findmiss: miss[] the recurring entries due up to the work date (today)
; and not entered or taken off the list yet, by date: nmiss of them (up to
; MAXMISS), each a payee and a date.  One due later is not due yet: it
; waits for its day.
findmiss pshs   d,x,y,u
        clr     nmiss
        ldd     workdate
        std     oc_to           ; (nothing after today)
        ldd     #0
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
; nextdue: D the first date payee nd_p (in PAYB) is due and not entered or
; taken off the list (0 if none).  dy dm dd kept.
nextdue pshs    x,y
        ldx     dy
        pshs    x
        ldx     dd
        pshs    x
        ldy     nd_p
        clr     gp_n
        ldd     PAYB+P_THRU
        beq     nd8
nd1     jsr     gnext
        bcs     nd8
        std     gp_g
        inc     gp_n
        jsr     isskip
        bcs     nd2
        ldd     gp_g
        jsr     ispaid
        bcs     nd9
nd2     ldd     gp_g
        bra     nd1
nd8     ldd     #0
nd9     puls    x
        stx     dd
        puls    x
        stx     dy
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

; ---------------------------------------------------------------------------
; postmon: M -- the recurring payments due by today and not entered yet
; (from before this month too), each with its usual amount (its last one),
; on the days they are due.  UP and DOWN light one, ENTER (or E) changes
; its amount for this time, I enters just the lit one (it leaves the list,
; the rest stay), D takes the lit one off the list for good without an
; entry, Y enters them all.  One left stays on the list until it is
; entered or taken off.  One the payee already has an entry for on that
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
pm0     jsr     pmamts
        clr     pm_sel
        clr     pm_top
pm1     jsr     pmdraw
        ldx     #s_pmq
pm1s    jsr     status
        bra     pm3a
; pmdraw: the list from pm_top, and its footer
pmdraw  lda     #T_ADD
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
        jmp     footer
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
        cmpa    #'I'
        lbeq    pmone
        cmpa    #'D'
        lbeq    pmdel
        cmpa    #'Y'
        bne     pm3a
        clr     pm_i            ; Y: every one entered
pm4     lda     pm_i
        cmpa    nmiss
        bhs     pm8
        jsr     pmins
        bcs     pm8
        inc     pm_i
        bra     pm4
pm8     ldx     #s_pmdone
        jsr     status
        jsr     getkey
pm9     rts
; pmone: I -- the lit one entered, and taken off the list
pmone   lda     pm_sel
        sta     pm_i
        jsr     pmins
        bcc     pmo0
        ldx     #s_full         ; (the ledger full)
        jsr     status
        jsr     getkey
        rts
pmo0    ldx     #s_pmin
        bra     pmo1
; pmdel: D -- the lit one taken off the list for good, once asked
pmdel   ldx     #s_pmdq
        jsr     ask
        lbcs    pm1
        lda     pm_sel
        sta     pm_i
        jsr     pmref
        ldd     2,x             ; (the date)
        pshs    d
        ldy     ,x
        tfr     y,d
        jsr     getpay
        puls    d
        jsr     skipdue
        bcc     pmd1
        ldx     #s_pmdno        ; (too many before it)
        jsr     status
        jsr     getkey
        jmp     pm1
pmd1    ldx     #s_pmdel
; pmo1: the lit one off the list, then the list again with the message at X
pmo1    pshs    x
        lda     pm_sel          ; the ones after it up one
        sta     pm_i
pmo2    lda     pm_i
        inca
        cmpa    nmiss
        bhs     pmo3
        jsr     pmref
        ldd     4,x
        std     ,x
        ldd     6,x
        std     2,x
        lda     3,u
        sta     ,u
        ldd     4,u
        std     1,u
        inc     pm_i
        bra     pmo2
pmo3    puls    x
        dec     nmiss
        beq     pmo6            ; the last one: none left
        lda     pm_sel          ; the light on the one after it (or the
        cmpa    nmiss           ;   one before, if it was the last)
        blo     pmo4
        dec     pm_sel
pmo4    lda     pm_top          ; the list up one when it ran past its end
        beq     pmo5
        adda    #PM_N
        cmpa    nmiss
        bls     pmo5
        dec     pm_top
pmo5    pshs    x
        jsr     pmdraw
        puls    x
        jmp     pm1s
pmo6    ldx     #s_pmnone
        jsr     status
        jmp     getkey
; pmins: due entry pm_i entered, unless the payee already has one on that
; day; carry set if the ledger is full
pmins   jsr     pmrec
        ldd     REC+R_DATE      ; in already on that day?
        std     d_from
        std     d_to
        ldy     REC+R_PAY
        jsr     paidin
        bcc     pm5
        jsr     insrec
        bcs     pm5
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
        ldy     REC+R_PAY       ; (its dates settled on past it)
        jsr     settle
        andcc   #$FE
pm5     rts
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
; pmamts: each one in miss[] given its usual amount in mamt[] (for pmitem)
pmamts  clr     pm_i
pma1    lda     pm_i
        cmpa    nmiss
        bhs     pma9
        jsr     pmref
        ldd     ,x
        jsr     getpay
        ldd     PAYB+P_AMT
        std     ,u
        lda     PAYB+P_AMT+2
        sta     2,u
        inc     pm_i
        bra     pma1
pma9    rts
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
s_pmq   fcc     "I enters the lit one, Y all, D takes it off."
        fcb     0
s_pmin  fcc     "Entered. I the next, Y the rest, BREAK to leave."
        fcb     0
s_pmdq  fcc     "Take it off the list, not entered? (Y/N)"
        fcb     0
s_pmdel fcc     "Taken off the list. It will not be offered again."
        fcb     0
s_pmdno fcc     "Take this payee's earlier ones off first. (a key)"
        fcb     0
s_pmnone fcc    "None left on the list. (a key)"
        fcb     0
s_pmfoot fcc    "{I} enter {Y} all {D}elete {ENTER} amount {UP}/{DOWN} {BREAK}"
        fcb     0
s_pmamt fcc     "The amount this time, for the one lit:"
        fcb     0
s_pmafoot fcc   "{ENTER} take it  {BREAK} leave it as it was"
        fcb     0
s_pmdone fcc    "Entered. (a key)"
        fcb     0
