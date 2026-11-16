; ===========================================================================
; game.asm -- the rules, fifteen times a second
;
; The player's tank has two treads, each on, off or back, as the arcade's two
; sticks: both on is forward two steps (192 a frame), one on is a step and a
; turn of 1/512, one on and one back is a turn of 2/512 on the spot.  One
; shell at a time, 1024 a frame (four steps, each tested), for 127 steps.
;
; The enemy is one at a time: a slow tank, a super tank (twice as quick, after
; the sixth missile), or a missile (once the score is 10,000, and at a tank
; that has been dodged for too long).  A tank picks a heading every four
; seconds or so -- at the player, the more surely the further the player is
; ahead on points -- turns towards it at 1/512 a frame (the super tank 2),
; drives on unless it is close, backs off an obstacle it runs into, and fires
; when it is facing the player within two steps of its turning, no nearer
; than... and not before it has been about for two seconds.  The saucer is
; there for the points.
; ===========================================================================
GS_TITLE equ    0
GS_PLAY equ     1
GS_DEAD equ     2
GS_OVER equ     3

STEP    equ     96              ; a tread's step
TURN1   equ     128             ; 1/512 of a turn
ET_NONE equ     0
ET_TANK equ     1
ET_SUPER equ    2
ET_MISS equ     3

; ---------------------------------------------------------------------------
; ginit: once, at power-up
ginit   jsr     hsinit
        ldd     #$ACE1
        std     <rseed
        lda     #GS_TITLE
        sta     <gstate
        rts

; newgame: the title, over the battlefield
newgame clr     <score
        clr     <score+1
        clr     <score+2
        ldd     #0
        std     <pthous
        std     <ethous
        std     <plx
        std     <plz
        std     <plh
        lda     #3
        sta     <lives
        clr     <bonus
        clr     >etype
        clr     >sstate
        clr     >shon
        clr     >shon+SH_SIZE
        clr     >bon
        clr     <hshake
        clr     <btime
        clr     <bwas
        clr     >nmiss
        lda     #60
        sta     >espt
        lda     #200
        sta     >stimer
        ldx     #CHUNK
        ldb     #NCHUNK
ng1     clr     CH_LIFE,x
        leax    CH_SIZE,x
        decb
        bne     ng1
        ldx     #SPARK
        ldb     #NSPARK
ng2     clr     SP_LIFE,x
        leax    SP_SIZE,x
        decb
        bne     ng2
        clr     <msgs
        clr     <blipon
        clr     <onaim
        clr     <crack
        clr     <atim
        lda     #GS_TITLE
        sta     <gstate
        rts

; play: a game started from the title
play    lda     #GS_PLAY
        sta     <gstate
        clr     <score
        clr     <score+1
        clr     <score+2
        ldd     #0
        std     <pthous
        std     <ethous
        lda     #3
        sta     <lives
        clr     <bonus
        clr     >etype
        clr     >sstate
        clr     >nmiss
        lda     #45
        sta     >espt
        lda     #200
        sta     >stimer
        rts

; ---------------------------------------------------------------------------
; rules: one step
rules   jsr     camsc
        jsr     sparks
        jsr     shake
        lda     <gstate
        asla
        ldx     #RTAB
        jmp     [a,x]
RTAB    fdb     r_title,r_play,r_dead,r_over,r_init

r_title inc     <atim           ; the title's turns
        lda     <atim
        cmpa    #2*ATURN
        blo     rti0
        clr     <atim
rti0    jsr     autodrive       ; the tank drives itself, round and about
        jsr     mix
        jsr     shells
        jsr     mix
        jsr     enemy
        jsr     mix
        jsr     saucer
        jsr     debris
        jsr     bursts
        jsr     mix
        jsr     radarup
        jsr     engine
        jsr     mix
        lda     <kfire          ; fire: the sticks; space: the keyboard
        beq     rti9
        tst     <kfirep
        bne     rti9
        lda     <kfirek
        bne     rti1
        lda     #1
        sta     <joymode
        jmp     play
rti1    clr     <joymode
        jmp     play
rti9    rts

r_play  jsr     pmove
        jsr     mix
        jsr     pfire
        jsr     shells
        jsr     mix
        jsr     enemy
        jsr     mix
        jsr     saucer
        jsr     debris
        jsr     bursts
        jsr     mix
        jsr     radarup
        jsr     mix
        jsr     msgup
        jsr     engine
        jmp     mix

r_dead  jsr     debris
        jsr     bursts
        jsr     engine
        dec     <dtimer
        bne     rd9a
        clr     <crack
        tst     <lives
        bne     rdd1
        lda     #GS_OVER
        sta     <gstate
        lda     #75
        sta     <dtimer
        rts
rdd1    jsr     respawn
        lda     #GS_PLAY
        sta     <gstate
rd9a    rts

r_over  jsr     enemy
        jsr     saucer
        jsr     debris
        jsr     bursts
        dec     <dtimer
        bne     ro9
        jmp     gameover
ro9     rts

; camsc: the sine and cosine of the player's heading (the rules' view)
camsc   jmp     camera

