* =============================================================================
* play.asm -- the rules, a step (1/60 s) at a time
* =============================================================================

QTIME           EQU     90              ; seconds for the qualifying lap
RTIME           EQU     80              ; seconds for the race's first lap
EXTIME          EQU     68              ; more at the line each lap
NLAPS           EQU     4
ADVK            EQU     40              ; along: spd x ADVK / 65536 units a step
CARLEN          EQU     40              ; units: a car ahead closer than this is hit
CARW          EQU     440             ; across: cars this close touch
SIGNW         EQU     520
LO_MAX          EQU     170*64
HI_MAX          EQU     300*64
GRASS_MAX       EQU     100*64
ROADW           EQU     1100            ; past this the wheels are on the grass

* one step of whichever state the game is in
step            JSR     input
                LDD     <stimer
                ADDD    #1
                STD     <stimer
                LDD     <msgt
                BEQ     @m
                SUBD    #1
                STD     <msgt
                BNE     @m
                STD     <msg
                STD     <msg2
@m              LDB     <state
                LSLB
                LDX     #@tab
                JSR     [B,X]
                JMP     sound
@tab            FDB     do_title,do_qready,do_qual,do_qres,do_grid,do_race,do_fin,do_over,do_entry

setstate        STA     <state
                LDD     #0
                STD     <stimer
                RTS

* --- the title: the car drives itself; ENTER, space or fire starts a game ----------
title           JSR     txtclr
                JSR     band
                LDA     #1
                STA     <demo
                CLR     <timeon
                CLR     <lapon
                CLR     <crash
                CLR     <lamps
                LDD     #0
                STD     <px
                STD     <ppos
                STD     <msg
                STD     <msg2
                LDD     #120*64
                STD     <spd
                CLR     <gear
                JSR     setq
                LDA     #ST_TITLE
                BRA     setstate

do_title        LDA     <newk
                BITA    #K_START+K_GEAR
                BEQ     @d
                JMP     newgame
@d              JSR     drive
                JSR     rivals
                LDD     <stimer         ; the title and the hall of fame by turns
                CMPD    #360
                BLO     @x
                LDD     #0
                STD     <stimer
                LDA     <hiview
                EORA    #1
                STA     <hiview
                JSR     band
@x              RTS

newgame         JSR     txtclr
                CLR     <demo
                CLR     <hiview
                LDD     #0
                STD     <score
                STA     <score+2
                STD     <px
                STD     <spd
                STA     <pfrac
                STA     <crash
                STA     <gear
                STA     <ncross
                STA     <lamps
                STA     <steer
                STA     <lapon
                STA     <timeon
                JSR     lapclr
                LDD     #LAPLEN-300
                STD     <ppos
                LDA     #QTIME
                STA     <tleft
                CLR     <tfrm
                JSR     setq
                LDX     #m_qual
                LDY     #m_qual2
                LDD     #180
                JSR     setmsg
                LDX     #j_start
                JSR     jingle
                LDA     #ST_QREADY
                JMP     setstate

* --- qualifying ------------------------------------------------------------------------
do_qready       JSR     rivals
                JSR     revs
                LDD     <stimer
                CMPD    #180
                BLO     @x
                LDX     #m_go
                LDY     #0
                LDD     #60
                JSR     setmsg
                LDA     #1
                STA     <timeon
                LDA     #ST_QUAL
                JMP     setstate
@x              RTS

do_qual         JSR     drive
                JSR     rivals
                JSR     clock
                TST     <lapcross
                BEQ     @t
                INC     <ncross
                LDA     <ncross
                CMPA    #1
                BNE     @done
                JSR     lapclr          ; over the line: the lap's clock starts
                LDA     #1
                STA     <lapon
                BRA     @t
@done           CLR     <lapon          ; round: the grid place by the time
                CLR     <timeon
                LDA     <lapmin
                LDB     #60
                MUL
                ADDB    <lapsec
                ADCA    #0
                LDX     #qlimits
                LDY     #1
@q              CMPD    ,X++
                BLO     @p
                LEAY    1,Y
                CMPY    #8
                BLO     @q
