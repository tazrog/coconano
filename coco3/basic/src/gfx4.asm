; ---------------------------------------------------------------------------
; gfx4.asm -- DRAW and HDRAW; HPRINT
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; DRAW's language, as Extended BASIC has it:
;   U D L R  up down left right n (1 if no n)    E F G H  the diagonals
;   M x,y    to x,y; with a sign on x, by x,y from here
;   N        the next move does not move the pen    B  it draws nothing
;   A n      the angle, n x 90 degrees clockwise   S n  the scale, n/4
;   C n      the colour                            X a$; a$'s commands
; Any number may be written =var; for a variable's value.  Spaces and
; semicolons between commands do nothing.  Moves are in the statement's
; coordinates and drawn with every point on the screen.  The working state
; is in the constant page (D.*): a subscript in =A(I); may use the FP's.
DRAW    lbsr    PMSURF
        ldd     ANGLE                   ; Extended's angle and scale
        lbra     g4_dr0
HDRAW   lbsr    HSURF
        ldd     G.ANG                   ; the HSCREEN's own
g4_dr0     std     D.ANG
        tstb                            ; scale 0: 4 (as it starts)
        lbne     g4_dr0a
        ldb     #4
        stb     D.SCL
g4_dr0a lbsr    FGCOL                   ; in the foreground colour
        lbsr    SETWC
        lbsr    GLAST                   ; the pen: the last point
        stx     D.X
        std     D.Y
        lbsr    FRMSTR
        lbsr    FRESTR
        clr     D.FLG
        lbsr     g4_drstr
        ldx     D.X                     ; the pen is the last point
        ldd     D.Y
        lbsr    SETLST
        ldd     D.ANG
        tst     G.KIND
        lbne     g4_dr1
        std     ANGLE
        lbra    GDONE
g4_dr1     std     G.ANG
        lbra    GDONE

; drstr: the commands in B characters at X
g4_drstr   stx     D.PTR
        stb     D.LEN
g4_ds1     lbsr     g4_drch                    ; the next command
        lbeq     g4_ds9
        cmpa    #' '
        lbeq     g4_ds1
        cmpa    #';'
        lbeq     g4_ds1
        cmpa    #'N'
        lbne     g4_ds2
        lda     #1
        lbra     g4_ds2a
g4_ds2     cmpa    #'B'
        lbne     g4_ds3
        lda     #2
g4_ds2a    ora     D.FLG
        sta     D.FLG
        lbra     g4_ds1
g4_ds3     cmpa    #'A'
        lbne     g4_ds4
        lbsr    g4_drnum
        cmpd    #3
        lbhi    FCERR
        stb     D.ANG
        lbra     g4_ds1
g4_ds4     cmpa    #'S'
        lbne     g4_ds5
        lbsr    g4_drnum
        cmpd    #62
        lbhi    FCERR
        tstb
        lbne     g4_ds4a
        ldb     #4
g4_ds4a    stb     D.SCL
        lbra     g4_ds1
g4_ds5     cmpa    #'C'
        lbne     g4_ds6
        lbsr    g4_drnum
        lbsr    UCOLOR
        lbsr    SETWC
        lbra     g4_ds1
g4_ds6     cmpa    #'X'
        lbne     g4_ds7
        lbsr    g4_drvar                   ; a string variable's commands:
        lbsr    CHKSTR                  ; this string's place kept meanwhile
        ldx     D.PTR
        ldb     D.LEN
        pshs    b,x
        ldx     FPA0+2                  ; (its descriptor)
        ldb     ,x
        ldx     2,x
        lbsr     g4_drstr
        puls    b,x
        stx     D.PTR
        stb     D.LEN
        lbra     g4_ds1
g4_ds7     cmpa    #'M'
        lbeq    g4_drmove
        ldx     #g4_drdirs                 ; U D L R E F G H
        clrb
g4_ds8     cmpa    ,x+
        lbeq    g4_drdir
        incb
        cmpb    #8
        lblo     g4_ds8
        lbra    FCERR
g4_ds9     rts
g4_drdirs  fcc     "UDLREFGH"
; each one's step across and down
g4_drstep  fcb     0,-1,0,1,-1,0,1,0,1,-1,1,1,-1,1,-1,-1

; drch: the next character of the string in A (Z set at its end)
g4_drch    tst     D.LEN
        lbeq     g4_dc9
        dec     D.LEN
        ldx     D.PTR
        lda     ,x+
        stx     D.PTR
        andcc   #$FB
