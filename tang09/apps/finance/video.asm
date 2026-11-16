; ===========================================================================
; video.asm -- the screen: the program's 51 x 24 grid and its 256 x 192
; drawing grid, shown across the Tang09's 1280 x 720.
;
; Text goes into TangOS's text layer in 80-column mode (16 x 16 cells): the
; 51 columns in the middle (TXOFF on), each row of the grid on a row of
; the screen -- the title on the first, the key bar on the last, and the 22
; between them every other row, so the page fills the screen.  Each cell
; has its colours (an attribute: background x 16 + foreground).  A
; background of 0 is see-through, so behind the text is the bitmap:
; 640 x 360 dots of 256 colours, where the charts are drawn as rectangles
; filled by the blitter.  A dot of the old grid is 1.6 bitmap dots across
; and 2 down (1 on the title, status and key rows), so a chart lines up
; with the text around it just as it did.
;
; The CoCo's fill patterns name colours here: P_SOLID income green,
; P_HALF spending red, P_DOTS / P_GRID / P_DLINE the dim grid; lines and
; frames are the axis grey.  gcol, if not 0, is the colour instead.
; ===========================================================================

; colours: text palette entries (vinit sets them), the bitmap uses them too
C_BG    equ     0               ; the background (see-through in text)
C_BAR   equ     1               ; title and key bars
C_SEL   equ     2               ; a highlight
C_INC   equ     5               ; income
C_SPD   equ     4               ; spending
C_WARN  equ     6               ; amber: keys, over budget marks
C_TEXT  equ     7
C_AXIS  equ     8
C_GRID  equ     9
C_HEAD  equ     11              ; headings
C_WHITE equ     15
A_NORM  equ     C_TEXT          ; attributes: bg*16 + fg
A_INV   equ     C_BAR*16+C_WHITE
A_KEY   equ     C_WARN*16+C_BG
A_INC   equ     C_INC
A_SPD   equ     C_SPD
A_HEAD  equ     C_HEAD

; vinit: the screen set up and cleared
vinit   lda     #VM_TEXT+VM_BITMAP+VM_8BPP+VM_640
        sta     VID_MODE
        lda     #VC_WIDE+VC_TRANSP+VC_AUTOATTR
        sta     VID_CTRL
        ldd     #FBADDR/65536*256
        std     VID_BASE
        clr     VID_BASE+2
        ldd     #FBW
        std     VID_STRIDE
        clr     VID_TXTPAL
        clr     VID_SCROLL
        clr     VID_CURCTL      ; (the program draws its own cursor)
        clr     VID_BACKDROP
        ldd     #VR_PALETTE     ; colours 0-15
        std     VID_ADDR
        ldx     #vpal
vi1     lda     ,x+
        sta     VID_DATA
        lda     ,x+
        sta     VID_DATA
        lda     ,x+
        sta     VID_DATA
        sta     VID_DATA
        cmpx    #vpal+48
        blo     vi1
        lda     #A_NORM
        sta     tattr
        jmp     cls
vpal    fcb     $0E,$18,$2C     ; 0  the background: deep navy
        fcb     $1F,$5F,$86     ; 1  bars: steel blue
        fcb     $2E,$5F,$B8     ; 2  highlight: blue
        fcb     $5C,$7C,$9C     ; 3
        fcb     $F0,$6A,$55     ; 4  spending: coral red
        fcb     $5C,$D0,$8A     ; 5  income: green
        fcb     $F2,$C1,$4E     ; 6  amber
        fcb     $D8,$DE,$E9     ; 7  text
        fcb     $8A,$96,$AC     ; 8  axes
        fcb     $33,$40,$5C     ; 9  grid lines
        fcb     $9A,$D8,$FF     ; 10 light blue
        fcb     $7F,$E0,$F0     ; 11 headings: cyan
        fcb     $FF,$90,$80     ; 12 light red
        fcb     $C0,$A0,$FF     ; 13 violet
        fcb     $FF,$E8,$90     ; 14 light yellow
        fcb     $FF,$FF,$FF     ; 15 white

