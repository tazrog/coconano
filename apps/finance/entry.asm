; ===========================================================================
; entry.asm -- adding a transaction, and changing one.
;
; As little typing as can be: the date stays from one entry to the next
; (+ and - move it a day); the first letters of a payee bring up those
; that match, the most used first, and ENTER takes the top one with its
; usual category and its last amount -- so a regular bill is a few letters
; and ENTER twice.  A new payee asks for its category once; after that it
; is remembered.  Nothing is stored without a date, a payee, a category and
; an amount, and an entry that looks the same as one already there (same
; day, payee and amount) is asked about.
; ===========================================================================

EN_DROW equ     2               ; the rows of the form
EN_PROW equ     4
EN_MROW equ     5               ; the matches: 6 rows
EN_CROW equ     12
EN_AROW equ     14
EN_RROW equ     16              ; the last few entered
EN_FCOL equ     10
NMATCH  equ     6

; addnew: A -- transactions entered one after another until BREAK
addnew  clr     en_edit
        ldd     workdate
        tst     en_dset         ; (the date stays from the last entry)
        beq     an1
        ldd     en_date
an1     std     en_date
        jsr     enclear
        lda     #catdefault
        sta     en_cat
        jsr     enform
        rts
catdefault equ  5               ; Groceries in a new ledger

; editrec: change transaction D (carry set if it was not changed)
editrec std     en_idx
        jsr     getrec
        lda     #1
        sta     en_edit
        ldd     REC+R_DATE
        std     en_date
        lda     REC+R_CAT
        anda    #MAXCAT-1
        sta     en_cat
        ldd     REC+R_PAY
        std     en_pay
        jsr     payname
        ldx     #PNAME
        ldu     #en_pbuf
        jsr     strcpy
        ldx     #ft
        ldu     #REC+R_AMT
        jsr     ld24
        clra                    ; (cents)
        jsr     fmtc
        jsr     nocomma
        ldu     #en_abuf
        tst     REC+R_CAT       ; (the other way: a - in front)
        bpl     edr1
        lda     #'-'
        sta     ,u+
edr1    jsr     strcpy
        clr     nmt
        lda     #3
        sta     en_field
        jsr     enform
        lda     en_saved
        bne     er1
        orcc    #1
        rts
er1     andcc   #$FE
        rts

; nocomma: the commas taken out of the number at X (in place)
nocomma pshs    a,x,u
        tfr     x,u
nc1     lda     ,x+
        cmpa    #','
        beq     nc1
        sta     ,u+
        bne     nc1
        puls    a,x,u,pc

; enclear: the payee and amount empty, the payee next
enclear clr     en_pbuf
        clr     en_abuf
        ldd     #$FFFF
        std     en_pay
        clr     nmt
        lda     #1
        sta     en_field
        rts

; enform: the form, until BREAK (or, changing, until it is saved)
enform  clr     en_saved
        lda     #T_ADD
        tst     en_edit
        beq     ef0
        lda     #T_CHG
ef0     jsr     ttl
        lda     #EN_DROW
        ldb     #1
        jsr     at
        ldx     #s_edate
        jsr     puts
        lda     #EN_DROW
        ldb     #EN_FCOL+13
        jsr     at
        ldx     #s_eday
        jsr     puts
        lda     #EN_PROW
        ldb     #1
        jsr     at
        ldx     #s_epay
        jsr     puts
        lda     #EN_CROW
        ldb     #1
        jsr     at
        ldx     #s_ecat
        jsr     puts
        lda     #EN_AROW
        ldb     #1
        jsr     at
        ldx     #s_eamt
        jsr     puts
        jsr     shdate
        jsr     shpay
        jsr     shcat
        jsr     shamt
        jsr     shrecent
efl     lda     en_field
        beq     efdate
        cmpa    #1
        beq     efpay
        cmpa    #2
        beq     efcat
        jmp     efamt
efexit  rts

; --- the date ----------------------------------------------------------------
efdate  ldx     #s_fdate
        jsr     footer
        jsr     fdate
