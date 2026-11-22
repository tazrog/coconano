; ===========================================================================
; num.asm -- money and dates.  Money is cents: 3 bytes in a transaction
; (up to 167,772.15), 4-byte signed sums everywhere else, big end first.
; ===========================================================================

; clr32: [X] = 0
clr32   pshs    d
        ldd     #0
        std     ,x
        std     2,x
        puls    d,pc

; cpy32: [X] = [U]
cpy32   pshs    d
        ldd     ,u
        std     ,x
        ldd     2,u
        std     2,x
        puls    d,pc

; ld24: [X] = the 3-byte [U]
ld24    pshs    d
        clr     ,x
        lda     ,u
        sta     1,x
        ldd     1,u
        std     2,x
        puls    d,pc

; add32: [X] += [U]
add32   pshs    d
        ldd     2,x
        addd    2,u
        std     2,x
        ldd     ,x
        adcb    1,u
        adca    ,u
        std     ,x
        puls    d,pc

; sub32: [X] -= [U]
sub32   pshs    d
        ldd     2,x
        subd    2,u
        std     2,x
        ldd     ,x
        sbcb    1,u
        sbca    ,u
        std     ,x
        puls    d,pc

; neg32: [X] = -[X]
neg32   pshs    d
        com     ,x
        com     1,x
        com     2,x
        com     3,x
        ldd     2,x
        addd    #1
        std     2,x
        ldd     ,x
        adcb    #0
        adca    #0
        std     ,x
        puls    d,pc

; abs32: [X] made positive; carry set if it was negative
abs32   tst     ,x
        bpl     ab1
        jsr     neg32
        orcc    #1
        rts
ab1     andcc   #$FE
        rts

; cmp32u: [X] against [U], unsigned: the flags as for X - U (C, Z)
cmp32u  pshs    d
        ldd     ,x
        cmpd    ,u
        bne     cu9
        ldd     2,x
        cmpd    2,u
cu9     puls    d,pc

; cmp32s: [X] against [U], signed: carry set if X < U, Z if equal
cmp32s  pshs    d
        ldd     ,x
        cmpd    ,u
        bne     cs1_n
        ldd     2,x
        cmpd    2,u
        beq     cs8
        blo     cs7
        bra     cs6
cs1_n     blt     cs7
cs6     lda     #1              ; greater
        andcc   #$FE
        puls    d,pc
cs7     lda     #1              ; less
        orcc    #1
        puls    d,pc
cs8     andcc   #$FE            ; equal: Z set
        orcc    #4
        puls    d,pc

; iszero32: Z set if [X] is 0
iszero32 pshs   d
        ldd     ,x
        bne     iz9
        ldd     2,x
iz9     puls    d,pc

; ---------------------------------------------------------------------------
; div32: dvn / dvd, unsigned: the quotient in dvn, the remainder in dvr
div32   pshs    d
        ldd     #0
        std     dvr
        std     dvr+2
        lda     #32
        sta     dcnt
dv1     lsl     dvn+3
        rol     dvn+2
        rol     dvn+1
        rol     dvn
        rol     dvr+3
        rol     dvr+2
        rol     dvr+1
        rol     dvr
        ldd     dvr+2
        subd    dvd+2
        pshs    d
        ldd     dvr
        sbcb    dvd+1
        sbca    dvd
        bcs     dv2
        std     dvr
        puls    d
        std     dvr+2
        inc     dvn+3
        bra     dv3
dv2     leas    2,s
dv3     dec     dcnt
        bne     dv1
        puls    d,pc

; sdiv32: dvn / dvd, signed (the remainder unsigned)
sdiv32  pshs    d,x
        clr     dsgn
        ldx     #dvn
        jsr     abs32
        bcc     sd1
        com     dsgn
sd1     ldx     #dvd
        jsr     abs32
        bcc     sd2
        com     dsgn
sd2     jsr     div32
        tst     dsgn
        beq     sd9
        ldx     #dvn
        jsr     neg32
sd9     puls    d,x,pc

; divw: [X] = [X] / D, signed, D a positive 16-bit divisor
divw    pshs    d,u
        std     dvd+2
        ldd     #0
        std     dvd
        ldu     #dvn
        exg     x,u
        jsr     cpy32
        exg     x,u
        jsr     sdiv32
        ldu     #dvn
        jsr     cpy32
        puls    d,u,pc

