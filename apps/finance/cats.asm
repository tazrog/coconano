; ===========================================================================
; cats.asm -- the categories (with their monthly budgets) and the payees.
;
; A category in use cannot simply go: its entries move to another one
; first.  A payee renamed to the name of another joins it (a misspelt one
; tidied away); a payee marked to recur (R: monthly, weekly, every two
; weeks, yearly) is one the summary reminds you of when it is due, M enters,
; and the forecast counts (recur.asm).
; ===========================================================================

CL_TOP  equ     2
CL_N    equ     18

; ---------------------------------------------------------------------------
; catscr: C -- the categories
catscr  clr     cs_sel
        clr     cs_top
cs0     jsr     cssums
csd     jsr     csdraw
cs1_c     jsr     csline
        jsr     getkey
        pshs    a
        jsr     csline
        puls    a
        cmpa    #K_BRK
        beq     cs9
        cmpa    #K_UP
        beq     csup
        cmpa    #K_DOWN
        beq     csdn
        jsr     upcase
        cmpa    #'A'
        beq     csadd
        cmpa    #'E'
        beq     csedit
        cmpa    #K_ENTER
        beq     csedit
        cmpa    #'D'
        beq     csdel
        bra     cs1_c
cs9     rts
csup    lda     cs_sel
        beq     cs1_c
        dec     cs_sel
        lda     cs_sel
        cmpa    cs_top
        bhs     cs1_c
        sta     cs_top
        bra     csd
csdn    lda     cs_sel
        inca
        cmpa    ncat
        bhs     cs1_c
        sta     cs_sel
        suba    #CL_N-1
        bls     cs1_c
        cmpa    cs_top
        bls     cs1_c
        sta     cs_top
        bra     csd
csadd   lda     ncat            ; a free slot
        cmpa    #MAXCAT
        bhs     cs1_c
        clra
csa1    jsr     catp
        tst     C_TYPE,x
        bmi     csa2
        inca
        bra     csa1
csa2    sta     cs_cat
        clr     ,x              ; (empty, spending, no budget)
        clr     C_TYPE,x
        clr     C_BUD,x
        clr     C_BUD+1,x
        lda     #1
        sta     cs_new
        jsr     csform
        bcc     csok
        lda     cs_cat          ; (not made after all)
        jsr     catp
        lda     #$FF
        sta     C_TYPE,x
        bra     csd
csedit  ldx     #catord
        ldb     cs_sel
        lda     b,x
        sta     cs_cat
        clr     cs_new
        jsr     csform
        bcs     csd
csok    lda     #1
        sta     catdirty
        sta     dirty
        jsr     sortcats
        bra     cs0
csdel   ldx     #catord
        ldb     cs_sel
        lda     b,x
        sta     cs_cat
        lda     ncat            ; (the last one stays)
        cmpa    #2
        blo     cs1_c
        lda     cs_cat
        jsr     catuses
        ldd     cs_uses
        bne     csd2
        ldx     #s_cdelq
        jsr     ask
        bcs     cs1_c
        bra     csd5
csd2    lda     #ROWS-2         ; in use: where its entries go
        jsr     clrrow
        ldb     #1
        stb     curcol
        ldd     cs_uses
        jsr     prnum
        ldx     #s_cmove
        jsr     puts
        ldx     #s_cmfoot
        jsr     footer
        lda     cs_cat          ; another one, chosen with < >
        ldb     #1
        jsr     catstep
        sta     cs_to
csd3    lda     #ROWS-2
        ldb     #35
        jsr     at
        lda     #'<'
        jsr     putc
        lda     cs_to
        ldb     #CNAMELEN
        jsr     prcat
        lda     #'>'
        jsr     putc
        jsr     getkey
        cmpa    #K_BRK
        beq     csd
        cmpa    #K_ENTER
        beq     csd4
        ldb     #1
        cmpa    #K_RIGHT
        beq     csd3b
        ldb     #-1
        cmpa    #K_LEFT
        bne     csd3