efd1    jsr     edit
        cmpa    #K_BRK
        beq     efexit
        cmpa    #'+'
        beq     efd3
        cmpa    #'-'
        beq     efd4
        cmpa    #K_ENTER
        beq     efd2
        cmpa    #K_DOWN
        bne     efd1
efd2    jsr     getdate
        bcs     efd1
        lda     #1
        sta     en_field
        bra     efl
;
efd3    lda     #1              ; a day on
        bra     efd5
efd4    lda     #-1
efd5    sta     en_step
        jsr     getdate
        bcs     efd1
        ldd     en_date
        jsr     dunpack
        tst     en_step
        bmi     efd7
        inc     dd              ; tomorrow
        jsr     dim
        cmpa    dd
        bhs     efd8
        lda     #1
        sta     dd
        inc     dm
        lda     dm
        cmpa    #13
        blo     efd8
        lda     #1
        sta     dm
        inc     dy
        bra     efd8
efd7    dec     dd              ; yesterday
        bne     efd8
        dec     dm
        bne     efd7b
        lda     #12
        sta     dm
        dec     dy
efd7b   jsr     dim
        sta     dd
efd8    jsr     dvalid
        bcs     efd1
        jsr     dpack
        std     en_date
        jsr     fdate
        jsr     shdate
        bra     efd1
; fdate: the date field set up from en_date
fdate   ldd     en_date
        jsr     fmtdate
        ldu     #en_dbuf
        jsr     strcpy
        lda     #EN_DROW
        sta     f_row
        lda     #EN_FCOL
        sta     f_col
        lda     #11
        sta     f_w
        lda     #10
        sta     f_max
        lda     #2
        sta     f_mode
        ldx     #en_dbuf
        stx     f_buf
        lda     #1
        sta     f_fresh
        rts
; getdate: the typed date into en_date; carry set (and said) if it is not one
getdate ldd     en_date
        std     refdate
        ldx     #en_dbuf
        jsr     parsdate
        bcs     gd9
        std     en_date
        jsr     shdate
        lda     #ROWS-2
        jsr     clrrow
        andcc   #$FE
        rts
gd9     ldx     #s_baddate
        jsr     status
        orcc    #1
        rts
shdate  pshs    d,x
        lda     #EN_DROW
        ldb     #EN_FCOL
        jsr     at
        ldd     en_date
        jsr     fmtdate
        ldb     #11
        jsr     putsn
        puls    d,x,pc

; --- the payee ----------------------------------------------------------------
efpay   ldx     #s_fpay_e
        jsr     footer
        lda     #EN_PROW
        sta     f_row
        lda     #EN_FCOL
        sta     f_col
        lda     #NAMELEN+1
        sta     f_w
        lda     #NAMELEN-1
        sta     f_max
        clr     f_mode
        clr     f_fresh
        ldx     #en_pbuf
        stx     f_buf
        jsr     domatch
efp1    jsr     shmatch
        jsr     edshow
        jsr     getkey
        cmpa    #K_UP
        beq     efpup
        cmpa    #K_DOWN
        beq     efpdn
        jsr     edkey
        bne     efp2
        tst     f_chg
        beq     efp1
        jsr     domatch         ; the matches again
        bra     efp1
efpup   lda     mt_sel          ; up the list, or to the date
        ble     efpu1
        dec     mt_sel
        bra     efp1
efpu1   jsr     edhide
        clr     en_field
        jmp     efl
efpdn   lda     mt_sel
        inca
        cmpa    nmt
        bhs     efp1
        sta     mt_sel
        bra     efp1
efp2    cmpa    #K_BRK
        beq     efexit
        cmpa    #K_ENTER
        bne     efp1
        jsr     edhide
        lda     nmt             ; a match chosen: its category and amount
        beq     efp4
        lda     mt_sel
        bmi     efp4
        ldx     #mt
        lsla
        ldd     a,x
        std     en_pay
        jsr     getpay
        ldx     #PAYB
        ldu     #en_pbuf
        jsr     strcpy
        lda     PAYB+P_CAT
        jsr     catp
        tst     C_TYPE,x
        bmi     efp3
        lda     PAYB+P_CAT
        sta     en_cat
