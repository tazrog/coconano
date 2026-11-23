; ===========================================================================
; game.asm -- TOWER SPY's rules: the spy, the lifts, the agents, the shots,
; the lamps, the camera, the HUD.  update runs once a frame (30 a second).
; ===========================================================================

; the jump: how high the feet are at each step
jtab    fcb     0,3,6,8,10,11,12,12,12,11,10,8,6,3
JUMPN   equ     14

; rand: A = a random byte (a 16-bit shift register)
rand    pshs    b
        ldd     <rnd
        lsra
        rorb
        bcc     rn1
        eora    #$B4
rn1     std     <rnd
        tfr     b,a
        adda    <frame
        puls    b,pc

; addsc: D = points (BCD, four figures) onto the score
addsc   pshs    d
        lda     <score+2
        adda    1,s
        daa
        sta     <score+2
        lda     <score+1
        adca    ,s
        daa
        sta     <score+1
        lda     <score
        adca    #0
        daa
        sta     <score
        lda     #1
        sta     <hudd
        puls    d,pc

; plst: B = the spy's storey
plst    ldd     <plf
        lbra    storey

; carptr: A = a lift's number -> X
carptr  ldb     #16
        mul
        ldx     #CARS
        abx
        rts

; ---------------------------------------------------------------------------
; a level: the lifts, doors and lamps from the level's table, the spy on
; the roof, nobody else about
levinit lda     <level
        anda    #NLEVELS-1
        lsla
        ldx     #levtab
        ldx     a,x
        ; the lifts
        lda     ,x+
        sta     <ncar
        sta     <t0
        ldu     #CARS
li1     lda     ,x+
        sta     C_X,u
        ldb     ,x+
        lbsr    stline
        std     C_TOP,u
        ldb     ,x+
        lbsr    stline
        std     C_BOT,u
        ldb     ,x+
        lbsr    stline
        std     C_Y,u
        clr     C_ST,u
        lbsr    rand
        anda    #31
        adda    #10
        sta     C_T,u
        lda     #1
        sta     C_DIR,u
        leau    16,u
        dec     <t0
        bne     li1
        ; the doors
        clr     <files
        lda     ,x+
        sta     <ndoor
        sta     <t0
        ldu     #DOORS
li2     lda     ,x+
        sta     D_S,u
        lda     ,x+
        sta     D_X,u
        lda     ,x+
        sta     D_V,u
        beq     li3
        inc     <files
li3     clr     D_T,u
        leau    6,u
        dec     <t0
        bne     li2
        ; the lamps
        lda     ,x+
        sta     <nlamp
        sta     <t0
        ldu     #LAMPS
li4     lda     ,x+
        sta     L_S,u
        lda     ,x+
        sta     L_X,u
        lda     #1
        sta     L_V,u
        leau    5,u
        dec     <t0
        bne     li4
        lda     #184
        sta     <gcx
        ; how hard: agents about at once, how often they come and shoot
        lda     <level
        lsra
        adda    #2
        cmpa    #NENEMY
        bls     li5
        lda     #NENEMY
li5     sta     <maxen
        lda     <level
        ldb     #8
        mul
        lda     #100
        pshs    b
        suba    ,s+
        bcs     li6
        cmpa    #36
        bhs     li7
li6     lda     #36
li7     sta     <spawnr
        sta     <spawnt
        lda     <level
        ldb     #6
        mul
        lda     #80
        pshs    b
        suba    ,s+
        bcs     li8
        cmpa    #26
        bhs     li9
li8     lda     #26
li9     sta     <ecool
        lda     #3
        ldb     <level
        cmpb    #3
        blo     li10
        lda     #4
li10    sta     <espd           ; (the agents' shots' speed)
        ; the spy, on the roof
        lda     #16
        sta     <plx
        ldd     #ROOF*FLH+FEETROW
        std     <plf
        clr     <pld
        lda     #PS_INTRO
        sta     <pls
        lda     #150
        sta     <plt
        clr     <plj
        clr     <pljy
        clr     <pldk
        clr     <plsh
        clr     <plcool
        clr     <plride
        clr     <plinv
        clr     <planim
        clr     <fll
        clr     <blackt
        clr     <lockt
        lbsr    clearfoes
        ldd     #0
        std     <camy
        rts

; clearfoes: no agents, no shots, the doors they opened shut
clearfoes
        ldx     #ENEMY
cf1     clr     ,x+
        cmpx    #SHOTS+NSHOTS*8
        blo     cf1
        ldx     #DOORS
        ldb     <ndoor
        beq     cf9
cf2     lda     D_V,x
        cmpa    #2
        bne     cf3
        clr     D_V,x
cf3     leax    6,x
        decb
        bne     cf2
cf9     rts

