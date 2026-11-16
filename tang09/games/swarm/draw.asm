; ===========================================================================
; draw.asm -- the picture
;
; Three pages, each drawn in turn while another is on show.  Each page keeps
; what it holds (PSTATE): the screen it was last laid out as (the play
; screen, a title page, ...) and lists of everything moving that was drawn
; on it, so that the next picture on that page starts by rubbing just those
; out:
;
;   the sprite list   compiled sprites (the convoy, the ship): each its
;                     rubbing-out routine and where it went
;   the box list      the turned aliens and the explosions, copied in from
;                     the extended memory: each its first byte, width, lines
;   the byte list     single bytes: the stars, the shots, the missile
;
; Then the stars, the convoy, the aliens out of it, the shots, the ship and
; the explosions are drawn, in that order (so a star is behind the rest).
; The playfield is lines 16-183; the scores above it, the ships left and
; the wave's flags below.
;
; Colours: a byte is four colour pixels, the leftmost in bits 7-6, 00 black,
; 01 blue, 10 orange, 11 white (phase A).  The masks the code paints with
; are in the direct page (cblu, cora, cwht), so swapping blue and orange for
; phase B is a matter of changing them, the compiled sprites' bytes, and
; which bank of turned aliens is read (xbank).
; ===========================================================================
PS_SCR  equ     0               ; PSTATE: the screen laid out on the page
PS_NB   equ     1               ;   the byte list's length (2)
PS_NS   equ     3               ;   the sprite list's
PS_NR   equ     4               ;   the box list's
PS_SC   equ     5               ;   the score shown (3)
PS_LV   equ     8               ;   ships left shown
PS_FL   equ     9               ;   flags shown
PS_HI   equ     10              ;   the high score shown (3)
PS_SIZE equ     16

SCR_PLAY equ    1               ; the screens a page can be laid out as
SCR_TEXT equ    2               ;   (a black page with text)

BL_MAX  equ     256             ; the lists' room, a page each
SL_MAX  equ     56
RL_MAX  equ     32

; pgreset: no page holds anything known
pgreset ldx     #PSTATE
pr1     clr     ,x+
        cmpx    #PSTATE+3*PS_SIZE
        bne     pr1
        rts

; pglist: U at this page's byte list, Y at its sprite list (by pdraw)
pglist  lda     <pdraw          ; (BL_MAX*2 = 512 a page: the page x 2, high)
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
; pgbox: X at this page's box list
pgbox   lda     <pdraw
        ldb     #RL_MAX*4
        mul
        addd    #RLIST
        tfr     d,x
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
        lda     #$FF            ; nothing of the HUD shown
        sta     PS_SC,x
        sta     PS_LV,x
        sta     PS_FL,x
        sta     PS_HI,x
        lda     <scr
        cmpa    #SCR_PLAY
        bne     pc0
        jsr     hudframe        ; "1UP" and "HIGH SCORE"
        bra     pc1
pc0     jsr     [scrdraw]       ; a text page: whatever this state draws
        jsr     mix
pc1     lda     <scr
        cmpa    #SCR_PLAY
        beq     pplay
        jmp     [scrtick]       ; a text page's moving parts, if any
pplay   jsr     erase
        jsr     mix
        jsr     pglist          ; the lists, empty, to be filled
        stu     <blp
        sty     <slp
        jsr     pgbox
        stx     <rlp
        jsr     dstars
        jsr     mix
        jsr     dconvoy
        jsr     mix
        jsr     ddivers
        jsr     mix
        jsr     dshots
        jsr     dship
        jsr     dexps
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
        jsr     pgbox
        pshs    x
        ldd     <rlp
        subd    ,s++
        lsrb
        lsrb
        ldx     <bps
        stb     PS_NR,x
        rts

; erase: everything moving on the back page, rubbed out
erase   jsr     pglist          ; the sprites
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
        ldx     <bps            ; the boxes
        ldb     PS_NR,x
        beq     er5
        stb     <ecnt
        jsr     pgbox
        tfr     x,u
er4     ldx     ,u
        lda     3,u             ; lines
        sta     <dh
