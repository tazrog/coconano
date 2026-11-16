; ===========================================================================
; game.asm -- the rules: a step of the game, thirty a second
;
; As the arcade game's:
;   - the ship moves across the bottom of the screen and has one missile:
;     it waits on the ship's nose, and another cannot be fired until it
;     has hit something or left the top of the screen;
;   - the convoy sways above, 46 aliens: 2 flagships, 6 hornets (red),
;     8 emissaries (purple), 30 drones (blue);
;   - an alien is worth more charging than in the convoy: drone 30 / 60,
;     emissary 40 / 80, hornet 50 / 100, flagship 60 / 150; a flagship
;     charging with its escort is worth 200 with one hornet beside it and
;     300 with two, and 800 if both its hornets were shot first (300 if the
;     one it had was) -- shown where it was hit;
;   - the ship is lost to a shot or to an alien flying into it; the aliens
;     out then go home, and the next ship comes;
;   - the convoy cleared, a new one comes at once, quicker and shooting
;     more, and a flag is added for the wave;
;   - three ships, a fourth at 7,000 points.
; ===========================================================================
GS_TITLE equ    0
GS_START equ    1
GS_PLAY equ     2
GS_DEAD equ     3
GS_OVER equ     4
GS_INIT equ     5

PLSPD   equ     $01C0           ; the ship: a step across (8.8 pixels)
PLMIN   equ     4               ;   its middle kept between these
PLMAX   equ     123
MSPD    equ     6               ; the missile: lines a step

; rules: a step, by the state
rules   inc     <anim
        lda     <gstate
        asla
        ldx     #RTAB
        jmp     [a,x]
RTAB    fdb     r_title,r_start,r_play,r_dead,r_over,r_init

; ---------------------------------------------------------------------------
; newgame: the first wave of a new game
newgame ldd     #0
        std     <score
        clr     <score+2
        clr     <bonusd
        lda     #3
        sta     <lives
        lda     #1
        sta     <wave
        sta     <nflags
        jmp     newwave

; newwave: the convoy and its speeds for the wave
newwave jsr     newconvoy
        ldx     #BULS
nw1     clr     ,x+
        cmpx    #BULS+NBUL*BU_SIZE
        bne     nw1
        lda     <wave           ; aliens out at once: 2, 3 from wave 2, ...
        inca                    ;   7 at most
        cmpa    #7
        bls     nw2
        lda     #7
nw2     sta     <dmax
        lda     <wave           ; their speed: 24 sixteenths of a line a step,
        cmpa    #8              ;   + 2 a wave, 40 at most
        bls     nw3
        lda     #8
nw3     asla
        adda    #22
        sta     <dspd
        lda     #3              ; the shots: 3 lines a step, 4 from wave 4
        ldb     <wave
        cmpb    #4
        blo     nw4
        inca
nw4     sta     <bspd
        jsr     dtime
        ldd     <dtim           ; (the first dive a little later)
        addd    #45
        std     <dtim
        jsr     ftime
        rts

; rnd: A, a random byte (a 16-bit Galois shift register, stepped twice)
rnd     ldd     <seed
        lsra
        rorb
        bcc     rnd1
        eora    #$B4
rnd1     lsra
        rorb
        bcc     rnd2
        eora    #$B4
rnd2     std     <seed
        eorb    <anim
        tfr     b,a
        rts

; addsc: the BCD points at X added to the score; the bonus ship at 7,000
addsc   lda     <score+2
        adda    2,x
        daa
        sta     <score+2
        lda     <score+1
        adca    1,x
        daa
        sta     <score+1
        lda     <score
        adca    ,x
        daa
        sta     <score
        tst     <bonusd
        bne     as9
        ldd     <score          ; 007000 or more
        cmpd    #$0070
        blo     as9
        inc     <bonusd
        inc     <lives
        lda     #SN_EXTRA
        jsr     snd
as9     rts

; ---------------------------------------------------------------------------
; r_start: the start's tune, then the play
r_start ldd     <gtim
        subd    #1
        std     <gtim
        bne     rs9
