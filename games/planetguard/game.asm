; ===========================================================================
; game.asm -- the rules: a step of the game, thirty a second
;
; The planet is 1024 colour pixels round (eight screens), and a position
; across it is 16 bits in 64ths of a pixel, so it goes round by itself.
; Lines run down the screen: the playfield is lines 32-191.
;
; As the arcade game's:
;   - the ship flies the way it faces; pushed the other way it turns round,
;     and glides across the screen to keep the view ahead of it;
;   - its laser is a long beam along its line, killing the first thing it
;     reaches (humanoids too);
;   - landers come in fives, each hunting a humanoid to carry off the top of
;     the screen, where the two of them become a mutant; a humanoid shot
;     free falls, and dies if it falls far, unless the ship catches it and
;     puts it back on the ground;
;   - bombers lay mines, pods burst into swarmers, and baiters come for the
;     ship if a wave goes on too long;
;   - with every humanoid gone the planet blows up and every lander becomes
;     a mutant; the planet comes back every fifth wave;
;   - a wave ends when its landers and mutants are all gone: a bonus for
;     each humanoid left, 100 x the wave (500 at most);
;   - a ship and a smart bomb more every 10,000;
;   - lander 150, mutant 150, bomber 250, pod 1000, swarmer 150, baiter 200,
;     a humanoid caught 500, put down 500, landing safely by itself 250.
; ===========================================================================
GS_TITLE equ    0
GS_START equ    1
GS_PLAY equ     2
GS_DEAD equ     3
GS_WAVE equ     4
GS_OVER equ     5
GS_INIT equ     6

ACC     equ     22              ; the ship: thrust, a step (64ths of a pixel)
VMAX    equ     448             ;   its top speed (7 pixels a step)
YSPD    equ     4               ;   lines a step, up or down
SPOSV   equ     4               ;   its glide across the screen
SPR     equ     22              ;   where it sits facing right
SPL     equ     98              ;   and facing left
LSPD    equ     20*64           ; the laser's head, a step
LLEN    equ     44*64           ;   and the beam's length at most

; rules: a step, by the state
rules   inc     <anim
        lda     <gstate
        asla
        ldx     #RTAB
        jmp     [a,x]
RTAB    fdb     r_title,r_start,r_play,r_dead,r_wave,r_over,r_init

