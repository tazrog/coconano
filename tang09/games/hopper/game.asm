; ===========================================================================
; game.asm -- the rules, a field at a time
;
; As the arcade game's: five lanes of traffic and five of river between the
; frog and its five homes.  A hop is a row, or a column's width across; the
; road's things run it over, the river drowns it unless it is on a log, a
; turtle that is not under, or a crocodile's back (its jaws eat it).  On the
; river it goes where its log goes, and off the screen's edge is the end of
; it.  Each frog has 30 seconds.  10 points a row it reaches for the first
; time, 50 a frog home and 10 for every half-second it had left, 200 for the
; fly in a home, 1000 for all five; an extra frog at 20,000.  Each round
; the lanes go faster, and from the second a crocodile swims with the logs
; and comes up in the homes.  The snake, the otter and the lady frog are in
; critters.asm.
; ===========================================================================
HOPF    equ     6               ; a hop's fields
HSTEP   equ     390             ; a hop across: colour pixels a field (8.8)
FTIME   equ     1800            ; a frog's time, fields (30 seconds)
DIEF1   equ     12              ; its death: the first picture so long,
DIEF2   equ     24              ;   the second to here,
DIEF3   equ     90              ;   then the skull, to here
XMAX    equ     119             ; the frog's x at the most
CROCJAW equ     19              ; a crocodile's jaws: this far along it on
BAYTOL  equ     5               ; a home: the frog's middle this near its middle
FROGX0  equ     60              ; where it starts across

; rules: one field's step of everything
rules   jsr     sfxtick
        jsr     rnd             ; (the dice keep rolling)
        ldd     <gtim
        addd    #1
        std     <gtim
        lda     <gstate
        asla
        ldx     #RULEJ
        jmp     [a,x]
RULEJ   fdb     r_title,r_hof,r_start,r_play,r_die,r_home,r_level,r_over,r_init

; ---------------------------------------------------------------------------
; the lanes: each a field on
lanestep ldu    #LANES
ls1     ldd     LN_POS,u
        addd    LN_V,u
        tst     LN_V,u
        bmi     ls2
        cmpd    #WRAP*256       ; going right: round past the loop's end
        blo     ls3
        subd    #WRAP*256
        bra     ls3
ls2     cmpd    #WRAP*256       ; going left: round past its start
        blo     ls3
        addd    #WRAP*256
ls3     std     LN_POS,u
        lda     LN_TYPE,u
        cmpa    #LT_TURT
        bne     ls5
        dec     LN_DT,u         ; the divers: their next step
        bne     ls6
        lda     LN_DIVE,u
        inca
        cmpa    #DIVEN
        blo     ls4
        clra
ls4     sta     LN_DIVE,u
        ldx     #DIVESEQ+1
        asla
        lda     a,x
        sta     LN_DT,u
        lda     LN_ROW,u        ; (turtles gone under or come up: the lane
        pshs    u               ;   drawn whole on every page)
        jsr     rowbitn
        jsr     mkdirty
        puls    u
        bra     ls6
ls5     dec     LN_ANIM,u       ; a crocodile's jaws
ls6     leau    LN_SIZE,u
        cmpu    #LANES+NLANE*LN_SIZE
        blo     ls1
        dec     <swimt          ; the turtles' paddling
        bne     ls9
        lda     #9
        sta     <swimt
        lda     <tswim
        inca
        cmpa    #3
        blo     ls8
        clra
ls8     sta     <tswim
ls9     rts

; laneinit: the lanes as round <level starts them: where things are, and
; each lane's speed, faster each round
laneinit ldx    #LANEINIT       ; the first round's layout,
        lda     <level
        cmpa    #1
        beq     li0
        ldx     #LANEINIT2      ;   or the later rounds' (a crocodile)
li0     ldu     #LSLOTS         ; (no lane's pictures set up)
        ldb     #NLANE
li0a    ldy     #$FEFE
        sty     ,u
        leau    2*SL_SIZE+2,u
        decb
        bne     li0a
        ldu     #LANES
        ldy     #NLANE*LN_SIZE
li1     lda     ,x+
        sta     ,u+
        leay    -1,y
        bne     li1
        ldx     #SPEEDMUL       ; the speeds: x the round's
        ldb     <level
        cmpb    #SPEEDN
        bls     li2
        ldb     #SPEEDN
