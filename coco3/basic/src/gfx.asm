; ---------------------------------------------------------------------------
; gfx.asm -- graphics: Extended BASIC's PMODE screens and the CoCo 3's
; HSCREENs, through one set of drawing primitives
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Two kinds of surface.  A PMODE screen is in the 64K, 1.5K pages from
; GRPRAM, shown by the SAM and the VDG modes the GIME keeps for the CoCo 2:
; its statements take Extended BASIC's 256 x 192 coordinates whatever the
; mode, and its colours Extended BASIC's numbers.  An HSCREEN is the GIME's
; own, 32K at physical $60000 (blocks $30-$33), 320 or 640 dots across,
; reached through the window at $C000 (mem3.asm): its coordinates are its
; dots and its colours the palette's slots.
;
; The rules are the ones the real machine follows, found by running it: x
; below 0 is ?FC and past the right edge is the right edge; y past 255 is
; ?FC and past the bottom is the bottom; every point a figure draws off the
; screen is drawn at the edge.  In a four-colour PMODE, colour c is the dot
; value (c-1) AND 3 and PPOINT gives the value + 1 (+ 4 in colour set 1); in
; a two-colour one c is 0 or 3 as c is even or odd.  FORCOL and BAKCOL hold
; the values, and a byte of colour is a value x $55.
;
; Everything here runs with the window possibly moved, so it is all above
; $E000; a statement that draws on an HSCREEN ends through GDONE, which puts
; the window back and the interrupts on.

; --- Extended BASIC's direct page, as every CoCo has it -----------------------
WCOLOR  equ     $B4                     ; the dot value drawn with
ALLCOL  equ     $B5                     ; ... as a whole byte
PMODEV  equ     $B6                     ; PMODE 0-4
ENDGRP  equ     $B7                     ; the end of the PMODE screen
HORBYT  equ     $B9                     ; its bytes a row
BEGGRP  equ     $BA                     ; its start
GRPRAM  equ     $BC                     ; the high byte of the first page
HORBEG  equ     $BD                     ; a point: x
VERBEG  equ     $BF                     ; ... y
CSSVAL  equ     $C1                     ; the colour set, as $FF22's bit 3
SETFLG  equ     $C2                     ; PSET (1) or PRESET (0)
HOREND  equ     $C3                     ; a second point
VEREND  equ     $C5
HORDEF  equ     $C7                     ; the last point drawn to
VERDEF  equ     $C9
; scratch, $CB-$DD
GX      equ     $CB                     ; a dot on the surface (signed)
GY      equ     $CD
GX2     equ     $CF
GY2     equ     $D1
GDX     equ     $D3
GDY     equ     $D5
GERR    equ     $D7
GSX     equ     $D9                     ; (1) the steps across and down
GSY     equ     $DA
GCNT    equ     $DB                     ; (2)
ANGLE   equ     $E8                     ; DRAW's angle and scale (Extended's)
SCALE   equ     $E9
SMODE   equ     G.SHOW

; --- the surfaces --------------------------------------------------------------------
; PMSURF: the PMODE screen as the surface (and its colours set up)
PMSURF  clr     G.KIND
        ldb     PMODEV
        ldx     #g1_pmtab
        abx
        abx
        ldb     ,x                      ; 1 halve x, 2 halve y; bit 7 4 colours
        andb    #3
        stb     G.SCL
        ldd     #255
        std     G.MAXX
        ldd     #191
        std     G.MAXY
        lda     HORBYT
        sta     G.BPR
        tst     ,x
        lbmi     g1_pms4
        ldd     #$0307                  ; two colours: 8 to a byte
        ldx     #g1_mask1
        std     G.SHF
        stx     G.MTAB
        ldd     #$01FF                  ; (Extended's 0 or 3: the dot is bit 0)
        lbra     g1_pms5
g1_pms4    ldd     #$0203                  ; four: 4 to a byte
        ldx     #g1_mask2
        std     G.SHF
        stx     G.MTAB
        ldd     #$0355