; shake: the horizon thrown down by a knock comes back, halving
shake   lda     <hshake
        lsra
        sta     <hshake
        lda     <btime
        beq     sh9
        dec     <btime
sh9     rts

; rand: A = a random byte (and rseed stepped on)
rand    ldd     <rseed
        aslb
        rola
        bcc     ra1
        eorb    #$2D
ra1     std     <rseed
        tfr     b,a
        eora    <rseed
        rts

; ---------------------------------------------------------------------------
; the player
; TREADS: by (left + 1) * 3 + (right + 1): steps, and turn (1/512s, + right)
TREADS  fcb     -2,0,-1,-1,0,-2
        fcb     -1,1,0,0,1,-1
        fcb     0,2,1,1,2,0
STEPV   fdb     -2*STEP,-STEP,0,STEP,2*STEP

pmove   ldb     <klt
        incb
        lda     #3
        mul
        addb    <krt
        incb
        aslb
        ldx     #TREADS
        abx
        lda     ,x
        sta     <psteps
        lda     1,x             ; the turn: plh += turn * 128
        sta     <pturn
        clrb
        asra
        rorb
        addd    <plh
        std     <plh
        jsr     camsc
        lda     <psteps
        beq     pm9
        adda    #2
        asla
        ldx     #STEPV
        ldd     a,x
        std     <tmp4
        lda     <csin
        sta     <msc
        ldd     <tmp4
        jsr     mulsc
        addd    <plx
        std     <nx
        lda     <ccos
        sta     <msc
        ldd     <tmp4
        jsr     mulsc
        addd    <plz
        std     <nz
        jsr     pblock
        bcs     pm5
        ldd     <nx
        std     <plx
        ldd     <nz
        std     <plz
        clr     <bwas
        rts
pm5     lda     #8              ; MOTION BLOCKED BY OBJECT, for a while
        sta     <btime
        tst     <bwas
        bne     pm8
        inc     <bwas           ; (the knock once, when it first runs in)
        lda     #6
        sta     <hshake
        lda     #SN_BUMP
        jsr     snd
        rts
pm9     clr     <bwas
pm8     rts

; pblock: carry set if (nx, nz) is in an obstacle's way, or the enemy tank's
pblock  ldx     #FIELD
        ldy     #NFIELD
pb1     ldd     <nx
        subd    F_X,x
        bpl     pb2
        coma
        comb
        addd    #1
pb2     cmpd    F_BLK,x
        bhs     pb3
        ldd     <nz
        subd    F_Z,x
        bpl     pb2a
        coma
        comb
        addd    #1
pb2a    cmpd    F_BLK,x
        blo     pb8
pb3     leax    F_SIZE,x
        leay    -1,y
        bne     pb1
        lda     >etype          ; the enemy tank
        beq     pb9
        cmpa    #ET_MISS
        beq     pb9
        ldd     <nx
        subd    >ex
        bpl     pb4
        coma
        comb
        addd    #1
pb4     cmpd    #$480
        bhs     pb9
        ldd     <nz
        subd    >ez
        bpl     pb5
        coma
        comb
        addd    #1
pb5     cmpd    #$480
        bhs     pb9
pb8     orcc    #1
        rts
pb9     andcc   #$FE
        rts

; autodrive: the title's tank, forward then back, turning
autodrive
        clr     <klt
        clr     <krt
        lda     <nframe+1
        anda    #$7F
        cmpa    #$40
        blo     ad1
        lda     #1
        sta     <krt
        lda     #$FF
        sta     <klt
        jmp     pmove
ad1     lda     #1
        sta     <klt
        sta     <krt
        jmp     pmove

; pfire: a shell, if the button has just gone down and none is out
pfire   lda     <kfire
        beq     pf9
        tst     <kfirep
        bne     pf9
        ldx     #shon
        tst     ,x
        bne     pf9
        ldd     <plx
        std     SH_X,x
        ldd     <plz
        std     SH_Z,x
        ldd     <plh
        std     SH_YAW,x
        jsr     shvel
        lda     #SN_CANNON
        jsr     snd
pf9     rts

; shvel: shell X on its way along SH_YAW at 256 a step, 127 steps
shvel   ldd     SH_YAW,x
        jsr     sincos
        ldb     <tmp
        sex
        aslb
        rola
        std     SH_VX,x
        ldb     <tmp2
        sex
        aslb
        rola
        std     SH_VZ,x
        lda     #127
        sta     SH_TTL,x
        lda     #1
        sta     SH_ON,x
        rts

; sincos: the heading D's sine in A and tmp, cosine in tmp2
sincos  aslb
        rola
        tfr     a,b
        pshs    x
        ldx     #SIN9
        bcc     scs1
        leax    256,x
scs1    abx
        lda     128,x
        sta     <tmp2
        lda     ,x
        sta     <tmp
        puls    x,pc

; ---------------------------------------------------------------------------
; shells: each out moved on four steps, and what each step meets
shells  ldx     #shon
        bsr     shell1
        ldx     #shon+SH_SIZE
