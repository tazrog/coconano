; ===========================================================================
; title.asm -- the title, the hall of fame, a new name for it, and the
; picture
;
; The title is the game itself with the car driving on its own (autop),
; the name in the score lines; it takes turns with the hall of fame, the
; eight best with their initials, kept on the disk.  A game good enough
; for it asks for three initials and writes the table back to the disk.
; ===========================================================================

; ginit: things kept from game to game
ginit   ldd     HSTAB           ; the hi-score: the table's best
        std     <hiscore
        lda     HSTAB+2
        sta     <hiscore+2
        ldd     #$ACE1
        std     <seed
        rts

; totitle: the title, the car driving itself
totitle lda     #GS_TITLE
        sta     <gstate
        ldd     #0
        std     <gtim
        std     <msgt
        clr     <qual
        jsr     trkstart
        jsr     carsq
        jsr     hudtitle
        jmp     pgreset

; r_title: the title, 25 seconds, then the hall of fame; a start starts a game
r_title jsr     autop
        jsr     player
        jsr     advance
        jsr     carsmove
        jsr     signhit
        clr     <eamp
        jsr     engine
        lda     <gtim+1         ; PRESS SPACE, blinking
        anda    #63
        bne     rt1
        ldx     #s_press1
        ldu     #s_press2
        ldd     #32
        jsr     setmsg
rt1     tst     <cstart
        lbne    gostart
        ldd     <gtim
        cmpd    #25*60
        lbhs    tohof
        rts

; tohof: the hall of fame
tohof   lda     #GS_HOF
        sta     <gstate
        ldd     #0
        std     <gtim
        std     <msgt
        clr     <eamp
        jmp     pgreset

; r_hof: the hall of fame, ten seconds, then the title; a start starts a game
r_hof   ldd     <gtim
        cmpd    #10*60
        lbhs    totitle
        tst     <cstart
        lbne    gostart
        rts

; gostart: a game, on the stick if its button started it
gostart clr     <joymode
        tst     <kbtn
        beq     gs1
        inc     <joymode
gs1     jsr     pgreset
        jmp     newgame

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
        std     <msgt
        clr     <ipos
        clr     <eamp
        lda     #1              ; "A", "A", "A"
        sta     <ini
        sta     <ini+1
        sta     <ini+2
        jmp     pgreset

; hsrank: the rank (0-7) the score would take, in A (HS_N: none)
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

; r_init: the initials: left and right change the letter (held, it runs
; on), the space bar or the button takes it
r_init  ldx     #ini
        ldb     <ipos
        abx
        lda     <cleft
        bne     in1
        lda     <csteer         ; held: on a letter every 12 fields
        bpl     in2
        ldb     <gtim+1
        andb    #15
        cmpb    #11
        bne     in3
in1     lda     ,x              ; back a letter (space before A)
        deca
        bpl     in1a
        lda     #26
in1a    sta     ,x
        jsr     pgreset
        bra     in3
in2     tst     <cright
        bne     in2a
        tsta
        beq     in3
        ldb     <gtim+1
        andb    #15
        cmpb    #11
        bne     in3
in2a    lda     ,x
        inca
        cmpa    #27
        blo     in2b
        clra
in2b    sta     ,x
        jsr     pgreset
in3     tst     <cstart
        beq     in9
        inc     <ipos
        jsr     pgreset
        lda     <ipos
        cmpa    #3
        blo     in9
        jsr     hsput           ; all three: into the table, onto the disk
        jsr     savehs
        jsr     ginit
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
; picture: the page for this step
picture lda     <gstate
        cmpa    #GS_HOF
        lbeq    hofdraw
        cmpa    #GS_INIT
        lbeq    initdraw
        ldx     <bps            ; a page that held a whole-page screen: the
        ldd     #SPLTAB
        std     PS_SPT,x
        lda     PS_BGX,x        ;   sky back
        cmpa    #$FD
        blo     pi1
        jsr     skyclr