g1_pms5    sta     G.CMSK
        stb     G.ALL
        rts
; per PMODE: how its dots sit on Extended BASIC's 256 x 192, and its depth
g1_pmtab   fcb     3,16,$83,32,1,16,$81,32,0,32
; the pixel masks for one, two and four bits a dot
g1_mask1   fcb     $80,$40,$20,$10,$08,$04,$02,$01
g1_mask2   fcb     $C0,$30,$0C,$03
g1_mask4   fcb     $F0,$0F

; HSURF: the HSCREEN as the surface; ?HR without one
HSURF   ldb     H.HMODE
        lbeq    HRERR
        lda     #$FF
        sta     G.KIND
        clr     G.SCL
        decb
        ldx     #g1_hstab
        lda     #6
        mul
        abx
        lda     ,x+
        sta     G.BPR
        ldd     ,x++
        std     G.SHF                   ; (and G.MSK)
        ldd     ,x++
        std     G.MAXX
        lda     ,x
        sta     G.CMSK
        ldd     #191
        std     G.MAXY
        ldx     #g1_mask1
        lda     G.SHF
        cmpa    #3
        lbeq     g1_hs1
        ldx     #g1_mask2
        ldb     #$55
        cmpa    #2
        lbeq     g1_hs2
        ldx     #g1_mask4
        ldb     #$11
        lbra     g1_hs2
g1_hs1     ldb     #$FF
g1_hs2     stx     G.MTAB
        stb     G.ALL
        rts
; per HSCREEN 1-4: bytes a row, shift, mask, the last column, colour bits
g1_hstab   fcb     80,2,3
        fdb     319
        fcb     3
        fcb     160,1,1
        fdb     319
        fcb     15
        fcb     80,3,7
        fdb     639
        fcb     1
        fcb     160,2,3
        fdb     639
        fcb     3
; the GIME's $FF99 for each
HSRES   fcb     $15,$1E,$14,$1D

HRERR   ldb     #76                     ; ?HR: no HSCREEN to draw on
        lbra    ERROR

; GDONE: a statement's drawing is over: the window back (if it moved)
GDONE   tst     H.WMAP
        lbne    UNMAP
        rts

; --- colours ---------------------------------------------------------------------------
; ECOLOR: Extended BASIC's colour B as the PMODE's dot value, in B
ECOLOR  lda     PMODEV                  ; PMODE 1 and 3: four colours
        lsra
        lbcs     g1_ec4
        lsrb                            ; two: 0 or 3
        ldb     #0
        lbcc     g1_ec9
        ldb     #3
        rts
g1_ec4     decb
        andb    #3
g1_ec9     rts
; SETWC: B, a dot value, is the colour to draw with: WCOLOR, ALLCOL, and
; the surface's G.WCOL and G.ACOL
SETWC   stb     WCOLOR
        andb    G.CMSK
        stb     G.WCOL
        lda     G.ALL
        mul
        stb     G.ACOL
        stb     ALLCOL
        rts

; --- coordinates -----------------------------------------------------------------------
; GETX / GETY: a coordinate as the machine checks it, into D: x below 0 is
; ?FC, past the surface's last column is that column (G.MAXX, or 255 for a
; PMODE); y past 255 is ?FC, past the last row is that row
GETX    lbsr    FRMNUM
        lbsr    INTA0
        tsta
        lbmi    FCERR
        cmpd    G.MAXX
        lbls     g1_gx9
        ldd     G.MAXX
g1_gx9     rts
GETY    lbsr    FRMNUM
        lbsr    BYTA0                   ; (?FC past 255)
        clra
        cmpd    G.MAXY
        lbls     g1_gy9
        ldd     G.MAXY
g1_gy9     rts
; GETPT: "(x,y)" into X (x) and D (y); GETXY: "(x,y" without the ")"
GETPT   lbsr     GETXY
        pshs    d
        lbsr    CKRPAR
        puls    d,pc
GETXY   lbsr    CKLPAR
        lbsr     GETX
        pshs    d
        lbsr    CKCOMA
        lbsr     GETY
        puls    x,pc
