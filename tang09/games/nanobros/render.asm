; ===========================================================================
; render.asm -- the back page, from the level drawn in the extended memory
;
; The play area is 16 x 11 pieces, each two bytes by 16 lines.  Piece (m, b)
; shows cell (q + m, b) of the level in position v, where the scroll pscr is
; q * 8 + v pixels.  A piece is drawn when it is not sky now, or was not on
; this page when it was last drawn (so sky goes back over it), or a sprite was
; drawn over it there (PS_S).  When the scroll has not moved since this page
; was drawn, only the sprites' pieces are.  A column whose two ground rows
; are plain ground, beside more of it, has bit 15 set in its masks, and those
; two rows are copied from GPAT, not read through the port.
; ===========================================================================
MASKV   fdb     MASKS,MASKS+384,MASKS+768,MASKS+1152
        fdb     MASKS+1536,MASKS+1920,MASKS+2304,MASKS+2688

render  ldd     <pscr
        andb    #7
        stb     <rv
        aslb
        aslb
        aslb
        aslb
        aslb
        stb     <rv32           ; the position's offset in a cell
        ldd     <pscr
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        stb     <rq
        ldy     <bstate
        clr     <rsame
        tst     PS_OK,y
        beq     rd1
        lda     PS_Q,y
        cmpa    <rq
        bne     rd1
        lda     PS_V,y
        cmpa    <rv
        bne     rd1
        inc     <rsame
rd1     clr     <gfast          ; plain ground all across the bottom two rows?
        tst     <rsame          ;   (columns q .. q+16: the run of plain
        bne     rd1c            ;   ground from q, made with the level)
        ldx     #GRUN
        ldb     <rq
        abx
        lda     ,x
        cmpa    #17
        blo     rd1c
        inc     <gfast
rd1c    lda     <rq
        sta     PS_Q,y
        lda     <rv
        sta     PS_V,y
        lda     #1
        sta     PS_OK,y
        ldb     <rv32           ; the ground beside itself, in this position
        clra
        addd    #GPAT
        std     <rgp
        ldb     <rv             ; the masks for this position, from column q
        aslb
        ldx     #MASKV
        ldx     b,x
        ldb     <rq
        abx
        abx
        stx     <tmp2
        lda     <rq
        sta     <rc
        clr     <rm
        ldd     <bstate
        std     <rps
        ldb     <rq             ; the first column's cells: CELLID + c * 22
        lda     #ROWS*2
        mul
        addd    #CELLID
        std     <rcell
        ldd     <bpage          ; its top piece on the screen, +128
        addd    #512+128
        std     <rscr
        ; a column of pieces
rcol    lda     <rm             ; the sound kept going, every other column
        bita    #1              ;   (and a field sync counted; never a
        bne     rc0             ;   page shown: rdy is 0)
        jsr     mix
rc0     ldx     <tmp2
        ldd     ,x++
        stx     <tmp2
        std     <rmask
        ldy     <rps            ; this column's state on this page
        tst     <rsame
        bne     rc2
        ldd     <rmask
        ora     PS_D,y
        orb     PS_D+1,y
        ora     PS_S,y
        orb     PS_S+1,y
        bra     rc3
rc2     ldd     PS_S,y
rc3     anda    #$07            ; (only rows 0-10 exist)
        std     <rneed
        ldd     <rmask
        std     PS_D,y
        ldd     #0
        std     PS_S,y
        clr     <rgnd
        tst     <gfast          ; the ground rows all across: drawn below,
        bne     rc3b            ;   all at once
        tst     <rmask          ; this column's ground (bit 15 of its mask):
        bpl     rc3a            ;   both its rows from GPAT, if either is
        lda     <rneed          ;   wanted
        bita    #$06
        beq     rc3b
        inc     <rgnd
rc3b    lda     <rneed
        anda    #$F9
        sta     <rneed
rc3a    ldd     <rneed
        bne     rc4
        tst     <rgnd
        beq     rc9             ; nothing in this column
rc4     ldy     <rcell          ; its cells' numbers (Y, through the column)
        ; the rows wanted, lowest first, found by table: rows 0-7, then 8-10
rlo     ldb     <rneed+1
        beq     rhi
        ldu     #LOW2+128
        lda     b,u
        ldu     #CLRLOW+128
        ldb     b,u
        stb     <rneed+1
        bsr     rpiece
        bra     rlo
rhi     ldb     <rneed
        beq     rgd
        ldu     #LOW2+128
        lda     b,u
        adda    #16
        ldu     #CLRLOW+128
        ldb     b,u
        stb     <rneed
        bsr     rpiece
        bra     rhi
