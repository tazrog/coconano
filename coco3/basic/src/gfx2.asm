; ---------------------------------------------------------------------------
; gfx2.asm -- figures: lines and boxes, circles and arcs, painting; and the
; HSCREEN's own statements
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Each of LINE, CIRCLE and PAINT is also HLINE, HCIRCLE and HPAINT: the
; same code after PMSURF or HSURF has said which surface it is.

; colours as the statement gives them: Extended BASIC's numbers for a PMODE
; (into dot values), the palette's slots for an HSCREEN (masked by SETWC)
UCOLOR  tst     G.KIND
        lbeq    ECOLOR
        rts
FGCOL   ldb     FORCOL                  ; the foreground: B
        tst     G.KIND
        lbeq     g2_fg9
        ldb     H.HFG
g2_fg9     rts
BGCOL   ldb     BAKCOL                  ; the background: B
        tst     G.KIND
        lbeq     g2_fg9
        ldb     H.HBG
        rts
; OPTCOL: ",colour" if there is one (else the foreground) as the colour to
; draw with
OPTCOL  lbsr     FGCOL
        lbsr    CCHCOM
        lbne     g2_oc1
        jsr     GETNCH
        cmpa    #','                    ; (left out: ",,")
        lbeq     g2_oc0
        lbsr    GETBYT
        lbsr     UCOLOR
        lbra     g2_oc1
g2_oc0     lbsr     FGCOL                   ; (CHARAD on the second comma)
g2_oc1     lbra    SETWC
; OPTARG: ",n" to B if there is one (else B kept); Z clear if there was
OPTARG  lbsr    CCHCOM
        lbne     g2_oa9
        jsr     GETNCH
        lbsr    GETBYT
        andcc   #$FB
g2_oa9     rts
; GLAST / SETLST: the last point drawn to (statement coordinates), X and D
GLAST  tst     G.KIND
        lbne     g2_lp1
        ldx     HORDEF
        ldd     VERDEF
        rts
g2_lp1     ldx     G.HX
        ldd     G.HY
        rts
SETLST  tst     G.KIND
        lbne     g2_sl1
        stx     HORDEF
        std     VERDEF
        rts
g2_sl1     stx     G.HX
        std     G.HY
        rts
; SURF: statement coordinates X, D onto the surface: clamped, then halved
; for a PMODE that has fewer dots: into GX, GY
SURF    stx     GX
        std     GY
        lbsr    GCLAMP
        ldx     GX
        ldd     GY
        lbra    TOSURF
; SURF2: the same into GX2, GY2 (GX, GY kept)
SURF2   pshs    x,d
        ldd     GX
        pshs    d
        ldd     GY
        pshs    d
        ldd     4,s                     ; (y)
        ldx     6,s                     ; (x)
        lbsr     SURF
        ldd     GX
        std     GX2
        ldd     GY
        std     GY2
        puls    d
        std     GY
        puls    d
        std     GX
        puls    x,d,pc

; --- LINE [(x1,y1)]-(x2,y2),PSET|PRESET[,B[F]] (and LINE INPUT) ---------------------
LINE    cmpa    #TOKINP
        lbeq    LINPUT                  ; LINE INPUT
        lbsr    PMSURF
        lbra     g2_ln0
HLINE   lbsr    HSURF
g2_ln0     jsr     GETCCH
        cmpa    #'('
        lbne     g2_ln1
        lbsr    GETPT                   ; from here
        lbra     g2_ln2
g2_ln1     lbsr     GLAST                  ; "-(": from the last point
g2_ln2     stx     HORBEG
        std     VERBEG
        lda     #TOKMIN
        lbsr    SYNCHR
        lbsr    GETPT
        stx     HOREND
        std     VEREND
        lbsr     SETLST
        lbsr    CKCOMA
        cmpa    #TOKPST                 ; PSET: the foreground
        lbne     g2_ln3
        lbsr     FGCOL
        lbra     g2_ln4
g2_ln3     cmpa    #TOKPRS                 ; PRESET: the background
        lbne    SNERR
        lbsr     BGCOL
