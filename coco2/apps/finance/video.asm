; ===========================================================================
; video.asm -- the PMODE 4 screen (256x192) as 51 columns by 24 rows of 5x8
; characters, and the drawing the charts need.
;
; A character cell is 5 dots across and 8 lines down: column c of row r
; starts at dot 5c of the row's 256 bytes (SCREEN + r*256), so a cell can
; straddle two bytes.  The font (font.asm, from build.py) has each glyph's
; 4 dots and the gap after them in bits 7-3 of its 8 bytes.  SHADOW keeps
; the characters, so a test can read the screen as text.
; ===========================================================================

 ifndef COCO3
; vinit: PMODE 4 from SCREEN ($0E00 = 7 x 512), black and buff, cleared
vinit   jsr     cls
        sta     $FFC0           ; SAM V0=0 V1=1 V2=1: 6K graphics
        sta     $FFC3
        sta     $FFC5
        sta     $FFC7           ; display offset 7: F0 F1 F2 set
        sta     $FFC9
        sta     $FFCB
        sta     $FFCC           ;   F3-F6 clear
        sta     $FFCE
        sta     $FFD0
        sta     $FFD2
setvdg  lda     PIA1B           ; PMODE 4 (A/G GM2 GM1), two colours: green on
        anda    #$07            ;   black.  Always colour set 0 (CSS clear):
        ora     #$F0            ;   the buff set is the one a colour monitor
        sta     PIA1B           ;   (and the Nano's ARTIFACT COLOR) shows as
                                ;   orange and blue, which thin text cannot take
        rts

; cls: the whole screen black, the shadow blank, the cursor home
cls     pshs    d,x
        ldx     #SCREEN
        ldd     #0
cls1    std     ,x++
        std     ,x++
        cmpx    #SCREEN+6144
        blo     cls1
        ldx     #SHADOW
        ldd     #$2020
cls2    std     ,x++
        cmpx    #SHADOW+COLS*ROWS
        blo     cls2
        clr     currow
        clr     curcol
        clr     inv
        puls    d,x,pc

 endc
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

 ifndef COCO3
; clrrow: row A blank (the cursor to its start)
clrrow  pshs    d,x,y
        sta     currow
        clr     curcol
        adda    #SCREEN/256     ; the row's 256 bytes
        clrb
        tfr     d,x
        ldy     #0
        ldb     #64
clr1    sty     ,x++
        sty     ,x++
        decb
        bne     clr1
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

 endc
; at: the cursor to row A, column B
at      sta     currow
        stb     curcol
        rts

; putc: character A at the cursor (inverted if inv is set); the cursor
; steps right.  Off the right edge nothing is drawn.  All registers kept.
; With pxmode set it is putcx instead: the text goes at dot pcx.
putc    tst     pxmode
        bne     putcx
        pshs    d,x,y
        ldb     curcol
        cmpb    #COLS
        bhs     pc9
        ldb     currow
        cmpb    #ROWS
        bhs     pc9
        cmpa    #32
        blo     pc0
        cmpa    #127
        bls     pc1
pc0     lda     #'?'
pc1     pshs    a               ; the shadow
        lda     currow
        ldb     #COLS
        mul
        addb    curcol
        adca    #0
        addd    #SHADOW
        tfr     d,x
        lda     ,s
        sta     ,x
        puls    a
        pshs    a
        lda     curcol          ; the cell's first dot: 5 x the column
        ldb     #5
        mul
        stb     pctmp
        puls    a
        bsr     pcglyph
        lda     curcol          ; the last column: the screen's last dot
        cmpa    #COLS-1         ;   (5 x 51 is 255) goes with it
        bne     pc9
        bsr     pcedge
pc9     inc     curcol
        jsr     kpoll           ; (keys typed while drawing are kept)
        puls    d,x,y,pc

; putcx: character A with its first dot at pcx on row currow (a label
; placed between columns); pcx steps on 5.  In the shadow at the nearest
; column.  All registers kept.
putcx   pshs    d,x,y
        pshs    a
        lda     pcx
        adda    #2
        jsr     div5
        cmpa    #COLS
        bhs     pcx1
        tfr     a,b
        lda     currow
        cmpa    #ROWS
        bhs     pcx2
        pshs    b
        ldb     #COLS
        mul
        addb    ,s+
        adca    #0
        addd    #SHADOW
        tfr     d,x
        lda     ,s
        sta     ,x
pcx1    lda     pcx
        sta     pctmp
        puls    a
        bsr     pcglyph
        bra     pcx3
pcx2    puls    a
pcx3    lda     pcx
        adda    #5
        sta     pcx
        puls    d,x,y,pc

 ifndef COCO3
; pcedge: dot 255 of row currow's 8 lines lit if inv is set, else dark
pcedge  lda     currow
        adda    #SCREEN/256
        ldb     #31
        tfr     d,x
        ldb     #8
pe1     lda     ,x
        anda    #$FE
        tst     inv
        beq     pe2
        ora     #1
pe2     sta     ,x
        leax    32,x
        decb
        bne     pe1
        rts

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
        ldb     pctmp
        lsrb                    ; the dot's byte in the row
        lsrb
        lsrb
        lda     currow
        adda    #SCREEN/256
        tfr     d,x
        ldb     pctmp           ; and the dot in that byte: 0-7
        andb    #7
        pshs    x
        ldx     #pcshift
        abx
        abx
        abx
        lda     ,x              ; the multiplier that shifts it there
        sta     pcmul
        ldd     1,x             ; the masks that keep the neighbours
        std     pcmask
        puls    x
        clr     pcinv
        tst     inv
        beq     pc2
        lda     #$F8
        sta     pcinv
pc2     lda     #8
        sta     pccnt
pc3     lda     ,y+
        eora    pcinv
        ldb     pcmul
        beq     pc4             ; (in the byte's top dot: no shift)
        mul
        bra     pc5
pc4     clrb
pc5     std     pcbits
        lda     ,x
        anda    pcmask
        ora     pcbits
        sta     ,x
        lda     1,x
        anda    pcmask+1
        ora     pcbits+1
        sta     1,x
        leax    32,x
        dec     pccnt
        bne     pc3
        rts

 endc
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

 ifndef COCO3
; by the dot (0-7) a cell starts at in its byte: the multiplier (2^(8-n),
; 0 for none) and the masks of what is kept of that byte and the next
pcshift fcb     0,$07,$FF
        fcb     128,$83,$FF
        fcb     64,$C1,$FF
        fcb     32,$E0,$FF
        fcb     16,$F0,$7F
        fcb     8,$F8,$3F
        fcb     4,$FC,$1F
        fcb     2,$FE,$0F

 endc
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
sp1_v     jsr     putc
        decb
        bne     sp1_v
sp9_v     puls    d,pc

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

 ifndef COCO3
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
        lda     ivn
        ldb     #5
        mul
        addb    ivc
        adca    #0
        subd    #1              ; the last
        tsta
        bne     iv1
        lda     curcol
        adda    ivn
        cmpa    #COLS
        blo     iv2
iv1     ldb     #255
iv2     stb     ivm
        lda     ivc
        anda    #7
        ldx     #lmasks
        lda     a,x
        sta     ivlm
        lda     ivm
        anda    #7
        ldx     #rmasks
        lda     a,x
        sta     ivrm
        lda     ivc
        lsra
        lsra
        lsra
        sta     ivb             ; the first byte
        lda     ivm
        lsra
        lsra
        lsra
        suba    ivb
        sta     ivn             ; the bytes after it
        bne     iv3
        lda     ivlm
        anda    ivrm
        sta     ivlm
iv3     lda     ,s              ; the row's page
        adda    #SCREEN/256
        ldb     ivb
        tfr     d,x
        lda     #8
        sta     ivc
iv4     tfr     x,y
        lda     ,y
        eora    ivlm
        sta     ,y+
        ldb     ivn
        beq     iv7
        decb
        beq     iv6
iv5     com     ,y+
        decb
        bne     iv5
iv6     lda     ,y
        eora    ivrm
        sta     ,y
iv7     leax    32,x
        dec     ivc
        bne     iv4
iv9     puls    d,x,y,pc

 endc
; invrow: the whole of row A inverted
invrow  pshs    b
        clr     curcol
        ldb     #COLS
        jsr     invcells
        puls    b,pc

; bar: row A as an inverted bar holding the string at X from column 1
bar     pshs    d,x
        jsr     clrrow
        ldb     #1
        stb     curcol
        jsr     puts
        lda     ,s
        jsr     invrow
        puls    d,x,pc

; ---------------------------------------------------------------------------
; graphics: x 0-255, y 0-191

 ifndef COCO3
; pset: the dot at (A, B) on.  pclr: off.  Registers kept.
pset    pshs    d,x
        bsr     dotad
        ora     ,x
        sta     ,x
        puls    d,x,pc
pclr    pshs    d,x
        bsr     dotad
        coma
        anda    ,x
        sta     ,x
        puls    d,x,pc
; dotad: X the byte of (A, B), A its bit
dotad   pshs    a
        lda     #32
        mul
        addd    #SCREEN
        tfr     d,x
        lda     ,s
        lsra
        lsra
        lsra
        leax    a,x
        puls    a
        anda    #7
        ldb     #$80
da1     tsta
        beq     da2
        lsrb
        deca
        bra     da1
da2     tfr     b,a
        rts

; fill: the box gx,gy gw wide gh high, each line of it taken from the
; pattern at gpat (8 bytes, by line mod 8), written (old & ~mask) | (p & mask)
fill    pshs    d,x,y,u
        lda     gw
        beq     fl9
        ldb     gh
        beq     fl9
        lda     gx
        adda    gw
        deca
        sta     fx2             ; the last column
        lda     gx
        anda    #7
        ldx     #lmasks
        lda     a,x
        sta     flm
        lda     fx2
        anda    #7
        ldx     #rmasks
        lda     a,x
        sta     frm
        lda     gx
        lsra
        lsra
        lsra
        sta     flb
        lda     fx2
        lsra
        lsra
        lsra
        suba    flb
        sta     fnb             ; bytes after the first
        bne     fl1
        lda     flm
        anda    frm
        sta     flm
fl1     lda     gy
        sta     fy
        lda     gh
        sta     fh
fl2     lda     fy              ; a line
        cmpa    #192
        bhs     fl9
        ldb     #32
        mul
        addd    #SCREEN
        addb    flb
        adca    #0
        tfr     d,x
        lda     fy
        anda    #7
        ldu     gpat
        lda     a,u
        sta     fp
        ldb     flm             ; the first byte
        bsr     flput
        ldb     fnb
        beq     fl5
        decb
        beq     fl4
fl3     lda     fp              ; the whole ones
        sta     ,x+
        decb
        bne     fl3
fl4     ldb     frm             ; the last
        bsr     flput
fl5     jsr     kpoll
        inc     fy
        dec     fh
        bne     fl2
fl9     puls    d,x,y,u,pc
; flput: byte X+ gets fp under mask B
flput   pshs    b
        comb
        andb    ,x
        stb     fltmp
        lda     fp
        anda    ,s+
        ora     fltmp
        sta     ,x+
        rts

lmasks  fcb     $FF,$7F,$3F,$1F,$0F,$07,$03,$01
rmasks  fcb     $80,$C0,$E0,$F0,$F8,$FC,$FE,$FF

 endc
; the patterns
P_SOLID fcb     $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF
P_CLEAR fcb     0,0,0,0,0,0,0,0
P_HATCH fcb     $88,$44,$22,$11,$88,$44,$22,$11
P_HALF  fcb     $AA,$55,$AA,$55,$AA,$55,$AA,$55
P_DOTS  fcb     $AA,$00,$AA,$00,$AA,$00,$AA,$00
P_GRID  fcb     $88,$00,$22,$00,$88,$00,$22,$00

; box: (A,B) w gw h gh with pattern X.  A few short ways in:
box     sta     gx
        stb     gy
        stx     gpat
        jmp     fill
; hline: from x A to x gw-1 past it, at y B (solid)
hline   pshs    x
        ldx     #P_SOLID
        sta     gx
        stb     gy
        lda     #1
        sta     gh
        stx     gpat
        jsr     fill
        puls    x,pc
; vline: at x A from y B, gh long (solid)
vline   pshs    x
        sta     gx
        stb     gy
        lda     #1
        sta     gw
        ldx     #P_SOLID
        stx     gpat
        jsr     fill
        puls    x,pc
; dotline: dotted across, x A, gw wide, y B
dotline pshs    x
        sta     gx
        stb     gy
        lda     #1
        sta     gh
        ldx     #P_DLINE
        stx     gpat
        jsr     fill
        puls    x,pc
P_DLINE fcb     $88,$88,$88,$88,$88,$88,$88,$88
; frame: the outline of the box gx,gy,gw,gh
frame   pshs    d,x
        ldd     gx              ; (gx, gy)
        std     frx
        ldd     gw              ; (gw, gh)
        std     frw
        ldx     #P_SOLID
        stx     gpat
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
        puls    d,x,pc

 ifndef COCO3
; vxor: the dots from (A, B) down, gh of them, turned over
vxor    pshs    d,x
        sta     vx_x
        stb     vx_y
vx1     lda     vx_x
        ldb     vx_y
        jsr     dotad
        eora    ,x
        sta     ,x
        inc     vx_y
        dec     gh
        bne     vx1
        puls    d,x,pc

 endc
; line: from (lx1,ly1) to (lx2,ly2), every dot set (Bresenham)
line    pshs    d,x,y,u
        lda     lx2
        suba    lx1
        bcc     ln1
        nega
        ldb     #-1
        bra     ln2
ln1     ldb     #1
ln2     sta     l_dx
        stb     l_sx
        lda     ly2
        suba    ly1
        bcc     ln3
        nega
        ldb     #-1
        bra     ln4
ln3     ldb     #1
ln4     sta     l_dy
        stb     l_sy
        ; err = dx - dy (16-bit, signed)
        clra
        ldb     l_dx
        pshs    d
        ldb     l_dy
        std     ltmp
        puls    d
        subd    ltmp
        std     lerr
lnl     lda     lx1
        ldb     ly1
        jsr     pset
        cmpa    lx2
        bne     ln5
        cmpb    ly2
        beq     ln9
ln5     ldd     lerr            ; e2 = 2*err
        aslb
        rola
        std     le2
        clra                    ; if e2 > -dy: err -= dy, x += sx
        ldb     l_dy
        coma
        comb
        addd    #1
        cmpd    le2
        bge     ln6
        clra
        ldb     l_dy
        std     ltmp
        ldd     lerr
        subd    ltmp
        std     lerr
        lda     lx1
        adda    l_sx
        sta     lx1
ln6     clra                    ; if e2 < dx: err += dx, y += sy
        ldb     l_dx
        cmpd    le2
        ble     lnl
        addd    lerr
        std     lerr
        lda     ly1
        adda    l_sy
        sta     ly1
        bra     lnl
ln9     puls    d,x,y,u,pc

 ifdef COCO3
        include "video3.asm"
 endc
