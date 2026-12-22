; ===========================================================================
; xmem.asm -- the transactions and payees in the extended memory.
;
; The transactions are one array in date order, so a month or a year is a
; run of them found by binary search, and a sum over it reads straight
; through the port.  A new one goes in after the last of its date (moving
; those after it up 8 bytes: usually none, as most are entered for the
; days just past).
; ===========================================================================

 ifndef COCO3
; xmtest: carry clear if the Nano's port is there (the address steps on
; when $FF53 is read); then xmsize says where the sort buffers go
xmtest  lda     #$20
        XS1A       
        sta     XM2
        XRDA       
        lda     XM2
        cmpa    #$21
        bne     xmt9
        XRDA       
        lda     XM2
        cmpa    #$22
        bne     xmt9
        jsr     xmsize
        andcc   #$FE
        rts
xmt9    orcc    #1
        rts
 endc

; xmsize: with 2 MB or more behind the port (its high address byte keeps 5
; bits or more), the sort buffers above the first megabyte and 65,535
; entries; with 1 MB, those of old.  The port left at 0.
xmsize  lda     #$FF
        sta     XM0
        lda     XM0             ; only the bits there are: $7F 8 MB, $3F 4 MB, $0F 1 MB
        clr     XM0
        cmpa    #$1F
        blo     xms1
        lda     #XB_SRTA
        ldb     #XB_SRTB
        ldx     #MAXREC
        stx     maxsort
        bra     xms2
xms1    ldx     #MAXSRT1
        stx     maxsort
        lda     #XB_SRA1
        ldb     #XB_SRB1
        ldx     #MAXREC1
xms2    sta     xbsrta
        stb     xbsrtb
        stx     maxrec
        rts
 ifndef COCO3

; xset: the port to bank A, address X (the fetch starts)
xset    XS0A       
        stx     XM1
        rts

; xget3/xput3: the port's address to and from the 3 bytes at X
xget3   pshs    a
        lda     XM0
        sta     ,x
        lda     XM1
        sta     1,x
        lda     XM2
        sta     2,x
        puls    a,pc
xput3   pshs    a
        lda     ,x
        XS0A       
        lda     1,x
        XS1A       
        lda     2,x
        sta     XM2
        puls    a,pc

 endc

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
        XS0A       
        puls    a
        XS1A       
        XS2B                    ; (last: it fetches)
        puls    d,pc

; getrec: transaction D into REC.  putrec: REC out to transaction D.
getrec  pshs    d,x
        jsr     recad
        ldx     #REC
 ifdef COCO3
        pshs    y
        ldy     #RECLEN
        jsr     xrdn
        puls    y
 else
        ldb     #RECLEN
gr1     XRDA       
        sta     ,x+
        decb
        bne     gr1
 endc
        puls    d,x,pc
putrec  pshs    d,x
        jsr     recad
        ldx     #REC
 ifdef COCO3
        pshs    y
        ldy     #RECLEN
        jsr     xwrn
        puls    y
 else
        ldb     #RECLEN
pr1     lda     ,x+
        XWRA       
        decb
        bne     pr1
 endc
        puls    d,x,pc

; recdate: D the date of transaction D
recdate jsr     recad
        XRDA       
        XRDB       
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
 ifdef COCO3
        jmp     xrdn
 endc
xr1     XRDA       
        sta     ,x+
        leay    -1,y
        bne     xr1
        rts
xwrchunk ldx    #SCRATCH
        ldy     mvc
 ifdef COCO3
        jmp     xwrn
 endc
xw1     lda     ,x+
        XWRA       
        leay    -1,y
        bne     xw1
        rts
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
        cmpd    maxrec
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
        puls    d,x,pc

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
gp1     XRDA       
        sta     ,u+
        decb
        bne     gp1
        puls    d,x,u,pc
putpay  pshs    d,x,u
        jsr     payad
        ldu     #PAYB
        ldb     #PAYLEN
pp2     lda     ,u+
        XWRA       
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
pn1     XRDA       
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
 ifdef COCO3
sr1     cmpy    nrec            ; (the CoCo 3: a whole entry at a time)
        bhs     sr8
        pshs    y
        ldx     #srbuf
        ldy     #RECLEN
        jsr     xrdn
        puls    y
        ldd     srbuf           ; the date
        cmpd    d_to
        bhi     sr8
        lda     srbuf+R_CAT     ; the category: its total
        sta     srneg
        anda    #MAXCAT-1
        ldb     #4
        mul
        ldx     #cattot
        abx
        lda     srbuf+R_AMT     ; += the amount
        sta     sram
        ldd     srbuf+R_AMT+1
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
sr2     jsr     kpoll
        leay    1,y
        ldd     tcnt
        addd    #1
        std     tcnt
        bra     sr1
 else
sr1     cmpy    nrec
        bhs     sr8
        XRDA                    ; the date
        XRDB       
        cmpd    d_to
        bhi     sr8
        XRDA                    ; the category: its total
        sta     srneg
        anda    #MAXCAT-1
        ldb     #4
        mul
        ldx     #cattot
        abx
        XRDA                    ; += the amount
        sta     sram
        XRDA       
        XRDB       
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
sr2     XRDA                    ; the payee: skipped
        XRDA       
        jsr     kpoll
        leay    1,y
        ldd     tcnt
        addd    #1
        std     tcnt
        bra     sr1
 endc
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