shell1  tst     SH_ON,x
        beq     sh19
        lda     #4
        sta     <scnt
sh11    ldd     SH_X,x
        addd    SH_VX,x
        std     SH_X,x
        ldd     SH_Z,x
        addd    SH_VZ,x
        std     SH_Z,x
        dec     SH_TTL,x
        beq     sh18
        bsr     shhit
        bcs     sh19
        dec     <scnt
        bne     sh11
sh19    rts
sh18    clr     SH_ON,x
        rts

; shhit: shell X's step: into an obstacle (a burst), the enemy, the saucer,
; or the player.  Carry set if the shell is done.
shhit   pshs    x
        ldd     SH_X,x
        std     <nx
        ldd     SH_Z,x
        std     <nz
        ldu     #FIELD
        ldy     #NFIELD
shh1    ldd     F_SHL,u         ; (0: shells go over it)
        beq     shh3
        ldd     <nx
        subd    F_X,u
        bpl     shh2
        coma
        comb
        addd    #1
shh2    cmpd    F_SHL,u
        bhs     shh3
        ldd     <nz
        subd    F_Z,u
        bpl     shh2a
        coma
        comb
        addd    #1
shh2a   cmpd    F_SHL,u
        blo     shhob
shh3    leau    F_SIZE,u
        leay    -1,y
        bne     shh1
        puls    x
        pshs    x
        cmpx    #shon           ; the player's shell: the enemy, the saucer
        bne     shh6
        lda     >etype
        beq     shh5
        ldd     <nx
        subd    >ex
        jsr     absd
        cmpd    #ESHIT
        bhs     shh5
        ldd     <nz
        subd    >ez
        jsr     absd
        cmpd    #ESHIT
        bhs     shh5
        lda     >etype
        cmpa    #ET_MISS
        bne     shh4
        ldd     >ey
        cmpd    #$200
        bhs     shh5            ; (a missile high up is missed)
shh4    jsr     ekill
        bra     shhdone
shh5    jsr     sshit
        bcs     shhsau
        puls    x
        andcc   #$FE
        rts
shhsau  lda     #1              ; the saucer: the player's points
        jsr     skill
        bra     shhdone
shh6    tst     <gstate         ; the enemy's shell: the player (in play)
        lda     <gstate
        cmpa    #GS_PLAY
        bne     shh7
        ldd     <nx
        subd    <plx
        jsr     absd
        cmpd    #$140
        bhs     shh7
        ldd     <nz
        subd    <plz
        jsr     absd
        cmpd    #$140
        bhs     shh7
        jsr     pdie
        bra     shhdone
shh7    jsr     sshit           ; or the saucer, for nothing
        bcc     shh8
        clra
        jsr     skill
        bra     shhdone
shh8    puls    x
        andcc   #$FE
        rts
shhob   ldd     <nx             ; an obstacle: a burst where it hit
        std     >bx
        ldd     <nz
        std     >bz
        lda     #6
        sta     >bon
shhdone puls    x
        clr     SH_ON,x
        orcc    #1
        rts
ESHIT   equ     $200

; sshit: carry set if (nx, nz) is in the saucer
sshit   lda     >sstate
        cmpa    #1
        bne     ss9
        ldd     <nx
        subd    >sx
        bsr     absd
        cmpd    #$200
        bhs     ss9
        ldd     <nz
        subd    >sz
        bsr     absd
        cmpd    #$200
        bhs     ss9
        orcc    #1
        rts
ss9     andcc   #$FE
        rts

absd    tsta
        bpl     ab9
        coma
        comb
        addd    #1
ab9     rts

; ---------------------------------------------------------------------------
; the enemy
enemy   lda     >etype
        bne     en1
        lda     <gstate         ; none: the next, when its time comes
        cmpa    #GS_PLAY
        beq     en0
        cmpa    #GS_TITLE
        bne     en9
en0     dec     >espt
        bne     en9
        jmp     espawn
en1     cmpa    #ET_MISS
        bne     en2
        jmp     emiss
en2     jmp     etank
en9     rts

; aggr: how hard the enemy tries, 0-10: the player's lead in thousands, plus
; three, and three more once it has been about for 17 seconds
aggr    ldd     <pthous
        subd    <ethous
        addd    #3
        bpl     ag1
        clra
        clrb
ag1     tsta
        bne     ag2
        cmpb    #10
        bls     ag3
ag2     ldb     #10
ag3     lda     >erez
        cmpa    #255
        bne     ag4
        addb    #3
        cmpb    #10
        bls     ag4
        ldb     #10
ag4     stb     <agg
        rts

; espawn: a new enemy
espawn  jsr     aggr
        clr     >etime
        clr     >etime+1
        clr     >erez
        clr     >erev
        lda     #$30            ; its first heading: about at the player
        sta     >emc
        clr     >eturn+1
        lda     <score          ; a missile, once the score is 10,000
        bne     es0
        lda     <score+1
        cmpa    #$10
        blo     es1
es0     jsr     rand
        bmi     es1
        jmp     msspawn
