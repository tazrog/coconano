; ---------------------------------------------------------------------------
; vars.asm -- variables, arrays, LET and DIM
; ---------------------------------------------------------------------------
; Names are as long as they are written (up to 63 characters count), letters
; then letters and digits, $ on the end for a string.
;
; Simple variables sit between VARTAB and ARYTAB, each: a byte of the name's
; length (bit 7 set for a string, bit 6 for a DEF FN), the name, and the
; 5-byte value -- for a string a descriptor: length, 0, address, 0.  Arrays
; follow, up to ARYEND: the array's total length (2), the name's length
; byte and the name, the number of subscripts (1), each subscript's size (2
; each, the LAST one's first), then the elements, 5 bytes each, the first
; subscript varying fastest.  VARPTR gives the value's (an element's)
; address as before.
;
; On the CoCo2 Nano a numeric array keeps its elements in up to 1 MB of
; memory outside the 6809's 64K, reached through a port: $FF50-$FF52 an
; address (high byte first; writing $FF52 starts a fetch) and $FF53 the
; byte there, the address stepping on after each read or write of it.  The
; array's entry stays here, its subscript count with bit 7 set, and where
; the elements would be it holds their address out there (3) and their
; length (2).  An element is copied to FARCEL to be used, its address left
; in FARADR, and a store to FARCEL goes back there (ASSIGN).  So VARPTR of
; such an element is FARCEL's address.  With no port -- a real CoCo -- the
; cold start leaves FARNO non-zero and every array stays in main memory.
VARK    equ     DATTMP                  ; the name being looked for: its byte,
                                        ; and at VARK+1 its first letter, so
                                        ; one CMPD tests both (VARNAM: where
                                        ; its letters are)

; ISLET: C set if A is a letter
ISLET   cmpa    #'A'
        lblo    isl9
        cmpa    #'Z'+1
        rts                             ; C set if below 'Z'+1
isl9    lbra    CLCRTS

; GETNAM: a variable's name at CHARAD: VARNAM where it is, VARK its length
; and type, VALTYP the type; A the character after it, CHARAD on that
GETNAM  jsr     GETCCH
        sta     VARK+1                  ; the first letter
        lbsr    ISLET
        lbcc    SNERR
        ldx     CHARAD
        stx     VARNAM
        ldb     #1                      ; the first is a letter: on from the
        leax    1,x                     ; second
        clr     VALTYP
gn1     lda     ,x                      ; letters and digits
        lbsr    ISALN
        lbcc    gn2
        leax    1,x
        cmpb    #63                     ; (no more than 63 of them count)
        lbhs    gn1
        incb
        lbra    gn1
gn2     leax    -1,x
        stx     CHARAD
        jsr     GETNCH
        cmpa    #'$'
        lbne    gn9
        com     VALTYP
        orb     #$80
        jsr     GETNCH
gn9     stb     VARK
        rts

; NAMEQ: Z set if the name byte and name at X are the one looked for.  B is
; the name's length.
NAMEQ   ldb     ,x
        cmpb    VARK
        lbne    nq9
        andb    #$3F
        pshs    b,x,u
        ldu     VARNAM
nq1     lda     1,x
        cmpa    ,u+
        lbne    nq8
        leax    1,x
        decb
        lbne    nq1
nq8     puls    b,x,u,pc                ; (puls keeps Z)
nq9     andb    #$3F                    ; (the length: Z stays clear)
        rts

; NAMPUT: the name byte and the name at X; X past them
NAMPUT  ldb     VARK
        stb     ,x+
        andb    #$3F
        ldu     VARNAM
np1     lda     ,u+
        sta     ,x+
        decb
        lbne    np1
        rts

; PTRGET: the variable whose name is at CHARAD.  X = its value's address,
; VALTYP its type, CHARAD past the name and any subscripts.  A variable that
; does not exist yet is made, with the value 0 or "".
PTRGET  lbsr    GETNAM
        tst     ARYDIS                  ; a DEF FN name: its own kind
        lbeq    pg4a
        lda     VARK
        ora     #$40
        sta     VARK
        lbra    pg4b
pg4a    jsr     GETCCH
        cmpa    #'('
        lbeq    ARYGET
pg4b    ldx     VARTAB                  ; a simple variable
        bra     pg7