li2     decb
        lda     b,x
        sta     <tmp            ; (128ths: 128 = as the first round)
        ldu     #LANES
li3     ldd     LN_V,u          ; |v| x mul >> 8, the sign kept
        pshs    a
        bpl     li4
        coma
        comb
        addd    #1
li4     std     <tmp2
        lda     <tmp2+1         ; low x mul
        ldb     <tmp
        mul
        sta     <tmp3           ;   >> 8
        lda     <tmp2           ; high x mul
        ldb     <tmp
        mul
        addb    <tmp3
        adca    #0
        aslb                    ; (the round's speed is in 128ths)
        rola
        tst     ,s+
        bpl     li5
        coma
        comb
        addd    #1
li5     std     LN_V,u
        leau    LN_SIZE,u
        cmpu    #LANES+NLANE*LN_SIZE
        blo     li3
        rts

; ---------------------------------------------------------------------------
; the states
r_title jsr     lanestep
        ldd     <gtim
        cmpd    #20*60          ; twenty seconds: the hall of fame
        blo     rt1
        jmp     tohof
rt1     tst     <cfire
        lbne    newgame
        tst     <cswap
        beq     rt9
        jmp     swapcol
rt9     rts

; a round starting: the frog sits still while the tune plays
r_start jsr     lanestep
        jsr     critstep
        ldd     <gtim
        cmpd    #30
        blo     rs9
        tst     <mplay
        bne     rs9
        lda     #GS_PLAY
        sta     <gstate
        ldd     #0
        std     <gtim
        std     <dmsg
        std     <dmsg2
rs9     rts

; play
r_play  jsr     lanestep
        tst     <mplay          ; the tune: the next in turn when one ends
        bne     rp0
        lda     <ptheme
        adda    #MU_PLAYA
        jsr     music
rp0     jsr     baysstep
        jsr     critstep
        jsr     frogstep
        rts

; a frog lost: its death played out, then the next, or the end
r_die   jsr     lanestep
        jsr     critstep
        ldd     <gtim
        cmpd    #DIEF3
        blo     rd9
        dec     <lives
        ldd     #$8000          ; (row 15: the frogs left)
        jsr     mkdirty
        lda     <lives
        bne     rd1
        jmp     gameover
rd1     jsr     newfrog
        lda     #GS_PLAY
        sta     <gstate
        ldd     #0
        std     <gtim
rd9     rts

; a frog home: a moment, its time shown, then the next
r_home  jsr     lanestep
        jsr     critstep
        ldd     <gtim
        cmpd    #90
        blo     rh9
        ldd     #0
        std     <dmsg
        std     <gtim
        jsr     newfrog
        lda     #GS_PLAY
        sta     <gstate
rh9     rts

; the round over: the tune, then the next round
r_level ldd     <gtim
        cmpd    #60
        blo     rl9
        tst     <mplay
        bne     rl9
        inc     <level
        jmp     newround
rl9     rts

; game over: the message, then the hall of fame (a name for it first if
; the score is good enough)
r_over  jsr     lanestep
        jsr     critstep
        ldd     <gtim
        cmpd    #4*60
        blo     ro9
        ldd     #0
        std     <dmsg
        jmp     hofend
ro9     rts

; ---------------------------------------------------------------------------
; a game, a round, a frog
newgame clr     <score
        clr     <score+1
        clr     <score+2
        clr     <nxlife
        lda     #3
        sta     <lives
        lda     #1
        sta     <level
        clr     <ptheme
        lda     #FX_COIN
        jsr     sfx
newround jsr    laneinit
        jsr     critinit
        ldx     #homes
        ldb     #5
nr1     clr     ,x+
        decb
        bne     nr1
        clr     <nhome
        clr     <fly
        clr     <croch
        jsr     homeredo
        ldd     #300
        std     <flyt
        ldd     #600
        std     <croct
        jsr     newfrog
        lda     #GS_START
        sta     <gstate
        ldd     #0
        std     <gtim
        ldd     #s_start
        std     <dmsg
        ldd     #0
        std     <dmsg2
        ldd     #$FFFF          ; everything on every page
        jsr     mkdirty
        lda     #MU_START
        jmp     music

newfrog lda     #FROGX0
        sta     <fx
        clr     <fx+1
        lda     #STARTROW
        sta     <frow
        sta     <fbest
        lda     #STARTROW*ROWH+1
        sta     <fy
        clr     <fhop
        clr     <fdir
        clr     <qdir
        dec     <qdir
        ldd     #FTIME
        std     <ftime
        lda     #1
        sta     <fon
        lda     #60
        sta     <tlast
        lda     #30
        sta     <thalf
        ldd     #$8000
        jmp     mkdirty

; ---------------------------------------------------------------------------
; frogstep: the frog's field: its hop, its ride, what it meets, its time
frogstep lda    <fhop
        beq     fs5
        ; in the air
        lda     <cdir           ; a way pressed now: the next hop
        bmi     fs0
        sta     <qdir
fs0     dec     <fhop
        lda     <fhdir
        beq     fs1
        cmpa    #2
        beq     fs2
        cmpa    #3              ; across: carry for right (1), not left (3);
        ldd     <fx             ;   LDD keeps the carry
        bcs     fs0a
        subd    #HSTEP
        bra     fs0b
fs0a    addd    #HSTEP
fs0b    std     <fx
        bra     fs3
fs1     dec     <fy             ; up two lines
        dec     <fy
        bra     fs3
fs2     inc     <fy             ; down
        inc     <fy
fs3     tst     <fhop
        bne     fs20
        ; landed
        ldb     <fy
        decb
        ldx     #LINEROW
        abx
        lda     ,x
        sta     <frow
        lda     <fhdir          ; across: back on a column's place
        cmpa    #1
        beq     fs3a
        cmpa    #3
        bne     fs3b
fs3a    lda     <fx+1           ;   (to the nearest pixel, so left and right
        bpl     fs3c            ;   hops are the same)
        inc     <fx
fs3c    clr     <fx+1
fs3b    lda     <frow
        cmpa    <fbest          ; a row it never reached: 10
        bhs     fs4
        sta     <fbest
        ldx     #SC10
        jsr     addsc
fs4     lda     <frow
        cmpa    #HOMEROW
        lbeq    homechk
        bra     fs20
        ; sitting: a hop to begin?
fs5     lda     <qdir
        bpl     fs6
        lda     <cdir
        bmi     fs10
fs6     ldb     #$FF
        stb     <qdir
        jsr     canhop
        bcs     fs10
        sta     <fhdir
        sta     <fdir
        lda     #HOPF
        sta     <fhop
        lda     #FX_HOP
        jsr     sfx
        bra     fs20
fs10    ; sitting on the river: carried
        ldb     <frow
        ldx     #LANEOF
        lda     b,x
        bmi     fs20
        ldb     #LN_SIZE
        mul
        addd    #LANES
        tfr     d,x
        lda     LN_TYPE,x
        cmpa    #LT_ROAD
        beq     fs20
        ldd     <fx
        addd    LN_V,x
        std     <fx
fs20    ; what it meets
        jsr     frogmeet
        tst     <fon
        beq     fs99
        lda     <gstate
        cmpa    #GS_PLAY
        bne     fs99
        ; its time
        ldd     <ftime
        subd    #1
        std     <ftime
        bne     fs21
        lda     #1
        jmp     die
fs21    dec     <thalf          ; the bar, in half-seconds
        bne     fs99
        lda     #30
        sta     <thalf
        dec     <tlast
        ldb     <tlast
        cmpb    #10             ; under five seconds: a tick each half
        bhs     fs22
        lda     #FX_TICK
        jsr     sfx
fs22    ldd     #$8000
        jsr     mkdirty
fs99    rts

; canhop: may the frog hop way A?  Carry clear if so (A kept)
canhop  tsta
        bne     ch1
        ldb     <frow           ; up: not past the homes
        cmpb    #HOMEROW
        bls     chno
        bra     chok
ch1     cmpa    #2
        bne     ch2
        ldb     <frow           ; down: not off the start
        cmpb    #STARTROW
        bhs     chno
        bra     chok
ch2     ldb     <fx             ; across: not off the screen
        cmpa    #1
        bne     ch3
        cmpb    #XMAX-9
        bhi     chno
        bra     chok
ch3     cmpb    #9
        blo     chno
chok    andcc   #$FE
        rts
chno    orcc    #1
        rts

; frogmeet: what the frog meets where it is: the road's things, the river
; (not in the air), the screen's edge
frogmeet lda    <fx             ; off the edge
        cmpa    #XMAX
        bls     fm1
        lda     #2
        jmp     die
fm1     jsr     critmeet        ; the snakes, the otter, the lady
        bcs     fm9
        lda     <fy             ; its row: where its middle is
        adda    #5
        tfr     a,b
        ldx     #LINEROW
        abx
        ldb     ,x
        ldx     #LANEOF
        lda     b,x
        bmi     fm9             ; a sidewalk, the homes
        ldb     #LN_SIZE
        mul
        addd    #LANES
        tfr     d,u
        stu     <dlane
        lda     LN_TYPE,u
        cmpa    #LT_ROAD
        beq     fmroad
        tst     <fhop           ; the river: in the air, nothing happens
        bne     fm9
        jsr     support
        bcc     fm9
        lda     #2
        jmp     die
fm9     rts
fmroad  jsr     roadhit
        bcc     fm9
        lda     #1
        jmp     die

; things: for each thing in lane dlane, its left edge (0-159) in ob_x,
; its width in ob_w and its picture now in B (-1: under the water), for
; the routine at X: thing loop.  thing calls X with U at the thing; X
; returns carry set to stop.
things  stx     <tmp4
        ldu     <dlane
        lda     LN_POS,u
        sta     <dpos
        lda     LN_N,u
        sta     <dobj
        leau    LN_OBJ,u
th1     stu     <tmp3
        lda     LO_OFF,u
        adda    <dpos
        bcs     th2
        cmpa    #WRAP
        blo     th3
th2     suba    #WRAP
th3     sta     <ob_x
        jsr     objkind
        stb     <ob_k
        bmi     th4             ; (under the water: it is not there)
        lda     #4
        mul
        ldx     #OBJT+3
        lda     d,x
        sta     <ob_w
        ldu     <tmp3
        jsr     [tmp4]
        bcs     th9
th4     ldu     <tmp3
        leau    LO_SIZE,u
        dec     <dobj
        bne     th1
        andcc   #$FE
th9     rts

; objkind: the picture of the thing at U (in lane dlane) now: B, or -1 if
; it is under the water
objkind ldb     LO_KIND,u
        lda     LO_FL,u
        bita    #LF_CROC
        beq     ok1
        ldx     <dlane          ; a crocodile: its jaws open half the time
        lda     LN_ANIM,x
        bita    #$20
        beq     ok0
        incb
ok0     rts
ok1     ldx     <dlane
        lda     LN_TYPE,x
        cmpa    #LT_TURT
        bne     ok0
        lda     LO_FL,u         ; turtles: paddling, or diving
        bita    #LF_DIVE
        beq     ok2
        lda     LN_DIVE,x
        ldx     #DIVESEQ
        asla
        lda     a,x             ; the dive's picture: 0 paddling, 3-4 under
        beq     ok2             ;   the water, 5 gone
        cmpa    #5
        beq     ok3
        pshs    a
        addb    ,s+
        rts
ok2     addb    <tswim          ; paddling: the three pictures in turn
        rts
ok3     ldb     #$FF
        rts

; roadhit: carry set if the frog is under one of the lane's things
roadhit ldx     #rh1
        bra     things
rh1     ldb     <fx             ; the frog: pixels fx+1 to fx+7
        incb
        clra
        std     <tmp
        bsr     overlap
        rts
; overlap: carry set if pixels tmp (16 bits) to tmp+6 meet the thing
; (ob_x, ob_w), or its copy a loop to the left
overlap ldb     <ob_x
        clra
        bsr     ov1
        bcs     ov9
        ldb     <ob_x
        clra
        subd    #WRAP
ov1     std     <tmp2           ; thing: tmp2 .. tmp2+w-1
        ldd     <tmp            ; the frog's right (tmp+6) under its left: no
        addd    #6
        cmpd    <tmp2
        blt     ovno
        ldb     <ob_w           ; its right under the frog's left: no
        clra
        addd    <tmp2
        subd    #1
        cmpd    <tmp
        blt     ovno
        orcc    #1
ov9     rts
ovno    andcc   #$FE
        rts

; support: carry set if the frog is NOT held up: its middle on no log,
; turtle or crocodile's back (and a crocodile's jaws eat it)
support clr     <ob_r           ; (held up: none yet)
        ldx     #sp1
        jsr     things
        lda     <ob_r
        cmpa    #1
        beq     sp9a
        orcc    #1              ; not held, or eaten
        rts
