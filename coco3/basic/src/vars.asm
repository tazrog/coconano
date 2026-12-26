; ---------------------------------------------------------------------------
; vars.asm -- variables, arrays, LET and DIM
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Variables are kept as every Microsoft BASIC on the CoCo keeps them, since
; machine code walks them: two characters of the name count (more may be
; written; GETNAM skips them), the second 0 for a one-letter name, bit 7 of
; the second set for a string and bit 7 of the first for a DEF FN.
;
; Simple variables sit between VARTAB and ARYTAB, 7 bytes each: the name
; (2) and the value (5) -- for a string a descriptor: length, 0, address, 0.
; Arrays follow, up to ARYEND: the name (2), the array's total length (2),
; the number of subscripts (1), each subscript's size (2 each, the LAST
; one's first), then the elements, 5 bytes each, the first subscript varying
; fastest.  VARPTR gives the value's (an element's) address.
;
; A number array too big for the memory left keeps its elements out in the
; RAM past 64K (mem3.asm), when the machine has some: its entry stays here,
; its subscript count with bit 7 set, and where the elements would be it
; holds their address out there (3) and their length (2).  An element is
; copied to FARCEL to be used, its address left in FARADR, and a store to
; FARCEL goes back there (ASSIGN).  So VARPTR of such an element is FARCEL's
; address.

; ISLET: C set if A is a letter
ISLET   cmpa    #'A'
        lblo    isl9
        cmpa    #'Z'+1
        rts                             ; C set if below 'Z'+1
isl9    lbra    CLCRTS

; GETNAM: a variable's name at CHARAD into VARNAM, VALTYP its type; A the
; character after it, CHARAD on that.  Spaces in a name are skipped, as
; GETNCH skips them.
GETNAM  jsr     GETCCH
        lbsr    ISLET
        lbcc    SNERR
        sta     VARNAM
        clr     VARNAM+1
        clr     VALTYP
        jsr     GETNCH
        lbcs     gn2                     ; a digit
        lbsr    ISLET
        lbcc     gn3
gn2     sta     VARNAM+1
gn2a    jsr     GETNCH                  ; the rest of it does not count
        lbcs     gn2a
        lbsr    ISLET
        lbcs     gn2a
gn3     cmpa    #'$'
        lbne     gn9
        com     VALTYP
        lda     VARNAM+1
        ora     #$80
        sta     VARNAM+1
        jsr     GETNCH
gn9     rts

; PTRGET: the variable whose name is at CHARAD.  X = its value's address,
; VALTYP its type, CHARAD past the name and any subscripts.  A variable that
; does not exist yet is made, with the value 0 or "".
PTRGET  lbsr    GETNAM
        tst     ARYDIS                  ; a DEF FN name: its own kind
        lbeq     pg1
        lda     VARNAM
        ora     #$80
        sta     VARNAM
        lbra     pg2
pg1     cmpa    #'('
        lbeq    ARYGET
pg2     ldx     VARTAB                  ; a simple variable
        ldd     VARNAM
pg3     cmpx    ARYTAB
        lbeq     pgnew
        cmpd    ,x
        lbeq     pgfnd
        leax    7,x
        lbra     pg3
pgfnd   leax    2,x
        stx     VARPTR
        rts
pgnew   ldd     ARYEND                  ; make room: the arrays move up 7
        addd    #7
        lbsr    ROOM
        ldu     ARYEND
        std     ARYEND
        tfr     d,y
pgn1    cmpu    ARYTAB
        lbeq     pgn2
        lda     ,-u
        sta     ,-y
        lbra     pgn1
pgn2    ldd     ARYTAB
        addd    #7
        std     ARYTAB
        ldd     VARNAM
        std     ,x
        clra
        clrb
        std     2,x                     ; 0, or ""
        std     4,x
        sta     6,x
        lbra     pgfnd

; ARYFND: the array whose name is in VARNAM: X its entry, Y at its count
; of subscripts; C set if there is none (X at ARYEND)
ARYFND  ldx     ARYTAB
af1     cmpx    ARYEND
        lbhs     af8
        ldd     ,x
        cmpd    VARNAM
        lbeq     af2
        ldd     2,x
        leax    d,x
        lbra     af1
af2     leay    4,x
        lbra    CLCRTS
af8     lbra    SECRTS

; ROOM: is there room for free space to end at D?  ?OM if it would come
; within 64 bytes of the stack.  D is kept.
ROOM    pshs    d,x
        addd    #64
        lbcs    rm8
        tfr     s,x
        pshs    x
        cmpd    ,s++
        lbhs    rm8
        puls    d,x,pc
rm8     lbra    OMERR

; ARYGET: an array element; CHARAD on the '('.  Subscripts are evaluated
; with DIMFLG clear so that an array inside a subscript is not DIMmed.
ARYGET  ldd     VARNAM
        pshs    d
        lda     VALTYP
        ldb     DIMFLG
        pshs    d
        clr     DIMFLG
        clrb
ag1     pshs    b                       ; the count so far
        lbsr    NXTNUM ; past '(' or ','
        lbsr    INTA0
        tsta
        lbmi    FCERR
        tfr     d,x
        puls    b
        pshs    x
        incb
        lbsr    CCHCOM
        lbeq    ag1
        cmpa    #')'
        lbne    SNERR
        jsr     GETNCH
        stb     V4B                     ; the number of subscripts
        ; back come the name and the type
        aslb
        leax    b,s
        leay    4,x
        sty     V46                     ; where the stack goes back to
        ldd     ,x
        sta     VALTYP
        stb     DIMFLG
        ldd     2,x
        std     VARNAM
        lbsr    ARYFND                  ; look for it
        lbcs    anew
        tst     DIMFLG
        lbne    DDERR                   ; DIM of an array that exists
        ldb     ,y
        andb    #$7F
        cmpb    V4B
        lbne    BSERR
        lbra    aelem
