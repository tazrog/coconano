; ---------------------------------------------------------------------------
; strings.asm -- string space, temporaries and the string operators
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; String data lives between FRETOP and MEMSIZ, allocated downward from
; STRTAB.  An expression's string result is a temporary descriptor on the
; stack at STRSTK (8 of them), TEMPPT the next free one.  A string literal in
; a program is not copied: its descriptor points into the program text.

; STRALC: B bytes of string space.  X = their address, B kept.  Garbage
; collects once when full, then ?OS.
STRALC  clr     GARBFL
sa1     pshs    b
        ldd     STRTAB
        subb    ,s
        sbca    #0
        lbcs     sa2
        cmpd    FRETOP
        lblo     sa2
        std     STRTAB
        tfr     d,x
        puls    b,pc
sa2     puls    b
        tst     GARBFL
        lbne    OSERR
        com     GARBFL
        lbsr    GARBAG
        lbra     sa1

; MAKTMP: a temporary descriptor for B bytes at X; it becomes the result
MAKTMP  ldu     TEMPPT
        cmpu    #STRSTK+40
        lbhs    STERR
        stb     ,u
        clr     1,u
        stx     2,u
        clr     4,u
        stu     FPA0+2
        stu     LASTPT
        leau    5,u
        stu     TEMPPT
        lda     #$FF
        sta     VALTYP
        rts

; FRESTR: the string result, done with.  FRETMP: the descriptor at X, done
; with.  If it is the newest temporary it is popped, and if its data is the
; newest in string space that is given back too.  X = the data, B = the
; length.  The data stays readable until something else is allocated.
FRESTR  lbsr    CHKSTR
        ldx     FPA0+2
FRETMP  pshs    x
        ldu     2,x
        leax    5,x
        cmpx    TEMPPT
        lbne     ft9
        leax    -5,x
        stx     TEMPPT
        cmpu    STRTAB
        lbne     ft9
        tfr     u,d
        addb    ,x
        adca    #0
        std     STRTAB
ft9     puls    x
        ldb     ,x
        ldx     2,x
        rts

; MEMMOV: B bytes from U to X, either way round.  B, X and U kept.
MEMMOV  tstb
        lbeq     mm9
        pshs    b,x,u
        cmpu    1,s
        lblo     mm2
mm1     lda     ,u+                     ; source above: forward
        sta     ,x+
        decb
        lbne     mm1
        puls    b,x,u,pc
mm2     abx                             ; destination above: from the top
        exg     u,x
        abx
        exg     u,x
mm3     lda     ,-u
        sta     ,-x
        decb
        lbne     mm3
        puls    b,x,u,pc
mm9     rts

; STRLIT: the quoted string at CHARAD.  Typed directly (in LINBUF) it is
; copied to string space, since the line will be overwritten.
STRLIT  ldx     CHARAD
        leax    1,x
        tfr     x,u
        clrb
sl1     lda     ,u
        lbeq     sl3
        leau    1,u
        cmpa    #'"'
        lbeq     sl3
        incb
        lbra     sl1
sl3     stu     CHARAD
; STRMK: a temporary for the B bytes at X, copied first if they are in LINBUF
STRMK   cmpx    #LINBUF
        lblo     sl4
        cmpx    #LINBUF+LBUFMX+2
        lbhi     sl4
        tfr     x,u
        lbsr    STRALC
        lbsr    MEMMOV
sl4     lbra    MAKTMP

; STRCAT: the string at descriptor V4D followed by the result's
STRCAT  ldx     V4D
        lda     ,x
        ldx     FPA0+2
        adda    ,x
        lbcs    LSERR                   ; over 255
        tfr     a,b
        lbsr    STRALC                  ; may move the data, not descriptors
        pshs    x
        ldu     V4D
        ldb     ,u
        ldu     2,u
        lbsr    MEMMOV
        abx
        ldu     FPA0+2
        ldb     ,u
        ldu     2,u
        lbsr    MEMMOV
        ; both operands are done with: the right one is the newer temporary
        ldx     FPA0+2
        lbsr    FRTDES
        ldx     V4D
        lbsr    FRTDES
        puls    x
        ldu     V4D
        ldb     ,u
        ldu     FPA0+2
        addb    ,u
        lbra    MAKTMP

