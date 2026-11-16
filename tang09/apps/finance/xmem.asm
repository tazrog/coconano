; ===========================================================================
; xmem.asm -- the transactions and payees in the extended memory.
;
; The transactions are one array in date order, so a month or a year is a
; run of them found by binary search, and a sum over it reads straight
; through the port.  A new one goes in after the last of its date (moving
; those after it up 8 bytes: usually none, as most are entered for the
; days just past).
; ===========================================================================

; ---------------------------------------------------------------------------
; The port.  The CoCo Nano had a byte port into its extended memory: three
; address registers (writing the last fetches) and a data register that
; steps on after every read or write.  Here the same 1 MB is SDRAM pages
; XPAGE0 up, seen through MMU slot 5 (XWIN): XM0-XM2 are variables, xsync
; maps the window to the address in them, and xrda/xrdb/xwra/xwrb read and
; write the next byte (moving the window on at its end), setting the flags
; as LDA/LDB would.

; xmtest: (the memory is always there)
xmtest  andcc   #$FE
        rts

; xsync: the window to the address in XM0-XM2.  All registers kept.
xsync   pshs    d
        lda     XM0             ; the page: address bits 19-13
        anda    #$0F
        lsla
        lsla
        lsla
        ldb     XM1
        lsrb
        lsrb
        lsrb
        lsrb
        lsrb
        pshs    a
        orb     ,s+
        clra
        addd    #XPAGE0
        std     xpg
        std     XSLOT
        lda     XM1             ; and the byte in it
        anda    #$1F
        ldb     XM2
        addd    #XWIN
        std     xptr
        puls    d,pc

; xnextpg: the window on to the next page; X = its start
xnextpg pshs    d
        ldd     xpg
        addd    #1
        std     xpg
        std     XSLOT
        ldx     #XWIN
        puls    d,pc

xrda    pshs    x
        ldx     xptr
        lda     ,x+
        cmpx    #XWEND
        blo     xra1
        jsr     xnextpg
xra1    stx     xptr
        puls    x
        tsta
        rts
xrdb    pshs    x
        ldx     xptr
        ldb     ,x+
        cmpx    #XWEND
        blo     xrb1
        jsr     xnextpg
xrb1    stx     xptr
        puls    x
        tstb
        rts
xwra    pshs    x
        ldx     xptr
        sta     ,x+
        cmpx    #XWEND
        blo     xwa1
        jsr     xnextpg
xwa1    stx     xptr
        puls    x
        tsta
        rts
xwrb    pshs    x
        ldx     xptr
        stb     ,x+
        cmpx    #XWEND
        blo     xwb1
        jsr     xnextpg
xwb1    stx     xptr
        puls    x
        tstb
        rts

; xwrblk: Y bytes (1 or more) from X out through the port.  xrdblk: Y bytes
; in from the port to X.  X and Y kept.
xwrblk  pshs    d,x,y,u
        ldu     xptr
xwk1    lda     ,x+
        sta     ,u+
        cmpu    #XWEND
        blo     xwk2
        pshs    x
        jsr     xnextpg
        tfr     x,u
        puls    x
xwk2    leay    -1,y
        bne     xwk1
        stu     xptr
        puls    d,x,y,u,pc
xrdblk  pshs    d,x,y,u
        ldu     xptr
xrk1    lda     ,u+
        sta     ,x+
        cmpu    #XWEND
        blo     xrk2
        pshs    x
        jsr     xnextpg
        tfr     x,u
        puls    x
xrk2    leay    -1,y
        bne     xrk1
        stu     xptr
        puls    d,x,y,u,pc

; xset: the port to bank A, address X (the fetch starts)
xset    sta     XM0
        stx     XM1
        jmp     xsync

; xget3/xput3: the port's address (where the next byte is) to and from the
; 3 bytes at X
xget3   pshs    d
        ldd     xpg
        subd    #XPAGE0         ; the page in the 1 MB: 0-127
        tfr     b,a
        lsra
        lsra
        lsra
        sta     ,x              ; address bits 19-16
        andb    #7
        lslb
        lslb
        lslb
        lslb
        lslb
        stb     1,x             ; bits 15-13
        ldd     xptr
        subd    #XWIN           ; the byte in the page
        ora     1,x
        sta     1,x
        stb     2,x
        puls    d,pc