g4_dc9     rts
; drpeek: the character it would give, not taken
g4_drpeek  tst     D.LEN
        lbeq     g4_dc9
        lda     [D.PTR]
        andcc   #$FB
        rts

; drnum: a command's number: digits, or =var; (D; 0 if none)
g4_drnum   lbsr     g4_drpeek
        lbeq     g4_dn8
        cmpa    #'='
        lbne     g4_dn1
        lbsr     g4_drch
        lbsr     g4_drvar
        lbsr    CHKNUM
        lbra    INTA0
g4_dn1     ldd     #0
        pshs    d
g4_dn2     lbsr     g4_drpeek
        lbeq     g4_dn9
        suba    #'0'
        lblo     g4_dn9
        cmpa    #9
        lbhi     g4_dn9
        pshs    a
        lbsr     g4_drch
        ldd     1,s                     ; x 10 + the digit
        aslb
        rola
        pshs    d
        aslb
        rola
        aslb
        rola
        addd    ,s++
        addb    ,s+
        adca    #0
        std     ,s
        lbra     g4_dn2
g4_dn8     clra
        clrb
        rts
g4_dn9     puls    d,pc
; drvar: the variable named at D.PTR, up to its ';': its value in FPA0 (a
; string's descriptor at FPA0+2), VALTYP its type
g4_drvar   ldd     CHARAD
        pshs    d
        ldx     D.PTR
        leax    -1,x
        stx     CHARAD
        jsr     GETNCH
        lbsr    PTRGET
        tst     VALTYP
        lbne     g4_dv1
        lbsr    LDFPA0
        lbra     g4_dv2
g4_dv1     stx     FPA0+2
g4_dv2     ldx     CHARAD                  ; on past the ';'
        lda     ,x
        cmpa    #';'
        lbne    FCERR
        leax    1,x
        tfr     x,d
        subd    D.PTR
        negb
        addb    D.LEN
        stb     D.LEN
        stx     D.PTR
        puls    d
        std     CHARAD
        rts

; a move in direction B (0-7): n of its steps (1 if no n), scaled, turned
; by the angle
g4_drdir   pshs    b
        lbsr     g4_drnum
        cmpd    #0
        lbne     g4_dd1
        ldd     #1
g4_dd1     lbsr    g4_drscl
        std     GCNT
        puls    b
        ldx     #g4_drstep
        aslb
        ldd     b,x                     ; A across, B down
        pshs    d
        ldb     D.ANG                   ; a quarter turn: (x,y) to (-y,x)
        lbeq     g4_dd4
        pshs    b
g4_dd3     ldd     1,s
        exg     a,b
        nega
        std     1,s
        dec     ,s
        lbne     g4_dd3
        leas    1,s
g4_dd4     puls    d
        pshs    b
        lbsr     g4_drmul
        addd    D.X
        std     D.TX
        puls    a
        lbsr     g4_drmul
        addd    D.Y
        std     D.TY
        lbra     g4_drgo
; drmul: step A (-1, 0, 1) x GCNT, in D
g4_drmul   tsta
        lbeq     g4_dm0
        lbmi     g4_dm1
        ldd     GCNT
        rts
g4_dm1     ldd     GCNT
        lbra    NEGD
g4_dm0     clrb
        rts

; M x,y: to x,y; with a sign on x, by x,y (scaled) from here
g4_drmove  lbsr     g4_drpeek
        clr     GSX                     ; relative?
        cmpa    #'+'
        lbeq     g4_dmv1
        cmpa    #'-'
        lbne     g4_dmv2
g4_dmv1    inc     GSX
g4_dmv2    lbsr     g4_drsnum
        pshs    d
        lbsr    g4_drch
        cmpa    #','
        lbne    FCERR
        lbsr     g4_drsnum
        tfr     d,y
        puls    x
        tst     GSX
        lbeq     g4_dmv3
        lda     D.ANG                   ; by x,y: turned by the angle,
        lbeq     g4_dmv2b                ; (x,y) to (-y,x) a quarter turn
g4_dmv2a   pshs    a
        tfr     y,d
        lbsr    NEGD
        exg     d,x
        tfr     d,y
        puls    a
        deca
        lbne     g4_dmv2a
g4_dmv2b   tfr     x,d                     ; scaled, from here
        lbsr     g4_drscl
        addd    D.X
        tfr     d,x
        tfr     y,d
        lbsr     g4_drscl
        addd    D.Y
        tfr     d,y
g4_dmv3    stx     D.TX
        sty     D.TY
        lbra     g4_drgo
; drsnum: a number with an optional sign
g4_drsnum  lbsr    g4_drpeek
        cmpa    #'+'
        lbeq     g4_dsn1
        cmpa    #'-'
        lbne     g4_dsn2
        lbsr    g4_drch
        lbsr    g4_drnum
        lbra    NEGD
g4_dsn1    lbsr    g4_drch
g4_dsn2    lbra    g4_drnum
; drscl: D x the scale / 4, signed
g4_drscl   pshs    a
        tsta
        lbpl     g4_dsc1
        lbsr    NEGD
g4_dsc1    pshs    d                       ; 0,s high, 1,s low, 2,s the sign
        lda     1,s
        ldb     D.SCL
        mul
        pshs    d
        lda     2,s
        ldb     D.SCL
        mul
        tfr     b,a
        clrb
        addd    ,s++
        leas    2,s
        lsra
        rorb
        lsra
        rorb
        tst     ,s+
        lbpl     g4_dsc9
        lbra    NEGD
g4_dsc9    rts

; drgo: from the pen to D.TX, D.TY: a line unless B, the pen there unless N
g4_drgo    lda     D.FLG
        bita    #2
        lbne     g4_dg1
        ldx     D.X
        ldd     D.Y
        lbsr    SURF
        ldx     D.TX
        ldd     D.TY
        lbsr    SURF2
        lbsr    GLINE
g4_dg1     lda     D.FLG
        bita    #1
        lbne     g4_dg2
        ldd     D.TX
        std     D.X
        ldd     D.TY
        std     D.Y
g4_dg2     clr     D.FLG
        lbra    g4_ds1

; --- HPRINT (x,y),expression: text drawn on the HSCREEN, in 8 x 8 cells --------
HPRINT  lbsr    HSURF
        lbsr    CKLPAR
        lbsr    GETBYT                  ; the column
        stb     G.TMP+8
        lbsr    COMBYT                  ; the row
        cmpb    #23
        lbhi    FCERR
        stb     G.TMP+9
        lbsr    CKRPAR
        lbsr    CKCOMA
        lbsr    FRMEVL                  ; a string, or a number as PRINT has it
        tst     VALTYP
        lbne     g4_hp1
        lbsr    FOUT
        tfr     x,u
        clrb
g4_hp0     tst     ,u+
        lbeq     g4_hp3
        incb
        lbra     g4_hp0
g4_hp1     lbsr    FRESTR                  ; B characters at X
g4_hp3     tstb
        lbeq     g4_hp9
        pshs    b,x
        ldd     G.MAXX                  ; past the last column: no more
        cmpd    #639
        ldb     #40
        lbne     g4_hp4
        ldb     #80
g4_hp4     cmpb    G.TMP+8
        lbls     g4_hp8
        lda     [1,s]
        lbsr     g4_hpchar
        inc     G.TMP+8
        puls    b,x
        leax    1,x
        decb
        lbra     g4_hp3
g4_hp8     puls    b,x
g4_hp9     lbra    GDONE
; hpchar: character A in cell G.TMP+8, G.TMP+9: its dots in the
; foreground, the rest in the background
g4_hpchar  anda    #$7F
        suba    #$20
        lbhs     g4_hc0
        clra                            ; controls: a space
g4_hc0     ldb     #8
        mul
        addd    #HFONT
        tfr     d,u
        clr     G.TMP+5                 ; the row in the cell
g4_hc1     lda     G.TMP+9                 ; GY = row x 8 + it
        ldb     #8
        mul
        addb    G.TMP+5
        std     GY
        lda     G.TMP+8                 ; GX = column x 8
        ldb     #8
        mul
        std     GX
        lda     ,u+
        ldb     #8
        pshs    a,b
g4_hc2     ldb     H.HBG
        lsl     ,s
        lbcc     g4_hc3
        ldb     H.HFG
g4_hc3     lbsr    SETWC
        pshs    u
        lbsr    GPLOT
        puls    u
        ldd     GX
        addd    #1
        std     GX
        dec     1,s
        lbne     g4_hc2
        leas    2,s
        inc     G.TMP+5
        lda     G.TMP+5
        cmpa    #8
        lblo     g4_hc1
        rts