; ---------------------------------------------------------------------------
update  inc     <frame
        lda     <lockt
        beq     up1
        dec     <lockt
up1     lda     <msgt
        beq     up2
        cmpa    #$FF            ; (stays up)
        beq     up2
        dec     <msgt
up2     lbsr    upd_player
        lbsr    upd_cars
        lbsr    upd_enemies
        lbsr    upd_shots
        lbsr    upd_lamp
        lbsr    spawn
        lbsr    upd_cam
        ; the lights coming back on
        lda     <blackt
        beq     up3
        dec     <blackt
        bne     up3
        clra
        lbsr    setpal
up3     ; a life every 10,000
        lda     <score
        cmpa    <lastsc
        beq     up4
        sta     <lastsc
        lda     <lives
        cmpa    #9
        bhs     up4
        inc     <lives
        inc     <hudd
        ldx     #x_life
        lbsr    sfxtone
up4     tst     <hudd
        beq     up5
        lbsr    drawhud
        clr     <hudd
up5     rts

; ---------------------------------------------------------------------------
; the spy

upd_player
        lda     <pls
        lsla
        ldx     #pstates
        jmp     [a,x]
pstates fdb     pl_play,pl_door,pl_dead,pl_exit,pl_intro,pl_over,pl_clear

pl_intro
        dec     <plt
        bne     pi9
        clr     <pls
        clr     <msgt
        ldx     #t_game
        lbsr    playtune
pi9     rts

pl_door dec     <plt
        bne     pd9
        lda     <pldoor
        ldb     #6
        mul
        ldx     #DOORS
        abx
        clr     D_V,x           ; the file is taken: the door is an agents' door now
        clr     <pls
        dec     <files
        ldd     #$0500
        lbsr    addsc
        ldx     #x_doc1
        lbsr    sfxtone
        tst     <files
        bne     pd9
        ldx     #s_allfiles
        lda     #90
        lbsr    showmsg
pd9     rts

pl_dead dec     <plt
        bne     pdd9
        inc     <hudd
        dec     <lives
        beq     pdd1
        ; back again where it happened, out of any shaft
        lbsr    clearfoes
        clr     <fll
        lda     #60
        sta     <plinv
        clr     <pls
        clr     <plj
        clr     <pljy
        clr     <pldk
        lbsr    outshaft
        ldx     #t_game
        lbsr    playtune
pdd9    rts
pdd1    lda     #PS_OVER
        sta     <pls
        lda     #200
        sta     <plt
        ldx     #s_over
        lda     #$FF
        lbsr    showmsg
        ldx     #t_over
        lbsr    playtune
        rts

pl_over dec     <plt
        bne     po9
        ; a high score?
        ldd     <score
        cmpd    <hisc
        blo     po1
        bhi     po0
        lda     <score+2
        cmpa    <hisc+2
        bls     po1
po0     ldd     <score
        std     <hisc
        lda     <score+2
        sta     <hisc+2
po1     lda     #2
        sta     <gst            ; (the title)
po9     rts

pl_exit lda     <gcx
        adda    #2
        sta     <gcx
        cmpa    #250
        blo     pe9
        lda     #PS_CLEAR
        sta     <pls
        lda     #150
        sta     <plt
        ldd     #$2000          ; the bonus
        lbsr    addsc
        ldx     #s_clear
        lda     #$FF
        lbsr    showmsg
        ldx     #t_clear
        lbsr    playtune
pe9     rts

pl_clear
        dec     <plt
        bne     pc9_
        inc     <level
        lda     #3
        sta     <gst            ; (the next level)
pc9_    rts

; outshaft: the spy moved out of a shaft whose lift is not at this floor
outshaft
        ldx     #CARS
        lda     <ncar
        sta     <t0
os1     ldd     C_Y,x
        addd    #FEETROW
        cmpd    <plf
        beq     os3             ; (the lift is here: fine)
        lbsr    plst
        stb     <t1
        ldd     C_TOP,x
        lbsr    storey
        cmpb    <t1
        bhi     os3
        ldd     C_BOT,x
        lbsr    storey
        cmpb    <t1
        blo     os3
        lda     <plx
        adda    #16
        cmpa    C_X,x
        bls     os3
        lda     C_X,x
        adda    #24
        cmpa    <plx
        bls     os3
        lda     C_X,x
        suba    #18
        cmpa    #8
        bhs     os2
        lda     C_X,x
        adda    #26
os2     sta     <plx
os3     leax    16,x
        dec     <t0
        bne     os1
        rts

pl_play lda     <plcool
        beq     pp1
        dec     <plcool
pp1     lda     <plsh
        beq     pp2
        dec     <plsh
pp2     lda     <plinv
        beq     pp3
        dec     <plinv