xput3   pshs    a
        lda     ,x
        sta     XM0
        lda     1,x
        sta     XM1
        lda     2,x
        sta     XM2
        jsr     xsync
        puls    a,pc

; recad: the port at transaction D.  Registers kept.
recad   pshs    d
        clr     rtmp            ; D * 8: bits 19-16 into rtmp
        lslb
        rola
        rol     rtmp
        lslb
        rola
        rol     rtmp
        lslb
        rola
        rol     rtmp
        pshs    a
        lda     rtmp
        sta     XM0
        puls    a
        sta     XM1
        stb     XM2             ; (last: it fetches)
        jsr     xsync
        puls    d,pc

; getrec: transaction D into REC.  putrec: REC out to transaction D.
getrec  pshs    d,x
        jsr     recad
        ldx     #REC
        ldb     #RECLEN
gr1     jsr     xrda
        sta     ,x+
        decb
        bne     gr1
        puls    d,x,pc
putrec  pshs    d,x
        jsr     recad
        ldx     #REC
        ldb     #RECLEN
pr1     lda     ,x+
        jsr     xwra
        decb
        bne     pr1
        puls    d,x,pc

; recdate: D the date of transaction D
recdate jsr     recad
        jsr     xrda
        jsr     xrdb
        rts

; lbound: D the first transaction dated D or later (nrec if none)
lbound  pshs    x,y
        std     bkey
        ldx     #0              ; lo
        ldy     nrec            ; hi
lb1     pshs    y
        cmpx    ,s++
        bhs     lb9
        tfr     y,d             ; mid = lo + (hi - lo) / 2
        pshs    x
        subd    ,s++
        lsra
        rorb
        pshs    x
        addd    ,s++
        std     bmid
        jsr     recdate
        cmpd    bkey
        bhs     lb2
        ldx     bmid            ; earlier: lo = mid + 1
        leax    1,x
        bra     lb1
lb2     ldy     bmid            ; hi = mid
        bra     lb1
lb9     tfr     x,d
        puls    x,y,pc

; ubound: D the first transaction dated after D
ubound  addd    #1
        bcc     lbound
        ldd     nrec
        rts

; ---------------------------------------------------------------------------
; moving runs of bytes in the extended memory, 256 at a time through SCRATCH:
; mvn bytes (3) from mvs (3) to mvd (3)

; xmovef: forward (the destination below the source)
xmovef  pshs    d,x,y
xf1     jsr     mvchunk
        beq     xf9
        ldx     #mvs
        jsr     xput3
        jsr     xrdchunk
        ldx     #mvd
        jsr     xput3
        jsr     xwrchunk
        ldx     #mvs
        jsr     add24c
        ldx     #mvd
        jsr     add24c
        ldx     #mvn
        jsr     sub24c
        jsr     kpoll
        bra     xf1
xf9     puls    d,x,y,pc

; xmoveb: backward (the destination above the source): from the end down
xmoveb  pshs    d,x,y
        ldd     mvn+1           ; to the ends
        ldx     #mvs
        jsr     add24d
        ldd     mvn+1
        ldx     #mvd
        jsr     add24d
        lda     mvn
        adda    mvs
        sta     mvs
        lda     mvn
        adda    mvd
        sta     mvd
xb1     jsr     mvchunk
        beq     xb9
        ldx     #mvs
        jsr     sub24c
        ldx     #mvd
        jsr     sub24c
        ldx     #mvs
        jsr     xput3
        jsr     xrdchunk
        ldx     #mvd
        jsr     xput3
        jsr     xwrchunk
        ldx     #mvn
        jsr     sub24c
        jsr     kpoll
        bra     xb1
xb9     puls    d,x,y,pc

; mvchunk: mvc = the bytes this time (up to 256); Z set if none left
mvchunk lda     mvn
        bne     mc1
        ldd     mvn+1
        beq     mc9
        cmpd    #256
        bls     mc2
mc1     ldd     #256
mc2     std     mvc
        andcc   #$FB
mc9     rts
; xrdchunk/xwrchunk: mvc bytes between the port and SCRATCH
xrdchunk ldx    #SCRATCH
        ldy     mvc
        jmp     xrdblk
xwrchunk ldx    #SCRATCH
        ldy     mvc
        jmp     xwrblk