; TOSURF: X, D (x, y as the statement has them) to GX, GY: for a PMODE,
; halved where the mode has half the dots
TOSURF  stx     GX
        std     GY
        lda     G.SCL
        lsra
        lbcc     g1_ts1
        lsr     GX
        ror     GX+1
g1_ts1     lsra
        lbcc     g1_ts2
        lsr     GY
        ror     GY+1
g1_ts2     rts

; --- the dots ------------------------------------------------------------------------------
; GADR: X the byte of dot GX, GY (mapped into the window for an HSCREEN),
; A its mask.  GX and GY must be on the surface.
GADR    lda     GY+1                    ; the row's offset
        ldb     G.BPR
        mul
        tst     G.KIND
        lbne    g1_ga0
        addd    BEGGRP                  ; a PMODE: x is one byte, and there
        tfr     d,x                     ; are 8 or 4 dots in one
        ldb     GX+1
        lsrb
        lsrb
        lda     G.SHF
        cmpa    #3
        lbne    g1_gab
        lsrb
g1_gab  abx
        ldb     GX+1
        lbra    g1_ga6
g1_ga0
        pshs    d
        ldb     GX+1                    ; (the low byte: the dot in its byte)
        pshs    b
        ldb     G.SHF
        pshs    b
        ldd     GX
g1_ga1  lsra
        rorb
        dec     ,s
        lbne    g1_ga1
        leas    1,s
        addd    1,s
        pshs    a                       ; the HSCREEN: block $30 + offset / 8K
        lsra
        lsra
        lsra
        lsra
        lsra
        adda    #$30
        cmpa    H.WINB
        lbeq    g1_ga4
        lbsr    MAPWIN
g1_ga4  puls    a
        anda    #$1F
        adda    #WINDOW/256
        tfr     d,x
        puls    b
        leas    2,s
g1_ga6  andb    G.MSK
        ldu     G.MTAB
        lda     b,u
        rts

; GPLOT: dot GX, GY to the colour G.WCOL; GPLOTC: the same, the dot moved
; onto the surface first if it is off it
GPLOTC  lbsr    GCLAMP
GPLOT   pshs    x,u
        lbsr     GADR
        tfr     a,b
        andb    G.ACOL
        coma
        anda    ,x
        pshs    b
        ora     ,s+
        sta     ,x
        puls    x,u,pc
; GREAD: the value of dot GX, GY in A
GREAD   pshs    b,x,u
        lbsr     GADR
        tfr     a,b
        anda    ,x
g1_gr1     bitb    #1
        lbne     g1_gr2
        lsrb
        lsra
        lbra     g1_gr1
g1_gr2     puls    b,x,u,pc
; GCLAMP: GX, GY onto the surface: the nearest edge if off it
GCLAMP  ldd     GX
        lbpl     g1_gc1
        clra
        clrb
g1_gc1     cmpd    G.MAXX
        lble     g1_gc2
        ldd     G.MAXX
g1_gc2     std     GX
        ldd     GY
        lbpl     g1_gc3
        clra
        clrb
g1_gc3     cmpd    G.MAXY
        lble     g1_gc4
        ldd     G.MAXY
g1_gc4     std     GY
        rts

; GSPAN: dots GX to GX2 (GX <= GX2) on row GY in G.WCOL: whole bytes at
; once in the middle
GSPAN   pshs    x,u
g1_gsp1    ldd     GX                      ; the first dots, to a byte's start
        cmpd    GX2
        lbgt     g1_gsp9
        andb    G.MSK
        lbeq     g1_gsp3
g1_gsp2    lbsr    GPLOT
        ldd     GX
        addd    #1
        std     GX
        lbra     g1_gsp1
g1_gsp3    ldd     GX2                     ; whole bytes while the span covers one
        subd    GX
        addd    #1
        pshs    d
        ldb     G.MSK
        clra
        addd    #1                      ; dots a byte
        cmpd    ,s++
        lbhi     g1_gsp2                    ; less than a byte left: dot by dot
        lbsr    GADR
        lda     G.ACOL
        sta     ,x
        ldb     G.MSK
        incb
        clra
        addd    GX
        std     GX
        lbra     g1_gsp1