g2_ln4     lbsr    SETWC
        jsr     GETNCH
        clr     GCNT                    ; 0 a line, 1 a box, 2 filled
        lbsr    CCHCOM
        lbne     g2_ln6
        jsr     GETNCH
        cmpa    #'B'
        lbne    SNERR
        inc     GCNT
        jsr     GETNCH
        cmpa    #'F'
        lbne     g2_ln6
        inc     GCNT
        jsr     GETNCH
g2_ln6     ldx     HORBEG                  ; the ends on the surface
        ldd     VERBEG
        lbsr     SURF
        ldx     HOREND
        ldd     VEREND
        lbsr     SURF2
        lda     GCNT
        lbeq     g2_ln9
        lbsr    GBOX
        lbra    GDONE
g2_ln9     lbsr    GLINE
        lbra    GDONE

; GBOX: the box GX,GY - GX2,GY2: its sides (GCNT 1) or filled (2)
GBOX    ldd     GX                      ; left to right, top to bottom
        cmpd    GX2
        lble     g2_gb1
        ldx     GX2
        std     GX2
        stx     GX
g2_gb1     ldd     GY
        cmpd    GY2
        lble     g2_gb2
        ldx     GY2
        std     GY2
        stx     GY
g2_gb2     ldd     GX                      ; G.TMP x1, +2 y1, +4 y2
        std     G.TMP
        ldd     GY
        std     G.TMP+2
        ldd     GY2
        std     G.TMP+4
        lda     GCNT
        cmpa    #2
        lbeq     g2_gbf
        lbsr     g2_gbrow                   ; the top
        ldd     G.TMP+4                 ; the bottom
        std     GY
        lbsr     g2_gbrow
        ldd     G.TMP                   ; the left side
        lbsr     g2_gbcol
        ldd     GX2                     ; the right
g2_gbcol   std     GX
        ldd     G.TMP+2
g2_gbc1    std     GY
        lbsr    GPLOT
        ldd     GY
        cmpd    G.TMP+4
        lbge     g2_gbc9
        addd    #1
        lbra     g2_gbc1
g2_gbc9    rts
g2_gbrow   ldd     G.TMP                   ; row GY from x1 to x2
        std     GX
        lbra    GSPAN
g2_gbf     lbsr     g2_gbrow                   ; filled: every row
        ldd     GY
        cmpd    G.TMP+4
        lbge     g2_gbc9
        addd    #1
        std     GY
        lbra     g2_gbf