; mulw: [X] = [X] * D (D unsigned 16-bit; [X] signed; the low 32 bits)
mulw    pshs    d,y,u
        std     mm16
        ldu     #mmul
        exg     x,u
        jsr     cpy32           ; mmul = [X]
        exg     x,u
        jsr     clr32           ; [X] = 0
        ldy     #16
mw1     lsl     3,x             ; [X] <<= 1
        rol     2,x
        rol     1,x
        rol     ,x
        lsl     mm16+1
        rol     mm16
        bcc     mw2
        ldu     #mmul
        jsr     add32
mw2     leay    -1,y
        bne     mw1
        puls    d,y,u,pc

; ---------------------------------------------------------------------------
;  utoa: the unsigned [X] as ten digits at dgt
utoa    pshs    d,x,y,u
        ldu     #ut
        exg     x,u
        jsr     cpy32
        ldy     #pow10
        ldu     #dgt
ua1     lda     #'0'
        sta     ,u
ua2     ldd     ut+2            ; ut -= the power while it can
        subd    2,y
        pshs    d
        ldd     ut
        sbcb    1,y
        sbca    ,y
        bcs     ua3
        std     ut
        puls    d
        std     ut+2
        inc     ,u
        bra     ua2
ua3     leas    2,s
        leau    1,u
        leay    4,y
        cmpy    #pow10+40
        blo     ua1
        puls    d,x,y,u,pc
pow10   fdb     $3B9A,$CA00     ; 1000000000
        fdb     $05F5,$E100     ; 100000000
        fdb     $0098,$9680     ; 10000000
        fdb     $000F,$4240     ; 1000000
        fdb     $0001,$86A0     ; 100000
        fdb     $0000,$2710     ; 10000
        fdb     $0000,$03E8     ; 1000
        fdb     $0000,$0064     ; 100
        fdb     $0000,$000A     ; 10
        fdb     $0000,$0001     ; 1

; fmtc: the signed cents [X] as text at NUMBUF (X left at it).  A's bits:
;   1 whole dollars (rounded), 2 a + before what is more than 0,
;   4 short: 850, 4.5k, 45k, 1.2M (whole dollars)
F_WHOLE equ     1
F_PLUS  equ     2
F_SHORT equ     4
fmtc    pshs    d,y,u
        sta     fflag
        ldu     #ft
        exg     x,u
        jsr     cpy32
        jsr     abs32
        rol     fneg            ; (the carry: it was negative)
        lda     fflag
        anda    #F_WHOLE+F_SHORT
        beq     fc1
        ldd     ft+2            ; whole dollars: (cents + 50) / 100
        addd    #50
        std     ft+2
        ldd     ft
        adcb    #0
        adca    #0
        std     ft
        ldd     #100
        jsr     divw
fc1     ldu     #NUMBUF
        lda     fneg
        anda    #1
        beq     fc2
        lda     #'-'
        sta     ,u+
        bra     fc3
fc2     lda     fflag
        anda    #F_PLUS
        beq     fc3
        jsr     iszero32
        beq     fc3
        lda     #'+'
        sta     ,u+
fc3     lda     fflag
        anda    #F_SHORT
        bne     fshort
        jsr     utoa
        lda     fflag
        anda    #F_WHOLE
        beq     fc4
        ldb     #10             ; whole: all ten digits are the dollars
        bra     fc5
fc4     ldb     #8              ; cents: eight, then two after the point
fc5     jsr     fdigits
        lda     fflag
        anda    #F_WHOLE
        bne     fc9
        lda     #'.'
        sta     ,u+
        ldd     dgt+8
        std     ,u++
fc9     clr     ,u
        ldx     #NUMBUF
        clr     fneg
        puls    d,y,u,pc

; fdigits: the first B digits of dgt to U, no leading zeros (at least
; one digit), a comma every three
fdigits pshs    x
        ldx     #dgt
        stb     fdn
fdg1    lda     fdn             ; skip the zeros in front
        cmpa    #1
        beq     fdg2
        lda     ,x
        cmpa    #'0'
        bne     fdg2
        leax    1,x
        dec     fdn
        bra     fdg1
fdg2    lda     ,x+
        sta     ,u+
        dec     fdn
        beq     fdg9
        lda     fdn             ; a comma when a multiple of 3 is left
fdg3    suba    #3
        bhi     fdg3
        bne     fdg2
        lda     #','
        sta     ,u+
        bra     fdg2
fdg9    puls    x,pc

; fshort: ft (whole dollars) in three or four characters
fshort  ldd     ft
        bne     fs2
        ldd     ft+2
        cmpd    #1000
        bhs     fs1
        jsr     utoa            ; under 1000: as it is
        ldb     #10
        jsr     fdigits
        bra     fc9
