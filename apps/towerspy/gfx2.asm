; ===========================================================================
; gfx2.asm -- the CoCo 2 edition's drawing: the building's bytes, the SAM's
; display offset, sprites, what is under them, boxes of text, pieces
;
; The screen is the building itself ($0400-$83FF, 32 bytes a line), so a
; sprite is drawn where it is in the building, and the SAM shows the part
; of it the camera is on.  A sprite's parts are kept shifted to each of
; the four places in a byte, facing each way, as masks and dots: three
; bytes a line, m0 m1 m2 d0 d1 d2.
; ===========================================================================

; scrad: D = a building line -> D = its first byte
scrad   lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        addd    #BLD
        rts

; setsam: A = the display offset (in 512s): the SAM's seven F bits
setsam  pshs    a,b,x
        sta     <samf
        ldx     #SAMF0
        ldb     #7
ss1     lsra
        bcs     ss2
        sta     ,x              ; even: clear
        bra     ss3
ss2     sta     1,x             ; odd: set
ss3     leax    2,x
        decb
        bne     ss1
        puls    a,b,x,pc

; showcam: the screen on camd
showcam ldd     <camd
        lsra                    ; / 512 * 32 = / 16
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        tfr     b,a
        adda    #BLDF
        cmpa    <samf
        beq     sc9
        bsr     setsam
sc9     rts

; ---------------------------------------------------------------------------
; the restore list: each entry the screen address, lines, bytes across and
; where its bytes were kept.  restore puts them all back, last first.

rlinit  ldd     #RLIST
        std     <rlp
        ldd     #SAVEB
        std     <svp
        rts

; saverect: U = the screen, A = lines, B = bytes across: kept, and listed.
; C set (nothing kept) if there is no room
saverect
        pshs    d,x,y,u
        ldx     <rlp
        cmpx    #RLIST+RLN
        bhs     sv9
        mul                     ; how many bytes
        addd    <svp
        cmpd    #SAVEND
        bhi     sv9
        ldd     ,s
        stu     ,x
        std     2,x
        ldy     <svp
        sty     4,x
        leax    6,x
        stx     <rlp
        ; the lines
        sta     <q0
        ldb     1,s
        cmpb    #3
        bne     sv1