@p              TFR     Y,D
                STB     <qplace
                DECB
                LSLB
                LDX     #qbonus
                LDD     B,X
                JSR     addsc
                LDA     <qplace
                ADDA    #'0'
                STA     m_place+11
                LDX     #m_place
                LDY     #m_placeb
                LDD     #240
                JSR     setmsg
                LDX     #j_qual
                JSR     jingle
                LDA     #1
                STA     <demo
                LDA     #ST_QRES
                JMP     setstate
@t              TST     <tleft
                BNE     @x
                LDX     #m_notq
                LDY     #0
                LDD     #240
                JSR     setmsg
                JMP     gameover
@x              RTS

* the grid place shown while the car drives itself on; then the grid
do_qres         JSR     drive
                JSR     rivals
                LDD     <stimer
                CMPD    #240
                BLO     @x
                CLR     <demo
                JSR     setgrid
                LDX     #m_race
                LDY     #0
                LDD     #150
                JSR     setmsg
                LDA     #ST_GRID
                JMP     setstate
@x              RTS

* --- the race ---------------------------------------------------------------------------
* the grid: three red lamps a beep each, then green
do_grid         JSR     rivd
                JSR     revs
                LDD     <stimer
                CMPD    #90
                BLO     @x
                SUBD    #90
                TFR     B,A
                CLRB
@c              CMPA    #45
                BLO     @n
                SUBA    #45
                INCB
                BRA     @c
@n              INCB                    ; lamps lit: 1 + (stimer - 90) / 45
                CMPB    #4
                BLO     @r
                LDB     #5              ; green
@r              CMPB    <lamps
                BEQ     @x
                STB     <lamps
                CMPB    #5
                BEQ     @go
                LDX     #s_beep
                JMP     sfx2
@go             LDX     #s_go
                JSR     sfx2
                LDA     #1
                STA     <timeon
                STA     <lapon
                LDX     #m_go
                LDY     #0
                LDD     #60
                JSR     setmsg
                LDA     #ST_RACE
                JMP     setstate
@x              RTS

do_race         JSR     drive
                JSR     rivals
                JSR     clock
                LDD     <stimer         ; the lamps go out after the start
                CMPD    #90
                BNE     @l
                CLR     <lamps
@l              TST     <lapcross
                BEQ     @t
                INC     <ncross
                LDA     <ncross
                CMPA    #NLAPS
                BHS     @fin
                LDA     <tleft          ; more time
                ADDA    #EXTIME
                STA     <tleft
                JSR     lapclr
                LDX     #m_ext
                LDY     #0
                LDD     #150
                JSR     setmsg
                LDX     #j_ext
                JMP     jingle
@fin            CLR     <timeon
                CLR     <lapon
                LDA     #1
                STA     <demo
                LDX     #m_fin
                LDY     #m_fin2
                LDD     #400
                JSR     setmsg
                LDX     #j_fin
                JSR     jingle
                LDA     #ST_FIN
                JMP     setstate
@t              TST     <tleft
                BNE     @x
                LDX     #m_tup
                LDY     #0
                LDD     #240
                JSR     setmsg
                JMP     gameover
@x              RTS

* finished: the seconds left are counted into the score, 200 points each
do_fin          JSR     drive
                JSR     rivals
                LDD     <stimer
                CMPD    #120
                BLO     @x
                LDA     <stimer+1
                ANDA    #3
                BNE     @x
                TST     <tleft
                BEQ     @end
                DEC     <tleft
                LDD     #$0200
                JSR     addsc
                LDX     #s_tick
                JMP     sfx2
@end            LDD     <stimer
                CMPD    #600
                BLO     @x
                JMP     gameover
@x              RTS

* --- the end ----------------------------------------------------------------------------
gameover        CLR     <timeon
                CLR     <lapon
                CLR     <demo
                LDA     #ST_OVER
                JMP     setstate

do_over         CLR     <ctl            ; the car rolls to a stop
                CLR     <steer
                JSR     physics
                JSR     rivals
                LDD     <stimer
                CMPD    #60
                BNE     @a
                LDX     #m_over
                LDY     #0
                LDD     #180
                JSR     setmsg
@a              LDD     <stimer
                CMPD    #270
                BLO     @x
                JSR     txtclr
                JSR     hicheck         ; a place in the hall of fame?
                BCC     @t
                LDA     #ST_ENTRY
                JMP     setstate
@t              JMP     title
@x              RTS