sp9a    andcc   #$FE
        rts
sp1     ldb     <fx             ; its middle: fx + 4
        addb    #4
        clra
        std     <tmp
        ldb     <ob_x
        clra
        bsr     sp2
        bcs     sp5
        ldb     <ob_x
        clra
        subd    #WRAP
        bsr     sp2
        bcs     sp5
        andcc   #$FE
        rts
sp2     std     <tmp2           ; the middle in tmp2 .. tmp2+w-1?
        ldd     <tmp
        subd    <tmp2
        blt     sp3
        cmpb    <ob_w
        bhs     sp3
        tsta
        bne     sp3
        stb     <ob_k           ; (how far along it)
        orcc    #1
        rts
sp3     andcc   #$FE
        rts
sp5     ldu     <tmp3           ; on it: a crocodile's jaws?
        lda     LO_FL,u
        bita    #LF_CROC
        beq     sp6
        lda     <ob_k
        cmpa    #CROCJAW
        blo     sp6
        lda     #2              ; eaten
        sta     <ob_r
        orcc    #1
        rts
sp6     lda     #1
        sta     <ob_r
        orcc    #1
        rts

; ---------------------------------------------------------------------------
; homechk: the frog has landed in the hedge's row: a home, or the hedge
homechk lda     <fx             ; its middle, against each bay's
        adda    #4
        sta     <tmp
        ldx     #BAYX
        clrb
