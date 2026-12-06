; ===========================================================================
; report.asm -- the charts and tables.
;
;   1  income and spending month by month through a year (bars), the year's
;      totals, its best and worst months, and how it compares with the year
;      before
;   2  spending (or income) by category for a month or a year (bars, each
;      with its share, and the budget marked)
;   3  the forecast: the recurring entries over the next twelve months
;      (bars, a table with the running total, and what is due soon)
;   4  the budget table: each category's budget, this month, what is left
;      and the year so far
;   5  the recurring payments: what is due in the 30 days from the work
;      date, and every recurring payee with when it is next due
;   6  trends: a month against last month and the usual month, the year
;      so far and where it is heading, and the categories that moved most
;   7  spending (or income) by payee for a month, a year or all time
;      (payrep.asm)
;
; Every figure is summed from the transactions when the report is drawn
; (a month is a binary search and one pass along it), so nothing is kept
; that could fall out of step with them.
; ===========================================================================

; reports: R -- the menu
reports lda     #T_REP
        jsr     ttl
        ldx     #rpmenu
        lda     #3
rpm1    ldb     #4
        jsr     at
        jsr     puts
        adda    #2
        tst     ,x
        bne     rpm1
        ldx     #s_rpfoot
        jsr     footer
rpm2    jsr     getkey
        cmpa    #K_BRK
        beq     rpm9
        suba    #'1'
        cmpa    #6
        bhi     rpm2
        lsla
        ldx     #rptab
        jsr     [a,x]
        bra     reports
rpm9    rts
rptab   fdb     rpmonths,rpcats,rpfcast,rpbudget,rprecur,rptrend,rppay
rpmenu  fcc     "1  Income and spending, month by month"
        fcb     0
        fcc     "2  Spending or income by category"
        fcb     0
        fcc     "3  Forecast: the recurring entries, a year on"
        fcb     0
        fcc     "4  The budgets: this month and the year so far"
        fcb     0
        fcc     "5  Recurring payments: what is due, 30 days on"
        fcb     0
        fcc     "6  Trends: this month against the usual one"
        fcb     0
        fcc     "7  By payee: a month, a year or all time"
        fcb     0,0
s_rpfoot fcc    "{1}-{7} a report  {BREAK} back"
        fcb     0

; rpstart: the work date's month and year into rp_m, rp_y
rpstart ldd     workdate
        jsr     dunpack
        lda     dm
        sta     rp_m
        lda     dy
        sta     rp_y
        rts

; ---------------------------------------------------------------------------
; the bar chart: ch_n groups of two bars (ch_in solid, ch_out shaded),
; plotted from x ch_x, ch_w dots a group, from y ch_top ch_h high
;
barchart pshs   d,x,y,u
        ldx     #ch_max         ; the biggest
        jsr     clr32
        clr     ch_i
bc1     lda     ch_i
        cmpa    ch_n
        bhs     bc1e
        lsla
        lsla
        ldx     #ch_in
        leau    a,x
        jsr     bcmax
        leau    48,u
        jsr     bcmax
        inc     ch_i
        bra     bc1
bc1e        jsr     nicemax
        lda     ch_top          ; the axes
        adda    ch_h
        sta     ch_base
        lda     ch_h
        inca
        sta     gh
        lda     ch_x
        deca
        ldb     ch_top
        jsr     vline
        lda     ch_n
        ldb     ch_w
        mul
        incb
        stb     gw
        stb     ch_span
        lda     ch_x
        deca
        ldb     ch_base
        jsr     hline
        lda     ch_span         ; the lines at the top and half way
        deca
        sta     gw
        lda     ch_x
        ldb     ch_top
        jsr     dotline
        lda     ch_span
        deca
        sta     gw
        lda     ch_h
        lsra
        adda    ch_top
        tfr     a,b
        lda     ch_x
        jsr     dotline
        jsr     axislbl
        clr     ch_i            ; the bars
bc2     lda     ch_i
        cmpa    ch_n
        bhs     bc9
        ldb     ch_w
        mul
        addb    ch_x
        incb
        stb     ch_bx
        lda     ch_w
        suba    #4
        lsra
        sta     ch_bw
        ldb     ch_i            ; the income
        lslb
        lslb
        ldx     #ch_in
        abx
        ldy     #P_SOLID
        SETGC   C_IN
        jsr     onebar
        SETGC   C_TEXT
        lda     ch_bx
        adda    ch_bw
        sta     ch_bx
        ldb     ch_i            ; the spending
        lslb
        lslb
        ldx     #ch_out
        abx
        ldy     #P_HALF
        jsr     onebar
        inc     ch_i
        bra     bc2
bc9     puls    d,x,y,u,pc

; bcmax: ch_max = [U] if that is more
bcmax   ldx     #ch_max
        jsr     cmp32s
        bcc     bm9
        jsr     cpy32
bm9     rts

; onebar: the value [X] as a bar at ch_bx, ch_bw wide, pattern Y
onebar  tst     ,x
        bmi     ob9
        jsr     iszero32
        beq     ob9
        ldu     #ch_max
        clra
        ldb     ch_h
        jsr     scale
        cmpd    #0
        bne     ob1
        ldb     #1              ; (something shows)
ob1     cmpb    ch_h
        bls     ob2
        ldb     ch_h
ob2     stb     gh
        lda     ch_base
        suba    gh
        sta     gy
        lda     ch_bx
        sta     gx
        lda     ch_bw
        sta     gw
        sty     gpat
        jsr     fill
ob9     rts

; nicemax: ch_max made a round figure above it (1, 2 or 5 of a power of
; ten dollars, $10 at least), in cents
nicemax pshs    d,x,u
        ldx     #ch_max
        ldd     #100
        jsr     divw
        ldu     #nicet
nm1     exg     x,u
        jsr     cmp32u          ; nice >= max?
        exg     x,u
        bhs     nm2
        cmpu    #nicet+4*18
        bhs     nm2
        leau    4,u
        bra     nm1
nm2     jsr     cpy32
        ldd     #100
        jsr     mulw
        puls    d,x,u,pc
nicet   fdb     0,10,0,20,0,50,0,100,0,200,0,500,0,1000,0,2000,0,5000
        fdb     0,10000,0,20000,0,50000,1,$86A0,3,$0D40,7,$A120
        fdb     $F,$4240,$1E,$8480,$4C,$4B40,$98,$9680

; axislbl: the scale's figures left of the axis: the top, half and 0
axislbl pshs    d,x
        lda     ch_x
        jsr     div5
        deca
        sta     ch_lw           ; the columns they have
        lda     ch_top
        lsra
        lsra
        lsra
        clrb
        jsr     at
        ldx     #ch_max
        lda     #F_SHORT
        ldb     ch_lw
        jsr     prc
        lda     ch_h
        lsra
        adda    ch_top
        lsra
        lsra
        lsra
        clrb
        jsr     at
        ldx     #ft
        ldu     #ch_max
        jsr     cpy32
        ldd     #2
        jsr     divw
        lda     #F_SHORT
        ldb     ch_lw
        jsr     prc
        lda     ch_base
        lsra
        lsra
        lsra
        clrb
        jsr     at
        ldx     #s_zero
        ldb     ch_lw
        jsr     putsr
        puls    d,x,pc
s_zero  fcc     "0"
        fcb     0

; monlabels: the months' names under the groups on row ch_lrow, from month
; A year B (ch_first), every ch_lstep'th one
monlabels pshs  d,x
        ldd     ch_first
        std     ml_m
        clr     ch_i
ml1     lda     ch_i
        cmpa    ch_n
        bhs     ml9
        ldb     ch_w            ; the middle of the group, less half
        mul                     ;   the name (placed by the dot)
        addb    ch_x
        lda     ch_w
        lsra
        pshs    a
        addb    ,s+
        subb    #7
        stb     pcx
        lda     ch_lrow
        sta     currow
        inc     pxmode
        lda     ml_m
        jsr     prmon
        clr     pxmode
        lda     ml_m
        ldb     ml_y
        jsr     mnext
        sta     ml_m
        stb     ml_y
        inc     ch_i
        bra     ml1
ml9     puls    d,x,pc

; rphead: row 1: the heading at X, then the legend
rphead  pshs    d,x
        lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        jsr     puts
        SETTF   C_TEXT
        jsr     legend
        puls    d,x,pc

; ---------------------------------------------------------------------------
; 1: income and spending month by month through year rp_y
rpmonths jsr    rpstart
rmo0    lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_r1h
        SETTF   C_HEAD
        jsr     puts
        lda     rp_y
        jsr     pryear
        SETTF   C_TEXT
        jsr     legend
        lda     #1              ; the twelve months
        sta     rp_i
        ldx     #ch_in
rmo1    lda     rp_i
        ldb     rp_y
        jsr     monthsum
        ldu     #tin
        jsr     cpy32
        leax    48,x
        ldu     #tout
        jsr     cpy32
        leax    -44,x
        inc     rp_i
        lda     rp_i
        cmpa    #13
        blo     rmo1
        lda     #12
        sta     ch_n
        lda     #24
        sta     ch_top
        lda     #96
        sta     ch_h
        lda     #40
        sta     ch_x
        lda     #18
        sta     ch_w
        jsr     barchart
        lda     #1
        ldb     rp_y
        std     ch_first
        lda     #16
        sta     ch_lrow
        jsr     monlabels
        jsr     r1table
        ldx     #s_r1foot
        jsr     footer