efp3    ldx     #ft
        ldu     #PAYB+P_AMT
        jsr     ld24
        clra
        jsr     fmtc
        jsr     nocomma
        ldu     #en_abuf
        jsr     strcpy
        clr     nmt
        jsr     shmatch
        jsr     shpay
        jsr     shcat
        jsr     shamt
        lda     #3
        sta     en_field
        jmp     efl
efp4    tst     en_pbuf         ; typed, but none matches
        bne     efp5
        ldx     #s_needpay
        jsr     status
        jmp     efp1
efp5    ldx     #en_pbuf
        jsr     findpay
        bcc     efp6
        ldd     #$FFFF          ; a new payee
efp6    std     en_pay
        clr     nmt
        jsr     shmatch
        lda     #2
        sta     en_field
        jmp     efl
shpay   pshs    d,x
        lda     #EN_PROW
        ldb     #EN_FCOL
        jsr     at
        ldx     #en_pbuf
        ldb     #NAMELEN+1
        jsr     putsn
        puls    d,x,pc

; domatch: mt[] the payees the typed text begins (or begins a word of),
; the most used first; mt_sel the top one (-1 if none)
domatch pshs    d,x,y,u
        clr     nmt
        lda     #-1
        sta     mt_sel
        tst     en_pbuf
        beq     dm9
        ldy     #0
dm1     cmpy    npay
        bhs     dm8
        tfr     y,d
        jsr     getpay
        ldx     #en_pbuf
        ldu     #PAYB
        jsr     prefixi         ; the start of the name: first of all
        bne     dm2
        ldd     #$8000
        bra     dm3
dm2     jsr     wordi
        bne     dm7
        ldd     #0
dm3     std     dm_s            ; the score: that, and how often used
        ldd     PAYB+P_USES
        cmpd    #$7FFF
        bls     dm3b
        ldd     #$7FFF
dm3b    ora     dm_s
        std     dm_s
        jsr     mtins
dm7     jsr     kpoll
        leay    1,y
        bra     dm1
dm8     tst     nmt
        beq     dm9
        clr     mt_sel
dm9     puls    d,x,y,u,pc
; mtins: payee Y with score dm_s into the list, kept best first
mtins   lda     nmt             ; from the end, up past the worse ones
        sta     dm_i
mi1     lda     dm_i
        beq     mi3
        deca
        lsla
        ldx     #mtsc
        ldd     a,x
        cmpd    dm_s
        bhs     mi3
        lda     dm_i            ; that one down a place (if there is room)
        cmpa    #NMATCH
        bhs     mi2
        lsla
        ldx     #mtsc
        leax    a,x
        ldd     -2,x
        std     ,x
        ldx     #mt
        lda     dm_i
        lsla
        leax    a,x
        ldd     -2,x
        std     ,x
mi2     dec     dm_i
        bra     mi1
mi3     lda     dm_i            ; here
        cmpa    #NMATCH
        bhs     mi9
        lsla
        ldx     #mtsc
        ldu     dm_s
        stu     a,x
        ldx     #mt
        sty     a,x
        lda     nmt
        cmpa    #NMATCH
        bhs     mi9
        inc     nmt
mi9     rts

; shmatch: the matches under the payee, the chosen one lit
shmatch pshs    d,x,y
        lda     #EN_MROW
        ldb     #EN_MROW+NMATCH-1
        jsr     clrrows
        clr     dm_i
shm1    lda     dm_i
        cmpa    nmt
        bhs     shm9
        adda    #EN_MROW
        ldb     #EN_FCOL
        jsr     at
        lda     dm_i
        lsla
        ldx     #mt
        ldd     a,x
        jsr     getpay
        ldx     #PAYB
        ldb     #LNAMEW
        jsr     putsn
        lda     PAYB+P_CAT
        ldb     #CNAMELEN
        jsr     prcat
        ldx     #ft
        ldu     #PAYB+P_AMT
        jsr     ld24
        clra
        ldb     #10
        jsr     prc
        lda     dm_i
        cmpa    mt_sel
        bne     shm2
        ldb     #EN_FCOL
        stb     curcol
        adda    #EN_MROW
        ldb     #LNAMEW+CNAMELEN+10
        jsr     invcells
