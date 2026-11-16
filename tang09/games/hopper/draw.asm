; ===========================================================================
; draw.asm -- a picture onto the page being drawn
;
; The playfield is drawn whole each time, lane by lane: each lane's row
; filled with its background (black road, blue river) and its things copied
; on, background and all (the rows of bytes are in RAM at OBJB, each thing
; in its four places in a byte: ROWCPY copies a thing that is all on the
; screen, a loop one cut by its edge).  The still rows (the score, the
; homes, the sidewalks, the frogs left and the time) are drawn again only
; when something on them has changed, or something was drawn over them
; (PS_DIRTY, a page at a time).  Then the frog and its like, over all of
; it, straight out of the extended memory: each line of them in its band's
; colours (LINEBAND).
; ===========================================================================

; picture: the page, as the game's state wants it
picture lda     <gstate
        cmpa    #GS_HOF
        lbeq    hofdraw
        cmpa    #GS_INIT
        lbeq    initdraw
; pfdraw: the playfield
pfdraw  ldx     <bps
        lda     PS_SCR,x
        cmpa    #SC_PLAY
        beq     pf1
        lda     #SC_PLAY        ; a page that showed something else: all of
        sta     PS_SCR,x        ;   it to draw
        ldd     #$FFFF
        std     PS_DIRTY,x
pf1     ldx     #SPLTAB         ; the bands
        stx     <sptab
        ldu     #LANES          ; the lanes
        clr     <dlidx