rmo5    jsr     getkey
        cmpa    #K_BRK
        beq     rmo9
        jsr     ispkey
        bne     rmo5a
        ldx     #s_r1foot
        jsr     prscreen
        bra     rmo5
rmo5a
        cmpa    #K_LEFT
        beq     rmo6
        cmpa    #K_RIGHT
        bne     rmo5
        lda     rp_y
        cmpa    #127
        bhs     rmo5
        inc     rp_y
        bra     rmo0
rmo6    lda     rp_y
        beq     rmo5
        dec     rp_y
        bra     rmo0
rmo9    rts
s_r1h   fcc     "INCOME AND SPENDING, "
        fcb     0
s_r1foot fcc    "{<} {>} another year {P}rint {BREAK} back"
        fcb     0

; r1table: the year's totals, averages, best and worst months, and the year
; before (rows 18-21)
r1table ldx     #yr_in          ; the totals of the months
        jsr     clr32
        ldx     #yr_out
        jsr     clr32
        clr     rp_nm           ; months with anything
        ldu     #ch_in
rt1     ldx     #yr_in
        jsr     add32
        jsr     iszero32b
        leau    48,u
        ldx     #yr_out
        jsr     add32
        leau    -44,u
        cmpu    #ch_in+48
        blo     rt1
        lda     #17             ; the headings
        ldb     #1
        jsr     at
        ldx     #s_r1cols
        jsr     puts
        lda     #18
        ldb     #1
        jsr     at
        ldx     #s_yrtot
        jsr     puts
        ldx     #yr_in
        ldu     #yr_out
        jsr     prio            ; income, spending, net, saved
        lda     #19             ; a month on average (of those with any)
        ldb     #1
        jsr     at
        ldx     #s_yravg
        jsr     puts
        lda     rp_nm
        beq     rt2
        ldx     #tin
        ldu     #yr_in
        jsr     cpy32
        clra
        ldb     rp_nm
        jsr     divw
        ldx     #tout
        ldu     #yr_out
        jsr     cpy32
        clra
        ldb     rp_nm
        jsr     divw
        ldx     #tin
        ldu     #tout
        jsr     prio
rt2     jsr     bestworst       ; row 20
        lda     #21             ; the year before
        ldb     #1
        jsr     at
        ldb     rp_y
        beq     rt9
        decb
        jsr     yearsum
        ldx     #tin
        jsr     iszero32
        bne     rt3
        ldx     #tout
        jsr     iszero32
        beq     rt9
rt3     ldx     #s_vs
        jsr     puts
        lda     rp_y
        deca
        jsr     pryear
        lda     #':'
        jsr     putc
        ldx     #s_inc2
        jsr     puts
        ldx     #yr_in
        ldu     #tin
        jsr     prchg
        ldx     #s_out2
        jsr     puts
        ldx     #yr_out
        ldu     #tout
        jsr     prchg
rt9     rts
s_yrtot fcc     "The year:"
        fcb     0
s_yravg fcc     "A month: "
        fcb     0
s_r1cols fcc    "                In      Out       Net   Saved"
        fcb     0
s_vs    fcc     "Against "
        fcb     0
s_inc2  fcc     " income "
        fcb     0
s_out2  fcc     ", spending "
        fcb     0
; iszero32b: rp_nm counted if the month at U had income or spending
iszero32b pshs  x
        tfr     u,x
        jsr     iszero32
        bne     iz1
        leax    48,x
        jsr     iszero32
        beq     iz2
iz1     inc     rp_nm
iz2     puls    x,pc

; prio: [X] in, [U] out, their net and the share saved at the cursor, in
; columns 9, 9, 10 and 8 wide (whole dollars)
prio    pshs    d,x,u
        stx     pi_i
        stu     pi_o
        lda     #F_WHOLE
        ldb     #9
        jsr     prc
        ldx     pi_o
        lda     #F_WHOLE
        ldb     #9
        jsr     prc
        ldx     #tnet
        ldu     pi_i
        jsr     cpy32
        ldu     pi_o
        jsr     sub32
        lda     #F_PLUS+F_WHOLE
        ldb     #10
        jsr     prc
        ldx     #tin
        ldu     pi_i
        jsr     cpy32
        jsr     savedpct
        bcs     pio9
        ldx     #tpct
        ldb     #8
        jsr     prpct
pio9    puls    d,x,u,pc

; prchg: the change from [U] to [X] as a per cent ("new" where [U] is 0)
prchg   pshs    d,x,u
        ldx     #tnet           ; tnet = X - U
        ldu     2,s
        jsr     cpy32
        ldu     4,s
        jsr     sub32
        ldx     4,s             ; of U
        jsr     iszero32
        beq     pcg8
        ldu     4,s
        ldx     #tin
        jsr     cpy32
        ldx     #tpct
        ldu     #tnet
        jsr     pctof
        ldx     #s_plus
        tst     tpct
        bmi     pcg1
        jsr     puts
pcg1    ldx     #tpct
        clrb
        jsr     prpct
        puls    d,x,u,pc
pcg8    ldx     #s_new
        jsr     puts
        puls    d,x,u,pc
s_plus  fcc     "+"
        fcb     0
s_new   fcc     "(new)"
        fcb     0

; bestworst: row 20: the months with the best and worst net
bestworst lda   #20
        ldb     #1
        jsr     at
        lda     rp_nm
        beq     bw9
        clr     bw_b
        clr     bw_w
        ldd     #$8000          ; best = the least there is, worst the most
        std     bw_bv
        clr     bw_bv+2
        clr     bw_bv+3
        ldd     #$7FFF
        std     bw_wv
        ldd     #$FFFF
        std     bw_wv+2
        clr     rp_i
bw1     lda     rp_i            ; net of month i
        lsla
        lsla
        ldx     #ch_in
        leau    a,x
        ldx     #tnet
        jsr     cpy32
        leau    48,u
        jsr     sub32
        ldu     #bw_bv
        jsr     cmp32s          ; net > best?
        bls     bw2
        exg     x,u
        jsr     cpy32           ; (U is tnet now)
        exg     x,u
        lda     rp_i
        sta     bw_b
bw2     ldx     #tnet
        ldu     #bw_wv
        jsr     cmp32s
        bcc     bw3
        ldx     #bw_wv
        ldu     #tnet
        jsr     cpy32
        lda     rp_i
        sta     bw_w
bw3     inc     rp_i
        lda     rp_i
        cmpa    #12
        blo     bw1
        ldx     #s_best
        jsr     puts
        lda     bw_b
        inca
        jsr     prmon
        lda     #32
        jsr     putc
        ldx     #bw_bv
        lda     #F_PLUS+F_WHOLE
        clrb
        jsr     prc
        ldx     #s_worst
        jsr     puts
        lda     bw_w
        inca
        jsr     prmon
        lda     #32
        jsr     putc
        ldx     #bw_wv
        lda     #F_PLUS+F_WHOLE
        clrb
        jsr     prc
bw9     rts
s_best  fcc     "Best month: "
        fcb     0
s_worst fcc     "   Worst month: "
        fcb     0

; ---------------------------------------------------------------------------
; 2: by category, for month rp_m of rp_y (or the whole year)
rpcats  jsr     rpstart
        clr     rp_yr           ; 0 a month, 1 the year
        clr     rp_kind         ; 0 spending, 1 income
rca0    lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_r2s
        tst     rp_kind
        beq     rca0b
        ldx     #s_r2i
rca0b   SETTF   C_HEAD
        jsr     puts
        tst     rp_yr
        bne     rca1
        lda     rp_m
        jsr     prmon
        lda     #32
        jsr     putc
        lda     rp_m
        ldb     rp_y
        jsr     monthsum
        bra     rca2
rca1    ldb     rp_y
        jsr     yearsum
rca2    lda     rp_y
        jsr     pryear
        SETTF   C_TEXT
        tst     rp_kind
        bne     rca3
        jsr     rankexp
        ldx     #tout
        bra     rca4
rca3    jsr     rankinc
        ldx     #tin
rca4    ldu     #rp_tot
        exg     x,u
        jsr     cpy32
        lda     nrank
        beq     rca8
        ldx     #rank           ; the biggest sets the scale
        lda     ,x
        jsr     cttot
        ldu     #ch_max
        exg     x,u
        jsr     cpy32
        clr     rp_i
rca5    lda     rp_i
        cmpa    nrank
        bhs     rca8
        cmpa    #18
        bhs     rca8
        jsr     r2line
        inc     rp_i
        bra     rca5
rca8    lda     #21
        ldb     #1
        jsr     at
        ldx     #s_total
        jsr     puts
        ldx     #rp_tot
        clra
        ldb     #14
        jsr     prc
        tst     nrank
        bne     rca8b
        ldx     #s_nothing
        jsr     puts
rca8b   ldx     #s_r2foot
        jsr     footer
rca9    jsr     getkey
        jsr     upcase
        cmpa    #K_BRK
        beq     rcax
        cmpa    #'P'
        bne     rca9a
        ldx     #s_r2foot
        jsr     prscreen
        bra     rca9