csd3b   lda     cs_to
        jsr     catstep
        cmpa    cs_cat
        bne     csd3c
        jsr     catstep         ; (not itself)
csd3c   sta     cs_to
        bra     csd3
csd4    ldx     #s_moving
        jsr     status
        jsr     catmove
csd5    lda     cs_cat          ; gone
        jsr     catp
        lda     #$FF
        sta     C_TYPE,x
        clr     cs_sel
        clr     cs_top
        bra     csok
s_cdelq fcc     "Delete this category? (Y/N)"
        fcb     0
s_cmove fcc     " entries use it. Move them to"
        fcb     0
s_cmfoot fcc    "{<} {>} choose {ENTER} move them {BREAK} cancel"
        fcb     0
s_moving fcc    "Moving..."
        fcb     0

; catuses: cs_uses the transactions in category A
catuses pshs    d,x,y
        sta     cs_c
        ldd     #0
        std     cs_uses
        tfr     d,y
        jsr     recad
cu1     cmpy    nrec
        bhs     cu9_c
        XRDA       
        XRDA       
        XRDA                    ; the category
        cmpa    cs_c
        bne     cu2
        ldd     cs_uses
        addd    #1
        std     cs_uses
cu2     XRDA       
        XRDA       
        XRDA       
        XRDA       
        XRDA       
        leay    1,y
        bra     cu1
cu9_c     puls    d,x,y,pc

; catmove: every transaction and payee in cs_cat moved to cs_to
catmove pshs    d,x,y
        ldy     #0
cm1     cmpy    nrec
        bhs     cm4
        tfr     y,d
        jsr     getrec
        lda     REC+R_CAT
        anda    #MAXCAT-1
        cmpa    cs_cat
        bne     cm2
        lda     REC+R_CAT       ; (R_NEG kept)
        anda    #R_NEG
        ora     cs_to
        sta     REC+R_CAT
        tfr     y,d
        jsr     putrec
        ldd     REC+R_DATE
        jsr     markyr
cm2     leay    1,y
        bra     cm1
cm4     ldy     #0              ; and the payees'
cm5     cmpy    npay
        bhs     cm9
        tfr     y,d
        jsr     getpay
        lda     PAYB+P_CAT
        cmpa    cs_cat
        bne     cm6
        lda     cs_to
        sta     PAYB+P_CAT
        tfr     y,d
        jsr     putpay
cm6     leay    1,y
        bra     cm5
cm9     puls    d,x,y,pc

; cssums: cs_mon this month's totals and cattot the year's so far
cssums  ldd     workdate
        jsr     dunpack
        lda     dm
        ldb     dy
        jsr     monthsum
        ldx     #cattot
        ldu     #cs_mon
csu1    ldd     ,x++
        std     ,u++
        cmpx    #cattot+4*MAXCAT
        blo     csu1
        ldd     workdate
        jsr     dunpack
        lda     #1
        sta     dm
        sta     dd
        jsr     dpack
        std     d_from
        ldd     workdate
        jsr     dunpack
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        jmp     sumrange

; csdraw: the list of categories
csdraw  lda     #T_CAT
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_cshead
        jsr     puts
        lda     #1
        jsr     invrow
        clr     cs_r
csd1    lda     cs_r
        cmpa    #CL_N
        bhs     csd8
        adda    cs_top
        cmpa    ncat
        bhs     csd8
        ldx     #catord
        lda     a,x
        sta     cs_c
        lda     cs_r
        adda    #CL_TOP
        ldb     #1
        jsr     at
        lda     cs_c
        ldb     #CNAMELEN
        jsr     prcat
        ldx     #s_spending
        lda     cs_c
        jsr     isinc
        beq     csd1b
        ldx     #s_income
csd1b   ldb     #9
        jsr     putsn
        lda     cs_c            ; the budget
        jsr     catp
        ldd     C_BUD,x
        bne     csd1c
        ldx     #s_dash
        ldb     #7
        jsr     putsr
        bra     csd1d