; --- CIRCLE (x,y),r[,colour[,height/width[,start[,end]]]] ----------------------------
; Drawn as 64 straight pieces between points worked out from a table of
; sines: x = cx + r cos a, y = cy + r h/w sin a, a from 0 (three o'clock)
; going clockwise.  Start and end are fractions of the way round.
CIRCLE  lbsr    PMSURF
        lbra     g2_ci0
HCIRC   lbsr    HSURF
g2_ci0     lbsr    GETPT                   ; the centre
        stx     HORBEG
        std     VERBEG
        lbsr    CKCOMA
        lbsr    GETUIN                  ; the radius
        std     C.RX
        std     C.RY                    ; (the height's, h/w = 1)
        lbsr    OPTCOL
        clr     C.K                     ; the first piece
        lda     #64
        sta     C.END                   ; the last
        lbsr    CCHCOM                  ; height/width
        lbne     g2_ci5
        jsr     GETNCH
        lbsr    FRMNUM
        ldd     C.RX                    ; the height's radius: r x it, rounded
        pshs    d
        lbsr    FA0TA1
        puls    d
        lbsr    GIVUBF
        lbsr    FMUL
        lbsr    RNDHLF
        lbsr    UINTA0
        std     C.RY
        lbsr    CCHCOM                  ; start
        lbne     g2_ci5
        jsr     GETNCH
        lbsr     g2_cifrac
        stb     C.K
        lbsr    CCHCOM                  ; end
        lbne     g2_ci5
        jsr     GETNCH
        lbsr     g2_cifrac
        stb     C.END
g2_ci5     lda     C.END                   ; end before start: on round past 64
        cmpa    C.K
        lbhs     g2_ci6
        adda    #64
        sta     C.END
g2_ci6     lda     C.K                     ; the first point
        lbsr    g2_cipt
        lbsr    SURF
g2_ci7     lda     C.K                     ; each piece to the next point
        cmpa    C.END
        lbhs     g2_ci9
        inca
        sta     C.K
        lbsr    g2_cipt
        lbsr    SURF2
        lbsr    GLINE                   ; (GLINE ends with GX,GY = GX2,GY2)
        lbra     g2_ci7
g2_ci9     lbsr    GPLOT
        lbra    GDONE
; cifrac: a fraction 0-1 as a piece number 0-64, in B
g2_cifrac  lbsr    FRMNUM
        ldd     #64
        lbsr    GIVUBF0
        lbsr    RNDHLF
        lbsr    UINTA0
        cmpd    #64
        lbhi    FCERR
        rts
; GIVUBF0: FPA0 x D
GIVUBF0 pshs    d
        lbsr    FA0TA1
        puls    d
        lbsr    GIVUBF
        lbra    FMUL
; cipt: point A (0-127, 64 a turn) of the circle: X = x, D = y, statement
; coordinates, signed
g2_cipt    anda    #63
        pshs    a
        adda    #16                     ; cos a = sin (a + 16)
        lbsr     g2_cisin
        ldx     C.RX
        lbsr     g2_cimul
        addd    HORBEG
        pshs    d
        lda     2,s
        lbsr     g2_cisin
        ldx     C.RY
        lbsr     g2_cimul
        addd    VERBEG
        puls    x
        leas    1,s
        rts
; cisin: sin of A/64 of a turn, x 256, as a sign (B: 0 or $FF) and a size
; (A, 0-255 -- 256 as 255 is near enough for 0 to 1)
g2_cisin   anda    #63
        clrb
        cmpa    #32
        lblo     g2_cs1
        suba    #32
        comb                            ; the lower half: negative
g2_cs1     cmpa    #16
        lbls     g2_cs2
        nega
        adda    #32                     ; past the quarter: back down
g2_cs2     pshs    b
        ldx     #g2_sintab
        lda     a,x
        puls    b,pc
; cimul: X (the radius) x A/256, rounded, signed by B (0 or $FF): in D
g2_cimul   pshs    b
        sta     V40
        stx     V41
        lda     V42                     ; the radius's low byte x it
        ldb     V40
        mul
        aslb                            ; (rounded)
        adca    #0
        sta     V43
        lda     V41                     ; its high byte x it
        ldb     V40
        mul
        addb    V43
        adca    #0
        tst     ,s+
        lbeq     g2_cm9
        lbsr    NEGD
g2_cm9     rts
g2_sintab  fcb     0,25,50,74,98,121,142,162,181,198,213,226,237,245,251,255,255

; --- PAINT (x,y)[,colour[,border]] --------------------------------------------------
; Every dot that can be reached from (x,y) without crossing one of the
; border's colour is painted.  A run of dots at a time: the seeds of the
; runs still to do are kept on the stack, four bytes each, and the stack
; may not come down into the arrays (?OM).
PAINT   lbsr    PMSURF
        lbra     g2_pa0
HPAINT  lbsr    HSURF
g2_pa0     lbsr    GETPT
        lbsr    SURF
        lbsr    OPTCOL                  ; the paint
        lda     G.WCOL                  ; the border: the paint's colour too,
        sta     G.BORD                  ; unless one is given
        lbsr    CCHCOM
        lbne     g2_pa1
        jsr     GETNCH
        lbsr    GETBYT
        lbsr    UCOLOR
        andb    G.CMSK
        stb     G.BORD
g2_pa1     lda     G.SCL                   ; the last dot and row there are: a
        lsra                            ; PMODE with half the dots across or
        lbcc    g2_pa1a                 ; down has half of 256 x 192
        lsr     G.MAXX+1
g2_pa1a lsra
        lbcc    g2_pa1b
        lsr     G.MAXY+1
g2_pa1b ldu     ARYEND                  ; the seeds: up from the arrays
        lbsr     g2_ppush
g2_pa2     cmpu    ARYEND                  ; the next seed
        lbeq     g2_pa9
        ldd     ,--u
        std     GY
        ldd     ,--u
        std     GX
        lbsr     g2_pfill                   ; can it be painted?
        lbne     g2_pa2
        ldd     GX                      ; its run: out to the left ...
        std     GX2
g2_pa3     ldd     GX
        lbeq     g2_pa4
        subd    #1
        std     GX
        andb    G.MSK                   ; at a byte's last dot: all of it at
        cmpb    G.MSK                   ; once, if it is all one colour
        lbne    g2_pa3a
        lbsr    g2_pbyt
        lbne    g2_pa3a
        lbsr    g2_pval
        lbne    g2_pa3b
        ldb     GX+1
        subb    G.MSK
        stb     GX+1
        lbra    g2_pa3
g2_pa3a lbsr    g2_pfill
        lbeq    g2_pa3
g2_pa3b ldd     GX
        addd    #1
        std     GX
g2_pa4     ldd     GX                      ; (the left end)
        std     G.TMP
        ldd     GX2                     ; ... and to the right
        std     GX
g2_pa5     ldd     GX
        cmpd    G.MAXX
        lbge     g2_pa6
        addd    #1
        std     GX
        andb    G.MSK                   ; (the same from a byte's first)
        lbne    g2_pa5a
        lbsr    g2_pbyt
        lbne    g2_pa5a
        lbsr    g2_pval
        lbne    g2_pa5b
        ldb     GX+1
        addb    G.MSK
        stb     GX+1
        lbra    g2_pa5
g2_pa5a lbsr    g2_pfill
        lbeq    g2_pa5
g2_pa5b ldd     GX
        subd    #1
        std     GX
g2_pa6     ldd     GX
        std     GX2
        ldd     G.TMP
        std     GX
        lbsr    GSPAN                   ; painted
        ldd     GY                      ; seeds in the rows above and below
        std     G.TMP+2
        subd    #1
        lbmi     g2_pa7
        lbsr     g2_pseed
g2_pa7     ldd     G.TMP+2
        addd    #1
        cmpd    G.MAXY
        lbgt     g2_pa2
        lbsr     g2_pseed
        lbra     g2_pa2
g2_pa9     lbra    GDONE
; pfill: Z set if dot GX, GY can be painted: neither the border nor the
; paint already
g2_pfill   lbsr    GREAD
g2_pval                                 ; (or a dot of value A)
        cmpa    G.BORD
        lbeq     g2_pf8
        cmpa    G.WCOL
        lbeq     g2_pf8
        orcc    #4
        rts
g2_pf8     andcc   #$FB
        rts
; pbyt: Z set if the byte dot GX, GY is in is all one colour, A its value
g2_pbyt pshs    b,x,u
        lbsr    GADR
        lda     ,x
        anda    G.CMSK
        pshs    a
        ldb     G.ALL
        mul
        cmpb    ,x
        puls    a                       ; (the flags kept)
        puls    b,x,u,pc
; ppush: a seed at GX, GY; ?OM if the seeds would reach the stack
g2_ppush   ldd     GX
        std     ,u++
        ldd     GY
        std     ,u++
        pshs    u
        tfr     s,d
        subd    ,s++
        cmpd    #64
        lblo    OMERR
        rts
; pseed: row D from the run's left end (G.TMP) to its right (GX2): a seed
; at the start of each stretch that can be painted
g2_pseed   std     GY
        ldd     G.TMP
        std     GX
        clr     G.TMP+4                 ; in a stretch
g2_ps1  ldd     GX                      ; a whole byte in the run, all one
        andb    G.MSK                   ; colour: its first dot says it all
        lbne    g2_ps2
        ldb     GX+1
        addb    G.MSK
        cmpd    GX2
        lbgt    g2_ps2
        lbsr    g2_pbyt
        lbne    g2_ps2
        ldb     G.MSK
        stb     G.TMP+5
        lbsr    g2_pval
        lbra    g2_ps2a
g2_ps2  clr     G.TMP+5
        lbsr     g2_pfill
g2_ps2a lbne     g2_ps3
        tst     G.TMP+4
        lbne     g2_ps4
        inc     G.TMP+4                 ; a new stretch: a seed
        lbsr     g2_ppush
        lbra     g2_ps4
g2_ps3     clr     G.TMP+4
g2_ps4     ldd     GX
        addb    G.TMP+5                 ; (on over the rest of the byte)
        cmpd    GX2
        lbge     g2_ps9
        addd    #1
        std     GX
        lbra     g2_ps1
g2_ps9     rts