fs1     cmpd    #10000          ; under 10,000: 4.5k
        bhs     fs2
        ldd     #100
        ldx     #ft
        jsr     divw
        ldb     #'k'
        bra     fspt
fs2     ldx     #ft             ; under a million: 45k
        ldd     #$000F
        cmpd    ft
        blo     fs3
        bhi     fs2a
        ldd     ft+2
        cmpd    #$4240
        bhs     fs3
fs2a    ldd     #1000
        jsr     divw
        ldb     #'k'
        bra     fsn
fs3     ldd     #$0098          ; under ten million: 1.2M
        cmpd    ft
        blo     fs4
        bhi     fs3a
        ldd     ft+2
        cmpd    #$9680
        bhs     fs4
fs3a    ldd     #50000          ; (/100000 as /50000 then /2)
        jsr     divw
        lsr     ft
        ror     ft+1
        ror     ft+2
        ror     ft+3
        ldb     #'M'
        bra     fspt
fs4     ldd     #50000          ; /1000000
        jsr     divw
        ldd     #20
        jsr     divw
        ldb     #'M'
        bra     fsn
fspt    stb     ,-s             ; d.d and the letter
        jsr     utoa
        lda     dgt+8
        sta     ,u+
        lda     #'.'
        sta     ,u+
        lda     dgt+9
        sta     ,u+
        lda     ,s+
        sta     ,u+
        bra     fc9
fsn     stb     ,-s             ; whole and the letter
        jsr     utoa
        ldb     #10
        jsr     fdigits
        lda     ,s+
        sta     ,u+
        bra     fc9

; prc: the cents [X] right-justified in B columns, with fmtc's flags A
prc     pshs    d,x
        jsr     fmtc
        ldb     1,s
        jsr     putsr
        puls    d,x,pc

; prnum: the unsigned 16-bit D at the cursor
prnum   pshs    d,x
        std     pn32+2
        ldd     #0
        std     pn32
        ldx     #pn32
        clra
        jsr     fmtw
        jsr     puts
        puls    d,x,pc
; prnumr: the unsigned D right-justified in fdw columns
prnumr  pshs    d,x
        std     pn32+2
        ldd     #0
        std     pn32
        ldx     #pn32
        jsr     fmtw
        ldb     fdw
        jsr     putsr
        puls    d,x,pc
; fmtw: the unsigned [X] as plain digits (no commas) at NUMBUF, X at it
fmtw    pshs    d,u
        jsr     utoa
        ldx     #dgt
        ldb     #9
fw1     lda     ,x
        cmpa    #'0'
        bne     fw2
        leax    1,x
        decb
        bne     fw1
fw2     ldu     #NUMBUF
        jsr     strcpyn9
        ldx     #NUMBUF
        puls    d,u,pc
strcpyn9 incb                   ; B+1 characters of X to U, then 0
        jsr     strcpyn
        rts

; prpct: the signed tenths of a per cent [X] as "12.3%"  in B columns
prpct   pshs    d,x,u
        ldu     #ft
        exg     x,u
        jsr     cpy32
        jsr     abs32
        rol     fneg
        jsr     utoa
        ldu     #NUMBUF
        lda     fneg
        anda    #1
        beq     pp1
        lda     #'-'
        sta     ,u+
pp1     clr     fneg
        ldb     #9
        jsr     fdigits
        lda     #'.'
        sta     ,u+
        lda     dgt+9
        sta     ,u+
        lda     #'%'
        sta     ,u+
        clr     ,u
        ldx     #NUMBUF
        ldb     1,s
        jsr     putsr
        puls    d,x,u,pc

; ---------------------------------------------------------------------------
; mul10: [X] *= 10
mul10   pshs    d
        ldd     #10
        jsr     mulw
        puls    d,pc

; parsamt: the amount typed at X as cents in pamt (3 bytes); carry set if it
; is not one, is 0, or is more than 167,772.15
parsamt pshs    d,x,u
        ldu     #pa32
        exg     x,u
        jsr     clr32
        exg     x,u
        clr     pafrac          ; digits after the point: -1 none yet
        dec     pafrac
        clr     pandig
pm1_n     lda     ,x+
        beq     pm8_n
        cmpa    #'$'
        beq     pm1_n
        cmpa    #','
        beq     pm1_n
        cmpa    #32
        beq     pm1_n
        cmpa    #'.'
        bne     pm2_n
        tst     pafrac
        bpl     pmbad           ; two points
        clr     pafrac
        bra     pm1_n