rca9a
        cmpa    #'M'
        beq     rcam
        cmpa    #'Y'
        beq     rcay
        cmpa    #'I'
        beq     rcai
        cmpa    #K_LEFT
        beq     rcal
        cmpa    #K_RIGHT
        bne     rca9
        tst     rp_yr           ; on
        bne     rcar2
        lda     rp_m
        ldb     rp_y
        jsr     mnext
        sta     rp_m
        stb     rp_y
        bra     rca0
rcar2   inc     rp_y
        bra     rca0
rcal    tst     rp_yr           ; back
        bne     rcal2
        dec     rp_m
        bne     rca0
        lda     #12
        sta     rp_m
rcal2   dec     rp_y
        bra     rca0
rcam    clr     rp_yr
        bra     rca0
rcay    lda     #1
        sta     rp_yr
        bra     rca0
rcai    lda     rp_kind
        eora    #1
        sta     rp_kind
        bra     rca0
rcax    rts
s_r2s   fcc     "SPENDING BY CATEGORY, "
        fcb     0
s_r2i   fcc     "INCOME BY CATEGORY, "
        fcb     0
s_total fcc     "Total"
        fcb     0
s_nothing fcc   "   (nothing in this time)"
        fcb     0
s_r2foot fcc    "{<} {>} {M}onth {Y}ear {I}ncome/spending {P}rint {BREAK} back"
        fcb     0

; r2line: ranked category rp_i on row rp_i+3: name, bar, amount, share
r2line  pshs    d,x,u
        lda     rp_i
        adda    #3
        sta     rp_row
        ldb     #1
        jsr     at
        ldx     #rank
        ldb     rp_i
        lda     b,x
        sta     rp_c
        ldb     #CNAMELEN
        jsr     prcat
        lda     rp_c            ; the bar: 21 cells from column 13
        jsr     cttot
        stx     rp_p
        ldu     #ch_max
        ldd     #R2_W
        jsr     scale
        tstb
        bne     r2a
        incb
r2a     stb     gw
        lda     #R2_X
        sta     gx
        lda     rp_row
        ldb     #8
        mul
        addb    #1
        stb     gy
        lda     #6
        sta     gh
        ldx     #P_SOLID
        tst     rp_kind
        beq     r2b
        ldx     #P_HALF
r2b     stx     gpat
 ifdef COCO3
        pshs    a
        lda     rp_i
        SETCAT
        puls    a
 endc
        jsr     fill
 ifdef COCO3
        SETGC   C_TEXT
        pshs    a
        lda     #C_OUT
        sta     gcol2
        puls    a
 endc
        tst     rp_yr           ; a month's spending: the budget marked
        bne     r2d
        tst     rp_kind
        bne     r2d
        lda     rp_c
        jsr     catp
        ldd     C_BUD,x
        beq     r2d
        std     ft+2
        ldd     #0
        std     ft
        ldx     #ft
        ldd     #100
        jsr     mulw
        lda     rp_row
        ldb     #8
        mul
        stb     gy
        lda     #8
        sta     gh
        jsr     r2tick
r2d     lda     rp_row
        ldb     #34
        jsr     at
        ldx     rp_p
        clra
        ldb     #10
        jsr     prc
        ldx     #tin            ; its share of the total
        ldu     #rp_tot
        jsr     cpy32
        ldx     #tpct
        ldu     rp_p
        jsr     pctof
        ldb     #7
        jsr     prpct
        puls    d,x,u,pc
; r2tick: the budget's mark across the bar's row (dots turned over, so it
; shows on the bar and off it): ft the budget, gy and gh the row
R2_X    equ     13*5            ; the bars' first dot
R2_W    equ     100             ; and the longest
r2tick  ldx     #ft
        ldu     #ch_max
        ldd     #R2_W
        jsr     scale
        cmpd    #R2_W+2
        blo     r2t1
        ldb     #R2_W+2
r2t1    addb    #R2_X
        tfr     b,a
        ldb     gy
        jmp     vxor

; ---------------------------------------------------------------------------
; 3: the forecast: the twelve months from the work month, from the
; recurring entries (in the work month: what is entered, and what is
; still due).  C the chart, T the table, U what is due soon.
rpfcast lda     #'C'
        sta     fc_pg
        clr     fc_top
        jsr     fcsums
rf0     lda     #T_REP
        jsr     ttl
        lda     fc_pg
        cmpa    #'T'
        beq     rf1t
        cmpa    #'U'
        beq     rf1u
        jsr     fcchart
        bra     rf2
rf1t    jsr     fctable
        bra     rf2
rf1u    jsr     fcsoon
rf2     ldx     #s_fcfoot
        jsr     footer
rf3     jsr     getkey
        cmpa    #K_BRK
        beq     rf9
        jsr     ispkey
        bne     rf3a
        ldb     fc_pg           ; (what is due soon: all the pages)
        cmpb    #'U'
        beq     rf3p
        ldx     #s_fcfoot
        jsr     prscreen
        bra     rf3
rf3p    ldx     #rfpg
        jsr     dlprint
        bra     rf3
rf3a
        ldb     fc_pg           ; what is due soon: UP and DOWN move it
        cmpb    #'U'
        bne     rf5
        cmpa    #K_UP
        bne     rf4
        tst     fc_top
        beq     rf3
        dec     fc_top
        bra     rf0
rf4     cmpa    #K_DOWN
        bne     rf5
        lda     fc_top
        adda    #FC_ROWS
        cmpa    nmiss
        bhs     rf3
        inc     fc_top
        bra     rf0
rf5     jsr     upcase
        cmpa    #'C'
        beq     rf6
        cmpa    #'T'
        beq     rf6
        cmpa    #'U'
        bne     rf3
rf6     sta     fc_pg
        bra     rf0
rf9     rts
s_fcfoot fcc    "{C}hart {T}able {U}pcoming {UP}/{DOWN} {P}rint {BREAK} back"
        fcb     0
FC_ROWS equ     17

; fcsums: ch_in/ch_out the twelve months' income and spending from fc_m0
; of fc_y0 (the work month); fc_cnt the recurring entries counted
fcsums  ldd     workdate
        jsr     dunpack
        lda     dm
        sta     fc_m0
        lda     dy
        sta     fc_y0
        ldx     #ch_in
fs1_f   clr     ,x+
        cmpx    #ch_in+96
        blo     fs1_f
        ldd     #0
        std     fc_cnt
        lda     fc_m0           ; this month: what is entered
        ldb     fc_y0
        jsr     monthsum
        ldx     #ch_in
        ldu     #tin
        jsr     cpy32
        ldx     #ch_out
        ldu     #tout
        jsr     cpy32
        lda     fc_m0           ; the dates: this month's 1st to the
        sta     dm              ;   last day of the twelfth month
        lda     fc_y0
        sta     dy
        lda     #1
        sta     dd
        jsr     dpack
        std     oc_from
        lda     fc_m0
        ldb     fc_y0
        ldx     #11
fs2_f   jsr     mnext
        leax    -1,x
        bne     fs2_f
        cmpb    #127
        bls     fs3_f
        ldd     #$0C7F          ; (no further than 2127)
fs3_f   sta     dm
        stb     dy
        jsr     dim
        sta     dd
        jsr     dpack
        std     oc_to
        ldx     #fcadd
        stx     oc_fn
        jmp     allocc
; fcadd: payee PAYB's usual amount, due on date D, into its month
fcadd   jsr     dunpack
        lda     dy
        suba    fc_y0
        ldb     #12
        mul
        addb    dm
        subb    fc_m0
        cmpb    #12
        bhs     fca9
        lslb
        lslb
        ldx     #ch_in
        abx
        lda     PAYB+P_CAT
        jsr     isinc
        bne     fca1
        leax    48,x            ; (ch_out)
fca1    pshs    x
        ldx     #ft
        ldu     #PAYB+P_AMT
        jsr     ld24
        puls    x
        ldu     #ft
        jsr     add32
        ldd     fc_cnt
        addd    #1
        std     fc_cnt
fca9    andcc   #$FE
        rts

; fchead: row 1: the heading at X, then the work month
fchead  lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        jsr     puts
        lda     fc_m0
        jsr     prmon
        lda     #32
        jsr     putc
        lda     fc_y0
        jsr     pryear
        SETTF   C_TEXT
        rts

; fcchart: the twelve months as bars, the totals, the running total
fcchart ldx     #s_fch
        jsr     fchead
        jsr     legend
        lda     #12
        sta     ch_n
        lda     #24
        sta     ch_top
        lda     #96
        sta     ch_h
        lda     #40
        sta     ch_x
        lda     #18
        sta     ch_w
        jsr     barchart
        lda     fc_m0
        ldb     fc_y0
        std     ch_first
        lda     #16
        sta     ch_lrow
        jsr     monlabels
        ldx     #yr_in          ; the twelve months together
        jsr     clr32
        ldx     #yr_out
        jsr     clr32
        ldu     #ch_in
