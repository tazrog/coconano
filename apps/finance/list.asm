; ===========================================================================
; list.asm -- the register: every transaction, or those a search finds,
; sorted five ways; and changing, copying and deleting from it.
;
; The list being viewed is transaction numbers ($80000, two bytes each),
; made by one pass through the transactions from the first date wanted.
; Sorting other than by date is a radix sort in the extended memory: each
; entry becomes a 5-byte item (a 3-byte key, the number), and one pass a
; key byte, last byte first, deals them between two buffers.  The sort is
; stable, so entries with the same key stay in date order.
; ===========================================================================

LR_TOP  equ     2               ; the list's first row
LR_N    equ     18              ; rows of it
MAXSORT equ     26000           ; (two buffers of 128K, 5 bytes an item)

; register: L -- everything
register jsr    flclear
        bra     reg1
; findreg: F -- the search form, then what it finds
findreg jsr     findform
        bcs     reg9
reg1    jsr     buildlist
        clr     rg_top
        clr     rg_top+1
        clr     rg_sel
        clr     rg_sel+1
        jsr     regview
reg9    rts

; flclear: no search: everything
flclear clr     fl_text
        lda     #$FF
        sta     fl_cat
        clr     fl_kind
        clr     fl_from
        clr     fl_from+1
        ldd     #$FFFF
        std     fl_to
        clr     fl_min
        clr     fl_min+1
        clr     fl_min+2
        std     fl_max
        sta     fl_max+2
        clr     fl_on
        rts

; ---------------------------------------------------------------------------
; buildlist: the list made from the search, sorted as sortmode says; nres
; entries, res_in and res_out their incomes and spending
buildlist pshs  d,x,y,u
        ldx     #cattot         ; the totals, a category at a time
bl00    clr     ,x+
        cmpx    #cattot+4*MAXCAT
        blo     bl00
        ldd     #0
        std     nres
        clr     bl_n
        tst     fl_text         ; the payees whose names hold the text
        beq     bl0
        jsr     paymask
bl0     lda     #XB_LIST        ; the list's writing place: $80000
        sta     lstp
        clr     lstp+1
        clr     lstp+2
        jsr     anyfilt         ; (nothing to test: everything passes)
        ldd     fl_from
        jsr     lbound
        tfr     d,y
        jsr     recad