toplay  lda     #GS_PLAY
        sta     <gstate
        lda     #SCR_PLAY
        sta     <scr
        jsr     newship
        jsr     hum
rs9     rts

; newship: a ship at the middle, its missile on its nose
newship ldd     #64*256
        std     <plx
        lda     #1
        sta     <plon
        clr     <mison
        rts

; hum: the swarm's hum, quicker with the convoy thin
hum     lda     #HUM1
        ldb     <nleft
        cmpb    #12
        bhi     hm1
        lda     #HUM2
hm1     jmp     sloop

; r_play: a step of the play
r_play  jsr     convoy
        jsr     pship
        jsr     missile
        jsr     launch
        jsr     divers
        jsr     shots
        jsr     rams
        jsr     exps
        jsr     stars
        jsr     hum
        tst     <nowave
        bne     rp9
        tst     <nleft          ; the convoy cleared: the next at once
        bne     rp9
        lda     #SN_CLEAR
        jsr     snd
        lda     <wave
        cmpa    #99
        bhs     rp1
        inc     <wave
rp1     inc     <nflags
        jsr     newwave
rp9     rts

; stars: their drift down the screen, a line every second step
stars   inc     <ststep
        lda     <ststep
        anda    #1
        bne     sr9
        lda     <starsc
        inca
        cmpa    #PBOT-PTOP
        blo     sr1
        clra
sr1     sta     <starsc
sr9     rts

; pship: the ship across, and its missile fired
pship   tst     <plon
        beq     ps9
        lda     <cx_
        beq     ps3
        bmi     ps1
        ldd     <plx
        addd    #PLSPD
        cmpa    #PLMAX
        bls     ps2
        lda     #PLMAX
        clrb
        bra     ps2
ps1     ldd     <plx
        subd    #PLSPD
        cmpa    #PLMIN
        bge     ps2
        lda     #PLMIN
        clrb
ps2     std     <plx
ps3     lda     <cfire          ; fire: the missile off the nose, if it is there
        beq     ps9
        tst     <mison
        bne     ps9
        lda     #1
        sta     <mison
        lda     <plx
        sta     <misx
        lda     #SHIPY-3
        sta     <misy
        lda     #SN_SHOT
        jsr     snd
ps9     rts

; missile: up the screen, MSPD lines a step; the first alien in its way hit
missile tst     <mison
        beq     mi9
        lda     <misy
        suba    #MSPD
        bcs     mi1
        cmpa    #PTOP
        bhs     mi2
mi1     clr     <mison          ; off the top: back on the nose
        rts
mi2     sta     <misy
        jsr     mhitd           ; an alien out of the convoy?
        bcc     mi8
        jsr     mhitc           ; one in it?
        bcs     mi9
mi8     clr     <mison
mi9     rts

; mhitd: carry clear if the missile (its column misx, lines misy to
; misy+MSPD+2) hit an alien out of the convoy, which is then blown up and
; scored
mhitd   ldy     #DIVS
mh1     lda     D_ST,y
        beq     mh8
        lda     D_X,y           ; within 3 across
        suba    <misx
        bpl     mh2
        nega
mh2     cmpa    #3
        bhi     mh8
        lda     D_Y,y           ; its lines, 5 above its middle to 4 below,
        cmpa    #200            ;   against the missile's, misy to misy + 8
        bhs     mh8             ;   (above the top: not yet)
        adda    #4
        cmpa    <misy
        blo     mh8
        suba    #9
        bcs     mh5
        suba    #MSPD+2
        bcs     mh5
        cmpa    <misy
        bls     mh5
mh8     leay    DV_SIZE,y
        cmpy    #DIVS+NDIV*DV_SIZE
        bne     mh1
        orcc    #1
        rts
mh5     jsr     scored          ; its points
        jsr     killdiv
        lda     #SN_HIT
        tst     <kk
        beq     mh6
        lda     #SN_FLAG
mh6     jsr     snd
        andcc   #$FE
        rts