fcc1    ldx     #yr_in
        jsr     add32
        leau    48,u
        ldx     #yr_out
        jsr     add32
        leau    -44,u
        cmpu    #ch_in+48
        blo     fcc1
        lda     #17
        ldb     #1
        jsr     at
        ldx     #s_r1cols
        jsr     puts
        lda     #18
        ldb     #1
        jsr     at
        ldx     #s_fc12
        jsr     puts
        ldx     #yr_in
        ldu     #yr_out
        jsr     prio
        lda     #19             ; a month on average
        ldb     #1
        jsr     at
        ldx     #s_yravg
        jsr     puts
        ldx     #tin
        ldu     #yr_in
        jsr     cpy32
        ldd     #12
        jsr     divw
        ldx     #tout
        ldu     #yr_out
        jsr     cpy32
        ldd     #12
        jsr     divw
        ldx     #tin
        ldu     #tout
        jsr     prio
        jsr     fcrun           ; row 20: the running total
        lda     #20
        ldb     #1
        jsr     at
        ldx     #s_fcend
        jsr     puts
        ldx     #fc_run
        lda     #F_WHOLE+F_PLUS
        clrb
        jsr     prc
        ldx     #s_fclow
        jsr     puts
        ldx     #fc_low
        lda     #F_WHOLE+F_PLUS
        clrb
        jsr     prc
        ldx     #s_fcin
        jsr     puts
        lda     fc_lowm
        jsr     prmon
        lda     #21
        ldb     #1
        jsr     at
        ldx     #s_fcnote
        ldd     fc_cnt
        bne     fcc2
        ldx     #s_fcnone
fcc2    jmp     puts
s_fch   fcc     "FORECAST FROM "
        fcb     0
s_fc12  fcc     "12 months"
        fcb     0
s_fcend fcc     "At the end: "
        fcb     0
s_fclow fcc     "   Lowest: "
        fcb     0
s_fcin  fcc     " in "
        fcb     0
s_fcnote fcc    "This month: what is entered, and what is still due."
        fcb     0
s_fcnone fcc    "Nothing recurs: R in the payee list marks payees."
        fcb     0

; fcrun: fc_run the twelve months' net added up; fc_low its lowest after
; any month, in month fc_lowm
fcrun   pshs    d,x,u
        ldx     #fc_run
        jsr     clr32
        clr     rp_i
fcr1    lda     rp_i
        lsla
        lsla
        ldx     #ch_in
        leau    a,x
        ldx     #fc_run
        jsr     add32
        leau    48,u
        jsr     sub32
        lda     rp_i            ; the lowest so far?
        beq     fcr2
        ldu     #fc_low
        jsr     cmp32s
        bcc     fcr3
fcr2    ldx     #fc_low
        ldu     #fc_run
        jsr     cpy32
        lda     rp_i
        adda    fc_m0
        deca
fcr2b   cmpa    #12
        blo     fcr2c
        suba    #12
fcr2c   inca
        sta     fc_lowm
fcr3    inc     rp_i
        lda     rp_i
        cmpa    #12
        blo     fcr1
        puls    d,x,u,pc

; fctable: the twelve months as figures, with the running total
fctable ldx     #s_fch
        jsr     fchead
        lda     #2
        ldb     #1
        jsr     at
        ldx     #s_fct
        jsr     puts
        lda     #2
        jsr     invrow
        ldx     #fc_run
        jsr     clr32
        lda     fc_m0
        ldb     fc_y0
        std     ml_m
        clr     rp_i
fct1    lda     rp_i
        adda    #3
        ldb     #1
        jsr     at
        lda     ml_m
        jsr     prmon
        lda     #32
        jsr     putc
        lda     ml_y
        jsr     pryear
        lda     rp_i
        lsla
        lsla
        ldx     #ch_in
        leax    a,x
        stx     pi_i
        leax    48,x
        stx     pi_o
        ldx     pi_i
        lda     #F_WHOLE
        ldb     #10
        jsr     prc
        ldx     pi_o
        lda     #F_WHOLE
        ldb     #10
        jsr     prc
        ldx     #tnet
        ldu     pi_i
        jsr     cpy32
        ldu     pi_o
        jsr     sub32
        lda     #F_WHOLE+F_PLUS
        ldb     #10
        jsr     prc
        ldx     #fc_run
        ldu     #tnet
        jsr     add32
        lda     #F_WHOLE+F_PLUS
        ldb     #11
        jsr     prc
        lda     ml_m
        ldb     ml_y
        jsr     mnext
        sta     ml_m
        stb     ml_y
        inc     rp_i
        lda     rp_i
        cmpa    #12
        blo     fct1
        lda     #16
        ldb     #1
        jsr     at
        ldx     #s_total
        jsr     puts
        ldx     #yr_in
        jsr     clr32
        ldx     #yr_out
        jsr     clr32
        ldu     #ch_in
fct2    ldx     #yr_in
        jsr     add32
        leau    48,u
        ldx     #yr_out
        jsr     add32
        leau    -44,u
        cmpu    #ch_in+48
        blo     fct2
        lda     #16
        ldb     #9
        jsr     at
        ldx     #yr_in
        lda     #F_WHOLE
        ldb     #10
        jsr     prc
        ldx     #yr_out
        lda     #F_WHOLE
        ldb     #10
        jsr     prc
        ldx     #tnet
        ldu     #yr_in
        jsr     cpy32
        ldu     #yr_out
        jsr     sub32
        lda     #F_WHOLE+F_PLUS
        ldb     #10
        jsr     prc
        lda     #18
        ldb     #1
        jsr     at
        ldx     #s_fcnote
        ldd     fc_cnt
        bne     fct3
        ldx     #s_fcnone
fct3    jmp     puts
s_fct   fcc     "Month       Income  Spending       Net    Running"
        fcb     0

; fcsoon: the recurring entries due from the work month's 1st to 30 days
; after the work date, not entered yet, by date (miss[], up to MAXMISS)
fcsoon  ldd     workdate
        jsr     dunpack
        lda     #1
        sta     dd
        jsr     dpack
        std     oc_from
        lda     #30
        sta     da_n
        ldd     workdate
        jsr     dadd
        std     oc_to
        jsr     dueget
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_fcs1
        jsr     puts
        ldd     oc_from
        jsr     fmtds
        jsr     puts
        ldx     #s_fcs2
        jsr     puts
        ldd     oc_to
        jsr     fmtds
        jsr     puts
        ldx     #s_fcs3
        jsr     puts
        ldx     #s_fcs0
        stx     dl_none
        clr     dl_rep
        jmp     duelist

; dueget: miss[] the recurring entries due from oc_from to oc_to and not
; entered yet, by date
dueget  clr     nmiss
        ldx     #fmadd
        stx     oc_fn
        jsr     allocc
        jmp     sortmiss

; duelist: miss[] as a table from row 2, fc_top the first shown: each
; one's date (a * if it is before the work date: due and not entered),
; payee, category (with dl_rep set: how it repeats) and usual amount; the
; totals on row 21 (with dl_rep: how many), and the * on row 22.  A date
; $FFFF is none.  dl_none what it says when there are none.
duelist lda     fc_top          ; (fewer now than before?)
        cmpa    nmiss
        blo     dl0
        clr     fc_top
dl0     clr     dl_late
        lda     nmiss
        bne     dl1
        lda     #4
        ldb     #3
        jsr     at
        ldx     dl_none
        jmp     puts
dl1     lda     #2
        ldb     #1
        jsr     at
        ldx     #s_fcsh
        tst     dl_rep
        beq     dl1b
        ldx     #s_rcah
dl1b    jsr     puts
        lda     #2
        jsr     invrow
        ldx     #yr_in          ; the totals of all of them
        jsr     clr32
        ldx     #yr_out
        jsr     clr32
        clr     pm_i
dl2     lda     pm_i
        cmpa    nmiss
        lbhs    dl8
        ldx     #miss
        ldb     pm_i
        lslb
        lslb
        abx
        ldd     ,x
        std     REC+R_PAY
        ldd     2,x
        std     REC+R_DATE
        cmpd    workdate
        bhs     dl2b
        inc     dl_late
dl2b    ldd     REC+R_PAY
        jsr     getpay
        ldx     #ft
        ldu     #PAYB+P_AMT
        jsr     ld24
        ldx     #yr_out
        lda     PAYB+P_CAT
        jsr     isinc
        beq     dl3
        ldx     #yr_in
dl3     ldu     #ft
        jsr     add32
        lda     PAYB+P_CAT
        jsr     isinc
        bne     dl4
        ldx     #ft
        jsr     neg32
dl4     lda     pm_i            ; on the screen?
        suba    fc_top
        lbcs    dl7
        cmpa    #FC_ROWS
        lbhs    dl7
        adda    #3
        sta     dl_row
        ldb     #1
        jsr     at
        ldd     REC+R_DATE
        cmpd    #$FFFF
        bne     dl4b
        ldx     #s_rcnone
        ldb     #8
        jsr     putsn
        bra     dl4c
dl4b    jsr     fmtds
        jsr     puts
dl4c    lda     #32             ; the mark
        ldx     REC+R_DATE
        cmpx    workdate
        bhs     dl4d
        lda     #'*'
dl4d    jsr     putc
        ldx     #PAYB
        ldb     #LNAMEW
        jsr     putsn
        tst     dl_rep
        bne     dl5
        lda     PAYB+P_CAT
        ldb     #CNAMELEN
        jsr     prcat
        bra     dl6