pf2     stu     <dlane
        lda     <gstate         ; (the title's box covers the road)
        bne     pf2a
        lda     LN_ROW,u
        cmpa    #9
        bhs     pf2b
pf2a    jsr     lanedraw
        jsr     mix
pf2b    inc     <dlidx
        ldu     <dlane
        leau    LN_SIZE,u
        cmpu    #LANES+NLANE*LN_SIZE
        blo     pf2
        ldx     <bps            ; the still rows that need it
        ldd     PS_DIRTY,x
        std     <tmp4
        ldd     #0
        std     PS_DIRTY,x
        lda     <tmp4+1
        bita    #3
        beq     pf3
        jsr     drawhdr
pf3     lda     <tmp4+1
        bita    #4
        beq     pf4
        jsr     drawhome
pf4     lda     <tmp4
        bita    #1
        beq     pf5
        lda     #MEDROW
        jsr     drawside
pf5     lda     <tmp4
        bita    #$40
        beq     pf6
        lda     #STARTROW
        jsr     drawside
pf6     lda     <tmp4
        bita    #$80
        beq     pf7
        jsr     drawhud
pf7     jsr     mix
        jsr     restfrog        ; the frog's last place on the still rows
        jsr     restsnk         ;   and the middle's snake's
        lda     <gstate         ; the title: its box, if this page has not
        bne     pf8             ;   got it
        lda     <tmp4
        bita    #2
        beq     pf9
        jmp     drawtitle
pf8     jsr     drawcrit        ; the snakes, the otter, the lady frog
        jsr     drawfrog
        clr     <ms_nod
        ldd     <dmsg           ; a message, in a box on the road
        beq     pf9
        jsr     drawmsg
pf9     rts

; mkdirty: rows D (a bit each) to be drawn again on every page
mkdirty pshs    d,x
        ldx     #PSTATE
mkd1    ora     PS_DIRTY,x
        sta     PS_DIRTY,x
        lda     ,s
        orb     PS_DIRTY+1,x
        stb     PS_DIRTY+1,x
        ldb     1,s
        leax    PS_SIZE,x
        cmpx    #PSTATE+3*PS_SIZE
        blo     mkd1
        puls    d,x,pc

; pgreset: no page holds anything (each draws everything next time)
pgreset ldx     #PSTATE
pgr1    clr     PS_SCR,x
        leax    PS_SIZE,x
        cmpx    #PSTATE+3*PS_SIZE
        blo     pgr1
        rts

; ---------------------------------------------------------------------------
; lanedraw: lane U, its row filled and its things on it
lanedraw lda    LN_ROW,u        ; its row on the page
        ldx     #ROWOFF
        asla
        ldd     a,x
        addd    <bpage
        std     <drow
        lda     LN_ROW,u        ; something drawn over the row (the frog):
        jsr     rowbitn         ;   all of it again, kerb and all; else the
        anda    <tmp4           ;   lines the things are on (1-10)
        andb    <tmp4+1
        std     <tmp2
        ora     <tmp2+1
        bne     ld0
        ldx     <drow
        leax    32,x
        lda     LN_BG,u
        jsr     fill10
        bra     ld2
ld0     ldx     <drow
        lda     LN_BG,u
        jsr     fillrow
        ldu     <dlane
        lda     LN_KERB,u       ; a kerb: a white line
        beq     ld2
        ldx     <drow
        cmpa    #1
        beq     ld1
        leax    11*32,x
ld1     jsr     whiteline
ld2     ldu     <dlane          ; this picture's pictures: paddling turtles'
        clr     <kno            ;   (kno), the divers' or a crocodile's (kdv:
        clr     <kdv            ;   $FF under the water)
        lda     LN_TYPE,u
        cmpa    #LT_TURT
        bne     ld2a
        lda     <tswim
        sta     <kno
        sta     <kdv
        lda     LN_DIVE,u
        ldx     #DIVESEQ
        asla
        lda     a,x
        beq     ld2b
        cmpa    #5
        bne     ld2c
        lda     #$FF
ld2c    sta     <kdv
        bra     ld2b
ld2a    lda     LN_ANIM,u       ; a crocodile's jaws: open half the time
        bita    #$20
        beq     ld2b
        inc     <kdv
ld2b    ldy     #0              ; the lane's pictures, set up once: its plain
        ldx     <dlane          ;   things', and its flagged ones' (the
        leax    LN_OBJ,x        ;   divers, a crocodile)
        lda     LN_N,u
        sta     <dobj
        ldd     #$FFFF
        std     <tmp2           ; (the kinds found: plain, flagged)
ld2d    ldb     LO_KIND,x
        tst     LO_FL,x
        bne     ld2e
        addb    <kno
        stb     <tmp2
        bra     ld2f
ld2e    lda     <kdv
        bmi     ld2f
        pshs    a
        addb    ,s+
        stb     <tmp2+1
ld2f    leax    LO_SIZE,x
        dec     <dobj
        bne     ld2d
        lda     <dlidx          ; the lane's own pair of slots: set up again
        ldb     #2*SL_SIZE+2    ;   only if its pictures are not the ones
        mul                     ;   they hold
        addd    #LSLOTS
        tfr     d,y
        ldd     <tmp2
        cmpd    ,y++
        beq     ld2g
        std     -2,y
        ldb     <tmp2
        jsr     slotset
        leay    SL_SIZE,y
        ldb     <tmp2+1
        jsr     slotset
        leay    -SL_SIZE,y
ld2g    sty     <dslp           ; (its plain slot; the flagged one follows)
        ldu     <dlane
        lda     LN_POS,u        ; the things, where the lane is
        sta     <dpos
        lda     LN_N,u
        sta     <dobj
        ldd     <drow           ; (their rows: line 1, and ROWCPY's -64)
        addd    #32+64
        std     <drow96
        leau    LN_OBJ,u
        stu     <tmp3
ld3     ldu     <tmp3
        ldy     <dslp
        tst     LO_FL,u
        beq     ld3s
        leay    SL_SIZE,y
ld3s    tst     SL_ON,y
        beq     ld4             ; (under the water)
        lda     LO_OFF,u        ; where this one is in the loop
        adda    <dpos
        bcs     ld3a
        cmpa    #WRAP
        blo     ld3b
ld3a    suba    #WRAP
ld3b    sta     <ob_x
        cmpa    #128
        bhs     ld3t            ; (off at the right: its tail, at the left?)
        tfr     a,b             ; its rows in its place in a byte
        andb    #3
        aslb
        ldu     b,y
        lsra
        lsra
        cmpa    SL_XM,y
        bhi     ld3r            ; (cut at the right)
        ldx     <drow96         ; all of it on the screen: copied whole
        leax    a,x
        pshs    y
        jsr     [SL_RC,y]
        puls    y
        bra     ld3w
ld3r    sta     <ob_xb          ; cut at the right
        jsr     slotob
        pshs    y
        jsr     oblit
        puls    y
ld3w    lda     <ob_x           ; its tail past the loop's end, at the left
        adda    SL_W,y
        bcs     ld3t
        cmpa    #WRAP
        bls     ld4
ld3t    lda     <ob_x
        adda    SL_W,y
        bcs     ld3u
        cmpa    #WRAP
        bls     ld4
ld3u    lda     <ob_x
        tfr     a,b
        andb    #3
        aslb
        ldu     b,y
        lsra
        lsra
        suba    #WRAP/4
        sta     <ob_xb
        jsr     slotob
        jsr     oblit
ld4     ldu     <tmp3
        leau    LO_SIZE,u
        stu     <tmp3
        dec     <dobj
        bne     ld3
        rts

; slotset: slot Y set up for thing picture B ($FF: none, under the water)
slotset cmpb    #$FF
        bne     ss1
        clr     SL_ON,y
        rts
ss1     lda     #1
        sta     SL_ON,y
        ldx     #OBJNB
        lda     b,x
        sta     SL_NB,y
        pshs    a
        nega
        adda    #32
        sta     SL_XM,y         ; (its first byte at most, all on the screen)
        puls    a
        asla
        ldx     #ROWCPY
        ldx     a,x
        stx     SL_RC,y
        ldx     #OBJWD
        lda     b,x
        sta     SL_W,y
        aslb                    ; its four places
        aslb
        aslb
        ldx     #OBJS
        abx
        ldd     ,x
        std     ,y
        ldd     2,x
        std     2,y
        ldd     4,x
        std     4,y
        ldd     6,x
        std     6,y
        rts

; slotob: the slot's bytes a row and width, for oblit
slotob  lda     SL_NB,y
        sta     <ob_nb
        lda     SL_W,y
        sta     <ob_w
        rts

; objdraw: thing picture B at ob_x (0-159) on the lane's row, and again a
; loop to the left if it reaches past the loop's end
objdraw ldx     #OBJNB          ; its bytes a row, its width
        lda     b,x
        sta     <ob_nb
        ldx     #OBJWD
        lda     b,x
        sta     <ob_w
        aslb                    ; its rows in its place in a byte
        aslb
        aslb
        ldx     #OBJS
        abx
        lda     <ob_x
        anda    #3
        asla
        ldu     a,x
        lda     <ob_x           ; its first byte
        lsra
        lsra
        sta     <ob_xb
        cmpa    #32
        bhs     od2
        jsr     oblit
od2     ldb     <ob_x           ; its tail past the loop's end, at the left
        clra
        addb    <ob_w
        adca    #0
        cmpd    #WRAP
        bls     od9
        lda     <ob_xb
        suba    #WRAP/4
        sta     <ob_xb
        jsr     oblit
od9     rts

; oblit: a thing's rows at U (ob_nb bytes each, 10 rows) at byte ob_xb
; (signed) on line 1 of the row at drow; cut at the screen's edges
oblit   pshs    u
        ldx     <drow
        leax    32+64,x         ; (ROWCPY's rows are -64 on from X)
        ldb     <ob_xb
        bmi     obl
        lda     #32             ; room to the right
        suba    <ob_xb
        cmpa    <ob_nb
        blo     obr
        abx                     ; all of it: copied whole
        ldb     <ob_nb
        aslb
        ldy     #ROWCPY
        jsr     [b,y]
        puls    u,pc
obr     sta     <ob_n           ; cut at the right
        abx
        bra     obg
obl     negb                    ; cut at the left: the first -xb bytes not
        cmpb    <ob_nb
        bhs     ob9
        leau    b,u
        pshs    b
        lda     <ob_nb
        suba    ,s+
        sta     <ob_n
obg     lda     <ob_nb          ; ob_n bytes a row, the rest skipped
        suba    <ob_n
        sta     <ob_sk
        ldb     <ob_n
        aslb
        ldy     #ROWCPK
        jsr     [b,y]
ob9     puls    u,pc

; fillrow: the row at X (384 bytes) all byte A
fillrow pshs    u
        leau    RB,x
        tfr     a,b
        tfr     d,x
        tfr     d,y
        lda     #4
        sta     <ob_r
        tfr     x,d
fr1     pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        dec     <ob_r
        bne     fr1
        puls    u,pc

; fill10: the 320 bytes at X (a row's lines 1-10) all byte A
fill10  pshs    u
        leau    320,x
        tfr     a,b
        tfr     d,x
        tfr     d,y
        lda     #13
        sta     <ob_r
        tfr     x,d
f10a    pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        dec     <ob_r
        bne     f10a
        pshu    d,x,y
        pshu    d
        puls    u,pc

; whiteline: the line at X all white
whiteline ldd   #$FFFF
        ldb     #16
wl1     std     ,x++
        decb
        bne     wl1
        rts

; copyrow: 384 bytes from U to X
copyrow lda     #12
        sta     <ob_r
cr1     pulu    d,y
        std     ,x
        sty     2,x
        pulu    d,y
        std     4,x
        sty     6,x
        pulu    d,y
        std     8,x
        sty     10,x
        pulu    d,y
        std     12,x
        sty     14,x
        pulu    d,y
        std     16,x
        sty     18,x
        pulu    d,y
        std     20,x
        sty     22,x
        pulu    d,y
        std     24,x
        sty     26,x
        pulu    d,y
        std     28,x
        sty     30,x
        leax    32,x
        dec     <ob_r
        bne     cr1
        rts

; ---------------------------------------------------------------------------
; the still rows
; drawhome: the hedge and its bays (and the frogs home), row 2
drawhome ldx    <bpage
        leax    HOMEROW*RB,x
        ldu     #HOMEIMG
        bra     copyrow
; drawside: a sidewalk, row A
drawside ldx    #ROWOFF
        asla
        ldd     a,x
        addd    <bpage
        tfr     d,x
        ldu     #SIDEIMG
        bra     copyrow

; drawhdr: the score line, rows 0-1: 1-UP and HI-SCORE, and the two scores
drawhdr ldx     <bpage
        clra
        jsr     fillrow
        ldx     <bpage
        leax    RB,x
        clra
        jsr     fillrow
        lda     #$FF            ; white on black
        sta     <tx_c
        clr     <tx_bg
        ldd     #$0101
        std     <tx_x
        ldx     #s_1up
        jsr     txt
        ldd     #$0C01
        std     <tx_x
        ldx     #s_hisc
        jsr     txt
        lda     #$AA            ; the scores in orange
        jsr     artcol
        sta     <tx_c
        ldd     #$010C
        std     <tx_x
        ldx     #score
        jsr     bcdtxt
        ldd     #$0E0C
        std     <tx_x
        ldx     #hiscore
        jmp     bcdtxt

; artcol: colour byte A ($55 blue or $AA orange, as phase A shows them)
; for the phase in use
artcol  tst     <phase
        beq     ac9
        eora    #$FF
ac9     rts

; bcdtxt: the 6 digits of the BCD number at X as text
bcdtxt  ldu     #TBUF
        ldb     #3
bt1     lda     ,x
        lsra
        lsra
        lsra
        lsra
        adda    #C_0
        sta     ,u+
        lda     ,x+
        anda    #15
        adda    #C_0
        sta     ,u+
        decb
        bne     bt1
        lda     #$FF
        sta     ,u
        ldx     #TBUF
        jmp     txt

; drawhud: the frogs left, the time (row 15: green on black, a bit a pixel)
drawhud ldx     <bpage
        leax    HUDROW*RB,x
        clra
        jsr     fillrow
        lda     <gstate         ; (the title, the hall of fame: none of it)
        cmpa    #GS_HOF
        bls     dh2a
        lda     <lives          ; the frogs to come, a little one each
        beq     dh2
        deca
        beq     dh2
        cmpa    #5
        bls     dh1
        lda     #5
dh1     ldx     <bpage
        leax    HUDROW*RB+3*32,x
        ldu     #LIFEIC
        bsr     icons
dh2     lda     <level          ; the rounds: a flag each
        cmpa    #5
        bls     dh3
        lda     #5
dh3     ldx     <bpage
        leax    HUDROW*RB+3*32+6,x
        ldu     #FLAGIC
        bsr     icons
dh2a
        ldx     <bpage          ; TIME, at the right
        leax    HUDROW*RB+2*32+27,x
        ldu     #s_time
        jsr     monotxt
        ; the bar: two pixels a half-second, ending at pixel 216
        lda     <tlast
        beq     dh9
        ldx     <bpage
        leax    HUDROW*RB+3*32+26,x     ; the byte before it ends
        asla                    ; pixels
        sta     <tmp
        lda     #5
        sta     <ob_r
dh4     pshs    x
        ldb     <tmp
dh5     cmpb    #8
        blo     dh6
        lda     #$FF
        sta     ,x
        leax    -1,x
        subb    #8
        bne     dh5
        bra     dh7
dh6     ldy     #BARPART        ; a byte part full: its last B pixels
        lda     b,y
        sta     ,x
dh7     puls    x
        leax    32,x
        dec     <ob_r
        bne     dh4
dh9     rts

; icons: A copies (1-5) of the 5-line icon at U, a byte each, at X
icons   sta     <tmp
        lda     #5
        sta     <ob_r
ic1     lda     ,u+
        ldb     <tmp
        pshs    x
ic2     sta     ,x+
        decb
        bne     ic2
        puls    x
        leax    32,x
        dec     <ob_r
        bne     ic1
        rts

; monotxt: text (characters at U, $FF ends) a bit a pixel, a character a
; byte, at X
monotxt lda     ,u+
        cmpa    #$FF
        beq     mt9
        pshs    x,u
        ldb     #7
        mul
        addd    #MONOC
        tfr     d,u
        ldb     #7
mt1     lda     ,u+
        sta     ,x
        leax    32,x
        decb
        bne     mt1
        puls    x,u
        leax    1,x
        bra     monotxt
mt9     rts

; ---------------------------------------------------------------------------
; txt: the text at X (character numbers, $FF ends) at byte tx_x, line
; tx_y, in colour tx_c (a whole byte of it) on tx_bg; a character is 5 x 7
; colour pixels in a cell of 8
txt     stx     <tx_p
tx1     ldx     <tx_p
        lda     ,x+
        stx     <tx_p
        cmpa    #$FF
        beq     tx9
        ldb     #14
        mul
        addd    #BIGC
        tfr     d,u
        lda     <tx_y
        ldb     #32
        mul
        addd    <bpage
        addb    <tx_x
        adca    #0
        tfr     d,x
        lda     #7
        sta     <tx_k
tx2     ldd     ,u++            ; the row's pixels (11 a pixel)
        pshs    b
        tfr     a,b             ; (g & c) | (~g & bg)
        andb    <tx_c
        coma
        anda    <tx_bg
        pshs    b
        ora     ,s+
        sta     ,x
        puls    a
        tfr     a,b
        andb    <tx_c
        coma
        anda    <tx_bg
        pshs    b
        ora     ,s+
        sta     1,x
        leax    32,x
        dec     <tx_k
        bne     tx2
        inc     <tx_x
        inc     <tx_x
        jsr     mix
        bra     tx1
tx9     rts

; slen: the length of the text at X, in B
slen    clrb
sl1     lda     b,x
        cmpa    #$FF
        beq     sl9
        incb
        bra     sl1
sl9     rts

; ctxt: the text at X centred, on line tx_y
ctxt    pshs    x
        bsr     slen
        negb
        addb    #16
        stb     <tx_x
        puls    x
        bra     txt

; drawmsg: the message dmsg (and dmsg2 under it, if any) in a black box
; across the road's middle lane (row 11; rows 10-12 for two lines)
drawmsg ldx     <bpage
        leax    11*RB,x
        clra
        jsr     fillrow
        lda     #$FF
        sta     <tx_c
        clr     <tx_bg
        ldd     <dmsg2
        bne     dm2
        lda     #11*12+2
        sta     <tx_y
        ldx     <dmsg
        bra     ctxt
dm2     ldx     <bpage
        leax    10*RB,x
        clra
        jsr     fillrow
        lda     #10*12+8
        sta     <tx_y
        ldx     <dmsg
        bsr     ctxt
        lda     #$AA
        jsr     artcol
        sta     <tx_c
        lda     #11*12+8
        sta     <tx_y
        ldx     <dmsg2
        bra     ctxt

; ---------------------------------------------------------------------------
; mspr: masked picture A (MK_) with its left edge at colour pixel ms_x and
; its top at line ms_y; each line in its band's colours.  The rows it
; covers are marked on this page, to be drawn again next time (ms_nod 1,
; the frog: not the still rows; 2, the critters: none).
mspr    ldb     #4
        mul
        addd    #MSKT
        tfr     d,x
        ldd     ,x
        std     <ms_a
        ldd     2,x
        sta     <ms_nb
        stb     <ms_h
        lda     <ms_nb          ; a block (a band, a place): h rows of nb pairs
        asla
        ldb     <ms_h
        mul
        stb     <ms_pl
        lda     <ms_x           ; the place: its block
        anda    #3
        mul
        addd    <ms_a
        std     <ms_a
        lda     <ms_nod         ; (the critters: their lanes' lines 1-10 are
        cmpa    #2              ;   filled every time, the middle's snake put
        beq     msd2            ;   back by restsnk)
        lda     <ms_y           ; the rows it covers: marked on this page
        jsr     rowbit
        std     <tmp2
        lda     <ms_y
        adda    <ms_h
        deca
        jsr     rowbit
        ora     <tmp2
        orb     <tmp2+1
        tst     <ms_nod         ; (the frog: its still rows are put back by
        beq     msd1            ;   restfrog, not drawn again whole)
        anda    #$BE            ;   rows 8 and 14,
        andb    #$FB            ;   and 2)
msd1    ldx     <bps
        ora     PS_DIRTY,x
        orb     PS_DIRTY+1,x
        std     PS_DIRTY,x
msd2    clr     XM0
        lda     <ms_y           ; the screen
        ldb     #32
        mul
        addd    <bpage
        tfr     d,y
        ldb     <ms_x
        lsrb
        lsrb
        leay    b,y
        ldu     #XMD
        clr     <ms_r
        lda     #$FF            ; (no band yet)
        sta     <ms_bd
ms1     ldb     <ms_y           ; this row's band
        addb    <ms_r
        ldx     #LINEBAND
        abx
        lda     ,x
        cmpa    #3
        blo     ms2
        lda     #2
ms2     cmpa    <ms_bd          ; a new band: its bytes' place (else they go
        beq     ms3a            ;   on where they are)
        sta     <ms_bd
        asla                    ; (four places a band)
        asla
        ldb     <ms_pl
        mul
        addd    <ms_a
        std     <ms_b
        lda     <ms_r           ; + the row's
        ldb     <ms_nb
        aslb
        mul
        addd    <ms_b
        std     XM1
ms3a    ldb     <ms_nb
        pshs    y
ms3     lda     ,y
        anda    ,u
        ora     ,u
        sta     ,y+
        decb
        bne     ms3
        puls    y
        leay    32,y
        inc     <ms_r
        lda     <ms_r
        cmpa    <ms_h
        blo     ms1
        rts

; rowbitn: the bit of row A, in D
rowbitn ldx     #BIT16
        asla
        ldd     a,x
        rts

; rowbit: the bit of the row line A is in, in D (row r: bit r)
rowbit  tfr     a,b
        ldx     #LINEROW
        abx
        ldb     ,x              ; (lines 0-255: row 0-15)
        ldx     #BIT16
        aslb
        ldd     b,x
        rts

; drawfrog: the frog, or its death
drawfrog ldx    <bps            ; (none drawn on this page yet)
        clr     PS_FH,x
        tst     <fon
        beq     fr9d
        lda     <fx
        sta     <ms_x
        lsra
        lsra
        sta     PS_FX,x         ; where it is drawn, for restfrog next time
        lda     <fy
        sta     <ms_y
        sta     PS_FY,x
        lda     #FROGH
        sta     PS_FH,x
        lda     #1
        sta     <ms_nod
        lda     <gstate
        cmpa    #GS_DIE
        beq     fr2d
        lda     <fdir           ; sitting, or in the air
        asla
        tst     <fhop
        beq     fr1d
        inca
fr1d     ldb     ladon           ; carrying the lady frog: in her colours
        cmpb    #2
        bne     fr1e
        adda    #MK_L_SIT_UP
fr1e     jmp     mspr
fr2d     ldd     <gtim           ; its death: two pictures, then the skull
        cmpd    #DIEF1
        blo     fr3d
        cmpd    #DIEF2
        blo     fr4d
        lda     #MK_D_SKULL
        jmp     mspr
fr3d     lda     #MK_D_SQUASH1
        bra     fr5d
fr4d     lda     #MK_D_SQUASH2
fr5d     ldb     <fdie
        cmpb    #2
        bne     fr6d
        adda    #MK_D_SPLASH1-MK_D_SQUASH1
fr6d     jmp     mspr
fr9d     rts

; restfrog: where the frog was drawn on this page last time, on a still
; row (the homes, the sidewalks), put back from the row's image: its 3
; bytes a line (the lanes are drawn again whole anyway)
restfrog ldx    <bps
        lda     PS_FH,x
        beq     rf9
        sta     <ob_r
        ldb     PS_FY,x         ; (its rows: either a still one?)
        clra
        addd    #LINEROW
        tfr     d,u
        lda     ,u
        cmpa    #HOMEROW
        beq     rf0
        cmpa    #MEDROW
        beq     rf0
        cmpa    #STARTROW
        beq     rf0
        lda     FROGH-1,u
        cmpa    #HOMEROW
        beq     rf0
        cmpa    #MEDROW
        beq     rf0
        cmpa    #STARTROW
        bne     rf9
rf0
        lda     PS_FY,x
        sta     <ob_k
        lda     PS_FX,x
        sta     <ob_sk
rf1     ldb     <ob_k           ; this line's row: a still one?
        ldx     #LINEROW
        abx
        lda     ,x
        ldu     #HOMEIMG
        cmpa    #HOMEROW
        beq     rf2
        ldu     #SIDEIMG
        cmpa    #MEDROW
        beq     rf2
        cmpa    #STARTROW
        bne     rf4
rf2     ldb     #ROWH           ; the image's line: line - row x 12
        mul
        pshs    b
        lda     <ob_k
        suba    ,s+
        ldb     #32
        mul
        addb    <ob_sk
        adca    #0
        leau    d,u
        lda     <ob_k           ; the page's
        ldb     #32
        mul
        addd    <bpage
        addb    <ob_sk
        adca    #0
        tfr     d,x
        ldd     ,u              ; (3 bytes; the frog's last column may be 31:
        std     ,x              ;   the image and the page run on alike)
        lda     2,u
        sta     2,x
rf4     inc     <ob_k
        dec     <ob_r
        bne     rf1
rf9     rts

; restsnk: where the middle's snake was drawn on this page last time put
; back from the sidewalk's image: its 5 bytes, its 5 lines
restsnk ldx     <bps
        ldb     PS_SX,x
        cmpb    #$FF
        beq     rsn9
        lda     #$FF
        sta     PS_SX,x
        ldu     #SIDEIMG+(SNY-MEDROW*ROWH)*32
        leau    b,u
        ldx     <bpage
        leax    SNY*32,x
        abx
        lda     #5
rsn1    ldy     ,u
        sty     ,x
        ldy     2,u
        sty     2,x
        ldb     4,u
        stb     4,x
        leau    32,u
        leax    32,x
        deca
        bne     rsn1
rsn9    rts

; drawbays: the fly and a crocodile's head, in their bays
drawbays lda    <fly
        beq     db2
        ldx     #BAYX-1
        lda     a,x
        adda    #1
        sta     <ms_x
        lda     #HOMEROW*ROWH+5
        sta     <ms_y
        lda     #MK_FLY
        jsr     mspr
db2     lda     <croch
        beq     db9
        ldx     #BAYX-1
        lda     a,x
        suba    #1
        sta     <ms_x
        lda     #HOMEROW*ROWH+3
        sta     <ms_y
        lda     #MK_CROCHEAD
        jmp     mspr
db9     rts

; homefrog: a frog sitting in bay A (0-4), drawn into the homes' image
homefrog ldx    #BAYX
        lda     a,x
        sta     <ms_x
        lda     #HOMEROW*ROWH+1
        sta     <ms_y
        ldd     <bpage          ; (the image stands in for the page)
        pshs    d
        ldd     #HOMEIMG-HOMEROW*RB
        std     <bpage
        lda     #MK_F_SIT_DOWN
        jsr     mspr
        puls    d
        std     <bpage
        ldd     #4              ; row 2, on every page
        jmp     mkdirty

; homeredo: the homes' image made again: as it starts, the frogs home in
; it, and the fly and a crocodile's head where they are; on every page next
homeredo lda    #XRAMI>>16
        ldx     #(XRAMI+HOMEIMG-OBJB)&$FFFF
        ldu     #HOMEIMG
        ldy     #RB
        jsr     xget
        ldd     <bpage          ; (the image stands in for the page)
        pshs    d
        ldd     #HOMEIMG-HOMEROW*RB
        std     <bpage
        clr     <tmp4+1
hmr1     ldb     <tmp4+1         ; the frogs home
        ldx     #homes
        tst     b,x
        beq     hmr2
        ldx     #BAYX
        lda     b,x
        sta     <ms_x
        lda     #HOMEROW*ROWH+1
        sta     <ms_y
        lda     #MK_F_SIT_DOWN
        jsr     mspr
hmr2     inc     <tmp4+1
        lda     <tmp4+1
        cmpa    #5
        blo     hmr1
        jsr     drawbays
        puls    d
        std     <bpage
        ldd     #4              ; row 2, on every page
        jmp     mkdirty

; homeclr: the homes' image as it starts (no frogs home)
homeclr lda     #XRAMI>>16
        ldx     #(XRAMI+HOMEIMG-OBJB)&$FFFF
        ldu     #HOMEIMG
        ldy     #RB
        jsr     xget
        ldd     #4
        jmp     mkdirty
