; ===========================================================================
; title.asm -- the screens between: the title, the things carried, the end
; of a life (CONTINUE, SAVE, QUIT) and the end of the game; the caves'
; people and their words; the saving
;
; These pages are all RG6, seen as artifact colours (black, blue, orange,
; white), as the status lines are: the band table SPLHT keeps that mode
; for the whole field.  Each is drawn whole once on each page (picture,
; through txtdraw, when roomver moves on).
; ===========================================================================
SPLHT   fcb     M_HUD,262-192+PTOP-1,M_HUD,189+1-PTOP,0

; ginit: what is kept from game to game
ginit   ldd     #$ACE1
        std     <seed
        ldd     #BG1            ; the two background buffers
        std     <xbase
        ldd     #BG2
        std     <xnew
        lda     #$FF            ; no tile set in TILES yet
        sta     <tset
        rts

; topage: the page drawn by X, from the next picture on
topage  stx     <txtdraw
        lda     #SC_TEXT
        sta     <scrmode
        ldx     #SPLHT
        stx     <sptab
        clr     <textn
        inc     <roomver
        rts

; clrbp: the back page cleared to black
clrbp   ldx     <bpage
        jmp     clrpage

; wline: the string X centred on line B, in the small face, colour A
wline   sta     <tcol
        clr     <tbg
        tfr     x,u
        jmp     ctext
; bline: likewise in the big face
bline   sta     <tcol
        clr     <tbg
        tfr     x,u
        jmp     cbtext

; ---------------------------------------------------------------------------
; the title
totitle lda     #GS_TITLE
        sta     <gstate
        ldx     #p_title
        jsr     topage
        lda     #MU_TITLE
        jmp     music
p_title jsr     clrbp
        lda     #C_ORA
        ldb     #14
        ldx     #s_title
        jsr     bline
        lda     #C_BLU
        ldb     #34
        ldx     #s_sub
        jsr     wline
        jsr     mix
        ldy     #STORY          ; the story
        ldb     #50
pt_1    ldx     ,y++
        beq     pt_2
        pshs    b,y
        lda     #C_WHT
        jsr     wline
        puls    b,y
        addb    #9
        bra     pt_1
pt_2    jsr     mix
        lda     #C_ORA
        ldb     #118
        ldx     #s_keys1
        jsr     wline
        lda     #C_ORA
        ldb     #127
        ldx     #s_keys2
        jsr     wline
        lda     #C_WHT
        ldb     #146
        ldx     #s_new
        jsr     wline
        tst     <svok
        beq     pt_3
        lda     #C_WHT
        ldb     #156
        ldx     #s_cont
        jsr     wline
pt_3    lda     #C_BLU
        ldb     #180
        ldx     #s_copy
        jmp     wline
STORY   fdb     s_st1,s_st2,s_st3,s_st4,s_st5,s_st6,0

r_title lda     <ca_            ; SPACE: a new game
        beq     rt1
        clr     <svok
        jmp     newgame
rt1     lda     <cm_            ; ENTER: the saved game (or the last)
        beq     rt9
        tst     <svok
        beq     rt9
        jmp     newgame
rt9     rts

; ---------------------------------------------------------------------------
; the things carried: the item on B chosen
tomenu  lda     #GS_MENU
        sta     <gstate
        clr     <kmc
        ldx     #p_menu
        jmp     topage
p_menu  jsr     clrbp
        lda     #C_ORA
        ldb     #10
        ldx     #s_inv
        jsr     wline
        lda     #C_WHT          ; the sword
        ldb     #26
        ldx     #s_nosw
        lda     items
        bita    #IB_SWORD|IB_WSWD
        beq     pm1
        ldx     #s_sword
        bita    #IB_WSWD
        beq     pm1
        ldx     #s_wsword
pm1     lda     #C_WHT
        jsr     wline
        lda     #C_BLU
        ldb     #44
        ldx     #s_bfor
        jsr     wline
        lda     #1              ; the three for B, those carried
        sta     <kk
pm2     ldb     <kk
        ldx     #BBIT-1
        lda     b,x
        bita    items
        beq     pm4
        lda     #C_BLU
        cmpb    bsel
        bne     pm3
        lda     #C_WHT
pm3     pshs    a
        aslb
        ldx     #BNAME-2
        ldx     b,x
        ldb     <kk
        lda     #10
        mul
        addb    #46
        puls    a
        jsr     wline
pm4     inc     <kk
        lda     <kk
        cmpa    #4
        blo     pm2
        jsr     mix
        lda     #C_ORA          ; the shards
        ldb     #96
        ldx     #s_shards
        jsr     wline
        ldb     #108
        lda     #13
        jsr     rowadr2
        lda     #1
        sta     <kk
pm5     lda     shards
        ldb     #FR_HSHD0
        bita    <kk
        beq     pm6
        ldb     #FR_HSHD
pm6     pshs    x
        jsr     hicon
        puls    x
        leax    2,x
        asl     <kk
        lda     <kk
        cmpa    #8
        blo     pm5
        lda     #C_BLU
        ldb     #160
        ldx     #s_mhelp1
        jsr     wline
        lda     #C_BLU
        ldb     #170
        ldx     #s_mhelp2
        jmp     wline
