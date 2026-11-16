; ===========================================================================
; game.asm -- the rules: the car, the track, the other cars, the laps
;
; A game is a qualifying lap against the clock, then a race of NLAPS laps.
; The qualifying lap's time decides the place on the grid (and points);
; the race starts from the grid on the lights, with RTIME seconds, and
; each lap done gives XTIME more.  The clock running out ends it.
;
; The car: two gears (LO pulls hard to 170 km/h, HI slowly from low down
; but on to 300), the throttle, a brake; on the grass it slows and shakes.
; Steering moves it across (more the faster it goes), and a bend pulls it
; to the outside by its curvature x the speed squared.  It crashes into a
; car level with it, or a sign beside the road, and a new one comes out
; after a pause.
;
; Points: 10 for every 256 units along, 50 for each car passed, the
; qualifying place's, and at the finish 200 for every second left.
; ===========================================================================

; rules: a step (a field)
rules   ldd     <gtim
        addd    #1
        std     <gtim
        jsr     sndtick
        ldd     <msgt
        beq     ru1
        subd    #1
        std     <msgt
ru1     lda     <gstate
        asla
        ldx     #RTAB
        jmp     [a,x]
RTAB    fdb     r_title,r_hof,r_drive,r_over,r_init

; random: the next random number, in D (B the better byte)
random  ldd     <seed
        lsra
        rorb
        bcc     rnd1
        eora    #$B4
rnd1     std     <seed
        rts

; addsc: the BCD in D (0000-9999) on the score; addbx: on the three BCD
; bytes at X
addsc   pshs    x
        ldx     #score
        bsr     addbx
        puls    x,pc
addbx   pshs    d
        lda     2,x
        adda    1,s
        daa
        sta     2,x
        lda     1,x
        adca    ,s
        daa
        sta     1,x
        lda     ,x
        adca    #0
        daa
        sta     ,x
        puls    d,pc

; lanek: a lane from A's low bits, in D
lanek   anda    #3
        asla
        ldu     #LANES
        ldd     a,u
        rts
LANES   fdb     -LANE,LANE,0,LANE

; ---------------------------------------------------------------------------
; newgame: a game: the qualifying lap
newgame clr     <score
        clr     <score+1
        clr     <score+2
        lda     #1
        sta     <qual
        clr     <nextst
        jsr     trkstart
        jsr     carsq
        lda     #QTIME
        sta     <tsec
        lda     #60
        sta     <tfld
        ldd     #0
        std     <startt
        std     <lapf
        std     <gtim
        lda     #GS_DRIVE
        sta     <gstate
        ldx     #s_prep
        ldu     #s_qual
        ldd     #180
        jmp     setmsg

; trkstart: the car standing just short of the line, in the middle
trkstart ldd    #$FEC0
        std     <camz
        clr     <camz+2
        ldd     #SEGLAST
        std     <camseg
        ldd     #320
        std     <camrem
        ldd     #0
        std     <v
        std     <plx
        clr     <gear
        clr     <lap
        clr     <crasht
        clr     <bounce
        clr     <offrd
        clr     <drift
        clr     <units
        ldx     #SIGNS          ; the first sign ahead
tk1     ldd     ,x
        subd    <camz
        cmpd    #$8000
        blo     tk2
        leax    3,x
        cmpx    #SIGNEND
        blo     tk1
        ldx     #SIGNS
tk2     stx     <signp
        rts

; carsq: the cars on the track for the qualifying lap (and the title):
; spread out ahead, driving
carsq   ldx     #CARS
        ldd     #900
        std     <tmp
        clr     <tmp2
cq1     ldd     <camz
        addd    <tmp
        std     CR_Z,x
        clr     CR_Z+2,x
        jsr     random
        anda    #3
        addd    #2400
        std     CR_VT,x
        std     CR_V,x
        lda     <tmp2
        jsr     lanek
        std     CR_X,x
        std     CR_XT,x
        jsr     random
        andb    #127
        addb    #60
        stb     CR_T,x
        lda     #1
        sta     CR_F,x
        ldd     <tmp
        addd    #2600
        std     <tmp
        inc     <tmp2
        leax    CR_SIZE,x
        cmpx    #CARS+NCAR*CR_SIZE
        blo     cq1
        rts

; racestart: the race: the grid, the lights
racestart clr   <qual
        clr     <nextst
        jsr     trkstart
        ldx     #CARS           ; car k in slot k+1, or k+2 past the player's
        clr     <tmp2
