; ===========================================================================
; export.asm -- X on the summary: every transaction written to LEDGER.CSV
; in the ledger's folder, for a spreadsheet on a PC:
;
;   Date,Payee,Category,Amount
;   2026-11-09,"Luigi Pizza","Dining Out",-68.49
;
; Income is positive and spending negative (a refund the other way round),
; the oldest first.  The file is written afresh each time.
; ===========================================================================

export  ldx     #s_xing
        jsr     status
        ldx     #dirpath
        stx     curdir
        jsr     mkdirs
        clr     dk_new
        ldx     #s_fcsv
        jsr     mkpath
        ldx     #PATH
        jsr     OS_FCREATE
        bcs     xp8
        ldx     #s_xhead
        jsr     strlen
        clra
        tfr     d,y
        jsr     OS_FWRITE
        bcs     xp7
        ldd     #0
        std     xp_i
xp1     ldd     xp_i
        cmpd    nrec
        bhs     xp6
        jsr     xpline
        ldx     #XLINE
        tfr     u,d             ; (U: the line's end)
        subd    #XLINE
        tfr     d,y
        jsr     OS_FWRITE
        bcs     xp7
        ldd     xp_i
        addd    #1
        std     xp_i
        bra     xp1
xp6     jsr     OS_FCLOSE
        bcs     xp7b
        ldx     #s_xdone        ; (said on the summary: no key)
        stx     dshmsg
        rts
xp7     jsr     OS_FCLOSE
xp7b    ldx     #s_wfail
xp8     stx     dk_msg
        lda     #5
        sta     dk_err
        jsr     dkerr
        stx     dshmsg
        rts

; xpline: transaction xp_i as a line at XLINE; U its end
xpline  ldd     xp_i
        jsr     getrec
        ldu     #XLINE
        ldd     REC+R_DATE      ; 2026-11-09
        jsr     dunpack
        lda     #'2'
        sta     ,u+
        lda     dy
        ldb     #'0'
        cmpa    #100
        blo     xl1
        suba    #100
        incb
xl1     stb     ,u+
        jsr     xp2d
        lda     #'-'
        sta     ,u+
        lda     dm
        jsr     xp2d
        lda     #'-'
        sta     ,u+
        lda     dd
        jsr     xp2d
        ldd     REC+R_PAY       ; ,"payee"
        jsr     payname
        ldx     #PNAME
        jsr     xpquote
        lda     REC+R_CAT       ; ,"category"
        jsr     catp
        ldb     #CNAMELEN
        ldy     #XNAME
xl2     lda     ,x+
        sta     ,y+
        decb
        bne     xl2
        clr     ,y
        ldx     #XNAME
        jsr     xpquote
        lda     #','            ; ,amount: spending -, income +, a refund
        sta     ,u+             ;   the other way
        lda     REC+R_CAT
        jsr     isinc
        tfr     cc,b
        andb    #4              ; (Z set: spending)
        lda     REC+R_CAT
        anda    #R_NEG
        beq     xl3
        eorb    #4
xl3     tstb
        beq     xl4
        lda     #'-'
        sta     ,u+
xl4     clr     pn32            ; the cents
        lda     REC+R_AMT
        sta     pn32+1
        ldd     REC+R_AMT+1
        std     pn32+2
        ldx     #pn32
        jsr     utoa            ; dgt: ten digits, the last two the cents
        ldx     #dgt
        ldb     #7              ; leading zeros off (one is kept)
xl5     lda     ,x
        cmpa    #'0'
        bne     xl6
        leax    1,x
        decb
        bne     xl5
xl6     lda     ,x+
        sta     ,u+
        cmpx    #dgt+8
        blo     xl6
        lda     #'.'
        sta     ,u+
        ldd     dgt+8
        std     ,u++
        ldd     #$0D0A          ; CR LF
        std     ,u++
        rts

; xp2d: A (0-99) as two digits at U
xp2d    ldb     #'0'
xd1     cmpa    #10
        blo     xd2
        suba    #10
        incb
        bra     xd1
xd2     stb     ,u+
        adda    #'0'
        sta     ,u+
        rts

; xpquote: ,"the string at X" at U (a " in it doubled, as CSV has it)
xpquote lda     #','
        sta     ,u+
        lda     #'"'
        sta     ,u+
xq1     lda     ,x+
        beq     xq9
        sta     ,u+
        cmpa    #'"'
        bne     xq1
        sta     ,u+
        bra     xq1
xq9     lda     #'"'
        sta     ,u+
        rts

s_fcsv  fcc     "LEDGER  CSV"
s_xhead fcc     "Date,Payee,Category,Amount"
        fcb     13,10,0
s_xing  fcc     "Writing LEDGER.CSV..."
        fcb     0
s_xdone fcc     "Every entry written to LEDGER.CSV."
        fcb     0