; the grid's rows on the screen's
prow    fcb     0,1,3,5,7,9,11,13,15,17,19,21,23,25,27,29,31,33,35,37,39,41,43,44

; vrc: VID_ADDR = the text cell at screen row A, column B.  Registers kept.
vrc     pshs    d
        ldb     #160
        mul
        addb    1,s
        adca    #0
        std     VID_ADDR
        puls    d,pc
; vra: the same for its attribute
vra     pshs    d
        ldb     #160
        mul
        addb    1,s
        adca    #0
        adda    #$20
        std     VID_ADDR
        puls    d,pc

; cls: the whole screen cleared, the cursor home
cls     pshs    d,x
        lda     #A_NORM
        sta     VID_ATTR
        ldd     #0
        std     VID_ADDR
        ldx     #45*160
        lda     #32
cls1    sta     VID_DATA
        leax    -1,x
        bne     cls1
        ldd     #0              ; the bitmap
        std     bf_x
        std     bf_y
        ldd     #FBW
        std     bf_w
        ldd     #FBH
        std     bf_h
        clra
        jsr     blitfill
        clr     currow
        clr     curcol
        clr     inv
        clr     pxmode
        puls    d,x,pc

; clrrows: rows A to B (inclusive) blank
clrrows pshs    d,x,y
        sta     ,-s
        stb     ,-s             ; 0,s last  1,s row
crs1    lda     1,s
        cmpa    ,s
        bhi     crs9
        jsr     clrrow
        inc     1,s
        bra     crs1
crs9    leas    2,s
        puls    d,x,y,pc

; clrrow: row A blank, its text and what is drawn on it (the cursor to its
; start)
clrrow  pshs    d,x,y
        sta     currow
        clr     curcol
        cmpa    #ROWS
        bhs     clr9
        ldx     #prow
        lda     a,x
        bsr     clrtrow
        lda     currow          ; the row between (rows 1-21)
        beq     clr2
        cmpa    #ROWS-3
        bhi     clr2
        lda     a,x
        inca
        bsr     clrtrow
clr2    ldb     currow          ; and its dots
        lda     #8
        mul
        tfr     b,a
        ldb     #8
        clr     bf_x
        clr     bf_x+1
        jsr     ymaps2          ; bf_y, bf_h
        ldd     #FBW
        std     bf_w
        clra
        jsr     blitfill
clr9    puls    d,x,y,pc
; clrtrow: screen text row A blank
clrtrow pshs    d
        clrb
        jsr     vrc
        lda     #A_NORM
        sta     VID_ATTR
        lda     #32
        ldb     #80
ctr1    sta     VID_DATA
        decb
        bne     ctr1
        puls    d,pc

; at: the cursor to row A, column B
at      sta     currow
        stb     curcol
        rts