* --- the player's car ---------------------------------------------------------------------
* drive: one step, from the keys (or the autopilot), then the physics and the hits
drive           TST     <crash
                BEQ     @live
                DEC     <crash
                BNE     @boom
                LDD     <px             ; a new car, back on the road
                CMPD    #-700
                BGE     @r1
                LDD     #-700
@r1             CMPD    #700
                BLE     @r2
                LDD     #700
@r2             STD     <px
@boom           LDD     #0
                STD     <spd
                STD     <kmh
                CLR     <steer
                CLR     <lapcross
                RTS
@live           TST     <demo
                BEQ     @me
                JSR     autopilot
                BRA     @ph
@me             LDA     <keys
                STA     <ctl
                TST     <analog
                BEQ     @kb
                LDA     <joyx
                STA     <steer
                BRA     @gr
@kb             LDA     <keys           ; the longer a key is held, the harder it steers
                BITA    #K_L
                BEQ     @k1
                LDA     <steer
                CMPA    #-30
                BLE     @k0
                LDA     #-30
@k0             SUBA    #6
                CMPA    #-127
                BGE     @ks
                LDA     #-127
                BRA     @ks
@k1             BITA    #K_R
                BEQ     @k2
                LDA     <steer
                CMPA    #30
                BGE     @k3
                LDA     #30
@k3             ADDA    #6
                CMPA    #127
                BLE     @ks
                LDA     #127
                BRA     @ks
@k2             CLRA
@ks             STA     <steer
@gr             LDA     <newk           ; the gears: space toggles, the stick sets
                BITA    #K_GEAR
                BEQ     @g1
                LDA     <gear
                EORA    #1
                STA     <gear
@g1             LDA     <joygear
                BEQ     @ph
                DECA
                STA     <gear
@ph             JSR     physics
                JMP     signhit

* the engine, the brakes, the grass, the bends: from ctl, steer and gear
physics         LDD     <spd
                LDX     #6              ; kmh = spd / 64
@k              LSRA
                RORB
                LEAX    -1,X
                BNE     @k
                STD     <kmh
                LDA     <ctl
                BITA    #K_ACC
                BEQ     @coast
                TST     <gear
                BNE     @hi
                LDD     <spd            ; LO: strong, to 170
                CMPD    #LO_MAX
                BHS     @lim
                ADDD    #48
                BRA     @sp
@lim            SUBD    #16
                BRA     @sp
@hi             LDD     <spd            ; HI: weak low down, on to 300
                CMPD    #100*64
                BHS     @h1
                ADDD    #12
                BRA     @sp
@h1             LDD     #HI_MAX
                SUBD    <spd
                BLS     @h2
                TFR     A,B
                CLRA
                ADDD    <spd
                BRA     @sp
@h2             LDD     #HI_MAX
                BRA     @sp
@coast          LDD     <spd
                SUBD    #8
@sp             BPL     @s1
                LDD     #0
@s1             STD     <spd
                LDA     <ctl
                BITA    #K_BRK
                BEQ     @grass
                LDD     <spd
                SUBD    #96
                BPL     @b1
                LDD     #0
@b1             STD     <spd
* the grass
@grass          CLR     <offroad
                LDD     <px
                BPL     @g1
                COMA
                COMB
                ADDD    #1
@g1             CMPD    #ROADW
                BLE     @move
                INC     <offroad
                LDD     <spd
                CMPD    #GRASS_MAX
                BLS     @move
                SUBD    #64
                STD     <spd
* along: spd x ADVK / 65536 units a step (and the fraction)
@move           CLR     <lapcross
                LDD     <spd
                STD     MUL_A
                LDD     #ADVK
                STD     MUL_B
                LDA     MUL_P+2
                ADDA    <pfrac
                STA     <pfrac
                LDD     MUL_P
                ADCB    #0
                ADCA    #0
                ADDD    <ppos
                BPL     @m1
                ANDA    #$7F            ; round: over the line
                INC     <lapcross
@m1             STD     <ppos
* ten points a segment
                LSLB
                ROLA
                CMPA    <lastseg
                BEQ     @bend
                STA     <lastseg
                LDA     <state
                CMPA    #ST_QUAL
                BEQ     @pt
                CMPA    #ST_RACE
                BNE     @bend
