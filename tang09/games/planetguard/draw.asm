; ===========================================================================
; draw.asm -- the picture
;
; Three pages, each drawn in turn while another is on show.  Each page keeps
; what it holds (PSTATE): the screen it was last laid out as (PS_SCR: the
; play screen, a title page, ...) and lists of everything moving that was
; drawn on it, so that the next picture on that page starts by rubbing just
; those out:
;
;   the sprite list   each a compiled rubbing-out routine and where it went
;   the byte list     single bytes (dots, shots, the clipped sprites' bytes,
;                     the scanner's dots and mountains)
;   the run list      the lasers' lines
;
; and the mountains' band, cleared whole.  The playfield is the bottom 160
; lines; the top 31 the scanner and the scores, rows 31 a line across.
;
; Colours: a byte is four colour pixels, the leftmost in bits 7-6, 00 black,
; 01 blue, 10 orange, 11 white (phase A).  The masks the code paints with
; are in the direct page (mk*, cblu, cora), so swapping blue and orange for
; phase B is a matter of changing them and the compiled sprites' bytes.
; ===========================================================================
PS_SCR  equ     0               ; PSTATE: the screen laid out on the page
PS_NB   equ     1               ;   the byte list's length (2)
PS_NS   equ     3               ;   the sprite list's
PS_NR   equ     4               ;   the run list's
PS_SC   equ     5               ;   the score shown (3)
PS_LV   equ     8               ;   lives shown
PS_BM   equ     9               ;   smart bombs shown
PS_HI   equ     10              ;   the high score shown (3)
PS_PFC  equ     13              ;   the playfield must be cleared whole
PS_MTN  equ     14              ;   the mountains are on it (their band to clear)
PS_SIZE equ     16

SCR_PLAY equ    1               ; the screens a page can be laid out as
SCR_TEXT equ    2               ;   (a black page with text: the title's,
                                ;    the hall of fame's, the wave's end ...)

BL_MAX  equ     512             ; the lists' room, a page each
SL_MAX  equ     48
RL_MAX  equ     8

; pgreset: no page holds anything known
pgreset ldx     #PSTATE
pr1     clr     ,x+
        cmpx    #PSTATE+3*PS_SIZE
        bne     pr1
        rts

; pglist: U at this page's byte list, Y at its sprite list (by pdraw)
pglist  lda     <pdraw          ; (BL_MAX*2 = 1024 a page: the page x 4, high)
        asla
        asla
        clrb
        addd    #BLIST
        tfr     d,u
        ldb     <pdraw
        lda     #SL_MAX*4
        mul
        addd    #SLIST
        tfr     d,y
        rts

; ---------------------------------------------------------------------------
; picture: this step's picture, on the back page
picture lda     <scr            ; the screen this state wants
        ldx     <bps
        cmpa    PS_SCR,x
        beq     pc1
        sta     PS_SCR,x        ; the page laid out afresh
        ldx     <bpage
        jsr     clrpage
        jsr     mix
        ldx     <bps
        ldd     #0
        std     PS_NB,x
        clr     PS_NS,x
        clr     PS_NR,x
        clr     PS_PFC,x
        clr     PS_MTN,x
        lda     #$FF            ; nothing of the HUD shown
        sta     PS_SC,x
        sta     PS_LV,x
        sta     PS_BM,x
        sta     PS_HI,x
        lda     <scr
        cmpa    #SCR_PLAY
        bne     pc0
        jsr     hudframe        ; the scanner's box and the line under it
        bra     pc1
pc0     jsr     [scrdraw]       ; a text page: whatever this state draws
        jsr     mix
pc1     lda     <scr
        cmpa    #SCR_PLAY
        beq     pplay
        jmp     [scrtick]       ; a text page's moving parts, if any
pplay   jsr     erase
        jsr     mix
        tst     <flash          ; a smart bomb or worse: the playfield white
        beq     pp1
        jsr     pfwhite
        jmp     hud
pp1     ldd     <camx           ; this picture's camera, for everything
        std     <dcam
        jsr     pglist          ; the lists, empty, to be filled
        stu     <blp
        sty     <slp
        tst     <planet
        beq     pp2
        jsr     mtns
pp2     jsr     mix
        jsr     dhums
        jsr     denem
        jsr     dbullets
        jsr     mix
        jsr     dlasers
        jsr     dparts
        jsr     dship
        jsr     mix
        jsr     scanner
        jsr     mix
        jsr     endlists
        jmp     hud

; endlists: this page's lists' lengths, from where the pointers got to
endlists jsr    pglist
        ldx     <bps
        pshs    u
        ldd     <blp
        subd    ,s++
        lsra
        rorb
        std     PS_NB,x
        pshs    y
        ldd     <slp
        subd    ,s++
        lsrb
        lsrb
        stb     PS_NS,x
        rts

; erase: everything moving on the back page, rubbed out
erase   ldx     <bps
        tst     PS_PFC,x        ; after a flash: the whole playfield
        beq     er0
        clr     PS_PFC,x
        clr     PS_MTN,x
        ldd     #0
        std     PS_NB,x
        clr     PS_NS,x
        clr     PS_NR,x
        ldx     <bpage
        leax    32*32,x
        jmp     clrpf
er0     tst     PS_MTN,x        ; the mountains' band
        beq     er1
        clr     PS_MTN,x
        jsr     mtnclr
        jsr     mix
er1     jsr     pglist          ; the sprites
        ldx     <bps
        ldb     PS_NS,x
        beq     er3
        stb     <ecnt
er2     ldx     2,y
        jsr     [,y]
        leay    4,y
        dec     <ecnt
        bne     er2
er3     jsr     mix
        jsr     pglist          ; the bytes
        ldx     <bps
        ldd     PS_NB,x
        beq     er6
        lsra                    ; pairs of them
        rorb
        pshs    cc
        std     <ecnt2
        beq     er4c
        clra
er4     pulu    x,y
        sta     ,x
        sta     ,y
        ldx     <ecnt2
        leax    -1,x
        stx     <ecnt2
        bne     er4
er4c    puls    cc
        bcc     er6
        pulu    x
        clr     ,x
er6     ldx     <bps            ; the lasers' runs
        ldb     PS_NR,x
        beq     er9
        clr     PS_NR,x
        lda     <pdraw
        pshs    b
        ldb     #RL_MAX*3
        mul
        addd    #RLIST
        tfr     d,u
        puls    b
er7     ldx     ,u
        lda     2,u
        leau    3,u
er8     clr     ,x+
        deca
        bne     er8
        decb
        bne     er7
er9     rts

; clrpf: 160 lines from X cleared (the playfield)
clrpf   ldd     #0
        ldb     #160
        bra     clrl
; pfwhite: the playfield white (a smart bomb's flash); the next picture on
; this page clears it whole
pfwhite ldx     <bps
        lda     #1
        sta     PS_PFC,x
        ldx     <bpage
        leax    32*32,x
        lda     #$FF
        ldb     #160
        bra     clrl2
; clrl: B lines from X cleared; clrl2: B lines of byte A from X
clrl    clra
clrl2   stb     <ecnt
        tfr     a,b
        pshs    d
        leau    32,x            ; U runs down each line from its end
cl1     ldd     ,s
        ldx     ,s
        ldy     ,s
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d               ; 32 bytes: the line
        leau    64,u            ; on to the next line's end
        lda     <ecnt
        anda    #15
        bne     cl2
        pshs    u
        jsr     mix
        puls    u
cl2     dec     <ecnt
        bne     cl1
        puls    d,pc

; ---------------------------------------------------------------------------
; the mountains: their band of lines cleared whole, then a pixel a column
mtnclr  ldx     <bpage
        leau    (MBTOP+MBROWS)*32,x
        leax    MBTOP*32,x
        stx     <tmp
        ldd     #0
        ldx     #0
        ldy     #0
mbc1    pshu    d,x,y           ; 64 bytes: two lines a time round
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d,x,y
        pshu    d
        pshu    d
        cmpu    <tmp
        bhi     mbc1
        rts

; mtns: the mountains under the camera, a column at a time: MOFF holds each
; world column's line x 32
mtns    ldx     <bps
        inc     PS_MTN,x
        ldd     <dcam           ; the camera's column, 0-1023
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        aslb
        rola
        addd    #MOFF
        tfr     d,u
        ldx     <bpage
        lda     #4
        sta     <ecnt           ; four stretches of eight bytes
mt0     lda     #8
        sta     <ecnt+1
mt1     ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk0
        sta     ,y
        ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk1
        sta     ,y
        ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk2
        sta     ,y
        ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk3
        sta     ,y
        leax    1,x
        dec     <ecnt+1
        bne     mt1
        pshs    x,u
        jsr     mix
        puls    x,u
        dec     <ecnt
        bne     mt0
        rts

; ---------------------------------------------------------------------------
; sprites.  drawobj: frame B with its top-left at world X, line A.  Wholly
; on the screen it is drawn by its compiled routine (SPRB: a frame's four
; shifts, each a drawing routine, its rubbing-out routine and its bytes) and
; listed for rubbing out; part off either edge, it is drawn from its bytes,
; clipped, each byte listed.
drawobj sta     <dy_
        stb     <dfr
        tfr     x,d
        subd    <dcam
        addd    #16*64          ; from 16 colour pixels left of the screen
        cmpd    #(128+16)*64    ;   to its right edge
        bhs     do9
        subd    #16*64
        aslb                    ; the colour pixel across: -16 to 127
        rola
        aslb
        rola
        sta     <dsx
        ldb     <dfr            ; the frame's entry for this shift: SPRB +
        lda     #32             ;   32 a frame + 8 a shift (drawing, rubbing
        mul                     ;   out, bytes, width, height)
        addd    #SPRB
        tfr     d,u
        lda     <dsx
        anda    #3
        asla
        asla
        asla
        leau    a,u
        lda     <dsx            ; the byte across
        asra
        asra
        sta     <dbc
        bmi     doclip          ; off the left edge
        adda    6,u             ; its width
        cmpa    #32
        bhi     doclip          ; off the right edge
        ldb     <dy_            ; the address of its fifth line
        addb    #4
        jsr     rowadr
        ldb     <dbc
        abx
        ldy     <slp            ; listed: its rubbing-out and where
        ldd     2,u
        std     ,y
        stx     2,y
        leay    4,y
        sty     <slp
        jmp     [,u]
do9     rts
; clipped: a byte at a time, the bytes on the screen only
doclip  ldy     4,u
        lda     6,u
        sta     <dw
        lda     7,u
        sta     <dh
        ldb     <dy_
        jsr     rowadr          ; X: the address of its first line, byte 0
        ldu     <blp
dc1     lda     <dbc            ; A: this byte's column
        ldb     <dw
        stb     <dcnt
dc2     cmpa    #32             ; (unsigned: those left of the screen too)
        bhs     dc3
        ldb     ,y
        beq     dc3
        pshs    x
        leax    a,x
        orb     ,x
        stb     ,x
        stx     ,u++
        puls    x
dc3     leay    1,y
        inca
        dec     <dcnt
        bne     dc2
        leax    32,x
        dec     <dh
        bne     dc1
        stu     <blp
        rts

; rowadr: X = the back page's line B, byte 0
rowadr  clra
        aslb
        rola
        ldx     #ROW32
        ldd     d,x
        addd    <bpage
        tfr     d,x
        rts

; dot: a dot (colour mask A for the four pixels, the pixel's own picked out
; here) at world X, line B; listed
dot     sta     <dcol
        stb     <dy_
        cmpb    #32             ; in the playfield only
        blo     dt9
        tfr     x,d
        subd    <dcam
        cmpd    #128*64
        bhs     dt9
        aslb
        rola
        aslb
        rola                    ; A: the colour pixel across
        pshs    a
        lsra
        lsra
        sta     <dbc
        puls    a
        anda    #3
        ldx     #PIXM
        lda     a,x
        anda    <dcol
        sta     <dcol
dot2    ldb     <dy_
        jsr     rowadr
        ldb     <dbc
        abx
        lda     ,x
        ora     <dcol
        sta     ,x
        ldu     <blp
        stx     ,u++
        stu     <blp
dt9     rts

; ---------------------------------------------------------------------------
; what moves in the playfield
dhums   ldy     #HUMS
dh1     lda     H_ST,y
        beq     dh9
        cmpa    #HS_SHIP        ; (one the ship carries is drawn with it)
        beq     dh9
        ldx     H_X,y
        lda     H_Y,y
        ldb     <anim
        lsrb
        lsrb
        andb    #1
        addb    #FR_HUMAN0
        pshs    y
        jsr     drawobj
        puls    y
dh9     leay    HU_SIZE,y
        cmpy    #HUMS+NHUM*HU_SIZE
        bne     dh1
        rts

denem   ldy     #OBJS
de1     lda     O_T,y
        beq     de9
        cmpa    #OT_MAT
        beq     demat
        ldx     O_X,y
        lda     O_Y,y
        ldb     O_T,y           ; the frame: by type, flickering
        ldu     #OFRAME
        ldb     b,u
        lda     <anim
        lsra
        lsra
        anda    #1
        pshs    a
        addb    ,s+
        lda     O_Y,y
        pshs    y
        jsr     drawobj
        puls    y
        bra     de9
demat   pshs    y               ; materializing: eight dots closing in
        lda     O_T2,y          ; (the steps left, 15 down to 0)
        sta     <tmpk
        clr     <tmp+1
de2     ldx     #MATD
        ldb     <tmp+1
        aslb
        abx                     ; X: this dot's (across, down) at the start
        lda     ,x
        bsr     mscale
        sta     <tmp2
        lda     1,x
        bsr     mscale
        sta     <tmp2+1
        ldy     ,s
        lda     <tmp2           ; across: colour pixels to 1/64ths
        ldb     #64
        tsta
        bpl     de3
        nega
        mul
        coma
        comb
        addd    #1
        bra     de4
de3     mul
de4     addd    O_X,y
        tfr     d,x
        ldb     O_Y,y
        addb    #2
        addb    <tmp2+1
        lda     <cwht
        jsr     dot
        inc     <tmp+1
        lda     <tmp+1
        cmpa    #8
        blo     de2
        puls    y
        bra     de9
; mscale: A (signed, -15 to 15) times tmpk, / 16
mscale  tsta
        bpl     ms1
        nega
        ldb     <tmpk
        mul
        lsrb
        lsrb
        lsrb
        lsrb
        negb
        tfr     b,a
        rts
ms1     ldb     <tmpk
        mul
        lsrb
        lsrb
        lsrb
        lsrb
        tfr     b,a
        rts
de9     leay    OB_SIZE,y
        tfr     y,d             ; (every eighth slot: the sound and the sync)
        andb    #$7F
        bne     de9a
        pshs    y
        jsr     mix
        puls    y
de9a    cmpy    #OBJS+NOBJ*OB_SIZE
        lbne    de1
        rts

dbullets ldy    #BULS
db1     lda     B_T,y
        beq     db9
        ldx     B_X,y
        ldb     B_Y,y
        cmpa    #BT_MINE
        bne     db2
        lda     <anim           ; a mine: blinking orange
        anda    #4
        beq     db9
        lda     <cora
        bra     db3
db2     lda     <cwht
db3     pshs    a,b,x,y
        jsr     dot
        puls    a,b,x,y
        incb
        pshs    y
        jsr     dot
        puls    y
db9     leay    BU_SIZE,y
        cmpy    #BULS+NBUL*BU_SIZE
        bne     db1
        rts

dparts  tst     <npart
        beq     dq99
        ldy     #PARTS
dq1     lda     P_LIFE,y
        beq     dq9
        ldx     P_X,y
        ldb     P_Y,y
        lda     P_C,y
        pshs    y
        jsr     dot
        puls    y
dq9     leay    PA_SIZE,y
        cmpy    #PARTS+NPART*PA_SIZE/2
        bne     dq9a
        pshs    y
        jsr     mix
        puls    y
dq9a    cmpy    #PARTS+NPART*PA_SIZE
        bne     dq1
dq99    rts

; dlasers: each beam a run of bytes on its line, from its tail to its head
dlasers lda     <pdraw
        ldb     #RL_MAX*3
        mul
        addd    #RLIST
        std     <rlp
        ldy     #LASERS
d_dl1     lda     L_ON,y
        beq     dl9
        ldd     L_TAIL,y        ; its two ends, as colour pixels across
        jsr     scrx
        std     <tmp
        ldd     L_HEAD,y
        jsr     scrx
        std     <tmp2
        ldd     <tmp            ; left end first
        cmpd    <tmp2
        ble     dl2
        ldx     <tmp2
        std     <tmp2
        stx     <tmp
dl2     ldd     <tmp            ; clipped to the screen
        bpl     dl3
        ldd     #0
        std     <tmp
dl3     ldd     <tmp2
        cmpd    #127
        ble     dl4
        ldd     #127
        std     <tmp2
dl4     ldd     <tmp2
        cmpd    <tmp
        blt     dl9             ; nothing of it on the screen
        ldb     L_Y,y
        jsr     rowadr
        ldb     <tmp+1          ; first byte, last byte
        lsrb
        lsrb
        stb     <dbc
        abx
        ldb     <tmp2+1
        lsrb
        lsrb
        subb    <dbc
        incb                    ; bytes in the run
        ldu     <rlp
        stx     ,u
        stb     2,u
        leau    3,u
        stu     <rlp
        ldu     <bps
        inc     PS_NR,u
        stx     <tmp3
dl5     lda     ,x
        ora     <cbeam
        sta     ,x+
        decb
        bne     dl5
        lda     <cwht           ; its head white: the run's last byte going
        ldb     L_DIR,y         ;   right, its first going left
        bne     dl6
        sta     -1,x
        bra     dl9
dl6     ldx     <tmp3
        sta     ,x
dl9     leay    LA_SIZE,y
        cmpy    #LASERS+NLAS*LA_SIZE
        bne     d_dl1
        rts

; scrx: world X in D to the colour pixel across the screen (signed, 16 bits)
scrx    subd    <dcam
        asra                    ; (a whole signed 16 bits: one far off the
        rorb                    ;   screen must not wrap round onto it)
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        rts

; dship: the ship, with its flame flickering, and a humanoid it carries
dship   tst     <plon
        beq     dsh9
        ldb     <anim
        andb    #1
        tst     <plface
        beq     dsh1
        addb    #2
dsh1    addb    #FR_SHIP_R0
        ldx     <plx
        lda     <ply
        jsr     drawobj
        tst     <carry
        beq     dsh9
        ldx     <plx            ; the humanoid under it
        leax    3*64,x
        lda     <ply
        adda    #5
        ldb     #FR_HUMAN0
        jsr     drawobj
dsh9    rts

; ---------------------------------------------------------------------------
; the scanner: the whole planet, the ship in its middle
scanner ldu     <bpage          ; its inside cleared (U: each line's end)
        leau    SCT*32+SCX+16,u
        lda     #SCH
        sta     <ecnt
        ldd     #0
        ldx     #0
        ldy     #0
sn1     pshu    d,x,y
        pshu    d,x,y
        pshu    d,x
        leau    48,u
        dec     <ecnt
        bne     sn1
        ldd     <bpage          ; the dots' base: the page's scanner
        addd    #SCX
        std     <scbase
        tst     <planet         ; its mountains: a column a block of 16
        beq     sn4
        ldd     <plx
        lsra                    ; the ship's block: plx / 1024
        lsra
        suba    #32
        anda    #63
        tfr     a,b
        clra
        aslb
        rola
        addd    #SMT
        tfr     d,u
        ldx     <bpage
        leax    SCX,x
        lda     #16
        sta     <ecnt
sn3     ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk0
        sta     ,y
        ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk1
        sta     ,y
        ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk2
        sta     ,y
        ldd     ,u++
        leay    d,x
        lda     ,y
        ora     <mk3
        sta     ,y
        leax    1,x
        dec     <ecnt
        bne     sn3
sn4     jsr     mix
        ldy     #HUMS           ; the humanoids
sn5     lda     H_ST,y
        beq     sn6
        cmpa    #HS_LAND        ; one being carried off: blinking white
        bne     sn5a
        lda     <anim
        anda    #4
        beq     sn6
        lda     <cwht
        bra     sn5b
sn5a    lda     <cora
sn5b    ldx     H_X,y
        ldb     H_Y,y
        jsr     sdot
sn6     leay    HU_SIZE,y
        cmpy    #HUMS+NHUM*HU_SIZE
        bne     sn5
        ldy     #OBJS           ; the enemies
sn7     lda     O_T,y
        beq     sn8
        cmpa    #OT_MAT
        beq     sn8
        ldx     #OSCOL
        lda     a,x
        ldx     #cblu           ; (a colour: an offset into the masks)
        lda     a,x
        ldx     O_X,y
        ldb     O_Y,y
        jsr     sdot
sn8     leay    OB_SIZE,y
        cmpy    #OBJS+NOBJ*OB_SIZE
        bne     sn7
        tst     <plon           ; the ship: white, two pixels
        beq     sn9
        ldx     <plx
        ldb     <ply
        lda     <cwht
        jsr     sdot
        ldx     <plx
        leax    1024,x
        ldb     <ply
        lda     <cwht
        jsr     sdot
sn9     rts

; sdot: a scanner dot, colour A, for world X, line B (SCRO: by a line /
; 4, the scanner's line x 32; SXT: by its pixel across, the byte and mask)
sdot    sta     <dcol
        lsrb
        andb    #$FE
        ldu     #SCRO
        ldd     b,u
        addd    <scbase
        std     <tmp
        tfr     x,d
        subd    <plx
        adda    #$80            ; the ship at the scanner's middle
        lsra                    ; (A: its pixel, 0-63, x 2)
        anda    #$FE
        ldu     #SXT
        ldd     a,u
        andb    <dcol
        ldx     <tmp
        leax    a,x
        orb     ,x
        stb     ,x
        rts

; ---------------------------------------------------------------------------
; the HUD: the scanner's box (once, when the page is laid out) and the
; scores, lives and smart bombs (whenever they change)
hudframe ldx    <bpage          ; the line under it all
        leax    31*32,x
        lda     <cblu
        ldb     #32
hf1     sta     ,x+
        decb
        bne     hf1
        ldx     <bpage          ; the box: its top and bottom
        leax    (SCT-1)*32+SCX-1,x
        ldb     #18
hf2     sta     ,x
        sta     (SCH+1)*32,x
        leax    1,x
        decb
        bne     hf2
        ldx     <bpage          ; its sides
        leax    SCT*32+SCX-1,x
        ldb     #SCH
hf3     lda     ,x
        ora     <mk3b
        sta     ,x
        lda     17,x
        ora     <mk0b
        sta     17,x
        leax    32,x
        decb
        bne     hf3
        ldx     <bpage          ; the ship's view, marked white top and bottom
        leax    (SCT-1)*32+SCX+7,x
        lda     <cwht
        sta     ,x
        sta     1,x
        sta     (SCH+1)*32,x
        sta     (SCH+1)*32+1,x
        rts

hud     ldx     <bps
        lda     <lives
        cmpa    PS_LV,x
        beq     hu2
        sta     PS_LV,x
        ldb     #2              ; lines 2-4: a ship a life (four at most)
        jsr     rowadr
        ldb     #3
        lda     #7
        jsr     clrbox
        lda     <lives
        cmpa    #4
        bls     hu1
        lda     #4
hu1     sta     <ecnt
        clr     <ecnt+1
hu1a    tst     <ecnt
        beq     hu2
        ldb     #2
        jsr     rowadr
        ldb     <ecnt+1
        abx
        abx
        ldb     #FR_LIFE
        jsr     hudspr
        inc     <ecnt+1
        dec     <ecnt
        bra     hu1a
hu2     ldx     <bps
        lda     <bombs
        cmpa    PS_BM,x
        beq     hu4
        sta     PS_BM,x
        ldb     #7              ; lines 7-8: a box a smart bomb (seven at most)
        jsr     rowadr
        ldb     #2
        lda     #7
        jsr     clrbox
        lda     <bombs
        cmpa    #7
        bls     hu3
        lda     #7
hu3     sta     <ecnt
        clr     <ecnt+1
hu3a    tst     <ecnt
        beq     hu4
        ldb     #7
        jsr     rowadr
        ldb     <ecnt+1
        abx
        ldb     #FR_BOMB
        jsr     hudspr
        inc     <ecnt+1
        dec     <ecnt
        bra     hu3a
hu4     ldx     <bps            ; the score
        ldd     <score
        cmpd    PS_SC,x
        bne     hu5
        lda     <score+2
        cmpa    PS_SC+2,x
        beq     hu6
hu5     ldd     <score
        std     PS_SC,x
        lda     <score+2
        sta     PS_SC+2,x
        ldb     #18
        jsr     rowadr
        ldu     #score
        lda     <cwht
        jsr     tallnum
hu6     ldx     <bps            ; the high score
        ldd     HSTAB
        cmpd    PS_HI,x
        bne     hu7
        lda     HSTAB+2
        cmpa    PS_HI+2,x
        beq     hu9
hu7     ldd     HSTAB
        std     PS_HI,x
        lda     HSTAB+2
        sta     PS_HI+2,x
        ldb     #18
        jsr     rowadr
        leax    26,x
        ldu     #HSTAB
        lda     <cblu
        jsr     tallnum
hu9     rts

; hudspr: frame B's unshifted bytes drawn at X (stored, not or-ed)
hudspr  lda     #32
        mul
        addd    #SPRB
        tfr     d,u
        ldy     4,u
        lda     6,u
        sta     <dw
        lda     7,u
        sta     <dh
hs1     ldb     <dw
        pshs    x
hs2     lda     ,y+
        sta     ,x+
        decb
        bne     hs2
        puls    x
        leax    32,x
        dec     <dh
        bne     hs1
        rts

; clrbox: A bytes by B lines from X cleared
clrbox  sta     <dw
cb1     pshs    x
        lda     <dw
cb2     clr     ,x+
        deca
        bne     cb2
        puls    x
        leax    32,x
        decb
        bne     cb1
        rts

; tallnum: the six digits of the BCD score at U, at X, in colour A, each
; the small face's 3 x 5 with its lines doubled (3 x 10), the zeros before
; it left out
tallnum sta     <tcol
        pshs    x
        lda     #6
        ldb     #10
        jsr     clrbox
        puls    x
        clr     <tlead          ; still in the leading zeros
        ldb     #6
        stb     <ecnt
tn1     lda     ,u              ; the digit: the high nibble on even counts
        ldb     <ecnt
        bitb    #1
        bne     tn2
        lsra
        lsra
        lsra
        lsra
        bra     tn3
tn2     anda    #15
        leau    1,u
tn3     tsta
        bne     tn4
        tst     <tlead
        bne     tn4
        ldb     <ecnt
        cmpb    #1              ; (the last shows even if it is 0)
        bne     tn8
tn4     inc     <tlead
        adda    #C_0
        ldb     #5
        mul
        pshs    u,x
        ldu     #SMALLC
        leau    d,u
        ldb     #5
tn5     lda     ,u+
        anda    <tcol
        sta     ,x
        sta     32,x
        leax    64,x
        decb
        bne     tn5
        puls    u,x
tn8     leax    1,x
        dec     <ecnt
        bne     tn1
        rts

; ---------------------------------------------------------------------------
; text, on a page laid out for it: the small face (3 x 5 in a byte) and the
; big (5 x 7 in two), each pre-spread to colour pixels (SMALLC, BIGC) and
; painted with <tcol
; stext: the string at U (character numbers, $FF ends) at X
stext   lda     ,u+
        cmpa    #$FF
        beq     st9
        ldb     #5
        mul
        pshs    u,x
        ldu     #SMALLC
        leau    d,u
        ldb     #5
d_st1     lda     ,u+
        anda    <tcol
        sta     ,x
        leax    32,x
        decb
        bne     d_st1
        puls    u,x
        leax    1,x
        bra     stext
st9     rts

; btext: likewise in the big face, two bytes a character
btext   lda     ,u+
        cmpa    #$FF
        beq     bt9
        ldb     #14
        mul
        pshs    u,x
        ldu     #BIGC
        leau    d,u
        ldb     #7
bt1     lda     ,u+
        anda    <tcol
        sta     ,x
        lda     ,u+
        anda    <tcol
        sta     1,x
        leax    32,x
        tst     <tdbl           ; twice as tall: each line again
        beq     bt2
        lda     -32,x
        sta     ,x
        lda     -31,x
        sta     1,x
        leax    32,x
bt2     decb
        bne     bt1
        puls    u,x
        leax    2,x
        bra     btext
bt9     rts

; ctext: the string at U centred on line B in the small face; btext's
; likewise: cbtext
ctext   bsr     slen
        nega
        adda    #32
        lsra
        pshs    a
        jsr     rowadr
        puls    b
        abx
        bra     stext
cbtext  bsr     slen
        asla
        nega
        adda    #32
        lsra
        pshs    a
        jsr     rowadr
        puls    b
        abx
        bra     btext
slen    pshs    u,b             ; (B, the line, kept)
        clra
sl1     ldb     ,u+
        cmpb    #$FF
        beq     sl2
        inca
        bra     sl1
sl2     puls    u,b,pc

; bcdtxt: the BCD number at X (3 bytes, 6 digits) as text at U (leading
; zeros as spaces but the last), $FF after
bcdtxt  lda     #3
        sta     <tmp
        clr     <tlead
bx1     lda     ,x
        lsra
        lsra
        lsra
        lsra
        bsr     bxd
        lda     ,x+
        anda    #15
        bsr     bxd
        dec     <tmp
        bne     bx1
        lda     -1,u            ; the very last digit is shown
        cmpa    #0
        bne     bx9
        lda     #C_0
        sta     -1,u
bx9     lda     #$FF
        sta     ,u
        rts
bxd     tsta
        bne     bx2
        tst     <tlead
        bne     bx2
        clr     ,u+             ; a space
        rts
bx2     inc     <tlead
        adda    #C_0
        sta     ,u+
        rts