BBIT    fcb     IB_RANG,IB_BOMBS,IB_BOW
BNAME   fdb     s_rang,s_bombs,s_bow

r_menu  lda     <cm_            ; ENTER (or the sword): back
        ora     <ca_
        beq     rm1
        jmp     toplay
rm1     lda     <cy_            ; up or down: the next carried
        beq     rm9
        sta     <kk2
        lda     #3
        sta     <tmp
rm2     lda     bsel
        adda    <kk2
        bne     rm3
        lda     #3
rm3     cmpa    #4
        blo     rm4
        lda     #1
rm4     sta     bsel
        ldx     #BBIT-1
        ldb     a,x
        bitb    items
        bne     rm5
        dec     <tmp
        bne     rm2
        clr     bsel            ; (none carried)
rm5     inc     <roomver
        inc     <hudver
        lda     #FX_TEXT
        jsr     sfx
rm9     rts

; ---------------------------------------------------------------------------
; the end of a life
toover  lda     #GS_OVER
        sta     <gstate
        clr     <menus
        clr     <ovmsg
        clr     <ovmsg+1
        ldx     #p_over
        jsr     topage
        lda     #MU_OVER
        jmp     music
p_over  jsr     clrbp
        lda     #C_ORA
        ldb     #40
        ldx     #s_over
        jsr     bline
        clr     <kk
po1     ldb     <kk
        lda     #C_BLU
        cmpb    <menus
        bne     po2
        lda     #C_WHT
po2     pshs    a
        aslb
        ldx     #OVNAME
        ldx     b,x
        ldb     <kk
        lda     #14
        mul
        addb    #90
        puls    a
        jsr     wline
        inc     <kk
        lda     <kk
        cmpa    #3
        blo     po1
        ldx     <ovmsg
        beq     po9
        lda     #C_ORA
        ldb     #150
        jmp     wline
po9     rts
OVNAME  fdb     s_cont2,s_save,s_quit

r_over  lda     <cy_
        beq     ro2
        adda    <menus
        bpl     ro1
        lda     #2
ro1     cmpa    #3
        blo     ro1a
        clra
ro1a    sta     <menus
        inc     <roomver
        lda     #FX_TEXT
        jmp     sfx
ro2     lda     <ca_
        ora     <cm_
        beq     ro9
        lda     <menus
        beq     contgame
        cmpa    #1
        beq     ro5
        lda     #1              ; QUIT: the title (the game kept to go on with)
        sta     <svok
        jmp     totitle
ro5     jsr     dosave          ; SAVE
        ldx     #s_saved
        lda     >sverr
        beq     ro6
        ldx     #s_nosave
ro6     stx     <ovmsg
        inc     <roomver
ro9     rts

; contgame: on again from the start of the land, three hearts at most
contgame lda    #STARTS
        sta     lscrn
        lda     #60
        sta     lentx
        lda     #120
        sta     lenty
        lda     #1
        sta     <svok
        jsr     newgame
        lda     hpmax
        cmpa    #6
        bls     cg_1
        lda     #6
cg_1    sta     hp
        rts

; ---------------------------------------------------------------------------
; the end of the game: the Shadow King is gone
toend   lda     #GS_END
        sta     <gstate
        ldx     #p_end
        jsr     topage
        lda     #MU_TITLE
        jmp     music
p_end   jsr     clrbp
        lda     #C_ORA
        ldb     #30
        ldx     #s_end0
        jsr     bline
        ldy     #ENDT
        ldb     #70
pe1     ldx     ,y++
        beq     pe2
        pshs    b,y
        lda     #C_WHT
        jsr     wline
        puls    b,y
        addb    #10
        bra     pe1
pe2     lda     #C_BLU
        ldb     #170
        ldx     #s_endk
        jmp     wline
ENDT    fdb     s_end1,s_end2,s_end3,s_end4,0
r_end   lda     <ca_
        ora     <cm_
        beq     re9
        lda     #1
        sta     <svok
        jmp     totitle
re9     rts

; ---------------------------------------------------------------------------
; a cave: its person, their words, the things laid out (and their prices)
cavein  ldb     <cnum
        decb
        stb     <ckind
        ldx     #CFLAGS         ; taken already (the shop and the fairy are
        lda     b,x             ;   always there)
        beq     cv1
        ldx     #CAVEREP
        lda     b,x
        bne     cv1
        rts
cv1     ldx     #CNPC
        lda     b,x
        beq     cv2
        pshs    a
        jsr     newact
        puls    a
        bcs     cv2
        sta     A_SP,y
        lda     #AT_NPC
        sta     A_T,y
        lda     #60
        sta     A_X,y
        lda     #PTOP+30
        sta     A_Y,y