pm2_n     cmpa    #'0'
        blo     pmbad
        cmpa    #'9'
        bhi     pmbad
        tst     pafrac
        bmi     pm3_n
        ldb     pafrac
        cmpb    #2
        bhs     pm1_n             ; past cents: ignored
        inc     pafrac
pm3_n     inc     pandig
        suba    #'0'
        pshs    a,x
        ldx     #pa32
        jsr     mul10
        puls    a
        adda    pa32+3
        sta     pa32+3
        bcc     pm4_n
        inc     pa32+2
        bne     pm4_n
        inc     pa32+1
        bne     pm4_n
        inc     pa32
pm4_n     puls    x
        lda     pa32
        bne     pmbad           ; far too big
        bra     pm1_n
pm8_n     tst     pandig
        beq     pmbad
        ldx     #pa32           ; scale to cents
        lda     pafrac
        bpl     pm9_n
        clra
pm9_n     cmpa    #2
        beq     pm10
        jsr     mul10
        inca
        bra     pm9_n
pm10    lda     pa32
        bne     pmbad
        ldd     pa32+2
        bne     pm11
        tst     pa32+1
        beq     pmbad
pm11    std     pamt+1
        lda     pa32+1
        sta     pamt
pmok    andcc   #$FE
        puls    d,x,u,pc
pmbad   orcc    #1
        puls    d,x,u,pc

; ---------------------------------------------------------------------------
; dates: dy year-2000 (0-127), dm month 1-12, dd day 1-31

; dpack: D the date dy/dm/dd
dpack   lda     dm
        lsra
        lsra
        lsra
        sta     dtmp            ; month bit 3
        lda     dy
        lsla
        ora     dtmp
        pshs    a
        lda     dm
        anda    #7
        ldb     #32
        mul                     ; month bits 2-0 to 7-5
        orb     dd
        puls    a,pc

; dunpack: the date D into dy/dm/dd
dunpack pshs    d
        lsra
        sta     dy
        lda     ,s
        anda    #1
        ldb     1,s
        lsrb
        lsrb
        lsrb
        lsrb
        lsrb
        lsla
        lsla
        lsla
        pshs    a
        orb     ,s+
        stb     dm
        lda     1,s
        anda    #31
        sta     dd
        puls    d,pc

; dim: A the days in month dm of year dy
dim     pshs    x
        ldx     #mdays-1
        lda     dm
        lda     a,x
        cmpa    #28
        bne     dim9
        lda     dy              ; February: a leap year?
        anda    #3
        bne     dim8
        lda     dy
        cmpa    #100            ; (2100 is not)
        beq     dim8
        lda     #29
        puls    x,pc
dim8    lda     #28
dim9    puls    x,pc
mdays   fcb     31,28,31,30,31,30,31,31,30,31,30,31

; dvalid: carry clear if dy/dm/dd is a real date
dvalid  pshs    a
        lda     dy
        cmpa    #127
        bhi     dvbad
        lda     dm
        beq     dvbad
        cmpa    #12
        bhi     dvbad
        lda     dd
        beq     dvbad
        jsr     dim
        cmpa    dd
        blo     dvbad
        andcc   #$FE
        puls    a,pc
dvbad   orcc    #1
        puls    a,pc