; FRTDES: pop the descriptor at X if it is the newest temporary; nothing
; else (its data is not the newest string, so no space comes back).
FRTDES  leax    5,x
        cmpx    TEMPPT
        lbne     fd9
        leax    -5,x
        stx     TEMPPT
fd9     rts

; STRCMP: the string at descriptor V4D against the result's.  A = $FF if it
; is less, 0 equal, 1 greater; a shorter string that is a prefix is less.
STRCMP  ldx     FPA0+2
        lbsr    FRETMP
        stb     V40                     ; right length
        stx     V42                     ; right data
        ldx     V4D
        lbsr    FRETMP
        ldu     V42
        ; X, B left; U, V40 right
sc1     tstb
        lbeq     sc8
        tst     V40
        lbeq     scgt
        lda     ,x+
        cmpa    ,u+
        lblo     sclt
        lbhi     scgt
        decb
        dec     V40
        lbra     sc1
sc8     tst     V40
        lbeq     sceq
sclt    lda     #$FF
        rts
sceq    clra
        rts
scgt    lda     #1
        rts

; LETSTR: assign the result string to the descriptor at X.  Data that is in
; string space and belongs to another variable is copied, so no two
; variables share it; a temporary or a literal is just taken over.
LETSTR  ldu     FPA0+2
        ldd     2,u
        cmpd    FRETOP
        lblo     ls2
        cmpu    VARTAB
        lblo     ls2
        ; another variable's string: a copy of it
        pshs    x
        ldb     ,u
        lbsr    STRALC
        ldu     FPA0+2
        ldu     2,u
        lbsr    MEMMOV
        puls    u
        stb     ,u
        stx     2,u
        rts
ls2     pshs    x
        ldx     FPA0+2
        lbsr    FRTDES
        ldx     FPA0+2
        puls    u
        ldd     ,x
        std     ,u
        ldd     2,x
        std     2,u
        lda     4,x
        sta     4,u
        rts

; --- garbage collection ---------------------------------------------------
; Repeatedly take the highest string not yet moved and move it up to sit
; just below the ones already moved; FRESPC is that boundary, TMPTR1 the
; best address found so far and TEMPTR its descriptor.  Every descriptor
; pointing at the moved string is updated.
GARBAG  pshs    d,x,y,u
        ldd     MEMSIZ
        std     FRESPC
gc1     clr     TEMPTR
        clr     TEMPTR+1
        ldd     FRETOP
        std     TMPTR1
        ldy     #gcfind
        lbsr     DESCIT
        ldx     TEMPTR
        lbeq     gc9
        ; move it to FRESPC - length
        ldd     FRESPC
        subb    ,x
        sbca    #0
        std     FRESPC
        std     VAB+2                   ; its new address
        ldu     2,x
        stu     VAB                     ; its old one
        ldb     ,x
        ldx     FRESPC
        lbsr    MEMMOV
        ldy     #gcupd
        lbsr     DESCIT
        lbra     gc1
gc9     ldd     FRESPC
        std     STRTAB
        puls    d,x,y,u,pc
gcfind  tst     ,x
        lbeq     gcf9
        ldd     2,x
        cmpd    TMPTR1
        lblo     gcf9
        cmpd    FRESPC
        lbhs     gcf9
        std     TMPTR1
        stx     TEMPTR
gcf9    rts
gcupd   ldd     2,x
        cmpd    VAB
        lbne     gcu9
        tst     ,x
        lbeq     gcu9
        ldd     VAB+2
        std     2,x
gcu9    rts

; DESCIT: call the routine at Y with X at every string descriptor -- the
; temporaries, the string variables and the string arrays' elements.  The
; routine keeps X, Y and U.
DESCIT  ldx     #STRSTK
di1     cmpx    TEMPPT
        lbhs     di2
        jsr     ,y
        leax    5,x
        lbra     di1
di2     ldx     VARTAB
di3     cmpx    ARYTAB
        lbhs     di5
        leax    2,x
        tst     -1,x                    ; the name's second byte: a string?
        lbpl     di4
        jsr     ,y
di4     leax    5,x
        lbra     di3
di5     cmpx    ARYEND
        lbhs     di9
        ldd     2,x
        leau    d,x                     ; the next array
        tst     1,x
        lbpl     di7
        ldb     4,x                     ; past the header and the sizes
        aslb
        addb    #5
        abx
di6     pshs    u
        cmpx    ,s++
        lbhs     di7
        jsr     ,y
        leax    5,x
        lbra     di6
