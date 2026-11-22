; ===========================================================================
; pie.asm -- report 5: where the money goes, as a pie chart.
;
; The month's (or, with Y, the year's) spending by category: the nine
; biggest each a slice in its colour (report 2's colours, biggest first),
; the rest together as Other in grey, clockwise from the top.  Beside it the
; key: each slice's colour, category, amount and share.
;
; The pie is drawn a line of the bitmap at a time, each line a few runs the
; blitter fills.  A slice starts at its angle (in 512ths of a turn); where
; that edge crosses a line is its height from the middle times the tangent
; of the angle (TANTAB, from build.py), so a line needs a multiply per edge,
; no more.  On the top half the edges come left to right in the order of
; their angles (those past 3/4 of a turn first); on the bottom half the
; other way round.
; ===========================================================================

PZ_R    equ     96              ; the radius, in bitmap dots
PZ_CX   equ     212             ; the middle
PZ_CY   equ     176
PZ_MAX  equ     10              ; slices: nine and Other
PZ_KEYC equ     25              ; the key: its colour's column, then the
PZ_NAMC equ     26              ;   name's, the amount's, the share's
PZ_AMTC equ     37
PZ_PCTC equ     44

rppie   jsr     rpstart
        clr     rp_yr
rpz0    lda     #T_REP
        jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_pzh
        jsr     puts
        tst     rp_yr
        bne     rpz1
        lda     rp_m
        jsr     prmon
        lda     #32
        jsr     putc
        lda     rp_m
        ldb     rp_y
        jsr     monthsum
        bra     rpz2
rpz1    ldb     rp_y
        jsr     yearsum
rpz2    lda     rp_y
        jsr     pryear
        ldx     #rp_tot         ; the whole of the spending
        ldu     #tout
        jsr     cpy32
        jsr     rankexp
        jsr     pzslices
        tst     pz_n
        bne     rpz3
        lda     #10
        ldb     #1
        jsr     at
        ldx     #s_pznone
        jsr     puts
        bra     rpz4
rpz3    jsr     pzdraw
        jsr     pzkey
        lda     #21             ; the total
        ldb     #1
        jsr     at
        ldx     #s_pztot
        jsr     puts
        ldx     #rp_tot
        clra
        ldb     #12
        jsr     prc
rpz4    ldx     #s_pzfoot
        jsr     footer
rpz5    jsr     getkey
        jsr     upcase
        cmpa    #K_BRK
        beq     rpz9
        cmpa    #'M'
        beq     rpzm
        cmpa    #'Y'
        beq     rpzy
        cmpa    #K_LEFT
        beq     rpzl
        cmpa    #K_RIGHT
        bne     rpz5
        tst     rp_yr           ; on
        bne     rpzr2
        lda     rp_m
        ldb     rp_y
        jsr     mnext
        sta     rp_m
        stb     rp_y
        lbra    rpz0
rpzr2   inc     rp_y
        lbra    rpz0
rpzl    tst     rp_yr           ; back
        bne     rpzl2
        dec     rp_m
        lbne    rpz0
        lda     #12
        sta     rp_m
rpzl2   dec     rp_y
        lbra    rpz0
rpzm    clr     rp_yr
        lbra    rpz0
rpzy    lda     #1
        sta     rp_yr
        lbra    rpz0
rpz9    rts

; pzslices: pz_n slices from rank (the biggest nine, then Other if there is
; more): pz_cat their categories ($FF Other), pz_val their totals, pz_col
; their colours, pz_b where each starts (512ths of a turn; pz_b+2*pz_n is
; 512).  None if there is no spending.
pzslices pshs   d,x,y,u
        clr     pz_n
        ldx     #rp_tot
        tst     ,x
        lbmi    pzs9
        jsr     iszero32
        lbeq    pzs9
        ldx     #ft             ; ft: what the slices so far hold
        jsr     clr32
pzs1    lda     pz_n
        cmpa    nrank
        bhs     pzs4
        cmpa    #PZ_MAX-1
        bhs     pzs3
        ldx     #rank
        lda     a,x
        jsr     cttot
        tst     ,x              ; (only what was spent)
        bmi     pzs4
        jsr     iszero32
        beq     pzs4
        tfr     x,u
        ldb     pz_n
        ldx     #pz_cat
        sta     b,x
        ldx     #rkcol
        lda     b,x
        ldx     #pz_col
        sta     b,x
        lda     #4
        mul
        ldx     #pz_val
        leax    d,x
        jsr     cpy32
        ldx     #ft
        jsr     add32
        inc     pz_n
        bra     pzs1
pzs3    ldb     pz_n            ; Other: the rest
        lda     #4
        mul
        ldx     #pz_val
        leax    d,x
        ldu     #rp_tot
        jsr     cpy32
        ldu     #ft
        jsr     sub32
        tst     ,x
        bmi     pzs4
        jsr     iszero32
        beq     pzs4
        ldb     pz_n
        ldx     #pz_cat
        lda     #$FF
        sta     b,x
        ldx     #pz_col
        lda     #C_AXIS
        sta     b,x
        inc     pz_n
pzs4    ldx     #ft             ; where each starts: what is before it,
        jsr     clr32           ;   as a share of 512
        clr     pz_i
pzs5    ldx     #ft
        ldu     #rp_tot
        ldd     #512
        jsr     scale
        cmpd    #512
        bls     pzs6
        ldd     #512
pzs6    pshs    d               ; (scale's answer)
        ldb     pz_i
        lslb
        ldx     #pz_b
        abx
        puls    d
        std     ,x
        lda     pz_i
        cmpa    pz_n
        bhs     pzs9
        ldb     #4
        mul
        ldu     #pz_val
        leau    d,u
        ldx     #ft
        jsr     add32
        inc     pz_i
        bra     pzs5
pzs9    puls    d,x,y,u,pc

; pzdraw: the pie
pzdraw  pshs    d,x,y,u
        ; the edges the top half meets, left to right: those from 3/4 of a
        ; turn on, then those before a quarter
        clr     pz_nu
        clr     pz_i
pzd1    lda     pz_i            ; (pz_b+2*pz_n is 512: never one of them)
        cmpa    pz_n
        bhs     pzd2
        jsr     pzang
        cmpd    #384
        bls     pzd1n
        lda     pz_i
        jsr     pzaddu
pzd1n   inc     pz_i
        bra     pzd1
pzd2    clr     pz_i
pzd2a   lda     pz_i
        cmpa    pz_n
        bhs     pzd3
        jsr     pzang
        cmpd    #128
        bhs     pzd3
        lda     pz_i
        jsr     pzaddu
        inc     pz_i
        bra     pzd2a
        ; the bottom half's, left to right: from 3/4 of a turn down to a
        ; quarter
pzd3    clr     pz_nl
        lda     pz_n
        sta     pz_i
pzd3a   dec     pz_i
        bmi     pzd4
        lda     pz_i
        jsr     pzang
        cmpd    #384
        bhs     pzd3a
        cmpd    #128
        bls     pzd4
        ldb     pz_nl
        ldx     #pz_ll
        lda     pz_i
        sta     b,x
        inc     pz_nl
        bra     pzd3a
pzd4    ldb     pz_n            ; the slice straight down (a bottom line
        stb     pz_s256         ;   that meets no edge is all that one)
pzd4a   dec     pz_s256
        lda     pz_s256
        beq     pzd5
        jsr     pzang
        cmpd    #256
        bhi     pzd4a
pzd5    ldd     #1              ; and the lines, top to bottom, each
        std     bf_h            ;   one dot high
        ldd     #PZ_CY-PZ_R
        std     bf_y
        ldd     #1-2*PZ_R       ; v: the line's height from the middle,
        std     pz_v            ;   in half dots
        clr     pz_w
pzd6    jsr     pzline
        ldd     bf_y
        addd    #1
        std     bf_y
        ldd     pz_v
        addd    #2
        std     pz_v
        cmpd    #2*PZ_R
        blt     pzd6
        puls    d,x,y,u,pc
; pzang: D the angle slice A starts at
pzang   pshs    x
        ldx     #pz_b
        lsla
        ldd     a,x
        puls    x,pc
; pzaddu: slice A to the top half's list
pzaddu  ldb     pz_nu
        ldx     #pz_ul
        sta     b,x
        inc     pz_nu
        rts

; pzline: one line of the pie: v in pz_v, on bitmap line bf_y
pzline  pshs    d,x,y,u
        ldd     pz_v            ; |v|
        bpl     pzl1
        coma
        comb
        addd    #1
pzl1    std     pz_av
        std     MUL_A           ; the half width w: (2w)^2 <= (2R)^2 - v^2
        std     MUL_B
        ldd     #4*PZ_R*PZ_R
        subd    MUL_P+2
        std     pz_lim
pzl2    lda     pz_w            ; wider while it fits ...
        inca
        lsla
        tfr     a,b
        mul
        cmpd    pz_lim
        bhi     pzl3
        inc     pz_w
        bra     pzl2
pzl3    lda     pz_w            ; ... narrower while it does not
        beq     pzl4
        lsla
        tfr     a,b
        mul
        cmpd    pz_lim
        bls     pzl4
        dec     pz_w
        bra     pzl3
pzl4    tst     pz_w
        lbeq    pzl9
        clra                    ; the run starts at -w
        ldb     pz_w
        coma
        comb
        addd    #1
        std     pz_px
        clr     pz_i
        ldd     pz_v
        bpl     pzlo
        ldx     #pz_ul          ; the top half: first the slice before the
        lda     ,x              ;   first edge, each edge then its own slice
        deca
        bpl     pzt1
        lda     pz_n
        deca
pzt1    sta     pz_c
pzt2    lda     pz_i
        cmpa    pz_nu
        bhs     pzend
        ldx     #pz_ul
        lda     a,x
        sta     pz_k
        jsr     pzx             ; D: where its edge crosses
        jsr     pzrun
        bcs     pzend
        lda     pz_k
        sta     pz_c
        inc     pz_i
        bra     pzt2
pzlo    lda     pz_s256         ; the bottom half: the first edge's slice,
        ldb     pz_nl           ;   each edge then the one before it
        beq     pzb1
        lda     pz_ll
pzb1    sta     pz_c
pzb2    lda     pz_i
        cmpa    pz_nl
        bhs     pzend
        ldx     #pz_ll
        lda     a,x
        sta     pz_k
        jsr     pzx
        jsr     pzrun
        bcs     pzend
        lda     pz_k
        deca
        sta     pz_c
        inc     pz_i
        bra     pzb2
pzend   clra                    ; the rest of the line, to +w
        ldb     pz_w
        jsr     pzrun
pzl9    puls    d,x,y,u,pc

; pzrun: the run from pz_px to D (both from the middle) in slice pz_c's
; colour, and pz_px = D.  Carry set if D is past the end of the line (+w);
; a D before its start (-w) only moves pz_px.
pzrun   pshs    d
        clra
        ldb     pz_w
        cmpd    ,s              ; past +w: to +w, and that is the line
        bgt     pzr1
        std     ,s
        orcc    #1
        pshs    cc
        bra     pzr2
pzr1    andcc   #$FE
        pshs    cc
pzr2    ldd     1,s
        subd    pz_px           ; its width
        ble     pzr8
        std     bf_w
        ldd     pz_px
        addd    #PZ_CX
        std     bf_x
        ldx     #pz_col
        ldb     pz_c
        lda     b,x
        jsr     blitfill
pzr8    ldd     1,s             ; (one before -w: no further than -w)
        cmpd    pz_px
        blt     pzr9
        std     pz_px
pzr9    puls    cc
        puls    d,pc

; pzx: D where slice pz_k's edge crosses this line, from the middle (dots,
; signed; far out ones held at +-255)
pzx     pshs    x,u
        lda     pz_k
        jsr     pzang
        tst     pz_v
        bmi     pzx1
        subd    #256            ; the bottom half: tan(angle - 1/2 turn),
        bpl     pzx2            ;   and the edge goes the other way
        coma
        comb
        addd    #1
        clr     pz_neg
        bra     pzx3
pzx2    lda     #1
        sta     pz_neg
        tfr     d,u
        bra     pzx4
pzx1    clr     pz_neg          ; the top half: past 3/4 of a turn, to the
        cmpd    #128            ;   left
        blo     pzx4u
        subd    #512
        coma
        comb
        addd    #1
        inc     pz_neg
pzx3    tfr     d,u
        bra     pzx4
pzx4u   tfr     d,u
pzx4    tfr     u,d             ; |v| x tan / 512
        lslb                    ; (angles here are 0-127)
        ldx     #TANTAB
        abx
        ldd     ,x
        std     MUL_A
        ldd     pz_av
        std     MUL_B
        ldd     MUL_P+1         ; (x 256: then / 2)
        tst     MUL_P           ; (more than 16 bits: far out)
        bne     pzx5
        lsra
        rorb
        cmpd    #255
        bls     pzx6
pzx5    ldd     #255
pzx6    tst     pz_neg
        beq     pzx9
        coma
        comb
        addd    #1
pzx9    puls    x,u,pc

; pzkey: the key beside the pie
pzkey   pshs    d,x,u
        lda     #PZ_MAX         ; the rows, around the pie's middle
        suba    pz_n
        lsra
        adda    #6
        sta     pz_row
        clr     pz_i
pzk1    lda     pz_i
        cmpa    pz_n
        lbhs    pzk9
        ldb     pz_row          ; its colour
        lda     #8
        mul
        addb    #1
        stb     gy
        lda     #6
        sta     gh
        lda     #PZ_KEYC*5+1
        sta     gx
        lda     #3
        sta     gw
        ldx     #pz_col
        ldb     pz_i
        lda     b,x
        sta     gcol
        jsr     fill
        clr     gcol
        lda     pz_row          ; its name
        ldb     #PZ_NAMC
        jsr     at
        ldx     #pz_cat
        ldb     pz_i
        lda     b,x
        cmpa    #$FF
        bne     pzk2
        ldx     #s_pzoth
        ldb     #CNAMELEN-1
        jsr     putsn
        bra     pzk3
pzk2    ldb     #CNAMELEN-1
        jsr     prcat
pzk3    lda     pz_row          ; how much
        ldb     #PZ_AMTC
        jsr     at
        ldb     pz_i
        lda     #4
        mul
        ldx     #pz_val
        leax    d,x
        stx     rp_p
        lda     #F_WHOLE
        ldb     #7
        jsr     prc
        lda     pz_row          ; and its share (of the whole: pctof
        ldb     #PZ_PCTC        ;   divides by tin)
        jsr     at
        ldx     #tin
        ldu     #rp_tot
        jsr     cpy32
        ldx     #tpct
        ldu     rp_p
        jsr     pctof
        ldb     #7
        jsr     prpct
        inc     pz_row
        inc     pz_i
        lbra    pzk1
pzk9    puls    d,x,u,pc

        include "build/tan.asm"

s_pzh   fcc     "WHERE THE MONEY GOES, "
        fcb     0
s_pznone fcc    "Nothing was spent in this time."
        fcb     0
s_pztot fcc     "Total spending"
        fcb     0
s_pzoth fcc     "Other"
        fcb     0
s_pzfoot fcc    "{<} {>} back/on {M}onth {Y}ear {Esc} back"
        fcb     0