g1_gsp9    puls    x,u,pc

; --- lines ----------------------------------------------------------------------------------
; GLINE: GX,GY to GX2,GY2 in G.WCOL, every dot on the surface (both ends
; are).  As Extended BASIC draws them: the ends swapped if need be so that
; the longer distance is covered going up; a step along it each dot, and a
; step across whenever the other distance, added up from half the longer,
; reaches the longer.  GX, GY are left at GX2, GY2 as they were given.
GLINE   ldd     GY2                     ; (where it ends, for afterwards)
        pshs    d
        ldd     GX2
        pshs    d
        ldd     GX2
        subd    GX
        lbpl    g1_gl1
        lbsr    NEGD
g1_gl1  std     GDX
        ldd     GY2
        subd    GY
        lbpl    g1_gl2
        lbsr    NEGD
g1_gl2  std     GDY
        cmpd    GDX
        lbhi    g1_gly
        ldd     GX2                     ; across: going right
        cmpd    GX
        lbge    g1_gl3
        lbsr    gswap
g1_gl3  lbsr    gsteps
        ldd     GDX
        lbsr    gstart
g1_gl4  lbsr    GPLOT
        ldd     GCNT
        subd    #1
        std     GCNT
        lbeq    g1_gl9
        ldd     GERR
        addd    GDY
        cmpd    GDX
        lblo    g1_gl5
        subd    GDX
        std     GERR
        ldb     GSY
        sex
        addd    GY
        std     GY
        lbra    g1_gl6
g1_gl5  std     GERR
g1_gl6  ldd     GX
        addd    #1
        std     GX
        lbra    g1_gl4
g1_gly  ldd     GY2                     ; down: going down
        cmpd    GY
        lbge    g1_gl7
        lbsr    gswap
g1_gl7  lbsr    gsteps
        ldd     GDY
        lbsr    gstart
g1_gl8  lbsr    GPLOT
        ldd     GCNT
        subd    #1
        std     GCNT
        lbeq    g1_gl9
        ldd     GERR
        addd    GDX
        cmpd    GDY
        lblo    g1_gl8a
        subd    GDY
        std     GERR
        ldb     GSX
        sex
        addd    GX
        std     GX
        lbra    g1_gl8b
g1_gl8a std     GERR
g1_gl8b ldd     GY
        addd    #1
        std     GY
        lbra    g1_gl8
g1_gl9  puls    d
        std     GX
        puls    d
        std     GY
        rts
; gswap: the two ends swapped
gswap   ldd     GX
        ldx     GX2
        std     GX2
        stx     GX
        ldd     GY
        ldx     GY2
        std     GY2
        stx     GY
        rts
; gsteps: GSX, GSY the directions from GX,GY to GX2,GY2 (1 or -1)
gsteps  ldb     #1
        ldx     GX2
        cmpx    GX
        lbge    g1_gs1
        ldb     #-1
g1_gs1  stb     GSX
        ldb     #1
        ldx     GY2
        cmpx    GY
        lbge    g1_gs2
        ldb     #-1
g1_gs2  stb     GSY
        rts
; gstart: the longer distance D: GERR half of it, GCNT the dots (D + 1)
gstart  pshs    d
        addd    #1
        std     GCNT
        puls    d
        lsra
        rorb
        std     GERR
        rts

; --- PMODE screens: the statements ---------------------------------------------------------
; PCLEAR n: n pages (1.5K each, 1-8) of graphics memory before the program
PCLEAR  lbsr    GETBYT
        tstb
        lbeq    FCERR
        cmpb    #8
        lbhi    FCERR
        lda     #6
        mul
        addb    GRPRAM
        tfr     b,a
        clrb
        addd    #1
        lbra    PCLR                    ; the program moves

