; ===========================================================================
; prall.asm -- the printer, the part kept below $8000 on the CoCo 2 (the
; rest is print.asm): a report that pages printed whole, and what came of
; the printing.
; ===========================================================================

; prpages: a report that pages with UP and DOWN printed whole, not just
; the page shown: the title, a blank line and the rows above the list
; (row A is its first, B rows a page), then the list's rows page by page,
; then what is under the list on the last page (the totals).  X draws page
; A (all the screen, its key bar too), or sets carry when there is no such
; page and draws nothing; page $FF puts back the place shown before, which
; the caller has left in lp_sv.  It is put back after, stopped or not.
prpages pshs    d,x,y
        sta     lp_r0
        stb     lp_rn
        stx     lp_fn
        jsr     lpstart
        clr     lp_pg
        clra                    ; the first page
        jsr     [lp_fn]
        ldx     #s_prfoot
        jsr     footer
        clra                    ; the title
        jsr     prrow
        bcs     lpg8
        jsr     prcr
        bcs     lpg8
        lda     #1              ; the heading
lpg1    cmpa    lp_r0
        bhs     lpg2
        jsr     prrow
        bcs     lpg8
        inca
        bra     lpg1
lpg2    lda     lp_r0           ; each page's rows
        sta     lp_row
lpg3    lda     lp_row
        jsr     rowblank
        beq     lpg4
        jsr     prrow
        bcs     lpg8
lpg4    inc     lp_row
        lda     lp_row
        suba    lp_r0
        cmpa    lp_rn
        blo     lpg3
        inc     lp_pg           ; the next page, if there is one
        lda     lp_pg
        jsr     [lp_fn]
        bcs     lpg5
        ldx     #s_prfoot
        jsr     footer
        bra     lpg2
lpg5    lda     #ROWS-2         ; under the list: to the last row with
lpg6    jsr     rowblank        ;   anything on it
        bne     lpg6a
        deca
        bne     lpg6
lpg6a   sta     lp_last
        lda     lp_r0
        adda    lp_rn
lpg7    cmpa    lp_last
        bhi     lpg7a
        jsr     prrow
        bcs     lpg8
        inca
        bra     lpg7
lpg7a   jsr     prcr
lpg8    lda     #$FF            ; the place shown before
        jsr     [lp_fn]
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