; putc: character A at the cursor in tattr's colours (the bar's if inv is
; set); the cursor steps right.  Off the right edge nothing is drawn.  All
; registers kept.  With pxmode set the text goes at dot pcx instead.
putc    pshs    d,x
        tst     pxmode
        bne     putcx
        ldb     curcol
        tst     fwide           ; (a key bar: the screen's 80 columns)
        bne     pcw
        cmpb    #COLS
        bhs     pc9
        lda     currow
        cmpa    #ROWS
        bhs     pc9
        ldx     #prow
        lda     a,x
        addb    #TXOFF
        jsr     vrc
        lda     ,s
        bsr     pcset
pc9     inc     curcol
        puls    d,x,pc
pcw     cmpb    #80
        bhs     pc9
        lda     currow
        ldx     #prow
        lda     a,x
        jsr     vrc
        lda     ,s
        bsr     pcset
        bra     pc9
; putcx: the character with its first dot at pcx on row currow (a label
; placed between columns, under a chart): drawn into the bitmap, in the
; program's own 4x7 letters (font.asm), each dot 1.6 bitmap dots wide as
; the grid's are; pcx steps on 5
putcx   lda     currow
        cmpa    #ROWS
        bhs     pcx9
        lda     ,s              ; the glyph
        cmpa    #32
        blo     pcx0
        cmpa    #127
        bls     pcx1
pcx0    lda     #'?'
pcx1    suba    #32
        ldb     #8
        mul
        addd    #FONT+1         ; (its first line is the gap above)
        tfr     d,x
        ldb     currow          ; the first line on the bitmap
        lda     #8
        mul
        jsr     ymapd
        addd    #1
        std     bf_y
        ldd     #1
        std     bf_h
        lda     #7
        sta     pxl
pcx2    lda     ,x+
        sta     pxb
        clr     pxd
pcx3    lsl     pxb             ; each dot of the line
        bcc     pcx4
        ldb     pcx
        addb    pxd
        clra
        jsr     xmapd
        std     bf_x
        ldb     pcx
        addb    pxd
        clra
        addd    #1
        jsr     xmapd
        subd    bf_x
        std     bf_w
        lda     tattr
        anda    #$0F
        jsr     blitfill
pcx4    inc     pxd
        lda     pxd
        cmpa    #4
        blo     pcx3
        ldd     bf_y
        addd    #1
        std     bf_y
        dec     pxl
        bne     pcx2
pcx9    lda     pcx
        adda    #5
        sta     pcx
        puls    d,x,pc
; pcset: character A into the cell VID_ADDR points at
pcset   ldb     tattr
        tst     inv
        beq     pcs1
        ldb     #A_INV
pcs1    cmpa    #127            ; the block: a solid one, in income's green
        bne     pcs2
        lda     #$DB
        tst     inv
        bne     pcs3
        ldb     #A_INC
        bra     pcs3
pcs2    cmpa    #$DB            ; a block in the text's colour
        beq     pcs3
        cmpa    #32
        blo     pcs0
        cmpa    #127
        blo     pcs3
pcs0    lda     #'?'
pcs3    stb     VID_ATTR
        sta     VID_DATA
        rts

; colour: the text from here on in attribute A (normal: A_NORM)
colour  sta     tattr
        rts
normal  pshs    a
        lda     #A_NORM
        sta     tattr
        puls    a,pc

; widebar: screen row of grid row A in the bar's colours outside the 51
; columns too (the title and the key bar run the screen's width)
widebar pshs    d,x
        ldx     #prow
        lda     a,x
        sta     ,-s
        clrb
        bsr     wb1
        lda     ,s+
        ldb     #TXOFF+COLS
        bsr     wb1
        puls    d,x,pc
wb1     jsr     vra             ; 14 or 15 cells from column B
        lda     #A_INV
        ldb     #TXOFF+1
wb2     sta     VID_DATA
        decb
        bne     wb2
        rts

; dotx: A the first dot of column A (5 x A).  B kept.
dotx    pshs    b
        ldb     #5
        mul
        tfr     b,a
        puls    b,pc

; div5: A = A / 5 (the column dot A is in).  B kept.
div5    pshs    b
        clrb
d5a     cmpa    #5
        blo     d5b
        suba    #5
        incb
        bra     d5a
d5b     tfr     b,a
        puls    b,pc

; puts: the 0-ended string at X; X left past its end
puts    pshs    a
ps1     lda     ,x+
        beq     ps9
        jsr     putc
        bra     ps1
ps9     puls    a,pc

; putsn: the string at X, exactly B characters: cut short or filled with
; spaces (a 0 ends it early)
putsn   pshs    d,x
        tstb
        beq     psn9
psn1    lda     ,x
        beq     psn2
        leax    1,x
        jsr     putc
        decb
        bne     psn1
        bra     psn9
psn2    lda     #32
psn3    jsr     putc
        decb
        bne     psn3
psn9    puls    d,x,pc

; putsr: the string at X right-justified in B columns
putsr   pshs    d,x
        jsr     strlen
        stb     ,-s
        ldb     2,s
        subb    ,s+
        bls     psr2
        lda     #32
psr1    jsr     putc
        decb
        bne     psr1
psr2    ldx     2,s
        jsr     puts
        puls    d,x,pc

; spaces: B spaces
spaces  pshs    d
        tstb
        beq     sp9_v
        lda     #32
sp1_v   jsr     putc
        decb
        bne     sp1_v
sp9_v   puls    d,pc

; tocol: spaces to column B (none if the cursor is there or past it)
tocol   pshs    b
        subb    curcol
        bls     tcl9
        jsr     spaces
tcl9    puls    b,pc

; strlen: B the length of the string at X (up to 255)
strlen  pshs    x
        clrb
sl1     tst     ,x+
        beq     sl9
        incb
        bne     sl1
sl9     puls    x,pc

; puttext: the string at X, inline after the call: jsr puttext / fcc ... / fcb 0
pstr    puls    x
        jsr     puts
        pshs    x
        rts

; invcells: B cells of row A from column curcol highlighted, or back again
; (a background of 0 becomes the highlight's, and the other way round; the
; letters keep their colour).  A whole row (from column 0 to the last)
; runs on to the screen's edges.
invcells pshs   d,x,y
        tstb
        beq     iv9
        cmpa    #ROWS
        bhs     iv9
        ldx     #prow
        lda     a,x
        sta     ivr
        lda     curcol          ; the first cell
        beq     iv1
        adda    #TXOFF
iv1     sta     ivc
        lda     curcol          ; and the one after the last
        adda    1,s
        cmpa    #COLS
        blo     iv2
        lda     #COLS
        tst     curcol          ; (a whole row: to the screen's edge)
        bne     iv2
        lda     #80-TXOFF
iv2     adda    #TXOFF
        suba    ivc
        bls     iv9
        sta     ivn
iv3     lda     ivr
        ldb     ivc
        jsr     vra
        lda     VID_DATA
        tfr     a,b
        andb    #$F0
        beq     iv4
        anda    #$0F            ; highlighted (or a bar): plain again
        bra     iv5
iv4     ora     #C_SEL*16
iv5     ldb     ivc
        pshs    a
        lda     ivr
        jsr     vra
        puls    a
        sta     VID_DATA
        inc     ivc
        dec     ivn
        bne     iv3
iv9     puls    d,x,y,pc

; invrow: the whole of row A highlighted
invrow  pshs    b
        clr     curcol
        ldb     #COLS
        jsr     invcells
        puls    b,pc

; bar: row A as a bar holding the string at X from column 1
bar     pshs    d,x
        jsr     clrrow
        ldb     #1
        stb     curcol
        lda     #1
        sta     inv
        jsr     puts
        ldb     #COLS
        jsr     tocol
        clr     inv
        lda     ,s
        jsr     widebar
        puls    d,x,pc

; ---------------------------------------------------------------------------
; drawing: x 0-255, y 0-191 on the old grid, as rectangles of the bitmap

; the patterns: each names a colour (patcol)
P_SOLID fcb     C_INC
P_CLEAR fcb     C_BG
P_HATCH fcb     C_SPD
P_HALF  fcb     C_SPD
P_DOTS  fcb     C_GRID
P_GRID  fcb     C_GRID
P_DLINE fcb     C_GRID

        include "build/font.asm"

; fill: the box gx,gy gw wide gh high in the colour of pattern gpat (or
; gcol)
fill    pshs    d,x,y,u
        lda     gw
        beq     fl9
        lda     gh
        beq     fl9
        ldb     gx              ; across
        clra
        jsr     xmapd
        std     bf_x
        ldb     gx
        clra
        addb    gw
        adca    #0
        jsr     xmapd
        subd    bf_x
        std     bf_w
        lda     gy              ; down
        ldb     gh
        jsr     ymaps2
        ldd     bf_h
        beq     fl9
        lda     gcol
        bne     fl1
        lda     [gpat]
        tst     faxis
        beq     fl1
        lda     #C_AXIS
fl1     jsr     blitfill
fl9     puls    d,x,y,u,pc

; xmapd: D = the bitmap dot across for dot D (0-256) of the old grid:
; GXOFF + D x 1.6
xmapd   std     MUL_A
        pshs    d
        ldd     #39322          ; x 0.6 (by 65536)
        std     MUL_B
        puls    d
        addd    MUL_P           ; x + x*0.6
        addd    #GXOFF
        rts

; ymaps2: bf_y and bf_h for B lines of the old grid from line A
ymaps2  pshs    d
        tfr     a,b
        clra
        bsr     ymapd
        std     bf_y
        ldb     ,s
        clra
        addb    1,s
        adca    #0
        leas    2,s
        bsr     ymapd
        subd    bf_y
        std     bf_h
        rts
; ymapd: D = the bitmap line where line D (0-192) of the old grid starts
ymapd   cmpd    #192
        blo     ym1
        ldd     #FBH
        rts
ym1     pshs    x
        pshs    b
        lsrb                    ; the row
        lsrb
        lsrb
        ldx     #prow
        lda     b,x
        ldx     #0
        cmpb    #1              ; rows 1-21 are two screen rows tall
        blo     ym2
        cmpb    #ROWS-3
        bhi     ym2
        leax    1,x
ym2     ldb     #8
        mul
        pshs    d
        lda     2,s             ; the line in the row
        anda    #7
        cmpx    #0
        beq     ym3
        lsla
ym3     tfr     a,b
        clra
        addd    ,s++
        leas    1,s
        puls    x,pc

; blitfill: the rectangle bf_x, bf_y, bf_w, bf_h of the bitmap in colour A
blitfill pshs   d
bfw     lda     BLT_CTRL        ; (the last one done)
        bmi     bfw
        ldd     bf_y            ; FBADDR + y*640 + x
        std     MUL_A
        ldd     #FBW
        std     MUL_B
        ldd     MUL_P+2
        addd    bf_x
        std     BLT_DST+1
        lda     MUL_P+1
        adca    #FBADDR/65536
        sta     BLT_DST
        ldd     bf_w
        std     BLT_W
        ldd     bf_h
        std     BLT_H
        ldd     #FBW
        std     BLT_DSTRIDE
        puls    d
        sta     BLT_FILL
        lda     #BLT_FILLOP
        sta     BLT_CTRL
        rts

; box: (A,B) w gw h gh with pattern X.  A few short ways in:
box     sta     gx
        stb     gy
        stx     gpat
        jmp     fill
; hline: from x A, gw wide, at y B (the axis colour)
hline   pshs    x
        sta     gx
        stb     gy
        lda     #1
        sta     gh
        inc     faxis
        jsr     fill
        clr     faxis
        puls    x,pc
; vline: at x A from y B, gh long (the axis colour)
vline   pshs    x
        sta     gx
        stb     gy
        lda     #1
        sta     gw
        inc     faxis
        jsr     fill
        clr     faxis
        puls    x,pc
; dotline: a grid line across, x A, gw wide, y B
dotline pshs    x
        sta     gx
        stb     gy
        lda     #1
        sta     gh
        ldx     #P_DLINE
        stx     gpat
        jsr     fill
        puls    x,pc
; frame: the outline of the box gx,gy,gw,gh (the axis colour)
frame   pshs    d,x
        inc     faxis
        ldd     gx              ; (gx, gy)
        std     frx
        ldd     gw              ; (gw, gh)
        std     frw
        lda     #1
        sta     gh
        jsr     fill            ; top
        lda     fry
        adda    frh
        deca
        sta     gy
        jsr     fill            ; bottom
        lda     fry
        sta     gy
        lda     #1
        sta     gw
        lda     frh
        sta     gh
        jsr     fill            ; left
        lda     frx
        adda    frw
        deca
        sta     gx
        jsr     fill            ; right
        ldd     frx
        std     gx
        ldd     frw
        std     gw
        clr     faxis
        puls    d,x,pc