@pt             LDD     #$0010
                JSR     addsc
* the bend under the car
@bend           LDA     <ppos
                LDB     <ppos+1
                LSLB
                ROLA
                TFR     A,B
                LDX     #CURV
                ABX
                LDA     ,X
                STA     <pcurv
* steering: across by steer x kmh / 1024
                LDD     <kmh
                LSRA
                RORB                    ; kmh / 2, 0-150
                LDA     <steer
                BPL     @st1
                NEGA
                MUL
                LSRA
                NEGA
                BRA     @st2
@st1            MUL
                LSRA
@st2            TFR     A,B
                SEX
                ADDD    <px
                STD     <px
* the bend pulls the car outwards: curve x (kmh / 4)^2 / 1024
                LDD     <kmh
                LSRA
                RORB
                LSRA
                RORB
                TFR     B,A             ; B = kmh / 4
                MUL
                STD     MUL_A
                LDB     <pcurv
                BPL     @d1
                NEGB
@d1             CLRA
                STD     MUL_B
                LDD     MUL_P+1         ; / 256
                LSRA
                RORB
                LSRA
                RORB                    ; / 1024
                STB     <drift
                TST     <pcurv
                BMI     @d2
                COMA                    ; a bend to the right pulls left
                COMB
                ADDD    #1
@d2             ADDD    <px
                CMPD    #-2800
                BGE     @d3
                LDD     #-2800
@d3             CMPD    #2800
                BLE     @d4
                LDD     #2800
@d4             STD     <px
* the mountains turn with the bends: bgx += curve x kmh / 32 (1/64 pixels)
                LDD     <kmh
                LSRA
                RORB
                LDA     <pcurv
                BPL     @b2
                NEGA
@b2             MUL
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                TST     <pcurv
                BPL     @b3
                COMA
                COMB
                ADDD    #1
@b3             ADDD    <bgx
                STD     <bgx
                RTS

* the engine's note while standing on the grid
revs            LDA     <keys
                STA     <ctl
                LDD     #0
                STD     <spd
                LDA     <ctl
                ANDA    #K_ACC
                BEQ     @x
                LDD     #120
                STD     <kmh
                RTS
@x              LDD     #0
                STD     <kmh
                RTS

* a sign at the car: a crash
signhit         TST     <crash
                BNE     @x
                LDD     <px
                BPL     @a
                COMA
                COMB
                ADDD    #1
@a              CMPD    #1100
                BLE     @x
                LDU     #SIGNS
                LDY     #NSIGN
@s              LDD     ,U
                SUBD    <ppos
                ANDA    #$7F
                CMPD    #32
                BHS     @n
                LDD     3,U
                SUBD    <px
                BPL     @b
                COMA
                COMB
                ADDD    #1
@b              CMPD    #SIGNW
                BHS     @n
                JMP     boom
@n              LEAU    5,U
                LEAY    -1,Y
                BNE     @s
@x              RTS

boom            LDA     #100
                STA     <crash
                LDD     #0
                STD     <spd
                CLR     <steer
                LDX     #s_crash
                JSR     sfx3
                LDX     #s_crash2
                JMP     sfx2

* the autopilot: the inside of the bends, round the cars ahead, slower for bends
autopilot       LDD     <ppos           ; the bend 1200 units ahead
                ADDD    #1200
                LSLB
                ROLA
                TFR     A,B
                LDX     #CURV
                ABX
                LDB     ,X
                SEX
                LDA     #50
                TSTB
                BPL     @c1
                NEGB
                MUL
                COMA
                COMB
                ADDD    #1
                BRA     @c2
@c1             MUL
@c2             STD     <tmp            ; where to be across
                LDU     #RIV            ; a car ahead in the way: go round it
                LDA     #NRIV
                STA     <cnt
@r              TST     R_ON,U
                BEQ     @rn
                LDD     R_D,U
                BMI     @rn
                CMPD    #2500
                BHS     @rn
                LDD     R_X,U
                SUBD    <tmp
                BPL     @r1
                COMA
                COMB
                ADDD    #1
@r1             CMPD    #650
                BHS     @rn
                LDD     R_X,U
                BMI     @r2
                SUBD    #950
                BRA     @r3