pp3     lda     <plj
        beq     pp_ground
        inca
        cmpa    #JUMPN
        blo     pp4
        clr     <plj
        clr     <pljy
        lbra    pp_fire
pp4     sta     <plj
        ldx     #jtab
        lda     a,x
        sta     <pljy
        lbsr    movex
        lbsr    chkexit
        lbra    pp_fire

pp_ground
        lda     <plride
        beq     pg1
        deca
        lbsr    carptr
        lda     C_ST,x
        cmpa    #1
        bne     pg1
        ldd     C_Y,x           ; riding: the feet go with the lift
        addd    #FEETROW
        std     <plf
        clr     <pldk
        lbra    pp_fire
pg1     clr     <pldk
        lbsr    incar
        beq     pg_nocar
        incb
        stb     <plride
        lda     #2
        sta     C_ST,x
        lda     <joy
        bita    #J_UP
        beq     pg2
        ldd     C_Y,x
        cmpd    C_TOP,x
        bls     pg_walk
        subd    #FLH
        std     C_TG,x
        lda     #$FF
        sta     C_DIR,x
        bra     pg3
pg2     bita    #J_DOWN
        beq     pg_walk
        ldd     C_Y,x
        cmpd    C_BOT,x
        bhs     pg_walk
        addd    #FLH
        std     C_TG,x
        lda     #1
        sta     C_DIR,x
pg3     lda     #1
        sta     C_ST,x
        lbra    pp_fire

pg_nocar
        clr     <plride
        lda     <joy
        bita    #J_DOWN
        beq     pn1
        lda     #1
        sta     <pldk
        clr     <planim
        lbra    pp_fire
pn1     lda     <joyp
        bita    #J_UP
        beq     pn2
        lbsr    doorat
        beq     pn3
        lda     D_V,x
        cmpa    #1
        bne     pn3
        ; into the door with the file
        stb     <pldoor
        lda     #2
        sta     D_V,x
        lda     #PS_DOOR
        sta     <pls
        lda     #40
        sta     <plt
        ldx     #x_door
        lbsr    sfxtone
        rts
pn2     bita    #J_JUMP
        beq     pg_walk
pn3     lda     #1
        sta     <plj
        lda     #3
        sta     <pljy
        ldx     #x_jump
        lbsr    sfxtone
        lbra    pp_fire

pg_walk lbsr    movex
        bcs     pw1
        inc     <planim
        lda     <planim
        anda    #7
        bne     pw2
        ldx     #n_step
        lbsr    sfxnoise
        bra     pw2
pw1     clr     <planim
pw2     lbsr    chkexit

pp_fire lda     <joyp
        bita    #J_FIRE
        beq     pf9
        lda     <plcool
        bne     pf9
        ; two of the spy's shots at a time
        ldx     #SHOTS
        clrb
        ldu     #0
pf1     lda     B_ON,x
        bne     pf2
        cmpu    #0
        bne     pf3
        tfr     x,u
        bra     pf3
pf2     cmpa    #1
        bne     pf3
        incb
pf3     leax    8,x
        cmpx    #SHOTS+NSHOTS*8
        blo     pf1
        cmpb    #2
        bhs     pf9
        cmpu    #0
        beq     pf9
        lda     #1
        sta     B_ON,u
        lbsr    plst
        stb     B_S,u
        ldd     <plf
        subd    #15
        tst     <pldk
        beq     pf4
        addd    #9
pf4     subb    <pljy
        sbca    #0
        std     B_Y,u
        lda     <plx
        ldb     #4
        tst     <pld
        beq     pf5
        suba    #4
        ldb     #-4
        bra     pf6
pf5     adda    #16
pf6     sta     B_X,u
        stb     B_DX,u
        lda     #8
        sta     <plcool
        sta     <plsh
        ldx     #x_shot
        lbsr    sfxtone
        ldx     #n_shot
        lbsr    sfxnoise
pf9     rts

; movex: the spy walks the way the stick is held, 2 dots.  C set: not walking
movex   lda     <joy
        bita    #J_LEFT
        beq     mx1
        lda     #1
        sta     <pld
        lda     <plx
        suba    #2
        cmpa    #8
        bhs     mx0
        lda     #8
mx0     sta     <plx
        andcc   #$FE
        rts
mx1     bita    #J_RIGHT
        beq     mx3
        clr     <pld
        lda     <plx
        adda    #2
        cmpa    #232
        bls     mx2
        lda     #232
mx2     sta     <plx
        andcc   #$FE
        rts
mx3     orcc    #1
        rts