es1     lda     #ET_TANK
        ldb     >nmiss          ; a super tank after the sixth missile
        cmpb    #6
        blo     es2
        cmpb    #128
        bhs     es2
        lda     #ET_SUPER
es2     sta     >etype
        ; where: about $6000 off (or half that), in front of the player
        ; unless the enemy is trying hard, when anywhere
        jsr     rand
        anda    #$3F
        suba    #$20
        sta     <tmp4           ; a way, in 256ths, off the player's heading
        lda     <agg
        cmpa    #7
        blo     es3
        jsr     rand
        sta     <tmp4
es3     lda     <plh
        adda    <tmp4
        clrb
        std     <tmp4+0         ; (the bearing to put it on)
        ldd     #$3800          ; (the arcade's $6000 or half, nearer: at a
        std     <tmp3           ;   quarter of its resolution a tank out there
        jsr     rand            ;   was lost in the horizon)
        bmi     es4
        ldd     #$2000
        std     <tmp3
es4     jsr     place           ; ex, ez
        jsr     tolook          ; facing about at the player, give or take
        jsr     rand
        anda    #$1F
        suba    #$10
        adda    <ebear
        ldb     <ebear+1
        std     >eturn
        std     >eyaw
        lda     #SN_BOOPS
        jsr     snd
        rts

; place: the enemy put tmp3 away from the player, on bearing tmp4
place   ldd     <tmp4
        jsr     sincos
        lda     <tmp
        sta     <msc
        ldd     <tmp3
        jsr     mulsc
        addd    <plx
        std     >ex
        lda     <tmp2
        sta     <msc
        ldd     <tmp3
        jsr     mulsc
        addd    <plz
        std     >ez
        rts

; tolook: bearing (D) and distance (odist) from the enemy to the player;
; odx, odz the player less the enemy
tolook  ldd     <plx
        subd    >ex
        std     <odx
        ldd     <plz
        subd    >ez
        std     <odz
        jsr     atan2
        std     <ebear
        ldd     <odx
        jsr     absd
        std     <tmp
        ldd     <odz
        jsr     absd
        cmpd    <tmp
        bhs     tl1
        ldx     <tmp
        std     <tmp
        tfr     x,d
tl1     std     <tmp2           ; the more
        ldd     <tmp
        lsra
        rorb
        addd    <tmp2
        bcc     tl2
        ldd     #$FFFF
tl2     std     <edist
        rts

; etank: a tank's frame
etank   lda     >erez
        cmpa    #255
        beq     et0
        inc     >erez
et0     jsr     aggr
        jsr     tolook
        ldd     >etime          ; dodged for too long: a missile at it
        addd    #1
        std     >etime
        cmpd    #750
        blo     et0a
        jmp     msspawn
et0a    lda     >erev           ; backing off something
        beq     et1
        dec     >erev
        bne     et0b
        lda     #1
        sta     >emc
et0b    ldd     #-STEP
        jsr     emove
        jmp     etfire
et1     dec     >emc            ; time for a new heading?
        bne     et2
        jsr     rand
        anda    #$1F
        adda    #$34
        sta     >emc
        ldd     <edist          ; far off: it comes, whatever
        cmpd    #$3000
        bhs     et1b
        jsr     rand            ; nearer: at the player half the time and
        anda    #$0F            ;   more, the harder it tries
        suba    #8
        bmi     et1b
        cmpa    <agg
        bhs     et1a
et1b    ldb     #10             ; give or take, the less the harder it tries
        subb    <agg
        lda     #4
        mul
        stb     <tmp            ; (spread, in 256ths)
        jsr     rand
        ldb     <tmp
        aslb
        mul                     ; A: 0 .. twice the spread
        suba    <tmp
        adda    <ebear
        sta     >eturn
        ldb     <ebear+1
        stb     >eturn+1
        bra     et2
et1a    jsr     rand
        sta     >eturn
et2     lda     >etype          ; turn towards the heading wanted
        cmpa    #ET_SUPER
        bne     et2a
        ldd     #8*TURN1
        bra     et2b
et2a    ldd     #4*TURN1
et2b    std     <tmp
        ldd     >eturn
        subd    >eyaw
        bpl     et3
        coma
        comb
        addd    #1
        cmpd    <tmp
        bls     et2c
        ldd     >eyaw
        subd    <tmp
        std     >eyaw
        bra     et4
et3     cmpd    <tmp
        bls     et2c
        ldd     >eyaw
        addd    <tmp
        std     >eyaw
        bra     et4
et2c    ldd     >eturn
        std     >eyaw
et4     ldd     >eturn          ; still well off its heading: turning on
        subd    >eyaw           ;   the spot, as a tank does
        jsr     absd
        cmpd    #$2000
        bhi     etfire
        ldd     <edist          ; on, unless close
        ldx     #$500
        lda     >etype
        cmpa    #ET_SUPER
        bne     et4a
        ldx     #$800
et4a    stx     <tmp
        ldd     <edist
        cmpd    <tmp
        bhs     et5
        ldd     <ebear          ; close: face the player
        std     >eturn
        bra     etfire