hc0     lda     b,x
        adda    #4
        suba    <tmp
        bpl     hc0a
        nega
hc0a    cmpa    #BAYTOL
        bls     hc2
        incb
        cmpb    #5
        blo     hc0
hcdie   lda     #1              ; the hedge: lost
        jmp     die
hc2     stb     <tmp
        ldx     #homes
        tst     b,x
        bne     hcdie           ; a frog there already
        incb
        cmpb    <croch
        beq     hcdie           ; a crocodile
        decb
        lda     #1
        sta     b,x
        inc     <nhome
        clr     <fon
        ldx     #SC50           ; 50, and 10 a half-second left
        jsr     addsc
        lda     <tlast
        sta     <tmp2
        beq     hc4
hc3     ldx     #SC10
        jsr     addsc
        dec     <tmp2
        bne     hc3
hc4     lda     <tmp            ; the fly: 200
        inca
        cmpa    <fly
        bne     hc5
        clr     <fly
        ldx     #SC200
        jsr     addsc
        lda     #FX_BONUS
        jsr     sfx
hc5     lda     ladon           ; the lady frog home with it: 200
        cmpa    #2
        bne     hc5a
        clr     ladon
        jsr     ladygone
        ldx     #SC200
        jsr     addsc
        lda     #FX_BONUS
        jsr     sfx