er4a    ldb     2,u             ; bytes across
er4b    clr     ,x+
        decb
        bne     er4b
        ldb     2,u
        negb
        addb    #32
        abx
        dec     <dh
        bne     er4a
        leau    4,u
        dec     <ecnt
        bne     er4
er5     jsr     mix
        ldx     <bpage          ; the convoy's band, whole
        leax    FTOP*32,x
        ldb     #5*FSY+8
        jsr     clrl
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
er4d    pulu    x,y
        sta     ,x
        sta     ,y
        ldx     <ecnt2
        leax    -1,x
        stx     <ecnt2
        bne     er4d
er4c    puls    cc
        bcc     er6
        pulu    x
        clr     ,x
er6     rts

; clrl: B lines from X cleared (the sound kept up every 16)
clrl    stb     <ecnt
        leau    32,x            ; U runs down each line from its end
        ldd     #0
        ldx     #0
        ldy     #0
cl1     pshu    d,x,y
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
        jsr     mix             ; (which uses X and Y: zeros again after)
        puls    u
        ldd     #0              ; (mix used them all)
        ldx     #0
        ldy     #0
cl2     clra                    ; (A held the count: zero again)
        dec     <ecnt
        bne     cl1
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

; ---------------------------------------------------------------------------
; drawspr: compiled frame B with its top-left at colour pixel dsx (0-127,
; wholly on the screen), line A; listed for rubbing out.  SPRB holds each
; frame's four shifts, 8 bytes each: its drawing routine, its rubbing-out
; routine, its bytes, its width and height; the routines are called with X
; at the frame's fifth line.
drawspr sta     <dy_
        lda     #32
        mul
        addd    #SPRB
        tfr     d,u
        lda     <dsx
        anda    #3
        asla
        asla
        asla
        leau    a,u
        ldb     <dy_
        addb    #4
        jsr     rowadr
        ldb     <dsx
        lsrb
        lsrb
        abx
        ldy     <slp
        ldd     2,u
        std     ,y
        stx     2,y
        leay    4,y
        sty     <slp
        jmp     [,u]

; xblit: turned or exploding frame B (XFT) with its middle at colour pixel
; dsx, line dy_, from the extended memory, or-ed in; listed as a box.  Its
; lines outside the playfield are left out; across, it is kept on the screen.
xblit   lda     #24             ; XFT: 6 bytes a shift, 4 shifts a frame
        mul
        addd    #XFT
        tfr     d,u
        lda     <dsx            ; its left: the middle and the frame's dx
        adda    4,u
        bpl     xb1
        clra
xb1     ldb     2,u             ; ...and its right edge on the screen
        aslb
        aslb
        stb     <dw
        pshs    a
        adda    <dw
        cmpa    #128+3
        puls    a
        bls     xb2
        lda     #128+3
        suba    <dw
xb2     sta     <dbc            ; the left pixel
        anda    #3
        ldb     #6
        mul
        leau    b,u             ; this shift's entry
        lda     <dy_            ; its top line
        adda    5,u
        sta     <dy_
        clr     <dskip          ; lines off the top of the playfield (a line
        lda     3,u             ;   of 200 or more is above line 0: an alien
        sta     <dh             ;   coming back in from the top)
        lda     <dy_
        cmpa    #PTOP
        blo     xb2a
        cmpa    #200
        blo     xb3
xb2a    nega
        adda    #PTOP
        sta     <dskip
        cmpa    <dh
        lbhs    xb9
        lda     <dh
        suba    <dskip
        sta     <dh
        lda     #PTOP
        sta     <dy_
xb3     lda     <dy_            ; and off the bottom
        cmpa    #PBOT
        lbhs    xb9
        adda    <dh
        cmpa    #PBOT
        bls     xb4
        lda     #PBOT
        suba    <dy_
        sta     <dh