@r2             ADDD    #950
@r3             STD     <tmp
@rn             LEAU    16,U
                DEC     <cnt
                BNE     @r
                LDD     <tmp            ; steer = (target - px) / 2
                SUBD    <px
                ASRA
                RORB
                CMPD    #127
                BLE     @s1
                LDD     #127
@s1             CMPD    #-127
                BGE     @s2
                LDD     #-127
@s2             STB     <steer
* the speed for the sharpest bend in sight
                LDD     <ppos
                ADDD    #500
                JSR     curvat
                STA     <tmp2
                LDD     <ppos
                ADDD    #1400
                JSR     curvat
                CMPA    <tmp2
                BHS     @m
                LDA     <tmp2
@m              LDB     #10
                MUL
                STD     <tmp2
                LDD     #292
                SUBD    <tmp2
                STD     <tmp2           ; the speed to go at
                LDA     #K_ACC
                LDX     <kmh
                CMPX    <tmp2
                BLS     @a
                LDA     #K_BRK
@a              STA     <ctl
                LDD     <kmh            ; the gears
                CMPD    #165
                BLO     @lo
                LDA     #1
                STA     <gear
                RTS
@lo             CMPD    #110
                BHS     @x
                CLR     <gear
@x              RTS

* D = place on the track -> A = |curve| there
curvat          ANDA    #$7F
                LSLB
                ROLA
                TFR     A,B
                LDX     #CURV
                ABX
                LDA     ,X
                BPL     @x
                NEGA
@x              RTS

* --- the clocks ---------------------------------------------------------------------------
clock           TST     <lapon
                BEQ     @t
                INC     <lapfr
                LDA     <lapfr
                CMPA    #60
                BLO     @t
                CLR     <lapfr
                INC     <lapsec
                LDA     <lapsec
                CMPA    #60
                BLO     @t
                CLR     <lapsec
                INC     <lapmin
@t              TST     <timeon
                BEQ     @x
                TST     <tleft
                BEQ     @x
                INC     <tfrm
                LDA     <tfrm
                CMPA    #60
                BLO     @x
                CLR     <tfrm
                DEC     <tleft
                LDA     <tleft          ; the last five seconds tick
                CMPA    #5
                BHI     @x
                LDX     #s_warn
                JMP     sfx3
@x              RTS

lapclr          CLR     <lapfr
                CLR     <lapsec
                CLR     <lapmin
                RTS

* --- the other cars ---------------------------------------------------------------------
* qualifying (and the title): four cars spread round the track, already going
setq            LDU     #RIV
                LDX     #qcars
                CLR     <cnt
@c              LDD     ,X++
                ADDD    <ppos
                ANDA    #$7F
                STD     R_POS,U
                CLR     R_FRAC,U
                CLR     R_LAP,U
                LDD     ,X++
                STD     R_X,U
                STD     R_TX,U
                LDD     ,X++
                STD     R_SPD,U
                STD     R_TSPD,U
                LDA     <cnt
                ANDA    #3
                STA     R_TYPE,U
                LDA     #1
                CMPX    #qcars_end
                BLS     @on
                CLRA
@on             STA     R_ON,U
                LEAU    16,U
                INC     <cnt
                LDA     <cnt
                CMPA    #NRIV
                BLO     @c
                JMP     rivd
qcars           FDB     2600,-620,150*64, 8000,620,175*64, 14000,0,160*64, 22000,-620,190*64
qcars_end       FDB     0,0,0, 0,0,0, 0,0,0, 0,0,0

* the race: eight places, two by two after the line; the player's from qualifying
setgrid         LDU     #RIV
                CLR     <cnt            ; the slot
@s              LDA     <cnt
                JSR     slotpos
                LDA     <cnt
                INCA
                CMPA    <qplace
                BNE     @riv
                LDD     <tmp            ; the player's slot
                STD     <ppos
                LDD     <tmp+2
                STD     <px
                BRA     @n
@riv            LDD     <tmp
                STD     R_POS,U
                LDD     <tmp+2
                STD     R_X,U
                STD     R_TX,U
                LDD     #0
                STD     R_SPD,U
                STA     R_FRAC,U
                STA     R_LAP,U
                LDB     <cnt            ; the front of the grid is the quickest
                LDA     #7
                MUL
                PSHS    B
                LDD     #274
                SUBB    ,S+
                SBCA    #0
                LDX     #6              ; x 64