et5     lda     >etype
        cmpa    #ET_SUPER
        bne     et5a
        ldd     #2*STEP
        bra     et5b
et5a    ldd     #STEP
et5b    jsr     emove
        bcc     etfire
        lda     #$30            ; it ran into something: back off
        sta     >erev
etfire  lda     <gstate
        cmpa    #GS_PLAY
        bne     ef9
        lda     >erez
        cmpa    #$20
        blo     ef9
        tst     >shon+SH_SIZE
        bne     ef9
        ldd     <edist
        cmpd    #$2400
        bhs     ef9
        ldd     <ebear
        subd    >eyaw
        jsr     absd
        cmpd    #2*TURN1
        bhs     ef9
        ldx     #shon+SH_SIZE   ; fire
        ldd     >ex
        std     SH_X,x
        ldd     >ez
        std     SH_Z,x
        ldd     >eyaw
        std     SH_YAW,x
        jsr     sincos
        lda     <tmp
        tfr     a,b
        sex
        aslb
        rola
        std     SH_VX,x
        ldb     <tmp2
        sex
        aslb
        rola
        std     SH_VZ,x
        lda     #127
        sta     SH_TTL,x
        lda     #1
        sta     SH_ON,x
        lda     #SN_CANNON2
        jsr     snd
ef9     rts

; emove: the enemy D along its heading (negative: back); carry set (and not
; moved) if that is into an obstacle
emove   std     <tmp3
        ldd     >eyaw
        jsr     sincos
        lda     <tmp
        sta     <msc
        ldd     <tmp3
        jsr     mulsc
        addd    >ex
        std     <nx
        lda     <tmp2
        sta     <msc
        ldd     <tmp3
        jsr     mulsc
        addd    >ez
        std     <nz
        ldx     #FIELD
        ldy     #NFIELD
em1     ldd     <nx
        subd    F_X,x
        jsr     absd
        cmpd    F_BLK,x
        bhs     em2
        ldd     <nz
        subd    F_Z,x
        jsr     absd
        cmpd    F_BLK,x
        blo     em8
em2     leax    F_SIZE,x
        leay    -1,y
        bne     em1
        ldd     <nx
        std     >ex
        ldd     <nz
        std     >ez
        andcc   #$FE
        rts
em8     orcc    #1
        rts

; msspawn: a missile, far off, a little either side of where the player looks
msspawn lda     #ET_MISS
        sta     >etype
        inc     >nmiss
        bne     ms0
        dec     >nmiss
ms0     clr     >erez
        clr     >etime
        clr     >etime+1
        ldd     #$7FFF
        std     >emin
        jsr     rand
        anda    #$0F
        suba    #$08
        adda    <plh
        clrb
        std     <tmp4
        ldd     #$6000
        std     <tmp3
        jsr     place
        ldd     <tmp4           ; at the player
        adda    #$80
        std     >eyaw
        ldd     #$1800          ; out of the sky
        std     >ey
        lda     #SN_BOOPS
        jsr     snd
        jmp     loopset

; emiss: a missile's frame
emiss   jsr     tolook
        ldd     <edist          ; dodged: it went past and on
        cmpd    >emin
        bhs     emi0
        std     >emin
        bra     emi1
emi0    ldd     >emin
        cmpd    #$900
        bhs     emi1
        ldd     <edist
        cmpd    #$2400
        blo     emi1
        clr     >etype          ; another, soon
        lda     #30
        sta     >espt
        jmp     loopset
emi1    ldd     <ebear          ; the way to the player, swerving (after the
        ldb     >nmiss          ;   first missile)
        cmpb    #1
        bls     emi2
        lda     <nframe+1
        anda    #$1F
        cmpa    #$10
        blo     emi1a
        eora    #$1F
emi1a   suba    #8
        asla
        adda    <ebear
        ldb     <ebear+1
        bra     emi2a
emi2    ldd     <ebear
emi2a   std     <tmp4
        subd    >eyaw           ; turn towards it, 4/512 a frame
        bpl     emi3
        cmpd    #-4*TURN1
        bge     emi4
        ldd     >eyaw
        subd    #4*TURN1
        std     >eyaw
        bra     emi5
emi3    cmpd    #4*TURN1
        ble     emi4
        ldd     >eyaw
        addd    #4*TURN1
        std     >eyaw
        bra     emi5
emi4    ldd     <tmp4
        std     >eyaw
emi5    ldd     #512            ; on, 512 a frame
        std     <tmp3
        ldd     >eyaw
        jsr     sincos
        lda     <tmp
        sta     <msc
        ldd     <tmp3
        jsr     mulsc
        addd    >ex
        std     >ex
        lda     <tmp2
        sta     <msc
        ldd     <tmp3
        jsr     mulsc
        addd    >ez
        std     >ez
        ; its height: down out of the sky to skim the ground, and up over
        ; anything in its way
        ldd     #MCRUISE
        std     <tmp
        ldx     #FIELD
        ldb     #NFIELD