; add24c/sub24c: the 3 bytes at X += / -= mvc.  add24d: += D (16-bit)
add24c  ldd     mvc
add24d  addd    1,x
        std     1,x
        bcc     a24
        inc     ,x
a24     rts
sub24c  ldd     1,x
        subd    mvc
        std     1,x
        bcc     s24
        dec     ,x
s24     rts

; byte address of transaction D in the 3 bytes at X
recaddr pshs    d
        std     1,x
        clr     ,x
        lsl     2,x
        rol     1,x
        rol     ,x
        lsl     2,x
        rol     1,x
        rol     ,x
        lsl     2,x
        rol     1,x
        rol     ,x
        puls    d,pc

; insrec: REC in its place by date; D its number; carry set if full
insrec  pshs    x
        ldd     nrec
        cmpd    #MAXREC
        bhs     ir9
        ldd     REC+R_DATE
        jsr     ubound
        std     ins_at
        ldx     #mvs            ; those from there up 8 bytes
        jsr     recaddr
        ldd     nrec
        subd    ins_at
        ldx     #mvn
        jsr     recaddr
        ldd     ins_at
        addd    #1
        ldx     #mvd
        jsr     recaddr
        jsr     xmoveb
        ldd     ins_at
        jsr     putrec
        ldd     nrec
        addd    #1
        std     nrec
        ldd     REC+R_DATE
        jsr     markyr
        ldd     ins_at
        andcc   #$FE
        puls    x,pc
ir9     orcc    #1
        puls    x,pc

; delrec: transaction D taken out
delrec  pshs    d,x
        jsr     recdate         ; its year changes
        jsr     markyr
        ldd     ,s
        ldx     #mvd
        jsr     recaddr
        addd    #1
        ldx     #mvs
        jsr     recaddr
        ldd     nrec
        subd    ,s
        subd    #1
        ldx     #mvn
        jsr     recaddr
        jsr     xmovef
        ldd     nrec
        subd    #1
        std     nrec
        puls    d,x,pc

; markyr: the year of date D to be saved
markyr  pshs    d,x
        lsra
        ldx     #ydirty
        ldb     #1
        stb     a,x
        stb     dirty
        stb     lastold         ; (recurring payees' last entries to be
        puls    d,x,pc          ;   found again: recur.asm, fixlast)

; ---------------------------------------------------------------------------
; payees: 32 bytes each from $A0000

; payad: the port at payee D's first byte (X changed)
payad   pshs    d
        lslb                    ; *32
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        tfr     d,x
        lda     #XB_PAY
        jsr     xset
        puls    d,pc
; getpay: payee D into PAYB.  putpay: PAYB out to payee D.
getpay  pshs    d,x,u
        jsr     payad
        ldu     #PAYB
        ldb     #PAYLEN
gp1     jsr     xrda
        sta     ,u+
        decb
        bne     gp1
        puls    d,x,u,pc
putpay  pshs    d,x,u
        jsr     payad
        ldu     #PAYB
        ldb     #PAYLEN
pp2     lda     ,u+
        jsr     xwra
        decb
        bne     pp2
        lda     #1
        sta     paydirty
        sta     dirty
        puls    d,x,u,pc
; (a name is at most NAMELEN-1 characters, so it always ends in a 0)
; payname: payee D's name to PNAME (0-ended)
payname pshs    d,x,u
        jsr     payad
        ldu     #PNAME
        ldb     #NAMELEN
pn1     jsr     xrda
        sta     ,u+
        decb
        bne     pn1
        clr     ,u
        puls    d,x,u,pc

; findpay: D the payee named exactly (any case) as X, carry clear; carry
; set if there is none
findpay pshs    x,y,u
        stx     fp_s
        ldy     #0
fpy1    cmpy    npay
        bhs     fpy9
        tfr     y,d
        jsr     payname
        ldx     fp_s
        ldu     #PNAME
        jsr     streqi
        beq     fpy8
        leay    1,y
        bra     fpy1
fpy8    tfr     y,d
        andcc   #$FE
        puls    x,y,u,pc
fpy9    orcc    #1
        puls    x,y,u,pc

; streqi: Z set if the strings at X and U are the same, any case
streqi  pshs    d,x,u
sq1     lda     ,x+
        jsr     upcase
        tfr     a,b
        lda     ,u+
        jsr     upcase
        pshs    b
        cmpa    ,s+
        bne     sq9
        tsta
        bne     sq1