csd1c   std     pn32+2
        ldd     #0
        std     pn32
        ldx     #pn32
        ldd     #100
        jsr     mulw
        lda     #F_WHOLE
        ldb     #7
        jsr     prc
csd1d   lda     cs_c            ; this month, this year
        ldb     #4
        mul
        ldx     #cs_mon
        abx
        clra
        ldb     #10
        jsr     prc
        lda     cs_c
        ldb     #4
        mul
        ldx     #cattot
        abx
        clra
        ldb     #11
        jsr     prc
        inc     cs_r
        bra     csd1
csd8    ldx     #s_csfoot
        jsr     footer
        rts
s_cshead fcc    "Category    Kind      Budget     Month       Year"
        fcb     0
s_spending fcc  "Spending"
        fcb     0
s_dash  fcc     "-"
        fcb     0
s_csfoot fcc    "{A}dd  {E}dit  {D}elete  {UP}/{DOWN} move  {BREAK} back"
        fcb     0

; csline: the lit category's light turned over
csline  lda     cs_sel
        suba    cs_top
        adda    #CL_TOP
        clr     curcol
        ldb     #COLS
        jmp     invcells

; csform: category cs_cat's name, kind and budget asked for on rows 20-22;
; carry set if BREAK
csform  lda     cs_cat
        jsr     catp
        stx     cs_p
        ldu     #ebuf           ; the name
        ldb     #CNAMELEN-1
        jsr     strcpyn
        lda     #ROWS-4
        ldb     #ROWS-2
        jsr     clrrows
        lda     #ROWS-4
        ldb     #1
        jsr     at
        ldx     #s_cfname
        jsr     puts
        ldx     #s_cfoot1
        jsr     footer
        lda     #ROWS-4
        sta     f_row
        lda     #15
        sta     f_col
        lda     #CNAMELEN
        sta     f_w
        lda     #CNAMELEN-1
        sta     f_max
        clr     f_mode
        clr     f_fresh
        ldx     #ebuf
        stx     f_buf
csf1    jsr     edit
        cmpa    #K_BRK
        beq     csfx
        cmpa    #K_ENTER
        bne     csf1
        tst     ebuf
        beq     csf1
        ldx     cs_p            ; the kind
        lda     C_TYPE,x
        sta     cs_kind
        lda     #ROWS-3
        ldb     #1
        jsr     at
        ldx     #s_cfkind
        jsr     puts
csf2    lda     #ROWS-3
        ldb     #15
        jsr     at
        lda     #'<'
        jsr     putc
        ldx     #s_spending
        tst     cs_kind
        beq     csf2b
        ldx     #s_income
csf2b   ldb     #9
        jsr     putsn
        lda     #'>'
        jsr     putc
        jsr     getkey
        cmpa    #K_BRK
        beq     csfx
        cmpa    #K_ENTER
        beq     csf3
        cmpa    #K_LEFT
        beq     csf2c
        cmpa    #K_RIGHT
        bne     csf2
csf2c   lda     cs_kind
        eora    #1
        sta     cs_kind
        bra     csf2
csf3    lda     #ROWS-2         ; the budget, whole dollars a month
        ldb     #1
        jsr     at
        ldx     #s_cfbud
        jsr     puts
        ldx     cs_p
        ldd     C_BUD,x
        clr     abuf
        beq     csf3b
        std     pn32+2
        ldd     #0
        std     pn32
        ldx     #pn32
        jsr     fmtw
        ldu     #abuf
        jsr     strcpy
csf3b   lda     #ROWS-2
        sta     f_row
        lda     #31
        sta     f_col
        lda     #8
        sta     f_w
        lda     #6
        sta     f_max
        lda     #1
        sta     f_mode
        sta     f_fresh
        ldx     #abuf
        stx     f_buf