; chkexit: at the car in the garage
chkexit lbsr    plst
        cmpb    #GARAGE
        bne     ce9
        lda     <plx
        cmpa    #176
        blo     ce9
        tst     <files
        bne     ce1
        lda     #PS_EXIT
        sta     <pls
        lbsr    stoptune
        ldx     #x_engine
        lbsr    sfxtone
        rts
ce1     lda     #172
        sta     <plx
        lda     <lockt
        bne     ce9
        lda     #90
        sta     <lockt
        ldx     #x_locked
        lbsr    sfxtone
        ldx     #s_more
        ldu     #MSGTXT
ce2     lda     ,x+
        sta     ,u+
        bne     ce2
        lda     <files
        lbsr    dec2
        stx     MSGTXT+5        ; ("FIND nn MORE FILES")
        ldx     #MSGTXT
        lda     #60
        lbsr    showmsg
ce9     rts

; dec2: A = 0-99 -> X = its two figures (as two characters)
dec2    ldb     #'0'-1
dc1     incb
        suba    #10
        bcc     dc1
        adda    #'0'+10
        pshs    a
        pshs    b
        puls    x,pc

; incar: X = the lift the spy is standing in (at this floor), B its
; number; Z set if none
incar   ldx     #CARS
        clrb
ic1     cmpb    <ncar
        bhs     ic8
        pshs    b
        ldd     C_Y,x
        addd    #FEETROW
        cmpd    <plf
        puls    b
        bne     ic2
        lda     <plx
        adda    #8
        suba    C_X,x
        cmpa    #4
        blo     ic2
        cmpa    #20
        bhs     ic2
        andcc   #$FB
        rts
ic2     leax    16,x
        incb
        bra     ic1
ic8     orcc    #4
        rts

; doorat: X = the door the spy is in front of, B its number; Z set if none
doorat  lbsr    plst
        stb     <t0
        ldx     #DOORS
        clrb
da1     cmpb    <ndoor
        bhs     da8
        lda     D_S,x
        cmpa    <t0
        bne     da2
        lda     <plx
        adda    #8
        suba    D_X,x
        cmpa    #2
        blo     da2
        cmpa    #14
        bhs     da2
        andcc   #$FB
        rts
da2     leax    6,x
        incb
        bra     da1
da8     orcc    #4
        rts

; killpl: the spy is hit
killpl  tst     <plinv
        bne     kp9
        lda     <pls
        bne     kp9
        lda     #PS_DEAD
        sta     <pls
        lda     #70
        sta     <plt
        clr     <plj
        clr     <pljy
        clr     <plride
        lbsr    stoptune
        ldx     #x_die
        lbsr    sfxtone
        ldx     #n_die
        lbsr    sfxnoise
kp9     rts

; bodytop: D = the feet's line, A? no: t0 = jump height, t1 = ducking ->
; w0 = the top line of the body, w1 = the bottom
bodyrange
        subb    <t0
        sbca    #0
        std     <w1
        tst     <t1
        bne     br1
        subd    #22
        std     <w0
        rts
br1     subd    #12
        std     <w0
        rts

; ---------------------------------------------------------------------------
; the lifts

upd_cars
        ldx     #CARS
        clr     <t2             ; the lift's number
uc1     lda     <t2
        cmpa    <ncar
        lbhs    uc9
        lda     C_ST,x
        beq     uc_wait
        cmpa    #1
        beq     uc_move
        ; held: until the spy steps out
        lda     <t2
        inca
        cmpa    <plride
        beq     uc8
        clr     C_ST,x
        lda     #30
        sta     C_T,x
        bra     uc8
uc_wait dec     C_T,x
        bne     uc8
        ldd     C_Y,x
        cmpd    C_TOP,x
        bls     uw_down
        cmpd    C_BOT,x
        bhs     uw_up
        lbsr    rand
        anda    #3
        bne     uw1
        neg     C_DIR,x
uw1     lda     C_DIR,x
        bmi     uw_up
uw_down lda     #1
        sta     C_DIR,x
        ldd     C_Y,x
        addd    #FLH
        bra     uw2
uw_up   lda     #$FF
        sta     C_DIR,x
        ldd     C_Y,x
        subd    #FLH
uw2     std     C_TG,x
        lda     #1
        sta     C_ST,x
        bra     uc8
uc_move lbsr    carmove
uc8     leax    16,x
        inc     <t2
        lbra    uc1
uc9     rts

; carmove: X = a moving lift (t2 its number)
carmove ldd     C_Y,x
        std     <w2             ; where it was
        lda     <t2
        inca
        cmpa    <plride
        bne     cm1
        lda     #2              ; with the spy in it, faster
        bra     cm2
cm1     lda     #1
cm2     tst     C_DIR,x
        bpl     cm3
        nega
cm3     tfr     a,b
        sex
        addd    C_Y,x
        std     C_Y,x
        tst     C_DIR,x
        bmi     cm4
        lbsr    crush