@x64            LSLB
                ROLA
                LEAX    -1,X
                BNE     @x64
                STD     R_TSPD,U
                LDA     <cnt
                ANDA    #3
                STA     R_TYPE,U
                LDA     #1
                STA     R_ON,U
                LEAU    16,U
@n              INC     <cnt
                LDA     <cnt
                CMPA    #8
                BLO     @s
                LDD     #0
                STD     <spd
                STA     <pfrac
                STA     <ncross
                STA     <steer
                STA     <gear
                STA     <crash
                JSR     lapclr
                LDA     #RTIME
                STA     <tleft
                CLR     <tfrm
                JMP     rivd

* A = slot 0-7 -> tmp = place along, tmp+2 = across
slotpos         PSHS    A
                LSRA
                LDB     #160
                MUL
                PSHS    D
                LDD     #700
                SUBD    ,S++
                STD     <tmp
                PULS    A
                LDX     #-500
                BITA    #1
                BEQ     @l
                LDX     #500
@l              STX     <tmp+2
                RTS

* each step: speed, along, across, now and then another lane; passing and hits
rivals          LDU     #RIV
                LDA     #NRIV
                STA     <cnt
@c              TST     R_ON,U
                LBEQ    @n
                LDD     R_SPD,U         ; up to its speed
                CMPD    R_TSPD,U
                BHS     @s1
                ADDD    #30
                CMPD    R_TSPD,U
                BLS     @s2
@s1             LDD     R_TSPD,U
@s2             STD     R_SPD,U
                STD     MUL_A           ; along
                LDD     #ADVK
                STD     MUL_B
                LDA     MUL_P+2
                ADDA    R_FRAC,U
                STA     R_FRAC,U
                LDD     MUL_P
                ADCB    #0
                ADCA    #0
                ADDD    R_POS,U
                BPL     @p
                ANDA    #$7F
                INC     R_LAP,U
@p              STD     R_POS,U
                LDD     R_X,U           ; across, towards its lane
                SUBD    R_TX,U
                BEQ     @lane
                BMI     @xr
                CMPD    #12
                BLS     @xs
                LDD     R_X,U
                SUBD    #12
                BRA     @xw
@xr             CMPD    #-12
                BGE     @xs
                LDD     R_X,U
                ADDD    #12
                BRA     @xw
@xs             LDD     R_TX,U
@xw             STD     R_X,U
                BRA     @d
@lane           JSR     rand            ; now and then a new lane, but never
                CMPA    #2              ; just in front of the player
                BHS     @d
                LDD     R_D,U
                CMPD    #-400
                BLT     @ch
                CMPD    #2200
                BLT     @d
@ch             JSR     rand
                ANDA    #3
                BEQ     @d
                DECA
                LDB     #2
                MUL
                LDX     #lanes
                LDD     B,X
                STD     R_TX,U
* how far ahead of the player
@d              JSR     rivd1
                TST     <crash
                BNE     @n
                LDD     <tmp            ; passed: d from ahead to behind
                BMI     @hit
                LDD     R_D,U
                BPL     @hit
                CMPD    #-4000
                BLT     @hit
                LDA     <state
                CMPA    #ST_RACE
                BNE     @hit
                LDD     #$0050
                JSR     addsc
                LDX     #s_pass
                JSR     sfx2
@hit            LDD     R_D,U           ; run into from behind?
                BMI     @n
                CMPD    #CARLEN
                BHS     @n
                LDD     R_X,U
                SUBD    <px
                BPL     @h1
                COMA
                COMB
                ADDD    #1
@h1             CMPD    #CARW
                BHS     @n
                LDD     <spd
                CMPD    R_SPD,U
                BLS     @n
                JSR     boom
@n              LEAU    16,U
                DEC     <cnt
                LBNE    @c
                RTS
lanes           FDB     -620,0,620