anew    ; make it: DIMmed sizes, or 11 per subscript when used undimensioned
        ldd     VARNAM
        std     ,x
        leay    4,x
        ldb     V4B
        stb     ,y
        leau    1,y
        pshs    y
        leay    2,s                     ; the subscripts, the last one first
        ldd     #5
        std     V40                     ; bytes of elements
ay1     ldd     #11
        tst     DIMFLG
        lbeq    ay2
        ldd     ,y
        addd    #1
ay2     std     ,u++
        lbsr    UMUL
        leay    2,y
        dec     V4B
        lbne    ay1
        puls    y
        ; a number array too big for what is left: its elements out in the
        ; RAM past 64K, if there is some
        tst     VALTYP
        lbne     ay3a
        tfr     u,d
        addd    V40
        lbcs     ay3c
        addd    #256                    ; (and some room left after it)
        lbcs     ay3c
        pshs    d
        tfr     s,d
        subd    ,s++                    ; the stack above it: it fits here
        lbhi     ay3a
ay3c    tst     H.FARBL
        lbeq     ay3a                    ; no RAM past 64K: ?OM, as it would be
        lda     ,y
        ora     #$80
        sta     ,y
        ldd     FARTOP                  ; where, and how long
        std     FARADR
        std     ,u++
        lda     FARTOP+2
        sta     FARADR+2
        sta     ,u+
        ldd     V40
        std     ,u++
        addd    FARTOP+1
        std     FARTOP+1
        lda     FARTOP
        adca    #0
        sta     FARTOP
        lbcs    OMERR
        ldd     FARTOP                  ; past the far RAM's end?
        cmpd    H.FARLM
        lblo     ay3d
        lbhi    OMERR
        tst     FARTOP+2
        lbne    OMERR
ay3d    pshs    y
        ldy     V40
        lbsr    XZERO                   ; its elements 0
        puls    y
        clra
        clrb
        std     V40                     ; nothing more here
        ; the total, and room for it
ay3a    tfr     u,d
        addd    V40
        lbcs    OMERR
        lbsr    ROOM
        std     ARYEND
        pshs    x
        subd    ,s++
        std     2,x                     ; its length
ay3     cmpu    ARYEND                  ; zero the elements
        lbeq    ay4
        clr     ,u+
        lbra    ay3
ay4     tst     DIMFLG
        lbne    adone
aelem   ; the element: index = ((s_n) * size_n-1 + s_n-1) ... + s_1
        ldb     ,y
        stb     V48                     ; (bit 7: out in extended memory)
        andb    #$7F
        stb     V4B
        leau    1,y
        tfr     s,y
        clr     V40
        clr     V41
ae1     ldd     ,y
        cmpd    ,u
        lbhs    BSERR
        ldd     ,u++
        lbsr    UMUL
        ldd     V40
        addd    ,y++
        lbcs    OMERR
        std     V40
        dec     V4B
        lbne    ae1
        ; X = the elements + 5 x index
        ldd     V40
        aslb
        rola
        aslb
        rola
        addd    V40
        tst     V48
        lbmi     aefar
        leax    d,u
aest    stx     VARPTR
adone   lds     V46                     ; the subscripts and saved name go
        rts
aefar   addd    1,u                     ; out there: copied to FARCEL
        std     FARADR+1
        lda     ,u
        adca    #0
        sta     FARADR
        lbsr    XSET
        ldx     #FARCEL
        ldy     #5
        lbsr    XRD
        ldx     #FARCEL
        lbra     aest

; UMUL: V40 = V40 x D, unsigned, ?OM past 16 bits.  X, Y, U kept.
UMUL    std     V42                     ; (with MUL: aH:aL x bH:bL)
        lda     V40
        lbeq     um1
        tst     V42                     ; both high bytes: past 16 bits
        lbne    OMERR
        ldb     V43
        mul                             ; aH x bL
        lbra     um2
um1     lda     V41
        ldb     V42
        mul                             ; aL x bH
um2     tsta                            ; the middle term must fit a byte
        lbne    OMERR
        stb     V44
        lda     V41
        ldb     V43
        mul                             ; aL x bL
        adda    V44
        lbcs    OMERR
        std     V40
        rts

; LET var = expression  (the LET itself is Extended BASIC's keyword)
LET     lbsr    PTRGET
        ldd     FARADR+1                ; (an element out there: its address,
        pshs    d,x                     ; kept while the right side may read
        lda     FARADR                  ; other elements)
        ldb     VALTYP
        pshs    d
        lda     #TOKEQ
        lbsr    SYNCHR
        lbsr    FRMEVL
        puls    d
        sta     FARADR
        cmpb    VALTYP
        lbne    TMERR
        puls    d,x
        std     FARADR+1
        stx     VARPTR                  ; FOR's variable, not the last one read
        lbra    ASSIGN

; SYNCHR: the character at CHARAD must be A; step past it, else ?SN
SYNCHR  cmpa    [CHARAD]
        lbne    SNERR
        jmp     GETNCH

; DIM name(sizes) [, name(sizes) ...]
DIM     lda     #1
        sta     DIMFLG
        lbsr    PTRGET
        clr     DIMFLG
        lbsr    CCHCOM
        lbne    dim9
        jsr     GETNCH
        lbra    DIM
dim9    rts
