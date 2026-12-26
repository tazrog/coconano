; ---------------------------------------------------------------------------
; using.asm -- PRINT USING format$; items
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Fields: ! the first character of a string, % % (n spaces between) n+2
; characters of one, and numbers: # digits, . the point, a leading + for
; the sign, ** filling with stars, $$ a dollar sign before the digits, **$
; both, , commas every three digits, ^^^^ exponent form, a trailing - or +
; for the sign after.  Anything else is printed as it stands.  The format
; is used again from the start when it runs out.  A number too big for its
; field comes out whole with a % in front.
;
; UFDES holds the format's descriptor, UFPOS where in it, UFFND whether a
; field was found this time round; the field found is on the stack: 0
; kind (1 !, 2 %, 3 a number), 1 positions before the point (the % width),
; 2 places after it, 3 flags.
UFDES   equ     $3B
UFPOS   equ     $3D
UFFND   equ     $3E
UFPLUS  equ     1
UFSTAR  equ     2
UFDOLR  equ     4
UFCOMA  equ     8
UFPNT   equ     16
UFEXP   equ     32
UFTRLM  equ     64
UFTRLP  equ     128

USING   jsr     GETNCH
        lbsr    FRMSTR
        ldx     FPA0+2
        stx     UFDES
        lda     #';'
        lbsr    SYNCHR
        clr     UFPOS
        clr     UFFND
        leas    -4,s                    ; the field
us1     lbsr    UFIELD                  ; up to the next field
        lbsr    FRMEVL
        lda     ,s
        cmpa    #3
        lbeq    usnum
        lbsr    FRESTR                  ; a string: X, B
        lda     ,s
        cmpa    #1
        lbne    uss1
        tstb                            ; !: its first character
        lbeq    uss3
        ldb     #1
        lbsr    STRPRT
        lbra    us5
uss1    cmpb    1,s                     ; %: as much as fits, padded
        lbls    uss2
        ldb     1,s
uss2    pshs    b
        lbsr    STRPRT
        lda     2,s
        suba    ,s+
        tfr     a,b
        lbsr    SPACES
        lbra    us5
uss3    lbsr    SPACE1
        lbra    us5
usnum   lbsr    CHKNUM
        lbsr    UNUM
us5     lbsr    UTRAIL                  ; the format on to its next field
        jsr     GETCCH
        lbeq    us8                     ; the end: a new line
        cmpa    #','
        lbeq    us6
        cmpa    #';'
        lbne    SNERR
us6     jsr     GETNCH
        lbne    us1
        lbra    us9                     ; a trailing , or ; : no new line
us8     lbsr    PRCR
us9     ldx     UFDES                   ; the format done with
        lbsr    FRTDES
        leas    4,s
        clr     DEVNUM
        rts

; SPACES: B spaces;  REPCH: A, B times;  SPACE1: one space
SPACE1  ldb     #1
SPACES  lda     #' '
REPCH   tstb
        lbeq    rpc9
rpc1    jsr     CHROUT
        decb
        lbne    rpc1
rpc9    rts

; UCHAR: the format character at position A, in A; C set past the end
UCHAR   pshs    b,x
        ldx     UFDES
        cmpa    ,x
        lbhs    uch9
        ldx     2,x
        lda     a,x                     ; (a format is under 128 characters)
        andcc   #$FE
        puls    b,x,pc
uch9    orcc    #1
        puls    b,x,pc

; UTRAIL: print the format from its position up to a field or its end
UTRAIL  lda     UFPOS
        lbsr    UCHAR
        lbcs    ut9
        pshs    a
        lda     UFPOS
        lbsr    ISFLD
        puls    a
        lbcs    ut9
        jsr     CHROUT
        inc     UFPOS
        lbra    UTRAIL
ut9     rts

; UFIELD: the next field into the frame (past the return: 2,s on), printing
; what comes before it; round again from the start at the end, ?FC if
; there is no field at all
UFIELD  lda     UFPOS
        lbsr    UCHAR
        lbcc    uf2
        tst     UFFND                   ; the end: back to the start
        lbeq    FCERR
        clr     UFFND
        clr     UFPOS
        lbra    UFIELD
uf2     pshs    a
        lda     UFPOS
        lbsr    ISFLD
        puls    a
        lbcc    uf3
        inc     UFFND                   ; found: the field (ISFLD left it at
        ldd     V48                     ; V48) and the position past it
        std     2,s
        ldd     V4A
        std     4,s
        lda     V4C
        sta     UFPOS
        rts
uf3     jsr     CHROUT
        inc     UFPOS
        lbra    UFIELD

; ISFLD: does a field start at position A of the format?  C set if so,
; with V48-V4B its kind, width, places and flags, and V4C the position
; after it.  V4C is the position as it goes.
ISFLD   sta     V4C
        clr     V48
        clr     V49
        clr     V4A
        clr     V4B
        lbsr    ifc                     ; A = the character
        cmpa    #'!'
        lbne    uif1
        lda     #1
        sta     V48
        lbra    ifyes1