hc5a    jsr     homeredo        ; the frog in its home (and the fly gone)
        lda     <tlast          ; TIME nn: the seconds it had left
        lsra
        jsr     bin2
        ldx     #MSGBUF
        ldu     #s_timen
hc6     lda     ,u+
        cmpa    #$FF
        beq     hc7
        sta     ,x+
        bra     hc6
hc7     ldd     <tmp3
        std     ,x++
        lda     #$FF
        sta     ,x
        ldd     #MSGBUF
        std     <dmsg
        ldd     #0
        std     <dmsg2
        std     <gtim
        lda     <ptheme         ; the next tune, after the home's jingle
        inca
        anda    #3
        sta     <ptheme
        lda     <nhome
        cmpa    #5
        beq     hc8
        lda     #GS_HOME
        sta     <gstate
        lda     #MU_HOME
        jmp     music
hc8     ldx     #SC1000         ; all five: 1000, the round over
        jsr     addsc
        lda     #GS_LEVEL
        sta     <gstate
        ldd     #s_round
        std     <dmsg
        lda     #MU_LEVEL
        jmp     music

; bin2: A (0-99) as two digits' character numbers in tmp3, tmp3+1
bin2    clrb
bi1     cmpa    #10
        blo     bi2
        suba    #10
        incb
        bra     bi1
