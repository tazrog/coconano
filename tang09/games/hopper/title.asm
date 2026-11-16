; ===========================================================================
; title.asm -- the title, the hall of fame, a new name for it, and the
; colours
;
; The title is the playfield itself, its lanes running, with the game's
; name over the road; it takes turns with the hall of fame, the ten best
; with their initials, kept on the disk.  A game good enough for it asks
; for three initials and writes the table back to the disk.
; ===========================================================================

; ginit: things kept from game to game
ginit   ldd     HSTAB           ; the hi-score: the table's best
        std     <hiscore
        lda     HSTAB+2
        sta     <hiscore+2
        ldd     #$ACE1
        std     <seed
        lda     #9
        sta     <swimt
        rts

; totitle: the title, its tune
totitle lda     #GS_TITLE
        sta     <gstate
        ldd     #0
        std     <gtim
        std     <dmsg
        std     <dmsg2
        clr     <fon
        lda     #1
        sta     <level
        jsr     laneinit
        clr     <fly
        clr     <croch
        ldx     #homes
        ldb     #5
tt1     clr     ,x+
        decb
        bne     tt1
        jsr     homeredo
        ldd     #$FFFF
        jsr     mkdirty
        lda     #MU_TITLE
        jmp     music

; tohof: the hall of fame (the title's tune goes on)
tohof   lda     #GS_HOF
        sta     <gstate
        ldd     #0
        std     <gtim
        jmp     pgreset

; r_hof: the hall of fame, ten seconds, then the title; fire starts a game
r_hof   ldd     <gtim
        cmpd    #10*60
        lbhs    totitle
        tst     <cfire
        lbne    gostart
        rts

; gostart: a game, on the sticks if a stick's button started it
gostart clr     <joymode
        tst     <kbtn
        beq     gs1
        inc     <joymode
gs1     jmp     newgame

; hofend: the game over: a name for the hall of fame if it is good enough,
; else the hall of fame as it is
hofend  jsr     hsrank
        cmpa    #HS_N
        lbhs    tohof
        sta     <hsr
        lda     #GS_INIT
        sta     <gstate
        ldd     #0
        std     <gtim
        clr     <ipos
        clr     <irep
        lda     #1              ; "A", "A", "A"
        sta     <ini
        sta     <ini+1
        sta     <ini+2
        jmp     pgreset

; hsrank: A, where the score would go in the table (HS_N: nowhere)
hsrank  ldx     #HSTAB
        clra
hr1     ldb     <score
        cmpb    ,x
        bhi     hr9
        blo     hr2
        ldb     <score+1
        cmpb    1,x
        bhi     hr9
        blo     hr2
        ldb     <score+2
        cmpb    2,x
        bhi     hr9
hr2     leax    HS_SZ,x
        inca
        cmpa    #HS_N
        blo     hr1
hr9     rts

; r_init: the initials: up and down change the letter (held, it runs on),
; fire takes it
r_init  lda     <cdir           ; held up or down: the letter on, now and then
        cmpa    #0
        beq     in0
        cmpa    #2
        beq     in0
        clr     <irep
        bra     in4
in0     tst     <irep
        beq     in1
        dec     <irep
        bra     in4
in1     ldb     #8
        stb     <irep
        ldx     #ini
        ldb     <ipos
        abx
        ldb     ,x
        tsta
        bne     in2
        incb                    ; up: on a letter
        cmpb    #27
        blo     in1a
        clrb
        bra     in1a
in2     decb                    ; down: back a letter (space before A)
        bpl     in1a
        ldb     #26
in1a    stb     ,x
        jsr     pgreset
in4     lda     <cfire
        beq     in9
        inc     <ipos
        jsr     pgreset
        lda     <ipos
        cmpa    #3
        blo     in9
        jsr     hsput           ; all three: into the table, onto the disk
        jsr     savehs
        jmp     tohof
in9     rts

; hsput: the score and the initials into the table at rank hsr
hsput   lda     #HS_N-1         ; those below it down one
        ldb     #HS_SZ
        mul
        addd    #HSTAB
        tfr     d,u             ; U: the last entry
        lda     <hsr
        ldb     #HS_SZ
        mul
        addd    #HSTAB
        std     <tmp
hp1     cmpu    <tmp
        bls     hp2
        ldb     #HS_SZ
hp1a    lda     -HS_SZ,u
        sta     ,u+
        decb
        bne     hp1a
        leau    -2*HS_SZ,u
        bra     hp1
hp2     ldx     <tmp
        ldd     <score
        std     ,x
        lda     <score+2
        sta     2,x
        ldd     <ini
        std     3,x
        lda     <ini+2
        sta     5,x
        rts

; savehs: the hall of fame onto the disk.  For it the machine goes back to
; being Disk BASIC's for a moment: its ROM, its direct page, its interrupt
; (DSKCON's motor timer); then the game's again.
savehs  tst     hs_trk
        beq     sv9
        orcc    #$50
        jsr     sndinit
        lda     #SILB
        sta     DAC
        ldx     #s_save
        jsr     tscreen
        ldx     #VSAVE          ; BASIC's interrupt jump back
        ldu     #$010C
        ldb     #13
sv1     lda     ,x+
        sta     ,u+
        decb
        bne     sv1
        lda     #$34            ; BASIC's PIAs: no HS interrupt, FS on
        sta     PIA0CA
        lda     #$37
        sta     PIA0CB
        sta     $FFDE           ; SAM TY: the ROM back
        clra
        tfr     a,dp
        andcc   #$AF
        jsr     hswrite
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        sta     $FFDF           ; RAM everywhere again
        clr     $FF40
        jsr     setup           ; the game's screens, sound and interrupt
        andcc   #$EF
        jsr     fscal
sv9     rts

; ---------------------------------------------------------------------------
; the pictures of these screens
; drawtitle: the title, in a box over the road
drawtitle ldx   <bpage
        leax    9*RB,x
        lda     #5
        sta     <tmp4
dt1     pshs    x
        clra
        jsr     fillrow
        puls    x
        leax    RB,x
        dec     <tmp4
        bne     dt1
        clr     <tx_bg
        lda     #$FF
        sta     <tx_c
        lda     #9*12+2
        sta     <tx_y
        ldx     #s_title
        jsr     ctxt
        lda     #$AA
        jsr     artcol
        sta     <tx_c
        lda     #9*12+13
        sta     <tx_y
        ldx     #s_nano
        jsr     ctxt
        lda     #$FF
        sta     <tx_c
        lda     #9*12+26
        sta     <tx_y
        ldx     #s_press
        jsr     ctxt
        lda     #$55
        jsr     artcol
        sta     <tx_c
        lda     #9*12+37
        sta     <tx_y
        ldx     #s_swap
        jsr     ctxt
        lda     #$AA
        jsr     artcol
        sta     <tx_c
        lda     #9*12+48
        sta     <tx_y
        ldx     #s_ver
        jmp     ctxt

; hofdraw: the hall of fame, a whole page in the artifact colours
hofdraw ldx     #ARTTAB
        stx     <sptab
        ldx     <bps
        lda     PS_SCR,x
        cmpa    #SC_HOF
        beq     hd9
        lda     #SC_HOF
        sta     PS_SCR,x
        ldd     #$FFFF          ; (the playfield's rows all to draw, after)
        std     PS_DIRTY,x
        jsr     clrbpage
        clr     <tx_bg
        lda     #$AA
        jsr     artcol
        sta     <tx_c
        lda     #8
        sta     <tx_y
        ldx     #s_hof
        jsr     ctxt
        lda     #$FF
        sta     <tx_c
        clr     <hsr            ; (the line)
        ldu     #HSTAB
hd1     pshs    u
        lda     <hsr            ; the rank, two digits
        inca
        jsr     bin2
        ldx     #MSGBUF
        lda     <tmp3
        cmpa    #C_0
        bne     hd2
        lda     #C_SP
hd2     sta     ,x+
        lda     <tmp3+1
        sta     ,x+
        lda     #C_SP
        sta     ,x+
        sta     ,x+
        ldu     ,s              ; the initials
        lda     3,u
        sta     ,x+
        lda     4,u
        sta     ,x+
        lda     5,u
        sta     ,x+
        lda     #C_SP
        sta     ,x+
        sta     ,x+
        ldb     #3              ; the score
hd3     lda     ,u
        lsra
        lsra
        lsra
        lsra
        adda    #C_0
        sta     ,x+
        lda     ,u+
        anda    #15
        adda    #C_0
        sta     ,x+
        decb
        bne     hd3
        lda     #$FF
        sta     ,x
        lda     <hsr
        ldb     #14
        mul
        addb    #28
        stb     <tx_y
        ldx     #MSGBUF
        jsr     ctxt
        jsr     mix
        puls    u
        leau    HS_SZ,u
        inc     <hsr
        lda     <hsr
        cmpa    #HS_N
        blo     hd1
        lda     #$55
        jsr     artcol
        sta     <tx_c
        lda     #176
        sta     <tx_y
        ldx     #s_press
        jsr     ctxt
hd9     rts

; initdraw: a new name for the hall of fame: the three initials, the one
; being chosen in orange
initdraw ldx    #ARTTAB
        stx     <sptab
        ldx     <bps
        lda     PS_SCR,x
        cmpa    #SC_INIT
        beq     id9
        lda     #SC_INIT
        sta     PS_SCR,x
        ldd     #$FFFF
        std     PS_DIRTY,x
        jsr     clrbpage
        clr     <tx_bg
        lda     #$FF
        sta     <tx_c
        lda     #30
        sta     <tx_y
        ldx     #s_great
        jsr     ctxt
        lda     #44
        sta     <tx_y
        ldx     #s_enter
        jsr     ctxt
        lda     #$55
        jsr     artcol
        sta     <tx_c
        lda     #140
        sta     <tx_y
        ldx     #s_ihelp1
        jsr     ctxt
        lda     #154
        sta     <tx_y
        ldx     #s_ihelp2
        jsr     ctxt
        clr     <tx_k           ; the initials, a cell apart
        lda     #90
        sta     <tx_y
id1     lda     <tx_k
        cmpa    <ipos
        bne     id2
        lda     #$AA
        jsr     artcol
        bra     id3
id2     lda     #$FF
id3     sta     <tx_c
        lda     <tx_k
        asla
        asla
        adda    #11
        sta     <tx_x
        ldx     #ini
        ldb     <tx_k
        lda     b,x
        sta     MSGBUF
        lda     #$FF
        sta     MSGBUF+1
        ldx     #MSGBUF
        lda     <tx_k
        pshs    a
        jsr     txt
        puls    a
        sta     <tx_k
        inc     <tx_k
        lda     <tx_k
        cmpa    #3
        blo     id1
id9     rts

; clrbpage: the page being drawn, all black
clrbpage ldx    <bpage
        clra
        ldb     #16
        stb     <tmp4+1
cb1     pshs    x
        clra
        jsr     fillrow
        jsr     mix
        puls    x
        leax    RB,x
        dec     <tmp4+1
        bne     cb1
        rts

; ---------------------------------------------------------------------------
; swapcol: blue and orange swapped (for a Nano set to artifact phase B):
; in the road's things, in the frog's road pictures, in the text's colours
swapcol lda     <phase
        eora    #1
        sta     <phase
        ldx     #OBJT           ; the road's things (the first five pictures)
        ldb     #5
sw1     pshs    b,x
        ldu     ,x              ; their bytes: four places of rows
        lda     2,x
        ldb     #40
        mul
        tfr     d,y
        ldx     #SWAPTAB
sw2     ldb     ,u
        lda     b,x             ; (SWAPTAB: centred, b signed)
        sta     ,u+
        leay    -1,y
        bne     sw2
        puls    b,x
        leax    4,x
        decb
        bne     sw1
        ldx     #MSKT           ; the masked pictures' road band: their data
        stx     <tmp3           ;   bytes (each pair's second)
sw3     ldx     <tmp3
        cmpx    #MSKTEND
        bhs     sw8
        ldd     2,x             ; nb, h: a block is nb x 2 x h
        lda     2,x
        asla
        ldb     3,x
        mul
        stb     <tmp4           ; a block
        lda     #8              ; the band's four blocks start 8 blocks in
        mul
        addd    ,x
        std     <tmp2
        lda     #4              ; four blocks: its bytes
        ldb     <tmp4
        mul
        std     <tmp4
        ldu     #MBUF2
        clr     XM0
        ldd     <tmp2
        std     XM1
        ldy     <tmp4
sw4     lda     XMD
        sta     ,u+
        leay    -1,y
        bne     sw4
        ldu     #MBUF2+1
        ldy     <tmp4
        ldx     #SWAPTAB
sw5     ldb     ,u
        lda     b,x
        sta     ,u++
        leay    -2,y
        bne     sw5
        ldu     #MBUF2
        clr     XM0
        ldd     <tmp2
        std     XM1
        ldy     <tmp4
sw6     lda     ,u+
        sta     XMD
        leay    -1,y
        bne     sw6
        ldx     <tmp3
        leax    4,x
        stx     <tmp3
        bra     sw3
sw8     ldd     #$FFFF
        jsr     mkdirty
        jmp     pgreset
