; ===========================================================================
; title.asm -- the screens between: the title and its score table, the hall
; of fame, the start, the game's end, initials, and the hall of fame saved
;
; Each is a text page: newtext names the routine that lays it out, and every
; page is laid out afresh the next time it is drawn (draw.asm's PS_SCR).
; ===========================================================================
TPAGE_T equ     240             ; steps each title page shows (8 seconds)

; newtext: the screen laid out by X from now on (its moving parts by U)
newtext stx     <scrdraw
        stu     <scrtick
        inc     <scrseq
        lda     <scrseq
        cmpa    #SCR_TEXT
        bhs     nt1
        lda     #SCR_TEXT
        sta     <scrseq
nt1     sta     <scr
        rts
notick  rts

; ginit: what lasts from game to game
ginit   ldd     #$ACE1
        std     <seed
        clr     <phase
        jsr     setcol
        clr     <joymode
        rts

; totitle: the title pages, round and round
totitle lda     #GS_TITLE
        sta     <gstate
        clr     <tpage
        ldd     #TPAGE_T
        std     <gtim
        jsr     sndstop
        clr     <plon
tt1     ldx     #t_draw
        ldu     #notick
        jmp     newtext

; r_title: a game started by a stick's button (the stick plays it) or the
; space bar (the keys do); C swaps blue and orange
r_title lda     <kbtn
        beq     rt1
        lda     #1
        sta     <joymode
        bra     rtgo
rt1     lda     <cfire
        beq     rt2
        clr     <joymode
        bra     rtgo
rt2     lda     <cswap
        beq     rt3
        lda     <phase
        eora    #1
        sta     <phase
        jsr     setcol
        jsr     swapspr
        bra     tt1
rt3     ldd     <gtim
        subd    #1
        std     <gtim
        bne     rt9
        ldd     #TPAGE_T
        std     <gtim
        lda     <tpage
        eora    #1
        sta     <tpage
        bra     tt1
rt9     rts
rtgo    clr     <kfc            ; (the press that started it fires nothing)
        jsr     newgame
        ; fall into tostart

; tostart: PLAYER ONE and the start's tune
tostart lda     #GS_START
        sta     <gstate
        ldd     #110            ; the tune's length, and a little
        std     <gtim
        clra
        jsr     sloop
        lda     #SN_START
        jsr     snd
        ldx     #s_draw
        ldu     #notick
        jmp     newtext

; toover: the game's end
toover  lda     #GS_OVER
        sta     <gstate
        ldd     #90
        std     <gtim
        jsr     sndstop
        clr     <plon
        ldx     #o_draw
        ldu     #notick
        jmp     newtext

r_over  ldd     <gtim
        subd    #1
        std     <gtim
        bne     ro9
        jsr     hsrank          ; good enough for the hall of fame?
        cmpa    #HS_N
        lbhs    totitle
        sta     <hsr
        lda     #GS_INIT
        sta     <gstate
        clr     <ipos
        clr     <irep
        lda     #1              ; "A", "A", "A"
        sta     <ini
        sta     <ini+1
        sta     <ini+2
        jmp     itext
ro9     rts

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
r_init  lda     <cy_
        beq     in3
        tst     <irep
        beq     in1
        dec     <irep
        bra     in4
in1     lda     #5
        sta     <irep
        ldx     #ini
        ldb     <ipos
        abx
        lda     ,x
        tst     <cy_
        bmi     in2
        deca                    ; down: back a letter (space before A)
        bpl     in1a
        lda     #26
in1a    sta     ,x
        jmp     itext
in2     inca                    ; up: on a letter
        cmpa    #27
        blo     in1a
        clra
        bra     in1a
in3     clr     <irep
in4     lda     <cfire
        beq     in9
        inc     <ipos
        lda     <ipos
        cmpa    #3
        blo     itext
        jsr     hsput           ; all three: into the table, onto the disk
        jsr     savehs
        jmp     totitle
in9     rts
itext   ldx     #i_draw
        ldu     #notick
        jmp     newtext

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
        jsr     soundoff
        ldx     #s_save
        jsr     tscreen
        orcc    #$50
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
; colours: phase A, or B with blue and orange swapped
setcol  lda     <phase
        bne     sc1
        ldd     #$55AA          ; blue, orange
        std     <cblu
        clr     <xbank          ; the turned aliens' phase-A bank
        bra     sc2
sc1     ldd     #$AA55
        std     <cblu
        lda     #$80            ;   and their phase-B one
        sta     <xbank
sc2     lda     #$FF
        sta     <cwht
        jmp     starinit

; swapspr: blue and orange swapped in every compiled sprite's bytes and in
; their plain copies
swapspr ldx     #SPR_PL         ; the compiled routines' LDA # operands
        ldy     #SPR_PN
        ldu     #SWAPTAB+128    ; (B signed: the table's middle, B - 128)
ss1     ldd     ,x++
        pshs    x
        tfr     d,x
        ldb     ,x
        eorb    #$80
        lda     b,u
        sta     ,x
        puls    x
        leay    -1,y
        bne     ss1
        ldx     #SPR_D0         ; the bytes
ss2     ldb     ,x
        eorb    #$80
        lda     b,u
        sta     ,x+
        cmpx    #SPR_D1
        bne     ss2
        rts

; ---------------------------------------------------------------------------
; the pages' layouts
; t_draw: the title: the name, the mission, the score advance table
t_draw  lda     <tpage
        lbne    hof_draw
        lda     <cora           ; the name, tall
        sta     <tcol
        lda     #1
        sta     <tdbl
        ldu     #s_title
        ldb     #4
        jsr     cbtext
        clr     <tdbl
        lda     <cwht
        sta     <tcol
        ldu     #s_sub
        ldb     #24
        jsr     ctext
        lda     <cblu
        sta     <tcol
        ldu     #s_table
        ldb     #38
        jsr     ctext
        lda     <cwht
        sta     <tcol
        ldb     #48
        lda     #14
        jsr     rowadr2
        ldu     #s_convoy
        jsr     stext
        ldy     #ROSTER         ; each kind: its picture, its two scores
        lda     #58
        sta     <tmp3
td1     ldb     ,y
        bmi     td2
        pshs    y
        ldb     <tmp3
        subb    #1
        jsr     rowadr
        leax    9,x
        ldy     ,s
        ldb     ,y
        jsr     hudspr
        lda     <cwht
        sta     <tcol
        ldb     <tmp3
        lda     #14
        jsr     rowadr2
        ldy     ,s
        ldu     1,y
        jsr     stext
        lda     <cora
        sta     <tcol
        ldb     <tmp3
        lda     #22
        jsr     rowadr2
        ldy     ,s
        ldu     3,y
        jsr     stext
        puls    y
        leay    5,y
        lda     <tmp3
        adda    #13
        sta     <tmp3
        bra     td1
td2     lda     <cora
        sta     <tcol
        ldu     #s_bonus
        ldb     #116
        jsr     ctext
        lda     <cwht
        sta     <tcol
        ldu     #s_press
        ldb     #136
        jsr     ctext
        lda     <cblu
        sta     <tcol
        ldu     #s_keys1
        ldb     #150
        jsr     ctext
        lda     <cora
        sta     <tcol
        ldu     #s_swap
        ldb     #166
        jsr     ctext
        lda     <cblu
        sta     <tcol
        ldu     #s_copy
        ldb     #182
        jmp     ctext

hof_draw lda    <cora
        sta     <tcol
        ldu     #s_hof
        ldb     #12
        jsr     cbtext
        clr     <tmp3+1         ; the rank
        lda     #36
        sta     <tmp3
hd1     lda     <cwht
        tst     <tmp3+1
        bne     hd2
        lda     <cora           ; (the best in orange)
hd2     sta     <tcol
        jsr     hsline          ; the line for this rank, into TBUF
        ldu     #TBUF
        ldb     <tmp3
        jsr     ctext
        lda     <tmp3
        adda    #12
        sta     <tmp3
        inc     <tmp3+1
        lda     <tmp3+1
        cmpa    #HS_N
        blo     hd1
        lda     <cblu
        sta     <tcol
        ldu     #s_press
        ldb     #170
        jmp     ctext

; hsline: TBUF: "NN  ABC  SCORE" for rank tmp3+1
hsline  ldu     #TBUF
        lda     <tmp3+1
        inca
        cmpa    #10
        blo     hsl1
        lda     #C_0+1
        sta     ,u+
        clra
        bra     hsl2
hsl1     clr     ,u+             ; a space for the tens
hsl2     adda    #C_0
        sta     ,u+
        clr     ,u+
        clr     ,u+
        lda     <tmp3+1
        ldb     #HS_SZ
        mul
        addd    #HSTAB
        tfr     d,x
        ldd     3,x             ; the initials
        std     ,u++
        lda     5,x
        sta     ,u+
        clr     ,u+
        clr     ,u+
        jmp     bcdtxt          ; the score (X still at it)

; s_draw: the start
s_draw  lda     <cwht
        sta     <tcol
        ldu     #s_p1
        ldb     #80
        jsr     cbtext
        lda     <cora
        sta     <tcol
        ldu     #s_ready
        ldb     #100
        jmp     ctext

o_draw  lda     <cora
        sta     <tcol
        lda     #1
        sta     <tdbl
        ldu     #s_over
        ldb     #84
        jsr     cbtext
        clr     <tdbl
        rts

i_draw  lda     <cwht
        sta     <tcol
        ldu     #s_p1
        ldb     #30
        jsr     cbtext
        lda     <cblu
        sta     <tcol
        ldu     #s_qual
        ldb     #50
        jsr     ctext
        ldu     #s_hofl
        ldb     #58
        jsr     ctext
        lda     <cwht
        sta     <tcol
        ldu     #s_enter
        ldb     #74
        jsr     ctext
        clr     <tmp3           ; the three letters, the one being set orange
id1     lda     <cwht
        ldb     <tmp3
        cmpb    <ipos
        bne     id2
        lda     <cora
id2     sta     <tcol
        lda     #1
        sta     <tdbl
        ldx     #ini
        ldb     <tmp3
        lda     b,x
        ldu     #TBUF
        sta     ,u
        lda     #$FF
        sta     1,u
        ldb     #96
        jsr     rowadr
        lda     <tmp3
        asla
        asla
        adda    #11
        leax    a,x
        jsr     btext
        clr     <tdbl
        inc     <tmp3
        lda     <tmp3
        cmpa    #3
        blo     id1
        lda     <cblu
        sta     <tcol
        ldu     #s_ihelp1
        ldb     #130
        jsr     ctext
        ldu     #s_ihelp2
        ldb     #140
        jmp     ctext

s_save  fcc     "SWARM"
        fcb     13,13
        fcc     "SAVING THE HALL OF FAME..."
        fcb     0