cm4     lda     <t2
        inca
        cmpa    <plride
        bne     cm6
        ldd     C_Y,x
        addd    #FEETROW
        std     <plf
        lda     <frame
        anda    #1
        bne     cm6
        pshs    x
        ldx     #x_hum
        lbsr    sfxtone
        puls    x
cm6     ldd     C_Y,x
        cmpd    C_TG,x
        bne     cm9
        ; there: on again if the spy still holds the stick that way
        lda     <t2
        inca
        cmpa    <plride
        bne     cm8
        lda     <pls
        bne     cm7
        tst     C_DIR,x
        bmi     cm6a
        lda     <joy
        bita    #J_DOWN
        beq     cm7
        ldd     C_Y,x
        cmpd    C_BOT,x
        bhs     cm7
        addd    #FLH
        std     C_TG,x
        rts
cm6a    lda     <joy
        bita    #J_UP
        beq     cm7
        ldd     C_Y,x
        cmpd    C_TOP,x
        bls     cm7
        subd    #FLH
        std     C_TG,x
        rts
cm7     lda     #2
        sta     C_ST,x
        rts
cm8     clr     C_ST,x
        lbsr    rand
        anda    #31
        adda    #36
        sta     C_T,x
cm9     rts

; crush: X = a lift moving down from w2: anyone whose head its floor has
; just come down past is crushed
crush   ldd     <w2
        addd    #31
        std     <w3             ; its floor's bottom before
        ; the spy
        lda     <pls
        bne     cr3
        lda     <t2
        inca
        cmpa    <plride
        beq     cr3
        lda     <plx
        adda    #8
        suba    C_X,x
        cmpa    #2
        blo     cr3
        cmpa    #22
        bhs     cr3
        lda     <pljy
        sta     <t0
        lda     <pldk
        sta     <t1
        ldd     <plf
        lbsr    bodyrange
        ldd     <w0
        cmpd    <w3
        bls     cr3
        ldd     C_Y,x
        addd    #31
        cmpd    <w0
        blo     cr3
        pshs    x
        lbsr    killpl
        ldx     #n_crash
        lbsr    sfxnoise
        puls    x
cr3     ; the agents
        ldu     #ENEMY
cr4     lda     E_ST,u
        beq     cr6
        cmpa    #3
        beq     cr6
        lda     E_X,u
        adda    #8
        suba    C_X,x
        cmpa    #2
        blo     cr6
        cmpa    #22
        bhs     cr6
        lda     E_JY,u
        sta     <t0
        lda     E_DK,u
        sta     <t1
        ldd     E_F,u
        lbsr    bodyrange
        ldd     <w0
        cmpd    <w3
        bls     cr6
        ldd     C_Y,x
        addd    #31
        cmpd    <w0
        blo     cr6
        pshs    x
        tfr     u,x
        ldd     #$0300
        lbsr    killen
        ldx     #n_crash
        lbsr    sfxnoise
        puls    x
cr6     leau    16,u
        cmpu    #ENEMY+NENEMY*16
        blo     cr4
        rts

; ---------------------------------------------------------------------------
; the agents

; killen: X = an agent, D = its points
killen  pshs    d,x
        lda     #3
        sta     E_ST,x
        lda     #24
        sta     E_T,x
        clr     E_JY,x
        clr     E_J,x
        ldd     ,s              ; (the points)
        lbsr    addsc
        ldx     #x_kill
        lbsr    sfxtone
        puls    d,x,pc

upd_enemies
        lbsr    plst
        stb     <t3             ; the spy's storey
        ldx     #ENEMY
ue1     lda     E_ST,x
        lbeq    ue8
        cmpa    #1
        bne     ue2
        dec     E_T,x           ; coming out of the door
        lbne    ue8
        lda     E_DR,x
        ldb     #6
        mul
        ldu     #DOORS
        leau    d,u
        clr     D_V,u           ; shut behind
        lda     #2
        sta     E_ST,x
        lda     #8
        sta     E_TH,x
        lbra    ue8
ue2     cmpa    #3
        bne     ue3
        dec     E_T,x
        lbne    ue8
        clr     E_ST,x
        lbra    ue8
ue3     ; about: too far from the spy and it goes
        ldb     E_S,x
        subb    <t3
        bpl     ue3a
        negb
ue3a    cmpb    #3
        bls     ue3b
        clr     E_ST,x
        lbra    ue8
ue3b    clr     E_T,x           ; (walking this frame)
        lda     E_AN,x
        beq     ue3c
        dec     E_AN,x
ue3c    lda     E_J,x
        beq     ue4
        inca
        cmpa    #JUMPN
        blo     ue3d
        clr     E_J,x
        clr     E_JY,x
        bra     ue4