xb4     lda     2,u             ; the bytes across
        sta     <dw
        lda     <dskip          ; where in the extended memory: the frame's
        ldb     <dw             ;   bytes, past the lines skipped
        mul
        addd    ,u
        adda    <xbank
        pshs    d
        lda     #XBLT>>16
        sta     XM0
        puls    d
        sta     XM1
        stb     XM2
        ldb     <dy_
        jsr     rowadr
        ldb     <dbc
        lsrb
        lsrb
        abx
        ldu     <rlp            ; listed: its first byte, width, lines
        stx     ,u
        lda     <dw
        ldb     <dh
        std     2,u
        leau    4,u
        stu     <rlp
        ldu     #XMD
        ldb     <dh
xb5     lda     <dw
        sta     <dcnt
xb6     lda     ,u
        ora     ,x
        sta     ,x+
        dec     <dcnt
        bne     xb6
        lda     <dw
        nega
        adda    #32
        leax    a,x
        decb
        bne     xb5
xb9     rts

; pdot: a dot (colour mask A for the four pixels, the pixel's own picked out
; here) at colour pixel dsx, line B; listed
pdot    sta     <dcol
        lda     <dsx
        anda    #3
        ldx     #PIXM
        lda     a,x
        anda    <dcol
        sta     <dcol
        jsr     rowadr
        ldb     <dsx
        lsrb
        lsrb
        abx
        lda     ,x
        ora     <dcol
        sta     ,x
        ldu     <blp
        stx     ,u++
        stu     <blp
        rts

; ---------------------------------------------------------------------------
; the stars: drifting down the playfield, a quarter of them out at a time.
; Each is 6 bytes (STARS): across, its line, its colour, its twinkle group,
; and -- made by starinit, for these colours -- its byte and its mask.
dstars  ldy     #STARS
        ldu     <blp
        lda     <anim
        lsra
        lsra
        lsra
        sta     <tmpk
ds1     lda     3,y             ; its twinkle group, against the time
        adda    <tmpk
        anda    #3
        beq     ds9
        lda     1,y             ; down: (its line + the scroll) round 168
        adda    <starsc
        bcs     ds2
        cmpa    #PBOT-PTOP
        blo     ds3
ds2     suba    #PBOT-PTOP
ds3     adda    #PTOP
        tfr     a,b
        clra
        aslb
        rola
        ldx     #ROW32
        ldd     d,x
        addd    <bpage
        addb    4,y
        adca    #0
        tfr     d,x
        lda     ,x
        ora     5,y
        sta     ,x
        stx     ,u++
ds9     leay    6,y
        cmpy    #STARS+6*NSTAR
        bne     ds1
        stu     <blp
        rts

; starinit: each star's byte and its mask, in the colours as they are now
starinit ldy    #STARS
si1     lda     ,y
        lsra
        lsra
        sta     4,y
        lda     ,y
        anda    #3
        ldx     #PIXM
        ldb     a,x
        lda     2,y
        ldx     #cblu
        andb    a,x
        stb     5,y
        leay    6,y
        cmpy    #STARS+6*NSTAR
        bne     si1
        rts

; dconvoy: the aliens in the convoy, each row its wings a beat on from the
; one above (so a ripple runs down it).  Every column is 8 pixels (two
; bytes) on from the last, so one shift does for the whole convoy, and a
; row's aliens are all one frame: its routine is found once and called for
; each alien in place, X stepping two bytes along.  The convoy's band of
; lines is cleared whole beforehand (erase), so nothing of it is listed.
dconvoy lda     <fx             ; the convoy's left: its byte, its shift
        tfr     a,b
        lsrb
        lsrb
        stb     <dbc
        anda    #3
        asla
        asla
        asla
        sta     <dsx            ; (the shift's place in a frame's entry)
        clr     <kk             ; the slot
        clr     <kk2            ; the row
        lda     #FTOP+4         ; the row's fifth line
        sta     <tmp3+1
dc1     ldb     <kk2            ; this row's beat: 0 1 2 1
        addb    <fbeat
        andb    #3
        cmpb    #3
        bne     dc2
        ldb     #1
dc2     stb     <tmp4
        ldx     #KROW           ; its kind, x 3, + the beat: its frame
        ldb     <kk2
        lda     b,x
        ldb     #3
        mul
        addb    <tmp4
        lda     #32
        mul
        addd    #SPRB
        tfr     d,u
        lda     <dsx
        ldu     a,u             ; the frame's drawing routine at this shift
        stu     <tmp2
        ldb     <tmp3+1
        jsr     rowadr
        ldb     <dbc
        abx
        ldy     #FSLOT
        ldb     <kk
        leay    b,y
        lda     #10
        sta     <dcnt