; scored: the points for diver Y as it is hit: kk then says which
; flagship's points to show (FLAGPT index + 1), 0 for none
scored  clr     <kk
        lda     D_K,y
        bne     sd5
        ; a flagship: by its escort
        lda     D_ESC,y         ; it took one or two, and lost them all first:
        beq     sd2             ;   800, or 300 for the one
        cmpa    D_ESL,y
        bne     sd2
        ldb     #3
        cmpa    #2
        beq     sd3
        ldb     #2
        bra     sd3
sd2     suba    D_ESL,y         ; else by those still with it: 150, 200, 300
        tfr     a,b
sd3     incb
        stb     <kk
        decb
        lda     #3
        mul
        addd    #FLAGPT
        tfr     d,x
        jmp     addsc
sd5     ldb     D_LEAD,y        ; an escort: its flagship has lost one
        beq     sd6
        pshs    y
        decb
        tfr     b,a
        jsr     findslot
        bcs     sd5a
        inc     D_ESL,x
sd5a    puls    y
sd6     ldb     D_K,y
        lda     #3
        mul
        addd    #SCDIV
        tfr     d,x
        jmp     addsc

; mhitc: carry clear if the missile hit an alien in the convoy (from its
; bottom row up), which is then blown up and scored
mhitc   lda     <misx           ; its column: within one, and not in a gap
        suba    <fx
        bcs     mhc8
        cmpa    #10*FSX
        bhs     mhc8
        tfr     a,b
        andb    #7
        cmpb    #7
        beq     mhc8
        lsra
        lsra
        lsra
        sta     <tmpk           ; the column
        lda     #5              ; the rows, bottom up
        sta     <dcnt
mhc1     lda     <dcnt           ; this row's lines: FTOP + 12 r, 8 of them
        ldb     #FSY
        mul
        addb    #FTOP
        stb     <tmp4           ; its top
        lda     <misy           ; the missile's tip to tip + MSPD + 2
        adda    #MSPD+2
        cmpa    <tmp4
        blo     mhc7
        ldb     <tmp4
        addb    #8
        cmpb    <misy
        bls     mhc7
        lda     <dcnt           ; overlapping: an alien in its place there?
        ldb     #10
        mul
        addb    <tmpk
        ldx     #FSLOT
        lda     b,x
        cmpa    #1
        beq     mhc5
mhc7     dec     <dcnt
        bpl     mhc1
mhc8     orcc    #1
        rts
mhc5     clr     b,x             ; hit: gone from the convoy
        dec     <nleft
        dec     <nhome
        stb     <tmpk
        ldx     #FLAYOUT
        lda     b,x
        deca
        ldb     #3
        mul
        addd    #SCCON
        tfr     d,x
        jsr     addsc
        ldb     <tmpk
        jsr     slotxy
        clr     <kk
        jsr     boom
        lda     #SN_HIT
        jsr     snd
        andcc   #$FE
        rts

; ---------------------------------------------------------------------------
; pdie: the ship blown up
pdie    tst     <plon
        beq     pd9
        clr     <plon
        clr     <mison
        lda     <plx
        ldb     #SHIPY+4
        clr     <kk
        jsr     boom
        lda     #XF_PBOOM       ; (the ship's own explosion)
        sta     E_F,x
        clra
        jsr     sloop
        lda     #SN_DIE
        jsr     snd
        lda     #GS_DEAD
        sta     <gstate
        ldd     #75             ; at least 2.5 s
        std     <gtim
pd9     rts

; r_dead: the ship gone: the convoy sways, the aliens out go home; then the
; next ship, or the game's end
r_dead  jsr     convoy
        jsr     divers
        jsr     shots
        jsr     exps
        jsr     stars
        ldd     <gtim
        beq     rd1
        subd    #1
        std     <gtim
        rts
rd1     tst     <nout           ; every alien home
        bne     rd9
        dec     <lives
        beq     rd2
        lda     #GS_PLAY
        sta     <gstate
        jsr     newship
        jsr     dtime
        ldd     <dtim
        addd    #45
        std     <dtim
        jmp     hum
rd2     jmp     toover
rd9     rts