shm2    inc     dm_i
        bra     shm1
shm9    puls    d,x,y,pc

; --- the category ---------------------------------------------------------------
efcat   ldx     #s_fcat_e
        jsr     footer
efc1    lda     #1
        sta     en_cfoc
        jsr     shcat
        jsr     getkey
        cmpa    #K_BRK
        beq     efcx
        cmpa    #K_RIGHT
        beq     efc2
        cmpa    #K_LEFT
        beq     efc3
        cmpa    #K_UP
        beq     efc5
        cmpa    #K_ENTER
        beq     efc6
        cmpa    #K_DOWN
        beq     efc6
        jsr     upcase
        cmpa    #'A'
        blo     efc1
        cmpa    #'Z'
        bhi     efc1
        ldb     en_cat
        jsr     catletter
        sta     en_cat
        bra     efc1
efc2    lda     en_cat
        ldb     #1
        jsr     catstep
        sta     en_cat
        bra     efc1
efc3    lda     en_cat
        ldb     #-1
        jsr     catstep
        sta     en_cat
        bra     efc1
efc5    clr     en_cfoc
        jsr     shcat
        lda     #1
        sta     en_field
        jmp     efl
efc6    clr     en_cfoc
        jsr     shcat
        lda     #3
        sta     en_field
        jmp     efl
efcx    clr     en_cfoc
        jmp     efexit
; shcat: the category, between arrows while it is being chosen, and what
; kind it is
shcat   pshs    d,x
        lda     #EN_CROW
        ldb     #EN_FCOL
        jsr     at
        lda     #'<'
        tst     en_cfoc
        bne     shc1
        lda     #32
shc1    jsr     putc
        lda     en_cat
        ldb     #CNAMELEN
        jsr     prcat
        lda     #'>'
        tst     en_cfoc
        bne     shc2
        lda     #32
shc2    jsr     putc
        ldb     #2
        jsr     spaces
        ldx     #s_spend
        lda     en_cat
        jsr     isinc
        beq     shc3
        ldx     #s_inc
shc3    ldb     #10
        jsr     putsn
        tst     en_cfoc
        beq     shc9
        lda     #EN_CROW
        ldb     #EN_FCOL+1
        stb     curcol
        ldb     #CNAMELEN
        jsr     invcells
shc9    puls    d,x,pc
s_spend fcc     "(spending)"
        fcb     0
s_inc   fcc     "(income)"
        fcb     0

; --- the amount --------------------------------------------------------------------
efamt   ldx     #s_famt
        tst     en_edit
        beq     efa0
        ldx     #s_famte
efa0    jsr     footer
        lda     #EN_AROW
        sta     f_row
        lda     #EN_FCOL
        sta     f_col
        lda     #12
        sta     f_w
        lda     #10
        sta     f_max
        lda     #1
        sta     f_mode
        sta     f_fresh         ; (a figure typed replaces the last amount)
        ldx     #en_abuf
        stx     f_buf
        jsr     shneg
efa1    jsr     edit
        cmpa    #K_BRK
        beq     efexit
        cmpa    #K_UP
        bne     efa2
        lda     #2
        sta     en_field
        jmp     efl
efa2    cmpa    #K_ENTER
        bne     efa1
        clr     en_neg          ; a - in front: the other way
        ldx     #en_abuf
        lda     ,x
        cmpa    #'-'
        bne     efa2b
        inc     en_neg
        leax    1,x
efa2b   jsr     parsamt
        bcc     efa3
        ldx     #s_badamt
        jsr     status
        bra     efa1
efa3    jsr     ensave
        bcs     efa1
        tst     en_edit
        bne     efexit
        jsr     enclear         ; the next one: the same date
        jsr     shpay
        jsr     shamt
        jsr     shrecent
        jmp     efl
shamt   pshs    d,x
        lda     #EN_AROW
        ldb     #EN_FCOL
        jsr     at
        ldx     #en_abuf
        ldb     #12
        jsr     putsn
        puls    d,x,pc