uif1     cmpa    #'%'
        lbne    uif3
        ldb     #1                      ; % ... %
uif2     incb
        lbsr    ifnxt
        cmpa    #'%'
        lbeq    uif2a
        cmpa    #' '
        lbeq    uif2
        lbra    ifno
uif2a    stb     V49
        lda     #2
        sta     V48
        lbra    ifyes1
uif3     lda     #3                      ; a number?
        sta     V48
        lbsr    ifc
        cmpa    #'+'
        lbne    uif4
        lda     #UFPLUS
        lbsr    ifflg
uif4     lbsr    ifc
        cmpa    #'*'
        lbne    uif5
        lbsr    ifnxt
        cmpa    #'*'
        lbne    ifno
        lda     #UFSTAR
        lbsr    ifflg2
        lbsr    ifc
        cmpa    #'$'
        lbne    uif6
        lda     #UFDOLR
        lbsr    ifflg
        lbra    uif6
uif5     cmpa    #'$'
        lbne    uif6
        lbsr    ifnxt
        cmpa    #'$'
        lbne    ifno
        lda     #UFDOLR
        lbsr    ifflg2
uif6     lbsr    ifc                     ; digits and commas
        cmpa    #'#'
        lbeq    uif7
        cmpa    #','
        lbne    uif8
        lda     #UFCOMA
        ora     V4B
        sta     V4B
uif7     inc     V49
        inc     V4C
        lbra    uif6
uif8     cmpa    #'.'
        lbne    uif10
        lda     #UFPNT
        ora     V4B
        sta     V4B
uif9     lbsr    ifnxt                   ; places
        cmpa    #'#'
        lbne    uif10
        inc     V4A
        lbra    uif9
uif10    lda     V49                     ; something to show at all?
        ora     V4A
        lbeq    ifno
        lbsr    ifc
        cmpa    #'^'                    ; ^^^^
        lbne    uif12
        ldb     #3
uif11    lbsr    ifnxt
        cmpa    #'^'
        lbne    ifno
        decb
        lbne    uif11
        inc     V4C
        lda     #UFEXP
        ora     V4B
        sta     V4B
uif12    lbsr    ifc                     ; a sign after
        ldb     #UFTRLM
        cmpa    #'-'
        lbeq    uif13
        ldb     #UFTRLP
        cmpa    #'+'
        lbne    ifyes
        lda     V4B
        bita    #UFPLUS
        lbne    ifyes
uif13    orb     V4B
        stb     V4B
ifyes1  inc     V4C
ifyes   lbra    SECRTS
ifno    lbra    CLCRTS
ifnxt   inc     V4C                     ; the next character
ifc     lda     V4C                     ; the character at the position
        lbsr    UCHAR
        lbcc    ifc9
        clra
ifc9    rts
ifflg2  inc     V49                     ; a flag and two positions
ifflg   inc     V49                     ; a flag and one
        inc     V4C
        ora     V4B
        sta     V4B
        rts

; --- a number in its field ---------------------------------------------------------
; The value's nine digits from FDIGS, rounded at the field's last place,
; then laid out: pad, sign, $, digits with commas, point, places, sign
; after.  Nothing is evaluated from here on, so the field goes into the V
; scratch: UW positions before the point, UD places, UF flags, USG the
; sign, UZ a 0 in front, UIC digits before the point, UCC a count.
UW      equ     V40
UD      equ     V41
UF      equ     V42
USG     equ     V43
UZ      equ     V44
UIC     equ     V45
UCC     equ     V46
UNUM    lda     FP0SGN
        pshs    a
        clr     FP0SGN
        tst     FP0EXP
        lbne    un1
        ldx     #DIGBUF                 ; zero: digits of 0, one before the point
        lda     #'0'
un0     sta     ,x+
        cmpx    #DIGBUF+9
        lblo    un0
        lda     #1
        sta     V49
        lbra    un2
un1     lbsr    FDIGS
un2     puls    a
        sta     USG
        ldd     3,s                     ; the field (past our return)
        std     UW
        lda     5,s
        sta     UF
        bita    #UFEXP
        lbne    UEXP
        lda     V49                     ; rounded at P + places
        adda    UD
        lbsr    URND
        clr     UZ
        lda     V49                     ; digits before the point
        lbpl    un3
        clra
un3     sta     UIC
        tfr     a,b
        tsta                            ; and a comma for each three after the
        lbeq    un4                     ; first
        lda     UF
        bita    #UFCOMA
        lbeq    un4
        lda     UIC
        deca
un3a    suba    #3
        lbcs    un4
        incb
        lbra    un3a
un4     lda     UF                      ; the sign inside the field, the $
        bita    #UFTRLM+UFTRLP
        lbne    un5
        bita    #UFPLUS
        lbne    un4a
        tst     USG
        lbpl    un5
un4a    incb
un5     bita    #UFDOLR
        lbeq    un6
        incb
un6     tst     UIC                     ; nothing before the point: 0, if
        lbne    un7                     ; there is room
        cmpb    UW
        lbhs    un7
        incb
        inc     UZ
