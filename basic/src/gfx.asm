; ---------------------------------------------------------------------------
; gfx.asm -- graphics: screens and surfaces, drawing, sprites, page flipping
; ---------------------------------------------------------------------------
; A modern set in place of Extended BASIC's: coordinates are the screen's
; own pixels, colours are the screen's own numbers (0-3 in four-colour
; screens, 0-1 in two), and every drawing command takes its colour last
; and optionally.  Drawing goes to the draw surface; with two buffers that
; is hidden until FLIP shows it.
;
;   SCREEN n [,colour set [,buffers]]   0 text, or 1-5:
;       1 256x192 2 colours  2 128x192 4  3 128x192 2  4 128x96 4  5 128x96 2
;   CLS [c]  COLOR fg [,bg]  PLOT x,y [,c]  POINT(x,y)
;   LINE x1,y1,x2,y2 [,c]   RECT x,y,w,h [,c [,fill]]
;   CIRCLE x,y,r [,c [,fill]]   PAINT x,y [,c]
;   GET array,x,y,w,h   BLIT array,x,y [,mode]   FLIP   WAIT [frames]
;
; Graphics memory is 1.5K pages from GRPRAM: SCREEN takes more when it
; needs them, moving the program up (which clears the variables, so set
; the screen first).

WCOLOR  equ     $B4                     ; the colour being drawn with
ALLCOL  equ     $B5                     ; ... as a whole byte of it
PMODEV  equ     $B6                     ; the VDG mode (Extended BASIC's PMODE)
ENDGRP  equ     $B7                     ; the end of the draw surface
HORBYT  equ     $B9                     ; bytes a row
BEGGRP  equ     $BA                     ; the draw surface
GRPRAM  equ     $BC                     ; the high byte of the first page
GX      equ     $BD                     ; a point (signed)
GY      equ     $BF
CSSVAL  equ     $C1                     ; the colour set, as $FF22's bit 3
SMODE   equ     $C2                     ; the SCREEN, 0 for text
GX2     equ     $C3                     ; a second point
GY2     equ     $C5
GW      equ     $C7                     ; the screen's width less one
GH      equ     $C9                     ; ... and height
VIEW    equ     $CB                     ; the surface shown
PGSIZ   equ     $CD                     ; a surface's bytes

; per SCREEN: VDG mode, width-1, height-1, bytes a row, pages
MODTAB  fcb     4,255,191,32,4
        fcb     3,127,191,32,4
        fcb     2,127,191,16,2
        fcb     1,127,95,32,2
        fcb     0,127,95,16,1

; SETWC: colour B to draw with: WCOLOR, and ALLCOL a byte of it (in two
; colours all set if it is odd)
SETWC   stb     WCOLOR
        lda     PMODEV
        lsra
        lbcs    swc1
        lsrb
        lda     #0
        sbca    #0
        sta     ALLCOL
        rts
swc1    andb    #3
        lda     #$55
        mul
        stb     ALLCOL
        rts
; OPTCOL: ",c" or the foreground
OPTCOL  ldb     FORCOL
        lbsr    OPTARG
        lbra    SETWC
; OPTARG: ",n" to B if there is one (else B kept); Z clear if there was
OPTARG  lbsr    CCHCOM
        lbne    oa9
        jsr     GETNCH
        lbsr    GETBYT
        andcc   #$FB
oa9     rts
; GETI: a signed integer in D;  GETXY: x, y into GX, GY
GETI    lbsr    FRMNUM
        lbra    INTA0
GETXY   lbsr    GETI
        std     GX
        lbsr    CKCOMA
        lbsr    GETI
        std     GY
        rts
COMI    lbsr    CKCOMA
        lbra    GETI

; --- SCREEN n [,colour set [,buffers]] -------------------------------------------
SCREEN  lbsr    GETBYT
        cmpb    #5
        lbhi    FCERR
        stb     SMODE
        ldb     #1
        pshs    b                       ; buffers
        ldb     CSSVAL
        lsrb
        lsrb
        lsrb
        lbsr    OPTARG                  ; the colour set
        lbeq    gsc1
        clra
        tstb
        lbeq    gsc0
        lda     #8
gsc0     sta     CSSVAL
        ldb     #1
        lbsr    OPTARG                  ; buffers
        lbeq    gsc1
        stb     ,s
        decb
        cmpb    #1
        lbhi    FCERR
gsc1     tst     SMODE
        lbne    gsc2
        leas    1,s
        lbra    TXTMOD
gsc2     ldb     SMODE                   ; the mode's figures
        decb
        lda     #5
        mul
        ldx     #MODTAB
        abx
        lda     ,x+
        sta     PMODEV
        clra
        ldb     ,x+
        std     GW
        ldb     ,x+
        std     GH
        ldb     ,x+
        stb     HORBYT
        lda     #6                      ; a surface: pages x $600
        ldb     ,x
        mul
        exg     a,b
        clrb
        std     PGSIZ
        ldb     ,x                      ; pages for all the buffers
        lda     ,s+
        sta     V4E
        mul
        lda     #6                      ; enough of them before the program?
        mul
        addb    GRPRAM
        tfr     b,a
        clrb
        addd    #1
        cmpd    TXTTAB
        bls     sc3
        lbsr    PCLR
sc3     clr     VIEW+1                  ; shown: the first; drawn: the
        lda     GRPRAM                  ; second if there are two
        sta     VIEW
        ldd     VIEW
        dec     V4E
        beq     sc4
        addd    PGSIZ
sc4     std     BEGGRP
        addd    PGSIZ
        std     ENDGRP
        lda     PMODEV                  ; foreground the last colour, back 0
        lsra
        ldd     #$0100
        lbcc    gsc5
        lda     #3
gsc5     std     FORCOL
        ldx     VIEW                    ; both surfaces clear
gsc6     clr     ,x+
        cmpx    TXTTAB
        lblo    gsc6
; GRMODE: show the VIEW surface
GRMODE  lda     PMODEV
        adda    #3
        lsla
        lsla
        lsla
        lsla
        ora     #$84
        ora     CSSVAL
        sta     PIA1B
        lda     PMODEV                  ; the SAM: V = mode + 3, 6 for 4
        cmpa    #4
        lbne    gm1
        deca
gm1     adda    #3
        ldb     VIEW                    ; F = the address / 512
        lsrb
        lbra    SAMSET
; TXTMOD: the text screen
TXTMOD  lda     CSSVAL
        ora     #$04
        sta     PIA1B
        clra
        ldb     #$0400/512
; SAMSET: the SAM's V bits from A, its F bits from B
SAMSET  ldx     #SAMV0
        pshs    b
        ldb     #3
        lbsr    samb
        puls    a
        ldb     #7
samb    lsra
        lbcc    smb1
        sta     1,x                     ; the odd address sets the bit
        lbra    smb2
smb1    sta     ,x                      ; the even one clears it
smb2    leax    2,x
        decb
        lbne    samb
        rts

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
        tst     V4A
        lbmi    pcl2
        leau    d,u                     ; up: from the top
        leax    d,x
pcl1    lda     ,-u
        sta     ,-x
        leay    -1,y
        lbne    pcl1
        lbra    pcl3
pcl2    lda     ,u+                     ; down
        sta     ,x+
        leay    -1,y
        lbne    pcl2
pcl3    ldd     VARTAB
        addd    V4A
        std     VARTAB
        ldd     CHARAD                  ; a running program moves with it
        cmpd    TXTTAB
        lblo    pcl4
        addd    V4A
        std     CHARAD
pcl4    puls    d
        std     TXTTAB
        lbsr    RELINK
        lbra    CLRVAR

; --- FLIP: show what was drawn (at the next frame); WAIT [n]: n frames -------------
FLIP    lbsr    WAIT1
        ldd     BEGGRP
        ldx     VIEW
        std     VIEW
        stx     BEGGRP
        tfr     x,d
        addd    PGSIZ
        std     ENDGRP
        lbra    GRMODE
WAIT    ldb     #1
        jsr     GETCCH
        lbeq    wt1
        lbsr    GETBYT
wt1     tstb
        lbeq    wt9
        lbsr    WAIT1
        decb
        lbra    wt1
WAIT1   lda     TIMVAL+1                ; the field interrupt counts frames
wt2     cmpa    TIMVAL+1
        lbeq    wt2
wt9     rts

; --- CLS [c] / COLOR fg [,bg] ---------------------------------------------------
; CLS on a graphics screen fills the draw surface; on text, with a colour,
; the screen in that colour's block (0 black, 1-8)
CLS     jsr     RVEC22                  ; hook
        tst     SMODE
        lbeq    cls5
        ldb     BAKCOL
        jsr     GETCCH
        lbeq    cls1
        lbsr    GETBYT
cls1    lbsr    SETWC
        ldx     BEGGRP
        lda     ALLCOL
cls2    sta     ,x+
        cmpx    ENDGRP
        lblo    cls2
        rts
cls5    jsr     GETCCH
        lbeq    CLRSCN
        lbsr    GETBYT
        cmpb    #8
        lbhi    FCERR
        lda     #$80                    ; black, or the colour's full block
        decb
        lbmi    cls6
        lda     #16
        mul
        tfr     b,a
        ora     #$8F
cls6    ldx     #VIDRAM
        stx     CURPOS
cls7    sta     ,x+
        cmpx    #VIDRAM+512
        lblo    cls7
        rts

COLOR   cmpa    #','
        lbeq    col1
        lbsr    GETBYT
        stb     FORCOL
col1    ldb     BAKCOL
        lbsr    OPTARG
        stb     BAKCOL
        rts

; --- points ----------------------------------------------------------------------
; PIXADR: the byte and bits of the point GX, GY: X and A
PIXADR  ldb     GY+1
        lda     HORBYT
        mul
        addd    BEGGRP
        tfr     d,x
        ldb     GX+1
        lda     PMODEV
        lsra
        lbcs    pa3                     ; four colours: four to a byte
        pshs    b
        lsrb
        lsrb
        lsrb
        abx
        puls    b
        andb    #7
        lda     #$80
pa1     decb
        lbmi    pa9
        lsra
        lbra    pa1
pa3     pshs    b
        lsrb
        lsrb
        abx
        puls    b
        andb    #3
        lda     #$C0
pa4     decb
        lbmi    pa9
        lsra
        lsra
        lbra    pa4
pa9     rts
; INSCR: C clear if GX, GY is on the screen
INSCR   ldd     GW
        cmpd    GX                      ; (unsigned: negatives are huge)
        lblo    gins9
        ldd     GH
        cmpd    GY
gins9    rts
; PLOTC: the point in WCOLOR if it is on the screen; PLOTX: at X, bits A
PLOTC   lbsr    INSCR
        lbcs    pa9
        lbsr    PIXADR
PLOTX   pshs    a
        coma
        anda    ,x                      ; the other pixels
        pshs    a
        lda     ALLCOL
        anda    1,s                     ; this one in the colour
        ora     ,s+
        sta     ,x
        puls    a,pc
; PIXEL: the colour at GX, GY in B, -1 (C set) off the screen
PIXEL   lbsr    INSCR
        lbcs    px9
        lbsr    PIXADR
        tfr     a,b
        andb    ,x
px1     lsra                            ; down to the bottom bits
        lbcs    px2
        lsrb
        lbra    px1
px2     andcc   #$FE
px9     rts

; PLOT x,y [,c]
PLOT    lbsr    GETXY
        lbsr    OPTCOL
        lbra    PLOTC
; POINT(x,y): on a graphics screen its colour, -1 off the screen; on text
; the block graphics' answer
GPOINT  lbsr    CKLPAR
        lbsr    GETXY
        lbsr    CKRPAR
        lbsr    PIXEL
        lbcc    GIVBYT
        ldd     #-1
        clr     VALTYP
        lbra    GIVABF

; --- LINE x1,y1,x2,y2 [,c] ---------------------------------------------------------
LINE    cmpa    #TOKINP
        lbeq    LINPUT                  ; LINE INPUT
        lbsr    GETXY
        lbsr    GETXY2
        lbsr    OPTCOL
; DRWLIN: GX,GY to GX2,GY2 (Bresenham's), each point clipped
;   V40 dx  V42 dy  V44 the error  V46 the step across  V48 down
DRWLIN  ldd     GX2
        ldx     #1
        subd    GX
        lbpl    gdl1
        lbsr    NEGD
        ldx     #-1
gdl1     std     V40
        stx     V46
        ldd     GY2
        ldx     #1
        subd    GY
        lbpl    gdl2
        lbsr    NEGD
        ldx     #-1
gdl2     std     V42
        stx     V48
        ldd     V40
        subd    V42
        std     V44
gdl3     lbsr    PLOTC
        ldd     GX
        cmpd    GX2
        lbne    gdl4
        ldd     GY
        cmpd    GY2
        lbeq    gdl9
gdl4     ldd     V44                     ; e2 = 2 x error
        aslb
        rola
        pshs    d
        addd    V42
        lble    gdl5                     ; e2 > -dy: a step across
        ldd     V44
        subd    V42
        std     V44
        ldd     GX
        addd    V46
        std     GX
gdl5     puls    d
        cmpd    V40
        lbge    gdl3                     ; e2 < dx: a step down
        ldd     V44
        addd    V40
        std     V44
        ldd     GY
        addd    V48
        std     GY
        lbra    gdl3
gdl9     rts
GETXY2  lbsr    COMI
        std     GX2
        lbsr    COMI
        std     GY2
        rts

; HSPAN: a row GY from GX to GX2 (GX <= GX2) in WCOLOR, whole bytes at once
HSPAN   ldd     GY
        cmpd    GH
        lbhi    hs9                     ; off the screen
        ldd     GX
        lbpl    hs1
        clra                            ; clipped at the left ...
        clrb
hs1     std     GX
        ldd     GX2
        cmpd    GW
        lble    hs2
        ldd     GW                      ; ... and the right
        std     GX2
hs2     ldd     GX
        cmpd    GX2
        lbgt    hs9
        lbsr    PIXADR
        cmpa    #$80                    ; at a byte's start and it all fits?
        lbeq    hs4
        cmpa    #$C0
        lbne    hs3
hs4     pshs    a
        lbsr    PPB                     ; pixels a byte less one
        clra
        addd    GX
        cmpd    GX2
        lbgt    hs4n
        addd    #1
        std     GX
        puls    a
        lda     ALLCOL
        sta     ,x
        lbra    hs2
hs4n    puls    a
hs3     lbsr    PLOTX
        lbsr    INCGX
        lbra    hs2
hs9     rts

; --- RECT x,y,w,h [,c [,fill]] -------------------------------------------------------
; The frame: 0 x1  2 y1  4 x2  6 y2
RECT    lbsr    GETXY
        lbsr    GETXY2                  ; (w, h for now)
        lbsr    OPTCM
        ldd     GX2                     ; the far corner
        lble    rc9
        addd    GX
        subd    #1
        std     GX2
        ldd     GY2
        lble    rc9
        addd    GY
        subd    #1
        std     GY2
        pshs    d
        ldd     GX2
        pshs    d
        ldd     GY
        pshs    d
        ldd     GX
        pshs    d
        tst     V4E
        lbeq    rc4
rc2     ldd     ,s                      ; filled: a span for each row
        std     GX
        ldd     4,s
        std     GX2
        lbsr    HSPAN
        ldd     GY
        cmpd    6,s
        lbge    rc8
        addd    #1
        std     GY
        lbra    rc2
rc4     ldd     2,s                     ; the top
        lbsr    rcrow
        ldd     6,s                     ; the bottom
        lbsr    rcrow
        ldd     ,s                      ; the left
        lbsr    rccol
        ldd     4,s                     ; the right
        lbsr    rccol
rc8     leas    8,s
rc9     rts
rcrow   std     GY                      ; row D, x1 to x2 (frame 2 on)
        ldd     2,s
        std     GX
        ldd     6,s
        std     GX2
        lbra    HSPAN
rccol   std     GX                      ; column D, y1 to y2
        std     GX2
        ldd     4,s
        std     GY
        ldd     8,s
        std     GY2
        lbra    DRWLIN

; --- CIRCLE x,y,r [,c [,fill]] -----------------------------------------------------
; The midpoint way: one octant worked out, mirrored eight ways (or as four
; spans across for a filled one).  V40 the error  V42 dy  V44 dx  V46 the
; centre across  V48 down  V4E filled.
CIRCLE  lbsr    GETXY
        lbsr    COMI                    ; r
        pshs    d
        lbsr    OPTCM
        puls    d                       ; (now nothing more is evaluated)
        std     V44
        ldd     GX
        std     V46
        ldd     GY
        std     V48
        clra
        clrb
        std     V42
        ldd     #1
        subd    V44
        std     V40
gci1     ldd     V44                     ; while dx >= dy
        cmpd    V42
        lblt    gci9
        ldx     V44
        ldu     V42
        lbsr    cipts
        ldx     V42
        ldu     V44
        lbsr    cipts
        ldd     V42
        addd    #1
        std     V42
        ldd     V40
        lbmi    gci2
        ldd     V44                     ; error >= 0: dx - 1, + 2(dy - dx) + 1
        subd    #1
        std     V44
        ldd     V42
        subd    V44
        lbra    gci3
gci2     ldd     V42                     ; else + 2 dy + 1
gci3     aslb
        rola
        addd    #1
        addd    V40
        std     V40
        lbra    gci1
gci9     rts
; cipts: rows cy + U and cy - U, across cx - X to cx + X
cipts   pshs    x,u
        ldd     V48
        addd    2,s
        lbsr    cirow
        ldd     V48
        subd    2,s
        lbsr    cirow
        puls    x,u,pc
cirow   std     GY                      ; (X at 2,s past the return)
        ldd     V46
        subd    2,s
        std     GX
        ldd     V46
        addd    2,s
        std     GX2
        tst     V4E
        lbne    HSPAN
        lbsr    PLOTC                   ; just the two ends
        ldd     GX2
        std     GX
        lbra    PLOTC

; --- PAINT x,y [,c]: the area of the point's colour, filled -------------------------
; A row at a time: each run is painted, and the start of each run found
; above and below it goes on the stack as a seed.  V4C: the old colour as
; a whole byte; V4A, V4B: in a run above, below.
PAINT   lbsr    GETXY
        lbsr    OPTCOL
        lbsr    PIXEL
        lbcs    pt9                     ; off the screen
        cmpb    WCOLOR
        lbeq    pt9                     ; already that colour
        lda     WCOLOR                  ; the old colour's pattern
        pshs    a
        lbsr    SETWC
        lda     ALLCOL
        sta     V4C
        puls    b
        lbsr    SETWC
        ldd     #$FFFF                  ; the end of the seeds
        pshs    d
        ldd     GY
        pshs    d
        ldd     GX
        pshs    d
pf1     puls    d                       ; the next seed: x
        cmpd    #$FFFF
        lbeq    pt9
        std     GX
        puls    d
        std     GY
        lbsr    pfill
        lbeq    pf1                     ; done already
pf2     ldd     GX                      ; back to the start of the run
        lbeq    pf3
        subd    #1
        std     GX
        lbsr    pfill
        lbne    pf2
        lbsr    INCGX
pf3     clr     V4A
        clr     V4B
pf4     lbsr    PLOTC
        ldd     GY                      ; above
        subd    #1
        ldx     #V4A
        lbsr    pchk
        lbne    pf5
        ldd     GY
        subd    #1
        pshs    d
        ldd     GX
        pshs    d
pf5     ldd     GY                      ; below
        addd    #1
        ldx     #V4B
        lbsr    pchk
        lbne    pf6
        ldd     GY
        addd    #1
        pshs    d
        ldd     GX
        pshs    d
pf6     lbsr    STKCHK
        ldd     GX                      ; on along the run
        cmpd    GW
        lbhs    pf1
        addd    #1
        std     GX
        lbsr    pfill
        lbne    pf4
        lbra    pf1
pt9     rts
; pchk: Z set if row D at GX starts a run to seed (the flag at X: in one)
pchk    pshs    x
        ldx     GY
        pshs    x
        std     GY
        lbsr    pfill
        tfr     cc,a                    ; (the answer, past the restoring)
        puls    x
        stx     GY
        puls    x
        tfr     a,cc
        lbeq    pk8
        tst     ,x
        lbne    pk9
        com     ,x
        orcc    #4                      ; Z set: seed it
        rts
pk8     clr     ,x
        lda     #1                      ; (Z clear)
pk9     rts
; pfill: Z clear if GX, GY is on the screen in the old colour
pfill   lbsr    INSCR
        lbcs    pfl8
        lbsr    PIXADR
        pshs    a
        anda    ,x
        pshs    a
        lda     1,s
        anda    V4C
        cmpa    ,s+
        leas    1,s
        lbne    pfl8
        lda     #1
        rts
pfl8    clra
        rts

; --- sprites ------------------------------------------------------------------------
; A sprite lives in a numeric array: its width and height in pixels, then
; its rows, packed as the screen packs them and starting at a byte.
;   GET array,x,y,w,h      the screen's pixels into it
;   BLIT array,x,y [,mode] it, to the pixel: 0 copy, 1 OR (colour 0 shows
;                          through), 2 XOR (twice puts things back), 3 AND
; ARRAY: an array named at CHARAD: U its elements, D their bytes
; An array out in extended memory is copied to the free memory after the
; arrays, FARFLG set, so GET can put it back (ggt9).
ARRAY   lbsr    GETNAM
        lbsr    ARYFND
        lbcs    FCERR                   ; no such array
        clr     FARFLG
        ldb     ,y+                     ; past the sizes: the elements
        aslb                            ; (and the extended bit)
        leau    b,y
        tst     -1,y
        bmi     aryx
        ldd     ,x                      ; the whole less the header
        pshs    x
        addd    ,s++
        pshs    u
        subd    ,s++
        rts
aryx    ldd     ,u                      ; where it is, and how long
        std     FARADR
        lda     2,u
        sta     FARADR+2
        ldd     3,u
        std     FARLEN
        addd    ARYEND
        lbcs    OMERR
        lbsr    ROOM
        com     FARFLG
        lbsr    XSET
        ldx     ARYEND
        ldy     FARLEN
        lbsr    XRD
        ldu     ARYEND
        ldd     FARLEN
        rts
; ARYAT: ARRAY for the name at X, CHARAD kept.  GET and BLIT find their
; array after the other arguments: one of those could make a variable,
; and that moves the arrays.
ARYAT   ldd     CHARAD
        pshs    d
        stx     CHARAD
        bsr     ARRAY
        puls    x
        stx     CHARAD
        rts
; SPRBYT: bytes a row for B pixels: B; V43 the last byte's mask
SPRBYT  lda     PMODEV
        lsra
        lda     #0
        lbcc    spb1
        aslb                            ; four colours: two bits a pixel
        rola
spb1    pshs    d
        andb    #7
        lda     #$FF                    ; the bits the last byte uses
        tstb
        lbeq    spb3
        negb
        addb    #8
spb2    lsla
        decb
        lbne    spb2
spb3    sta     V43
        puls    d
        addd    #7
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        rts
; PPB: pixels a byte less one, in B
PPB     ldb     PMODEV
        lsrb
        ldb     #7
        lbcc    ppb9
        ldb     #3
ppb9    rts

; GET array,x,y,w,h: pixel by pixel.  V4A the width, V4B rows left, V48
; pixels left in the row, V49 room left in the byte, V4C the byte.
GET     ldx     CHARAD                  ; the array's name, for later
        pshs    x
        lbsr    GETNAM
        lbsr    COMI
        std     GX
        lbsr    COMI
        std     GY
        lbsr    GETXY2                  ; w, h
        puls    x
        lbsr    ARYAT                   ; (nothing more is evaluated)
        pshs    d                       ; the bytes there are
        ldb     GX2+1
        lbsr    SPRBYT
        lda     GY2+1
        mul
        addd    #2
        cmpd    ,s++
        lbhi    BSERR                   ; too small for it
        lda     GX2+1
        ldb     GY2+1
        std     ,u++
        sta     V4A
        stb     V4B
        tsta
        lbeq    ggt9
        tstb
        lbeq    ggt9
        ldd     GX
        std     GX2                     ; the left edge
ggt1     ldd     GX2
        std     GX
        lda     V4A
        sta     V48
        lbsr    gtnew
ggt2     lbsr    PIXEL
        lbcc    ggt3
        clrb                            ; off the screen: 0
ggt3     lbsr    gtsh
        orb     V4C
        stb     V4C
        lbsr    INCGX
        dec     V49
        lbne    ggt4
        ldb     V4C
        stb     ,u+
        lbsr    gtnew
ggt4     dec     V48
        lbne    ggt2
        lbsr    PPB                     ; a part byte left over
        incb
        cmpb    V49
        lbeq    ggt6
ggt5     lbsr    gtsh
        dec     V49
        lbne    ggt5
        ldb     V4C
        stb     ,u+
ggt6     ldd     GY
        addd    #1
        std     GY
        dec     V4B
        lbne    ggt1
ggt9    tst     FARFLG                  ; out in extended memory: put it back
        beq     ggt9a
        lbsr    XSET
        ldx     ARYEND
        ldy     FARLEN
        lbra    XWR
ggt9a   rts
gtnew   lbsr    PPB                     ; a new byte
        incb
        stb     V49
        clr     V4C
        rts
gtsh    lda     PMODEV                  ; the byte on a pixel
        lsra
        lbcc    gts1
        lsl     V4C
gts1    lsl     V4C
        rts

; BLIT array,x,y [,mode]: each row shifted to the pixel as it goes, with a
; mask of the sprite's own bits so copying leaves the rest of the screen
; alone.  V40, V41: the bits carried into the next byte (data, mask)  V42
; the shift  V43 the last byte's mask  V44 the byte  V45 bytes a row  V46
; the first byte across (signed)  V48 the row's start  V4A V4B w, h
; V4E the mode
BLIT    ldx     CHARAD
        pshs    x
        lbsr    GETNAM
        lbsr    COMI
        std     GX
        lbsr    COMI
        std     GY
        clrb
        lbsr    OPTARG
        stb     V4E
        puls    x
        lbsr    ARYAT
        ldd     ,u++
        std     V4A
        tsta
        lbeq    bl9
        tstb
        lbeq    bl9
        tfr     a,b
        lbsr    SPRBYT
        stb     V45
        ldb     GX+1                    ; the shift and the first byte
        lda     PMODEV
        lsra
        lbcs    bl1
        andb    #7
        stb     V42
        ldd     GX
        asra
        rorb
        lbra    bl1a
bl1     andb    #3
        aslb
        stb     V42
        ldd     GX
bl1a    asra
        rorb
        asra
        rorb
        std     V46
bl3     ldd     GY                      ; a row, if it is on the screen
        cmpd    GH
        lbhi    bl8
        ldb     GY+1
        lda     HORBYT
        mul
        addd    BEGGRP
        std     V48
        clr     V40
        clr     V41
        clr     V44
bl4     ldb     V44                     ; this byte's data and mask
        cmpb    V45
        lbhs    bl5
        lda     b,u
        incb
        cmpb    V45
        lbne    bl4a
        ldb     V43
        lbra    bl6
bl4a    ldb     #$FF
        lbra    bl6
bl5     clra                            ; the spill past the end
        clrb
bl6     pshs    b
        lbsr    SHR8                    ; data: shifted, and the carry in
        ora     V40
        stb     V40
        puls    b
        pshs    a
        tfr     b,a
        lbsr    SHR8                    ; mask
        ora     V41
        stb     V41
        pshs    a                       ; 0 mask 1 data
        ldd     V46                     ; on the screen across?
        addb    V44
        adca    #0
        lbne    bl7                     ; (off the left or past 255)
        cmpb    HORBYT
        lbhs    bl7
        ldx     V48
        abx
        lda     ,x
        ldb     V4E
        lbeq    bm0
        decb
        lbeq    bm1
        decb
        lbeq    bm2
        ldb     ,s                      ; 3 AND: within the mask
        comb
        orb     1,s
        pshs    b
        anda    ,s+
        lbra    bmx
bm0     ldb     ,s                      ; 0 copy
        comb
        pshs    b
        anda    ,s+
        ora     1,s
        lbra    bmx
bm1     ora     1,s                     ; 1 OR
        lbra    bmx
bm2     eora    1,s                     ; 2 XOR
bmx     sta     ,x
bl7     leas    2,s
        inc     V44
        lda     V44
        cmpa    V45
        lbls    bl4                     ; (one more than the row: the spill)
bl8     ldb     V45                     ; the next row
        abx                             ; (X is only scratch here)
        leau    b,u
        ldd     GY
        addd    #1
        std     GY
        dec     V4B
        lbne    bl3
bl9     rts
; SHR8: A shifted right V42 bits: A, and the bits shifted out at the top of B
SHR8    clrb
        pshs    a
        lda     V42
        pshs    a
        lda     1,s
sh1     tst     ,s
        lbeq    sh9
        lsra
        rorb
        dec     ,s
        lbra    sh1
sh9     leas    2,s
        rts