; ---------------------------------------------------------------------------
; newgame: the first wave of a new game
newgame ldd     #0
        std     <score
        clr     <score+2
        lda     #1
        sta     <nxlife         ; the next ship at 10,000 (BCD: score's top byte)
        lda     #3
        sta     <lives
        sta     <bombs
        lda     #1
        sta     <wave
        jsr     rnd
        ldd     <seed
        std     <plx            ; somewhere on the planet
        jmp     newwave

; newwave: a wave's things laid out; the ship as it starts a wave
newwave jsr     clrall
        lda     <wave           ; the humanoids back every fifth wave
        deca
        ldb     #5
        jsr     modb
        tsta
        bne     nw2
        jsr     humset
nw2     lda     <wave           ; their speed and their shooting, by the wave
        cmpa    #8
        bls     nw2a
        lda     #8
nw2a    asla
        asla
        adda    #20
        sta     <lspd
        lda     <wave
        cmpa    #8
        bls     nw2b
        lda     #8
nw2b    ldb     #6
        mul
        negb
        addb    #70
        stb     <ewait
        lda     #10             ; landers: 10, then 20 a wave
        ldb     <wave
        cmpb    #1
        beq     nw3
        lda     #20
nw3     sta     <wlrem
        ldd     #1
        std     <wltim          ; a group at once
        lda     <wave           ; bombers 3, 4, then 5; pods 1, 3, then 4
        cmpa    #3
        blo     nw4
        lda     #3
nw4     ldx     #NBOMB
        ldb     a,x
        stb     <tmp
nw5     tst     <tmp
        beq     nw6
        lda     #OT_BOMBER
        jsr     farspawn
        dec     <tmp
        bra     nw5
nw6     lda     <wave
        cmpa    #3
        blo     nw7
        lda     #3
nw7     ldx     #NPOD
        ldb     a,x
        stb     <tmp
nw8     tst     <tmp
        beq     nw9
        lda     #OT_POD
        jsr     farspawn
        dec     <tmp
        bra     nw8
nw9     ldd     #0              ; the baiters' wait: shorter each wave
        std     <wtime
        lda     <wave
        ldb     #150
        mul
        pshs    d
        ldd     #1650
        subd    ,s++
        cmpd    #600
        bge     nw10
        ldd     #600
nw10    std     <wbait
        ; the ship: still, facing right, in the middle of the screen's height
        ldd     #0
        std     <plvx
        clr     <plface
        lda     #SPR
        sta     <spos
        lda     #100
        sta     <ply
        lda     #1
        sta     <plon
        clr     <carry
        clr     <flash
        jmp     setcam
NBOMB   fcb     0,3,4,5
NPOD    fcb     0,1,3,4

; clrall: nothing in the air: no enemies, shots, lasers or pieces
clrall  ldx     #OBJS
ca1     clr     ,x+
        cmpx    #OBJS+NOBJ*OB_SIZE
        bne     ca1
        ldx     #BULS
ca2     clr     ,x+
        cmpx    #BULS+NBUL*BU_SIZE
        bne     ca2
        ldx     #LASERS
ca3     clr     ,x+
        cmpx    #LASERS+NLAS*LA_SIZE
        bne     ca3
        ldx     #PARTS
ca4     clr     ,x+
        cmpx    #PARTS+NPART*PA_SIZE
        bne     ca4
        rts

; humset: ten humanoids walking, spread round the planet
humset  lda     #1
        sta     <planet
        ldx     #HUMS
        ldd     #0
        std     <tmp
g_hs1     lda     #HS_WALK
        sta     H_ST,x
        ldd     <tmp
        std     H_X,x
        addd    #6554           ; a tenth of the way round
        std     <tmp
        jsr     rnd
        andb    #$3F            ; ... give or take
        clra
        addd    H_X,x
        std     H_X,x
        lda     #GROUND-5
        sta     H_Y,x
        clr     H_YF,x
        ldd     #0
        std     H_VY,x
        jsr     rnd
        lda     #1
        tstb
        bpl     g_hs2
        lda     #-1
g_hs2   sta     H_DIR,x
        leax    HU_SIZE,x
        cmpx    #HUMS+NHUM*HU_SIZE
        bne     g_hs1
        rts

; modb: A mod B (A, B unsigned)
modb    pshs    b
mb1     cmpa    ,s
        blo     mb2
        suba    ,s
        bra     mb1
mb2     puls    b,pc

; rnd: a pseudo-random D (a 16-bit Galois LFSR)
rnd     ldd     <seed
        lsra
        rorb
        bcc     g_rn1
        eora    #$B4
g_rn1     std     <seed
        rts

; setcam: the camera from the ship: the ship spos pixels from its left
setcam  lda     <spos
        ldb     #64
        mul
        pshs    d
        ldd     <plx
        subd    ,s++
        std     <camx
        rts

; addsc: the BCD value at X (3 bytes) added to the score; a ship and a
; smart bomb more each 10,000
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
        cmpa    <nxlife
        blo     as9
        lda     <nxlife
        adda    #1
        daa
        sta     <nxlife
        lda     <lives
        cmpa    #9
        bhs     as1
        inc     <lives
as1     lda     <bombs
        cmpa    #9
        bhs     as2
        inc     <bombs
as2     lda     #SN_EXTRA
        jsr     snd
as9     rts

; ---------------------------------------------------------------------------
; r_start: "PLAYER ONE" and the wave's number, then play
r_start dec     <gtim
        bne     rs9
        jsr     toplay
rs9     rts

toplay  lda     #GS_PLAY
        sta     <gstate
        lda     #SCR_PLAY
        sta     <scr
        rts

; r_play: a step of play
r_play  tst     <grace
        beq     rp0
        dec     <grace
rp0     jsr     pship
        jsr     lasers
        jsr     mix
        jsr     enemies
        jsr     mix
        jsr     humans
        jsr     bullets
        jsr     mix
        jsr     parts
        jsr     mix
        jsr     phit
        jsr     wavechk
        tst     <flash
        beq     rp1
        dec     <flash
rp1     rts

; r_dead: the ship in pieces; everything else waits
r_dead  jsr     parts
        tst     <flash
        beq     rd1
        dec     <flash
rd1     dec     <gtim
        bne     rd9
        dec     <lives
        bne     rd2
        jmp     toover
rd2     jsr     respawn
        jsr     toplay
rd9     rts

; respawn: the ship back where it was, the shots gone, the enemies near it
; sent well away
respawn ldx     #BULS
rp2     clr     ,x+
        cmpx    #BULS+NBUL*BU_SIZE
        bne     rp2
        ldx     #LASERS
rp3     clr     ,x+
        cmpx    #LASERS+NLAS*LA_SIZE
        bne     rp3
        ldy     #OBJS
rp4     lda     O_T,y
        beq     rp6
        ldd     O_X,y
        subd    <plx
        addd    #24*64
        cmpd    #48*64
        bhs     rp6
        ldd     O_X,y           ; within 24 pixels: 80 further on
        addd    #80*64
        std     O_X,y
rp6     leay    OB_SIZE,y
        cmpy    #OBJS+NOBJ*OB_SIZE
        bne     rp4
        ldd     #0
        std     <plvx
        lda     #100
        sta     <ply
        lda     #1
        sta     <plon
        clr     <carry
        lda     #60             ; two seconds before anything shoots
        sta     <grace
        jmp     setcam

; ---------------------------------------------------------------------------
; pship: the controls to the ship
pship   lda     <cx_            ; pushed across: that way, turning if need be
        beq     ps3
        clrb
        tsta
        bpl     ps1
        incb                    ; (plface 1: facing left)
ps1     stb     <tmp
        cmpb    <plface
        beq     ps2
        stb     <plface
ps2     ldd     <plvx           ; thrust
        tst     <plface
        bne     ps2a
        addd    #ACC
        cmpd    #VMAX
        ble     ps4
        ldd     #VMAX
        bra     ps4
ps2a    subd    #ACC
        cmpd    #-VMAX
        bge     ps4
        ldd     #-VMAX
        bra     ps4
ps3     ldd     <plvx           ; drifting: slowing (a sixteenth a step)
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        pshs    d
        ldd     <plvx
        subd    ,s++
        cmpd    #8              ; (and to a stop)
        bgt     ps4
        cmpd    #-8
        blt     ps4
        ldd     #0
ps4     std     <plvx
        addd    <plx
        std     <plx
        lda     #SN_THRUST      ; the thrust's hiss while pushed
        tst     <cx_
        bne     ps5
        clra
ps5     jsr     sloop
        lda     <cy_            ; up and down
        beq     ps7
        bmi     ps6
        lda     <ply
        adda    #YSPD
        cmpa    #GROUND-3
        bls     ps6a
        lda     #GROUND-3
        bra     ps6a
ps6     lda     <ply
        suba    #YSPD
        cmpa    #PTOP
        bhs     ps6a
        lda     #PTOP
ps6a    sta     <ply
ps7     lda     #SPR            ; the glide across the screen
        tst     <plface
        beq     ps8
        lda     #SPL
ps8     cmpa    <spos
        beq     ps10
        bhi     ps9
        lda     <spos
        suba    #SPOSV
        sta     <spos
        bra     ps10
ps9     lda     <spos
        adda    #SPOSV
        sta     <spos
ps10    jsr     setcam
        lda     <cfire          ; fire
        beq     ps11
        jsr     fire
ps11    lda     <cbomb
        beq     ps12
        jsr     sbomb
ps12    lda     <chyp
        beq     ps13
        jsr     hyper
ps13    rts

; fire: a laser from the ship's nose, if one is free
fire    ldy     #LASERS
fi1     tst     L_ON,y
        beq     fi2
        leay    LA_SIZE,y
        cmpy    #LASERS+NLAS*LA_SIZE
        bne     fi1
        rts
fi2     lda     #1
        sta     L_ON,y
        clr     L_AGE,y
        lda     <plface
        sta     L_DIR,y
        lda     <ply
        adda    #2
        sta     L_Y,y
        ldd     <plx
        tst     <plface
        bne     fi3
        addd    #9*64
fi3     std     L_HEAD,y
        std     L_TAIL,y
        lda     #SN_LASER
        jmp     snd

; sbomb: a smart bomb: everything on the screen gone
sbomb   tst     <bombs
        beq     sb9
        dec     <bombs
        lda     #2
        sta     <flash
        lda     #SN_SBOMB
        jsr     snd
        ldy     #OBJS
sb1     lda     O_T,y
        beq     sb2
        ldd     O_X,y
        subd    <camx
        addd    #8*64
        cmpd    #(128+8)*64
        bhs     sb2
        lda     #1              ; (no swarmers out of a pod it kills)
        sta     <nopop
        jsr     ekill
        clr     <nopop
sb2     leay    OB_SIZE,y
        cmpy    #OBJS+NOBJ*OB_SIZE
        bne     sb1
        ldy     #BULS           ; and the shots on it
sb3     lda     B_T,y
        beq     sb4
        ldd     B_X,y
        subd    <camx
        cmpd    #128*64
        bhs     sb4
        clr     B_T,y
sb4     leay    BU_SIZE,y
        cmpy    #BULS+NBUL*BU_SIZE
        bne     sb3
sb9     rts

; hyper: hyperspace: somewhere else on the planet, now -- and one time in
; eight, as in the arcade game, not in one piece
hyper   lda     #SN_HYPER
        jsr     snd
        jsr     rnd
        std     <plx
        jsr     rnd
        andb    #$7F
        addb    #PTOP+8
        stb     <ply
        ldd     #0
        std     <plvx
        jsr     setcam
        jsr     rnd
        andb    #7
        bne     hy9
        jmp     pdie
hy9     rts

; ---------------------------------------------------------------------------
; lasers: each beam on, and what it hits
lasers  ldy     #LASERS
la1     tst     L_ON,y
        beq     la9
        inc     L_AGE,y
        lda     L_AGE,y
        cmpa    #12
        bhi     laoff
        ldd     L_HEAD,y        ; the head's step, and what it crosses
        std     <lh0
        tst     L_DIR,y
        bne     la2
        addd    #LSPD
        bra     la3
la2     subd    #LSPD
la3     std     L_HEAD,y
        jsr     lhit            ; something hit: the beam ends
        bcs     laoff
        ldd     L_HEAD,y        ; the tail: the beam LLEN long at most
        subd    L_TAIL,y
        tst     L_DIR,y
        bne     la4
        cmpd    #LLEN
        ble     la5
        ldd     L_HEAD,y
        subd    #LLEN
        std     L_TAIL,y
        bra     la5
la4     cmpd    #-LLEN
        bge     la5
        ldd     L_HEAD,y
        addd    #LLEN
        std     L_TAIL,y
la5     ldd     L_TAIL,y        ; gone off the screen, tail and all?
        subd    <camx
        addd    #8*64
        cmpd    #(128+16)*64
        blo     la9
laoff   clr     L_ON,y
la9     leay    LA_SIZE,y
        cmpy    #LASERS+NLAS*LA_SIZE
        bne     la1
        rts

; lhit: has the beam at Y, its head gone from lh0 to L_HEAD, hit anything?
; (the nearest of what is on its line in that stretch: killed; carry set)
lhit    ldd     L_HEAD,y        ; the stretch: from s0, LSPD long
        tst     L_DIR,y
        beq     lh1
        std     <ls0
        bra     lh2
lh1     ldd     <lh0
        std     <ls0
lh2     ldx     #VISL           ; (those on the screen only)
        stx     <visq
lh3     ldx     <visq
        ldu     ,x++
        beq     lh5e
        stx     <visq
        lda     O_T,u
        beq     lh3
        cmpa    #OT_MAT
        beq     lh3
        ldd     O_X,u           ; (anything more than 8 pixels from the
        subd    <ls0            ;   stretch is not worth looking at)
        addd    #8*64
        cmpd    #LSPD+16*64
        bhs     lh5
        lda     O_T,u
        ldx     #OH
        ldb     a,x
        stb     <tmp
        ldx     #OW
        ldb     a,x
        stb     <tmp+1
        lda     L_Y,y           ; on its line?
        suba    O_Y,u
        blo     lh5
        cmpa    <tmp
        bhs     lh5
        ldd     O_X,u           ; in the stretch? e = x - s0: -W*64 < e < LSPD
        subd    <ls0
        std     <tmp2
        lda     <tmp+1
        ldb     #64
        mul
        addd    <tmp2
        ble     lh5
        ldd     <tmp2
        cmpd    #LSPD
        bge     lh5
        pshs    y
        tfr     u,y
        jsr     ekill
        puls    y
        orcc    #1
        rts
lh5     bra     lh3
lh5e    ldu     #HUMS           ; the humanoids too (the arcade's did)
lh6     lda     H_ST,u
        beq     lh8
        cmpa    #HS_SHIP
        beq     lh8
        lda     L_Y,y
        suba    H_Y,u
        blo     lh8
        cmpa    #6
        bhs     lh8
        ldd     H_X,u
        subd    <ls0
        std     <tmp2
        addd    #2*64
        ble     lh8
        ldd     <tmp2
        cmpd    #LSPD
        bge     lh8
        jsr     hkill
        orcc    #1
        rts
lh8     leau    HU_SIZE,u
        cmpu    #HUMS+NHUM*HU_SIZE
        bne     lh6
        andcc   #$FE
        rts

; ---------------------------------------------------------------------------
; humans: the humanoids walking, falling, carried
humans  ldu     #HUMS
g_hu1     lda     H_ST,u
        lbeq    g_hu9
        cmpa    #HS_WALK
        bne     g_hu3
        lda     <anim           ; walking: an eighth of a pixel a step
        anda    #7
        bne     g_hu2
        ldb     H_DIR,u
        sex
        aslb                    ; (8 64ths, either way)
        rola
        aslb
        rola
        aslb
        rola
        addd    H_X,u
        std     H_X,u
g_hu2     jsr     rnd             ; now and then, the other way
        andb    #$7F
        bne     g_hu9
        neg     H_DIR,u
        bra     g_hu9
g_hu3     cmpa    #HS_FALL
        bne     g_hu6
        ldd     H_VY,u          ; falling: faster, to 2 lines a step
        addd    #16
        cmpd    #$200
        ble     g_hu4
        ldd     #$200
g_hu4     std     H_VY,u
        addd    H_Y,u           ; (H_Y, H_YF: 8.8)
        std     H_Y,u
        cmpa    #GROUND-5
        blo     g_hu5
        lda     #GROUND-5       ; down: alive if it fell no more than 60 lines
        sta     H_Y,u
        clr     H_YF,u
        lda     #HS_WALK
        sta     H_ST,u
        lda     #GROUND-5
        suba    H_FY,u
        cmpa    #60
        bhi     hu4a
        ldx     #SC250
        jsr     addsc
        lda     #SN_SAVE
        jsr     snd
        bra     g_hu9
hu4a    jsr     hkill
        bra     g_hu9
g_hu5     jsr     hcatch          ; caught by the ship on the way?
        bra     g_hu9
g_hu6     cmpa    #HS_SHIP
        bne     g_hu9
        ldd     <plx            ; carried: under the ship, put down at the ground
        addd    #3*64
        std     H_X,u
        lda     <ply
        adda    #5
        sta     H_Y,u
        cmpa    #GROUND-6
        blo     g_hu9
        lda     #GROUND-5
        sta     H_Y,u
        lda     #HS_WALK
        sta     H_ST,u
        clr     <carry
        ldx     #SC500
        jsr     addsc
        lda     #SN_SAVE
        jsr     snd
g_hu9     leau    HU_SIZE,u
        cmpu    #HUMS+NHUM*HU_SIZE
        lbne    g_hu1
        rts

; hcatch: the falling humanoid at U, if it touches the ship: carried
hcatch  tst     <plon
        beq     hc9
        tst     <carry
        bne     hc9
        ldd     H_X,u
        subd    <plx
        addd    #2*64
        cmpd    #11*64
        bhs     hc9
        lda     H_Y,u
        adda    #6
        suba    <ply
        blo     hc9
        cmpa    #10
        bhs     hc9
        lda     #HS_SHIP
        sta     H_ST,u
        inc     <carry
        ldx     #SC500
        jsr     addsc
        lda     #SN_CATCH
        jmp     snd
hc9     rts

; hkill: the humanoid at U dead; the planet with it if it was the last
hkill   clr     H_ST,u
        lda     #SN_HDIE
        jsr     snd
        lda     <cora
        sta     <bcol
        ldx     H_X,u
        lda     H_Y,u
        ldb     #6
        pshs    u
        jsr     boom
        puls    u
        ; fall into planetck
planetck tst    <planet
        beq     pk9a
        pshs    y
        bsr     pkgo
        puls    y,pc
pk9a    rts
pkgo    ldx     #HUMS
pk1     tst     H_ST,x
        bne     pk9             ; one still alive
        leax    HU_SIZE,x
        cmpx    #HUMS+NHUM*HU_SIZE
        bne     pk1
        clr     <planet         ; none: the planet is gone
        lda     #4
        sta     <flash
        lda     #SN_PLANET
        jsr     snd
        ldy     #OBJS           ; and every lander a mutant
pk2     lda     O_T,y
        cmpa    #OT_LANDER
        bne     pk3
        lda     #OT_MUTANT
        sta     O_T,y
        clr     O_ST,y
pk3     lda     O_K,y
        cmpa    #OT_LANDER
        bne     pk4
        lda     #OT_MUTANT
        sta     O_K,y
pk4     leay    OB_SIZE,y
        cmpy    #OBJS+NOBJ*OB_SIZE
        bne     pk2
pk9     rts

; ---------------------------------------------------------------------------
; bullets: the enemies' shots and the bombers' mines
bullets ldy     #BULS
bu1     lda     B_T,y
        beq     bu9
        dec     B_LIFE,y
        beq     buoff
        cmpa    #BT_MINE
        beq     bu5
        ldd     B_X,y
        addd    B_DX,y
        std     B_X,y
        ldd     B_Y,y
        addd    B_DY,y
        std     B_Y,y
        cmpa    #33             ; off the playfield: gone
        blo     buoff
        cmpa    #190
        bhs     buoff
bu5     tst     <plon           ; into the ship?
        beq     bu9
        ldd     B_X,y
        subd    <plx
        cmpd    #9*64
        bhs     bu9
        lda     B_Y,y
        suba    <ply
        cmpa    #4
        bhs     bu9
        clr     B_T,y
        jmp     pdie
buoff   clr     B_T,y
bu9     leay    BU_SIZE,y
        cmpy    #BULS+NBUL*BU_SIZE
        bne     bu1
        rts

; efire: the enemy at Y shoots at the ship, if it is near enough
efire   tst     <grace          ; (just back after a death: no shots yet)
        bne     ef9
        jsr     rnd             ; its aim: anywhere along the ship, give or take
        andb    #15
        lda     #64
        mul
        addd    <plx
        subd    #4*64
        subd    O_X,y
        addd    #100*64         ; within 100 pixels either way
        cmpd    #200*64
        bhs     ef9
        subd    #100*64
        ldx     #BULS
ef1     tst     B_T,x
        beq     ef2
        leax    BU_SIZE,x
        cmpx    #BULS+NBUL*BU_SIZE
        bne     ef1
ef9     rts
ef2     asra                    ; across: the distance / 32 a step
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        std     B_DX,x
        jsr     rnd             ; down: likewise (give or take 4 lines)
        andb    #7
        addb    <ply
        subb    #2
        tfr     b,a
        suba    O_Y,y
        tfr     a,b
        sex
        aslb
        rola
        aslb
        rola
        aslb
        rola
        std     B_DY,x
        ldd     O_X,y
        addd    #2*64
        std     B_X,x
        lda     O_Y,y
        adda    #2
        sta     B_Y,x
        clr     B_YF,x
        lda     #45
        sta     B_LIFE,x
        lda     #BT_SHOT
        sta     B_T,x
        lda     #SN_ESHOT
        jmp     snd

; ---------------------------------------------------------------------------
; parts: the pieces flying
parts   tst     <npart
        beq     pa99
        clr     <npart
        ldy     #PARTS
pa1     lda     P_LIFE,y
        beq     pa9
        dec     P_LIFE,y
        ldb     P_DX,y          ; across: P_DX x 4
        sex
        aslb
        rola
        aslb
        rola
        addd    P_X,y
        std     P_X,y
        ldb     P_DY,y          ; down: P_DY / 16 lines
        sex
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        addd    P_Y,y
        std     P_Y,y
        cmpa    #32             ; out of the playfield: gone
        blo     paoff
        cmpa    #191
        bhs     paoff
        inc     <npart          ; (still flying: counted)
        bra     pa9
paoff   clr     P_LIFE,y
pa9     leay    PA_SIZE,y
        cmpy    #PARTS+NPART*PA_SIZE
        bne     pa1
pa99    rts

; boom: an explosion of B pieces at world X, line A, in the colours of
; colour mask <bcol and white, flying out from it
boom    sta     <tmp3
        stx     <tmp4
        stb     <tmp3+1
        jsr     rnd
        andb    #15
        stb     <bdir           ; where round they start
        ldy     #PARTS
bo1     tst     <tmp3+1
        beq     bo9
bo2     tst     P_LIFE,y        ; a free piece
        beq     bo3
        leay    PA_SIZE,y
        cmpy    #PARTS+NPART*PA_SIZE
        bne     bo2
bo9     rts
bo3     ldx     #EXD            ; its direction: one of sixteen, round
        ldb     <bdir
        andb    #15
        aslb
        abx
        lda     ,x
        sta     P_DX,y
        lda     1,x
        sta     P_DY,y
        lda     <bdir           ; every other one half as fast
        bita    #16
        beq     bo4
        asr     P_DX,y
        asr     P_DY,y
bo4     ldd     <tmp4
        std     P_X,y
        lda     <tmp3
        sta     P_Y,y
        clr     P_YF,y
        jsr     rnd
        andb    #7
        addb    #14
        stb     P_LIFE,y
        inc     <npart
        lda     <bcol
        bitb    #1
        beq     bo5
        lda     <cwht
bo5     sta     P_C,y
        lda     <bdir
        adda    #5              ; (round by 5 of 16: spread, then the rest)
        sta     <bdir
        dec     <tmp3+1
        leay    PA_SIZE,y
        cmpy    #PARTS+NPART*PA_SIZE
        bne     bo1
        rts

; ---------------------------------------------------------------------------
; phit: the ship into an enemy (both blown up), and the score's extras
phit    tst     <plon
        beq     ph9
        ldx     #VISL
        stx     <visq
ph1     ldx     <visq
        ldy     ,x++
        beq     ph9
        stx     <visq
        lda     O_T,y
        beq     ph1
        cmpa    #OT_MAT
        beq     ph1
        ldd     O_X,y           ; (more than 9 pixels away: not near)
        subd    <plx
        addd    #9*64
        cmpd    #18*64
        bhs     ph5
        lda     O_T,y
        ldx     #OW
        ldb     a,x
        lda     #64
        mul
        std     <tmp            ; its width, 64ths
        ldd     O_X,y           ; e = x - plx: -W*64 < e < 9*64
        subd    <plx
        std     <tmp2
        addd    <tmp
        ble     ph5
        ldd     <tmp2
        cmpd    #9*64
        bge     ph5
        lda     O_T,y           ; lines: its top above the ship's bottom, its
        ldx     #OH             ;   bottom below the ship's top
        ldb     a,x
        addb    O_Y,y
        cmpb    <ply
        bls     ph5
        lda     <ply
        adda    #4
        cmpa    O_Y,y
        bls     ph5
        jsr     ekill
        jmp     pdie
ph5     bra     ph1
ph9     rts

; pdie: the ship blown up
pdie    tst     <plon
        beq     pd9
        clr     <plon
        lda     #GS_DEAD
        sta     <gstate
        lda     #75             ; two and a half seconds
        sta     <gtim
        lda     #3
        sta     <flash
        clra
        jsr     sloop
        lda     #SN_DIE
        jsr     snd
        tst     <carry          ; a humanoid it carried falls
        beq     pd1
        clr     <carry
        ldu     #HUMS
pd0     lda     H_ST,u
        cmpa    #HS_SHIP
        bne     pd0a
        lda     #HS_FALL
        sta     H_ST,u
        lda     H_Y,u
        sta     H_FY,u
        ldd     #0
        std     H_VY,u
pd0a    leau    HU_SIZE,u
        cmpu    #HUMS+NHUM*HU_SIZE
        bne     pd0
pd1     lda     <cwht           ; the pieces: white and orange, everywhere
        sta     <bcol
        ldx     <plx
        leax    4*64,x
        lda     <ply
        adda    #2
        ldb     #20
        jsr     boom
        lda     <cora
        sta     <bcol
        ldx     <plx
        leax    4*64,x
        lda     <ply
        adda    #2
        ldb     #16
        jsr     boom
pd9     rts

; ---------------------------------------------------------------------------
; wavechk: landers to bring in, baiters to send, and the wave's end
QUIET   equ     60              ; (steps of an empty screen that bring more)
wavechk tst     <nowave         ; (the tests' switch: waves held still)
        beq     wck0
        rts
wck0    ldd     <wtime
        addd    #1
        std     <wtime
        lda     <nlm            ; landers and mutants about (counted by enemies)
        sta     <tmp
        lda     <nlv            ; the screen empty of them for two seconds?
        beq     wc0
        clr     <quiet
        bra     wc0b
wc0     lda     <quiet
        inca
        beq     wc0b
        sta     <quiet
wc0b    tst     <wlrem
        bne     wc0a
        lda     <quiet          ; none still to come: an empty screen for two
        cmpa    #QUIET          ;   seconds calls back some of those left
        blo     wc2
        clr     <quiet
        jsr     recall
        bra     wc2
wc0a    ldd     <wltim          ; the next group of five: when it is due, or
        subd    #1              ;   when there is nearly nothing left, or
        std     <wltim          ;   nothing on the screen for a while
        beq     wc1
        lda     <tmp
        cmpa    #2
        blo     wc1
        lda     <quiet
        cmpa    #QUIET
        blo     wc2
wc1     clr     <quiet
        jsr     lgroup
        ldd     #240            ; eight seconds to the next
        std     <wltim
wc2     ldd     <wtime          ; baiters, once the wave has gone on long enough
        cmpd    <wbait
        blo     wc3
        addd    #300            ; (and one more every ten seconds)
        std     <wbait
        jsr     nbaiters
        cmpa    #3
        bhs     wc3
        lda     #OT_BAITER
        jsr     nearspawn
        lda     #SN_BAITER
        jsr     snd
wc3     tst     <wlrem          ; all done?
        bne     wc9
        tst     <nlm
        bne     wc9
        jmp     towave
wc9     rts

; recall: up to three of the landers and mutants left, wherever they are,
; materializing again on the screen (not one carrying a humanoid off)
recall  clr     <lgn
        ldy     #OBJS
rc1     lda     O_T,y
        cmpa    #OT_MUTANT
        beq     rc2
        cmpa    #OT_LANDER
        bne     rc8
        lda     O_ST,y
        cmpa    #LS_LIFT
        beq     rc8
rc2     lda     O_T,y
        sta     O_K,y
        lda     #OT_MAT
        sta     O_T,y
        clr     O_ST,y
        clr     O_H,y
        lda     #16
        sta     O_T2,y
        tfr     y,x
        ldb     <lgn
        pshs    y
        jsr     nearpos
        puls    y
        lda     #SN_MATER
        jsr     snd
        inc     <lgn
        lda     <lgn
        cmpa    #3
        bhs     rc9
rc8     leay    OB_SIZE,y
        cmpy    #OBJS+NOBJ*OB_SIZE
        bne     rc1
rc9     rts

; countl: B the landers, mutants and materializing ones about, A the
; landers among them
countl  clrb
        ldx     #OBJS
g_cl1   lda     ,x              ; (O_T)
        cmpa    #OT_LANDER
        beq     g_cl2
        cmpa    #OT_MUTANT
        beq     g_cl2
        cmpa    #OT_MAT
        bne     cl4
g_cl2   incb
cl4     leax    OB_SIZE,x
        cmpx    #OBJS+NOBJ*OB_SIZE
        bne     g_cl1
        rts

nbaiters clra
        ldx     #OBJS
nb1     ldb     O_T,x
        cmpb    #OT_BAITER
        bne     nb2
        inca
nb2     leax    OB_SIZE,x
        cmpx    #OBJS+NOBJ*OB_SIZE
        bne     nb1
        rts

; lgroup: five landers (or what is left) materializing
lgroup  lda     <wlrem
        cmpa    #5
        bls     lg1
        lda     #5
lg1     sta     <tmp+1
        nega
        adda    <wlrem
        sta     <wlrem
        clr     <lgn            ; (the first three of a group come in on the
lg2     tst     <tmp+1          ;   screen, where the ship can see them; the
        beq     lg9             ;   others further off)
        lda     #OT_LANDER
        tst     <planet
        bne     lg3
        lda     #OT_MUTANT      ; no planet: they come as mutants
lg3     ldb     <lgn
        cmpb    #3
        bhs     lg4
        jsr     matnear         ; (B: the first over a humanoid)
        bra     lg5
lg4     jsr     matspawn
lg5     inc     <lgn
        dec     <tmp+1
        bra     lg2
lg9     rts