ue3d    sta     E_J,x
        ldu     #jtab
        lda     a,u
        sta     E_JY,x
ue4     lda     E_DK,x
        beq     ue4a
        dec     E_DK,x
ue4a    lda     E_CL,x
        beq     ue4b
        dec     E_CL,x
ue4b    lda     <pls
        cmpa    #PS_PLAY
        lbne    ue_patrol
        lda     E_S,x
        cmpa    <t3
        lbne    ue_patrol
        ; the spy is here: a jump kick?
        lda     <plj
        beq     ue5
        lda     <pljy
        cmpa    #3
        blo     ue5
        lda     <plx
        suba    E_X,x
        bpl     ue4c
        nega
ue4c    cmpa    #12
        bhs     ue5
        ldd     #$0150
        lbsr    killen
        pshs    x
        ldx     #n_kick
        lbsr    sfxnoise
        puls    x
        lbra    ue8
ue5     ; face the spy
        clr     E_D,x
        lda     <plx
        cmpa    E_X,x
        bhs     ue5a
        inc     E_D,x
ue5a    lda     <plx
        suba    E_X,x
        bpl     ue5b
        nega
ue5b    sta     <t4             ; how far
        dec     E_TH,x
        bne     ue6
        lda     #6
        sta     E_TH,x
        lbsr    edodge
ue6     tst     E_DK,x
        bne     ue7
        tst     E_J,x
        bne     ue7
        lda     <t4
        cmpa    E_RG,x
        bls     ue7
        lda     E_D,x
        lbsr    ewalk
ue7     lda     E_CL,x
        bne     ue8
        tst     E_J,x
        bne     ue8
        lda     <t4
        cmpa    #200
        bhs     ue8
        lbsr    efire
        bra     ue8
ue_patrol
        inc     E_T,x           ; walking, on the frames it stands still too
        lda     <frame
        anda    #1
        bne     ue8
        lda     E_WK,x
        lbsr    ewalk
        bcc     ue7a
        lda     E_WK,x          ; at a wall: turn
        eora    #1
        sta     E_WK,x
ue7a    lbsr    rand
        cmpa    #4
        bhs     ue8
        lda     E_WK,x
        eora    #1
        sta     E_WK,x
ue8     leax    16,x
        cmpx    #ENEMY+NENEMY*16
        lblo    ue1
        rts

; walkf: A = x, B = 0 facing right 1 left: A = the walking frame for there.
; A pose every 4 dots along the floor, in the order of the step whichever
; way the walker goes, so the feet keep pace with the floor.
walkf   tstb
        beq     wf1
        coma                    ; going left: the step runs the other way
wf1     lsra
        lsra
        anda    #3
        pshs    x
        ldx     #walkt
        lda     a,x
        puls    x,pc
walkt   fcb     1,7,2,8         ; the stride, closing, the pass, opening

; ewalk: X = an agent, A = 0 right 1 left: a dot that way.  C set: a wall
ewalk   sta     E_D,x
        inc     E_T,x
        tsta
        bne     ew1
        lda     E_X,x
        cmpa    #232
        bhs     ew9
        inc     E_X,x
        andcc   #$FE
        rts
ew1     lda     E_X,x
        cmpa    #8
        bls     ew9
        dec     E_X,x
        andcc   #$FE
        rts
ew9     orcc    #1
        rts

; edodge: X = an agent: one of the spy's shots coming at it?  Duck a
; high one, jump a low one -- sometimes
edodge  ldu     #SHOTS
ed1     lda     B_ON,u
        cmpa    #1
        bne     ed4
        lda     B_S,u
        cmpa    E_S,x
        bne     ed4
        lda     B_X,u
        suba    E_X,x
        tst     B_DX,u
        bmi     ed2
        nega                    ; coming from the left: shot x < agent x
ed2     ; A = how far it has to come (if coming at it)
        cmpa    #8
        blo     ed4
        cmpa    #64
        bhs     ed4
        lbsr    rand
        pshs    a
        lda     <level
        lsla
        lsla
        lsla
        lsla
        adda    #90
        cmpa    ,s+
        bls     ed4
        ldd     E_F,x
        subd    #10
        cmpd    B_Y,u
        bhi     ed3
        lda     E_J,x           ; low: jump
        bne     ed4
        lda     #1
        sta     E_J,x
        rts
ed3     lda     #20             ; high: duck
        sta     E_DK,x
        rts
ed4     leau    8,u
        cmpu    #SHOTS+NSHOTS*8
        blo     ed1
        rts

; efire: X = an agent shoots (three of their shots at most)
efire   ldu     #SHOTS
        clrb
        ldy     #0