emi6    pshs    b
        ldd     >ex
        subd    F_X,x
        jsr     absd
        cmpd    #$900
        bhs     emi7
        ldd     >ez
        subd    F_Z,x
        jsr     absd
        cmpd    #$900
        bhs     emi7
        ldd     #MHOP
        std     <tmp
emi7    puls    b
        leax    F_SIZE,x
        decb
        bne     emi6
        ldd     >ey
        cmpd    <tmp
        beq     emi9
        blo     emi8
        subd    #320
        cmpd    <tmp
        bge     emi8a
        ldd     <tmp
        bra     emi8a
emi8    addd    #160
        cmpd    <tmp
        ble     emi8a
        ldd     <tmp
emi8a   std     >ey
emi9    lda     <gstate         ; into the player
        cmpa    #GS_PLAY
        bne     emi10
        ldd     <edist
        cmpd    #$300
        bhs     emi10
        ldd     >ey
        cmpd    #$300
        bhs     emi10
        jsr     ekill0          ; (it goes up too)
        jmp     pdie
emi10   rts
MCRUISE equ     140
MHOP    equ     900

; ekill: the enemy hit by the player's shell: the points, the pieces
ekill   lda     >etype
        ldb     #$10            ; 1000 (BCD thousands)
        cmpa    #ET_SUPER
        bne     ek1
        ldb     #$30
ek1     cmpa    #ET_MISS
        bne     ek2
        ldb     #$20
ek2     tfr     b,a
        jsr     addk
ekill0  jsr     pieces
        clr     >etype
        lda     #60             ; the next, in four seconds
        sta     >espt
        lda     #SN_EXPL
        jsr     snd
        jmp     loopset

; addk: A (BCD, thousands x 16) onto the score; the bonus tanks
addk    pshs    a
        lsra                    ; (the lead counted in thousands too)
        lsra
        lsra
        lsra
        tfr     a,b
        clra
        addd    <pthous
        std     <pthous
        puls    a
        adda    <score+1
        daa
        sta     <score+1
        lda     <score
        adca    #0
        daa
        sta     <score
        lda     <score          ; past the high score: it follows
        cmpa    <hiscore
        bhi     ak0
        blo     ak0b
        lda     <score+1
        cmpa    <hiscore+1
        bhi     ak0
        blo     ak0b
        lda     <score+2
        cmpa    <hiscore+2
        bls     ak0b
ak0     ldd     <score
        std     <hiscore
        lda     <score+2
        sta     <hiscore+2
ak0b    lda     <bonus          ; 15,000 and 100,000
        bita    #1
        bne     ak2
        lda     <score
        bne     ak1
        lda     <score+1
        cmpa    #$15
        blo     ak9
ak1     lda     <bonus
        ora     #1
        sta     <bonus
        bra     ak3
ak2     bita    #2
        bne     ak9
        lda     <score
        cmpa    #$10
        blo     ak9
        lda     <bonus
        ora     #2
        sta     <bonus
        lda     #SN_FANFARE
        jsr     snd
ak3     inc     <lives
        lda     #SN_BEEPS
        jsr     snd
ak9     rts

; pieces: the enemy blown apart: six pieces, flying and turning
pieces  ldx     #CHUNK
        ldu     #CHMODS
        ldb     #NCHUNK
pc1     pshs    b
        ldd     >ex
        std     CH_X,x
        ldd     >ez
        std     CH_Z,x
        ldd     >ey
        lda     >etype
        cmpa    #ET_MISS
        beq     pc1a
        ldd     #60
        bra     pc1b
pc1a    ldd     >ey
pc1b    std     CH_Y,x
        jsr     rand            ; out at up to 64 a frame
        asra
        tfr     a,b
        sex
        std     CH_VX,x
        jsr     rand
        asra
        tfr     a,b
        sex
        std     CH_VZ,x
        jsr     rand
        anda    #$7F
        adda    #80
        tfr     a,b
        clra
        std     CH_VY,x
        jsr     rand
        sta     CH_YAW,x
        jsr     rand
        tfr     a,b
        sex
        aslb
        rola
        aslb
        rola
        aslb
        rola
        std     CH_SPIN,x
        ldd     ,u++
        std     CH_MOD,x
        lda     #40
        sta     CH_LIFE,x
        leax    CH_SIZE,x
        puls    b
        decb
        bne     pc1
        rts

; debris: the pieces flying, falling, and lying where they fall
debris  ldx     #CHUNK
        ldy     #NCHUNK
db1     tst     CH_LIFE,x
        beq     db3
        dec     CH_LIFE,x
        ldd     CH_X,x
        addd    CH_VX,x
        std     CH_X,x
        ldd     CH_Z,x
        addd    CH_VZ,x
        std     CH_Z,x
        ldd     CH_YAW,x
        addd    CH_SPIN,x
        std     CH_YAW,x
        ldd     CH_VY,x
        subd    #14
        std     CH_VY,x
        addd    CH_Y,x
        bpl     db2
        ldd     #0              ; on the ground: still
        std     CH_VX,x
        std     CH_VZ,x
        std     CH_VY,x
        std     CH_SPIN,x