; ensave: the transaction stored (pamt the amount); carry set if not
ensave  lda     en_cat          ; a category that is there
        jsr     catp
        tst     C_TYPE,x
        bpl     ens0
        ldx     #s_needcat
        jsr     status
        orcc    #1
        rts
ens0    tst     en_pbuf
        bne     ens0b
        ldx     #s_needpay
        jsr     status
        orcc    #1
        rts
ens0b   ldd     en_pay          ; the same as one there already?
        cmpd    #$FFFF
        beq     ens1
        jsr     dupchk
        bcc     ens1
        ldx     #s_dup
        jsr     ask
        bcc     ens1
        orcc    #1
        rts
ens1    ldd     nrec            ; room?
        cmpd    #MAXREC
        blo     ens1b
        tst     en_edit
        bne     ens1b
        ldx     #s_full
        jsr     status
        orcc    #1
        rts
ens1b   ldd     en_pay          ; the payee: made, or brought up to date
        cmpd    #$FFFF
        bne     ens2
        ldx     #PAYB
ens1c   clr     ,x+
        cmpx    #PAYB+PAYLEN
        blo     ens1c
        ldx     #en_pbuf
        ldu     #PAYB
        jsr     strcpy
        jsr     addpay
        bcc     ens1d
        ldx     #s_payfull
        jsr     status
        orcc    #1
        rts
ens1d   std     en_pay
        bra     ens3
ens2    jsr     getpay
ens3    lda     en_cat
        sta     PAYB+P_CAT
        tst     en_neg          ; (a refund is not what it usually is)
        bne     ens3a
        ldd     pamt
        std     PAYB+P_AMT
        lda     pamt+2
        sta     PAYB+P_AMT+2
        ldd     en_date
        andb    #31
        stb     PAYB+P_DAY
        ldd     en_date         ; its last entry (recurring ones count on
        cmpd    PAYB+P_LAST     ;   from it)
        bls     ens3a
        std     PAYB+P_LAST
ens3a   ldd     PAYB+P_USES
        addd    #1
        beq     ens3b
        std     PAYB+P_USES
ens3b   ldd     en_pay
        jsr     putpay
        tst     en_edit         ; changing: the old one goes first
        beq     ens4
        ldd     en_idx
        jsr     delrec
ens4    ldd     en_date
        std     REC+R_DATE
        jsr     encatb
        sta     REC+R_CAT
        ldd     pamt
        std     REC+R_AMT
        lda     pamt+2
        sta     REC+R_AMT+2
        ldd     en_pay
        std     REC+R_PAY
        jsr     insrec
        std     en_idx
        lda     #1
        sta     en_saved
        sta     en_dset
        ldu     #en_recent      ; into the recent list (newest first)
        ldb     #32
ens5    lda     31,u            ; (move the four along: from the end)
        sta     39,u
        leau    -1,u
        decb
        bne     ens5
        ldx     #REC
        ldu     #en_recent
        ldb     #8
ens6    lda     ,x+
        sta     ,u+
        decb
        bne     ens6
        lda     en_nrecent
        cmpa    #5
        bhs     ens7
        inc     en_nrecent
ens7    ldx     #s_added
        tst     en_edit
        beq     ens8
        ldx     #s_changed
ens8    jsr     status
        andcc   #$FE
        rts

; dupchk: carry set if a transaction on en_date has payee en_pay and the
; amount pamt (one being changed does not count)
dupchk  pshs    d,x,y
        ldd     en_date
        jsr     lbound
        tfr     d,y
dc1_e     cmpy    nrec
        bhs     dc8
        tst     en_edit
        beq     dc2_e
        cmpy    en_idx
        beq     dc7
dc2_e     tfr     y,d
        jsr     getrec
        ldd     REC+R_DATE
        cmpd    en_date
        bne     dc8
        ldd     REC+R_PAY
        cmpd    en_pay
        bne     dc7
        jsr     encatb
        cmpa    REC+R_CAT
        bne     dc7
        ldd     REC+R_AMT
        cmpd    pamt
        bne     dc7
        lda     REC+R_AMT+2
        cmpa    pamt+2
        bne     dc7
        orcc    #1
        puls    d,x,y,pc
dc7     leay    1,y
        bra     dc1_e