bi2     adda    #C_0
        sta     <tmp3+1
        addb    #C_0
        stb     <tmp3
        rts

; ---------------------------------------------------------------------------
; die: the frog lost, way A (1 run over, 2 drowned)
die     sta     <fdie
        lda     ladon           ; the lady frog it carried: lost too
        cmpa    #2
        bne     di0
        clr     ladon
        jsr     ladygone
di0
        lda     #GS_DIE
        sta     <gstate
        ldd     #0
        std     <gtim
        clr     <fhop
        lda     <fdie
        cmpa    #2
        beq     di1
        lda     #FX_SQUASH
        bra     di2
di1     lda     #FX_PLUNK
di2     jsr     sfx
        lda     #MU_DEATH
        jmp     music

; gameover
gameover lda    #GS_OVER
        sta     <gstate
        ldd     #0
        std     <gtim
        clr     <fon
        ldd     #s_over
        std     <dmsg
        ldd     #0
        std     <dmsg2
        lda     #MU_OVER
        jmp     music

; ---------------------------------------------------------------------------
; baysstep: the fly comes and goes in an empty home; from the second round
; a crocodile's head too
baysstep ldd    <flyt
        subd    #1
        std     <flyt
        bne     bs3
        lda     <fly
        beq     bs1
        clr     <fly            ; gone: back in a while
        ldd     #360
        std     <flyt
        jsr     homeredo
        bra     bs3
bs1     jsr     emptybay        ; here, for five seconds
        bcs     bs2
        inca
        cmpa    <croch
        beq     bs2
        sta     <fly
        jsr     homeredo
bs2     ldd     #300
        std     <flyt
bs3     lda     <level
        cmpa    #2
        blo     bs9
        ldd     <croct
        subd    #1
        std     <croct
        bne     bs9
        lda     <croch
        beq     bs4
        clr     <croch
        ldd     #480
        std     <croct
        jmp     homeredo
bs4     jsr     emptybay
        bcs     bs5
        inca
        cmpa    <fly
        beq     bs5
        sta     <croch
        jsr     homeredo
bs5     ldd     #240
        std     <croct
bs9     rts

; emptybay: a home with no frog, picked at random: A (0-4), carry clear;
; carry set if none
emptybay lda    <nhome
        cmpa    #5
        bhs     eb9
        jsr     rnd
        anda    #7
eb1     cmpa    #5
        blo     eb2
        suba    #5
eb2     ldx     #homes
        tst     a,x
        beq     eb8
        inca
        bra     eb1
eb8     andcc   #$FE
        rts
eb9     orcc    #1
        rts

; ---------------------------------------------------------------------------
; addsc: the score plus the BCD number at X (3 bytes); the hi-score and the
; extra frog kept up
addsc   pshs    d,x,u
        lda     <score+2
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
        ldx     #score          ; better than the hi-score?
        ldu     #hiscore
        ldb     #3
as1     lda     ,x+
        cmpa    ,u+
        bhi     as2
        blo     as4
        decb
        bne     as1
        bra     as4
as2     ldd     <score
        std     <hiscore
        lda     <score+2
        sta     <hiscore+2
as4     tst     <nxlife         ; 20,000: an extra frog
        bne     as5
        lda     <score
        cmpa    #$02
        blo     as5
        inc     <nxlife
        inc     <lives
        lda     #FX_EXTRA
        jsr     sfx
as5     ldd     #$8003          ; the score line and the frogs left
        jsr     mkdirty
        puls    d,x,u,pc

; rnd: the dice: a new A
rnd     ldd     <seed
        lsra
        rorb
        bcc     rnd9
        eora    #$B4
rnd9     std     <seed
        bne     rnd8
        ldd     #$ACE1
        std     <seed
rnd8     rts