dc3     lda     ,y+
        cmpa    #1              ; in its place
        bne     dc4
        jsr     [tmp2]
dc4     leax    2,x
        dec     <dcnt
        bne     dc3
        ldb     <kk
        addb    #10
        stb     <kk
        lda     <tmp3+1
        adda    #FSY
        sta     <tmp3+1
        jsr     mix
        inc     <kk2
        lda     <kk2
        cmpa    #6
        blo     dc1
        rts
KROW    fcb     0,1,2,3,3,3     ; the convoy's rows: their kinds

; ddivers: the aliens out of the convoy, turned to their headings
ddivers ldy     #DIVS
dd1     lda     D_ST,y
        beq     dd9
        lda     D_X,y
        sta     <dsx
        lda     D_Y,y
        sta     <dy_
        lda     D_A,y           ; the heading's sixteenth, rounded
        adda    #8
        lsra
        lsra
        lsra
        lsra
        sta     <tmpk
        lda     D_K,y
        ldb     #16
        mul
        addb    <tmpk
        addb    #XF_TURN
        pshs    y
        jsr     xblit
        puls    y
dd9     leay    DV_SIZE,y
        cmpy    #DIVS+NDIV*DV_SIZE
        bne     dd1
        rts

; dshots: the aliens' shots (three lines of white), and the missile
dshots  ldy     #BULS
dsh1    tst     B_ON,y
        beq     dsh9
        lda     B_X,y
        sta     <dsx
        ldb     B_Y,y
        lda     #3
        sta     <dcnt
dsh2    cmpb    #PTOP
        blo     dsh3
        cmpb    #PBOT
        bhs     dsh3
        pshs    b,y
        lda     <cwht
        jsr     pdot
        puls    b,y
dsh3    incb
        dec     <dcnt
        bne     dsh2
dsh9    leay    BU_SIZE,y
        cmpy    #BULS+NBUL*BU_SIZE
        bne     dsh1
        tst     <plon           ; the missile: on the ship's nose, or flying
        beq     dsh99
        tst     <mison
        bne     dsh5
        lda     <plx
        sta     <dsx
        ldb     #SHIPY-3
        bra     dsh6
dsh5    lda     <misx
        sta     <dsx
        ldb     <misy
dsh6    stb     <tmpk
        lda     <cwht           ; a white head, an orange tail
        jsr     pdot
        ldb     <tmpk
        incb
        lda     <cora
        jsr     pdot
        ldb     <tmpk
        addb    #2
        lda     <cora
        jsr     pdot
dsh99   rts

; dship: the ship
dship   tst     <plon
        beq     dsp9
        lda     <plx
        suba    #3
        sta     <dsx
        ldb     #FR_SHIP
        lda     #SHIPY
        jmp     drawspr
dsp9    rts

; dexps: the explosions, each 4 frames of 4 steps; a flagship's then shows
; what it was worth, a while
dexps   ldy     #EXPS
dx1     lda     E_T,y
        beq     dx9
        lda     E_X,y
        sta     <dsx
        lda     E_Y,y
        sta     <dy_
        lda     E_T,y
        cmpa    #16
        bhi     dx2
        deca
        lsra
        lsra
        adda    E_F,y
        tfr     a,b
        pshs    y
        jsr     xblit
        puls    y
        bra     dx9
dx2     lda     E_P,y           ; the points
        beq     dx9
        pshs    y
        lda     <cwht
        sta     <tcol
        lda     E_X,y           ; centred on it: 3 characters, a byte each
        lsra
        lsra
        deca
        bpl     dx3
        clra
dx3     cmpa    #28
        bls     dx4
        lda     #28
dx4     sta     <tmpk
        ldb     E_Y,y
        subb    #2
        cmpb    #PTOP
        bhs     dx5
        ldb     #PTOP
dx5     cmpb    #PBOT-5
        bls     dx6
        ldb     #PBOT-5