sq9     puls    d,x,u,pc

; prefixi: Z set if the string at X begins the string at U (any case)
prefixi pshs    d,x,u
pf1     lda     ,x+
        beq     pf8
        jsr     upcase
        tfr     a,b
        lda     ,u+
        jsr     upcase
        pshs    b
        cmpa    ,s+
        beq     pf1
        puls    d,x,u,pc        ; (Z clear)
pf8     puls    d,x,u,pc        ; (Z set)

; wordi: Z set if the string at X begins any word of the string at U
wordi   pshs    d,u
wd1     jsr     prefixi
        beq     wd9
wd2     lda     ,u+             ; to the next word
        beq     wd8
        cmpa    #32
        bne     wd2
        bra     wd1
wd8     andcc   #$FB
wd9     puls    d,u,pc

; addpay: a new payee from PAYB (in a deleted one's place if there is one);
; D its number, carry set if there is no room
addpay  ldd     #0
ap0     cmpd    npay
        bhs     ap1
        jsr     payname
        tst     PNAME
        beq     ap2
        addd    #1
        bra     ap0
ap1     cmpd    #MAXPAY
        bhs     ap9
        jsr     putpay
        addd    #1
        std     npay
        subd    #1
ap2     jsr     putpay
        andcc   #$FE
        rts
ap9     orcc    #1
        rts

; ---------------------------------------------------------------------------
; sumrange: every category's total, in cattot (4 bytes each), of the
; transactions dated d_from to d_to; tin and tout the incomes and the
; spending, tcnt how many
sumrange pshs   d,x,y,u
        ldx     #cattot
sr0     clr     ,x+
        cmpx    #cattot+4*MAXCAT
        blo     sr0
        ldd     #0
        std     tcnt
        ldd     d_from
        jsr     lbound
        tfr     d,y
        jsr     recad
sr1     cmpy    nrec
        bhs     sr8
        jsr     xrda             ; the date
        jsr     xrdb
        cmpd    d_to
        bhi     sr8
        jsr     xrda             ; the category: its total
        sta     srneg
        anda    #MAXCAT-1
        ldb     #4
        mul
        ldx     #cattot
        abx
        jsr     xrda             ; += the amount
        sta     sram
        jsr     xrda
        jsr     xrdb
        tst     srneg
        bmi     sr3
        addd    2,x
        std     2,x
        lda     1,x
        adca    sram
        sta     1,x
        bcc     sr2
        inc     ,x
        bra     sr2
sr3     jsr     subamt          ; (-= it: R_NEG)
sr2     jsr     xrda             ; the payee: skipped
        jsr     xrda
        jsr     kpoll
        leay    1,y
        ldd     tcnt
        addd    #1
        std     tcnt
        bra     sr1
sr8     jsr     inout
        puls    d,x,y,u,pc

; subamt: the 4-byte total at X less the amount sram:D (3 bytes)
subamt  pshs    d
        ldd     2,x
        subd    ,s
        std     2,x
        lda     1,x
        sbca    sram
        sta     1,x
        lda     ,x
        sbca    #0
        sta     ,x
        puls    d,pc

; inout: tin and tout from cattot
inout   pshs    d,x,y,u
        ldx     #tin
        jsr     clr32
        ldx     #tout
        jsr     clr32
        ldu     #cattot
        ldy     #CATS
io1     lda     C_TYPE,y
        bmi     io3
        ldx     #tout
        tsta
        beq     io2
        ldx     #tin
io2     jsr     add32
io3     leau    4,u
        leay    CATLEN,y
        cmpy    #CATS+CATLEN*MAXCAT
        blo     io1
        puls    d,x,y,u,pc

; monthsum: sumrange over month A (1-12) of year B (0-127)
monthsum pshs   d
        stb     dy
        sta     dm
        lda     #1
        sta     dd
        jsr     dpack
        std     d_from
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        jsr     sumrange
        puls    d,pc
; yearsum: sumrange over year B
yearsum pshs    d
        stb     dy
        lda     #1
        sta     dm
        sta     dd
        jsr     dpack
        std     d_from
        lda     #12
        sta     dm
        lda     #31
        sta     dd
        jsr     dpack
        std     d_to
        jsr     sumrange
        puls    d,pc