csf4    jsr     edit
        cmpa    #K_BRK
        beq     csfx
        cmpa    #K_ENTER
        bne     csf4
        ldd     #0
        std     cs_bud
        tst     abuf
        beq     csf5
        ldx     #abuf
        jsr     parsamt
        bcs     csf4
        ldx     #ft             ; cents to whole dollars
        ldu     #pamt
        jsr     ld24
        ldd     #100
        jsr     divw
        ldd     ft              ; (no more than 65,535 a month)
        bne     csf4
        ldd     ft+2
        std     cs_bud
csf5    ldx     cs_p            ; all of it kept
        ldu     #ebuf
        ldb     #CNAMELEN
csf6    lda     ,u+
        sta     ,x+
        beq     csf7
        decb
        bne     csf6
csf7    ldx     cs_p
        lda     cs_kind
        sta     C_TYPE,x
        ldd     cs_bud
        std     C_BUD,x
        andcc   #$FE
        rts
csfx    orcc    #1
        rts
s_cfname fcc    "Name"
        fcb     0
s_cfkind fcc    "Kind"
        fcb     0
s_cfbud fcc     "Budget a month (none: blank)"
        fcb     0
s_cfoot1 fcc    "{ENTER} next  {<} {>} change the kind  {BREAK} cancel"
        fcb     0

; ---------------------------------------------------------------------------
; payscr: P -- the payees, by name
payscr  clr     ps_sel
        clr     ps_sel+1
        clr     ps_top
        clr     ps_top+1
ps0     jsr     paysort
psd     jsr     psdraw
ps1_c     jsr     psline
        jsr     getkey
        pshs    a
        jsr     psline
        puls    a
        cmpa    #K_BRK
        beq     ps9_c
        cmpa    #K_UP
        beq     psup
        cmpa    #K_DOWN
        beq     psdn
        cmpa    #K_SUP
        beq     pspu
        cmpa    #K_SDOWN
        beq     pspd
        jsr     upcase
        cmpa    #'R'
        beq     psrep
        cmpa    #'E'
        beq     psedit
        cmpa    #K_ENTER
        beq     psedit
        cmpa    #'D'
        beq     psdel
        bra     ps1_c
ps9_c     rts
psup    ldd     ps_sel
        beq     ps1_c
        subd    #1
        bra     psmv
psdn    ldd     ps_sel
        addd    #1
        cmpd    ps_n
        bhs     ps1_c
        bra     psmv
pspu    ldd     ps_sel
        subd    #CL_N
        bcc     psmv
        ldd     #0
        bra     psmv
pspd    ldd     ps_sel
        addd    #CL_N
        cmpd    ps_n
        blo     psmv
        ldd     ps_n
        subd    #1
        bcc     psmv
        ldd     #0
psmv    std     ps_sel
        cmpd    ps_top          ; in view?
        bhs     psm1
        std     ps_top
        bra     psd
psm1    ldd     ps_top
        addd    #CL_N-1
        cmpd    ps_sel
        bhs     ps1_c
        ldd     ps_sel
        subd    #CL_N-1
        std     ps_top
        bra     psd
; R: how payee lit recurs -- chosen with the arrows (or R again), then the
; date its next payment is due, so the summary's reminder and M know when
; to offer it: a monthly one takes its day of the month (P_DAY) from it, a
; weekly or two-weekly one counts on from it (P_LAST is set 7 or 14 days
; before, as if that were its last entry) and a yearly one takes its month
; and day.  The date offered is where it would fall as things stand.
psrep   jsr     pscur
        bcs     ps1_c
        std     ps_p
        jsr     getpay
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        cmpa    #RP_YR
        bls     prp0
        clra
prp0    sta     rp_k
prp1    lda     #ROWS-3         ; the kind
        jsr     clrrow
        lda     #ROWS-3
        ldb     #1
        jsr     at
        ldx     #s_rqq
        jsr     puts
        lda     #1
        sta     inv
        lda     rp_k
        ldb     #13
        mul
        ldx     #s_rqk
        abx
        jsr     puts
        clr     inv
        ldx     #s_rqfoot
        jsr     footer