dx6     jsr     rowadr
        ldb     <tmpk
        abx
        ldu     <rlp            ; listed as a box: 4 bytes, 5 lines
        stx     ,u
        ldd     #$0405
        std     2,u
        leau    4,u
        stu     <rlp
        ldy     ,s
        lda     E_P,y
        deca
        asla
        ldu     #PTSTR
        ldu     a,u
        jsr     stext
        puls    y
dx9     leay    EX_SIZE,y
        cmpy    #EXPS+NEXP*EX_SIZE
        bne     dx1
        rts

; ---------------------------------------------------------------------------
; the HUD: "1UP" and "HIGH SCORE" once, when the page is laid out; the
; scores, the ships in reserve and the wave's flags whenever they change
hudframe lda    <cora
        sta     <tcol
        ldb     #1
        jsr     rowadr
        leax    3,x
        ldu     #s_1up
        jsr     stext
        ldu     #s_high
        ldb     #1
        jmp     ctext

hud     ldx     <bps            ; the score
        ldd     <score
        cmpd    PS_SC,x
        bne     hu1
        lda     <score+2
        cmpa    PS_SC+2,x
        beq     hu2
hu1     ldd     <score
        std     PS_SC,x
        lda     <score+2
        sta     PS_SC+2,x
        ldx     #score
        ldb     #8
        lda     #2
        jsr     hudnum
hu2     ldx     <bps            ; the high score
        ldd     HSTAB
        cmpd    PS_HI,x
        bne     hu3
        lda     HSTAB+2
        cmpa    PS_HI+2,x
        beq     hu4
hu3     ldd     HSTAB
        std     PS_HI,x
        lda     HSTAB+2
        sta     PS_HI+2,x
        ldx     #HSTAB
        ldb     #8
        lda     #13
        jsr     hudnum
hu4     ldx     <bps            ; the ships in reserve
        lda     <lives
        cmpa    PS_LV,x
        beq     hu6
        sta     PS_LV,x
        ldb     #186
        jsr     rowadr
        leax    1,x
        ldb     #4
        lda     #12
        jsr     clrbox
        lda     <lives          ; (the one flying is not shown)
        deca
        bmi     hu6
        cmpa    #6
        bls     hu5
        lda     #6
hu5     sta     <ecnt
        clr     <ecnt+1
hu5a    tst     <ecnt
        beq     hu6
        ldb     #186
        jsr     rowadr
        ldb     <ecnt+1
        aslb
        incb
        abx
        ldb     #FR_LIFE
        jsr     hudspr
        inc     <ecnt+1
        dec     <ecnt
        bra     hu5a
hu6     ldx     <bps            ; the flags: one a wave, twelve at most
        lda     <nflags
        cmpa    PS_FL,x
        beq     hu9
        sta     PS_FL,x
        ldb     #185
        jsr     rowadr
        leax    18,x
        ldb     #5
        lda     #13
        jsr     clrbox
        lda     <nflags
        cmpa    #12
        bls     hu7
        lda     #12
hu7     sta     <ecnt
        lda     #30
        sta     <ecnt+1
hu8     tst     <ecnt
        beq     hu9
        ldb     #185
        jsr     rowadr
        ldb     <ecnt+1
        abx
        ldb     #FR_FLAG
        jsr     hudspr
        dec     <ecnt+1
        dec     <ecnt
        bra     hu8
hu9     rts

; hudnum: the BCD score at X as six digits (leading zeros as spaces) in
; white, at line B, byte A
hudnum  pshs    a,b
        ldu     #TBUF
        jsr     bcdtxt
        puls    a,b
        jsr     rowadr2
        pshs    x
        lda     #6
        ldb     #5
        jsr     clrbox
        puls    x
        lda     <cwht
        sta     <tcol
        ldu     #TBUF
        jmp     stext
; rowadr2: X = line B, byte A
rowadr2 pshs    a
        jsr     rowadr
        puls    b
        abx
        rts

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
stx1    lda     ,u+
        anda    <tcol
        sta     ,x
        leax    32,x
        decb
        bne     stx1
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