cv2     ldb     <ckind          ; the words
        aslb
        aslb
        ldx     #CTXT
        abx
        ldu     ,x
        stu     <textp
        ldu     2,x
        stu     <textq
        ldu     <textp
        ldb     #PTOP+6
        jsr     tcentre
        stx     <textx
        lda     #1
        sta     <textn
        sta     <textt
        lda     <ckind          ; the blade of light: for five hearts only
        cmpa    #3
        bne     cv3
        lda     hpmax
        cmpa    #10
        blo     cv9
cv3     ldb     <ckind          ; the things
        aslb
        ldx     #CGOODS
        ldx     b,x
        lda     ,x+
        sta     <kk2
        lda     <kk2            ; their places: one, two or three across
        ldu     #GSTART-1
        lda     a,u
        ldu     #GPOS
        leau    a,u
cv4     lda     ,x+             ; IT
        ldb     ,x+             ; its price
        pshs    x,u
        std     <tmp
        jsr     newact
        bcs     cv8
        lda     #AT_THING
        sta     A_T,y
        lda     <tmp
        sta     A_K,y
        ldx     #ITSPR-1
        lda     a,x
        sta     A_SP,y
        ldb     <tmp+1
        stb     A_P,y
        bne     cv5
        ldx     #CAVEREP        ; free: taken for good (but the fairy)
        ldb     <ckind
        lda     b,x
        bne     cv5
        inc     A_ST,y
cv5     ldu     2,s
        lda     ,u
        sta     A_X,y
        lda     #PTOP+70
        sta     A_Y,y
        lda     A_P,y           ; its price under it
        beq     cv8
        jsr     price
cv8     puls    x,u
        leau    1,u
        dec     <kk2
        bne     cv4
cv9     rts
; the things' places: by how many (one: the middle; two; three)
GPOS    fcb     56,44,68,32,56,80
GSTART  fcb     0,1,3

; price: price A drawn into the background under thing Y
price   ldx     #TBUF
        clrb
pr_1    cmpa    #10
        blo     pr_2
        suba    #10
        incb
        bra     pr_1
pr_2    addb    #C_0
        stb     ,x+
        adda    #C_0
        sta     ,x+
        lda     #$FF
        sta     ,x
        ldb     #PTOP+88
        lda     #32
        mul
        addd    <xbase
        tfr     d,x
        lda     A_X,y
        lsra
        lsra
        leax    a,x
        lda     #P_YEL
        sta     <tcol
        lda     #P_BLU
        sta     <tbg
        ldu     #TBUF
        jsr     stext
        inc     <roomver
        rts
; clrprice: the prices rubbed out (the floor is blue)
clrprice ldb    #PTOP+88
        lda     #32
        mul
        addd    <xbase
        tfr     d,x
        ldb     #80             ; five lines of 32
        ldu     #P_BLU*257
cp_1    stu     ,x++
        decb
        bne     cp_1
        inc     <roomver
        rts

; tcentre: X at string U centred on line B of the background
tcentre jsr     slen
        nega
        adda    #32
        lsra
        pshs    a
        lda     #32
        mul
        addd    <xbase
        addb    ,s+
        adca    #0
        tfr     d,x
        rts

; typetext: a cave's words, a letter every few steps, into the background
typetext lda    <textn
        beq     ty9
        dec     <textt
        bne     ty9
        lda     #3
        sta     <textt
        ldu     <textp
        lda     ,u+
        cmpa    #$FF
        beq     ty5
        stu     <textp
        tsta
        beq     ty2
        pshs    a
        lda     #FX_TEXT
        jsr     sfx
        puls    a
ty2     sta     TBUF
        lda     #$FF
        sta     TBUF+1
        lda     #P_YEL
        sta     <tcol
        lda     #P_BLU
        sta     <tbg
        ldx     <textx
        ldu     #TBUF
        jsr     stext
        ldx     <textx
        leax    1,x
        stx     <textx
        inc     <roomver
ty9     rts
ty5     lda     <textn          ; the line's end: the next, or done
        cmpa    #2
        beq     ty6
        inc     <textn
        ldu     <textq
        stu     <textp
        ldb     #PTOP+16
        jsr     tcentre
        stx     <textx
        rts
ty6     clr     <textn
        rts

; ---------------------------------------------------------------------------
; dosave: the game onto the disk: Disk BASIC's machine back for DSKCON (the
; ROM in, its interrupt, its direct page), then the game's again
dosave  orcc    #$50
        ldx     <sptab          ; (the page's bands, kept)
        pshs    x
        jsr     svprep          ; (the sector made while the RAM is all RAM)
        lda     >VSAVE+13       ; BASIC's PIA settings and interrupt jump
        sta     PIA0CA
        lda     >VSAVE+14
        sta     PIA0CB
        lda     PIA0B
        ldx     #VSAVE
        ldu     #$010C
        ldb     #13
dsv1    lda     ,x+
        sta     ,u+
        decb
        bne     dsv1
        sta     $FFDE           ; SAM TY off: the ROMs in
        clra
        tfr     a,dp
        andcc   #$AF
        jsr     svwrite
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        sta     $FFDF           ; RAM everywhere again
        clr     $FF40
        jsr     setup
        puls    x
        stx     <sptab
        jsr     fscal
        andcc   #$EF
        rts