un7     lda     UW                      ; the padding, or % for no room
        pshs    b
        suba    ,s+
        lbhs    un8
        lda     #'%'
        jsr     CHROUT
        clra
un8     tfr     a,b
        lda     #' '
        pshs    a
        lda     UF
        bita    #UFSTAR
        puls    a
        lbeq    un8a
        lda     #'*'
un8a    lbsr    REPCH
        lda     UF                      ; the sign
        bita    #UFTRLM+UFTRLP
        lbne    un10
        lda     #'-'
        tst     USG
        lbmi    un9
        lda     #'+'
        ldb     UF
        bitb    #UFPLUS
        lbeq    un10
un9     jsr     CHROUT
un10    lda     UF                      ; the $
        bita    #UFDOLR
        lbeq    un11
        lda     #'$'
        jsr     CHROUT
un11    tst     UZ
        lbeq    un12
        lda     #'0'
        jsr     CHROUT
un12    lda     UIC                     ; the digits, commas between
        lbeq    un15
        deca                            ; how many to the first comma
un12a   cmpa    #3
        lblo    un12b
        suba    #3
        lbra    un12a
un12b   inca
        sta     UCC
        clrb
un13    lbsr    UDIG
        jsr     CHROUT
        incb
        cmpb    UIC
        lbhs    un15
        dec     UCC
        lbne    un13
        lda     #3
        sta     UCC
        lda     UF
        bita    #UFCOMA
        lbeq    un13
        lda     #','
        jsr     CHROUT
        lbra    un13
un15    lda     UF                      ; the point and the places
        bita    #UFPNT
        lbeq    un17
        lda     #'.'
        jsr     CHROUT
        ldb     V49
        lda     UD
        lbeq    un17
        sta     UCC
un16    lbsr    UDIG
        jsr     CHROUT
        incb
        dec     UCC
        lbne    un16
un17    lda     UF                      ; a sign after
        bita    #UFTRLM+UFTRLP
        lbeq    un19
        ldb     #'-'
        tst     USG
        lbmi    un18
        ldb     #' '
        bita    #UFTRLP
        lbeq    un18
        ldb     #'+'
un18    tfr     b,a
        jsr     CHROUT
un19    rts

; UDIG: digit B of the value (0 the first), '0' outside the nine
UDIG    tstb
        lbmi    udg0
        cmpb    #9
        lbhs    udg0
        ldx     #DIGBUF
        lda     b,x
        rts
udg0    lda     #'0'
        rts

; URND: round the digits to the first A of them (nothing if none or all)
URND    tsta
        lbmi    ur9
        cmpa    #9
        lbhs    ur9
        ldx     #DIGBUF
        ldb     a,x
        cmpb    #'5'
        lblo    ur9
ur2     deca                            ; up, carrying
        lbmi    ur3
        inc     a,x
        ldb     a,x
        cmpb    #'9'
        lbls    ur9
        ldb     #'0'
        stb     a,x
        lbra    ur2
ur3     ldx     #DIGBUF+8               ; carried out of the top: 1 in front
ur4     ldb     ,-x
        stb     1,x
        cmpx    #DIGBUF
        lbhi    ur4
        ldb     #'1'
        stb     ,x
        inc     V49
ur9     rts

; UEXP: [sign] d.dd E+nn, the width less a place for the sign before the
; point
UEXP    lda     UW
        ldb     UF
        bitb    #UFTRLM+UFTRLP
        lbne    ue1
        deca
ue1     tsta
        lbpl    ue2
        clra
ue2     sta     UIC
        adda    UD                      ; rounded at ip + places
        lbsr    URND
        lda     V49                     ; the exponent: P - ip (0 for 0)
        suba    UIC
        ldb     DIGBUF
        cmpb    #'0'
        lbne    ue3
        clra
ue3     sta     UCC
        lda     UF                      ; the sign in front
        bita    #UFTRLM+UFTRLP
        lbne    ue4
        lda     #'-'
        tst     USG
        lbmi    ue3b
        lda     #' '
        ldb     UF
        bitb    #UFPLUS
        lbeq    ue3b
        lda     #'+'
ue3b    jsr     CHROUT
ue4     clrb                            ; the digits, the point among them
ue5     cmpb    UIC
        lbne    ue6
        lda     UF
        bita    #UFPNT
        lbeq    ue6
        lda     #'.'
        jsr     CHROUT
ue6     pshs    b
        lda     UIC
        adda    UD
        cmpa    ,s+
        lbls    ue7
        lbsr    UDIG
        jsr     CHROUT
        incb
        lbra    ue5
ue7     lda     #'E'
        jsr     CHROUT
        lda     UCC
        ldb     #'+'
        tsta
        lbpl    ue8
        nega
        ldb     #'-'
ue8     pshs    a
        tfr     b,a
        jsr     CHROUT
        puls    a
        ldb     #'0'-1
ue9     incb
        suba    #10
        lbcc    ue9
        adda    #'0'+10
        pshs    a
        tfr     b,a
        jsr     CHROUT
        puls    a
        jsr     CHROUT
        lbra    un17