prp1k   jsr     getkey
        jsr     upcase
        cmpa    #K_BRK
        beq     prpx
        cmpa    #K_ENTER
        beq     prp3
        cmpa    #'R'
        beq     prp2r
        cmpa    #K_RIGHT
        beq     prp2r
        cmpa    #K_UP
        beq     prp2r
        cmpa    #K_LEFT
        beq     prp2l
        cmpa    #K_DOWN
        beq     prp2l
        bra     prp1k
prp2r   lda     rp_k
        inca
        cmpa    #RP_YR
        bls     prp2s
        clra
prp2s   sta     rp_k
        bra     prp1
prp2l   lda     rp_k
        deca
        bpl     prp2s
        lda     #RP_YR
        bra     prp2s
prpx    lda     #ROWS-3
        jsr     clrrow
        lda     #ROWS-2
        jsr     clrrow
        jmp     psd

prp3    lda     rp_k            ; not recurring: nothing to ask
        lbeq    prp8
        jsr     rpdef           ; the date it would be due
        jsr     fmtdate
        ldu     #ebuf
        jsr     strcpy
        lda     #1
        sta     f_fresh
prp3d   lda     #ROWS-3
        jsr     clrrow
        lda     #ROWS-3
        ldb     #1
        jsr     at
        ldx     #s_rqd
        jsr     puts
        lda     #ROWS-3
        sta     f_row
        lda     #20
        sta     f_col
        lda     #12
        sta     f_w
        lda     #10
        sta     f_max
        lda     #2
        sta     f_mode
        ldx     #ebuf
        stx     f_buf
        ldx     #s_rqdfoot
        jsr     footer
prp4    jsr     dedit           ; (the arrows: + - a day, > < a month)
        cmpa    #K_BRK
        beq     prpx
        cmpa    #'+'
        beq     prp5a
        cmpa    #'-'
        beq     prp5b
        cmpa    #'>'
        beq     prp5c
        cmpa    #'<'
        beq     prp5d
        cmpa    #K_ENTER
        beq     prp6
        bra     prp4
prp5a   lda     #1
        bra     prp5
prp5b   lda     #-1
        bra     prp5
prp5c   lda     #2              ; a month on
        bra     prp5