rc1     lda     <tmp2
        inca
        cmpa    <gridp
        blo     rc2
        inca
rc2     sta     <tmp2+1         ; its slot
        lda     <gridp          ; (player's slot - its) x 170 ahead
        suba    <tmp2+1
        ldb     #170
        tsta
        bpl     rc3
        nega
        mul
        coma
        comb
        addd    #1
        bra     rc4
rc3     mul
rc4     pshs    d
        addd    <camz
        std     CR_Z,x
        clr     CR_Z+2,x
        clr     CR_F,x
        puls    d
        tsta
        bmi     rc5
        inc     CR_F,x
rc5     ldd     #0
        std     CR_V,x
        jsr     random
        anda    #3
        addd    #2900
        std     CR_VT,x
        ldd     #-LANE          ; odd slots on the left
        lsr     <tmp2+1
        bcs     rc6
        ldd     #LANE
rc6     std     CR_X,x
        std     CR_XT,x
        jsr     random
        andb    #127
        addb    #120
        stb     CR_T,x
        inc     <tmp2
        leax    CR_SIZE,x
        cmpx    #CARS+NCAR*CR_SIZE
        blo     rc1
        ldd     #-LANE          ; the player too
        lda     <gridp
        lsra
        bcs     rc7
        ldd     #LANE
        bra     rc8
rc7     ldd     #-LANE
rc8     std     <plx
        lda     #RTIME
        sta     <tsec
        lda     #60
        sta     <tfld
        ldd     #240
        std     <startt
        ldd     #0
        std     <lapf
        ldx     #s_prep
        ldu     #s_race
        ldd     #60
        jsr     setmsg
        jmp     pgreset

; ---------------------------------------------------------------------------
; r_drive: qualifying, or the race
r_drive tst     <nextst         ; qualified: the race, when its message is done
        beq     dv0
        ldd     <msgt
        lbeq    racestart
dv0     ldd     <startt         ; the lights
        beq     dv2
        subd    #1
        std     <startt
        jsr     lights
        bra     dv5
dv2     tst     <nextst         ; the clock (stopped for the qualifying message)
        bne     dv3
        dec     <tfld
        bne     dv3
        lda     #60
        sta     <tfld
        dec     <tsec
        lbeq    timeup
dv3     ldd     <lapf
        addd    #1
        std     <lapf
        jsr     player
        jsr     advance
        jsr     carsmove
        jsr     signhit
dv5     jsr     revs
        lda     <gtim+1         ; the score lines, every fourth field
        anda    #3
        lbeq    hudgame
        rts

; revs: the engine's height (off in a crash) and its note
revs    lda     #9
        tst     <cgas
        beq     rv1
        lda     #12
rv1     tst     <crasht
        beq     rv2
        clra
rv2     sta     <eamp
        jmp     engine

; lights: the start lights, a beep a second, then GO
lights  ldd     <startt
        ldx     #s_n3
        cmpd    #180
        beq     li1
        ldx     #s_n2
        cmpd    #120
        beq     li1
        ldx     #s_n1
        cmpd    #60
        beq     li1
        cmpd    #0
        bne     li9
        ldx     #s_go
        ldu     #0
        ldd     #60
        jsr     setmsg
        lda     #FX_BEEPH
        jmp     sfx
li1     ldu     #0
        ldd     #50
        jsr     setmsg
        lda     #FX_BEEPL
        jmp     sfx
li9     rts

; ---------------------------------------------------------------------------
; player: the car for a field: the gears, the throttle, the grass, the
; steering, the bends
player  lda     <crasht
        beq     pl1
        dec     <crasht
        bne     pl0
        ldd     <plx            ; the new car: on the road
        cmpd    #80
        ble     plc1
        ldd     #80
        bra     plc2
plc1    cmpd    #-80
        bge     plc2
        ldd     #-80
plc2    std     <plx
        jsr     clrahead
pl0     ldd     #0
        std     <v
        clr     <bounce
        rts
pl1     lda     <cgear          ; the gears
        beq     pl3
        cmpa    #3
        bne     pl2
        lda     <gear
        eora    #1
        bra     pl2a
pl2     deca
pl2a    cmpa    <gear
        beq     pl3
        sta     <gear
        lda     #FX_SHIFT
        jsr     sfxlow
pl3     ldd     <v              ; the brake, the throttle
        tst     <cbrk
        beq     pl4
        subd    #40
        bpl     pl6
        ldd     #0
        bra     pl6
pl4     tst     <cgas
        beq     pl5
        tst     <gear
        bne     plh
        cmpd    #VLO            ; LO: hard to its top
        bhs     plo
        addd    #20
        cmpd    #VLO
        bls     pl6
        ldd     #VLO
        bra     pl6
plo     subd    #30             ;   (from HI, over LO's top: down to it)
        cmpd    #VLO
        bhs     pl6
        ldd     #VLO
        bra     pl6
plh     ldx     #6              ; HI: slow from low down
        cmpd    #1600
        blo     plh1
        ldx     #10
        cmpd    #3200
        blo     plh1
        ldx     #7
        cmpd    #4000
        blo     plh1
        ldx     #4
plh1    leax    d,x
        tfr     x,d
        cmpd    #VHI
        bls     pl6
        ldd     #VHI
        bra     pl6
pl5     subd    #4              ; nothing: rolling on, slowing
        bpl     pl6
        ldd     #0
pl6     std     <v
        clr     <offrd          ; the grass
        clr     <bounce
        ldd     <plx
        bpl     pl7
        coma
        comb
        addd    #1
pl7     cmpd    #EDGE
        blo     pl9
        inc     <offrd
        ldd     <v
        cmpd    #VOFF
        bls     pl8
        subd    #26
        std     <v
pl8     cmpd    #200
        blo     pl9
        lda     <nframe+1
        lsra
        anda    #1
        sta     <bounce
        lda     #FX_OFFRD
        jsr     sfxlow
pl9     lda     <v              ; steering: harder the faster
        ldx     #STEERK
        ldb     a,x
        lda     <csteer
        beq     pl10
        bpl     pl9a
        nega
        mul
        negb
        sex
        bra     pl9b
pl9a    mul
pl9b    addd    <plx
        std     <plx
pl10    ldx     <camseg         ; the bend's pull: curvature x speed squared
        ldb     2,x
        beq     pl12
        stb     <tmp
        bpl     pl10a
        negb
pl10a   stb     <tmp+1
        lda     <v
        cmpa    #19
        bls     pl10b
        lda     #19
pl10b   asla
        ldx     #VSQ
        ldd     a,x
        std     <tmp2
        lda     <tmp2+1
        ldb     <tmp+1
        mul
        std     <tmp3
        lda     <tmp2
        ldb     <tmp+1
        mul
        addb    <tmp3
        stb     <tmp3
        ldb     <tmp3+1         ; (its fraction kept)
        addb    <drift
        stb     <drift
        lda     <tmp3
        adca    #0
        tfr     a,b
        clra
        tst     <tmp
        bmi     pl11
        coma                    ; a bend right pulls left
        comb
        addd    #1
pl11    addd    <plx
        std     <plx
        lda     <tmp3           ; hard into a bend: the tyres
        cmpa    #6
        blo     pl12
        tst     <offrd
        bne     pl12
        lda     #FX_SQUEAL
        jsr     sfxlow
pl12    ldd     <plx            ; no farther out than PLXMAX
        cmpd    #PLXMAX
        ble     pl13
        ldd     #PLXMAX
        bra     pl14
pl13    cmpd    #-PLXMAX
        bge     pl14
        ldd     #-PLXMAX
pl14    std     <plx
        ldx     <camseg         ; the mountains turn with the bend
        lda     2,x
        beq     pl16
        sta     <tmp
        bpl     pl15
        nega
pl15    ldb     <v
        mul
        aslb
        rola
        tst     <tmp
        bpl     pl15a
        coma
        comb
        addd    #1
pl15a   addd    <bgx
        std     <bgx
pl16    rts

; clrahead: the cars just ahead moved on, for a new car to start among
clrahead ldx    #CARS
ca1     ldd     CR_Z,x
        subd    <camz
        cmpd    #-100
        blt     ca2
        cmpd    #400
        bgt     ca2
        ldd     CR_Z,x
        addd    #600
        std     CR_Z,x
ca2     leax    CR_SIZE,x
        cmpx    #CARS+NCAR*CR_SIZE
        blo     ca1
        rts

; crash: the player's car, into something
crash   lda     #100
        sta     <crasht
        ldd     #0
        std     <v
        lda     #FX_CRASH
        jmp     sfx

; ---------------------------------------------------------------------------
; advance: the camera along by the speed: the segment, the signs, the
; points, the line
advance ldd     <camz
        std     <tmp
        ldd     <camz+1
        addd    <v
        std     <camz+1
        lda     <camz
        adca    #0
        sta     <camz
        pshs    cc              ; (carry: over the line)
        ldd     <camz
        subd    <tmp
        std     <tmp            ; units this field
        lda     <gstate         ; 10 points every 256
        cmpa    #GS_DRIVE
        bne     av1
        ldb     <units
        addb    <tmp+1
        stb     <units
        bcc     av1
        ldd     #$0010
        jsr     addsc
av1     ldd     <camrem         ; the segment
        subd    <tmp
        bgt     av3
av2     ldx     <camseg
        leax    3,x
        cmpx    #SEGEND
        blo     av2a
        ldx     #SEGTAB
av2a    stx     <camseg
        addd    ,x
        ble     av2
av3     std     <camrem
        ldx     <signp          ; the signs passed
        lda     #4
        sta     <tmp2
av4     ldd     ,x
        subd    <camz
        cmpd    #$8000
        blo     av5
        leax    3,x
        cmpx    #SIGNEND
        blo     av4a
        ldx     #SIGNS
av4a    dec     <tmp2
        bne     av4
av5     stx     <signp
        puls    cc
        bcs     lapcross
        rts

; lapcross: over the line
lapcross lda    <gstate
        cmpa    #GS_DRIVE
        bne     lc9
        inc     <lap
        tst     <qual
        beq     lc5
        lda     <lap            ; qualifying: the first time over starts the lap
        cmpa    #2
        bhs     qualify
        ldd     #0
        std     <lapf
        rts
lc5     lda     <lap            ; the race: lap 1 starts
        cmpa    #1
        beq     lc9
        cmpa    #NLAPS+1
        lbhs    finished
        lda     <tsec           ; a lap done: more time
        adda    #XTIME
        cmpa    #199
        bls     lc6
        lda     #199
lc6     sta     <tsec
        lda     #FX_LAP
        jsr     sfx
        ldu     #s_final
        lda     <lap
        cmpa    #NLAPS
        beq     lc7
        ldu     #TBUF           ; "LAP n"
        ldx     #s_lap
        jsr     sput
        lda     #C_SP
        sta     ,u+
        lda     <lap
        adda    #C_0
        sta     ,u+
        lda     #$FF
        sta     ,u
        ldu     #TBUF
lc7     ldx     #s_ext
        ldd     #180
        jmp     setmsg
lc9     rts

; qualify: the qualifying lap done: the place from its time, its points
qualify lda     #1
        sta     <gridp
        ldx     #QTIMES
q1      ldd     <lapf
        cmpd    ,x
        blo     q2
        leax    2,x
        inc     <gridp
        lda     <gridp
        cmpa    #8
        blo     q1
q2      lda     <gridp
        deca
        asla
        ldx     #QBON
        ldd     a,x
        jsr     addsc
        ldu     #TBUF           ; "POSITION n"
        ldx     #s_pos
        jsr     sput
        lda     #C_SP
        sta     ,u+
        lda     <gridp
        adda    #C_0
        sta     ,u+
        lda     #$FF
        sta     ,u
        ldx     #s_qd
        ldu     #TBUF
        ldd     #200
        jsr     setmsg
        lda     #1
        sta     <nextst
        lda     #FX_LAP
        jmp     sfx
QTIMES  fdb     62*60,65*60,68*60,71*60,74*60,77*60,80*60
QBON    fdb     $4000,$2000,$1400,$1000,$0800,$0600,$0400,$0200

; finished: the race done: the seconds left as points
finished ldx    #TBUF+13        ; (the bonus, counted up as it is given)
        clr     ,x
        clr     1,x
        clr     2,x
        lda     <tsec
        beq     fi2
        sta     <tmp
fi1     ldd     #$0200
        jsr     addsc
        jsr     addbx
        dec     <tmp
        bne     fi1
fi2     ldu     #TBUF           ; "BONUS 000000"
        ldx     #s_bonus
        jsr     sput
        lda     #C_SP
        sta     ,u+
        ldx     #TBUF+13
        jsr     bcd6
        lda     #$FF
        sta     ,u
        ldx     #s_fin
        ldu     #TBUF
        ldd     #300
        jsr     setmsg
        lda     #FX_LAP
        jsr     sfx
        bra     toover

; timeup: the clock out
timeup  ldx     #s_timeup
        ldu     #s_over
        tst     <qual
        beq     tu1
        ldu     #s_notq
tu1     ldd     #300
        jsr     setmsg
toover  lda     #GS_OVER
        sta     <gstate
        ldd     #0
        std     <gtim
        rts

; r_over: the game over: the car rolls to a stop; then the hall of fame
r_over  clr     <cgas
        clr     <csteer
        clr     <cbrk
        clr     <cgear
        jsr     player
        jsr     advance
        jsr     carsmove
        jsr     signhit
        jsr     revs
        lda     <gtim+1
        anda    #3
        bne     ro1
        jsr     hudgame
ro1     ldd     <gtim
        cmpd    #300
        lbhs    hofend
        rts

; ---------------------------------------------------------------------------
; carsmove: the other cars: lanes, speed, along; passed, hit, gone.  A
; car faster than the player may pass it (as after a crash); only one the
; player runs into hits it.
carsmove ldx    #CARS
cm1     dec     CR_T,x          ; now and then a new lane (not just ahead of
        bne     cm2             ;   the player: it would be unfair)
        ldd     CR_Z,x
        subd    <camz
        cmpd    #1200
        bhs     cm1a
        lda     #30
        sta     CR_T,x
        bra     cm2
cm1a    jsr     random
        andb    #127
        addb    #90
        stb     CR_T,x
        jsr     random
        tfr     b,a
        jsr     lanek
        std     CR_XT,x
cm2     ldd     CR_X,x          ; towards it, 2 a field
        cmpd    CR_XT,x
        beq     cm3
        blt     cm2a
        subd    #2
        bra     cm2b
cm2a    addd    #2
cm2b    std     CR_X,x
cm3     ldd     CR_V,x          ; up to its speed
        cmpd    CR_VT,x
        bhs     cm4
        addd    #12
        std     CR_V,x
cm4     ldd     CR_Z+1,x        ; along
        addd    CR_V,x
        std     CR_Z+1,x
        lda     CR_Z,x
        adca    #0
        sta     CR_Z,x
        ldd     CR_Z,x
        subd    <camz
        std     <tmp
        cmpd    #HITZ0
        blt     cmb
        cmpd    #HITZ1
        bgt     cma
        tst     <crasht         ; level with the player and slower (one
        bne     cm8             ;   overtaking it goes by): touching?
        ldd     CR_V,x
        cmpd    <v
        bhs     cm8
        ldd     CR_X,x
        subd    <plx
        bpl     cm6
        coma
        comb
        addd    #1
cm6     cmpd    #CARHIT
        bhs     cm8
        jsr     crash
        bra     cm8
cma     lda     #1              ; ahead
        sta     CR_F,x
        bra     cm8
cmb     tst     CR_F,x          ; behind: passed just now?
        beq     cmb1
        clr     CR_F,x
        lda     <gstate
        cmpa    #GS_DRIVE
        bne     cmb1
        ldd     #$0050
        jsr     addsc
        lda     #FX_PASS
        jsr     sfxlow
cmb1    ldd     <tmp            ; well behind: a new car, out of sight ahead
        cmpd    #-1500          ;   (and well spread: 0-8 KB on)
        bgt     cm8
        jsr     random
        anda    #$1F
        addd    <camz
        addd    #ZFAR+400
        std     CR_Z,x
        clr     CR_Z+2,x
        jsr     random
        anda    #3
        addd    #2600
        std     CR_VT,x
        std     CR_V,x
        jsr     random
        tfr     b,a
        jsr     lanek
        std     CR_X,x
        std     CR_XT,x
        lda     #1
        sta     CR_F,x
cm8     leax    CR_SIZE,x
        cmpx    #CARS+NCAR*CR_SIZE
        lblo    cm1
        rts

; signhit: the sign beside the car, if the car is out by it
signhit tst     <crasht
        bne     sh9
        ldx     <signp
        ldd     ,x
        subd    <camz
        cmpd    #HITZ0
        blt     sh9
        cmpd    #HITZ1
        bgt     sh9
        lda     2,x
        lsra
        bcs     sh1
        ldd     #-SIGNX
        bra     sh2
sh1     ldd     #SIGNX
sh2     subd    <plx
        bpl     sh3
        coma
        comb
        addd    #1
sh3     cmpd    #SIGNHIT
        bhs     sh9
        jmp     crash
sh9     rts

; ---------------------------------------------------------------------------
; hudgame: the score lines in a game: the time and the lap; the score, the
; gear, the speed
hudgame ldu     #HUDTXT
        ldx     #s_time
        jsr     sput
        lda     #C_SP
        sta     ,u+
        lda     <tsec
        jsr     num3
        lda     #C_SP
        sta     ,u+
        tst     <qual
        beq     hg1
        ldx     #s_qual
        jsr     sput
        bra     hg2
hg1     ldx     #s_lap
        jsr     sput
        lda     #C_SP
        sta     ,u+
        lda     <lap
        bne     hg1a
        inca
hg1a    cmpa    #NLAPS
        bls     hg1b
        lda     #NLAPS
hg1b    adda    #C_0
        sta     ,u+
        lda     #C_SL
        sta     ,u+
        lda     #NLAPS+C_0
        sta     ,u+
hg2     ldb     #16
        jsr     padto
        ldx     #score
        jsr     bcd6
        lda     #C_SP
        sta     ,u+
        ldx     #s_lo
        tst     <gear
        beq     hg3
        ldx     #s_hi
hg3     jsr     sput
        lda     #C_SP
        sta     ,u+
        ldd     <v              ; km/h: v / 16
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        jsr     numw
        ldx     #s_km
        jsr     sput
        ldb     #32
        jmp     padto

; hudtitle: the score lines on the title: the name, the best score
hudtitle ldu    #HUDTXT
        ldx     #s_t1
        jsr     sput
        ldb     #16
        jsr     padto
        ldx     #s_top
        jsr     sput
        lda     #C_SP
        sta     ,u+
        ldx     #hiscore
        jsr     bcd6
        lda     #C_SP
        sta     ,u+
        ldd     HSTAB+3
        std     ,u++
        lda     HSTAB+5
        sta     ,u+
        ldb     #32
        jmp     padto

; padto: spaces at U on to HUDTXT + B
padto   pshs    b
        tfr     u,d
        subd    #HUDTXT
        negb
        addb    ,s+
        ble     pt9
        jmp     spc
pt9     rts

; ---------------------------------------------------------------------------
; autop: the title's driver: to the middle, round the cars ahead, against
; the bend; easing off for the sharp ones
autop   clr     <cbrk
        lda     #1
        sta     <cgas
        clr     <cgear
        ldd     <v
        cmpd    #2400
        blo     ap1
        tst     <gear
        bne     ap1
        lda     #2
        sta     <cgear
ap1     ldd     #0              ; where to be: the middle, or round a car
        std     <tmp4
        ldx     #CARS
ap2     ldd     CR_Z,x
        subd    <camz
        cmpd    #HITZ0
        blt     ap3
        cmpd    #700
        bgt     ap3
        ldd     CR_X,x
        subd    <plx
        bpl     ap2a
        coma
        comb
        addd    #1
ap2a    cmpd    #110
        bhs     ap3
        ldd     #90             ; a car in the way: to its other side
        tst     CR_X,x
        bmi     ap2b
        ldd     #-90
ap2b    std     <tmp4
ap3     leax    CR_SIZE,x
        cmpx    #CARS+NCAR*CR_SIZE
        blo     ap2
        ldd     <tmp4           ; (target - plx) / 16
        subd    <plx
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        std     <tmp4
        ldx     <camseg         ; and the bend: c x v/256 / 32
        lda     2,x
        sta     <tmp
        bpl     ap4
        nega
ap4     ldb     <v
        mul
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
        tst     <tmp
        bpl     ap5
        coma
        comb
        addd    #1
ap5     addd    <tmp4
        cmpd    #3
        ble     ap6
        ldd     #3
ap6     cmpd    #-3
        bge     ap7
        ldd     #-3
ap7     stb     <csteer
        lda     <tmp            ; the sharp bends: not too fast
        bpl     ap8
        nega
ap8     ldx     #3300
        cmpa    #7
        bhs     ap9
        ldx     #3900
        cmpa    #5
        bhs     ap9
        rts
ap9     cmpx    <v
        bhs     ap10
        clr     <cgas
        inc     <cbrk
ap10    rts