rgd     tst     <rgnd
        beq     rc9
        jsr     gcol

rc9     ldx     <rps            ; the next column: its state, its cells,
        leax    2,x             ;   its place on the screen
        stx     <rps
        ldx     <rcell
        leax    ROWS*2,x
        stx     <rcell
        ldx     <rscr
        leax    2,x
        stx     <rscr
        inc     <rc
        inc     <rm
        lda     <rm
        cmpa    #16
        lblo    rcol
        tst     <gfast
        bne     gfill
        rts

; rpiece: row A/2 of this column (A is twice the row): its pair, or the
; sky (pair 0 is the sky beside itself)
rpiece  sta     <rb
        ldd     a,y             ; the pair's number: its 256 bytes
        beq     rpsky
        sta     XM0
        stb     XM1
        lda     <rv32
        sta     XM2
        lda     <rb             ; its place on the screen: + row * 512
        adda    <rscr
        ldb     <rscr+1
        tfr     d,x
        jmp     segcp
rpsky   lda     <rb
        adda    <rscr
        ldb     <rscr+1
        tfr     d,x
        jmp     segsky

; gcol: this column's two ground rows (9 and 10): the ground beside itself
; in this position, one line of it to both rows at a time
gcol    ldx     <rscr
        leax    9*512,x
        ldy     <rgp
        ldd     ,y
        std     -128,x
        std     512-128,x
        ldd     2,y
        std     -96,x
        std     512-96,x
        ldd     4,y
        std     -64,x
        std     512-64,x
        ldd     6,y
        std     -32,x
        std     512-32,x
        ldd     8,y
        std     ,x
        std     512,x
        ldd     10,y
        std     32,x
        std     512+32,x
        ldd     12,y
        std     64,x
        std     512+64,x
        ldd     14,y
        std     96,x
        std     512+96,x
        leax    256,x
        ldd     16,y
        std     -128,x
        std     512-128,x
        ldd     18,y
        std     -96,x
        std     512-96,x
        ldd     20,y
        std     -64,x
        std     512-64,x
        ldd     22,y
        std     -32,x
        std     512-32,x
        ldd     24,y
        std     ,x
        std     512,x
        ldd     26,y
        std     32,x
        std     512+32,x
        ldd     28,y
        std     64,x
        std     512+64,x
        ldd     30,y
        std     96,x
        std     512+96,x
        rts

; gfill: the bottom two rows of blocks, plain ground all across: each line
; is one pattern (this position of the ground beside itself) 16 times
gfill   jsr     mix
        ldb     <rv32
        ldx     #GPAT
        abx
        stx     <tmp2
        ldu     <bpage          ; U: the end of row 9's first line
        leau    160*32+32,u
        lda     #16
        sta     <rb
gf1     ldx     <tmp2           ; this line: its two bytes, 16 times over,
        ldd     ,x++            ;   pushed down from the line's end (U),
        stx     <tmp2           ;   six bytes a push
        tfr     d,x
        tfr     d,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d
        leau    512+32,u        ; the same line of the block below
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d
        leau    -512+64,u       ; row 9's next line
        dec     <rb
        bne     gf1
        rts

; segcp: a piece out of the extended memory (the port set) to X-128
segcp   ldu     #XMD
        lda     ,u
        ldb     ,u
        std     -128,x
        lda     ,u
        ldb     ,u
        std     -96,x
        lda     ,u
        ldb     ,u
        std     -64,x
        lda     ,u
        ldb     ,u
        std     -32,x
        lda     ,u
        ldb     ,u
        std     ,x
        lda     ,u
        ldb     ,u
        std     32,x
        lda     ,u
        ldb     ,u
        std     64,x
        lda     ,u
        ldb     ,u
        std     96,x
        leax    256,x
        lda     ,u
        ldb     ,u
        std     -128,x
        lda     ,u
        ldb     ,u
        std     -96,x
        lda     ,u
        ldb     ,u
        std     -64,x
        lda     ,u
        ldb     ,u
        std     -32,x
        lda     ,u
        ldb     ,u
        std     ,x
        lda     ,u
        ldb     ,u
        std     32,x
        lda     ,u
        ldb     ,u
        std     64,x
        lda     ,u
        ldb     ,u
        std     96,x
        rts

; segsky: a piece of sky at X-128
segsky  ldd     <lskyw
        std     -128,x
        std     -96,x
        std     -64,x
        std     -32,x
        std     ,x
        std     32,x
        std     64,x
        std     96,x
        leax    256,x
        std     -128,x
        std     -96,x
        std     -64,x
        std     -32,x
        std     ,x
        std     32,x
        std     64,x
        std     96,x
        rts