db2     std     CH_Y,x
db3     leax    CH_SIZE,x
        leay    -1,y
        bne     db1
        rts

; bursts: a shell's flash where it hit
bursts  lda     >bon
        beq     bu9
        dec     >bon
bu9     rts

; ---------------------------------------------------------------------------
; the saucer
saucer  lda     >sstate
        bne     su1
        lda     <gstate
        cmpa    #GS_PLAY
        bne     su0
        lda     <score          ; once the score is 2000
        bne     su0a
        lda     <score+1
        cmpa    #$20
        blo     su0
su0a    dec     >stimer
        bne     su0
        jmp     sspawn
su0     rts
su1     cmpa    #2
        bne     sa2
        dec     >sfade          ; going: gone
        bne     su0
        clr     >sstate
        jsr     rand
        sta     >stimer
        inc     >stimer
        rts
sa2     ldd     >syaw           ; turning, and moving on
        addd    #$0800
        std     >syaw
        dec     >schg
        bne     sa3
        jsr     rand
        anda    #$7F
        inca
        sta     >schg
        jsr     rand
        sta     >shead
        ldd     >sx             ; too far off: back this way
        subd    <plx
        jsr     absd
        cmpd    #$4000
        bhs     su2a
        ldd     >sz
        subd    <plz
        jsr     absd
        cmpd    #$4000
        blo     sa3
su2a    ldd     <plx
        subd    >sx
        std     <odx
        ldd     <plz
        subd    >sz
        std     <odz
        jsr     atan2
        sta     >shead
sa3     lda     >shead
        clrb
        jsr     sincos
        lda     <tmp
        sta     <msc
        ldd     #64
        jsr     mulsc
        addd    >sx
        std     >sx
        lda     <tmp2
        sta     <msc
        ldd     #64
        jsr     mulsc
        addd    >sz
        std     >sz
        rts

sspawn  lda     #1
        sta     >sstate
        jsr     rand
        anda    #$7F
        inca
        sta     >schg
        jsr     rand
        sta     >shead
        jsr     rand
        clrb
        std     <tmp4
        jsr     rand
        anda    #$3F
        adda    #$20
        clrb
        std     <tmp3
        ldd     >ex             ; (place puts the enemy: keep it)
        pshs    d
        ldd     >ez
        pshs    d
        jsr     place
        ldd     >ex
        std     >sx
        ldd     >ez
        std     >sz
        puls    d
        std     >ez
        puls    d
        std     >ex
        jmp     loopset