bl1     cmpy    nrec
        bhs     bl8
        XRDA                    ; the next one, straight through the port
        XRDB       
        std     REC+R_DATE
        XRDA       
        sta     REC+R_CAT
        XRDA       
        XRDB       
        std     REC+R_AMT
        XRDA       
        XRDB       
        std     REC+R_AMT+2     ; (and the payee's high byte)
        XRDA       
        sta     REC+R_PAY+1
        ldd     REC+R_DATE
        cmpd    fl_to
        bhi     bl8
        tst     bl_filt
        beq     bl3
        jsr     passes
        bcs     bl7
bl3     ldx     #SCRATCH        ; into the buffer
        ldb     bl_n
        lslb
        abx
        sty     ,x
        inc     bl_n
        bpl     bl5             ; (128: full)
        jsr     blflush
bl5     ldb     REC+R_CAT       ; its category's total += the amount
        andb    #MAXCAT-1
        lslb
        lslb
        ldx     #cattot
        abx
        tst     REC+R_CAT
        bmi     bl5n
        ldd     REC+R_AMT+1
        addd    2,x
        std     2,x
        lda     REC+R_AMT
        adca    1,x
        sta     1,x
        bcc     bl6
        inc     ,x
        bra     bl6
bl5n    lda     REC+R_AMT       ; (-= it: R_NEG)
        sta     sram
        ldd     REC+R_AMT+1
        jsr     subamt
bl6     ldd     nres
        addd    #1
        std     nres
bl7     leay    1,y
        tfr     y,d
        andb    #15
        bne     bl1
        jsr     kpoll
        bra     bl1
bl8     jsr     blflush
        jsr     inout           ; the incomes and spending of it
        ldx     #res_in
        ldu     #tin
        jsr     cpy32
        ldx     #res_out
        ldu     #tout
        jsr     cpy32
        jsr     dosort
        puls    d,x,y,u,pc

; anyfilt: bl_filt 0 if the search lets everything through
anyfilt clr     bl_filt
        tst     fl_text
        bne     af1
        lda     fl_cat
        bpl     af1
        tst     fl_kind
        bne     af1
        ldd     fl_min
        bne     af1
        tst     fl_min+2
        bne     af1
        ldd     fl_max
        cmpd    #$FFFF
        bne     af1
        lda     fl_max+2
        cmpa    #$FF
        beq     af9
af1     inc     bl_filt
af9     rts

; blflush: the buffered numbers out to the list, the port put back
blflush pshs    d,x,y
        lda     bl_n
        beq     blf9
        ldx     #bl_save
        jsr     xget3
        ldx     #lstp
        jsr     xput3
        ldx     #SCRATCH
        ldb     bl_n
blf1    lda     ,x+
        XWRA       
        lda     ,x+
        XWRA       
        decb
        bne     blf1
        ldx     #lstp
        jsr     xget3
        ldx     #bl_save
        jsr     xput3
        clr     bl_n
blf9    puls    d,x,y,pc

; passes: carry clear if REC passes the search
passes  lda     fl_cat
        bmi     ps1_l
        ldb     REC+R_CAT
        andb    #MAXCAT-1
        pshs    b
        cmpa    ,s+
        bne     psno
ps1_l     lda     fl_kind
        beq     ps2
        lda     REC+R_CAT
        jsr     isinc
        beq     ps1b
        lda     fl_kind         ; an income
        cmpa    #2
        bne     psno
        bra     ps2
ps1b    lda     fl_kind         ; spending
        cmpa    #1
        bne     psno
ps2     ldd     REC+R_AMT       ; the amount from fl_min to fl_max
        cmpd    fl_min
        blo     psno
        bhi     ps3
        lda     REC+R_AMT+2
        cmpa    fl_min+2
        blo     psno
ps3     ldd     REC+R_AMT
        cmpd    fl_max
        bhi     psno
        blo     ps4
        lda     REC+R_AMT+2
        cmpa    fl_max+2
        bhi     psno
ps4     tst     fl_text         ; the payee's name
        beq     psyes
        ldd     REC+R_PAY       ; its bit in the mask
        pshs    b
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        ldx     #pmask
        abx
        puls    a
        anda    #7
        ldb     #1
ps5     tsta
        beq     ps6
        lslb
        deca
        bra     ps5
ps6     andb    ,x
        beq     psno
psyes   andcc   #$FE
        rts
psno    orcc    #1
        rts

; paymask: pmask's bit for each payee whose name holds fl_text
paymask pshs    d,x,y,u
        ldx     #pmask
pk0     clr     ,x+
        cmpx    #pmask+MAXPAY/8
        blo     pk0
        ldy     #0
pk1     cmpy    npay
        bhs     pk9
        tfr     y,d
        jsr     payname
        ldu     #PNAME
pk2     ldx     #fl_text        ; anywhere in the name?
        jsr     prefixi
        beq     pk3
        tst     ,u+
        bne     pk2
        bra     pk8
pk3     tfr     y,d             ; set its bit
        pshs    b
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        ldx     #pmask
        abx
        puls    a
        anda    #7
        ldb     #1
pk4     tsta
        beq     pk5
        lslb
        deca
        bra     pk4
pk5     orb     ,x
        stb     ,x
pk8     jsr     kpoll
        leay    1,y
        bra     pk1
pk9     puls    d,x,y,u,pc

; lstget: D the list's entry D
lstget  pshs    x
        lslb
        rola
        tfr     d,x
        lda     #XB_LIST
        bcc     lg1
        inca
lg1     jsr     xset
        XRDA       
        XRDB       
        puls    x,pc

; dispn: D the transaction shown at place D of the list (the order turned
; round for newest first and the biggest first)
dispn   pshs    x
        tst     rg_rev
        beq     dn1
        std     ,--s
        ldd     nres
        subd    #1
        subd    ,s++
dn1     jsr     lstget
        puls    x,pc

; ---------------------------------------------------------------------------
; sorting
; sortmode: 0 newest first, 1 oldest first, 2 biggest first,
; 3 smallest first, 4 by payee, 5 by category
dosort  pshs    d,x,y,u
        lda     sortmode
        ldx     #revtab
        lda     a,x
        sta     rg_rev
        lda     sortmode
        cmpa    #2
        blo     dso9            ; by date: as it was made
        ldd     nres
        cmpd    #2
        blo     dso9
        cmpd    #MAXSORT
        bls     dso1
        ldx     #s_toomany
        jsr     status
        clr     rg_rev
        bra     dso9
dso1    lda     sortmode        ; how many key bytes
        ldb     #3
        cmpa    #5
        bne     dso2
        ldb     #1
        jsr     mkcrank
dso2    stb     rs_kb
        jsr     rsround
dso9b   puls    d,x,y,u,pc
; rsround: the sort's rounds: by payee, letters 4-6 then (stable) 1-3
rsround clr     rs_koff
        lda     sortmode
        cmpa    #4
        beq     rsr1
        tst     rs_pay
        beq     rsr2
rsr1    lda     #3
        sta     rs_koff
        jsr     rsitems
        jsr     rspasses
        jsr     rsback
        clr     rs_koff
        tst     rs_pay          ; (the payee list: the second round is
        beq     rsr2            ;   over the list as the first left it)
        lda     #2
        sta     rs_pay
        jsr     rsitems
        jsr     rspasses
        jsr     rsback
        lda     #1
        sta     rs_pay
        rts
rsr2    jsr     rsitems
        jsr     rspasses
        jmp     rsback
dso9    puls    d,x,y,u,pc
revtab  fcb     1,0,1,0,0,0
s_toomany fcc   "Too many to sort, so by date. Narrow the search."
        fcb     0

; mkcrank: crank[] each category's place in the sorted order
mkcrank pshs    d,x
        clra
mkc1    pshs    a
        jsr     catpos
        ldx     #crank
        puls    a
        stb     a,x
        inca
        cmpa    #MAXCAT
        blo     mkc1
        puls    d,x,pc

; rsitems: the items in buffer A: each entry's key and its number
rsitems jsr     rsinit
rsi1    ldd     rs_i
        cmpd    nres
        bhs     rsi9
        lda     rs_pay          ; (the payees themselves: by name)
        beq     rsi1b
        cmpa    #2
        ldd     rs_i            ; (ldd leaves the carry)
        blo     rsi1a
        jsr     lstget          ; 2: payee numbers from the list
rsi1a   std     rs_idx          ; 1: payee i
        bra     rsi3p
rsi1b   ldd     rs_i
        jsr     lstget
        std     rs_idx
        jsr     getrec
        lda     sortmode        ; the key
        cmpa    #4
        beq     rsi3
        cmpa    #5
        beq     rsi4
        ldd     REC+R_AMT       ; the amount
        std     rs_key
        lda     REC+R_AMT+2
        sta     rs_key+2
        bra     rsi5
rsi3    ldd     REC+R_PAY       ; the payee's first three letters
rsi3p   jsr     payname
        ldx     #PNAME
        ldb     rs_koff         ; (letters 4-6 in the first round)
rsi3k   beq     rsi3l
        tst     ,x
        beq     rsi3l
        leax    1,x
        decb
        bra     rsi3k
rsi3l   ldu     #rs_key
        ldb     #3
rsi3a   lda     ,x
        beq     rsi3b
        leax    1,x
rsi3b   jsr     upcase
        sta     ,u+
        decb
        bne     rsi3a
        bra     rsi5
rsi4    ldx     #crank          ; the category's place
        ldb     REC+R_CAT
        andb    #MAXCAT-1
        lda     b,x
        clr     rs_key
        clr     rs_key+1
        sta     rs_key+2
rsi5    jsr     rsput
        ldd     rs_i
        addd    #1
        std     rs_i
        bra     rsi1
rsi9    rts

; rsinit: no items yet: the counts of each key byte, all three, cleared
rsinit  ldx     #rs_c3
rsi0    clr     ,x+
        cmpx    #rs_c3+1536
        blo     rsi0
        clr     rs_i
        clr     rs_i+1
        clr     rs_at
        clr     rs_at+1
        clr     rs_at+2
        rts

; rsput: the item rs_key, rs_idx put in buffer A and counted
rsput   lda     #XB_SRTA        ; item i at $B0000 + 5i (rs_at, 5 on each time)
        adda    rs_at
        XS0A       
        ldd     rs_at+1
        XS1A       
        XS2B       
        ldd     rs_key
        XWRA       
        XWRB       
        lda     rs_key+2
        XWRA       
        ldd     rs_idx
        XWRA       
        XWRB       
        ldx     #rs_c3          ; counted: byte 2 in the first table, 1, 0
        ldb     rs_key+2
        jsr     rscnt1
        ldx     #rs_c3+512
        ldb     rs_key+1
        jsr     rscnt1
        ldx     #rs_c3+1024
        ldb     rs_key
        jsr     rscnt1
        ldd     rs_at+1
        addd    #5
        std     rs_at+1
        bcc     rsi7
        inc     rs_at
rsi7    rts

; rscnt1: the count at X for value B one more
rscnt1  clra
        lslb
        rola
        leax    d,x
        ldd     ,x
        addd    #1
        std     ,x
        rts

; mul5: the 3 bytes at X = D * 5
mul5    pshs    d
        std     1,x
        clr     ,x
        lsl     2,x
        rol     1,x
        rol     ,x
        lsl     2,x
        rol     1,x
        rol     ,x
        addd    1,x
        std     1,x
        bcc     m5
        inc     ,x
m5      puls    d,pc

; rspasses: one dealing pass for each key byte, the last byte first
rspasses lda    #XB_SRTA
        sta     rs_from
        lda     #XB_SRTB
        sta     rs_to
        lda     #2              ; the byte of the item: 2, 1, 0
        sta     rs_byte
        lda     rs_kb
        sta     rs_left
rp1     tst     rs_left
        beq     rp9
        jsr     rscount
        bcs     rp8             ; every key the same here: no pass needed
        jsr     rsdeal
        lda     rs_from         ; the buffers change places
        ldb     rs_to
        sta     rs_to
        stb     rs_from
rp8     dec     rs_byte
        dec     rs_left
        bra     rp1
rp9     rts

; rscount: rs_cnt[] the counts for byte rs_byte (made with the items),
; turned into starting places; carry set if they all have the same value
rscount ldx     #rs_c3          ; the table for this byte: 2 0, 1 512, 0 1024
        lda     #2
        suba    rs_byte
        ldb     #2
        mul                     ; (D = 0, 2 or 4: * 256)
        tfr     b,a
        clrb
        leax    d,x
        ldu     #rs_cnt
rcc1    ldd     ,x++
        cmpd    nres            ; all of them in one place
        beq     rc8
        std     ,u++
        cmpu    #rs_cnt+512
        blo     rcc1
        jsr     rsstarts
        andcc   #$FE
        rts
rc8     orcc    #1
        rts

; rsstarts: rs_cnt[] the counts turned into starting places
rsstarts ldx    #rs_cnt         ; (each bucket's place as a byte address
        ldu     #rs_badr        ;   too: 5 bytes an item)
        ldd     #0
        std     rs_sum
rss1    ldd     ,x
        pshs    d
        ldd     rs_sum
        std     ,x++
        pshs    x
        tfr     u,x
        jsr     mul5
        leau    3,u
        puls    x
        addd    ,s++            ; (the count)
        std     rs_sum
        cmpx    #rs_cnt+512
        blo     rss1
        rts

; rsdeal: each item from rs_from to its place in rs_to, by byte rs_byte
rsdeal  clr     rs_i
        clr     rs_i+1
        clr     rs_at           ; the reading place in rs_from
        clr     rs_at+1
        clr     rs_at+2
rd1     ldd     rs_i
        cmpd    nres
        bhs     rd9
        lda     rs_from         ; read up to 51 items into SCRATCH
        adda    rs_at
        XS0A       
        ldd     rs_at+1
        XS1A       
        XS2B       
        ldd     nres
        subd    rs_i
        cmpd    #51
        bls     rd2
        ldd     #51
rd2     stb     rs_chunk
        addd    rs_i
        std     rs_i
        lda     rs_chunk
        ldb     #5
        mul
        tfr     d,y
        pshs    d
        ldx     #SCRATCH
 ifdef COCO3
        jsr     xrdn
 else
rd3     XRDA       
        sta     ,x+
        leay    -1,y
        bne     rd3
 endc
        puls    d               ; (the reading place moves on)
        addd    rs_at+1
        std     rs_at+1
        bcc     rd3b
        inc     rs_at
rd3b    ldu     #SCRATCH        ; each to its place
rd4     ldb     rs_byte
        ldb     b,u
        lda     #3
        mul
        ldx     #rs_badr        ; the bucket's next place, as an address
        leax    d,x
        lda     rs_to
        adda    ,x
        XS0A       
        ldd     1,x
        XS1A       
        XS2B       
        addd    #5              ; (and on 5 for the next)
        std     1,x
        bcc     rd4b
        inc     ,x
rd4b        ldd     ,u
        XWRA       
        XWRB       
        ldd     2,u
        XWRA       
        XWRB       
        lda     4,u
        XWRA       
        leau    5,u
        dec     rs_chunk
        bne     rd4
        bra     rd1
rd9     rts

; rsback: the numbers from the sorted items back into the list
rsback  clr     rs_i
        clr     rs_i+1
        clr     rs_at
        clr     rs_at+1
        clr     rs_at+2
        clr     lstp+1          ; (the list's writing place)
        clr     lstp+2
        lda     #XB_LIST
        sta     lstp
rb1     ldd     rs_i
        cmpd    nres
        bhs     rb9
        lda     rs_from
        adda    rs_at
        XS0A       
        ldd     rs_at+1
        XS1A       
        XS2B       
        ldd     nres
        subd    rs_i
        cmpd    #51
        bls     rb2
        ldd     #51
rb2     stb     rs_chunk
        addd    rs_i
        std     rs_i
        lda     rs_chunk
        ldb     #5
        mul
        pshs    d
        tfr     d,y
        ldx     #SCRATCH
 ifdef COCO3
        jsr     xrdn
 else
rb3     XRDA       
        sta     ,x+
        leay    -1,y
        bne     rb3
 endc
        puls    d
        addd    rs_at+1
        std     rs_at+1
        bcc     rb4
        inc     rs_at
rb4     ldx     #lstp
        jsr     xput3
        ldu     #SCRATCH+3
        ldb     rs_chunk
rb5     lda     ,u
        XWRA       
        lda     1,u
        XWRA       
        leau    5,u
        decb
        bne     rb5
        ldx     #lstp
        jsr     xget3
        bra     rb1
rb9     rts

; ---------------------------------------------------------------------------
; regview: the list on the screen, a line lit; the keys
regview jsr     rgdraw
rv1     jsr     rgline
        jsr     getkey
        pshs    a
        jsr     rgline          ; (the light off)
        puls    a
        cmpa    #K_BRK
        beq     rv9
        cmpa    #K_UP
        beq     rvup
        cmpa    #K_DOWN
        beq     rvdn
        cmpa    #K_SUP
        beq     rvpu
        cmpa    #K_SDOWN
        beq     rvpd
        cmpa    #K_CLEAR
        beq     rvhome
        jsr     upcase
        cmpa    #'E'
        beq     rvedit
        cmpa    #K_ENTER
        beq     rvedit
        cmpa    #'D'
        beq     rvdel
        cmpa    #'C'
        beq     rvcopy
        cmpa    #'S'
        beq     rvsort
        cmpa    #'F'
        beq     rvfind
        cmpa    #'A'
        beq     rvadd
        cmpa    #'P'
        lbeq    rvprint
        bra     rv1
rv9     rts
rvup    ldd     rg_sel
        beq     rv1
        subd    #1
        bra     rvmv
rvdn    ldd     rg_sel
        addd    #1
        cmpd    nres
        bhs     rv1
        bra     rvmv
rvpu    ldd     rg_sel
        subd    #LR_N
        bcc     rvmv
        ldd     #0
        bra     rvmv
rvpd    ldd     rg_sel
        addd    #LR_N
        cmpd    nres
        blo     rvmv
        ldd     nres
        subd    #1
        bcc     rvmv
        ldd     #0
rvmv    std     rg_sel
        jsr     rgscroll
        bra     rv1
rvhome  ldd     #0
        std     rg_sel
        jsr     rgscroll
        bra     rv1
rvedit  jsr     rgcur           ; change it
        bcs     rv1
        jsr     editrec
        bra     rvagain
rvdel   jsr     rgcur
        bcs     rv1
        pshs    d
        lda     #ROWS-2
        ldb     #1
        jsr     at
        ldx     #s_delq
        jsr     ask
        puls    d
        bcs     rv1
        jsr     delrec
        bra     rvagain
rvcopy  jsr     rgcur           ; again, dated today
        bcs     rv1
        jsr     getrec
        ldd     workdate
        std     REC+R_DATE
        jsr     insrec
        bcs     rv1
        ldx     #s_copied
        jsr     status
        jsr     getkey
        bra     rvagain
rvsort  lda     sortmode        ; the next order
        inca
        cmpa    #6
        blo     rvs1
        clra
rvs1    sta     sortmode
        ldx     #s_sorting
        jsr     status
        jsr     buildlist
        ldd     #0
        std     rg_sel
        std     rg_top
        jmp     regview
rvfind  jsr     findform
        bcs     rvf1
        ldd     #0
        std     rg_sel
        std     rg_top
rvagain jsr     buildlist       ; (made again: things have moved)
        ldd     rg_sel
        cmpd    nres
        blo     rva1
        ldd     nres
        subd    #1
        bcc     rva1
        ldd     #0
rva1    std     rg_sel
        jsr     rgscroll
rvf1    jmp     regview
rvadd   jsr     addnew
        bra     rvagain

; rvprint: P -- the page shown, or every entry listed (in the order and
; through the search shown), to the printer
rvprint ldx     #s_prq
        jsr     status
rvp1    jsr     getkey
        jsr     upcase
        cmpa    #K_BRK
        beq     rvp8
        cmpa    #'A'
        beq     rvpall
        cmpa    #'P'
        bne     rvp1
        lda     #ROWS-2         ; this page
        jsr     clrrow
        ldx     #s_rgfoot
        jsr     prscreen
        jmp     rv1
rvp8    lda     #ROWS-2
        jsr     clrrow
        jmp     rv1
rvpall  lda     #ROWS-2         ; all of them: each drawn on the message
        jsr     clrrow          ;   line in turn, and that line printed
        jsr     lpstart
        ldx     #s_prfoot
        jsr     footer
        clra                    ; the title, the heading
        jsr     prrow
        bcs     rvp7
        jsr     prcr
        bcs     rvp7
        lda     #1
        jsr     prrow
        bcs     rvp7
        ldd     #0
        std     lp_i
rvp2    ldd     lp_i
        cmpd    nres
        bhs     rvp4
        lda     #ROWS-2
        jsr     clrrow
        ldb     #1
        stb     curcol
        ldd     lp_i
        jsr     dispn
        jsr     getrec
        jsr     prtrans
        lda     #ROWS-2
        jsr     prrow
        bcs     rvp7
        ldd     lp_i
        addd    #1
        std     lp_i
        bra     rvp2
rvp4    jsr     prcr            ; the totals
        bcs     rvp7
        lda     #ROWS-4
        jsr     prrow
        bcs     rvp7
        lda     #ROWS-3
        jsr     prrow
        bcs     rvp7
        jsr     prcr
rvp7    lda     #ROWS-2
        jsr     clrrow
        ldx     #s_rgfoot
        jsr     footer
        jsr     prdone
        jmp     rv1
s_prq   fcc     "Print P this page, A all of them? (BREAK: no)"
        fcb     0

; rgcur: D the transaction lit; carry set if the list is empty
rgcur   ldd     nres
        beq     rgc9
        ldd     rg_sel
        jsr     dispn
        andcc   #$FE
        rts
rgc9    orcc    #1
        rts

; rgscroll: the top moved so the lit line shows (and the list drawn again
; if it moved)
rgscroll ldd    rg_sel
        cmpd    rg_top
        bhs     rsc1
        std     rg_top
        bra     rsc8
rsc1    ldd     rg_top
        addd    #LR_N-1
        cmpd    rg_sel
        bhs     rsc9
        ldd     rg_sel
        subd    #LR_N-1
        std     rg_top
rsc8    jsr     rglines
rsc9    rts

; rgdraw: the whole register screen
rgdraw  lda     #T_REG
        tst     fl_on
        beq     rgd1
        lda     #T_FIND
rgd1    jsr     ttl
        lda     #1
        ldb     #1
        jsr     at
        ldx     #s_rghead
        jsr     puts
        lda     #1
        jsr     invrow
        lda     #1              ; the order, in the title bar
        sta     inv
        clra
        ldb     #24
        jsr     at
        ldx     #sortnames
        lda     sortmode
        beq     rgd3
rgd2    tst     ,x+
        bne     rgd2
        deca
        bne     rgd2
rgd3    jsr     puts
        clr     inv
        jsr     rglines
        lda     #ROWS-4         ; the totals of what is listed
        ldb     #1
        jsr     at
        ldx     #s_rgtot
        jsr     puts
        lda     #ROWS-3
        ldb     #1
        jsr     at
        ldd     nres
        jsr     prnum
        ldx     #s_items
        jsr     puts
        ldb     #13
        jsr     tocol
        ldx     #res_in
        lda     #F_PLUS
        ldb     #13
        jsr     prc
        ldx     #ft
        ldu     #res_out
        jsr     cpy32
        jsr     neg32
        lda     #F_PLUS
        ldb     #12
        jsr     prc
        ldx     #ft
        ldu     #res_in
        jsr     cpy32
        ldu     #res_out
        jsr     sub32
        lda     #F_PLUS
        ldb     #12
        jsr     prc
        ldx     #s_rgfoot
        jsr     footer
        rts
s_rghead fcc    "Date     Payee              Category        Amount"
        fcb     0
sortnames fcc   "(newest first)"
        fcb     0
        fcc     "(oldest first)"
        fcb     0
        fcc     "(biggest first)"
        fcb     0
        fcc     "(smallest first)"
        fcb     0
        fcc     "(by payee)"
        fcb     0
        fcc     "(by category)"
        fcb     0
s_items fcc     " listed"
        fcb     0
s_rgtot fcc     "                       In         Out         Net"
        fcb     0
s_rgfoot fcc    "{E}dit {D}el {C}opy {S}ort {F}ind {A}dd {P}rint {SHIFT-UP/DN} page"
        fcb     0
s_delq  fcc     "Delete this entry? (Y/N)"
        fcb     0
s_copied fcc    "Copied, dated today. (a key)"
        fcb     0
s_sorting fcc   "Sorting..."
        fcb     0

; rglines: the list's rows
rglines pshs    d,x,y
        clr     rg_r
rgl1    lda     rg_r
        cmpa    #LR_N
        bhs     rgl9
        adda    #LR_TOP
        jsr     clrrow
        ldb     #1
        stb     curcol
        clra
        ldb     rg_r
        addd    rg_top
        cmpd    nres
        bhs     rgl2
        jsr     dispn
        jsr     getrec
        jsr     prtrans
rgl2    inc     rg_r
        bra     rgl1
rgl9    tst     nres
        bne     rgl10
        tst     nres+1
        bne     rgl10
        lda     #LR_TOP+1
        ldb     #3
        jsr     at
        ldx     #s_none
        jsr     puts
rgl10   puls    d,x,y,pc
s_none  fcc     "Nothing to show."
        fcb     0

; rgline: the lit line's light turned over
rgline  pshs    d
        ldd     nres
        beq     rgn9
        ldd     rg_sel
        subd    rg_top
        tfr     b,a
        adda    #LR_TOP
        clr     curcol
        ldb     #COLS
        jsr     invcells
rgn9    puls    d,pc

; ---------------------------------------------------------------------------
; findform: the search, field by field; carry set if BREAK
FF_C    equ     17              ; the fields' column
findform lda    #T_FIND
        jsr     ttl
        ldx     #ffl
        lda     #3
ff0     ldb     #2
        jsr     at
        jsr     puts
        adda    #2
        tst     ,x
        bne     ff0
        lda     #19
        ldb     #2
        jsr     at
        ldx     #s_ffhint
        jsr     puts
        lda     #20
        ldb     #2
        jsr     at
        ldx     #s_ffhint2
        jsr     puts
        jsr     fftext          ; the fields as they are now
        clr     ff_f
        jsr     ffshow
ffloop  ldx     #s_fffoot
        jsr     footer
        lda     ff_f
        cmpa    #1
        beq     ffcat
        cmpa    #2
        beq     ffkind
        cmpa    #7
        beq     ffgo
        jsr     ffsetf          ; a typed field
ffl1    jsr     edit
        cmpa    #K_BRK
        beq     ffx
        cmpa    #K_UP
        beq     ffprev
        cmpa    #K_ENTER
        beq     ffnext
        cmpa    #K_DOWN
        beq     ffnext
        ldb     ff_f            ; the dates take shortcut letters
        cmpb    #3
        blo     ffl1
        cmpb    #4
        bhi     ffl1
        jsr     upcase
        jsr     ffshort
        bra     ffl1
ffnext  jsr     ffget           ; that field understood
        bcs     ffl1
        inc     ff_f
        bra     ffloop
ffprev  jsr     ffget
        bcs     ffl1
        lda     ff_f
        beq     ffloop
        dec     ff_f
        bra     ffloop
ffx     orcc    #1
        rts
ffcat   jsr     ffshcat         ; the category: < > and letters
        jsr     getkey
        cmpa    #K_BRK
        beq     ffx
        cmpa    #K_UP
        beq     ffcu
        cmpa    #K_ENTER
        beq     ffcd
        cmpa    #K_DOWN
        beq     ffcd
        cmpa    #K_RIGHT
        beq     ffcr
        cmpa    #K_LEFT
        beq     ffcl
        cmpa    #'*'
        beq     ffca
        jsr     upcase
        cmpa    #'A'
        blo     ffcat
        cmpa    #'Z'
        bhi     ffcat
        ldb     fl_cat
        bpl     ffcl1
        ldb     catord
ffcl1   jsr     catletter
        sta     fl_cat
        bra     ffcat
ffca    lda     #$FF
        sta     fl_cat
        bra     ffcat
ffcr    lda     fl_cat          ; on: Any, then each in order, then Any
        bmi     ffcr1
        jsr     catpos
        incb
        cmpb    ncat
        bhs     ffca
        ldx     #catord
        lda     b,x
        sta     fl_cat
        bra     ffcat
ffcr1   lda     catord
        sta     fl_cat
        bra     ffcat
ffcl    lda     fl_cat
        bmi     ffcl2
        jsr     catpos
        tstb
        beq     ffca
        decb
        ldx     #catord
        lda     b,x
        sta     fl_cat
        bra     ffcat
ffcl2   ldb     ncat
        decb
        ldx     #catord
        lda     b,x
        sta     fl_cat
        bra     ffcat
ffcu    dec     ff_f
        jsr     ffshcat
        jmp     ffloop
ffcd    inc     ff_f
        jsr     ffshcat
        jmp     ffloop
ffkind  jsr     ffshkind        ; the kind: all, spending, income
        jsr     getkey
        cmpa    #K_BRK
        beq     ffx
        cmpa    #K_UP
        beq     ffku
        cmpa    #K_ENTER
        beq     ffkd
        cmpa    #K_DOWN
        beq     ffkd
        cmpa    #K_RIGHT
        beq     ffkr
        cmpa    #K_LEFT
        bne     ffkind
        lda     fl_kind
        deca
        bpl     ffk1
        lda     #2
        bra     ffk1
ffkr    lda     fl_kind
        inca
        cmpa    #3
        blo     ffk1
        clra
ffk1    sta     fl_kind
        bra     ffkind
ffku    dec     ff_f
        jsr     ffshkind
        jmp     ffloop
ffkd    inc     ff_f
        jsr     ffshkind
        jmp     ffloop
ffgo    lda     #17             ; the last line: ENTER searches
        ldb     #FF_C
        jsr     at
        lda     #1
        sta     inv
        ldx     #s_ffgo
        jsr     puts
        clr     inv
        jsr     getkey
        pshs    a
        lda     #17
        ldb     #FF_C
        jsr     at
        ldx     #s_ffgo
        jsr     puts
        puls    a
        cmpa    #K_BRK
        beq     ffx
        cmpa    #K_UP
        bne     ffg1
        dec     ff_f
        jmp     ffloop
ffg1    cmpa    #K_ENTER
        bne     ffgo
        lda     #1              ; searching (unless it asks for everything)
        sta     fl_on
        andcc   #$FE
        rts

s_ffhint fcc    "Dates: T this month, L last month, Y this year,"
        fcb     0
s_ffhint2 fcc   "P last year, A any. In Category, * is any."
        fcb     0
s_fffoot fcc    "{ENTER} next  {UP} back  {<} {>} choose  {BREAK} cancel"
        fcb     0
s_ffgo  fcc     "[ Show what matches ]"
        fcb     0
; the labels, rows 3, 5, ... 15
ffl     fcc     "Payee contains"
        fcb     0
        fcc     "Category"
        fcb     0
        fcc     "Kind"
        fcb     0
        fcc     "From date"
        fcb     0
        fcc     "To date"
        fcb     0
        fcc     "Amount from"
        fcb     0
        fcc     "Amount to"
        fcb     0,0

; ffsetf: the editor set up for typed field ff_f (0, 3-6)
ffsetf  lda     ff_f
        lsla
        adda    #3
        sta     f_row
        lda     #FF_C
        sta     f_col
        lda     #22
        sta     f_w
        clr     f_fresh
        lda     ff_f
        bne     fs1_l
        lda     #NAMELEN-1      ; the text
        sta     f_max
        lda     #3
        sta     f_mode
        ldx     #fl_text
        stx     f_buf
        rts
fs1_l     cmpa    #5
        bhs     fs2_l
        lda     #10             ; a date
        sta     f_max
        lda     #2
        sta     f_mode
        ldx     #ff_from
        lda     ff_f
        cmpa    #3
        beq     fs1b
        ldx     #ff_to
fs1b    stx     f_buf
        rts
fs2_l     lda     #10             ; an amount
        sta     f_max
        lda     #1
        sta     f_mode
        ldx     #ff_min
        lda     ff_f
        cmpa    #5
        beq     fs2b
        ldx     #ff_max
fs2b    stx     f_buf
        rts

; fftext: the typed fields from the search as it stands
fftext  ldx     #ff_from
        clr     ,x
        ldd     fl_from
        beq     fft1
        jsr     fmtdate
        ldu     #ff_from
        jsr     strcpy
fft1    clr     ff_to
        ldd     fl_to
        cmpd    #$FFFF
        beq     fft2
        jsr     fmtdate
        ldu     #ff_to
        jsr     strcpy
fft2    clr     ff_min
        ldx     #ft
        ldu     #fl_min
        jsr     ld24
        jsr     iszero32
        beq     fft3
        clra
        jsr     fmtc
        jsr     nocomma
        ldu     #ff_min
        jsr     strcpy
fft3    clr     ff_max
        ldd     fl_max
        cmpd    #$FFFF
        bne     fft4
        lda     fl_max+2
        cmpa    #$FF
        beq     fft5
fft4    ldx     #ft
        ldu     #fl_max
        jsr     ld24
        clra
        jsr     fmtc
        jsr     nocomma
        ldu     #ff_max
        jsr     strcpy
fft5    rts

; ffshow: every field drawn
ffshow  lda     ff_f
        pshs    a
        clr     ff_cfoc
        jsr     ffshcat
        jsr     ffshkind
        clr     ff_f
        jsr     ffsetf
        jsr     edhide
        lda     #3
        sta     ff_f
ffs1    jsr     ffsetf
        jsr     edhide
        inc     ff_f
        lda     ff_f
        cmpa    #7
        blo     ffs1
        lda     #17
        ldb     #FF_C
        jsr     at
        ldx     #s_ffgo
        jsr     puts
        puls    a
        sta     ff_f
        rts

; ffget: the typed field ff_f understood into the search; carry set (and
; said) if it cannot be
ffget   lda     ff_f
        beq     ffg9            ; the text is used as it is
        cmpa    #5
        bhs     ffg5
        ldx     #ff_from        ; a date, or nothing
        cmpa    #3
        beq     ffg3
        ldx     #ff_to
ffg3    tst     ,x
        bne     ffg4
        ldb     ff_f            ; nothing: no limit
        cmpb    #3
        beq     ffg3b
        ldd     #$FFFF
        std     fl_to
        bra     ffg9
ffg3b   ldd     #0
        std     fl_from
        bra     ffg9
ffg4    ldd     workdate
        std     refdate
        jsr     parsdate
        bcs     ffbad
        ldx     #fl_from
        pshs    a
        lda     ff_f
        cmpa    #3
        puls    a
        beq     ffg4b
        ldx     #fl_to
ffg4b   std     ,x
        bra     ffg9
ffg5    ldx     #ff_min         ; an amount, or nothing
        cmpa    #5
        beq     ffg6
        ldx     #ff_max
ffg6    tst     ,x
        bne     ffg7
        lda     ff_f            ; nothing: no limit
        cmpa    #5
        bne     ffg6b
        clr     fl_min
        clr     fl_min+1
        clr     fl_min+2
        bra     ffg9
ffg6b   lda     #$FF
        sta     fl_max
        sta     fl_max+1
        sta     fl_max+2
        bra     ffg9
ffg7    jsr     parsamt
        bcs     ffbad2
        ldx     #fl_min
        lda     ff_f
        cmpa    #5
        beq     ffg8
        ldx     #fl_max
ffg8    ldd     pamt
        std     ,x
        lda     pamt+2
        sta     2,x
ffg9    andcc   #$FE
        rts
ffbad   ldx     #s_baddate
        jsr     status
        orcc    #1
        rts
ffbad2  ldx     #s_badamt
        jsr     status
        orcc    #1
        rts

; ffshort: shortcut letter A in a date field: the range set, both shown
ffshort pshs    d,x
        ldd     workdate
        jsr     dunpack
        lda     ,s
        cmpa    #'T'
        beq     fsT
        cmpa    #'L'
        beq     fsL
        cmpa    #'Y'
        beq     fsY
        cmpa    #'P'
        beq     fsP
        cmpa    #'A'
        beq     fsA
        puls    d,x,pc
fsL     dec     dm              ; last month
        bne     fsT
        lda     #12
        sta     dm
        dec     dy
fsT     lda     #1              ; a month: dm of dy
        sta     dd
        jsr     dpack
        std     fl_from
        jsr     dim
        sta     dd
        jsr     dpack
        std     fl_to
        bra     fs8
fsP     dec     dy              ; last year
fsY     lda     #1
        sta     dm
        sta     dd
        jsr     dpack
        std     fl_from
        lda     #12
        sta     dm
        lda     #31
        sta     dd
        jsr     dpack
        std     fl_to
        bra     fs8
fsA     ldd     #0
        std     fl_from
        ldd     #$FFFF
        std     fl_to
fs8     jsr     fftext
        jsr     ffshow
        jsr     ffsetf
        puls    d,x,pc

; ffshcat / ffshkind: the category and kind fields
ffshcat pshs    d,x
        lda     #5
        ldb     #FF_C
        jsr     at
        ldx     #s_any
        lda     fl_cat
        bmi     fsc1
        ldb     #CNAMELEN
        jsr     prcat
        bra     fsc2
fsc1    ldb     #CNAMELEN
        jsr     putsn
fsc2    ldb     #4
        jsr     spaces
        lda     ff_f
        cmpa    #1
        bne     fsc9
        lda     #5
        ldb     #FF_C
        stb     curcol
        ldb     #CNAMELEN
        jsr     invcells
fsc9    puls    d,x,pc
ffshkind pshs   d,x
        lda     #7
        ldb     #FF_C
        jsr     at
        ldx     #kinds
        lda     fl_kind
        beq     fsk2
fsk1    tst     ,x+
        bne     fsk1
        deca
        bne     fsk1
fsk2    ldb     #CNAMELEN
        jsr     putsn
        lda     ff_f
        cmpa    #2
        bne     fsk9
        lda     #7
        ldb     #FF_C
        stb     curcol
        ldb     #CNAMELEN
        jsr     invcells
fsk9    puls    d,x,pc
s_any   fcc     "Any"
        fcb     0
kinds   fcc     "All"
        fcb     0
        fcc     "Spending"
        fcb     0
        fcc     "Income"
        fcb     0
