; ===========================================================================
; video3.asm -- the CoCo 3 edition's screen: the GIME's 256x192 in 16
; colours (128 bytes a line, two dots a byte, the left one in bits 7-4),
; in physical blocks PB_SCR to PB_SCR+2 (64 lines, 8 text rows, a block).
;
; Everything is where it is on the Nano's PMODE 4 screen -- 51 columns by
; 24 rows of 5x8 cells, dots 0-255 across and 0-191 down -- so the program
; above this does not know the difference.  What is new is the colour:
;   the text           C_TEXT on C_BG
;   inverted (bars)    every dot's colour turned over (n to 15-n): C_BG to
;                      C_BAR, the text to C_BART
;   fill/pset/line     gcol; a fill with P_HALF (the shaded bars of the
;                      Nano's screen) is solid gcol2 instead, and P_DLINE
;                      (the dotted lines across a chart) is C_GRID
; The program sets gcol, gcol2 and tfg (the text's colour) where it colours
; something (with ifdef COCO3); cls puts them back.
;
; The block a row is in is put in the window (WIN, MMUW) for each thing
; drawn, as xmem3.asm does for the extended memory.
; ===========================================================================

; the palette: RGB (bits 5-0 R1 G1 B1 R0 G0 B0), as a CoCo 3 RGB monitor
; and the Nano show it
C_BG    equ     0
C_TEXT  equ     1
C_IN    equ     2               ; income
C_OUT   equ     3               ; spending
C_CAT0  equ     4               ; 4-11: the categories' colours
C_GRID  equ     12
C_HEAD  equ     13
C_BART  equ     14              ; (15-C_TEXT)
C_BAR   equ     15              ; (15-C_BG)
palrgb  fcb     $00             ; 0  black
        fcb     $3F             ; 1  white
        fcb     $12             ; 2  green
        fcb     $26             ; 3  orange
        fcb     $1B             ; 4  cyan
        fcb     $36             ; 5  yellow
        fcb     $2D             ; 6  magenta
        fcb     $0F             ; 7  light blue
        fcb     $2E             ; 8  pink
        fcb     $32             ; 9  lime
        fcb     $18             ; 10 teal
        fcb     $29             ; 11 violet
        fcb     $07             ; 12 grey
        fcb     $36             ; 13 yellow (headings)
        fcb     $3F             ; 14 white (on a bar)
        fcb     $0A             ; 15 blue (a bar)

; vinit: the GIME's 256x192x16 from PB_SCR, the palette, cleared
vinit   pshs    d,x,u
        ldx     #palrgb
        ldu     #PALET
vi1     lda     ,x+
        sta     ,u+
        cmpu    #PALET+16
        blo     vi1
        lda     #$4C            ; INIT0: the GIME's own modes, the MMU on,
        sta     INIT0           ;   $FE00 page fixed, no GIME interrupts
        lda     #$80            ; graphics, a line each
        sta     VMODE
        lda     #$1A            ; 192 lines, 128 bytes, 16 colours
        sta     VRES
        clr     VBORD           ; (black)
        clr     VSCRL
        ldd     #PB_SCR*$400    ; (block * 8192 / 8)
        std     VOFF
        clr     VHOFF
        lda     #$FF
        sta     gtkey
        jsr     cls
        puls    d,x,u,pc
setvdg  rts

; scrmap: row A's block in the window; X its first byte there.  B kept.
scrmap  pshs    a,b
        lsra
        lsra
        lsra
        adda    #PB_SCR
        sta     MMUW
        lda     ,s
        anda    #7
        lsla
        lsla
        adda    #WIN/256
        clrb
        tfr     d,x
        puls    a,b,pc

; cls: the whole screen black, the shadow blank, the cursor home, the
; colours as they start
cls     pshs    d,x
        lda     #PB_SCR
cls0    sta     MMUW
        pshs    a
        ldx     #WIN
        ldd     #0
cls1    std     ,x++
        std     ,x++
        std     ,x++
        std     ,x++
        cmpx    #WINEND
        blo     cls1
        puls    a
        inca
        cmpa    #PB_SCR+3
        blo     cls0
        ldx     #SHADOW
        ldd     #$2020
cls2    std     ,x++
        cmpx    #SHADOW+COLS*ROWS
        blo     cls2
        clr     currow
        clr     curcol
        clr     inv
        lda     #C_TEXT
        sta     gcol
        sta     tfg
        lda     #C_OUT
        sta     gcol2
        puls    d,x,pc

; clrrow: row A blank (the cursor to its start)
clrrow  pshs    d,x,y
        sta     currow
        clr     curcol
        jsr     scrmap
        leay    1024,x
        ldd     #0
clr1    std     ,x++
        std     ,x++
        std     ,x++
        std     ,x++
        pshs    y
        cmpx    ,s++
        blo     clr1
        lda     currow          ; and its shadow
        ldb     #COLS
        mul
        addd    #SHADOW
        tfr     d,x
        ldb     #COLS
        lda     #32
clr2    sta     ,x+
        decb
        bne     clr2
        puls    d,x,y,pc

; pcedge: dot 255 of row currow's 8 lines: the bar's colour if inv is
; set, else the background
pcedge  lda     currow
        jsr     scrmap
        leax    127,x
        ldb     #8
pe1     lda     ,x
        anda    #$F0
        tst     inv
        beq     pe2
        ora     #15-C_BG
pe2     sta     ,x
        leax    128,x
        decb
        bne     pe1
        rts

; gtsure: gtab made for the colours the text has now: entry v (8 bytes,
; at v*8, v the glyph's 5 dots in bits 4-0) is the line drawn from an even
; dot (bytes 0-1, and 2's top half) and from an odd one (3's bottom half,
; bytes 4-5)
gtsure  pshs    d,x,y
        lda     tfg             ; the colours: the dots, the gaps
        lsla
        lsla
        lsla
        lsla
        ora     #C_BG
        tst     inv
        beq     gts1
        eora    #$FF            ; (inverted: each colour n is 15-n)
gts1    cmpa    gtkey
        beq     gts9
        sta     gtkey
        tfr     a,b             ; the four pairs: gp2[k], k = left right
        anda    #$0F            ;   (1 a dot)
        sta     gtb             ; the gap's colour
        lsrb
        lsrb
        lsrb
        lsrb
        stb     gtf             ; the dot's
        lda     gtb             ; 00
        lsla
        lsla
        lsla
        lsla
        ora     gtb
        sta     gp2
        lda     gtb             ; 01
        lsla
        lsla
        lsla
        lsla
        ora     gtf
        sta     gp2+1
        lda     gtf             ; 10
        lsla
        lsla
        lsla
        lsla
        ora     gtb
        sta     gp2+2
        lda     gtf             ; 11
        lsla
        lsla
        lsla
        lsla
        ora     gtf
        sta     gp2+3
        ldx     #gtab
        ldy     #gp2
        clr     gtv
gts2    ldb     gtv             ; e0 = pair(d0 d1): bits 4-3
        lsrb
        lsrb
        lsrb
        andb    #3
        lda     b,y
        sta     ,x
        ldb     gtv             ; e1 = pair(d2 d3): bits 2-1
        lsrb
        andb    #3
        lda     b,y
        sta     1,x
        ldb     gtv             ; e2 = d4, the top half
        lsrb
        bcc     gts3b
        lda     gtf
        bra     gts3c
gts3b   lda     gtb
gts3c   lsla
        lsla
        lsla
        lsla
        sta     2,x
        lda     gtv             ; o0 = d0, the bottom half
        bita    #$10
        beq     gts4
        lda     gtf
        bra     gts4b
gts4    lda     gtb
gts4b   sta     3,x
        ldb     gtv             ; o1 = pair(d1 d2): bits 3-2
        lsrb
        lsrb
        andb    #3
        lda     b,y
        sta     4,x
        ldb     gtv             ; o2 = pair(d3 d4): bits 1-0
        andb    #3
        lda     b,y
        sta     5,x
        leax    8,x
        inc     gtv
        lda     gtv
        cmpa    #32
        blo     gts2
gts9    puls    d,x,y,pc

; pcglyph: character A (32-127) drawn from dot pctmp of row currow
pcglyph cmpa    #32
        blo     pg0
        cmpa    #127
        bls     pg1
pg0     lda     #'?'
pg1     suba    #32             ; the glyph: 8 bytes
        ldb     #8
        mul
        addd    #FONT
        tfr     d,y
        jsr     gtsure
        lda     currow
        jsr     scrmap
        ldb     pctmp           ; the byte the first dot is in
        lsrb
        abx
        lda     #8
        sta     pccnt
        ldb     pctmp
        lsrb
        bcs     pgo
pge     ldb     ,y+             ; from an even dot: 2 bytes and a half
        andb    #$F8
        lda     #gtab/256
        tfr     d,u
        ldd     ,u
        std     ,x
        lda     2,x
        anda    #$0F
        ora     2,u
        sta     2,x
        leax    128,x
        dec     pccnt
        bne     pge
        rts
pgo     ldb     ,y+             ; from an odd dot: a half and 2 bytes
        andb    #$F8
        lda     #gtab/256
        tfr     d,u
        lda     ,x
        anda    #$F0
        ora     3,u
        sta     ,x
        ldd     4,u
        std     1,x
        leax    128,x
        dec     pccnt
        bne     pgo
        rts

; spans: the dots ivc to ivm of a line as a half byte at the start (ivlm
; set), whole bytes (ivn) and a half at the end (ivrm set), from byte ivb
spans   pshs    d
        clr     ivlm
        clr     ivrm
        lda     ivc
        lsra
        sta     ivb
        lda     ivc
        bita    #1
        beq     spn1
        inc     ivlm            ; an odd start: its bottom half alone
        inca
spn1    pshs    a               ; the dots left: ivm - a + 1 (up to 256)
        ldb     ivm
        clra
        addd    #1
        subb    ,s+
        sbca    #0
        bpl     spn2
        clra                    ; (none)
        clrb
spn2    lsra
        rorb
        stb     ivn
        bcc     spn3
        inc     ivrm
spn3    puls    d,pc

; invcells: invert B cells of row A from column curcol (the highlight bar);
; one that reaches the last column goes on to the screen's right edge
invcells pshs   d,x,y
        tstb
        beq     iv9
        stb     ivn
        lda     curcol
        ldb     #5
        mul
        stb     ivc             ; the first dot
        lda     curcol
        adda    ivn
        cmpa    #COLS
        bhs     iv1
        ldb     #5
        mul
        decb
        bra     iv2
iv1     ldb     #255
iv2     stb     ivm             ; the last
        jsr     spans
        lda     ,s
        jsr     scrmap
        ldb     ivb
        abx
        lda     #8
        sta     ivc
iv4     tfr     x,y
        tst     ivlm
        beq     iv5
        lda     ,y
        eora    #$0F
        sta     ,y+
iv5     ldb     ivn
        beq     iv6
iv5a    com     ,y+
        decb
        bne     iv5a
iv6     tst     ivrm
        beq     iv7
        lda     ,y
        eora    #$F0
        sta     ,y
iv7     leax    128,x
        dec     ivc
        bne     iv4
iv9     puls    d,x,y,pc

; ---------------------------------------------------------------------------
; graphics: x 0-255, y 0-191

; dotad: X the byte of (A, B) (its block in the window), A the half of it
; that is the dot ($F0 or $0F)
dotad   pshs    a
        tfr     b,a
        lsra
        lsra
        lsra
        lsra
        lsra
        lsra
        adda    #PB_SCR
        sta     MMUW
        andb    #63             ; (y mod 64) * 128
        tfr     b,a
        clrb
        lsra
        rorb
        adda    #WIN/256
        tfr     d,x
        ldb     ,s
        lsrb
        abx
        puls    a
        anda    #1
        beq     da1
        lda     #$0F
        rts
da1     lda     #$F0
        rts

; pset: the dot at (A, B) in gcol.  pclr: the background.  Registers kept.
pset    pshs    d,x
        bsr     dotad
        tfr     a,b
        comb
        andb    ,x
        stb     ,x
        ldb     gcol
        stb     gtv
        lslb
        lslb
        lslb
        lslb
        orb     gtv
        pshs    b
        anda    ,s+
        ora     ,x
        sta     ,x
        puls    d,x,pc
pclr    pshs    d,x
        bsr     dotad
        coma
        anda    ,x
        sta     ,x
        puls    d,x,pc

; vxor: the dots from (A, B) down, gh of them, turned over: the text's
; colour on the background, the background on anything else (a mark that
; shows on a bar of any colour)
vxor    pshs    d,x
        sta     vx_x
        stb     vx_y
vx1     lda     vx_x
        ldb     vx_y
        jsr     dotad
        tfr     a,b
        andb    ,x              ; the dot now
        beq     vx2
        coma                    ; something: the background
        anda    ,x
        bra     vx3
vx2     pshs    a               ; the background: the text's colour
        lda     #C_TEXT*$11
        anda    ,s
        sta     ,s
        coma
        anda    ,x
        ora     ,s+
vx3     sta     ,x
        inc     vx_y
        dec     gh
        bne     vx1
        puls    d,x,pc

; fill: the box gx,gy gw wide gh high, each line of it from the pattern
; at gpat (8 bytes, by line mod 8; a dot set is the colour, a dot clear
; the background) -- see the top for the colour
fill    pshs    d,x,y,u
        lda     gw
        lbeq    fl9
        ldb     gh
        lbeq    fl9
        lda     gcol            ; the colour, and the pattern
        ldx     gpat
        cmpx    #P_HALF
        bne     fl0a
        lda     gcol2
        ldx     #P_SOLID
fl0a    cmpx    #P_DLINE
        bne     fl0b
        lda     #C_GRID
fl0b    stx     flpat
        anda    #$0F            ; the four pairs: off off, off on, on off, on
        sta     gp2+1
        lsla
        lsla
        lsla
        lsla
        sta     gp2+2
        ora     gp2+1
        sta     gp2+3
        clr     gp2
        lda     gx              ; the dots
        sta     ivc
        adda    gw
        deca
        sta     ivm
        jsr     spans
        lda     gy
        sta     fy
        lda     gh
        sta     fh
fl2     lda     fy              ; a line
        cmpa    #192
        bhs     fl9
        ldb     fy
        lda     gx
        jsr     dotad           ; (its row in the window: X from gx's byte)
        lda     fy              ; the line's four bytes, by byte mod 4
        anda    #7
        ldu     flpat
        lda     a,u
        sta     fp
        ldy     #gp2
        ldu     #flpv
        ldb     #4
fl3     clra
        lsl     fp
        rola
        lsl     fp
        rola
        lda     a,y
        sta     ,u+
        decb
        bne     fl3
        ldu     #flpv
        lda     ivb             ; the byte's place, mod 4
        anda    #3
        sta     flk
        tst     ivlm
        beq     fl4
        lda     flk             ; the half at the start
        lda     a,u
        anda    #$0F
        pshs    a
        lda     ,x
        anda    #$F0
        ora     ,s+
        sta     ,x+
        lda     flk
        inca
        anda    #3
        sta     flk
fl4     ldb     ivn             ; the whole bytes
        beq     fl6
fl5     lda     flk
        lda     a,u
        sta     ,x+
        lda     flk
        inca
        anda    #3
        sta     flk
        decb
        bne     fl5
fl6     tst     ivrm            ; the half at the end
        beq     fl7
        lda     flk
        lda     a,u
        anda    #$F0
        pshs    a
        lda     ,x
        anda    #$0F
        ora     ,s+
        sta     ,x
fl7     jsr     kpoll
        inc     fy
        dec     fh
        bne     fl2
fl9     puls    d,x,y,u,pc