; skill: the saucer hit (A 1: the player's points)
skill   tsta
        beq     sk1a
        lda     #$50
        jsr     addk
sk1a    lda     #2
        sta     >sstate
        lda     #32
        sta     >sfade
        lda     #SN_SAUCERD
        jsr     snd
        jmp     loopset

; loopset: the sound under everything: the missile's buzz, else the
; saucer's warble, else none
loopset lda     #SN_MISSILE
        ldb     >etype
        cmpb    #ET_MISS
        beq     ls1
        lda     #SN_SAUCER
        ldb     >sstate
        cmpb    #1
        beq     ls1
        clra
ls1     jmp     sloop

; ---------------------------------------------------------------------------
; the player hit
pdie    lda     #GS_DEAD
        sta     <gstate
        lda     #45             ; three seconds
        sta     <dtimer
        lda     #1
        sta     <crack
        lda     #24
        sta     <hshake
        lda     #SN_EXPL
        jsr     snd
        dec     <lives
        ldd     <ethous         ; the enemy's points
        addd    #1
        std     <ethous
        clr     >shon
        clr     >shon+SH_SIZE
        clr     <msgs
        clr     <onaim
        rts

; respawn: the player back, somewhere new; the enemy wanders off
respawn jsr     rand
        sta     <nx
        jsr     rand
        sta     <nx+1
        jsr     rand
        anda    #$3F
        sta     <nz
        jsr     rand
        sta     <nz+1
        jsr     pblock
        bcs     respawn
        ldd     <nx
        std     <plx
        ldd     <nz
        std     <plz
        jsr     rand
        clrb
        std     <plh
        lda     #$30
        sta     >emc
        jsr     rand
        sta     >eturn
        rts

; ---------------------------------------------------------------------------
; radarup: the sweep on, and the blip lit as it passes the enemy
radarup lda     <rsweep
        sta     <rsprev
        adda    #$0B
        sta     <rsweep
        lda     <blipt
        beq     rup1
        dec     <blipt
rup1    clr     <blipon
        lda     >etype
        beq     rup9
        ldd     >ex
        std     <ox
        ldd     >ez
        std     <oz
        jsr     xform
        bcs     rup9
        ldd     <odist
        cmpd    #$7800
        bhs     rup9
        ldd     <xc             ; its angle on the radar: up is ahead
        std     <odx
        ldd     <zc
        std     <odz
        jsr     atan2
        suba    <rsprev
        cmpa    #$0B
        bhs     rup2
        lda     #16             ; the sweep is over it: lit, and a ping
        sta     <blipt
        lda     #SN_PING
        jsr     snd
rup2    lda     <blipt
        beq     rup9
        ldd     <xc             ; where: 32768 is the radar's rim
        jsr     asr11
        addb    #RAD_X
        stb     <blipx
        ldd     <zc
        jsr     asr11
        negb
        addb    #RAD_Y
        stb     <blipy
        inc     <blipon
rup9    rts
asr11   asra                    ; D / 2048, signed (in B)
        rorb
        asra
        rorb
        asra
        rorb
        tfr     a,b
        rts

; msgup: the messages: ENEMY IN RANGE (flashing), which way it is, and
; MOTION BLOCKED BY OBJECT
msgup   clr     <msgs
        clr     <onaim
        lda     <btime
        beq     mu1
        lda     #MS_BLOCK
        sta     <msgs
mu1     lda     >etype
        beq     mu9
        jsr     tolook          ; (the bearing from the enemy to the player)
        ldd     <edist
        cmpd    #ZFAR
        bhs     mu9
        lda     <nframe+1
        bita    #8
        beq     mu2
        lda     <msgs
        ora     #MS_RANGE
        sta     <msgs
mu2     ldd     <ebear          ; the enemy's bearing from the player, less
        adda    #$80            ;   the way the player faces
        subd    <plh
        std     <tmp
        jsr     absd
        cmpd    #2*256          ; in the sights: within 2/256 of a turn
        bhs     mu3
        inc     <onaim
mu3     lda     <tmp
        bpl     mu4
        nega
mu4     cmpa    #$16
        bls     mu9             ; ahead
        ldb     #MS_REAR
        cmpa    #$6B
        bhi     mu5
        ldb     #MS_RIGHT
        tst     <tmp
        bpl     mu5
        ldb     #MS_LEFT
mu5     orb     <msgs
        stb     <msgs
mu9     rts

; ---------------------------------------------------------------------------
; sparks: the volcano's fire: now and then a spark, flying up and falling
sparks  ldx     #SPARK
        ldy     #NSPARK
sp1     tst     SP_LIFE,x
        beq     sp3
        dec     SP_LIFE,x
        ldd     SP_UF,x         ; across: u in 1/16 pixels
        addd    SP_VU,x
        std     SP_UF,x
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        std     SP_U,x
        ldd     SP_HF,x         ; up, in 1/16, falling ever faster
        addd    SP_VH,x
        bpl     sp2
        clr     SP_LIFE,x
        bra     sp3
sp2     std     SP_HF,x
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        stb     SP_H,x
        ldd     SP_VH,x
        subd    #3
        std     SP_VH,x
sp3     leax    SP_SIZE,x
        leay    -1,y
        bne     sp1
        jsr     rand            ; a new one, one time in eight
        anda    #7
        bne     sp9
        ldx     #SPARK
        ldb     #NSPARK
sp4     tst     SP_LIFE,x
        beq     sp5
        leax    SP_SIZE,x
        decb
        bne     sp4
sp9     rts
sp5     lda     #31
        sta     SP_LIFE,x
        ldd     #VOLC_U*16
        std     SP_UF,x
        ldd     #VOLC_H*16
        std     SP_HF,x
        jsr     rand
        anda    #$1F
        suba    #$10
        tfr     a,b
        sex
        std     SP_VU,x
        jsr     rand
        anda    #$1F
        adda    #20
        tfr     a,b
        clra
        std     SP_VH,x
        rts

; ---------------------------------------------------------------------------
; atan2: the bearing of (odx, odz): D, 65536 a turn, clockwise from +z
atan2   ldd     <odx
        jsr     absd
        std     <at_x
        ldd     <odz
        jsr     absd
        std     <at_z
        ; both under 256, keeping their ratio
at1     lda     <at_x
        ora     <at_z
        beq     at2
        lsr     <at_x
        ror     <at_x+1
        lsr     <at_z
        ror     <at_z+1
        bra     at1
at2     ldb     <at_x+1
        cmpb    <at_z+1
        bhi     at3
        ; x <= z: atan(x/z)
        lda     <at_x+1
        ldb     <at_z+1
        bsr     atr
        bra     at4
at3     lda     <at_z+1         ; 90 degrees less atan(z/x)
        ldb     <at_x+1
        bsr     atr
        std     <tmp
        ldd     #$4000
        subd    <tmp
at4     std     <tmp            ; 0..$4000, the quarter
        ldd     <odz
        bpl     at6
        ldd     #$8000          ; behind: 180 less
        subd    <tmp
        std     <tmp
at6     ldd     <odx
        bpl     at7
        ldd     #0              ; to the left: the other way round
        subd    <tmp
        rts
at7     ldd     <tmp
        rts
; atr: atan(A / B) (A <= B), 0..$2000
atr     tstb
        beq     atr0
        jsr     fracof          ; B = A * 256 / B
        lsrb                    ; 0..127 into the table
        clra
        aslb
        rola
        ldx     #ATAN
        leax    d,x
        ldd     ,x
        rts
atr0    ldd     #0
        rts