ef1     lda     B_ON,u
        bne     ef2
        cmpy    #0
        bne     ef3
        tfr     u,y
        bra     ef3
ef2     cmpa    #2
        bne     ef3
        incb
ef3     leau    8,u
        cmpu    #SHOTS+NSHOTS*8
        blo     ef1
        cmpb    #3
        bhs     ef9
        cmpy    #0
        beq     ef9
        lda     #2
        sta     B_ON,y
        lda     E_S,x
        sta     B_S,y
        ldd     E_F,x
        subd    #6
        tst     E_DK,x
        bne     ef4
        lbsr    rand
        anda    #1
        bne     ef4
        ldd     E_F,x
        subd    #15
        bra     ef5
ef4     ldd     E_F,x
        subd    #6
ef5     std     B_Y,y
        lda     E_X,x
        ldb     <espd
        tst     E_D,x
        beq     ef6
        suba    #4
        negb
        bra     ef7
ef6     adda    #16
ef7     sta     B_X,y
        stb     B_DX,y
        lda     #8
        sta     E_AN,x
        lbsr    rand
        anda    #31
        adda    <ecool
        sta     E_CL,x
        pshs    x
        ldx     #n_eshot
        lbsr    sfxnoise
        puls    x
ef9     rts

; spawn: now and then an agent comes out of a blue door near the spy
spawn   lda     <pls
        bne     sp9
        dec     <spawnt
        bne     sp9
        lda     <spawnr
        sta     <spawnt
        ; room for one more?
        ldx     #ENEMY
        clrb
        ldu     #0
sp1     lda     E_ST,x
        beq     sp2
        incb
        bra     sp3
sp2     cmpu    #0
        bne     sp3
        tfr     x,u
sp3     leax    16,x
        cmpx    #ENEMY+NENEMY*16
        blo     sp1
        cmpb    <maxen
        bhs     sp9
        cmpu    #0
        beq     sp9
        lbsr    plst
        stb     <t3
        ; a door on the spy's floor, not too near; or one a floor away
        clr     <t5
sp4     ldx     #DOORS
        clrb
        ldy     #0              ; the last that would do
sp5     cmpb    <ndoor
        bhs     sp7
        lda     D_V,x
        bne     sp6
        lda     D_S,x
        suba    <t3
        tst     <t5
        beq     sp5a
        bpl     sp5b
        nega
sp5b    cmpa    #1
        bne     sp6
        bra     sp5c
sp5a    tsta
        bne     sp6
sp5c    lda     D_X,x
        suba    <plx
        bpl     sp5d
        nega
sp5d    cmpa    #44
        blo     sp6
        tfr     x,y
        stb     <t4
        lbsr    rand
        anda    #3
        beq     sp8             ; (one of them, at random)
sp6     leax    6,x
        incb
        bra     sp5
sp7     cmpy    #0
        beq     sp7a
        tfr     y,x
        ldb     <t4
        bra     sp8
sp7a    tst     <t5
        bne     sp9
        inc     <t5
        bra     sp4
sp8     ; out it comes
        stb     E_DR,u
        lda     #2
        sta     D_V,x
        lda     #1
        sta     E_ST,u
        lda     #14
        sta     E_T,u
        lda     D_X,x
        sta     E_X,u
        ldb     D_S,x
        stb     E_S,u
        lbsr    stline
        addd    #FEETROW
        std     E_F,u
        clr     E_D,u
        lda     <plx
        cmpa    E_X,u
        bhs     sp8a
        inc     E_D,u
sp8a    lda     E_D,u
        sta     E_WK,u
        clr     E_J,u
        clr     E_JY,u
        clr     E_DK,u
        clr     E_AN,u
        lbsr    rand
        anda    #31
        adda    #24
        sta     E_CL,u
        lbsr    rand
        anda    #63
        adda    #28
        sta     E_RG,u
        lda     #8
        sta     E_TH,u
        ldx     #x_door
        lbsr    sfxtone
sp9     rts

; ---------------------------------------------------------------------------
; the shots

upd_shots
        ldx     #SHOTS
us1     lda     B_ON,x
        lbeq    us8
        lda     B_X,x
        adda    B_DX,x
        sta     B_X,x
        cmpa    #4
        lblo    us_gone
        cmpa    #248
        lbhs    us_gone
        lda     B_ON,x
        cmpa    #1
        lbne    us_agent
        ; the spy's: an agent?
        ldu     #ENEMY
us2     lda     E_ST,u
        cmpa    #2
        bne     us3
        lda     E_S,u
        cmpa    B_S,x
        bne     us3
        lda     B_X,x
        adda    #2
        suba    E_X,u
        cmpa    #3
        blo     us3
        cmpa    #13
        bhs     us3
        lda     E_JY,u
        sta     <t0
        lda     E_DK,u
        sta     <t1
        ldd     E_F,u
        lbsr    bodyrange
        lbsr    shotin
        bcs     us3
        pshs    x
        tfr     u,x
        ldd     #$0100
        lbsr    killen
        puls    x
        lbra    us_gone