dc8     andcc   #$FE
        puls    d,x,y,pc

; shrecent: the last few entered, under the form
shrecent pshs   d,x,u
        lda     #EN_RROW
        ldb     #ROWS-3
        jsr     clrrows
        tst     en_nrecent
        beq     shr9
        lda     #EN_RROW
        ldb     #1
        jsr     at
        ldx     #s_recent
        jsr     puts
        ldu     #en_recent
        clr     dm_i
shr1    lda     dm_i
        cmpa    en_nrecent
        bhs     shr9
        adda    #EN_RROW+1
        ldb     #1
        jsr     at
        ldx     #REC            ; (as REC, for prtrans)
        ldb     #8
shr2    lda     ,u+
        sta     ,x+
        decb
        bne     shr2
        jsr     prtrans
        inc     dm_i
        bra     shr1
shr9    puls    d,x,u,pc

; prtrans: REC as a line at the cursor: date, payee, category, amount
; (56 columns)
prtrans pshs    d,x,u
        ldd     REC+R_DATE
        jsr     fmtds
        jsr     puts
        lda     #32
        jsr     putc
        ldd     REC+R_PAY
        jsr     payname
        ldx     #PNAME
        ldb     #LNAMEW
        jsr     putsn
        lda     REC+R_CAT
        ldb     #CNAMELEN
        jsr     prcat
        ldx     #ft
        ldu     #REC+R_AMT
        jsr     ld24
        lda     REC+R_CAT       ; spending -, income +; R_NEG the other way
        jsr     isinc
        beq     prt0
        tst     REC+R_CAT
        bpl     prt1
        bra     prt0b
prt0    tst     REC+R_CAT
        bmi     prt1
prt0b   jsr     neg32
prt1    lda     #F_PLUS
        ldb     #10
        jsr     prc
        puls    d,x,u,pc

; encatb: A the category byte the form makes: en_cat, R_NEG if en_neg
encatb  lda     en_cat
        tst     en_neg
        beq     ecb9
        ora     #R_NEG
ecb9    rts

; shneg: what a - in front of the amount does, beside it
shneg   pshs    d,x
        lda     #EN_AROW
        ldb     #EN_FCOL+13
        jsr     at
        ldx     #s_negout
        lda     en_cat
        jsr     isinc
        beq     shn1
        ldx     #s_negin
shn1    ldb     #COLS-EN_FCOL-13
        jsr     putsn
        puls    d,x,pc
s_negout fcc    "(-12.34 for a refund)"
        fcb     0
s_negin fcc     "(-12.34 takes income back)"
        fcb     0

s_edate fcc     "Date"
        fcb     0
s_eday  fcc     "(+ and - change the day)"
        fcb     0
s_epay  fcc     "Payee"
        fcb     0
s_ecat  fcc     "Category"
        fcb     0
s_eamt  fcc     "Amount"
        fcb     0
s_recent fcc    "Entered just now:"
        fcb     0
s_fdate fcc     "{ENTER} next {+}{-} a day {CLEAR} type it {BREAK} done"
        fcb     0
s_fpay_e  fcc     "Type a name {UP}/{DOWN} pick {ENTER} take it {BREAK} done"
        fcb     0
s_fcat_e  fcc     "{<} {>} or type its name {ENTER} next {UP} back"
        fcb     0
s_famt  fcc     "Type the amount {ENTER} save it {UP} back {BREAK} done"
        fcb     0
s_famte fcc     "Type the amount {ENTER} save {UP} back {BREAK} cancel"
        fcb     0
s_badamt fcc    "Type an amount like 12.50 (up to 167,772.15)."
        fcb     0
s_needpay fcc   "Type who was paid, or who paid you."
        fcb     0
s_needcat fcc   "Choose a category."
        fcb     0
s_dup   fcc     "Already there: same day and amount. Again? (Y/N)"
        fcb     0
s_full  fcc     "The ledger is full (60,000 entries)."
        fcb     0
s_payfull fcc   "There is no room for another payee (2,048)."
        fcb     0
s_added fcc     "Added."
        fcb     0
s_changed fcc   "Changed."
        fcb     0