pi1     jsr     drawhud
        jsr     drawpan
        jsr     drawroad
        jsr     mkobjs
        jsr     drawobjs
        jsr     drawcar
        jmp     drawmsg

; skyclr: the score lines and the sky, cyan
skyclr  ldx     <bpage
        leau    PANROW*32,x
        ldd     #$5555
sk1     std     ,x++
        pshs    u
        cmpx    ,s++
        bne     sk1
        rts

; blue: the page all blue (the whole-page screens), and the score lines
; and the mountains to draw again after
blue    ldx     <bps
        leau    PS_HUD,x
        ldb     #32
        lda     #$FF
bl0     sta     ,u+
        decb
        bne     bl0
        ldx     <bpage
        leau    PGSIZE,x
        ldd     #$AAAA
bl1     std     ,x++
        std     ,x++
        std     ,x++
        std     ,x++
        pshs    u
        cmpx    ,s++
        bne     bl1
        jmp     mix

; hofdraw: the hall of fame, the whole page in colour set 0
hofdraw ldx     <bps
        ldd     #ALLS0
        std     PS_SPT,x
        lda     PS_BGX,x
        cmpa    #$FE
        beq     hd9
        ldd     #$FEFE
        std     PS_BGX,x
        jsr     blue
        ldd     #$FFAA          ; red on blue
        std     <tx_fg
        lda     #4
        ldx     #s_hof
        jsr     ctxt
        ldd     #$55AA          ; yellow
        std     <tx_fg
        clr     <hsr            ; (the line)
        ldu     #HSTAB
hd1     pshs    u
        ldx     #TBUF           ; "n  ABC  000000"
        lda     <hsr
        inca
        adda    #C_0
        sta     ,x+
        lda     #C_SP
        sta     ,x+
        sta     ,x+
        ldd     3,u
        std     ,x++
        lda     5,u
        sta     ,x+
        lda     #C_SP
        sta     ,x+
        sta     ,x+
        pshs    x
        tfr     u,x
        puls    u
        jsr     bcd6
        lda     #$FF
        sta     ,u
        lda     <hsr
        ldb     #9
        mul
        addb    #16
        tfr     b,a
        ldx     #TBUF
        jsr     ctxt
        jsr     mix
        puls    u
        leau    HS_SZ,u
        inc     <hsr
        lda     <hsr
        cmpa    #HS_N
        blo     hd1
        ldd     #$00AA          ; green
        std     <tx_fg
        lda     #89
        ldx     #s_hofp
        jsr     ctxt
hd9     rts

; initdraw: a new name for the hall of fame: the three initials, the one
; being chosen in red
initdraw ldx    <bps
        ldd     #ALLS0
        std     PS_SPT,x
        lda     PS_BGX,x
        cmpa    #$FD
        beq     id9
        ldd     #$FDFD
        std     PS_BGX,x
        jsr     blue
        ldd     #$55AA
        std     <tx_fg
        lda     #14
        ldx     #s_great
        jsr     ctxt
        lda     #26
        ldx     #s_enter
        jsr     ctxt
        ldd     #$00AA
        std     <tx_fg
        lda     #70
        ldx     #s_ih1
        jsr     ctxt
        lda     #80
        ldx     #s_ih2
        jsr     ctxt
        clr     <tmp4           ; the initials, a cell apart
id1     ldd     #$55AA
        lda     <tmp4
        cmpa    <ipos
        bne     id2
        ldd     #$FFAA
        bra     id3
id2     ldd     #$55AA
id3     std     <tx_fg
        jsr     settx
        lda     <tmp4
        ldb     #4
        mul
        addb    #10
        ldx     <bpage
        leax    46*32,x
        abx
        ldu     #ini
        lda     <tmp4
        lda     a,u
        jsr     dchar
        inc     <tmp4
        lda     <tmp4
        cmpa    #3
        blo     id1
id9     rts