* R_D for every car (tmp: the last one's old d)
rivd            LDU     #RIV
                LDA     #NRIV
                STA     <cnt
@c              BSR     rivd1
                LEAU    16,U
                DEC     <cnt
                BNE     @c
                RTS
rivd1           LDD     R_D,U
                STD     <tmp
                LDD     R_POS,U
                SUBD    <ppos
                ANDA    #$7F
                CMPD    #$4000
                BLO     @a
                SUBD    #$8000
@a              STD     R_D,U
                RTS

* the race: 1 + the cars further round
racepos_c       LDA     #1
                STA     <racepos
                LDU     #RIV
                LDB     #NRIV
@c              TST     R_ON,U
                BEQ     @n
                LDA     R_LAP,U
                CMPA    <ncross
                BLO     @n
                BHI     @ahead
                LDX     R_POS,U
                CMPX    <ppos
                BLS     @n
@ahead          INC     <racepos
@n              LEAU    16,U
                DECB
                BNE     @c
                RTS

* A = a random byte
rand            LDD     <seed
                STD     MUL_A
                LDD     #25173
                STD     MUL_B
                LDD     MUL_P+2
                ADDD    #13849
                STD     <seed
                RTS

* add D (BCD, 4 digits) to the score, and the top score with it
addsc           PSHS    D
                LDA     <score+2
                ADDA    1,S
                DAA
                STA     <score+2
                LDA     <score+1
                ADCA    ,S
                DAA
                STA     <score+1
                LDA     <score
                ADCA    #0
                DAA
                STA     <score
                PULS    D
                LDD     <score          ; above the top score?
                CMPD    <top
                BHI     @new
                BLO     @x
                LDA     <score+2
                CMPA    <top+2
                BLS     @x
@new            LDD     <score
                STD     <top
                LDA     <score+2
                STA     <top+2
@x              RTS

* the grid place for a lap under each of these (seconds), and its points
qlimits         FDB     QL1,QL1+3,QL1+6,QL1+9,QL1+12,QL1+15,QL1+18
qbonus          FDB     $4000,$2000,$1400,$1000,$0800,$0600,$0400,$0200

* --- input -------------------------------------------------------------------------------
input           CLR     <tmp
                LDX     #KBD_HELD
                LDB     #6
@h              LDA     ,X+
                JSR     mapkey
                DECB
                BNE     @h
@q              LDA     KBD_STAT        ; and what was tapped (and gone) since
                BITA    #1
                BEQ     @j
                LDA     KBD_KEY
                JSR     mapkey
                BRA     @q
@j              CLR     <analog
                CLR     <joygear
                LDA     JOY_STAT
                ANDA    #3
                BEQ     @k
                LDA     JOY_BTN
                BITA    #1
                BEQ     @j1
                LDA     <tmp
                ORA     #K_ACC+K_START
                STA     <tmp
@j1             LDA     JOY_BTN
                BITA    #4
                BEQ     @j2
                LDA     <tmp
                ORA     #K_BRK
                STA     <tmp
@j2             LDA     JOY0_Y
                CMPA    #64
                BHS     @j3
                LDA     #2
                STA     <joygear
@j3             CMPA    #192
                BLS     @j4
                LDA     #1
                STA     <joygear
@j4             LDA     JOY0_X
                SUBA    #128
                BVC     @j5
                LDA     #-127
@j5             CMPA    #-24
                BLE     @an
                CMPA    #24
                BLT     @k
@an             CMPA    #-127
                BGE     @an2
                LDA     #-127
@an2            STA     <joyx
                LDA     #1
                STA     <analog
                LDB     #K_L
                LDA     <joyx
                CMPA    #-64
                BLT     @an3
                LDB     #K_R
                CMPA    #64
                BLE     @k
@an3            ORB     <tmp
                STB     <tmp
@k              LDA     <tmp
                STA     <keys
                LDA     <pkeys
                COMA
                ANDA    <keys
                STA     <newk
                LDA     <keys
                STA     <pkeys
                BITA    #K_QUIT
                LBNE    quit
                RTS

* A = a USB usage -> its bits into tmp
mapkey          PSHS    B,X
                LDX     #keymap
@k              LDB     ,X+
                BEQ     @x
                CMPA    -1,X
                BEQ     @y
                LEAX    1,X
                BRA     @k
@y              LDB     ,X
                ORB     <tmp
                STB     <tmp
@x              PULS    B,X,PC
keymap          FCB     $50,K_L, $4F,K_R, $52,K_ACC, $1D,K_ACC, $51,K_BRK, $1B,K_BRK
                FCB     $2C,K_GEAR, $28,K_START, $58,K_START, $29,K_QUIT, 0