dl5     lda     PAYB+P_FLAG     ; how it repeats
        anda    #RP_MASK
        cmpa    #RP_YR
        bls     dl5b
        clra
dl5b    ldb     #13
        mul
        ldx     #s_rqk+1
        abx
        jsr     puts
dl6     lda     dl_row
        ldb     #PM_ACOL
        jsr     at
        ldx     #ft
        lda     #F_PLUS
        ldb     #10
        jsr     prc
dl7     inc     pm_i
        lbra    dl2
dl8     tst     dl_late         ; the * explained
        beq     dl8b
        ldx     #s_rclate
        jsr     status
dl8b    lda     #21
        ldb     #1
        jsr     at
        tst     dl_rep
        beq     dl8c
        clra                    ; with dl_rep: how many
        ldb     nmiss
        jsr     prnum
        ldx     #s_rcn
        jmp     puts
dl8c    ldx     #s_fcsin        ; their totals
        jsr     puts
        ldx     #yr_in
        lda     #F_WHOLE
        clrb
        jsr     prc
        ldx     #s_fcsout
        jsr     puts
        ldx     #yr_out
        lda     #F_WHOLE
        clrb
        jsr     prc
        ldx     #s_fcsnet
        jsr     puts
        ldx     #tnet
        ldu     #yr_in
        jsr     cpy32
        ldu     #yr_out
        jsr     sub32
        lda     #F_WHOLE+F_PLUS
        clrb
        jmp     prc
s_fcs1  fcc     "DUE "
        fcb     0
s_fcs2  fcc     " TO "
        fcb     0
s_fcs3  fcc     ", NOT ENTERED YET"
        fcb     0
s_fcs0  fcc     "Nothing recurring is due."
        fcb     0
s_fcsh  fcc     "Date     Payee              Category        Amount"
        fcb     0
s_fcsin fcc     "In "
        fcb     0
s_fcsout fcc    "   Out "
        fcb     0
s_fcsnet fcc    "   Net "
        fcb     0

; ---------------------------------------------------------------------------
; 5: the recurring payments.  D what is due from the work date to 30 days
; on, not entered yet (and, marked, what was due earlier and is still not
; entered), by date; A every recurring payee, by when it is next due; C a
; month as a calendar (rccal).  UP and DOWN move a long list.
rprecur lda     #'D'
        sta     rc_pg
        clr     fc_top
rr0     lda     #T_REP
        jsr     ttl
        lda     rc_pg
        cmpa    #'A'
        beq     rr1a
        jsr     rcdue
        bra     rr2
rr1a    jsr     rcall
rr2     ldx     #s_rcfoot
        jsr     footer
rr3     jsr     getkey
        cmpa    #K_BRK
        beq     rr9
        jsr     ispkey
        bne     rr3a
        ldx     #rrpg           ; every one, all the pages
        jsr     dlprint
        bra     rr3
rr3a
        cmpa    #K_UP
        bne     rr4
        tst     fc_top
        beq     rr3
        dec     fc_top
        bra     rr0
rr4     cmpa    #K_DOWN
        bne     rr5
        lda     fc_top
        adda    #FC_ROWS
        cmpa    nmiss
        bhs     rr3
        inc     fc_top
        bra     rr0
rr5     jsr     upcase
        cmpa    #'C'
        bne     rr5a
        jsr     rccal
        bra     rr0
rr5a    cmpa    #'D'
        beq     rr6
        cmpa    #'A'
        bne     rr3
rr6     cmpa    rc_pg
        beq     rr3
        sta     rc_pg
        clr     fc_top
        bra     rr0
rr9     rts
s_rcfoot fcc    "{D}ue {A}ll {C}alendar {UP}/{DOWN} {P}rint {BREAK} back"
        fcb     0

; rrpg: (prpages) page A of report 5's list drawn; carry set if none
rrpg    jsr     dltop
        bcs     rrpg9
        lda     #T_REP
        jsr     ttl
        lda     rc_pg
        cmpa    #'A'
        beq     rrpg1
        jsr     rcdue
        bra     rrpg2
rrpg1   jsr     rcall
rrpg2   ldx     #s_rcfoot
        jsr     footer
        andcc   #$FE
rrpg9   rts

; rfpg: (prpages) page A of the forecast's due soon drawn; carry set if none
rfpg    jsr     dltop
        bcs     rfpg9
        lda     #T_REP
        jsr     ttl
        jsr     fcsoon
        ldx     #s_fcfoot
        jsr     footer
        andcc   #$FE
rfpg9   rts

; dlprint: a due list printed whole, X what draws its page
dlprint clr     lp_sv
        lda     fc_top
        sta     lp_sv+1
        lda     #3
        ldb     #FC_ROWS
        jmp     prpages

; dltop: fc_top the first of page A of a due list (page $FF: the one
; shown before, lp_sv); carry set if there is no such page
dltop   cmpa    #$FF
        bne     dlt1
        lda     lp_sv+1
        bra     dlt3
dlt1    ldb     #FC_ROWS
        mul
        beq     dlt2            ; (the first page: always)
        tsta
        bne     dlt8
        cmpb    nmiss
        bhs     dlt8
dlt2    tfr     b,a
dlt3    sta     fc_top
        andcc   #$FE
        rts
dlt8    orcc    #1
        rts

; rcfrom: oc_from the start: what is still due from before, too
rcfrom  ldd     #0
        std     oc_from
        rts

; rcdue: D -- what is due by 30 days after the work date
rcdue   jsr     rcfrom
        lda     #30
        sta     da_n
        ldd     workdate
        jsr     dadd
        std     oc_to
        jsr     dueget
        lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        ldx     #s_rcdh
        jsr     puts
        ldd     workdate
        jsr     fmtds
        jsr     puts
        ldx     #s_fcs2
        jsr     puts
        ldd     oc_to
        jsr     fmtds
        jsr     puts
        SETTF   C_TEXT
        ldx     #s_rcd0
        stx     dl_none
        clr     dl_rep
        jmp     duelist

; rcall: A -- every recurring payee and the first date it is due and not
; entered (or taken off M's list) ($FFFF: none, a weekly one with no
; entry to count from), by that date
rcall   lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        ldx     #s_rcah1
        jsr     puts
        SETTF   C_TEXT
        jsr     rcfrom
        ldd     #$FFFF
        std     oc_to
        ldx     #rlfirst
        stx     oc_fn
        clr     nmiss
        ldy     #0
ra1     cmpy    npay
        bhs     ra5
        tfr     y,d
        jsr     getpay
        tst     PAYB            ; (a deleted one)
        beq     ra4
        lda     PAYB+P_FLAG
        anda    #RP_MASK
        beq     ra4
        ldd     #$FFFF
        std     rl_d
        jsr     payocc
        ldd     rl_d
        jsr     fmadd
        bcs     ra5
ra4     leay    1,y
        bra     ra1
ra5     jsr     sortmiss
        ldx     #s_fcnone
        stx     dl_none
        lda     #1
        sta     dl_rep
        jmp     duelist