sf1     ldd     ,u              ; (three across: a sprite's)
        std     ,y++
        lda     2,u
        sta     ,y+
        leau    32,u
        dec     <q0
        bne     sf1
        bra     sv3
sv1     ldb     1,s
        pshs    u
sv2     lda     ,u+
        sta     ,y+
        decb
        bne     sv2
        puls    u
        leau    32,u
        dec     <q0
        bne     sv1
sv3     sty     <svp
        puls    d,x,y,u
        andcc   #$FE
        rts
sv9     puls    d,x,y,u
        orcc    #1
        rts

; restore: everything listed put back, last first
restore ldx     <rlp
rs1     cmpx    #RLIST
        bls     rs9
        leax    -6,x
        ldu     ,x
        ldy     4,x
        lda     2,x
        sta     <g0
        ldb     3,x
        cmpb    #3
        bne     rs2
rf1     ldd     ,y++            ; (three across: a sprite's)
        std     ,u
        lda     ,y+
        sta     2,u
        leau    32,u
        dec     <g0
        bne     rf1
        bra     rs1
rs2     ldb     3,x
        pshs    u
rs3     lda     ,y+
        sta     ,u+
        decb
        bne     rs3
        puls    u
        leau    32,u
        dec     <g0
        bne     rs2
        bra     rs1
rs9     lbra    rlinit

; ---------------------------------------------------------------------------
; drawspr: A = a sprite, B = 0 facing right 1 left, sx, sy = its box's top
; line (24 lines; the frame's parts below that)
drawspr pshs    x,y,u
        lsla
        ldx     #sprtab
        ldy     a,x             ; Y = the frame: top, lines, parts, (line, part)...
        lslb
        lslb
        stb     <g1             ; facing * 4
        lda     <sx
        lsra
        anda    #3
        adda    <g1
        lsla
        adda    #1
        sta     <g1             ; the variant's offset in a part (1 + 2 * (dir * 4 + shift))
        ; the box's top-left byte
        ldd     <sy
        lbsr    scrad
        tfr     d,u
        lda     <sx
        lsra
        lsra
        lsra
        leau    a,u
        stu     <gw0
        ; what is under it
        ldb     ,y              ; the first line used
        lda     #32
        mul
        leau    d,u
        lda     1,y             ; lines
        ldb     #3
        lbsr    saverect
        bcs     ds9
        lda     2,y
        sta     <g2             ; parts
        leay    3,y
ds1     ldb     ,y+             ; its line in the box
        lda     #32
        mul
        ldu     <gw0
        leau    d,u
        ldx     ,y++            ; the part
        lda     ,x              ; its lines
        sta     <g3
        ldb     <g1
        ldx     b,x             ; its bytes, this way round and shifted
ds2     ldd     ,u
        anda    ,x
        andb    1,x
        ora     3,x
        orb     4,x
        std     ,u
        lda     2,u
        anda    2,x
        ora     5,x
        sta     2,u
        leax    6,x
        leau    32,u
        dec     <g3
        bne     ds2
        dec     <g2
        bne     ds1
ds9     puls    x,y,u,pc

; ---------------------------------------------------------------------------
; putbox: Y = a box's bytes (A lines of B bytes), U = the screen: what is
; under it kept, then the box over it
putbox  pshs    d,x,y,u
        lbsr    saverect
        bcs     pb9
        sta     <q1
pb1     ldb     1,s
        pshs    u
pb2     lda     ,y+
        sta     ,u+
        decb
        bne     pb2
        puls    u
        leau    32,u
        dec     <q1
        bne     pb1
pb9     puls    d,x,y,u,pc

; boxclr: U = a box, A lines of B bytes: black
boxclr  pshs    d,u
        mul
bc1     clr     ,u+
        subd    #1
        bne     bc1
        puls    d,u,pc

; ---------------------------------------------------------------------------
; text: X = the text (0 at the end), U = the top-left byte of where it
; goes, A = the colour dot along from there, B = bytes a line there,
; g3 = the colour (a byte of it: $FF white, $AA orange, $55 blue).  Each
; character is 6 colour dots, the font's 5 x 7.
text    pshs    d,x,y,u
        stb     <q5             ; bytes a line
ty1     lda     ,x+
        beq     ty9
        pshs    x
        suba    #32
        ldb     #7
        mul
        addd    #font
        tfr     d,x
        lda     2+0,s           ; (the dot along: A as pushed, under X)
        lsra
        lsra
        ldu     2+6,s
        leau    a,u             ; the byte the character starts in
        lda     #7
        sta     <q4
ty2     ldb     ,x+             ; 5 dots, bits 7-3
        lsrb
        lsrb
        lsrb
        lslb
        ldy     #fexp
        ldd     b,y             ; as colour dots: bits 15-6
        clr     <g0
        pshs    a
        lda     3,s             ; the dot along again (under A and X)
        anda    #3
        beq     ty4
        lsla
        sta     <g2
        puls    a
ty3     lsra
        rorb
        ror     <g0
        dec     <g2
        bne     ty3
        bra     ty5
ty4     puls    a
ty5     anda    <g3
        andb    <g3
        ora     ,u
        orb     1,u
        std     ,u
        lda     <g0
        anda    <g3
        ora     2,u
        sta     2,u
        ldb     <q5
        leau    b,u
        dec     <q4
        bne     ty2
        puls    x
        lda     ,s              ; the next character, 6 dots on
        adda    #6
        sta     ,s
        bra     ty1
ty9     puls    d,x,y,u,pc

; the font's five dots as colour dots, both bits of each set
fexp    fdb     $0000,$00C0,$0300,$03C0,$0C00,$0CC0,$0F00,$0FC0
        fdb     $3000,$30C0,$3300,$33C0,$3C00,$3CC0,$3F00,$3FC0
        fdb     $C000,$C0C0,$C300,$C3C0,$CC00,$CCC0,$CF00,$CFC0
        fdb     $F000,$F0C0,$F300,$F3C0,$FC00,$FCC0,$FF00,$FFC0

; ---------------------------------------------------------------------------
; The building's pieces: W bytes across, H lines, each line W masks then W
; bytes of dots, left-aligned; drawn at any colour dot, shifted as drawn.
; g0 = the colour dot, gw0 = the top line, g3 = the last byte column that
; may be drawn (31 for the whole width).

; putimg: X = a piece's header (W, H, address of its lines)
putimg  pshs    d,x,y,u
        clr     <q3             ; drawing it
        bra     im0
; unimg: the same, but where its dots are, the building's own lines go back
unimg   pshs    d,x,y,u
        lda     #1
        sta     <q3
im0     lda     ,x
        sta     <q1             ; W
        lda     1,x
        sta     <q2             ; H
        ldy     2,x             ; its lines
        ldd     <gw0
        std     <gw2            ; the line now
im1     ; this line into IMGM and IMGD, W + 1 bytes each
        ldx     #IMGM
        lda     <q1
        sta     <q4
im2     ldb     ,y+
        stb     ,x+
        dec     <q4
        bne     im2
        ldb     #$FF
        stb     ,x              ; (the byte after: see-through)
        ldx     #IMGD
        lda     <q1
        sta     <q4
im2b    ldb     ,y+
        stb     ,x+
        dec     <q4
        bne     im2b
        clr     ,x
        ; shifted right two bits a colour dot
        lda     <g0
        anda    #3
        beq     im5
        lsla
        sta     <q4
im3     ldx     #IMGM
        ldb     <q1
        incb
        orcc    #1              ; see-through coming in
im4     ror     ,x+
        decb
        bne     im4
        ldx     #IMGD
        ldb     <q1
        incb
        andcc   #$FE            ; nothing coming in
im4b    ror     ,x+
        decb
        bne     im4b
        dec     <q4
        bne     im3
im5     ; onto the screen
        sty     <gw1            ; (the next line's)
        ldd     <gw2
        lbsr    scrad
        tfr     d,u
        lda     <g0
        lsra
        lsra
        sta     <q5             ; the first byte column
        leau    a,u
        ldy     #IMGM
        tst     <q3
        bne     im8
        ldb     <q1
        incb
im6     lda     <q5
        cmpa    <g3
        bhi     im7
        lda     ,u
        anda    ,y
        ora     16,y            ; (IMGD)
        sta     ,u
im7     leau    1,u
        leay    1,y
        inc     <q5
        decb
        bne     im6
        bra     im9
im8     ; the building's own line where the piece's dots are
        ldd     <gw2
        lbsr    patline         ; X = that line's 32 bytes
        ldb     <q5
        abx
        ldb     <q1
        incb
im8a    lda     <q5
        cmpa    <g3
        bhi     im8b
        lda     ,y
        coma
        anda    ,x
        sta     <q4
        lda     ,u
        anda    ,y
        ora     <q4
        sta     ,u
im8b    leau    1,u
        leax    1,x
        leay    1,y
        inc     <q5
        decb
        bne     im8a
im9     ldy     <gw1
        ldd     <gw2
        addd    #1
        std     <gw2
        dec     <q2
        lbne    im1
        puls    d,x,y,u,pc

; patline: D = a building line -> X = the 32 bytes the building has there
; (the storey's kind's own line, before anything was drawn on it)
patline pshs    d,y
        pshs    b
        lbsr    storey          ; B = the storey
        ldx     #kindtab
        lda     b,x             ; its kind
        ldb     #32
        mul
        addd    #kindlns
        tfr     d,x
        puls    b
        andb    #31
        ldb     b,x             ; the pool line
        lda     #32
        mul
        addd    #pool
        tfr     d,x
        puls    d,y,pc

; ---------------------------------------------------------------------------
; dot: g0 = a colour dot, D = a line: made white
dot     lbsr    scrad
        tfr     d,u
        lda     <g0
        lsra
        lsra
        leau    a,u
        lda     <g0
        anda    #3
        ldx     #dotbits
        lda     a,x
        ora     ,u
        sta     ,u
        rts
dotbits fcb     $C0,$30,$0C,$03

; swapgfx: blue and orange the other way round in every picture, and the
; phase remembered
swapgfx ldx     #gfxbeg
sg1     ldb     ,x
        lda     #SWAPT/256
        tfr     d,u
        lda     ,u
        sta     ,x+
        cmpx    #gfxend
        blo     sg1
        lda     <phase
        eora    #1
        sta     <phase
        rts

; swapscr: the same for 6K of screen from BLD (the title)
swapscr ldx     #BLD
sw1     ldb     ,x
        lda     #SWAPT/256
        tfr     d,u
        lda     ,u
        sta     ,x+
        cmpx    #BLD+6144
        blo     sw1
        rts

; mkswap: the swap table (for each byte, its pairs 01 and 10 exchanged)
mkswap  ldx     #SWAPT
        clrb
mk1     stb     <t0
        clr     <t1
        lda     #4
        sta     <t2
mk2     lda     <t0
        anda    #3
        cmpa    #1
        beq     mk3
        cmpa    #2
        bne     mk4
mk3     eora    #3
mk4     ; into t1, from the right
        lsr     <t1
        lsr     <t1
        lsla
        lsla
        lsla
        lsla
        lsla
        lsla
        ora     <t1
        sta     <t1
        lsr     <t0
        lsr     <t0
        dec     <t2
        bne     mk2
        lda     <t1
        pshs    x
        abx
        sta     ,x
        puls    x
        incb
        bne     mk1
        rts

; colour: A = a colour byte as phase A has it -> as this machine shows it
colour  pshs    x,b
        tst     <phase
        beq     co9
        tfr     a,b
        lda     #SWAPT/256
        tfr     d,x
        lda     ,x
co9     puls    x,b,pc

; unrle: the title: X = its runs (n, a byte n times; 128 + n, n bytes;
; 0 at the end), U = where
unrle   lda     ,x+
        beq     ur9
        bmi     ur2
        ldb     ,x+
ur1     stb     ,u+
        deca
        bne     ur1
        bra     unrle
ur2     anda    #$7F
ur3     ldb     ,x+
        stb     ,u+
        deca
        bne     ur3
        bra     unrle
ur9     rts