us3     leau    16,u
        cmpu    #ENEMY+NENEMY*16
        blo     us2
        ; a lamp?
        ldb     B_S,x
        lbsr    stline
        std     <w0
        ldd     B_Y,x
        subd    <w0
        cmpd    #5
        lbgt    us8
        ldu     #LAMPS
        ldb     <nlamp
        lbeq    us8
us4     lda     L_V,u
        beq     us5
        lda     L_S,u
        cmpa    B_S,x
        bne     us5
        lda     B_X,x
        adda    #2
        suba    L_X,u
        cmpa    #12
        bhs     us5
        ; down it comes, and the lights go out
        clr     L_V,u
        lda     #1
        sta     <fll
        lda     L_X,u
        sta     <flx
        lda     L_S,u
        sta     <fls
        ldd     <w0
        std     <fly
        clr     <flv
        lda     #75
        sta     <blackt
        lda     #4
        lbsr    setpal
        ldd     #$0050
        lbsr    addsc
        pshs    x
        ldx     #n_glass
        lbsr    sfxnoise
        ldx     #x_fall
        lbsr    sfxtone
        puls    x
        bra     us_gone
us5     leau    5,u
        decb
        bne     us4
        bra     us8
us_agent
        ; an agent's: the spy?
        lda     <pls
        bne     us8
        lda     <plinv
        bne     us8
        lbsr    plst
        cmpb    B_S,x
        bne     us8
        lda     B_X,x
        adda    #2
        suba    <plx
        cmpa    #3
        blo     us8
        cmpa    #13
        bhs     us8
        lda     <pljy
        sta     <t0
        lda     <pldk
        sta     <t1
        ldd     <plf
        lbsr    bodyrange
        bsr     shotin
        bcs     us8
        pshs    x
        lbsr    killpl
        puls    x
us_gone clr     B_ON,x
us8     leax    8,x
        cmpx    #SHOTS+NSHOTS*8
        lblo    us1
        rts

; shotin: X = a shot: C clear if its lines are within w0-w1
shotin  ldd     B_Y,x
        addd    #1
        cmpd    <w0
        blo     si9
        ldd     B_Y,x
        cmpd    <w1
        bhi     si9
        andcc   #$FE
        rts
si9     orcc    #1
        rts

; ---------------------------------------------------------------------------
; a lamp coming down: on whoever is under it
upd_lamp
        tst     <fll
        beq     ul9
        lda     <flv
        cmpa    #6
        bhs     ul1
        inc     <flv
ul1     ldb     <flv
        clra
        addd    <fly
        std     <fly
        addd    #5
        std     <w2             ; its bottom
        ; the agents
        ldu     #ENEMY
ul2     lda     E_ST,u
        cmpa    #2
        bne     ul3
        lda     E_S,u
        cmpa    <fls
        bne     ul3
        lda     E_X,u
        adda    #8
        suba    <flx
        cmpa    #14
        bhs     ul3
        ldd     E_F,u
        subd    #22
        cmpd    <w2
        bhi     ul3
        tfr     u,x
        ldd     #$0300
        lbsr    killen
ul3     leau    16,u
        cmpu    #ENEMY+NENEMY*16
        blo     ul2
        ; the spy
        lda     <pls
        bne     ul4
        lbsr    plst
        cmpb    <fls
        bne     ul4
        lda     <plx
        adda    #8
        suba    <flx
        cmpa    #14
        bhs     ul4
        ldd     <plf
        subd    #22
        subb    <pljy
        sbca    #0
        cmpd    <w2
        bhi     ul4
        lbsr    killpl
ul4     ; on the floor?
        ldb     <fls
        lbsr    stline
        addd    #22
        cmpd    <fly
        bhi     ul9
        clr     <fll
        ldx     #n_crash
        lbsr    sfxnoise
ul9     rts

; ---------------------------------------------------------------------------
; the camera: the spy's floor a little above the middle

upd_cam ldd     <plf
        subd    #FEETROW+72
        bpl     uc_1
        ldd     #0
uc_1    cmpd    #CAMMAX
        bls     uc_2
        ldd     #CAMMAX
uc_2    std     <w0
        subd    <camy
        beq     uc_9
        bmi     uc_up
        cmpd    #4
        bls     uc_3
        ldd     #4
uc_3    addd    <camy
        std     <camy
        rts
uc_up   cmpd    #-4
        bge     uc_3
        ldd     #-4
        bra     uc_3
uc_9    rts