; PCLR: graphics memory up to D, the new TXTTAB: the program moves
PCLR    pshs    d
        subd    TXTTAB                  ; the distance
        std     V4A
        ldd     VARTAB
        addd    V4A
        lbsr    ROOM
        ldu     TXTTAB
        ldx     ,s
        ldd     VARTAB
        subd    TXTTAB
        tfr     d,y                     ; the bytes
        lbeq     g1_pcl3
        tst     V4A
        lbmi     g1_pcl2
        leau    d,u                     ; up: from the top
        leax    d,x
g1_pcl1    lda     ,-u
        sta     ,-x
        leay    -1,y
        lbne     g1_pcl1
        lbra     g1_pcl3
g1_pcl2    lda     ,u+                     ; down
        sta     ,x+
        leay    -1,y
        lbne     g1_pcl2
g1_pcl3    ldd     VARTAB
        addd    V4A
        std     VARTAB
        ldd     CHARAD                  ; a running program moves with it
        cmpd    TXTTAB
        lblo     g1_pcl4
        addd    V4A
        std     CHARAD
g1_pcl4    puls    d
        std     TXTTAB
        lbsr    RELINK
        lbra    CLRVAR

; PMODE [mode][,page]: the PMODE screen, from the page (1-8); the colours
; to 3 and 0
PMODE   cmpa    #','
        lbeq     g1_pm1
        lbsr    GETBYT
        cmpb    #4
        lbhi    FCERR
        stb     V4A                     ; (not set until the page is checked)
        lbra     g1_pm2
g1_pm1     ldb     PMODEV
        stb     V4A
g1_pm2     lda     BEGGRP                  ; the page now
        suba    GRPRAM
        ldb     #6
        pshs    b
        clrb
g1_pm2a    cmpa    ,s                      ; (page - 1 = offset / $600)
        lblo     g1_pm2b
        suba    #6
        incb
        lbra     g1_pm2a
g1_pm2b    leas    1,s
        incb
        lbsr    OPTARG                  ; ,page
        tstb
        lbeq    FCERR
        decb
        lda     #6
        mul
        addb    GRPRAM
        stb     V4B                     ; its high byte
        ldb     V4A                     ; the mode's size in pages
        ldx     #g1_pmpag
        lda     b,x
        ldb     #6
        mul
        addb    V4B
        tfr     b,a
        clrb
        cmpd    TXTTAB                  ; past the pages PCLEAR gave?
        lbhi    FCERR
        std     ENDGRP
        lda     V4B
        clrb
        std     BEGGRP
        ldb     V4A
        stb     PMODEV
        ldx     #g1_pmtab+1
        abx
        abx
        lda     ,x
        sta     HORBYT
        ldd     #$0300                  ; FORCOL 3, BAKCOL 0
        std     FORCOL
        tst     G.SHOW                  ; on view now: the new mode shows
        lbne    GRMODE
        rts
g1_pmpag   fcb     1,2,2,4,4

; SCREEN type, colour set: 0 text, else the PMODE screen; colour set 0 or 1
SCREEN  cmpa    #','
        lbeq     g1_sc1
        lbsr    GETBYT
        stb     V4A
        lbra     g1_sc2
g1_sc1     lda     G.SHOW                  ; (as it is)
        sta     V4A
g1_sc2     lbsr    CCHCOM
        lbne     g1_sc3
        jsr     GETNCH
        lbsr    GETBYT
        clra
        tstb
        lbeq     g1_sc2a
        lda     #8
g1_sc2a    sta     CSSVAL
g1_sc3     tst     V4A
        lbeq    TXTMOD
; GRMODE: the PMODE screen on view, in the colour set
GRMODE  lda     #1
        sta     G.SHOW
        lbsr    VIDCC                   ; the GIME in its CoCo 2 modes
        lda     PMODEV
        adda    #3
        lsla
        lsla
        lsla
        lsla
        ora     #$80
        ora     CSSVAL
        sta     PIA1B
        lda     PMODEV                  ; the SAM: V = mode + 3, 6 for 4
        cmpa    #4
        lbne     g1_gm1
        deca