pg8     lbsr    NAMEQ                   ; (the rest of the name)
        beq     pgfnd
        lda     ,x
pg6     anda    #$3F                    ; the next: name byte, name, value
        adda    #6
        leax    a,x
pg7     cmpx    ARYTAB
        beq     pgnew
        ldd     ,x                      ; its name byte and first letter: most
        cmpd    VARK                    ; that are not it fail here
        bne     pg6
        bra     pg8
pgfnd   lda     ,x                      ; past the name
        anda    #$3F
        inca
        leax    a,x
        stx     VARPTR
        rts
pgnew   ldb     VARK                    ; make room: the arrays move up
        andb    #$3F
        addb    #6
        clra
        pshs    d
        addd    ARYEND
        lbsr    ROOM
        ldu     ARYEND
        std     ARYEND
        tfr     d,y
pgn1    cmpu    ARYTAB
        lbeq    pgn2
        lda     ,-u
        sta     ,-y
        lbra    pgn1
pgn2    ldd     ARYTAB
        addd    ,s++
        std     ARYTAB
        pshs    x
        lbsr    NAMPUT
        clr     ,x+                     ; 0, or ""
        clr     ,x+
        clr     ,x+
        clr     ,x+
        clr     ,x
        puls    x
        lbra    pgfnd

; ARYFND: the array whose name was looked for: X its entry, Y at its count
; of subscripts; C set if there is none (X at ARYEND)
ARYFND  ldx     ARYTAB
af1     cmpx    ARYEND
        lbhs    af8
        pshs    x
        leax    2,x
        lbsr    NAMEQ
        puls    x
        lbeq    af2
        ldd     ,x
        leax    d,x
        lbra    af1
af2     ldb     2,x                     ; past the name
        andb    #$3F
        addb    #3
        leay    b,x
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
        lda     VARK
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
        sta     VARK
        stb     DIMFLG
        clr     VALTYP
        tsta
        lbpl    ag2
        com     VALTYP
ag2     ldd     2,x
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
        pshs    x
        leax    2,x
        lbsr    NAMPUT
        tfr     x,y
        puls    x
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
        ; a number array on the Nano: its elements out in extended memory
        tst     FARNO
        bne     ay3a
        tst     VARK
        bmi     ay3a
        lda     ,y
        ora     #$80
        sta     ,y
        pshs    x,y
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
        cmpa    #$10                    ; 1 MB
        lbhs    OMERR
        lbsr    XSET                    ; zeroed
        ldy     V40
        clra
ay3b    sta     XMEMD
        leay    -1,y
        bne     ay3b
        sty     V40                     ; nothing more here
        puls    x,y
        ; the total, and room for it
ay3a    tfr     u,d
        addd    V40
        lbcs    OMERR
        lbsr    ROOM
        std     ARYEND
        pshs    x
        subd    ,s++
        std     ,x                      ; its length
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
        bmi     aefar
        leax    d,u
aest    stx     VARPTR
adone   lds     V46                     ; the subscripts and saved name go
        rts
aefar   addd    1,u                     ; out there: copied to FARCEL
        std     FARADR+1
        lda     ,u
        adca    #0
        sta     FARADR
        bsr     XSET
        ldx     #FARCEL
        ldy     #5
        bsr     XRD
        ldx     #FARCEL
        bra     aest

; XSET: the port's address to FARADR.  XRD: Y bytes from it to X.  XWR: Y
; bytes from X to it.
XSET    lda     FARADR
        sta     XMEM
        ldd     FARADR+1
        std     XMEM+1                  ; $FF52 last: that starts the fetch
        rts
XRD     lda     XMEMD
        sta     ,x+
        leay    -1,y
        bne     XRD
        rts
XWR     lda     ,x+
        sta     XMEMD
        leay    -1,y
        bne     XWR
        rts

; UMUL: V40 = V40 x D, unsigned, ?OM past 16 bits.  X, Y, U kept.
UMUL    std     V42                     ; (with MUL: aH:aL x bH:bL)
        lda     V40
        beq     um1
        tst     V42                     ; both high bytes: past 16 bits
        lbne    OMERR
        ldb     V43
        mul                             ; aH x bL
        bra     um2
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