; rccal: C -- a month as a calendar, the work month first: each day with
; how many are due on it and not entered (the work date in [ ]), and the
; lit one's listed under it.  LEFT RIGHT a day, UP DOWN a week, < > a
; month (on past a month's end: the next month).
rccal   ldd     workdate
        std     cal_d
rq0    ldd     cal_d           ; the month's dues
        jsr     dunpack
        lda     #1
        sta     dd
        jsr     dpack
        std     oc_from
        jsr     dim
        sta     dd
        sta     cal_n
        jsr     dpack
        std     oc_to
        jsr     dueget
        jsr     pmamts
        ldd     cal_d
        jsr     dunpack
        jsr     wday1
        sta     cal_w
        clr     cal_t           ; the work date's day, if in this month
        ldd     workdate
        eora    cal_d
        bne     rq1
        eorb    cal_d+1
        andb    #$E0
        bne     rq1
        ldb     workdate+1
        andb    #31
        stb     cal_t
rq1    lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        ldx     #s_calh
        jsr     puts
        ldd     cal_d
        jsr     dunpack
        lda     dm
        jsr     prmon
        lda     #32
        jsr     putc
        lda     dy
        jsr     pryear
        SETTF   C_TEXT
        lda     #2
        clrb
        jsr     at
        ldx     #s_calw
        jsr     puts
        lda     #2
        jsr     invrow
        lda     #2
        sta     fdw
        lda     #1              ; the days
        sta     cal_i
rcd1    lda     cal_i
        jsr     rcpos
        jsr     at
        lda     #'['
        ldb     cal_i
        cmpb    cal_t
        beq     rcd2
        lda     #32
rcd2    jsr     putc
        clra
        ldb     cal_i
        jsr     prnumr
        lda     #']'
        cmpb    cal_t
        beq     rcd3
        lda     #32
rcd3    jsr     putc
        lda     #32
        jsr     putc
        lda     cal_i           ; how many due on it
        jsr     ccount
        lda     #32
        tstb
        beq     rcd5
        lda     #'+'
        cmpb    #9
        bhi     rcd5
        tfr     b,a
        adda    #'0'
rcd5    jsr     putc
        inc     cal_i
        lda     cal_i
        cmpa    cal_n
        bls     rcd1
        ldx     #s_calf
        jsr     footer
        jsr     rcinv
        jsr     rclist
rq3    jsr     getkey
        cmpa    #K_BRK
        beq     rq9
        ldb     #1              ; the step: dsx in A, how many in B
        cmpa    #K_LEFT
        bne     rck1
        lda     #-1
        bra     rcs
rck1    cmpa    #K_RIGHT
        bne     rck2
        lda     #1
        bra     rcs
rck2    ldb     #7
        cmpa    #K_UP
        bne     rck3
        lda     #-1
        bra     rcs
rck3    cmpa    #K_DOWN
        bne     rck4
        lda     #1
        bra     rcs
rck4    ldb     #1
        cmpa    #'<'
        bne     rck5
        lda     #-2
        bra     rcs
rck5    cmpa    #'>'
        bne     rck6
        lda     #2
        bra     rcs
rck6    jsr     upcase
        jsr     ispkey
        bne     rq3
        ldx     #s_calf
        jsr     prscreen
        bra     rq3
rcs     sta     dsx
        stb     cal_c
        ldd     cal_d
rcs1    jsr     dstep
        bcs     rq3            ; (past the dates there are)
        dec     cal_c
        bne     rcs1
        pshs    d
        eora    cal_d           ; another month?
        bne     rcs3
        eorb    cal_d+1
        andb    #$E0
        bne     rcs3
        jsr     rcinv           ; no: the light moved, and the list
        puls    d
        std     cal_d
        jsr     rcinv
        jsr     rclist
        bra     rq3
rcs3    puls    d
        std     cal_d
        jmp     rq0
rq9    rts
; rcpos: A the row and B the column of day A's place on the calendar
rcpos   adda    cal_w
        deca
        clrb
rcp1    cmpa    #7
        blo     rcp2
        suba    #7
        incb
        bra     rcp1
rcp2    pshs    b               ; (the week)
        ldb     #7
        mul
        puls    a
        lsla
        adda    #3
        rts
; rcinv: the lit day's light turned over
rcinv   lda     cal_d+1
        anda    #31
        jsr     rcpos
        stb     curcol
        ldb     #6
        jmp     invcells
; rclist: those due on the lit day, rows 15-21
rclist  lda     #15
rcl0    jsr     clrrow
        inca
        cmpa    #22
        blo     rcl0
        lda     #15
        sta     cal_r
        clr     pm_i
rcl1    lda     pm_i
        cmpa    nmiss
        bhs     rcl8
        jsr     pmref
        ldd     2,x
        cmpd    cal_d
        bne     rcl2
        lda     cal_r
        cmpa    #21
        bhi     rcl8
        ldb     #1
        jsr     at
        jsr     pmitem
        inc     cal_r
rcl2    inc     pm_i
        bra     rcl1
rcl8    lda     cal_r
        cmpa    #15
        bne     rcl9
        ldb     #1
        jsr     at
        ldx     #s_caln
        jmp     puts
rcl9    rts
; dashday: the summary's row 1: the work date with its day of the week,
; and that D changes it
dashday lda     #1
        ldb     #1
        jsr     at
        ldx     #s_today
        jsr     puts
        ldd     workdate
        jsr     dunpack
        jsr     wday1           ; (the 1st's day, on to today's)
        adda    dd
        deca
        jsr     mod7
        ldb     #7              ; its name, from the calendar's heading
        mul
        ldx     #s_calw+1
        abx
        ldb     #3
        jsr     putsn
        lda     #32
        jsr     putc
        lda     dm
        jsr     prmon
        lda     #32
        jsr     putc
        clra
        ldb     dd
        jsr     prnum
        ldx     #s_comma
        jsr     puts
        lda     dy
        jsr     pryear
        lda     #'.'
        jsr     putc
        lda     #1
        ldb     #COLS-19
        jsr     at
        ldx     #s_dhint
        jmp     puts
s_today fcc     "Today is "
        fcb     0
s_comma fcc     ", "
        fcb     0
s_dhint fcc     "D changes the date"
        fcb     0
; ccount: B how many in miss[] are due on day A (of its month)
ccount  pshs    a,x
        clrb
        lda     nmiss
        sta     cal_c
        beq     cc9
        ldx     #miss
cc1     lda     3,x
        anda    #31
        cmpa    ,s
        bne     cc2
        incb
cc2     leax    4,x
        dec     cal_c
        bne     cc1
cc9     puls    a,x,pc
s_calh  fcc     "RECURRING PAYMENTS DUE IN "
        fcb     0
s_calw  fcc     " Sun    Mon    Tue    Wed    Thu    Fri    Sat"
        fcb     0
s_caln  fcc     "Nothing due and not entered on this day."
        fcb     0
s_calf  fcc     "{LEFT}/{RIGHT} day {UP}/{DOWN} week {<}/{>} month {P}rint {BREAK}"
        fcb     0
; rlfirst: (payocc) the first date: kept, and no more
rlfirst std     rl_d
        orcc    #1
        rts
s_rcdh  fcc     "RECURRING PAYMENTS DUE "
        fcb     0
s_rcah1 fcc     "RECURRING PAYMENTS, BY WHEN THEY ARE NEXT DUE"
        fcb     0
s_rcd0  fcc     "Nothing recurring is due in the next 30 days."
        fcb     0
s_rcah  fcc     "Next due Payee              Repeats         Amount"
        fcb     0
s_rcnone fcc    "--"
        fcb     0
s_rcn   fcc     " recurring payee(s)"
        fcb     0
s_rclate fcc    "* due earlier and not entered yet"
        fcb     0

; ---------------------------------------------------------------------------
; 4: the budgets, for month rp_m of rp_y and its year so far
rpbudget jsr    rpstart
rb0     lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_r5h
        jsr     puts
        lda     rp_m
        jsr     prmon
        lda     #32
        jsr     putc
        lda     rp_y
        jsr     pryear
        lda     #2
        ldb     #1
        jsr     at
        ldx     #s_r5t
        jsr     puts
        lda     #2
        jsr     invrow
        lda     rp_m            ; the year to the end of the month
        sta     dm
        lda     rp_y
        sta     dy
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        lda     #1
        sta     dm
        sta     dd
        jsr     dpack
        std     d_from
        jsr     sumrange
        ldx     #cattot         ; (kept)
        ldu     #cs_mon
rb1_r     ldd     ,x++
        std     ,u++
        cmpx    #cattot+4*MAXCAT
        blo     rb1_r
        lda     rp_m            ; and the month
        ldb     rp_y
        jsr     monthsum
        ldx     #bt_bud
        jsr     clr32
        ldx     #bt_mon
        jsr     clr32
        ldx     #bt_ytd
        jsr     clr32
        clr     rp_i
        clr     rp_row
rb2_r     lda     rp_i            ; each spending category in order
        cmpa    nexp
        bhs     rb8
        ldx     #catord
        ldb     rp_i
        lda     b,x
        sta     rp_c
        jsr     r5line
        inc     rp_i
        bra     rb2_r
rb8     lda     #21             ; the totals
        ldb     #1
        jsr     at
        ldx     #s_total
        ldb     #12
        jsr     putsn
        ldx     #bt_bud
        lda     #F_WHOLE
        ldb     #7
        jsr     prc
        ldx     #bt_mon
        lda     #F_WHOLE
        ldb     #8
        jsr     prc
        ldx     #ft2
        ldu     #bt_bud
        jsr     cpy32
        ldu     #bt_mon
        jsr     sub32
        lda     #F_PLUS+F_WHOLE
        ldb     #8
        jsr     prc
        ldx     #bt_ytd
        lda     #F_WHOLE
        ldb     #9
        jsr     prc
        ldx     #s_r5foot
        jsr     footer
rb9_r     jsr     getkey
        cmpa    #K_BRK
        beq     rbx
        jsr     ispkey
        bne     rb9a
        ldx     #s_r5foot
        jsr     prscreen
        bra     rb9_r
rb9a
        cmpa    #K_LEFT
        beq     rbl
        cmpa    #K_RIGHT
        bne     rb9_r
        lda     rp_m
        ldb     rp_y
        jsr     mnext
        sta     rp_m
        stb     rp_y
        jmp     rb0
rbl     dec     rp_m
        bne     rbl1
        lda     #12
        sta     rp_m
        dec     rp_y
rbl1    jmp     rb0
rbx     rts
s_r5h   fcc     "BUDGETS, "
        fcb     0
s_r5t   fcc     "Category     Budget   Month    Left     Year Used"
        fcb     0
s_r5foot fcc    "{<} {>} another month {P}rint {BREAK} back"
        fcb     0

; r5line: category rp_c's figures into the totals, and on the next row if
; it has any (a budget, or spending this year) and there is room
r5line  pshs    d,x,u
        lda     rp_c            ; the budget in cents
        jsr     catp
        ldd     C_BUD,x
        std     ft2+2
        ldd     #0
        std     ft2
        ldx     #ft2
        ldd     #100
        jsr     mulw
        ldu     #ft2
        ldx     #bt_bud
        jsr     add32
        lda     rp_c
        jsr     cttot
        tfr     x,u
        ldx     #bt_mon
        jsr     add32
        lda     rp_c
        ldb     #4
        mul
        ldx     #cs_mon
        abx
        tfr     x,u
        ldx     #bt_ytd
        jsr     add32
        tfr     u,x             ; worth a row?
        jsr     iszero32
        bne     r5r
        ldx     #ft2
        jsr     iszero32
        beq     r5e
r5r     lda     rp_row
        cmpa    #18
        bhs     r5e
        adda    #3
        ldb     #1
        jsr     at
        inc     rp_row
        lda     rp_c
        ldb     #CNAMELEN
        jsr     prcat
        ldx     #ft2
        jsr     iszero32
        bne     r5a
        ldx     #s_dash
        ldb     #7
        jsr     putsr
        bra     r5b
r5a     lda     #F_WHOLE
        ldb     #7
        jsr     prc
r5b     lda     rp_c            ; this month
        jsr     cttot
        stx     rp_p
        lda     #F_WHOLE
        ldb     #8
        jsr     prc
        ldx     #ft2            ; left over (if it has a budget)
        jsr     iszero32
        bne     r5c
        ldb     #8
        jsr     spaces
        bra     r5d
r5c     ldx     #ft
        ldu     #ft2
        jsr     cpy32
        ldu     rp_p
        jsr     sub32
        lda     #F_PLUS+F_WHOLE
        ldb     #8
        jsr     prc
r5d     lda     rp_c            ; the year so far
        ldb     #4
        mul
        ldx     #cs_mon
        abx
        lda     #F_WHOLE
        ldb     #9
        jsr     prc
        ldx     #ft2            ; used: the month against the budget
        jsr     iszero32
        beq     r5e
        ldu     #ft2
        ldx     #tin
        jsr     cpy32
        lda     rp_c
        jsr     cttot
        tfr     x,u
        ldx     #tpct
        jsr     pctof
        ldd     #10
        jsr     divw
        lda     #4
        sta     fdw
        ldd     tpct+2
        jsr     prnumr
        lda     #'%'
        jsr     putc
r5e     puls    d,x,u,pc

; ---------------------------------------------------------------------------
; 6: trends, for month rp_m of rp_y.  Its income, spending, net and share
; saved against last month's and against the usual month: the average of
; the up to twelve months before it, counting only months from the ledger's
; first.  Then the year to the end of the month and where the year is
; heading at that rate, and the spending categories whose month is furthest
; from their usual one, either way.
rptrend jsr     rpstart
tq0     lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        SETTF   C_HEAD
        ldx     #s_rth
        jsr     puts
        lda     rp_m
        jsr     prmon
        lda     #32
        jsr     putc
        ldd     workdate        ; the work month: to the work date
        jsr     dunpack
        lda     dm
        cmpa    rp_m
        bne     tqt1
        lda     dy
        cmpa    rp_y
        bne     tqt1
        ldx     #s_rt1
        jsr     puts
        clr     fdw
        clra
        ldb     dd
        jsr     prnumr
        lda     #32
        jsr     putc
tqt1    lda     rp_y
        jsr     pryear
        SETTF   C_TEXT
        lda     rp_m            ; the ledger's first month (or this one)
        ldb     rp_y
        std     tr_f
        ldd     nrec
        beq     tq1
        ldd     #0
        jsr     recdate
        jsr     dunpack
        lda     dm
        ldb     dy
        std     tr_f
tq1     lda     tr_f
        ldb     tr_f+1
        jsr     tmidx
        std     tr_fi
        lda     rp_m
        ldb     rp_y
        jsr     tmidx
        std     tr_ci
        subd    #12             ; twelve months before, not before the first
        cmpd    tr_fi
        bge     tq2
        ldd     tr_fi
tq2     std     tr_si
        ldd     tr_ci
        subd    tr_si
        bgt     tq3
        clrb
tq3     stb     tr_n            ; the months in the average (0-12)
; the usual month: the months before, summed and divided by tr_n
        ldx     #tr_i+8
        jsr     clr32
        ldx     #tr_o+8
        jsr     clr32
        ldx     #cs_mon
tq4     clr     ,x+
        cmpx    #cs_mon+4*MAXCAT
        blo     tq4
        tst     tr_n
        lbeq    tq6
        ldd     tr_si           ; from the 1st of the first of them
        jsr     tmdate
        lda     #1
        sta     dd
        jsr     dpack
        std     d_from
        ldd     tr_ci           ; to the last day of the month before
        subd    #1
        jsr     tmdate
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        jsr     sumrange
        ldx     #tr_i+8
        ldu     #tin
        jsr     cpy32
        clra
        ldb     tr_n
        jsr     divw
        ldx     #tr_o+8
        ldu     #tout
        jsr     cpy32
        clra
        ldb     tr_n
        jsr     divw
        ldx     #cattot         ; and each category's
        ldu     #cs_mon
tq5     ldd     ,x
        std     ,u
        ldd     2,x
        std     2,u
        exg     x,u
        clra
        ldb     tr_n
        jsr     divw
        exg     x,u
        leax    4,x
        leau    4,u
        cmpx    #cattot+4*MAXCAT
        blo     tq5
tq6     lda     rp_m            ; last month
        ldb     rp_y
        deca
        bne     tq7
        lda     #12
        decb
tq7     jsr     monthsum
        ldx     #tr_i+4
        ldu     #tin
        jsr     cpy32
        ldx     #tr_o+4
        ldu     #tout
        jsr     cpy32
        lda     #1              ; the year to the end of the month
        sta     dm
        sta     dd
        lda     rp_y
        sta     dy
        jsr     dpack
        std     d_from
        lda     rp_m
        sta     dm
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        jsr     sumrange
        ldx     #tr_y
        ldu     #tin
        jsr     cpy32
        ldx     #tr_y+4
        ldu     #tout
        jsr     cpy32
        lda     rp_m            ; the months of it the ledger covers
        ldb     tr_f+1
        cmpb    rp_y
        blo     tq8
        bhi     tq8z
        suba    tr_f
        inca
        bgt     tq8
tq8z    clra
tq8     sta     tr_ym
        lda     rp_m            ; and the month itself (last: cattot is it)
        ldb     rp_y
        jsr     monthsum
        ldx     #tr_i
        ldu     #tin
        jsr     cpy32
        ldx     #tr_o
        ldu     #tout
        jsr     cpy32
        clrb                    ; the nets
tq9     ldx     #tr_nt
        abx
        ldu     #tr_i
        leau    b,u
        jsr     cpy32
        ldu     #tr_o
        leau    b,u
        jsr     sub32
        addb    #4
        cmpb    #12
        blo     tq9
; what the average is
        lda     #1
        ldb     #24
        jsr     at
        tst     tr_n
        bne     tq10
        ldx     #s_rtnone
        jsr     puts
        bra     tq11
tq10    ldx     #s_rtavg1
        jsr     puts
        clr     fdw
        clra
        ldb     tr_n
        jsr     prnumr
        ldx     #s_rtavg2
        jsr     puts
; the month against last month and the usual one
tq11    lda     #2
        ldb     #1
        jsr     at
        ldx     #s_rtt1
        jsr     puts
        lda     #2
        jsr     invrow
        lda     #1              ; (the changes as per cents)
        sta     rt_pc
        lda     #F_WHOLE
        sta     rt_f
        lda     #3
        ldx     #s_rtin
        ldu     #tr_i
        jsr     rtrow
        lda     #4
        ldx     #s_rtout
        ldu     #tr_o
        jsr     rtrow
        clr     rt_pc           ; (the net's in dollars)
        lda     #F_WHOLE+F_PLUS
        sta     rt_f
        lda     #5
        ldx     #s_rtnet
        ldu     #tr_nt
        jsr     rtrow
        lda     #6              ; the share saved
        ldb     #1
        jsr     at
        ldx     #s_rtsv
        ldb     #8
        jsr     putsn
        clrb
tq12    cmpb    #8
        bne     tq13
        tst     tr_n
        beq     tq15
tq13    ldu     #tr_i
        leau    b,u
        ldx     #tin
        jsr     cpy32
        ldu     #tr_nt
        leau    b,u
        ldx     #tnet
        jsr     cpy32
        pshs    b
        jsr     savedpct
        bcs     tq14
        ldb     #11
        jsr     tqpct
        bra     tq14a
tq14    ldx     #s_rtdd
        ldb     #11
        jsr     putsr
tq14a   puls    b
        addb    #4
        cmpb    #12
        blo     tq12
; the year: so far, and at that rate to December
tq15    lda     #8
        ldb     #1
        jsr     at
        ldx     #s_rtt2
        jsr     puts
        lda     #8
        jsr     invrow
        ldx     #tr_y+8
        ldu     #tr_y
        jsr     cpy32
        ldu     #tr_y+4
        jsr     sub32
        lda     #9
        ldx     #s_rtsofar
        ldu     #tr_y
        jsr     rtyrow
        tst     tr_ym
        beq     tq17
        clrb
tq16    ldx     #tr_p
        abx
        ldu     #tr_y
        leau    b,u
        jsr     cpy32
        pshs    b
        ldd     #12
        jsr     mulw
        clra
        ldb     tr_ym
        jsr     divw
        puls    b
        addb    #4
        cmpb    #8
        blo     tq16
        ldx     #tr_p+8
        ldu     #tr_p
        jsr     cpy32
        ldu     #tr_p+4
        jsr     sub32
        lda     #10
        ldx     #s_rtpace
        ldu     #tr_p
        jsr     rtyrow
; the spending categories furthest from their usual month
tq17    lda     #12
        ldb     #1
        jsr     at
        ldx     #s_rtt3
        jsr     puts
        lda     #12
        jsr     invrow
        clr     rp_row
        tst     tr_n
        bne     tq18
        lda     #13
        ldb     #1
        jsr     at
        ldx     #s_rtnoc
        jsr     puts
        lbra    tq30
tq18    ldx     #ch_in          ; (none shown yet)
tq19    clr     ,x+
        cmpx    #ch_in+MAXCAT
        blo     tq19
tq20    lda     rp_row
        cmpa    #9
        lbhs    tq29
        lda     #$FF            ; the one furthest out not shown yet
        sta     tr_best
        ldx     #tr_bv
        jsr     clr32
        clr     rp_i
tq21    lda     rp_i
        cmpa    nexp
        bhs     tq23
        ldx     #catord
        ldb     rp_i
        lda     b,x
        sta     rp_c
        ldx     #ch_in
        tst     a,x
        bne     tq22
        jsr     rtdiff
        ldx     #ft
        ldu     #tr_bv
        jsr     cmp32u
        bls     tq22
        ldx     #tr_bv
        ldu     #ft
        jsr     cpy32
        lda     rp_c
        sta     tr_best
tq22    inc     rp_i
        bra     tq21
tq23    lda     tr_best
        cmpa    #$FF
        beq     tq29            ; (no more that moved)
        sta     rp_c
        ldx     #ch_in
        inc     a,x
        lda     rp_row
        adda    #13
        ldb     #1
        jsr     at
        lda     rp_c
        ldb     #CNAMELEN
        jsr     prcat
        lda     rp_c            ; this month
        jsr     cttot
        lda     #F_WHOLE
        ldb     #10
        jsr     prc
        lda     rp_c            ; the usual month
        ldb     #4
        mul
        ldx     #cs_mon
        abx
        lda     #F_WHOLE
        ldb     #10
        jsr     prc
        pshs    x               ; (U is not kept across the printing)
        lda     rp_c
        jsr     cttot
        tfr     x,u
        ldx     #ft             ; the difference
        jsr     cpy32
        ldu     ,s
        jsr     sub32
        lda     #F_WHOLE+F_PLUS
        ldb     #9
        jsr     prc
        lda     #32
        jsr     putc
        puls    u               ; and as a per cent of the usual month
        lda     rp_c
        jsr     cttot
        jsr     tqchg
        inc     rp_row
        lbra    tq20
tq29    tst     rp_row
        bne     tq30
        lda     #13
        ldb     #1
        jsr     at
        ldx     #s_rtnoc2
        jsr     puts
tq30    ldx     #s_r5foot
        jsr     footer
tq31    jsr     getkey
        cmpa    #K_BRK
        beq     tq39
        jsr     ispkey
        bne     tq31a
        ldx     #s_r5foot
        jsr     prscreen
        bra     tq31
tq31a
        cmpa    #K_LEFT
        beq     tq32
        cmpa    #K_RIGHT
        bne     tq31
        lda     rp_m
        ldb     rp_y
        jsr     mnext
        sta     rp_m
        stb     rp_y
        jmp     tq0
tq32    dec     rp_m
        bne     tq33
        lda     #12
        sta     rp_m
        dec     rp_y
tq33    jmp     tq0
tq39    rts

; rtrow: row A: the label at X, then the three sums at U (this month, last
; month, the usual month, "--" when there is none) with flags rt_f, and
; the change from the usual month: a per cent if rt_pc, else in dollars
rtrow   pshs    d,x,u
        ldb     #1
        jsr     at
        ldb     #8
        jsr     putsn
        ldx     4,s
        lda     rt_f
        ldb     #11
        jsr     prc
        leax    4,x
        jsr     prc
        leax    4,x
        tst     tr_n
        beq     rtrq8
        jsr     prc
        tst     rt_pc
        beq     rtrq5
        lda     #32
        jsr     putc
        tfr     x,u             ; from the usual month to this one
        ldx     4,s
        jsr     tqchg
        puls    d,x,u,pc
rtrq5    ldx     #ft             ; (the net: this month's less the usual)
        ldu     4,s
        jsr     cpy32
        leau    8,u
        jsr     sub32
        lda     #F_WHOLE+F_PLUS
        ldb     #8
        jsr     prc
        puls    d,x,u,pc
rtrq8    ldx     #s_rtdd
        ldb     #11
        jsr     putsr
        puls    d,x,u,pc

; rtyrow: row A: the label at X, then the income, spending and net at U,
; and the share saved
rtyrow  pshs    d,x,u
        ldb     #1
        jsr     at
        ldb     #8
        jsr     putsn
        ldx     4,s
        lda     #F_WHOLE
        ldb     #11
        jsr     prc
        leax    4,x
        jsr     prc
        leax    4,x
        lda     #F_WHOLE+F_PLUS
        jsr     prc
        ldx     #tin
        ldu     4,s
        jsr     cpy32
        ldx     #tnet
        leau    8,u
        jsr     cpy32
        jsr     savedpct
        bcs     rtyq9
        ldb     #8
        jsr     tqpct
rtyq9    puls    d,x,u,pc

; tqpct: tpct (tenths of a per cent) in B columns, "--" past 999.9% either way
tqpct   pshs    d,x,u
        jsr     tqbig
        bcs     tqp8
        ldx     #tpct
        jsr     prpct
        puls    d,x,u,pc
tqp8    ldx     #s_rtdd
        jsr     putsr
        puls    d,x,u,pc

; tqbig: carry set if tpct is 1000.0% or more, either way
tqbig   pshs    d,x,u
        ldx     #ft2
        ldu     #tpct
        jsr     cpy32
        jsr     abs32
        ldd     ft2
        bne     tqb8
        ldd     ft2+2
        cmpd    #10000
        bhs     tqb8
        andcc   #$FE
        puls    d,x,u,pc
tqb8    orcc    #1
        puls    d,x,u,pc

; tqchg: the change from [U] to [X] as prchg shows it, but past 999.9%
; either way as ">+999%" or "<-999%"
tqchg   pshs    d,x,u
        exg     x,u
        jsr     iszero32        ; (from nothing: "(new)")
        exg     x,u
        beq     tqc8
        ldx     #tin
        jsr     cpy32
        ldx     #tnet
        ldu     2,s
        jsr     cpy32
        ldu     #tin
        jsr     sub32
        ldx     #tpct
        ldu     #tnet
        jsr     pctof
        jsr     tqbig
        bcs     tqc5
tqc8    ldx     2,s
        ldu     4,s
        jsr     prchg
        puls    d,x,u,pc
tqc5    ldx     #s_rtup
        tst     tpct
        bpl     tqc6
        ldx     #s_rtdn
tqc6    jsr     puts
        puls    d,x,u,pc

; rtdiff: ft = how far category rp_c's month is from its usual one (+)
rtdiff  pshs    d,x,u
        lda     rp_c
        jsr     cttot
        tfr     x,u
        ldx     #ft
        jsr     cpy32
        lda     rp_c
        ldb     #4
        mul
        ldu     #cs_mon
        leau    d,u
        jsr     sub32
        jsr     abs32
        puls    d,x,u,pc

; tmidx: D = the month A of year B counted from January 2000 (0 on)
tmidx   pshs    a
        lda     #12
        mul
        addb    ,s
        adca    #0
        subd    #1
        leas    1,s
        rts

; tmdate: dm and dy from the month D counted as tmidx counts
tmdate  pshs    d
        clr     dy
tmd1    cmpd    #12
        blo     tmd2
        subd    #12
        inc     dy
        bra     tmd1
tmd2    incb
        stb     dm
        puls    d,pc

s_rth   fcc     "TRENDS, "
        fcb     0
s_rt1   fcc     "1-"
        fcb     0
s_rtup  fcc     ">+999%"
        fcb     0
s_rtdn  fcc     "<-999%"
        fcb     0
s_rtavg1 fcc    "usual: the "
        fcb     0
s_rtavg2 fcc    " months before"
        fcb     0
s_rtnone fcc    "no months before it yet"
        fcb     0
s_rtt1  fcc     "         This month Last month      Usual Change"
        fcb     0
s_rtin  fcc     "Income"
        fcb     0
s_rtout fcc     "Spending"
        fcb     0
s_rtnet fcc     "Net"
        fcb     0
s_rtsv  fcc     "Saved"
        fcb     0
s_rtdd  fcc     "--"
        fcb     0
s_rtt2  fcc     "The year     Income   Spending        Net   Saved"
        fcb     0
s_rtsofar fcc   "So far"
        fcb     0
s_rtpace fcc    "On pace"
        fcb     0
s_rtt3  fcc     "Spending    This month     Usual   Change vs usual"
        fcb     0
s_rtnoc fcc     "Nothing before this month to compare it with."
        fcb     0
s_rtnoc2 fcc    "No spending this month or in the months before."
        fcb     0