; dstep: D the date D a day on (dsx 1) or back (dsx -1), across the ends
; of months (their own lengths, February's in a leap year) and years; or
; a month on (dsx 2) or back (dsx -2), the same day of it, or its last if
; it is shorter (January 31st on a month: February 28th or 29th).
; Carry set if that is past the dates there are.
dstep   jsr     dunpack
        lda     dsx
        cmpa    #2
        beq     dstm1
        cmpa    #-2
        beq     dstm2
        tst     dsx
        bmi     dst5
        inc     dd              ; tomorrow
        jsr     dim
        cmpa    dd
        bhs     dst8
        lda     #1              ; past the month's last: the 1st of the next
        sta     dd
        inc     dm
        lda     dm
        cmpa    #13
        blo     dst8
        lda     #1
        sta     dm
        inc     dy
        bra     dst8
dst5    dec     dd              ; yesterday
        bne     dst8
        dec     dm              ; before the 1st: the last of the month before
        bne     dst6
        lda     #12
        sta     dm
        dec     dy
dst6    jsr     dim
        sta     dd
        bra     dst8
dstm1   inc     dm              ; a month on
        lda     dm
        cmpa    #13
        blo     dstm3
        lda     #1
        sta     dm
        inc     dy
        bra     dstm3
dstm2   dec     dm              ; a month back
        bne     dstm3
        lda     #12
        sta     dm
        dec     dy
dstm3   jsr     dim             ; (past the month's last: its last)
        cmpa    dd
        bhs     dst8
        sta     dd
dst8    jsr     dvalid
        bcs     dst9
        jsr     dpack
        andcc   #$FE
dst9    rts

; fmtdate: the date D as MM/DD/YYYY at NUMBUF (X at it); fmtds: MM/DD/YY
fmtdate pshs    d,u
        jsr     dunpack
        ldu     #NUMBUF
        jsr     fd2m
        lda     #20             ; the year: 20yy, or 21yy
        ldb     dy
        cmpb    #100
        blo     fdt1
        lda     #21
        subb    #100
fdt1    pshs    b
        jsr     two
        puls    a
        jsr     two
        clr     ,u
        ldx     #NUMBUF
        puls    d,u,pc
fmtds   pshs    d,u
        jsr     dunpack
        ldu     #NUMBUF
        jsr     fd2m
        lda     dy
        cmpa    #100
        blo     fds1
        suba    #100
fds1    jsr     two
        clr     ,u
        ldx     #NUMBUF
        puls    d,u,pc
fd2m    lda     dm              ; MM/DD/
        jsr     two
        lda     #'/'
        sta     ,u+
        lda     dd
        jsr     two
        lda     #'/'
        sta     ,u+
        rts
; two: A (0-99) as two digits at U+
two     pshs    b
        ldb     #'0'-1
tw1     incb
        suba    #10
        bcc     tw1
        adda    #10+'0'
        stb     ,u+
        sta     ,u+
        puls    b,pc

; parsdate: the date typed at X (d, m/d, m/d/y, m/d/yyyy), the parts not
; given from refdate; D the date, carry set if it is not one
parsdate pshs   x,y,u
        ldd     refdate
        jsr     dunpack
        clr     pdn             ; numbers found
        ldu     #pdv
pdt1    lda     ,x
        beq     pdt5
        cmpa    #'0'
        blo     pdt2
        cmpa    #'9'
        bls     pdt3
pdt2    leax    1,x             ; a separator
        bra     pdt1
pdt3    lda     pdn             ; a number: up to 4 digits
        cmpa    #3
        bhs     pdbad
        ldd     #0
        std     pdacc
pdt4    lda     ,x
        cmpa    #'0'
        blo     pdt4e
        cmpa    #'9'
        bhi     pdt4e
        leax    1,x
        suba    #'0'
        pshs    a
        ldd     pdacc
        lslb
        rola
        std     pdacc           ; *2
        lslb
        rola
        lslb
        rola                    ; *8
        addd    pdacc           ; *10
        addb    ,s+
        adca    #0
        std     pdacc
        cmpd    #9999
        bhi     pdbad
        bra     pdt4
pdt4e   ldd     pdacc
        std     ,u++
        inc     pdn
        bra     pdt1
pdt5    lda     pdn
        beq     pdbad
        cmpa    #1
        bne     pdt6
        lda     pdv+1           ; d
        sta     dd
        bra     pdt8
pdt6    lda     pdv+1           ; m/d
        sta     dm
        lda     pdv+3
        sta     dd
        lda     pdn
        cmpa    #3
        bne     pdt8
        ldd     pdv+4           ; the year
        cmpd    #100
        blo     pdt7
        subd    #2000
        bcs     pdbad
        cmpd    #127
        bhi     pdbad
        stb     dy
        bra     pdt8
pdt7    stb     dy
pdt8    jsr     dvalid
        bcs     pdbad
        jsr     dpack
        andcc   #$FE
        puls    x,y,u,pc
pdbad   orcc    #1
        puls    x,y,u,pc

; mname: X the three letters of month A (1-12)
mname   pshs    d
        deca
        ldb     #3
        mul
        ldx     #mnames
        abx
        puls    d,pc
mnames  fcc     "JanFebMarAprMayJunJulAugSepOctNovDec"
; prmon: month A's name (3 letters) at the cursor
prmon   pshs    b,x
        jsr     mname
        ldb     #3
        jsr     putsn
        puls    b,x,pc
; pryear: the year dy+2000 for A (0-127) at the cursor
pryear  pshs    d
        tfr     a,b
        clra
        addd    #2000
        jsr     prnum
        puls    d,pc