g1_gm1     adda    #3
        ldb     BEGGRP                  ; F = the address / 512
        lsrb
        lbra    SAMSET
; TXTMOD: the text screen on view: 32 columns (the SAM's), or the GIME's
; 40 or 80
TXTMOD  clr     G.SHOW
        tst     H.WIDTH
        lbne    HTXMOD
        lbsr    VIDCC
        lda     CSSVAL                  ; (the colour set: green or orange text)
        ora     #$04
        sta     PIA1B
        clra
        ldb     #$0400/512
; SAMSET: the SAM's V bits from A, its F bits from B
SAMSET  ldx     #SAMV0
        pshs    b
        ldb     #3
        lbsr    g1_samb
        puls    a
        ldb     #7
g1_samb    lsra
        lbcc     g1_smb1
        sta     1,x                     ; the odd address sets the bit
        lbra     g1_smb2
g1_smb1    sta     ,x                      ; the even one clears it
g1_smb2    leax    2,x
        decb
        lbne     g1_samb
        rts

; PCLS [colour]: the PMODE screen in the colour (else the background)
PCLS    lbsr    PMSURF
        ldb     BAKCOL
        jsr     GETCCH
        lbeq     g1_pc1
        lbsr    GETBYT
        lbsr    ECOLOR
g1_pc1     lbsr    SETWC
        ldx     BEGGRP
        lda     ALLCOL
g1_pc2     sta     ,x+
        cmpx    ENDGRP
        lblo     g1_pc2
        rts

; COLOR [fore][,back]
COLOR   lbsr    PMSURF
        cmpa    #','
        lbeq     g1_col1
        lbsr    GETBYT
        lbsr    ECOLOR
        stb     FORCOL
g1_col1    lbsr    CCHCOM
        lbne     g1_col9
        jsr     GETNCH
        lbsr    GETBYT
        lbsr    ECOLOR
        stb     BAKCOL
g1_col9    rts

; PSET (x,y[,colour]) / PRESET (x,y)
PSET    ldb     #1
        fcb     $8C                     ; (CMPX #: skips the LDB)
PRESET  ldb     #0
        stb     SETFLG
        lbsr    PMSURF
        lbsr    GETXY
        stx     HORBEG
        std     VERBEG
        lbsr    TOSURF
        ldb     BAKCOL
        tst     SETFLG
        lbeq     g1_ps2
        ldb     FORCOL
        lbsr    CCHCOM                  ; a colour?
        lbne     g1_ps2
        jsr     GETNCH
        lbsr    GETBYT
        lbsr    ECOLOR
g1_ps2     lbsr    CKRPAR
        lbsr    SETWC
        lbra    GPLOT

; PPOINT(x,y): the dot's colour, Extended BASIC's number
PPOINT  lbsr    PMSURF
        lbsr    GETPT
        lbsr    TOSURF
        lbsr    GREAD
        tfr     a,b
        lda     PMODEV
        lsra
        lbcc     g1_pp9                     ; two colours: 0 or 1
        incb                            ; four: 1-4, 5-8 in colour set 1
        tst     CSSVAL
        lbeq     g1_pp9
        addb    #4
g1_pp9     lbra    GIVBYT

; PCOPY from TO to: one 1.5K page onto another
PCOPY   lbsr    g1_pgadr
        pshs    d
        lda     #TOKTO
        lbsr    SYNCHR
        lbsr    g1_pgadr
        tfr     d,u
        puls    x
        ldy     #$600
g1_pcp1    lda     ,x+
        sta     ,u+
        leay    -1,y
        lbne     g1_pcp1
        rts
g1_pgadr   lbsr    GETBYT                  ; page B's address, ?FC if not PCLEARed
        tstb
        lbeq    FCERR
        decb
        lda     #6
        mul
        addb    GRPRAM
        tfr     b,a
        clrb
        pshs    d
        adda    #6
        cmpd    TXTTAB
        lbhi    FCERR
        puls    d,pc