di7     tfr     u,x
        lbra     di5
di9     rts

; --- string functions -----------------------------------------------------
; LEN(s$)
LEN     lbsr     STRARG
        lbsr    FRESTR
GIVBYT  clr     VALTYP                  ; B as the numeric result
        clra
        lbra    GIVABF

; STRARG: a string in parentheses
STRARG  lbsr    CKLPAR
        lbsr    FRMSTR
        lbra    CKRPAR

; ASC(s$)
ASC     lbsr     STRARG
        lbsr    FRESTR
        tstb
        lbeq    FCERR
        ldb     ,x
        lbra     GIVBYT

; CHR$(n)
CHRS    lbsr    FNARG
        lbsr    BYTA0
ONECHR  pshs    b
        ldb     #1
        lbsr    STRALC
        puls    a
        sta     ,x
        lbra    MAKTMP

; INKEY$: the key pressed, or "".  A key caught by the BREAK check while the
; program ran comes first.
INKEYS  lda     IKEYIM
        clr     IKEYIM
        tsta
        lbne     ink1
        jsr     [$A000]
ink1    tfr     a,b
        tstb
        lbne     ONECHR
        ldx     STRTAB
        lbra    MAKTMP                  ; ""

; STR$(n)
STRS    lbsr    FNARG
        lbsr    FOUT
        tfr     x,u
        clrb
ss1     tst     b,x
        lbeq     ss2
        incb
        lbra     ss1
ss2     lbsr    STRALC
        lbsr    MEMMOV
        lbra    MAKTMP

; VAL(s$): the number at the start of the string, 0 if there is none
VAL     lbsr     STRARG
        lbsr    FRESTR
        clr     VALTYP
        tstb
        lbeq    FZERO
        ldu     CHARAD
        pshs    u
        leau    -1,x
        abx                             ; NUL-terminate it for a moment
        lda     ,x
        pshs    a,x
        clr     ,x
        stu     CHARAD
        jsr     GETNCH
        cmpa    #'&'                    ; &H and &O, as in an expression
        lbne     val1
        lbsr    AMPER
        lbra     val4
val1    clr     V4B                     ; the sign
        cmpa    #'-'
        lbne     val2
        com     V4B
        jsr     GETNCH
        lbra     val3
val2    cmpa    #'+'
        lbne     val3
        jsr     GETNCH
val3    lbsr    ASCFP
        tst     V4B
        lbeq     val4
        tst     FP0EXP
        lbeq     val4
        com     FP0SGN
val4    puls    a,x
        sta     ,x
        puls    u
        stu     CHARAD
        rts

; LEFT$(s$,n)  RIGHT$(s$,n)  MID$(s$,start[,n])
LEFTS   lbsr     strnum                  ; X = the descriptor, B = n
        clra                            ; from the start
        lbra     substr
RIGHTS  lbsr     strnum
        lda     ,x
        pshs    b
        suba    ,s+                     ; the start: length - n
        lbcc     substr
        clra
        lbra     substr
MIDS    lbsr    CKLPAR
        lbsr    FRMSTR
        ldx     FPA0+2
        pshs    x
        lbsr    COMBYT
        tstb
        lbeq    FCERR
        decb
        pshs    b                       ; the start, from 0
        ldb     #255
        lbsr    CCHCOM
        lbne     md1
        lbsr    NXTNUM
        lbsr    BYTA0
md1     pshs    b
        lbsr    CKRPAR
        puls    a,b,x
        exg     a,b                     ; A = the start, B = n
        lbra     substr
strnum  lbsr    CKLPAR
        lbsr    FRMSTR
        ldx     FPA0+2
        pshs    x
        lbsr    COMBYT
        pshs    b
        lbsr    CKRPAR
        puls    b,x,pc
; substr: B bytes from offset A of the string with descriptor X, clipped to
; what it holds
substr  sta     V48
        stb     V49
        lbsr    FRETMP                  ; X = data, B = length
        subb    V48                     ; what is left after the offset
        lbhi     sb1
        clrb
        lbra     sb2
sb1     cmpb    V49
        lbls     sb2
        ldb     V49
sb2     stb     V49
        ldb     V48
        abx
        tfr     x,u
        ldb     V49
        lbsr    STRALC
        lbsr    MEMMOV
        lbra    MAKTMP