prp5d   lda     #-2             ; a month back
prp5    sta     dsx
        ldd     workdate
        std     refdate
        ldx     #ebuf
        jsr     parsdate
        bcs     prpbad
        jsr     dstep           ; (the month's own length, leap years)
        bcs     prp4
        jsr     fmtdate
        ldu     #ebuf
        jsr     strcpy
        lda     #1
        sta     f_fresh
        lda     #ROWS-2
        jsr     clrrow
        bra     prp4
prpbad  ldx     #s_baddate
        jsr     status
        bra     prp4

prp6    ldd     workdate
        std     refdate
        ldx     #ebuf
        jsr     parsdate
        bcs     prpbad
        std     rp_d
        jsr     dunpack
        lda     rp_k
        cmpa    #RP_MON
        bne     prp6w
        lda     dd              ; monthly: its day, and due on from
        sta     PAYB+P_DAY      ;   the day before it
        lda     #-1
        sta     dsx
        ldd     rp_d
        jsr     dstep
        lbcs    prpbad
        std     PAYB+P_THRU
        bra     prp9
prp6w   cmpa    #RP_YR
        beq     prp6y
        ldb     #7              ; weekly, two-weekly: 7 or 14 days before
        cmpa    #RP_2WK
        bne     prp6a
        ldb     #14
prp6a   stb     rp_n
        lda     #-1
        sta     dsx
        ldd     rp_d
prp7    jsr     dstep
        bcs     prpbad
        dec     rp_n
        bne     prp7
        std     PAYB+P_LAST
        std     PAYB+P_THRU     ; (its dates on from it)
        bra     prp9
prp6y   lda     dy              ; yearly: the same day a year before
        beq     prpbad
        deca
        sta     dy
        jsr     dim             ; (29 February: the 28th)
        cmpa    dd
        bhs     prp6z
        sta     dd
prp6z   jsr     dpack
        std     PAYB+P_LAST
        std     PAYB+P_THRU     ; (due after a year before it)
        bra     prp9
prp8    ldd     #0              ; not recurring: nothing settled
        std     PAYB+P_THRU
prp9    lda     rp_k            ; (and none taken off M's list)
        sta     PAYB+P_FLAG
        ldd     ps_p
        jsr     putpay
        jmp     prpx

; rpdef: D the date payee PAYB (repeating as rp_k) would next be due, as it
; stands: in the work month for a monthly one, on from its last entry for a
; weekly or two-weekly one (the first in the work month or after), its
; month and day this year for a yearly one; the work date if there is
; nothing to go by.
rpdef   lda     rp_k
        cmpa    #RP_MON
        beq     rpd_m
        cmpa    #RP_YR
        beq     rpd_y
        ldd     PAYB+P_LAST     ; weekly, two-weekly
        beq     rpd_w
        pshs    d
        ldd     workdate        ; (the 1st of the work month)
        jsr     dunpack
        lda     #1
        sta     dd
        jsr     dpack
        std     rp_d
        ldb     #7
        lda     rp_k
        cmpa    #RP_2WK
        bne     rpd1
        ldb     #14
rpd1    stb     rp_n
        puls    d
rpd2    pshs    d
        lda     rp_n
        sta     da_n
        puls    d
        pshs    d
        jsr     dadd
        cmpd    ,s++            ; (past the dates there are)
        bls     rpd_w
        cmpd    rp_d
        blo     rpd2
        rts
rpd_w   ldd     workdate
        rts
rpd_m   ldd     workdate        ; monthly: its day in the work month
        jsr     dunpack
        lda     PAYB+P_DAY
        beq     rpd_m2          ; (none yet: the work date)
        jsr     dim
        cmpa    PAYB+P_DAY
        bls     rpd_m1
        lda     PAYB+P_DAY
rpd_m1  sta     dd
rpd_m2  jmp     dpack
rpd_y   ldd     PAYB+P_LAST     ; yearly: its month and day this year
        beq     rpd_w
        jsr     dunpack
        lda     dm
        ldb     dd
        pshs    d
        ldd     workdate
        jsr     dunpack
        puls    d
        sta     dm
        stb     dd
        jsr     dim
        cmpa    dd
        bhs     rpd_m2
        sta     dd
        jmp     dpack
s_rqq   fcc     "Repeats: "
        fcb     0
s_rqk   fcc     " Not at all "          ; RP_NONE (13 bytes each)
        fcb     0
        fcc     " Monthly    "          ; RP_MON
        fcb     0
        fcc     " Weekly     "          ; RP_WK
        fcb     0
        fcc     " Every 2 wks"          ; RP_2WK
        fcb     0
        fcc     " Yearly     "          ; RP_YR
        fcb     0
s_rqd   fcc     "Next payment due:"
        fcb     0
s_rqfoot fcc    "{ARROWS} or {R} change it {ENTER} next {BREAK} cancel"
        fcb     0
s_rqdfoot fcc   "{ENTER} keep this date {ARROWS} day/month {BREAK} cancel"
        fcb     0
psedit  jsr     pscur
        bcs     ps1_c
        std     ps_p
        jsr     psform
        bra     ps0
psdel   jsr     pscur
        bcs     ps1_c
        std     ps_p
        jsr     payuses
        ldd     cs_uses
        beq     psdl1
        ldx     #s_pinuse
        jsr     status
        jsr     getkey
        bra     psd
psdl1   ldx     #s_pdelq
        jsr     ask
        bcs     psd
        ldd     ps_p            ; gone: an empty name
        jsr     getpay
        clr     PAYB
        jsr     putpay
        ldd     ps_sel
        beq     ps0
        subd    #1
        std     ps_sel
        bra     ps0
s_pinuse fcc    "It has entries. Rename it as another to join them."
        fcb     0
s_pdelq fcc     "Delete this payee? (Y/N)"
        fcb     0

; pscur: D the payee lit; carry set if there are none
pscur   ldd     ps_n
        beq     psc9
        ldd     ps_sel
        addd    ps_skip
        jsr     lstget
        andcc   #$FE
        rts
psc9    orcc    #1
        rts

; paysort: the payees by name in the list ($80000); the deleted ones (an
; empty name, first in the order) passed over: ps_skip of them, ps_n left
paysort pshs    d,x,y,u
        ldx     #s_sorting
        jsr     status
        ldd     npay
        std     nres
        lda     #1
        sta     rs_pay
        lda     #3
        sta     rs_kb
        ldd     nres
        beq     pso2
        lda     #4              ; (by payee)
        sta     sortmode
        jsr     rsround
        clr     sortmode
pso2    clr     rs_pay
        ldd     #0              ; the deleted ones
        std     ps_skip
pso3    ldd     ps_skip
        cmpd    npay
        bhs     pso4
        jsr     lstget
        jsr     payname
        tst     PNAME
        bne     pso4
        ldd     ps_skip
        addd    #1
        std     ps_skip
        bra     pso3
pso4    ldd     npay
        subd    ps_skip
        std     ps_n
        ldd     ps_sel
        cmpd    ps_n
        blo     pso9
        ldd     #0
        std     ps_sel
        std     ps_top
pso9    puls    d,x,y,u,pc

; psdraw: the payees in view
psdraw  lda     #T_PAY
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_pshead
        jsr     puts
        lda     #1
        jsr     invrow
        clr     cs_r
psd1    lda     cs_r
        cmpa    #CL_N
        bhs     psd8
        clra
        ldb     cs_r
        addd    ps_top
        cmpd    ps_n
        bhs     psd8
        addd    ps_skip
        jsr     lstget
        std     nd_p            ; (for prrep)
        jsr     getpay
        lda     cs_r
        adda    #CL_TOP
        ldb     #1
        jsr     at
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
        ldb     #2
        jsr     spaces
        jsr     prrep
        inc     cs_r
        bra     psd1
psd8    ldd     ps_n
        bne     psd9
        lda     #CL_TOP+1
        ldb     #3
        jsr     at
        ldx     #s_nopay
        jsr     puts
psd9    ldx     #s_psfoot
        jsr     footer
        rts
s_pshead fcc    "Payee              Category          Last  Repeats"
        fcb     0
s_nopay fcc     "No payees yet: they come as entries are added."
        fcb     0
s_psfoot fcc    "{E}dit {R}epeats {D}elete {SHIFT-UP/DN} page {BREAK} back"
        fcb     0

; psline: the lit payee's light turned over
psline  ldd     ps_n
        beq     psl9
        ldd     ps_sel
        subd    ps_top
        tfr     b,a
        adda    #CL_TOP
        clr     curcol
        ldb     #COLS
        jsr     invcells
psl9    rts

; payuses: cs_uses the transactions with payee ps_p
payuses pshs    d,x,y
        ldd     #0
        std     cs_uses
        tfr     d,y
        jsr     recad
pu1     cmpy    nrec
        bhs     pu9
        ldb     #6
pu2     XRDA       
        decb
        bne     pu2
        XRDA       
        XRDB       
        cmpd    ps_p
        bne     pu3
        ldd     cs_uses
        addd    #1
        std     cs_uses
pu3     leay    1,y
        bra     pu1
pu9     puls    d,x,y,pc

; psform: payee ps_p's name and usual category changed (rows 20-22).  A name
; that another payee has joins the two.
psform  ldd     ps_p
        jsr     getpay
        ldx     #PAYB
        ldu     #ebuf
        jsr     strcpy
        lda     PAYB+P_CAT
        sta     cs_to
        lda     #ROWS-4
        ldb     #ROWS-2
        jsr     clrrows
        lda     #ROWS-4
        ldb     #1
        jsr     at
        ldx     #s_cfname
        jsr     puts
        ldx     #s_pfoot
        jsr     footer
        lda     #ROWS-4
        sta     f_row
        lda     #15
        sta     f_col
        lda     #NAMELEN+1
        sta     f_w
        lda     #NAMELEN-1
        sta     f_max
        clr     f_mode
        clr     f_fresh
        ldx     #ebuf
        stx     f_buf
pf1_c     jsr     edit
        cmpa    #K_BRK
        beq     pf9
        cmpa    #K_ENTER
        bne     pf1_c
        tst     ebuf
        beq     pf1_c
        lda     #ROWS-3         ; the category
        ldb     #1
        jsr     at
        ldx     #s_ecat
        jsr     puts
pf2     lda     #ROWS-3
        ldb     #15
        jsr     at
        lda     #'<'
        jsr     putc
        lda     cs_to
        ldb     #CNAMELEN
        jsr     prcat
        lda     #'>'
        jsr     putc
        jsr     getkey
        cmpa    #K_BRK
        beq     pf9
        cmpa    #K_ENTER
        beq     pf3
        ldb     #1
        cmpa    #K_RIGHT
        beq     pf2b
        ldb     #-1
        cmpa    #K_LEFT
        beq     pf2b
        jsr     upcase
        cmpa    #'A'
        blo     pf2
        cmpa    #'Z'
        bhi     pf2
        ldb     cs_to
        jsr     catletter
        sta     cs_to
        bra     pf2
pf2b    lda     cs_to
        jsr     catstep
        sta     cs_to
        bra     pf2
pf3     ldx     #ebuf           ; another payee's name?
        jsr     findpay
        bcs     pf5
        cmpd    ps_p
        beq     pf5
        std     ps_into
        ldx     #s_pjoin
        jsr     ask
        bcs     pf9
        ldx     #s_moving
        jsr     status
        jsr     payjoin
        rts
pf5     ldd     ps_p            ; just changed
        jsr     getpay
        ldx     #ebuf
        ldu     #PAYB
        ldb     #NAMELEN-1
        jsr     strcpyn
        lda     cs_to
        sta     PAYB+P_CAT
        ldd     ps_p
        jsr     putpay
pf9     rts
s_pfoot fcc     "{ENTER} next {<} {>} or letters: category {BREAK} cancel"
        fcb     0
s_pjoin fcc     "Another payee has that name. Join the two? (Y/N)"
        fcb     0

; payjoin: every transaction of payee ps_p given to ps_into, and ps_p gone
payjoin pshs    d,x,y
        ldy     #0
pj1     cmpy    nrec
        bhs     pj4
        tfr     y,d
        jsr     getrec
        ldd     REC+R_PAY
        cmpd    ps_p
        bne     pj2
        ldd     ps_into
        std     REC+R_PAY
        tfr     y,d
        jsr     putrec
        ldd     REC+R_DATE
        jsr     markyr
pj2     leay    1,y
        bra     pj1
pj4     ldd     ps_p            ; their counts together, the later
        jsr     getpay          ;   last entry
        ldd     PAYB+P_LAST
        std     ps_last
        ldd     PAYB+P_USES
        std     cs_uses
        clr     PAYB
        jsr     putpay
        ldd     ps_into
        jsr     getpay
        ldd     PAYB+P_USES
        addd    cs_uses
        bcc     pj5
        ldd     #$FFFF
pj5     std     PAYB+P_USES
        ldd     ps_last
        cmpd    PAYB+P_LAST
        bls     pj6
        std     PAYB+P_LAST
pj6
        ldd     ps_into
        jsr     putpay
        puls    d,x,y,pc
